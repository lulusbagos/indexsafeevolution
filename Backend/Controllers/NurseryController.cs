using System.Security.Claims;
using System.Text.Json;
using Indexsafe.Api.Data;
using Indexsafe.Api.Models;
using Indexsafe.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/nursery")]
    [Authorize]
    public class NurseryController : ControllerBase
    {
        private readonly string _nursariConn;
        private readonly AppDbContext _sapContext;
        private readonly ImageUploadService _imageUploadService;

        public NurseryController(IConfiguration config, AppDbContext sapContext, ImageUploadService imageUploadService)
        {
            _nursariConn = config.GetConnectionString("NursariConnection")
                ?? throw new InvalidOperationException("NursariConnection not configured.");
            _sapContext = sapContext;
            _imageUploadService = imageUploadService;
        }

        private string CurrentNik => User.FindFirst("Nik")?.Value
            ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value
            ?? "";

        private string CurrentName => User.FindFirst("Nama")?.Value
            ?? User.FindFirst(ClaimTypes.Name)?.Value
            ?? CurrentNik;

        // Hirarki Approval Nursery & Revegetasi (Utama & Backup)
        private static readonly (string Nik, string Nama)[] SpvApprovers = new[]
        {
            ("26112001205", "Ermie Renita"),
            ("22111940704", "Moch. Weldy Novian Arif F."),
        };

        private static readonly (string Nik, string Nama)[] SuptApprovers = new[]
        {
            ("18101860174", "Albertus Arief Wibisono"),
            ("23091810864", "Faisyal Ansyar"),
        };

        private static readonly (string Nik, string Nama)[] ManagerApprovers = new[]
        {
            ("15011810033", "Aristya Ferdian"),
            ("18101860174", "Albertus Arief Wibisono"),
        };

        private static bool IsInApproverGroup(string nik, (string Nik, string Nama)[] group)
        {
            if (string.IsNullOrWhiteSpace(nik)) return false;
            var clean = nik.Trim();
            return group.Any(g => string.Equals(g.Nik, clean, StringComparison.OrdinalIgnoreCase));
        }

        private async Task NotifyApproverGroupAsync((string Nik, string Nama)[] group, string title, string message, string? extraNik = null)
        {
            var sent = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!string.IsNullOrWhiteSpace(extraNik))
            {
                sent.Add(extraNik.Trim());
                await SendSapNotificationAsync(extraNik.Trim(), title, message, "nursery");
            }
            foreach (var person in group)
            {
                if (sent.Add(person.Nik))
                {
                    await SendSapNotificationAsync(person.Nik, title, message, "nursery");
                }
            }
        }

        private async Task EnsureExtendedColumnsAsync(SqlConnection conn)
        {
            const string sql = @"
                IF COL_LENGTH('dbo.tbl_t_revegetasi_harian', 'perusahaan') IS NULL
                    ALTER TABLE dbo.tbl_t_revegetasi_harian ADD perusahaan NVARCHAR(150) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL, approved_at DATETIME2 NULL;
                IF COL_LENGTH('dbo.tbl_t_revegetasi_harian', 'crew_niks') IS NULL
                    ALTER TABLE dbo.tbl_t_revegetasi_harian ADD crew_niks NVARCHAR(500) NULL;
                IF COL_LENGTH('dbo.tbl_t_revegetasi_harian', 'team') IS NULL
                    ALTER TABLE dbo.tbl_t_revegetasi_harian ADD team NVARCHAR(30) NULL, aktivitas_json NVARCHAR(MAX) NULL, aktivitas_tambahan NVARCHAR(1000) NULL, foto_dokumentasi_json NVARCHAR(MAX) NULL, approved_supt_by NVARCHAR(150) NULL, approved_supt_at DATETIME2 NULL, approved_mgr_by NVARCHAR(150) NULL, approved_mgr_at DATETIME2 NULL;
                IF COL_LENGTH('dbo.tbl_t_revegetasi_detail_spesies', 'material_id') IS NULL
                    ALTER TABLE dbo.tbl_t_revegetasi_detail_spesies ADD material_id INT NULL, kategori NVARCHAR(40) NULL;
                IF COL_LENGTH('dbo.tbl_t_nursery_harian', 'perusahaan') IS NULL
                    ALTER TABLE dbo.tbl_t_nursery_harian ADD perusahaan NVARCHAR(150) NULL, pic_nik NVARCHAR(30) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL;
                IF COL_LENGTH('dbo.tbl_t_nursery_harian', 'kategori_tx') IS NULL
                    ALTER TABLE dbo.tbl_t_nursery_harian ADD kategori_tx NVARCHAR(60) NULL, detail_tx NVARCHAR(120) NULL, jenis_item NVARCHAR(60) NULL, material_id INT NULL, approved_supt_by NVARCHAR(150) NULL, approved_supt_at DATETIME2 NULL, approved_mgr_by NVARCHAR(150) NULL, approved_mgr_at DATETIME2 NULL;
                IF EXISTS (
                    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
                    WHERE TABLE_NAME = 'tbl_t_nursery_harian' AND COLUMN_NAME = 'spesies_id' AND IS_NULLABLE = 'NO'
                )
                    ALTER TABLE dbo.tbl_t_nursery_harian ALTER COLUMN spesies_id INT NULL;
                IF COL_LENGTH('dbo.tbl_t_permintaan_bibit', 'pemohon_nik') IS NULL
                    ALTER TABLE dbo.tbl_t_permintaan_bibit ADD pemohon_nik NVARCHAR(30) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL, approved_nama NVARCHAR(120) NULL, approved_at DATETIME2 NULL, catatan_approval NVARCHAR(300) NULL;
                IF COL_LENGTH('dbo.tbl_t_permintaan_bibit', 'pic_lapangan_nik') IS NULL
                    ALTER TABLE dbo.tbl_t_permintaan_bibit ADD pic_lapangan_nik NVARCHAR(30) NULL, pic_lapangan_nama NVARCHAR(120) NULL, assigned_at DATETIME2 NULL, foto_serah_terima NVARCHAR(500) NULL, catatan_lapangan NVARCHAR(500) NULL, confirmed_by_nik NVARCHAR(30) NULL, confirmed_by_nama NVARCHAR(120) NULL, confirmed_at DATETIME2 NULL, cancelled_by_nik NVARCHAR(30) NULL, cancelled_by_nama NVARCHAR(120) NULL, cancelled_at DATETIME2 NULL, catatan_cancel NVARCHAR(300) NULL, delegation_log NVARCHAR(MAX) NULL;
                IF COL_LENGTH('dbo.tbl_t_permintaan_bibit', 'approved_supt_by') IS NULL
                    ALTER TABLE dbo.tbl_t_permintaan_bibit ADD approved_supt_by NVARCHAR(150) NULL, approved_supt_at DATETIME2 NULL, approved_mgr_by NVARCHAR(150) NULL, approved_mgr_at DATETIME2 NULL;
                IF COL_LENGTH('dbo.tbl_t_permintaan_bibit_detail', 'jumlah_aktual') IS NULL
                    ALTER TABLE dbo.tbl_t_permintaan_bibit_detail ADD jumlah_aktual DECIMAL(18,2) NULL, catatan_revisi NVARCHAR(300) NULL;
                IF OBJECT_ID('dbo.tbl_t_stl', 'U') IS NULL
                    CREATE TABLE dbo.tbl_t_stl (
                        stl_id BIGINT IDENTITY(1,1) PRIMARY KEY,
                        no_dokumen NVARCHAR(50) NOT NULL,
                        pit NVARCHAR(100) NULL,
                        area NVARCHAR(150) NULL,
                        waktu DATETIME2 NULL,
                        bulan_ba NVARCHAR(30) NULL,
                        luas_rencana_ha DECIMAL(18,4) NOT NULL DEFAULT 0,
                        luas_aktual_ha DECIMAL(18,4) NOT NULL DEFAULT 0,
                        mitra_kerja NVARCHAR(150) NULL,
                        keterangan NVARCHAR(1000) NULL,
                        foto_url NVARCHAR(500) NULL,
                        shapefile_url NVARCHAR(500) NULL,
                        status_approval NVARCHAR(40) NOT NULL DEFAULT 'Pending Supt',
                        created_by_nik NVARCHAR(30) NULL,
                        approved_supt_by NVARCHAR(150) NULL,
                        approved_supt_at DATETIME2 NULL,
                        approved_mgr_by NVARCHAR(150) NULL,
                        approved_mgr_at DATETIME2 NULL,
                        catatan_revisi NVARCHAR(500) NULL,
                        created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                    );
            ";
            await using var cmd = new SqlCommand(sql, conn);
            await cmd.ExecuteNonQueryAsync();
        }

        [HttpGet("masters")]
        public async Task<IActionResult> GetMasters()
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();

                var species = new List<object>();
                await using (var cmd = new SqlCommand("SELECT spesies_id, kode_spesies, nama_spesies, ISNULL(nama_latin,''), kategori, satuan FROM dbo.tbl_m_spesies WHERE is_active = 1 ORDER BY kategori, nama_spesies", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        species.Add(new { spesiesId = r.GetInt32(0), kodeSpesies = r.GetString(1), namaSpesies = r.GetString(2), namaLatin = r.GetString(3), kategori = r.GetString(4), satuan = r.GetString(5) });
                    }
                }

                var materials = new List<object>();
                await using (var cmd = new SqlCommand("SELECT material_id, kode_material, nama_material, kelas, satuan FROM dbo.tbl_m_material WHERE is_active = 1 ORDER BY kelas, nama_material", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        materials.Add(new { materialId = r.GetInt32(0), kodeMaterial = r.GetString(1), namaMaterial = r.GetString(2), kelas = r.GetString(3), satuan = r.GetString(4) });
                    }
                }

                var pits = new List<object>();
                await using (var cmd = new SqlCommand("SELECT pit_id, kode_pit, nama_pit FROM dbo.tbl_m_pit WHERE is_active = 1 ORDER BY pit_id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        pits.Add(new { pitId = r.GetInt32(0), kodePit = r.GetString(1), namaPit = r.GetString(2) });
                    }
                }

                var locations = new List<object>();
                await using (var cmd = new SqlCommand(@"
                    SELECT l.lokasi_id, l.pit_id, ISNULL(p.kode_pit,''), l.area, ISNULL(l.sub_area,''), ISNULL(l.blok,''), l.luas_stl_ha, ISNULL(l.status_area,'')
                    FROM dbo.tbl_m_lokasi_reklamasi l
                    LEFT JOIN dbo.tbl_m_pit p ON l.pit_id = p.pit_id
                    WHERE l.is_active = 1 ORDER BY p.kode_pit, l.area, l.sub_area", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        locations.Add(new
                        {
                            lokasiId = r.GetInt32(0),
                            pitId = r.IsDBNull(1) ? (int?)null : r.GetInt32(1),
                            kodePit = r.GetString(2),
                            area = r.GetString(3),
                            subArea = r.GetString(4),
                            blok = r.GetString(5),
                            luasStlHa = Convert.ToDouble(r.GetDecimal(6)),
                            statusArea = r.GetString(7)
                        });
                    }
                }

                var contractors = new List<object>();
                await using (var cmd = new SqlCommand("SELECT pelaksana_id, kode_pelaksana, nama_pelaksana, tipe FROM dbo.tbl_m_pelaksana WHERE is_active = 1 ORDER BY nama_pelaksana", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        contractors.Add(new { pelaksanaId = r.GetInt32(0), kodePelaksana = r.GetString(1), namaPelaksana = r.GetString(2), tipe = r.GetString(3) });
                    }
                }

                var jobTypes = new List<object>();
                await using (var cmd = new SqlCommand("SELECT pekerjaan_id, kode_pekerjaan, nama_pekerjaan, tahap FROM dbo.tbl_m_jenis_pekerjaan WHERE is_active = 1 ORDER BY tahap, pekerjaan_id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        jobTypes.Add(new { pekerjaanId = r.GetInt32(0), kodePekerjaan = r.GetString(1), namaPekerjaan = r.GetString(2), tahap = r.GetString(3) });
                    }
                }

                var txTypes = new List<object>();
                await using (var cmd = new SqlCommand("SELECT jenis_tx_id, kode_tx, nama_tx, arah FROM dbo.tbl_m_jenis_transaksi_nursery WHERE is_active = 1 ORDER BY jenis_tx_id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        txTypes.Add(new { jenisTxId = r.GetInt32(0), kodeTx = r.GetString(1), namaTx = r.GetString(2), arah = r.GetString(3) });
                    }
                }

                return Ok(new
                {
                    status = true,
                    data = new { species, materials, pits, locations, contractors, jobTypes, txTypes }
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpGet("employees")]
        public async Task<IActionResult> SearchEmployees(
            [FromQuery] string? query,
            [FromQuery] int? companyId,
            [FromQuery] string? companyName,
            [FromQuery] bool envOnly = false,
            [FromQuery] int limit = 50)
        {
            try
            {
                var qInternal = from k in _sapContext.Karyawans.AsNoTracking()
                                join p in _sapContext.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal
                                join j in _sapContext.Jabatans.AsNoTracking() on k.IdJabatan equals j.JabatanId into jg
                                from j in jg.DefaultIfEmpty()
                                join d in _sapContext.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg
                                from d in dg.DefaultIfEmpty()
                                join c in _sapContext.Perusahaans.AsNoTracking() on k.IdPerusahaan equals c.PerusahaanId into cg
                                from c in cg.DefaultIfEmpty()
                                where k.StatusAktif
                                select new NurseryEmployeeOptionDto
                                {
                                    Nik = k.NoNik,
                                    Nama = p.NamaLengkap,
                                    Departemen = d != null ? d.NamaDepartemen : "",
                                    Jabatan = j != null ? j.NamaJabatan : "Staff",
                                    Perusahaan = c != null ? c.NamaPerusahaan : "",
                                    CompanyId = k.IdPerusahaan
                                };

                var qMitra = from m in _sapContext.MitraKaryawanAktifs.AsNoTracking()
                             select new NurseryEmployeeOptionDto
                             {
                                 Nik = m.NoNik ?? "",
                                 Nama = m.NamaLengkap ?? "",
                                 Departemen = m.NamaDepartemen ?? "",
                                 Jabatan = m.NamaJabatan ?? (m.NamaPosisi ?? "Staff"),
                                 Perusahaan = m.NamaPerusahaan ?? "",
                                 CompanyId = m.IdPerusahaan ?? 0
                             };

                if (envOnly)
                {
                    qInternal = qInternal.Where(e =>
                        e.Perusahaan.ToUpper().Contains("INDEXIM") &&
                        (e.Departemen.ToUpper().Contains("ENV") || e.Departemen.ToUpper().Contains("LINGKUNGAN")));
                    qMitra = qMitra.Where(e => false);
                }
                else
                {
                    if (companyId.HasValue && companyId.Value > 0 && !string.IsNullOrWhiteSpace(companyName))
                    {
                        var cn = companyName.Trim().ToLower();
                        var cid = companyId.Value;
                        qInternal = qInternal.Where(e => e.CompanyId == cid || e.Perusahaan.ToLower().Contains(cn));
                        qMitra = qMitra.Where(e => e.CompanyId == cid || e.Perusahaan.ToLower().Contains(cn));
                    }
                    else if (companyId.HasValue && companyId.Value > 0)
                    {
                        var cid = companyId.Value;
                        qInternal = qInternal.Where(e => e.CompanyId == cid);
                        qMitra = qMitra.Where(e => e.CompanyId == cid);
                    }
                    else if (!string.IsNullOrWhiteSpace(companyName))
                    {
                        var cn = companyName.Trim().ToLower();
                        qInternal = qInternal.Where(e => e.Perusahaan.ToLower().Contains(cn));
                        qMitra = qMitra.Where(e => e.Perusahaan.ToLower().Contains(cn));
                    }
                }

                if (!string.IsNullOrWhiteSpace(query))
                {
                    var cleanQ = query.Trim().ToLower();
                    qInternal = qInternal.Where(e => e.Nama.ToLower().Contains(cleanQ) || e.Nik.ToLower().Contains(cleanQ));
                    qMitra = qMitra.Where(e => e.Nama.ToLower().Contains(cleanQ) || e.Nik.ToLower().Contains(cleanQ));
                }

                int takeCount = Math.Clamp(limit, 1, 100);
                var internalList = await qInternal.OrderBy(e => e.Nama).Take(takeCount).ToListAsync();
                var mitraList = await qMitra.OrderBy(e => e.Nama).Take(takeCount).ToListAsync();

                var merged = internalList
                    .Concat(mitraList)
                    .Where(e => !string.IsNullOrWhiteSpace(e.Nik) && !string.IsNullOrWhiteSpace(e.Nama))
                    .GroupBy(e => e.Nik.Trim(), StringComparer.OrdinalIgnoreCase)
                    .Select(g => g.First())
                    .OrderBy(e => e.Nama)
                    .Take(takeCount)
                    .Select(e => new
                    {
                        nik = e.Nik,
                        nama = e.Nama,
                        departemen = e.Departemen,
                        jabatan = e.Jabatan,
                        perusahaan = e.Perusahaan,
                        companyId = e.CompanyId
                    })
                    .ToList();

                return Ok(new { status = true, data = merged });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpGet("submissions")]
        public async Task<IActionResult> GetSubmissions([FromQuery] string? startDate = null, [FromQuery] string? endDate = null)
        {
            try
            {
                DateTime filterStart = DateTime.Today.AddDays(-30);
                DateTime filterEnd = DateTime.Today;
                if (!string.IsNullOrWhiteSpace(startDate) && DateTime.TryParse(startDate, out var parsedStart))
                    filterStart = parsedStart.Date;
                if (!string.IsNullOrWhiteSpace(endDate) && DateTime.TryParse(endDate, out var parsedEnd))
                    filterEnd = parsedEnd.Date;

                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var items = new List<object>();

                const string sqlRev = @"
                    SELECT TOP 50 r.rev_id, ISNULL(r.no_dokumen, CONCAT('REV-', r.rev_id)), r.tanggal,
                           CONCAT(ISNULL(p.kode_pit,''), ' • ', l.area, ' ', ISNULL(l.sub_area,''), CASE WHEN ISNULL(l.blok,'') <> '' THEN CONCAT(' • ', l.blok) ELSE '' END),
                           CONCAT(ISNULL(j.nama_pekerjaan, 'Revegetasi'), ' • ', CAST(r.luas_dikerjakan_ha AS DECIMAL(10,2)), ' Ha'),
                           r.status_approval, ISNULL(r.perusahaan, ISNULL(pel.nama_pelaksana,'-')),
                           ISNULL(r.spv_nik,''), ISNULL(r.spv_nama,''), ISNULL(r.approved_l1_by,''), ISNULL(r.created_by_nik,''),
                           ISNULL(r.team,''), ISNULL(r.aktivitas_tambahan,''), ISNULL(r.aktivitas_json,''), ISNULL(r.foto_dokumentasi_json,''),
                           ISNULL(r.approved_supt_by,''), ISNULL(r.approved_mgr_by,'')
                    FROM dbo.tbl_t_revegetasi_harian r
                    LEFT JOIN dbo.tbl_m_lokasi_reklamasi l ON r.lokasi_id = l.lokasi_id
                    LEFT JOIN dbo.tbl_m_pit p ON l.pit_id = p.pit_id
                    LEFT JOIN dbo.tbl_m_jenis_pekerjaan j ON r.pekerjaan_id = j.pekerjaan_id
                    LEFT JOIN dbo.tbl_m_pelaksana pel ON r.pelaksana_id = pel.pelaksana_id
                    WHERE CAST(r.tanggal AS DATE) >= @start AND CAST(r.tanggal AS DATE) <= @end
                    ORDER BY r.created_at DESC;";
                await using (var cmd = new SqlCommand(sqlRev, conn))
                {
                    cmd.Parameters.AddWithValue("@start", filterStart);
                    cmd.Parameters.AddWithValue("@end", filterEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        items.Add(new
                        {
                            recordId = r.GetInt64(0),
                            id = r.GetString(1),
                            modul = "Revegetasi",
                            tanggal = r.GetDateTime(2).ToString("dd MMM yyyy"),
                            lokasi = r.GetString(3).Trim(),
                            ringkasan = r.GetString(4),
                            status = r.GetString(5),
                            pelaksana = r.GetString(6),
                            spvNik = r.GetString(7),
                            spvNama = r.GetString(8),
                            approvedBy = r.GetString(9),
                            createdByNik = r.GetString(10),
                            team = r.GetString(11),
                            aktivitasTambahan = r.GetString(12),
                            aktivitasJson = r.GetString(13),
                            fotoDokumentasiJson = r.GetString(14),
                            approvedSuptBy = r.GetString(15),
                            approvedMgrBy = r.GetString(16),
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                const string sqlNrs = @"
                    SELECT TOP 50 n.tx_id, ISNULL(n.no_dokumen, CONCAT('NRS-', n.tx_id)), n.tanggal,
                           ISNULL(l.area, 'Nursery IPM'),
                           CONCAT(
                               ISNULL(NULLIF(n.detail_tx,''), ISNULL(t.nama_tx,'Transaksi')),
                               ' • ',
                               ISNULL(s.nama_spesies, ISNULL(m.nama_material, ISNULL(n.jenis_item, '-'))),
                               ' (', n.jumlah, ' ', ISNULL(s.satuan, ISNULL(m.satuan, 'Unit')), ')'
                           ),
                           n.status_approval, ISNULL(n.perusahaan, ISNULL(pel.nama_pelaksana,'Nursery IPM')),
                           ISNULL(n.spv_nik,''), ISNULL(n.spv_nama,''), ISNULL(n.approved_l1_by,''), ISNULL(n.created_by_nik,''),
                           ISNULL(n.kategori_tx,''), ISNULL(n.detail_tx,''), ISNULL(n.jenis_item,''),
                           ISNULL(n.approved_supt_by,''), ISNULL(n.approved_mgr_by,'')
                    FROM dbo.tbl_t_nursery_harian n
                    LEFT JOIN dbo.tbl_m_jenis_transaksi_nursery t ON n.jenis_tx_id = t.jenis_tx_id
                    LEFT JOIN dbo.tbl_m_spesies s ON n.spesies_id = s.spesies_id
                    LEFT JOIN dbo.tbl_m_material m ON n.material_id = m.material_id
                    LEFT JOIN dbo.tbl_m_lokasi_reklamasi l ON n.lokasi_id = l.lokasi_id
                    LEFT JOIN dbo.tbl_m_pelaksana pel ON n.pelaksana_id = pel.pelaksana_id
                    WHERE CAST(n.tanggal AS DATE) >= @start AND CAST(n.tanggal AS DATE) <= @end
                    ORDER BY n.created_at DESC;";
                await using (var cmd = new SqlCommand(sqlNrs, conn))
                {
                    cmd.Parameters.AddWithValue("@start", filterStart);
                    cmd.Parameters.AddWithValue("@end", filterEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        items.Add(new
                        {
                            recordId = r.GetInt64(0),
                            id = r.GetString(1),
                            modul = "Nursery",
                            tanggal = r.GetDateTime(2).ToString("dd MMM yyyy"),
                            lokasi = r.GetString(3),
                            ringkasan = r.GetString(4),
                            status = r.GetString(5),
                            pelaksana = r.GetString(6),
                            spvNik = r.GetString(7),
                            spvNama = r.GetString(8),
                            approvedBy = r.GetString(9),
                            createdByNik = r.GetString(10),
                            kategoriTx = r.GetString(11),
                            detailTx = r.GetString(12),
                            jenisItem = r.GetString(13),
                            approvedSuptBy = r.GetString(14),
                            approvedMgrBy = r.GetString(15),
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                const string sqlStl = @"
                    SELECT TOP 50 stl_id, no_dokumen, ISNULL(waktu, created_at),
                           CONCAT(ISNULL(pit,''), ' • ', ISNULL(area,'')),
                           CONCAT('Bulan BA: ', ISNULL(bulan_ba,'-'), ' • Rencana ', CAST(luas_rencana_ha AS DECIMAL(10,2)), ' Ha / Aktual ', CAST(luas_aktual_ha AS DECIMAL(10,2)), ' Ha'),
                           status_approval, ISNULL(mitra_kerja,'-'),
                           ISNULL(created_by_nik,''), ISNULL(approved_supt_by,''), ISNULL(approved_mgr_by,'')
                    FROM dbo.tbl_t_stl
                    WHERE CAST(ISNULL(waktu, created_at) AS DATE) >= @start AND CAST(ISNULL(waktu, created_at) AS DATE) <= @end
                    ORDER BY created_at DESC;";
                await using (var cmd = new SqlCommand(sqlStl, conn))
                {
                    cmd.Parameters.AddWithValue("@start", filterStart);
                    cmd.Parameters.AddWithValue("@end", filterEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        items.Add(new
                        {
                            recordId = r.GetInt64(0),
                            id = r.GetString(1),
                            modul = "STL",
                            tanggal = r.GetDateTime(2).ToString("dd MMM yyyy"),
                            lokasi = r.GetString(3).Trim(),
                            ringkasan = r.GetString(4),
                            status = r.GetString(5),
                            pelaksana = r.GetString(6),
                            spvNik = "",
                            spvNama = "Supt. Enviro",
                            approvedBy = r.GetString(8),
                            createdByNik = r.GetString(7),
                            approvedSuptBy = r.GetString(8),
                            approvedMgrBy = r.GetString(9),
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                const string sqlReq = @"
                    SELECT TOP 50 req_id, request_no, tanggal_pengajuan, ISNULL(rencana_lokasi,'-'),
                           CONCAT(nama_pemohon, ' • ', ISNULL(kategori_program,'')),
                           status_approval, ISNULL(perusahaan_instansi, 'Internal'),
                           ISNULL(spv_nik,''), ISNULL(spv_nama,''), ISNULL(approved_nama, ISNULL(approved_by_nik,'')), ISNULL(pemohon_nik,''),
                           ISNULL(nama_pemohon,''), approved_at, ISNULL(catatan_approval,''),
                           ISNULL(pic_lapangan_nik,''), ISNULL(pic_lapangan_nama,''), assigned_at,
                           ISNULL(foto_serah_terima,''), ISNULL(catatan_lapangan,''),
                           ISNULL(confirmed_by_nik,''), ISNULL(confirmed_by_nama,''), confirmed_at,
                           ISNULL(cancelled_by_nama,''), cancelled_at, ISNULL(catatan_cancel,''),
                           ISNULL(delegation_log,'[]'), created_at,
                           ISNULL(approved_supt_by,''), ISNULL(approved_mgr_by,'')
                    FROM dbo.tbl_t_permintaan_bibit
                    WHERE CAST(tanggal_pengajuan AS DATE) >= @start AND CAST(tanggal_pengajuan AS DATE) <= @end
                    ORDER BY created_at DESC;";
                var reqRawList = new List<(long ReqId, string ReqNo, DateTime Tgl, string Loc, string Ringkasan, string Status, string Comp, string SpvNik, string SpvNama, string AppBy, string PemohonNik, string NamaPemohon, DateTime? AppAt, string CatApp, string PicNik, string PicNama, DateTime? AssAt, string Foto, string CatLap, string ConfNik, string ConfNama, DateTime? ConfAt, string CancNama, DateTime? CancAt, string CatCanc, string DelegJson, DateTime CreatedAt, string AppSupt, string AppMgr)>();
                await using (var cmd = new SqlCommand(sqlReq, conn))
                {
                    cmd.Parameters.AddWithValue("@start", filterStart);
                    cmd.Parameters.AddWithValue("@end", filterEnd);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        reqRawList.Add((
                            r.GetInt64(0), r.GetString(1), r.GetDateTime(2), r.GetString(3),
                            r.GetString(4), r.GetString(5), r.GetString(6),
                            r.GetString(7), r.GetString(8), r.GetString(9), r.GetString(10),
                            r.GetString(11), r.IsDBNull(12) ? null : r.GetDateTime(12), r.GetString(13),
                            r.GetString(14), r.GetString(15), r.IsDBNull(16) ? null : r.GetDateTime(16),
                            r.GetString(17), r.GetString(18),
                            r.GetString(19), r.GetString(20), r.IsDBNull(21) ? null : r.GetDateTime(21),
                            r.GetString(22), r.IsDBNull(23) ? null : r.GetDateTime(23), r.GetString(24),
                            r.GetString(25), r.IsDBNull(26) ? r.GetDateTime(2) : r.GetDateTime(26),
                            r.GetString(27), r.GetString(28)
                        ));
                    }
                }

                // Ambil detail item untuk semua permintaan bibit/material di atas
                var detailsByReq = new Dictionary<long, List<object>>();
                if (reqRawList.Count > 0)
                {
                    var idList = string.Join(",", reqRawList.Select(x => x.ReqId));
                    var sqlDet = $@"
                        SELECT d.req_detail_id, d.req_id, ISNULL(d.jenis_aset,''),
                               COALESCE(s.nama_spesies, m.nama_material, d.jenis_aset, 'Item'),
                               CAST(ISNULL(d.jumlah_diminta,0) AS FLOAT),
                               d.jumlah_aktual,
                               ISNULL(d.satuan,''),
                               ISNULL(d.catatan_revisi,'')
                        FROM dbo.tbl_t_permintaan_bibit_detail d
                        LEFT JOIN dbo.tbl_m_spesies s ON d.spesies_id = s.spesies_id
                        LEFT JOIN dbo.tbl_m_material m ON d.material_id = m.material_id
                        WHERE d.req_id IN ({idList})
                        ORDER BY d.req_detail_id;";
                    await using var dcmd = new SqlCommand(sqlDet, conn);
                    await using var dr = await dcmd.ExecuteReaderAsync();
                    while (await dr.ReadAsync())
                    {
                        var rid = dr.GetInt64(1);
                        if (!detailsByReq.TryGetValue(rid, out var dlist))
                        {
                            dlist = new List<object>();
                            detailsByReq[rid] = dlist;
                        }
                        dlist.Add(new
                        {
                            reqDetailId = dr.GetInt64(0),
                            jenisAset = dr.GetString(2),
                            itemName = dr.GetString(3),
                            jumlahDiminta = dr.GetDouble(4),
                            jumlahAktual = dr.IsDBNull(5) ? (double?)null : Convert.ToDouble(dr.GetDecimal(5)),
                            satuan = dr.GetString(6),
                            catatanRevisi = dr.GetString(7)
                        });
                    }
                }

                foreach (var req in reqRawList)
                {
                    detailsByReq.TryGetValue(req.ReqId, out var detList);
                    items.Add(new
                    {
                        recordId = req.ReqId,
                        id = req.ReqNo,
                        modul = "Permintaan Bibit",
                        tanggal = req.Tgl.ToString("dd MMM yyyy"),
                        lokasi = req.Loc,
                        ringkasan = req.Ringkasan,
                        status = req.Status,
                        pelaksana = req.Comp,
                        spvNik = req.SpvNik,
                        spvNama = req.SpvNama,
                        approvedBy = req.AppBy,
                        approvedSuptBy = req.AppSupt,
                        approvedMgrBy = req.AppMgr,
                        createdByNik = req.PemohonNik,
                        createdByNama = req.NamaPemohon,
                        createdAtStr = req.CreatedAt.ToString("dd MMM yyyy HH:mm"),
                        approvedAt = req.AppAt?.ToString("dd MMM yyyy HH:mm") ?? "",
                        catatanApproval = req.CatApp,
                        picLapanganNik = req.PicNik,
                        picLapanganNama = req.PicNama,
                        assignedAt = req.AssAt?.ToString("dd MMM yyyy HH:mm") ?? "",
                        fotoSerahTerima = req.Foto,
                        catatanLapangan = req.CatLap,
                        confirmedByNik = req.ConfNik,
                        confirmedByNama = req.ConfNama,
                        confirmedAt = req.ConfAt?.ToString("dd MMM yyyy HH:mm") ?? "",
                        cancelledByNama = req.CancNama,
                        cancelledAt = req.CancAt?.ToString("dd MMM yyyy HH:mm") ?? "",
                        catatanCancel = req.CatCanc,
                        delegationLog = req.DelegJson,
                        details = detList ?? new List<object>(),
                        createdSort = req.Tgl
                    });
                }

                return Ok(new { status = true, data = items });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("upload-file")]
        [Consumes("multipart/form-data")]
        public async Task<IActionResult> UploadNurseryFile([FromForm] IFormCollection form)
        {
            try
            {
                var file = form.Files["file"] ?? form.Files.FirstOrDefault();
                if (file == null || file.Length == 0)
                    return BadRequest(new { status = false, message = "File wajib dilampirkan." });

                var ext = (Path.GetExtension(file.FileName) ?? string.Empty).ToLowerInvariant();
                var allowedImages = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { ".jpg", ".jpeg", ".png", ".webp" };
                var allowedDocs = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".csv" };
                bool isImage = allowedImages.Contains(ext);
                bool isDoc = allowedDocs.Contains(ext);
                if (!isImage && !isDoc)
                    return BadRequest(new { status = false, message = "Format file tidak diizinkan." });

                long maxBytes = isImage ? 5 * 1024 * 1024 : 10 * 1024 * 1024;
                if (file.Length > maxBytes)
                    return BadRequest(new { status = false, message = isImage ? "Ukuran gambar maksimal 5 MB." : "Ukuran dokumen maksimal 10 MB." });

                var rawFolder = form["folder"].FirstOrDefault() ?? "stl";
                var folder = System.Text.RegularExpressions.Regex.Replace(rawFolder, @"[^a-zA-Z0-9_\-]", "");
                if (string.IsNullOrWhiteSpace(folder)) folder = "stl";

                var nurseryRoot = Path.Combine(Directory.GetCurrentDirectory(), "wwwroot", "uploads", "nursery");
                var safeDir = Path.Combine(nurseryRoot, folder);
                if (!ImageUploadService.IsPathContained(nurseryRoot, safeDir))
                    return BadRequest(new { status = false, message = "Folder tujuan tidak valid." });

                Directory.CreateDirectory(safeDir);
                var fileName = $"{folder}_{DateTime.UtcNow:yyyyMMddHHmmss}_{Guid.NewGuid():N}{ext}";
                var fullPath = Path.Combine(safeDir, fileName);
                if (!ImageUploadService.IsPathContained(safeDir, fullPath))
                    return BadRequest(new { status = false, message = "Path file tidak valid." });

                await using (var fs = new FileStream(fullPath, FileMode.Create))
                {
                    await file.CopyToAsync(fs);
                }
                var relUrl = $"/uploads/nursery/{folder}/{fileName}";
                return Ok(new { status = true, url = relUrl });
            }
            catch (Exception)
            {
                return StatusCode(500, new { status = false, message = "Gagal mengunggah file." });
            }
        }

        [HttpPost("upload-photo")]
        [Consumes("multipart/form-data")]
        public async Task<IActionResult> UploadNurseryPhoto([FromForm] IFormCollection form)
        {
            try
            {
                var foto = form.Files["foto"] ?? form.Files["image"] ?? form.Files.FirstOrDefault();
                if (foto == null || foto.Length == 0)
                    return BadRequest(new { status = false, message = "File foto wajib dilampirkan." });

                var folder = form["folder"].FirstOrDefault() ?? "revegetasi";
                var uploadedUrl = await _imageUploadService.UploadAndCompressImageAsync(foto, "nursery", folder);
                if (string.IsNullOrEmpty(uploadedUrl))
                    return StatusCode(500, new { status = false, message = "Gagal mengunggah foto." });

                return Ok(new { status = true, url = uploadedUrl });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("stl")]
        public async Task<IActionResult> SubmitStl([FromBody] StlInputDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var docNo = $"STL-{DateTime.UtcNow:yyyyMMddHHmmss}";
                DateTime? waktuVal = DateTime.TryParse(dto.Waktu, out var parsedW) ? parsedW : DateTime.Now;

                const string sql = @"
                    INSERT INTO dbo.tbl_t_stl
                        (no_dokumen, pit, area, waktu, bulan_ba, luas_rencana_ha, luas_aktual_ha, mitra_kerja, keterangan, foto_url, shapefile_url, status_approval, created_by_nik)
                    OUTPUT INSERTED.stl_id
                    VALUES
                        (@doc, @pit, @area, @waktu, @blnBa, @rencana, @aktual, @mitra, @ket, @foto, @shp, 'Pending Supt', @nik);";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@doc", docNo);
                cmd.Parameters.AddWithValue("@pit", (object?)dto.Pit ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@area", (object?)dto.Area ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@waktu", (object?)waktuVal ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@blnBa", (object?)dto.BulanBa ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@rencana", dto.LuasRencanaHa);
                cmd.Parameters.AddWithValue("@aktual", dto.LuasAktualHa);
                cmd.Parameters.AddWithValue("@mitra", (object?)dto.MitraKerja ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@ket", (object?)dto.Keterangan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@foto", (object?)dto.FotoUrl ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@shp", (object?)dto.ShapefileUrl ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@nik", CurrentNik);

                var stlId = Convert.ToInt64(await cmd.ExecuteScalarAsync());

                await NotifyApproverGroupAsync(
                    SuptApprovers,
                    "Verifikasi Supt: Input STL",
                    $"{CurrentName} mengajukan Input STL ({docNo}, {dto.Pit} • {dto.Area}, Aktual {dto.LuasAktualHa:0.##} Ha) untuk diverifikasi.");

                return Ok(new { status = true, id = docNo, recordId = stlId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("revegetasi")]
        public async Task<IActionResult> SubmitRevegetasi([FromBody] RevegetasiInputDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var crewNiksCsv = dto.CrewNiks != null && dto.CrewNiks.Count > 0
                    ? string.Join(",", dto.CrewNiks.Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x.Trim()).Distinct())
                    : null;
                var targetStatus = string.IsNullOrWhiteSpace(dto.StatusApproval) ? "Pending SPV" : dto.StatusApproval.Trim();
                long revId = 0;
                string docNo = $"REV-{DateTime.UtcNow:yyyyMMddHHmmss}";

                if (dto.DraftId.HasValue && dto.DraftId.Value > 0)
                {
                    await using var chk = new SqlCommand("SELECT ISNULL(no_dokumen, '') FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id", conn);
                    chk.Parameters.AddWithValue("@id", dto.DraftId.Value);
                    var existingDoc = (await chk.ExecuteScalarAsync())?.ToString();
                    if (!string.IsNullOrEmpty(existingDoc)) docNo = existingDoc;

                    const string sqlUpd = @"
                        UPDATE dbo.tbl_t_revegetasi_harian
                        SET tanggal = @tgl, week_no = @wk, lokasi_id = @loc, perusahaan = @comp, crew = @crew,
                            crew_niks = @crewNiks, jumlah_pekerja = @emp, jam_kerja = @jam, pekerjaan_id = @pkj,
                            luas_dikerjakan_ha = @luas, status_approval = @st, spv_nik = @spvNik, spv_nama = @spvNama,
                            team = @team, aktivitas_json = @aktJson, aktivitas_tambahan = @aktTamb, foto_dokumentasi_json = @fotoJson
                        WHERE rev_id = @id;";
                    await using var ucmd = new SqlCommand(sqlUpd, conn);
                    ucmd.Parameters.AddWithValue("@tgl", DateTime.Parse(dto.Tanggal));
                    ucmd.Parameters.AddWithValue("@wk", dto.WeekNo);
                    ucmd.Parameters.AddWithValue("@loc", dto.LokasiId);
                    ucmd.Parameters.AddWithValue("@comp", (object?)dto.Perusahaan ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@crew", (object?)dto.Crew ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@crewNiks", (object?)crewNiksCsv ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@emp", dto.JumlahPekerja);
                    ucmd.Parameters.AddWithValue("@jam", dto.JamKerja);
                    ucmd.Parameters.AddWithValue("@pkj", dto.PekerjaanId);
                    ucmd.Parameters.AddWithValue("@luas", dto.LuasDikerjakanHa);
                    ucmd.Parameters.AddWithValue("@st", targetStatus);
                    ucmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@team", (object?)dto.Team ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@aktJson", (object?)dto.AktivitasJson ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@aktTamb", (object?)dto.AktivitasTambahan ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@fotoJson", (object?)dto.FotoDokumentasiJson ?? DBNull.Value);
                    ucmd.Parameters.AddWithValue("@id", dto.DraftId.Value);
                    await ucmd.ExecuteNonQueryAsync();
                    revId = dto.DraftId.Value;

                    await using var delDet = new SqlCommand("DELETE FROM dbo.tbl_t_revegetasi_detail_spesies WHERE rev_id = @id", conn);
                    delDet.Parameters.AddWithValue("@id", revId);
                    await delDet.ExecuteNonQueryAsync();
                }
                else
                {
                    const string sql = @"
                        INSERT INTO dbo.tbl_t_revegetasi_harian
                            (no_dokumen, tanggal, week_no, lokasi_id, perusahaan, crew, crew_niks, jumlah_pekerja, jam_kerja, pekerjaan_id, luas_dikerjakan_ha, status_approval, created_by_nik, spv_nik, spv_nama, team, aktivitas_json, aktivitas_tambahan, foto_dokumentasi_json)
                        OUTPUT INSERTED.rev_id
                        VALUES
                            (@doc, @tgl, @wk, @loc, @comp, @crew, @crewNiks, @emp, @jam, @pkj, @luas, @st, @nik, @spvNik, @spvNama, @team, @aktJson, @aktTamb, @fotoJson);";

                    await using var cmd = new SqlCommand(sql, conn);
                    cmd.Parameters.AddWithValue("@doc", docNo);
                    cmd.Parameters.AddWithValue("@tgl", DateTime.Parse(dto.Tanggal));
                    cmd.Parameters.AddWithValue("@wk", dto.WeekNo);
                    cmd.Parameters.AddWithValue("@loc", dto.LokasiId);
                    cmd.Parameters.AddWithValue("@comp", (object?)dto.Perusahaan ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@crew", (object?)dto.Crew ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@crewNiks", (object?)crewNiksCsv ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@emp", dto.JumlahPekerja);
                    cmd.Parameters.AddWithValue("@jam", dto.JamKerja);
                    cmd.Parameters.AddWithValue("@pkj", dto.PekerjaanId);
                    cmd.Parameters.AddWithValue("@luas", dto.LuasDikerjakanHa);
                    cmd.Parameters.AddWithValue("@st", targetStatus);
                    cmd.Parameters.AddWithValue("@nik", CurrentNik);
                    cmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@team", (object?)dto.Team ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@aktJson", (object?)dto.AktivitasJson ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@aktTamb", (object?)dto.AktivitasTambahan ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("@fotoJson", (object?)dto.FotoDokumentasiJson ?? DBNull.Value);

                    revId = Convert.ToInt64(await cmd.ExecuteScalarAsync());
                }

                if (dto.Details != null)
                {
                    foreach (var d in dto.Details)
                    {
                        await using var dcmd = new SqlCommand(
                            "INSERT INTO dbo.tbl_t_revegetasi_detail_spesies (rev_id, spesies_id, material_id, kategori, jumlah, satuan) VALUES (@revId, @spId, @matId, @kat, @jml, @sat);",
                            conn);
                        dcmd.Parameters.AddWithValue("@revId", revId);
                        dcmd.Parameters.AddWithValue("@spId", (object?)d.SpesiesId ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@matId", (object?)d.MaterialId ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@kat", (object?)d.Kategori ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@jml", d.Jumlah);
                        dcmd.Parameters.AddWithValue("@sat", d.Satuan ?? "Batang");
                        await dcmd.ExecuteNonQueryAsync();
                    }
                }

                if (targetStatus == "Pending SPV")
                {
                    await NotifyApproverGroupAsync(
                        SpvApprovers,
                        "Verifikasi SPV: Laporan Revegetasi",
                        $"{CurrentName} mengajukan laporan Revegetasi ({docNo}, {dto.LuasDikerjakanHa:0.##} Ha) untuk diverifikasi.",
                        dto.SpvNik);
                    if (dto.CrewNiks != null)
                    {
                        foreach (var picNik in dto.CrewNiks.Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x.Trim()).Distinct())
                        {
                            if (picNik == dto.SpvNik) continue;
                            await SendSapNotificationAsync(
                                picNik,
                                "Penugasan Lapangan Revegetasi",
                                $"Anda tercatat sebagai Penanggung Jawab Lapangan pada laporan Revegetasi ({docNo}) oleh {CurrentName}.",
                                "nursery");
                        }
                    }
                }

                return Ok(new { status = true, id = docNo, recordId = revId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("daily-tx")]
        public async Task<IActionResult> SubmitNurseryTx([FromBody] NurseryTxInputDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var docNo = $"NRS-{DateTime.UtcNow:yyyyMMddHHmmss}";
                var tgl = DateTime.Parse(dto.Tanggal);
                const string sql = @"
                    INSERT INTO dbo.tbl_t_nursery_harian
                        (no_dokumen, tanggal, week_no, bulan, tahun, jenis_tx_id, spesies_id, material_id, kategori_tx, detail_tx, jenis_item, jumlah, lokasi_id, keterangan, status_approval, created_by_nik, perusahaan, pic_nik, spv_nik, spv_nama)
                    OUTPUT INSERTED.tx_id
                    VALUES
                        (@doc, @tgl, @wk, @bln, @thn, @jtx, @sp, @matId, @katTx, @detTx, @jnsItem, @jml, @loc, @ket, 'Pending SPV', @nik, @comp, @pic, @spvNik, @spvNama);";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@doc", docNo);
                cmd.Parameters.AddWithValue("@tgl", tgl);
                cmd.Parameters.AddWithValue("@wk", System.Globalization.ISOWeek.GetWeekOfYear(tgl));
                cmd.Parameters.AddWithValue("@bln", tgl.Month);
                cmd.Parameters.AddWithValue("@thn", tgl.Year);
                cmd.Parameters.AddWithValue("@jtx", dto.JenisTxId);
                cmd.Parameters.AddWithValue("@sp", dto.SpesiesId.HasValue && dto.SpesiesId.Value > 0 ? dto.SpesiesId.Value : (object)DBNull.Value);
                cmd.Parameters.AddWithValue("@matId", dto.MaterialId.HasValue && dto.MaterialId.Value > 0 ? dto.MaterialId.Value : (object)DBNull.Value);
                cmd.Parameters.AddWithValue("@katTx", (object?)dto.KategoriTx ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@detTx", (object?)dto.DetailTx ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@jnsItem", (object?)dto.JenisItem ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@jml", dto.Jumlah);
                cmd.Parameters.AddWithValue("@loc", (object?)dto.LokasiId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@ket", (object?)dto.Keterangan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                cmd.Parameters.AddWithValue("@comp", (object?)dto.Perusahaan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@pic", (object?)dto.PicNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);

                var txId = Convert.ToInt64(await cmd.ExecuteScalarAsync());

                await NotifyApproverGroupAsync(
                    SpvApprovers,
                    "Verifikasi SPV: Transaksi Nursery",
                    $"{CurrentName} mengajukan transaksi Nursery ({docNo}, {dto.Jumlah} unit) untuk diverifikasi.",
                    dto.SpvNik);
                if (!string.IsNullOrWhiteSpace(dto.PicNik) && dto.PicNik != dto.SpvNik)
                {
                    await SendSapNotificationAsync(
                        dto.PicNik!,
                        "Transaksi Nursery Baru (PIC)",
                        $"Anda tercatat sebagai PIC / Pengawas transaksi Nursery ({docNo}, {dto.Jumlah} bibit) yang diajukan oleh {CurrentName}.",
                        "nursery");
                }

                return Ok(new { status = true, id = docNo, recordId = txId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("permintaan-bibit")]
        public async Task<IActionResult> SubmitPermintaanBibit([FromBody] PermintaanBibitInputDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var reqNo = $"REQ-{DateTime.UtcNow:yyyyMMddHHmmss}";
                const string sql = @"
                    INSERT INTO dbo.tbl_t_permintaan_bibit
                        (request_no, nama_pemohon, perusahaan_instansi, no_hp, kategori_program, rencana_lokasi, estimasi_luas_ha, titik_koordinat, tanggal_rencana_ambil, status_approval, pemohon_nik, spv_nik, spv_nama)
                    OUTPUT INSERTED.req_id
                    VALUES
                        (@reqNo, @pemohon, @comp, @hp, @prog, @loc, @luas, @coord, @ambil, 'Pending SPV', @nik, @spvNik, @spvNama);";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@reqNo", reqNo);
                cmd.Parameters.AddWithValue("@pemohon", dto.NamaPemohon);
                cmd.Parameters.AddWithValue("@comp", (object?)dto.PerusahaanInstansi ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@hp", (object?)dto.NoHp ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@prog", (object?)dto.KategoriProgram ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@loc", (object?)dto.RencanaLokasi ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@luas", dto.EstimasiLuasHa);
                cmd.Parameters.AddWithValue("@coord", (object?)dto.TitikKoordinat ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@ambil", string.IsNullOrWhiteSpace(dto.TanggalRencanaAmbil) ? DBNull.Value : DateTime.Parse(dto.TanggalRencanaAmbil));
                cmd.Parameters.AddWithValue("@nik", string.IsNullOrWhiteSpace(dto.PemohonNik) ? CurrentNik : dto.PemohonNik);
                cmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);

                var reqId = Convert.ToInt64(await cmd.ExecuteScalarAsync());

                if (dto.Details != null)
                {
                    foreach (var d in dto.Details)
                    {
                        await using var dcmd = new SqlCommand(
                            "INSERT INTO dbo.tbl_t_permintaan_bibit_detail (req_id, jenis_aset, spesies_id, material_id, jumlah_diminta, satuan) VALUES (@reqId, @ja, @spId, @matId, @jml, @sat);",
                            conn);
                        dcmd.Parameters.AddWithValue("@reqId", reqId);
                        dcmd.Parameters.AddWithValue("@ja", d.JenisAset ?? "Bibit Pionir");
                        dcmd.Parameters.AddWithValue("@spId", (object?)d.SpesiesId ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@matId", (object?)d.MaterialId ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@jml", d.JumlahDiminta);
                        dcmd.Parameters.AddWithValue("@sat", d.Satuan ?? "Batang");
                        await dcmd.ExecuteNonQueryAsync();
                    }
                }

                if (!string.IsNullOrWhiteSpace(dto.SpvNik))
                {
                    await SendSapNotificationAsync(
                        dto.SpvNik!,
                        "Permintaan Bibit & Material Baru",
                        $"{dto.NamaPemohon} mengajukan permintaan bibit/material ({reqNo}) untuk lokasi {dto.RencanaLokasi}. Mohon dilakukan approval.",
                        "nursery");
                }

                return Ok(new { status = true, id = reqNo, recordId = reqId });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("approve")]
        public async Task<IActionResult> ApproveSubmission([FromBody] NurseryApproveDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                bool isReject = dto.Action?.Equals("Reject", StringComparison.OrdinalIgnoreCase) == true;
                var approverDisplay = $"{CurrentName} ({CurrentNik})";
                string requesterNik = "";
                string docNo = dto.DocumentNo ?? "";
                string currentStatus = "Pending SPV";
                string newStatus = isReject ? "Rejected" : "Approved";

                IActionResult? CheckStagePermission(string stageStatus, string assignedSpvNik = "")
                {
                    if (stageStatus == "Pending SPV")
                    {
                        bool ok = IsInApproverGroup(CurrentNik, SpvApprovers) ||
                                  (!string.IsNullOrWhiteSpace(assignedSpvNik) && string.Equals(CurrentNik.Trim(), assignedSpvNik.Trim(), StringComparison.OrdinalIgnoreCase));
                        if (!ok) return StatusCode(403, new { status = false, message = "Hanya SPV (Ermie Renita / Moch. Weldy Novian) yang berhak memverifikasi tahap ini." });
                    }
                    else if (stageStatus == "Pending Supt")
                    {
                        if (!IsInApproverGroup(CurrentNik, SuptApprovers))
                            return StatusCode(403, new { status = false, message = "Hanya Supt (Albertus A. Wibisono / Faisyal Ansyar) yang berhak menyetujui tahap ini." });
                    }
                    else if (stageStatus == "Pending Manager")
                    {
                        if (!IsInApproverGroup(CurrentNik, ManagerApprovers))
                            return StatusCode(403, new { status = false, message = "Hanya Manager (Aristya Ferdian / Albertus A. Wibisono) yang berhak menyetujui tahap ini." });
                    }
                    return null;
                }

                if (dto.Modul == "Permintaan Bibit")
                {
                    await using var sel = new SqlCommand("SELECT ISNULL(pemohon_nik,''), request_no, ISNULL(rencana_lokasi,''), ISNULL(status_approval,'Pending SPV'), ISNULL(spv_nik,'') FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    string lokasiReq = "", spvNikReq = "";
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                        lokasiReq = r.GetString(2);
                        currentStatus = r.GetString(3);
                        spvNikReq = r.GetString(4);
                    }
                    await r.CloseAsync();

                    if (CheckStagePermission(currentStatus, spvNikReq) is { } forbidReq) return forbidReq;

                    if (isReject)
                    {
                        newStatus = "Rejected";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_permintaan_bibit SET status_approval = @st, approved_by_nik = @nik, approved_nama = @nama, approved_at = SYSDATETIME(), catatan_approval = @cat WHERE req_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@nik", CurrentNik);
                        upd.Parameters.AddWithValue("@nama", CurrentName);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (!string.IsNullOrWhiteSpace(docNo)) await MarkNurseryNotificationsActionedAsync(docNo);
                        if (currentStatus == "Pending Supt")
                            await NotifyApproverGroupAsync(SpvApprovers, $"Permintaan {docNo} Ditolak Supt", $"Permintaan {docNo} ditolak oleh Supt ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        else if (currentStatus == "Pending Manager")
                        {
                            await NotifyApproverGroupAsync(SpvApprovers, $"Permintaan {docNo} Ditolak Manager", $"Permintaan {docNo} ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                            await NotifyApproverGroupAsync(SuptApprovers, $"Permintaan {docNo} Ditolak Manager", $"Permintaan {docNo} ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        }
                    }
                    else if (currentStatus == "Pending SPV")
                    {
                        newStatus = "Pending Supt";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_permintaan_bibit SET status_approval = @st, approved_by_nik = @nik, approved_nama = @nama, approved_at = SYSDATETIME(), catatan_approval = @cat WHERE req_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@nik", CurrentNik);
                        upd.Parameters.AddWithValue("@nama", CurrentName);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (!string.IsNullOrWhiteSpace(docNo)) await MarkNurseryNotificationsActionedAsync(docNo);
                        await NotifyApproverGroupAsync(SuptApprovers, $"Approval Supt: Permintaan {docNo}", $"Permintaan bibit/material {docNo} ({lokasiReq}) telah diverifikasi SPV ({CurrentName}) dan menunggu approval Supt.");
                    }
                    else if (currentStatus == "Pending Supt")
                    {
                        newStatus = "Pending Manager";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_permintaan_bibit SET status_approval = @st, approved_supt_by = @app, approved_supt_at = SYSDATETIME(), catatan_approval = @cat WHERE req_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (!string.IsNullOrWhiteSpace(docNo)) await MarkNurseryNotificationsActionedAsync(docNo);
                        await NotifyApproverGroupAsync(ManagerApprovers, $"Approval Manager: Permintaan {docNo}", $"Permintaan bibit/material {docNo} ({lokasiReq}) telah disetujui Supt ({CurrentName}) dan menunggu approval Manager.");
                    }
                    else
                    {
                        if (string.IsNullOrWhiteSpace(dto.PicLapanganNik))
                            return BadRequest(new { status = false, message = "Pelaksana Lapangan wajib dipilih saat menyetujui pengajuan." });

                        newStatus = "Menunggu Penyiapan";
                        await using var upd = new SqlCommand(@"
                            UPDATE dbo.tbl_t_permintaan_bibit
                            SET status_approval = @st,
                                approved_mgr_by = @app,
                                approved_mgr_at = SYSDATETIME(),
                                approved_by_nik = @nik,
                                approved_nama = @nama,
                                approved_at = SYSDATETIME(),
                                catatan_approval = @cat,
                                pic_lapangan_nik = @picNik,
                                pic_lapangan_nama = @picNama,
                                assigned_at = SYSDATETIME()
                            WHERE req_id = @id", conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@nik", CurrentNik);
                        upd.Parameters.AddWithValue("@nama", CurrentName);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@picNik", dto.PicLapanganNik.Trim());
                        upd.Parameters.AddWithValue("@picNama", (object?)dto.PicLapanganNama?.Trim() ?? dto.PicLapanganNik.Trim());
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await SendSapNotificationAsync(
                            dto.PicLapanganNik.Trim(),
                            "Tugas Penyiapan Bibit / Material Baru",
                            $"Permintaan {docNo} (Lokasi: {lokasiReq}) telah disetujui Manager ({CurrentName}). Mohon segera disiapkan.",
                            "nursery");

                        await NotifyApproverGroupAsync(SpvApprovers, $"Permintaan {docNo} Disetujui Manager", $"Permintaan {docNo} telah disetujui Manager ({CurrentName}) dan diteruskan ke Pelaksana: {dto.PicLapanganNama ?? dto.PicLapanganNik}.");

                        if (!string.IsNullOrWhiteSpace(requesterNik))
                        {
                            await SendSapNotificationAsync(
                                requesterNik,
                                $"Permintaan {docNo} Disetujui",
                                $"Pengajuan {docNo} telah disetujui Manager ({CurrentName}) dan ditugaskan ke Pelaksana Lapangan: {dto.PicLapanganNama ?? dto.PicLapanganNik}.",
                                "nursery");
                        }

                        return Ok(new { status = true, newStatus, approvedBy = approverDisplay });
                    }
                }
                else if (dto.Modul == "Nursery")
                {
                    string picNikNrs = "", spvNikNrs = "";
                    await using var sel = new SqlCommand("SELECT ISNULL(created_by_nik,''), ISNULL(no_dokumen,''), ISNULL(pic_nik,''), ISNULL(status_approval,'Pending SPV'), ISNULL(spv_nik,'') FROM dbo.tbl_t_nursery_harian WHERE tx_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                        picNikNrs = r.GetString(2);
                        currentStatus = r.GetString(3);
                        spvNikNrs = r.GetString(4);
                    }
                    await r.CloseAsync();

                    if (CheckStagePermission(currentStatus, spvNikNrs) is { } forbidNrs) return forbidNrs;

                    if (!string.IsNullOrWhiteSpace(docNo))
                        await MarkNurseryNotificationsActionedAsync(docNo);

                    if (isReject)
                    {
                        newStatus = "Rejected";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_nursery_harian SET status_approval = @st, catatan_revisi = @cat WHERE tx_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (currentStatus == "Pending Supt")
                            await NotifyApproverGroupAsync(SpvApprovers, $"Transaksi Nursery {docNo} Ditolak Supt", $"Transaksi Nursery {docNo} ditolak oleh Supt ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        else if (currentStatus == "Pending Manager")
                        {
                            await NotifyApproverGroupAsync(SpvApprovers, $"Transaksi Nursery {docNo} Ditolak Manager", $"Transaksi Nursery {docNo} ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                            await NotifyApproverGroupAsync(SuptApprovers, $"Transaksi Nursery {docNo} Ditolak Manager", $"Transaksi Nursery {docNo} ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        }
                    }
                    else if (currentStatus == "Pending SPV")
                    {
                        newStatus = "Pending Supt";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_nursery_harian SET status_approval = @st, approved_l1_by = @app, approved_l1_at = SYSDATETIME(), catatan_revisi = @cat WHERE tx_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await NotifyApproverGroupAsync(SuptApprovers, $"Approval Supt: Transaksi Nursery {docNo}", $"Transaksi Nursery ({docNo}) telah diverifikasi SPV ({CurrentName}) dan menunggu approval Supt.");
                    }
                    else if (currentStatus == "Pending Supt")
                    {
                        newStatus = "Pending Manager";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_nursery_harian SET status_approval = @st, approved_supt_by = @app, approved_supt_at = SYSDATETIME(), catatan_revisi = @cat WHERE tx_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await NotifyApproverGroupAsync(ManagerApprovers, $"Approval Manager: Transaksi Nursery {docNo}", $"Transaksi Nursery ({docNo}) telah disetujui Supt ({CurrentName}) dan menunggu approval Manager.");
                    }
                    else
                    {
                        newStatus = "Approved";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_nursery_harian SET status_approval = @st, approved_mgr_by = @app, approved_mgr_at = SYSDATETIME(), catatan_revisi = @cat WHERE tx_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (!string.IsNullOrWhiteSpace(picNikNrs) && picNikNrs != requesterNik)
                        {
                            await SendSapNotificationAsync(
                                picNikNrs,
                                $"Transaksi Nursery {docNo}: Approved",
                                $"Transaksi Nursery ({docNo}) yang Anda tangani telah DISETUJUI (MASUK DATA) oleh Manager ({approverDisplay}).",
                                "nursery");
                        }
                    }
                }
                else if (dto.Modul == "STL")
                {
                    await using var sel = new SqlCommand("SELECT ISNULL(created_by_nik,''), ISNULL(no_dokumen,''), ISNULL(status_approval,'Pending Supt') FROM dbo.tbl_t_stl WHERE stl_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                        currentStatus = r.GetString(2);
                    }
                    await r.CloseAsync();

                    if (CheckStagePermission(currentStatus) is { } forbidStl) return forbidStl;

                    if (!string.IsNullOrWhiteSpace(docNo))
                        await MarkNurseryNotificationsActionedAsync(docNo);

                    if (isReject)
                    {
                        newStatus = "Rejected";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_stl SET status_approval = @st, catatan_revisi = @cat WHERE stl_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (currentStatus == "Pending Manager")
                        {
                            await NotifyApproverGroupAsync(SuptApprovers, $"Input STL {docNo} Ditolak Manager", $"Input STL ({docNo}) ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        }
                    }
                    else if (currentStatus == "Pending Supt")
                    {
                        newStatus = "Pending Manager";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_stl SET status_approval = @st, approved_supt_by = @app, approved_supt_at = SYSDATETIME(), catatan_revisi = @cat WHERE stl_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await NotifyApproverGroupAsync(ManagerApprovers, $"Approval Manager: Input STL {docNo}", $"Input STL ({docNo}) telah diverifikasi Supt ({CurrentName}) dan menunggu approval Manager.");
                    }
                    else
                    {
                        newStatus = "Approved";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_stl SET status_approval = @st, approved_mgr_by = @app, approved_mgr_at = SYSDATETIME(), catatan_revisi = @cat WHERE stl_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();
                    }
                }
                else
                {
                    string crewNiksRev = "", spvNikRev = "";
                    await using var sel = new SqlCommand("SELECT ISNULL(created_by_nik,''), ISNULL(no_dokumen,''), ISNULL(crew_niks,''), ISNULL(status_approval,'Pending SPV'), ISNULL(spv_nik,'') FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                        crewNiksRev = r.GetString(2);
                        currentStatus = r.GetString(3);
                        spvNikRev = r.GetString(4);
                    }
                    await r.CloseAsync();

                    if (CheckStagePermission(currentStatus, spvNikRev) is { } forbidRev) return forbidRev;

                    if (!string.IsNullOrWhiteSpace(docNo))
                        await MarkNurseryNotificationsActionedAsync(docNo);

                    if (isReject)
                    {
                        newStatus = "Rejected";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_revegetasi_harian SET status_approval = @st, catatan_revisi = @cat WHERE rev_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (currentStatus == "Pending Supt")
                            await NotifyApproverGroupAsync(SpvApprovers, $"Laporan Revegetasi {docNo} Ditolak Supt", $"Laporan Revegetasi ({docNo}) ditolak oleh Supt ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        else if (currentStatus == "Pending Manager")
                        {
                            await NotifyApproverGroupAsync(SpvApprovers, $"Laporan Revegetasi {docNo} Ditolak Manager", $"Laporan Revegetasi ({docNo}) ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                            await NotifyApproverGroupAsync(SuptApprovers, $"Laporan Revegetasi {docNo} Ditolak Manager", $"Laporan Revegetasi ({docNo}) ditolak oleh Manager ({approverDisplay}). Catatan: {dto.Catatan ?? "-"}");
                        }
                    }
                    else if (currentStatus == "Pending SPV")
                    {
                        newStatus = "Pending Supt";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_revegetasi_harian SET status_approval = @st, approved_l1_by = @app, approved_at = SYSDATETIME(), catatan_revisi = @cat WHERE rev_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await NotifyApproverGroupAsync(SuptApprovers, $"Approval Supt: Laporan Revegetasi {docNo}", $"Laporan Revegetasi ({docNo}) telah diverifikasi SPV ({CurrentName}) dan menunggu approval Supt.");
                    }
                    else if (currentStatus == "Pending Supt")
                    {
                        newStatus = "Pending Manager";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_revegetasi_harian SET status_approval = @st, approved_supt_by = @app, approved_supt_at = SYSDATETIME(), catatan_revisi = @cat WHERE rev_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        await NotifyApproverGroupAsync(ManagerApprovers, $"Approval Manager: Laporan Revegetasi {docNo}", $"Laporan Revegetasi ({docNo}) telah disetujui Supt ({CurrentName}) dan menunggu approval Manager.");
                    }
                    else
                    {
                        newStatus = "Approved";
                        await using var upd = new SqlCommand(
                            "UPDATE dbo.tbl_t_revegetasi_harian SET status_approval = @st, approved_mgr_by = @app, approved_mgr_at = SYSDATETIME(), catatan_revisi = @cat WHERE rev_id = @id",
                            conn);
                        upd.Parameters.AddWithValue("@st", newStatus);
                        upd.Parameters.AddWithValue("@app", approverDisplay);
                        upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("@id", dto.RecordId);
                        await upd.ExecuteNonQueryAsync();

                        if (!string.IsNullOrWhiteSpace(crewNiksRev))
                        {
                            foreach (var picNik in crewNiksRev.Split(',', StringSplitOptions.RemoveEmptyEntries).Select(x => x.Trim()).Distinct())
                            {
                                if (picNik == requesterNik) continue;
                                await SendSapNotificationAsync(
                                    picNik,
                                    $"Laporan Revegetasi {docNo}: Approved",
                                    $"Laporan Revegetasi ({docNo}) yang Anda tangani telah DISETUJUI (MASUK DATA) oleh Manager ({approverDisplay}).",
                                    "nursery");
                            }
                        }
                    }
                }

                if (!string.IsNullOrWhiteSpace(requesterNik))
                {
                    var statusLabel = newStatus switch
                    {
                        "Pending Supt" => "DIVERIFIKASI SPV (MENUNGGU SUPT)",
                        "Pending Manager" => "DISETUJUI SUPT (MENUNGGU MANAGER)",
                        "Approved" => "DISETUJUI MANAGER (FINAL)",
                        "Rejected" => "DITOLAK (REJECTED)",
                        _ => newStatus.ToUpperInvariant()
                    };
                    await SendSapNotificationAsync(
                        requesterNik,
                        $"Status Pengajuan {dto.Modul}: {newStatus}",
                        $"Pengajuan {dto.Modul} ({docNo}) Anda: {statusLabel} oleh {approverDisplay}.",
                        "nursery");
                }

                return Ok(new { status = true, newStatus, approvedBy = approverDisplay });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("delegate")]
        public async Task<IActionResult> DelegatePermintaan([FromBody] NurseryDelegateDto dto)
        {
            if (string.IsNullOrWhiteSpace(dto.TargetNik))
                return BadRequest(new { status = false, message = "PIC pengganti wajib dipilih." });

            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                string reqNo = "", pemohonNik = "", spvNik = "", spvNama = "", picNik = "", picNama = "", status = "", delegJson = "[]";
                await using (var sel = new SqlCommand(@"
                    SELECT request_no, ISNULL(pemohon_nik,''), ISNULL(spv_nik,''), ISNULL(spv_nama,''),
                           ISNULL(pic_lapangan_nik,''), ISNULL(pic_lapangan_nama,''),
                           ISNULL(status_approval,''), ISNULL(delegation_log,'[]')
                    FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn))
                {
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (!await r.ReadAsync())
                        return NotFound(new { status = false, message = "Data pengajuan tidak ditemukan." });
                    reqNo = r.GetString(0);
                    pemohonNik = r.GetString(1);
                    spvNik = r.GetString(2);
                    spvNama = r.GetString(3);
                    picNik = r.GetString(4);
                    picNama = r.GetString(5);
                    status = r.GetString(6);
                    delegJson = r.GetString(7);
                }

                var logs = JsonSerializer.Deserialize<List<Dictionary<string, string>>>(delegJson) ?? new();
                var isField = string.Equals(dto.Role, "FIELD", StringComparison.OrdinalIgnoreCase);

                if (isField)
                {
                    if (status != "Menunggu Penyiapan")
                        return BadRequest(new { status = false, message = "Pengalihan Pelaksana Lapangan hanya dapat dilakukan saat status Menunggu Penyiapan." });

                    logs.Add(new Dictionary<string, string>
                    {
                        ["role"] = "Pelaksana Lapangan",
                        ["from"] = string.IsNullOrEmpty(picNama) ? picNik : $"{picNama} ({picNik})",
                        ["to"] = $"{dto.TargetNama} ({dto.TargetNik})",
                        ["by"] = $"{CurrentName} ({CurrentNik})",
                        ["reason"] = dto.Reason ?? "Penyesuaian jadwal / roster",
                        ["at"] = DateTime.UtcNow.AddHours(8).ToString("dd MMM yyyy HH:mm")
                    });

                    await using var upd = new SqlCommand(@"
                        UPDATE dbo.tbl_t_permintaan_bibit
                        SET pic_lapangan_nik = @tNik, pic_lapangan_nama = @tNama, assigned_at = SYSDATETIME(), delegation_log = @log
                        WHERE req_id = @id", conn);
                    upd.Parameters.AddWithValue("@tNik", dto.TargetNik.Trim());
                    upd.Parameters.AddWithValue("@tNama", dto.TargetNama?.Trim() ?? dto.TargetNik.Trim());
                    upd.Parameters.AddWithValue("@log", JsonSerializer.Serialize(logs));
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();

                    await SendSapNotificationAsync(dto.TargetNik.Trim(),
                        $"Pengalihan Tugas Penyiapan: {reqNo}",
                        $"Anda ditunjuk menggantikan {(string.IsNullOrEmpty(picNama) ? picNik : picNama)} untuk menyiapkan permintaan {reqNo}.",
                        "nursery");
                }
                else
                {
                    if (status != "Pending SPV")
                        return BadRequest(new { status = false, message = "Pengalihan Atasan/Penyetuju hanya dapat dilakukan saat status Menunggu Persetujuan." });

                    logs.Add(new Dictionary<string, string>
                    {
                        ["role"] = "Atasan / Penyetuju",
                        ["from"] = string.IsNullOrEmpty(spvNama) ? spvNik : $"{spvNama} ({spvNik})",
                        ["to"] = $"{dto.TargetNama} ({dto.TargetNik})",
                        ["by"] = $"{CurrentName} ({CurrentNik})",
                        ["reason"] = dto.Reason ?? "Pengalihan otorisasi / roster",
                        ["at"] = DateTime.UtcNow.AddHours(8).ToString("dd MMM yyyy HH:mm")
                    });

                    await using var upd = new SqlCommand(@"
                        UPDATE dbo.tbl_t_permintaan_bibit
                        SET spv_nik = @tNik, spv_nama = @tNama, delegation_log = @log
                        WHERE req_id = @id", conn);
                    upd.Parameters.AddWithValue("@tNik", dto.TargetNik.Trim());
                    upd.Parameters.AddWithValue("@tNama", dto.TargetNama?.Trim() ?? dto.TargetNik.Trim());
                    upd.Parameters.AddWithValue("@log", JsonSerializer.Serialize(logs));
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();

                    await SendSapNotificationAsync(dto.TargetNik.Trim(),
                        $"Pengalihan Approval Permintaan: {reqNo}",
                        $"Approval permintaan bibit/material ({reqNo}) dialihkan kepada Anda oleh {CurrentName}.",
                        "nursery");
                    if (!string.IsNullOrWhiteSpace(pemohonNik))
                    {
                        await SendSapNotificationAsync(pemohonNik,
                            $"Penyetuju {reqNo} Dialihkan",
                            $"Atasan/Penyetuju untuk pengajuan {reqNo} dialihkan ke {dto.TargetNama ?? dto.TargetNik}.",
                            "nursery");
                    }
                }

                return Ok(new { status = true, message = "Berhasil dialihkan." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("cancel")]
        public async Task<IActionResult> CancelPermintaan([FromBody] NurseryCancelDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                string reqNo = "", spvNik = "", picNik = "", status = "";
                await using (var sel = new SqlCommand(
                    "SELECT request_no, ISNULL(spv_nik,''), ISNULL(pic_lapangan_nik,''), ISNULL(status_approval,'') FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn))
                {
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (!await r.ReadAsync())
                        return NotFound(new { status = false, message = "Data pengajuan tidak ditemukan." });
                    reqNo = r.GetString(0);
                    spvNik = r.GetString(1);
                    picNik = r.GetString(2);
                    status = r.GetString(3);
                }

                if (status.StartsWith("Selesai", StringComparison.OrdinalIgnoreCase) || status == "Rejected" || status == "Cancelled")
                    return BadRequest(new { status = false, message = $"Pengajuan berstatus '{status}' tidak dapat dibatalkan." });

                await using (var upd = new SqlCommand(@"
                    UPDATE dbo.tbl_t_permintaan_bibit
                    SET status_approval = 'Cancelled',
                        cancelled_by_nik = @cNik,
                        cancelled_by_nama = @cNama,
                        cancelled_at = SYSDATETIME(),
                        catatan_cancel = @reason
                    WHERE req_id = @id", conn))
                {
                    upd.Parameters.AddWithValue("@cNik", CurrentNik);
                    upd.Parameters.AddWithValue("@cNama", CurrentName);
                    upd.Parameters.AddWithValue("@reason", (object?)dto.Reason ?? "Dibatalkan oleh pemohon");
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();
                }

                if (!string.IsNullOrWhiteSpace(spvNik) && spvNik != CurrentNik)
                    await SendSapNotificationAsync(spvNik, $"Pengajuan {reqNo} Dibatalkan", $"Pengajuan {reqNo} telah dibatalkan oleh {CurrentName}.", "nursery");
                if (!string.IsNullOrWhiteSpace(picNik) && picNik != CurrentNik)
                    await SendSapNotificationAsync(picNik, $"Tugas {reqNo} Dibatalkan", $"Permintaan {reqNo} telah dibatalkan oleh {CurrentName}.", "nursery");

                return Ok(new { status = true, newStatus = "Cancelled" });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("confirm-field")]
        [Consumes("multipart/form-data")]
        public async Task<IActionResult> ConfirmFieldFulfillment([FromForm] IFormCollection form)
        {
            try
            {
                if (!long.TryParse(form["recordId"].FirstOrDefault(), out var recordId) || recordId <= 0)
                    return BadRequest(new { status = false, message = "ID pengajuan tidak valid." });

                var foto = form.Files["foto_serah_terima"] ?? form.Files["foto"] ?? form.Files["image"];
                if (foto == null || foto.Length == 0)
                    return BadRequest(new { status = false, message = "Foto bukti serah terima wajib diunggah." });

                var uploadedFoto = await _imageUploadService.UploadAndCompressImageAsync(foto, "nursery", "serah_terima");
                if (string.IsNullOrEmpty(uploadedFoto))
                    return StatusCode(500, new { status = false, message = "Gagal mengunggah foto bukti serah terima." });

                var catatanLapangan = form["catatanLapangan"].FirstOrDefault()?.Trim();
                var itemsJson = form["itemsJson"].FirstOrDefault();

                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                string reqNo = "", pemohonNik = "", spvNik = "";
                await using (var sel = new SqlCommand(
                    "SELECT request_no, ISNULL(pemohon_nik,''), ISNULL(spv_nik,'') FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn))
                {
                    sel.Parameters.AddWithValue("@id", recordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (!await r.ReadAsync())
                        return NotFound(new { status = false, message = "Data pengajuan tidak ditemukan." });
                    reqNo = r.GetString(0);
                    pemohonNik = r.GetString(1);
                    spvNik = r.GetString(2);
                }

                bool hasRevision = false;
                if (!string.IsNullOrWhiteSpace(itemsJson))
                {
                    var items = JsonSerializer.Deserialize<List<NurseryFieldConfirmItemDto>>(itemsJson, new JsonSerializerOptions { PropertyNameCaseInsensitive = true }) ?? new();
                    foreach (var it in items)
                    {
                        await using var curCmd = new SqlCommand("SELECT CAST(ISNULL(jumlah_diminta,0) AS FLOAT) FROM dbo.tbl_t_permintaan_bibit_detail WHERE req_detail_id = @did AND req_id = @rid", conn);
                        curCmd.Parameters.AddWithValue("@did", it.ReqDetailId);
                        curCmd.Parameters.AddWithValue("@rid", recordId);
                        var origObj = await curCmd.ExecuteScalarAsync();
                        double origQty = origObj != null && origObj != DBNull.Value ? Convert.ToDouble(origObj) : it.JumlahAktual;
                        if (Math.Abs(origQty - it.JumlahAktual) > 0.001) hasRevision = true;

                        await using var dUpd = new SqlCommand(@"
                            UPDATE dbo.tbl_t_permintaan_bibit_detail
                            SET jumlah_aktual = @akt, catatan_revisi = @cat
                            WHERE req_detail_id = @did AND req_id = @rid", conn);
                        dUpd.Parameters.AddWithValue("@akt", (decimal)it.JumlahAktual);
                        dUpd.Parameters.AddWithValue("@cat", (object?)it.CatatanRevisi ?? DBNull.Value);
                        dUpd.Parameters.AddWithValue("@did", it.ReqDetailId);
                        dUpd.Parameters.AddWithValue("@rid", recordId);
                        await dUpd.ExecuteNonQueryAsync();
                    }
                }

                var finalStatus = hasRevision ? "Selesai (Revisi)" : "Selesai";
                await using (var upd = new SqlCommand(@"
                    UPDATE dbo.tbl_t_permintaan_bibit
                    SET status_approval = @st,
                        foto_serah_terima = @foto,
                        catatan_lapangan = @cat,
                        confirmed_by_nik = @cNik,
                        confirmed_by_nama = @cNama,
                        confirmed_at = SYSDATETIME()
                    WHERE req_id = @id", conn))
                {
                    upd.Parameters.AddWithValue("@st", finalStatus);
                    upd.Parameters.AddWithValue("@foto", uploadedFoto);
                    upd.Parameters.AddWithValue("@cat", (object?)catatanLapangan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@cNik", CurrentNik);
                    upd.Parameters.AddWithValue("@cNama", CurrentName);
                    upd.Parameters.AddWithValue("@id", recordId);
                    await upd.ExecuteNonQueryAsync();
                }

                var revNote = hasRevision ? " (terdapat penyesuaian/revisi jumlah aktual)" : "";
                if (!string.IsNullOrWhiteSpace(spvNik))
                {
                    await SendSapNotificationAsync(spvNik,
                        $"Realisasi Lapangan Selesai: {reqNo}",
                        $"Pelaksana Lapangan ({CurrentName}) telah mengonfirmasi serah terima {reqNo}{revNote} beserta foto bukti.",
                        "nursery");
                }
                if (!string.IsNullOrWhiteSpace(pemohonNik) && pemohonNik != spvNik)
                {
                    await SendSapNotificationAsync(pemohonNik,
                        $"Bibit & Material Siap / Diserahkan: {reqNo}",
                        $"Permintaan {reqNo} telah dikonfirmasi oleh Pelaksana Lapangan ({CurrentName}){revNote}. Cek riwayat untuk detail & foto bukti.",
                        "nursery");
                }

                return Ok(new { status = true, newStatus = finalStatus, fotoSerahTerima = uploadedFoto });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPut("submission/{modul}/{id:long}")]
        public async Task<IActionResult> UpdateSubmission(string modul, long id, [FromBody] NurseryUpdateSubmissionDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var m = (modul ?? "").Trim().ToLowerInvariant();
                string docNo = "";
                string currentStatus = "";
                string ownerNik = "";

                if (m == "revegetasi")
                {
                    await using (var sel = new SqlCommand("SELECT ISNULL(no_dokumen,''), ISNULL(status_approval,''), ISNULL(created_by_nik,'') FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id", conn))
                    {
                        sel.Parameters.AddWithValue("@id", id);
                        await using var r = await sel.ExecuteReaderAsync();
                        if (!await r.ReadAsync()) return NotFound(new { status = false, message = "Data tidak ditemukan." });
                        docNo = r.GetString(0);
                        currentStatus = r.GetString(1);
                        ownerNik = r.GetString(2);
                    }
                    if (!string.IsNullOrEmpty(ownerNik) && !string.Equals(ownerNik.Trim(), CurrentNik.Trim(), StringComparison.OrdinalIgnoreCase))
                        return StatusCode(403, new { status = false, message = "Hanya pembuat data yang dapat mengubah pengajuan ini." });
                    if (currentStatus.StartsWith("Selesai", StringComparison.OrdinalIgnoreCase) || currentStatus == "Approved")
                        return BadRequest(new { status = false, message = "Data yang sudah disetujui tidak dapat diubah." });

                    var nextStatus = dto.SubmitDraft ? "Pending SPV" : currentStatus;
                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_revegetasi_harian SET aktivitas_tambahan = COALESCE(@cat, aktivitas_tambahan), status_approval = @st WHERE rev_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@st", nextStatus);
                    upd.Parameters.AddWithValue("@id", id);
                    await upd.ExecuteNonQueryAsync();

                    if (dto.SubmitDraft && currentStatus == "Draft")
                        await NotifyApproverGroupAsync(SpvApprovers, $"Verifikasi SPV: Revegetasi {docNo}", $"Pengajuan Revegetasi {docNo} oleh {CurrentName} menunggu verifikasi SPV.");
                    return Ok(new { status = true, message = dto.SubmitDraft ? "Draft berhasil diajukan ke SPV." : "Catatan Revegetasi berhasil diperbarui." });
                }
                else if (m == "nursery")
                {
                    await using (var sel = new SqlCommand("SELECT ISNULL(no_dokumen,''), ISNULL(status_approval,''), ISNULL(created_by_nik,'') FROM dbo.tbl_t_nursery_harian WHERE tx_id = @id", conn))
                    {
                        sel.Parameters.AddWithValue("@id", id);
                        await using var r = await sel.ExecuteReaderAsync();
                        if (!await r.ReadAsync()) return NotFound(new { status = false, message = "Data tidak ditemukan." });
                        docNo = r.GetString(0);
                        currentStatus = r.GetString(1);
                        ownerNik = r.GetString(2);
                    }
                    if (!string.IsNullOrEmpty(ownerNik) && !string.Equals(ownerNik.Trim(), CurrentNik.Trim(), StringComparison.OrdinalIgnoreCase))
                        return StatusCode(403, new { status = false, message = "Hanya pembuat data yang dapat mengubah pengajuan ini." });
                    if (currentStatus.StartsWith("Selesai", StringComparison.OrdinalIgnoreCase) || currentStatus == "Approved")
                        return BadRequest(new { status = false, message = "Data yang sudah disetujui tidak dapat diubah." });

                    var nextStatus = dto.SubmitDraft ? "Pending SPV" : currentStatus;
                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_nursery_harian SET catatan = COALESCE(@cat, catatan), status_approval = @st WHERE tx_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@st", nextStatus);
                    upd.Parameters.AddWithValue("@id", id);
                    await upd.ExecuteNonQueryAsync();

                    if (dto.SubmitDraft && currentStatus == "Draft")
                        await NotifyApproverGroupAsync(SpvApprovers, $"Verifikasi SPV: Nursery {docNo}", $"Transaksi Nursery {docNo} oleh {CurrentName} menunggu verifikasi SPV.");
                    return Ok(new { status = true, message = dto.SubmitDraft ? "Draft berhasil diajukan ke SPV." : "Catatan Nursery berhasil diperbarui." });
                }
                else if (m == "stl")
                {
                    await using (var sel = new SqlCommand("SELECT ISNULL(no_dokumen,''), ISNULL(status_approval,''), ISNULL(created_by_nik,'') FROM dbo.tbl_t_stl WHERE stl_id = @id", conn))
                    {
                        sel.Parameters.AddWithValue("@id", id);
                        await using var r = await sel.ExecuteReaderAsync();
                        if (!await r.ReadAsync()) return NotFound(new { status = false, message = "Data tidak ditemukan." });
                        docNo = r.GetString(0);
                        currentStatus = r.GetString(1);
                        ownerNik = r.GetString(2);
                    }
                    if (!string.IsNullOrEmpty(ownerNik) && !string.Equals(ownerNik.Trim(), CurrentNik.Trim(), StringComparison.OrdinalIgnoreCase))
                        return StatusCode(403, new { status = false, message = "Hanya pembuat data yang dapat mengubah pengajuan ini." });
                    if (currentStatus.StartsWith("Selesai", StringComparison.OrdinalIgnoreCase) || currentStatus == "Approved")
                        return BadRequest(new { status = false, message = "Data yang sudah disetujui tidak dapat diubah." });

                    var nextStatus = dto.SubmitDraft ? "Pending Supt" : currentStatus;
                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_stl SET catatan = COALESCE(@cat, catatan), status_approval = @st WHERE stl_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@st", nextStatus);
                    upd.Parameters.AddWithValue("@id", id);
                    await upd.ExecuteNonQueryAsync();

                    if (dto.SubmitDraft && currentStatus == "Draft")
                        await NotifyApproverGroupAsync(SuptApprovers, $"Verifikasi Supt: STL {docNo}", $"Pengajuan STL {docNo} oleh {CurrentName} menunggu verifikasi Supt.");
                    return Ok(new { status = true, message = dto.SubmitDraft ? "Draft STL berhasil diajukan ke Supt." : "Catatan STL berhasil diperbarui." });
                }
                else if (m == "permintaan bibit" || m == "permintaan")
                {
                    await using (var sel = new SqlCommand("SELECT ISNULL(request_no,''), ISNULL(status_approval,''), ISNULL(pemohon_nik,'') FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn))
                    {
                        sel.Parameters.AddWithValue("@id", id);
                        await using var r = await sel.ExecuteReaderAsync();
                        if (!await r.ReadAsync()) return NotFound(new { status = false, message = "Data tidak ditemukan." });
                        docNo = r.GetString(0);
                        currentStatus = r.GetString(1);
                        ownerNik = r.GetString(2);
                    }
                    if (!string.IsNullOrEmpty(ownerNik) && !string.Equals(ownerNik.Trim(), CurrentNik.Trim(), StringComparison.OrdinalIgnoreCase))
                        return StatusCode(403, new { status = false, message = "Hanya pembuat data yang dapat mengubah pengajuan ini." });
                    if (currentStatus.StartsWith("Selesai", StringComparison.OrdinalIgnoreCase) || currentStatus == "Approved")
                        return BadRequest(new { status = false, message = "Data yang sudah disetujui tidak dapat diubah." });

                    var nextStatus = dto.SubmitDraft ? "Pending SPV" : currentStatus;
                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_permintaan_bibit SET catatan_approval = COALESCE(@cat, catatan_approval), status_approval = @st WHERE req_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@st", nextStatus);
                    upd.Parameters.AddWithValue("@id", id);
                    await upd.ExecuteNonQueryAsync();

                    if (dto.SubmitDraft && currentStatus == "Draft")
                        await NotifyApproverGroupAsync(SpvApprovers, $"Verifikasi SPV: Permintaan {docNo}", $"Permintaan bibit/material {docNo} oleh {CurrentName} menunggu verifikasi SPV.");
                    return Ok(new { status = true, message = dto.SubmitDraft ? "Draft Permintaan berhasil diajukan ke SPV." : "Catatan Permintaan berhasil diperbarui." });
                }

                return BadRequest(new { status = false, message = "Modul tidak dikenali." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpDelete("submission/{modul}/{id:long}")]
        public async Task<IActionResult> DeleteSubmission(string modul, long id)
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var m = (modul ?? "").Trim().ToLowerInvariant();
                string sql;
                string docNo = "";
                if (m == "revegetasi")
                {
                    await using (var q = new SqlCommand("SELECT ISNULL(no_dokumen,'') FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id", conn))
                    {
                        q.Parameters.AddWithValue("@id", id);
                        docNo = (await q.ExecuteScalarAsync())?.ToString() ?? "";
                    }
                    await using var delDet = new SqlCommand("DELETE FROM dbo.tbl_t_revegetasi_detail_spesies WHERE rev_id = @id", conn);
                    delDet.Parameters.AddWithValue("@id", id);
                    await delDet.ExecuteNonQueryAsync();
                    sql = "DELETE FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id";
                }
                else if (m == "nursery")
                {
                    await using (var q = new SqlCommand("SELECT ISNULL(no_dokumen,'') FROM dbo.tbl_t_nursery_harian WHERE tx_id = @id", conn))
                    {
                        q.Parameters.AddWithValue("@id", id);
                        docNo = (await q.ExecuteScalarAsync())?.ToString() ?? "";
                    }
                    sql = "DELETE FROM dbo.tbl_t_nursery_harian WHERE tx_id = @id";
                }
                else if (m == "stl")
                {
                    await using (var q = new SqlCommand("SELECT ISNULL(no_dokumen,'') FROM dbo.tbl_t_stl WHERE stl_id = @id", conn))
                    {
                        q.Parameters.AddWithValue("@id", id);
                        docNo = (await q.ExecuteScalarAsync())?.ToString() ?? "";
                    }
                    sql = "DELETE FROM dbo.tbl_t_stl WHERE stl_id = @id";
                }
                else if (m == "permintaan bibit" || m == "permintaan")
                {
                    await using (var q = new SqlCommand("SELECT ISNULL(request_no,'') FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn))
                    {
                        q.Parameters.AddWithValue("@id", id);
                        docNo = (await q.ExecuteScalarAsync())?.ToString() ?? "";
                    }
                    await using var delDet = new SqlCommand("DELETE FROM dbo.tbl_t_permintaan_bibit_detail WHERE req_id = @id", conn);
                    delDet.Parameters.AddWithValue("@id", id);
                    await delDet.ExecuteNonQueryAsync();
                    sql = "DELETE FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id";
                }
                else
                {
                    return BadRequest(new { status = false, message = "Modul tidak dikenali." });
                }

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@id", id);
                var affected = await cmd.ExecuteNonQueryAsync();
                if (affected > 0 && !string.IsNullOrWhiteSpace(docNo))
                {
                    await MarkNurseryNotificationsActionedAsync(docNo);
                }
                return Ok(new { status = affected > 0, message = affected > 0 ? "Data berhasil dihapus." : "Data tidak ditemukan." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        private async Task MarkNurseryNotificationsActionedAsync(string docNo)
        {
            try
            {
                var pending = await _sapContext.Notifications
                    .Where(n => n.NotifType == "nursery_approval" && !n.IsActioned && n.Message.Contains(docNo))
                    .ToListAsync();
                if (pending.Count > 0)
                {
                    foreach (var n in pending)
                    {
                        n.IsRead = true;
                        n.IsActioned = true;
                    }
                    await _sapContext.SaveChangesAsync();
                }
            }
            catch { }
        }

        private async Task SendSapNotificationAsync(string recipientNik, string title, string message, string category)
        {
            try
            {
                _sapContext.Notifications.Add(new Notification
                {
                    RecipientNik = recipientNik,
                    Title = title,
                    Message = message,
                    Url = "/nursery",
                    IsRead = false,
                    CreatedAt = DateTime.UtcNow.AddHours(8),
                    NotifType = "nursery_approval",
                    Category = category,
                    SenderName = CurrentName,
                    Priority = "high"
                });
                await _sapContext.SaveChangesAsync();
            }
            catch
            {
                // Jangan menggagalkan transaksi utama jika insert notifikasi gagal
            }
        }
    }

    public class NurseryEmployeeOptionDto
    {
        public string Nik { get; set; } = "";
        public string Nama { get; set; } = "";
        public string Departemen { get; set; } = "";
        public string Jabatan { get; set; } = "";
        public string Perusahaan { get; set; } = "";
        public int CompanyId { get; set; }
    }

    public class StlInputDto
    {
        public string? Pit { get; set; }
        public string? Area { get; set; }
        public string? Waktu { get; set; }
        public string? BulanBa { get; set; }
        public double LuasRencanaHa { get; set; }
        public double LuasAktualHa { get; set; }
        public string? MitraKerja { get; set; }
        public string? Keterangan { get; set; }
        public string? FotoUrl { get; set; }
        public string? ShapefileUrl { get; set; }
    }

    public class RevegetasiInputDto
    {
        public long? DraftId { get; set; }
        public string Tanggal { get; set; } = "";
        public int WeekNo { get; set; }
        public int LokasiId { get; set; }
        public string? Perusahaan { get; set; }
        public string? Team { get; set; }
        public string? Crew { get; set; }
        public List<string>? CrewNiks { get; set; }
        public int JumlahPekerja { get; set; }
        public double JamKerja { get; set; }
        public int PekerjaanId { get; set; }
        public double LuasDikerjakanHa { get; set; }
        public string? StatusApproval { get; set; }
        public string? SpvNik { get; set; }
        public string? SpvNama { get; set; }
        public string? AktivitasJson { get; set; }
        public string? AktivitasTambahan { get; set; }
        public string? FotoDokumentasiJson { get; set; }
        public List<RevegetasiDetailDto>? Details { get; set; }
    }

    public class RevegetasiDetailDto
    {
        public int? SpesiesId { get; set; }
        public int? MaterialId { get; set; }
        public string? Kategori { get; set; }
        public double Jumlah { get; set; }
        public string? Satuan { get; set; }
    }

    public class NurseryTxInputDto
    {
        public string Tanggal { get; set; } = "";
        public int JenisTxId { get; set; }
        public int? SpesiesId { get; set; }
        public int? MaterialId { get; set; }
        public string? KategoriTx { get; set; }
        public string? DetailTx { get; set; }
        public string? JenisItem { get; set; }
        public int Jumlah { get; set; }
        public int? LokasiId { get; set; }
        public string? Keterangan { get; set; }
        public string? Perusahaan { get; set; }
        public string? PicNik { get; set; }
        public string? SpvNik { get; set; }
        public string? SpvNama { get; set; }
    }

    public class PermintaanBibitInputDto
    {
        public string NamaPemohon { get; set; } = "";
        public string? PemohonNik { get; set; }
        public string? PerusahaanInstansi { get; set; }
        public string? NoHp { get; set; }
        public string? KategoriProgram { get; set; }
        public string? RencanaLokasi { get; set; }
        public double EstimasiLuasHa { get; set; }
        public string? TitikKoordinat { get; set; }
        public string? TanggalRencanaAmbil { get; set; }
        public string? SpvNik { get; set; }
        public string? SpvNama { get; set; }
        public List<PermintaanBibitDetailDto>? Details { get; set; }
    }

    public class PermintaanBibitDetailDto
    {
        public string? JenisAset { get; set; }
        public int? SpesiesId { get; set; }
        public int? MaterialId { get; set; }
        public double JumlahDiminta { get; set; }
        public string? Satuan { get; set; }
    }

    public class NurseryApproveDto
    {
        public string Modul { get; set; } = "";
        public long RecordId { get; set; }
        public string? DocumentNo { get; set; }
        public string? Action { get; set; }
        public string? Catatan { get; set; }
        public string? PicLapanganNik { get; set; }
        public string? PicLapanganNama { get; set; }
    }

    public class NurseryDelegateDto
    {
        public long RecordId { get; set; }
        public string Role { get; set; } = "FIELD"; // "SPV" or "FIELD"
        public string TargetNik { get; set; } = "";
        public string? TargetNama { get; set; }
        public string? Reason { get; set; }
    }

    public class NurseryCancelDto
    {
        public long RecordId { get; set; }
        public string? Reason { get; set; }
    }

    public class NurseryFieldConfirmItemDto
    {
        public long ReqDetailId { get; set; }
        public double JumlahAktual { get; set; }
        public string? CatatanRevisi { get; set; }
    }

    public class NurseryUpdateSubmissionDto
    {
        public string? Catatan { get; set; }
        public bool SubmitDraft { get; set; }
    }
}
