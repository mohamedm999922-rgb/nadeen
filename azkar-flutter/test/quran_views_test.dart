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
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/native'), (
    call,
  ) async {
    if (call.method == 'audioState') {
      return {'position': 0, 'duration': 0, 'playing': false, 'done': false};
    }
    return null;
  });

  testWidgets('أشكال عرض القرآن: آية آية وصفحة كاملة وآية كبيرة', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.s = {};
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: ReaderPage(surah: 112),
        ),
      ),
    );
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 2)));
    await tester.pump(const Duration(milliseconds: 300));

    // الشكل الافتراضي آية آية، واختيار الشكل ظاهر
    expect(find.text('شكل العرض: '), findsOneWidget);
    expect(find.text('آية آية'), findsOneWidget);
    expect(find.text('استماع للسورة'), findsOneWidget);
    expect(find.text('استماع آية بآية'), findsOneWidget);
    expect(find.text('صفحة كاملة'), findsOneWidget);
    expect(find.text('آية كبيرة'), findsOneWidget);

    // صفحة كاملة
    await tester.tap(find.text('صفحة كاملة'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.s['quranView'], 'page');
    expect(find.text('دوس على أي آية في الصفحة لحفظ مكانك'), findsOneWidget);
    expect(find.textContaining('سورة الإخلاص'), findsWidgets);

    // آية كبيرة والتنقل بين الآيات
    await tester.tap(find.text('آية كبيرة'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.s['quranView'], 'focus');
    expect(find.text('آية ١ من ٤'), findsOneWidget);
    await tester.tap(find.text('الآية اللي بعدها'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('آية ٢ من ٤'), findsOneWidget);

    // رجوع لآية آية
    await tester.tap(find.text('آية آية'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.s['quranView'], 'ayah');
  });
}
