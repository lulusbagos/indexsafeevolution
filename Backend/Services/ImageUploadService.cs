using System;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using SkiaSharp;

namespace Indexsafe.Api.Services
{
    public class ImageUploadService
    {
        private readonly string _basePath;
        private readonly SyncMonitorService _monitor;
        private readonly IConfiguration _config;

        public ImageUploadService(IWebHostEnvironment env, IConfiguration config, SyncMonitorService monitor)
        {
            _config = config;
            _monitor = monitor;
            var configuredPath = config["UploadSettings:StoragePath"];
            if (!string.IsNullOrEmpty(configuredPath) && Directory.Exists(Path.GetPathRoot(configuredPath)))
            {
                _basePath = configuredPath;
            }
            else if (Directory.Exists(@"C:\MinePermitFiles\MBS"))
            {
                _basePath = @"C:\MinePermitFiles\MBS";
            }
            else
            {
                _basePath = Path.Combine(env.ContentRootPath, "wwwroot", "uploads");
            }

            if (!Directory.Exists(_basePath))
            {
                Directory.CreateDirectory(_basePath);
            }
        }

        public string BasePath => _basePath;

        private static readonly HashSet<string> AllowedImageExtensions = new(StringComparer.OrdinalIgnoreCase)
        {
            ".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"
        };

        private static readonly HashSet<string> AllowedUploadExtensions = new(StringComparer.OrdinalIgnoreCase)
        {
            ".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif",
            ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".csv"
        };

        private const long MaxImageBytes = 5 * 1024 * 1024;   // 5 MB
        private const long MaxDocBytes = 10 * 1024 * 1024;    // 10 MB

