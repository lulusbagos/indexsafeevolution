using System;
using System.Diagnostics;
using System.Linq;
using System.Security.Claims;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;

namespace Indexsafe.Api.Middleware
{
    /// <summary>
    /// Menampilkan seluruh transaksi HTTP secara real-time di CMD Backend
    /// beserta deteksi otomatis transaksi mencurigakan / berbahaya (SQLi, XSS, Path Traversal,
    /// Scanner/Recon, Brute-Force 429, Auth Failure 401/403, Error 5xx, dan Slow Query).
    /// Tetap aman OWASP: tidak pernah mencetak password, JWT token, atau stack trace mentah.
    /// </summary>
    public sealed class LiveTransactionMonitorMiddleware
    {
        private readonly RequestDelegate _next;
        private static readonly object _consoleLock = new();

        private static readonly Regex SqliRegex = new(
            @"(\bunion\b\s+\bselect\b|\bselect\b.+\bfrom\b|\bdrop\b\s+\btable\b|\bdelete\b\s+\bfrom\b|\binsert\b\s+\binto\b|\bexec(\s|\+)+(s|x)p\w+|\bwaitfor\b\s+\bdelay\b|('\s*or\s*'?\d+'?\s*=\s*'?\d+)|(--\s*$)|(/\*.*\*/))",
            RegexOptions.IgnoreCase | RegexOptions.Compiled);

        private static readonly Regex XssRegex = new(
            @"(<script\b|javascript:|onerror\s*=|onload\s*=|<iframe\b|document\.cookie)",
            RegexOptions.IgnoreCase | RegexOptions.Compiled);

        private static readonly Regex TraversalRegex = new(
            @"(\.\./|\.\.\\|%2e%2e|%252e%252e|/etc/passwd|win\.ini|boot\.ini|web\.config)",
            RegexOptions.IgnoreCase | RegexOptions.Compiled);

        private static readonly string[] ScannerPaths =
        {
            "/.env", "/.git", "/wp-admin", "/wp-login", "/wp-content", "/phpmyadmin",
            "/phpinfo", "/xmlrpc.php", "/actuator", "/.aws", "/config.php", "/shell.php",
            "/admin.php", "/cgi-bin"
        };

        private static readonly Regex SensitiveQueryRegex = new(
            @"(password|pwd|token|secret|apikey|api_key|auth)=[^&]*",
            RegexOptions.IgnoreCase | RegexOptions.Compiled);

        public LiveTransactionMonitorMiddleware(RequestDelegate next)
        {
            _next = next;
        }

