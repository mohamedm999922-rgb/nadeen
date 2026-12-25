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

  testWidgets('يفتح على الرئيسية والتنقل والعدّاد شغالين', (tester) async {
    await app.load();
    await tester.pumpWidget(const AzkarApp());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تسبيح • أذكار • قرآن'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('أذكاري'), findsWidgets);
    expect(find.textContaining('مواقيت الصلاة'), findsOneWidget);
    expect(find.textContaining('الصلاة الجاية'), findsOneWidget);

    await tester.tap(find.text('المسبحة'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('سبحان الله'), findsWidgets);
    await tester.tap(find.text('٠'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('١'), findsOneWidget);

    await tester.tap(find.text('القرآن'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('سورة الفاتحة'), findsOneWidget);
    expect(find.text('سورة البقرة'), findsOneWidget);

    await tester.tap(find.text('الأذكار'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الصباح'), findsOneWidget);
    expect(find.text('النوم'), findsOneWidget);

    await tester.tap(find.text('المزيد'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('اتجاه القبلة'), findsOneWidget);
    expect(find.text('الصدقة الجارية'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
