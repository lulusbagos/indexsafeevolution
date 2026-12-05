using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/weighbridge")]
    public class WeighbridgeController : ControllerBase
    {
        private readonly string _connStr;
        private readonly IMemoryCache _cache;

        public WeighbridgeController(IConfiguration config, IMemoryCache cache)
        {
            _connStr = config.GetConnectionString("TimbanganConnection")
                ?? "Server=172.16.1.93;Database=DB_TIMBANGAN;User Id=sa;Password=technical.indexim.123;TrustServerCertificate=True;MultipleActiveResultSets=True;Max Pool Size=50;Connect Timeout=15;Pooling=true;";
            _cache = cache;
        }

        [AllowAnonymous]
        [HttpGet("dashboard")]
        public async Task<IActionResult> GetDashboard([FromQuery] string? date = null, [FromQuery] bool refresh = false)
        {
            DateTime targetDate = DateTime.Today;
            if (!string.IsNullOrWhiteSpace(date) && DateTime.TryParse(date, out var parsed))
            {
                targetDate = parsed.Date;
            }

            string dateStr = targetDate.ToString("yyyy-MM-dd");
            string cacheKey = $"WB_DASHBOARD_{dateStr}";

            if (!refresh && _cache.TryGetValue(cacheKey, out object? cached) && cached != null)
            {
                return Ok(cached);
            }

            try
            {
                await using var conn = new SqlConnection(_connStr);
                await conn.OpenAsync();

                DateTime startDt = targetDate;
                DateTime endDt = targetDate.AddDays(1);

                // 1. Latest valid weighing across entire DB (for Live Weighbridge Illustration)
                object? latestWeighing = null;
                const string latestSql = @"
                    SELECT TOP 1
                        TransactionNumber, EnteredDate, ScaleName, VehicleName, AccountName,
                        MaterialName, GrossWeight, TareWeight, NetWeight,
                        Lokasi, Source, Dumping, OperatorWB
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL AND NetWeight IS NOT NULL AND NetWeight > 0
                    ORDER BY EnteredDate DESC;";

                await using (var cmd = new SqlCommand(latestSql, conn))
                {
                    cmd.CommandTimeout = 15;
                    await using var r = await cmd.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        latestWeighing = new
                        {
                            transactionNumber = r.IsDBNull(0) ? "-" : r.GetString(0),
                            enteredDate = r.IsDBNull(1) ? (DateTime?)null : r.GetDateTime(1),
                            scaleName = r.IsDBNull(2) ? "Scale 1" : r.GetString(2),
                            vehicleName = r.IsDBNull(3) ? "-" : r.GetString(3),
                            accountName = r.IsDBNull(4) ? "-" : r.GetString(4),
                            materialName = r.IsDBNull(5) ? "CoalProd" : r.GetString(5),
                            grossWeight = r.IsDBNull(6) ? 0.0 : r.GetDouble(6),
                            tareWeight = r.IsDBNull(7) ? 0.0 : r.GetDouble(7),
                            netWeight = r.IsDBNull(8) ? 0.0 : r.GetDouble(8),
                            lokasi = r.IsDBNull(9) ? "-" : r.GetString(9),
                            source = r.IsDBNull(10) ? "-" : r.GetString(10),
                            dumping = r.IsDBNull(11) ? "-" : r.GetString(11),
                            operatorWb = r.IsDBNull(12) ? "-" : r.GetString(12),
                        };
                    }
                }

                // 2. Single-pass read of targetDate rows (typically ~300-800 rows/day) with NOLOCK
                //    All summaries, hourly chart, contractor/scale/dumping breakdowns computed in memory = 1 DB scan only!
                const string daySql = @"
                    SELECT
                        TransactionNumber, EnteredDate, ScaleName, VehicleName, AccountName,
                        MaterialName, GrossWeight, TareWeight, NetWeight,
                        Lokasi, Source, Dumping, OperatorWB
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL
                      AND EnteredDate >= @startDt
                      AND EnteredDate < @endDt
                      AND NetWeight IS NOT NULL AND NetWeight > 0
                    ORDER BY EnteredDate DESC;";

                var dayRows = new List<WbRow>();
                await using (var cmd = new SqlCommand(daySql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", startDt);
                    cmd.Parameters.AddWithValue("@endDt", endDt);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        dayRows.Add(new WbRow
                        {
                            TransactionNumber = r.IsDBNull(0) ? "-" : r.GetString(0),
                            EnteredDate = r.IsDBNull(1) ? startDt : r.GetDateTime(1),
                            ScaleName = r.IsDBNull(2) ? "Scale" : r.GetString(2),
                            VehicleName = r.IsDBNull(3) ? "-" : r.GetString(3),
                            AccountName = r.IsDBNull(4) ? "Lainnya" : r.GetString(4),
                            MaterialName = r.IsDBNull(5) ? "-" : r.GetString(5),
                            GrossWeight = r.IsDBNull(6) ? 0.0 : r.GetDouble(6),
                            TareWeight = r.IsDBNull(7) ? 0.0 : r.GetDouble(7),
                            NetWeight = r.IsDBNull(8) ? 0.0 : r.GetDouble(8),
                            Lokasi = r.IsDBNull(9) ? "-" : r.GetString(9),
                            Source = r.IsDBNull(10) ? "-" : r.GetString(10),
                            Dumping = r.IsDBNull(11) ? "-" : r.GetString(11),
                            OperatorWb = r.IsDBNull(12) ? "-" : r.GetString(12),
                        });
                    }
                }

                double totalNet = dayRows.Sum(x => x.NetWeight);
                double totalGross = dayRows.Sum(x => x.GrossWeight);
                int totalTrips = dayRows.Count;
                double avgNet = totalTrips > 0 ? Math.Round(totalNet / totalTrips, 2) : 0.0;
                int activeTrucks = dayRows.Select(x => x.VehicleName).Distinct(StringComparer.OrdinalIgnoreCase).Count();

                // Hourly trend
                var hourlyTrend = dayRows
                    .GroupBy(x => x.EnteredDate.Hour)
                    .OrderBy(g => g.Key)
                    .Select(g => new
                    {
                        hour = $"{g.Key:00}:00",
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2)
                    })
                    .ToList();

                // By Contractor
                var byContractor = dayRows
                    .GroupBy(x => x.AccountName)
                    .Select(g => new
                    {
                        name = g.Key,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2),
                        sharePct = totalNet > 0 ? Math.Round((g.Sum(x => x.NetWeight) / totalNet) * 100.0, 1) : 0.0
                    })
                    .OrderByDescending(x => x.netTon)
                    .ToList();

                // By Scale
                var byScale = dayRows
                    .GroupBy(x => x.ScaleName)
                    .Select(g => new
                    {
                        name = g.Key,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2)
                    })
                    .OrderByDescending(x => x.netTon)
                    .ToList();

                // By Dumping
                var byDumping = dayRows
                    .GroupBy(x => string.IsNullOrWhiteSpace(x.Dumping) || x.Dumping == "-" ? "Lainnya" : x.Dumping.Trim())
                    .Select(g => new
                    {
                        name = g.Key,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2),
                        avgNet = g.Any() ? Math.Round(g.Sum(x => x.NetWeight) / g.Count(), 2) : 0.0,
                        sharePct = totalNet > 0 ? Math.Round((g.Sum(x => x.NetWeight) / totalNet) * 100.0, 1) : 0.0
                    })
                    .OrderByDescending(x => x.netTon)
                    .Take(15)
                    .ToList();

                // By Route (Source / ROM -> Dumping)
                var byRoute = dayRows
                    .GroupBy(x => new
                    {
                        Source = string.IsNullOrWhiteSpace(x.Source) || x.Source == "-" ? "Lainnya" : x.Source.Trim(),
                        Dumping = string.IsNullOrWhiteSpace(x.Dumping) || x.Dumping == "-" ? "Lainnya" : x.Dumping.Trim()
                    })
                    .Select(g => new
                    {
                        source = g.Key.Source,
                        dumping = g.Key.Dumping,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2),
                        grossTon = Math.Round(g.Sum(x => x.GrossWeight), 2),
                        avgNet = g.Any() ? Math.Round(g.Sum(x => x.NetWeight) / g.Count(), 2) : 0.0,
                        sharePct = totalNet > 0 ? Math.Round((g.Sum(x => x.NetWeight) / totalNet) * 100.0, 1) : 0.0
                    })
                    .OrderByDescending(x => x.netTon)
                    .Take(20)
                    .ToList();

                // By Seam / Source
                var bySeam = dayRows
                    .GroupBy(x => string.IsNullOrWhiteSpace(x.Source) || x.Source == "-" ? "Lainnya" : x.Source.Trim())
                    .Select(g => new
                    {
                        seam = g.Key,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2),
                        grossTon = Math.Round(g.Sum(x => x.GrossWeight), 2),
                        avgNet = g.Any() ? Math.Round(g.Sum(x => x.NetWeight) / g.Count(), 2) : 0.0,
                        sharePct = totalNet > 0 ? Math.Round((g.Sum(x => x.NetWeight) / totalNet) * 100.0, 1) : 0.0
                    })
                    .OrderByDescending(x => x.netTon)
                    .ToList();

                var recentTransactions = dayRows.Take(40).Select(x => new
                {
                    transactionNumber = x.TransactionNumber,
                    enteredDate = x.EnteredDate,
                    scaleName = x.ScaleName,
                    vehicleName = x.VehicleName,
                    accountName = x.AccountName,
                    materialName = x.MaterialName,
                    grossWeight = Math.Round(x.GrossWeight, 2),
                    tareWeight = Math.Round(x.TareWeight, 2),
                    netWeight = Math.Round(x.NetWeight, 2),
                    lokasi = x.Lokasi,
                    source = x.Source,
                    dumping = x.Dumping,
                    operatorWb = x.OperatorWb,
                }).ToList();

                var payload = new
                {
                    status = true,
                    date = dateStr,
                    generatedAt = DateTime.UtcNow,
                    latestWeighing,
                    summary = new
                    {
                        totalNetTon = Math.Round(totalNet, 2),
                        totalGrossTon = Math.Round(totalGross, 2),
                        totalTrips,
                        avgNetPerTrip = avgNet,
                        activeTrucks,
                    },
                    hourlyTrend,
                    byContractor,
                    byScale,
                    byDumping,
                    byRoute,
                    bySeam,
                    recentTransactions,
                };

                // Cache 60 seconds so concurrent mobile users do not overload SQL Server
                _cache.Set(cacheKey, payload, TimeSpan.FromSeconds(60));
                return Ok(payload);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat data Jembatan Timbang: {ex.Message}"
                });
            }
        }

        [AllowAnonymous]
        [HttpGet("reports")]
        public async Task<IActionResult> GetReports(
            [FromQuery] string? date = null,
            [FromQuery] string? month = null,
            [FromQuery] bool refresh = false)
        {
            DateTime targetDate = DateTime.Today;
            if (!string.IsNullOrWhiteSpace(date) && DateTime.TryParse(date, out var parsedDate))
            {
                targetDate = parsedDate.Date;
            }

            DateTime targetMonthStart = new DateTime(targetDate.Year, targetDate.Month, 1);
            if (!string.IsNullOrWhiteSpace(month) && DateTime.TryParse($"{month}-01", out var parsedMonth))
            {
                targetMonthStart = new DateTime(parsedMonth.Year, parsedMonth.Month, 1);
            }
            DateTime targetMonthEnd = targetMonthStart.AddMonths(1);

            string dateStr = targetDate.ToString("yyyy-MM-dd");
            string monthStr = targetMonthStart.ToString("yyyy-MM");
            string cacheKey = $"WB_REPORTS_{dateStr}_{monthStr}";

            if (!refresh && _cache.TryGetValue(cacheKey, out object? cached) && cached != null)
            {
                return Ok(cached);
            }

            try
            {
                await using var conn = new SqlConnection(_connStr);
                await conn.OpenAsync();

                // 1. Hourly + Compliance summary for targetDate (includes void & manual flags)
                var hourlyReport = new List<object>();
                int dayValidTrips = 0, dayVoidTrips = 0, dayManualEntry = 0, dayAutoEntry = 0;
                int dayUnderload = 0, dayOptimal = 0, dayOverload = 0;
                double dayMinNet = 0, dayMaxNet = 0, dayTotalNet = 0, dayTotalGross = 0;

                const string dayComplianceSql = @"
                    SELECT
                        COUNT(*) AS TotalRows,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN 1 ELSE 0 END) AS ValidTrips,
                        SUM(CASE WHEN VoidDate IS NOT NULL THEN 1 ELSE 0 END) AS VoidTrips,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND ISNULL(IsManualEntry, 0) = 1 THEN 1 ELSE 0 END) AS ManualTrips,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND ISNULL(IsManualEntry, 0) = 0 THEN 1 ELSE 0 END) AS AutoTrips,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND NetWeight < 150 THEN 1 ELSE 0 END) AS UnderloadTrips,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight >= 150 AND NetWeight <= 200 THEN 1 ELSE 0 END) AS OptimalTrips,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 200 THEN 1 ELSE 0 END) AS OverloadTrips,
                        ISNULL(MIN(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight END), 0) AS MinNet,
                        ISNULL(MAX(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight END), 0) AS MaxNet,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight ELSE 0 END), 0) AS TotalNet,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN GrossWeight ELSE 0 END), 0) AS TotalGross
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE EnteredDate >= @startDt AND EnteredDate < @endDt;";

                await using (var cmd = new SqlCommand(dayComplianceSql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", targetDate);
                    cmd.Parameters.AddWithValue("@endDt", targetDate.AddDays(1));
                    await using var r = await cmd.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        dayValidTrips = r.IsDBNull(1) ? 0 : Convert.ToInt32(r[1]);
                        dayVoidTrips = r.IsDBNull(2) ? 0 : Convert.ToInt32(r[2]);
                        dayManualEntry = r.IsDBNull(3) ? 0 : Convert.ToInt32(r[3]);
                        dayAutoEntry = r.IsDBNull(4) ? 0 : Convert.ToInt32(r[4]);
                        dayUnderload = r.IsDBNull(5) ? 0 : Convert.ToInt32(r[5]);
                        dayOptimal = r.IsDBNull(6) ? 0 : Convert.ToInt32(r[6]);
                        dayOverload = r.IsDBNull(7) ? 0 : Convert.ToInt32(r[7]);
                        dayMinNet = r.IsDBNull(8) ? 0 : Convert.ToDouble(r[8]);
                        dayMaxNet = r.IsDBNull(9) ? 0 : Convert.ToDouble(r[9]);
                        dayTotalNet = r.IsDBNull(10) ? 0 : Convert.ToDouble(r[10]);
                        dayTotalGross = r.IsDBNull(11) ? 0 : Convert.ToDouble(r[11]);
                    }
                }

                const string hourlySql = @"
                    SELECT
                        DATEPART(HOUR, EnteredDate) AS Hr,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN 1 ELSE 0 END) AS Trips,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight ELSE 0 END), 0) AS NetTon,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN GrossWeight ELSE 0 END), 0) AS GrossTon,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND ISNULL(IsManualEntry, 0) = 1 THEN 1 ELSE 0 END) AS ManualTrips,
                        SUM(CASE WHEN VoidDate IS NOT NULL THEN 1 ELSE 0 END) AS VoidTrips
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE EnteredDate >= @startDt AND EnteredDate < @endDt
                    GROUP BY DATEPART(HOUR, EnteredDate)
                    ORDER BY Hr;";

                await using (var cmd = new SqlCommand(hourlySql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", targetDate);
                    cmd.Parameters.AddWithValue("@endDt", targetDate.AddDays(1));
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        int hr = Convert.ToInt32(r[0]);
                        int trips = Convert.ToInt32(r[1]);
                        double netTon = Convert.ToDouble(r[2]);
                        double grossTon = Convert.ToDouble(r[3]);
                        int manualTrips = Convert.ToInt32(r[4]);
                        int voidTrips = Convert.ToInt32(r[5]);
                        hourlyReport.Add(new
                        {
                            label = $"{hr:00}:00",
                            trips,
                            netTon = Math.Round(netTon, 2),
                            grossTon = Math.Round(grossTon, 2),
                            avgNet = trips > 0 ? Math.Round(netTon / trips, 2) : 0.0,
                            manualTrips,
                            voidTrips
                        });
                    }
                }

                // 2. Daily report for targetMonthStart
                var dailyReport = new List<object>();
                const string dailySql = @"
                    SELECT
                        CAST(EnteredDate AS DATE) AS Dt,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN 1 ELSE 0 END) AS Trips,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight ELSE 0 END), 0) AS NetTon,
                        ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN GrossWeight ELSE 0 END), 0) AS GrossTon,
                        SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND ISNULL(IsManualEntry, 0) = 1 THEN 1 ELSE 0 END) AS ManualTrips,
                        SUM(CASE WHEN VoidDate IS NOT NULL THEN 1 ELSE 0 END) AS VoidTrips,
                        COUNT(DISTINCT CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN VehicleName END) AS ActiveUnits
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE EnteredDate >= @mStart AND EnteredDate < @mEnd
                    GROUP BY CAST(EnteredDate AS DATE)
                    ORDER BY Dt DESC;";

                await using (var cmd = new SqlCommand(dailySql, conn))
                {
                    cmd.CommandTimeout = 25;
                    cmd.Parameters.AddWithValue("@mStart", targetMonthStart);
                    cmd.Parameters.AddWithValue("@mEnd", targetMonthEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        var dt = r.GetDateTime(0);
                        int trips = Convert.ToInt32(r[1]);
                        double netTon = Convert.ToDouble(r[2]);
                        double grossTon = Convert.ToDouble(r[3]);
                        int manualTrips = Convert.ToInt32(r[4]);
                        int voidTrips = Convert.ToInt32(r[5]);
                        int activeUnits = Convert.ToInt32(r[6]);
                        dailyReport.Add(new
                        {
                            label = dt.ToString("dd MMM"),
                            date = dt.ToString("yyyy-MM-dd"),
                            trips,
                            netTon = Math.Round(netTon, 2),
                            grossTon = Math.Round(grossTon, 2),
                            avgNet = trips > 0 ? Math.Round(netTon / trips, 2) : 0.0,
                            manualTrips,
                            voidTrips,
                            activeUnits
                        });
                    }
                }

                // 3. Monthly report (last 12 months) - cached 10 minutes
                var monthlyReport = await GetMonthlyReportCachedAsync(conn, refresh);

                // 4. Top 10 Units & Material breakdown for targetDate
                var topUnits = new List<object>();
                const string topUnitsSql = @"
                    SELECT TOP 10
                        VehicleName,
                        MAX(AccountName) AS Contractor,
                        COUNT(*) AS Trips,
                        SUM(NetWeight) AS NetTon
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL AND NetWeight > 0
                      AND EnteredDate >= @startDt AND EnteredDate < @endDt
                    GROUP BY VehicleName
                    ORDER BY NetTon DESC;";

                await using (var cmd = new SqlCommand(topUnitsSql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", targetDate);
                    cmd.Parameters.AddWithValue("@endDt", targetDate.AddDays(1));
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        topUnits.Add(new
                        {
                            unit = r.IsDBNull(0) ? "-" : r.GetString(0),
                            contractor = r.IsDBNull(1) ? "-" : r.GetString(1),
                            trips = Convert.ToInt32(r[2]),
                            netTon = Math.Round(Convert.ToDouble(r[3]), 2),
                        });
                    }
                }

                var byMaterial = new List<object>();
                const string matSql = @"
                    SELECT
                        ISNULL(MaterialName, 'Lainnya') AS MaterialName,
                        COUNT(*) AS Trips,
                        SUM(NetWeight) AS NetTon
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL AND NetWeight > 0
                      AND EnteredDate >= @startDt AND EnteredDate < @endDt
                    GROUP BY MaterialName
                    ORDER BY NetTon DESC;";

                await using (var cmd = new SqlCommand(matSql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", targetDate);
                    cmd.Parameters.AddWithValue("@endDt", targetDate.AddDays(1));
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        byMaterial.Add(new
                        {
                            name = r.GetString(0),
                            trips = Convert.ToInt32(r[1]),
                            netTon = Math.Round(Convert.ToDouble(r[2]), 2),
                        });
                    }
                }

                // Seam breakdown (Day & Month)
                var bySeamDay = new List<object>();
                const string seamDaySql = @"
                    SELECT
                        ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya') AS SeamName,
                        COUNT(*) AS Trips,
                        ISNULL(SUM(NetWeight), 0) AS NetTon,
                        ISNULL(SUM(GrossWeight), 0) AS GrossTon
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL AND NetWeight > 0
                      AND EnteredDate >= @startDt AND EnteredDate < @endDt
                    GROUP BY ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya')
                    ORDER BY NetTon DESC;";
                await using (var cmd = new SqlCommand(seamDaySql, conn))
                {
                    cmd.CommandTimeout = 20;
                    cmd.Parameters.AddWithValue("@startDt", targetDate);
                    cmd.Parameters.AddWithValue("@endDt", targetDate.AddDays(1));
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        int trips = Convert.ToInt32(r[1]);
                        double netTon = Convert.ToDouble(r[2]);
                        double grossTon = Convert.ToDouble(r[3]);
                        bySeamDay.Add(new
                        {
                            seam = r.GetString(0),
                            trips,
                            netTon = Math.Round(netTon, 2),
                            grossTon = Math.Round(grossTon, 2),
                            avgNet = trips > 0 ? Math.Round(netTon / trips, 2) : 0.0,
                            sharePct = dayTotalNet > 0 ? Math.Round((netTon / dayTotalNet) * 100.0, 1) : 0.0
                        });
                    }
                }

                var bySeamMonth = new List<object>();
                const string seamMonthSql = @"
                    SELECT
                        ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya') AS SeamName,
                        COUNT(*) AS Trips,
                        ISNULL(SUM(NetWeight), 0) AS NetTon,
                        ISNULL(SUM(GrossWeight), 0) AS GrossTon
                    FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                    WHERE VoidDate IS NULL AND NetWeight > 0
                      AND EnteredDate >= @mStart AND EnteredDate < @mEnd
                    GROUP BY ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya')
                    ORDER BY NetTon DESC;";
                await using (var cmd = new SqlCommand(seamMonthSql, conn))
                {
                    cmd.CommandTimeout = 25;
                    cmd.Parameters.AddWithValue("@mStart", targetMonthStart);
                    cmd.Parameters.AddWithValue("@mEnd", targetMonthEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    var rawSeamM = new List<(string Seam, int Trips, double Net, double Gross)>();
                    double totalMonthNet = 0;
                    while (await r.ReadAsync())
                    {
                        int tr = Convert.ToInt32(r[1]);
                        double nt = Convert.ToDouble(r[2]);
                        double gt = Convert.ToDouble(r[3]);
                        totalMonthNet += nt;
                        rawSeamM.Add((r.GetString(0), tr, nt, gt));
                    }
                    foreach (var s in rawSeamM)
                    {
                        bySeamMonth.Add(new
                        {
                            seam = s.Seam,
                            trips = s.Trips,
                            netTon = Math.Round(s.Net, 2),
                            grossTon = Math.Round(s.Gross, 2),
                            avgNet = s.Trips > 0 ? Math.Round(s.Net / s.Trips, 2) : 0.0,
                            sharePct = totalMonthNet > 0 ? Math.Round((s.Net / totalMonthNet) * 100.0, 1) : 0.0
                        });
                    }
                }

                // Route (Source / ROM -> Dumping) Day & Month
                var byRouteDay = await QueryRouteStatsAsync(conn, targetDate, targetDate.AddDays(1), dayTotalNet);
                var byRouteMonth = await QueryRouteStatsAsync(conn, targetMonthStart, targetMonthEnd, null);

                int totalDayAll = dayValidTrips + dayVoidTrips;
                var payload = new
                {
                    status = true,
                    date = dateStr,
                    month = monthStr,
                    generatedAt = DateTime.UtcNow,
                    compliance = new
                    {
                        validTrips = dayValidTrips,
                        voidTrips = dayVoidTrips,
                        validRatePct = totalDayAll > 0 ? Math.Round((dayValidTrips * 100.0) / totalDayAll, 1) : 100.0,
                        autoTrips = dayAutoEntry,
                        manualTrips = dayManualEntry,
                        autoRatePct = dayValidTrips > 0 ? Math.Round((dayAutoEntry * 100.0) / dayValidTrips, 1) : 100.0,
                        underloadTrips = dayUnderload,
                        optimalTrips = dayOptimal,
                        overloadTrips = dayOverload,
                        minNet = Math.Round(dayMinNet, 2),
                        maxNet = Math.Round(dayMaxNet, 2),
                        avgNet = dayValidTrips > 0 ? Math.Round(dayTotalNet / dayValidTrips, 2) : 0.0,
                        totalNet = Math.Round(dayTotalNet, 2),
                        totalGross = Math.Round(dayTotalGross, 2),
                    },
                    hourlyReport,
                    dailyReport,
                    monthlyReport,
                    topUnits,
                    byMaterial,
                    bySeamDay,
                    bySeamMonth,
                    byRouteDay,
                    byRouteMonth,
                };

                _cache.Set(cacheKey, payload, TimeSpan.FromMinutes(2));
                return Ok(payload);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat report timbangan: {ex.Message}"
                });
            }
        }

        private async Task<List<object>> QueryRouteStatsAsync(SqlConnection conn, DateTime startDt, DateTime endDt, double? knownTotalNet)
        {
            var raw = new List<(string Source, string Dumping, int Trips, double Net, double Gross)>();
            const string sql = @"
                SELECT
                    ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya') AS Src,
                    ISNULL(NULLIF(LTRIM(RTRIM(Dumping)), ''), 'Lainnya') AS Dmp,
                    COUNT(*) AS Trips,
                    ISNULL(SUM(NetWeight), 0) AS NetTon,
                    ISNULL(SUM(GrossWeight), 0) AS GrossTon
                FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                WHERE VoidDate IS NULL AND NetWeight > 0
                  AND EnteredDate >= @s AND EnteredDate < @e
                GROUP BY
                    ISNULL(NULLIF(LTRIM(RTRIM(Source)), ''), 'Lainnya'),
                    ISNULL(NULLIF(LTRIM(RTRIM(Dumping)), ''), 'Lainnya')
                ORDER BY NetTon DESC;";

            await using var cmd = new SqlCommand(sql, conn);
            cmd.CommandTimeout = 25;
            cmd.Parameters.AddWithValue("@s", startDt);
            cmd.Parameters.AddWithValue("@e", endDt);
            await using var r = await cmd.ExecuteReaderAsync();
            double sumNet = 0;
            while (await r.ReadAsync())
            {
                int tr = Convert.ToInt32(r[2]);
                double nt = Convert.ToDouble(r[3]);
                double gt = Convert.ToDouble(r[4]);
                sumNet += nt;
                raw.Add((r.GetString(0), r.GetString(1), tr, nt, gt));
            }

            double denom = knownTotalNet ?? sumNet;
            return raw.Take(25).Select(x => (object)new
            {
                source = x.Source,
                dumping = x.Dumping,
                trips = x.Trips,
                netTon = Math.Round(x.Net, 2),
                grossTon = Math.Round(x.Gross, 2),
                avgNet = x.Trips > 0 ? Math.Round(x.Net / x.Trips, 2) : 0.0,
                sharePct = denom > 0 ? Math.Round((x.Net / denom) * 100.0, 1) : 0.0
            }).ToList();
        }

        private async Task<List<object>> GetMonthlyReportCachedAsync(SqlConnection conn, bool refresh)
        {
            const string monthCacheKey = "WB_MONTHLY_12M_REPORT";
            if (!refresh && _cache.TryGetValue(monthCacheKey, out List<object>? cached) && cached != null)
            {
                return cached;
            }

            var list = new List<object>();
            var start12M = new DateTime(DateTime.Today.Year, DateTime.Today.Month, 1).AddMonths(-11);
            const string sql = @"
                SELECT
                    YEAR(EnteredDate) AS Yr,
                    MONTH(EnteredDate) AS Mo,
                    SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN 1 ELSE 0 END) AS Trips,
                    ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN NetWeight ELSE 0 END), 0) AS NetTon,
                    ISNULL(SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 THEN GrossWeight ELSE 0 END), 0) AS GrossTon,
                    SUM(CASE WHEN VoidDate IS NULL AND NetWeight > 0 AND ISNULL(IsManualEntry, 0) = 1 THEN 1 ELSE 0 END) AS ManualTrips,
                    SUM(CASE WHEN VoidDate IS NOT NULL THEN 1 ELSE 0 END) AS VoidTrips
                FROM dbo.tbl_m_WBPort WITH (NOLOCK)
                WHERE EnteredDate >= @start12M
                GROUP BY YEAR(EnteredDate), MONTH(EnteredDate)
                ORDER BY Yr DESC, Mo DESC;";

            await using var cmd = new SqlCommand(sql, conn);
            cmd.CommandTimeout = 30;
            cmd.Parameters.AddWithValue("@start12M", start12M);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                int yr = Convert.ToInt32(r[0]);
                int mo = Convert.ToInt32(r[1]);
                int trips = Convert.ToInt32(r[2]);
                double netTon = Convert.ToDouble(r[3]);
                double grossTon = Convert.ToDouble(r[4]);
                int manualTrips = Convert.ToInt32(r[5]);
                int voidTrips = Convert.ToInt32(r[6]);
                var dt = new DateTime(yr, mo, 1);

                list.Add(new
                {
                    label = dt.ToString("MMM yyyy"),
                    month = dt.ToString("yyyy-MM"),
                    trips,
                    netTon = Math.Round(netTon, 2),
                    grossTon = Math.Round(grossTon, 2),
                    avgNet = trips > 0 ? Math.Round(netTon / trips, 2) : 0.0,
                    manualTrips,
                    voidTrips
                });
            }

            _cache.Set(monthCacheKey, list, TimeSpan.FromMinutes(10));
            return list;
        }

        private sealed class WbRow
        {
            public string TransactionNumber { get; set; } = "-";
            public DateTime EnteredDate { get; set; }
            public string ScaleName { get; set; } = "Scale";
            public string VehicleName { get; set; } = "-";
            public string AccountName { get; set; } = "-";
            public string MaterialName { get; set; } = "-";
            public double GrossWeight { get; set; }
            public double TareWeight { get; set; }
            public double NetWeight { get; set; }
            public string Lokasi { get; set; } = "-";
            public string Source { get; set; } = "-";
            public string Dumping { get; set; } = "-";
            public string OperatorWb { get; set; } = "-";
        }
    }
}
