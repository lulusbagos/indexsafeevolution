using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace Indexsafe.Api.Controllers
{
    public class SettlingPondDailyCheckRequest
    {
        public string? CheckDate { get; set; }
        public string Shift { get; set; } = "Shift 1";
        public string Location { get; set; } = "";
        public string TanggulStatus { get; set; } = "Aman";
        public string SpillwayStatus { get; set; } = "Normal";
        public string SedimenLevel { get; set; } = "< 50% (Aman)";
        public string PompaDosingStatus { get; set; } = "Siap / Normal";
        public decimal? WaterElevation { get; set; }
        public decimal? MudThicknessPct { get; set; }
        public string? Notes { get; set; }
        public string? CreatedBy { get; set; }
    }

    [ApiController]
    [Route("api/settling-pond")]
    public class SettlingPondController : ControllerBase
    {
        private readonly string _enviroConnStr;

        public SettlingPondController(IConfiguration config)
        {
            _enviroConnStr = config.GetConnectionString("EnviroSensorConnection")
                ?? "Host=172.16.1.96;Database=Nyi_roro_kidul;Username=postgres;Password=index.123;Pooling=true;Maximum Pool Size=20;Timeout=10;";
        }

        private static async Task EnsureTableAsync(NpgsqlConnection conn)
        {
            const string ddl = @"
                CREATE TABLE IF NOT EXISTS public.tbl_t_settling_pond_daily_check (
                    id SERIAL PRIMARY KEY,
                    check_date DATE NOT NULL DEFAULT CURRENT_DATE,
                    shift VARCHAR(20) NOT NULL DEFAULT 'Shift 1',
                    location VARCHAR(100) NOT NULL,
                    tanggul_status VARCHAR(30) NOT NULL,
                    spillway_status VARCHAR(30) NOT NULL,
                    sedimen_level VARCHAR(40) NOT NULL,
                    pompa_dosing_status VARCHAR(30) NOT NULL,
                    overall_status VARCHAR(20) NOT NULL,
                    water_elevation NUMERIC(8,2),
                    mud_thickness_pct NUMERIC(5,2),
                    notes TEXT,
                    created_by VARCHAR(150) NOT NULL,
                    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                );";
            await using var cmd = new NpgsqlCommand(ddl, conn);
            await cmd.ExecuteNonQueryAsync();
        }

        private static string ComputeOverallStatus(SettlingPondDailyCheckRequest req)
        {
            if (req.TanggulStatus == "Rembesan" ||
                req.SpillwayStatus == "Meluap" ||
                req.SedimenLevel.Contains("75%") ||
                req.SedimenLevel.Contains("Kritis", StringComparison.OrdinalIgnoreCase))
            {
                return "KRITIS";
            }

            if (req.TanggulStatus != "Aman" ||
                req.SpillwayStatus != "Normal" ||
                req.SedimenLevel.Contains("50-75") ||
                req.PompaDosingStatus != "Siap / Normal")
            {
                return "WASPADA";
            }

            return "AMAN";
        }

        [AllowAnonymous]
        [HttpGet("dashboard")]
        public async Task<IActionResult> GetDashboard([FromQuery] string? location = null, [FromQuery] int limit = 30)
        {
            limit = Math.Clamp(limit, 5, 100);

            try
            {
                await using var conn = new NpgsqlConnection(_enviroConnStr);
                await conn.OpenAsync();
                await EnsureTableAsync(conn);

                // 1. Latest water/chemical telemetry per pond from tbl_m_input_data_manual
                var pondMetrics = new Dictionary<string, PondMetricDto>(StringComparer.OrdinalIgnoreCase);
                const string metricSql = @"
                    SELECT DISTINCT ON (location)
                        location, date, ph, tss, debit_outlet, rainfall,
                        pemakaian_cao, stock_cao, stock_naoh, stock_al2so43
                    FROM public.tbl_m_input_data_manual
                    WHERE location IS NOT NULL
                    ORDER BY location, date DESC, id DESC;";

                await using (var cmd = new NpgsqlCommand(metricSql, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        var loc = r.GetString(0);
                        pondMetrics[loc] = new PondMetricDto
                        {
                            Location = loc,
                            LastManualDate = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                            Ph = r.IsDBNull(2) ? null : Convert.ToDouble(r.GetDecimal(2)),
                            Tss = r.IsDBNull(3) ? null : Convert.ToDouble(r.GetDecimal(3)),
                            DebitOutlet = r.IsDBNull(4) ? null : Convert.ToDouble(r.GetDecimal(4)),
                            Rainfall = r.IsDBNull(5) ? null : Convert.ToDouble(r.GetDecimal(5)),
                            PemakaianCao = r.IsDBNull(6) ? null : Convert.ToDouble(r.GetDecimal(6)),
                            StockCao = r.IsDBNull(7) ? null : Convert.ToDouble(r.GetDecimal(7)),
                            StockNaoh = r.IsDBNull(8) ? null : Convert.ToDouble(r.GetDecimal(8)),
                            StockAlum = r.IsDBNull(9) ? null : Convert.ToDouble(r.GetDecimal(9)),
                        };
                    }
                }

                // 2. Latest daily check per pond
                var latestCheckPerPond = new Dictionary<string, DailyCheckDto>(StringComparer.OrdinalIgnoreCase);
                const string latestCheckSql = @"
                    SELECT DISTINCT ON (location)
                        id, check_date, shift, location, tanggul_status, spillway_status,
                        sedimen_level, pompa_dosing_status, overall_status,
                        water_elevation, mud_thickness_pct, notes, created_by, created_at
                    FROM public.tbl_t_settling_pond_daily_check
                    ORDER BY location, check_date DESC, id DESC;";

                await using (var cmd = new NpgsqlCommand(latestCheckSql, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        var dto = ReadDailyCheckRow(r);
                        latestCheckPerPond[dto.Location] = dto;
                        if (!pondMetrics.ContainsKey(dto.Location))
                        {
                            pondMetrics[dto.Location] = new PondMetricDto { Location = dto.Location };
                        }
                    }
                }

                // 3. Daily check history (filtered by location if specified)
                bool hasLoc = !string.IsNullOrWhiteSpace(location) && location != "Semua";
                string whereClause = hasLoc ? "WHERE location = @loc" : "";
                string historySql = $@"
                    SELECT id, check_date, shift, location, tanggul_status, spillway_status,
                           sedimen_level, pompa_dosing_status, overall_status,
                           water_elevation, mud_thickness_pct, notes, created_by, created_at
                    FROM public.tbl_t_settling_pond_daily_check
                    {whereClause}
                    ORDER BY check_date DESC, id DESC
                    LIMIT @limit;";

                var history = new List<DailyCheckDto>();
                await using (var cmd = new NpgsqlCommand(historySql, conn))
                {
                    if (hasLoc) cmd.Parameters.AddWithValue("loc", location!.Trim());
                    cmd.Parameters.AddWithValue("limit", limit);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        history.Add(ReadDailyCheckRow(r));
                    }
                }

                // 4. Live mud & water level sensor context (instant PK lookup)
                double? liveMud = null;
                DateTime? liveMudTime = null;
                await using (var cmd = new NpgsqlCommand("SELECT mud_value, created_at FROM public.mud_sensor ORDER BY id DESC LIMIT 1;", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    if (await r.ReadAsync())
                    {
                        liveMud = r.IsDBNull(0) ? null : Convert.ToDouble(r.GetDecimal(0));
                        liveMudTime = r.IsDBNull(1) ? null : r.GetDateTime(1);
                    }
                }

                double? liveWaterLevel = null;
                await using (var cmd = new NpgsqlCommand("SELECT water_level FROM public.flow_sensor ORDER BY id DESC LIMIT 1;", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    if (await r.ReadAsync())
                    {
                        liveWaterLevel = r.IsDBNull(0) ? null : Convert.ToDouble(r.GetDecimal(0));
                    }
                }

                // Combine pond cards
                var ponds = pondMetrics.Values
                    .OrderBy(p => p.Location)
                    .Select(p =>
                    {
                        latestCheckPerPond.TryGetValue(p.Location, out var check);
                        string status = check?.OverallStatus
                            ?? ((p.Tss.HasValue && p.Tss.Value > 300) || (p.Ph.HasValue && (p.Ph.Value < 6.0 || p.Ph.Value > 9.0))
                                ? "WASPADA"
                                : "AMAN");
                        return new
                        {
                            location = p.Location,
                            status,
                            lastManualDate = p.LastManualDate,
                            ph = p.Ph,
                            tss = p.Tss,
                            debitOutlet = p.DebitOutlet,
                            rainfall = p.Rainfall,
                            pemakaianCao = p.PemakaianCao,
                            stockCao = p.StockCao,
                            stockNaoh = p.StockNaoh,
                            stockAlum = p.StockAlum,
                            latestCheck = check
                        };
                    })
                    .ToList();

                int countAman = ponds.Count(p => p.status == "AMAN");
                int countAttention = ponds.Count - countAman;

                return Ok(new
                {
                    status = true,
                    generatedAt = DateTime.UtcNow,
                    summary = new
                    {
                        totalPonds = ponds.Count,
                        amanCount = countAman,
                        attentionCount = countAttention,
                        totalChecks = history.Count,
                        liveMud,
                        liveMudTime,
                        liveWaterLevel
                    },
                    locations = ponds.Select(p => p.location).ToList(),
                    ponds,
                    dailyChecks = history
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat data Settling Pond: {ex.Message}"
                });
            }
        }

        [AllowAnonymous]
        [HttpPost("daily-check")]
        public async Task<IActionResult> CreateDailyCheck([FromBody] SettlingPondDailyCheckRequest req)
        {
            if (req == null || string.IsNullOrWhiteSpace(req.Location))
            {
                return BadRequest(new { status = false, message = "Lokasi Settling Pond wajib diisi." });
            }

            DateTime checkDate = DateTime.Today;
            if (!string.IsNullOrWhiteSpace(req.CheckDate) && DateTime.TryParse(req.CheckDate, out var parsed))
            {
                checkDate = parsed.Date;
            }

            string overallStatus = ComputeOverallStatus(req);
            string createdBy = string.IsNullOrWhiteSpace(req.CreatedBy) ? "mobile-user" : req.CreatedBy.Trim();

            try
            {
                await using var conn = new NpgsqlConnection(_enviroConnStr);
                await conn.OpenAsync();
                await EnsureTableAsync(conn);

                const string sql = @"
                    INSERT INTO public.tbl_t_settling_pond_daily_check
                    (check_date, shift, location, tanggul_status, spillway_status, sedimen_level, pompa_dosing_status, overall_status, water_elevation, mud_thickness_pct, notes, created_by, created_at)
                    VALUES
                    (@check_date, @shift, @location, @tanggul, @spillway, @sedimen, @pompa, @overall, @water_elev, @mud_pct, @notes, @created_by, NOW())
                    RETURNING id;";

                await using var cmd = new NpgsqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("check_date", checkDate);
                cmd.Parameters.AddWithValue("shift", string.IsNullOrWhiteSpace(req.Shift) ? "Shift 1" : req.Shift.Trim());
                cmd.Parameters.AddWithValue("location", req.Location.Trim().ToUpperInvariant());
                cmd.Parameters.AddWithValue("tanggul", req.TanggulStatus.Trim());
                cmd.Parameters.AddWithValue("spillway", req.SpillwayStatus.Trim());
                cmd.Parameters.AddWithValue("sedimen", req.SedimenLevel.Trim());
                cmd.Parameters.AddWithValue("pompa", req.PompaDosingStatus.Trim());
                cmd.Parameters.AddWithValue("overall", overallStatus);
                cmd.Parameters.AddWithValue("water_elev", (object?)req.WaterElevation ?? DBNull.Value);
                cmd.Parameters.AddWithValue("mud_pct", (object?)req.MudThicknessPct ?? DBNull.Value);
                cmd.Parameters.AddWithValue("notes", string.IsNullOrWhiteSpace(req.Notes) ? DBNull.Value : req.Notes.Trim());
                cmd.Parameters.AddWithValue("created_by", createdBy);

                var idObj = await cmd.ExecuteScalarAsync();
                return Ok(new
                {
                    status = true,
                    id = Convert.ToInt32(idObj),
                    overallStatus,
                    message = "Daily check Settling Pond berhasil disimpan."
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal menyimpan daily check: {ex.Message}"
                });
            }
        }

        private static DailyCheckDto ReadDailyCheckRow(NpgsqlDataReader r)
        {
            return new DailyCheckDto
            {
                Id = r.GetInt32(0),
                CheckDate = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                Shift = r.GetString(2),
                Location = r.GetString(3),
                TanggulStatus = r.GetString(4),
                SpillwayStatus = r.GetString(5),
                SedimenLevel = r.GetString(6),
                PompaDosingStatus = r.GetString(7),
                OverallStatus = r.GetString(8),
                WaterElevation = r.IsDBNull(9) ? null : Convert.ToDouble(r.GetDecimal(9)),
                MudThicknessPct = r.IsDBNull(10) ? null : Convert.ToDouble(r.GetDecimal(10)),
                Notes = r.IsDBNull(11) ? null : r.GetString(11),
                CreatedBy = r.IsDBNull(12) ? "" : r.GetString(12),
                CreatedAt = r.IsDBNull(13) ? null : r.GetDateTime(13)
            };
        }

        private sealed class PondMetricDto
        {
            public string Location { get; set; } = "";
            public string? LastManualDate { get; set; }
            public double? Ph { get; set; }
            public double? Tss { get; set; }
            public double? DebitOutlet { get; set; }
            public double? Rainfall { get; set; }
            public double? PemakaianCao { get; set; }
            public double? StockCao { get; set; }
            public double? StockNaoh { get; set; }
            public double? StockAlum { get; set; }
        }

        private sealed class DailyCheckDto
        {
            public int Id { get; set; }
            public string CheckDate { get; set; } = "";
            public string Shift { get; set; } = "";
            public string Location { get; set; } = "";
            public string TanggulStatus { get; set; } = "";
            public string SpillwayStatus { get; set; } = "";
            public string SedimenLevel { get; set; } = "";
            public string PompaDosingStatus { get; set; } = "";
            public string OverallStatus { get; set; } = "";
            public double? WaterElevation { get; set; }
            public double? MudThicknessPct { get; set; }
            public string? Notes { get; set; }
            public string CreatedBy { get; set; } = "";
            public DateTime? CreatedAt { get; set; }
        }
    }
}
