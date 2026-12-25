// تدقيق شامل: فتح كل شاشة واستعمال أزرارها الأساسية
import 'package:azkar/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final nativeCalls = <String>[];

void mockChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('azkar/store'),
    (call) async => call.method == 'load' ? <String, String>{} : null,
  );
  messenger.setMockMethodCallHandler(const MethodChannel('azkar/native'),
      (call) async {
    nativeCalls.add(call.method);
    switch (call.method) {
      case 'listDownloads':
        return [];
      case 'audioState':
        return {
          'position': 5000,
          'duration': 60000,
          'playing': true,
          'done': false,
          'error': false,
        };
      case 'notifPermission':
      case 'canExactAlarm':
      case 'batteryExempt':
        return true;
      case 'getLocation':
        return {'lat': 30.0444, 'lng': 31.2357};
      default:
        return null;
    }
  });
  messenger.setMockStreamHandler(
    const EventChannel('azkar/compass'),
    MockStreamHandler.inline(
      onListen: (args, sink) => sink.success(136.0),
    ),
  );
}

Future<void> openApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  app.s = {};
  app.ready = true;
  nativeCalls.clear();
  await tester.pumpWidget(const AzkarApp());
  await tester.pump(const Duration(milliseconds: 400));
  // عدّي الدخلة
  await tester.tapAt(const Offset(195, 422));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  for (var i = 0; i < 12 && f.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(ListView).last, const Offset(0, -420));
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.ensureVisible(f.first);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(f.first);
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> back(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockChannels);

  testWidgets('الرئيسية والمسبحة والأذكار بكل أقسامها', (tester) async {
    await openApp(tester);
    expect(find.text('أذكاري'), findsWidgets);
    expect(find.textContaining('مواقيت الصلاة'), findsWidgets);

    // المسبحة + الجلسة
    await tester.tap(find.text('المسبحة'));
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0;
        i < 8 && find.text('جلسة كاملة').evaluate().isEmpty;
        i++) {
      await tester.drag(find.byType(TasbihPage), const Offset(0, -420));
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.ensureVisible(find.text('جلسة كاملة'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('جلسة كاملة'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('جلسة تسبيح'), findsOneWidget);
    await tester.tap(find.text('٠'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('١'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('٢'), findsOneWidget);
    await back(tester);

    // الأذكار: كل قسم
    await tester.tap(find.text('الأذكار'));
    await tester.pump(const Duration(milliseconds: 400));
    for (final kind in [
      'المساء',
      'بعد الصلاة',
      'النوم',
      'الاستيقاظ',
      'حصن المسلم',
      'أذكاري الخاصة',
      'الأدعية',
      'الأوراد',
      'الصباح',
    ]) {
      final chip = find.widgetWithText(ChoiceChip, kind);
      await tester.ensureVisible(chip);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(chip);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull, reason: 'قسم $kind');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('القرآن: قائمة وبحث ومصحف وقارئ واستماع وأشكال عرض',
      (tester) async {
    await openApp(tester);
    await tester.tap(find.text('القرآن'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('سورة الفاتحة'), findsOneWidget);

    // بحث عن سورة
    await tester.enterText(find.byType(TextField).first, 'الإخلاص');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('سورة الإخلاص'), findsOneWidget);
    await tester.tap(find.text('سورة الإخلاص'));
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 2)));
    await tester.pump(const Duration(milliseconds: 900));

    // المصحف بالصفحات (604) + القائمة + الاستماع
    expect(find.textContaining('من ٦٠٤'), findsWidgets);
    await tester.tap(find.byTooltip('القائمة'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('المزيد').last);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('استماع لسورة'), findsWidgets);
    await tester.tap(find.textContaining('استماع لسورة').first);
    await tester.pump(const Duration(milliseconds: 800));
    expect(nativeCalls, contains('audioPlay'));
    // قراءة السورة آية آية من قائمة المصحف
    await tester.tap(find.byTooltip('القائمة'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('المزيد').last);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('قراءة السورة آية آية'));
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('استماع للسورة'), findsOneWidget);
    for (final mode in ['صفحة كاملة', 'آية كبيرة', 'آية آية']) {
      final chip = find.widgetWithText(ChoiceChip, mode);
      if (chip.evaluate().isNotEmpty) {
        await tester.tap(chip.first);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull, reason: 'شكل $mode');
      }
    }
    await audio.stop();
    await back(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('المزيد: فتح كل صفحة والرجوع', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('المزيد'));
    await tester.pump(const Duration(milliseconds: 500));
    for (final tile in [
      'اتجاه القبلة',
      'التقويم الهجري والمناسبات',
      'الختمة',
      'ختمة جماعية / عائلية',
      'الصدقة الجارية',
      'ملخصي الشهري',
      'السورة المحملة',
      'المكان ومواقيت الصلاة',
      'التنبيهات والصوت',
      'الإعدادات',
      'النسخة الاحتياطية',
      'المصادر',
      'الخصوصية',
      'ادعم استمرار التطبيق',
    ]) {
      await tapText(tester, tile);
      expect(tester.takeException(), isNull, reason: 'صفحة $tile');
      await back(tester);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
