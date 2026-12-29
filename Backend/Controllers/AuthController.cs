using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Claims;
using System.Threading.Tasks;
using Indexsafe.Api.Data;
using Indexsafe.Api.DTOs;
using Indexsafe.Api.Models;
using Indexsafe.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;

namespace Indexsafe.Api.Controllers
{
    [ApiController]
    [Route("api")]
    public class AuthController : ControllerBase
    {
        private readonly AppDbContext _context;
        private readonly JwtService _jwtService;
        private readonly ImageUploadService _imageUploadService;
        private readonly CompanyHierarchyService _companyHierarchyService;
        private readonly PermitService _permitService;
        private readonly IMemoryCache _cache;

        public AuthController(
            AppDbContext context,
            JwtService jwtService,
            ImageUploadService imageUploadService,
            CompanyHierarchyService companyHierarchyService,
            PermitService permitService,
            IMemoryCache cache)
        {
            _context = context;
            _jwtService = jwtService;
            _imageUploadService = imageUploadService;
            _companyHierarchyService = companyHierarchyService;
            _permitService = permitService;
            _cache = cache;
        }

        [HttpPost("login")]
        [HttpPost("auth/login")]
        [AllowAnonymous]
        [EnableRateLimiting("LoginRateLimit")]
        public async Task<IActionResult> Login([FromBody] LoginRequest req)
        {
            // Support both email format ('IC' + NIK) and raw NIK
            var inputUser = (req.Nik ?? req.Email ?? string.Empty).Trim();
            if (inputUser.StartsWith("IC", StringComparison.OrdinalIgnoreCase))
            {
                inputUser = inputUser.Substring(2).Trim();
            }

            if (string.IsNullOrEmpty(inputUser))
            {
                return BadRequest(new { message = "NIK / Username wajib diisi!" });
            }
            if (string.IsNullOrEmpty(req.Password))
            {
                return BadRequest(new { message = "Password wajib diisi!" });
            }

            var nrp = inputUser;
            var clientIp = HttpContext.Request.Headers["X-Forwarded-For"].FirstOrDefault()?.Split(',')[0].Trim()
                           ?? HttpContext.Connection.RemoteIpAddress?.ToString()
                           ?? "unknown";
            var lockKey = $"login_lock_{clientIp}_{nrp.ToUpperInvariant()}";
            var failCount = _cache.Get<int>(lockKey);
            if (failCount >= 5)
            {
                return StatusCode(StatusCodes.Status429TooManyRequests, new
                {
                    status = false,
                    message = "Terlalu banyak percobaan login gagal. Akun dikunci sementara selama 5 menit."
                });
            }

            // 1. Check override in tbl_m_pengguna_sandi
            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == nrp);
            bool isValid = false;
            string fullName = "";
            int? idPerusahaan = null;
            int? idDepartemen = null;
            int? idJabatan = null;

            // Prioritize active employee record
            var karyawanMaster = await _context.Karyawans
                .Where(k => k.NoNik == nrp)
                .OrderByDescending(k => k.StatusAktif)
                .FirstOrDefaultAsync();

            if (overridePwd != null)
            {
                if (overridePwd.KataSandi == req.Password)
                {
                    isValid = true;
                }
            }
            else
            {
                // 2. Check vw_pengguna
                var pengguna = await _context.Penggunas.FirstOrDefaultAsync(p => p.Username == nrp && p.IsAktif);
                if (pengguna != null)
                {
                    if (pengguna.KataSandi == req.Password)
                    {
                        isValid = true;
                        fullName = pengguna.NamaLengkap;
                        idPerusahaan = pengguna.PerusahaanId;
                        idDepartemen = pengguna.DepartemenId;
                        idJabatan = pengguna.JabatanId;
                    }
                }
                else if (karyawanMaster != null && karyawanMaster.StatusAktif && req.Password == "123456")
                {
                    // 3. Karyawan aktif di vw_karyawan yang belum pernah login (belum ada di tbl_m_pengguna_sandi & vw_pengguna)
                    isValid = true;
                }
            }

            // User must be registered in ONE DB MITRA
            if (karyawanMaster == null)
            {
                _cache.Set(lockKey, failCount + 1, TimeSpan.FromMinutes(5));
                return Unauthorized(new { message = "NIK / Pengguna tidak terdaftar dalam sistem. Pastikan NIK yang Anda masukkan sudah benar dan terdaftar di aplikasi OneEV." });
            }

            // User must be active & permit must be active
            if (!karyawanMaster.StatusAktif)
            {
                _cache.Set(lockKey, failCount + 1, TimeSpan.FromMinutes(5));
                return Unauthorized(new { message = "Akun Anda saat ini tidak dapat digunakan karena status tidak aktif. Pastikan permit Anda masih aktif dengan memeriksanya di aplikasi OneEV, atau silakan hubungi HR / HSE perusahaan Anda." });
            }

            if (!isValid)
            {
                _cache.Set(lockKey, failCount + 1, TimeSpan.FromMinutes(5));
                return Unauthorized(new { message = "Kata sandi yang Anda masukkan salah. Silakan periksa kembali atau gunakan fitur 'Lupa Password' jika ingin me-reset kata sandi." });
            }

            _cache.Remove(lockKey);

            // Check excluded company
            if (ExcludedCompanies.IsExcluded(karyawanMaster.IdPerusahaan))
            {
                return Unauthorized(new { message = "Perusahaan Anda belum memiliki izin akses ke sistem Indexsafe Evolution. Silakan hubungi administrator HSE." });
            }

            idPerusahaan = karyawanMaster.IdPerusahaan;
            idDepartemen = karyawanMaster.IdDepartemen ?? idDepartemen;
            idJabatan = karyawanMaster.IdJabatan ?? idJabatan;

            // Ambil data posisi dan jabatan dari [ONE_DB_MITRA].[dbo].[vw_m_karyawan_aktif]
            var karyawanAktif = await _context.MitraKaryawanAktifs
                .FirstOrDefaultAsync(k => k.NoNik == nrp && k.StatusAktifEfektif);

            // Wajib terdaftar sebagai karyawan aktif di [ONE_DB_MITRA].[dbo].[vw_m_karyawan_aktif]
            if (karyawanAktif == null && !string.Equals(nrp, "admin.owner", StringComparison.OrdinalIgnoreCase))
            {
                _cache.Set(lockKey, failCount + 1, TimeSpan.FromMinutes(5));
                return Unauthorized(new
                {
                    message = "Akun Anda tidak terdaftar sebagai karyawan aktif. Pastikan status karyawan dan Mine Permit Anda masih aktif di aplikasi OneEV, atau hubungi HR / HSE perusahaan Anda."
                });
            }

            int currentKaryawanId = karyawanAktif?.IdKaryawan ?? (karyawanMaster?.IdKaryawan ?? 0);

            // GATING AKSES SAP: Karyawan wajib terdaftar di [DB_SAP].[dbo].[vw_r_karyawan_jabatan_mapping_preview]
            var sapMapping = await _context.KaryawanJabatanMappings
                .FirstOrDefaultAsync(m => m.KaryawanId == currentKaryawanId);

            if (sapMapping == null && !string.Equals(nrp, "admin.owner", StringComparison.OrdinalIgnoreCase))
            {
                return StatusCode(StatusCodes.Status403Forbidden, new
                {
                    message = $"Akun Anda ({nrp}) tidak memiliki akses ke Indexsafe Evolution karena belum terdaftar pada pemetaan jabatan SAP (vw_r_karyawan_jabatan_mapping_preview). Silakan hubungi admin SAP atau HSE."
                });
            }

            var targetIdPersonal = karyawanAktif?.IdPersonal ?? karyawanMaster?.IdPersonal ?? 0;
            var personalMaster = targetIdPersonal > 0
                ? await _context.Personals.FirstOrDefaultAsync(p => p.IdPersonal == targetIdPersonal)
                : null;
            if (!string.IsNullOrWhiteSpace(karyawanAktif?.NamaLengkap))
            {
                fullName = karyawanAktif.NamaLengkap;
            }
            else if (personalMaster != null && !string.IsNullOrWhiteSpace(personalMaster.NamaLengkap))
            {
                fullName = personalMaster.NamaLengkap;
            }

