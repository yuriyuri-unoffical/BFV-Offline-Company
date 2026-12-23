# Read-only exporter for Battlefield V official Armory SoldierSetTexture preview PNGs
param(
    [string]$GameDir = '',
    [string]$FrostyDir = '',
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_CommonPaths.ps1')
$p = Get-BfvOfflineCompanyPaths -GameDir $GameDir -FrostyDir $FrostyDir
$fmmDir    = $p.FrostyDir
$gameDir   = $p.GameDir
$assetsDir = if ($OutDir) { Join-Path $OutDir 'assets' } else { $p.AssetsDir }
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
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using FrostySdk;
using FrostySdk.Ebx;
using FrostySdk.Managers;
using FrostySdk.Resources;

public static class SoldierSetTextureExporter {
    static void Unpack565(ushort c, out byte r, out byte g, out byte b) {
        r = (byte)(((c >> 11) & 31) * 255 / 31);
        g = (byte)(((c >> 5) & 63) * 255 / 63);
        b = (byte)((c & 31) * 255 / 31);
    }

    static byte[] DecodeBC1(byte[] src, int w, int h) {
        byte[] dst = new byte[w * h * 4];
        int bw = (w + 3) / 4, bh = (h + 3) / 4, pos = 0;
        for (int by = 0; by < bh; by++) {
            for (int bx = 0; bx < bw; bx++) {
                if (pos + 8 > src.Length) break;
                ushort c0 = BitConverter.ToUInt16(src, pos);
                ushort c1 = BitConverter.ToUInt16(src, pos + 2);
                uint bits = BitConverter.ToUInt32(src, pos + 4);
                byte[,] cols = new byte[4, 4];
                Unpack565(c0, out cols[0, 0], out cols[0, 1], out cols[0, 2]); cols[0, 3] = 255;
                Unpack565(c1, out cols[1, 0], out cols[1, 1], out cols[1, 2]); cols[1, 3] = 255;
                if (c0 > c1) {
                    for (int ch = 0; ch < 3; ch++) {
                        cols[2, ch] = (byte)((2 * cols[0, ch] + cols[1, ch]) / 3);
                        cols[3, ch] = (byte)((cols[0, ch] + 2 * cols[1, ch]) / 3);
                    }
                    cols[2, 3] = 255; cols[3, 3] = 255;
                } else {
                    for (int ch = 0; ch < 3; ch++) {
                        cols[2, ch] = (byte)((cols[0, ch] + cols[1, ch]) / 2);
                        cols[3, ch] = 0;
                    }
                    cols[2, 3] = 255; cols[3, 3] = 0;
                }
                for (int py = 0; py < 4; py++) {
                    int y = by * 4 + py; if (y >= h) continue;
                    for (int px = 0; px < 4; px++) {
                        int x = bx * 4 + px; if (x >= w) continue;
                        int ci = (int)((bits >> (2 * (py * 4 + px))) & 3);
                        int o = (y * w + x) * 4;
                        dst[o] = cols[ci, 2]; dst[o + 1] = cols[ci, 1]; dst[o + 2] = cols[ci, 0]; dst[o + 3] = cols[ci, 3];
                    }
                }
                pos += 8;
            }
        }
        return dst;
    }

    static byte[] DecodeBC3(byte[] src, int w, int h) {
        byte[] dst = new byte[w * h * 4];
        int bw = (w + 3) / 4, bh = (h + 3) / 4, pos = 0;
        for (int by = 0; by < bh; by++) {
            for (int bx = 0; bx < bw; bx++) {
                if (pos + 16 > src.Length) break;
                byte a0 = src[pos], a1 = src[pos + 1];
                byte[] alphas = new byte[8];
                alphas[0] = a0; alphas[1] = a1;
                if (a0 > a1) {
                    for (int k = 1; k <= 6; k++) alphas[k + 1] = (byte)(((7 - k) * a0 + k * a1) / 7);
                } else {
                    for (int k = 1; k <= 4; k++) alphas[k + 1] = (byte)(((5 - k) * a0 + k * a1) / 5);
                    alphas[6] = 0; alphas[7] = 255;
                }
                ulong abits = 0;
                for (int k = 0; k < 6; k++) abits |= ((ulong)src[pos + 2 + k]) << (8 * k);
                ushort c0 = BitConverter.ToUInt16(src, pos + 8);
                ushort c1 = BitConverter.ToUInt16(src, pos + 10);
                uint cbits = BitConverter.ToUInt32(src, pos + 12);
                byte[,] cols = new byte[4, 3];
                Unpack565(c0, out cols[0, 0], out cols[0, 1], out cols[0, 2]);
                Unpack565(c1, out cols[1, 0], out cols[1, 1], out cols[1, 2]);
                for (int ch = 0; ch < 3; ch++) {
                    cols[2, ch] = (byte)((2 * cols[0, ch] + cols[1, ch]) / 3);
                    cols[3, ch] = (byte)((cols[0, ch] + 2 * cols[1, ch]) / 3);
                }
                for (int py = 0; py < 4; py++) {
                    int y = by * 4 + py; if (y >= h) continue;
                    for (int px = 0; px < 4; px++) {
                        int x = bx * 4 + px; if (x >= w) continue;
                        int idx = py * 4 + px;
                        int ci = (int)((cbits >> (2 * idx)) & 3);
                        int ai = (int)((abits >> (3 * idx)) & 7);
                        int o = (y * w + x) * 4;
                        dst[o] = cols[ci, 2]; dst[o + 1] = cols[ci, 1]; dst[o + 2] = cols[ci, 0]; dst[o + 3] = alphas[ai];
                    }
                }
                pos += 16;
            }
        }
        return dst;
    }

    static byte[] DecodeRGBA(byte[] src, int w, int h) {
        byte[] dst = new byte[w * h * 4];
        int n = Math.Min(src.Length / 4, w * h);
        for (int i = 0; i < n; i++) {
            int o = i * 4;
            dst[o] = src[o + 2]; dst[o + 1] = src[o + 1]; dst[o + 2] = src[o]; dst[o + 3] = src[o + 3];
        }
        return dst;
    }

    public static void Run(string gameDir, string assetsDir) {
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

        // Also check if launch sets (patriot, gravedigger, aristocrat, hades, phantom, wolf) exist anywhere under ui/
        var launchHits = new List<string>();
        var targets = new List<EbxAssetEntry>();
        foreach (var e in am.EnumerateEbx()) {
            string en = (e.Name ?? "").ToLowerInvariant();
            if (en.Contains("soldiersettexture")) targets.Add(e);
            if (en.StartsWith("ui/") && (en.Contains("patriot") || en.Contains("gravedigger") || en.Contains("aristocrat") || en.Contains("hades") || en.Contains("unionjack") || en.Contains("thewolf")))
                launchHits.Add(en);
        }
        Console.WriteLine("Launch set UI hits (" + launchHits.Count + "): " + string.Join(", ", launchHits.Take(15)));

        int ok = 0, skip = 0;
        var fmts = new Dictionary<string, int>();
        foreach (var e in targets) {
            try {
                var root = am.GetEbx(e).RootObject;
                var rp = root.GetType().GetProperty("Resource");
                if (rp == null) { skip++; continue; }
                ulong rid = (ulong)(ResourceRef)rp.GetValue(root, null);
                var re = am.GetResEntry(rid);
                if (re == null) { skip++; continue; }
                var tex = am.GetResAs<Texture>(re);
                if (tex == null || tex.Data == null) { skip++; continue; }

                string fmt = tex.PixelFormat ?? "";
                if (!fmts.ContainsKey(fmt)) fmts[fmt] = 0;
                fmts[fmt]++;

                byte[] raw;
                using (var ms = new MemoryStream()) { tex.Data.CopyTo(ms); raw = ms.ToArray(); }
                byte[] bgra = null;
                if (fmt.StartsWith("BC1")) bgra = DecodeBC1(raw, tex.Width, tex.Height);
                else if (fmt.StartsWith("BC3")) bgra = DecodeBC3(raw, tex.Width, tex.Height);
                else if (fmt.StartsWith("R8G8B8A8")) bgra = DecodeRGBA(raw, tex.Width, tex.Height);
                else { Console.WriteLine("  UNSUPPORTED FMT: " + e.Name + " -> " + fmt); skip++; continue; }

                string rel = e.Name.ToLowerInvariant().Replace('\\', '/');
                if (rel.EndsWith(".png")) rel = rel.Substring(0, rel.Length - 4);
                string outFile = Path.Combine(assetsDir, rel.Replace('/', Path.DirectorySeparatorChar) + ".png");
                Directory.CreateDirectory(Path.GetDirectoryName(outFile));
                using (var bmp = new Bitmap(tex.Width, tex.Height, PixelFormat.Format32bppArgb)) {
                    var bd = bmp.LockBits(new Rectangle(0, 0, tex.Width, tex.Height), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                    Marshal.Copy(bgra, 0, bd.Scan0, bgra.Length);
                    bmp.UnlockBits(bd);
                    bmp.Save(outFile, ImageFormat.Png);
                }
                ok++;
            } catch (Exception ex) {
                Console.WriteLine("  ERR " + e.Name + ": " + ex.Message);
                skip++;
            }
        }
        Console.WriteLine("Exported " + ok + " / " + targets.Count + " SoldierSetTexture PNGs (skipped=" + skip + "). Formats: " + string.Join(", ", fmts.Select(kv => kv.Key + "=" + kv.Value)));
    }
}
'@

Add-Type -TypeDefinition $cs -ReferencedAssemblies @("$fmmDir\FrostyHash.dll", "$fmmDir\FrostySdk.dll", 'System.Drawing.dll')
[SoldierSetTextureExporter]::Run($gameDir, $assetsDir)