        public static bool IsPathContained(string baseDir, string targetPath)
        {
            var fullBase = Path.GetFullPath(baseDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
            var fullTarget = Path.GetFullPath(targetPath);
            return fullTarget.StartsWith(fullBase, StringComparison.OrdinalIgnoreCase);
        }

        public async Task<string?> UploadAndCompressImageAsync(IFormFile? file, string category, string prefix = "")
        {
            if (file == null || file.Length == 0) return null;

            // Security: Sanitize category and prefix against directory traversal (CWE-22)
            category = System.Text.RegularExpressions.Regex.Replace(category ?? "general", @"[^a-zA-Z0-9_\-]", "");
            if (string.IsNullOrWhiteSpace(category)) category = "general";

            prefix = System.Text.RegularExpressions.Regex.Replace(prefix ?? "", @"[^a-zA-Z0-9_\-]", "");

            // Security: Enforce strict whitelist on uploaded file extensions (CWE-434)
            var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (!AllowedUploadExtensions.Contains(extension))
            {
                return null;
            }

            bool isImage = AllowedImageExtensions.Contains(extension);
            long maxAllowedBytes = isImage ? MaxImageBytes : MaxDocBytes;
            if (file.Length > maxAllowedBytes)
            {
                return null;
            }

            var sw = Stopwatch.StartNew();
            long originalSizeKb = file.Length / 1024;
            long compressedSizeKb = originalSizeKb;

            var monthFolder = DateTime.Now.ToString("yyyy-MM");
            var uploadsFolder = Path.Combine(_basePath, category, monthFolder);
            if (!IsPathContained(_basePath, uploadsFolder))
            {
                return null;
            }

            if (!Directory.Exists(uploadsFolder))
            {
                Directory.CreateDirectory(uploadsFolder);
            }

            var uniqueFileName = (string.IsNullOrEmpty(prefix) ? "" : prefix + "_") + Guid.NewGuid().ToString("N")[..12];
            string savedUrl;

            if (isImage)
            {
                uniqueFileName += ".jpg";
                var filePath = Path.Combine(uploadsFolder, uniqueFileName);
                if (!IsPathContained(uploadsFolder, filePath)) return null;

                try
                {
                    using var stream = file.OpenReadStream();
                    using var original = SKBitmap.Decode(stream);
                    if (original == null || original.Width <= 0 || original.Height <= 0)
                    {
                        return null;
                    }

                    const int maxDimension = 1600;
                    SKBitmap targetBitmap = original;
                    bool resized = false;
                    if (original.Width > maxDimension || original.Height > maxDimension)
                    {
                        float scale = Math.Min((float)maxDimension / original.Width, (float)maxDimension / original.Height);
                        int newW = Math.Max(1, (int)Math.Round(original.Width * scale));
                        int newH = Math.Max(1, (int)Math.Round(original.Height * scale));
                        var resizedBmp = original.Resize(new SKImageInfo(newW, newH), SKSamplingOptions.Default);
                        if (resizedBmp != null)
                        {
                            targetBitmap = resizedBmp;
                            resized = true;
                        }
                    }

                    try
                    {
                        using var skImage = SKImage.FromBitmap(targetBitmap);
                        using var encoded = skImage.Encode(SKEncodedImageFormat.Jpeg, 80);
                        if (encoded == null) return null;
                        await using var fs = new FileStream(filePath, FileMode.Create);
                        encoded.SaveTo(fs);
                    }
                    finally
                    {
                        if (resized) targetBitmap.Dispose();
                    }

                    var fi = new FileInfo(filePath);
                    compressedSizeKb = fi.Exists ? fi.Length / 1024 : originalSizeKb;
                }
                catch (Exception)
                {
                    // Security: If file claims to be an image but fails decoding, reject it to prevent disguised malware/trojans
                    return null;
                }
            }
            else
            {
                uniqueFileName += extension;
                var filePath = Path.Combine(uploadsFolder, uniqueFileName);
                if (!IsPathContained(uploadsFolder, filePath)) return null;
                using (var fileStream = new FileStream(filePath, FileMode.Create))
                {
                    await file.CopyToAsync(fileStream);
                }
                compressedSizeKb = originalSizeKb;
            }

            savedUrl = $"/uploads/{category}/{monthFolder}/{uniqueFileName}";

            // These are Windows deployment paths. On macOS/Linux they must not
            // be created as literal directories (for example "D:\\...") in
            // the source tree, because that also breaks MSBuild file globs.
            if (OperatingSystem.IsWindows())
            {
                try
                {
                    var sourceFile = Path.Combine(uploadsFolder, uniqueFileName);
                    if (File.Exists(sourceFile))
                    {
                        // 1. If profiles category, ensure copies in C:\MinePermitFiles\MBS\profiles directly as well
                        if (string.Equals(category, "profiles", StringComparison.OrdinalIgnoreCase))
                        {
                            var profilesRoot = Path.Combine(_basePath, "profiles");
                            if (!Directory.Exists(profilesRoot)) Directory.CreateDirectory(profilesRoot);

                            var directProfilesFile = Path.Combine(profilesRoot, uniqueFileName);
                            File.Copy(sourceFile, directProfilesFile, true);

                            if (!string.IsNullOrEmpty(prefix))
                            {
                                var nikProfilesFile = Path.Combine(profilesRoot, $"{prefix}.jpg");
                                File.Copy(sourceFile, nikProfilesFile, true);
                            }
                        }

                        // 2. Cross-compatibility between Mobile "coaching" and Web MBS "CoachingKegiatan"
                        if (string.Equals(category, "coaching", StringComparison.OrdinalIgnoreCase))
                        {
                            var coachingKegiatanFolder = Path.Combine(_basePath, "CoachingKegiatan", monthFolder);
                            if (!Directory.Exists(coachingKegiatanFolder)) Directory.CreateDirectory(coachingKegiatanFolder);
                            File.Copy(sourceFile, Path.Combine(coachingKegiatanFolder, uniqueFileName), true);
                        }
                        else if (string.Equals(category, "CoachingKegiatan", StringComparison.OrdinalIgnoreCase))
                        {
                            var coachingFolder = Path.Combine(_basePath, "coaching", monthFolder);
                            if (!Directory.Exists(coachingFolder)) Directory.CreateDirectory(coachingFolder);
                            File.Copy(sourceFile, Path.Combine(coachingFolder, uniqueFileName), true);
                        }

                        // 3. Optional mirror to custom MBS_SAP web path (ONLY if explicitly configured and directory exists)
                        var mbsRoot = _config["UploadSettings:MbsWebUploadsPath"];
                        if (!string.IsNullOrWhiteSpace(mbsRoot) && Directory.Exists(mbsRoot))
                        {
                            var mbsCategoryFolder = Path.Combine(mbsRoot, category, monthFolder);
                            if (!Directory.Exists(mbsCategoryFolder)) Directory.CreateDirectory(mbsCategoryFolder);
                            File.Copy(sourceFile, Path.Combine(mbsCategoryFolder, uniqueFileName), true);

                            if (string.Equals(category, "profiles", StringComparison.OrdinalIgnoreCase))
                            {
                                var mbsDirectProfiles = Path.Combine(mbsRoot, "profiles");
                                if (!Directory.Exists(mbsDirectProfiles)) Directory.CreateDirectory(mbsDirectProfiles);
                                File.Copy(sourceFile, Path.Combine(mbsDirectProfiles, uniqueFileName), true);
                                if (!string.IsNullOrEmpty(prefix))
                                {
                                    File.Copy(sourceFile, Path.Combine(mbsDirectProfiles, $"{prefix}.jpg"), true);
                                }
                            }
                        }
                    }
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"[ImageUploadService] Post-upload sync warning: {ex.Message}");
                }
            }

            sw.Stop();

            _monitor.RecordUpload(new UploadEvent
            {
                FileName = file.FileName,
                Category = category,
                OriginalSizeKb = Math.Max(1, originalSizeKb),
                CompressedSizeKb = Math.Max(1, compressedSizeKb),
                SavedUrl = savedUrl,
                Timestamp = DateTime.Now,
                DurationMs = sw.ElapsedMilliseconds,
                Status = "Compressed & Stored"
            });

            return savedUrl;
        }