            if (string.IsNullOrEmpty(fullName))
            {
                fullName = nrp;
            }

            // Resolve company name, department name, role
            string companyName = karyawanAktif?.NamaPerusahaan ?? "PT INDEXIM COALINDO";
            string deptName = karyawanAktif?.NamaDepartemen ?? "General";
            string mappedRole = "Operator";

            if (idPerusahaan.HasValue && string.IsNullOrEmpty(karyawanAktif?.NamaPerusahaan))
            {
                var p = await _context.Perusahaans.FirstOrDefaultAsync(x => x.PerusahaanId == idPerusahaan.Value);
                if (p != null)
                {
                    companyName = p.NamaPerusahaan ?? companyName;
                    mappedRole = p.TipePerusahaanId switch
                    {
                        1 => "Owner",
                        2 => "Maincon",
                        3 => "Subcon",
                        4 => "Vendor",
                        _ => "Operator"
                    };
                }
            }

            if (idDepartemen.HasValue && string.IsNullOrEmpty(karyawanAktif?.NamaDepartemen))
            {
                var d = await _context.Departemens.FirstOrDefaultAsync(x => x.DepartemenId == idDepartemen.Value);
                if (d != null) deptName = d.NamaDepartemen ?? deptName;
            }

            string jobTitle = "Staff/Operator";
            if (idJabatan.HasValue)
            {
                var jab = await _context.Jabatans.FirstOrDefaultAsync(x => x.JabatanId == idJabatan.Value);
                if (!string.IsNullOrWhiteSpace(jab?.NamaJabatan))
                {
                    jobTitle = jab.NamaJabatan;
                }
            }

            // Posisi dan Jabatan dari [ONE_DB_MITRA].[dbo].[vw_m_karyawan_aktif]
            string finalPosisi = !string.IsNullOrWhiteSpace(karyawanAktif?.NamaPosisi)
                ? karyawanAktif.NamaPosisi
                : jobTitle;

            string finalJabatan = !string.IsNullOrWhiteSpace(karyawanAktif?.NamaJabatan)
                ? karyawanAktif.NamaJabatan
                : (sapMapping?.NamaJabatanStandar ?? sapMapping?.NamaJabatanExisting ?? finalPosisi);

            // Check role override from AppUser
            string role;
            var existingAppUser = await _context.AppUsers.FindAsync(nrp);
            if (existingAppUser != null && !string.IsNullOrEmpty(existingAppUser.Role))
            {
                role = existingAppUser.Role;
            }
            else if (string.Equals(nrp, "admin.owner", StringComparison.OrdinalIgnoreCase))
            {
                role = "Admin";
            }
            else
            {
                role = mappedRole;
            }

            // Update or Insert AppUser (Login history)
            if (existingAppUser == null)
            {
                existingAppUser = new AppUser
                {
                    Nik = nrp,
                    Nama = fullName,
                    Departemen = deptName,
                    Perusahaan = companyName,
                    IdPerusahaan = idPerusahaan,
                    Role = role,
                    KaryawanId = currentKaryawanId,
                    LastLogin = DateTime.Now,
                    AppVersion = req.AppVersion
                };
                _context.AppUsers.Add(existingAppUser);
            }
            else
            {
                existingAppUser.Nama = fullName;
                existingAppUser.Departemen = deptName;
                existingAppUser.Perusahaan = companyName;
                existingAppUser.IdPerusahaan = idPerusahaan;
                existingAppUser.KaryawanId = currentKaryawanId;
                if (string.IsNullOrEmpty(existingAppUser.Role))
                {
                    existingAppUser.Role = role;
                }
                existingAppUser.LastLogin = DateTime.Now;
                if (!string.IsNullOrWhiteSpace(req.AppVersion))
                {
                    existingAppUser.AppVersion = req.AppVersion;
                }
            }
            await _context.SaveChangesAsync();

            // Update tbl_m_pengguna_sandi: fcm_token, terakhir_login, & app_version
            try
            {
                if (overridePwd != null)
                {
                    overridePwd.TerakhirLogin = DateTime.Now;
                    if (!string.IsNullOrWhiteSpace(req.FcmToken))
                    {
                        overridePwd.FcmToken = req.FcmToken;
                    }
                    if (!string.IsNullOrWhiteSpace(req.AppVersion))
                    {
                        overridePwd.AppVersion = req.AppVersion;
                    }
                }
                else
                {
                    overridePwd = new PasswordOverride
                    {
                        Nrp = nrp,
                        KataSandi = req.Password,
                        DiubahPada = DateTime.Now,
                        TerakhirLogin = DateTime.Now,
                        FcmToken = req.FcmToken,
                        AppVersion = req.AppVersion
                    };
                    _context.PasswordOverrides.Add(overridePwd);
                }
                await _context.SaveChangesAsync();
            }
            catch
            {
                // Abaikan jika terjadi kendala transient agar flow login utama tetap sukses
            }

            // Auto-provision hak akses scan: Pengguna pertama kali login otomatis mendapatkan izin scan acara (CanScanAcara = true)
            // Terintegrasi langsung dengan Web Admin http://localhost:5111/UserScan/Index
            try
            {
                var isNawakara = !string.IsNullOrWhiteSpace(companyName) &&
                                 companyName.Contains("NAWAKARA", StringComparison.OrdinalIgnoreCase);

                var scanPerm = await _context.UserScanPermissions.FirstOrDefaultAsync(p => p.Nik == nrp);
                if (scanPerm == null)
                {
                    scanPerm = new UserScanPermission
                    {
                        Nik = nrp,
                        Nama = fullName,
                        Departemen = deptName,
                        Perusahaan = companyName,
                        CanScanAcara = true, // Default: Pengguna baru otomatis mendapatkan izin scan acara
                        CanScanMinePermit = isNawakara,
                        CanScanPermitPelanggaran = false,
                        CanScanPermitKeluarMasuk = isNawakara,
                        CanScanSimper = isNawakara,
                        CanScanCommissioning = false,
                        CanScanSpecialPermit = false,
                        CanScanOther = false,
                        UpdatedAt = DateTime.Now,
                        UpdatedBy = isNawakara ? "System (Auto Provision Nawakara)" : "System (Auto First Login)"
                    };
                    _context.UserScanPermissions.Add(scanPerm);
                    await _context.SaveChangesAsync();
                }
                else if (string.IsNullOrEmpty(scanPerm.Nama) || string.IsNullOrEmpty(scanPerm.Departemen) || string.IsNullOrEmpty(scanPerm.Perusahaan))
                {
                    scanPerm.Nama = fullName;
                    scanPerm.Departemen = deptName;
                    scanPerm.Perusahaan = companyName;
                    scanPerm.UpdatedAt = DateTime.Now;
                    _context.UserScanPermissions.Update(scanPerm);
                    await _context.SaveChangesAsync();
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[AuthController] Auto-provision UserScanPermission error: {ex.Message}");
            }

            // Generate JWT Token
            var token = _jwtService.GenerateToken(
                nik: nrp,
                fullName: fullName,
                role: role,
                companyId: idPerusahaan ?? 1,
                companyName: companyName,
                department: deptName,
                jobTitle: finalPosisi,
                employeeId: currentKaryawanId);

            var response = new AuthResponse
            {
                Token = token,
                User = new UserDto
                {
                    Id = currentKaryawanId,
                    Name = fullName,
                    Email = "IC" + nrp,
                    Role = role,
                    Company = companyName,
                    CompanyId = idPerusahaan ?? 1,
                    Department = deptName,
                    JobTitle = finalPosisi,
                    Posisi = finalPosisi,
                    Jabatan = finalJabatan,
                    CreatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")
                },
                Profile = new UserProfileDto
                {
                    Id = currentKaryawanId,
                    NoNik = nrp,
                    NamaLengkap = fullName,
                    NamaAlias = fullName.Split(' ').FirstOrDefault() ?? fullName,
                    Company = companyName,
                    CompanyId = idPerusahaan ?? 1,
                    UserId = currentKaryawanId,
                    Depart = deptName,
                    Section = deptName,
                    Posisi = finalPosisi,
                    Jabatan = finalJabatan,
                    Foto = overridePwd?.ProfilePicture ?? karyawanAktif?.PathFoto,
                    Role = role,
                    QrCode = await GetEmployeeQrCodeAsync(nrp),
                    TglLahir = personalMaster?.TanggalLahir?.ToString("yyyy-MM-dd")
                }
            };

            return Ok(response);
        }

