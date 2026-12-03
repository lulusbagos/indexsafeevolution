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
                    .GroupBy(x => x.Dumping)
                    .Select(g => new
                    {
                        name = g.Key,
                        trips = g.Count(),
                        netTon = Math.Round(g.Sum(x => x.NetWeight), 2)
                    })
                    .OrderByDescending(x => x.netTon)
                    .Take(8)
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
