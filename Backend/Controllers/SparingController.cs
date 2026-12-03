using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace Indexsafe.Api.Controllers
{
    public class ManualWaterInputRequest
    {
        public string? Date { get; set; }
        public string Location { get; set; } = "";
        public decimal? Ph { get; set; }
        public decimal? Tss { get; set; }
        public decimal? DebitOutlet { get; set; }
        public decimal? Rainfall { get; set; }
        public decimal? PemakaianCao { get; set; }
        public decimal? StockCao { get; set; }
        public decimal? StockNaoh { get; set; }
        public decimal? StockAl2so43 { get; set; }
        public string? Remarks { get; set; }
        public string? CreatedBy { get; set; }
    }

    [ApiController]
    [Route("api/sparing")]
    public class SparingController : ControllerBase
    {
        private readonly string _sparingConnStr;
        private readonly string _enviroConnStr;

        public SparingController(IConfiguration config)
        {
            _sparingConnStr = config.GetConnectionString("SparingConnection")
                ?? "Host=172.16.1.96;Database=sparing_sucofindo;Username=postgres;Password=index.123;Pooling=true;Maximum Pool Size=20;Timeout=10;";
            _enviroConnStr = config.GetConnectionString("EnviroSensorConnection")
                ?? "Host=172.16.1.96;Database=Nyi_roro_kidul;Username=postgres;Password=index.123;Pooling=true;Maximum Pool Size=20;Timeout=10;";
        }

        [AllowAnonymous]
        [HttpGet("dashboard")]
        public async Task<IActionResult> GetDashboard([FromQuery] string? location = null, [FromQuery] int limit = 30)
        {
            limit = Math.Clamp(limit, 5, 100);

            try
            {
                await using var enviroConn = new NpgsqlConnection(_enviroConnStr);
                await enviroConn.OpenAsync();

                // 1. Live latest sensors from Nyi_roro_kidul (PK index lookup: <1ms)
                var phLatest = await ReadLatestPhAsync(enviroConn);
                var tssLatest = await ReadLatestTssAsync(enviroConn);
                var flowLatest = await ReadLatestFlowAsync(enviroConn);
                var mudLatest = await ReadLatestMudAsync(enviroConn);

                // 2. Trend series (bounded by recent PK range so no 3M-row scan)
                var phSeries = await ReadTrendAsync(enviroConn, "ph_sensor", "time_received", "ph_value", 1800, 24);
                var tssSeries = await ReadTrendAsync(enviroConn, "tss_sensor", "time_received", "tss_value", 1800, 24);
                var flowSeries = await ReadTrendAsync(enviroConn, "flow_sensor", "time_received", "flow_rate", 1800, 24);
                var mudSeries = await ReadTrendAsync(enviroConn, "mud_sensor", "created_at", "mud_value", 1800, 24);

                // 3. Distinct locations & manual entries
                var locations = await ReadManualLocationsAsync(enviroConn);
                var manualEntries = await ReadManualEntriesAsync(enviroConn, location, limit);

                // 4. SPARING Sucofindo devices + latest telemetry
                var sparingDevices = await ReadSparingSucofindoDevicesAsync();

                // 5. Build comparison between latest manual check and sensor data
                var latestManual = manualEntries.FirstOrDefault();
                object? comparison = null;
                if (latestManual != null)
                {
                    double? sensorPh = phLatest?.Value;
                    double? sensorTss = tssLatest?.Value;
                    double? sensorDebit = flowLatest?.FlowRate;

                    comparison = new
                    {
                        manualId = latestManual.Id,
                        manualDate = latestManual.Date,
                        manualLocation = latestManual.Location,
                        createdBy = latestManual.CreatedBy,
                        createdAt = latestManual.CreatedAt,
                        ph = BuildMetricComparison(latestManual.Ph, sensorPh),
                        tss = BuildMetricComparison(latestManual.Tss, sensorTss),
                        debit = BuildMetricComparison(latestManual.DebitOutlet, sensorDebit),
                    };
                }

                // Build per-entry deviation list against latest live sensors (and matching Sucofindo if available)
                var refPh = phLatest?.Value;
                var refTss = tssLatest?.Value;
                var refFlow = flowLatest?.FlowRate;

                var manualWithDeviation = manualEntries.Select(m => new
                {
                    id = m.Id,
                    date = m.Date,
                    location = m.Location,
                    ph = m.Ph,
                    tss = m.Tss,
                    debitOutlet = m.DebitOutlet,
                    rainfall = m.Rainfall,
                    pemakaianCao = m.PemakaianCao,
                    stockCao = m.StockCao,
                    stockNaoh = m.StockNaoh,
                    stockAl2so43 = m.StockAl2so43,
                    remarks = m.Remarks,
                    createdBy = m.CreatedBy,
                    createdAt = m.CreatedAt,
                    deviationPh = (m.Ph.HasValue && refPh.HasValue) ? Math.Round(m.Ph.Value - refPh.Value, 2) : (double?)null,
                    deviationTss = (m.Tss.HasValue && refTss.HasValue) ? Math.Round(m.Tss.Value - refTss.Value, 2) : (double?)null,
                    deviationDebit = (m.DebitOutlet.HasValue && refFlow.HasValue) ? Math.Round(m.DebitOutlet.Value - refFlow.Value, 2) : (double?)null,
                }).ToList();

                return Ok(new
                {
                    status = true,
                    generatedAt = DateTime.UtcNow,
                    liveSensors = new
                    {
                        ph = phLatest,
                        tss = tssLatest,
                        flow = flowLatest,
                        mud = mudLatest,
                    },
                    sparingDevices,
                    trends = new
                    {
                        ph = phSeries,
                        tss = tssSeries,
                        flow = flowSeries,
                        mud = mudSeries,
                    },
                    locations,
                    comparison,
                    manualEntries = manualWithDeviation,
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal mengambil data SPARING: {ex.Message}"
                });
            }
        }

        [AllowAnonymous]
        [HttpPost("manual")]
        public async Task<IActionResult> CreateManualEntry([FromBody] ManualWaterInputRequest req)
        {
            if (req == null || string.IsNullOrWhiteSpace(req.Location))
            {
                return BadRequest(new { status = false, message = "Lokasi wajib diisi." });
            }
            if (!req.Ph.HasValue && !req.Tss.HasValue && !req.DebitOutlet.HasValue)
            {
                return BadRequest(new { status = false, message = "Isi minimal satu parameter pengecekan (pH, TSS, atau Debit Outlet)." });
            }

            DateTime entryDate = DateTime.Today;
            if (!string.IsNullOrWhiteSpace(req.Date) && DateTime.TryParse(req.Date, out var parsedDate))
            {
                entryDate = parsedDate.Date;
            }

            string createdBy = req.CreatedBy?.Trim() ?? "";
            if (string.IsNullOrWhiteSpace(createdBy))
            {
                createdBy = User?.FindFirst(ClaimTypes.Email)?.Value
                    ?? User?.FindFirst("nik")?.Value
                    ?? User?.Identity?.Name
                    ?? "mobile-user";
            }

            try
            {
                await using var conn = new NpgsqlConnection(_enviroConnStr);
                await conn.OpenAsync();

                const string sql = @"
                    INSERT INTO public.tbl_m_input_data_manual
                    (date, location, ph, tss, debit_outlet, rainfall, pemakaian_cao, stock_cao, stock_naoh, stock_al2so43, remarks, created_by, created_at)
                    VALUES
                    (@date, @location, @ph, @tss, @debit_outlet, @rainfall, @pemakaian_cao, @stock_cao, @stock_naoh, @stock_al2so43, @remarks, @created_by, NOW())
                    RETURNING id;";

                await using var cmd = new NpgsqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("date", entryDate);
                cmd.Parameters.AddWithValue("location", req.Location.Trim().ToUpperInvariant());
                cmd.Parameters.AddWithValue("ph", (object?)req.Ph ?? DBNull.Value);
                cmd.Parameters.AddWithValue("tss", (object?)req.Tss ?? DBNull.Value);
                cmd.Parameters.AddWithValue("debit_outlet", (object?)req.DebitOutlet ?? DBNull.Value);
                cmd.Parameters.AddWithValue("rainfall", (object?)req.Rainfall ?? DBNull.Value);
                cmd.Parameters.AddWithValue("pemakaian_cao", (object?)req.PemakaianCao ?? DBNull.Value);
                cmd.Parameters.AddWithValue("stock_cao", (object?)req.StockCao ?? DBNull.Value);
                cmd.Parameters.AddWithValue("stock_naoh", (object?)req.StockNaoh ?? DBNull.Value);
                cmd.Parameters.AddWithValue("stock_al2so43", (object?)req.StockAl2so43 ?? DBNull.Value);
                cmd.Parameters.AddWithValue("remarks", string.IsNullOrWhiteSpace(req.Remarks) ? DBNull.Value : req.Remarks.Trim());
                cmd.Parameters.AddWithValue("created_by", createdBy);

                var newIdObj = await cmd.ExecuteScalarAsync();
                int newId = Convert.ToInt32(newIdObj);

                return Ok(new
                {
                    status = true,
                    id = newId,
                    message = "Data pengecekan manual berhasil disimpan ke PostgreSQL."
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal menyimpan data manual: {ex.Message}"
                });
            }
        }

        private static object BuildMetricComparison(double? manual, double? sensor)
        {
            double? dev = (manual.HasValue && sensor.HasValue) ? Math.Round(manual.Value - sensor.Value, 2) : null;
            double? devPct = (dev.HasValue && sensor.HasValue && Math.Abs(sensor.Value) > 0.0001)
                ? Math.Round((dev.Value / sensor.Value) * 100.0, 1)
                : null;

            return new
            {
                manual,
                sensor,
                deviation = dev,
                deviationPct = devPct
            };
        }

        private sealed class PhReading
        {
            public double Value { get; set; }
            public double? Temperature { get; set; }
            public DateTime? TimeReceived { get; set; }
            public string? Status { get; set; }
        }

        private sealed class TssReading
        {
            public double Value { get; set; }
            public double? Temperature { get; set; }
            public DateTime? TimeReceived { get; set; }
            public string? Status { get; set; }
        }

        private sealed class FlowReading
        {
            public double FlowRate { get; set; }
            public double? Temperature { get; set; }
            public double? WaterLevel { get; set; }
            public double? CumulativeFlow { get; set; }
            public DateTime? TimeReceived { get; set; }
            public string? Status { get; set; }
        }

        private sealed class MudReading
        {
            public double Value { get; set; }
            public DateTime? CreatedAt { get; set; }
            public string? Status { get; set; }
        }

        private sealed class ManualEntryDto
        {
            public int Id { get; set; }
            public string Date { get; set; } = "";
            public string Location { get; set; } = "";
            public double? Ph { get; set; }
            public double? Tss { get; set; }
            public double? DebitOutlet { get; set; }
            public double? Rainfall { get; set; }
            public double? PemakaianCao { get; set; }
            public double? StockCao { get; set; }
            public double? StockNaoh { get; set; }
            public double? StockAl2so43 { get; set; }
            public string? Remarks { get; set; }
            public string CreatedBy { get; set; } = "";
            public DateTime? CreatedAt { get; set; }
        }

        private static async Task<PhReading?> ReadLatestPhAsync(NpgsqlConnection conn)
        {
            const string sql = "SELECT ph_value, ph_temperature, time_received, status FROM public.ph_sensor ORDER BY id DESC LIMIT 1;";
            await using var cmd = new NpgsqlCommand(sql, conn);
            await using var r = await cmd.ExecuteReaderAsync();
            if (await r.ReadAsync())
            {
                return new PhReading
                {
                    Value = r.IsDBNull(0) ? 0 : Convert.ToDouble(r.GetDecimal(0)),
                    Temperature = r.IsDBNull(1) ? null : Convert.ToDouble(r.GetDecimal(1)),
                    TimeReceived = r.IsDBNull(2) ? null : r.GetDateTime(2),
                    Status = r.IsDBNull(3) ? null : r.GetString(3)
                };
            }
            return null;
        }

        private static async Task<TssReading?> ReadLatestTssAsync(NpgsqlConnection conn)
        {
            const string sql = "SELECT tss_value, tss_temperature, time_received, status FROM public.tss_sensor ORDER BY id DESC LIMIT 1;";
            await using var cmd = new NpgsqlCommand(sql, conn);
            await using var r = await cmd.ExecuteReaderAsync();
            if (await r.ReadAsync())
            {
                return new TssReading
                {
                    Value = r.IsDBNull(0) ? 0 : Convert.ToDouble(r.GetDecimal(0)),
                    Temperature = r.IsDBNull(1) ? null : Convert.ToDouble(r.GetDecimal(1)),
                    TimeReceived = r.IsDBNull(2) ? null : r.GetDateTime(2),
                    Status = r.IsDBNull(3) ? null : r.GetString(3)
                };
            }
            return null;
        }

        private static async Task<FlowReading?> ReadLatestFlowAsync(NpgsqlConnection conn)
        {
            const string sql = "SELECT flow_rate, flow_temperature, water_level, cumulative_flow, time_received, status FROM public.flow_sensor ORDER BY id DESC LIMIT 1;";
            await using var cmd = new NpgsqlCommand(sql, conn);
            await using var r = await cmd.ExecuteReaderAsync();
            if (await r.ReadAsync())
            {
                return new FlowReading
                {
                    FlowRate = r.IsDBNull(0) ? 0 : Convert.ToDouble(r.GetDecimal(0)),
                    Temperature = r.IsDBNull(1) ? null : Convert.ToDouble(r.GetDecimal(1)),
                    WaterLevel = r.IsDBNull(2) ? null : Convert.ToDouble(r.GetDecimal(2)),
                    CumulativeFlow = r.IsDBNull(3) ? null : Convert.ToDouble(r.GetDecimal(3)),
                    TimeReceived = r.IsDBNull(4) ? null : r.GetDateTime(4),
                    Status = r.IsDBNull(5) ? null : r.GetString(5)
                };
            }
            return null;
        }

        private static async Task<MudReading?> ReadLatestMudAsync(NpgsqlConnection conn)
        {
            const string sql = "SELECT mud_value, created_at, status FROM public.mud_sensor ORDER BY id DESC LIMIT 1;";
            await using var cmd = new NpgsqlCommand(sql, conn);
            await using var r = await cmd.ExecuteReaderAsync();
            if (await r.ReadAsync())
            {
                return new MudReading
                {
                    Value = r.IsDBNull(0) ? 0 : Convert.ToDouble(r.GetDecimal(0)),
                    CreatedAt = r.IsDBNull(1) ? null : r.GetDateTime(1),
                    Status = r.IsDBNull(2) ? null : r.GetString(2)
                };
            }
            return null;
        }

        private static async Task<List<object>> ReadTrendAsync(
            NpgsqlConnection conn,
            string table,
            string timeCol,
            string valCol,
            int lookbackRows,
            int targetPoints)
        {
            var raw = new List<(DateTime Time, double Value)>();
            string sql = $@"
                SELECT {timeCol}, {valCol}
                FROM public.{table}
                WHERE id > COALESCE((SELECT MAX(id) FROM public.{table}), 0) - @lookback
                  AND {valCol} IS NOT NULL
                  AND {timeCol} IS NOT NULL
                ORDER BY id ASC;";

            await using var cmd = new NpgsqlCommand(sql, conn);
            cmd.Parameters.AddWithValue("lookback", lookbackRows);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                raw.Add((r.GetDateTime(0), Convert.ToDouble(r.GetDecimal(1))));
            }

            if (raw.Count == 0) return new List<object>();

            int step = Math.Max(1, raw.Count / targetPoints);
            var sampled = new List<object>();
            for (int i = 0; i < raw.Count; i += step)
            {
                var pt = raw[i];
                sampled.Add(new
                {
                    time = pt.Time.ToString("HH:mm"),
                    timestamp = pt.Time,
                    value = Math.Round(pt.Value, 2)
                });
            }
            // Ensure latest point is always included
            var last = raw[^1];
            if (sampled.Count > 0)
            {
                sampled[^1] = new
                {
                    time = last.Time.ToString("HH:mm"),
                    timestamp = last.Time,
                    value = Math.Round(last.Value, 2)
                };
            }
            return sampled;
        }

        private static async Task<List<string>> ReadManualLocationsAsync(NpgsqlConnection conn)
        {
            var list = new List<string>();
            const string sql = "SELECT DISTINCT location FROM public.tbl_m_input_data_manual WHERE location IS NOT NULL ORDER BY location;";
            await using var cmd = new NpgsqlCommand(sql, conn);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                list.Add(r.GetString(0));
            }
            return list;
        }

        private static async Task<List<ManualEntryDto>> ReadManualEntriesAsync(NpgsqlConnection conn, string? location, int limit)
        {
            var list = new List<ManualEntryDto>();
            bool hasLocation = !string.IsNullOrWhiteSpace(location) && location != "Semua";
            string whereClause = hasLocation ? "WHERE location = @loc" : "";
            string sql = $@"
                SELECT id, date, location, ph, tss, debit_outlet, rainfall, pemakaian_cao, stock_cao, stock_naoh, stock_al2so43, remarks, created_by, created_at
                FROM public.tbl_m_input_data_manual
                {whereClause}
                ORDER BY date DESC, id DESC
                LIMIT @limit;";

            await using var cmd = new NpgsqlCommand(sql, conn);
            if (hasLocation)
            {
                cmd.Parameters.AddWithValue("loc", location!.Trim());
            }
            cmd.Parameters.AddWithValue("limit", limit);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                list.Add(new ManualEntryDto
                {
                    Id = r.GetInt32(0),
                    Date = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                    Location = r.GetString(2),
                    Ph = r.IsDBNull(3) ? null : Convert.ToDouble(r.GetDecimal(3)),
                    Tss = r.IsDBNull(4) ? null : Convert.ToDouble(r.GetDecimal(4)),
                    DebitOutlet = r.IsDBNull(5) ? null : Convert.ToDouble(r.GetDecimal(5)),
                    Rainfall = r.IsDBNull(6) ? null : Convert.ToDouble(r.GetDecimal(6)),
                    PemakaianCao = r.IsDBNull(7) ? null : Convert.ToDouble(r.GetDecimal(7)),
                    StockCao = r.IsDBNull(8) ? null : Convert.ToDouble(r.GetDecimal(8)),
                    StockNaoh = r.IsDBNull(9) ? null : Convert.ToDouble(r.GetDecimal(9)),
                    StockAl2so43 = r.IsDBNull(10) ? null : Convert.ToDouble(r.GetDecimal(10)),
                    Remarks = r.IsDBNull(11) ? null : r.GetString(11),
                    CreatedBy = r.IsDBNull(12) ? "" : r.GetString(12),
                    CreatedAt = r.IsDBNull(13) ? null : r.GetDateTime(13),
                });
            }
            return list;
        }

        private async Task<List<object>> ReadSparingSucofindoDevicesAsync()
        {
            var devices = new List<object>();
            try
            {
                await using var conn = new NpgsqlConnection(_sparingConnStr);
                await conn.OpenAsync();

                const string sql = @"
                    SELECT d.uid, d.name, d.location, d.is_active,
                           s.ph, s.tss, s.cod, s.nh3n, s.debit, s.temp, s.received_at
                    FROM public.devices d
                    LEFT JOIN LATERAL (
                        SELECT ph, tss, cod, nh3n, debit, temp, received_at
                        FROM public.sensor_data
                        WHERE uid = d.uid
                        ORDER BY id DESC
                        LIMIT 1
                    ) s ON TRUE
                    ORDER BY d.uid;";

                await using var cmd = new NpgsqlCommand(sql, conn);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    bool hasData = !r.IsDBNull(4);
                    devices.Add(new
                    {
                        uid = r.GetString(0),
                        name = r.IsDBNull(1) ? r.GetString(0) : r.GetString(1),
                        location = r.IsDBNull(2) ? "-" : r.GetString(2),
                        isActive = r.GetBoolean(3),
                        latest = hasData ? new
                        {
                            ph = r.IsDBNull(4) ? (double?)null : r.GetDouble(4),
                            tss = r.IsDBNull(5) ? (double?)null : r.GetDouble(5),
                            cod = r.IsDBNull(6) ? (double?)null : r.GetDouble(6),
                            nh3n = r.IsDBNull(7) ? (double?)null : r.GetDouble(7),
                            debit = r.IsDBNull(8) ? (double?)null : r.GetDouble(8),
                            temp = r.IsDBNull(9) ? (double?)null : r.GetDouble(9),
                            receivedAt = r.IsDBNull(10) ? (DateTime?)null : r.GetDateTime(10),
                        } : null
                    });
                }
            }
            catch
            {
                // Non-critical if sparing_sucofindo is temporarily unreachable
            }
            return devices;
        }
    }
}