        [HttpPost("register")]
        [AllowAnonymous]
        public IActionResult Register([FromBody] RegisterRequest req)
        {
            // Registration on enterprise mining SAP is administered via HR / OneDB
            return BadRequest(new { message = "Pendaftaran akun baru dilakukan melalui HRD atau admin perusahaan masing-masing." });
        }

        [HttpPost("logout")]
        [Authorize]
        public async Task<IActionResult> Logout()
        {
            var nrp = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (!string.IsNullOrWhiteSpace(nrp))
            {
                try
                {
                    var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == nrp);
                    if (overridePwd != null && !string.IsNullOrEmpty(overridePwd.FcmToken))
                    {
                        overridePwd.FcmToken = null;
                        await _context.SaveChangesAsync();
                    }
                }
                catch { }
            }
            return Ok(new { message = "Successfully logged out" });
        }

        [HttpGet("profile")]
        [AllowAnonymous]
        public async Task<IActionResult> GetProfile()
        {
            var userNik = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (string.IsNullOrEmpty(userNik) || userNik == "0000")
            {
                userNik = Request.Headers["X-User-Nik"].FirstOrDefault();
            }
            if (string.IsNullOrEmpty(userNik) || userNik == "0000")
            {
                userNik = Request.Query["nik"].FirstOrDefault();
            }
            if (string.IsNullOrEmpty(userNik) || userNik == "0000")
            {
                userNik = "24051940986";
            }

            var appUser = await _context.AppUsers.FindAsync(userNik);
            var karyawan = await _context.Karyawans.FirstOrDefaultAsync(k => k.NoNik == userNik && k.StatusAktif);
            var karyawanAktif = await _context.MitraKaryawanAktifs.FirstOrDefaultAsync(k => k.NoNik == userNik && k.StatusAktifEfektif);
            var personal = (karyawan != null || karyawanAktif != null)
                ? await _context.Personals.FirstOrDefaultAsync(p => p.IdPersonal == (karyawanAktif != null ? karyawanAktif.IdPersonal : karyawan!.IdPersonal))
                : null;
            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == userNik);

            int activeKaryawanId = karyawanAktif?.IdKaryawan ?? (karyawan?.IdKaryawan ?? 0);

            // GATING AKSES SAP: Karyawan wajib terdaftar di [DB_SAP].[dbo].[vw_r_karyawan_jabatan_mapping_preview]
            var targetMapping = activeKaryawanId > 0
                ? await _context.KaryawanJabatanMappings.FirstOrDefaultAsync(m => m.KaryawanId == activeKaryawanId)
                : null;

            if (targetMapping == null && !string.Equals(userNik, "admin.owner", StringComparison.OrdinalIgnoreCase))
            {
                return StatusCode(StatusCodes.Status403Forbidden, new
                {
                    message = $"Akun Anda ({userNik}) tidak dapat mengakses aplikasi karena belum terdaftar pada pemetaan jabatan SAP (vw_r_karyawan_jabatan_mapping_preview). Silakan hubungi admin SAP atau HSE."
                });
            }

            int targetHazardReport = targetMapping?.TargetHazardReport ?? 1;
            int targetInspeksi = targetMapping?.TargetInspeksi ?? 1;
            int targetSafetyTalk = targetMapping?.TargetSafetyTalk ?? 1;
            int targetObservasi = targetMapping?.TargetObservasi ?? 0;
            int targetCoaching = targetMapping?.TargetCoaching ?? 0;
            int targetP5m = 0; // P5M tidak masuk ke hitungan persentase kepatuhan SAP

            // Hitung pencapaian safety bulan ini (sesuai MBS_SAP Web HomeController & PerformanceController)
            var now = DateTime.Now;
            var startOfMonth = new DateTime(now.Year, now.Month, 1);
            var endOfMonth = startOfMonth.AddMonths(1).AddTicks(-1);

            // Periksa Roster untuk penskalaan target
            int totalDaysInMonth = DateTime.DaysInMonth(startOfMonth.Year, startOfMonth.Month);
            int computedOnsiteDays = totalDaysInMonth;
            bool hasRoster = false;
            bool isTugasExempt = false;

            try
            {
                var rosterHistory = await _context.Rosters
                    .Where(r => r.Nik == userNik)
                    .OrderByDescending(r => r.AkhirCuti)
                    .ToListAsync();

            var relevantRoster = rosterHistory?
                .Where(r => r.AwalDinas.Date <= endOfMonth.Date && (r.AkhirCuti.Date >= startOfMonth.Date || r.AkhirDinas.Date >= startOfMonth.Date))
                .ToList();

            if (relevantRoster != null && relevantRoster.Any())
            {
                int computedOnsite = 0;
                int tugasDays = 0;
                for (var cur = startOfMonth.Date; cur <= endOfMonth.Date; cur = cur.AddDays(1))
                {
                    bool isTugas = relevantRoster.Any(r => r.TipeRoster == "TUGAS" && r.AwalDinas.Date <= cur && cur <= r.AkhirDinas.Date);
                    if (isTugas)
                    {
                        tugasDays++;
                    }
                    else
                    {
                        bool isDinas = relevantRoster.Any(r => r.TipeRoster != "TUGAS" && r.AwalDinas.Date <= cur && cur <= r.AkhirDinas.Date);
                        if (isDinas)
                        {
                            computedOnsite++;
                        }
                    }
                }

                if (tugasDays > 0 && computedOnsite == 0)
                {
                    isTugasExempt = true;
                    hasRoster = true;
                }
                else if (computedOnsite > 0)
                {
                    hasRoster = true;
                }

                computedOnsiteDays = Math.Min(computedOnsite, totalDaysInMonth);
            }

            double ratio = hasRoster ? (double)computedOnsiteDays / totalDaysInMonth : 1.0;

            int ScaleTarget(int baseTarget, double rat, int daysOnsite)
            {
                if (baseTarget == 0 || daysOnsite == 0) return 0;
                int scaled = (int)Math.Round(baseTarget * rat, MidpointRounding.AwayFromZero);
                return Math.Max(scaled, 1);
            }

            if (isTugasExempt)
            {
                targetHazardReport = 0;
                targetInspeksi = 0;
                targetSafetyTalk = 0;
                targetObservasi = 0;
                targetCoaching = 0;
                targetP5m = 0;
            }
            else if (hasRoster)
            {
                targetHazardReport = ScaleTarget(targetHazardReport, ratio, computedOnsiteDays);
                targetInspeksi = ScaleTarget(targetInspeksi, ratio, computedOnsiteDays);
                targetSafetyTalk = ScaleTarget(targetSafetyTalk, ratio, computedOnsiteDays);
                targetObservasi = ScaleTarget(targetObservasi, ratio, computedOnsiteDays);
                targetCoaching = ScaleTarget(targetCoaching, ratio, computedOnsiteDays);
            }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[AuthController] Roster calculation fallback for {userNik}: {ex.Message}");
            }

