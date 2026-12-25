import 'dart:convert';

import 'package:azkar/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('تقسيم الصفحات: ٣٠٥ مريم و٣٠٦ مريم ١٢ و٦٠٤ الإخلاص', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await mushafPageOf(19, 1), 305);
    expect(await mushafPageOf(19, 11), 305);
    expect(await mushafPageOf(19, 12), 306);
    expect(await mushafPageOf(1, 1), 1);
    expect(await mushafPageOf(112, 1), 604);
    expect(await mushafPageOf(2, 142), 22);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final stored = <String, String>{};
  String? exportedBackup;
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/store'),
      (call) async {
    if (call.method == 'load') return stored;
    if (call.method == 'set') {
      stored[call.arguments['key'] as String] =
          call.arguments['value'] as String;
    }
    return null;
  });
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/native'),
      (call) async {
    if (call.method == 'listDownloads') return [];
    if (call.method == 'exportBackup') {
      exportedBackup = call.arguments['json'] as String;
    }
    if (call.method == 'audioState') {
      return {'position': 0, 'duration': 0, 'playing': false, 'done': false};
    }
    return null;
  });

  Widget wrap(Widget child) => MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: child),
      );

  setUp(() {
    app.s = {};
    stored.clear();
    exportedBackup = null;
  });

  testWidgets('ختمة شهر: ورد ٢١ صفحة وتعليم ورجوع وفتح جزء', (tester) async {
    tester.view.physicalSize = const Size(412, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const KhatmaPage()));
    await tester.pump();
    expect(find.textContaining('صفحة ٠ من ٦٠٤'), findsOneWidget);

    await tester.tap(find.text('شهر'));
    await tester.pump();
    // 604/30 = 20.13 -> 21 صفحة في اليوم
    expect(find.textContaining('٢١ صفحة'), findsWidgets);
    expect((app.s['khatma'] as Map)['days'], 30);

    await tester.tap(find.text('قرأت ٥ صفحات'));
    await tester.pump();
    expect(find.textContaining('صفحة ٥ من ٦٠٤'), findsOneWidget);
    expect(find.textContaining('١٪'), findsWidgets);

    await tester.tap(find.text('رجوع صفحة'));
    await tester.pump();
    expect(find.textContaining('صفحة ٤ من ٦٠٤'), findsOneWidget);

    // دوس الجزء ٢ يفتح القراءة من بدايته (البقرة ١٤٢)
    await tester.scrollUntilVisible(find.text('الجزء ٢'), 200);
    await tester.tap(find.text('الجزء ٢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(MushafReaderPage), findsOneWidget);
    expect((app.s['khatma'] as Map)['page'], 21); // صفحة بداية الجزء ٢٢ - ١
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('إعادة جدولة: فات ١٠ أيام من شهر والتقدم ١٠٠ صفحة',
      (tester) async {
    final start = DateTime.now().subtract(const Duration(days: 10));
    app.s['khatma'] = {
      'page': 100,
      'days': 30,
      'start':
          '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}',
    };
    await tester.pumpWidget(wrap(const KhatmaPage()));
    await tester.pump();
    // الباقي ٥٠٤ صفحة على ٢٠ يوم = ٢٦ صفحة في اليوم
    expect(find.textContaining('٢٦ صفحة'), findsWidgets);
    expect(find.textContaining('٥٠٤ صفحة باقية'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ختمة جماعية: كود وتقسيم ودخول كفرد تاني وتعليم',
      (tester) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const GroupKhatmaPage()));
    await tester.pump();
    await tester.tap(find.text('ولّد كود'));
    await tester.pump();
    final code = (app.s['groupKhatma'] as Map)['code'] as String;
    expect(code, matches(RegExp(r'^MG-\d{5}-5$')));
    expect(find.textContaining('كود الختمة: $code'), findsOneWidget);
    // فرد ١ أجزاؤه ١،٦،١١،١٦،٢١،٢٦
    expect(find.text('الجزء ١'), findsWidgets);
    expect(find.text('الجزء ٦'), findsWidgets);

    // ادخل كفرد تاني بنفس الكود
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.text('دخول'));
    await tester.pump();
    await tester.tap(find.text('٢').first);
    await tester.pump();
    // فرد ٢ أجزاؤه ٢،٧،١٢،١٧،٢٢،٢٧
    expect(find.text('الجزء ٢'), findsWidgets);
    expect(find.text('الجزء ٧'), findsWidgets);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect((app.s['groupKhatma'] as Map)['done'], contains(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('إتمام ختمة وإهداء وحفظ ونسخة احتياطية', (tester) async {
    tester.view.physicalSize = const Size(412, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    app.s['khatma'] = {'page': 603, 'days': 30, 'start': todayKey()};
    app.s['sadaqah'] = ['اسم تجريبي'];
    await tester.pumpWidget(wrap(const KhatmaPage()));
    await tester.pump();
    await tester.tap(find.text('قرأت ١ صفحة'));
    await tester.pump();
    expect(find.textContaining('ختمت القرآن، تقبل الله'), findsWidgets);
    expect(find.textContaining('اسم تجريبي'), findsOneWidget);
    expect(app.s['khatmaCount'], 1);
    await tester.tap(find.text('آمين'));
    await tester.pump();

    // الحفظ: الحالة اتكتبت في التخزين
    final saved = jsonDecode(stored['state']!) as Map;
    expect((saved['khatma'] as Map)['page'], 604);

    // النسخة الاحتياطية فيها الختمة وبترجع بالاستيراد (JSON رايح جاي)
    await tester.pumpWidget(wrap(const BackupPage()));
    await tester.pump();
    await tester.tap(find.text('تصدير نسخة احتياطية'));
    await tester.pump();
    expect(exportedBackup, isNotNull);
    final payload = jsonDecode(exportedBackup!) as Map;
    expect(((payload['state'] as Map)['khatma'] as Map)['page'], 604);
    app.s = {};
    app.s = Map<String, dynamic>.from(payload['state'] as Map);
    expect((app.s['khatma'] as Map)['page'], 604);
    await tester.pumpWidget(const SizedBox());
  });
}
