using System.Text;
using System.Text.Json;
using Indexsafe.Api.Data;
using Indexsafe.Api.Models;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Indexsafe.Api.Services
{
    public class SlopeStabilityReminderService : BackgroundService
    {
        private readonly IServiceScopeFactory _scopeFactory;
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly IConfiguration _config;
        private readonly ILogger<SlopeStabilityReminderService> _logger;

        private const string Display5Url = "https://mbssap.indexim.id/Display/GetDisplay5Data";

        public SlopeStabilityReminderService(
            IServiceScopeFactory scopeFactory,
            IHttpClientFactory httpClientFactory,
            IConfiguration config,
            ILogger<SlopeStabilityReminderService> logger)
        {
            _scopeFactory = scopeFactory;
            _httpClientFactory = httpClientFactory;
            _config = config;
            _logger = logger;
        }

        protected override async Task ExecuteAsync(CancellationToken stoppingToken)
        {
            // Tunggu 20 detik setelah startup agar DB siap
            try { await Task.Delay(TimeSpan.FromSeconds(20), stoppingToken); }
            catch (OperationCanceledException) { return; }

            while (!stoppingToken.IsCancellationRequested)
            {
                try
                {
                    await Send24HourRemindersAsync(force: false, stoppingToken);
                }
                catch (Exception ex)
                {
                    _logger.LogError(ex, "[SlopeStabilityReminder] Error during 24h reminder cycle");
                }

                try { await Task.Delay(TimeSpan.FromHours(24), stoppingToken); }
                catch (OperationCanceledException) { break; }
            }
        }

        public async Task<(int recipientsNotified, int fcmAttempted, string summary)> Send24HourRemindersAsync(
            bool force = false,
            CancellationToken ct = default)
        {
            var connStr = _config.GetConnectionString("DefaultConnection") ?? "";
            if (string.IsNullOrWhiteSpace(connStr))
                return (0, 0, "Connection string kosong");

            // 1. Ambil daftar NIK user yang memiliki akses menu Slope Stability Radar (XMINE_SLOPE_RADAR atau XMINE_ALL)
            var authorizedNiks = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            await using (var conn = new SqlConnection(connStr))
            {
                await conn.OpenAsync(ct);
                const string sql = @"
                    IF OBJECT_ID('dbo.tbl_m_menu_akses', 'U') IS NOT NULL
                    BEGIN
                        SELECT DISTINCT LTRIM(RTRIM(nik)) AS nik
                        FROM dbo.tbl_m_menu_akses WITH (NOLOCK)
                        WHERE is_active = 1
                          AND UPPER(LTRIM(RTRIM(menu_code))) IN ('XMINE_SLOPE_RADAR', 'XMINE_ALL')
                          AND ISNULL(LTRIM(RTRIM(nik)), '') <> '';
                    END
                    IF OBJECT_ID('dbo.vw_karyawan', 'V') IS NOT NULL AND OBJECT_ID('dbo.vw_departemen', 'V') IS NOT NULL
                    BEGIN
                        SELECT DISTINCT LTRIM(RTRIM(k.no_nik)) AS nik
                        FROM dbo.vw_karyawan k WITH (NOLOCK)
                        JOIN dbo.vw_departemen d WITH (NOLOCK) ON k.id_departemen = d.departemen_id
                        WHERE k.status_aktif = 1
                          AND ISNULL(LTRIM(RTRIM(k.no_nik)), '') <> ''
                          AND UPPER(LTRIM(RTRIM(d.nama_departemen))) IN (
                              'OCCUPATIONAL, HEALTH & SAFETY',
                              'MINING PRODUCTION',
                              'GEOTECHNICAL, HYDROLOGY & PIT PROJECT DEVELOPMENT',
                              'MINING ENGINEERING SOUTH',
                              'COAL CHAIN MANAGEMENT',
                              'MINING SURVEYOR',
                              'SITE MANAGEMENT'
                          );
                    END";
                await using var cmd = new SqlCommand(sql, conn);
                await using var reader = await cmd.ExecuteReaderAsync(ct);
                do
                {
                    while (await reader.ReadAsync(ct))
                    {
                        var nik = reader.GetString(0).Trim();
                        if (!string.IsNullOrEmpty(nik)) authorizedNiks.Add(nik);
                    }
                } while (await reader.NextResultAsync(ct));
            }

            if (authorizedNiks.Count == 0)
                return (0, 0, "Tidak ada user dengan akses XMINE_SLOPE_RADAR");

            // 2. Ambil ringkasan kondisi Display 5 terbaru
            string overallStatus = "MONITORING";
            int totalDevices = 0;
            int totalSensors = 0;
            int criticalCount = 0;
            int warningCount = 0;
            try
            {
                var client = _httpClientFactory.CreateClient();
                client.Timeout = TimeSpan.FromSeconds(12);
                var json = await client.GetStringAsync(Display5Url, ct);
                using var doc = JsonDocument.Parse(json);
                if (doc.RootElement.TryGetProperty("summary", out var sumEl) && sumEl.ValueKind == JsonValueKind.Object)
                {
                    overallStatus = sumEl.TryGetProperty("overallStatus", out var st) ? (st.GetString() ?? "MONITORING") : "MONITORING";
                    totalDevices = sumEl.TryGetProperty("totalDevices", out var td) && td.TryGetInt32(out var v1) ? v1 : 0;
                    totalSensors = sumEl.TryGetProperty("totalSensors", out var ts) && ts.TryGetInt32(out var v2) ? v2 : 0;
                    criticalCount = sumEl.TryGetProperty("criticalCount", out var cc) && cc.TryGetInt32(out var v3) ? v3 : 0;
                    warningCount = sumEl.TryGetProperty("warningCount", out var wc) && wc.TryGetInt32(out var v4) ? v4 : 0;
                }
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "[SlopeStabilityReminder] Gagal mengambil Display 5 summary, gunakan pesan default.");
            }

            string title = criticalCount > 0
                ? $"[CRITICAL] Pengingat 24 Jam Slope Stability Radar"
                : "Pengingat 24 Jam Slope Stability Radar";
            string message = totalDevices > 0
                ? $"Status Lereng: {overallStatus} • {totalDevices} Unit ({totalSensors} Sensor) • Critical: {criticalCount}, Warning: {warningCount}. Pantau kondisi extensometer secara berkala."
                : "Pengingat harian: silakan pantau kondisi Slope Stability Radar (Extensometer Display 5).";

            int inserted = 0;
            int fcmAttempted = 0;
            var cutoff = DateTime.Now.AddHours(-23);

            using var scope = _scopeFactory.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

            var recentNiks = force
                ? new HashSet<string>(StringComparer.OrdinalIgnoreCase)
                : (await db.Notifications.AsNoTracking()
                    .Where(n => n.NotifType == "slope_stability_24h" && n.CreatedAt >= cutoff)
                    .Select(n => n.RecipientNik)
                    .ToListAsync(ct))
                    .ToHashSet(StringComparer.OrdinalIgnoreCase);

            var targetNiks = authorizedNiks.Where(n => !recentNiks.Contains(n)).ToList();
            if (targetNiks.Count == 0)
                return (0, 0, "Semua user berakses sudah menerima pengingat dalam 24 jam terakhir.");

            foreach (var nik in targetNiks)
            {
                db.Notifications.Add(new Notification
                {
                    RecipientNik = nik,
                    Title = title,
                    Message = message,
                    Url = "/slope-stability",
                    NotifType = "slope_stability_24h",
                    IsRead = false,
                    IsActioned = false,
                    CreatedAt = DateTime.Now
                });
                inserted++;
            }
            await db.SaveChangesAsync(ct);

            // 3. Kirim via Firebase FCM Legacy/ServerKey jika dikonfigurasi (atau log siap untuk topic slope_stability_radar)
            var fcmServerKey = _config["Firebase:ServerKey"];
            if (!string.IsNullOrWhiteSpace(fcmServerKey))
            {
                var tokens = await db.PasswordOverrides.AsNoTracking()
                    .Where(p => targetNiks.Contains(p.Nrp) && p.FcmToken != null && p.FcmToken != "")
                    .Select(p => p.FcmToken!)
                    .Distinct()
                    .ToListAsync(ct);

                var client = _httpClientFactory.CreateClient();
                foreach (var token in tokens)
                {
                    try
                    {
                        var fcmPayload = JsonSerializer.Serialize(new
                        {
                            to = token,
                            notification = new { title, body = message },
                            data = new { type = "slope_stability_24h", url = "/slope-stability", payload = "/slope-stability", priority = criticalCount > 0 ? "high" : "normal" }
                        });
                        using var req = new HttpRequestMessage(HttpMethod.Post, "https://fcm.googleapis.com/fcm/send");
                        req.Headers.TryAddWithoutValidation("Authorization", $"key={fcmServerKey}");
                        req.Content = new StringContent(fcmPayload, Encoding.UTF8, "application/json");
                        await client.SendAsync(req, ct);
                        fcmAttempted++;
                    }
                    catch { }
                }
            }

            return (inserted, fcmAttempted, message);
        }
    }
}