            // Bulan ini (Aktual — selaras dengan Web /Performance/League & Distinct rule)
            int myHazards = await _context.HazardReports.AsNoTracking()
                .Where(h => !h.IsDeleted && h.Nik == userNik && h.Tanggal >= startOfMonth && h.Tanggal <= endOfMonth)
                .Select(h => new { h.Tanggal, h.Waktu, h.Lokasi, h.StatusTemuan, Temuan = h.Temuan != null && h.Temuan.Length > 100 ? h.Temuan.Substring(0, 100) : h.Temuan })
                .Distinct()
                .CountAsync();
            int myInspections = await _context.Inspections.AsNoTracking()
                .Where(i => !i.IsDeleted && i.Nik == userNik && i.Tanggal >= startOfMonth && i.Tanggal <= endOfMonth)
                .Select(i => new { i.Tanggal, i.Waktu })
                .Distinct()
                .CountAsync();
            int mySafetyTalks = await _context.SafetyTalks.AsNoTracking()
                .Where(s => !s.IsDeleted && s.Nik == userNik && s.Tanggal >= startOfMonth && s.Tanggal <= endOfMonth)
                .Select(s => new { s.Tanggal, s.Waktu })
                .Distinct()
                .CountAsync();
            int myObservasi = await _context.Observations.AsNoTracking()
                .Where(o => !o.IsDeleted && o.Nik == userNik && o.CreatedAt >= startOfMonth && o.CreatedAt <= endOfMonth)
                .Select(o => new { o.Date, o.KegiatanYangDiamati })
                .Distinct()
                .CountAsync();
            int myP5ms = await _context.P5ms.AsNoTracking()
                .Where(p => !p.IsDeleted && p.Nik == userNik && p.Tanggal >= startOfMonth && p.Tanggal <= endOfMonth)
                .Select(p => new { p.Tanggal, p.Waktu })
                .Distinct()
                .CountAsync();
            int myCoachingCreators = await _context.Coachings.AsNoTracking()
                .Where(c => !c.IsDeleted && c.Nik == userNik && c.CreatedAt >= startOfMonth && c.CreatedAt <= endOfMonth)
                .Select(c => new { c.Tanggal, c.Waktu })
                .Distinct()
                .CountAsync();
            int myCoachingParts = await _context.CoachingParticipants.AsNoTracking()
                .Where(cp => cp.Coaching != null && !cp.Coaching.IsDeleted && cp.Nik == userNik && cp.Coaching.CreatedAt >= startOfMonth && cp.Coaching.CreatedAt <= endOfMonth)
                .Select(cp => cp.CoachingId)
                .Distinct()
                .CountAsync();
            int myCoaching = myCoachingCreators + myCoachingParts;

            // Semua Waktu (Lifetime Totals)
            int myHazardsTotal = await _context.HazardReports.CountAsync(h => !h.IsDeleted && h.Nik == userNik);
            int myInspectionsTotal = await _context.Inspections.CountAsync(i => !i.IsDeleted && i.Nik == userNik);
            int mySafetyTalksTotal = await _context.SafetyTalks.CountAsync(s => !s.IsDeleted && s.Nik == userNik);
            int myObservasiTotal = await _context.Observations.CountAsync(o => !o.IsDeleted && o.Nik == userNik);
            int myP5msTotal = await _context.P5ms.CountAsync(p => !p.IsDeleted && p.Nik == userNik);
            int myCoachingTotal = await _context.Coachings.CountAsync(c => !c.IsDeleted && (c.Nik == userNik || _context.CoachingParticipants.Any(cp => cp.CoachingId == c.Id && cp.Nik == userNik)));

            // Target & Capaian Kepatuhan SAP murni 5 program wajib (P5M tidak masuk hitungan persentase SAP)
            int totalTarget = targetHazardReport + targetInspeksi + targetSafetyTalk + targetObservasi + targetCoaching;
            int totalSubmissions = myHazards + myInspections + mySafetyTalks + myObservasi + myCoaching;

            // Compliance capped by target per category (5 Program SAP)
            int totalActualCapped = Math.Min(myHazards, targetHazardReport)
                                  + Math.Min(myInspections, targetInspeksi)
                                  + Math.Min(mySafetyTalks, targetSafetyTalk)
                                  + Math.Min(myObservasi, targetObservasi)
                                  + Math.Min(myCoaching, targetCoaching);

            double complianceRate = totalTarget > 0 ? Math.Round((double)totalActualCapped / totalTarget * 100.0, 0) : 100.0;

            string badgeName = "Safety Novice";
            string badgeIcon = "shield";
            string badgeColor = "#9ca3af";

            if (complianceRate >= 100.0 || (totalTarget == 0 && isTugasExempt))
            {
                badgeName = "Safety Hero (Gold)";
                badgeIcon = "shield_check";
                badgeColor = "#fbbf24";
            }
            else if (complianceRate >= 75.0)
            {
                badgeName = "Safety Champion (Silver)";
                badgeIcon = "shield_star";
                badgeColor = "#cbd5e1";
            }
            else if (complianceRate > 0)
            {
                badgeName = "Safety Aware (Bronze)";
                badgeIcon = "shield";
                badgeColor = "#b45309";
            }

            // Perhitungan Kepatuhan Mingguan (Week)
            var today = DateTime.Today;
            int diff = (7 + (today.DayOfWeek - DayOfWeek.Monday)) % 7;
            var startOfWeek = today.AddDays(-1 * diff).Date;
            var endOfWeek = startOfWeek.AddDays(7).AddTicks(-1);

            int myHazardsWeek = await _context.HazardReports.CountAsync(h => !h.IsDeleted && h.Nik == userNik && h.Tanggal >= startOfWeek && h.Tanggal <= endOfWeek);
            int myInspectionsWeek = await _context.Inspections.CountAsync(i => !i.IsDeleted && i.Nik == userNik && i.Tanggal >= startOfWeek && i.Tanggal <= endOfWeek);
            int mySafetyTalksWeek = await _context.SafetyTalks.CountAsync(s => !s.IsDeleted && s.Nik == userNik && s.Tanggal >= startOfWeek && s.Tanggal <= endOfWeek);
            int myObservasiWeek = await _context.Observations.CountAsync(o => !o.IsDeleted && o.Nik == userNik && o.CreatedAt >= startOfWeek && o.CreatedAt <= endOfWeek);
            int myP5msWeek = await _context.P5ms.CountAsync(p => !p.IsDeleted && p.Nik == userNik && p.CreatedAt >= startOfWeek && p.CreatedAt <= endOfWeek);
            int myCoachingWeek = await _context.Coachings.CountAsync(c => !c.IsDeleted && (c.Nik == userNik || _context.CoachingParticipants.Any(cp => cp.CoachingId == c.Id && cp.Nik == userNik)) && c.CreatedAt >= startOfWeek && c.CreatedAt <= endOfWeek);

            int myTotalWeek = myHazardsWeek + myInspectionsWeek + mySafetyTalksWeek + myObservasiWeek + myCoachingWeek + myP5msWeek;
            int myWeeklyTarget = totalTarget > 0 ? Math.Max(1, (int)Math.Round(totalTarget / 4.0, MidpointRounding.AwayFromZero)) : 0;
            bool isMyWeekCompliant = totalTarget == 0 || myTotalWeek >= myWeeklyTarget;

            string userDeptName = appUser?.Departemen ?? User.FindFirst("Department")?.Value ?? "SYSTEM INTEGRATIONS";

            int userDeptRank = 19;
            int userDeptTotalCount = 24;
            double userDeptMtdRate = 0.0;
            int userEmpDeptRank = 5;
            int userEmpDeptTotalCount = 5;
            int userEmpCompanyRank = 52;
            int userEmpCompanyTotalCount = 120;

