# Read-only official Battlefield V data & icon extractor for BFV Offline Company
# Uses installed FrostySdk.dll + bfv.cache. NEVER modifies game files or bfv.cache.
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
$outDir  = if ($OutDir) { $OutDir } else { $p.AppDir }
if (-not $fmmDir -or -not (Test-Path -LiteralPath (Join-Path $fmmDir 'FrostySdk.dll'))) { throw "FrostyModManager not found: $fmmDir" }
if (-not $gameDir -or -not (Test-Path -LiteralPath (Join-Path $gameDir 'bfv.exe'))) { throw "Battlefield V not found: $gameDir" }

[System.Environment]::CurrentDirectory = $fmmDir
$env:PATH = "$fmmDir;$fmmDir\ThirdParty;$env:PATH"

Add-Type -Path "$fmmDir\FrostyHash.dll"
Add-Type -Path "$fmmDir\FrostySdk.dll"
$sdkAsm = [System.Reflection.Assembly]::LoadFrom("$fmmDir\Profiles\BFVSDK.dll")
$resolveHandler = [System.ResolveEventHandler]{
    param($s, $e)
    if ($e.Name -like 'EbxClasses*') { return $sdkAsm }
    return $null
}
[System.AppDomain]::CurrentDomain.add_AssemblyResolve($resolveHandler)

$csCode = @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Web.Script.Serialization;
using FrostySdk;
using FrostySdk.Ebx;
using FrostySdk.IO;
using FrostySdk.Managers;
using FrostySdk.Resources;

public static class BfvOfficialExtractorV2
{
    private static object GetProp(object obj, string name)
    {
        if (obj == null) return null;
        var p = obj.GetType().GetProperty(name, BindingFlags.Public | BindingFlags.Instance);
        return p != null ? p.GetValue(obj) : null;
    }

    private static string GetStr(object obj, string name)
    {
        var v = GetProp(obj, name);
        return v != null ? v.ToString() : "";
    }

    private static object UnwrapInternal(object obj)
    {
        if (obj is PointerRef)
        {
            var pr = (PointerRef)obj;
            return pr.Type == PointerRefType.Internal ? pr.Internal : null;
        }
        return obj;
    }

    private static uint GetSidHash(object obj, string propName)
    {
        var v = GetProp(obj, propName);
        if (v == null) return 0;
        if (v is PointerRef)
        {
            var pr = (PointerRef)v;
            if (pr.Type == PointerRefType.Internal && pr.Internal != null)
            {
                var h = GetProp(pr.Internal, "StringHash");
                if (h != null) return unchecked((uint)Convert.ToInt64(h));
            }
            return 0;
        }
        var h2 = GetProp(v, "StringHash");
        if (h2 != null) return unchecked((uint)Convert.ToInt64(h2));
        return 0;
    }

    private static Dictionary<uint, string> DecodeFsChineseLoc(AssetManager am)
    {
        var result = new Dictionary<uint, string>();
        var entry = am.GetEbxEntry("localization/fs_cn_loc");
        if (entry == null) return result;
        var root = am.GetEbx(entry).RootObject;
        var binGuid = (Guid)GetProp(root, "BinaryChunk");
        var histGuid = (Guid)GetProp(root, "HistogramChunk");

        byte[] binBytes, histBytes;
        using (var ms = new MemoryStream()) { am.GetChunk(am.GetChunkEntry(binGuid)).CopyTo(ms); binBytes = ms.ToArray(); }
        using (var ms = new MemoryStream()) { am.GetChunk(am.GetChunkEntry(histGuid)).CopyTo(ms); histBytes = ms.ToArray(); }

        int histLen = (histBytes.Length - 12) / 2;
        ushort[] hist = new ushort[histLen];
        Buffer.BlockCopy(histBytes, 12, hist, 0, histLen * 2);

        uint count = BitConverter.ToUInt32(binBytes, 8);
        int dataOff = (int)BitConverter.ToUInt32(binBytes, 12) + 8;
        int stringsOff = (int)BitConverter.ToUInt32(binBytes, 16) + 8;

        var sb = new StringBuilder(128);
        for (int idx = 0; idx < count; idx++)
        {
            int epos = dataOff + idx * 8;
            if (epos + 8 > binBytes.Length) break;
            uint hash = BitConverter.ToUInt32(binBytes, epos);
            int soff = stringsOff + (int)BitConverter.ToUInt32(binBytes, epos + 4);
            if (soff < 0 || soff >= binBytes.Length) continue;

            sb.Clear();
            int i = soff;
            while (i < binBytes.Length && binBytes[i] != 0)
            {
                byte c = binBytes[i];
                if (c < 0x80)
                {
                    sb.Append((char)c);
                    i++;
                }
                else
                {
                    ushort v = (c < hist.Length) ? hist[c] : (ushort)0;
                    if (v < 0x80 && i + 1 < binBytes.Length && binBytes[i + 1] != 0)
                    {
                        byte c2 = binBytes[i + 1];
                        int ti = (v << 7) + (c2 & 0x7F);
                        if (ti >= 0 && ti < hist.Length && hist[ti] != 0)
                            sb.Append((char)hist[ti]);
                        i += 2;
                    }
                    else
                    {
                        if (v != 0) sb.Append((char)v);
                        i++;
                    }
                }
            }
            if (sb.Length > 0 && !result.ContainsKey(hash))
                result[hash] = sb.ToString();
        }
        return result;
    }

