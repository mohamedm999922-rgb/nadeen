import 'dart:convert';

import 'package:azkar/astro.dart';
import 'package:azkar/data.dart';
import 'package:azkar/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('مواقيت القاهرة بالهيئة المصرية معقولة ومرتبة', () {
    final p = prayerTimes(DateTime(2026, 12, 25), 30.0444, 31.2357);
    final order = PrayerTimes.order.map((k) => p.times[k]!).toList();
    for (var i = 1; i < order.length; i++) {
      expect(order[i].isAfter(order[i - 1]), isTrue);
    }
    expect(p.times['fajr']!.hour, inInclusiveRange(4, 6));
    expect(p.times['maghrib']!.hour, inInclusiveRange(16, 19));
  });

  test('طرق الحساب بتفرق وأم القرى عشاء بعد المغرب 90 دقيقة', () {
    final d = DateTime(2026, 12, 25);
    final egypt = prayerTimes(d, 30.0444, 31.2357);
    final makkah = prayerTimes(d, 21.4225, 39.8262,
        method: methodById('makkah'));
    expect(
        makkah.times['isha']!.difference(makkah.times['maghrib']!).inMinutes,
        90);
    final mwl = prayerTimes(d, 30.0444, 31.2357, method: methodById('mwl'));
    expect(mwl.times['fajr']!.isAfter(egypt.times['fajr']!), isTrue);
    final hanafi = prayerTimes(d, 30.0444, 31.2357, asrFactor: 2);
    expect(hanafi.times['asr']!.isAfter(egypt.times['asr']!), isTrue);
  });

  test('هجري وقبلة', () {
    expect(hijriFromGregorian(DateTime(2026, 2, 18)).format(),
        contains('رمضان'));
    expect(qiblaBearing(30.0444, 31.2357), closeTo(136, 2));
  });

  test('بيانات الأذكار والأدعية والسور', () {
    expect(azkarList('morning').length, greaterThan(15));
    expect(azkarList('evening').length, greaterThan(15));
    expect(azkarList('sleep').length, greaterThan(8));
    expect(azkarList('wake').length, greaterThan(2));
    expect(azkarList('after').length, greaterThan(8));
    expect(duas.length, greaterThan(25));
    expect(surahNames.length, 114);
    expect(surahAyahs.fold<int>(0, (a, b) => a + b), 6236);
    expect(tasbihPresets.length, 10);
  });

  test('تطبيع البحث العربي', () {
    expect(normArabic('ٱلْحَمْدُ لِلَّهِ'), 'الحمد لله');
    expect(normArabic('إياك نعبد'), 'اياك نعبد');
  });

  test('نسخة احتياطية: تصدير واستيراد JSON', () {
    final state = {
      'khatma': {'page': 120, 'days': 30},
      'sadaqah': ['أمي'],
      'customAzkar': [
        {'t': 'سبحان الله', 'n': 33}
      ],
      'favs': ['duax'],
    };
    final payload = jsonEncode(
        {'app': 'azkar', 'version': 1, 'state': state});
    final back = jsonDecode(payload) as Map<String, dynamic>;
    expect(back['app'], 'azkar');
    expect((back['state'] as Map)['khatma']['page'], 120);
    expect(((back['state'] as Map)['sadaqah'] as List).first, 'أمي');
  });

  test('تمييز لفظ الجلالة ورب بالأحمر محافظ', () {
    // من أول سورة مريم زي الصورة المرجعية
    for (final w in ['رَبِّكَ', 'رَبَّهُۥ', 'رَبِّ', 'رَبُّكَ', 'وَٱللَّهِ', 'ٱللَّهِ', 'لِلَّهِ', 'رَبَّنَا', 'وَرَبُّكُمْ']) {
      expect(divineWord(w), isTrue, reason: w);
    }
    for (final w in ['أَرْبَابًا', 'رَبِيبَة', 'تَرَبَّصَ', 'ٱقْتَرَبَ', 'رَبْوَة', 'زَكَرِيَّا', 'عَبْدَهُۥ']) {
      expect(divineWord(w), isFalse, reason: w);
    }
  });
}