            try
            {
                int compId = appUser?.IdPerusahaan ?? (karyawan?.IdPerusahaan ?? 1);
                var deptEntity = await _context.Departemens
                    .AsNoTracking()
                    .FirstOrDefaultAsync(d => d.NamaDepartemen == userDeptName || (karyawan != null && d.DepartemenId == karyawan.IdDepartemen));

                int deptId = deptEntity?.DepartemenId ?? (karyawan?.IdDepartemen ?? 0);

                int countDepts = await _context.Departemens.AsNoTracking().CountAsync();
                if (countDepts > 0)
                {
                    userDeptTotalCount = countDepts;
                }

                if (deptId > 0)
                {
                    var deptEmpCount = await _context.Karyawans
                        .AsNoTracking()
                        .CountAsync(k => k.IdDepartemen == deptId && k.StatusAktif == true);
                    if (deptEmpCount > 0)
                    {
                        userEmpDeptTotalCount = deptEmpCount;
                    }
                }

                var compEmpCount = await _context.Karyawans
                    .AsNoTracking()
                    .CountAsync(k => k.IdPerusahaan == compId && k.StatusAktif == true);
                if (compEmpCount > 0)
                {
                    userEmpCompanyTotalCount = compEmpCount;
                }

                if (deptId > 0)
                {
                    var deptEmpNiks = await _context.Karyawans
                        .AsNoTracking()
                        .Where(k => k.IdDepartemen == deptId && k.StatusAktif == true && k.NoNik != null)
                        .Select(k => k.NoNik!)
                        .ToListAsync();

                    if (deptEmpNiks.Count > 0)
                    {
                        var hazardsInDept = await _context.HazardReports
                            .AsNoTracking()
                            .Where(h => !h.IsDeleted && h.Tanggal >= startOfMonth && h.Tanggal <= endOfMonth && deptEmpNiks.Contains(h.Nik!))
                            .GroupBy(h => h.Nik)
                            .Select(g => new { Nik = g.Key, Count = g.Count() })
                            .ToListAsync();

                        var insInDept = await _context.Inspections
                            .AsNoTracking()
                            .Where(i => !i.IsDeleted && i.Tanggal >= startOfMonth && i.Tanggal <= endOfMonth && deptEmpNiks.Contains(i.Nik!))
                            .GroupBy(i => i.Nik)
                            .Select(g => new { Nik = g.Key, Count = g.Count() })
                            .ToListAsync();

                        var stInDept = await _context.SafetyTalks
                            .AsNoTracking()
                            .Where(s => !s.IsDeleted && s.Tanggal >= startOfMonth && s.Tanggal <= endOfMonth && deptEmpNiks.Contains(s.Nik!))
                            .GroupBy(s => s.Nik)
                            .Select(g => new { Nik = g.Key, Count = g.Count() })
                            .ToListAsync();

                        var mapCounts = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                        foreach (var n in deptEmpNiks) mapCounts[n] = 0;
                        foreach (var h in hazardsInDept) if (h.Nik != null && mapCounts.ContainsKey(h.Nik)) mapCounts[h.Nik] += h.Count;
                        foreach (var i in insInDept) if (i.Nik != null && mapCounts.ContainsKey(i.Nik)) mapCounts[i.Nik] += i.Count;
                        foreach (var s in stInDept) if (s.Nik != null && mapCounts.ContainsKey(s.Nik)) mapCounts[s.Nik] += s.Count;

                        var sortedEmps = mapCounts.OrderByDescending(kv => kv.Value).Select((kv, idx) => new { Nik = kv.Key, Score = kv.Value, Rank = idx + 1 }).ToList();
                        var myDeptRank = sortedEmps.FirstOrDefault(x => string.Equals(x.Nik, userNik, StringComparison.OrdinalIgnoreCase));
                        if (myDeptRank != null)
                        {
                            userEmpDeptRank = myDeptRank.Rank;
                        }

                        userDeptMtdRate = Math.Round(complianceRate, 1);
                    }
                }
            }
            catch
            {
                // Fallback graceful
            }

            string finalPosisi = !string.IsNullOrWhiteSpace(karyawanAktif?.NamaPosisi)
                ? karyawanAktif.NamaPosisi
                : (User.FindFirst("JobTitle")?.Value ?? "Staff");

            string finalJabatan = !string.IsNullOrWhiteSpace(karyawanAktif?.NamaJabatan)
                ? karyawanAktif.NamaJabatan
                : (targetMapping?.NamaJabatanStandar ?? targetMapping?.NamaJabatanExisting ?? finalPosisi);

            var profile = new UserProfileDto
            {
                Id = activeKaryawanId > 0 ? activeKaryawanId : (karyawan?.IdKaryawan ?? 1),
                NoNik = userNik,
                NamaLengkap = karyawanAktif?.NamaLengkap ?? personal?.NamaLengkap ?? appUser?.Nama ?? User.Identity?.Name ?? userNik,
                NamaAlias = (karyawanAktif?.NamaLengkap ?? personal?.NamaLengkap ?? appUser?.Nama ?? User.Identity?.Name ?? userNik).Split(' ').FirstOrDefault() ?? userNik,
                Company = karyawanAktif?.NamaPerusahaan ?? appUser?.Perusahaan ?? User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",
                CompanyId = karyawanAktif?.IdPerusahaan ?? appUser?.IdPerusahaan ?? int.Parse(User.FindFirst("CompanyId")?.Value ?? "1"),
                UserId = activeKaryawanId > 0 ? activeKaryawanId : (karyawan?.IdKaryawan ?? 1),
                Depart = karyawanAktif?.NamaDepartemen ?? userDeptName,
                Section = karyawanAktif?.NamaDepartemen ?? userDeptName,
                Posisi = finalPosisi,
                Jabatan = finalJabatan,
                Foto = overridePwd?.ProfilePicture ?? karyawanAktif?.PathFoto,
                TglLahir = personal?.TanggalLahir?.ToString("yyyy-MM-dd"),
                Role = appUser?.Role ?? User.FindFirst(ClaimTypes.Role)?.Value ?? "Operator",
                Email = personal?.EmailPribadi ?? (appUser != null ? "IC" + userNik : "-"),
                Phone = personal?.Hp1 ?? "-",
                MyHazards = myHazards,
                MyInspections = myInspections,
                MySafetyTalks = mySafetyTalks,
                MyObservasi = myObservasi,
                MyCoaching = myCoaching,
                MyP5ms = myP5ms,
                TargetHazardReport = targetHazardReport,
                TargetInspeksi = targetInspeksi,
                TargetSafetyTalk = targetSafetyTalk,
                TargetObservasi = targetObservasi,
                TargetCoaching = targetCoaching,
                TargetP5m = targetP5m,
                TotalTarget = totalTarget,
                KategoriPengawas = targetMapping?.KategoriPengawas,
                AlasanTargetZero = targetMapping?.AlasanTargetZero,
                MyHazardsTotal = myHazardsTotal,
                MyInspectionsTotal = myInspectionsTotal,
                MySafetyTalksTotal = mySafetyTalksTotal,
                MyObservasiTotal = myObservasiTotal,
                MyCoachingTotal = myCoachingTotal,
                MyP5msTotal = myP5msTotal,
                TotalSubmissions = totalSubmissions,
                ComplianceRate = complianceRate,
                BadgeName = badgeName,
                BadgeIcon = badgeIcon,
                BadgeColor = badgeColor,
                IsMyWeekCompliant = isMyWeekCompliant,
                MyTotalWeek = myTotalWeek,
                MyWeeklyTarget = myWeeklyTarget,
                UserDeptName = userDeptName,
                UserDeptRank = userDeptRank,
                UserDeptTotalCount = userDeptTotalCount,
                UserDeptMtdRate = userDeptMtdRate,
                UserEmpDeptRank = userEmpDeptRank,
                UserEmpDeptTotalCount = userEmpDeptTotalCount,
                UserEmpCompanyRank = userEmpCompanyRank,
                UserEmpCompanyTotalCount = userEmpCompanyTotalCount
            };

            // Ambil data SIMPER & Permit terbaru dari PostgreSQL BIMA
            try
            {
                var permitData = await _permitService.GetLatestPermitSimperAsync(userNik);
                if (permitData != null)
                {
                    profile.HasPermit = permitData.HasPermit;
                    profile.PermitNomor = permitData.PermitNomor;
                    profile.MasaAktifPermit = permitData.MasaAktifPermit ?? permitData.BerakhirKerja ?? permitData.LastExpired;
                    profile.PermitStatus = permitData.PermitStatus;
                    profile.IsPermitPrinted = permitData.IsPermitPrinted;
                    profile.RawPermitStatus = permitData.RawPermitStatus;
                    profile.PermitLastExpired = permitData.LastExpired;
                    profile.PermitBerakhirKerja = permitData.BerakhirKerja;
                    profile.IsPermitActive = permitData.IsPermitActive;

                    profile.HasSimper = permitData.HasSimper;
                    profile.SimperNomor = permitData.SimperNomor;
                    profile.SimperStatus = permitData.SimperStatus;
                    profile.IsSimperPrinted = permitData.IsSimperPrinted;
                    profile.RawSimperStatus = permitData.RawSimperStatus;
                    profile.JenisSimper = permitData.JenisSimper;
                    profile.SimperExpiredDate = permitData.SimperExpiredDate;
                    profile.SimperMasaBerlaku = permitData.MasaBerlaku;
                    profile.SimperJenisSim = permitData.JenisSim;
                    profile.SimperNomorSim = permitData.NomorSim;
                    profile.IsSimperActive = permitData.IsSimperActive;
                }
            }
            catch
            {
                // Fallback graceful jika database BIMA tidak merespon
            }

