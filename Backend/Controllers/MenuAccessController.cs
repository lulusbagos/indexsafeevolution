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

                // 1. Read user-specific rules from tbl_m_menu_akses
                var activeOverrides = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                var deniedOverrides = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

                const string sql = @"
                    IF OBJECT_ID('dbo.tbl_m_menu_akses', 'U') IS NOT NULL
                    BEGIN
                        SELECT UPPER(LTRIM(RTRIM(menu_code))) AS menu_code, is_active
                        FROM dbo.tbl_m_menu_akses
                        WHERE LTRIM(RTRIM(nik)) = @nik;
                    END";

                await using (var cmd = new SqlCommand(sql, conn))
                {
                    cmd.Parameters.AddWithValue("@nik", resolvedNik);
                    await using var reader = await cmd.ExecuteReaderAsync();
                    while (await reader.ReadAsync())
                    {
                        string code = reader.IsDBNull(0) ? "" : reader.GetString(0).Trim().ToUpperInvariant();
                        bool isActive = !reader.IsDBNull(1) && reader.GetBoolean(1);
                        if (string.IsNullOrEmpty(code)) continue;

                        if (isActive)
                            activeOverrides.Add(code);
                        else
                            deniedOverrides.Add(code);
                    }
                }

                // 1b. Auto-grant DOKUMEN_MANAGEMENT for active PT INDEXIM COALINDO Managers & Kepala Teknik Tambang (incl. Maryadi)
                const string autoDocSql = @"
                    IF OBJECT_ID('dbo.vw_karyawan', 'V') IS NOT NULL
                    BEGIN
                        SELECT TOP 1 1
                        FROM dbo.vw_karyawan k
                        LEFT JOIN dbo.vw_perusahaan c ON k.id_perusahaan = c.perusahaan_id
                        LEFT JOIN dbo.vw_jabatan j ON k.id_jabatan = j.jabatan_id
                        WHERE k.status_aktif = 1
                          AND LTRIM(RTRIM(k.no_nik)) = @nik
                          AND (
                              (UPPER(ISNULL(c.nama_perusahaan, '')) LIKE '%INDEXIM COALINDO%'
                               AND (UPPER(ISNULL(j.nama_jabatan, '')) LIKE '%MANAGER%' OR UPPER(ISNULL(j.nama_jabatan, '')) LIKE '%KEPALA TEKNIK TAMBANG%'))
                              OR LTRIM(RTRIM(k.no_nik)) = '21031770292'
                          );
                    END";
                await using (var autoCmd = new SqlCommand(autoDocSql, conn))
                {
                    autoCmd.Parameters.AddWithValue("@nik", resolvedNik);
                    var hasAutoDoc = await autoCmd.ExecuteScalarAsync();
                    if (hasAutoDoc != null && !deniedOverrides.Contains("DOKUMEN_MANAGEMENT"))
                    {
                        activeOverrides.Add("DOKUMEN_MANAGEMENT");
                    }
                }

                // 1c. Auto-grant XMINE_SLOPE_RADAR (+ X_MINE) untuk 7 departemen yang ditunjuk
                const string autoSlopeSql = @"
                    IF OBJECT_ID('dbo.vw_karyawan', 'V') IS NOT NULL AND OBJECT_ID('dbo.vw_departemen', 'V') IS NOT NULL
                    BEGIN
                        SELECT TOP 1 1
                        FROM dbo.vw_karyawan k
                        JOIN dbo.vw_departemen d ON k.id_departemen = d.departemen_id
                        WHERE k.status_aktif = 1
                          AND LTRIM(RTRIM(k.no_nik)) = @nik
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
                await using (var slopeCmd = new SqlCommand(autoSlopeSql, conn))
                {
                    slopeCmd.Parameters.AddWithValue("@nik", resolvedNik);
                    var hasSlopeDept = await slopeCmd.ExecuteScalarAsync();
                    if (hasSlopeDept != null)
                    {
                        if (!deniedOverrides.Contains("XMINE_SLOPE_RADAR"))
                            activeOverrides.Add("XMINE_SLOPE_RADAR");
                        if (!deniedOverrides.Contains("X_MINE"))
                            activeOverrides.Add("X_MINE");
                    }
                }

                // 1d. Auto-grant XMINE_ALL untuk departemen SYSTEM INTEGRATIONS
                const string autoSysIntSql = @"
                    IF OBJECT_ID('dbo.vw_karyawan', 'V') IS NOT NULL AND OBJECT_ID('dbo.vw_departemen', 'V') IS NOT NULL
                    BEGIN
                        SELECT TOP 1 1
                        FROM dbo.vw_karyawan k
                        JOIN dbo.vw_departemen d ON k.id_departemen = d.departemen_id
                        WHERE k.status_aktif = 1
                          AND LTRIM(RTRIM(k.no_nik)) = @nik
                          AND UPPER(LTRIM(RTRIM(d.nama_departemen))) IN ('SYSTEM INTEGRATIONS', 'SYSTEM INTEGRATION');
                    END";
                await using (var sysIntCmd = new SqlCommand(autoSysIntSql, conn))
                {
                    sysIntCmd.Parameters.AddWithValue("@nik", resolvedNik);
                    var hasSysInt = await sysIntCmd.ExecuteScalarAsync();
                    if (hasSysInt != null && !deniedOverrides.Contains("XMINE_ALL"))
                    {
                        activeOverrides.Add("XMINE_ALL");
                    }
                }

                // 2. Read master hierarchy to expand stage wildcards (e.g. XMINE_CPP, XMINE_BARGE, XMINE_PORT, XMINE_ALL)
                var childrenByParent = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
                var allXmineLeafCodes = new List<string>();

                const string masterSql = @"
                    IF OBJECT_ID('dbo.tbl_m_menu_master', 'U') IS NOT NULL
                    BEGIN
                        SELECT UPPER(LTRIM(RTRIM(menu_code))), UPPER(LTRIM(RTRIM(ISNULL(parent_code, ''))))
                        FROM dbo.tbl_m_menu_master;
                    END";

                await using (var cmd = new SqlCommand(masterSql, conn))
                await using (var reader = await cmd.ExecuteReaderAsync())
                {
                    while (await reader.ReadAsync())
                    {
                        string code = reader.GetString(0);
                        string parent = reader.GetString(1);
                        if (!string.IsNullOrEmpty(parent))
                        {
                            if (!childrenByParent.TryGetValue(parent, out var list))
                            {
                                list = new List<string>();
                                childrenByParent[parent] = list;
                            }
                            list.Add(code);

                            if (code.StartsWith("XMINE_", StringComparison.OrdinalIgnoreCase) &&
                                !code.Equals("XMINE_ALL", StringComparison.OrdinalIgnoreCase))
                            {
                                allXmineLeafCodes.Add(code);
                            }
                        }
                    }
                }

                // Alias XMINE_PORT -> XMINE_BARGE
                if (activeOverrides.Contains("XMINE_PORT"))
                {
                    activeOverrides.Add("XMINE_BARGE");
                }

                // Apply active codes & expand wildcards
                foreach (var code in activeOverrides)
                {
                    allowed.Add(code);

                    if (code.Equals("XMINE_ALL", StringComparison.OrdinalIgnoreCase))
                    {
                        allowed.Add("X_MINE");
                        foreach (var leaf in allXmineLeafCodes)
                            allowed.Add(leaf);
                    }
                    else if (childrenByParent.TryGetValue(code, out var children))
                    {
                        foreach (var child in children)
                            allowed.Add(child);
                    }

                    if (code.StartsWith("XMINE_", StringComparison.OrdinalIgnoreCase))
                    {
                        allowed.Add("X_MINE");
                    }
                }

                // Apply explicit denies last so admin can exclude specific items from a wildcard
                foreach (var denied in deniedOverrides)
                {
                    allowed.Remove(denied);
                }

                return Ok(new
                {
                    status = true,
                    nik = resolvedNik,
                    allowedMenus = allowed.OrderBy(x => x).ToList()
                });
            }
            catch (Exception ex)
            {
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
