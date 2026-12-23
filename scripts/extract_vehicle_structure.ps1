# Read-only Battlefield V vehicle customization slot, spec tree, and tank dressing extractor.
# Uses installed FrostySdk.dll + existing bfv.cache (am.Initialize(false)). NEVER modifies game files.
param(
    [string]$GameDir = '',
    [string]$FrostyDir = '',
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_CommonPaths.ps1')
$p = Get-BfvOfflineCompanyPaths -GameDir $GameDir -FrostyDir $FrostyDir
$fmmDir  = $p.FrostyDir
$gameDir = $p.GameDir
$outDirResolved = if ($OutDir) { $OutDir } else { $p.AppDir }
$outJson = Join-Path $outDirResolved 'vehicle_structure.json'
if (-not $fmmDir -or -not (Test-Path -LiteralPath (Join-Path $fmmDir 'FrostySdk.dll'))) { throw "FrostyModManager not found: $fmmDir" }
if (-not $gameDir -or -not (Test-Path -LiteralPath (Join-Path $gameDir 'bfv.exe'))) { throw "Battlefield V not found: $gameDir" }

[System.Environment]::CurrentDirectory = $fmmDir
$env:PATH = "$fmmDir;$fmmDir\ThirdParty;$env:PATH"
Add-Type -Path "$fmmDir\FrostyHash.dll"
Add-Type -Path "$fmmDir\FrostySdk.dll"
$bfvSdkAsm = [System.Reflection.Assembly]::LoadFrom("$fmmDir\Profiles\BFVSDK.dll")
$h = [System.ResolveEventHandler]{ param($s, $a) if ($a.Name -like 'EbxClasses*') { return $bfvSdkAsm }; return $null }
[System.AppDomain]::CurrentDomain.add_AssemblyResolve($h)

$cs = @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Web.Script.Serialization;
using FrostySdk;
using FrostySdk.Ebx;
using FrostySdk.IO;
using FrostySdk.Managers;

public static class ExtractVehicleStructure {
    static Dictionary<Guid, EbxAssetEntry> fileGmap = new Dictionary<Guid, EbxAssetEntry>();
    static Dictionary<Guid, EbxAssetEntry> instGmap = new Dictionary<Guid, EbxAssetEntry>();

    static object GetProp(object o, string n) {
        if (o == null) return null;
        var p = o.GetType().GetProperty(n, BindingFlags.Public | BindingFlags.Instance);
        return p != null ? p.GetValue(o, null) : null;
    }

    static EbxAssetEntry FindGuid(AssetManager am, Guid g) {
        EbxAssetEntry e;
        if (fileGmap.TryGetValue(g, out e)) return e;
        if (instGmap.TryGetValue(g, out e)) return e;
        return am.GetEbxEntry(g);
    }

    static string ShortOf(string p) {
        if (string.IsNullOrEmpty(p)) return "";
        int i = p.LastIndexOf('/');
        return i >= 0 ? p.Substring(i + 1) : p;
    }

    static List<string> ExpandSubUnlocks(AssetManager am, object root, int depth) {
        var outList = new List<string>();
        if (root == null || depth > 3) return outList;
        var subs = GetProp(root, "Unlocks") as IList;
        if (subs == null || subs.Count == 0) return outList;
        foreach (var sx in subs) {
            if (sx is PointerRef && ((PointerRef)sx).Type == PointerRefType.External) {
                var se = FindGuid(am, ((PointerRef)sx).External.FileGuid);
                if (se != null) {
                    string sn = ShortOf(se.Name);
                    outList.Add(sn);
                    try {
                        var sRoot = am.GetEbx(se).RootObject;
                        var nested = ExpandSubUnlocks(am, sRoot, depth + 1);
                        foreach (var ns in nested) {
                            if (!outList.Contains(ns)) outList.Add(ns);
                        }
                    } catch {}
                }
            }
        }
        return outList;
    }

    public static void Run(string gameDir, string outJson) {
        ProfilesLibrary.Initialize(new List<Profile>());
        ProfilesLibrary.Initialize("bfv");
        TypeLibrary.Initialize();
        var fs = new FileSystem(gameDir);
        foreach (var src in ProfilesLibrary.Sources) fs.AddSource(src.Path, src.SubDirs);
        fs.Initialize();
        var rm = new ResourceManager(fs); rm.Initialize();
        var am = new AssetManager(fs, rm); am.Initialize(false);

        var allEbx = am.EnumerateEbx().ToList();
        // Index vehicle unlocks, customization assets, definitions, dressingprefab(s), variations
        var targetEbx = allEbx.Where(x => {
            string n = x.Name.ToLowerInvariant();
            if (n.Contains("/textures/") || n.EndsWith("_mesh") || n.EndsWith("_wb")
                || n.Contains("/sound/") || n.Contains("/animations/") || n.EndsWith("_physics_win32")) return false;
            return n.StartsWith("gameplay/vehicles/common/unlocks/")
                || n.StartsWith("gameplay/vehicles/customization/")
                || (n.StartsWith("gameplay/vehicles/") && (
                       n.Contains("/vd_")
                    || n.Contains("/dressingprefab/")
                    || n.Contains("/dressingprefabs/")
                    || n.Contains("/variations/")
                ));
        }).ToList();

        Console.WriteLine("Indexing " + targetEbx.Count + " vehicle EBX entries...");
        foreach (var e in targetEbx) {
            try {
                var ebx = am.GetEbx(e);
                if (ebx != null) {
                    if (ebx.FileGuid != Guid.Empty) fileGmap[ebx.FileGuid] = e;
                    if (ebx.RootInstanceGuid != Guid.Empty) instGmap[ebx.RootInstanceGuid] = e;
                }
            } catch {}
        }
        Console.WriteLine("Indexed fileGmap=" + fileGmap.Count + " instGmap=" + instGmap.Count);

        var custList = allEbx.Where(x => {
            string n = x.Name.ToLowerInvariant();
            return n.StartsWith("gameplay/vehicles/common/unlocks/")
                && n.EndsWith("_customization_asset")
                && !n.Contains("/general/")
                && !n.Contains("/reinforcements/");
        }).OrderBy(x => x.Name).ToList();

        var results = new List<Dictionary<string, object>>();
        int vdHits = 0, stHits = 0, dressBodyTotal = 0, dressTurretTotal = 0;

        foreach (var ce in custList) {
            var root = am.GetEbx(ce).RootObject;
            var rec = new Dictionary<string, object>();
            rec["asset"] = ce.Name;
            rec["short"] = ShortOf(ce.Name);

            // WeaponParts (6 mutually exclusive combat slots)
            var weaponSlots = new List<Dictionary<string, object>>();
            var wp = GetProp(root, "WeaponParts") as IList;
            if (wp != null) {
                foreach (var p in wp) {
                    object po = (p is PointerRef && ((PointerRef)p).Internal != null) ? ((PointerRef)p).Internal : p;
                    string slotName = (GetProp(po, "Slot") ?? "").ToString();
                    int defIdx = 0;
                    var defObj = GetProp(po, "DefaultSelectionIndex");
                    if (defObj != null) defIdx = Convert.ToInt32(defObj);
                    var sel = GetProp(po, "SelectableUnlocks") as IList;
                    var items = new List<Dictionary<string, object>>();
                    if (sel != null) {
                        foreach (var u in sel) {
                            if (!(u is PointerRef) || ((PointerRef)u).Type != PointerRefType.External) continue;
                            var pr = (PointerRef)u;
                            var ue = FindGuid(am, pr.External.FileGuid) ?? FindGuid(am, pr.External.ClassGuid);
                            if (ue == null) continue;
                            var uRoot = am.GetEbx(ue).RootObject;
                            var entry = new Dictionary<string, object>();
                            entry["unlock"] = ShortOf(ue.Name);
                            entry["path"] = ue.Name;
                            entry["type"] = uRoot.GetType().Name;
                            var subNames = ExpandSubUnlocks(am, uRoot, 0);
                            if (subNames.Count > 0) entry["subUnlocks"] = subNames;
                            items.Add(entry);
                        }
                    }
                    weaponSlots.Add(new Dictionary<string, object> {
                        { "slot", slotName },
                        { "defaultIndex", defIdx },
                        { "items", items }
                    });
                }
            }
            rec["weaponSlots"] = weaponSlots;

            // VisualParts (Paint / Noseart)
            var visualSlots = new List<Dictionary<string, object>>();
            var vp = GetProp(root, "VisualParts") as IList;
            if (vp != null) {
                foreach (var p in vp) {
                    object po = (p is PointerRef && ((PointerRef)p).Internal != null) ? ((PointerRef)p).Internal : p;
                    string slotName = (GetProp(po, "Slot") ?? "").ToString();
                    var sel = GetProp(po, "SelectableUnlocks") as IList;
                    var items = new List<string>();
                    if (sel != null) {
                        foreach (var u in sel) {
                            if (u is PointerRef && ((PointerRef)u).Type == PointerRefType.External) {
                                var ue = FindGuid(am, ((PointerRef)u).External.FileGuid);
                                if (ue != null) items.Add(ShortOf(ue.Name));
                            }
                        }
                    }
                    visualSlots.Add(new Dictionary<string, object> { { "slot", slotName }, { "items", items } });
                }
            }
            rec["visualSlots"] = visualSlots;

            // VehicleDefinitions -> Paint, DressingBody, DressingTurret
            var defSlots = new Dictionary<string, List<string>>();
            var vdefs = GetProp(root, "VehicleDefinitions") as IList;
            if (vdefs != null && vdefs.Count > 0) {
                var vdPtr = GetProp(vdefs[0], "VehicleDefinition");
                if (vdPtr is PointerRef && ((PointerRef)vdPtr).Type == PointerRefType.External) {
                    var vde = FindGuid(am, ((PointerRef)vdPtr).External.FileGuid);
                    if (vde != null) {
                        vdHits++;
                        rec["vehicleDefinition"] = vde.Name;
                        var vdRoot = am.GetEbx(vde).RootObject;
                        var slots = GetProp(vdRoot, "Slots") as IList;
                        if (slots != null) {
                            foreach (var sl in slots) {
                                object so = (sl is PointerRef && ((PointerRef)sl).Internal != null) ? ((PointerRef)sl).Internal : sl;
                                if (so == null) continue;
                                string sname = (GetProp(so, "Name") ?? "").ToString();
                                var meshes = GetProp(so, "Meshes") as IList;
                                var ulist = new List<string>();
                                if (meshes != null) {
                                    foreach (var m in meshes) {
                                        object mo = (m is PointerRef && ((PointerRef)m).Internal != null) ? ((PointerRef)m).Internal : m;
                                        var uas = GetProp(mo, "UnlockAssets") as IList;
                                        if (uas != null && uas.Count > 0 && uas[0] is PointerRef && ((PointerRef)uas[0]).Type == PointerRefType.External) {
                                            var ue = FindGuid(am, ((PointerRef)uas[0]).External.FileGuid);
                                            if (ue != null && !ulist.Contains(ue.Name)) ulist.Add(ue.Name);
                                        }
                                    }
                                }
                                if (ulist.Count > 0) {
                                    defSlots[sname] = ulist;
                                    if (sname == "DressingBody") dressBodyTotal += ulist.Count;
                                    if (sname == "DressingTurret") dressTurretTotal += ulist.Count;
                                }
                            }
                        }
                    }
                }
            }
            rec["definitionSlots"] = defSlots;

            // SpecializationTree (4-tier / 6-tier)
            var stPtr = GetProp(root, "SpecializationTree");
            if (stPtr is PointerRef && ((PointerRef)stPtr).Type == PointerRefType.External) {
                var stE = FindGuid(am, ((PointerRef)stPtr).External.FileGuid);
                if (stE != null) {
                    stHits++;
                    var stRoot = am.GetEbx(stE).RootObject;
                    var nodes = new List<Dictionary<string, object>>();
                    for (int idx = 0; idx < 18; idx++) {
                        var it = GetProp(stRoot, "Item" + idx);
                        if (it == null) continue;
                        Guid g = (Guid)GetProp(it, "UnlockAssetGuid");
                        if (g == Guid.Empty) continue;
                        var ue = FindGuid(am, g);
                        var parents = new List<int>();
                        var pl = GetProp(it, "ParentIndices") as IList;
                        if (pl != null) foreach (var pi in pl) parents.Add(Convert.ToInt32(pi));
                        var node = new Dictionary<string, object>();
                        node["index"] = idx;
                        string ts = (GetProp(it, "Tier") ?? "").ToString();
                        string cs = (GetProp(it, "Column") ?? "").ToString();
                        int tier = 0, col = 0;
                        if (ts.Length > 0 && char.IsDigit(ts[ts.Length - 1])) tier = ts[ts.Length - 1] - '0';
                        if (cs.Length > 0 && char.IsDigit(cs[cs.Length - 1])) col = cs[cs.Length - 1] - '0';
                        node["tier"] = tier;
                        node["col"] = col;
                        node["parents"] = parents;
                        node["guid"] = g.ToString().ToLowerInvariant();
                        if (ue != null) {
                            node["unlock"] = ShortOf(ue.Name);
                            var uRoot = am.GetEbx(ue).RootObject;
                            var subNames = ExpandSubUnlocks(am, uRoot, 0);
                            if (subNames.Count > 0) node["subUnlocks"] = subNames;
                        }
                        nodes.Add(node);
                    }
                    rec["specTreeName"] = ShortOf(stE.Name);
                    rec["specTree"] = nodes;
                }
            }

            results.Add(rec);
        }

        var ser = new JavaScriptSerializer();
        ser.MaxJsonLength = int.MaxValue;
        // Write UTF-8 without BOM!
        var utf8NoBom = new UTF8Encoding(false);
        File.WriteAllText(outJson, ser.Serialize(results), utf8NoBom);
        Console.WriteLine("DONE! custAssets=" + results.Count + " vdHits=" + vdHits + " stHits=" + stHits + " dressBody=" + dressBodyTotal + " dressTurret=" + dressTurretTotal);
    }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies @("$fmmDir\FrostyHash.dll", "$fmmDir\FrostySdk.dll", "System.Web.Extensions")
[ExtractVehicleStructure]::Run($gameDir, $outJson)