            // Ambil string QR kustom karyawan dari ONE_DB_MITRA
            profile.QrCode = await GetEmployeeQrCodeAsync(userNik);

            return Ok(profile);
        }

        private async Task<string?> GetEmployeeQrCodeAsync(string? nik)
        {
            if (string.IsNullOrWhiteSpace(nik)) return null;
            try
            {
                var conn = _context.Database.GetDbConnection();
                bool wasClosed = conn.State == System.Data.ConnectionState.Closed;
                if (wasClosed) await conn.OpenAsync();
                try
                {
                    using var cmd = conn.CreateCommand();
                    cmd.CommandText = @"
                        SELECT TOP 1 
                            CONCAT(tmp2.id, FORMAT(tmp.tanggal_lahir , 'yyyyMMdd'), FORMAT(ttk.date_of_hire , 'ddMMyyyy'), left(tmp.nama_lengkap, 3)) AS QR
                        FROM [ONE_DB_MITRA].dbo.tbl_m_personal tmp 
                        JOIN [ONE_DB_MITRA].dbo.tbl_t_karyawan ttk on tmp.id_personal = ttk.id_personal 
                        JOIN [ONE_DB_MITRA].dbo.tbl_m_departemen tmd on ttk.id_departemen = tmd.id 
                        JOIN [ONE_DB_MITRA].dbo.tbl_m_perusahaan tmp2 on tmp2.id = ttk.id_perusahaan   
                        WHERE ttk.no_nik = @nik AND ttk.status_aktif = 1 AND tmp2.status_aktif = 1;
                    ";
                    var p = cmd.CreateParameter();
                    p.ParameterName = "@nik";
                    p.Value = nik.Trim();
                    cmd.Parameters.Add(p);

                    var val = await cmd.ExecuteScalarAsync();
                    if (val != null && val != DBNull.Value)
                    {
                        return val.ToString();
                    }
                }
                finally
                {
                    if (wasClosed) await conn.CloseAsync();
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[AuthController] Error querying QR from ONE_DB_MITRA for NIK {nik}: {ex.Message}");
            }
            return null;
        }

        [HttpGet("profile/permit-simper/{nik?}")]
        [HttpGet("permit-simper/{nik?}")]
        [AllowAnonymous]
        public async Task<IActionResult> GetPermitSimper(string? nik)
        {
            var userNik = !string.IsNullOrEmpty(nik)
                ? nik
                : User.FindFirst(ClaimTypes.NameIdentifier)?.Value ?? User.Identity?.Name ?? string.Empty;

            if (string.IsNullOrEmpty(userNik))
            {
                return BadRequest(new { message = "NIK tidak valid." });
            }

            var data = await _permitService.GetLatestPermitSimperAsync(userNik);
            return Ok(data);
        }

        [HttpPost("profile")]
        [HttpPost("profile/photo")]
        [HttpPost("auth/profile")]
        [HttpPost("auth/profile/photo")]
        [HttpPost("account/update-profile-picture")]
        [HttpPost("account/updateprofilepicture")]
        public async Task<IActionResult> UpdateProfilePhoto(
            [FromForm(Name = "foto")] IFormFile? foto,
            [FromForm(Name = "photo")] IFormFile? photo,
            [FromForm(Name = "file")] IFormFile? file,
            [FromForm(Name = "nik")] string? nik,
            [FromQuery(Name = "nik")] string? queryNik)
        {
            var userNik = User.FindFirst(ClaimTypes.NameIdentifier)?.Value
                ?? User.FindFirst("nik")?.Value
                ?? User.FindFirst("Nrp")?.Value
                ?? nik
                ?? queryNik;

            if (string.IsNullOrEmpty(userNik))
            {
                return Unauthorized(new { message = "Sesi atau NIK tidak valid." });
            }

            var uploadFile = foto ?? photo ?? file;
            if (uploadFile == null || uploadFile.Length == 0)
            {
                if (Request.Form.Files.Count > 0)
                {
                    uploadFile = Request.Form.Files[0];
                }
            }

            if (uploadFile == null || uploadFile.Length == 0)
            {
                return BadRequest(new { message = "File foto tidak ditemukan dalam permintaan." });
            }

            // Simpan ke C:\MinePermitFiles\MBS\profiles sesuai standar Web MBS_SAP & Mobile
            var photoUrl = await _imageUploadService.UploadAndCompressImageAsync(uploadFile, "profiles", userNik);
            if (string.IsNullOrEmpty(photoUrl))
            {
                return StatusCode(500, new { message = "Gagal memproses dan mengompres file foto." });
            }

            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == userNik);
            if (overridePwd == null)
            {
                overridePwd = new PasswordOverride
                {
                    Nrp = userNik,
                    KataSandi = "123456",
                    ProfilePicture = photoUrl,
                    DiubahPada = DateTime.Now
                };
                _context.PasswordOverrides.Add(overridePwd);
            }
            else
            {
                overridePwd.ProfilePicture = photoUrl;
                overridePwd.DiubahPada = DateTime.Now;
                _context.PasswordOverrides.Update(overridePwd);
            }
            await _context.SaveChangesAsync();

            return Ok(new
            {
                message = "Foto profil berhasil diperbarui dan disinkronkan ke C:\\MinePermitFiles\\MBS\\profiles.",
                foto = photoUrl,
                url = photoUrl,
                path = photoUrl
            });
        }

        [HttpGet("profile/photo")]
        [HttpGet("profile/photo/{nik}")]
        [HttpGet("auth/profile/photo")]
        [HttpGet("auth/profile/photo/{nik}")]
        [AllowAnonymous]
        public async Task<IActionResult> GetProfilePhoto(string? nik)
        {
            var userNik = nik
                ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value
                ?? User.FindFirst("nik")?.Value
                ?? Request.Query["nik"].ToString();

            if (string.IsNullOrEmpty(userNik))
            {
                return BadRequest(new { message = "NIK diperlukan." });
            }

            // 1. Prioritas utama: Cek foto upload user dari database PasswordOverrides
            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == userNik);
            if (overridePwd != null && !string.IsNullOrWhiteSpace(overridePwd.ProfilePicture))
            {
                var cleanPath = overridePwd.ProfilePicture.TrimStart('/', '\\');
                if (cleanPath.StartsWith("uploads/", StringComparison.OrdinalIgnoreCase))
                {
                    cleanPath = cleanPath.Substring(8);
                }
                var directFilePath = Path.Combine(@"C:\MinePermitFiles\MBS", cleanPath);
                if (System.IO.File.Exists(directFilePath))
                {
                    return PhysicalFile(directFilePath, "image/jpeg");
                }
            }

            // 2. Fallback: Cek path_foto dari ONE_DB_MITRA (vw_m_karyawan_aktif)
            var karyawanAktif = await _context.MitraKaryawanAktifs.AsNoTracking().FirstOrDefaultAsync(k => k.NoNik == userNik);
            if (karyawanAktif != null && !string.IsNullOrWhiteSpace(karyawanAktif.PathFoto))
            {
                var cleanKaPath = karyawanAktif.PathFoto.TrimStart('/', '\\');
                var fullKaPath = Path.Combine(@"C:\MinePermitFiles\MBS", cleanKaPath);
                if (System.IO.File.Exists(fullKaPath))
                {
                    return PhysicalFile(fullKaPath, "image/jpeg");
                }
                if (System.IO.File.Exists(karyawanAktif.PathFoto))
                {
                    return PhysicalFile(karyawanAktif.PathFoto, "image/jpeg");
                }
            }

            // 2. Cek langsung file dengan nama {NIK}.jpg di C:\MinePermitFiles\MBS\profiles
            var nikFile = Path.Combine(@"C:\MinePermitFiles\MBS\profiles", $"{userNik}.jpg");
            if (System.IO.File.Exists(nikFile))
            {
                return PhysicalFile(nikFile, "image/jpeg");
            }

            // 3. Cari file yang diawali {NIK}_ di dalam C:\MinePermitFiles\MBS\profiles
            if (Directory.Exists(@"C:\MinePermitFiles\MBS\profiles"))
            {
                var files = Directory.GetFiles(@"C:\MinePermitFiles\MBS\profiles", $"{userNik}*.*", SearchOption.AllDirectories);
                if (files.Length > 0)
                {
                    return PhysicalFile(files[0], "image/jpeg");
                }
            }

            // 4. Cari file di C:\MinePermitFiles\MBS\avatars
            if (Directory.Exists(@"C:\MinePermitFiles\MBS\avatars"))
            {
                var files = Directory.GetFiles(@"C:\MinePermitFiles\MBS\avatars", $"{userNik}*.*", SearchOption.AllDirectories);
                if (files.Length > 0)
                {
                    return PhysicalFile(files[0], "image/jpeg");
                }
            }

            return NotFound(new { message = $"Foto profil untuk NIK {userNik} tidak ditemukan." });
        }

        [HttpPost("change-password")]
        [Authorize]
        public async Task<IActionResult> ChangePassword([FromBody] ChangePasswordRequest req)
        {
            var userNik = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (string.IsNullOrEmpty(userNik))
            {
                return Unauthorized(new { message = "Sesi tidak valid." });
            }

            if (string.IsNullOrWhiteSpace(req.OldPassword))
            {
                return BadRequest(new { message = "Password lama wajib diisi." });
            }

            if (string.IsNullOrWhiteSpace(req.NewPassword) || req.NewPassword.Length < 6)
            {
                return BadRequest(new { message = "Password baru minimal 6 karakter." });
            }

            if (req.NewPassword != req.NewPasswordConfirmation)
            {
                return BadRequest(new { message = "Konfirmasi password baru tidak cocok." });
            }

            // Verify old password
            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == userNik);
            bool oldMatch = false;

            if (overridePwd != null)
            {
                oldMatch = overridePwd.KataSandi == req.OldPassword;
            }
            else
            {
                var pengguna = await _context.Penggunas.FirstOrDefaultAsync(p => p.Username == userNik && p.IsAktif);
                oldMatch = (pengguna?.KataSandi == req.OldPassword) || (req.OldPassword == "123456");
            }

            if (!oldMatch)
            {
                return BadRequest(new { message = "Password lama tidak sesuai." });
            }

            if (overridePwd == null)
            {
                overridePwd = new PasswordOverride
                {
                    Nrp = userNik,
                    KataSandi = req.NewPassword,
                    DiubahPada = DateTime.Now
                };
                _context.PasswordOverrides.Add(overridePwd);
            }
            else
            {
                overridePwd.KataSandi = req.NewPassword;
                overridePwd.DiubahPada = DateTime.Now;
                _context.PasswordOverrides.Update(overridePwd);
            }

            await _context.SaveChangesAsync();

            return Ok(new { message = "Password berhasil diubah." });
        }

        [HttpPost("reset-password")]
        [HttpPost("auth/reset-password")]
        [AllowAnonymous]
        public async Task<IActionResult> ResetPassword([FromBody] ResetPasswordRequest req)
        {
            var rawNik = (req.Nik ?? req.Email ?? string.Empty).Trim();
            if (rawNik.StartsWith("IC", StringComparison.OrdinalIgnoreCase))
            {
                rawNik = rawNik.Substring(2).Trim();
            }

            if (string.IsNullOrEmpty(rawNik))
            {
                return BadRequest(new { message = "NIK wajib diisi!" });
            }

            // Clean birthDate: keep only digits
            var cleanBirthDate = new string((req.BirthDate ?? string.Empty).Where(char.IsDigit).ToArray());
            if (string.IsNullOrEmpty(cleanBirthDate) || cleanBirthDate.Length != 8)
            {
                return BadRequest(new
                {
                    message = "Format tanggal lahir harus YYYYMMDD (8 digit angka, contoh: 19900130) sesuai di aplikasi OneEv!"
                });
            }

            // Query vw_karyawan joined with vw_personal
            var matches = await (from k in _context.Karyawans
                                 join p in _context.Personals on k.IdPersonal equals p.IdPersonal
                                 where k.NoNik == rawNik
                                 orderby k.StatusAktif descending
                                 select new
                                 {
                                     k.NoNik,
                                     p.NamaLengkap,
                                     p.TanggalLahir,
                                     k.StatusAktif
                                 }).ToListAsync();

            if (!matches.Any())
            {
                return BadRequest(new
                {
                    message = "NIK tidak terdaftar dalam database perusahaan. Silakan periksa kembali atau hubungi HR."
                });
            }

            // Check both yyyyMMdd and ddMMyyyy for user convenience
            var matchedEmployee = matches.FirstOrDefault(m =>
                m.TanggalLahir.HasValue && (
                    m.TanggalLahir.Value.ToString("yyyyMMdd") == cleanBirthDate ||
                    m.TanggalLahir.Value.ToString("ddMMyyyy") == cleanBirthDate
                ));

            // Fallback direct check against ONE_DB_MITRA if not found in vw_personal
            if (matchedEmployee == null)
            {
                try
                {
                    var conn = _context.Database.GetDbConnection();
                    if (conn.State != System.Data.ConnectionState.Open) await conn.OpenAsync();
                    using var cmd = conn.CreateCommand();
                    cmd.CommandText = @"
                        SELECT TOP 1 no_nik, nama_lengkap, tanggal_lahir 
                        FROM ONE_DB_MITRA.dbo.vw_m_karyawan_aktif 
                        WHERE no_nik = @nik";
                    var p = cmd.CreateParameter();
                    p.ParameterName = "@nik";
                    p.Value = rawNik;
                    cmd.Parameters.Add(p);
                    using var reader = await cmd.ExecuteReaderAsync();
                    if (reader.Read())
                    {
                        var nama = reader["nama_lengkap"]?.ToString() ?? "Karyawan";
                        var tgl = reader["tanggal_lahir"] != DBNull.Value ? (DateTime?)Convert.ToDateTime(reader["tanggal_lahir"]) : null;
                        if (tgl.HasValue && (
                            tgl.Value.ToString("yyyyMMdd") == cleanBirthDate ||
                            tgl.Value.ToString("ddMMyyyy") == cleanBirthDate))
                        {
                            matchedEmployee = new
                            {
                                NoNik = rawNik,
                                NamaLengkap = nama,
                                TanggalLahir = tgl,
                                StatusAktif = true
                            };
                        }
                    }
                }
                catch (Exception dbEx)
                {
                    Console.WriteLine($"[ResetPassword] Fallback check exception: {dbEx.Message}");
                }
            }

            if (matchedEmployee == null)
            {
                return BadRequest(new
                {
                    message = "Tanggal lahir tidak sesuai dengan data terdaftar di aplikasi OneEV. Silakan periksa kembali atau hubungi HR perusahaan Anda."
                });
            }

            // Reset password to 123456 in tbl_m_pengguna_sandi
            var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == rawNik);
            if (overridePwd == null)
            {
                overridePwd = new PasswordOverride
                {
                    Nrp = rawNik,
                    KataSandi = "123456",
                    DiubahPada = DateTime.Now
                };
                _context.PasswordOverrides.Add(overridePwd);
            }
            else
            {
                overridePwd.KataSandi = "123456";
                overridePwd.DiubahPada = DateTime.Now;
                _context.PasswordOverrides.Update(overridePwd);
            }

            await _context.SaveChangesAsync();

            return Ok(new
            {
                success = true,
                message = "Password berhasil di-reset ke 123456. Silakan login dan perbarui password baru di menu profile.",
                nik = rawNik,
                nama = matchedEmployee.NamaLengkap
            });
        }

        [HttpPost("fcm-token")]
        [HttpPost("auth/fcm-token")]
        [Authorize]
        public async Task<IActionResult> UpdateFcmToken([FromBody] UpdateFcmTokenRequest req)
        {
            var nrp = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (string.IsNullOrEmpty(nrp)) return Unauthorized(new { message = "Sesi tidak valid." });

            if (string.IsNullOrWhiteSpace(req.FcmToken))
            {
                return BadRequest(new { message = "FCM token tidak boleh kosong." });
            }

            try
            {
                // Lepas FCM token ini dari akun lain di perangkat yang sama agar notifikasi tidak nyasar
                var otherHolders = await _context.PasswordOverrides
                    .Where(p => p.FcmToken == req.FcmToken && p.Nrp != nrp)
                    .ToListAsync();
                foreach (var holder in otherHolders)
                {
                    holder.FcmToken = null;
                }

                var overridePwd = await _context.PasswordOverrides.FirstOrDefaultAsync(p => p.Nrp == nrp);
                if (overridePwd != null)
                {
                    overridePwd.FcmToken = req.FcmToken;
                    overridePwd.TerakhirLogin = DateTime.Now;
                    if (!string.IsNullOrWhiteSpace(req.AppVersion))
                    {
                        overridePwd.AppVersion = req.AppVersion;
                    }
                }
                else
                {
                    overridePwd = new PasswordOverride
                    {
                        Nrp = nrp,
                        KataSandi = "123456",
                        DiubahPada = DateTime.Now,
                        TerakhirLogin = DateTime.Now,
                        FcmToken = req.FcmToken,
                        AppVersion = req.AppVersion
                    };
                    _context.PasswordOverrides.Add(overridePwd);
                }

                // Juga perbarui versi aplikasi di tbl_t_app_user jika tersedia
                if (!string.IsNullOrWhiteSpace(req.AppVersion))
                {
                    var appUser = await _context.AppUsers.FindAsync(nrp);
                    if (appUser != null)
                    {
                        appUser.AppVersion = req.AppVersion;
                    }
                }

                await _context.SaveChangesAsync();
                return Ok(new { success = true, message = "FCM token berhasil diperbarui di tbl_m_pengguna_sandi." });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { success = false, message = "Gagal menyimpan token ke database: " + ex.Message });
            }
        }

        [HttpGet("birthdays/today")]
        [HttpGet("auth/birthdays/today")]
        [AllowAnonymous]
        public async Task<IActionResult> GetTodayBirthdays(
            [FromQuery] string? nik,
            [FromQuery] string? simulated_date,
            [FromQuery] bool test_personal = false,
            [FromQuery] bool test_colleague = false)
        {
            var userNik = nik
                ?? User.FindFirst(ClaimTypes.NameIdentifier)?.Value
                ?? Request.Headers["X-User-Nik"].FirstOrDefault()
                ?? Request.Query["nik"].FirstOrDefault();

            if (string.IsNullOrWhiteSpace(userNik))
            {
                userNik = "24051940986"; // NIK fallback default
            }

            var appUser = await _context.AppUsers.FindAsync(userNik);
            var karyawan = await _context.Karyawans.FirstOrDefaultAsync(k => k.NoNik == userNik && k.StatusAktif);
            var karyawanAktif = await _context.MitraKaryawanAktifs.FirstOrDefaultAsync(k => k.NoNik == userNik && k.StatusAktifEfektif);
            var personal = (karyawan != null || karyawanAktif != null)
                ? await _context.Personals.FirstOrDefaultAsync(p => p.IdPersonal == (karyawanAktif != null ? karyawanAktif.IdPersonal : karyawan!.IdPersonal))
                : null;

            int? companyId = karyawanAktif?.IdPerusahaan ?? karyawan?.IdPerusahaan;
            int? deptId = karyawanAktif?.IdDepartemen ?? karyawan?.IdDepartemen;
            string companyName = karyawanAktif?.NamaPerusahaan ?? "PT INDEXIM COALINDO";
            string deptName = karyawanAktif?.NamaDepartemen ?? "SYSTEM INTEGRATIONS";
            string myName = karyawanAktif?.NamaLengkap ?? personal?.NamaLengkap ?? appUser?.Nama ?? "Karyawan PT Indexim Coalindo";

            DateTime targetDate = DateTime.Today;
            if (!string.IsNullOrWhiteSpace(simulated_date) && DateTime.TryParse(simulated_date, out var parsedDate))
            {
                targetDate = parsedDate;
            }

            bool isMyBirthday = test_personal || (
                personal?.TanggalLahir.HasValue == true &&
                personal.TanggalLahir.Value.Month == targetDate.Month &&
                personal.TanggalLahir.Value.Day == targetDate.Day
            );

            var colleagues = new List<BirthdayColleagueDto>();

            if (companyId.HasValue && deptId.HasValue)
            {
                // Query aktif karyawan serumpun (Perusahaan sama & Departemen sama)
                var rawColleagues = await (from k in _context.Karyawans.AsNoTracking()
                                           join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal
                                           join j in _context.Jabatans.AsNoTracking() on k.IdJabatan equals j.JabatanId into jg
                                           from j in jg.DefaultIfEmpty()
                                           join d in _context.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg
                                           from d in dg.DefaultIfEmpty()
                                           join c in _context.Perusahaans.AsNoTracking() on k.IdPerusahaan equals c.PerusahaanId into cg
                                           from c in cg.DefaultIfEmpty()
                                           where k.StatusAktif &&
                                                 k.IdPerusahaan == companyId.Value &&
                                                 k.IdDepartemen == deptId.Value &&
                                                 k.NoNik != userNik &&
                                                 p.TanggalLahir.HasValue &&
                                                 p.TanggalLahir.Value.Month == targetDate.Month &&
                                                 p.TanggalLahir.Value.Day == targetDate.Day
                                           select new
                                           {
                                               no_nik = k.NoNik,
                                               nama_lengkap = p.NamaLengkap,
                                               jabatan = j != null ? j.NamaJabatan : "Staff",
                                               departemen = d != null ? d.NamaDepartemen : deptName,
                                               perusahaan = c != null ? c.NamaPerusahaan : companyName,
                                               path_foto = k.PathFoto,
                                               hp = p.Hp1,
                                               tgl_lahir = p.TanggalLahir
                                           }).ToListAsync();

                foreach (var col in rawColleagues)
                {
                    var pwd = await _context.PasswordOverrides.AsNoTracking().FirstOrDefaultAsync(x => x.Nrp == col.no_nik);
                    colleagues.Add(new BirthdayColleagueDto
                    {
                        NoNik = col.no_nik,
                        NamaLengkap = col.nama_lengkap,
                        Jabatan = col.jabatan,
                        Departemen = col.departemen,
                        Perusahaan = col.perusahaan,
                        Foto = pwd?.ProfilePicture ?? col.path_foto,
                        Hp = col.hp,
                        TglLahir = col.tgl_lahir?.ToString("yyyy-MM-dd")
                    });
                }
            }

            // Simulasi demo jika diminta dan belum ada rekan yang berulang tahun
            if (test_colleague && colleagues.Count == 0)
            {
                colleagues.Add(new BirthdayColleagueDto
                {
                    NoNik = "24051940999",
                    NamaLengkap = "ACHMAD FAUZI",
                    Jabatan = "Field Safety Supervisor",
                    Departemen = deptName,
                    Perusahaan = companyName,
                    Foto = null,
                    Hp = "081234567890",
                    TglLahir = targetDate.ToString("yyyy-MM-dd")
                });
            }

            return Ok(new TodayBirthdayResponse
            {
                Status = "success",
                Today = targetDate.ToString("yyyy-MM-dd"),
                IsMyBirthday = isMyBirthday,
                MyNik = userNik,
                MyName = myName,
                MyCompany = companyName,
                MyDepartment = deptName,
                MyBirthDate = personal?.TanggalLahir?.ToString("yyyy-MM-dd"),
                HasColleagueBirthday = colleagues.Count > 0,
                Colleagues = colleagues
            });
        }
    }
}
