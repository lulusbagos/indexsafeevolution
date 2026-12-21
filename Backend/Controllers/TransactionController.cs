using System;



using System.Collections.Generic;



using System.Diagnostics;



using System.Globalization;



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



using Microsoft.EntityFrameworkCore;



using Microsoft.Extensions.Primitives;



using System.Text.Json;



using System.Text.Json.Serialization;







namespace Indexsafe.Api.Controllers



{



    [ApiController]



    [Route("api")]



    [AllowAnonymous]



    public class TransactionController : ControllerBase



    {



        private readonly AppDbContext _context;



        private readonly ImageUploadService _imageUploadService;



        private readonly CompanyHierarchyService _companyHierarchyService;



        private readonly SyncMonitorService _monitor;







        public TransactionController(



            AppDbContext context,



            ImageUploadService imageUploadService,



            CompanyHierarchyService companyHierarchyService,



            SyncMonitorService monitor)



        {



            _context = context;



            _imageUploadService = imageUploadService;



            _companyHierarchyService = companyHierarchyService;



            _monitor = monitor;



        }







        private string GetCurrentNik(IFormCollection? form = null)

        {

            var claimNik = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;

            if (!string.IsNullOrEmpty(claimNik) && claimNik != "0000") return claimNik;

            var headerNik = Request.Headers["X-User-Nik"].FirstOrDefault();

            if (!string.IsNullOrEmpty(headerNik)) return headerNik;

            var queryNik = Request.Query["nik"].FirstOrDefault();

            if (!string.IsNullOrEmpty(queryNik)) return queryNik;

            if (form != null)

            {

                var formNik = form["nik"].FirstOrDefault() ?? form["no_nik"].FirstOrDefault() ?? form["user_nik"].FirstOrDefault();

                if (!string.IsNullOrEmpty(formNik) && formNik != "0000") return formNik;

            }

            return "0000";

        }



        private string GetCurrentName(IFormCollection? form = null)

        {

            var name = User.Identity?.Name ?? User.FindFirst(ClaimTypes.Name)?.Value;

            if (!string.IsNullOrEmpty(name)) return name;

            var headerName = Request.Headers["X-User-Name"].FirstOrDefault();

            if (!string.IsNullOrEmpty(headerName)) return headerName;

            if (form != null)

            {

                var formName = form["nama"].FirstOrDefault() ?? form["nama_lengkap"].FirstOrDefault() ?? form["name"].FirstOrDefault();

                if (!string.IsNullOrEmpty(formName)) return formName;

            }

            return "Pengguna Mobile";

        }



        private string GetCurrentDepartment(IFormCollection? form = null)

        {

            var dept = User.FindFirst("Department")?.Value;

            if (!string.IsNullOrEmpty(dept) && dept != "GENERAL") return dept;

            var headerDept = Request.Headers["X-User-Dept"].FirstOrDefault();

            if (!string.IsNullOrEmpty(headerDept)) return headerDept;

            if (form != null)

            {

                var formDept = form["departemen"].FirstOrDefault() ?? form["department"].FirstOrDefault() ?? form["dept"].FirstOrDefault();

                if (!string.IsNullOrEmpty(formDept)) return formDept;

            }

            return dept ?? "GENERAL";

        }



        private int GetCurrentCompanyId(IFormCollection? form = null)

        {

            if (int.TryParse(User.FindFirst("CompanyId")?.Value, out var cid) && cid > 0) return cid;

            if (int.TryParse(Request.Headers["X-Company-Id"].FirstOrDefault(), out var hcid) && hcid > 0) return hcid;

            if (form != null && int.TryParse(form["company_id"].FirstOrDefault() ?? form["perusahaan_id"].FirstOrDefault(), out var fcid) && fcid > 0) return fcid;

            return 1;

        }







        private static string FormatGpsDetail(string? detilLokasi, double? lat, double? lng, double? accuracy)



        {



            var baseDetail = (detilLokasi ?? string.Empty).Trim();



            if (lat.HasValue && lng.HasValue)



            {



                var accText = accuracy.HasValue ? $" ±{accuracy.Value:F1}m" : "";



                var gpsTag = $"[GPS: {lat.Value.ToString("F6", CultureInfo.InvariantCulture)}, {lng.Value.ToString("F6", CultureInfo.InvariantCulture)}{accText}]";



                if (!baseDetail.Contains("[GPS:"))



                {



                    baseDetail = string.IsNullOrEmpty(baseDetail) ? gpsTag : $"{baseDetail} {gpsTag}";



                }



            }



            return baseDetail;



        }







        private async Task<(string AreaName, string LocationName)> ResolveAreaAndLocationAsync(string? areaStr, string? areaIdStr, string? locStr, string? locIdStr, int companyId)



        {



            var area = (areaStr ?? string.Empty).Trim();



            if (string.IsNullOrEmpty(area) && int.TryParse(areaIdStr, out var aId) && aId > 0)



            {



                var foundArea = await _context.MasterAreas.AsNoTracking().FirstOrDefaultAsync(a => a.Id == aId);



                if (foundArea != null) area = foundArea.NamaArea;



            }



            if (string.IsNullOrEmpty(area)) area = "PIT AREA";







            var lokasi = (locStr ?? string.Empty).Trim();



            if (string.IsNullOrEmpty(lokasi) && int.TryParse(locIdStr, out var lId) && lId > 0)



            {



                var foundLoc = await _context.Benchmarks.AsNoTracking().FirstOrDefaultAsync(b => b.Id == lId);



                if (foundLoc != null) lokasi = foundLoc.NamaBenchmark ?? "LOKASI KERJA";



            }



            if (string.IsNullOrEmpty(lokasi)) lokasi = "FRONT LOADING";







            return (area, lokasi);



        }







        private async Task<(string? PjaName, string? PjaNik, string? PjaDept)> ResolvePjaAsync(string? pjaStr, string? pjaNikStr, string? pjaIdStr, string? deptPjaStr)



        {



            var pja = pjaStr?.Trim();



            var nik = pjaNikStr?.Trim();



            var dept = deptPjaStr?.Trim();







            if (string.IsNullOrEmpty(nik) && int.TryParse(pjaIdStr, out var empId) && empId > 0)



            {



                var emp = await (from k in _context.Karyawans.AsNoTracking()



                                 join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                 join d in _context.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg



                                 from d in dg.DefaultIfEmpty()



                                 where k.IdKaryawan == empId



                                 select new { k.NoNik, p.NamaLengkap, Dept = d != null ? d.NamaDepartemen : "GENERAL" })



                                 .FirstOrDefaultAsync();







                if (emp != null)



                {



                    nik = emp.NoNik;



                    pja ??= emp.NamaLengkap;



                    dept ??= emp.Dept;



                }



            }







            return (pja, nik, dept);



        }







        /// <summary>



        /// POST /api/tran/{name}



        /// Offline-to-online transaction sync endpoint (Hazard, Inspection, P2H, Coaching, etc.)



        /// </summary>



        [HttpPost("tran/{name}")]



        [HttpPost("/tran/{name}")]



        public async Task<IActionResult> SubmitTransaction(string name)



