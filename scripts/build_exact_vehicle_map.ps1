# Read-only official Battlefield V vehicle accessory exact-bridge & missing Pacific/Roster icon exporter
# Uses FrostySdk + bfv.cache. NEVER modifies game files or bfv.cache.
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
$bfvSdkAsm = [System.Reflection.Assembly]::LoadFrom("$fmmDir\Profiles\BFVSDK.dll")
$resolveHandler = [System.ResolveEventHandler]{
    param($s, $a)
    if ($a.Name -like 'EbxClasses*') { return $bfvSdkAsm }
    return $null
}
[System.AppDomain]::CurrentDomain.add_AssemblyResolve($resolveHandler)

$cs = @'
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

public static class BuildExactVehicleMapV2
{
    static object GetProp(object o, string n)
    {
        if (o == null) return null;
        var p = o.GetType().GetProperty(n, BindingFlags.Public | BindingFlags.Instance);
        return p != null ? p.GetValue(o, null) : null;
    }

    static string GetStr(object o, string n)
    {
        var v = GetProp(o, n);
        return v != null ? v.ToString() : "";
    }

    static uint GetSidHash(object obj, string propName)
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
        return h2 != null ? unchecked((uint)Convert.ToInt64(h2)) : 0;
    }

    static Dictionary<uint, string> DecodeFsChineseLoc(AssetManager am)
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
                if (c < 0x80) { sb.Append((char)c); i++; }
                else
                {
                    ushort v = (c < hist.Length) ? hist[c] : (ushort)0;
                    if (v < 0x80 && i + 1 < binBytes.Length && binBytes[i + 1] != 0)
                    {
                        byte c2 = binBytes[i + 1];
                        int ti = (v << 7) + (c2 & 0x7F);
                        if (ti >= 0 && ti < hist.Length && hist[ti] != 0) sb.Append((char)hist[ti]);
                        i += 2;
                    }
                    else
                    {
                        if (v != 0) sb.Append((char)v);
                        i++;
                    }
                }
            }
            if (sb.Length > 0 && !result.ContainsKey(hash)) result[hash] = sb.ToString();
        }
        return result;
    }

    static string ConvertFrostbiteSvg(byte[] buf)
    {
        if (buf == null || buf.Length < 12) return null;
        float w = BitConverter.ToSingle(buf, 0);
        float h = BitConverter.ToSingle(buf, 4);
        uint shapeCnt = BitConverter.ToUInt32(buf, 8);
        if (w <= 0 || h <= 0 || shapeCnt > 5000) return null;
        int off = 12;
        var inv = CultureInfo.InvariantCulture;
        var sb = new StringBuilder(2048);
        sb.AppendFormat(inv, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 {0:0.##} {1:0.##}\">\n", w, h);
        for (uint si = 0; si < shapeCnt; si++)
        {
            if (off + 77 > buf.Length) return null;
            byte fill = buf[off++];
            uint fillColor = BitConverter.ToUInt32(buf, off); off += 4;
            byte stroke = buf[off++];
            float opacity = BitConverter.ToSingle(buf, off); off += 4;
            float thickness = BitConverter.ToSingle(buf, off); off += 4;
            off += 40;
            byte visible = buf[off++];
            off += 16;
            uint pathCnt = BitConverter.ToUInt32(buf, off); off += 4;

            var d = new StringBuilder();
            for (uint pi = 0; pi < pathCnt; pi++)
            {
                if (off + 4 > buf.Length) return null;
                uint ptCnt = BitConverter.ToUInt32(buf, off); off += 4;
                if (off + (int)ptCnt * 8 + 17 > buf.Length) return null;
                for (uint k = 0; k < ptCnt; k++)
                {
                    float px = BitConverter.ToSingle(buf, off); off += 4;
                    float py = BitConverter.ToSingle(buf, off); off += 4;
                    d.AppendFormat(inv, "{0}{1:0.##} {2:0.##} ", (k == 0 ? "M" : "L"), px, py);
                }
                byte closed = buf[off++];
                if (closed != 0) d.Append("Z ");
                off += 16;
            }
            if (visible == 0 || d.Length == 0) continue;
            byte r = (byte)(fillColor & 0xFF);
            byte g = (byte)((fillColor >> 8) & 0xFF);
            byte b = (byte)((fillColor >> 16) & 0xFF);
            byte a = (byte)((fillColor >> 24) & 0xFF);
            string col = string.Format("#{0:X2}{1:X2}{2:X2}", r, g, b);
            double op = (a > 0 ? (a / 255.0) : 1.0) * (opacity > 0 && opacity <= 1.0 ? opacity : 1.0);
            if (fill != 0)
                sb.AppendFormat(inv, "  <path d=\"{0}\" fill=\"{1}\" fill-opacity=\"{2:0.###}\" fill-rule=\"evenodd\" />\n", d.ToString().Trim(), col, op);
            else if (stroke != 0)
                sb.AppendFormat(inv, "  <path d=\"{0}\" fill=\"none\" stroke=\"{1}\" stroke-width=\"{2:0.##}\" stroke-opacity=\"{3:0.###}\" />\n", d.ToString().Trim(), col, Math.Max(0.5f, thickness), op);
        }
        sb.Append("</svg>\n");
        return sb.ToString();
    }

    static void DecodeRgb565(ushort c, out byte r, out byte g, out byte b)
    {
        r = (byte)(((c >> 11) & 31) * 255 / 31);
        g = (byte)(((c >> 5) & 63) * 255 / 63);
        b = (byte)((c & 31) * 255 / 31);
    }

    static byte[] DecodeBC(byte[] data, int w, int h, bool isBc1)
    {
        byte[] bgra = new byte[w * h * 4];
        int bxCount = Math.Max(1, w / 4);
        int byCount = Math.Max(1, h / 4);
        int stride = isBc1 ? 8 : 16;
        int pos = 0;
        for (int by = 0; by < byCount; by++)
        {
            for (int bx = 0; bx < bxCount; bx++)
            {
                if (pos + stride > data.Length) return bgra;
                byte[] alphas = new byte[16];
                int cpos = pos;
                if (!isBc1)
                {
                    byte a0 = data[pos], a1 = data[pos + 1];
                    byte[] ap = new byte[8];
                    ap[0] = a0; ap[1] = a1;
                    if (a0 > a1) { for (int k = 1; k <= 6; k++) ap[k + 1] = (byte)(((7 - k) * a0 + k * a1) / 7); }
                    else { for (int k = 1; k <= 4; k++) ap[k + 1] = (byte)(((5 - k) * a0 + k * a1) / 5); ap[6] = 0; ap[7] = 255; }
                    ulong abits = 0;
                    for (int k = 0; k < 6; k++) abits |= ((ulong)data[pos + 2 + k]) << (8 * k);
                    for (int p = 0; p < 16; p++) alphas[p] = ap[(abits >> (p * 3)) & 7];
                    cpos = pos + 8;
                }
                else { for (int p = 0; p < 16; p++) alphas[p] = 255; }

                ushort c0 = BitConverter.ToUInt16(data, cpos);
                ushort c1 = BitConverter.ToUInt16(data, cpos + 2);
                uint cbits = BitConverter.ToUInt32(data, cpos + 4);
                byte[,] cp = new byte[4, 4];
                DecodeRgb565(c0, out cp[0, 2], out cp[0, 1], out cp[0, 0]); cp[0, 3] = 255;
                DecodeRgb565(c1, out cp[1, 2], out cp[1, 1], out cp[1, 0]); cp[1, 3] = 255;
                if (!isBc1 || c0 > c1)
                {
                    for (int ch = 0; ch < 3; ch++)
                    {
                        cp[2, ch] = (byte)((2 * cp[0, ch] + cp[1, ch]) / 3);
                        cp[3, ch] = (byte)((cp[0, ch] + 2 * cp[1, ch]) / 3);
                    }
                    cp[2, 3] = 255; cp[3, 3] = 255;
                }
                else
                {
                    for (int ch = 0; ch < 3; ch++) cp[2, ch] = (byte)((cp[0, ch] + cp[1, ch]) / 2);
                    cp[2, 3] = 255; cp[3, 3] = 0;
                }
                for (int py = 0; py < 4; py++)
                {
                    int y = by * 4 + py; if (y >= h) continue;
                    for (int px = 0; px < 4; px++)
                    {
                        int x = bx * 4 + px; if (x >= w) continue;
                        int idx = py * 4 + px;
                        int ci = (int)((cbits >> (idx * 2)) & 3);
                        int o = (y * w + x) * 4;
                        bgra[o] = cp[ci, 0];
                        bgra[o + 1] = cp[ci, 1];
                        bgra[o + 2] = cp[ci, 2];
                        bgra[o + 3] = isBc1 ? cp[ci, 3] : alphas[idx];
                    }
                }
                pos += stride;
            }
        }
        return bgra;
    }

    public static void Run(string gameDir, string outDir)
    {
        ProfilesLibrary.Initialize(new List<Profile>());
        ProfilesLibrary.Initialize("bfv");
        TypeLibrary.Initialize();
        var fs = new FileSystem(gameDir);
        foreach (var src in ProfilesLibrary.Sources) fs.AddSource(src.Path, src.SubDirs);
        fs.Initialize();
        var rm = new ResourceManager(fs);
        rm.Initialize();
        var am = new AssetManager(fs, rm);
        am.Initialize(false);

        var cn = DecodeFsChineseLoc(am);
        Console.WriteLine("[1/4] Decoded " + cn.Count + " zh-CN strings.");

        // 1. Index ALL vehicle accessory UI metadata by ItemIds (including DICE typo 'stukaaccesory' AND specialization tree metadata!)
        var itemIdToMeta = new Dictionary<uint, Dictionary<string, string>>();
        var stukaAccs = new List<Dictionary<string, string>>();
        int accTotal = 0;
        foreach (var e in am.EnumerateEbx())
        {
            string en = (e.Name ?? "").ToLowerInvariant();
            if (!en.Contains("ui/metadata/")) continue;
            if (!en.Contains("vehicle")) continue;
            try
            {
                var items = GetProp(am.GetEbx(e).RootObject, "Items") as IList;
                if (items == null) continue;
                string shortFile = en.Substring(en.LastIndexOf('/') + 1);
                bool isAccFile = shortFile.Contains("accessory") || shortFile.Contains("accesory") || shortFile.Contains("specialization") || shortFile.Contains("noseart") || shortFile.Contains("paint");
                if (!isAccFile) continue;

                foreach (var raw in items)
                {
                    object o = raw is PointerRef ? ((PointerRef)raw).Internal : raw;
                    if (o == null) continue;
                    string nameZh = "";
                    uint nh = GetSidHash(o, "NameSid");
                    if (nh != 0) cn.TryGetValue(nh, out nameZh);
                    string descZh = "";
                    uint dh = GetSidHash(o, "DescriptionSid");
                    if (dh != 0) cn.TryGetValue(dh, out descZh);
                    string img = GetStr(o, "ImagePath");
                    string tid = GetStr(o, "TelemetryId");
                    string cat = GetStr(o, "Category");
                    if (string.IsNullOrEmpty(nameZh) && string.IsNullOrEmpty(img)) continue;
                    accTotal++;

                    var meta = new Dictionary<string, string>
                    {
                        { "name", nameZh },
                        { "desc", descZh },
                        { "imagePath", img },
                        { "telemetryId", tid },
                        { "category", cat },
                        { "source", shortFile }
                    };

                    if (shortFile.Contains("stukaaccesory"))
                    {
                        stukaAccs.Add(meta);
                    }

                    var ids = GetProp(o, "ItemIds") as IList;
                    if (ids != null)
                    {
                        foreach (var iv in ids)
                        {
                            uint u = unchecked((uint)Convert.ToInt64(iv));
                            if (u == 0) continue;
                            Dictionary<string, string> prev;
                            // Prefer specific vehicle accessory file over generic specialization/noseart
                            if (!itemIdToMeta.TryGetValue(u, out prev)
                                || string.IsNullOrEmpty(prev["name"])
                                || (prev["source"].Contains("specialization") && !shortFile.Contains("specialization")))
                            {
                                itemIdToMeta[u] = meta;
                            }
                        }
                    }
                }
            }
            catch { }
        }
        Console.WriteLine("[2/4] Indexed vehicle accessory records=" + accTotal + ", unique ItemIds=" + itemIdToMeta.Count + ", stukaAccs=" + stukaAccs.Count);

        // 2. Scan ALL vehicle unlock EBX files -> match directly via UnlockAsset.Identifier == ItemIds[]!
        var exactByUnlock = new Dictionary<string, Dictionary<string, string>>(StringComparer.OrdinalIgnoreCase);
        int totalUnlocks = 0, exactHits = 0, withZh = 0;
        foreach (var e in am.EnumerateEbx())
        {
            string en = (e.Name ?? "").ToLowerInvariant();
            if (!en.StartsWith("gameplay/vehicles/common/unlocks/")) continue;
            if (en.Contains("statsid_unlock") || en.Contains("specializationtree")) continue;
            try
            {
                var ebx = am.GetEbx(e);
                var root = ebx.RootObject;
                string canon = GetStr(root, "Name");
                if (string.IsNullOrEmpty(canon)) canon = e.Name;
                string shortU = canon.Substring(canon.LastIndexOf('/') + 1);
                totalUnlocks++;

                var idObj = GetProp(root, "Identifier");
                uint ident = idObj != null ? unchecked((uint)Convert.ToInt64(idObj)) : 0;
                // Also check FNV1 of canonical Name (case-sensitive & lower), shortU, DebugUnlockId, FileGuid, RootGuid!
                string did = GetStr(root, "DebugUnlockId");
                uint[] candIds = new uint[] {
                    ident,
                    (uint)Frosty.Hash.Fnv1.HashString(canon),
                    (uint)Frosty.Hash.Fnv1.HashString(canon.ToLowerInvariant()),
                    (uint)Frosty.Hash.Fnv1.HashString(shortU),
                    (uint)Frosty.Hash.Fnv1.HashString(shortU.ToLowerInvariant()),
                    (uint)Frosty.Hash.Fnv1.HashString(did),
                    (uint)Frosty.Hash.Fnv1.HashString(did.ToLowerInvariant()),
                    (uint)Frosty.Hash.Fnv1a.HashString(canon.ToLowerInvariant()),
                    (uint)Frosty.Hash.Fnv1a.HashString(shortU.ToLowerInvariant()),
                    (uint)Frosty.Hash.Fnv1.HashString(ebx.FileGuid.ToString()),
                    (uint)Frosty.Hash.Fnv1.HashString(ebx.RootInstanceGuid.ToString()),
                };
                Dictionary<string, string> meta = null;
                foreach (uint cid in candIds)
                {
                    if (cid != 0 && itemIdToMeta.TryGetValue(cid, out meta))
                    {
                        exactHits++;
                        break;
                    }
                }
                if (meta != null)
                {
                    exactByUnlock[shortU] = new Dictionary<string, string>(meta);
                    if (!string.IsNullOrEmpty(meta["name"])) withZh++;
                }
            }
            catch { }
        }
        Console.WriteLine("[3/4] Scanned " + totalUnlocks + " vehicle unlocks -> EXACT Identifier hits=" + exactHits + " (with zh-CN=" + withZh + ")");

        // Print samples for Sherman, LVT, Greyhound, Puma, Stuka, BF109, Ju88!
        foreach (var kv in exactByUnlock.OrderBy(x => x.Key))
        {
            string kl = kv.Key.ToLowerInvariant();
            if (kl.Contains("sherman_wp_76") || kl.Contains("sherman_ms_") || kl.Contains("puma_wp_") || kl.Contains("stuka_wp_") || kl.Contains("bf109_wp_mk108") || kl.Contains("ju88_wp_bombs") || kl.Contains("sturmgeschutziv_eq_sminelauncher"))
            {
                Console.WriteLine("  EXACT: " + kv.Key + " -> " + kv.Value["name"] + " | tid=" + kv.Value["telemetryId"] + " | src=" + kv.Value["source"]);
            }
        }

        // 3. Export missing Pacific & Roster vehicle icons (handle BOTH SvgImage AND TextureAsset!)
        string assetsDir = Path.Combine(outDir, "assets");
        int exportedSvg = 0, exportedPng = 0;
        foreach (var e in am.EnumerateEbx())
        {
            string en = (e.Name ?? "").ToLowerInvariant();
            bool want = en.StartsWith("live/pacific/ui/images/metadata/vehicles/")
                || en == "ui/images/roster/icon_rosterchurchill_petard";
            if (!want) continue;
            try
            {
                var root = am.GetEbx(e).RootObject;
                string tname = root != null ? root.GetType().Name : "null";
                Console.WriteLine("  ICON EBX: " + e.Name + " -> type=" + tname);
                if (tname == "SvgImage")
                {
                    var resIdObj = GetProp(root, "Resource");
                    ulong resId = (resIdObj is ResourceRef) ? (ulong)(ResourceRef)resIdObj : Convert.ToUInt64(resIdObj);
                    byte[] raw;
                    using (var ms = new MemoryStream()) { am.GetRes(am.GetResEntry(resId)).CopyTo(ms); raw = ms.ToArray(); }
                    string svgTxt = ConvertFrostbiteSvg(raw);
                    if (!string.IsNullOrEmpty(svgTxt))
                    {
                        string outPath = Path.Combine(assetsDir, (en + ".svg").Replace('/', Path.DirectorySeparatorChar));
                        Directory.CreateDirectory(Path.GetDirectoryName(outPath));
                        File.WriteAllText(outPath, svgTxt, new UTF8Encoding(false));
                        exportedSvg++;
                    }
                }
                else if (tname == "TextureAsset")
                {
                    var resIdObj = GetProp(root, "Resource");
                    ulong resId = Convert.ToUInt64(resIdObj);
                    var tex = am.GetResAs<Texture>(am.GetResEntry(resId));
                    if (tex != null)
                    {
                        byte[] raw;
                        using (var ms = new MemoryStream()) { tex.Data.CopyTo(ms); raw = ms.ToArray(); }
                        string pf = tex.PixelFormat ?? "";
                        int w = tex.Width, h = tex.Height;
                        byte[] bgra = null;
                        if (pf.StartsWith("BC1")) bgra = DecodeBC(raw, w, h, true);
                        else if (pf.StartsWith("BC3")) bgra = DecodeBC(raw, w, h, false);
                        else if (pf.StartsWith("R8G8B8A8") && raw.Length >= w * h * 4)
                        {
                            bgra = new byte[w * h * 4];
                            for (int i = 0; i < w * h * 4; i += 4)
                            {
                                bgra[i] = raw[i + 2]; bgra[i + 1] = raw[i + 1]; bgra[i + 2] = raw[i]; bgra[i + 3] = raw[i + 3];
                            }
                        }
                        if (bgra != null)
                        {
                            string outPath = Path.Combine(assetsDir, (en + ".png").Replace('/', Path.DirectorySeparatorChar));
                            Directory.CreateDirectory(Path.GetDirectoryName(outPath));
                            using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb))
                            {
                                var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                                Marshal.Copy(bgra, 0, bd.Scan0, bgra.Length);
                                bmp.UnlockBits(bd);
                                bmp.Save(outPath, ImageFormat.Png);
                                exportedPng++;
                            }
                        }
                    }
                }
            }
            catch (Exception ex) { Console.WriteLine("  ICON ERR " + e.Name + ": " + ex.Message); }
        }
        Console.WriteLine("[4/4] Exported SVGs=" + exportedSvg + ", PNGs=" + exportedPng);

        var payload = new Dictionary<string, object>
        {
            { "exactByUnlock", exactByUnlock },
            { "stukaAccessories", stukaAccs }
        };
        var ser = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        string jsonPath = Path.Combine(outDir, "vehicle_exact_map.json");
        File.WriteAllText(jsonPath, ser.Serialize(payload), new UTF8Encoding(false));
        Console.WriteLine("[DONE] Wrote " + jsonPath);
    }
}
'@

Add-Type -TypeDefinition $cs -ReferencedAssemblies @("$fmmDir\FrostyHash.dll", "$fmmDir\FrostySdk.dll", 'System.Drawing.dll', 'System.Web.Extensions.dll')
[BuildExactVehicleMapV2]::Run($gameDir, $outDir)
