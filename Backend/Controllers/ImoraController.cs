using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Authorization;
using Microsoft.Extensions.Caching.Memory;
using System.Text.Json.Nodes;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    [AllowAnonymous]
    public class ImoraController : ControllerBase
    {
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly IMemoryCache _cache;
        private const string CacheKey = "IMORA_FORECAST_CACHE_API_V1";
        private static string? _lastKnownPayload = null;
        private static DateTime? _lastFetchTime = null;

        public ImoraController(IHttpClientFactory httpClientFactory, IMemoryCache cache)
        {
            _httpClientFactory = httpClientFactory;
            _cache = cache;
        }

        [HttpGet("forecast")]
        public async Task<IActionResult> GetForecast()
        {
            if (_cache.TryGetValue(CacheKey, out string? cachedJson) && !string.IsNullOrEmpty(cachedJson))
            {
                return Content(cachedJson, "application/json");
            }

            try
            {
                var client = _httpClientFactory.CreateClient();
                client.Timeout = TimeSpan.FromSeconds(10);
                client.DefaultRequestHeaders.Add("User-Agent", "Indexsafe-Api-Imora/1.0");

                // 1. Fetch from primary IMORA upstream
                var response = await client.GetAsync("https://imora.indexim.id/api/v1/forecast");
                if (response.IsSuccessStatusCode)
                {
                    var json = await response.Content.ReadAsStringAsync();

                    // Inject OFFICE PT INDEXIM COALINDO (0.891809, 117.808226) if not present
                    try
                    {
                        var root = JsonNode.Parse(json);
                        if (root?["results"] is JsonArray resultsArray)
                        {
                            bool hasOffice = false;
                            foreach (var item in resultsArray)
                            {
                                var pointName = item?["point"]?["name"]?.ToString() ?? "";
                                if (pointName.Contains("OFFICE", StringComparison.OrdinalIgnoreCase))
                                {
                                    hasOffice = true;
                                    break;
                                }
                            }

                            if (!hasOffice)
                            {
                                var officeForecastNode = await FetchOfficeForecastAsync(client);
                                if (officeForecastNode != null)
                                {
                                    var officeNode = new JsonObject
                                    {
                                        ["point"] = new JsonObject
                                        {
                                            ["name"] = "OFFICE PT INDEXIM COALINDO",
                                            ["latitude"] = 0.891809,
                                            ["longitude"] = 117.808226,
                                            ["isOffice"] = true
                                        },
                                        ["forecast"] = officeForecastNode
                                    };
                                    resultsArray.Insert(0, officeNode);
                                    json = root.ToJsonString();
                                }
                            }
                        }
                    }
                    catch
                    {
                        // Fallback to original json if transformation fails
                    }

                    // Cache for 5 minutes per IMORA telemetry specification
                    _cache.Set(CacheKey, json, TimeSpan.FromMinutes(5));
                    _lastKnownPayload = json;
                    _lastFetchTime = DateTime.UtcNow;

                    return Content(json, "application/json");
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[ImoraController] Error fetching forecast: {ex.Message}");
            }

            // Fallback 1: Return last known good payload if available
            if (!string.IsNullOrEmpty(_lastKnownPayload))
            {
                return Content(_lastKnownPayload, "application/json");
            }

            // Fallback 2: Try MBS SAP Web proxy
            try
            {
                var client = _httpClientFactory.CreateClient();
                client.Timeout = TimeSpan.FromSeconds(8);
                var mbsRes = await client.GetAsync("https://mbssap.indexim.id/EarlyWarning/GetForecast");
                if (mbsRes.IsSuccessStatusCode)
                {
                    var mbsJson = await mbsRes.Content.ReadAsStringAsync();
                    _lastKnownPayload = mbsJson;
                    _lastFetchTime = DateTime.UtcNow;
                    _cache.Set(CacheKey, mbsJson, TimeSpan.FromMinutes(5));
                    return Content(mbsJson, "application/json");
                }
            }
            catch
            {
                // Fallthrough
            }

            return StatusCode(503, new
            {
                provider = "IMORA",
                error = "Data telemetri curah hujan dan prakiraan cuaca IMORA sedang tidak tersedia sementara waktu.",
                last_updated = _lastFetchTime
            });
        }

        private async Task<JsonNode?> FetchOfficeForecastAsync(HttpClient client)
        {
            try
            {
                const string officeUrl = "https://api.open-meteo.com/v1/forecast?latitude=0.891809&longitude=117.808226&hourly=temperature_2m,relative_humidity_2m,precipitation,precipitation_probability,weather_code,wind_speed_10m,wind_gusts_10m,uv_index,apparent_temperature&timezone=Asia/Makassar";
                var officeResponse = await client.GetAsync(officeUrl);
                if (officeResponse.IsSuccessStatusCode)
                {
                    var stream = await officeResponse.Content.ReadAsStreamAsync();
                    return await JsonNode.ParseAsync(stream);
                }
            }
            catch
            {
                // Non-critical fallback
            }
            return null;
        }
    }
}
