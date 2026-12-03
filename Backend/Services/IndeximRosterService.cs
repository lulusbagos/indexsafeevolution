using System;
using System.Collections.Generic;
using System.Data;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace Indexsafe.Api.Services
{
    public class IndeximRosterMonthSummary
    {
        public string Nik { get; set; } = string.Empty;
        public int Year { get; set; }
        public int Month { get; set; }
        public int TotalDaysInMonth { get; set; }
        public int WorkDays { get; set; }
        public int OffDays { get; set; }
        public bool HasOneRoster { get; set; }
        public Dictionary<DateTime, string> DailyStatuses { get; set; } = new();
        public Dictionary<DateTime, string> DailyCategories { get; set; } = new();
    }

    public class IndeximRosterPeriod
    {
        public DateTime AwalDinas { get; set; }
        public DateTime AkhirDinas { get; set; }
        public DateTime? AwalCuti { get; set; }
        public DateTime? AkhirCuti { get; set; }
        public int HariDinas => (AkhirDinas.Date - AwalDinas.Date).Days + 1;
        public int HariCuti => (AwalCuti.HasValue && AkhirCuti.HasValue)
            ? (AkhirCuti.Value.Date - AwalCuti.Value.Date).Days + 1
            : 0;
    }

    /// <summary>
    /// Service terisolasi KHUSUS untuk karyawan PT INDEXIM COALINDO (id_perusahaan = 1).
    /// Menarik dan mengagregasi data roster harian dari [DB_ONE].[dbo].[tbl_m_roster_detail].
    /// Status berkategori WORK dihitung sebagai hari onsite / dinas.
    /// Status berkategori OFF dihitung sebagai hari cuti / offsite.
    /// Khusus 'Travel Day' / '%Travel%' diklasifikasikan sebagai OFF.
    /// Mitra kerja lain tidak menggunakan layanan ini.
    /// </summary>
    public class IndeximRosterService
    {
        private readonly IConfiguration _configuration;
        private readonly IMemoryCache _cache;
        private readonly ILogger<IndeximRosterService> _logger;

        public const int IndeximCompanyId = 1;

        public IndeximRosterService(
            IConfiguration configuration,
            IMemoryCache cache,
            ILogger<IndeximRosterService> logger)
        {
            _configuration = configuration;
            _cache = cache;
            _logger = logger;
        }

        public bool IsIndexim(int? idPerusahaan, string? namaPerusahaan = null)
        {
            if (idPerusahaan.HasValue && idPerusahaan.Value == IndeximCompanyId) return true;
            if (!string.IsNullOrEmpty(namaPerusahaan) && namaPerusahaan.Contains("INDEXIM", StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        public string GetCacheKey(int year, int month) => $"IndeximRosterSummaries_{year}_{month}";

        public void InvalidateCache(int? year = null, int? month = null)
        {
            if (year.HasValue && month.HasValue)
            {
                _cache.Remove(GetCacheKey(year.Value, month.Value));
            }
            else
            {
                var now = DateTime.Today;
                _cache.Remove(GetCacheKey(now.Year, now.Month));
                var prev = now.AddMonths(-1);
                _cache.Remove(GetCacheKey(prev.Year, prev.Month));
                var next = now.AddMonths(1);
                _cache.Remove(GetCacheKey(next.Year, next.Month));
            }
        }

        public async Task<Dictionary<string, IndeximRosterMonthSummary>> GetIndeximRosterSummariesAsync(int year, int month)
        {
            var cacheKey = GetCacheKey(year, month);
            if (_cache.TryGetValue(cacheKey, out Dictionary<string, IndeximRosterMonthSummary>? cached) && cached != null)
            {
                return cached;
            }

            var result = new Dictionary<string, IndeximRosterMonthSummary>(StringComparer.OrdinalIgnoreCase);
            int daysInMonth = DateTime.DaysInMonth(year, month);
            var startDate = new DateTime(year, month, 1);
            var endDate = new DateTime(year, month, daysInMonth);

            var connStr = _configuration.GetConnectionString("DefaultConnection");
            if (string.IsNullOrEmpty(connStr))
            {
                _logger.LogWarning("IndeximRosterService: DefaultConnection string is empty.");
                return result;
            }

            try
            {
                using var conn = new SqlConnection(connStr);
                await conn.OpenAsync();

                const string sql = @"
                    SELECT 
                        r.nik,
                        r.working_date,
                        r.status,
                        CASE 
                            WHEN r.status = 'Travel Day' OR r.status LIKE '%Travel%' THEN 'OFF'
                            WHEN k.kategori = 'WORK' THEN 'WORK'
                            WHEN k.kategori = 'OFF' THEN 'OFF'
                            WHEN r.status IN ('07:00-19:00', '19:00-07:00', '06:00-18:00', '06:30-18:30', 
                                              '18:00-06:00', '18:30-06:30', '15:00-23:00', '04:00-12:00', 
                                              '05:00-13:00', '07:00-17:00', 'IC_0700-1900', 'IC_1900-0700', 
                                              'IC_0600-1800', 'IC_0630-1830', 'IC_1830-0630', 'IC_LONG_SHIFT', 
                                              'IC_LONG_SHIFT_2', 'TGS', 'Tugas', 'SIANG', 'MALAM', 'SH_65') THEN 'WORK'
                            ELSE 'OFF'
                        END AS classified_type
                    FROM DB_ONE.dbo.tbl_m_roster_detail r WITH (NOLOCK)
                    LEFT JOIN (
                        SELECT kode, MAX(kategori) AS kategori
                        FROM DB_ONE.dbo.tbl_m_roster_keterangan WITH (NOLOCK)
                        GROUP BY kode
                    ) k ON r.status = k.kode
                    WHERE r.working_date >= @startDate AND r.working_date <= @endDate
                      AND r.nik IS NOT NULL AND r.nik <> ''
                    ORDER BY r.nik, r.working_date;
                ";

                using var cmd = new SqlCommand(sql, conn);
                cmd.CommandTimeout = 45;
                cmd.Parameters.Add("@startDate", SqlDbType.Date).Value = startDate;
                cmd.Parameters.Add("@endDate", SqlDbType.Date).Value = endDate;

                using var reader = await cmd.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                {
                    string nik = reader.GetString(0).Trim();
                    DateTime wDate = reader.GetDateTime(1);
                    string status = reader.IsDBNull(2) ? "" : reader.GetString(2);
                    string classifiedType = reader.IsDBNull(3) ? "OFF" : reader.GetString(3);

                    if (!result.TryGetValue(nik, out var summary))
                    {
                        summary = new IndeximRosterMonthSummary
                        {
                            Nik = nik,
                            Year = year,
                            Month = month,
                            TotalDaysInMonth = daysInMonth,
                            HasOneRoster = true
                        };
                        result[nik] = summary;
                    }

                    summary.DailyStatuses[wDate.Date] = status;
                    summary.DailyCategories[wDate.Date] = classifiedType;

                    if (string.Equals(classifiedType, "WORK", StringComparison.OrdinalIgnoreCase))
                    {
                        summary.WorkDays++;
                    }
                    else
                    {
                        summary.OffDays++;
                    }
                }

                _cache.Set(cacheKey, result, new MemoryCacheEntryOptions
                {
                    AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(15)
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "IndeximRosterService: Gagal memuat data roster ONE untuk {Year}-{Month}.", year, month);
            }

            return result;
        }

        public async Task<IndeximRosterMonthSummary?> GetEmployeeIndeximRosterAsync(string nik, int year, int month)
        {
            if (string.IsNullOrWhiteSpace(nik)) return null;
            var summaries = await GetIndeximRosterSummariesAsync(year, month);
            if (summaries.TryGetValue(nik.Trim(), out var summary))
            {
                return summary;
            }
            return null;
        }

        /// <summary>
        /// Mengelompokkan jadwal harian ONE DB menjadi daftar periode Dinas (On-Site) &amp; Cuti (Offsite).
        /// Libur mingguan 1 hari (mis. OFF 13:1) di tengah periode kerja tetap dianggap bagian dari periode Dinas.
        /// </summary>
        public async Task<List<IndeximRosterPeriod>> GetEmployeeRosterPeriodsAsync(string nik, DateTime referenceDate)
        {
            var periods = new List<IndeximRosterPeriod>();
            if (string.IsNullOrWhiteSpace(nik)) return periods;

            var cacheKey = $"IndeximRosterPeriods_{nik.Trim()}_{referenceDate:yyyyMMdd}";
            if (_cache.TryGetValue(cacheKey, out List<IndeximRosterPeriod>? cached) && cached != null)
            {
                return cached;
            }

            var startDate = referenceDate.Date.AddMonths(-2);
            var endDate = referenceDate.Date.AddMonths(3);
            var connStr = _configuration.GetConnectionString("DefaultConnection");
            if (string.IsNullOrEmpty(connStr)) return periods;

            try
            {
                var days = new List<(DateTime Date, string Status, bool IsWork)>();
                using var conn = new SqlConnection(connStr);
                await conn.OpenAsync();

                const string sql = @"
                    SELECT
                        r.working_date,
                        ISNULL(r.status, '') AS status,
                        CASE
                            WHEN r.status = 'Travel Day' OR r.status LIKE '%Travel%' THEN 'OFF'
                            WHEN k.kategori = 'WORK' THEN 'WORK'
                            WHEN k.kategori = 'OFF' THEN 'OFF'
                            WHEN r.status IN ('07:00-19:00', '19:00-07:00', '06:00-18:00', '06:30-18:30',
                                              '18:00-06:00', '18:30-06:30', '15:00-23:00', '04:00-12:00',
                                              '05:00-13:00', '07:00-17:00', 'IC_0700-1900', 'IC_1900-0700',
                                              'IC_0600-1800', 'IC_0630-1830', 'IC_1830-0630', 'IC_LONG_SHIFT',
                                              'IC_LONG_SHIFT_2', 'TGS', 'Tugas', 'SIANG', 'MALAM', 'SH_65') THEN 'WORK'
                            ELSE 'OFF'
                        END AS classified_type
                    FROM DB_ONE.dbo.tbl_m_roster_detail r WITH (NOLOCK)
                    LEFT JOIN (
                        SELECT kode, MAX(kategori) AS kategori
                        FROM DB_ONE.dbo.tbl_m_roster_keterangan WITH (NOLOCK)
                        GROUP BY kode
                    ) k ON r.status = k.kode
                    WHERE LTRIM(RTRIM(r.nik)) = @nik
                      AND r.working_date >= @startDate AND r.working_date <= @endDate
                    ORDER BY r.working_date;
                ";

                using var cmd = new SqlCommand(sql, conn);
                cmd.CommandTimeout = 30;
                cmd.Parameters.Add("@nik", SqlDbType.VarChar, 50).Value = nik.Trim();
                cmd.Parameters.Add("@startDate", SqlDbType.Date).Value = startDate;
                cmd.Parameters.Add("@endDate", SqlDbType.Date).Value = endDate;

                using var reader = await cmd.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                {
                    var d = reader.GetDateTime(0).Date;
                    var st = reader.IsDBNull(1) ? "" : reader.GetString(1).Trim();
                    var cat = reader.IsDBNull(2) ? "OFF" : reader.GetString(2);
                    days.Add((d, st, string.Equals(cat, "WORK", StringComparison.OrdinalIgnoreCase)));
                }

                if (days.Count == 0) return periods;

                // Normalisasi libur mingguan 1 hari (mis. OFF 13:1) di antara dua hari WORK agar tidak memecah blok Dinas
                var normalized = new List<(DateTime Date, bool IsWork)>(days.Count);
                for (int i = 0; i < days.Count; i++)
                {
                    bool isWork = days[i].IsWork;
                    if (!isWork && i > 0 && i < days.Count - 1)
                    {
                        bool prevIsWork = days[i - 1].IsWork && (days[i].Date - days[i - 1].Date).Days == 1;
                        bool nextIsWork = days[i + 1].IsWork && (days[i + 1].Date - days[i].Date).Days == 1;
                        bool isExplicitCuti = days[i].Status.Contains("Roster", StringComparison.OrdinalIgnoreCase)
                            || days[i].Status.Contains("Cuti", StringComparison.OrdinalIgnoreCase)
                            || days[i].Status.Contains("Travel", StringComparison.OrdinalIgnoreCase);
                        if (prevIsWork && nextIsWork && !isExplicitCuti)
                        {
                            isWork = true;
                        }
                    }
                    normalized.Add((days[i].Date, isWork));
                }

                // Kelompokkan menjadi blok WORK dan blok OFF yang berurutan
                var blocks = new List<(bool IsWork, DateTime Start, DateTime End)>();
                foreach (var item in normalized)
                {
                    if (blocks.Count > 0)
                    {
                        var last = blocks[^1];
                        if (last.IsWork == item.IsWork && (item.Date - last.End).Days <= 1)
                        {
                            blocks[^1] = (last.IsWork, last.Start, item.Date);
                            continue;
                        }
                    }
                    blocks.Add((item.IsWork, item.Date, item.Date));
                }

                // Pasangkan setiap blok Dinas (WORK) dengan blok Cuti (OFF) setelahnya jika ada
                for (int i = 0; i < blocks.Count; i++)
                {
                    if (!blocks[i].IsWork) continue;
                    DateTime? awalCuti = null;
                    DateTime? akhirCuti = null;
                    if (i + 1 < blocks.Count && !blocks[i + 1].IsWork)
                    {
                        awalCuti = blocks[i + 1].Start;
                        akhirCuti = blocks[i + 1].End;
                    }
                    periods.Add(new IndeximRosterPeriod
                    {
                        AwalDinas = blocks[i].Start,
                        AkhirDinas = blocks[i].End,
                        AwalCuti = awalCuti,
                        AkhirCuti = akhirCuti
                    });
                }

                periods.Reverse(); // Terbaru di urutan paling atas

                _cache.Set(cacheKey, periods, new MemoryCacheEntryOptions
                {
                    AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(15)
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "IndeximRosterService: Gagal memuat periode roster ONE untuk NIK {Nik}.", nik);
            }

            return periods;
        }
    }
}
