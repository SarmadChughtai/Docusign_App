using System;
using System.Drawing;
using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace DocuSign.Models
{
    public static class SecurityHelper
    {
       
        public static double CalculateImageSimilarity(byte[] imageA, byte[] imageB)
        {
            const int COMPARE_SIZE = 200;
            const int BRIGHTNESS_THRESHOLD = 150;
            const int TOLERANCE_PX = 3; 

            try
            {
                using (var msA = new MemoryStream(imageA))
                using (var msB = new MemoryStream(imageB))
                using (var rawA = Image.FromStream(msA))
                using (var rawB = Image.FromStream(msB))
                using (var bmpA = new Bitmap(rawA))
                using (var bmpB = new Bitmap(rawB))
                using (var normA = NormalizeInkImage(bmpA, COMPARE_SIZE, BRIGHTNESS_THRESHOLD))
                using (var normB = NormalizeInkImage(bmpB, COMPARE_SIZE, BRIGHTNESS_THRESHOLD))
                {
                    bool[,] maskA = ExtractInkMask(normA, BRIGHTNESS_THRESHOLD);
                    bool[,] maskB = ExtractInkMask(normB, BRIGHTNESS_THRESHOLD);
                    bool[,] maskADilated = DilateMask(maskA, COMPARE_SIZE, COMPARE_SIZE, TOLERANCE_PX);
                    bool[,] maskBDilated = DilateMask(maskB, COMPARE_SIZE, COMPARE_SIZE, TOLERANCE_PX);

                    int inkACount = 0, inkBCount = 0, aCoveredByB = 0, bCoveredByA = 0;

                    for (int y = 0; y < COMPARE_SIZE; y++)
                    {
                        for (int x = 0; x < COMPARE_SIZE; x++)
                        {
                            if (maskA[x, y])
                            {
                                inkACount++;
                                if (maskBDilated[x, y]) aCoveredByB++;
                            }
                            if (maskB[x, y])
                            {
                                inkBCount++;
                                if (maskADilated[x, y]) bCoveredByA++;
                            }
                        }
                    }

                    if (inkACount == 0 || inkBCount == 0) return 0;

                    double recallA = (double)aCoveredByB / inkACount; 
                    double recallB = (double)bCoveredByA / inkBCount; 

                    return Math.Min(recallA, recallB);
                }
            }
            catch
            {
                return 0;
            }
        }

        private static bool[,] ExtractInkMask(Bitmap bmp, int brightnessThreshold)
        {
            var mask = new bool[bmp.Width, bmp.Height];
            for (int y = 0; y < bmp.Height; y++)
            {
                for (int x = 0; x < bmp.Width; x++)
                {
                    var px = bmp.GetPixel(x, y);
                    double brightness = (px.R + px.G + px.B) / 3.0;
                    mask[x, y] = brightness < brightnessThreshold;
                }
            }
            return mask;
        }

        
        private static bool[,] DilateMask(bool[,] mask, int width, int height, int radius)
        {
            var result = new bool[width, height];
            for (int y = 0; y < height; y++)
            {
                for (int x = 0; x < width; x++)
                {
                    if (mask[x, y]) { result[x, y] = true; continue; }
                    bool found = false;
                    for (int dy = -radius; dy <= radius && !found; dy++)
                    {
                        int ny = y + dy;
                        if (ny < 0 || ny >= height) continue;
                        for (int dx = -radius; dx <= radius; dx++)
                        {
                            int nx = x + dx;
                            if (nx < 0 || nx >= width) continue;
                            if (mask[nx, ny]) { found = true; break; }
                        }
                    }
                    result[x, y] = found;
                }
            }
            return result;
        }

        
        private static Bitmap NormalizeInkImage(Bitmap source, int size, int brightnessThreshold)
        {
            int minX = source.Width, minY = source.Height, maxX = -1, maxY = -1;

            for (int y = 0; y < source.Height; y++)
            {
                for (int x = 0; x < source.Width; x++)
                {
                    var px = source.GetPixel(x, y);
                    double brightness = (px.R + px.G + px.B) / 3.0;
                    if (brightness < brightnessThreshold)
                    {
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }

            var outBmp = new Bitmap(size, size);
            using (var g = Graphics.FromImage(outBmp))
            {
                g.Clear(Color.White);
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;

                if (maxX < minX || maxY < minY)
                {
                    
                    minX = 0; minY = 0; maxX = source.Width - 1; maxY = source.Height - 1;
                }

                int inkW = maxX - minX + 1;
                int inkH = maxY - minY + 1;

                double scale = Math.Min((double)size / inkW, (double)size / inkH);
                int drawW = Math.Max(1, (int)Math.Round(inkW * scale));
                int drawH = Math.Max(1, (int)Math.Round(inkH * scale));
                int offsetX = (size - drawW) / 2;
                int offsetY = (size - drawH) / 2;

                var srcRect = new Rectangle(minX, minY, inkW, inkH);
                var destRect = new Rectangle(offsetX, offsetY, drawW, drawH);
                g.DrawImage(source, destRect, srcRect, GraphicsUnit.Pixel);
            }

            return outBmp;
        }

        public static string HashPassword(string Password)
        {
            using (SHA256 sha256 = SHA256.Create())
            {
                byte[] inputBytes = Encoding.UTF8.GetBytes(Password);
                byte[] hashBytes = sha256.ComputeHash(inputBytes);
                StringBuilder TextBuilder = new StringBuilder();

                for (int i = 0; i < hashBytes.Length; i++)
                {
                    TextBuilder.Append(hashBytes[i].ToString("x2"));
                }
                return TextBuilder.ToString();
            }
        }
        public static string CalculateMD5Hash(byte[] fileBytes)
        {
            if (fileBytes == null || fileBytes.Length == 0) return string.Empty;

            using (MD5 md5 = MD5.Create())
            {
                byte[] hashBytes = md5.ComputeHash(fileBytes);
                StringBuilder sb = new StringBuilder();
                for (int i = 0; i < hashBytes.Length; i++)
                {
                    sb.Append(hashBytes[i].ToString("x2"));
                }
                return sb.ToString();
            }
        }
        public static byte[] ConvertBase64ToBytes(string base64String)
        {
            if (string.IsNullOrEmpty(base64String)) return null;
            try
            {
                if (base64String.Contains(","))
                {
                    base64String = base64String.Split(',')[1];
                }
                return Convert.FromBase64String(base64String);
            }
            catch
            {
                return null;
            }
        }
    }
}