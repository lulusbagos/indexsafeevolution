using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/menu-access")]
    public class MenuAccessController : ControllerBase
    {
        private readonly string _connStr;

        private static readonly string[] DefaultMenus =
        {
            "SAP",
            "OHS",
            "PERFORMANCE_HUB",
            "DOKUMEN_MANAGEMENT",
            "ONE_DB_EVOLUTION"
        };

        public MenuAccessController(IConfiguration config)
        {
            _connStr = config.GetConnectionString("DefaultConnection") ?? "";
        }

        [AllowAnonymous]
        [HttpGet]
        public async Task<IActionResult> GetMenuAccess([FromQuery] string? nik = null)
        {
            string resolvedNik = (nik ?? User?.FindFirst("nik")?.Value ?? User?.Identity?.Name ?? "").Trim();
            var allowed = new HashSet<string>(DefaultMenus, StringComparer.OrdinalIgnoreCase);

            if (string.IsNullOrWhiteSpace(resolvedNik) || string.IsNullOrWhiteSpace(_connStr))
            {
                return Ok(new
                {
                    status = true,
                    nik = resolvedNik,
                    allowedMenus = allowed.ToList()
                });
            }

            try
            {
                await using var conn = new SqlConnection(_connStr);
                await conn.OpenAsync();

                const string sql = @"
                    IF OBJECT_ID('dbo.tbl_m_menu_akses', 'U') IS NOT NULL
                    BEGIN
                        SELECT UPPER(LTRIM(RTRIM(menu_code))) AS menu_code, is_active
                        FROM dbo.tbl_m_menu_akses
                        WHERE LTRIM(RTRIM(nik)) = @nik;
                    END";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@nik", resolvedNik);

                await using var reader = await cmd.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                {
                    string code = reader.IsDBNull(0) ? "" : reader.GetString(0).Trim().ToUpperInvariant();
                    bool isActive = !reader.IsDBNull(1) && reader.GetBoolean(1);
                    if (string.IsNullOrEmpty(code)) continue;

                    if (isActive)
                        allowed.Add(code);
                    else
                        allowed.Remove(code);
                }

                return Ok(new
                {
                    status = true,
                    nik = resolvedNik,
                    allowedMenus = allowed.ToList()
                });
            }
            catch (Exception ex)
            {
                // Safe fallback to defaults if DB query fails
                return Ok(new
                {
                    status = true,
                    nik = resolvedNik,
                    allowedMenus = allowed.ToList(),
                    warning = ex.Message
                });
            }
        }
    }
}