        {



            var sw = Stopwatch.StartNew();



            var targetName = (name ?? string.Empty).ToLowerInvariant().Trim();







            IFormCollection form;



            if (Request.HasFormContentType)



            {



                form = await Request.ReadFormAsync();



            }



            else



            {



                var fields = new Dictionary<string, StringValues>(StringComparer.OrdinalIgnoreCase);



                using var reader = new StreamReader(Request.Body);



                var rawBody = await reader.ReadToEndAsync();



                if (!string.IsNullOrWhiteSpace(rawBody))



                {



                    try



                    {



                        var json = JsonSerializer.Deserialize<Dictionary<string, JsonElement>>(rawBody);



                        if (json != null)



                        {



                            foreach (var kvp in json)



                            {



                                var val = kvp.Value.ValueKind switch



                                {



                                    JsonValueKind.String => kvp.Value.GetString() ?? string.Empty,



                                    JsonValueKind.Null => string.Empty,



                                    _ => kvp.Value.GetRawText().Trim('"')



                                };



                                fields[kvp.Key] = new StringValues(val);



                            }



                        }



                    }



                    catch { }



                }



                form = new FormCollection(fields);



            }







            var userNik = GetCurrentNik(form);

            var userName = GetCurrentName(form);

            var dept = GetCurrentDepartment(form);

            var companyId = GetCurrentCompanyId(form);



            var clientUuid = form["client_uuid"].FirstOrDefault() ?? form["local_id"].FirstOrDefault() ?? form["code"].FirstOrDefault();







            try



            {



                // Parse date & time preserving the original offline inspection timestamp



                var tanggal = DateTime.TryParse(form["tanggal"].FirstOrDefault() ?? form["date"].FirstOrDefault(), out var tgl) 



                    ? tgl.Date 



                    : DateTime.Today;







                var waktuStr = form["waktu"].FirstOrDefault() ?? form["time"].FirstOrDefault() ?? DateTime.Now.ToString("HH:mm:ss");



                var waktu = TimeSpan.TryParse(waktuStr, out var ts) ? ts : DateTime.Now.TimeOfDay;







                // Parse GPS Coordinates



                double? lat = double.TryParse(form["latitude"].FirstOrDefault() ?? form["lat"].FirstOrDefault(), NumberStyles.Any, CultureInfo.InvariantCulture, out var pLat) ? pLat : null;



                double? lng = double.TryParse(form["longitude"].FirstOrDefault() ?? form["lng"].FirstOrDefault() ?? form["long"].FirstOrDefault(), NumberStyles.Any, CultureInfo.InvariantCulture, out var pLng) ? pLng : null;



                double? acc = double.TryParse(form["gps_accuracy"].FirstOrDefault() ?? form["accuracy"].FirstOrDefault(), NumberStyles.Any, CultureInfo.InvariantCulture, out var pAcc) ? pAcc : null;







                var (area, lokasi) = await ResolveAreaAndLocationAsync(



                    form["area"].FirstOrDefault(),



                    form["area_id"].FirstOrDefault(),



                    form["lokasi"].FirstOrDefault(),



                    form["location_id"].FirstOrDefault(),



                    companyId);







                var detilLokasiRaw = form["detil_lokasi"].FirstOrDefault() ?? form["location_detail"].FirstOrDefault();



                var detilLokasi = FormatGpsDetail(detilLokasiRaw, lat, lng, acc);







                // BBS (BEHAVIOR BASED SAFETY)

                if (targetName == "bbs" || targetName == "bbs_observation")

                {

                    var classification = form["classification"].FirstOrDefault() ?? form["klasifikasi"].FirstOrDefault() ?? "Perilaku Aman";

                    var riskLevel = form["risk_level"].FirstOrDefault() ?? form["tingkat_risiko"].FirstOrDefault() ?? "Rendah";

                    var observedPerson = form["observed_person"].FirstOrDefault() ?? form["observed_nama"].FirstOrDefault();

                    var observedNik = form["observed_nik"].FirstOrDefault();

                    var observedDept = form["observed_dept"].FirstOrDefault() ?? form["department"].FirstOrDefault() ?? "LAPANGAN";

                    var observedPosition = form["observed_position"].FirstOrDefault() ?? form["observed_jabatan"].FirstOrDefault() ?? "Karyawan";

                    var workerResp = form["worker_response"].FirstOrDefault() ?? form["respons_pekerja"].FirstOrDefault() ?? "Positif";

                    var coachingNotes = form["coaching_notes"].FirstOrDefault() ?? form["catatan_coaching"].FirstOrDefault() ?? form["keterangan"].FirstOrDefault();

                    var actions = form["immediate_actions"].FirstOrDefault() ?? form["tindakan_dilakukan"].FirstOrDefault();

                    var behaviorsJson = form["behaviors"].FirstOrDefault() ?? form["selected_behaviors_json"].FirstOrDefault();



                    var imageFile = form.Files["image"] ?? form.Files["foto"];

                    string? fotoUrl = null;

                    if (imageFile != null)

                    {

                        fotoUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "bbs", "bbs");

                    }



                    var bbs = new BbsObservation

                    {

                        ObservationNo = $"BBS-{DateTime.Now:yyyyMMddHHmmss}",

                        Tanggal = tanggal,

                        Waktu = waktuStr,

                        ObserverNik = userNik,

                        ObserverNama = userName,

                        ObserverDept = dept,

                        ObserverPerusahaanId = companyId,

                        ObserverPerusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",

                        Area = area,

                        DetilLokasi = detilLokasi,

                        ObservedNik = observedNik,

                        ObservedNama = observedPerson,

                        ObservedJabatan = observedPosition,

                        ObservedDept = observedDept,

                        CategoryName = form["category"].FirstOrDefault() ?? "BBS",

                        TopicName = form["topic"].FirstOrDefault() ?? "Keselamatan Kerja",

                        SelectedBehaviorsJson = behaviorsJson,

                        Klasifikasi = classification,

                        TingkatRisiko = riskLevel,

                        ResponsPekerja = workerResp,

                        TindakanDilakukan = actions,

                        CatatanCoaching = coachingNotes,

                        FotoUrl = fotoUrl,

                        CreatedAt = DateTime.Now

                    };



                    await _context.BbsObservations.AddAsync(bbs);

                    await _context.SaveChangesAsync();

                    return Ok(new { status = true, message = "BBS berhasil disimpan", id = bbs.Id });

                }



                // 1. HAZARD REPORT



                if (targetName == "hazard" || targetName == "hazard_report")



                {



                    var temuan = form["temuan"].FirstOrDefault() ?? form["remark"].FirstOrDefault() ?? form["description"].FirstOrDefault() ?? form["title"].FirstOrDefault() ?? "Temuan Hazard";



                    var kategori = form["kategori_bahaya"].FirstOrDefault() ?? form["category"].FirstOrDefault() ?? "Kondisi Tidak Aman";



                    var jenis = form["jenis_bahaya"].FirstOrDefault();



                    var jenisKetidaksesuaian = form["jenis_ketidaksesuaian"].FirstOrDefault();



                    var tingkatResiko = form["tingkat_resiko"].FirstOrDefault() ?? form["danger_level"].FirstOrDefault() ?? "Medium";



                    var perbaikan = form["perbaikan"].FirstOrDefault() ?? form["repair_remark"].FirstOrDefault();



                    var tindakanPerbaikan = form["tindakan_perbaikan"].FirstOrDefault();



                    var statusTemuan = form["status_temuan"].FirstOrDefault() ?? form["status"].FirstOrDefault() ?? "Open";







                    var (pja, nikPja, deptPja) = await ResolvePjaAsync(



                        form["pja"].FirstOrDefault(),



                        form["nik_pja"].FirstOrDefault(),



                        form["pja_id"].FirstOrDefault(),



                        form["departemen_pja"].FirstOrDefault());







                    // Check for duplicate / idempotency retry from mobile



                    var existingHazard = await _context.HazardReports



                        .FirstOrDefaultAsync(h => !h.IsDeleted && h.Nik == userNik && h.Tanggal == tanggal && h.Area == area && h.Lokasi == lokasi && h.Temuan == temuan);







                    if (existingHazard != null)



                    {



                        sw.Stop();



                        _monitor.RecordTransaction(new TransactionEvent



                        {



                            Type = "Hazard",



                            Source = "Idempotent Retry (Already Synced)",



                            ServerId = existingHazard.Id,



                            Code = $"HZ-{existingHazard.Id}",



                            Nik = userNik,



                            Nama = userName,



                            Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                            Area = area,



                            Lokasi = lokasi,



                            DetilLokasi = detilLokasi,



                            Latitude = lat,



                            Longitude = lng,



                            GpsAccuracy = acc,



                            HasPhoto = !string.IsNullOrEmpty(existingHazard.FotoTemuan),



                            PhotoUrl = existingHazard.FotoTemuan,



                            InspectionDate = tanggal,



                            DurationMs = sw.ElapsedMilliseconds,



                            Status = "Conflict Resolved",



                            Summary = $"Temuan duplikat dicegah: {temuan}"



                        });







                        return Ok(new



                        {



                            status = true,



                            data = new SyncResultDto



                            {



                                Id = existingHazard.Id,



                                Code = $"HZ-{existingHazard.Id}",



                                UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                            }



                        });



                    }







                    // Handle photo uploads



                    var imageFile = form.Files["image"] ?? form.Files["foto_temuan"] ?? form.Files["foto"];



                    var repairFile = form.Files["repair_image"] ?? form.Files["foto_perbaikan"];







                    string? fotoTemuanUrl = null;



                    if (imageFile != null)



                    {



                        fotoTemuanUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "hazard", "hz");



                    }







                    string? fotoPerbaikanUrl = null;



                    if (repairFile != null)



                    {



                        fotoPerbaikanUrl = await _imageUploadService.UploadAndCompressImageAsync(repairFile, "actionplan", "ap");



                    }







                    var hazard = new HazardReport



                    {



                        Tanggal = tanggal,



                        Waktu = waktu,



                        Nama = userName,



                        Nik = userNik,



                        Departemen = dept,



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Temuan = temuan,



                        KategoriBahaya = kategori,



                        JenisBahaya = jenis,



                        JenisKetidaksesuaian = jenisKetidaksesuaian,



                        TingkatResiko = tingkatResiko,



                        Perbaikan = perbaikan,



                        TindakanPerbaikan = tindakanPerbaikan,



                        Pja = pja,



                        NikPja = nikPja,



                        DepartemenPja = deptPja,



                        StatusTemuan = statusTemuan,



                        FotoTemuan = fotoTemuanUrl,



                        PerusahaanId = companyId,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.HazardReports.Add(hazard);



                    await _context.SaveChangesAsync();







                    // If status Open, auto-create ActionPlan matching MBS_SAP web flow



                    if (string.Equals(statusTemuan, "Open", StringComparison.OrdinalIgnoreCase))



                    {



                        var actionPlan = new ActionPlan



                        {



                            Tanggal = tanggal,



                            Waktu = waktu,



                            Nama = userName,



                            Nik = userNik,



                            Departemen = dept,



                            Area = area,



                            Lokasi = lokasi,



                            DetilLokasi = detilLokasi,



                            ItemSap = $"hazard:{hazard.Id}",



                            KategoriTemuan = kategori,



                            DetilTemuan = temuan,



                            Status = "Open",



                            Pja = pja,



                            NikPja = nikPja,



                            DepartemenPja = deptPja,



                            PerusahaanId = companyId,



                            FotoTemuan = fotoTemuanUrl,



                            CreatedAt = DateTime.Now,



                            IsDeleted = false



                        };



                        _context.ActionPlans.Add(actionPlan);



                        await _context.SaveChangesAsync();



                    }







                    // Route notification to assigned PJA



                    if (!string.IsNullOrWhiteSpace(nikPja))



                    {



                        _context.Notifications.Add(new Notification



                        {



                            RecipientNik = nikPja.Trim(),



                            Title = "Penugasan Temuan Hazard",



                            Message = $"{userName} telah menetapkan Anda sebagai PJA untuk temuan hazard di {area} - {lokasi}.",



                            Url = $"/Hazard/Detail/{hazard.Id}",



                            NotifType = "hazard_new",



                            CreatedAt = DateTime.Now



                        });



                        await _context.SaveChangesAsync();



                    }







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "Hazard",



                        Source = "Offline Outbox Sync",



                        ServerId = hazard.Id,



                        Code = $"HZ-{hazard.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoTemuanUrl),



                        PhotoUrl = fotoTemuanUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{kategori}] {temuan}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = hazard.Id,



                            Code = $"HZ-{hazard.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 2. INSPECTION & SIMAMA



                if (targetName == "inspection" || targetName == "inspeksi" || targetName == "inspectionweekly" || targetName == "simama")



                {



                    if (targetName == "simama" && tanggal < DateTime.Today)



                    {



                        return BadRequest(new { status = false, message = "Tanggal SiMaMa tidak boleh backdate (kurang dari hari ini)." });



                    }







                    var defaultJenis = targetName == "simama" ? "Sidak Malam Management (SiMaMa)" : "Inspeksi K3 Lapangan";



                    var jenisInspeksi = form["jenis_inspeksi"].FirstOrDefault() ?? form["category"].FirstOrDefault() ?? form["title"].FirstOrDefault() ?? defaultJenis;



                    var catatan = form["catatan"].FirstOrDefault() ?? form["remark"].FirstOrDefault();







                    var (pja, nikPja, deptPja) = await ResolvePjaAsync(



                        form["pja"].FirstOrDefault(),



                        form["nik_pja"].FirstOrDefault(),



                        form["pja_id"].FirstOrDefault(),



                        form["departemen_pja"].FirstOrDefault());







                    var imageFile = form.Files["image"] ?? form.Files["foto"];



                    string? fotoUrl = null;



                    if (imageFile != null)



                    {



                        fotoUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "inspection", "insp");



                    }







                    var inspection = new Inspection



                    {



                        Tanggal = tanggal,



                        Waktu = waktu,



                        Nama = userName,



                        Nik = userNik,



                        Departemen = dept,



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        JenisInspeksi = jenisInspeksi,



                        Pja = pja,



                        NikPja = nikPja,



                        DepartemenPja = deptPja,



                        Catatan = catatan,



                        LampiranJson = fotoUrl,



                        PerusahaanId = companyId,



                        Q1_1 = int.TryParse(form["q1_1"], out var q11) ? q11 : 1,



                        Q1_2 = int.TryParse(form["q1_2"], out var q12) ? q12 : 1,



                        Q1_3 = int.TryParse(form["q1_3"], out var q13) ? q13 : 1,



                        Q2_1 = int.TryParse(form["q2_1"], out var q21) ? q21 : 1,



                        Q2_2 = int.TryParse(form["q2_2"], out var q22) ? q22 : 1,



                        Q2_3 = int.TryParse(form["q2_3"], out var q23) ? q23 : 1,



                        Q3_1 = int.TryParse(form["q3_1"], out var q31) ? q31 : 1,



                        Q3_2 = int.TryParse(form["q3_2"], out var q32) ? q32 : 1,



                        Q3_3 = int.TryParse(form["q3_3"], out var q33) ? q33 : 1,



                        Q4_1 = int.TryParse(form["q4_1"], out var q41) ? q41 : 1,



                        Q4_2 = int.TryParse(form["q4_2"], out var q42) ? q42 : 1,



                        Q4_3 = int.TryParse(form["q4_3"], out var q43) ? q43 : 1,



                        Q5_1 = int.TryParse(form["q5_1"], out var q51) ? q51 : 1,



                        Q5_2 = int.TryParse(form["q5_2"], out var q52) ? q52 : 1,



                        Q5_3 = int.TryParse(form["q5_3"], out var q53) ? q53 : 1,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.Inspections.Add(inspection);



                    await _context.SaveChangesAsync();







                    // Route notification to assigned PJA



                    if (!string.IsNullOrWhiteSpace(nikPja))



                    {



                        _context.Notifications.Add(new Notification



                        {



                            RecipientNik = nikPja.Trim(),



                            Title = "Penugasan PJA Temuan Inspeksi",



                            Message = $"{userName} telah menetapkan Anda sebagai PJA untuk temuan Inspeksi ({jenisInspeksi}) di {area} - {lokasi}.",



                            Url = $"/Inspection/Detail/{inspection.Id}",



                            NotifType = "inspection_assigned",



                            Category = "inspection",



                            SenderName = userName,



                            Priority = "urgent",



                            ActionText = "Lihat Inspeksi",



                            IsRead = false,



                            IsActioned = false,



                            CreatedAt = DateTime.Now



                        });



                        await _context.SaveChangesAsync();



                    }







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "Inspection",



                        Source = "Offline Outbox Sync",



                        ServerId = inspection.Id,



                        Code = $"INSP-{inspection.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoUrl),



                        PhotoUrl = fotoUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{jenisInspeksi}] Catatan: {catatan ?? "Pemeriksaan Selesai"}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = inspection.Id,



                            Code = $"INSP-{inspection.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 3. P2H ALAT / KENDARAAN



                if (targetName == "p2h")



                {



                    if (tanggal < DateTime.Today)



                    {



                        return BadRequest(new { status = false, message = "Tanggal P2H tidak boleh backdate (kurang dari hari ini)." });



                    }







                    var jenisKendaraan = form["jenis_kendaraan"].FirstOrDefault() ?? form["unit"].FirstOrDefault() ?? "LV";



                    var noLambung = form["no_lambung"].FirstOrDefault() ?? "LV-001";



                    var merek = form["merek"].FirstOrDefault() ?? form["brand"].FirstOrDefault() ?? "Toyota";



                    var kmStr = form["kilometer"].FirstOrDefault() ?? form["km"].FirstOrDefault() ?? form["hm"].FirstOrDefault() ?? "0";



                    double.TryParse(kmStr, NumberStyles.Any, CultureInfo.InvariantCulture, out var kmVal);



                    var simper = form["simper_kimper"].FirstOrDefault() ?? (form["simper"].FirstOrDefault() == "1" ? "YA" : "TIDAK");







                    noLambung = noLambung.Trim().ToUpper();







                    // Manage Vehicle Master



                    var existingVeh = await _context.P2hVehicles



                        .FirstOrDefaultAsync(v => v.NoLambung.ToLower() == noLambung.ToLower() && !v.IsDeleted);



                    if (existingVeh == null)



                    {



                        existingVeh = new P2hVehicle



                        {



                            NoLambung = noLambung,



                            JenisKendaraan = jenisKendaraan,



                            Merek = merek,



                            CreatedAt = DateTime.Now



                        };



                        _context.P2hVehicles.Add(existingVeh);



                        await _context.SaveChangesAsync();



                    }







                    var fotoSpeedo = form.Files["foto_speedometer"] ?? form.Files["image"];



                    string? fotoSpeedoUrl = null;



                    if (fotoSpeedo != null)



                    {



                        fotoSpeedoUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoSpeedo, "p2h", "speedo");



                    }







                    var golAJson = form["gol_a_json"].FirstOrDefault();



                    var golBJson = form["gol_b_json"].FirstOrDefault();



                    var golCJson = form["gol_c_json"].FirstOrDefault();







                    // Upload defect photos if files are attached



                    golAJson = await ProcessSyncGroupPhotosAsync("golA", golAJson, form);



                    golBJson = await ProcessSyncGroupPhotosAsync("golB", golBJson, form);



                    golCJson = await ProcessSyncGroupPhotosAsync("golC", golCJson, form);







                    var p2h = new P2hReport



                    {



                        Tanggal = tanggal,



                        Waktu = waktu,



                        Nama = userName,



                        Nik = userNik,



                        JenisKendaraan = jenisKendaraan,



                        NoLambung = noLambung,



                        Merek = merek,



                        Kilometer = kmVal,



                        SimperKimper = simper,



                        FotoSpeedometer = fotoSpeedoUrl,



                        GolA_Json = golAJson,



                        GolB_Json = golBJson,



                        GolC_Json = golCJson,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.P2hReports.Add(p2h);



                    await _context.SaveChangesAsync();







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "P2H",



                        Source = "Offline Outbox Sync",



                        ServerId = p2h.Id,



                        Code = $"P2H-{p2h.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoSpeedoUrl),



                        PhotoUrl = fotoSpeedoUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{noLambung}] {jenisKendaraan} - KM: {kmVal:N0}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = p2h.Id,



                            Code = $"P2H-{p2h.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 4. OBSERVATION



                if (targetName == "observation")



                {



                    var kegiatan = form["kegiatan_yang_diamati"].FirstOrDefault() ?? form["activity"].FirstOrDefault() ?? "Observasi Prosedur Kerja";



                    var deptDiamati = form["departemen_yang_diamati"].FirstOrDefault() ?? "OPERASI";



                    var perusahaanDiamati = form["perusahaan_yang_diamati"].FirstOrDefault();



                    var dokumenPendukung = form["dokumen_pendukung"].FirstOrDefault();



                    var perusahaanDiamatiId = int.TryParse(form["perusahaan_id"].FirstOrDefault(), out var observedCompanyId)



                        ? observedCompanyId



                        : companyId;



                    var resikoKritis = form["resiko_kritis"].FirstOrDefault();



                    var tingkatResiko = form["tingkat_resiko"].FirstOrDefault() ?? "Medium";



                    var perihal = form["perihal_yang_diamati"].FirstOrDefault() ?? form["subject"].FirstOrDefault() ?? "Kepatuhan SOP";



                    var hasil = form["hasil_observasi"].FirstOrDefault() ?? "Sesuai Prosedur";



                    var keterangan = form["keterangan"].FirstOrDefault() ?? form["remark"].FirstOrDefault();







                    var imageFile = form.Files["image"] ?? form.Files["foto"];



                    string? fotoUrl = null;



                    if (imageFile != null)



                    {



                        fotoUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "observation", "obs");



                    }







                    var obs = new Observation



                    {



                        Date = tanggal,



                        Nama = userName,



                        Nik = userNik,



                        Departemen = dept,



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        KegiatanYangDiamati = kegiatan,



                        DepartemenYangDiamati = deptDiamati,



                        ResikoKritis = resikoKritis,



                        TingkatResiko = tingkatResiko,



                        PerihalYangDiamati = perihal,



                        HasilObservasi = hasil,



                        Keterangan = keterangan,



                        FotoUrl = fotoUrl,



                        PerusahaanId = perusahaanDiamatiId,



                        PerusahaanYangDiamati = perusahaanDiamati,



                        DokumenPendukung = dokumenPendukung,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.Observations.Add(obs);



                    await _context.SaveChangesAsync();







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "Observation",



                        Source = "Offline Outbox Sync",



                        ServerId = obs.Id,



                        Code = $"OBS-{obs.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoUrl),



                        PhotoUrl = fotoUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{kegiatan}] Hasil: {hasil}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = obs.Id,



                            Code = $"OBS-{obs.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 5. COACHING



                if (targetName == "coaching")



                {



                    var tema = form["tema"].FirstOrDefault() ?? form["purpose"].FirstOrDefault() ?? "Safety Coaching";



                    var feedback = form["feedback"].FirstOrDefault();



                    var komitmen = form["komitmen"].FirstOrDefault();







                    var imageFile = form.Files["image"] ?? form.Files["foto"];



                    string? fotoUrl = null;



                    if (imageFile != null)



                    {



                        fotoUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "coaching", "coach");



                    }







                    var coaching = new Coaching



                    {



                        Tanggal = tanggal,



                        Waktu = waktu,



                        Nama = userName,



                        Nik = userNik,



                        Departemen = dept,



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Tema = tema,



                        Feedback = feedback,



                        Komitmen = komitmen,



                        Foto = fotoUrl,



                        PerusahaanId = companyId,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.Coachings.Add(coaching);



                    await _context.SaveChangesAsync();







                    var participantsJson = form["participants_json"].FirstOrDefault() ?? form["trainees_json"].FirstOrDefault() ?? form["details_json"].FirstOrDefault();



                    if (!string.IsNullOrEmpty(participantsJson))



                    {



                        try



                        {



                            using var doc = JsonDocument.Parse(participantsJson);



                            if (doc.RootElement.ValueKind == JsonValueKind.Array)



                            {



                                foreach (var elem in doc.RootElement.EnumerateArray())



                                {



                                    string pNik = string.Empty;



                                    string pNama = string.Empty;



                                    if (elem.ValueKind == JsonValueKind.Object)



                                    {



                                        if (elem.TryGetProperty("no_nik", out var p1) || elem.TryGetProperty("nik", out p1))



                                            pNik = p1.GetString() ?? string.Empty;



                                        if (elem.TryGetProperty("nama_lengkap", out var p2) || elem.TryGetProperty("nama", out p2) || elem.TryGetProperty("name", out p2))



                                            pNama = p2.GetString() ?? string.Empty;



                                    }



                                    else if (elem.ValueKind == JsonValueKind.String)



                                    {



                                        var str = elem.GetString() ?? string.Empty;



                                        var parts = str.Split('-', 2);



                                        pNik = parts[0].Trim();



                                        pNama = parts.Length > 1 ? parts[1].Trim() : pNik;



                                    }







                                    if (!string.IsNullOrWhiteSpace(pNik) || !string.IsNullOrWhiteSpace(pNama))



                                    {



                                        _context.CoachingParticipants.Add(new CoachingParticipant



                                        {



                                            CoachingId = coaching.Id,



                                            Nik = string.IsNullOrWhiteSpace(pNik) ? "NON-NIK" : pNik,



                                            Nama = string.IsNullOrWhiteSpace(pNama) ? pNik : pNama



                                        });



                                    }



                                }



                                await _context.SaveChangesAsync();



                            }



                        }



                        catch



                        {



                            // ignore malformed participants JSON



                        }



                    }







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "Coaching",



                        Source = "Offline Outbox Sync",



                        ServerId = coaching.Id,



                        Code = $"COACH-{coaching.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoUrl),



                        PhotoUrl = fotoUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{tema}] Feedback: {feedback}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = coaching.Id,



                            Code = $"COACH-{coaching.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 6. SAFETY TALK



                if (targetName == "safety" || targetName == "safety_talk")



                {



                    var judul = form["judul"].FirstOrDefault() ?? form["title"].FirstOrDefault() ?? "Safety Talk Rutin";



                    var keterangan = form["keterangan"].FirstOrDefault() ?? form["remark"].FirstOrDefault();







                    var fotoDiri = form.Files["foto_diri"] ?? form.Files["image"];



                    var fotoKegiatan = form.Files["foto_kegiatan"] ?? form.Files["repair_image"];







                    string? fotoDiriUrl = null;



                    if (fotoDiri != null)



                    {



                        fotoDiriUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoDiri, "safetytalk", "std");



                    }







                    string? fotoKegiatanUrl = null;



                    if (fotoKegiatan != null)



                    {



                        fotoKegiatanUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoKegiatan, "safetytalk", "stk");



                    }