        public static void PrintStartupBanner(int port, string envName)
        {
            lock (_consoleLock)
            {
                var prev = Console.ForegroundColor;
                Console.ForegroundColor = ConsoleColor.Cyan;
                Console.WriteLine("====================================================================================");
                Console.WriteLine($"  INDEXSAFE EVOLUTION API — LIVE TRANSACTION & SECURITY MONITOR ({envName.ToUpperInvariant()})");
                Console.WriteLine($"  Listening Port : {port}  |  Started : {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
                Console.WriteLine("  Legend         : [OK] Normal  [TX] Write  [WARN] 401/403/404  [ALERT/THREAT] Bahaya");
                Console.WriteLine("====================================================================================");
                Console.ForegroundColor = prev;
            }
        }

        public async Task InvokeAsync(HttpContext context)
        {
            var sw = Stopwatch.StartNew();
            var path = context.Request.Path.Value ?? "/";
            var rawQuery = context.Request.QueryString.Value ?? string.Empty;
            var decodedTarget = Uri.UnescapeDataString(path + rawQuery);
            var method = context.Request.Method;
            var ip = context.Request.Headers["X-Forwarded-For"].FirstOrDefault()?.Split(',')[0].Trim()
                     ?? context.Connection.RemoteIpAddress?.ToString()
                     ?? "unknown";

            string? threatTag = DetectThreat(path, decodedTarget);

            try
            {
                await _next(context);
            }
            catch
            {
                sw.Stop();
                WriteLine(
                    severity: "ERR",
                    tag: threatTag ?? "ERR:500",
                    color: ConsoleColor.Red,
                    statusCode: 500,
                    method: method,
                    path: FormatSafeTarget(path, rawQuery),
                    elapsedMs: sw.ElapsedMilliseconds,
                    ip: ip,
                    nik: GetNik(context),
                    extra: "UNHANDLED EXCEPTION");
                throw;
            }

            sw.Stop();
            var status = context.Response.StatusCode;
            var nik = GetNik(context);
            var safeTarget = FormatSafeTarget(path, rawQuery);

            // Abaikan aset statis rutin jika 200/304 & tidak ada ancaman agar CMD fokus ke transaksi API
            if (threatTag == null &&
                status < 400 &&
                !path.StartsWith("/api", StringComparison.OrdinalIgnoreCase) &&
                (path.EndsWith(".png", StringComparison.OrdinalIgnoreCase) ||
                 path.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase) ||
                 path.EndsWith(".jpeg", StringComparison.OrdinalIgnoreCase) ||
                 path.EndsWith(".css", StringComparison.OrdinalIgnoreCase) ||
                 path.EndsWith(".js", StringComparison.OrdinalIgnoreCase) ||
                 path.EndsWith(".ico", StringComparison.OrdinalIgnoreCase)))
            {
                return;
            }

            string tag;
            ConsoleColor color;
            string? extra = null;

            if (threatTag != null)
            {
                tag = threatTag;
                color = ConsoleColor.Red;
                extra = "TRANSAKSI BERBAHAYA TERDETEKSI";
            }
            else if (status == StatusCodes.Status429TooManyRequests)
            {
                tag = "ALERT:429";
                color = ConsoleColor.Red;
                extra = "RATE-LIMIT / BRUTE-FORCE";
            }
            else if (status >= 500)
            {
                tag = $"ERR:{status}";
                color = ConsoleColor.Red;
                extra = "SERVER ERROR";
            }
            else if (status == StatusCodes.Status401Unauthorized || status == StatusCodes.Status403Forbidden)
            {
                tag = status == 401 ? "WARN:401" : "WARN:403";
                color = ConsoleColor.Yellow;
                extra = status == 401 ? "AUTH DITOLAK" : "AKSES DILARANG";
            }
            else if (status >= 400)
            {
                tag = $"WARN:{status}";
                color = ConsoleColor.DarkYellow;
            }
            else if (sw.ElapsedMilliseconds >= 2000)
            {
                tag = "SLOW";
                color = ConsoleColor.Magenta;
                extra = "TRANSAKSI LAMBAT";
            }
            else if (method is "POST" or "PUT" or "DELETE" or "PATCH")
            {
                tag = "TX";
                color = ConsoleColor.Cyan;
            }
            else
            {
                tag = "OK";
                color = ConsoleColor.Green;
            }

            WriteLine(tag, tag, color, status, method, safeTarget, sw.ElapsedMilliseconds, ip, nik, extra);
        }

        private static string? DetectThreat(string path, string decodedTarget)
        {
            var lowerPath = path.ToLowerInvariant();
            foreach (var scan in ScannerPaths)
            {
                if (lowerPath.Contains(scan, StringComparison.Ordinal))
                    return "THREAT:SCAN";
            }

            if (TraversalRegex.IsMatch(decodedTarget))
                return "THREAT:PATH";

            if (SqliRegex.IsMatch(decodedTarget))
                return "THREAT:SQLI";

            if (XssRegex.IsMatch(decodedTarget))
                return "THREAT:XSS";

            return null;
        }

        private static string FormatSafeTarget(string path, string rawQuery)
        {
            if (string.IsNullOrEmpty(rawQuery)) return path;
            var masked = SensitiveQueryRegex.Replace(rawQuery, "$1=***");
            var full = path + masked;
            return full.Length > 95 ? full[..92] + "..." : full;
        }

        private static string GetNik(HttpContext ctx)
        {
            var user = ctx.User;
            if (user?.Identity?.IsAuthenticated != true) return "-";
            return user.FindFirst("nik")?.Value
                   ?? user.FindFirst(ClaimTypes.NameIdentifier)?.Value
                   ?? user.FindFirst("sub")?.Value
                   ?? "-";
        }

        private static void WriteLine(
            string severity,
            string tag,
            ConsoleColor color,
            int statusCode,
            string method,
            string path,
            long elapsedMs,
            string ip,
            string nik,
            string? extra)
        {
            var ts = DateTime.Now.ToString("HH:mm:ss");
            var line = $"[{ts}] [{tag,-11}] {statusCode,3} {method,-6} {path,-42} | {elapsedMs,5}ms | IP:{ip,-15} | NIK:{nik}"
                       + (string.IsNullOrEmpty(extra) ? "" : $" | !!! {extra}");

            lock (_consoleLock)
            {
                var prev = Console.ForegroundColor;
                Console.ForegroundColor = color;
                Console.WriteLine(line);
                Console.ForegroundColor = prev;
            }
        }
    }
}
