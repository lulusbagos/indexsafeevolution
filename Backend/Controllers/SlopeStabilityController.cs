using System.Net.Http;
using Indexsafe.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Caching.Memory;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/slope-stability")]
    [Authorize]
    public class SlopeStabilityController : ControllerBase
    {
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly IMemoryCache _cache;
        private readonly ILogger<SlopeStabilityController> _logger;

        private const string CacheKey = "SlopeStability_Display5_Json";
        private const string FallbackCacheKey = "SlopeStability_Display5_LastGood";
        private const string SourceUrl = "https://mbssap.indexim.id/Display/GetDisplay5Data";

        public SlopeStabilityController(
            IHttpClientFactory httpClientFactory,
            IMemoryCache cache,
            ILogger<SlopeStabilityController> logger)
        {
            _httpClientFactory = httpClientFactory;
            _cache = cache;
            _logger = logger;
        }

        [HttpGet("display5")]
        public async Task<IActionResult> GetDisplay5([FromQuery] bool refresh = false, CancellationToken ct = default)
        {
            if (!refresh && _cache.TryGetValue(CacheKey, out string? cachedJson) && !string.IsNullOrWhiteSpace(cachedJson))
            {
                return Content(cachedJson, "application/json");
            }

            try
            {
                var client = _httpClientFactory.CreateClient();
                client.Timeout = TimeSpan.FromSeconds(15);

                var targetUrl = refresh ? $"{SourceUrl}?refresh=true" : SourceUrl;
                using var response = await client.GetAsync(targetUrl, ct);
                if (!response.IsSuccessStatusCode)
                {
                    _logger.LogWarning("MBS Display5 returned HTTP {StatusCode}", (int)response.StatusCode);
                    if (_cache.TryGetValue(FallbackCacheKey, out string? staleJson) && !string.IsNullOrWhiteSpace(staleJson))
                    {
                        return Content(staleJson, "application/json");
                    }
                    return StatusCode((int)response.StatusCode, new
                    {
                        success = false,
                        message = $"Gagal mengambil data Display 5 (HTTP {(int)response.StatusCode})."
                    });
                }

                var json = await response.Content.ReadAsStringAsync(ct);
                if (string.IsNullOrWhiteSpace(json))
                {
                    if (_cache.TryGetValue(FallbackCacheKey, out string? staleJson) && !string.IsNullOrWhiteSpace(staleJson))
                    {
                        return Content(staleJson, "application/json");
                    }
                    return StatusCode(502, new { success = false, message = "Respon Display 5 kosong." });
                }

                _cache.Set(CacheKey, json, TimeSpan.FromSeconds(30));
                _cache.Set(FallbackCacheKey, json, TimeSpan.FromMinutes(30));

                return Content(json, "application/json");
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error fetching Display 5 data from {Url}", SourceUrl);
                if (_cache.TryGetValue(FallbackCacheKey, out string? staleJson) && !string.IsNullOrWhiteSpace(staleJson))
                {
                    return Content(staleJson, "application/json");
                }
                return StatusCode(502, new
                {
                    success = false,
                    message = "Tidak dapat terhubung ke server WEB MBS /Display5."
                });
            }
        }

        [HttpPost("send-24h-reminder")]
        public async Task<IActionResult> Send24HourReminder(
            [FromServices] SlopeStabilityReminderService reminderService,
            [FromQuery] bool force = false,
            CancellationToken ct = default)
        {
            var (notified, fcmSent, summary) = await reminderService.Send24HourRemindersAsync(force, ct);
            return Ok(new
            {
                status = true,
                recipientsNotified = notified,
                fcmSent,
                summary
            });
        }
    }
}