                    var st = new SafetyTalk



                    {



                        Tanggal = tanggal,



                        Waktu = waktu,



                        Nama = userName,



                        Nik = userNik,



                        Departemen = dept,



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Judul = judul,



                        Keterangan = keterangan,



                        FotoDiri = fotoDiriUrl,



                        FotoKegiatan = fotoKegiatanUrl,



                        PerusahaanId = companyId,



                        IsDeleted = false,



                        CreatedAt = DateTime.Now



                    };







                    _context.SafetyTalks.Add(st);



                    await _context.SaveChangesAsync();







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "SafetyTalk",



                        Source = "Offline Outbox Sync",



                        ServerId = st.Id,



                        Code = $"ST-{st.Id}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoDiriUrl) || !string.IsNullOrEmpty(fotoKegiatanUrl),



                        PhotoUrl = fotoKegiatanUrl ?? fotoDiriUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"Judul: {judul}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = st.Id,



                            Code = $"ST-{st.Id}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                // 7. P5M (Fit to Work & Kelayakan Kerja)



                if (targetName == "p5m")



                {



                    if (tanggal < DateTime.Today)



                    {



                        return BadRequest(new { status = false, message = "Tanggal P5M tidak boleh backdate (kurang dari hari ini)." });



                    }







                    var topik = form["topik"].FirstOrDefault() ?? form["topic_id"].FirstOrDefault() ?? "K3 Operasional";



                    var judul = form["judul"].FirstOrDefault() ?? form["title"].FirstOrDefault() ?? "P5M Awal Shift - Siap Bekerja";



                    var keterangan = form["keterangan"].FirstOrDefault() ?? form["remark"].FirstOrDefault();



                    var catatan = form["catatan"].FirstOrDefault() ?? keterangan;







                    var fotoKegiatan = form.Files["foto_kegiatan"] ?? form.Files["image"];



                    string? fotoKegiatanUrl = null;



                    if (fotoKegiatan != null)



                    {



                        fotoKegiatanUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoKegiatan, "p5m", "p5m");



                    }







                    // Parse Fit to Work questions & answers if provided



                    var questionsJson = form["questions_json"].FirstOrDefault();



                    var answersJson = form["answers_json"].FirstOrDefault();



                    List<string>? questionsList = null;



                    List<string>? answersList = null;







                    if (!string.IsNullOrEmpty(questionsJson))



                    {



                        try { questionsList = JsonSerializer.Deserialize<List<string>>(questionsJson); } catch {}



                    }



                    if (!string.IsNullOrEmpty(answersJson))



                    {



                        try { answersList = JsonSerializer.Deserialize<List<string>>(answersJson); } catch {}



                    }







                    // Also check list_pertanyaan / jawaban semicolon separated
                    if (questionsList == null || questionsList.Count == 0)
                    {
                        var listPertanyaanStr = form["list_pertanyaan"].FirstOrDefault();
                        var jawabanStr = form["jawaban"].FirstOrDefault();
                        if (!string.IsNullOrWhiteSpace(listPertanyaanStr))
                        {
                            questionsList = listPertanyaanStr.Split(';').Where(x => !string.IsNullOrWhiteSpace(x)).ToList();
                            if (!string.IsNullOrWhiteSpace(jawabanStr))
                            {
                                answersList = jawabanStr.Split(';').ToList();
                            }
                        }
                    }

                    // Also check form indexed keys (e.g. questions[0], answers[0])



                    if (questionsList == null || questionsList.Count == 0)



                    {



                        var qKeys = form.Keys.Where(k => k.StartsWith("questions[", StringComparison.OrdinalIgnoreCase)).OrderBy(k => k).ToList();



                        if (qKeys.Count > 0)



                        {



                            questionsList = qKeys.Select(k => form[k].FirstOrDefault() ?? "").ToList();



                            var aKeys = form.Keys.Where(k => k.StartsWith("answers[", StringComparison.OrdinalIgnoreCase)).OrderBy(k => k).ToList();



                            answersList = aKeys.Select(k => form[k].FirstOrDefault() ?? "No").ToList();



                        }



                    }







                    int primaryId = 0;



                    bool hasUnfit = false;







                    var isPekerjaLapanganStr = form["is_pekerja_lapangan"].FirstOrDefault();
                    bool isPekerjaLapangan = isPekerjaLapanganStr == "1" || isPekerjaLapanganStr?.Equals("true", StringComparison.OrdinalIgnoreCase) == true;
                    var fatigueJson = form["fatigue_json"].FirstOrDefault();
                    var pjaNik = form["pja_nik"].FirstOrDefault()?.Trim();
                    var pjaNama = form["pja_nama"].FirstOrDefault()?.Trim();
                    var pjaIdStr = form["pja_id"].FirstOrDefault();
                    int? pjaId = int.TryParse(pjaIdStr, out var pid) ? pid : null;
                    var pjaDept = form["pja_departemen"].FirstOrDefault()?.Trim();
                    var atasanNik = form["atasan_nik"].FirstOrDefault()?.Trim();
                    var atasanNama = form["atasan_nama"].FirstOrDefault()?.Trim();

                    // Jika atasan_nik belum diisi, otomatis ambil dari roster user (NikPengawas)
                    if (string.IsNullOrWhiteSpace(atasanNik) && !string.IsNullOrWhiteSpace(userNik))
                    {
                        try
                        {
                            var latestRoster = await _context.Rosters
                                .Where(r => r.Nik == userNik)
                                .OrderByDescending(r => r.CreatedAt)
                                .FirstOrDefaultAsync();
                            if (latestRoster != null && !string.IsNullOrWhiteSpace(latestRoster.NikPengawas))
                            {
                                atasanNik = latestRoster.NikPengawas.Trim();
                                atasanNama = latestRoster.NamaPengawas?.Trim();
                            }
                        }
                        catch {}
                    }

                    // Jika pja_nik belum diisi, otomatis lookup PJA berdasarkan Area Utama di tbl_r_area_pja
                    if (string.IsNullOrWhiteSpace(pjaNik) && !string.IsNullOrWhiteSpace(area))
                    {
                        try
                        {
                            var areaPja = await _context.AreaPjaRelations
                                .Where(a => a.NamaArea == area)
                                .OrderByDescending(a => a.IsPicUtama)
                                .FirstOrDefaultAsync();
                            if (areaPja != null && !string.IsNullOrWhiteSpace(areaPja.NikPja))
                            {
                                pjaNik = areaPja.NikPja.Trim();
                                pjaNama = areaPja.NamaPja?.Trim();
                                pjaDept = areaPja.DepartemenPja?.Trim();
                            }
                        }
                        catch {}
                    }

                    try
                    {
                        await _context.Database.ExecuteSqlRawAsync(@"
                            IF NOT EXISTS (SELECT * FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'tbl_t_p5m' AND COLUMN_NAME = 'is_pekerja_lapangan')
                                ALTER TABLE [tbl_t_p5m] ADD [is_pekerja_lapangan] BIT NULL;
                            IF NOT EXISTS (SELECT * FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'tbl_t_p5m' AND COLUMN_NAME = 'fatigue_json')
                                ALTER TABLE [tbl_t_p5m] ADD [fatigue_json] NVARCHAR(MAX) NULL;
                            IF NOT EXISTS (SELECT * FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'tbl_t_p5m' AND COLUMN_NAME = 'pja_nik')
                                ALTER TABLE [tbl_t_p5m] ADD [pja_nik] VARCHAR(50) NULL, [pja_nama] NVARCHAR(150) NULL, [pja_id] INT NULL, [pja_departemen] NVARCHAR(100) NULL;
                            IF NOT EXISTS (SELECT * FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'tbl_t_p5m' AND COLUMN_NAME = 'atasan_nik')
                                ALTER TABLE [tbl_t_p5m] ADD [atasan_nik] VARCHAR(50) NULL, [atasan_nama] NVARCHAR(150) NULL;
                        ");
                    }
                    catch {}

                    if (questionsList != null && questionsList.Count > 0)
                    {
                        var distinctQuestions = new List<(string Question, string Answer)>();
                        var seenQ = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        for (int i = 0; i < questionsList.Count; i++)
                        {
                            var q = questionsList[i]?.Trim() ?? "";
                            if (string.IsNullOrWhiteSpace(q)) continue;
                            var a = (answersList != null && i < answersList.Count) ? (answersList[i]?.Trim() ?? "No") : "No";
                            if (seenQ.Add(q))
                            {
                                distinctQuestions.Add((q, a));
                            }
                        }

                        // Cegah duplikasi data jika terjadi double-sync / re-sync untuk NIK, tanggal, dan waktu yang sama
                        try
                        {
                            var existingP5m = await _context.P5ms
                                .Where(p => !p.IsDeleted && p.Nik == userNik && p.Tanggal == tanggal && p.Waktu == waktu)
                                .ToListAsync();
                            if (existingP5m.Count > 0)
                            {
                                _context.P5ms.RemoveRange(existingP5m);
                                await _context.SaveChangesAsync();
                            }
                        }
                        catch {}

                        for (int i = 0; i < distinctQuestions.Count; i++)
                        {
                            var (q, a) = distinctQuestions[i];

                            if (a.Equals("No", StringComparison.OrdinalIgnoreCase) || a.Equals("Tidak", StringComparison.OrdinalIgnoreCase) || a == "0")
                            {
                                if (i < 4 || q.Contains("cukup tidur") || q.Contains("sehat") || q.Contains("bebas dari masalah") || q.Contains("APD"))
                                {
                                    hasUnfit = true;
                                }
                            }

                            var p5mRecord = new P5m
                            {
                                FotoKegiatan = fotoKegiatanUrl,
                                Tanggal = tanggal,
                                Waktu = waktu,
                                Nama = userName,
                                Nik = userNik,
                                Departemen = dept,
                                Area = area,
                                Lokasi = lokasi,
                                DetilLokasi = detilLokasi,
                                Topik = topik,
                                Judul = judul,
                                Keterangan = keterangan,
                                ListPertanyaan = q,
                                Jawaban = a,
                                Catatan = catatan,
                                PerusahaanId = companyId,
                                IsPekerjaLapangan = isPekerjaLapangan,
                                FatigueJson = fatigueJson,
                                PjaNik = pjaNik,
                                PjaNama = pjaNama,
                                PjaId = pjaId,
                                PjaDepartemen = pjaDept,
                                AtasanNik = atasanNik,
                                AtasanNama = atasanNama,
                                IsDeleted = false,
                                CreatedAt = DateTime.Now
                            };

                            _context.P5ms.Add(p5mRecord);
                            await _context.SaveChangesAsync();
                            if (i == 0) primaryId = p5mRecord.Id;
                        }
                    }

                    else

                    {

                        var p5m = new P5m

                        {

                            Tanggal = tanggal,

                            Waktu = waktu,

                            Nama = userName,

                            Nik = userNik,

                            Departemen = dept,

                            Area = area,

                            Lokasi = lokasi,

                            DetilLokasi = detilLokasi,

                            Topik = topik,

                            Judul = judul,

                            Keterangan = keterangan,

                            FotoKegiatan = fotoKegiatanUrl,

                            ListPertanyaan = "Fit to Work",

                            Jawaban = "Yes",

                            Catatan = catatan,

                            PerusahaanId = companyId,

                            IsPekerjaLapangan = isPekerjaLapangan,

                            FatigueJson = fatigueJson,

                            PjaNik = pjaNik,

                            PjaNama = pjaNama,

                            PjaId = pjaId,

                            PjaDepartemen = pjaDept,

                            AtasanNik = atasanNik,

                            AtasanNama = atasanNama,

                            IsDeleted = false,

                            CreatedAt = DateTime.Now

                        };



                        _context.P5ms.Add(p5m);

                        await _context.SaveChangesAsync();

                        primaryId = p5m.Id;

                    }



                    // Evaluasi Deviasi Kesiapan Kerja & Evaluasi Fatigue untuk Notifikasi PJA / ATASAN
                    bool isSleepDeficit = false;
                    bool isDisturbedSleep = false;
                    string durasiTidur = "";

                    if (!string.IsNullOrWhiteSpace(fatigueJson))
                    {
                        try
                        {
                            using var doc = System.Text.Json.JsonDocument.Parse(fatigueJson);
                            if (doc.RootElement.TryGetProperty("durasi_tidur_24h", out var dEl))
                            {
                                durasiTidur = dEl.GetString() ?? "";
                                if (durasiTidur.Contains("< 4") || durasiTidur.StartsWith("4 Jam") || durasiTidur.StartsWith("5 Jam") || durasiTidur.Contains("< 5") || durasiTidur.Contains("< 6"))
                                {
                                    isSleepDeficit = true;
                                }
                            }
                            if (doc.RootElement.TryGetProperty("sering_terbangun", out var sEl))
                            {
                                if (sEl.ValueKind == System.Text.Json.JsonValueKind.True ||
                                    sEl.GetString()?.Equals("true", StringComparison.OrdinalIgnoreCase) == true ||
                                    sEl.GetString()?.Equals("Ya", StringComparison.OrdinalIgnoreCase) == true)
                                {
                                    isDisturbedSleep = true;
                                }
                            }
                        }
                        catch { }
                    }

                    // Periksa juga dari answersList untuk pertanyaan fatigue
                    if (questionsList != null && answersList != null)
                    {
                        for (int qi = 0; qi < questionsList.Count && qi < answersList.Count; qi++)
                        {
                            var qText = questionsList[qi].ToLowerInvariant();
                            var aVal = answersList[qi].Trim();
                            if (qText.Contains("24 jam") && (aVal.Contains("< 4") || aVal.StartsWith("4 Jam") || aVal.StartsWith("5 Jam") || aVal.Contains("< 5") || aVal.Contains("< 6")))
                            {
                                isSleepDeficit = true;
                                if (string.IsNullOrWhiteSpace(durasiTidur)) durasiTidur = aVal;
                            }
                            if (qText.Contains("sering terbangun") && (aVal.Equals("Ya", StringComparison.OrdinalIgnoreCase) || aVal.Equals("true", StringComparison.OrdinalIgnoreCase)))
                            {
                                isDisturbedSleep = true;
                            }
                        }
                    }

                    // Kirim notifikasi deviasi kesiapan kerja / fatigue ke PJA dan ATASAN karyawan bersangkutan
                    if (hasUnfit || isSleepDeficit || isDisturbedSleep)
                    {
                        var devReasons = new List<string>();
                        if (isSleepDeficit) devReasons.Add($"durasi tidur 24 jam kurang dari standar K3 (< 6 jam: {durasiTidur})");
                        if (hasUnfit) devReasons.Add("kondisi fisik/mental belum siap bekerja (UNFIT)");
                        if (isDisturbedSleep) devReasons.Add("kualitas tidur terganggu (sering terbangun)");

                        string reasonCombined = string.Join("; ", devReasons);
                        string empName = !string.IsNullOrWhiteSpace(userName) ? userName : "Karyawan";
                        string empNik = !string.IsNullOrWhiteSpace(userNik) ? userNik : "-";
                        string empDept = !string.IsNullOrWhiteSpace(pjaDept) ? pjaDept : (!string.IsNullOrWhiteSpace(dept) ? dept : "Operasional");

                        // Kumpulkan penerima: PJA dan ATASAN langsung
                        var recipients = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        if (!string.IsNullOrWhiteSpace(pjaNik)) recipients.Add(pjaNik.Trim());
                        if (!string.IsNullOrWhiteSpace(atasanNik)) recipients.Add(atasanNik.Trim());

                        // Jika belum ada PJA atau Atasan, cari pengawas di departemen yang sama
                        if (recipients.Count == 0 && !string.IsNullOrWhiteSpace(empDept))
                        {
                            try
                            {
                                var deptPjas = await _context.AreaPjaRelations
                                    .Where(a => a.DepartemenPja == empDept)
                                    .Select(a => a.NikPja)
                                    .Distinct()
                                    .Take(3)
                                    .ToListAsync();
                                foreach (var dp in deptPjas)
                                {
                                    if (!string.IsNullOrWhiteSpace(dp)) recipients.Add(dp.Trim());
                                }
                            }
                            catch { }
                        }

                        var payloadObj = new
                        {
                            p5mId = primaryId,
                            nik = empNik,
                            nama = empName,
                            departemen = empDept,
                            area = area,
                            lokasi = lokasi,
                            durasiTidur = durasiTidur,
                            isSleepDeficit = isSleepDeficit,
                            isDisturbedSleep = isDisturbedSleep,
                            hasUnfit = hasUnfit,
                            isPekerjaLapangan = isPekerjaLapangan,
                            fatigueJson = fatigueJson
                        };
                        string payloadJson = System.Text.Json.JsonSerializer.Serialize(payloadObj);

                        foreach (var recNik in recipients)
                        {
                            try
                            {
                                _context.Notifications.Add(new Notification
                                {
                                    RecipientNik = recNik,
                                    Title = $"⚠️ Deviasi Kesiapan Kerja: {empName} Tidak Siap Bekerja",
                                    Message = $"Peringatan K3: Karyawan an. {empName} ({empNik}) dari departemen {empDept} di area {area} melaporkan deviasi: {reasonCombined}. Segera verifikasi & tindaklanjuti kondisi pekerja sebelum memulai aktivitas kerja.",
                                    Url = "/P5m/Index",
                                    NotifType = "p5m_deviation",
                                    Category = "urgent",
                                    Priority = "high",
                                    SenderName = empName,
                                    Payload = payloadJson,
                                    IsRead = false,
                                    IsActioned = false,
                                    CreatedAt = DateTime.Now
                                });
                            }
                            catch { }
                        }
                        try { await _context.SaveChangesAsync(); } catch { }
                    }







                    sw.Stop();



                    _monitor.RecordTransaction(new TransactionEvent



                    {



                        Type = "P5M",



                        Source = "Offline Outbox Sync",



                        ServerId = primaryId,



                        Code = $"P5M-{primaryId}",



                        Nik = userNik,



                        Nama = userName,



                        Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                        Area = area,



                        Lokasi = lokasi,



                        DetilLokasi = detilLokasi,



                        Latitude = lat,



                        Longitude = lng,



                        GpsAccuracy = acc,



                        HasPhoto = !string.IsNullOrEmpty(fotoKegiatanUrl),



                        PhotoUrl = fotoKegiatanUrl,



                        InspectionDate = tanggal,



                        DurationMs = sw.ElapsedMilliseconds,



                        Status = "Success",



                        Summary = $"[{topik}] {judul} - {(hasUnfit ? "UNFIT" : "FIT TO WORK")}"



                    });







                    return Ok(new



                    {



                        status = true,



                        data = new SyncResultDto



                        {



                            Id = primaryId,



                            Code = $"P5M-{primaryId}",



                            UpdatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                        }



                    });



                }







