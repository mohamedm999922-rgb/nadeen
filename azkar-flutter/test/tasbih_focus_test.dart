import 'package:azkar/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('azkar/store'),
    (call) async => call.method == 'load' ? <String, String>{} : null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('azkar/native'),
    (call) async => null,
  );

  testWidgets('جلسة التسبيح بتعدّ مع كل دوسة', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.s = {};
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TasbihPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // افتح جلسة كاملة
    await tester.ensureVisible(find.text('جلسة كاملة'));
    await tester.tap(find.text('جلسة كاملة'));
    await tester.pumpAndSettle();
    expect(find.text('جلسة تسبيح'), findsOneWidget);
    expect(find.text('دوس على الدايرة للعدّ'), findsOneWidget);
    expect(find.text('٠'), findsOneWidget);

    // دوس ٣ مرات على الدايرة: لازم يعدّ ١ ثم ٢ ثم ٣
    await tester.tap(find.text('٠'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('١'), findsOneWidget);
    await tester.tap(find.text('١'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('٢'), findsOneWidget);
    await tester.tap(find.text('٢'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('٣'), findsOneWidget);
  });

  testWidgets('التسبيحة الكاملة: انتقالات ٣٣ و٣٣ و٣٤ وجولة كاملة',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.s = {'tasbihFull': true, 'fullStep': 0, 'fullCount': 32};
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TasbihPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('التسبيحة الكاملة'), findsOneWidget);
    // دوسة تكمل ٣٣ سبحان الله وتنتقل للحمد لله
    await tester.tap(find.text('٣٢'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.s['fullStep'], 1);
    expect(app.s['fullCount'], 0);
    // محاكاة سريعة: ٣٢ الحمد لله ثم دوسة
    app.s['fullCount'] = 32;
    app.save();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('٣٢'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.s['fullStep'], 2);
    // ٣٣ الله أكبر ثم دوسة تكمل الجولة
    app.s['fullCount'] = 33;
    app.save();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('٣٣'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.s['fullStep'], 0);
    expect(app.s['fullCount'], 0);
    expect(app.s['fullRounds'], 1);
    expect((app.s['fullToday'] as Map)['count'], 3);
  });

  testWidgets('المسبحة العادية: تغيير الذكر والهدف والتراجع والتصفير',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.s = {};
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: TasbihPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('٠'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('١'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('٢'), findsOneWidget);
    await tester.ensureVisible(find.text('الحمد لله').first);
    await tester.tap(find.text('الحمد لله').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.s['tasbihIdx'], 1);
    await tester.ensureVisible(find.text('هدف ١٠٠'));
    await tester.tap(find.text('هدف ١٠٠'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.s['target'], 100);
    expect(find.text('من ١٠٠'), findsOneWidget);
    await tester.ensureVisible(find.text('تصفير'));
    await tester.tap(find.text('تصفير'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('٠'), findsOneWidget);
  });
}
