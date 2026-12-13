-- ============================================================================
-- Plasticut & Pengelolaan Sampah Terpilah Schema (SQL Server - DB_SAP)
-- Adapted from D:\4. PROJECT\2. Web\Plasticut\schema.sql + Excel Reports
-- ============================================================================

IF OBJECT_ID('dbo.tbl_m_plasticut_perusahaan', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.tbl_m_plasticut_perusahaan (
        id INT IDENTITY(1,1) PRIMARY KEY,
        nama_perusahaan NVARCHAR(255) NOT NULL UNIQUE,
        email_hse NVARCHAR(255) NULL,
        email_pjo NVARCHAR(255) NULL,
        created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
        updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME()
    );
END;

IF OBJECT_ID('dbo.tbl_m_plasticut_departemen', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.tbl_m_plasticut_departemen (
        id INT IDENTITY(1,1) PRIMARY KEY,
        nama_perusahaan NVARCHAR(255) NOT NULL,
        departemen NVARCHAR(255) NOT NULL,
        created_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
        updated_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
        CONSTRAINT uq_tbl_m_plasticut_departemen UNIQUE (nama_perusahaan, departemen)
    );
END;

IF OBJECT_ID('dbo.tbl_t_plasticut_laporan', 'U') IS NULL
BEGIN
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
END;

IF OBJECT_ID('dbo.tbl_t_plasticut_log_bok', 'U') IS NULL
BEGIN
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
END;

IF OBJECT_ID('dbo.tbl_t_plasticut_log_bok_pickup', 'U') IS NULL
BEGIN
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
END;

IF OBJECT_ID('dbo.tbl_t_plasticut_pirolisis', 'U') IS NULL
BEGIN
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
    );
END;

-- Seed Companies
MERGE dbo.tbl_m_plasticut_perusahaan AS target
USING (VALUES
    ('PT INDEXIM COALINDO', 'enviro.site@indexim.co.id', 'ktt@indexim.co.id'),
    ('PT UNGGUL DINAMIKA UTAMA', 'hse.udu@indexim.co.id', 'pjo.udu@indexim.co.id'),
    ('PT MEGA GLOBAL ENERGI', 'hse.mge@indexim.co.id', 'pjo.mge@indexim.co.id'),
    ('PT KALIMANTAN PRIMA PERSADA', 'hse.kpp@indexim.co.id', 'pjo.kpp@indexim.co.id'),
    ('PT KALIMANTAN CITRA BARA', 'hse.kcb@indexim.co.id', 'pjo.kcb@indexim.co.id'),
    ('PT MULTI HARAPAN UTAMA', 'hse.mhu@indexim.co.id', 'pjo.mhu@indexim.co.id')
) AS src(nama_perusahaan, email_hse, email_pjo)
ON target.nama_perusahaan = src.nama_perusahaan
WHEN NOT MATCHED THEN
    INSERT (nama_perusahaan, email_hse, email_pjo) VALUES (src.nama_perusahaan, src.email_hse, src.email_pjo);

-- Seed Departments
MERGE dbo.tbl_m_plasticut_departemen AS target
USING (VALUES
    ('PT INDEXIM COALINDO', 'ADMINISTRATION & COMMERCIAL'),
    ('PT INDEXIM COALINDO', 'CCM & HAULING'),
    ('PT INDEXIM COALINDO', 'COAL CHAIN MANAGEMENT'),
    ('PT INDEXIM COALINDO', 'COAL LABORATORY'),
    ('PT INDEXIM COALINDO', 'COMPLIANCE AND CONTROL'),
    ('PT INDEXIM COALINDO', 'CORPORATE SOCIAL RESPONSIBILITY'),
    ('PT INDEXIM COALINDO', 'ENGINEERING & PLANNING'),
    ('PT INDEXIM COALINDO', 'ENVIRONMENTAL'),
    ('PT INDEXIM COALINDO', 'EXPLORATION'),
    ('PT INDEXIM COALINDO', 'FACILITIES MANAGEMENT & SCM'),
    ('PT INDEXIM COALINDO', 'FINANCE & IT'),
    ('PT INDEXIM COALINDO', 'FIXED PLANT'),
    ('PT INDEXIM COALINDO', 'GEOTECHNICAL & INFRASTRUCTURE'),
    ('PT INDEXIM COALINDO', 'HUMAN CAPITAL & GENERAL SERVICES'),
    ('PT INDEXIM COALINDO', 'JO NORTH'),
    ('PT INDEXIM COALINDO', 'LAND ACQUISITION, LEGAL & LICENSING'),
    ('PT INDEXIM COALINDO', 'MAINTENANCE & ELECTRICAL'),
    ('PT INDEXIM COALINDO', 'MINING & JO SOUTH'),
    ('PT INDEXIM COALINDO', 'NON - DEPARTEMEN'),
    ('PT INDEXIM COALINDO', 'OCCUPATIONAL, HEALTH & SAFETY'),
    ('PT INDEXIM COALINDO', 'OPERATION'),
    ('PT INDEXIM COALINDO', 'OPERATION & CONTROL'),
    ('PT INDEXIM COALINDO', 'OPERATION - MANAGEMENT'),
    ('PT INDEXIM COALINDO', 'OPERATION - SITE'),
    ('PT INDEXIM COALINDO', 'PLANNING & COMMISSIONING'),
    ('PT INDEXIM COALINDO', 'QHSE'),
    ('PT INDEXIM COALINDO', 'SECURITY'),
    ('PT INDEXIM COALINDO', 'SHIPLOADER'),
    ('PT INDEXIM COALINDO', 'SHIPPING & PORT'),
    ('PT INDEXIM COALINDO', 'STRATEGIC BUSINESS IMPROVEMENT'),
    ('PT INDEXIM COALINDO', 'SURVEY'),
    ('PT INDEXIM COALINDO', 'SYSTEM INTEGRATION'),
    ('PT INDEXIM COALINDO', 'TECHNICAL - PLANNING'),
    ('PT KALIMANTAN CITRA BARA', 'Operasional'),
    ('PT KALIMANTAN CITRA BARA', 'HSE'),
    ('PT MULTI HARAPAN UTAMA', 'Operasional'),
    ('PT MULTI HARAPAN UTAMA', 'HSE')
) AS src(nama_perusahaan, departemen)
ON target.nama_perusahaan = src.nama_perusahaan AND target.departemen = src.departemen
WHEN NOT MATCHED THEN
    INSERT (nama_perusahaan, departemen) VALUES (src.nama_perusahaan, src.departemen);
