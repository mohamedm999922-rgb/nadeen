// حسابات فلكية على الجهاز: مواقيت الصلاة (الهيئة المصرية)،
// التاريخ الهجري، واتجاه القبلة. كلها أوفلاين.
import 'dart:math' as math;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;
double _fix360(double a) => a - 360 * (a / 360).floorToDouble();
double _fix24(double a) => a - 24 * (a / 24).floorToDouble();

class PrayerTimes {
  final Map<String, DateTime> times; // fajr sunrise dhuhr asr maghrib isha
  PrayerTimes(this.times);
  static const names = {
    'fajr': 'الفجر',
    'sunrise': 'الشروق',
    'dhuhr': 'الظهر',
    'asr': 'العصر',
    'maghrib': 'المغرب',
    'isha': 'العشاء',
  };
  static const order = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'];

  /// الصلاة الجاية (من غير الشروق) ووقتها، بيدور في اليوم وبكره
  MapEntry<String, DateTime>? next(DateTime now, PrayerTimes tomorrow) {
    for (final k in order) {
      if (k == 'sunrise') continue;
      final t = times[k]!;
      if (t.isAfter(now)) return MapEntry(k, t);
    }
    return MapEntry('fajr', tomorrow.times['fajr']!);
  }
}

class CalcMethod {
  final String id, name;
  final double fajrAngle, ishaAngle;
  final int ishaMinutes; // لو أكبر من صفر: العشاء بعد المغرب بدقائق
  const CalcMethod(this.id, this.name, this.fajrAngle, this.ishaAngle,
      [this.ishaMinutes = 0]);
}

const calcMethods = <CalcMethod>[
  CalcMethod('egypt', 'الهيئة المصرية العامة للمساحة', 19.5, 17.5),
  CalcMethod('makkah', 'أم القرى — مكة المكرمة', 18.5, 0, 90),
  CalcMethod('mwl', 'رابطة العالم الإسلامي', 18, 17),
  CalcMethod('isna', 'أمريكا الشمالية ISNA', 15, 15),
  CalcMethod('karachi', 'كراتشي', 18, 18),
  CalcMethod('kuwait', 'الكويت', 18, 17.5),
  CalcMethod('qatar', 'قطر', 18, 0, 90),
  CalcMethod('dubai', 'دبي', 18.2, 18.2),
];

CalcMethod methodById(String id) =>
    calcMethods.firstWhere((m) => m.id == id, orElse: () => calcMethods.first);

/// مواقيت الصلاة بطريقة الحساب المختارة (الهيئة المصرية افتراضيًا).
PrayerTimes prayerTimes(DateTime date, double lat, double lng,
    {CalcMethod method = const CalcMethod('egypt', '', 19.5, 17.5),
    int asrFactor = 1}) {
  final tz = date.timeZoneOffset.inMinutes / 60.0;
  // اليوم اليولياني عند الظهر المحلي تقريبًا
  final jd = _julian(date.year, date.month, date.day) - lng / (15 * 24);

  double sunAngleTime(double angle, double t, bool ccw) {
    final decl = _sunDeclination(jd + t);
    final noon = _midDay(jd + t);
    final cosH = (-math.sin(_rad(angle)) -
            math.sin(_rad(decl)) * math.sin(_rad(lat))) /
        (math.cos(_rad(decl)) * math.cos(_rad(lat)));
    final h = _deg(math.acos(cosH.clamp(-1.0, 1.0))) / 15;
    return noon + (ccw ? -h : h);
  }

  double asrTime(double t) {
    final decl = _sunDeclination(jd + t);
    final angle = -_deg(math.atan(1 / (asrFactor + math.tan(_rad((lat - decl).abs())))));
    return sunAngleTime(angle, t, false);
  }

  // تقديرات أولية ثم تكرار واحد للتحسين
  var fajr = sunAngleTime(method.fajrAngle, 5 / 24, true);
  var sunrise = sunAngleTime(0.833, 6 / 24, true);
  var dhuhr = _midDay(jd + 0.5);
  var asr = asrTime(13 / 24);
  var maghrib = sunAngleTime(0.833, 18 / 24, false);
  var isha = sunAngleTime(method.ishaAngle, 18 / 24, false);
  fajr = sunAngleTime(method.fajrAngle, fajr / 24, true);
  sunrise = sunAngleTime(0.833, sunrise / 24, true);
  asr = asrTime(asr / 24);
  maghrib = sunAngleTime(0.833, maghrib / 24, false);
  isha = sunAngleTime(method.ishaAngle, isha / 24, false);

  if (method.ishaMinutes > 0) isha = maghrib + method.ishaMinutes / 60;

  DateTime toLocal(double h) {
    final local = _fix24(h + tz - lng / 15);
    final mins = (local * 60).round();
    return DateTime(date.year, date.month, date.day).add(Duration(minutes: mins));
  }

  return PrayerTimes({
    'fajr': toLocal(fajr),
    'sunrise': toLocal(sunrise),
    'dhuhr': toLocal(dhuhr),
    'asr': toLocal(asr),
    'maghrib': toLocal(maghrib),
    'isha': toLocal(isha),
  });
}

double _julian(int y, int m, int d) {
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floor() +
      (30.6001 * (m + 1)).floor() +
      d +
      b -
      1524.5;
}