    private static string ResolveText(Dictionary<uint, string> cn, uint hash)
    {
        if (hash == 0) return "";
        string s;
        return cn.TryGetValue(hash, out s) ? s : "";
    }

    private static string SafeAssetFileRel(string gamePath, string ext)
    {
        if (string.IsNullOrEmpty(gamePath)) return "";
        string clean = gamePath.Replace('\\', '/').TrimStart('/').ToLowerInvariant();
        if (!clean.EndsWith(ext)) clean += ext;
        return clean;
    }

    private static int ReadStatVal(object prObj, string propName)
    {
        object iv = UnwrapInternal(prObj);
        if (iv != null)
        {
            var v = GetProp(iv, propName);
            if (v != null) return Convert.ToInt32(v);
        }
        return -1;
    }

    public static void Run(string gameDir, string outDir)
    {
        ProfilesLibrary.Initialize(new List<Profile>());
        ProfilesLibrary.Initialize("bfv");
        TypeLibrary.Initialize();

        var fs = new FileSystem(gameDir);
        foreach (var src in ProfilesLibrary.Sources)
            fs.AddSource(src.Path, src.SubDirs);
        fs.Initialize();

        var rm = new ResourceManager(fs);
        rm.Initialize();
        var am = new AssetManager(fs, rm);
        am.Initialize(false);

        Console.WriteLine("[1/5] Decoding official Simplified Chinese localization...");
        var cn = DecodeFsChineseLoc(am);
        Console.WriteLine("  Decoded " + cn.Count + " strings.");

        // Structured metadata buckets directly from all 200+ ui/metadata/* files
        var metaBuckets = new Dictionary<string, List<Dictionary<string, object>>>();
        var weaponStatsList = new List<Dictionary<string, object>>();
        var vehicleStatsList = new List<Dictionary<string, object>>();
        var skinSets = new Dictionary<string, Dictionary<string, object>>(StringComparer.OrdinalIgnoreCase);

        Action<string, Dictionary<string, object>> addBucket = (bucket, obj) =>
        {
            List<Dictionary<string, object>> list;
            if (!metaBuckets.TryGetValue(bucket, out list))
            {
                list = new List<Dictionary<string, object>>();
                metaBuckets[bucket] = list;
            }
            list.Add(obj);
        };

        Console.WriteLine("[2/5] Parsing structured ui/metadata/* entries...");
        int metaFiles = 0;
        foreach (var entry in am.EnumerateEbx())
        {
            string ename = (entry.Name ?? "").ToLowerInvariant();
            if (!ename.Contains("ui/metadata/")) continue;
            if (ename.Contains("codex") || ename.Contains("singleplayer") || ename.Contains("dogtag") || ename.Contains("award") || ename.Contains("ribbon") || ename.Contains("medal") || ename.Contains("mission") || ename.Contains("assignment") || ename.Contains("rank") || ename.Contains("tooltip") || ename.Contains("unlockcriteria"))
                continue;
            try
            {
                var ebx = am.GetEbx(entry);
                var items = GetProp(ebx.RootObject, "Items") as IList;
                if (items == null) continue;
                metaFiles++;

                string shortFile = ename.Substring(ename.LastIndexOf('/') + 1);

                foreach (var rawIt in items)
                {
                    object it = UnwrapInternal(rawIt);
                    if (it == null) continue;
                    string tname = it.GetType().Name;

                    if (tname == "UIWeaponStatsDescription")
                    {
                        var st = new Dictionary<string, object>
                        {
                            { "source", shortFile },
                            { "telemetryId", GetStr(it, "TelemetryId") },
                            { "damage", ReadStatVal(GetProp(it, "Damage"), "Value") },
                            { "accuracy", ReadStatVal(GetProp(it, "Accuracy"), "Value") },
                            { "hipFire", ReadStatVal(GetProp(it, "HipFire"), "Value") },
                            { "control", ReadStatVal(GetProp(it, "Control"), "Value") },
                            { "rpm", ReadStatVal(GetProp(it, "RPM"), "Value") },
                            { "ammoMag", ReadStatVal(GetProp(it, "Ammunition"), "Value") },
                            { "ammoTotal", ReadStatVal(GetProp(it, "Ammunition"), "Of") }
                        };
                        var mods = new List<Dictionary<string, object>>();
                        var dsm = GetProp(it, "DynamicStatModifiers") as IList;
                        if (dsm != null)
                        {
                            foreach (var rmObj in dsm)
                            {
                                object m = UnwrapInternal(rmObj);
                                if (m == null) continue;
                                var ug = GetProp(m, "UnlockGuid");
                                var val = GetProp(m, "Value");
                                if (ug != null)
                                {
                                    mods.Add(new Dictionary<string, object>
                                    {
                                        { "unlockGuid", ug.ToString().ToLowerInvariant() },
                                        { "statName", GetStr(m, "StatName") },
                                        { "op", GetStr(m, "Operator") },
                                        { "value", val != null ? Convert.ToDouble(val) : 0.0 }
                                    });
                                }
                            }
                        }
                        st["modifiers"] = mods;
                        weaponStatsList.Add(st);
                        continue;
                    }

                    if (tname == "UIVehicleStatsDescription")
                    {
                        vehicleStatsList.Add(new Dictionary<string, object>
                        {
                            { "source", shortFile },
                            { "telemetryId", GetStr(it, "TelemetryId") },
                            { "acceleration", ReadStatVal(GetProp(it, "Acceleration"), "Value") },
                            { "defense", ReadStatVal(GetProp(it, "Defensiveness"), "Value") },
                            { "offense", ReadStatVal(GetProp(it, "Offensiveness"), "Value") },
                            { "seats", ReadStatVal(GetProp(it, "Seats"), "Value") }
                        });
                        continue;
                    }

                    string nameZh = ResolveText(cn, GetSidHash(it, "NameSid"));
                    string descZh = ResolveText(cn, GetSidHash(it, "DescriptionSid"));
                    string scopeDescZh = ResolveText(cn, GetSidHash(it, "ScopeDescriptionSid"));
                    string zoomZh = ResolveText(cn, GetSidHash(it, "ZoomLevelSid"));
                    string img = GetStr(it, "ImagePath");
                    string retImg = GetStr(it, "ReticleImagePath");
                    string tel = GetStr(it, "TelemetryId");
                    string cat = GetStr(it, "Category");

                    if (string.IsNullOrEmpty(nameZh) && string.IsNullOrEmpty(descZh) && string.IsNullOrEmpty(img) && string.IsNullOrEmpty(retImg))
                        continue;

                    if (shortFile.StartsWith("weaponparts_metadata_set_") && !string.IsNullOrEmpty(nameZh))
                    {
                        string setKey = shortFile.Substring("weaponparts_metadata_set_".Length);
                        int us = setKey.IndexOf('_');
                        if (us > 0 && setKey.Substring(0, us).All(char.IsDigit))
                            setKey = setKey.Substring(us + 1);
                        if (!skinSets.ContainsKey(setKey) || string.IsNullOrEmpty(skinSets[setKey]["imagePath"].ToString()))
                        {
                            skinSets[setKey] = new Dictionary<string, object>
                            {
                                { "name", nameZh },
                                { "desc", descZh },
                                { "imagePath", img }
                            };
                        }
                        continue;
                    }

                    var rec = new Dictionary<string, object>
                    {
                        { "source", shortFile },
                        { "type", tname },
                        { "telemetryId", tel },
                        { "name", nameZh },
                        { "desc", descZh },
                        { "imagePath", img }
                    };
                    if (!string.IsNullOrEmpty(scopeDescZh)) rec["scopeDesc"] = scopeDescZh;
                    if (!string.IsNullOrEmpty(zoomZh)) rec["zoom"] = zoomZh;
                    if (!string.IsNullOrEmpty(retImg)) rec["reticlePath"] = retImg;
                    if (!string.IsNullOrEmpty(cat)) rec["category"] = cat;

                    if (shortFile == "uiprimaryweaponmetadata") addBucket("primary", rec);
                    else if (shortFile == "uisidearmweaponmetadata") addBucket("sidearm", rec);
                    else if (shortFile == "uimeleeweaponmetadata") addBucket("melee", rec);
                    else if (shortFile.Contains("gadget") || shortFile == "grenades" || shortFile.Contains("throwable") || shortFile.Contains("launcher") || shortFile.Contains("deployable") || shortFile.Contains("intel") || shortFile.Contains("supplies"))
                        addBucket("gadget", rec);
                    else if (shortFile == "uispecializationtreeprimaryweaponmetadata" || shortFile == "uispecializationmetadata")
                        addBucket("spec", rec);
                    else if (shortFile == "weaponparts_metadata_sighttypes")
                        addBucket("sight", rec);
                    else if (shortFile == "weaponparts_metadata_parttypes" || shortFile == "uiweaponappearanceslotmetadata")
                        addBucket("partSlot", rec);
                    else if (ename.Contains("/characters/") || shortFile == "uiherometadata")
                        addBucket("character", rec);
                    else if (shortFile.Contains("vehicle") && shortFile.Contains("accessory"))
                        addBucket("vehicleAccessory", rec);
                    else if (shortFile.Contains("vehicle"))
                        addBucket("vehicle", rec);
                }
            }
            catch { }
        }
        Console.WriteLine("  Parsed " + metaFiles + " files: " + string.Join(", ", metaBuckets.Select(kv => kv.Key + "=" + kv.Value.Count)) + ", weaponStats=" + weaponStatsList.Count + ", skinSets=" + skinSets.Count);

        Console.WriteLine("[3/5] Building FileGuid & RootGuid index for weapons, specs, characters, outfits...");
        var fileGuidToEntry = new Dictionary<Guid, EbxAssetEntry>();
        var fileGuidToCanonName = new Dictionary<Guid, string>();
        var guidToSpecUnlock = new Dictionary<string, Dictionary<string, string>>(StringComparer.OrdinalIgnoreCase);

        foreach (var entry in am.EnumerateEbx())
        {
            string ename = (entry.Name ?? "").ToLowerInvariant();
            bool want =
                (ename.StartsWith("gameplay/weapons/") && (ename.Contains("/u_") || ename.Contains("/weaponspec/")))
                || ename.StartsWith("characters/cd/")
                || ename.Contains("characterlist")
                || (ename.StartsWith("characters/ww2/parts/") && ename.Contains("/pf_"))
                || (ename.StartsWith("characters/parts/heads/") && ename.Contains("/pf_"))
                || (ename.StartsWith("characters/ww2/elites/") && ename.Contains("/pf_"));
            if (!want) continue;
            if (ename.Contains("/textures/") || ename.EndsWith("_mesh") || ename.EndsWith("_wb")) continue;

            try
            {
                var ebx = am.GetEbx(entry);
                var root = ebx.RootObject;
                string canon = GetStr(root, "Name");
                if (string.IsNullOrEmpty(canon)) canon = entry.Name;
                fileGuidToEntry[ebx.FileGuid] = entry;
                fileGuidToCanonName[ebx.FileGuid] = canon;

                if (ename.Contains("/weaponspec/"))
                {
                    string debugId = GetStr(root, "DebugUnlockId");
                    var info = new Dictionary<string, string>
                    {
                        { "path", canon },
                        { "debugId", debugId },
                        { "guid", ebx.RootInstanceGuid.ToString().ToLowerInvariant() },
                        { "fileGuid", ebx.FileGuid.ToString().ToLowerInvariant() }
                    };
                    guidToSpecUnlock[ebx.RootInstanceGuid.ToString().ToLowerInvariant()] = info;
                    guidToSpecUnlock[ebx.FileGuid.ToString().ToLowerInvariant()] = info;
                }
            }
            catch { }
        }
        Console.WriteLine("  Indexed " + fileGuidToEntry.Count + " FileGuids (" + guidToSpecUnlock.Count / 2 + " weapon specs).");

        Console.WriteLine("[4/5] Parsing 73 weapon 4-tier spec trees (*_spec)...");
        var specTrees = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
        foreach (var entry in am.EnumerateEbx())
        {
            string ename = (entry.Name ?? "").ToLowerInvariant();
            if (!ename.StartsWith("gameplay/weapons/") || !ename.EndsWith("_spec")) continue;
            var segs = ename.Split('/');
            if (segs.Length < 4) continue;
            string wkey = segs[2] + "/" + segs[3];
            try
            {
                var root = am.GetEbx(entry).RootObject;
                var nodes = new List<Dictionary<string, object>>();
                for (int i = 0; i <= 17; i++)
                {
                    var item = GetProp(root, "Item" + i);
                    if (item == null) continue;
                    var ugObj = GetProp(item, "UnlockAssetGuid");
                    if (ugObj == null) continue;
                    string ug = ugObj.ToString().ToLowerInvariant();
                    if (ug == "00000000-0000-0000-0000-000000000000") continue;

                    int tier = 0; int.TryParse(GetStr(item, "Tier").Replace("UISpecializationTier_Tier", ""), out tier);
                    int col = 0; int.TryParse(GetStr(item, "Column").Replace("UISpecializationColumn_Col", ""), out col);
                    var parents = new List<int>();
                    var plist = GetProp(item, "ParentIndices") as IList;
                    if (plist != null) foreach (var pv in plist) parents.Add(Convert.ToInt32(pv));

                    var node = new Dictionary<string, object>
                    {
                        { "index", i },
                        { "tier", tier },
                        { "col", col },
                        { "parents", parents },
                        { "unlockGuid", ug }
                    };
                    Dictionary<string, string> uInfo;
                    if (guidToSpecUnlock.TryGetValue(ug, out uInfo))
                    {
                        node["unlockPath"] = uInfo["path"];
                        node["debugId"] = uInfo["debugId"];
                    }
                    nodes.Add(node);
                }
                if (nodes.Count > 0)
                    specTrees[wkey] = new Dictionary<string, object> { { "specPath", entry.Name }, { "nodes", nodes } };
            }
            catch { }
        }
        Console.WriteLine("  Parsed " + specTrees.Count + " weapon spec trees.");

        Console.WriteLine("[5/5] Extracting ALL 4 factions kits (slots 0..7 incl. Melee + characters + outfits)...");
        var allKits = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
        var allChars = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);

