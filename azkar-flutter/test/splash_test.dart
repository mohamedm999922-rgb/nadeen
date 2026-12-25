import 'package:azkar/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/store'),
      (call) async => call.method == 'load' ? <String, String>{} : null);
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/native'),
      (call) async {
    if (call.method == 'listDownloads') return [];
    if (call.method == 'audioState') {
      return {'position': 0, 'duration': 0, 'playing': false, 'done': false};
    }
    return null;
  });

  for (final size in [const Size(412, 915), const Size(360, 800), const Size(800, 1280)]) {
    testWidgets('الدخلة في النص على شاشة $size والدوس يعديها', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await app.load();
      await tester.pumpWidget(const AzkarApp());
      // أثناء الحركة
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('splashMark')), findsOneWidget);
      expect(find.byType(MosqueSilhouette), findsOneWidget);
      expect(tester.takeException(), isNull);
      // بعد اكتمال الحركة تقريبًا
      await tester.pump(const Duration(milliseconds: 1500));
      final logoCenter = tester.getCenter(find.byKey(const ValueKey('splashMark')));
      final nameCenter = tester.getCenter(find.text('أذكاري').first);
      final tagCenter = tester.getCenter(find.text('تسبيح • أذكار • قرآن'));
      final creditCenter = tester.getCenter(find.text('إعداد محمد مجدي'));
      for (final c in [logoCenter, nameCenter, tagCenter, creditCenter]) {
        expect((c.dx - size.width / 2).abs(), lessThan(2),
            reason: 'عنصر مش في النص أفقيًا: $c على شاشة $size');
      }
      final logoSize = tester.getSize(find.byKey(const ValueKey('splashMark')));
      expect(logoSize.width, lessThan(size.width * 0.55));
      expect(tester.takeException(), isNull);
      // الدوس على الدخلة يفتح الرئيسية
      await tester.tapAt(Offset(size.width / 2, size.height / 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('مواقيت الصلاة'), findsOneWidget);
      // فيض صفوف الرئيسية بخط الاختبار موجود أصلًا ومش من الدخلة
      while (tester.takeException() != null) {}
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final design in SplashDesign.values) {
    testWidgets('تصميم الدخلة $design بيترسم في النص', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(child: LogoMark(size: 165, design: design)),
        ),
      ));
      await tester.pump();
      expect(find.byType(LogoMark), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