double _sunDeclination(double jd) {
  final d = jd - 2451545.0;
  final g = _fix360(357.529 + 0.98560028 * d);
  final q = _fix360(280.459 + 0.98564736 * d);
  final l = _fix360(q + 1.915 * math.sin(_rad(g)) + 0.020 * math.sin(_rad(2 * g)));
  final e = 23.439 - 0.00000036 * d;
  return _deg(math.asin(math.sin(_rad(e)) * math.sin(_rad(l))));
}

double _midDay(double jd) {
  final d = jd - 2451545.0;
  final g = _fix360(357.529 + 0.98560028 * d);
  final q = _fix360(280.459 + 0.98564736 * d);
  final l = _fix360(q + 1.915 * math.sin(_rad(g)) + 0.020 * math.sin(_rad(2 * g)));
  var ra = _deg(math.atan2(math.cos(_rad(23.439)) * math.sin(_rad(l)),
          math.cos(_rad(l)))) /
      15;
  ra = _fix24(ra);
  final eqt = q / 15 - ra;
  return _fix24(12 - eqt);
}

/// اتجاه القبلة بالدرجات من الشمال
double qiblaBearing(double lat, double lng) {
  const kaabaLat = 21.4225, kaabaLng = 39.8262;
  final dLng = _rad(kaabaLng - lng);
  final y = math.sin(dLng);
  final x = math.cos(_rad(lat)) * math.tan(_rad(kaabaLat)) -
      math.sin(_rad(lat)) * math.cos(dLng);
  return _fix360(_deg(math.atan2(y, x)));
}

// ---------- التاريخ الهجري (حسابي مدني) ----------
class Hijri {
  final int y, m, d;
  const Hijri(this.y, this.m, this.d);
  static const months = [
    'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
    'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
  ];
  String get monthName => months[m - 1];
  String format() => '$d $monthName $y هـ';
}

int _jdFromGregorian(int y, int m, int d) {
  final a = ((14 - m) / 12).floor();
  final y2 = y + 4800 - a;
  final m2 = m + 12 * a - 3;
  return d +
      ((153 * m2 + 2) / 5).floor() +
      365 * y2 +
      (y2 / 4).floor() -
      (y2 / 100).floor() +
      (y2 / 400).floor() -
      32045;
}

Hijri hijriFromGregorian(DateTime date) {
  final jd = _jdFromGregorian(date.year, date.month, date.day);
  // خوارزمية التقويم الإسلامي الحسابي (الكويتي)
  var l = jd - 1948440 + 10632;
  final n = ((l - 1) / 10631).floor();
  l = l - 10631 * n + 354;
  final j = ((10985 - l) / 5316).floor() * ((50 * l) / 17719).floor() +
      (l / 5670).floor() * ((43 * l) / 15238).floor();
  l = l -
      ((30 - j) / 15).floor() * ((17719 * j) / 50).floor() -
      (j / 16).floor() * ((15238 * j) / 43).floor() +
      29;
  final m = (24 * l / 709).floor();
  final d = l - (709 * m / 24).floor();
  final y = 30 * n + j - 30;
  return Hijri(y, m, d);
}

DateTime gregorianFromHijri(int y, int m, int d) {
  final jd = (11 * y + 3) ~/ 30 +
      354 * y +
      30 * m -
      (m - 1) ~/ 2 +
      d +
      1948440 -
      385;
  // JD إلى ميلادي
  var l = jd + 68569;
  final n = (4 * l) ~/ 146097;
  l = l - (146097 * n + 3) ~/ 4;
  final i = (4000 * (l + 1)) ~/ 1461001;
  l = l - (1461 * i) ~/ 4 + 31;
  final j = (80 * l) ~/ 2447;
  final day = l - (2447 * j) ~/ 80;
  l = j ~/ 11;
  final month = j + 2 - 12 * l;
  final year = 100 * (n - 49) + i + l;
  return DateTime(year, month, day);
}

int hijriMonthLength(int y, int m) {
  final a = gregorianFromHijri(y, m, 1);
  final b = m == 12
      ? gregorianFromHijri(y + 1, 1, 1)
      : gregorianFromHijri(y, m + 1, 1);
  return b.difference(a).inDays;
}

/// مناسبة اليوم الهجري إن وجدت
String? hijriOccasion(Hijri h) {
  if (h.m == 1 && h.d == 1) return 'رأس السنة الهجرية';
  if (h.m == 1 && h.d == 9) return 'تاسوعاء';
  if (h.m == 1 && h.d == 10) return 'عاشوراء';
  if (h.m == 3 && h.d == 12) return 'المولد النبوي';
  if (h.m == 7 && h.d == 27) return 'الإسراء والمعراج';
  if (h.m == 9 && h.d == 1) return 'أول رمضان';
  if (h.m == 9 && h.d >= 21 && h.d % 2 == 1) return 'ليلة وترية — تحرّ ليلة القدر';
  if (h.m == 10 && h.d == 1) return 'عيد الفطر';
  if (h.m == 12 && h.d >= 1 && h.d <= 9) return 'العشر الأوائل من ذي الحجة';
  if (h.m == 12 && h.d == 9) return 'يوم عرفة';
  if (h.m == 12 && h.d == 10) return 'عيد الأضحى';
  if (h.d >= 13 && h.d <= 15) return 'الأيام البيض';
  return null;
}