        foreach (var entry in am.EnumerateEbx())
        {
            string ename = (entry.Name ?? "").ToLowerInvariant();
            if (!ename.StartsWith("gameplay/kits/combatroles/")) continue;
            if (ename.Contains("dakar") || ename.Contains("pve") || ename.Contains("coop") || ename.Contains("sp_") || ename.Contains("test")) continue;
            string kkeyLow = ename.Substring(ename.LastIndexOf('/') + 1);
            if (!(kkeyLow.StartsWith("allied") || kkeyLow.StartsWith("axis"))) continue;
            if (!kkeyLow.Contains("_base")) continue;

            try
            {
                var kitRoot = am.GetEbx(entry).RootObject;
                string canonicalFull = GetStr(kitRoot, "Name");
                string kkey = !string.IsNullOrEmpty(canonicalFull)
                    ? canonicalFull.Substring(canonicalFull.LastIndexOf('/') + 1)
                    : entry.Name.Substring(entry.Name.LastIndexOf('/') + 1);

                var wt = UnwrapInternal(GetProp(kitRoot, "WeaponTable"));
                var unlockParts = GetProp(wt, "UnlockParts") as IList;
                var weaponsBySlot = new Dictionary<string, List<Dictionary<string, object>>>();

                if (unlockParts != null)
                {
                    for (int slot = 0; slot < Math.Min(8, unlockParts.Count); slot++)
                    {
                        var partObj = UnwrapInternal(unlockParts[slot]);
                        var selUnlocks = GetProp(partObj, "SelectableUnlocks") as IList;
                        if (selUnlocks == null) continue;
                        var wlist = new List<Dictionary<string, object>>();
                        int idx = 0;
                        foreach (var uRef in selUnlocks)
                        {
                            if (!(uRef is PointerRef)) continue;
                            var upr = (PointerRef)uRef;
                            if (upr.Type != PointerRefType.External) continue;
                            string wname;
                            if (!fileGuidToCanonName.TryGetValue(upr.External.FileGuid, out wname)) continue;
                            string wlow = wname.ToLowerInvariant();
                            string shortLow = wlow.Substring(wlow.LastIndexOf('/') + 1);
                            if (wlow.Contains("z_obsolete") || wlow.Contains("/bf1_") || shortLow.StartsWith("no")) continue;
                            idx++;
                            wlist.Add(new Dictionary<string, object> { { "id", idx }, { "name", wname } });
                        }
                        if (wlist.Count > 0) weaponsBySlot[slot.ToString()] = wlist;
                    }
                }

                var charRefs = new List<Dictionary<string, object>>();
                var clRef = GetProp(kitRoot, "CharacterList");
                object clObj = null;
                if (clRef is PointerRef)
                {
                    var clpr = (PointerRef)clRef;
                    if (clpr.Type == PointerRefType.Internal) clObj = clpr.Internal;
                    else if (clpr.Type == PointerRefType.External)
                    {
                        EbxAssetEntry cle;
                        if (fileGuidToEntry.TryGetValue(clpr.External.FileGuid, out cle))
                            clObj = am.GetEbx(cle).RootObject;
                    }
                }
                var cItems = GetProp(clObj, "Characters") as IList;
                if (cItems != null)
                {
                    int cIdx = 0;
                    foreach (var ci in cItems)
                    {
                        cIdx++;
                        var chRef = GetProp(ci, "Character");
                        if (!(chRef is PointerRef)) continue;
                        var chpr = (PointerRef)chRef;
                        if (chpr.Type != PointerRefType.External) continue;
                        EbxAssetEntry che;
                        string cname;
                        if (!fileGuidToEntry.TryGetValue(chpr.External.FileGuid, out che)) continue;
                        if (!fileGuidToCanonName.TryGetValue(chpr.External.FileGuid, out cname)) cname = che.Name;
                        charRefs.Add(new Dictionary<string, object> { { "id", cIdx }, { "name", cname } });

                        if (!allChars.ContainsKey(cname))
                        {
                            var chRoot = am.GetEbx(che).RootObject;
                            var slotsList = new List<Dictionary<string, object>>();
                            var rawSlots = GetProp(chRoot, "Slots") as IList;
                            int mSlotIdx = 0;
                            if (rawSlots != null)
                            {
                                foreach (var rs in rawSlots)
                                {
                                    object sObj = null;
                                    if (rs is PointerRef)
                                    {
                                        var spr = (PointerRef)rs;
                                        if (spr.Type == PointerRefType.Internal) sObj = spr.Internal;
                                        else if (spr.Type == PointerRefType.External)
                                        {
                                            EbxAssetEntry se;
                                            if (fileGuidToEntry.TryGetValue(spr.External.FileGuid, out se))
                                                sObj = am.GetEbx(se).RootObject;
                                        }
                                    }
                                    else sObj = rs;
                                    if (sObj == null || sObj.GetType().Name != "MeshSlot") continue;
                                    mSlotIdx++;
                                    string label = GetStr(sObj, "Name");
                                    if (string.IsNullOrEmpty(label)) label = GetStr(sObj, "SlotName");
                                    if (string.IsNullOrEmpty(label)) label = "MeshSlot_" + mSlotIdx;
                                    var meshes = GetProp(sObj, "Meshes") as IList;
                                    var itemsOut = new List<Dictionary<string, object>>();
                                    if (meshes != null)
                                    {
                                        int itIdx = 0;
                                        foreach (var rawM in meshes)
                                        {
                                            object mObj = UnwrapInternal(rawM);
                                            if (mObj == null && rawM is PointerRef)
                                            {
                                                var mpr = (PointerRef)rawM;
                                                if (mpr.Type == PointerRefType.External)
                                                {
                                                    EbxAssetEntry me;
                                                    if (fileGuidToEntry.TryGetValue(mpr.External.FileGuid, out me))
                                                        mObj = am.GetEbx(me).RootObject;
                                                }
                                            }
                                            var uAssets = GetProp(mObj, "UnlockAssets") as IList;
                                            if (uAssets == null || uAssets.Count == 0 || !(uAssets[0] is PointerRef)) continue;
                                            var u0pr = (PointerRef)uAssets[0];
                                            if (u0pr.Type != PointerRefType.External) continue;
                                            string uname;
                                            if (!fileGuidToCanonName.TryGetValue(u0pr.External.FileGuid, out uname))
                                            {
                                                EbxAssetEntry ue;
                                                if (fileGuidToEntry.TryGetValue(u0pr.External.FileGuid, out ue)) uname = ue.Name;
                                                else continue;
                                            }
                                            itIdx++;
                                            itemsOut.Add(new Dictionary<string, object> { { "id", itIdx }, { "name", uname } });
                                        }
                                    }
                                    slotsList.Add(new Dictionary<string, object>
                                    {
                                        { "slot", mSlotIdx },
                                        { "label", label },
                                        { "items", itemsOut }
                                    });
                                }
                            }
                            allChars[cname] = new Dictionary<string, object> { { "slots", slotsList } };
                        }
                    }
                }

                allKits[kkey] = new Dictionary<string, object>
                {
                    { "key", kkey },
                    { "fullName", !string.IsNullOrEmpty(canonicalFull) ? canonicalFull : entry.Name },
                    { "weapons", weaponsBySlot },
                    { "characters", charRefs }
                };
            }
            catch { }
        }
        Console.WriteLine("  Extracted " + allKits.Count + " kits and " + allChars.Count + " characters across all 4 factions!");

