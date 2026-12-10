param(
    [Parameter(Mandatory=$true)][string]$InputImage,
    [Parameter(Mandatory=$true)][string]$OutputIco,
    [string]$OutputPng = "",
    [int]$Tolerance = 38
)

$code = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class FastIconBuilder
{
    public static void Build(string inputPath, string outputIco, string outputPng, int tol)
    {
        Bitmap bmp;
        using (var raw = Image.FromFile(inputPath))
        {
            bmp = new Bitmap(raw.Width, raw.Height, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp))
                g.DrawImage(raw, 0, 0, raw.Width, raw.Height);
        }

        int w = bmp.Width, h = bmp.Height;
        Color bg = bmp.GetPixel(0, 0);
        int bgR = bg.R, bgG = bg.G, bgB = bg.B;

        var rect = new Rectangle(0, 0, w, h);
        var bdata = bmp.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
        int stride = bdata.Stride;
        byte[] buf = new byte[stride * h];
        Marshal.Copy(bdata.Scan0, buf, 0, buf.Length);

        bool[] visited = new bool[w * h];
        int[] queue = new int[w * h];
        int qHead = 0, qTail = 0;
        int tol3 = tol * 3;

        Action<int, int> enqueue = (x, y) =>
        {
            int idx = y * w + x;
            if (visited[idx]) return;
            int off = y * stride + (x << 2);
            int dist = Math.Abs(buf[off + 2] - bgR) + Math.Abs(buf[off + 1] - bgG) + Math.Abs(buf[off] - bgB);
            if (dist <= tol3)
            {
                visited[idx] = true;
                queue[qTail++] = idx;
            }
        };

        for (int x = 0; x < w; x++) { enqueue(x, 0); enqueue(x, h - 1); }
        for (int y = 0; y < h; y++) { enqueue(0, y); enqueue(w - 1, y); }

        while (qHead < qTail)
        {
            int cur = queue[qHead++];
            int cx = cur % w;
            int cy = cur / w;
            buf[cy * stride + (cx << 2) + 3] = 0;
            if (cx > 0)     enqueue(cx - 1, cy);
            if (cx < w - 1) enqueue(cx + 1, cy);
            if (cy > 0)     enqueue(cx, cy - 1);
            if (cy < h - 1) enqueue(cx, cy + 1);
        }

        double featherMax = tol * 2.2;
        int minX = w, minY = h, maxX = 0, maxY = 0;
        for (int y = 0; y < h; y++)
        {
            int rowOff = y * stride;
            for (int x = 0; x < w; x++)
            {
                int off = rowOff + (x << 2);
                if (buf[off + 3] > 0)
                {
                    double dist = (Math.Abs(buf[off + 2] - bgR) + Math.Abs(buf[off + 1] - bgG) + Math.Abs(buf[off] - bgB)) / 3.0;
                    if (dist < featherMax)
                    {
                        int a = (int)Math.Min(255, Math.Max(0, (dist / featherMax) * 255.0));
                        buf[off + 3] = (byte)a;
                    }
                    if (buf[off + 3] > 16)
                    {
                        if (x < minX) minX = x;
                        if (y < minY) minY = y;
                        if (x > maxX) maxX = x;
                        if (y > maxY) maxY = y;
                    }
                }
            }
        }

        Marshal.Copy(buf, 0, bdata.Scan0, buf.Length);
        bmp.UnlockBits(bdata);

        if (maxX <= minX || maxY <= minY) { minX = 0; minY = 0; maxX = w - 1; maxY = h - 1; }
        int cropW = maxX - minX + 1;
        int cropH = maxY - minY + 1;
        int side = Math.Max(cropW, cropH);
        int pad = (int)Math.Round(side * 0.08);
        int canvas = side + pad * 2;

        using (var clean = new Bitmap(canvas, canvas, PixelFormat.Format32bppArgb))
        {
            using (var g = Graphics.FromImage(clean))
            {
                g.Clear(Color.Transparent);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.DrawImage(bmp,
                    new Rectangle((canvas - cropW) / 2, (canvas - cropH) / 2, cropW, cropH),
                    new Rectangle(minX, minY, cropW, cropH),
                    GraphicsUnit.Pixel);
            }
            bmp.Dispose();

            int[] sizes = new int[] { 16, 32, 48, 64, 128, 256 };
            var pngs = new List<byte[]>();
            foreach (int sz in sizes)
            {
                using (var frame = new Bitmap(sz, sz, PixelFormat.Format32bppArgb))
                {
                    using (var gf = Graphics.FromImage(frame))
                    {
                        gf.Clear(Color.Transparent);
                        gf.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        gf.SmoothingMode = SmoothingMode.HighQuality;
                        gf.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        gf.DrawImage(clean, 0, 0, sz, sz);
                    }
                    using (var ms = new MemoryStream())
                    {
                        frame.Save(ms, ImageFormat.Png);
                        byte[] bytes = ms.ToArray();
                        pngs.Add(bytes);
                        if (sz == 256 && !string.IsNullOrEmpty(outputPng))
                            File.WriteAllBytes(outputPng, bytes);
                    }
                }
            }

            using (var fs = File.Create(outputIco))
            using (var bw = new BinaryWriter(fs))
            {
                bw.Write((ushort)0);
                bw.Write((ushort)1);
                bw.Write((ushort)sizes.Length);
                int offset = 6 + 16 * sizes.Length;
                for (int i = 0; i < sizes.Length; i++)
                {
                    byte dim = sizes[i] >= 256 ? (byte)0 : (byte)sizes[i];
                    bw.Write(dim);
                    bw.Write(dim);
                    bw.Write((byte)0);
                    bw.Write((byte)0);
                    bw.Write((ushort)1);
                    bw.Write((ushort)32);
                    bw.Write((uint)pngs[i].Length);
                    bw.Write((uint)offset);
                    offset += pngs[i].Length;
                }
                foreach (var p in pngs) bw.Write(p);
            }
        }
    }
}
"@

Add-Type -TypeDefinition $code -ReferencedAssemblies System.Drawing
$inFull = (Resolve-Path $InputImage).Path
[FastIconBuilder]::Build($inFull, $OutputIco, $OutputPng, $Tolerance)
Write-Host "Generated transparent PNG ($OutputPng) and multi-size ICO ($OutputIco)"
