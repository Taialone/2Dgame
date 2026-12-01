param(
    [Parameter(Mandatory=$true)][string]$SrcPath,
    [Parameter(Mandatory=$true)][string]$DstPath,
    [int]$Tolerance = 52
)

Add-Type -AssemblyName System.Drawing
$code = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public class SkillOuterCleaner {
    public static void CleanNoCrop(string srcPath, string dstPath, int maxDist) {
        using (var src = new Bitmap(srcPath))
        using (var bmp = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(bmp)) {
                g.DrawImage(src, 0, 0, src.Width, src.Height);
            }
            int nw = bmp.Width, nh = bmp.Height;
            var rect = new Rectangle(0, 0, nw, nh);
            var data = bmp.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            int stride = data.Stride;
            byte[] buf = new byte[stride * nh];
            Marshal.Copy(data.Scan0, buf, 0, buf.Length);

            int refB = buf[0], refG = buf[1], refR = buf[2];
            int maxDistSq = maxDist * maxDist;

            bool[] visited = new bool[nw * nh];
            Queue<int> q = new Queue<int>();
            for (int x = 0; x < nw; x++) {
                int s1 = x, s2 = (nh - 1) * nw + x;
                if (!visited[s1]) { visited[s1] = true; q.Enqueue(s1); }
                if (!visited[s2]) { visited[s2] = true; q.Enqueue(s2); }
            }
            for (int y = 0; y < nh; y++) {
                int s1 = y * nw, s2 = y * nw + (nw - 1);
                if (!visited[s1]) { visited[s1] = true; q.Enqueue(s1); }
                if (!visited[s2]) { visited[s2] = true; q.Enqueue(s2); }
            }

            int[] dx = new int[] { 1, -1, 0, 0 };
            int[] dy = new int[] { 0, 0, 1, -1 };

            while (q.Count > 0) {
                int idx = q.Dequeue();
                int x = idx % nw, y = idx / nw;
                int off = y * stride + x * 4;
                int b = buf[off], g = buf[off + 1], r = buf[off + 2];
                int dr = r - refR, dg = g - refG, db = b - refB;
                if (dr * dr + dg * dg + db * db <= maxDistSq) {
                    buf[off] = 0; buf[off + 1] = 0; buf[off + 2] = 0; buf[off + 3] = 0;
                    for (int k = 0; k < 4; k++) {
                        int nx = x + dx[k], ny = y + dy[k];
                        if (nx >= 0 && nx < nw && ny >= 0 && ny < nh) {
                            int nidx = ny * nw + nx;
                            if (!visited[nidx]) { visited[nidx] = true; q.Enqueue(nidx); }
                        }
                    }
                }
            }

            Marshal.Copy(buf, 0, data.Scan0, buf.Length);
            bmp.UnlockBits(data);
            bmp.Save(dstPath, ImageFormat.Png);
            Console.WriteLine("Saved " + dstPath + " (" + nw + "x" + nh + ")");
        }
    }
}
"@
Add-Type -TypeDefinition $code -ReferencedAssemblies System.Drawing
[SkillOuterCleaner]::CleanNoCrop($SrcPath, $DstPath, $Tolerance)
