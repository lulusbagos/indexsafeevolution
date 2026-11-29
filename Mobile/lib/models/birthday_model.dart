class BirthdayColleagueItem {
  final String noNik;
  final String namaLengkap;
  final String jabatan;
  final String departemen;
  final String perusahaan;
  final String? foto;
  final String? hp;
  final String? tglLahir;

  BirthdayColleagueItem({
    required this.noNik,
    required this.namaLengkap,
    required this.jabatan,
    required this.departemen,
    required this.perusahaan,
    this.foto,
    this.hp,
    this.tglLahir,
  });

  factory BirthdayColleagueItem.fromJson(Map<String, dynamic> json) {
    return BirthdayColleagueItem(
      noNik: json['no_nik']?.toString() ?? '',
      namaLengkap: json['nama_lengkap']?.toString() ?? '',
      jabatan: json['jabatan']?.toString() ?? 'Staff',
      departemen: json['departemen']?.toString() ?? 'Departemen',
      perusahaan: json['perusahaan']?.toString() ?? 'PT INDEXIM COALINDO',
      foto: json['foto']?.toString(),
      hp: json['hp']?.toString(),
      tglLahir: json['tgl_lahir']?.toString(),
    );
  }
}

class TodayBirthdayData {
  final bool isMyBirthday;
  final String myNik;
  final String myName;
  final String myCompany;
  final String myDepartment;
  final String? myBirthDate;
  final bool hasColleagueBirthday;
  final List<BirthdayColleagueItem> colleagues;

  TodayBirthdayData({
    required this.isMyBirthday,
    required this.myNik,
    required this.myName,
    required this.myCompany,
    required this.myDepartment,
    this.myBirthDate,
    required this.hasColleagueBirthday,
    required this.colleagues,
  });

  factory TodayBirthdayData.fromJson(Map<String, dynamic> json) {
    final list = (json['colleagues'] as List?) ?? [];
    return TodayBirthdayData(
      isMyBirthday: json['is_my_birthday'] == true,
      myNik: json['my_nik']?.toString() ?? '',
      myName: json['my_name']?.toString() ?? '',
      myCompany: json['my_company']?.toString() ?? 'PT INDEXIM COALINDO',
      myDepartment: json['my_department']?.toString() ?? '',
      myBirthDate: json['my_birth_date']?.toString(),
      hasColleagueBirthday: json['has_colleague_birthday'] == true,
      colleagues: list
          .map((item) => BirthdayColleagueItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}