        public async Task<string?> SaveBase64ImageAsync(string? base64Data, string category, string prefix = "")
        {
            if (string.IsNullOrWhiteSpace(base64Data)) return null;

            try
            {
                var cleanBase64 = base64Data;
                if (base64Data.Contains(","))
                {
                    cleanBase64 = base64Data[(base64Data.IndexOf(",") + 1)..];
                }

                var bytes = Convert.FromBase64String(cleanBase64);
                if (bytes.Length == 0) return null;

                var monthFolder = DateTime.Now.ToString("yyyy-MM");
                var uploadsFolder = Path.Combine(_basePath, category, monthFolder);

                if (!Directory.Exists(uploadsFolder))
                {
                    Directory.CreateDirectory(uploadsFolder);
                }

                var uniqueFileName = (string.IsNullOrEmpty(prefix) ? "" : prefix + "_") + Guid.NewGuid().ToString("N")[..12] + ".jpg";
                var filePath = Path.Combine(uploadsFolder, uniqueFileName);
                if (!IsPathContained(uploadsFolder, filePath)) return null;

                using (var original = SKBitmap.Decode(bytes))
                {
                    if (original == null || original.Width <= 0 || original.Height <= 0) return null;
                    const int maxDimension = 1600;
                    SKBitmap targetBitmap = original;
                    bool resized = false;
                    if (original.Width > maxDimension || original.Height > maxDimension)
                    {
                        float scale = Math.Min((float)maxDimension / original.Width, (float)maxDimension / original.Height);
                        int newW = Math.Max(1, (int)Math.Round(original.Width * scale));
                        int newH = Math.Max(1, (int)Math.Round(original.Height * scale));
                        var resizedBmp = original.Resize(new SKImageInfo(newW, newH), SKSamplingOptions.Default);
                        if (resizedBmp != null)
                        {
                            targetBitmap = resizedBmp;
                            resized = true;
                        }
                    }

                    try
                    {
                        using var skImage = SKImage.FromBitmap(targetBitmap);
                        using var encoded = skImage.Encode(SKEncodedImageFormat.Jpeg, 80);
                        if (encoded == null) return null;
                        await using var fs = new FileStream(filePath, FileMode.Create);
                        encoded.SaveTo(fs);
                    }
                    finally
                    {
                        if (resized) targetBitmap.Dispose();
                    }
                }

                var savedUrl = $"/uploads/{category}/{monthFolder}/{uniqueFileName}";
                return savedUrl;
            }
            catch
            {
                return null;
            }
        }