                return BadRequest(new { message = $"Tipe transaksi '{name}' tidak dikenal." });



            }



            catch (Exception ex)



            {



                sw.Stop();



                _monitor.RecordError(new ErrorEvent



                {



                    Module = "TransactionSync",



                    Endpoint = $"/api/tran/{name}",



                    ClientUuid = clientUuid,



                    UserNik = userNik,



                    ErrorMessage = ex.Message,



                    StackTrace = ex.StackTrace,



                    Severity = "ERROR",



                    PayloadSnippet = $"Area={form["area"]}, Lokasi={form["lokasi"]}, Lat={form["latitude"]}, Lng={form["longitude"]}",



                    SuggestedFix = "Pastikan format tanggal, lokasi, dan koneksi database SQL Server DB_SAP stabil."



                });







                return StatusCode(500, new



                {



                    message = "Gagal memproses sinkronisasi data transaksi.",



                    detail = ex.Message



                });



            }



        }







        /// <summary>



        /// GET /api/tran/{name}?limit=10000



        /// Downloads transactions scoped by user and company hierarchy.



        /// </summary>



        [HttpGet("tran/{name}")]

        [HttpGet("/tran/{name}")]

        public async Task<IActionResult> GetTransactions(string name, [FromQuery] int limit = 50)

        {

            var targetName = (name ?? string.Empty).ToLowerInvariant().Trim();

            var userNik = GetCurrentNik();

            var nikQuery = Request.Query["nik"].FirstOrDefault()?.Trim();

            var targetNik = !string.IsNullOrEmpty(nikQuery) && nikQuery != "0000" ? nikQuery : userNik;

            var scope = Request.Query["scope"].FirstOrDefault()?.ToLowerInvariant()?.Trim();

            bool isPersonalOnly = !string.IsNullOrEmpty(targetNik) && targetNik != "0000" && scope != "all" && scope != "company";



            // Allow larger limit for personal history queries across 3 periods (default 300 if personal)

            int effectiveLimit = limit;

            if (isPersonalOnly && limit <= 50) effectiveLimit = 300;

            if (effectiveLimit > 2500) effectiveLimit = 2500;



            var companyId = GetCurrentCompanyId();

            var allowedCompanyIds = await _companyHierarchyService.GetAccessibleCompanyIdsAsync(companyId);







            if (targetName == "hazard")

            {

                var query = _context.HazardReports

                    .AsNoTracking()

                    .Where(h => !h.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(h => h.Nik == targetNik || h.NikPja == targetNik);

                }

                else

                {

                    query = query.Where(h => h.Nik == userNik || h.NikPja == userNik || (h.PerusahaanId.HasValue && allowedCompanyIds.Contains(h.PerusahaanId.Value)));

                }



                query = query

                    .OrderByDescending(h => h.CreatedAt)

                    .Take(effectiveLimit);







                var list = await query.ToListAsync();







                var niks = list.SelectMany(h => new[] { h.Nik, h.NikPja })



                    .Where(n => !string.IsNullOrEmpty(n))



                    .Distinct()



                    .ToList();







                var empList = await (from k in _context.Karyawans.AsNoTracking()



                                    join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                    where niks.Contains(k.NoNik)



                                    select new { k.IdKaryawan, k.NoNik, p.NamaLengkap, k.StatusAktif })



                                    .ToListAsync();







                var empMap = empList



                    .Where(x => !string.IsNullOrEmpty(x.NoNik))



                    .GroupBy(x => x.NoNik)



                    .ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.StatusAktif).First());







                var currentKaryawan = await _context.Karyawans.AsNoTracking().FirstOrDefaultAsync(k => k.NoNik == userNik);



                int currentEmpId = currentKaryawan?.IdKaryawan ?? 0;







                var mapped = list.Select(h =>



                {



                    int pjaId = (!string.IsNullOrEmpty(h.NikPja) && empMap.TryGetValue(h.NikPja, out var pInfo)) ? pInfo.IdKaryawan : (h.NikPja == userNik ? currentEmpId : 0);



                    int empId = (!string.IsNullOrEmpty(h.Nik) && empMap.TryGetValue(h.Nik, out var eInfo)) ? eInfo.IdKaryawan : (h.Nik == userNik ? currentEmpId : 0);



                    string pjaName = (!string.IsNullOrEmpty(h.NikPja) && empMap.TryGetValue(h.NikPja, out var pInfo2)) ? pInfo2.NamaLengkap : h.Pja ?? "";







                    int statusCode = 0;



                    if (string.Equals(h.StatusTemuan, "Closed", StringComparison.OrdinalIgnoreCase)) statusCode = 2;



                    else if (string.Equals(h.StatusTemuan, "In Progress", StringComparison.OrdinalIgnoreCase)) statusCode = 1;







                    return new



                    {



                        id = h.Id,



                        code = $"HZ-{h.Id}",



                        title = h.Temuan ?? "Laporan Bahaya",



                        area_id = (int?)null,



                        location_id = (int?)null,



                        location_detail = h.DetilLokasi ?? h.Lokasi ?? h.Area ?? "",



                        date = h.Tanggal.ToString("yyyy-MM-dd"),



                        time = $"{h.Waktu.Hours:D2}:{h.Waktu.Minutes:D2}",



                        hazard_id = (int?)null,



                        hazard_type_id = (int?)null,



                        hazard_subtype_id = (int?)null,



                        hazard_danger_id = (int?)null,



                        remark = h.Temuan,



                        image = h.FotoTemuan,



                        video = (string?)null,



                        status = statusCode,



                        repair = !string.IsNullOrEmpty(h.FotoPerbaikan) ? 1 : 0,



                        repair_remark = h.Perbaikan,



                        repair_image = h.FotoPerbaikan,



                        repair_video = (string?)null,



                        repair_date = (string?)null,



                        repair_time = (string?)null,



                        pja_id = pjaId,



                        company_id = h.PerusahaanId,



                        employee_id = empId,



                        ref_id = (int?)null,



                        sync_id = h.Id,



                        created_at = h.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss"),



                        updated_at = (string?)null,



                        deleted_at = (string?)null,







                        // SQLite join fields



                        area_name = h.Area ?? "-",



                        location_name = h.Lokasi ?? "-",



                        pja_name = pjaName,







                        // Web/DTO fields



                        nik = h.Nik,



                        nama = h.Nama,



                        nik_pja = h.NikPja,



                        pja = h.Pja,



                        area = h.Area,



                        lokasi = h.Lokasi,



                        tingkat_resiko = h.TingkatResiko ?? "Rendah",



                        kategori_bahaya = h.KategoriBahaya,



                        jenis_bahaya = h.JenisBahaya,



                        jenis_ketidaksesuaian = h.JenisKetidaksesuaian,



                        status_temuan = h.StatusTemuan,



                        foto_temuan = h.FotoTemuan,



                        foto_perbaikan = h.FotoPerbaikan



                    };



                }).ToList();







                return Ok(new { status = true, data = mapped });



            }







            if (targetName == "inspection" || targetName == "inspeksi" || targetName == "inspectionweekly" || targetName == "simama")

            {

                var query = _context.Inspections

                    .AsNoTracking()

                    .Where(i => !i.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(i => i.Nik == targetNik || i.NikPja == targetNik);

                }

                else

                {

                    query = query.Where(i => i.Nik == userNik || (i.PerusahaanId.HasValue && allowedCompanyIds.Contains(i.PerusahaanId.Value)));

                }



                if (targetName == "simama")

                {

                    query = query.Where(i => i.JenisInspeksi.Contains("SIMAMA") || i.JenisInspeksi.Contains("Sidak") || i.JenisInspeksi.Contains("Malam"));

                }



                var list = await query.OrderByDescending(i => i.CreatedAt).Take(effectiveLimit).ToListAsync();



                var mapped = list.Select(i => new

                {

                    id = i.Id,

                    code = $"INSP-{i.Id}",

                    tanggal = i.Tanggal.ToString("yyyy-MM-dd"),

                    date = i.Tanggal.ToString("yyyy-MM-dd"),

                    waktu = $"{i.Waktu.Hours:D2}:{i.Waktu.Minutes:D2}",

                    time = $"{i.Waktu.Hours:D2}:{i.Waktu.Minutes:D2}",

                    nama = i.Nama,

                    nik = i.Nik,

                    departemen = i.Departemen,

                    area = i.Area,

                    lokasi = i.Lokasi,

                    detil_lokasi = i.DetilLokasi,

                    detilLokasi = i.DetilLokasi,

                    location_detail = i.DetilLokasi,

                    jenis_inspeksi = i.JenisInspeksi,

                    jenisInspeksi = i.JenisInspeksi,

                    title = i.JenisInspeksi ?? "Inspeksi K3",

                    pja = i.Pja,

                    nik_pja = i.NikPja,

                    nikPja = i.NikPja,

                    departemen_pja = i.DepartemenPja,

                    departemenPja = i.DepartemenPja,

                    perusahaan_id = i.PerusahaanId,

                    perusahaanId = i.PerusahaanId,

                    q1_1 = i.Q1_1, q1_2 = i.Q1_2, q1_3 = i.Q1_3,

                    q2_1 = i.Q2_1, q2_2 = i.Q2_2, q2_3 = i.Q2_3,

                    q3_1 = i.Q3_1, q3_2 = i.Q3_2, q3_3 = i.Q3_3,

                    q4_1 = i.Q4_1, q4_2 = i.Q4_2, q4_3 = i.Q4_3,

                    q5_1 = i.Q5_1, q5_2 = i.Q5_2, q5_3 = i.Q5_3,

                    catatan = i.Catatan,

                    remark = i.Catatan,

                    image = i.LampiranJson,

                    lampiran_json = i.LampiranJson,

                    lampiranJson = i.LampiranJson,

                    created_at = i.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss"),

                    createdAt = i.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss")

                });



                return Ok(new { status = true, data = mapped });



            }







            if (targetName == "action" || targetName == "action_plan")

            {

                var query = _context.ActionPlans

                    .AsNoTracking()

                    .Where(a => !a.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(a => a.Nik == targetNik || a.NikPic == targetNik || a.NikPja == targetNik);

                }

                else

                {

                    query = query.Where(a => a.Nik == userNik || a.NikPic == userNik || a.NikPja == userNik || (a.PerusahaanId.HasValue && allowedCompanyIds.Contains(a.PerusahaanId.Value)));

                }



                query = query

                    .OrderByDescending(a => a.CreatedAt)

                    .Take(effectiveLimit);







                var list = await query.ToListAsync();



                var mapped = list.Select(a => new

                {

                    id = a.Id,

                    code = $"AP-{a.Id}",

                    tanggal = a.Tanggal.ToString("yyyy-MM-dd"),

                    date = a.Tanggal.ToString("yyyy-MM-dd"),

                    waktu = $"{a.Waktu.Hours:D2}:{a.Waktu.Minutes:D2}",

                    time = $"{a.Waktu.Hours:D2}:{a.Waktu.Minutes:D2}",

                    nama = a.Nama,

                    nik = a.Nik,

                    departemen = a.Departemen,

                    area = a.Area,

                    lokasi = a.Lokasi,

                    detil_lokasi = a.DetilLokasi,

                    detilLokasi = a.DetilLokasi,

                    location_detail = a.DetilLokasi,

                    status = a.Status,

                    status_temuan = a.Status,

                    statusTemuan = a.Status,

                    tindakan = a.Perbaikan,

                    perbaikan = a.Perbaikan,

                    catatan = a.Perbaikan,

                    remark = a.Perbaikan,

                    foto_perbaikan = a.FotoPerbaikan,

                    fotoPerbaikan = a.FotoPerbaikan,

                    image = a.FotoPerbaikan,

                    pja = a.Pja,

                    nik_pja = a.NikPja,

                    nikPja = a.NikPja,

                    departemen_pja = a.DepartemenPja,

                    pic = a.Pic,

                    nik_pic = a.NikPic,

                    nikPic = a.NikPic,

                    departemen_pic = a.DepartemenPic,

                    due_date = (a.TanggalRencanaPerbaikan ?? a.TanggalPerbaikan)?.ToString("yyyy-MM-dd"),

                    dueDate = (a.TanggalRencanaPerbaikan ?? a.TanggalPerbaikan)?.ToString("yyyy-MM-dd"),

                    created_at = a.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss"),

                    createdAt = a.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss")

                });



                return Ok(new { status = true, data = mapped });



            }







            if (targetName == "coaching")

            {

                var coachQuery = _context.Coachings

                    .AsNoTracking()

                    .Include(c => c.Participants)

                    .Where(c => !c.IsDeleted);



                if (isPersonalOnly)

                {

                    coachQuery = coachQuery.Where(c => c.Nik == targetNik || _context.CoachingParticipants.Any(cp => cp.CoachingId == c.Id && cp.Nik == targetNik));

                }

                else

                {

                    coachQuery = coachQuery.Where(c => c.Nik == userNik || _context.CoachingParticipants.Any(cp => cp.CoachingId == c.Id && cp.Nik == userNik) || (c.PerusahaanId.HasValue && allowedCompanyIds.Contains(c.PerusahaanId.Value)));

                }



                var coachings = await coachQuery

                    .OrderByDescending(c => c.CreatedAt)

                    .Take(effectiveLimit)

                    .ToListAsync();







                var list = coachings.Select(c => new



                {



                    id = c.Id,



                    code = $"COACH-{c.Id}",



                    title = c.Tema ?? "Safety Coaching",



                    tema = c.Tema ?? "Safety Coaching",



                    purpose = c.Tema,



                    feedback = c.Feedback,



                    komitmen = c.Komitmen,



                    remark = c.Feedback,



                    date = c.Tanggal.ToString("yyyy-MM-dd"),



                    time = c.Waktu.ToString(@"hh\:mm"),



                    area = c.Area,



                    lokasi = c.Lokasi,



                    detil_lokasi = c.DetilLokasi,



                    location_detail = c.DetilLokasi,



                    area_name = c.Area ?? "-",



                    location_name = c.Lokasi ?? "-",



                    nik = c.Nik,



                    nama = c.Nama,



                    coach_name = c.Nama,



                    coach_nik = c.Nik,



                    foto = c.Foto,



                    image = c.Foto,



                    participants = c.Participants.Select(p => new



                    {



                        id = p.Id,



                        coaching_id = p.CoachingId,



                        no_nik = p.Nik,



                        nik = p.Nik,



                        nama_lengkap = p.Nama,



                        nama = p.Nama



                    }).ToList(),



                    created_at = c.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss")



                }).ToList();







                return Ok(new { status = true, data = list });



            }







            if (targetName == "observation")

            {

                var query = _context.Observations

                    .AsNoTracking()

                    .Where(o => !o.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(o => o.Nik == targetNik);

                }

                else

                {

                    query = query.Where(o => o.Nik == userNik || (o.PerusahaanId.HasValue && allowedCompanyIds.Contains(o.PerusahaanId.Value)));

                }



                var list = await query

                    .OrderByDescending(o => o.CreatedAt)

                    .Take(effectiveLimit)

                    .ToListAsync();



                var mapped = list.Select(o => new

                {

                    id = o.Id,

                    code = $"OBS-{o.Id}",

                    tanggal = o.Date.ToString("yyyy-MM-dd"),

                    date = o.Date.ToString("yyyy-MM-dd"),

                    waktu = o.CreatedAt.ToString("HH:mm:ss"),

                    time = o.CreatedAt.ToString("HH:mm:ss"),

                    nama = o.Nama,

                    nik = o.Nik,

                    departemen = o.Departemen,

                    area = o.Area,

                    lokasi = o.Lokasi,

                    detil_lokasi = o.DetilLokasi,

                    detilLokasi = o.DetilLokasi,

                    location_detail = o.DetilLokasi,

                    kegiatan_yang_diamati = o.KegiatanYangDiamati,

                    kegiatanYangDiamati = o.KegiatanYangDiamati,

                    title = o.KegiatanYangDiamati ?? "Observasi Lapangan",

                    perusahaan_id = o.PerusahaanId,

                    perusahaanId = o.PerusahaanId,

                    perusahaan_yang_diamati = o.PerusahaanYangDiamati,

                    perusahaanYangDiamati = o.PerusahaanYangDiamati,

                    company_name = o.PerusahaanYangDiamati,

                    departemen_yang_diamati = o.DepartemenYangDiamati,

                    departemenYangDiamati = o.DepartemenYangDiamati,

                    dept_name = o.DepartemenYangDiamati,

                    dokumen_pendukung = o.DokumenPendukung,

                    dokumenPendukung = o.DokumenPendukung,

                    doc_name = o.DokumenPendukung,

                    resiko_kritis = o.ResikoKritis,

                    resikoKritis = o.ResikoKritis,

                    risk_name = o.ResikoKritis,

                    tingkat_resiko = o.TingkatResiko,

                    tingkatResiko = o.TingkatResiko,

                    risk_level = o.TingkatResiko,

                    perihal_yang_diamati = o.PerihalYangDiamati,

                    perihalYangDiamati = o.PerihalYangDiamati,

                    perihal = o.PerihalYangDiamati,

                    hasil_observasi = o.HasilObservasi,

                    hasilObservasi = o.HasilObservasi,

                    hasil = o.HasilObservasi,

                    keterangan = o.Keterangan,

                    remark = o.Keterangan,

                    foto_url = o.FotoUrl,

                    fotoUrl = o.FotoUrl,

                    image = o.FotoUrl,

                    created_at = o.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss"),

                    createdAt = o.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss")

                });



                return Ok(new { status = true, data = mapped });



            }







            if (targetName == "bbs" || targetName == "bbs_observation")

            {

                var query = _context.BbsObservations

                    .AsNoTracking()

                    .Where(b => !b.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(b => b.ObserverNik == targetNik || b.ObservedNik == targetNik);

                }

                else

                {

                    query = query.Where(b => b.ObserverNik == userNik || b.ObservedNik == userNik || (b.ObserverPerusahaanId.HasValue && allowedCompanyIds.Contains(b.ObserverPerusahaanId.Value)));

                }



                var list = await query

                    .OrderByDescending(b => b.CreatedAt)

                    .Take(effectiveLimit)

                    .ToListAsync();

                return Ok(new { status = true, data = list });

            }



            if (targetName == "safety" || targetName == "safety_talk")

            {

                var query = _context.SafetyTalks

                    .AsNoTracking()

                    .Where(s => !s.IsDeleted);



                if (!string.IsNullOrEmpty(targetNik) && targetNik != "0000")

                {

                    query = query.Where(s => s.Nik == targetNik);

                }

                else

                {

                    query = query.Where(s => s.Nik == userNik);

                }



                var list = await query

                    .OrderByDescending(s => s.CreatedAt)

                    .Take(effectiveLimit)

                    .ToListAsync();



                return Ok(new { status = true, data = list });

            }



            if (targetName == "p5m")

            {

                var query = _context.P5ms

                    .AsNoTracking()

                    .Where(p => !p.IsDeleted);



                if (isPersonalOnly)

                {

                    query = query.Where(p => p.Nik == targetNik);

                }

                else

                {

                    query = query.Where(p => p.Nik == userNik || (p.PerusahaanId.HasValue && allowedCompanyIds.Contains(p.PerusahaanId.Value)));

                }



                var list = await query

                    .OrderByDescending(p => p.CreatedAt)

                    .Take(effectiveLimit * 4)

                    .ToListAsync();







                // Group by session (Tanggal, Waktu, Nik, Judul) matching web P5M grouping



                var grouped = list



                    .GroupBy(p => new { p.Tanggal.Date, p.Waktu.Hours, p.Waktu.Minutes, p.Nik, p.Judul, p.Area, p.Lokasi })



                    .Select(g =>



                    {



                        var first = g.First();



                        var hasUnfit = g.Any(q => q.Jawaban != null && (q.Jawaban.Equals("No", StringComparison.OrdinalIgnoreCase) || q.Jawaban.Equals("Tidak", StringComparison.OrdinalIgnoreCase) || q.Jawaban == "0"));



                        return new



                        {



                            id = first.Id,



                            code = $"P5M-{first.Id}",



                            title = first.Judul ?? "P5M & Fit to Work",



                            date = first.Tanggal.ToString("yyyy-MM-dd"),



                            time = first.Waktu.ToString(@"hh\:mm"),



                            nik = first.Nik,



                            nama = first.Nama,



                            departemen = first.Departemen,



                            area = first.Area,



                            lokasi = first.Lokasi,



                            detil_lokasi = first.DetilLokasi,



                            area_name = first.Area ?? "-",



                            location_name = first.Lokasi ?? "-",



                            topik = first.Topik,



                            judul = first.Judul,



                            keterangan = first.Keterangan,



                            catatan = first.Catatan,



                            foto_kegiatan = first.FotoKegiatan,



                            image = first.FotoKegiatan,



                            is_fit = !hasUnfit,

                            fit_status = hasUnfit ? "UNFIT" : "FIT TO WORK",

                            is_pekerja_lapangan = first.IsPekerjaLapangan,

                            pja_nik = first.PjaNik,

                            pja_nama = first.PjaNama,

                            pja_id = first.PjaId,

                            pja_departemen = first.PjaDepartemen,

                            fatigue_json = first.FatigueJson,

                            checklist = g.OrderBy(x => x.Id).Select(x => new { question = x.ListPertanyaan, answer = x.Jawaban }).ToList(),



                            created_at = first.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss")



                        };



                    })



                    .Take(limit)



                    .ToList();







                return Ok(new { status = true, data = grouped });



            }







            if (targetName == "p2h")



            {



                var list = await _context.P2hReports



                    .AsNoTracking()



                    .Where(p => !p.IsDeleted && p.Nik == userNik)



                    .OrderByDescending(p => p.CreatedAt)



                    .Take(limit)



                    .ToListAsync();



                return Ok(new { status = true, data = list });



            }







            return Ok(new { status = true, data = new List<object>() });



        }







        [HttpPut("tran/coaching/{id:int}")]
        public async Task<IActionResult> UpdateCoaching(int id, [FromForm] IFormCollection form)
        {
            var userNik = GetCurrentNik();
            var coaching = await _context.Coachings
                .FirstOrDefaultAsync(c => c.Id == id && !c.IsDeleted && (c.Nik == userNik || User.IsInRole("Admin")));
            if (coaching == null)
                return NotFound(new { status = false, message = "Coaching tidak ditemukan atau bukan milik Anda." });

            if (DateTime.TryParse(form["tanggal"].FirstOrDefault() ?? form["date"].FirstOrDefault(), out var tgl))
                coaching.Tanggal = tgl.Date;
            var waktuStr = form["waktu"].FirstOrDefault() ?? form["time"].FirstOrDefault();
            if (!string.IsNullOrWhiteSpace(waktuStr) && TimeSpan.TryParse(waktuStr, out var ts))
                coaching.Waktu = ts;
            if (form.ContainsKey("area")) coaching.Area = form["area"].FirstOrDefault()?.Trim() ?? coaching.Area;
            if (form.ContainsKey("lokasi")) coaching.Lokasi = form["lokasi"].FirstOrDefault()?.Trim() ?? coaching.Lokasi;
            if (form.ContainsKey("detil_lokasi")) coaching.DetilLokasi = form["detil_lokasi"].FirstOrDefault()?.Trim();
            if (form.ContainsKey("tema") || form.ContainsKey("topic"))
                coaching.Tema = (form["tema"].FirstOrDefault() ?? form["topic"].FirstOrDefault())?.Trim() ?? coaching.Tema;
            if (form.ContainsKey("feedback")) coaching.Feedback = form["feedback"].FirstOrDefault()?.Trim();
            if (form.ContainsKey("komitmen")) coaching.Komitmen = form["komitmen"].FirstOrDefault()?.Trim();

            var fotoFile = form.Files["foto"] ?? form.Files["image"];
            if (fotoFile != null && fotoFile.Length > 0)
            {
                var savedUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoFile, "coaching", "coaching");
                if (!string.IsNullOrEmpty(savedUrl)) coaching.Foto = savedUrl;
            }

            await _context.SaveChangesAsync();
            return Ok(new { status = true, message = "Data Coaching berhasil diperbarui.", id = coaching.Id });
        }

        [HttpPut("tran/safety/{id:int}")]
        [HttpPut("/tran/safety/{id:int}")]
        public async Task<IActionResult> UpdateSafetyTalk(int id, [FromForm] IFormCollection form)
        {
            var userNik = GetCurrentNik();
            var st = await _context.SafetyTalks
                .FirstOrDefaultAsync(s => s.Id == id && !s.IsDeleted && (s.Nik == userNik || User.IsInRole("Admin")));
            if (st == null)
                return NotFound(new { status = false, message = "Safety Talk tidak ditemukan atau bukan milik Anda." });

            if (DateTime.TryParse(form["tanggal"].FirstOrDefault() ?? form["date"].FirstOrDefault(), out var tgl))
                st.Tanggal = tgl.Date;
            var waktuStr = form["waktu"].FirstOrDefault() ?? form["time"].FirstOrDefault();
            if (!string.IsNullOrWhiteSpace(waktuStr) && TimeSpan.TryParse(waktuStr, out var ts))
                st.Waktu = ts;
            if (form.ContainsKey("area")) st.Area = form["area"].FirstOrDefault()?.Trim() ?? st.Area;
            if (form.ContainsKey("lokasi")) st.Lokasi = form["lokasi"].FirstOrDefault()?.Trim() ?? st.Lokasi;
            if (form.ContainsKey("detil_lokasi")) st.DetilLokasi = form["detil_lokasi"].FirstOrDefault()?.Trim();
            if (form.ContainsKey("judul") || form.ContainsKey("title"))
                st.Judul = (form["judul"].FirstOrDefault() ?? form["title"].FirstOrDefault())?.Trim() ?? st.Judul;
            if (form.ContainsKey("keterangan") || form.ContainsKey("remark"))
                st.Keterangan = (form["keterangan"].FirstOrDefault() ?? form["remark"].FirstOrDefault())?.Trim();

            var fotoDiri = form.Files["foto_diri"] ?? form.Files["image"];
            if (fotoDiri != null && fotoDiri.Length > 0)
            {
                var savedUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoDiri, "safety", "diri");
                if (!string.IsNullOrEmpty(savedUrl)) st.FotoDiri = savedUrl;
            }
            var fotoKegiatan = form.Files["foto_kegiatan"] ?? form.Files["action_image"];
            if (fotoKegiatan != null && fotoKegiatan.Length > 0)
            {
                var savedUrl = await _imageUploadService.UploadAndCompressImageAsync(fotoKegiatan, "safety", "kegiatan");
                if (!string.IsNullOrEmpty(savedUrl)) st.FotoKegiatan = savedUrl;
            }

            await _context.SaveChangesAsync();
            return Ok(new { status = true, message = "Safety Talk berhasil diperbarui.", id = st.Id });
        }

        [HttpPut("tran/bbs/{id:int}")]
        public async Task<IActionResult> UpdateBbs(int id, [FromForm] IFormCollection form)
        {
            var userNik = GetCurrentNik();
            var bbs = await _context.BbsObservations
                .FirstOrDefaultAsync(b => b.Id == id && (b.ObserverNik == userNik || User.IsInRole("Admin")));
            if (bbs == null)
                return NotFound(new { status = false, message = "Observasi BBS tidak ditemukan atau bukan milik Anda." });

            if (DateTime.TryParse(form["tanggal"].FirstOrDefault() ?? form["date"].FirstOrDefault(), out var tgl))
                bbs.Tanggal = tgl.Date;
            if (form.ContainsKey("waktu") || form.ContainsKey("time"))
                bbs.Waktu = (form["waktu"].FirstOrDefault() ?? form["time"].FirstOrDefault())?.Trim() ?? bbs.Waktu;
            if (form.ContainsKey("area")) bbs.Area = form["area"].FirstOrDefault()?.Trim() ?? bbs.Area;
            if (form.ContainsKey("detil_lokasi") || form.ContainsKey("location_detail"))
                bbs.DetilLokasi = (form["detil_lokasi"].FirstOrDefault() ?? form["location_detail"].FirstOrDefault())?.Trim() ?? bbs.DetilLokasi;
            if (form.ContainsKey("observed_nik")) bbs.ObservedNik = form["observed_nik"].FirstOrDefault()?.Trim() ?? bbs.ObservedNik;
            if (form.ContainsKey("observed_person")) bbs.ObservedNama = form["observed_person"].FirstOrDefault()?.Trim() ?? bbs.ObservedNama;
            if (form.ContainsKey("observed_position")) bbs.ObservedJabatan = form["observed_position"].FirstOrDefault()?.Trim() ?? bbs.ObservedJabatan;
            if (form.ContainsKey("observed_dept")) bbs.ObservedDept = form["observed_dept"].FirstOrDefault()?.Trim() ?? bbs.ObservedDept;
            if (form.ContainsKey("category")) bbs.CategoryName = form["category"].FirstOrDefault()?.Trim() ?? bbs.CategoryName;
            if (form.ContainsKey("topic")) bbs.TopicName = form["topic"].FirstOrDefault()?.Trim() ?? bbs.TopicName;
            if (form.ContainsKey("behaviors")) bbs.SelectedBehaviorsJson = form["behaviors"].FirstOrDefault() ?? bbs.SelectedBehaviorsJson;
            if (form.ContainsKey("classification")) bbs.Klasifikasi = form["classification"].FirstOrDefault()?.Trim() ?? bbs.Klasifikasi;
            if (form.ContainsKey("risk_level")) bbs.TingkatRisiko = form["risk_level"].FirstOrDefault()?.Trim() ?? bbs.TingkatRisiko;
            if (form.ContainsKey("worker_response")) bbs.ResponsPekerja = form["worker_response"].FirstOrDefault()?.Trim() ?? bbs.ResponsPekerja;
            if (form.ContainsKey("actions")) bbs.TindakanDilakukan = form["actions"].FirstOrDefault()?.Trim() ?? bbs.TindakanDilakukan;
            if (form.ContainsKey("coaching_notes")) bbs.CatatanCoaching = form["coaching_notes"].FirstOrDefault()?.Trim() ?? bbs.CatatanCoaching;

            var imageFile = form.Files["foto"] ?? form.Files["image"];
            if (imageFile != null && imageFile.Length > 0)
            {
                var savedUrl = await _imageUploadService.UploadAndCompressImageAsync(imageFile, "bbs", "bbs");
                if (!string.IsNullOrEmpty(savedUrl)) bbs.FotoUrl = savedUrl;
            }

            await _context.SaveChangesAsync();
            return Ok(new { status = true, message = "Observasi BBS berhasil diperbarui.", id = bbs.Id });
        }

        [HttpDelete("tran/coaching/{id:int}")]



        public async Task<IActionResult> DeleteCoaching(int id)



        {



            var userNik = GetCurrentNik();



            var coaching = await _context.Coachings



                .FirstOrDefaultAsync(c => c.Id == id && !c.IsDeleted && (c.Nik == userNik || _context.CoachingParticipants.Any(cp => cp.CoachingId == c.Id && cp.Nik == userNik)));



            if (coaching == null)



                return NotFound(new { message = "Coaching tidak ditemukan atau bukan milik pengguna." });



            coaching.IsDeleted = true;



            await _context.SaveChangesAsync();



            return Ok(new { status = true });



        }







        [HttpDelete("tran/safety/{id:int}")]



        [HttpDelete("/tran/safety/{id:int}")]



        public async Task<IActionResult> DeleteSafety(int id)



        {



            var userNik = GetCurrentNik();



            var safety = await _context.SafetyTalks



                .FirstOrDefaultAsync(s => s.Id == id && !s.IsDeleted && s.Nik == userNik);



            if (safety == null)



                return NotFound(new { message = "Safety Talk tidak ditemukan atau bukan milik pengguna." });



            safety.IsDeleted = true;



            await _context.SaveChangesAsync();



            return Ok(new { status = true });



        }







        [HttpDelete("tran/observation/{id:int}")]



        public async Task<IActionResult> DeleteObservation(int id)



        {



            var observation = await _context.Observations



                .FirstOrDefaultAsync(o => o.Id == id && !o.IsDeleted && o.Nik == GetCurrentNik());



            if (observation == null)



                return NotFound(new { message = "Observasi tidak ditemukan atau bukan milik pengguna." });



            observation.IsDeleted = true;



            await _context.SaveChangesAsync();



            return Ok(new { status = true });



        }







        [HttpPut("tran/observation/{id:int}")]



        [Consumes("multipart/form-data")]



        public async Task<IActionResult> UpdateObservation(int id, [FromForm] IFormCollection form)



        {



            var observation = await _context.Observations



                .FirstOrDefaultAsync(o => o.Id == id && !o.IsDeleted && o.Nik == GetCurrentNik());



            if (observation == null)



                return NotFound(new { message = "Observasi tidak ditemukan atau bukan milik pengguna." });







            string? Value(string key) => form[key].FirstOrDefault()?.Trim();



            observation.KegiatanYangDiamati = Value("kegiatan_yang_diamati") ?? observation.KegiatanYangDiamati;



            observation.Area = Value("area") ?? observation.Area;



            observation.Lokasi = Value("lokasi") ?? observation.Lokasi;



            observation.DetilLokasi = Value("detil_lokasi") ?? observation.DetilLokasi;



            observation.PerihalYangDiamati = Value("perihal_yang_diamati") ?? observation.PerihalYangDiamati;



            observation.HasilObservasi = Value("hasil_observasi") ?? observation.HasilObservasi;



            observation.Keterangan = Value("keterangan") ?? observation.Keterangan;



            observation.DepartemenYangDiamati = Value("departemen_yang_diamati") ?? observation.DepartemenYangDiamati;



            observation.DokumenPendukung = Value("dokumen_pendukung") ?? observation.DokumenPendukung;



            observation.ResikoKritis = Value("resiko_kritis") ?? observation.ResikoKritis;



            observation.TingkatResiko = Value("tingkat_resiko") ?? observation.TingkatResiko;



            observation.PerusahaanYangDiamati = Value("perusahaan_yang_diamati") ?? observation.PerusahaanYangDiamati;



            if (int.TryParse(Value("perusahaan_id"), out var companyId)) observation.PerusahaanId = companyId;



            if (DateTime.TryParse(Value("tanggal"), out var date)) observation.Date = date;



            var photo = form.Files["image"];



            if (photo != null)



                observation.FotoUrl = await _imageUploadService.UploadAndCompressImageAsync(photo, "observation", "obs");



            await _context.SaveChangesAsync();



            return Ok(new { status = true, data = new { id = observation.Id } });



        }







        /// <summary>



        /// POST /api/detail/{name}



        /// Detail checklist sync (for multi-step inspection questions or P2H items)



        /// </summary>



        [HttpPost("detail/{name}")]

        [HttpPost("/detail/{name}")]



        [Consumes("multipart/form-data")]



        public async Task<IActionResult> SubmitDetail(string name, [FromForm] IFormCollection form)



        {



            var refIdStr = form["ref_id"].FirstOrDefault() ?? form["tran_id"].FirstOrDefault();



            int.TryParse(refIdStr, out var refId);







            if (name == "coaching" && refId > 0)



            {



                var nameVal = form["name"].FirstOrDefault() ?? string.Empty;



                var nikVal = form["no_nik"].FirstOrDefault() ?? form["nik"].FirstOrDefault() ?? string.Empty;



                if (string.IsNullOrEmpty(nikVal) && nameVal.Contains('-'))



                {



                    var spl = nameVal.Split('-', 2);



                    nikVal = spl[0].Trim();



                    nameVal = spl.Length > 1 ? spl[1].Trim() : nikVal;



                }



                if (!string.IsNullOrWhiteSpace(nikVal) || !string.IsNullOrWhiteSpace(nameVal))



                {



                    var exists = await _context.CoachingParticipants.AnyAsync(cp => cp.CoachingId == refId && (cp.Nik == nikVal || cp.Nama == nameVal));



                    if (!exists)



                    {



                        _context.CoachingParticipants.Add(new CoachingParticipant



                        {



                            CoachingId = refId,



                            Nik = string.IsNullOrWhiteSpace(nikVal) ? "NON-NIK" : nikVal,



                            Nama = string.IsNullOrWhiteSpace(nameVal) ? nikVal : nameVal



                        });



                        await _context.SaveChangesAsync();



                    }



                }



            }







            var photoFile = form.Files["image"] ?? form.Files["repair_image"];



            string? photoUrl = null;



            if (photoFile != null)



            {



                photoUrl = await _imageUploadService.UploadAndCompressImageAsync(photoFile, name, "detail");



            }







            return Ok(new



            {



                status = true,



                data = new



                {



                    id = refId > 0 ? refId : 1,



                    image_url = photoUrl



                }



            });



        }







        /// <summary>



        /// POST /api/action/{name}



        /// Updates an Action Plan (e.g. PIC uploads repair photo & description, PJA approves & closes)



        /// </summary>



        [HttpPost("action/{name}")]

        [HttpPost("/action/{name}")]



        [Consumes("multipart/form-data")]



        public async Task<IActionResult> UpdateActionPlan(string name, [FromForm] IFormCollection form)



        {



            try



            {



                var userNik = GetCurrentNik();



                var userName = GetCurrentName();







                var actionIdStr = form["id"].FirstOrDefault() ?? form["action_id"].FirstOrDefault();



                if (!int.TryParse(actionIdStr, out var actionId) || actionId <= 0)



                {



                    return BadRequest(new { message = "ID Action Plan tidak valid." });



                }







            var plan = await _context.ActionPlans.FirstOrDefaultAsync(a => a.Id == actionId && !a.IsDeleted);



            if (plan == null)



            {



                return NotFound(new { message = "Action Plan tidak ditemukan." });



            }







            // Upload repair image if provided



            var repairFile = form.Files["repair_image"] ?? form.Files["action_image"] ?? form.Files["foto_perbaikan"];



            if (repairFile != null)



            {



                var repairUrl = await _imageUploadService.UploadAndCompressImageAsync(repairFile, "actionplan", "rep");



                if (!string.IsNullOrEmpty(repairUrl))



                {



                    plan.FotoPerbaikan = repairUrl;



                }



            }







            var perbaikan = form["perbaikan"].FirstOrDefault() ?? form["action"].FirstOrDefault();



            if (!string.IsNullOrEmpty(perbaikan))



            {



                plan.Perbaikan = perbaikan;



                plan.TanggalPerbaikan = DateTime.Today;



            }







            var rencanaPerbaikan = form["rencana_perbaikan"].FirstOrDefault() ?? form["plan"].FirstOrDefault();



            if (!string.IsNullOrEmpty(rencanaPerbaikan))



            {



                plan.RencanaPerbaikan = rencanaPerbaikan;



            }







            var status = form["status"].FirstOrDefault();



            if (!string.IsNullOrEmpty(status))



            {



                var normalizedStatus = status switch



                {



                    "2" => "Closed",



                    "1" => "In Progress",



                    "0" => "Open",



                    _ => status



                };



                plan.Status = normalizedStatus;







                // Sync status with parent Hazard report if linked



                if (plan.ItemSap != null && plan.ItemSap.StartsWith("hazard:"))



                {



                    var hIdStr = plan.ItemSap["hazard:".Length..];



                    if (int.TryParse(hIdStr, out var hId))



                    {



                        var hazard = await _context.HazardReports.FirstOrDefaultAsync(h => h.Id == hId);



                        if (hazard != null)



                        {



                            hazard.StatusTemuan = normalizedStatus;



                            if (!string.IsNullOrEmpty(plan.FotoPerbaikan))



                            {



                                hazard.FotoPerbaikan = plan.FotoPerbaikan;



                            }



                            if (!string.IsNullOrEmpty(plan.Perbaikan))



                            {



                                hazard.Perbaikan = plan.Perbaikan;



                                hazard.TindakanPerbaikan = plan.Perbaikan;



                            }



                        }



                    }



                }



            }







            // Sync PIC & Departemen PIC if provided



            var picForm = form["pic"].FirstOrDefault()?.Trim() ?? form["pic_perbaikan"].FirstOrDefault()?.Trim();



            if (!string.IsNullOrEmpty(picForm))



            {



                plan.Pic = picForm;



            }







            var deptPicForm = form["departemen_pic"].FirstOrDefault()?.Trim() ?? form["departemenPic"].FirstOrDefault()?.Trim() ?? form["dept_pic"].FirstOrDefault()?.Trim();



            if (!string.IsNullOrEmpty(deptPicForm))



            {



                plan.DepartemenPic = deptPicForm;



            }







            var picIdStr = form["pic_id"].FirstOrDefault();



            if (!string.IsNullOrEmpty(picIdStr) && int.TryParse(picIdStr, out var picIdInt) && picIdInt > 0)



            {



                var picKaryawan = await (from k in _context.Karyawans.AsNoTracking()



                                         join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                         join d in _context.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg



                                         from d in dg.DefaultIfEmpty()



                                         where k.IdKaryawan == picIdInt



                                         select new { k.NoNik, p.NamaLengkap, NamaDept = d != null ? d.NamaDepartemen : null }).FirstOrDefaultAsync();



                if (picKaryawan != null)



                {



                    plan.NikPic = picKaryawan.NoNik;



                    plan.Pic = picKaryawan.NamaLengkap;



                    if (string.IsNullOrEmpty(plan.DepartemenPic) && !string.IsNullOrEmpty(picKaryawan.NamaDept))



                    {



                        plan.DepartemenPic = picKaryawan.NamaDept;



                    }



                }



            }







            var nikPicForm = form["nik_pic"].FirstOrDefault()?.Trim() ?? form["nikPic"].FirstOrDefault()?.Trim();



            if (!string.IsNullOrEmpty(nikPicForm))



            {



                plan.NikPic = nikPicForm;



                var picInfo = await (from k in _context.Karyawans.AsNoTracking()



                                     join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                     join d in _context.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg



                                     from d in dg.DefaultIfEmpty()



                                     where k.NoNik != null && k.NoNik.Trim() == nikPicForm



                                     select new { p.NamaLengkap, NamaDept = d != null ? d.NamaDepartemen : null }).FirstOrDefaultAsync();



                if (picInfo != null)



                {



                    if (string.IsNullOrEmpty(plan.Pic))



                    {



                        plan.Pic = picInfo.NamaLengkap;



                    }



                    if (string.IsNullOrEmpty(plan.DepartemenPic) && !string.IsNullOrEmpty(picInfo.NamaDept))



                    {



                        plan.DepartemenPic = picInfo.NamaDept;



                    }



                }



            }







            // Notifikasi ke PIC yang ditunjuk



            if (!string.IsNullOrWhiteSpace(plan.NikPic) && plan.NikPic.Trim() != userNik.Trim())



            {



                var reassignNoteForm = form["reassign_note"].FirstOrDefault() ?? form["alasan"].FirstOrDefault();



                bool isReassigned = !string.IsNullOrWhiteSpace(reassignNoteForm);







                if (isReassigned)



                {



                    plan.ReassignedFrom = plan.Pic ?? plan.Pja;



                    plan.ReassignedTo = plan.Pic;



                    plan.ReassignedAt = DateTime.Now;



                    plan.ReassignNote = reassignNoteForm?.Trim();



                }







                _context.Notifications.Add(new Notification



                {



                    RecipientNik = plan.NikPic.Trim(),



                    Title = isReassigned ? "Pengalihan Action Plan" : "Penugasan PIC Tindak Lanjut (Action Plan)",



                    Message = isReassigned



                        ? $"Action Plan untuk {plan.KategoriTemuan ?? "Kondisi Tidak Aman"} di {plan.Lokasi ?? plan.Area ?? "Area Kerja"} telah dialihkan kepada Anda oleh {userName}.{(string.IsNullOrWhiteSpace(reassignNoteForm) ? "" : $" Alasan: {reassignNoteForm}.")}"



                        : $"Anda ditugaskan sebagai PIC untuk tindakan perbaikan di {plan.Lokasi ?? plan.Area} (AP-#{plan.Id}) oleh {userName}. Segera selesaikan dan laporkan bukti perbaikan.",



                    Url = "/ActionPlan/Index",



                    NotifType = isReassigned ? "actionplan_reassign" : "actionplan_assigned",



                    Category = "actionplan",



                    SenderName = userName,



                    Priority = "urgent",



                    ActionText = "Tindak Lanjut Action Plan",



                    IsRead = false,



                    IsActioned = false,



                    CreatedAt = DateTime.Now



                });



            }







            await _context.SaveChangesAsync();







            _monitor.RecordTransaction(new TransactionEvent



            {



                Type = "ActionPlan",



                Source = "Mobile Follow-Up",



                ServerId = plan.Id,



                Code = $"AP-{plan.Id}",



                Nik = userNik,



                Nama = userName,



                Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                Area = plan.Area ?? "PIT",



                Lokasi = plan.Lokasi ?? "FRONT",



                DetilLokasi = plan.DetilLokasi ?? "",



                HasPhoto = !string.IsNullOrEmpty(plan.FotoPerbaikan),



                PhotoUrl = plan.FotoPerbaikan,



                InspectionDate = DateTime.Today,



                Status = "Updated",



                Summary = $"Status: {plan.Status} | Tindakan: {plan.Perbaikan ?? "Update Tindak Lanjut"}"



            });







                return Ok(new



                {



                    status = true,



                    data = new



                    {



                        id = plan.Id,



                        updated_at = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")



                    }



                });



            }



            catch (Exception ex)



            {



                Console.WriteLine($"[UpdateActionPlan] Error updating Action Plan: {ex}");



                return StatusCode(500, new { message = $"Gagal menyimpan Action Plan: {ex.Message}" });



            }



        }







        public class ReassignActionPlanDto



        {



            [JsonPropertyName("action_id")]



            public int ActionId { get; set; }







            [JsonPropertyName("id")]



            public int Id { get; set; }







            [JsonPropertyName("new_nik")]



            public string NewNik { get; set; } = string.Empty;







            [JsonPropertyName("new_nama")]



            public string NewNama { get; set; } = string.Empty;







            [JsonPropertyName("new_departemen")]



            public string? NewDepartemen { get; set; }







            [JsonPropertyName("keterangan")]



            public string Keterangan { get; set; } = string.Empty;







            [JsonPropertyName("alasan")]



            public string? Alasan { get; set; }







            [JsonPropertyName("reassign_note")]



            public string? ReassignNote { get; set; }



        }







        /// <summary>



        /// POST /api/action-plan/reassign



        /// POST /api/action/reassign



        /// Mengalihkan Action Plan ke PIC lain dan mengirimkan notifikasi seperti di Web MBS SAP



        /// </summary>



        [HttpPost("action-plan/reassign")]

        [HttpPost("/action-plan/reassign")]

        [HttpPost("action/reassign")]

        [HttpPost("/action/reassign")]



        public async Task<IActionResult> ReassignActionPlan()



        {



            try



            {



                var userNik = GetCurrentNik();



                var userName = GetCurrentName();







                int actionId = 0;



                string newNik = "";



                string newNama = "";



                string? newDept = null;



                string keterangan = "";







                if (Request.HasFormContentType)



                {



                    var form = await Request.ReadFormAsync();



                    int.TryParse(form["action_id"].FirstOrDefault() ?? form["id"].FirstOrDefault(), out actionId);



                    newNik = form["new_nik"].FirstOrDefault() ?? form["nik"].FirstOrDefault() ?? form["nik_pic"].FirstOrDefault() ?? "";



                    newNama = form["new_nama"].FirstOrDefault() ?? form["nama"].FirstOrDefault() ?? form["pic"].FirstOrDefault() ?? "";



                    newDept = form["new_departemen"].FirstOrDefault() ?? form["departemen"].FirstOrDefault() ?? form["departemen_pic"].FirstOrDefault();



                    keterangan = form["keterangan"].FirstOrDefault() ?? form["alasan"].FirstOrDefault() ?? form["reassign_note"].FirstOrDefault() ?? "";



                }



                else



                {



                    using var reader = new StreamReader(Request.Body);



                    var json = await reader.ReadToEndAsync();



                    if (!string.IsNullOrWhiteSpace(json))



                    {



                        var req = JsonSerializer.Deserialize<ReassignActionPlanDto>(json, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });



                        if (req != null)



                        {



                            actionId = req.ActionId > 0 ? req.ActionId : req.Id;



                            newNik = req.NewNik;



                            newNama = req.NewNama;



                            newDept = req.NewDepartemen;



                            keterangan = !string.IsNullOrWhiteSpace(req.Keterangan) ? req.Keterangan : (req.Alasan ?? req.ReassignNote ?? "");



                        }



                    }



                }







                if (actionId <= 0)



                {



                    return BadRequest(new { success = false, message = "ID Action Plan tidak valid." });



                }







                if (string.IsNullOrWhiteSpace(newNik))



                {



                    return BadRequest(new { success = false, message = "NIK PIC Baru wajib diisi." });



                }







                if (string.IsNullOrWhiteSpace(keterangan))



                {



                    return BadRequest(new { success = false, message = "Alasan pengalihan Action Plan wajib diisi." });



                }







                var plan = await _context.ActionPlans.FirstOrDefaultAsync(a => a.Id == actionId && !a.IsDeleted);



                if (plan == null)



                {



                    return NotFound(new { success = false, message = "Action Plan tidak ditemukan." });



                }







                if (string.Equals(plan.Status, "Closed", StringComparison.OrdinalIgnoreCase))



                {



                    return BadRequest(new { success = false, message = "Action Plan yang sudah Closed tidak dapat dialihkan." });



                }







                // Auto-resolve nama dan departemen jika belum lengkap



                if (string.IsNullOrWhiteSpace(newNama) || string.IsNullOrWhiteSpace(newDept))



                {



                    var emp = await (from k in _context.Karyawans.AsNoTracking()



                                     join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                     join d in _context.Departemens.AsNoTracking() on k.IdDepartemen equals d.DepartemenId into dg



                                     from d in dg.DefaultIfEmpty()



                                     where k.NoNik != null && k.NoNik.Trim() == newNik.Trim()



                                     select new { p.NamaLengkap, NamaDept = d != null ? d.NamaDepartemen : null }).FirstOrDefaultAsync();



                    if (emp != null)



                    {



                        if (string.IsNullOrWhiteSpace(newNama)) newNama = emp.NamaLengkap;



                        if (string.IsNullOrWhiteSpace(newDept)) newDept = emp.NamaDept;



                    }



                }







                if (string.IsNullOrWhiteSpace(newNama))



                {



                    newNama = newNik;



                }







                var previousAssignee = !string.IsNullOrWhiteSpace(plan.Pic)



                    ? plan.Pic



                    : (!string.IsNullOrWhiteSpace(plan.Pja) ? plan.Pja : userName);







                // Catat riwayat pengalihan



                plan.ReassignedFrom = previousAssignee;



                plan.ReassignedTo = newNama.Trim();



                plan.ReassignedAt = DateTime.Now;



                plan.ReassignNote = keterangan.Trim();







                // Update PIC



                plan.Pic = newNama.Trim();



                plan.NikPic = newNik.Trim();



                if (!string.IsNullOrWhiteSpace(newDept))



                {



                    plan.DepartemenPic = newDept.Trim();



                }







                // Update PJA juga jika sebelumnya dipegang oleh orang yang sama atau PJA kosong



                if (string.IsNullOrWhiteSpace(plan.Pja) || plan.Pja.Trim().Equals(previousAssignee.Trim(), StringComparison.OrdinalIgnoreCase))



                {



                    plan.Pja = newNama.Trim();



                    plan.NikPja = newNik.Trim();



                    if (!string.IsNullOrWhiteSpace(newDept))



                    {



                        plan.DepartemenPja = newDept.Trim();



                    }



                }







                // Sinkron ke parent Hazard Report jika terhubung (seperti web SAP)



                if (!string.IsNullOrEmpty(plan.ItemSap) && plan.ItemSap.StartsWith("hazard:"))



                {



                    var hIdStr = plan.ItemSap["hazard:".Length..];



                    if (int.TryParse(hIdStr, out var hId))



                    {



                        var hazard = await _context.HazardReports.FirstOrDefaultAsync(h => h.Id == hId && !h.IsDeleted);



                        if (hazard != null)



                        {



                            hazard.Pja = newNama.Trim();



                            hazard.NikPja = newNik.Trim();



                            if (!string.IsNullOrWhiteSpace(newDept))



                            {



                                hazard.DepartemenPja = newDept.Trim();



                            }



                        }



                    }



                }







                // Notifikasi ke PIC Baru persis seperti sistem Web MBS SAP



                var kategori = !string.IsNullOrWhiteSpace(plan.KategoriTemuan) ? plan.KategoriTemuan : "Kondisi Tidak Aman";



                var lokasi = !string.IsNullOrWhiteSpace(plan.Lokasi) ? plan.Lokasi : (!string.IsNullOrWhiteSpace(plan.Area) ? plan.Area : "Area Kerja");



                var noteText = !string.IsNullOrWhiteSpace(keterangan) ? $" Alasan: {keterangan}." : "";



                var notifMsg = $"Action Plan untuk {kategori} di {lokasi} telah dialihkan kepada Anda oleh {userName}.{noteText}";







                _context.Notifications.Add(new Notification



                {



                    RecipientNik = newNik.Trim(),



                    Title = "Pengalihan Action Plan",



                    Message = notifMsg,



                    Url = "/ActionPlan/Index",



                    NotifType = "actionplan_reassign",



                    Category = "actionplan",



                    SenderName = userName,



                    Priority = "urgent",



                    ActionText = "Tindak Lanjut Action Plan",



                    IsRead = false,



                    IsActioned = false,



                    CreatedAt = DateTime.Now



                });







                // Tandai notifikasi action plan sebelumnya untuk user ini sebagai actioned



                var prevNotifs = await _context.Notifications



                    .Where(n => n.RecipientNik == userNik && !n.IsActioned &&



                        ((n.Url != null && n.Url.Contains($"/ActionPlan/Detail/{plan.Id}")) || (n.Message != null && (n.Message.Contains($"#{plan.Id}") || n.Message.Contains(plan.Lokasi ?? "___")))))



                    .ToListAsync();



                foreach (var pn in prevNotifs)



                {



                    pn.IsActioned = true;



                }







                // Notifikasi ke Pelapor bahwa Action Plan telah dialihkan



                if (!string.IsNullOrWhiteSpace(plan.Nik) && plan.Nik.Trim() != userNik.Trim() && plan.Nik.Trim() != newNik.Trim())



                {



                    _context.Notifications.Add(new Notification



                    {



                        RecipientNik = plan.Nik.Trim(),



                        Title = "Info Pengalihan Action Plan",



                        Message = $"Action Plan di {lokasi} telah dialihkan oleh {userName} kepada {newNama}.",



                        Url = "/ActionPlan/Index",



                        NotifType = "actionplan_info",



                        Category = "actionplan",



                        SenderName = userName,



                        Priority = "normal",



                        IsRead = false,



                        IsActioned = false,



                        CreatedAt = DateTime.Now



                    });



                }







                await _context.SaveChangesAsync();







                _monitor.RecordTransaction(new TransactionEvent



                {



                    Type = "ActionPlan",



                    Source = "Mobile Reassignment",



                    ServerId = plan.Id,



                    Code = $"AP-{plan.Id}",



                    Nik = userNik,



                    Nama = userName,



                    Perusahaan = User.FindFirst("Company")?.Value ?? "PT INDEXIM COALINDO",



                    Area = plan.Area ?? "PIT",



                    Lokasi = plan.Lokasi ?? "FRONT",



                    DetilLokasi = plan.DetilLokasi ?? "",



                    HasPhoto = false,



                    InspectionDate = DateTime.Today,



                    Status = "Reassigned",



                    Summary = $"Dialihkan dari {previousAssignee} ke {newNama}. Alasan: {keterangan}"



                });







                return Ok(new



                {



                    success = true,



                    message = $"Action Plan berhasil dialihkan kepada {newNama}!",



                    data = new



                    {



                        id = plan.Id,



                        pic = plan.Pic,



                        nik_pic = plan.NikPic,



                        departemen_pic = plan.DepartemenPic,



                        reassigned_from = plan.ReassignedFrom,



                        reassigned_to = plan.ReassignedTo,



                        reassigned_at = plan.ReassignedAt?.ToString("yyyy-MM-dd HH:mm:ss"),



                        reassign_note = plan.ReassignNote



                    }



                });



            }



            catch (Exception ex)



            {



                Console.WriteLine($"[ReassignActionPlan] Error: {ex}");



                return StatusCode(500, new { success = false, message = $"Gagal mengalihkan Action Plan: {ex.Message}" });



            }



        }







        /// <summary>



        /// GET /api/action/{name}



        /// Retrieves active action plans assigned to the user or their company



        /// </summary>



        [HttpGet("action/{name}")]

        [HttpGet("/action/{name}")]



        public async Task<IActionResult> GetActionPlans(string name, [FromQuery] int limit = 100)



        {



            var userNik = GetCurrentNik();



            var companyId = GetCurrentCompanyId();



            var allowedCompanyIds = await _companyHierarchyService.GetAccessibleCompanyIdsAsync(companyId);







            var targetName = (name ?? string.Empty).ToLowerInvariant().Trim();







            var query = _context.ActionPlans



                .AsNoTracking()



                .Where(a => !a.IsDeleted && (a.Nik == userNik || a.NikPic == userNik || a.NikPja == userNik));







            if (targetName == "hazard")



            {



                query = query.Where(a => a.ItemSap == null || a.ItemSap == "hazard" || a.ItemSap.StartsWith("hazard:"));



            }



            else if (!string.IsNullOrEmpty(targetName) && targetName != "all")



            {



                query = query.Where(a => a.ItemSap != null && a.ItemSap.ToLower().StartsWith(targetName));



            }







            var plans = await query



                .OrderByDescending(a => a.CreatedAt)



                .Take(limit)



                .ToListAsync();







            var niks = plans.SelectMany(p => new[] { p.Nik, p.NikPja, p.NikPic })



                .Where(n => !string.IsNullOrEmpty(n))



                .Distinct()



                .ToList();







            var empList = await (from k in _context.Karyawans.AsNoTracking()



                                join p in _context.Personals.AsNoTracking() on k.IdPersonal equals p.IdPersonal



                                where niks.Contains(k.NoNik)



                                select new { k.IdKaryawan, k.NoNik, p.NamaLengkap, k.StatusAktif })



                                .ToListAsync();







            var empMap = empList



                .Where(x => !string.IsNullOrEmpty(x.NoNik))



                .GroupBy(x => x.NoNik)



                .ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.StatusAktif).First());







            var currentKaryawan = await _context.Karyawans.AsNoTracking().FirstOrDefaultAsync(k => k.NoNik != null && k.NoNik.Trim() == userNik.Trim());



            int currentEmpId = currentKaryawan?.IdKaryawan ?? 0;







            var mappedData = plans.Select(a =>



            {



                int pjaId = (!string.IsNullOrEmpty(a.NikPja) && empMap.TryGetValue(a.NikPja.Trim(), out var pInfo)) ? pInfo.IdKaryawan : (string.Equals(a.NikPja?.Trim(), userNik.Trim(), StringComparison.OrdinalIgnoreCase) ? (currentEmpId > 0 ? currentEmpId : 1) : 0);



                int picId = (!string.IsNullOrEmpty(a.NikPic) && empMap.TryGetValue(a.NikPic.Trim(), out var cInfo)) ? cInfo.IdKaryawan : (string.Equals(a.NikPic?.Trim(), userNik.Trim(), StringComparison.OrdinalIgnoreCase) ? (currentEmpId > 0 ? currentEmpId : 1) : 0);



                int empId = (!string.IsNullOrEmpty(a.Nik) && empMap.TryGetValue(a.Nik.Trim(), out var eInfo)) ? eInfo.IdKaryawan : (string.Equals(a.Nik?.Trim(), userNik.Trim(), StringComparison.OrdinalIgnoreCase) ? (currentEmpId > 0 ? currentEmpId : 1) : 0);







                string pjaName = (!string.IsNullOrEmpty(a.NikPja) && empMap.TryGetValue(a.NikPja, out var pInfo2)) ? pInfo2.NamaLengkap : a.Pja ?? "";



                string picName = (!string.IsNullOrEmpty(a.NikPic) && empMap.TryGetValue(a.NikPic, out var cInfo2)) ? cInfo2.NamaLengkap : a.Pic ?? "";







                int statusCode = 0;



                if (string.Equals(a.Status, "Closed", StringComparison.OrdinalIgnoreCase) || a.Status == "2") statusCode = 2;



                else if (string.Equals(a.Status, "In Progress", StringComparison.OrdinalIgnoreCase) || a.Status == "1") statusCode = 1;



                else statusCode = 0;







                int tranId = 0;



                if (a.ItemSap != null && a.ItemSap.StartsWith("hazard:"))



                {



                    int.TryParse(a.ItemSap["hazard:".Length..], out tranId);



                }







                return new



                {



                    id = a.Id,



                    code = $"AP-{a.Id}",



                    title = a.DetilTemuan ?? a.KategoriTemuan ?? "Hazard Action",



                    area_id = (int?)null,



                    location_id = (int?)null,



                    location_detail = a.DetilLokasi ?? a.Lokasi ?? a.Area ?? "",



                    date = a.Tanggal.ToString("yyyy-MM-dd"),



                    time = $"{a.Waktu.Hours:D2}:{a.Waktu.Minutes:D2}",



                    remark = a.DetilTemuan ?? a.KategoriTemuan ?? "",



                    image = a.FotoTemuan,



                    video = (string?)null,



                    status = statusCode,



                    pja_id = pjaId,



                    pic_id = picId,



                    nik_pja = a.NikPja,



                    nik_pic = a.NikPic,



                    employee_id = empId,



                    plan = a.RencanaPerbaikan,



                    plan_date = a.TanggalRencanaPerbaikan?.ToString("yyyy-MM-dd"),



                    overdue = (int?)null,



                    reason = a.AlasanOverdue,



                    action = a.Perbaikan,



                    action_date = a.TanggalPerbaikan?.ToString("yyyy-MM-dd"),



                    action_image = a.FotoPerbaikan,



                    action_video = (string?)null,



                    table = "hazard",



                    category = "hazard",



                    tran_id = tranId,



                    detail_id = (int?)null,



                    company_id = a.PerusahaanId,



                    created_at = a.CreatedAt.ToString("yyyy-MM-dd HH:mm:ss"),



                    updated_at = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"),



                    deleted_at = (string?)null,







                    // UI labels for cards



                    area_name = a.Area ?? "-",



                    location_name = a.Lokasi ?? "-",



                    pja_name = pjaName,



                    pic_name = picName,







                    // Web DTO compatibility



                    nik = a.Nik,



                    nama = a.Nama,



                    nikPja = a.NikPja,



                    pja = a.Pja,



                    nikPic = a.NikPic,



                    pic = a.Pic,



                    statusName = a.Status,



                    fotoTemuan = a.FotoTemuan,



                    fotoPerbaikan = a.FotoPerbaikan,



                    area = a.Area,



                    lokasi = a.Lokasi,



                    detilTemuan = a.DetilTemuan



                };



            }).ToList();







            return Ok(new { status = true, data = mappedData });



        }







        /// <summary>



        /// POST /api/files



        /// Multipart file attachment upload



        /// </summary>



        [HttpPost("files")]

        [HttpPost("/files")]



        [Consumes("multipart/form-data")]



        public async Task<IActionResult> UploadAttachment([FromForm] IFormCollection form)



        {



            var file = form.Files["name"] ?? form.Files["file"] ?? form.Files.FirstOrDefault();



            if (file == null)



            {



                return BadRequest(new { message = "File tidak ditemukan." });



            }







            var category = form["category"].FirstOrDefault() ?? form["table"].FirstOrDefault() ?? "attachments";



            var url = await _imageUploadService.UploadAndCompressImageAsync(file, category, "att");







            return Ok(new



            {



                status = true,



                data = new



                {



                    id = new Random().Next(1000, 9999),



                    url = url



                }



            });



        }







        private async Task<string?> ProcessSyncGroupPhotosAsync(string groupKey, string? jsonInput, IFormCollection form)



        {



            if (string.IsNullOrEmpty(jsonInput)) return jsonInput;



            try



            {



                var list = JsonSerializer.Deserialize<List<P2hController.ChecklistItem>>(jsonInput, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });



                if (list == null) return jsonInput;







                for (int i = 0; i < list.Count; i++)



                {



                    var file = form.Files[$"{groupKey}_photo_{i}"] ?? form.Files[$"photo_{groupKey}_{i}"] ?? form.Files[$"{groupKey}_photo_{list[i].Id - 1}"];



                    if (file != null && file.Length > 0)



                    {



                        var url = await _imageUploadService.UploadAndCompressImageAsync(file, "p2h", $"{groupKey}_{i}");



                        if (url != null)



                        {



                            list[i].PhotoUrl = url;



                        }



                    }



                }



                return JsonSerializer.Serialize(list);



            }



            catch



            {



                return jsonInput;



            }



        }



        [HttpDelete("tran/{name}/{id:int}")]



        [HttpDelete("/tran/{name}/{id:int}")]



        public async Task<IActionResult> DeleteTransaction(string name, int id)



        {



            var targetName = (name ?? string.Empty).ToLowerInvariant().Trim();



            if (targetName == "inspection" || targetName == "inspeksi" || targetName == "inspectionweekly" || targetName == "simama")



            {



                var item = await _context.Inspections.FindAsync(id);



                if (item != null)



                {



                    item.IsDeleted = true;



                    await _context.SaveChangesAsync();



                    return Ok(new { status = true, message = "Inspeksi berhasil dihapus" });



                }



            }



            else if (targetName == "hazard" || targetName == "hazard_report")



            {



                var item = await _context.HazardReports.FindAsync(id);



                if (item != null)



                {



                    item.IsDeleted = true;



                    await _context.SaveChangesAsync();



                    return Ok(new { status = true, message = "Hazard berhasil dihapus" });



                }



            }



            else if (targetName == "bbs" || targetName == "bbs_observation")

            {

                var item = await _context.BbsObservations.FindAsync(id);

                if (item != null)

                {

                    item.IsDeleted = true;

                    await _context.SaveChangesAsync();

                    return Ok(new { status = true, message = "BBS berhasil dihapus" });

                }

            }

            else if (targetName == "p2h")



            {



                var item = await _context.P2hReports.FindAsync(id);



                if (item != null)



                {



                    item.IsDeleted = true;



                    await _context.SaveChangesAsync();



                    return Ok(new { status = true, message = "P2H berhasil dihapus" });



                }



            }



            else if (targetName == "p5m")



            {



                var item = await _context.P5ms.FindAsync(id);



                if (item != null)



                {



                    item.IsDeleted = true;



                    await _context.SaveChangesAsync();



                    return Ok(new { status = true, message = "P5M berhasil dihapus" });

                }

            }

            else if (targetName == "coaching")
            {
                var item = await _context.Coachings.FindAsync(id);
                if (item != null)
                {
                    item.IsDeleted = true;
                    await _context.SaveChangesAsync();
                    return Ok(new { status = true, message = "Coaching berhasil dihapus" });
                }
            }

            else if (targetName == "safety" || targetName == "safety_talk" || targetName == "safetytalk")
            {
                var item = await _context.SafetyTalks.FindAsync(id);
                if (item != null)
                {
                    item.IsDeleted = true;
                    await _context.SaveChangesAsync();
                    return Ok(new { status = true, message = "Safety Talk berhasil dihapus" });
                }
            }

            return Ok(new { status = true, message = "Data berhasil dihapus" });

        }

        [HttpPut("tran/inspection/{id:int}")]
        [HttpPut("/tran/inspection/{id:int}")]
        [HttpPut("tran/simama/{id:int}")]
        [HttpPut("/tran/simama/{id:int}")]
        public async Task<IActionResult> UpdateInspection(int id, [FromBody] JsonElement body)
        {
            var item = await _context.Inspections.FirstOrDefaultAsync(x => x.Id == id && !x.IsDeleted);
            if (item == null)
            {
                return NotFound(new { status = false, message = "Data inspeksi tidak ditemukan." });
            }

            string? TryStr(params string[] keys)
            {
                foreach (var k in keys)
                {
                    if (body.ValueKind == JsonValueKind.Object && body.TryGetProperty(k, out var el) &&
                        el.ValueKind != JsonValueKind.Null && el.ValueKind != JsonValueKind.Undefined)
                    {
                        var val = el.ToString();
                        return val;
                    }
                }
                return null;
            }

            int? TryInt(params string[] keys)
            {
                foreach (var k in keys)
                {
                    if (body.ValueKind == JsonValueKind.Object && body.TryGetProperty(k, out var el))
                    {
                        if (el.ValueKind == JsonValueKind.Number && el.TryGetInt32(out int v)) return v;
                        if (el.ValueKind == JsonValueKind.String && int.TryParse(el.GetString(), out int sv)) return sv;
                    }
                }
                return null;
            }

            var tanggalStr = TryStr("tanggal", "date");
            if (!string.IsNullOrWhiteSpace(tanggalStr) && DateTime.TryParse(tanggalStr, out var parsedDate))
                item.Tanggal = parsedDate;

            var waktuStr = TryStr("waktu", "time");
            if (!string.IsNullOrWhiteSpace(waktuStr) && TimeSpan.TryParse(waktuStr, out var parsedTime))
                item.Waktu = parsedTime;

            var area = TryStr("area");
            if (area != null) item.Area = area;

            var lokasi = TryStr("lokasi");
            if (lokasi != null) item.Lokasi = lokasi;

            var detilLokasi = TryStr("detil_lokasi", "detilLokasi", "location_detail");
            if (detilLokasi != null) item.DetilLokasi = detilLokasi;

            var jenis = TryStr("jenis_inspeksi", "jenisInspeksi");
            if (!string.IsNullOrWhiteSpace(jenis)) item.JenisInspeksi = jenis;

            var pja = TryStr("pja");
            if (pja != null) item.Pja = pja;

            var nikPja = TryStr("nik_pja", "nikPja");
            if (nikPja != null) item.NikPja = nikPja;

            var deptPja = TryStr("departemen_pja", "departemenPja");
            if (deptPja != null) item.DepartemenPja = deptPja;

            var catatan = TryStr("catatan", "remark");
            if (catatan != null) item.Catatan = catatan;

            var lampiran = TryStr("lampiran_json", "lampiranJson");
            if (lampiran != null) item.LampiranJson = lampiran;

            item.Q1_1 = TryInt("q1_1") ?? item.Q1_1;
            item.Q1_2 = TryInt("q1_2") ?? item.Q1_2;
            item.Q1_3 = TryInt("q1_3") ?? item.Q1_3;
            item.Q2_1 = TryInt("q2_1") ?? item.Q2_1;
            item.Q2_2 = TryInt("q2_2") ?? item.Q2_2;
            item.Q2_3 = TryInt("q2_3") ?? item.Q2_3;
            item.Q3_1 = TryInt("q3_1") ?? item.Q3_1;
            item.Q3_2 = TryInt("q3_2") ?? item.Q3_2;
            item.Q3_3 = TryInt("q3_3") ?? item.Q3_3;
            item.Q4_1 = TryInt("q4_1") ?? item.Q4_1;
            item.Q4_2 = TryInt("q4_2") ?? item.Q4_2;
            item.Q4_3 = TryInt("q4_3") ?? item.Q4_3;
            item.Q5_1 = TryInt("q5_1") ?? item.Q5_1;
            item.Q5_2 = TryInt("q5_2") ?? item.Q5_2;
            item.Q5_3 = TryInt("q5_3") ?? item.Q5_3;

            await _context.SaveChangesAsync();
            return Ok(new { status = true, message = "Inspeksi berhasil diperbarui", data = item });
        }

        [HttpPut("tran/p5m/{id:int}")]
        [HttpPut("/tran/p5m/{id:int}")]
        public async Task<IActionResult> UpdateP5m(int id, [FromBody] JsonElement body)
        {
            var item = await _context.P5ms.FirstOrDefaultAsync(x => x.Id == id && !x.IsDeleted);
            if (item == null)
            {
                return NotFound(new { status = false, message = "Data P5M tidak ditemukan." });
            }

            string? TryStr(params string[] keys)
            {
                foreach (var k in keys)
                {
                    if (body.ValueKind == JsonValueKind.Object && body.TryGetProperty(k, out var el) &&
                        el.ValueKind != JsonValueKind.Null && el.ValueKind != JsonValueKind.Undefined)
                    {
                        return el.ToString();
                    }
                }
                return null;
            }

            var tanggalStr = TryStr("tanggal", "date");
            if (!string.IsNullOrWhiteSpace(tanggalStr) && DateTime.TryParse(tanggalStr, out var parsedDate))
                item.Tanggal = parsedDate;

            var waktuStr = TryStr("waktu", "time");
            if (!string.IsNullOrWhiteSpace(waktuStr) && TimeSpan.TryParse(waktuStr, out var parsedTime))
                item.Waktu = parsedTime;

            var area = TryStr("area");
            if (area != null) item.Area = area;

            var lokasi = TryStr("lokasi");
            if (lokasi != null) item.Lokasi = lokasi;

            var detilLokasi = TryStr("detil_lokasi", "detilLokasi", "location_detail");
            if (detilLokasi != null) item.DetilLokasi = detilLokasi;

            var topik = TryStr("topik", "topic");
            if (topik != null) item.Topik = topik;

            var judul = TryStr("judul", "title");
            if (judul != null) item.Judul = judul;

            var keterangan = TryStr("keterangan", "remark", "description");
            if (keterangan != null) item.Keterangan = keterangan;

            var catatan = TryStr("catatan");
            if (catatan != null) item.Catatan = catatan;

            var pjaNama = TryStr("pja_nama", "pjaNama", "pja");
            if (pjaNama != null) item.PjaNama = pjaNama;

            var pjaNik = TryStr("pja_nik", "pjaNik", "nik_pja");
            if (pjaNik != null) item.PjaNik = pjaNik;

            var pjaDept = TryStr("pja_departemen", "pjaDepartemen", "departemen_pja");
            if (pjaDept != null) item.PjaDepartemen = pjaDept;

            await _context.SaveChangesAsync();
            return Ok(new { status = true, message = "Data P5M berhasil diperbarui", data = item });
        }



    }



}



