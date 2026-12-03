using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/seaway")]
    public class SeaWayController : ControllerBase
    {
        private readonly string _connStr;
        private readonly IMemoryCache _cache;

        public SeaWayController(IConfiguration config, IMemoryCache cache)
        {
            _connStr = config.GetConnectionString("SeaWayConnection")
                ?? "Host=172.16.1.96;Database=DB_SEA_WAY;Username=postgres;Password=index.123;Pooling=true;Maximum Pool Size=20;Timeout=10;";
            _cache = cache;
        }

        [AllowAnonymous]
        [HttpGet("vessels")]
        public async Task<IActionResult> GetVessels([FromQuery] bool refresh = false)
        {
            const string cacheKey = "SEAWAY_VESSELS_LIST";
            if (!refresh && _cache.TryGetValue(cacheKey, out object? cached) && cached != null)
            {
                return Ok(cached);
            }

            try
            {
                await using var conn = new NpgsqlConnection(_connStr);
                await conn.OpenAsync();

                const string sql = @"
                    SELECT
                        u.unit_id,
                        u.unit_code,
                        u.unit_name,
                        u.device_idno,
                        u.unit_type,
                        u.unit_detail,
                        u.is_active,
                        h.latitude,
                        h.longitude,
                        h.speed_knots,
                        h.heading_deg,
                        h.recorded_at
                    FROM public.tbl_m_unit u
                    LEFT JOIN LATERAL (
                        SELECT latitude, longitude, speed_knots, heading_deg, recorded_at
                        FROM public.tbl_m_history_track
                        WHERE unit_id = u.unit_id
                        ORDER BY recorded_at DESC
                        LIMIT 1
                    ) h ON TRUE
                    ORDER BY u.unit_id;";

                var vessels = new List<VesselDto>();
                var nowUtc = DateTime.UtcNow;

                await using var cmd = new NpgsqlCommand(sql, conn);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    bool dbActive = !r.IsDBNull(6) && r.GetBoolean(6);
                    double? lat = r.IsDBNull(7) ? null : r.GetDouble(7);
                    double? lon = r.IsDBNull(8) ? null : r.GetDouble(8);
                    double speed = r.IsDBNull(9) ? 0.0 : r.GetDouble(9);
                    int heading = r.IsDBNull(10) ? 0 : r.GetInt32(10);
                    DateTime? recordedAt = r.IsDBNull(11) ? null : DateTime.SpecifyKind(r.GetDateTime(11), DateTimeKind.Utc);

                    bool signalFresh = recordedAt.HasValue && (nowUtc - recordedAt.Value).TotalHours <= 6;
                    bool isOnline = dbActive && signalFresh && lat.HasValue && lon.HasValue;

                    string navStatus = !isOnline
                        ? "Non-Aktif"
                        : (speed >= 0.4 ? "Berlayar" : "Labuh / Standby");

                    vessels.Add(new VesselDto
                    {
                        UnitId = r.GetInt32(0),
                        UnitCode = r.IsDBNull(1) ? "" : r.GetString(1),
                        UnitName = r.IsDBNull(2) ? "" : r.GetString(2),
                        DeviceIdno = r.IsDBNull(3) ? "" : r.GetString(3),
                        UnitType = r.IsDBNull(4) ? "Merchant Vessel" : r.GetString(4),
                        UnitDetail = r.IsDBNull(5) ? "" : r.GetString(5),
                        IsActive = isOnline,
                        NavStatus = navStatus,
                        Latitude = lat,
                        Longitude = lon,
                        SpeedKnots = Math.Round(speed, 2),
                        HeadingDeg = heading,
                        RecordedAt = recordedAt
                    });
                }

                var payload = new
                {
                    status = true,
                    generatedAt = nowUtc,
                    summary = new
                    {
                        total = vessels.Count,
                        activeCount = vessels.Count(v => v.IsActive),
                        inactiveCount = vessels.Count(v => !v.IsActive),
                        movingCount = vessels.Count(v => v.IsActive && v.SpeedKnots >= 0.4),
                        anchoredCount = vessels.Count(v => v.IsActive && v.SpeedKnots < 0.4),
                    },
                    vessels
                };

                _cache.Set(cacheKey, payload, TimeSpan.FromSeconds(30));
                return Ok(payload);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat data Sea Way: {ex.Message}"
                });
            }
        }

        [AllowAnonymous]
        [HttpGet("track")]
        public async Task<IActionResult> GetVesselTrack(
            [FromQuery] int unitId,
            [FromQuery] int hours = 24,
            [FromQuery] bool refresh = false)
        {
            if (unitId <= 0)
            {
                return BadRequest(new { status = false, message = "unitId tidak valid." });
            }

            hours = Math.Clamp(hours, 1, 72);
            string cacheKey = $"SEAWAY_TRACK_{unitId}_{hours}";
            if (!refresh && _cache.TryGetValue(cacheKey, out object? cached) && cached != null)
            {
                return Ok(cached);
            }

            try
            {
                await using var conn = new NpgsqlConnection(_connStr);
                await conn.OpenAsync();

                var cutoffUtc = DateTime.UtcNow.AddHours(-hours);
                const string sql = @"
                    SELECT latitude, longitude, speed_knots, heading_deg, recorded_at
                    FROM public.tbl_m_history_track
                    WHERE unit_id = @unitId
                      AND recorded_at >= @cutoff
                    ORDER BY recorded_at ASC;";

                var rawPoints = new List<TrackPt>();
                await using var cmd = new NpgsqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("unitId", unitId);
                cmd.Parameters.AddWithValue("cutoff", cutoffUtc);

                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    if (r.IsDBNull(0) || r.IsDBNull(1)) continue;
                    rawPoints.Add(new TrackPt
                    {
                        Latitude = r.GetDouble(0),
                        Longitude = r.GetDouble(1),
                        SpeedKnots = r.IsDBNull(2) ? 0.0 : Math.Round(r.GetDouble(2), 2),
                        HeadingDeg = r.IsDBNull(3) ? 0 : r.GetInt32(3),
                        RecordedAt = DateTime.SpecifyKind(r.GetDateTime(4), DateTimeKind.Utc)
                    });
                }

                // Compute total distance in Nautical Miles & speed stats
                double totalNm = 0.0;
                double maxSpeed = rawPoints.Count > 0 ? rawPoints.Max(p => p.SpeedKnots) : 0.0;
                double avgSpeed = rawPoints.Count > 0 ? Math.Round(rawPoints.Average(p => p.SpeedKnots), 2) : 0.0;
                for (int i = 1; i < rawPoints.Count; i++)
                {
                    totalNm += HaversineNm(
                        rawPoints[i - 1].Latitude, rawPoints[i - 1].Longitude,
                        rawPoints[i].Latitude, rawPoints[i].Longitude);
                }

                // Downsample to <= 240 points for lightweight mobile Leaflet rendering
                const int maxPts = 240;
                List<TrackPt> sampled;
                if (rawPoints.Count <= maxPts)
                {
                    sampled = rawPoints;
                }
                else
                {
                    sampled = new List<TrackPt>(maxPts);
                    int step = Math.Max(1, rawPoints.Count / maxPts);
                    for (int i = 0; i < rawPoints.Count; i += step)
                    {
                        sampled.Add(rawPoints[i]);
                    }
                    if (sampled[^1].RecordedAt != rawPoints[^1].RecordedAt)
                    {
                        sampled.Add(rawPoints[^1]);
                    }
                }

                var payload = new
                {
                    status = true,
                    unitId,
                    hours,
                    totalRawPoints = rawPoints.Count,
                    distanceNm = Math.Round(totalNm, 2),
                    maxSpeed = Math.Round(maxSpeed, 2),
                    avgSpeed,
                    points = sampled
                };

                _cache.Set(cacheKey, payload, TimeSpan.FromSeconds(30));
                return Ok(payload);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat histori kapal: {ex.Message}"
                });
            }
        }

        [AllowAnonymous]
        [HttpGet("tracks-all")]
        public async Task<IActionResult> GetAllTracks(
            [FromQuery] int hours = 24,
            [FromQuery] bool refresh = false)
        {
            hours = Math.Clamp(hours, 1, 72);
            string cacheKey = $"SEAWAY_TRACKS_ALL_{hours}";
            if (!refresh && _cache.TryGetValue(cacheKey, out object? cached) && cached != null)
            {
                return Ok(cached);
            }

            try
            {
                await using var conn = new NpgsqlConnection(_connStr);
                await conn.OpenAsync();

                var cutoffUtc = DateTime.UtcNow.AddHours(-hours);
                const string sql = @"
                    SELECT unit_id, latitude, longitude
                    FROM public.tbl_m_history_track
                    WHERE recorded_at >= @cutoff
                      AND latitude IS NOT NULL
                      AND longitude IS NOT NULL
                    ORDER BY unit_id, recorded_at ASC;";

                var grouped = new Dictionary<int, List<double[]>>();
                await using var cmd = new NpgsqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("cutoff", cutoffUtc);

                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    int uid = r.GetInt32(0);
                    double lat = r.GetDouble(1);
                    double lon = r.GetDouble(2);
                    if (!grouped.TryGetValue(uid, out var list))
                    {
                        list = new List<double[]>();
                        grouped[uid] = list;
                    }
                    list.Add(new[] { lat, lon });
                }

                var tracks = grouped.Select(kv =>
                {
                    var pts = kv.Value;
                    const int maxPts = 80;
                    List<double[]> sampled;
                    if (pts.Count <= maxPts)
                    {
                        sampled = pts;
                    }
                    else
                    {
                        sampled = new List<double[]>(maxPts);
                        int step = Math.Max(1, pts.Count / maxPts);
                        for (int i = 0; i < pts.Count; i += step) sampled.Add(pts[i]);
                        if (sampled[^1] != pts[^1]) sampled.Add(pts[^1]);
                    }
                    return new { unitId = kv.Key, points = sampled };
                }).ToList();

                var payload = new { status = true, hours, tracks };
                _cache.Set(cacheKey, payload, TimeSpan.FromSeconds(30));
                return Ok(payload);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    status = false,
                    message = $"Gagal memuat histori seluruh kapal: {ex.Message}"
                });
            }
        }

        private static double HaversineNm(double lat1, double lon1, double lat2, double lon2)
        {
            const double earthRadiusNm = 3440.065;
            double dLat = (lat2 - lat1) * Math.PI / 180.0;
            double dLon = (lon2 - lon1) * Math.PI / 180.0;
            double a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
                       Math.Cos(lat1 * Math.PI / 180.0) * Math.Cos(lat2 * Math.PI / 180.0) *
                       Math.Sin(dLon / 2) * Math.Sin(dLon / 2);
            double c = 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
            return earthRadiusNm * c;
        }

        private sealed class VesselDto
        {
            public int UnitId { get; set; }
            public string UnitCode { get; set; } = "";
            public string UnitName { get; set; } = "";
            public string DeviceIdno { get; set; } = "";
            public string UnitType { get; set; } = "";
            public string UnitDetail { get; set; } = "";
            public bool IsActive { get; set; }
            public string NavStatus { get; set; } = "";
            public double? Latitude { get; set; }
            public double? Longitude { get; set; }
            public double SpeedKnots { get; set; }
            public int HeadingDeg { get; set; }
            public DateTime? RecordedAt { get; set; }
        }

        private sealed class TrackPt
        {
            public double Latitude { get; set; }
            public double Longitude { get; set; }
            public double SpeedKnots { get; set; }
            public int HeadingDeg { get; set; }
            public DateTime RecordedAt { get; set; }
        }
    }
}