        /// <summary>
        /// Khusus Banner Informasi & Berita Keselamatan Mobile:
        /// Otomatis memformat & memotong (crop) gambar dengan rasio 16:9 (1280x720) centered,
        /// agar tampilan di banner carousel & kartu mobile selalu presisi, proporsional, dan tidak terdistorsi.
        /// </summary>
        public async Task<string?> UploadBannerImageAsync(IFormFile? file, string prefix = "bnr")
        {
            if (file == null || file.Length == 0 || file.Length > MaxImageBytes) return null;

            prefix = System.Text.RegularExpressions.Regex.Replace(prefix ?? "bnr", @"[^a-zA-Z0-9_\-]", "");
            if (string.IsNullOrWhiteSpace(prefix)) prefix = "bnr";

            var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (!AllowedImageExtensions.Contains(extension)) return null;

            var monthFolder = DateTime.Now.ToString("yyyy-MM");
            var uploadsFolder = Path.Combine(_basePath, "banners", monthFolder);

            if (!Directory.Exists(uploadsFolder))
            {
                Directory.CreateDirectory(uploadsFolder);
            }

            var uniqueFileName = $"{prefix}_{DateTime.Now:yyyyMMdd_HHmmss}_{Guid.NewGuid():N}.jpg";
            var filePath = Path.Combine(uploadsFolder, uniqueFileName);
            if (!IsPathContained(uploadsFolder, filePath)) return null;

            try
            {
                using var stream = file.OpenReadStream();
                using var original = SKBitmap.Decode(stream);
                if (original == null || original.Width <= 0 || original.Height <= 0) return null;

                const int targetW = 1280;
                const int targetH = 720;
                float scale = Math.Max((float)targetW / original.Width, (float)targetH / original.Height);
                int scaledW = Math.Max(targetW, (int)Math.Round(original.Width * scale));
                int scaledH = Math.Max(targetH, (int)Math.Round(original.Height * scale));

                using var scaled = original.Resize(new SKImageInfo(scaledW, scaledH), SKSamplingOptions.Default);
                if (scaled == null) return null;

                int left = Math.Max(0, (scaledW - targetW) / 2);
                int top = Math.Max(0, (scaledH - targetH) / 2);
                using var cropped = new SKBitmap(targetW, targetH);
                using (var canvas = new SKCanvas(cropped))
                using (var scaledImage = SKImage.FromBitmap(scaled))
                {
                    canvas.DrawImage(scaledImage, new SKRect(left, top, left + targetW, top + targetH), new SKRect(0, 0, targetW, targetH), SKSamplingOptions.Default);
                }

                using var skImage = SKImage.FromBitmap(cropped);
                using var encoded = skImage.Encode(SKEncodedImageFormat.Jpeg, 85);
                if (encoded == null) return null;
                await using var fs = new FileStream(filePath, FileMode.Create);
                encoded.SaveTo(fs);
            }
            catch (Exception)
            {
                return null;
            }

            return $"/uploads/banners/{monthFolder}/{uniqueFileName}";
        }
    }
}
