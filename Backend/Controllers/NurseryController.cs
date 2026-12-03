using System.Security.Claims;
using Indexsafe.Api.Data;
using Indexsafe.Api.Models;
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

        public NurseryController(IConfiguration config, AppDbContext sapContext)
        {
            _nursariConn = config.GetConnectionString("NursariConnection")
                ?? throw new InvalidOperationException("NursariConnection not configured.");
            _sapContext = sapContext;
        }

        private string CurrentNik => User.FindFirst("Nik")?.Value
            ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value
            ?? "";

        private string CurrentName => User.FindFirst("Nama")?.Value
            ?? User.FindFirst(ClaimTypes.Name)?.Value
            ?? CurrentNik;

        private async Task EnsureExtendedColumnsAsync(SqlConnection conn)
        {
            const string sql = @"
                IF COL_LENGTH('dbo.tbl_t_revegetasi_harian', 'perusahaan') IS NULL
                    ALTER TABLE dbo.tbl_t_revegetasi_harian ADD perusahaan NVARCHAR(150) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL, approved_at DATETIME2 NULL;
                IF COL_LENGTH('dbo.tbl_t_nursery_harian', 'perusahaan') IS NULL
                    ALTER TABLE dbo.tbl_t_nursery_harian ADD perusahaan NVARCHAR(150) NULL, pic_nik NVARCHAR(30) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL;
                IF COL_LENGTH('dbo.tbl_t_permintaan_bibit', 'pemohon_nik') IS NULL
                    ALTER TABLE dbo.tbl_t_permintaan_bibit ADD pemohon_nik NVARCHAR(30) NULL, spv_nik NVARCHAR(30) NULL, spv_nama NVARCHAR(120) NULL, approved_nama NVARCHAR(120) NULL, approved_at DATETIME2 NULL, catatan_approval NVARCHAR(300) NULL;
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
                var q = from k in _sapContext.Karyawans.AsNoTracking()
                        join p in _sapContext.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal
                        join j in _sapContext.Jabatans.AsNoTracking() on k.IdJabatan equals j.JabatanId into jg
                        from j in jg.DefaultIfEmpty()
                        join d in _sapContext.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg
                        from d in dg.DefaultIfEmpty()
                        join c in _sapContext.Perusahaans.AsNoTracking() on k.IdPerusahaan equals c.PerusahaanId into cg
                        from c in cg.DefaultIfEmpty()
                        where k.StatusAktif
                        select new
                        {
                            nik = k.NoNik,
                            nama = p.NamaLengkap,
                            departemen = d != null ? d.NamaDepartemen : "",
                            jabatan = j != null ? j.NamaJabatan : "Staff",
                            perusahaan = c != null ? c.NamaPerusahaan : "",
                            companyId = k.IdPerusahaan
                        };

                if (envOnly)
                {
                    q = q.Where(e =>
                        e.perusahaan.ToUpper().Contains("INDEXIM") &&
                        (e.departemen.ToUpper().Contains("ENV") || e.departemen.ToUpper().Contains("LINGKUNGAN")));
                }
                else if (companyId.HasValue && companyId.Value > 0)
                {
                    q = q.Where(e => e.companyId == companyId.Value);
                }
                else if (!string.IsNullOrWhiteSpace(companyName))
                {
                    var cn = companyName.Trim().ToLower();
                    q = q.Where(e => e.perusahaan.ToLower().Contains(cn));
                }

                if (!string.IsNullOrWhiteSpace(query))
                {
                    var cleanQ = query.Trim().ToLower();
                    q = q.Where(e => e.nama.ToLower().Contains(cleanQ) || e.nik.ToLower().Contains(cleanQ));
                }

                var list = await q
                    .OrderBy(e => e.nama)
                    .Take(Math.Clamp(limit, 1, 100))
                    .ToListAsync();

                return Ok(new { status = true, data = list });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpGet("submissions")]
        public async Task<IActionResult> GetSubmissions()
        {
            try
            {
                await using var conn = new SqlConnection(_nursariConn);
                await conn.OpenAsync();
                await EnsureExtendedColumnsAsync(conn);

                var items = new List<object>();

                const string sqlRev = @"
                    SELECT TOP 25 r.rev_id, ISNULL(r.no_dokumen, CONCAT('REV-', r.rev_id)), r.tanggal,
                           CONCAT(ISNULL(p.kode_pit,''), ' • ', l.area, ' ', ISNULL(l.sub_area,'')),
                           CONCAT(j.nama_pekerjaan, ' • ', CAST(r.luas_dikerjakan_ha AS DECIMAL(10,2)), ' Ha'),
                           r.status_approval, ISNULL(r.perusahaan, ISNULL(pel.nama_pelaksana,'-')),
                           ISNULL(r.spv_nik,''), ISNULL(r.spv_nama,''), ISNULL(r.approved_l1_by,''), ISNULL(r.created_by_nik,'')
                    FROM dbo.tbl_t_revegetasi_harian r
                    LEFT JOIN dbo.tbl_m_lokasi_reklamasi l ON r.lokasi_id = l.lokasi_id
                    LEFT JOIN dbo.tbl_m_pit p ON l.pit_id = p.pit_id
                    LEFT JOIN dbo.tbl_m_jenis_pekerjaan j ON r.pekerjaan_id = j.pekerjaan_id
                    LEFT JOIN dbo.tbl_m_pelaksana pel ON r.pelaksana_id = pel.pelaksana_id
                    ORDER BY r.created_at DESC;";
                await using (var cmd = new SqlCommand(sqlRev, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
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
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                const string sqlNrs = @"
                    SELECT TOP 25 n.tx_id, ISNULL(n.no_dokumen, CONCAT('NRS-', n.tx_id)), n.tanggal,
                           ISNULL(l.area, 'Nursery IPM'),
                           CONCAT(t.nama_tx, ' • ', s.nama_spesies, ' (', n.jumlah, ' ', s.satuan, ')'),
                           n.status_approval, ISNULL(n.perusahaan, ISNULL(pel.nama_pelaksana,'Nursery IPM')),
                           ISNULL(n.spv_nik,''), ISNULL(n.spv_nama,''), ISNULL(n.approved_l1_by,''), ISNULL(n.created_by_nik,'')
                    FROM dbo.tbl_t_nursery_harian n
                    LEFT JOIN dbo.tbl_m_jenis_transaksi_nursery t ON n.jenis_tx_id = t.jenis_tx_id
                    LEFT JOIN dbo.tbl_m_spesies s ON n.spesies_id = s.spesies_id
                    LEFT JOIN dbo.tbl_m_lokasi_reklamasi l ON n.lokasi_id = l.lokasi_id
                    LEFT JOIN dbo.tbl_m_pelaksana pel ON n.pelaksana_id = pel.pelaksana_id
                    ORDER BY n.created_at DESC;";
                await using (var cmd = new SqlCommand(sqlNrs, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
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
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                const string sqlReq = @"
                    SELECT TOP 25 req_id, request_no, tanggal_pengajuan, ISNULL(rencana_lokasi,'-'),
                           CONCAT(nama_pemohon, ' • ', ISNULL(kategori_program,'')),
                           status_approval, ISNULL(perusahaan_instansi, 'Internal'),
                           ISNULL(spv_nik,''), ISNULL(spv_nama,''), ISNULL(approved_nama, ISNULL(approved_by_nik,'')), ISNULL(pemohon_nik,'')
                    FROM dbo.tbl_t_permintaan_bibit
                    ORDER BY created_at DESC;";
                await using (var cmd = new SqlCommand(sqlReq, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        items.Add(new
                        {
                            recordId = r.GetInt64(0),
                            id = r.GetString(1),
                            modul = "Permintaan Bibit",
                            tanggal = r.GetDateTime(2).ToString("dd MMM yyyy"),
                            lokasi = r.GetString(3),
                            ringkasan = r.GetString(4),
                            status = r.GetString(5),
                            pelaksana = r.GetString(6),
                            spvNik = r.GetString(7),
                            spvNama = r.GetString(8),
                            approvedBy = r.GetString(9),
                            createdByNik = r.GetString(10),
                            createdSort = r.GetDateTime(2)
                        });
                    }
                }

                return Ok(new { status = true, data = items });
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

                var docNo = $"REV-{DateTime.UtcNow:yyyyMMddHHmmss}";
                const string sql = @"
                    INSERT INTO dbo.tbl_t_revegetasi_harian
                        (no_dokumen, tanggal, week_no, lokasi_id, perusahaan, crew, jumlah_pekerja, jam_kerja, pekerjaan_id, luas_dikerjakan_ha, status_approval, created_by_nik, spv_nik, spv_nama)
                    OUTPUT INSERTED.rev_id
                    VALUES
                        (@doc, @tgl, @wk, @loc, @comp, @crew, @emp, @jam, @pkj, @luas, @st, @nik, @spvNik, @spvNama);";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@doc", docNo);
                cmd.Parameters.AddWithValue("@tgl", DateTime.Parse(dto.Tanggal));
                cmd.Parameters.AddWithValue("@wk", dto.WeekNo);
                cmd.Parameters.AddWithValue("@loc", dto.LokasiId);
                cmd.Parameters.AddWithValue("@comp", (object?)dto.Perusahaan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@crew", (object?)dto.Crew ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@emp", dto.JumlahPekerja);
                cmd.Parameters.AddWithValue("@jam", dto.JamKerja);
                cmd.Parameters.AddWithValue("@pkj", dto.PekerjaanId);
                cmd.Parameters.AddWithValue("@luas", dto.LuasDikerjakanHa);
                cmd.Parameters.AddWithValue("@st", dto.StatusApproval ?? "Pending SPV");
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                cmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);

                var revId = Convert.ToInt64(await cmd.ExecuteScalarAsync());

                if (dto.Details != null)
                {
                    foreach (var d in dto.Details)
                    {
                        await using var dcmd = new SqlCommand(
                            "INSERT INTO dbo.tbl_t_revegetasi_detail_spesies (rev_id, spesies_id, jumlah, satuan) VALUES (@revId, @spId, @jml, @sat);",
                            conn);
                        dcmd.Parameters.AddWithValue("@revId", revId);
                        dcmd.Parameters.AddWithValue("@spId", (object?)d.SpesiesId ?? DBNull.Value);
                        dcmd.Parameters.AddWithValue("@jml", d.Jumlah);
                        dcmd.Parameters.AddWithValue("@sat", d.Satuan ?? "Batang");
                        await dcmd.ExecuteNonQueryAsync();
                    }
                }

                if ((dto.StatusApproval ?? "Pending SPV") == "Pending SPV" && !string.IsNullOrWhiteSpace(dto.SpvNik))
                {
                    await SendSapNotificationAsync(
                        dto.SpvNik!,
                        "Approval Laporan Revegetasi",
                        $"{CurrentName} mengajukan laporan Revegetasi ({docNo}, {dto.LuasDikerjakanHa:0.##} Ha) untuk diverifikasi/disetujui.",
                        "nursery");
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
                        (no_dokumen, tanggal, week_no, bulan, tahun, jenis_tx_id, spesies_id, jumlah, lokasi_id, keterangan, status_approval, created_by_nik, perusahaan, pic_nik, spv_nik, spv_nama)
                    OUTPUT INSERTED.tx_id
                    VALUES
                        (@doc, @tgl, @wk, @bln, @thn, @jtx, @sp, @jml, @loc, @ket, 'Pending SPV', @nik, @comp, @pic, @spvNik, @spvNama);";

                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@doc", docNo);
                cmd.Parameters.AddWithValue("@tgl", tgl);
                cmd.Parameters.AddWithValue("@wk", System.Globalization.ISOWeek.GetWeekOfYear(tgl));
                cmd.Parameters.AddWithValue("@bln", tgl.Month);
                cmd.Parameters.AddWithValue("@thn", tgl.Year);
                cmd.Parameters.AddWithValue("@jtx", dto.JenisTxId);
                cmd.Parameters.AddWithValue("@sp", dto.SpesiesId);
                cmd.Parameters.AddWithValue("@jml", dto.Jumlah);
                cmd.Parameters.AddWithValue("@loc", (object?)dto.LokasiId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@ket", (object?)dto.Keterangan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                cmd.Parameters.AddWithValue("@comp", (object?)dto.Perusahaan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@pic", (object?)dto.PicNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNik", (object?)dto.SpvNik ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@spvNama", (object?)dto.SpvNama ?? DBNull.Value);

                var txId = Convert.ToInt64(await cmd.ExecuteScalarAsync());

                if (!string.IsNullOrWhiteSpace(dto.SpvNik))
                {
                    await SendSapNotificationAsync(
                        dto.SpvNik!,
                        "Approval Transaksi Nursery",
                        $"{CurrentName} mengajukan transaksi Nursery ({docNo}, {dto.Jumlah} bibit) untuk dilakukan approval.",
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

                var newStatus = dto.Action?.Equals("Reject", StringComparison.OrdinalIgnoreCase) == true ? "Rejected" : "Approved";
                var approverDisplay = $"{CurrentName} ({CurrentNik})";
                string requesterNik = "";
                string docNo = dto.DocumentNo ?? "";

                if (dto.Modul == "Permintaan Bibit")
                {
                    await using var sel = new SqlCommand("SELECT ISNULL(pemohon_nik,''), request_no FROM dbo.tbl_t_permintaan_bibit WHERE req_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                    }
                    await r.CloseAsync();

                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_permintaan_bibit SET status_approval = @st, approved_by_nik = @nik, approved_nama = @nama, approved_at = SYSDATETIME(), catatan_approval = @cat WHERE req_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@st", newStatus);
                    upd.Parameters.AddWithValue("@nik", CurrentNik);
                    upd.Parameters.AddWithValue("@nama", CurrentName);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();
                }
                else if (dto.Modul == "Nursery")
                {
                    await using var sel = new SqlCommand("SELECT ISNULL(created_by_nik,''), ISNULL(no_dokumen,'') FROM dbo.tbl_t_nursery_harian WHERE tx_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                    }
                    await r.CloseAsync();

                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_nursery_harian SET status_approval = @st, approved_l1_by = @app, approved_l1_at = SYSDATETIME(), catatan_revisi = @cat WHERE tx_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@st", newStatus);
                    upd.Parameters.AddWithValue("@app", approverDisplay);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();
                }
                else
                {
                    await using var sel = new SqlCommand("SELECT ISNULL(created_by_nik,''), ISNULL(no_dokumen,'') FROM dbo.tbl_t_revegetasi_harian WHERE rev_id = @id", conn);
                    sel.Parameters.AddWithValue("@id", dto.RecordId);
                    await using var r = await sel.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        requesterNik = r.GetString(0);
                        docNo = r.GetString(1);
                    }
                    await r.CloseAsync();

                    await using var upd = new SqlCommand(
                        "UPDATE dbo.tbl_t_revegetasi_harian SET status_approval = @st, approved_l1_by = @app, approved_at = SYSDATETIME(), catatan_revisi = @cat WHERE rev_id = @id",
                        conn);
                    upd.Parameters.AddWithValue("@st", newStatus);
                    upd.Parameters.AddWithValue("@app", approverDisplay);
                    upd.Parameters.AddWithValue("@cat", (object?)dto.Catatan ?? DBNull.Value);
                    upd.Parameters.AddWithValue("@id", dto.RecordId);
                    await upd.ExecuteNonQueryAsync();
                }

                if (!string.IsNullOrWhiteSpace(requesterNik))
                {
                    var statusLabel = newStatus == "Approved" ? "DISETUJUI (APPROVED)" : "DITOLAK (REJECTED)";
                    await SendSapNotificationAsync(
                        requesterNik,
                        $"Status Pengajuan {dto.Modul}: {newStatus}",
                        $"Pengajuan {dto.Modul} ({docNo}) Anda telah {statusLabel} oleh {approverDisplay}.",
                        "nursery");
                }

                return Ok(new { status = true, newStatus, approvedBy = approverDisplay });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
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

    public class RevegetasiInputDto
    {
        public string Tanggal { get; set; } = "";
        public int WeekNo { get; set; }
        public int LokasiId { get; set; }
        public string? Perusahaan { get; set; }
        public string? Crew { get; set; }
        public int JumlahPekerja { get; set; }
        public double JamKerja { get; set; }
        public int PekerjaanId { get; set; }
        public double LuasDikerjakanHa { get; set; }
        public string? StatusApproval { get; set; }
        public string? SpvNik { get; set; }
        public string? SpvNama { get; set; }
        public List<RevegetasiDetailDto>? Details { get; set; }
    }

    public class RevegetasiDetailDto
    {
        public int? SpesiesId { get; set; }
        public double Jumlah { get; set; }
        public string? Satuan { get; set; }
    }

    public class NurseryTxInputDto
    {
        public string Tanggal { get; set; } = "";
        public int JenisTxId { get; set; }
        public int SpesiesId { get; set; }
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
    }
}
