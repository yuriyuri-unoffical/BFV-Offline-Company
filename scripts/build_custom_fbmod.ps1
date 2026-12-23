# BFV Offline Company - Automated Frosty Mod v5 (.fbmod) Compiler
# Reads healthy bfv.cache (am.Initialize(false) ONLY - NEVER modifies game files directly).
# Compiles Vehicle Paint, 17 Main Tanks' Chassis/Turret Dressings, and optional Vehicle/Infantry Ballistics into a standard Frosty .fbmod.
param(
    [Parameter(Mandatory=$true)][string]$SpecJson,
    [string]$OutFbmod = '',
    [string]$GameDir = '',
    [string]$FrostyDir = ''
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

. (Join-Path $PSScriptRoot '_CommonPaths.ps1')
$p = Get-BfvOfflineCompanyPaths -GameDir $GameDir -FrostyDir $FrostyDir
$fmmDir  = $p.FrostyDir
$gameDir = $p.GameDir
if (-not $OutFbmod -and $p.FrostyModsDir) {
    $OutFbmod = Join-Path $p.FrostyModsDir 'BFV-Offline-Company-Custom.fbmod'
}
if (-not $fmmDir -or -not (Test-Path -LiteralPath (Join-Path $fmmDir 'FrostySdk.dll'))) { throw "FrostyModManager not found: $fmmDir" }
if (-not $gameDir -or -not (Test-Path -LiteralPath (Join-Path $gameDir 'bfv.exe'))) { throw "Battlefield V not found: $gameDir" }
if (-not $OutFbmod) { throw "OutFbmod path could not be resolved." }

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
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
using FrostySdk;
using FrostySdk.Ebx;
using FrostySdk.IO;
using FrostySdk.Managers;

public static class FbmodCompiler {
    class ModEbxBlob {
        public string Name;
        public byte[] Compressed;
        public byte[] Sha1;
        public long RawSize;
    }

    static object GetProp(object o, string n) {
        if (o == null) return null;
        var p = o.GetType().GetProperty(n, BindingFlags.Public | BindingFlags.Instance);
        return p != null ? p.GetValue(o, null) : null;
    }

    static bool SetProp(object o, string n, object val) {
        if (o == null) return false;
        var p = o.GetType().GetProperty(n, BindingFlags.Public | BindingFlags.Instance);
        if (p == null || !p.CanWrite) return false;
        try {
            object converted = Convert.ChangeType(val, p.PropertyType);
            p.SetValue(o, converted, null);
            return true;
        } catch {
            try { p.SetValue(o, val, null); return true; } catch { return false; }
        }
    }

    static string ShortOf(string p) {
        if (string.IsNullOrEmpty(p)) return "";
        int i = p.LastIndexOf('/');
        return i >= 0 ? p.Substring(i + 1) : p;
    }

    static string NormTok(string s) {
        if (string.IsNullOrEmpty(s)) return "";
        var sb = new StringBuilder(s.Length);
        foreach (char c in s.ToLowerInvariant()) {
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) sb.Append(c);
        }
        return sb.ToString();
    }

    static string StripTierOne(string s) {
        if (s == "common1") return "common";
        if (s == "uncommon1") return "uncommon";
        if (s == "rare1") return "rare";
        if (s == "epic1") return "epic";
        if (s == "tlt" || s == "thelasttiger") return "lasttiger";
        if (s == "lasttiger") return "lasttiger";
        return s;
    }

    static bool MatchUnlockName(string unlockEbxPath, string wantedToken) {
        if (string.IsNullOrEmpty(unlockEbxPath) || string.IsNullOrEmpty(wantedToken)) return false;
        string sn = ShortOf(unlockEbxPath).Trim().ToLowerInvariant();
        string wt = wantedToken.Trim().ToLowerInvariant();
        if (sn == wt) return true;
        if (sn.EndsWith("_" + wt)) return true;
        string snN = NormTok(sn);
        string wtN = NormTok(wt);
        string wtAlias = StripTierOne(wtN);
        if (snN == wtN || snN == wtAlias) return true;
        if (wtN.Length >= 4 && snN.EndsWith(wtN)) return true;
        if (wtAlias.Length >= 4 && snN.EndsWith(wtAlias)) return true;
        // Handle paint prefix variants: u_veh_tank_tigeri_ov_tlt, veh_tank_tiger_i_rendermesh_lasttiger, veh_skin_tank_sherman_tempest
        foreach (var sep in new[] { "_ov_", "_rendermesh_", "_object_" }) {
            int idx = sn.IndexOf(sep);
            if (idx >= 0) {
                string tail = StripTierOne(NormTok(sn.Substring(idx + sep.Length)));
                if (tail == wtN || tail == wtAlias) return true;
            }
        }
        return false;
    }

    static byte[] SerializeEbx(EbxAsset asset) {
        using (var ms = new MemoryStream()) {
            using (var writer = EbxBaseWriter.CreateWriter(ms, EbxWriteFlags.None, true)) {
                writer.WriteAsset(asset);
            }
            return ms.ToArray();
        }
    }

    static void WriteCStr(BinaryWriter bw, string s) {
        byte[] b = Encoding.UTF8.GetBytes(s ?? "");
        bw.Write(b);
        bw.Write((byte)0);
    }

    static void WriteSizedStr(BinaryWriter bw, string s) {
        byte[] b = Encoding.UTF8.GetBytes(s ?? "");
        int len = b.Length;
        while (len >= 0x80) {
            bw.Write((byte)((len & 0x7F) | 0x80));
            len >>= 7;
        }
        bw.Write((byte)len);
        bw.Write(b);
    }

    static void WriteFbmodV5(string outPath, int gameVersion, string title, string author, string category, string modVer, string desc, List<ModEbxBlob> blobs) {
        string dir = Path.GetDirectoryName(outPath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        string tmpPath = outPath + ".tmp";

        using (var fs = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None))
        using (var bw = new BinaryWriter(fs)) {
            // 1. Header (Frosty Mod v5 exact binary spec)
            bw.Write(new byte[] { 0x46, 0x52, 0x4F, 0x53, 0x54, 0x59, 0x00, 0x01 }); // FROSTY\0\1
            bw.Write((uint)5);
            long dataOffsetPos = fs.Position;
            bw.Write((long)0); // placeholder for dataOffset
            bw.Write((int)blobs.Count);
            WriteSizedStr(bw, "bfv");
            bw.Write((int)gameVersion);
            WriteCStr(bw, title);
            WriteCStr(bw, author);
            WriteCStr(bw, category);
            WriteCStr(bw, modVer);
            WriteCStr(bw, desc);
            WriteCStr(bw, ""); // link

            // 2. Resource descriptor table: 5 Embedded placeholders + N EbxResource entries
            bw.Write((int)(5 + blobs.Count));
            foreach (var emb in new[] { "Icon", "Screenshot0", "Screenshot1", "Screenshot2", "Screenshot3" }) {
                bw.Write((byte)0);     // EmbeddedResource
                bw.Write((int)-1);     // no payload
                WriteCStr(bw, emb);
                bw.Write((int)0);      // bundlesToAdd = 0
            }
            for (int i = 0; i < blobs.Count; i++) {
                var b = blobs[i];
                bw.Write((byte)1);     // EbxResource
                bw.Write((int)i);      // resourceIndex
                WriteCStr(bw, b.Name.ToLowerInvariant());
                bw.Write(b.Sha1);      // 20-byte SHA1 of compressed payload
                bw.Write((long)b.RawSize); // uncompressed EBX byte size
                bw.Write((byte)0);     // flags
                bw.Write((int)0);      // handlerHash
                bw.Write((byte)0);     // userData empty cstr
                bw.Write((int)0);      // addedBundles count = 0
            }

            // Patch dataOffset
            long dataOffset = fs.Position;
            fs.Position = dataOffsetPos;
            bw.Write((long)dataOffset);
            fs.Position = dataOffset;

            // 3. Data offset table (relOffset:i64, compressedSize:i64)
            long rel = 0;
            for (int i = 0; i < blobs.Count; i++) {
                bw.Write((long)rel);
                bw.Write((long)blobs[i].Compressed.Length);
                rel += blobs[i].Compressed.Length;
            }

            // 4. Concatenated compressed EBX blobs
            for (int i = 0; i < blobs.Count; i++) {
                bw.Write(blobs[i].Compressed);
            }
        }

        if (File.Exists(outPath)) File.Delete(outPath);
        File.Move(tmpPath, outPath);
    }

    public static void Run(string gameDir, string specJsonPath, string outFbmodPath) {
        var jss = new JavaScriptSerializer();
        jss.MaxJsonLength = 64 * 1024 * 1024;
        var spec = jss.Deserialize<Dictionary<string, object>>(File.ReadAllText(specJsonPath, Encoding.UTF8));

        string title = spec.ContainsKey("title") ? Convert.ToString(spec["title"]) : "BFV-Offline-Company-Custom";
        string author = spec.ContainsKey("author") ? Convert.ToString(spec["author"]) : "BFV-Offline-Company";
        string modVer = spec.ContainsKey("version") ? Convert.ToString(spec["version"]) : "2.7";
        string desc = spec.ContainsKey("description") ? Convert.ToString(spec["description"]) : "Custom Vehicle Paint, Tank Dressings & Ballistics";
        double vehShellMult = spec.ContainsKey("vehShellMult") ? Convert.ToDouble(spec["vehShellMult"]) : 1.0;
        double infBulletMult = spec.ContainsKey("infBulletMult") ? Convert.ToDouble(spec["infBulletMult"]) : 1.0;
        var vehList = spec.ContainsKey("vehicles") ? (spec["vehicles"] as ArrayList) : null;

        ProfilesLibrary.Initialize(new List<Profile>());
        ProfilesLibrary.Initialize("bfv");
        TypeLibrary.Initialize();
        var fs = new FileSystem(gameDir);
        foreach (var src in ProfilesLibrary.Sources) fs.AddSource(src.Path, src.SubDirs);
        fs.Initialize();
        var rm = new ResourceManager(fs); rm.Initialize();
        var am = new AssetManager(fs, rm); am.Initialize(false); // NEVER true!

        var modifiedAssets = new Dictionary<string, EbxAsset>(StringComparer.OrdinalIgnoreCase);
        var warnings = new List<string>();
        var vehReports = new List<Dictionary<string, object>>();

        // 1. Vehicle Appearance: Paint + Tank Chassis/Turret Dressings
        if (vehList != null && vehList.Count > 0) {
            // Fast GUID index of vehicle unlocks & dressing prefabs only (~2500 tiny EBX entries)
            var fileGmap = new Dictionary<Guid, string>();
            foreach (var e in am.EnumerateEbx()) {
                string n = e.Name.ToLowerInvariant();
                if (n.Contains("/textures/") || n.EndsWith("_mesh") || n.EndsWith("_wb")
                    || n.Contains("/sound/") || n.Contains("/animations/") || n.EndsWith("_physics_win32")) continue;
                if (n.StartsWith("gameplay/vehicles/common/unlocks/")
                    || n.StartsWith("gameplay/vehicles/customization/")
                    || (n.StartsWith("gameplay/vehicles/") && (
                           n.Contains("/dressingprefab/")
                        || n.Contains("/dressingprefabs/")
                        || n.Contains("/variations/")
                    ))) {
                    try {
                        var ebx = am.GetEbx(e);
                        if (ebx != null && ebx.FileGuid != Guid.Empty) fileGmap[ebx.FileGuid] = e.Name;
                    } catch {}
                }
            }

            foreach (var itemObj in vehList) {
                var v = itemObj as Dictionary<string, object>;
                if (v == null) continue;
                string vid = v.ContainsKey("vehicleId") ? Convert.ToString(v["vehicleId"]) : "";
                string vlabel = v.ContainsKey("label") ? Convert.ToString(v["label"]) : vid;
                string skinTok = v.ContainsKey("skinToken") ? Convert.ToString(v["skinToken"]) : "";
                string chassisTok = v.ContainsKey("chassisToken") ? Convert.ToString(v["chassisToken"]) : "";
                string turretTok = v.ContainsKey("turretToken") ? Convert.ToString(v["turretToken"]) : "";
                string vdPath = v.ContainsKey("vehicleDef") ? Convert.ToString(v["vehicleDef"]) : "";
                var custArr = v.ContainsKey("custAssets") ? (v["custAssets"] as ArrayList) : null;

                if (string.IsNullOrEmpty(skinTok) && string.IsNullOrEmpty(chassisTok) && string.IsNullOrEmpty(turretTok)) continue;

                var appliedParts = new List<string>();
                bool vdPaintMatched = false;

                // 1a. Patch VehicleDefinition (vd_tank_*) -> DressingBody, DressingTurret, Paint
                if (!string.IsNullOrEmpty(vdPath)) {
                    var vde = am.GetEbxEntry(vdPath);
                    if (vde != null) {
                        EbxAsset vdEbx;
                        if (!modifiedAssets.TryGetValue(vde.Name, out vdEbx)) vdEbx = am.GetEbx(vde);
                        bool vdChanged = false;
                        var slots = GetProp(vdEbx.RootObject, "Slots") as IList;
                        if (slots != null) {
                            foreach (var slObj in slots) {
                                object so = (slObj is PointerRef && ((PointerRef)slObj).Internal != null) ? ((PointerRef)slObj).Internal : slObj;
                                if (so == null) continue;
                                string sname = Convert.ToString(GetProp(so, "Name") ?? "");
                                string wanted = null;
                                if (sname == "DressingBody" && !string.IsNullOrEmpty(chassisTok)) wanted = chassisTok;
                                else if (sname == "DressingTurret" && !string.IsNullOrEmpty(turretTok)) wanted = turretTok;
                                else if (sname == "Paint" && !string.IsNullOrEmpty(skinTok)) wanted = skinTok;
                                if (string.IsNullOrEmpty(wanted)) continue;

                                var meshes = GetProp(so, "Meshes") as IList;
                                if (meshes == null || meshes.Count == 0) continue;
                                int hitIdx = -1;
                                for (int mi = 0; mi < meshes.Count; mi++) {
                                    object mo = (meshes[mi] is PointerRef && ((PointerRef)meshes[mi]).Internal != null) ? ((PointerRef)meshes[mi]).Internal : meshes[mi];
                                    var uas = GetProp(mo, "UnlockAssets") as IList;
                                    if (uas != null && uas.Count > 0 && uas[0] is PointerRef && ((PointerRef)uas[0]).Type == PointerRefType.External) {
                                        string upath;
                                        if (fileGmap.TryGetValue(((PointerRef)uas[0]).External.FileGuid, out upath)) {
                                            if (MatchUnlockName(upath, wanted)) {
                                                hitIdx = mi;
                                                break;
                                            }
                                        }
                                    }
                                }
                                if (hitIdx >= 0) {
                                    // Pin slot deterministically to the chosen mesh (survives Tonga passing NULL or ov_default!)
                                    object chosenMesh = meshes[hitIdx];
                                    meshes.Clear();
                                    meshes.Add(chosenMesh);
                                    SetProp(so, "Default", 0);
                                    vdChanged = true;
                                    if (sname == "Paint") vdPaintMatched = true;
                                    appliedParts.Add(sname + "=" + wanted);
                                }
                            }
                        }
                        if (vdChanged) modifiedAssets[vde.Name] = vdEbx;
                    }
                }

                // 1b. Patch VeniceVehicleCustomizationAsset (VisualParts) -> locks Tonga random paint picker!
                if (!string.IsNullOrEmpty(skinTok) && custArr != null) {
                    foreach (var cpObj in custArr) {
                        string cp = Convert.ToString(cpObj ?? "");
                        if (string.IsNullOrEmpty(cp)) continue;
                        var ce = am.GetEbxEntry(cp);
                        if (ce == null) continue;
                        EbxAsset cEbx;
                        if (!modifiedAssets.TryGetValue(ce.Name, out cEbx)) cEbx = am.GetEbx(ce);
                        bool cChanged = false;
                        var vparts = GetProp(cEbx.RootObject, "VisualParts") as IList;
                        if (vparts != null) {
                            foreach (var vpObj in vparts) {
                                object po = (vpObj is PointerRef && ((PointerRef)vpObj).Internal != null) ? ((PointerRef)vpObj).Internal : vpObj;
                                if (po == null) continue;
                                var su = GetProp(po, "SelectableUnlocks") as IList;
                                if (su == null || su.Count == 0) continue;
                                int hitIdx = -1;
                                for (int ui = 0; ui < su.Count; ui++) {
                                    if (su[ui] is PointerRef && ((PointerRef)su[ui]).Type == PointerRefType.External) {
                                        string upath;
                                        if (fileGmap.TryGetValue(((PointerRef)su[ui]).External.FileGuid, out upath)) {
                                            if (MatchUnlockName(upath, skinTok)) {
                                                hitIdx = ui;
                                                break;
                                            }
                                        }
                                    }
                                }
                                if (hitIdx >= 0) {
                                    object chosenUnlock = su[hitIdx];
                                    su.Clear();
                                    su.Add(chosenUnlock);
                                    SetProp(po, "DefaultSelectionIndex", 0);
                                    cChanged = true;
                                    if (!vdPaintMatched) appliedParts.Add("VisualPaint=" + skinTok);
                                } else if (vdPaintMatched && su.Count > 1) {
                                    // Skin was pinned in VehicleDefinition.Paint; keep only default in VisualParts so Tonga won't pick a conflicting old paint
                                    object defUnlock = su[0];
                                    su.Clear();
                                    su.Add(defUnlock);
                                    SetProp(po, "DefaultSelectionIndex", 0);
                                    cChanged = true;
                                }
                            }
                        }
                        if (cChanged) modifiedAssets[ce.Name] = cEbx;
                    }
                }

                if (appliedParts.Count > 0) {
                    vehReports.Add(new Dictionary<string, object> {
                        { "vehicleId", vid },
                        { "label", vlabel },
                        { "applied", appliedParts }
                    });
                } else {
                    warnings.Add(vlabel + ": 未在游戏资产中匹配到所选外观/装饰");
                }
            }
        }

        // 2. Optional Underlying Vehicle Shell & Bomb Damage Multiplier (works on tank-vs-tank!)
        int vehShellsModified = 0;
        if (Math.Abs(vehShellMult - 1.0) > 0.001) {
            foreach (var e in am.EnumerateEbx()) {
                string n = e.Name.ToLowerInvariant();
                if (!n.StartsWith("gameplay/vehicles/common/weapondata/")) continue;
                if (n.Contains("curve") || n.EndsWith("_mesh") || n.Contains("/sound/") || n.Contains("camera")) continue;
                try {
                    EbxAsset ebx;
                    if (!modifiedAssets.TryGetValue(e.Name, out ebx)) ebx = am.GetEbx(e);
                    bool changed = false;
                    foreach (var obj in ebx.Objects) {
                        string tn = obj.GetType().Name;
                        if (tn == "BulletEntityData") {
                            float sd = Convert.ToSingle(GetProp(obj, "StartDamage") ?? 0f);
                            float ed = Convert.ToSingle(GetProp(obj, "EndDamage") ?? 0f);
                            if (sd > 0f) { SetProp(obj, "StartDamage", (float)Math.Max(1.0, Math.Min(2500.0, sd * vehShellMult))); changed = true; }
                            if (ed > 0f) { SetProp(obj, "EndDamage", (float)Math.Max(1.0, Math.Min(2500.0, ed * vehShellMult))); changed = true; }
                        } else if (tn == "BFExplosionEntityData" || tn == "ExplosionEntityData") {
                            float bd = Convert.ToSingle(GetProp(obj, "BlastDamage") ?? 0f);
                            if (bd > 0f) { SetProp(obj, "BlastDamage", (float)Math.Max(1.0, Math.Min(2500.0, bd * vehShellMult))); changed = true; }
                        }
                    }
                    if (changed) {
                        modifiedAssets[e.Name] = ebx;
                        vehShellsModified++;
                    }
                } catch {}
            }
        }

        // 3. Optional Underlying Infantry Bullet Damage Multiplier
        int infBulletsModified = 0;
        if (Math.Abs(infBulletMult - 1.0) > 0.001) {
            foreach (var e in am.EnumerateEbx()) {
                string n = e.Name.ToLowerInvariant();
                if (!n.StartsWith("gameplay/weapons/common/bullets/")) continue;
                if (n.Contains("curve")) continue;
                try {
                    EbxAsset ebx;
                    if (!modifiedAssets.TryGetValue(e.Name, out ebx)) ebx = am.GetEbx(e);
                    bool changed = false;
                    foreach (var obj in ebx.Objects) {
                        if (obj.GetType().Name == "BulletEntityData") {
                            float sd = Convert.ToSingle(GetProp(obj, "StartDamage") ?? 0f);
                            float ed = Convert.ToSingle(GetProp(obj, "EndDamage") ?? 0f);
                            if (sd > 0f) { SetProp(obj, "StartDamage", (float)Math.Max(1.0, Math.Min(2500.0, sd * infBulletMult))); changed = true; }
                            if (ed > 0f) { SetProp(obj, "EndDamage", (float)Math.Max(1.0, Math.Min(2500.0, ed * infBulletMult))); changed = true; }
                        }
                    }
                    if (changed) {
                        modifiedAssets[e.Name] = ebx;
                        infBulletsModified++;
                    }
                } catch {}
            }
        }

        if (modifiedAssets.Count == 0) {
            Console.WriteLine("RESULT_JSON:" + jss.Serialize(new Dictionary<string, object> {
                { "ok", false },
                { "error", "没有检测到需要打包的载具外观/车体装饰或底层数值改动（请先在「载具连队」为至少一辆载具选择涂装或车体/炮塔装饰，或调大载具炮弹倍率）。" }
            }));
            return;
        }

        // 4. Serialize, compress, verify round-trip, and pack into Frosty Mod v5 .fbmod!
        var blobs = new List<ModEbxBlob>();
        using (var sha = SHA1.Create()) {
            foreach (var kv in modifiedAssets.OrderBy(x => x.Key, StringComparer.OrdinalIgnoreCase)) {
                byte[] rawEbx = SerializeEbx(kv.Value);
                // Sanity round-trip verify with Frosty EbxReader before packing!
                using (var rms = new MemoryStream(rawEbx))
                using (var rdr = EbxReader.CreateReader(rms, fs, true)) {
                    var checkAsset = rdr.ReadAsset<EbxAsset>();
                    if (checkAsset == null || checkAsset.RootObject == null) {
                        throw new Exception("EBX round-trip validation failed for " + kv.Key);
                    }
                }
                byte[] comp = Utils.CompressFile(rawEbx);
                byte[] hash = sha.ComputeHash(comp);
                blobs.Add(new ModEbxBlob {
                    Name = kv.Key.ToLowerInvariant(),
                    Compressed = comp,
                    Sha1 = hash,
                    RawSize = rawEbx.Length
                });
            }
        }

        WriteFbmodV5(outFbmodPath, (int)fs.Head, title, author, "Gameplay", modVer, desc, blobs);
        long fileSize = new FileInfo(outFbmodPath).Length;

        Console.WriteLine("RESULT_JSON:" + jss.Serialize(new Dictionary<string, object> {
            { "ok", true },
            { "outPath", outFbmodPath },
            { "fileSize", fileSize },
            { "modifiedEbxCount", blobs.Count },
            { "vehiclesApplied", vehReports },
            { "vehShellsModified", vehShellsModified },
            { "infBulletsModified", infBulletsModified },
            { "warnings", warnings }
        }));
    }
}
'@

Add-Type -TypeDefinition $cs -ReferencedAssemblies "$fmmDir\FrostySdk.dll", "$fmmDir\FrostyHash.dll", "System.Web.Extensions"
[FbmodCompiler]::Run($gameDir, $SpecJson, $OutFbmod)