        // Scan already-exported assets directory to build exportedImages lookup
        string assetsDir = Path.Combine(outDir, "assets");
        var exportedImages = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (Directory.Exists(assetsDir))
        {
            foreach (var f in Directory.GetFiles(assetsDir, "*.*", SearchOption.AllDirectories))
            {
                string rel = f.Substring(assetsDir.Length + 1).Replace('\\', '/').ToLowerInvariant();
                string noExt = rel.EndsWith(".svg") ? rel.Substring(0, rel.Length - 4)
                    : (rel.EndsWith(".png") ? rel.Substring(0, rel.Length - 4) : rel);
                exportedImages[noExt] = "/assets/" + rel;
            }
        }
        Console.WriteLine("  Mapped " + exportedImages.Count + " cached SVG/PNG preview files.");

        var db = new Dictionary<string, object>
        {
            { "version", "2.1" },
            { "chineseCount", cn.Count },
            { "metaBuckets", metaBuckets },
            { "weaponStats", weaponStatsList },
            { "vehicleStats", vehicleStatsList },
            { "specTrees", specTrees },
            { "skinSets", skinSets },
            { "exportedImages", exportedImages },
            { "allKits", allKits },
            { "allChars", allChars }
        };
        var ser = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        string jsonOut = ser.Serialize(db);
        string dbPath = Path.Combine(outDir, "official_db.json");
        File.WriteAllText(dbPath, jsonOut, new UTF8Encoding(false));
        Console.WriteLine("[DONE] Wrote " + dbPath + " (" + (jsonOut.Length / 1024) + " KB)");
    }
}
'@

Add-Type -TypeDefinition $csCode -ReferencedAssemblies @(
    "$fmmDir\FrostyHash.dll",
    "$fmmDir\FrostySdk.dll",
    'System.Drawing.dll',
    'System.Web.Extensions.dll'
)

[BfvOfficialExtractorV2]::Run($gameDir, $outDir)
