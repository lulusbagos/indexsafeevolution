using System.Security.Claims;
using System.Text.Json;
using Indexsafe.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api/plasticut")]
    [Authorize]
    public class PlasticutController : ControllerBase
    {
        private readonly string _sapConn;
        private readonly ImageUploadService _imageUploadService;

        public PlasticutController(IConfiguration config, ImageUploadService imageUploadService)
        {
            _sapConn = config.GetConnectionString("DefaultConnection")
                ?? throw new InvalidOperationException("DefaultConnection not configured.");
            _imageUploadService = imageUploadService;
        }

        private string CurrentNik => User.FindFirst("Nik")?.Value
            ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value
            ?? "";

        private string CurrentName => User.FindFirst("Nama")?.Value
            ?? User.FindFirst(ClaimTypes.Name)?.Value
            ?? CurrentNik;

        private static readonly string[] BokAreaOptions = new[]
        {
            "Area Kantor",
            "Area Tempat Parkir/Taman/Jalan",
            "Area Ruang Tunggu",
            "Area Tempat Makan",
            "Sampah Kapal (Khusus Pelabuhan)",
            "Area Lain (sebutkan jika ada)"
        };

        private static readonly string[] DefaultPickupLocations = new[]
        {
            "Kantor Utama / Main Office",
            "Mess & Camp Karyawan",
            "Kantin / Area Makan",
            "Workshop & Gudang",
            "Port / Pelabuhan",
            "TPS3R / Bank Sampah",
            "Pos Security & Ruang Tunggu"
        };

        private async Task EnsurePlasticutTablesAsync(SqlConnection conn)
        {
            const string sql = @"
                IF OBJECT_ID('dbo.tbl_m_plasticut_perusahaan', 'U') IS NULL
                CREATE TABLE dbo.tbl_m_plasticut_perusahaan (
                    id INT IDENTITY(1,1) PRIMARY KEY,
                    nama_perusahaan NVARCHAR(255) NOT NULL UNIQUE,
                    email_hse NVARCHAR(255) NULL,
                    email_pjo NVARCHAR(255) NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_m_plasticut_departemen', 'U') IS NULL
                CREATE TABLE dbo.tbl_m_plasticut_departemen (
                    id INT IDENTITY(1,1) PRIMARY KEY,
                    nama_perusahaan NVARCHAR(255) NOT NULL,
                    departemen NVARCHAR(255) NOT NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_m_plasticut_area', 'U') IS NULL
                CREATE TABLE dbo.tbl_m_plasticut_area (
                    id INT IDENTITY(1,1) PRIMARY KEY,
                    nama_area NVARCHAR(255) NOT NULL UNIQUE,
                    urutan INT NOT NULL DEFAULT 1,
                    is_active BIT NOT NULL DEFAULT 1,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_m_plasticut_lokasi_pickup', 'U') IS NULL
                CREATE TABLE dbo.tbl_m_plasticut_lokasi_pickup (
                    id INT IDENTITY(1,1) PRIMARY KEY,
                    nama_lokasi NVARCHAR(255) NOT NULL UNIQUE,
                    urutan INT NOT NULL DEFAULT 1,
                    is_active BIT NOT NULL DEFAULT 1,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_r_plasticut_jenis_plastik', 'U') IS NULL
                CREATE TABLE dbo.tbl_r_plasticut_jenis_plastik (
                    id INT IDENTITY(1,1) PRIMARY KEY,
                    kode_plastik NVARCHAR(50) NOT NULL UNIQUE,
                    nama_plastik NVARCHAR(150) NOT NULL,
                    contoh_material NVARCHAR(255) NOT NULL DEFAULT '',
                    is_pirolisis_feed BIT NOT NULL DEFAULT 1,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_r_plasticut_log_bok_period_meta', 'U') IS NULL
                CREATE TABLE dbo.tbl_r_plasticut_log_bok_period_meta (
                    id BIGINT IDENTITY(1,1) PRIMARY KEY,
                    perusahaan_nama NVARCHAR(255) NOT NULL,
                    period_start_year INT NOT NULL,
                    period_end_year INT NOT NULL,
                    lokasi_ttd NVARCHAR(255) NOT NULL DEFAULT '',
                    jabatan_pimpinan NVARCHAR(150) NOT NULL DEFAULT 'Manager Environmental',
                    nama_pimpinan NVARCHAR(150) NOT NULL DEFAULT 'Aristya Ferdian',
                    nopeg_pimpinan NVARCHAR(50) NOT NULL DEFAULT '15011810033',
                    jabatan_pemeriksa NVARCHAR(150) NOT NULL DEFAULT 'SPT Environmental',
                    nama_pemeriksa NVARCHAR(150) NOT NULL DEFAULT 'Albertus Arief Wibisono',
                    nopeg_pemeriksa NVARCHAR(50) NOT NULL DEFAULT '18101860174',
                    jabatan_penyusun NVARCHAR(150) NOT NULL DEFAULT 'SPV Environmental',
                    nama_penyusun NVARCHAR(150) NOT NULL DEFAULT 'Aminah Iriani',
                    nopeg_penyusun NVARCHAR(50) NOT NULL DEFAULT '',
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_t_plasticut_laporan', 'U') IS NULL
                CREATE TABLE dbo.tbl_t_plasticut_laporan (
                    id BIGINT IDENTITY(1,1) PRIMARY KEY,
                    organisasi NVARCHAR(255) NOT NULL,
                    departemen NVARCHAR(255) NULL,
                    lokasi NVARCHAR(255) NULL,
                    periode NVARCHAR(100) NULL,
                    target NVARCHAR(100) NULL,
                    sumber_sampah NVARCHAR(MAX) NULL,
                    jenis_plastik NVARCHAR(MAX) NULL,
                    pengurangan_data_json NVARCHAR(MAX) NULL,
                    total_dikurangi_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    persentase_pengurangan NVARCHAR(50) NOT NULL DEFAULT '0',
                    alternatif_jenis NVARCHAR(MAX) NULL,
                    alternatif_jumlah_sebelum NVARCHAR(150) NULL,
                    alternatif_jumlah_sesudah NVARCHAR(150) NULL,
                    kumpul_jumlah_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    kumpul_cara_pengolahan NVARCHAR(MAX) NULL,
                    kesimpulan NVARCHAR(MAX) NULL,
                    rekomendasi NVARCHAR(MAX) NULL,
                    dokumentasi_path NVARCHAR(500) NULL,
                    data_pendukung_path NVARCHAR(500) NULL,
                    tanda_tangan NVARCHAR(MAX) NULL,
                    dibuat_oleh NVARCHAR(255) NULL,
                    dibuat_oleh_nik NVARCHAR(50) NULL,
                    email_pengirim NVARCHAR(255) NULL,
                    status NVARCHAR(50) NOT NULL DEFAULT 'pending_hse_approval',
                    approved_by_hse_at DATETIME2 NULL,
                    approved_by_pjo_at DATETIME2 NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_t_plasticut_log_bok', 'U') IS NULL
                CREATE TABLE dbo.tbl_t_plasticut_log_bok (
                    id BIGINT IDENTITY(1,1) PRIMARY KEY,
                    tanggal DATE NOT NULL,
                    perusahaan_id INT NULL,
                    perusahaan_nama NVARCHAR(255) NOT NULL,
                    area NVARCHAR(255) NOT NULL,
                    area_lain NVARCHAR(255) NOT NULL DEFAULT '',
                    sampah_organik_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    sampah_anorganik_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    sampah_residu_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    total_sampah_kg DECIMAL(12,2) NOT NULL DEFAULT 0,
                    kendaraan_jenis NVARCHAR(150) NOT NULL DEFAULT '',
                    petugas_nama NVARCHAR(150) NOT NULL DEFAULT '',
                    tujuan_akhir NVARCHAR(150) NOT NULL DEFAULT '',
                    created_by_nik NVARCHAR(50) NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_t_plasticut_log_bok_pickup', 'U') IS NULL
                CREATE TABLE dbo.tbl_t_plasticut_log_bok_pickup (
                    id BIGINT IDENTITY(1,1) PRIMARY KEY,
                    tanggal DATE NOT NULL,
                    perusahaan_id INT NULL,
                    perusahaan_nama NVARCHAR(255) NOT NULL,
                    lokasi_pengambilan NVARCHAR(255) NOT NULL,
                    status_diambil BIT NOT NULL DEFAULT 1,
                    keterangan NVARCHAR(500) NOT NULL DEFAULT '',
                    created_by_nik NVARCHAR(50) NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );
                IF OBJECT_ID('dbo.tbl_t_plasticut_pirolisis', 'U') IS NULL
                CREATE TABLE dbo.tbl_t_plasticut_pirolisis (
                    id BIGINT IDENTITY(1,1) PRIMARY KEY,
                    tanggal DATE NOT NULL,
                    feed_plastik NVARCHAR(255) NOT NULL DEFAULT '',
                    jenis_plastik NVARCHAR(500) NOT NULL DEFAULT '',
                    hasil_solar_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    hasil_minyak_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    hasil_bensin_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    hasil_total_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    stock_awal_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    digunakan_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    stock_akhir_liter DECIMAL(12,2) NOT NULL DEFAULT 0,
                    keterangan_penggunaan NVARCHAR(500) NOT NULL DEFAULT '',
                    created_by_nik NVARCHAR(50) NULL,
                    created_by_nama NVARCHAR(150) NULL,
                    created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
                    updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
                );";
            await using var cmd = new SqlCommand(sql, conn);
            await cmd.ExecuteNonQueryAsync();
        }

        [HttpGet("masters")]
        public async Task<IActionResult> GetMasters()
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var companies = new List<object>();
                await using (var cmd = new SqlCommand("SELECT id, nama_perusahaan, ISNULL(email_hse,''), ISNULL(email_pjo,'') FROM dbo.tbl_m_plasticut_perusahaan ORDER BY id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        companies.Add(new
                        {
                            id = r.GetInt32(0),
                            namaPerusahaan = r.GetString(1),
                            emailHse = r.GetString(2),
                            emailPjo = r.GetString(3)
                        });
                    }
                }

                var depts = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
                await using (var cmd = new SqlCommand("SELECT nama_perusahaan, departemen FROM dbo.tbl_m_plasticut_departemen ORDER BY nama_perusahaan, departemen", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        var comp = r.GetString(0);
                        var dept = r.GetString(1);
                        if (!depts.TryGetValue(comp, out var list))
                        {
                            list = new List<string>();
                            depts[comp] = list;
                        }
                        list.Add(dept);
                    }
                }

                var areas = new List<string>();
                await using (var cmd = new SqlCommand("SELECT nama_area FROM dbo.tbl_m_plasticut_area WHERE is_active = 1 ORDER BY urutan, id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync()) areas.Add(r.GetString(0));
                }

                var pickupLocs = new List<string>();
                await using (var cmd = new SqlCommand("SELECT nama_lokasi FROM dbo.tbl_m_plasticut_lokasi_pickup WHERE is_active = 1 ORDER BY urutan, id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync()) pickupLocs.Add(r.GetString(0));
                }

                var jenisPlastik = new List<object>();
                await using (var cmd = new SqlCommand("SELECT kode_plastik, nama_plastik, contoh_material, is_pirolisis_feed FROM dbo.tbl_r_plasticut_jenis_plastik ORDER BY id", conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync())
                    {
                        jenisPlastik.Add(new
                        {
                            kode = r.GetString(0),
                            nama = r.GetString(1),
                            contoh = r.GetString(2),
                            isPirolisisFeed = r.GetBoolean(3)
                        });
                    }
                }

                var activeCompanies = new List<string>();
                const string sqlActiveComp = @"
                    SELECT DISTINCT val FROM (
                        SELECT LTRIM(RTRIM(perusahaan_nama)) AS val FROM dbo.tbl_t_plasticut_log_bok WHERE ISNULL(LTRIM(RTRIM(perusahaan_nama)),'') <> ''
                        UNION
                        SELECT LTRIM(RTRIM(organisasi)) AS val FROM dbo.tbl_t_plasticut_laporan WHERE ISNULL(LTRIM(RTRIM(organisasi)),'') <> ''
                        UNION
                        SELECT LTRIM(RTRIM(perusahaan_nama)) AS val FROM dbo.tbl_t_plasticut_log_bok_pickup WHERE ISNULL(LTRIM(RTRIM(perusahaan_nama)),'') <> ''
                    ) t ORDER BY val;";
                await using (var cmd = new SqlCommand(sqlActiveComp, conn))
                await using (var r = await cmd.ExecuteReaderAsync())
                {
                    while (await r.ReadAsync()) activeCompanies.Add(r.GetString(0));
                }

                return Ok(new
                {
                    status = true,
                    companies,
                    activeCompanies,
                    departmentsByCompany = depts,
                    bokAreas = areas.Count > 0 ? areas.ToArray() : BokAreaOptions,
                    pickupLocations = pickupLocs.Count > 0 ? pickupLocs.ToArray() : DefaultPickupLocations,
                    jenisPlastik,
                    reportSigners = new
                    {
                        dibuatOleh = "Aminah Iriani",
                        dibuatJabatan = "SPV Environmental",
                        diperiksaOleh = "Albertus Arief Wibisono",
                        diperiksaJabatan = "SPT Environmental",
                        disetujuiOleh = "Aristya Ferdian",
                        disetujuiJabatan = "Manager Environmental"
                    }
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("upload-photo")]
        [Consumes("multipart/form-data")]
        public async Task<IActionResult> UploadPhoto([FromForm] IFormCollection form)
        {
            var file = form.Files["foto"] ?? form.Files["file"] ?? form.Files.FirstOrDefault();
            if (file == null || file.Length == 0)
                return BadRequest(new { status = false, message = "File foto wajib diunggah." });

            var folder = form["folder"].FirstOrDefault() ?? "general";
            var saved = await _imageUploadService.UploadAndCompressImageAsync(file, "plasticut", folder);
            return Ok(new { status = true, url = saved, path = saved });
        }

        // ====================================================================
        // 1. LAPORAN AKSI LINGKUNGAN (form.html)
        // ====================================================================
        [HttpGet("laporan")]
        public async Task<IActionResult> GetLaporan()
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var list = new List<object>();
                const string sql = @"
                    SELECT TOP 100 id, organisasi, ISNULL(departemen,''), ISNULL(lokasi,''), ISNULL(periode,''), ISNULL(target,''),
                           ISNULL(sumber_sampah,''), ISNULL(jenis_plastik,''), ISNULL(pengurangan_data_json,'[]'),
                           CAST(total_dikurangi_kg AS FLOAT), ISNULL(persentase_pengurangan,'0'),
                           ISNULL(alternatif_jenis,''), ISNULL(alternatif_jumlah_sebelum,''), ISNULL(alternatif_jumlah_sesudah,''),
                           CAST(kumpul_jumlah_kg AS FLOAT), ISNULL(kumpul_cara_pengolahan,''),
                           ISNULL(kesimpulan,''), ISNULL(rekomendasi,''),
                           ISNULL(dokumentasi_path,''), ISNULL(data_pendukung_path,''), ISNULL(tanda_tangan,''),
                           ISNULL(dibuat_oleh,''), ISNULL(dibuat_oleh_nik,''), ISNULL(email_pengirim,''),
                           ISNULL(status,'pending_hse_approval'), created_at
                    FROM dbo.tbl_t_plasticut_laporan
                    ORDER BY created_at DESC;";
                await using var cmd = new SqlCommand(sql, conn);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    list.Add(new
                    {
                        id = r.GetInt64(0),
                        organisasi = r.GetString(1),
                        departemen = r.GetString(2),
                        lokasi = r.GetString(3),
                        periode = r.GetString(4),
                        target = r.GetString(5),
                        sumberSampah = r.GetString(6),
                        jenisPlastik = r.GetString(7),
                        penguranganDataJson = r.GetString(8),
                        totalDikurangiKg = r.GetDouble(9),
                        persentasePengurangan = r.GetString(10),
                        alternatifJenis = r.GetString(11),
                        alternatifJumlahSebelum = r.GetString(12),
                        alternatifJumlahSesudah = r.GetString(13),
                        kumpulJumlahKg = r.GetDouble(14),
                        kumpulCaraPengolahan = r.GetString(15),
                        kesimpulan = r.GetString(16),
                        rekomendasi = r.GetString(17),
                        dokumentasiPath = r.GetString(18),
                        dataPendukungPath = r.GetString(19),
                        tandaTangan = r.GetString(20),
                        dibuatOleh = r.GetString(21),
                        dibuatOlehNik = r.GetString(22),
                        emailPengirim = r.GetString(23),
                        status = r.GetString(24),
                        createdAt = r.GetDateTime(25).ToString("dd MMM yyyy HH:mm")
                    });
                }
                return Ok(new { status = true, data = list });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("laporan")]
        public async Task<IActionResult> CreateLaporan([FromBody] PlasticutLaporanDto dto)
        {
            if (string.IsNullOrWhiteSpace(dto.Organisasi))
                return BadRequest(new { status = false, message = "Nama Organisasi/Instansi wajib diisi." });

            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var kegiatanList = dto.Kegiatan ?? new List<PlasticutKegiatanItemDto>();
                double totalAwal = kegiatanList.Sum(k => k.JumlahAwalKg);
                double totalDikurangi = kegiatanList.Sum(k => k.JumlahDikurangiKg);
                string persenStr = totalAwal > 0
                    ? $"{(totalDikurangi / totalAwal * 100.0):0.00} %"
                    : (string.IsNullOrWhiteSpace(dto.PersentasePengurangan) ? "0.00 %" : dto.PersentasePengurangan);

                var jsonKegiatan = JsonSerializer.Serialize(kegiatanList);

                const string sql = @"
                    INSERT INTO dbo.tbl_t_plasticut_laporan (
                        organisasi, departemen, lokasi, periode, target,
                        sumber_sampah, jenis_plastik, pengurangan_data_json, total_dikurangi_kg, persentase_pengurangan,
                        alternatif_jenis, alternatif_jumlah_sebelum, alternatif_jumlah_sesudah,
                        kumpul_jumlah_kg, kumpul_cara_pengolahan, kesimpulan, rekomendasi,
                        dokumentasi_path, data_pendukung_path, tanda_tangan,
                        dibuat_oleh, dibuat_oleh_nik, email_pengirim, status
                    )
                    OUTPUT INSERTED.id
                    VALUES (
                        @org, @dept, @loc, @per, @tgt,
                        @src, @jns, @json, @tot, @pct,
                        @altJ, @altSeb, @altSes,
                        @kmpKg, @kmpCara, @kes, @rek,
                        @dok, @pend, @ttd,
                        @dibuat, @nik, @email, 'pending_hse_approval'
                    );";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@org", dto.Organisasi.Trim());
                cmd.Parameters.AddWithValue("@dept", (object?)dto.Departemen?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@loc", (object?)dto.Lokasi?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@per", (object?)dto.Periode?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@tgt", (object?)dto.Target?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@src", (object?)dto.SumberSampah?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@jns", (object?)dto.JenisPlastik?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@json", jsonKegiatan);
                cmd.Parameters.AddWithValue("@tot", totalDikurangi);
                cmd.Parameters.AddWithValue("@pct", persenStr);
                cmd.Parameters.AddWithValue("@altJ", (object?)dto.AlternatifJenis?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@altSeb", (object?)dto.AlternatifJumlahSebelum?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@altSes", (object?)dto.AlternatifJumlahSesudah?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@kmpKg", dto.KumpulJumlahKg);
                cmd.Parameters.AddWithValue("@kmpCara", (object?)dto.KumpulCaraPengolahan?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@kes", (object?)dto.Kesimpulan?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@rek", (object?)dto.Rekomendasi?.Trim() ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@dok", (object?)dto.DokumentasiPath ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@pend", (object?)dto.DataPendukungPath ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@ttd", (object?)dto.TandaTangan ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@dibuat", string.IsNullOrWhiteSpace(dto.DibuatOleh) ? CurrentName : dto.DibuatOleh.Trim());
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                cmd.Parameters.AddWithValue("@email", (object?)dto.EmailPengirim?.Trim() ?? DBNull.Value);

                var newId = Convert.ToInt64(await cmd.ExecuteScalarAsync());
                return Ok(new { status = true, id = newId, message = "Laporan Aksi Lingkungan berhasil disimpan." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpDelete("laporan/{id:long}")]
        public async Task<IActionResult> DeleteLaporan(long id)
        {
            await using var conn = new SqlConnection(_sapConn);
            await conn.OpenAsync();
            await using var cmd = new SqlCommand("DELETE FROM dbo.tbl_t_plasticut_laporan WHERE id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            var n = await cmd.ExecuteNonQueryAsync();
            return Ok(new { status = n > 0, message = n > 0 ? "Laporan berhasil dihapus." : "Data tidak ditemukan." });
        }

        // ====================================================================
        // 2. LOGBOOK TIMBULAN & PENGANGKUTAN SAMPAH TERPILAH (log-bok.html + Excel)
        // ====================================================================
        [HttpGet("log-bok")]
        public async Task<IActionResult> GetLogBok([FromQuery] int? month = null, [FromQuery] int? year = null, [FromQuery] string? perusahaan = null)
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var list = new List<object>();
                const string sql = @"
                    SELECT TOP 200 id, tanggal, perusahaan_nama, area, area_lain,
                           CAST(sampah_organik_kg AS FLOAT), CAST(sampah_anorganik_kg AS FLOAT),
                           CAST(sampah_residu_kg AS FLOAT), CAST(total_sampah_kg AS FLOAT),
                           ISNULL(kendaraan_jenis,''), ISNULL(petugas_nama,''), ISNULL(tujuan_akhir,''),
                           ISNULL(created_by_nik,'')
                    FROM dbo.tbl_t_plasticut_log_bok
                    WHERE (@m IS NULL OR MONTH(tanggal) = @m)
                      AND (@y IS NULL OR YEAR(tanggal) = @y)
                      AND (@p IS NULL OR @p = '' OR perusahaan_nama = @p)
                    ORDER BY tanggal DESC, id DESC;";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@m", (object?)month ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@y", (object?)year ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@p", (object?)perusahaan?.Trim() ?? DBNull.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    list.Add(new
                    {
                        id = r.GetInt64(0),
                        tanggal = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                        tanggalDisplay = r.GetDateTime(1).ToString("dd MMM yyyy"),
                        perusahaanNama = r.GetString(2),
                        area = r.GetString(3),
                        areaLain = r.GetString(4),
                        sampahOrganikKg = r.GetDouble(5),
                        sampahAnorganikKg = r.GetDouble(6),
                        sampahResiduKg = r.GetDouble(7),
                        totalSampahKg = r.GetDouble(8),
                        kendaraanJenis = r.GetString(9),
                        petugasNama = r.GetString(10),
                        tujuanAkhir = r.GetString(11),
                        createdByNik = r.GetString(12)
                    });
                }
                return Ok(new { status = true, data = list });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("log-bok")]
        public async Task<IActionResult> SaveLogBok([FromBody] PlasticutLogBokDto dto)
        {
            if (string.IsNullOrWhiteSpace(dto.PerusahaanNama) || string.IsNullOrWhiteSpace(dto.Area))
                return BadRequest(new { status = false, message = "Perusahaan dan Area wajib dipilih." });

            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var dt = DateTime.TryParse(dto.Tanggal, out var parsed) ? parsed.Date : DateTime.Today;
                var org = Math.Max(0, dto.SampahOrganikKg);
                var anorg = Math.Max(0, dto.SampahAnorganikKg);
                var res = Math.Max(0, dto.SampahResiduKg);
                var tot = Math.Round(org + anorg + res, 2);

                const string sql = @"
                    INSERT INTO dbo.tbl_t_plasticut_log_bok (
                        tanggal, perusahaan_nama, area, area_lain,
                        sampah_organik_kg, sampah_anorganik_kg, sampah_residu_kg, total_sampah_kg,
                        kendaraan_jenis, petugas_nama, tujuan_akhir, created_by_nik
                    )
                    OUTPUT INSERTED.id
                    VALUES (
                        @tgl, @comp, @area, @areaLain,
                        @org, @anorg, @res, @tot,
                        @kend, @pet, @tuj, @nik
                    );";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@tgl", dt);
                cmd.Parameters.AddWithValue("@comp", dto.PerusahaanNama.Trim());
                cmd.Parameters.AddWithValue("@area", dto.Area.Trim());
                cmd.Parameters.AddWithValue("@areaLain", dto.AreaLain?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@org", org);
                cmd.Parameters.AddWithValue("@anorg", anorg);
                cmd.Parameters.AddWithValue("@res", res);
                cmd.Parameters.AddWithValue("@tot", tot);
                cmd.Parameters.AddWithValue("@kend", dto.KendaraanJenis?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@pet", dto.PetugasNama?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@tuj", dto.TujuanAkhir?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@nik", CurrentNik);

                var id = Convert.ToInt64(await cmd.ExecuteScalarAsync());
                return Ok(new { status = true, id, totalSampahKg = tot, message = "Logbook timbulan & pengangkutan sampah berhasil disimpan." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpDelete("log-bok/{id:long}")]
        public async Task<IActionResult> DeleteLogBok(long id)
        {
            await using var conn = new SqlConnection(_sapConn);
            await conn.OpenAsync();
            await using var cmd = new SqlCommand("DELETE FROM dbo.tbl_t_plasticut_log_bok WHERE id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            var n = await cmd.ExecuteNonQueryAsync();
            return Ok(new { status = n > 0, message = n > 0 ? "Data Logbook berhasil dihapus." : "Data tidak ditemukan." });
        }

        // ====================================================================
        // 3. MATRIX TITIK PENGAMBILAN SAMPAH (log-bok-pickup.html)
        // ====================================================================
        [HttpGet("pickup")]
        public async Task<IActionResult> GetPickup([FromQuery] int? month = null, [FromQuery] int? year = null)
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var list = new List<object>();
                const string sql = @"
                    SELECT TOP 200 id, tanggal, perusahaan_nama, lokasi_pengambilan, status_diambil, ISNULL(keterangan,'')
                    FROM dbo.tbl_t_plasticut_log_bok_pickup
                    WHERE (@m IS NULL OR MONTH(tanggal) = @m)
                      AND (@y IS NULL OR YEAR(tanggal) = @y)
                    ORDER BY tanggal DESC, id DESC;";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@m", (object?)month ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@y", (object?)year ?? DBNull.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    list.Add(new
                    {
                        id = r.GetInt64(0),
                        tanggal = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                        tanggalDisplay = r.GetDateTime(1).ToString("dd MMM yyyy"),
                        perusahaanNama = r.GetString(2),
                        lokasiPengambilan = r.GetString(3),
                        statusDiambil = r.GetBoolean(4),
                        keterangan = r.GetString(5)
                    });
                }
                return Ok(new { status = true, data = list });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("pickup")]
        public async Task<IActionResult> SavePickup([FromBody] PlasticutPickupDto dto)
        {
            if (string.IsNullOrWhiteSpace(dto.PerusahaanNama) || string.IsNullOrWhiteSpace(dto.LokasiPengambilan))
                return BadRequest(new { status = false, message = "Perusahaan dan Lokasi Pengambilan wajib diisi." });

            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var dt = DateTime.TryParse(dto.Tanggal, out var parsed) ? parsed.Date : DateTime.Today;
                const string sql = @"
                    INSERT INTO dbo.tbl_t_plasticut_log_bok_pickup (tanggal, perusahaan_nama, lokasi_pengambilan, status_diambil, keterangan, created_by_nik)
                    OUTPUT INSERTED.id
                    VALUES (@tgl, @comp, @loc, @st, @ket, @nik);";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@tgl", dt);
                cmd.Parameters.AddWithValue("@comp", dto.PerusahaanNama.Trim());
                cmd.Parameters.AddWithValue("@loc", dto.LokasiPengambilan.Trim());
                cmd.Parameters.AddWithValue("@st", dto.StatusDiambil);
                cmd.Parameters.AddWithValue("@ket", dto.Keterangan?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                var id = Convert.ToInt64(await cmd.ExecuteScalarAsync());
                return Ok(new { status = true, id, message = "Data pengambilan sampah berhasil disimpan." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpDelete("pickup/{id:long}")]
        public async Task<IActionResult> DeletePickup(long id)
        {
            await using var conn = new SqlConnection(_sapConn);
            await conn.OpenAsync();
            await using var cmd = new SqlCommand("DELETE FROM dbo.tbl_t_plasticut_log_bok_pickup WHERE id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            var n = await cmd.ExecuteNonQueryAsync();
            return Ok(new { status = n > 0, message = n > 0 ? "Data berhasil dihapus." : "Data tidak ditemukan." });
        }

        // ====================================================================
        // 4. LAPORAN KEGIATAN MESIN PIROLISIS (Excel Pirolisis)
        // ====================================================================
        [HttpGet("pirolisis")]
        public async Task<IActionResult> GetPirolisis([FromQuery] int? month = null, [FromQuery] int? year = null)
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var list = new List<object>();
                const string sql = @"
                    SELECT TOP 200 id, tanggal, feed_plastik, jenis_plastik,
                           CAST(hasil_solar_liter AS FLOAT), CAST(hasil_minyak_liter AS FLOAT),
                           CAST(hasil_bensin_liter AS FLOAT), CAST(hasil_total_liter AS FLOAT),
                           CAST(stock_awal_liter AS FLOAT), CAST(digunakan_liter AS FLOAT),
                           CAST(stock_akhir_liter AS FLOAT), ISNULL(keterangan_penggunaan,''),
                           ISNULL(created_by_nama,'')
                    FROM dbo.tbl_t_plasticut_pirolisis
                    WHERE (@m IS NULL OR MONTH(tanggal) = @m)
                      AND (@y IS NULL OR YEAR(tanggal) = @y)
                    ORDER BY tanggal DESC, id DESC;";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@m", (object?)month ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@y", (object?)year ?? DBNull.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    list.Add(new
                    {
                        id = r.GetInt64(0),
                        tanggal = r.GetDateTime(1).ToString("yyyy-MM-dd"),
                        tanggalDisplay = r.GetDateTime(1).ToString("dd MMM yyyy"),
                        feedPlastik = r.GetString(2),
                        jenisPlastik = r.GetString(3),
                        hasilSolarLiter = r.GetDouble(4),
                        hasilMinyakLiter = r.GetDouble(5),
                        hasilBensinLiter = r.GetDouble(6),
                        hasilTotalLiter = r.GetDouble(7),
                        stockAwalLiter = r.GetDouble(8),
                        digunakanLiter = r.GetDouble(9),
                        stockAkhirLiter = r.GetDouble(10),
                        keteranganPenggunaan = r.GetString(11),
                        createdByNama = r.GetString(12)
                    });
                }
                return Ok(new { status = true, data = list });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpPost("pirolisis")]
        public async Task<IActionResult> SavePirolisis([FromBody] PlasticutPirolisisDto dto)
        {
            try
            {
                await using var conn = new SqlConnection(_sapConn);
                await conn.OpenAsync();
                await EnsurePlasticutTablesAsync(conn);

                var dt = DateTime.TryParse(dto.Tanggal, out var parsed) ? parsed.Date : DateTime.Today;
                var solar = Math.Max(0, dto.HasilSolarLiter);
                var minyak = Math.Max(0, dto.HasilMinyakLiter);
                var bensin = Math.Max(0, dto.HasilBensinLiter);
                var totalHasil = Math.Round(solar + minyak + bensin, 2);
                var stockAwal = Math.Max(0, dto.StockAwalLiter);
                var digunakan = Math.Max(0, dto.DigunakanLiter);
                var stockAkhir = Math.Max(0, Math.Round(stockAwal + totalHasil - digunakan, 2));

                const string sql = @"
                    INSERT INTO dbo.tbl_t_plasticut_pirolisis (
                        tanggal, feed_plastik, jenis_plastik,
                        hasil_solar_liter, hasil_minyak_liter, hasil_bensin_liter, hasil_total_liter,
                        stock_awal_liter, digunakan_liter, stock_akhir_liter, keterangan_penggunaan,
                        created_by_nik, created_by_nama
                    )
                    OUTPUT INSERTED.id
                    VALUES (
                        @tgl, @feed, @jns,
                        @sol, @min, @ben, @tot,
                        @awal, @dig, @akhir, @ket,
                        @nik, @nama
                    );";
                await using var cmd = new SqlCommand(sql, conn);
                cmd.Parameters.AddWithValue("@tgl", dt);
                cmd.Parameters.AddWithValue("@feed", dto.FeedPlastik?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@jns", dto.JenisPlastik?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@sol", solar);
                cmd.Parameters.AddWithValue("@min", minyak);
                cmd.Parameters.AddWithValue("@ben", bensin);
                cmd.Parameters.AddWithValue("@tot", totalHasil);
                cmd.Parameters.AddWithValue("@awal", stockAwal);
                cmd.Parameters.AddWithValue("@dig", digunakan);
                cmd.Parameters.AddWithValue("@akhir", stockAkhir);
                cmd.Parameters.AddWithValue("@ket", dto.KeteranganPenggunaan?.Trim() ?? "");
                cmd.Parameters.AddWithValue("@nik", CurrentNik);
                cmd.Parameters.AddWithValue("@nama", CurrentName);

                var id = Convert.ToInt64(await cmd.ExecuteScalarAsync());
                return Ok(new
                {
                    status = true,
                    id,
                    hasilTotalLiter = totalHasil,
                    stockAkhirLiter = stockAkhir,
                    message = "Data kegiatan mesin pirolisis berhasil disimpan."
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { status = false, message = ex.Message });
            }
        }

        [HttpDelete("pirolisis/{id:long}")]
        public async Task<IActionResult> DeletePirolisis(long id)
        {
            await using var conn = new SqlConnection(_sapConn);
            await conn.OpenAsync();
            await using var cmd = new SqlCommand("DELETE FROM dbo.tbl_t_plasticut_pirolisis WHERE id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            var n = await cmd.ExecuteNonQueryAsync();
            return Ok(new { status = n > 0, message = n > 0 ? "Data Pirolisis berhasil dihapus." : "Data tidak ditemukan." });
        }
    }

    public class PlasticutKegiatanItemDto
    {
        public string KegiatanUmum { get; set; } = "";
        public double JumlahAwalKg { get; set; }
        public double JumlahDikurangiKg { get; set; }
        public string? CaraPengurangan { get; set; }
    }

    public class PlasticutLaporanDto
    {
        public string Organisasi { get; set; } = "";
        public string? Departemen { get; set; }
        public string? Lokasi { get; set; }
        public string? Periode { get; set; }
        public string? Target { get; set; }
        public string? SumberSampah { get; set; }
        public string? JenisPlastik { get; set; }
        public List<PlasticutKegiatanItemDto>? Kegiatan { get; set; }
        public string? PersentasePengurangan { get; set; }
        public string? AlternatifJenis { get; set; }
        public string? AlternatifJumlahSebelum { get; set; }
        public string? AlternatifJumlahSesudah { get; set; }
        public double KumpulJumlahKg { get; set; }
        public string? KumpulCaraPengolahan { get; set; }
        public string? Kesimpulan { get; set; }
        public string? Rekomendasi { get; set; }
        public string? DokumentasiPath { get; set; }
        public string? DataPendukungPath { get; set; }
        public string? TandaTangan { get; set; }
        public string? DibuatOleh { get; set; }
        public string? EmailPengirim { get; set; }
    }

    public class PlasticutLogBokDto
    {
        public string Tanggal { get; set; } = "";
        public string PerusahaanNama { get; set; } = "";
        public string Area { get; set; } = "";
        public string? AreaLain { get; set; }
        public double SampahOrganikKg { get; set; }
        public double SampahAnorganikKg { get; set; }
        public double SampahResiduKg { get; set; }
        public string? KendaraanJenis { get; set; }
        public string? PetugasNama { get; set; }
        public string? TujuanAkhir { get; set; }
    }

    public class PlasticutPickupDto
    {
        public string Tanggal { get; set; } = "";
        public string PerusahaanNama { get; set; } = "";
        public string LokasiPengambilan { get; set; } = "";
        public bool StatusDiambil { get; set; } = true;
        public string? Keterangan { get; set; }
    }

    public class PlasticutPirolisisDto
    {
        public string Tanggal { get; set; } = "";
        public string? FeedPlastik { get; set; }
        public string? JenisPlastik { get; set; }
        public double HasilSolarLiter { get; set; }
        public double HasilMinyakLiter { get; set; }
        public double HasilBensinLiter { get; set; }
        public double StockAwalLiter { get; set; }
        public double DigunakanLiter { get; set; }
        public string? KeteranganPenggunaan { get; set; }
    }
}
