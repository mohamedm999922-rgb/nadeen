// أذكاري — تسبيح وأذكار وقرآن ومواقيت صلاة
// إعداد محمد مجدي
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'astro.dart';
import 'data.dart';

const _storeCh = MethodChannel('azkar/store');
const _nativeCh = MethodChannel('azkar/native');
const _compassCh = EventChannel('azkar/compass');

const green = Color(0xFF0B3D2E);
const green2 = Color(0xFF0E6B4F);
const gold = Color(0xFFC9A227);
const cream = Color(0xFFFFFDF6);
const creamBg = Color(0xFFF6F1E3);

String todayKey([DateTime? d]) {
  final t = d ?? DateTime.now();
  return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

String fmtTime(DateTime t) {
  var h = t.hour % 12;
  if (h == 0) h = 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'ص' : 'م'}';
}

String arNum(Object n) => n.toString().replaceAllMapped(
  RegExp(r'[0-9]'),
  (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
);

const weekDays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];
const gregMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

class App extends ChangeNotifier {
  Map<String, dynamic> s = {};
  Map<String, String> cache = {};
  bool ready = false;

  dynamic g(String k, dynamic dflt) => s.containsKey(k) ? s[k] : dflt;

  Future<void> load() async {
    try {
      final all = await _storeCh.invokeMapMethod<String, String>('load');
      cache = all ?? {};
      final raw = cache['state'];
      if (raw != null) s = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    ready = true;
    notifyListeners();
    scheduleNotifications();
  }

  void save() {
    notifyListeners();
    _storeCh.invokeMethod('set', {'key': 'state', 'value': jsonEncode(s)});
  }

  void setCache(String k, String v) {
    cache[k] = v;
    _storeCh.invokeMethod('set', {'key': k, 'value': v});
  }

  bool get dark => g('dark', false) as bool;
  double get fs => (g('fs', 19) as num).toDouble();
  double get lat => (g('lat', 30.0444) as num).toDouble();
  double get lng => (g('lng', 31.2357) as num).toDouble();
  String get locName => g('locName', 'القاهرة') as String;

  Map<String, dynamic> dayLog([String? day]) {
    final all = Map<String, dynamic>.from(g('dayLog', {}) as Map);
    final d = day ?? todayKey();
    final entry = Map<String, dynamic>.from((all[d] ?? {}) as Map);
    all[d] = entry;
    s['dayLog'] = all;
    return entry;
  }

  void log(String field, int by) {
    final e = dayLog();
    e[field] = ((e[field] ?? 0) as num).toInt() + by;
  }

  int monthSum(String field, [DateTime? now]) {
    final t = now ?? DateTime.now();
    final prefix = '${t.year}-${t.month.toString().padLeft(2, '0')}-';
    var sum = 0;
    (g('dayLog', {}) as Map).forEach((k, v) {
      if (k.toString().startsWith(prefix)) {
        sum += (((v as Map)[field] ?? 0) as num).toInt();
      }
    });
    return sum;
  }

  int activeDaysThisMonth() {
    final t = DateTime.now();
    final prefix = '${t.year}-${t.month.toString().padLeft(2, '0')}-';
    var n = 0;
    (g('dayLog', {}) as Map).forEach((k, v) {
      if (!k.toString().startsWith(prefix)) return;
      final m = v as Map;
      final total = m.values.fold<num>(0, (a, b) => a + (b as num));
      if (total > 0) n++;
    });
    return n;
  }

  CalcMethod get method => methodById(g('calcMethod', 'egypt') as String);
  int get asrFactor => (g('asrFactor', 1) as num).toInt();
  int get hijriAdjust => (g('hijriAdjust', 0) as num).toInt();
  Hijri hijri([DateTime? d]) => hijriFromGregorian(
    (d ?? DateTime.now()).add(Duration(days: hijriAdjust)),
  );
  PrayerTimes prayers([DateTime? d]) => prayerTimes(
    d ?? DateTime.now(),
    lat,
    lng,
    method: method,
    asrFactor: asrFactor,
  );

  bool inQuiet(DateTime t) {
    if (!(g('quietOn', false) as bool)) return false;
    int mins(String hm) {
      final p = hm.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }

    final from = mins(g('quietFrom', '23:00') as String);
    final to = mins(g('quietTo', '05:00') as String);
    final cur = t.hour * 60 + t.minute;
    return from <= to ? (cur >= from && cur < to) : (cur >= from || cur < to);
  }

  String soundFor(DateTime t) =>
      inQuiet(t) ? 'silent' : (g('soundMode', 'tone') as String);

  Future<void> scheduleNotifications() async {
    final items = <Map<String, Object>>[];
    var id = 1000;
    void add(
      DateTime t,
      String title,
      String body, [
      String open = '',
      String? sound,
    ]) {
      if (t.isBefore(DateTime.now()) || id >= 1399) return;
      items.add({
        'id': id++,
        'time': t.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        'sound': inQuiet(t) ? 'silent' : (sound ?? soundFor(t)),
        'open': open,
      });
    }

    final now = DateTime.now();
    for (var i = 0; i < 14; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      if (g('prayerNotify', true) as bool) {
        final p = prayers(day);
        final before = (g('prayerBefore', 0) as num).toInt();
        final prayerSounds = Map<String, dynamic>.from(
          g('prayerSounds', {}) as Map,
        );
        for (final k in PrayerTimes.order) {
          if (k == 'sunrise') continue;
          if (prayerSounds[k] == 'none') continue;
          final t = p.times[k]!.subtract(Duration(minutes: before));
          add(
            t,
            before > 0
                ? 'صلاة ${PrayerTimes.names[k]} بعد $before دقيقة'
                : 'حان وقت صلاة ${PrayerTimes.names[k]}',
            'موعد صلاة ${PrayerTimes.names[k]} ${fmtTime(p.times[k]!)} في $locName',
            'prayer',
            prayerSounds[k] as String?,
          );
        }
      }
      if (g('remAfterPrayer', true) as bool) {
        final p = prayers(day);
        for (final k in PrayerTimes.order) {
          if (k == 'sunrise') continue;
          add(
            p.times[k]!.add(const Duration(minutes: 10)),
            'أذكار بعد صلاة ${PrayerTimes.names[k]}',
            'سبحان الله والحمد لله والله أكبر، وآية الكرسي',
            'after',
          );
        }
      }
      void adhkarRem(
        String key,
        String defTime,
        String title,
        String body,
        String open,
      ) {
        final cfg = Map<String, dynamic>.from(
          (g(key, {'on': true, 'time': defTime}) as Map),
        );
        if (!(cfg['on'] as bool)) return;
        final p = (cfg['time'] as String).split(':');
        add(
          DateTime(
            day.year,
            day.month,
            day.day,
            int.parse(p[0]),
            int.parse(p[1]),
          ),
          title,
          body,
          open,
        );
      }

      adhkarRem(
        'remMorning',
        '06:00',
        'أذكار الصباح',
        'ابدأ يومك بذكر الله',
        'morning',
      );
      adhkarRem(
        'remEvening',
        '17:00',
        'أذكار المساء',
        'اختم يومك بذكر الله',
        'evening',
      );
      adhkarRem(
        'remSleep',
        '22:30',
        'أذكار النوم',
        'اذكر الله قبل ما تنام',
        'sleep',
      );
      // صيام الإثنين والخميس: تنبيه مساء اليوم اللي قبله
      if ((g('remMonThu', true) as bool) &&
          (day.weekday == DateTime.sunday ||
              day.weekday == DateTime.wednesday)) {
        add(
          DateTime(day.year, day.month, day.day, 20),
          'صيام بكره ${day.weekday == DateTime.sunday ? 'الاثنين' : 'الخميس'}',
          'نية الصيام من دلوقتي، تقبل الله',
        );
      }
      if (day.weekday == DateTime.friday) {
        final cfg = Map<String, dynamic>.from(
          (g('remKahf', {'on': true, 'time': '08:00'}) as Map),
        );
        if (cfg['on'] as bool) {
          final p = (cfg['time'] as String).split(':');
          add(
            DateTime(
              day.year,
              day.month,
              day.day,
              int.parse(p[0]),
              int.parse(p[1]),
            ),
            'سورة الكهف',
            'نور ما بين الجمعتين، اقرأ سورة الكهف النهارده',
            'kahf',
          );
        }
      }
      final h = hijri(day);
      if ((g('remWhite', true) as bool) && h.d == 12) {
        add(
          DateTime(day.year, day.month, day.day, 20),
          'الأيام البيض',
          'بكره ١٣ ${h.monthName}، بداية الأيام البيض (١٣ و١٤ و١٥)',
        );
      }
      if ((g('remTen', true) as bool) && h.m == 12 && h.d >= 1 && h.d <= 9) {
        add(
          DateTime(day.year, day.month, day.day, 7),
          h.d == 9 ? 'يوم عرفة' : 'العشر الأوائل من ذي الحجة',
          h.d == 9
              ? 'يوم عرفة، صيامه يكفر سنة ماضية وسنة باقية'
              : 'يوم ${arNum(h.d)} من ذي الحجة، أكثروا من التكبير والذكر',
        );
      }
    }
    try {
      await _nativeCh.invokeMethod('scheduleNotifications', {'items': items});
      await _nativeCh.invokeMethod('updateWidget', {
        'lat': lat,
        'lng': lng,
        'city': locName,
        'fajrAngle': method.fajrAngle,
        'ishaAngle': method.ishaAngle,
        'ishaMinutes': method.ishaMinutes,
        'asrFactor': asrFactor,
      });
    } catch (_) {}
  }
}

final app = App();
final openTarget = ValueNotifier<String?>(null);
final azkarKind = ValueNotifier<String>('morning');

Future<void> vibrate([int ms = 15]) async {
  try {
    await _nativeCh.invokeMethod('vibrate', {'ms': ms});
  } catch (_) {}
}

void toast(BuildContext ctx, String msg) {
  ScaffoldMessenger.of(ctx).showSnackBar(
    SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
  );
}

// ---------- الصوت ----------
class AudioCtl extends ChangeNotifier {
  int? surah;
  bool ayahMode = false;
  int ayah = 1;
  bool playing = false;
  bool error = false;
  int position = 0, duration = 0;
  Timer? _poll;
  bool _advancing = false;

  String surahUrl(int n) =>
      'https://cdn.islamic.network/quran/audio-surah/128/ar.alafasy/$n.mp3';
  int globalAyah(int s, int a) {
    var sum = a;
    for (var i = 1; i < s; i++) {
      sum += surahAyahs[i - 1];
    }
    return sum;
  }

  String ayahUrl(int s, int a) =>
      'https://cdn.islamic.network/quran/audio/128/ar.alafasy/${globalAyah(s, a)}.mp3';

  Future<void> playSurah(int n, {int positionMs = 0, String? localPath}) async {
    surah = n;
    ayahMode = false;
    playing = true;
    error = false;
    notifyListeners();
    await _nativeCh.invokeMethod('audioPlay', {
      'src': localPath ?? surahUrl(n),
      'position': positionMs,
    });
    _startPoll();
  }

  Future<void> playAyah(int s, int a) async {
    surah = s;
    ayah = a;
    ayahMode = true;
    playing = true;
    error = false;
    notifyListeners();
    await _nativeCh.invokeMethod('audioPlay', {
      'src': ayahUrl(s, a),
      'position': 0,
    });
    _startPoll();
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 600), (_) async {
      try {
        final st = await _nativeCh.invokeMapMethod<String, dynamic>(
          'audioState',
        );
        if (st == null) return;
        position = (st['position'] as num).toInt();
        duration = (st['duration'] as num).toInt();
        error = (st['error'] as bool?) ?? false;
        final ready = (st['ready'] as bool?) ?? true;
        // أثناء التحميل المشغل لسه مش جاهز: منقلبش الحالة لإيقاف
        playing = ready ? (st['playing'] as bool) : !error;
        if (surah != null && !ayahMode && position > 0) {
          final prev =
              ((app.g('lastListen', {}) as Map)['position'] as num?)?.toInt() ??
              0;
          app.s['lastListen'] = {'surah': surah, 'position': position};
          if ((position - prev).abs() > 5000) app.save();
        }
        if (error && !_advancing) {
          _advancing = true;
          playing = false;
          _poll?.cancel();
          app.save();
          _advancing = false;
        } else if ((st['done'] as bool) && !_advancing) {
          _advancing = true;
          if (ayahMode && surah != null && ayah < surahAyahs[surah! - 1]) {
            await playAyah(surah!, ayah + 1);
          } else {
            playing = false;
            _poll?.cancel();
            app.save();
          }
          _advancing = false;
        }
        notifyListeners();
      } catch (_) {}
    });
  }

  Future<void> toggle() async {
    if (playing) {
      await _nativeCh.invokeMethod('audioPause');
      playing = false;
      app.save();
    } else {
      await _nativeCh.invokeMethod('audioResume');
      playing = true;
      _startPoll();
    }
    notifyListeners();
  }

  Future<void> stop() async {
    await _nativeCh.invokeMethod('audioStop');
    playing = false;
    _poll?.cancel();
    app.save();
    notifyListeners();
  }
}

final audio = AudioCtl();

// ---------- جلب القرآن والتفسير مع الحفظ أوفلاين ----------
List<dynamic>? _bundledQuran;
Future<List<Map<String, dynamic>>?> fetchSurahText(int n) async {
  // النص العثماني مضمّن داخل التطبيق: قراءة أوفلاين من أول فتح
  try {
    _bundledQuran ??=
        jsonDecode(await rootBundle.loadString('assets/quran.json')) as List;
    final ayahs = (_bundledQuran![n - 1] as List)
        .asMap()
        .entries
        .map((e) => {'n': e.key + 1, 't': e.value as String})
        .toList();
    return ayahs.cast<Map<String, dynamic>>();
  } catch (_) {}
  final cached = app.cache['surah_$n'];
  if (cached != null) {
    return (jsonDecode(cached) as List).cast<Map<String, dynamic>>();
  }
  try {
    final client = HttpClient();
    final req = await client.getUrl(
      Uri.parse('https://api.alquran.cloud/v1/surah/$n/quran-uthmani'),
    );
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final j = jsonDecode(body) as Map<String, dynamic>;
    final ayahs = ((j['data'] as Map)['ayahs'] as List)
        .map((a) => {'n': a['numberInSurah'], 't': a['text']})
        .toList();
    app.setCache('surah_$n', jsonEncode(ayahs));
    return ayahs.cast<Map<String, dynamic>>();
  } catch (_) {
    return null;
  }
}

Future<Map<int, String>?> fetchTafsir(int n) async {
  final cached = app.cache['tafsir_$n'];
  if (cached != null) {
    return (jsonDecode(cached) as Map).map(
      (k, v) => MapEntry(int.parse(k.toString()), v.toString()),
    );
  }
  try {
    final client = HttpClient();
    final req = await client.getUrl(
      Uri.parse('https://api.alquran.cloud/v1/surah/$n/ar.muyassar'),
    );
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final j = jsonDecode(body) as Map<String, dynamic>;
    final map = <int, String>{};
    for (final a in ((j['data'] as Map)['ayahs'] as List)) {
      map[a['numberInSurah'] as int] = a['text'] as String;
    }
    app.setCache(
      'tafsir_$n',
      jsonEncode(map.map((k, v) => MapEntry(k.toString(), v))),
    );
    return map;
  } catch (_) {
    return null;
  }
}

// ---------- فحص التحديثات ----------
const appVersion = '1.0.3';
const appVersionCode = 4;
const updateCheckUrl =
    'https://mohamedm999922-rgb.github.io/nadeen/azkar/version.json';

Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  Map<String, dynamic>? info;
  try {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    final req = await client.getUrl(Uri.parse(updateCheckUrl));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 200) {
      info = jsonDecode(body) as Map<String, dynamic>;
    }
    client.close();
  } catch (_) {
    info = null;
  }
  if (!context.mounted) return;
  if (info == null) {
    if (manual) {
      toast(
        context,
        'معرفناش نوصل لفحص التحديثات دلوقتي، اتأكد من النت وحاول تاني',
      );
    }
    return;
  }
  final latestCode = (info['versionCode'] as num?)?.toInt() ?? 0;
  final latestVersion = info['latestVersion']?.toString() ?? '';
  final apkUrl = info['apkUrl']?.toString() ?? '';
  final notes = info['notes']?.toString() ?? '';
  if (latestCode > appVersionCode && apkUrl.isNotEmpty) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('في تحديث جديد: النسخة $latestVersion'),
        content: Text(
          '${notes.isEmpty ? '' : '$notes\n\n'}هتنزّل ملف التحديث وتدوس تثبيت بنفسك، وبياناتك وتقدمك هيفضلوا زي ما هما.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('بعدين'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('تنزيل التحديث'),
            onPressed: () {
              Navigator.pop(ctx);
              _nativeCh.invokeMethod('openUrl', {'url': apkUrl});
            },
          ),
        ],
      ),
    );
  } else if (manual) {
    toast(context, 'انت على أحدث نسخة: $appVersion');
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _nativeCh.setMethodCallHandler((call) async {
    if (call.method == 'openTarget') {
      openTarget.value = call.arguments as String?;
    } else if (call.method == 'backupImported') {
      try {
        final j = jsonDecode(call.arguments as String) as Map<String, dynamic>;
        if (j['app'] == 'azkar' && j['state'] is Map) {
          app.s = Map<String, dynamic>.from(j['state'] as Map);
          app.save();
          app.scheduleNotifications();
        }
      } catch (_) {}
    }
  });
  app.load().then((_) async {
    try {
      final t = await _nativeCh.invokeMethod<String>('consumeOpenTarget');
      if (t != null && t.isNotEmpty) openTarget.value = t;
    } catch (_) {}
  });
  runApp(const AzkarApp());
}

class AzkarApp extends StatelessWidget {
  const AzkarApp({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final dark = app.dark;
        final scheme = ColorScheme.fromSeed(
          seedColor: green2,
          brightness: dark ? Brightness.dark : Brightness.light,
          surface: dark ? const Color(0xFF122B21) : cream,
        );
        return MaterialApp(
          title: 'أذكاري',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: scheme,
            scaffoldBackgroundColor: dark ? const Color(0xFF0A1F18) : creamBg,
            cardTheme: CardThemeData(
              color: dark ? const Color(0xFF122B21) : cream,
              elevation: 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: dark
                      ? const Color(0xFF24443A)
                      : const Color(0xFFE5DCC3),
                ),
              ),
            ),
          ),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear((app.fs / 19).clamp(0.85, 1.6)),
              ),
              child: child ?? const SizedBox(),
            ),
          ),
          home: SplashGate(),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  Timer? _ticker;
  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    openTarget.addListener(_handleOpen);
    if (openTarget.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleOpen());
    }
  }

  void _handleOpen() {
    final t = openTarget.value;
    if (t == null || !mounted) return;
    openTarget.value = null;
    if (t == 'prayer') {
      setState(() => tab = 0);
    } else if (t == 'kahf') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ReaderPage(surah: 18)),
      );
    } else if (['morning', 'evening', 'sleep', 'wake', 'after'].contains(t)) {
      azkarKind.value = t;
      setState(() => tab = 3);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    openTarget.removeListener(_handleOpen);
    super.dispose();
  }

  void go(int i) => setState(() => tab = i);

  @override
  Widget build(BuildContext context) {
    if (!app.ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: green2)),
      );
    }
    final pages = [
      HomePage(go: go),
      QuranPage(),
      TasbihPage(),
      AzkarPage(),
      MorePage(),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'القرآن',
          ),
          NavigationDestination(
            icon: Icon(Icons.fingerprint),
            label: 'المسبحة',
          ),
          NavigationDestination(
            icon: Icon(Icons.wb_sunny_outlined),
            label: 'الأذكار',
          ),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'المزيد'),
        ],
      ),
    );
  }
}

Widget pageWrap(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 760),
    child: child,
  ),
);

class SectionTitle extends StatelessWidget {
  final String t;
  final Widget? trailing;
  const SectionTitle(this.t, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            t,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

// ---------- الرئيسية ----------
class HomePage extends StatefulWidget {
  final void Function(int) go;
  const HomePage({super.key, required this.go});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool editing = false;
  bool? notifGranted;

  @override
  void initState() {
    super.initState();
    _nativeCh
        .invokeMethod<bool>('notifPermission')
        .then((v) {
          if (mounted) setState(() => notifGranted = v ?? true);
        })
        .catchError((_) {});
  }

  static const defaultOrder = [
    'prayer',
    'adhkar',
    'commit',
    'continue',
    'khatma',
    'dua',
    'wird',
  ];

  List<String> get order {
    final o = (app.g('homeOrder', defaultOrder) as List)
        .map((e) => e.toString())
        .where(defaultOrder.contains)
        .toList();
    for (final id in defaultOrder) {
      if (!o.contains(id)) o.add(id);
    }
    return o;
  }

  String? _recentPrayer() {
    final now = DateTime.now();
    final p = app.prayers();
    String? found;
    for (final k in PrayerTimes.order) {
      if (k == 'sunrise') continue;
      final t = p.times[k]!;
      if (now.isAfter(t) && now.difference(t).inMinutes <= 45) {
        found = PrayerTimes.names[k];
      }
    }
    return found;
  }

  double azkarPct(String kind) {
    final list = azkarList(kind);
    final st = Map<String, dynamic>.from((app.g('az', {}) as Map)[kind] ?? {});
    if (st['date'] != todayKey()) return 0;
    final done = Map<String, dynamic>.from((st['done'] ?? {}) as Map);
    var n = 0;
    for (var i = 0; i < list.length; i++) {
      final left = done['$i'];
      if (left != null && (left as num) <= 0) n++;
    }
    return list.isEmpty ? 0 : n / list.length;
  }

  Widget cardFor(String id) {
    switch (id) {
      case 'prayer':
        return _prayerCard();
      case 'adhkar':
        return _adhkarCard();
      case 'commit':
        return _commitCard();
      case 'continue':
        return _continueCard();
      case 'khatma':
        return _khatmaCard();
      case 'dua':
        return _duaCard();
      case 'wird':
        return _wirdCard();
      default:
        return const SizedBox();
    }
  }

  Widget _prayerCard() {
    final now = DateTime.now();
    final p = app.prayers();
    final tomorrow = app.prayers(now.add(const Duration(days: 1)));
    final next = p.next(now, tomorrow)!;
    final diff = next.value.difference(now);
    final remain = diff.inHours > 0
        ? 'باقي ${arNum(diff.inHours)} ساعة و${arNum(diff.inMinutes % 60)} دقيقة'
        : 'باقي ${arNum(diff.inMinutes)} دقيقة';
    return Card(
      color: green,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'مواقيت الصلاة — ${app.locName}',
                    style: const TextStyle(
                      color: cream,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.place_outlined, color: gold),
                  tooltip: 'المكان',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LocationPage()),
                  ),
                ),
              ],
            ),
            Text(
              'الصلاة الجاية: ${PrayerTimes.names[next.key]}',
              style: const TextStyle(color: gold, fontSize: 16),
            ),
            Text(
              arNum(fmtTime(next.value)),
              style: const TextStyle(
                color: cream,
                fontSize: 40,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(remain, style: const TextStyle(color: cream)),
            const Divider(color: gold),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final k in PrayerTimes.order)
                  Column(
                    children: [
                      Text(
                        PrayerTimes.names[k]!,
                        style: TextStyle(
                          color: k == next.key ? gold : cream,
                          fontWeight: k == next.key
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      Text(
                        arNum(fmtTime(p.times[k]!)),
                        style: TextStyle(
                          color: k == next.key ? gold : cream,
                          fontWeight: k == next.key
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _adhkarCard() {
    Widget ring(String label, double pct, String kind) => InkWell(
      onTap: () => widget.go(3),
      child: Column(
        children: [
          SizedBox(
            width: 84,
            height: 84,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: pct,
                  strokeWidth: 8,
                  color: green2,
                  backgroundColor: const Color(0xFFE5DCC3),
                ),
                Center(
                  child: Text(
                    '${arNum((pct * 100).round())}٪',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(label),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Expanded(
              child: ring('أذكار الصباح', azkarPct('morning'), 'morning'),
            ),
            Expanded(
              child: ring('أذكار المساء', azkarPct('evening'), 'evening'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _commitCard() {
    final days = app.activeDaysThisMonth();
    final tasbih = app.monthSum('t') + app.monthSum('a');
    return Card(
      child: ListTile(
        leading: const Icon(Icons.favorite_outline, color: green2, size: 32),
        title: Text('أيام التزامك هذا الشهر: ${arNum(days)} يوم'),
        subtitle: Text(
          'ذكر هذا الشهر: ${arNum(tasbih)} • صفحات قراءة: ${arNum(app.monthSum('p'))}\nمن غير عدّاد يصفّر، كل يوم بتذكر فيه بيتحسب لك.',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_left),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MonthlyReportPage()),
        ),
      ),
    );
  }

  Widget _continueCard() {
    final b = app.g('bookmark', null) as Map?;
    final listen = app.g('lastListen', null) as Map?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'القرآن الكريم',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (b != null)
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReaderPage(
                      surah: (b['surah'] as num).toInt(),
                      ayah: (b['ayah'] as num).toInt(),
                    ),
                  ),
                ),
                icon: const Icon(Icons.bookmark),
                label: Text(
                  'كمّل من مكانك: سورة ${surahNames[(b['surah'] as num).toInt() - 1]} آية ${arNum(b['ayah'])}',
                ),
              )
            else
              FilledButton.icon(
                onPressed: () => widget.go(1),
                icon: const Icon(Icons.menu_book),
                label: const Text('افتح المصحف'),
              ),
            if (listen != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  final s = (listen['surah'] as num).toInt();
                  audio.playSurah(
                    s,
                    positionMs: (listen['position'] as num).toInt(),
                  );
                  toast(context, 'بنكمّل استماع سورة ${surahNames[s - 1]}');
                },
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  'كمّل الاستماع: سورة ${surahNames[(listen['surah'] as num).toInt() - 1]}',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _khatmaCard() {
    final k = Map<String, dynamic>.from(app.g('khatma', {}) as Map);
    final page = ((k['page'] ?? 0) as num).toInt();
    final pct = page / 604;
    return Card(
      child: ListTile(
        leading: const Icon(
          Icons.auto_stories_outlined,
          color: green2,
          size: 32,
        ),
        title: Text(
          page == 0
              ? 'ابدأ ختمة جديدة'
              : 'ختمتك: صفحة ${arNum(page)} من ٦٠٤ (${arNum((pct * 100).round())}٪)',
        ),
        subtitle: page == 0
            ? const Text('خطة بعدد أيام وإعادة جدولة تلقائية لو انشغلت')
            : LinearProgressIndicator(value: pct, color: gold),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const KhatmaPage()),
        ),
      ),
    );
  }

  Widget _duaCard() {
    final d = duas[DateTime.now().day % duas.length];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'دعاء اليوم',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(d.t, style: const TextStyle(fontSize: 19, height: 1.8)),
          ],
        ),
      ),
    );
  }

  Widget _wirdCard() {
    final h = app.hijri();
    final idx = h.m == 9
        ? 1
        : (h.m == 12 && h.d <= 10)
        ? 2
        : 0;
    final w = wirds[idx];
    return Card(
      child: ListTile(
        leading: const Icon(Icons.spa_outlined, color: green2, size: 32),
        title: Text(w.name),
        subtitle: Text(w.desc),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => WirdPage(index: idx)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final h = app.hijri(now);
    final occ = hijriOccasion(h);
    final ids = order;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: green,
        foregroundColor: cream,
        toolbarHeight: 78,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'أذكاري',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24),
            ),
            Text(
              '${arNum(h.d)} ${h.monthName} ${arNum(h.y)} هـ • ${app.locName}',
              style: const TextStyle(color: gold, fontSize: 13),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(editing ? Icons.check : Icons.swap_vert),
            tooltip: editing ? 'خلصت الترتيب' : 'رتّب كروت الرئيسية',
            onPressed: () => setState(() => editing = !editing),
          ),
          IconButton(
            icon: Icon(app.dark ? Icons.light_mode : Icons.dark_mode),
            tooltip: 'المظهر',
            onPressed: () {
              app.s['dark'] = !app.dark;
              app.save();
            },
          ),
        ],
      ),
      body: pageWrap(
        editing
            ? ReorderableListView(
                padding: const EdgeInsets.all(12),
                header: const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'اسحب الكروت ورتبها حسب أولويتك، وبعدين دوس علامة الصح فوق.',
                  ),
                ),
                onReorder: (oldI, newI) {
                  if (newI > oldI) newI--;
                  final list = order;
                  final item = list.removeAt(oldI);
                  list.insert(newI, item);
                  app.s['homeOrder'] = list;
                  app.save();
                },
                children: [
                  for (final id in ids)
                    Container(key: ValueKey(id), child: cardFor(id)),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (notifGranted == false)
                    Card(
                      color: gold.withValues(alpha: 0.2),
                      child: ListTile(
                        leading: const Icon(
                          Icons.notifications_off_outlined,
                          color: green,
                        ),
                        title: const Text(
                          'فعّل تنبيهات الأذكار',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text(
                          'تنبيهات الصباح والمساء هي اللي هتفكرك ترجع للبرنامج كل يوم',
                        ),
                        trailing: FilledButton(
                          onPressed: () async {
                            await _nativeCh.invokeMethod(
                              'requestPermissions',
                              {},
                            );
                            await Future.delayed(const Duration(seconds: 1));
                            final v = await _nativeCh.invokeMethod<bool>(
                              'notifPermission',
                            );
                            if (mounted)
                              setState(() => notifGranted = v ?? false);
                            app.scheduleNotifications();
                          },
                          child: const Text('تفعيل'),
                        ),
                      ),
                    ),
                  if (_recentPrayer() != null)
                    Card(
                      color: green,
                      child: ListTile(
                        leading: const Icon(Icons.mosque, color: gold),
                        title: Text(
                          'أذكار بعد صلاة ${_recentPrayer()}',
                          style: const TextStyle(
                            color: cream,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          'دوس وابدأ أذكار ما بعد الصلاة',
                          style: TextStyle(color: gold),
                        ),
                        onTap: () {
                          azkarKind.value = 'after';
                          widget.go(3);
                        },
                      ),
                    ),
                  if (now.weekday == DateTime.friday)
                    Card(
                      color: green,
                      child: ListTile(
                        leading: const Icon(Icons.menu_book, color: gold),
                        title: const Text(
                          'سورة الكهف — نور ما بين الجمعتين',
                          style: TextStyle(
                            color: cream,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          'اقرأ سورة الكهف النهارده',
                          style: TextStyle(color: gold),
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ReaderPage(surah: 18),
                          ),
                        ),
                      ),
                    ),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.calendar_month_outlined,
                        color: green2,
                        size: 32,
                      ),
                      title: Text(
                        '${weekDays[now.weekday - 1]} ${arNum(now.day)} ${gregMonths[now.month - 1]} ${arNum(now.year)}',
                      ),
                      subtitle: Text(
                        '${arNum(h.d)} ${h.monthName} ${arNum(h.y)} هـ${occ != null ? ' • $occ' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CalendarPage()),
                      ),
                    ),
                  ),
                  for (final id in ids) cardFor(id),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'إعداد محمد مجدي',
                        style: TextStyle(
                          color: gold,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ---------- المسبحة ----------
List<String> tasbihAll() => [
  ...tasbihPresets,
  ...((app.g('customDhikr', []) as List).map((e) => e.toString())),
];

// العدّ يقرأ الحالة الحالية من app كل دوسة، مش قيم ملتقطة وقت بناء
// الشاشة — قبل كده جلسة التسبيح كانت ماسكة الرقم القديم فكل دوسة
// ترجع لنفس الرقم ومش بتعدّ.
const fullTasbihNames = ['سبحان الله', 'الحمد لله', 'الله أكبر'];
const fullTasbihTargets = [33, 33, 34];

bool get fullTasbihOn => app.g('tasbihFull', false) == true;

void tasbihTap(BuildContext context) {
  if (fullTasbihOn) {
    var step = ((app.g('fullStep', 0) as num).toInt()).clamp(0, 2);
    var count = ((app.g('fullCount', 0) as num).toInt()) + 1;
    final vibOn = app.g('tasbihVibrate', true) as bool;
    app.log('t', 1);
    final today = Map<String, dynamic>.from(app.g('fullToday', {}) as Map);
    if (today['date'] != todayKey()) {
      today['date'] = todayKey();
      today['count'] = 0;
    }
    today['count'] = ((today['count'] ?? 0) as num).toInt() + 1;
    app.s['fullToday'] = today;
    if (count >= fullTasbihTargets[step]) {
      if (step == 2) {
        app.s['fullRounds'] = ((app.g('fullRounds', 0) as num).toInt()) + 1;
        step = 0;
        count = 0;
        if (vibOn) {
          _nativeCh.invokeMethod('vibratePattern', {
            'pattern': [0, 150, 80, 150, 80, 300],
          });
        }
        toast(context, 'كملت التسبيحة الكاملة ١٠٠ — تقبل الله');
      } else {
        step += 1;
        count = 0;
        if (vibOn) {
          _nativeCh.invokeMethod('vibratePattern', {
            'pattern': [0, 120, 70, 120],
          });
        }
        toast(context, 'دلوقتي: ${fullTasbihNames[step]}');
      }
    } else if (vibOn) {
      vibrate(10);
    }
    app.s['fullStep'] = step;
    app.s['fullCount'] = count;
    app.save();
    return;
  }
  final all = tasbihAll();
  final idx = ((app.g('tasbihIdx', 0) as num).toInt()).clamp(0, all.length - 1);
  final counts = Map<String, dynamic>.from(app.g('counts', {}) as Map);
  final totals = Map<String, dynamic>.from(app.g('totals', {}) as Map);
  final target = (app.g('target', 33) as num).toInt();
  var c = ((counts['$idx'] ?? 0) as num).toInt() + 1;
  totals['$idx'] = ((totals['$idx'] ?? 0) as num).toInt() + 1;
  app.log('t', 1);
  final vibOn = app.g('tasbihVibrate', true) as bool;
  if (vibOn) {
    if (c == 100) {
      _nativeCh.invokeMethod('vibratePattern', {
        'pattern': [0, 120, 70, 120, 70, 220],
      });
    } else if (c == 33) {
      _nativeCh.invokeMethod('vibratePattern', {
        'pattern': [0, 90, 70, 90],
      });
    } else if (target > 0 && c == target) {
      vibrate(170);
    } else {
      vibrate(10);
    }
  }
  if (target > 0 && c == target) {
    toast(context, 'كملت ${arNum(target)} — تقبل الله');
  }
  if (target > 0 && c > target) c = 1;
  counts['$idx'] = c;
  app.s['counts'] = counts;
  app.s['totals'] = totals;
  app.save();
}

class _TasbihCounter extends StatelessWidget {
  final bool full;
  const _TasbihCounter({this.full = false});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final all = tasbihAll();
        final idx = ((app.g('tasbihIdx', 0) as num).toInt()).clamp(
          0,
          all.length - 1,
        );
        final counts = Map<String, dynamic>.from(app.g('counts', {}) as Map);
        final count = fullTasbihOn
            ? ((app.g('fullCount', 0) as num).toInt())
            : ((counts['$idx'] ?? 0) as num).toInt();
        final target = fullTasbihOn
            ? fullTasbihTargets[((app.g('fullStep', 0) as num).toInt()).clamp(
                0,
                2,
              )]
            : (app.g('target', 33) as num).toInt();
        return GestureDetector(
          onTap: () => tasbihTap(context),
          child: Container(
            width: full ? 300 : 250,
            height: full ? 300 : 250,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: green,
              border: Border.all(color: gold, width: 6),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  arNum(count),
                  style: const TextStyle(
                    color: cream,
                    fontSize: 64,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  target > 0 ? 'من ${arNum(target)}' : 'سبّح براحتك',
                  style: const TextStyle(color: gold, fontSize: 17),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class TasbihPage extends StatelessWidget {
  const TasbihPage({super.key});

  List<String> get all => tasbihAll();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final idx = ((app.g('tasbihIdx', 0) as num).toInt()).clamp(
          0,
          all.length - 1,
        );
        final counts = Map<String, dynamic>.from(app.g('counts', {}) as Map);
        final totals = Map<String, dynamic>.from(app.g('totals', {}) as Map);
        final count = ((counts['$idx'] ?? 0) as num).toInt();
        final target = (app.g('target', 33) as num).toInt();
        final fullStep = ((app.g('fullStep', 0) as num).toInt()).clamp(0, 2);
        final fullToday = Map<String, dynamic>.from(
          app.g('fullToday', {}) as Map,
        );
        final fullTodayCount = fullToday['date'] == todayKey()
            ? ((fullToday['count'] ?? 0) as num).toInt()
            : 0;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: green,
            foregroundColor: cream,
            title: const Text('المسبحة'),
          ),
          body: pageWrap(
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  color: fullTasbihOn ? green : null,
                  child: SwitchListTile(
                    title: Text(
                      'التسبيحة الكاملة',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 19,
                        color: fullTasbihOn ? cream : null,
                      ),
                    ),
                    subtitle: Text(
                      'سبحان الله ٣٣ ← الحمد لله ٣٣ ← الله أكبر ٣٤ = ١٠٠، بتنتقل لوحدها وتهتز عند كل انتقال\n'
                      'جولات كاملة: ${arNum(app.g('fullRounds', 0))} • إجمالي النهاردة: ${arNum(fullTodayCount)}',
                      style: TextStyle(color: fullTasbihOn ? gold : null),
                    ),
                    value: fullTasbihOn,
                    onChanged: (v) {
                      app.s['tasbihFull'] = v;
                      app.save();
                      toast(
                        context,
                        v
                            ? 'التسبيحة الكاملة شغالة: ابدأ بسبحان الله'
                            : 'رجعنا للمسبحة العادية',
                      );
                    },
                  ),
                ),
                if (fullTasbihOn)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 3; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Chip(
                              label: Text(
                                '${fullTasbihNames[i]} ${arNum(fullTasbihTargets[i])}',
                              ),
                              backgroundColor: i == fullStep ? gold : null,
                              labelStyle: TextStyle(
                                fontWeight: i == fullStep
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  fullTasbihOn ? fullTasbihNames[fullStep] : all[idx],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 14),
                const Center(child: _TasbihCounter()),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    fullTasbihOn
                        ? 'جولات كاملة: ${arNum(app.g('fullRounds', 0))} • إجمالي النهاردة: ${arNum(fullTodayCount)}'
                        : 'إجمالي هذا الذكر: ${arNum(totals['$idx'] ?? 0)}${target > 0 ? ' • جولات كاملة: ${arNum(((totals['$idx'] ?? 0) as num) ~/ target)}' : ''}',
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < all.length; i++)
                      ChoiceChip(
                        label: Text(all[i]),
                        selected: i == idx,
                        onSelected: (_) {
                          app.s['tasbihIdx'] = i;
                          app.save();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final t in [33, 99, 100, 1000, 0])
                      ChoiceChip(
                        label: Text(t == 0 ? 'من غير هدف' : 'هدف ${arNum(t)}'),
                        selected: target == t,
                        onSelected: (_) {
                          app.s['target'] = t;
                          app.save();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        if (fullTasbihOn) {
                          var fc = ((app.g('fullCount', 0) as num).toInt());
                          var fs2 = ((app.g('fullStep', 0) as num).toInt())
                              .clamp(0, 2);
                          if (fc > 0) {
                            fc -= 1;
                          } else if (fs2 > 0) {
                            fs2 -= 1;
                            fc = fullTasbihTargets[fs2] - 1;
                          }
                          app.s['fullCount'] = fc;
                          app.s['fullStep'] = fs2;
                          app.save();
                          return;
                        }
                        final freshCounts = Map<String, dynamic>.from(
                          app.g('counts', {}) as Map,
                        );
                        final freshTotals = Map<String, dynamic>.from(
                          app.g('totals', {}) as Map,
                        );
                        final freshCount = ((freshCounts['$idx'] ?? 0) as num)
                            .toInt();
                        if (freshCount > 0) {
                          freshCounts['$idx'] = freshCount - 1;
                          freshTotals['$idx'] = math.max(
                            0,
                            ((freshTotals['$idx'] ?? 0) as num).toInt() - 1,
                          );
                          app.s['counts'] = freshCounts;
                          app.s['totals'] = freshTotals;
                          app.save();
                        }
                      },
                      icon: const Icon(Icons.undo),
                      label: const Text('تراجع'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        if (fullTasbihOn) {
                          app.s['fullStep'] = 0;
                          app.s['fullCount'] = 0;
                        } else {
                          final freshCounts = Map<String, dynamic>.from(
                            app.g('counts', {}) as Map,
                          );
                          freshCounts['$idx'] = 0;
                          app.s['counts'] = freshCounts;
                        }
                        app.save();
                        toast(context, 'اتصفّر العدّاد');
                      },
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('تصفير'),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _FocusPage()),
                      ),
                      icon: const Icon(Icons.fullscreen),
                      label: const Text('جلسة كاملة'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  title: const Text('اهتزاز العدّ'),
                  subtitle: const Text(
                    'اهتزاز خفيف مع كل عدّة، ومميز عند ٣٣ وعند ١٠٠ عشان تسبّح من غير ما تبص',
                  ),
                  value: app.g('tasbihVibrate', true) as bool,
                  onChanged: (v) {
                    app.s['tasbihVibrate'] = v;
                    app.save();
                  },
                ),
                const SizedBox(height: 8),
                _AddField(
                  hint: 'ذكر من عندك…',
                  button: 'إضافة ذكر',
                  onAdd: (v) {
                    final custom = (app.g('customDhikr', []) as List)
                        .map((e) => e.toString())
                        .toList();
                    custom.add(v);
                    app.s['customDhikr'] = custom;
                    app.s['tasbihIdx'] =
                        tasbihPresets.length + custom.length - 1;
                    app.save();
                    toast(context, 'اتضاف الذكر');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FocusPage extends StatelessWidget {
  const _FocusPage();
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final all = tasbihAll();
        final idx = ((app.g('tasbihIdx', 0) as num).toInt()).clamp(
          0,
          all.length - 1,
        );
        return Scaffold(
          backgroundColor: green,
          appBar: AppBar(
            backgroundColor: green,
            foregroundColor: cream,
            title: const Text('جلسة تسبيح'),
          ),
          body: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    fullTasbihOn
                        ? fullTasbihNames[((app.g('fullStep', 0) as num)
                                  .toInt())
                              .clamp(0, 2)]
                        : all[idx],
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: cream,
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                      height: 1.7,
                    ),
                  ),
                ),
                const _TasbihCounter(full: true),
                const SizedBox(height: 16),
                const Text(
                  'دوس على الدايرة للعدّ',
                  style: TextStyle(color: gold),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AddField extends StatefulWidget {
  final String hint, button;
  final void Function(String) onAdd;
  const _AddField({
    required this.hint,
    required this.button,
    required this.onAdd,
  });
  @override
  State<_AddField> createState() => _AddFieldState();
}

class _AddFieldState extends State<_AddField> {
  final ctl = TextEditingController();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: ctl,
          decoration: InputDecoration(
            hintText: widget.hint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      const SizedBox(width: 8),
      FilledButton(
        onPressed: () {
          final v = ctl.text.trim();
          if (v.isEmpty) return;
          widget.onAdd(v);
          ctl.clear();
        },
        child: Text(widget.button),
      ),
    ],
  );
}

// ---------- الأذكار والأدعية والأوراد ----------
class AzkarPage extends StatefulWidget {
  const AzkarPage({super.key});
  @override
  State<AzkarPage> createState() => _AzkarPageState();
}

class _AzkarPageState extends State<AzkarPage> {
  String kind = 'morning';
  static const kinds = {
    'morning': 'الصباح',
    'evening': 'المساء',
    'after': 'بعد الصلاة',
    'sleep': 'النوم',
    'wake': 'الاستيقاظ',
    'hisn': 'حصن المسلم',
    'custom': 'أذكاري الخاصة',
    'duas': 'الأدعية',
    'wirds': 'الأوراد',
  };

  @override
  void initState() {
    super.initState();
    kind = azkarKind.value;
    azkarKind.addListener(_onKind);
  }

  void _onKind() {
    if (mounted && kinds.containsKey(azkarKind.value)) {
      setState(() => kind = azkarKind.value);
    }
  }

  @override
  void dispose() {
    azkarKind.removeListener(_onKind);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: green,
        foregroundColor: cream,
        title: const Text('الأذكار والأدعية'),
      ),
      body: pageWrap(
        Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  for (final e in kinds.entries)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(e.value),
                        selected: kind == e.key,
                        onSelected: (_) => setState(() => kind = e.key),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: kind == 'duas'
                  ? const DuasView()
                  : kind == 'wirds'
                  ? const WirdsView()
                  : kind == 'hisn'
                  ? const HisnView()
                  : kind == 'custom'
                  ? const CustomAzkarView()
                  : ZikrListView(kind: kind),
            ),
          ],
        ),
      ),
    );
  }
}

class ZikrListView extends StatelessWidget {
  final String kind;
  final List<Zikr>? items;
  final String progressKey;
  const ZikrListView({super.key, required this.kind, this.items})
    : progressKey = kind;
  const ZikrListView.wird({
    super.key,
    required this.kind,
    required this.items,
    required this.progressKey,
  });

  @override
  Widget build(BuildContext context) {
    final list = items ?? azkarList(kind);
    final az = Map<String, dynamic>.from(app.g('az', {}) as Map);
    var st = Map<String, dynamic>.from((az[progressKey] ?? {}) as Map);
    if (st['date'] != todayKey()) {
      st = {'date': todayKey(), 'done': {}};
    }
    final done = Map<String, dynamic>.from((st['done'] ?? {}) as Map);
    var doneItems = 0;
    for (var i = 0; i < list.length; i++) {
      final left = done['$i'];
      if (left != null && (left as num) <= 0) doneItems++;
    }
    final favs = (app.g('favs', []) as List).map((e) => e.toString()).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'خلصت ${arNum(doneItems)} من ${arNum(list.length)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                az[progressKey] = {'date': todayKey(), 'done': {}};
                app.s['az'] = az;
                app.save();
              },
              icon: const Icon(Icons.restart_alt),
              label: const Text('من الأول'),
            ),
          ],
        ),
        LinearProgressIndicator(
          value: list.isEmpty ? 0 : doneItems / list.length,
          color: gold,
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < list.length; i++)
          Builder(
            builder: (context) {
              final z = list[i];
              final left = done['$i'] == null
                  ? z.n
                  : (done['$i'] as num).toInt();
              final finished = left <= 0;
              final favKey = '$progressKey$i';
              return Opacity(
                opacity: finished ? 0.45 : 1,
                child: Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: finished
                        ? null
                        : () {
                            done['$i'] = left - 1;
                            st['done'] = done;
                            az[progressKey] = st;
                            app.s['az'] = az;
                            app.log('a', 1);
                            vibrate();
                            if (left - 1 <= 0) {
                              vibrate(140);
                              final allDone = list.asMap().entries.every((e) {
                                final l = done['${e.key}'];
                                return l != null && (l as num) <= 0;
                              });
                              if (allDone) {
                                toast(context, 'كملت كل الأذكار، تقبل الله');
                              }
                            }
                            app.save();
                          },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            z.t,
                            style: const TextStyle(fontSize: 19, height: 1.9),
                          ),
                          if (z.v != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              z.v!,
                              style: const TextStyle(
                                color: gold,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Chip(
                                label: Text(
                                  finished
                                      ? 'تم'
                                      : 'باقي ${arNum(left)} من ${arNum(z.n)}',
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                icon: Icon(
                                  favs.contains(favKey)
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  color: favs.contains(favKey)
                                      ? Colors.red
                                      : null,
                                ),
                                onPressed: () {
                                  if (favs.contains(favKey)) {
                                    favs.remove(favKey);
                                  } else {
                                    favs.add(favKey);
                                  }
                                  app.s['favs'] = favs;
                                  app.save();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class DuasView extends StatefulWidget {
  const DuasView({super.key});
  @override
  State<DuasView> createState() => _DuasViewState();
}

class _DuasViewState extends State<DuasView> {
  String cat = 'الكل';
  String q = '';

  List<Dua> get all => [
    ...duas,
    ...((app.g('customDuas', []) as List).map(
      (e) => Dua('أدعيتي', e.toString()),
    )),
  ];

  @override
  Widget build(BuildContext context) {
    final favs = (app.g('favs', []) as List).map((e) => e.toString()).toList();
    final cats = [
      'الكل',
      'المفضلة',
      ...{for (final d in all) d.c},
    ];
    final shown = all.where((d) {
      final inCat =
          cat == 'الكل' ||
          (cat == 'المفضلة' ? favs.contains('dua${d.t}') : d.c == cat);
      return inCat && (q.isEmpty || d.t.contains(q));
    }).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SectionTitle('بماذا تشعر؟'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in feelings)
              ActionChip(
                label: Text(f[0]),
                onPressed: () => setState(() => cat = f[1]),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            hintText: 'ابحث في الأدعية…',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => q = v.trim()),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in cats)
              ChoiceChip(
                label: Text(c),
                selected: cat == c,
                onSelected: (_) => setState(() => cat = c),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('مفيش دعاء مطابق، جرّب كلمة تانية.'),
            ),
          ),
        for (final d in shown)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Chip(label: Text(d.c)),
                  const SizedBox(height: 8),
                  Text(d.t, style: const TextStyle(fontSize: 19, height: 1.9)),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: d.t));
                          if (context.mounted) toast(context, 'اتنسخ');
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('نسخ'),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            _nativeCh.invokeMethod('shareText', {'text': d.t}),
                        icon: const Icon(Icons.share),
                        label: const Text('مشاركة'),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(
                          favs.contains('dua${d.t}')
                              ? Icons.favorite
                              : Icons.favorite_border,
                          color: favs.contains('dua${d.t}') ? Colors.red : null,
                        ),
                        onPressed: () {
                          final k = 'dua${d.t}';
                          if (favs.contains(k)) {
                            favs.remove(k);
                          } else {
                            favs.add(k);
                          }
                          app.s['favs'] = favs;
                          app.save();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        _AddField(
          hint: 'دعاء من عندك…',
          button: 'حفظ الدعاء',
          onAdd: (v) {
            final custom = (app.g('customDuas', []) as List)
                .map((e) => e.toString())
                .toList();
            custom.add(v);
            app.s['customDuas'] = custom;
            app.save();
            toast(context, 'اتحفظ دعاءك');
          },
        ),
      ],
    );
  }
}

class WirdsView extends StatelessWidget {
  const WirdsView({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (var i = 0; i < wirds.length; i++)
          Card(
            child: ListTile(
              leading: const Icon(Icons.spa_outlined, color: green2, size: 32),
              title: Text(wirds[i].name),
              subtitle: Text(wirds[i].desc),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => WirdPage(index: i)),
              ),
            ),
          ),
      ],
    );
  }
}

class WirdPage extends StatelessWidget {
  final int index;
  const WirdPage({super.key, required this.index});
  @override
  Widget build(BuildContext context) {
    final w = wirds[index];
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          backgroundColor: green,
          foregroundColor: cream,
          title: Text(w.name),
        ),
        body: pageWrap(
          ZikrListView.wird(
            kind: 'wird',
            items: w.items,
            progressKey: 'wird$index',
          ),
        ),
      ),
    );
  }
}

// ---------- القرآن ----------
class QuranPage extends StatefulWidget {
  const QuranPage({super.key});
  @override
  State<QuranPage> createState() => _QuranPageState();
}

class _QuranPageState extends State<QuranPage> {
  String q = '';
  String norm(String s) => s.replaceAll(RegExp(r'[ً-ٰٟ]'), '');

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([app, audio]),
      builder: (context, _) {
        final read = (app.g('readSurahs', []) as List)
            .map((e) => (e as num).toInt())
            .toSet();
        final bookmark = app.g('bookmark', null) as Map?;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: green,
            foregroundColor: cream,
            title: const Text('القرآن الكريم'),
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: 'بحث في المصحف',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const QuranSearchPage()),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.download_outlined),
                tooltip: 'السورة المحملة',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DownloadsPage()),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.auto_stories_outlined),
                tooltip: 'الختمة',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const KhatmaPage()),
                ),
              ),
            ],
          ),
          body: pageWrap(
            ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (bookmark != null)
                  Card(
                    color: green,
                    child: ListTile(
                      leading: const Icon(Icons.bookmark, color: gold),
                      title: Text(
                        'كمّل من مكانك: سورة ${surahNames[(bookmark['surah'] as num).toInt() - 1]} آية ${arNum(bookmark['ayah'])}',
                        style: const TextStyle(color: cream),
                      ),
                      onTap: () async {
                        final pg = bookmark['page'] != null
                            ? (bookmark['page'] as num).toInt()
                            : await mushafPageOf(
                                (bookmark['surah'] as num).toInt(),
                                (bookmark['ayah'] as num).toInt(),
                              );
                        if (context.mounted) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MushafReaderPage(initialPage: pg),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'ابحث عن سورة بالاسم أو الرقم…',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => q = v.trim()),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.menu_book),
                  label: Text(
                    'قراءة بالصفحات زي المصحف — صفحة ${arNum(app.g('lastPage', 1))} من ٦٠٤',
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MushafReaderPage(
                        initialPage: (app.g('lastPage', 1) as num).toInt(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if ((app.g('bookmarks', []) as List).isNotEmpty) ...[
                  const SectionTitle('علاماتي المرجعية'),
                  for (final b in (app.g('bookmarks', []) as List))
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.bookmark, color: gold),
                        title: Text(
                          'سورة ${surahNames[((b as Map)['surah'] as num).toInt() - 1]} آية ${arNum(b['ayah'])}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'حذف العلامة',
                          onPressed: () {
                            final list = (app.g('bookmarks', []) as List)
                                .toList();
                            list.remove(b);
                            app.s['bookmarks'] = list;
                            app.save();
                            setState(() {});
                          },
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReaderPage(
                              surah: (b['surah'] as num).toInt(),
                              ayah: (b['ayah'] as num).toInt(),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                Text(
                  'قرأت ${arNum(read.length)} من ١١٤ سورة',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                for (var n = 1; n <= 114; n++)
                  if (q.isEmpty ||
                      norm(surahNames[n - 1]).contains(norm(q)) ||
                      '$n' == q)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: green,
                          child: Text(
                            arNum(n),
                            style: const TextStyle(color: cream, fontSize: 13),
                          ),
                        ),
                        title: Text(
                          'سورة ${surahNames[n - 1]}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          '${surahMedinan.contains(n) ? 'مدنية' : 'مكية'} • ${arNum(surahAyahs[n - 1])} آية',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (read.contains(n))
                              const Icon(
                                Icons.check_circle,
                                color: green2,
                                size: 20,
                              ),
                            IconButton(
                              icon: Icon(
                                audio.surah == n && audio.playing
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_fill,
                              ),
                              color: green2,
                              iconSize: 34,
                              tooltip: 'استماع لسورة ${surahNames[n - 1]}',
                              onPressed: () async {
                                if (audio.surah == n &&
                                    (audio.playing || audio.position > 0)) {
                                  await audio.toggle();
                                } else {
                                  await audio.playSurah(n);
                                  if (context.mounted) {
                                    toast(
                                      context,
                                      'استماع لسورة ${surahNames[n - 1]} بصوت مشاري العفاسي',
                                    );
                                  }
                                }
                                setState(() {});
                              },
                            ),
                            const Icon(Icons.chevron_left),
                          ],
                        ),
                        onTap: () async {
                          final pg = await mushafPageOf(n, 1);
                          if (context.mounted) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    MushafReaderPage(initialPage: pg),
                              ),
                            );
                          }
                        },
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------- قارئ المصحف بالصفحات (٦٠٤ صفحة) ----------
List<List<int>>? _pageRefs;
Future<List<List<int>>> loadPageRefs() async {
  if (_pageRefs != null) return _pageRefs!;
  final raw =
      jsonDecode(await rootBundle.loadString('assets/pages.json')) as List;
  _pageRefs = raw.map((e) => [(e as List)[0] as int, e[1] as int]).toList();
  return _pageRefs!;
}

/// رقم صفحة المصحف المدني اللي فيها الآية (تقسيم AlQuran Cloud meta).
Future<int> mushafPageOf(int surah, int ayah) async {
  final refs = await loadPageRefs();
  var page = 1;
  for (var i = 0; i < refs.length; i++) {
    final r = refs[i];
    if (r[0] < surah || (r[0] == surah && r[1] <= ayah)) page = i + 1;
  }
  return page;
}

String mushafClean(int surah, Map<String, dynamic> a) {
  var t = (a['t'] as String).replaceAll('\uFEFF', '').trim();
  if (a['n'] == 1 && surah != 1 && surah != 9) {
    final words = t.split(' ');
    if (words.length > 4 &&
        normArabic(words.take(4).join(' ')) == 'بسم الله الرحمن الرحيم') {
      t = words.skip(4).join(' ');
    }
  }
  return t;
}

class MushafReaderPage extends StatefulWidget {
  final int initialPage;
  const MushafReaderPage({super.key, this.initialPage = 1});
  @override
  State<MushafReaderPage> createState() => _MushafReaderPageState();
}

class _MushafReaderPageState extends State<MushafReaderPage> {
  late final PageController _ctl = PageController(
    initialPage: widget.initialPage - 1,
  );
  late int page = widget.initialPage;
  bool menu = false;
  List<List<int>>? refs;
  final _recs = <String, TapGestureRecognizer>{};
  int? highlightSurah;
  int? highlightAyah;

  @override
  void initState() {
    super.initState();
    app.log('o', 1);
    loadPageRefs().then((r) {
      if (mounted) setState(() => refs = r);
    });
    audio.addListener(_onAudio);
  }

  @override
  void dispose() {
    audio.removeListener(_onAudio);
    for (final r in _recs.values) {
      r.dispose();
    }
    _ctl.dispose();
    super.dispose();
  }

  void _onAudio() {
    if (!mounted) return;
    if (audio.ayahMode && audio.surah != null) {
      highlightSurah = audio.surah;
      highlightAyah = audio.ayah;
      mushafPageOf(audio.surah!, audio.ayah).then((pg) {
        if (mounted && pg != page) {
          _ctl.animateToPage(
            pg - 1,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOut,
          );
        }
      });
    }
    setState(() {});
  }

  void _goPage(int pg) {
    final target = pg.clamp(1, 604);
    _ctl.animateToPage(
      target - 1,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  (int, int) get _firstRef =>
      refs == null ? (1, 1) : (refs![page - 1][0], refs![page - 1][1]);
  int get _juz => juzPages.lastIndexWhere((p) => p <= page) + 1;
  static const _juzNames = [
    'الأول',
    'الثاني',
    'الثالث',
    'الرابع',
    'الخامس',
    'السادس',
    'السابع',
    'الثامن',
    'التاسع',
    'العاشر',
    'الحادي عشر',
    'الثاني عشر',
    'الثالث عشر',
    'الرابع عشر',
    'الخامس عشر',
    'السادس عشر',
    'السابع عشر',
    'الثامن عشر',
    'التاسع عشر',
    'العشرون',
    'الحادي والعشرون',
    'الثاني والعشرون',
    'الثالث والعشرون',
    'الرابع والعشرون',
    'الخامس والعشرون',
    'السادس والعشرون',
    'السابع والعشرون',
    'الثامن والعشرون',
    'التاسع والعشرون',
    'الثلاثون',
  ];

  Future<List<(int, List<Map<String, dynamic>>)>> _pageSegments(int pg) async {
    final r = refs!;
    final start = r[pg - 1];
    final end = pg < 604 ? r[pg] : null; // بداية الصفحة اللي بعدها
    final segments = <(int, List<Map<String, dynamic>>)>[];
    var surah = start[0];
    while (true) {
      final ayahs = await fetchSurahText(surah) ?? [];
      final from = surah == start[0] ? start[1] : 1;
      var to = surahAyahs[surah - 1];
      if (end != null && end[0] == surah) to = end[1] - 1;
      if (to >= from) {
        segments.add((
          surah,
          ayahs.where((a) {
            final n = (a['n'] as num).toInt();
            return n >= from && n <= to;
          }).toList(),
        ));
      }
      if (end == null || surah >= end[0]) break;
      surah++;
    }
    return segments;
  }

  void _ayahMenu(int surah, Map<String, dynamic> a) {
    final n = (a['n'] as num).toInt();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: Text('حفظ علامة عند الآية ${arNum(n)}'),
              onTap: () {
                app.s['bookmark'] = {'surah': surah, 'ayah': n, 'page': page};
                app.save();
                Navigator.pop(ctx);
                toast(context, 'اتحفظت العلامة في صفحة ${arNum(page)}');
              },
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('التفسير الميسّر'),
              onTap: () {
                Navigator.pop(ctx);
                _showTafsir(surah, n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('اسمع من الآية دي (آية بآية)'),
              onTap: () {
                Navigator.pop(ctx);
                audio.playAyah(surah, n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('نسخ الآية'),
              onTap: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text:
                        '${mushafClean(surah, a)} ﴿${arNum(n)}﴾ — سورة ${surahNames[surah - 1]}',
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) toast(context, 'اتنسخت الآية');
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('مشاركة الآية'),
              onTap: () {
                Navigator.pop(ctx);
                _nativeCh.invokeMethod('shareText', {
                  'text':
                      '﴿${mushafClean(surah, a)}﴾ — سورة ${surahNames[surah - 1]}، الآية ${arNum(n)} (صفحة ${arNum(page)})\nإعداد محمد مجدي',
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTafsir(int surah, int n) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('التفسير الميسّر — ${surahNames[surah - 1]} ${arNum(n)}'),
        content: FutureBuilder<Map<int, String>?>(
          future: fetchTafsir(surah),
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final text = snap.data?[n];
            if (text == null) {
              return const Text(
                'التفسير محتاج إنترنت أول مرة لسورة دي، وبعدها بيتحفظ على موبايلك.',
              );
            }
            return SingleChildScrollView(
              child: Text(
                text,
                style: const TextStyle(fontSize: 19, height: 1.9),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  List<InlineSpan> _spans(int surah, Map<String, dynamic> a) {
    final an = (a['n'] as num).toInt();
    final active = highlightSurah == surah && highlightAyah == an;
    final red = app.dark ? const Color(0xFFFF7A6B) : const Color(0xFFC62828);
    final rec = _recs.putIfAbsent('$surah:$an', () {
      Timer? pressTimer;
      var longPressed = false;
      return TapGestureRecognizer()
        ..onTapDown = (_) {
          longPressed = false;
          pressTimer = Timer(const Duration(milliseconds: 500), () {
            longPressed = true;
            _ayahMenu(surah, a);
          });
        }
        ..onTapUp = (_) {
          pressTimer?.cancel();
          if (!longPressed) {
            setState(() {
              highlightSurah = surah;
              highlightAyah = an;
            });
            app.s['bookmark'] = {'surah': surah, 'ayah': an, 'page': page};
            app.save();
            toast(context, 'اتحفظ مكانك: صفحة ${arNum(page)} آية ${arNum(an)}');
          }
        }
        ..onTapCancel = () => pressTimer?.cancel();
    });
    final spans = <InlineSpan>[];
    final text = '${mushafClean(surah, a)} ';
    for (final part
        in text
            .splitMapJoin(
              RegExp(r'\s+'),
              onMatch: (m) => '\u0001${m[0]}\u0001',
              onNonMatch: (w) => w,
            )
            .split('\u0001')) {
      if (part.isEmpty) continue;
      spans.add(
        TextSpan(
          text: part,
          recognizer: rec,
          style: TextStyle(
            color: (part.trim().isNotEmpty && divineWord(part)) ? red : null,
            backgroundColor: active ? gold.withValues(alpha: 0.35) : null,
          ),
        ),
      );
    }
    final size = (app.fs + 12).clamp(26.0, 40.0);
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: GestureDetector(
          onTap: () => _ayahMenu(surah, a),
          onLongPress: () => _ayahMenu(surah, a),
          child: Container(
            width: size,
            height: size,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: app.dark
                  ? const Color(0xFF2A2110)
                  : const Color(0xFFF7ECD2),
              border: Border.all(color: const Color(0xFF8A6D1F), width: 1.6),
              boxShadow: [
                BoxShadow(
                  color: gold.withValues(alpha: 0.45),
                  blurRadius: 0,
                  spreadRadius: 1.6,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              arNum(an),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: app.dark
                    ? const Color(0xFFF2C94C)
                    : const Color(0xFF6D5310),
                fontSize: size * 0.42,
                fontWeight: FontWeight.bold,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
    spans.add(const TextSpan(text: ' '));
    return spans;
  }

  Widget _header(int n) {
    final brown = app.dark ? const Color(0xFF3A2C12) : const Color(0xFF8A6D1F);
    Widget badge(String label, String value) => Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: app.dark ? const Color(0xFF2A2110) : const Color(0xFFF7ECD2),
        border: Border.all(color: brown, width: 1.8),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: brown,
              height: 1.1,
            ),
          ),
          Text(
            value,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: brown,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            brown,
            gold,
            app.dark ? const Color(0xFF3A2C12) : const Color(0xFFD9B45C),
            gold,
            brown,
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: brown, width: 1.6),
      ),
      child: Row(
        children: [
          badge('آياتها', arNum(surahAyahs[n - 1])),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
              decoration: BoxDecoration(
                color: app.dark
                    ? const Color(0xFF10281F)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: brown, width: 1.4),
              ),
              child: Column(
                children: [
                  Text(
                    'سُورَةُ ${surahNames[n - 1]}',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: app.dark ? cream : const Color(0xFF1A1207),
                      fontFamily: 'AmiriQuran',
                      fontSize: 27,
                      height: 1.5,
                    ),
                  ),
                  Text(
                    surahMedinan.contains(n) ? 'مدنية' : 'مكية',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: brown,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          badge('ترتيبها', arNum(n)),
        ],
      ),
    );
  }

  Widget _basmala() => Padding(
    padding: const EdgeInsets.only(bottom: 12, top: 4),
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'بِسْمِ '),
          TextSpan(
            text: 'ٱللَّهِ',
            style: TextStyle(
              color: app.dark
                  ? const Color(0xFFFF7A6B)
                  : const Color(0xFFC62828),
            ),
          ),
          const TextSpan(text: ' ٱلرَّحْمَٰنِ ٱلرَّحِيمِ'),
        ],
      ),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontFamily: 'AmiriQuran',
        fontSize: 32,
        height: 1.9,
      ),
    ),
  );

  Widget _page(int pg) {
    final dark = app.dark;
    return FutureBuilder<List<(int, List<Map<String, dynamic>>)>>(
      future: _pageSegments(pg),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF10281F) : const Color(0xFFFFFBEB),
              border: Border.all(color: gold, width: 2.5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
              decoration: BoxDecoration(
                border: Border.all(
                  color: dark ? gold : const Color(0xFF8A6D1F),
                  width: 1.2,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (surah, ayahs) in snap.data!) ...[
                    if (ayahs.isNotEmpty &&
                        (ayahs.first['n'] as num).toInt() == 1) ...[
                      _header(surah),
                      const SizedBox(height: 14),
                      if (surah != 1 && surah != 9) _basmala(),
                    ],
                    Text.rich(
                      TextSpan(
                        children: [for (final a in ayahs) ..._spans(surah, a)],
                      ),
                      textAlign: TextAlign.justify,
                      style: TextStyle(
                        fontFamily: 'AmiriQuran',
                        color: dark ? cream : const Color(0xFF1A1207),
                        fontSize: app.fs + 7,
                        height: 2.15,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const Divider(color: gold),
                  Text(
                    'صفحة ${arNum(pg)} من ٦٠٤',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: dark ? gold : const Color(0xFF8A6D1F),
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _sheet(String title, Widget child) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }

  void _indexSheet() {
    _sheet(
      'الفهرس',
      ListView.builder(
        itemCount: 114,
        itemBuilder: (ctx, i) => ListTile(
          leading: CircleAvatar(
            backgroundColor: green,
            child: Text(
              arNum(i + 1),
              style: const TextStyle(color: cream, fontSize: 12),
            ),
          ),
          title: Text('سورة ${surahNames[i]}'),
          subtitle: Text(
            '${surahMedinan.contains(i + 1) ? 'مدنية' : 'مكية'} • ${arNum(surahAyahs[i])} آية',
          ),
          onTap: () async {
            Navigator.pop(ctx);
            _goPage(await mushafPageOf(i + 1, 1));
          },
        ),
      ),
    );
  }

  void _ajzaSheet() {
    _sheet(
      'الأجزاء',
      GridView.count(
        crossAxisCount: 3,
        padding: const EdgeInsets.all(14),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.2,
        children: [
          for (var j = 1; j <= 30; j++)
            OutlinedButton(
              onPressed: () {
                Navigator.pop(context);
                _goPage(juzPages[j - 1]);
              },
              child: Text('الجزء ${arNum(j)}'),
            ),
        ],
      ),
    );
  }

  void _pagesSheet() {
    final ctl = TextEditingController(text: '$page');
    _sheet(
      'الصفحات',
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('انت في صفحة ${arNum(page)} من ٦٠٤'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'رقم الصفحة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () {
                    final pg = int.tryParse(ctl.text.trim());
                    Navigator.pop(context);
                    if (pg != null) _goPage(pg);
                  },
                  child: const Text('روح'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final pg in [1, 50, 100, 200, 305, 400, 500, 604])
                  ActionChip(
                    label: Text(arNum(pg)),
                    onPressed: () {
                      Navigator.pop(context);
                      _goPage(pg);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _moreSheet() {
    final (surah, ayah) = _firstRef;
    _sheet(
      'المزيد',
      ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('التفسير الميسّر لأول آية في الصفحة'),
            onTap: () {
              Navigator.pop(context);
              _showTafsir(surah, ayah);
            },
          ),
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text('استماع لسورة ${surahNames[surah - 1]}'),
            onTap: () {
              Navigator.pop(context);
              audio.playAyah(surah, ayah);
            },
          ),
          ListTile(
            leading: const Icon(Icons.text_increase),
            title: const Text('تكبير الخط'),
            onTap: () {
              app.s['fs'] = (app.fs + 1).clamp(15, 30);
              app.save();
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.text_decrease),
            title: const Text('تصغير الخط'),
            onTap: () {
              app.s['fs'] = (app.fs - 1).clamp(15, 30);
              app.save();
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.format_list_numbered_rtl),
            title: const Text('قراءة السورة آية آية'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ReaderPage(surah: surah, ayah: ayah),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _menuButton(IconData icon, String label, VoidCallback onTap) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: cream, size: 22),
              const SizedBox(height: 3),
              Text(
                label,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(color: cream, fontSize: 11.5),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final (surah, ayah) = _firstRef;
    return Scaffold(
      backgroundColor: app.dark ? const Color(0xFF0A1F18) : creamBg,
      appBar: AppBar(
        backgroundColor: green,
        foregroundColor: cream,
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'الجزء ${_juzNames[_juz - 1]}',
                style: const TextStyle(fontSize: 15),
              ),
            ),
            Text(
              arNum(page),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: gold,
              ),
            ),
            Expanded(
              child: Text(
                'سورة ${surahNames[surah - 1]}',
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 15),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(menu ? Icons.close : Icons.menu),
            tooltip: 'القائمة',
            onPressed: () => setState(() => menu = !menu),
          ),
        ],
      ),
      body: refs == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => setState(() => menu = !menu),
                  child: PageView.builder(
                    controller: _ctl,
                    reverse: true,
                    itemCount: 604,
                    onPageChanged: (i) {
                      setState(() => page = i + 1);
                      app.s['lastPage'] = i + 1;
                      app.save();
                    },
                    itemBuilder: (_, i) => _page(i + 1),
                  ),
                ),
                if (menu)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      color: const Color(0xE61A1A1A),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _menuButton(
                                    Icons.bookmark_add_outlined,
                                    'حفظ علامة',
                                    () {
                                      app.s['bookmark'] = {
                                        'surah': surah,
                                        'ayah': ayah,
                                        'page': page,
                                      };
                                      app.save();
                                      toast(
                                        context,
                                        'اتحفظت العلامة في صفحة ${arNum(page)}',
                                      );
                                    },
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    Icons.bookmark,
                                    'انتقال إلى العلامة',
                                    () async {
                                      final b = app.g('bookmark', null) as Map?;
                                      if (b == null) {
                                        toast(context, 'لسه مفيش علامة محفوظة');
                                        return;
                                      }
                                      final pg = b['page'] != null
                                          ? (b['page'] as num).toInt()
                                          : await mushafPageOf(
                                              (b['surah'] as num).toInt(),
                                              (b['ayah'] as num).toInt(),
                                            );
                                      _goPage(pg);
                                    },
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(Icons.search, 'بحث', () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const QuranSearchPage(),
                                      ),
                                    );
                                  }),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    app.dark
                                        ? Icons.light_mode_outlined
                                        : Icons.dark_mode_outlined,
                                    'المظهر',
                                    () {
                                      app.s['dark'] = !app.dark;
                                      app.save();
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: _menuButton(
                                    Icons.list_alt,
                                    'الفهرس',
                                    _indexSheet,
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    Icons.pie_chart_outline,
                                    'الأجزاء',
                                    _ajzaSheet,
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    Icons.menu_book_outlined,
                                    'الصفحات',
                                    _pagesSheet,
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    Icons.share_outlined,
                                    'مشاركة',
                                    () {
                                      _nativeCh.invokeMethod('shareText', {
                                        'text':
                                            'سورة ${surahNames[surah - 1]}، صفحة ${arNum(page)} من المصحف — تطبيق أذكاري، إعداد محمد مجدي',
                                      });
                                    },
                                  ),
                                ),
                                Expanded(
                                  child: _menuButton(
                                    Icons.more_horiz,
                                    'المزيد',
                                    _moreSheet,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// لفظ الجلالة و«رب» ومشتقاتها المؤكدة بس، للتمييز بالأحمر زي المصحف.
/// محافظ: صيغ معروفة بالظبط بعد إزالة التشكيل، مش أي كلمة فيها «رب».
bool divineWord(String word) {
  final w = normArabic(word).replaceAll(RegExp(r'[^ء-ي]'), '');
  const allah = {
    'الله',
    'لله',
    'بالله',
    'والله',
    'فالله',
    'تالله',
    'اللهم',
    'واللهم',
    'فلله',
    'ولله',
    'باللهم',
  };
  if (allah.contains(w)) return true;
  const rabb = {
    'رب',
    'ربي',
    'ربك',
    'ربه',
    'ربنا',
    'ربكم',
    'ربهم',
    'ربها',
    'ربهما',
    'ربكما',
    'ربهن',
  };
  for (final prefix in ['', 'و', 'ف']) {
    if (rabb.contains(w.substring(prefix.length)) && w.startsWith(prefix)) {
      return true;
    }
  }
  return false;
}

class ReaderPage extends StatefulWidget {
  final int surah;
  final int? ayah;
  const ReaderPage({super.key, required this.surah, this.ayah});
  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  List<Map<String, dynamic>>? ayahs;
  bool loading = true;
  bool failed = false;
  int? highlight;
  bool _audioErrorShown = false;
  final _scroll = ScrollController();
  final _ayahKeys = <int, GlobalKey>{};
  final _pageRecs = <int, TapGestureRecognizer>{};

  @override
  void initState() {
    super.initState();
    highlight = widget.ayah;
    // شكل القراءة الجديد (صفحة مصحف متصلة) يبقى الافتراضي مرة واحدة
    if (app.g('quranView2', null) == null) {
      app.s['quranView'] = 'page';
      app.s['quranView2'] = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) => app.save());
    }
    app.log('o', 1);
    _load();
    audio.addListener(_onAudio);
  }

  @override
  void dispose() {
    audio.removeListener(_onAudio);
    for (final r in _pageRecs.values) {
      r.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _onAudio() {
    if (!mounted) return;
    if (audio.error && !_audioErrorShown) {
      _audioErrorShown = true;
      toast(context, 'الاستماع مكملش — اتأكد من الإنترنت ودوّس استماع تاني');
    }
    if (audio.playing) _audioErrorShown = false;
    if (audio.ayahMode && audio.surah == widget.surah) {
      if (highlight != audio.ayah) {
        setState(() => highlight = audio.ayah);
        final key = _ayahKeys[audio.ayah];
        if (key?.currentContext != null) {
          Scrollable.ensureVisible(
            key!.currentContext!,
            alignment: 0.35,
            duration: const Duration(milliseconds: 400),
          );
        }
      }
    }
    setState(() {});
  }

  Future<void> _load() async {
    final data = await fetchSurahText(widget.surah);
    if (!mounted) return;
    setState(() {
      ayahs = data;
      loading = false;
      failed = data == null;
    });
    if (widget.ayah != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final key = _ayahKeys[widget.ayah];
        if (key?.currentContext != null) {
          Scrollable.ensureVisible(key!.currentContext!, alignment: 0.3);
        }
      });
    }
  }

  Future<void> _toggleListen(int n) async {
    final thisAudio = audio.surah == n;
    if (thisAudio && (audio.playing || audio.position > 0)) {
      await audio.toggle();
    } else {
      String? local;
      try {
        final list = await _nativeCh.invokeListMethod<dynamic>('listDownloads');
        for (final f in list ?? []) {
          if ((f as Map)['name'] == 'surah-$n.mp3') {
            local = f['path'] as String;
          }
        }
      } catch (_) {}
      final listen = app.g('lastListen', null) as Map?;
      final pos = (listen != null && (listen['surah'] as num).toInt() == n)
          ? (listen['position'] as num).toInt()
          : 0;
      await audio.playSurah(n, positionMs: pos, localPath: local);
    }
    if (mounted) setState(() {});
  }

  String cleanText(Map<String, dynamic> a) {
    var t = (a['t'] as String).replaceAll('\uFEFF', '').trim();
    if (a['n'] == 1 && widget.surah != 1 && widget.surah != 9) {
      // البسملة مضمّنة في أول آية من المصدر، والعنوان بيعرضها لوحدها
      final words = t.split(' ');
      if (words.length > 4 &&
          normArabic(words.take(4).join(' ')) == 'بسم الله الرحمن الرحيم') {
        t = words.skip(4).join(' ');
      }
    }
    return t;
  }

  void ayahMenu(Map<String, dynamic> a) {
    final n = (a['n'] as num).toInt();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: Text('علّم مكانك عند الآية ${arNum(n)}'),
              onTap: () {
                app.s['bookmark'] = {'surah': widget.surah, 'ayah': n};
                app.save();
                Navigator.pop(ctx);
                toast(
                  context,
                  'اتحفظ مكانك: سورة ${surahNames[widget.surah - 1]} آية ${arNum(n)}',
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_border),
              title: const Text('ضيف علامة مرجعية هنا'),
              onTap: () {
                final list = (app.g('bookmarks', []) as List).toList();
                final exists = list.any(
                  (b) => (b as Map)['surah'] == widget.surah && b['ayah'] == n,
                );
                if (!exists) {
                  list.add({'surah': widget.surah, 'ayah': n});
                  app.s['bookmarks'] = list;
                  app.save();
                }
                Navigator.pop(ctx);
                toast(
                  context,
                  exists ? 'العلامة موجودة أصلًا' : 'اتضافت العلامة المرجعية',
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('التفسير الميسّر'),
              onTap: () {
                Navigator.pop(ctx);
                showTafsir(n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('اسمع من الآية دي (آية بآية)'),
              onTap: () {
                Navigator.pop(ctx);
                audio.playAyah(widget.surah, n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('شارك الآية كصورة'),
              onTap: () {
                Navigator.pop(ctx);
                shareAyahImage(cleanText(a), n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('نسخ الآية'),
              onTap: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text:
                        '${cleanText(a)} ﴿${arNum(n)}﴾ — سورة ${surahNames[widget.surah - 1]}',
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) toast(context, 'اتنسخت الآية');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> showTafsir(int n) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'التفسير الميسّر — ${surahNames[widget.surah - 1]} ${arNum(n)}',
        ),
        content: FutureBuilder<Map<int, String>?>(
          future: fetchTafsir(widget.surah),
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final text = snap.data?[n];
            if (text == null) {
              return const Text(
                'التفسير محتاج إنترنت أول مرة لسورة دي، وبعدها بيتحفظ على موبايلك.',
              );
            }
            return SingleChildScrollView(
              child: Text(
                text,
                style: const TextStyle(fontSize: 19, height: 1.9),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> shareAyahImage(String text, int n) async {
    final boundaryKey = GlobalKey();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('صورة الآية'),
        content: RepaintBoundary(
          key: boundaryKey,
          child: Container(
            width: 320,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: green,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gold, width: 3),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.nightlight_round, color: gold, size: 34),
                const SizedBox(height: 14),
                Text(
                  '﴿$text﴾',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: cream, fontSize: 22, height: 2),
                ),
                const SizedBox(height: 14),
                Text(
                  'سورة ${surahNames[widget.surah - 1]} • الآية ${arNum(n)}',
                  style: const TextStyle(color: gold, fontSize: 15),
                ),
                const SizedBox(height: 6),
                const Text(
                  'إعداد محمد مجدي',
                  style: TextStyle(color: gold, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.share),
            label: const Text('مشاركة'),
            onPressed: () async {
              final boundary =
                  boundaryKey.currentContext!.findRenderObject()
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: 3);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (bytes == null) return;
              await _nativeCh.invokeMethod('shareImage', {
                'bytes': bytes.buffer.asUint8List(),
                'name': 'ayah-${widget.surah}-$n.png',
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  // أشكال عرض القرآن: آية آية / صفحة كاملة / آية كبيرة، والاختيار محفوظ
  String get quranView => app.g('quranView', 'page') as String;

  Widget _viewSelector() {
    const modes = [
      ('ayah', 'آية آية', Icons.format_list_numbered_rtl),
      ('page', 'صفحة كاملة', Icons.menu_book),
      ('focus', 'آية كبيرة', Icons.center_focus_strong),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text(
            'شكل العرض: ',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final m in modes)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: ChoiceChip(
                avatar: Icon(m.$3, size: 17),
                label: Text(m.$2),
                selected: quranView == m.$1,
                onSelected: (_) {
                  app.s['quranView'] = m.$1;
                  app.save();
                  setState(() {});
                },
              ),
            ),
        ],
      ),
    );
  }

  void _tapAyah(int n, int an) {
    setState(() => highlight = an);
    app.s['bookmark'] = {'surah': n, 'ayah': an};
    app.save();
    toast(context, 'اتحفظ مكانك عند الآية ${arNum(an)}');
  }

  Widget _navRow(int n, bool isRead, List<int> read) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: n > 1
              ? () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => ReaderPage(surah: n - 1)),
                )
              : null,
          icon: const Icon(Icons.arrow_forward),
          label: const Text('السورة اللي قبلها'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (isRead) {
              read.remove(n);
            } else {
              read.add(n);
              app.log('p', 1);
              if (read.length == 114) {
                toast(
                  context,
                  'ختمت القرآن، تقبل الله — تقدر تهدي الثواب من الصدقة الجارية',
                );
              }
            }
            app.s['readSurahs'] = read;
            app.save();
            setState(() {});
          },
          icon: Icon(isRead ? Icons.check : Icons.done_all),
          label: Text(isRead ? 'اتقرأت' : 'علّم إنها اتقرأت'),
        ),
        OutlinedButton.icon(
          onPressed: n < 114
              ? () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => ReaderPage(surah: n + 1)),
                )
              : null,
          icon: const Icon(Icons.arrow_back),
          label: const Text('السورة اللي بعدها'),
        ),
      ],
    );
  }

  Widget _bismillah() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'بِسْمِ '),
          TextSpan(
            text: 'ٱللَّهِ',
            style: TextStyle(
              color: app.dark
                  ? const Color(0xFFFF7A6B)
                  : const Color(0xFFC62828),
            ),
          ),
          const TextSpan(text: ' ٱلرَّحْمَٰنِ ٱلرَّحِيمِ'),
        ],
      ),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontFamily: 'AmiriQuran',
        fontSize: 32,
        height: 1.9,
      ),
    ),
  );

  /// كلمات الآية كـspans مع تمييز لفظ الجلالة و«رب» بالأحمر.
  List<TextSpan> _wordSpans(
    String text, {
    GestureRecognizer? recognizer,
    bool active = false,
  }) {
    final red = app.dark ? const Color(0xFFFF7A6B) : const Color(0xFFC62828);
    final spans = <TextSpan>[];
    for (final part
        in text
            .splitMapJoin(
              RegExp(r'\s+'),
              onMatch: (m) => '\u0001${m[0]}\u0001',
              onNonMatch: (w) => w,
            )
            .split('\u0001')) {
      if (part.isEmpty) continue;
      final isSpace = part.trim().isEmpty;
      spans.add(
        TextSpan(
          text: part,
          recognizer: recognizer,
          style: TextStyle(
            color: (!isSpace && divineWord(part)) ? red : null,
            backgroundColor: active ? gold.withValues(alpha: 0.35) : null,
          ),
        ),
      );
    }
    return spans;
  }

  /// علامة نهاية آية مزخرفة: دايرة دهبي برقم الآية جوه النص.
  WidgetSpan _ayahMedallion(int an, Map<String, dynamic> a) {
    final size = (app.fs + 12).clamp(26.0, 40.0);
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: GestureDetector(
        onTap: () => _tapAyah(widget.surah, an),
        onLongPress: () => ayahMenu(a),
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: app.dark ? const Color(0xFF2A2110) : const Color(0xFFF7ECD2),
            border: Border.all(color: const Color(0xFF8A6D1F), width: 1.6),
            boxShadow: [
              BoxShadow(
                color: gold.withValues(alpha: 0.45),
                blurRadius: 0,
                spreadRadius: 1.6,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            arNum(an),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: app.dark
                  ? const Color(0xFFF2C94C)
                  : const Color(0xFF6D5310),
              fontSize: size * 0.42,
              fontWeight: FontWeight.bold,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }

  /// ترويسة سورة مزخرفة دهبي/بني زي صفحة المصحف.
  Widget _surahHeader(int n) {
    final brown = app.dark ? const Color(0xFF3A2C12) : const Color(0xFF8A6D1F);
    Widget badge(String label, String value) => Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: app.dark ? const Color(0xFF2A2110) : const Color(0xFFF7ECD2),
        border: Border.all(color: brown, width: 1.8),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: brown,
              height: 1.1,
            ),
          ),
          Text(
            value,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: brown,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            brown,
            gold,
            app.dark ? const Color(0xFF3A2C12) : const Color(0xFFD9B45C),
            gold,
            brown,
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: brown, width: 1.6),
      ),
      child: Row(
        children: [
          badge('آياتها', arNum(surahAyahs[n - 1])),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
              decoration: BoxDecoration(
                color: app.dark
                    ? const Color(0xFF10281F)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: brown, width: 1.4),
              ),
              child: Column(
                children: [
                  Text(
                    'سُورَةُ ${surahNames[n - 1]}',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: app.dark ? cream : const Color(0xFF1A1207),
                      fontFamily: 'AmiriQuran',
                      fontSize: 27,
                      height: 1.5,
                    ),
                  ),
                  Text(
                    surahMedinan.contains(n) ? 'مدنية' : 'مكية',
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: brown,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          badge('ترتيبها', arNum(n)),
        ],
      ),
    );
  }

  // الشكل الحالي: كل آية في سطر لوحدها
  Widget _ayahListView(int n, bool isRead, List<int> read) {
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      children: [
        if (n != 1 && n != 9) _bismillah(),
        for (final a in ayahs!)
          Builder(
            builder: (context) {
              final an = (a['n'] as num).toInt();
              _ayahKeys.putIfAbsent(an, () => GlobalKey());
              final active = highlight == an;
              return InkWell(
                key: _ayahKeys[an],
                onTap: () => _tapAyah(n, an),
                onLongPress: () => ayahMenu(a),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(
                    color: active ? gold.withValues(alpha: 0.22) : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        ..._wordSpans(cleanText(a)),
                        TextSpan(
                          text: ' ۝${arNum(an)}',
                          style: const TextStyle(
                            color: green2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      fontFamily: 'AmiriQuran',
                      fontSize: app.fs + 7,
                      height: 2.05,
                    ),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 18),
        _navRow(n, isRead, read),
        const SizedBox(height: 24),
      ],
    );
  }

  // صفحة كاملة: نص متصل مؤطر زي صفحة المصحف، دوس على أي آية لحفظ مكانك
  Widget _pageView(int n, bool isRead, List<int> read) {
    final dark = app.dark;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF10281F) : const Color(0xFFFFFBEB),
            border: Border.all(color: gold, width: 2.5),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            decoration: BoxDecoration(
              border: Border.all(color: green2, width: 1.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                _surahHeader(n),
                const SizedBox(height: 16),
                if (n != 1 && n != 9) _bismillah(),
                Text.rich(
                  TextSpan(
                    children: [
                      for (final a in ayahs!) ...[
                        ..._wordSpans(
                          '${cleanText(a)} ',
                          recognizer: _pageRecs.putIfAbsent(
                            (a['n'] as num).toInt(),
                            () {
                              Timer? pressTimer;
                              var longPressed = false;
                              return TapGestureRecognizer()
                                ..onTapDown = (_) {
                                  longPressed = false;
                                  pressTimer = Timer(
                                    const Duration(milliseconds: 500),
                                    () {
                                      longPressed = true;
                                      ayahMenu(a);
                                    },
                                  );
                                }
                                ..onTapUp = (_) {
                                  pressTimer?.cancel();
                                  if (!longPressed) {
                                    _tapAyah(n, (a['n'] as num).toInt());
                                  }
                                }
                                ..onTapCancel = () => pressTimer?.cancel();
                            },
                          ),
                          active: highlight == (a['n'] as num).toInt(),
                        ),
                        _ayahMedallion((a['n'] as num).toInt(), a),
                        const TextSpan(text: ' '),
                      ],
                    ],
                  ),
                  textAlign: TextAlign.justify,
                  style: TextStyle(
                    fontFamily: 'AmiriQuran',
                    color: dark ? cream : const Color(0xFF1A1207),
                    fontSize: app.fs + 7,
                    height: 2.15,
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(color: gold),
                Text(
                  'سورة ${surahNames[n - 1]} • ${arNum(ayahs!.length)} آية',
                  style: const TextStyle(color: green2, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Center(
          child: Text(
            'دوس على أي آية في الصفحة لحفظ مكانك',
            style: TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(height: 14),
        _navRow(n, isRead, read),
        const SizedBox(height: 24),
      ],
    );
  }

  // آية كبيرة: آية واحدة بخط كبير مع اللي قبلها واللي بعدها
  Widget _focusView(int n, bool isRead, List<int> read) {
    final total = ayahs!.length;
    final cur = (highlight ?? widget.ayah ?? 1).clamp(1, total);
    final a = ayahs![cur - 1];
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      children: [
        if (n != 1 && n != 9 && cur == 1) _bismillah(),
        Card(
          color: app.dark ? null : creamBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: gold, width: 1.8),
          ),
          child: InkWell(
            onTap: () => _tapAyah(n, cur),
            onLongPress: () => ayahMenu(a),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
              child: Column(
                children: [
                  CircleAvatar(
                    backgroundColor: green,
                    child: Text(
                      arNum(cur),
                      style: const TextStyle(color: cream),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '${cleanText(a)} ۝${arNum(cur)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'AmiriQuran',
                      fontSize: app.fs + 14,
                      height: 2.05,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'آية ${arNum(cur)} من ${arNum(total)}',
                    style: const TextStyle(color: green2),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: cur > 1
                  ? () => setState(() => highlight = cur - 1)
                  : null,
              icon: const Icon(Icons.arrow_forward),
              label: const Text('الآية اللي قبلها'),
            ),
            FilledButton.icon(
              onPressed: cur < total
                  ? () => setState(() => highlight = cur + 1)
                  : null,
              icon: const Icon(Icons.arrow_back),
              label: const Text('الآية اللي بعدها'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _navRow(n, isRead, read),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _readerBody(int n, bool isRead, List<int> read) {
    return Column(
      children: [
        _viewSelector(),
        Expanded(
          child: switch (quranView) {
            'page' => _pageView(n, isRead, read),
            'focus' => _focusView(n, isRead, read),
            _ => _ayahListView(n, isRead, read),
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.surah;
    final read = (app.g('readSurahs', []) as List)
        .map((e) => (e as num).toInt())
        .toList();
    final isRead = read.contains(n);
    final thisAudio = audio.surah == n;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: green,
        foregroundColor: cream,
        title: Text('سورة ${surahNames[n - 1]}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.text_decrease),
            tooltip: 'تصغير الخط',
            onPressed: () {
              app.s['fs'] = math.max(15, app.fs - 1);
              app.save();
            },
          ),
          IconButton(
            icon: const Icon(Icons.text_increase),
            tooltip: 'تكبير الخط',
            onPressed: () {
              app.s['fs'] = math.min(30, app.fs + 1);
              app.save();
            },
          ),
          IconButton(
            icon: const Icon(Icons.download_outlined),
            tooltip: 'حمّل السورة للاستماع أوفلاين',
            onPressed: () async {
              toast(context, 'بنحمّل سورة ${surahNames[n - 1]}…');
              try {
                await _nativeCh.invokeMethod('download', {
                  'url': audio.surahUrl(n),
                  'name': 'surah-$n.mp3',
                });
                if (mounted) {
                  toast(context, 'اتحملت، هتسمعها من غير نت');
                }
              } catch (_) {
                if (mounted) toast(context, 'التحميل مكملش، جرّب تاني');
              }
            },
          ),
        ],
      ),
      body: pageWrap(
        Column(
          children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        thisAudio && audio.playing
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_filled,
                      ),
                      iconSize: 42,
                      color: green2,
                      tooltip: 'استماع بصوت مشاري العفاسي',
                      onPressed: () => _toggleListen(n),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'مشاري راشد العفاسي',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            thisAudio
                                ? (audio.ayahMode
                                      ? 'استماع آية بآية — الآية ${arNum(audio.ayah)}'
                                      : 'استماع للسورة كاملة')
                                : 'استماع بصوت مشاري العفاسي — دوس زر الاستماع',
                          ),
                        ],
                      ),
                    ),
                    if (thisAudio)
                      IconButton(
                        icon: const Icon(Icons.stop_circle_outlined),
                        tooltip: 'إيقاف',
                        onPressed: () async {
                          await audio.stop();
                          setState(() {});
                        },
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _toggleListen(n),
                      icon: Icon(
                        thisAudio && audio.playing
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      label: Text(
                        thisAudio && audio.playing
                            ? 'إيقاف مؤقت'
                            : 'استماع للسورة',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => audio.playAyah(
                        n,
                        (highlight ?? widget.ayah ?? 1).clamp(
                          1,
                          surahAyahs[n - 1],
                        ),
                      ),
                      icon: const Icon(Icons.record_voice_over_outlined),
                      label: const Text('استماع آية بآية'),
                    ),
                  ),
                ],
              ),
            ),
            if (thisAudio && !audio.ayahMode && audio.duration > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Slider(
                  value: audio.position.clamp(0, audio.duration).toDouble(),
                  max: audio.duration.toDouble(),
                  onChanged: (v) => _nativeCh.invokeMethod('audioSeek', {
                    'position': v.toInt(),
                  }),
                ),
              ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : failed
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'السورة دي محتاجة إنترنت أول مرة بس، وبعدها هتفتح من غير نت.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : _readerBody(n, isRead, read),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- المزيد ----------
class MorePage extends StatelessWidget {
  const MorePage({super.key});
  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String sub, Widget page) => Card(
      child: ListTile(
        leading: Icon(icon, color: green2, size: 30),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(sub),
        trailing: const Icon(Icons.chevron_left),
        onTap: () =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: green,
        foregroundColor: cream,
        title: const Text('المزيد'),
      ),
      body: pageWrap(
        ListView(
          padding: const EdgeInsets.all(12),
          children: [
            tile(
              Icons.explore_outlined,
              'اتجاه القبلة',
              'بوصلة أوفلاين بحساسات الموبايل',
              const QiblaPage(),
            ),
            tile(
              Icons.calendar_month_outlined,
              'التقويم الهجري والمناسبات',
              'الأيام البيض ورمضان والعشر الأوائل',
              const CalendarPage(),
            ),
            tile(
              Icons.auto_stories_outlined,
              'الختمة',
              'خطة وإعادة جدولة تلقائية',
              const KhatmaPage(),
            ),
            tile(
              Icons.groups_outlined,
              'ختمة جماعية / عائلية',
              'تقسيم الأجزاء بكود مشاركة',
              const GroupKhatmaPage(),
            ),
            tile(
              Icons.volunteer_activism_outlined,
              'الصدقة الجارية',
              'أسماء تدعيلهم وتهدي لهم ثواب الختمة',
              const SadaqahPage(),
            ),
            tile(
              Icons.bar_chart_outlined,
              'ملخصي الشهري',
              'أيام الالتزام والتسبيح ونسبة الختمة',
              const MonthlyReportPage(),
            ),
            tile(
              Icons.download_outlined,
              'السورة المحملة',
              'استماع أوفلاين وإدارة التحميلات',
              const DownloadsPage(),
            ),
            tile(
              Icons.place_outlined,
              'المكان ومواقيت الصلاة',
              'مدينة يدوية أو موقع GPS',
              const LocationPage(),
            ),
            tile(
              Icons.notifications_outlined,
              'التنبيهات والصوت',
              'أذان وأذكار وصيام وساعات هادئة',
              const NotificationsPage(),
            ),
            tile(
              Icons.settings_outlined,
              'الإعدادات',
              'المظهر وحجم الخط',
              const SettingsPage(),
            ),
            tile(
              Icons.backup_outlined,
              'النسخة الاحتياطية',
              'تصدير تقدمك واستيراده على موبايل تاني',
              const BackupPage(),
            ),
            tile(
              Icons.source_outlined,
              'المصادر',
              'مصدر القرآن والتفسير والأذكار والصوت',
              const SourcesPage(),
            ),
            tile(
              Icons.lock_outline,
              'الخصوصية',
              'بياناتك على موبايلك بس',
              const PrivacyPage(),
            ),
            tile(
              Icons.favorite_outline,
              'ادعم استمرار التطبيق',
              'التطبيق مجاني ومن غير إعلانات',
              const SupportPage(),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'أذكاري — إعداد محمد مجدي',
                  style: TextStyle(color: gold, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget subPage(String title, Widget body) => Scaffold(
  appBar: AppBar(
    backgroundColor: green,
    foregroundColor: cream,
    title: Text(title),
  ),
  body: pageWrap(body),
);

// ---------- القبلة ----------
class QiblaPage extends StatefulWidget {
  const QiblaPage({super.key});
  @override
  State<QiblaPage> createState() => _QiblaPageState();
}

class _QiblaPageState extends State<QiblaPage> {
  double? azimuth;
  String? error;
  StreamSubscription<dynamic>? sub;

  @override
  void initState() {
    super.initState();
    sub = _compassCh.receiveBroadcastStream().listen(
      (v) => setState(() => azimuth = (v as num).toDouble()),
      onError: (e) =>
          setState(() => error = 'حساس البوصلة مش متاح في الجهاز ده'),
    );
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bearing = qiblaBearing(app.lat, app.lng);
    final az = azimuth;
    var diff = az == null ? 999.0 : (bearing - az + 540) % 360 - 180;
    final aligned = diff.abs() < 5;
    return subPage(
      'اتجاه القبلة',
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'من ${app.locName} اتجاه القبلة ${arNum(bearing.round())}° من الشمال',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              width: 270,
              height: 270,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: green,
                      border: Border.all(
                        color: aligned ? gold : green2,
                        width: aligned ? 6 : 3,
                      ),
                    ),
                  ),
                  if (az != null)
                    Transform.rotate(
                      angle: (bearing - az) * math.pi / 180,
                      child: const Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.navigation, color: gold, size: 44),
                              Text(
                                'الكعبة',
                                style: TextStyle(
                                  color: gold,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const Icon(Icons.mosque, color: cream, size: 54),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (error != null)
            Text(error!, textAlign: TextAlign.center)
          else if (az == null)
            const Text('بنقرأ حساسات الموبايل…', textAlign: TextAlign.center)
          else
            Text(
              aligned
                  ? 'أنت واقف في اتجاه القبلة، تقبل الله'
                  : 'لفّ الموبايل ${diff > 0 ? 'يمين' : 'شمال'} لحد ما سهم الكعبة يقف فوق',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: aligned ? green2 : null,
              ),
            ),
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'للمعايرة: حرّك الموبايل على شكل رقم ٨ كام مرة، وابعد عن المعادن والمغناطيس. البوصلة شغالة أوفلاين بحساسات الموبايل وموقعك المحفوظ.',
              ),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LocationPage()),
            ),
            icon: const Icon(Icons.place_outlined),
            label: const Text('غيّر المكان'),
          ),
        ],
      ),
    );
  }
}

// ---------- التقويم الهجري ----------
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late int y, m;
  @override
  void initState() {
    super.initState();
    final h = app.hijri();
    y = h.y;
    m = h.m;
  }

  @override
  Widget build(BuildContext context) {
    final todayH = app.hijri();
    final len = hijriMonthLength(y, m);
    final firstGreg = gregorianFromHijri(y, m, 1);
    // بداية الأسبوع: السبت
    final startOffset = (firstGreg.weekday + 1) % 7;
    final cells = <Widget>[];
    for (var i = 0; i < startOffset; i++) {
      cells.add(const SizedBox());
    }
    for (var d = 1; d <= len; d++) {
      final h = Hijri(y, m, d);
      final occ = hijriOccasion(h);
      final isToday = h.y == todayH.y && h.m == todayH.m && h.d == todayH.d;
      cells.add(
        Container(
          decoration: BoxDecoration(
            color: isToday
                ? green
                : (occ != null ? gold.withValues(alpha: 0.25) : null),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5DCC3)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                arNum(d),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isToday ? cream : null,
                ),
              ),
              if (occ != null)
                Text(
                  occ,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 8.5, color: isToday ? gold : null),
                ),
            ],
          ),
        ),
      );
    }
    return subPage(
      'التقويم الهجري',
      ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_right),
                tooltip: 'الشهر اللي قبله',
                onPressed: () => setState(() {
                  m--;
                  if (m < 1) {
                    m = 12;
                    y--;
                  }
                }),
              ),
              Text(
                '${Hijri.months[m - 1]} ${arNum(y)} هـ',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_left),
                tooltip: 'الشهر اللي بعده',
                onPressed: () => setState(() {
                  m++;
                  if (m > 12) {
                    m = 1;
                    y++;
                  }
                }),
              ),
            ],
          ),
          Row(
            children: [
              for (final d in [
                'السبت',
                'الأحد',
                'الاثنين',
                'الثلاثاء',
                'الأربعاء',
                'الخميس',
                'الجمعة',
              ])
                Expanded(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: green2,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: cells,
          ),
          const SizedBox(height: 14),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'التنبيهات الخفيفة شغالة للأيام البيض (١٣ و١٤ و١٥) وصيام الاثنين والخميس والعشر الأوائل من ذي الحجة، وتقدر تقفل أي تنبيه من صفحة التنبيهات. التاريخ الهجري حسابي وقد يختلف يومًا عن الرؤية الرسمية.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- الختمة ----------
class KhatmaPage extends StatelessWidget {
  const KhatmaPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        // الحالة بتتقرأ جوه الـbuilder عشان كل دوسة تحدّث الشاشة فورًا
        final k = Map<String, dynamic>.from(app.g('khatma', {}) as Map);
        final page = ((k['page'] ?? 0) as num).toInt();
        final days = ((k['days'] ?? 30) as num).toInt();
        final start = k['start'] as String?;
        final juz = page == 0
            ? 0
            : juzPages.lastIndexWhere((p) => p <= page) + 1;
        String planText() {
          if (page >= 604) return 'ختمت، تقبل الله';
          if (start == null) return 'اختار مدة الختمة وابدأ';
          final startDate = DateTime.parse(start);
          final elapsed = DateTime.now().difference(startDate).inDays;
          final remainingDays = math.max(1, days - elapsed);
          final remainingPages = 604 - page;
          final perDay = (remainingPages / remainingDays).ceil();
          final overdue = elapsed > days;
          return overdue
              ? 'المدة خلصت ولسه ${arNum(remainingPages)} صفحة — جددنا الخطة: ${arNum(perDay)} صفحة في اليوم لو كملت في ${arNum(remainingDays)} يوم، أو اختار مدة جديدة من تحت من غير ما يضيع تقدمك.'
              : 'وردك النهارده حوالي ${arNum(perDay)} صفحة (${arNum(remainingPages)} صفحة باقية على ${arNum(remainingDays)} يوم). لو فاتك يوم، الباقي بيتوزع تلقائيًا على الأيام الباقية.';
        }

        return subPage(
          'الختمة',
          ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Card(
                color: green,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Text(
                        page >= 604
                            ? 'ختمت القرآن'
                            : 'صفحة ${arNum(page)} من ٦٠٤',
                        style: const TextStyle(
                          color: cream,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'الجزء ${arNum(math.max(1, juz))} • ${arNum((page / 604 * 100).round())}٪',
                        style: const TextStyle(color: gold),
                      ),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: page / 604,
                        color: gold,
                        minHeight: 10,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(planText()),
                ),
              ),
              const SectionTitle('ورد النهاردة'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    _todayWirdText(k, page, days, start),
                    style: const TextStyle(fontSize: 16, height: 1.8),
                  ),
                ),
              ),
              const SectionTitle('مدة الختمة'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in [7, 15, 30, 60, 90, 180, 365])
                    ChoiceChip(
                      label: Text(
                        d == 30
                            ? 'شهر'
                            : d == 60
                            ? 'شهرين'
                            : d == 90
                            ? '٣ شهور'
                            : d == 180
                            ? '٦ شهور'
                            : d == 365
                            ? 'سنة'
                            : '${arNum(d)} يوم',
                      ),
                      selected: days == d && start != null,
                      onSelected: (_) {
                        k['days'] = d;
                        k['start'] = todayKey();
                        app.s['khatma'] = k;
                        app.save();
                        final perDay = ((604 - page) / d).ceil();
                        toast(
                          context,
                          'بدأت خطة الختمة: وردك حوالي ${arNum(perDay)} صفحة في اليوم',
                        );
                      },
                    ),
                ],
              ),
              const SectionTitle('علّم تقدمك بالصفحات'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final add in [1, 5, 10, 20])
                    ActionChip(
                      label: Text(
                        'قرأت ${arNum(add)} ${add == 1 ? 'صفحة' : 'صفحات'}',
                      ),
                      onPressed: () {
                        final np = math.min(604, page + add);
                        k['page'] = np;
                        k['start'] ??= todayKey();
                        app.s['khatma'] = k;
                        app.log('p', np - page);
                        app.save();
                        toast(
                          context,
                          'تقدمك دلوقتي: صفحة ${arNum(np)} من ٦٠٤ (${arNum((np / 604 * 100).round())}٪)',
                        );
                        if (np >= 604) {
                          _khatmaDoneDialog(context);
                        }
                      },
                    ),
                  ActionChip(
                    label: const Text('رجوع صفحة'),
                    onPressed: () {
                      final np = math.max(0, page - 1);
                      k['page'] = np;
                      app.s['khatma'] = k;
                      app.save();
                      toast(context, 'رجعت لصفحة ${arNum(np)} من ٦٠٤');
                    },
                  ),
                ],
              ),
              const SectionTitle('الأجزاء'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var j = 1; j <= 30; j++)
                    ChoiceChip(
                      label: Text('الجزء ${arNum(j)}'),
                      selected: juz == j,
                      onSelected: (_) {
                        k['page'] = juzPages[j - 1] - 1;
                        k['start'] ??= todayKey();
                        app.s['khatma'] = k;
                        app.save();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                MushafReaderPage(initialPage: juzPages[j - 1]),
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  app.s['khatma'] = {
                    'page': 0,
                    'days': days,
                    'start': todayKey(),
                  };
                  app.save();
                  toast(context, 'بدأت ختمة جديدة، تقبل الله');
                },
                icon: const Icon(Icons.restart_alt),
                label: const Text('ختمة جديدة من الأول'),
              ),
            ],
          ),
        );
      },
    );
  }

  String _todayWirdText(
    Map<String, dynamic> k,
    int page,
    int days,
    String? start,
  ) {
    if (page >= 604) return 'ختمت القرآن، تقبل الله. ابدأ ختمة جديدة من تحت.';
    if (start == null) {
      return 'اختار مدة الختمة من تحت، والبرنامج هيحسب وردك اليومي من ٦٠٤ صفحة.';
    }
    final elapsed = DateTime.now().difference(DateTime.parse(start)).inDays;
    final remainingDays = math.max(1, days - elapsed);
    final perDay = ((604 - page) / remainingDays).ceil();
    final doneToday = ((app.dayLog()['p'] ?? 0) as num).toInt();
    final leftToday = math.max(0, perDay - doneToday);
    return 'وردك النهارده: ${arNum(perDay)} صفحة، من صفحة ${arNum(page + 1)} '
        'لصفحة ${arNum(math.min(604, page + perDay))}.\n'
        'قرأت النهارده ${arNum(doneToday)} صفحة'
        '${leftToday == 0 ? ' — كملت ورد النهاردة، تقبل الله.' : '، وباقي عليك ${arNum(leftToday)} صفحة.'}';
  }

  void _khatmaDoneDialog(BuildContext context) {
    final names = (app.g('sadaqah', []) as List)
        .map((e) => e.toString())
        .toList();
    app.s['khatmaCount'] = ((app.g('khatmaCount', 0) as num).toInt()) + 1;
    app.save();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ختمت القرآن، تقبل الله'),
        content: Text(
          names.isEmpty
              ? 'اللهم اجعل القرآن ربيع قلوبنا ونور صدورنا. تقدر تهدي ثواب الختمة من قسم الصدقة الجارية.'
              : 'تقدر تهدي ثواب الختمة لـ: ${names.join('، ')}. اللهم تقبل واجعل ثوابها في ميزان حسناتهم.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('آمين'),
          ),
        ],
      ),
    );
  }
}

// ---------- ختمة جماعية ----------
class GroupKhatmaPage extends StatefulWidget {
  const GroupKhatmaPage({super.key});
  @override
  State<GroupKhatmaPage> createState() => _GroupKhatmaPageState();
}

class _GroupKhatmaPageState extends State<GroupKhatmaPage> {
  final codeCtl = TextEditingController();
  int members = 5;

  String makeCode(int members) {
    final seed = DateTime.now().millisecondsSinceEpoch % 100000;
    return 'MG-${seed.toString().padLeft(5, '0')}-$members';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final g = Map<String, dynamic>.from(app.g('groupKhatma', {}) as Map);
        final code = g['code'] as String?;
        final mem = ((g['members'] ?? 0) as num).toInt();
        final myPart = ((g['myPart'] ?? 1) as num).toInt();
        final doneParts = (g['done'] as List? ?? [])
            .map((e) => (e as num).toInt())
            .toSet();
        List<int> partsFor(int member) {
          // تقسيم الأجزاء الثلاثين بالتناوب على الأفراد
          return [for (var j = member; j <= 30; j += mem) j];
        }

        return subPage(
          'ختمة جماعية / عائلية',
          ListView(
            padding: const EdgeInsets.all(14),
            children: [
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'التقسيم بيتم بالكود: كل واحد يدخل نفس الكود ويشوف أجزاءه ويعلّم إنجازه على موبايله. مفيش سيرفر، فتقدم كل واحد مش بيظهر عند الباقيين تلقائيًا — اتفقوا بينكم وعلّموا أجزاءكم هنا.',
                  ),
                ),
              ),
              const SectionTitle('اعمل ختمة جديدة'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('عدد الأفراد: '),
                  DropdownButton<int>(
                    value: members,
                    items: [
                      for (var i = 2; i <= 30; i++)
                        DropdownMenuItem(value: i, child: Text(arNum(i))),
                    ],
                    onChanged: (v) => setState(() => members = v ?? 5),
                  ),
                  FilledButton(
                    onPressed: () {
                      app.s['groupKhatma'] = {
                        'code': makeCode(members),
                        'members': members,
                        'myPart': 1,
                        'done': [],
                      };
                      app.save();
                      toast(context, 'اتعمل كود الختمة الجماعية، ابعته لأهلك');
                    },
                    child: const Text('ولّد كود'),
                  ),
                ],
              ),
              const SectionTitle('أو ادخل بكود موجود'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: codeCtl,
                      decoration: const InputDecoration(
                        hintText: 'مثال: MG-12345-5',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final c = codeCtl.text.trim().toUpperCase();
                      final match = RegExp(
                        r'^MG-\d{5}-(\d{1,2})$',
                      ).firstMatch(c);
                      if (match == null) {
                        toast(context, 'الكود مش مظبوط');
                        return;
                      }
                      app.s['groupKhatma'] = {
                        'code': c,
                        'members': int.parse(match.group(1)!),
                        'myPart': 1,
                        'done': [],
                      };
                      app.save();
                      toast(context, 'دخلت الختمة الجماعية، اختار رقمك من تحت');
                    },
                    child: const Text('دخول'),
                  ),
                ],
              ),
              if (code != null && mem > 0) ...[
                const SizedBox(height: 16),
                Card(
                  color: green,
                  child: ListTile(
                    title: Text(
                      'كود الختمة: $code',
                      style: const TextStyle(
                        color: cream,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    subtitle: Text(
                      '${arNum(mem)} أفراد — ابعت الكود لأهلك وأصحابك',
                      style: const TextStyle(color: gold),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.share, color: gold),
                      onPressed: () => _nativeCh.invokeMethod('shareText', {
                        'text':
                            'ختمة جماعية على تطبيق أذكاري، الكود: $code — كل واحد يدخل الكود ويختار رقمه ويقرأ أجزاءه.',
                      }),
                    ),
                  ),
                ),
                const SectionTitle('أنا الفرد رقم'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 1; i <= mem; i++)
                      ChoiceChip(
                        label: Text(arNum(i)),
                        selected: myPart == i,
                        onSelected: (_) {
                          g['myPart'] = i;
                          app.s['groupKhatma'] = g;
                          app.save();
                        },
                      ),
                  ],
                ),
                const SectionTitle('أجزائي'),
                for (final j in partsFor(myPart))
                  Card(
                    child: CheckboxListTile(
                      value: doneParts.contains(j),
                      title: Text('الجزء ${arNum(j)}'),
                      subtitle: Text(
                        'يبدأ من سورة ${surahNames[juzStarts[j - 1][0] - 1]} آية ${arNum(juzStarts[j - 1][1])}',
                      ),
                      secondary: IconButton(
                        icon: const Icon(Icons.menu_book_outlined),
                        tooltip: 'افتح الجزء',
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                MushafReaderPage(initialPage: juzPages[j - 1]),
                          ),
                        ),
                      ),
                      onChanged: (v) {
                        if (v == true) {
                          doneParts.add(j);
                        } else {
                          doneParts.remove(j);
                        }
                        g['done'] = doneParts.toList();
                        app.s['groupKhatma'] = g;
                        app.save();
                        if (partsFor(myPart).every(doneParts.contains)) {
                          toast(context, 'خلصت أجزاءك، تقبل الله');
                        }
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'تقسيم كل الأفراد: ${[for (var i = 1; i <= mem; i++) 'فرد ${arNum(i)}: أجزاء ${partsFor(i).map(arNum).join('، ')}'].join('\n')}',
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ---------- الصدقة الجارية ----------
class SadaqahPage extends StatelessWidget {
  const SadaqahPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final names = (app.g('sadaqah', []) as List)
            .map((e) => e.toString())
            .toList();
        return subPage(
          'الصدقة الجارية',
          ListView(
            padding: const EdgeInsets.all(14),
            children: [
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'مساحة تحفظ فيها أسماء اللي عايز تدعيلهم أو تهدي لهم ثواب ختمة. الأسماء محفوظة على موبايلك بس.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _AddField(
                hint: 'اسم من تدعو له…',
                button: 'إضافة',
                onAdd: (v) {
                  names.add(v);
                  app.s['sadaqah'] = names;
                  app.save();
                },
              ),
              const SizedBox(height: 12),
              if (names.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لسه مفيش أسماء، ضيف أول اسم.'),
                  ),
                ),
              for (var i = 0; i < names.length; i++)
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.volunteer_activism_outlined,
                      color: green2,
                    ),
                    title: Text(names[i]),
                    subtitle: const Text(
                      'اللهم اغفر له وارحمه واجعل ثواب ما نقرأ في ميزان حسناته',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'حذف',
                      onPressed: () {
                        names.removeAt(i);
                        app.s['sadaqah'] = names;
                        app.save();
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: names.isEmpty
                    ? null
                    : () => _nativeCh.invokeMethod('shareText', {
                        'text':
                            'اللهم اهدِ ثواب ختمتي إلى: ${names.join('، ')}. اللهم اغفر لهم وارحمهم واجعل القرآن شفيعًا لهم.',
                      }),
                icon: const Icon(Icons.share),
                label: const Text('إهداء ثواب الختمة ومشاركة الدعاء'),
              ),
              const SizedBox(height: 10),
              Text(
                'ختمات مكتملة على الجهاز: ${arNum(app.g('khatmaCount', 0))}',
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------- الملخص الشهري ----------
class MonthlyReportPage extends StatelessWidget {
  const MonthlyReportPage({super.key});
  @override
  Widget build(BuildContext context) {
    final k = Map<String, dynamic>.from(app.g('khatma', {}) as Map);
    final page = ((k['page'] ?? 0) as num).toInt();
    Widget stat(String label, String value, IconData icon) => Card(
      child: ListTile(
        leading: Icon(icon, color: green2, size: 30),
        title: Text(label),
        trailing: Text(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
      ),
    );
    return subPage(
      'ملخصي الشهري',
      ListView(
        padding: const EdgeInsets.all(14),
        children: [
          stat(
            'أيام التزامك هذا الشهر',
            '${arNum(app.activeDaysThisMonth())} يوم',
            Icons.favorite_outline,
          ),
          stat(
            'مرات فتح المصحف',
            arNum(app.monthSum('o')),
            Icons.menu_book_outlined,
          ),
          stat(
            'إجمالي التسبيح والأذكار هذا الشهر',
            arNum(app.monthSum('t') + app.monthSum('a')),
            Icons.fingerprint,
          ),
          stat(
            'صفحات قراءة هذا الشهر',
            arNum(app.monthSum('p')),
            Icons.auto_stories_outlined,
          ),
          stat(
            'نسبة الختمة الحالية',
            '${arNum((page / 604 * 100).round())}٪',
            Icons.pie_chart_outline,
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'أرقام هادية للتشجيع بس، من غير سلاسل بتتصفّر ولا إحباط لو فات يوم. كل ذكر بيتحسب.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- التحميلات ----------
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});
  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  List<dynamic> files = [];
  bool loading = true;

  Future<void> refresh() async {
    try {
      files = await _nativeCh.invokeListMethod<dynamic>('listDownloads') ?? [];
    } catch (_) {
      files = [];
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    return subPage(
      'السورة المحملة',
      loading
          ? const Center(child: CircularProgressIndicator())
          : files.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'لسه مفيش سور محملة. افتح أي سورة ودوس علامة التحميل فوق عشان تسمعها أوفلاين.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final f in files)
                  Builder(
                    builder: (context) {
                      final m = Map<String, dynamic>.from(f as Map);
                      final name = m['name'] as String;
                      final numMatch = RegExp(
                        r'surah-(\d+)\.mp3',
                      ).firstMatch(name);
                      final sn = numMatch == null
                          ? null
                          : int.parse(numMatch.group(1)!);
                      final mb = ((m['size'] as num) / 1024 / 1024)
                          .toStringAsFixed(1);
                      return Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.audio_file_outlined,
                            color: green2,
                          ),
                          title: Text(
                            sn != null ? 'سورة ${surahNames[sn - 1]}' : name,
                          ),
                          subtitle: Text('${arNum(mb)} ميجا — بتشتغل أوفلاين'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.play_arrow),
                                tooltip: 'تشغيل',
                                onPressed: sn == null
                                    ? null
                                    : () => audio.playSurah(
                                        sn,
                                        localPath: m['path'] as String,
                                      ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'حذف',
                                onPressed: () async {
                                  await _nativeCh.invokeMethod(
                                    'deleteDownload',
                                    {'name': name},
                                  );
                                  refresh();
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}

// ---------- المكان ----------
class LocationPage extends StatelessWidget {
  const LocationPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) => subPage(
        'المكان ومواقيت الصلاة',
        ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              color: green,
              child: ListTile(
                leading: const Icon(Icons.place, color: gold),
                title: Text(
                  'مكانك الحالي: ${app.locName}',
                  style: const TextStyle(
                    color: cream,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  'المواقيت بتتحسب على الجهاز بطريقة ${app.method.name}',
                  style: TextStyle(color: gold),
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                await _nativeCh.invokeMethod('requestPermissions', {
                  'location': true,
                });
                toast(context, 'بنحدد مكانك…');
                // ندي فرصة للإذن وبعدين نقرأ الموقع
                await Future.delayed(const Duration(seconds: 2));
                try {
                  final loc = await _nativeCh.invokeMapMethod<String, dynamic>(
                    'getLocation',
                  );
                  if (loc != null) {
                    app.s['lat'] = (loc['lat'] as num).toDouble();
                    app.s['lng'] = (loc['lng'] as num).toDouble();
                    app.s['locName'] = 'موقعي الحالي';
                    app.save();
                    app.scheduleNotifications();
                    if (context.mounted) toast(context, 'اتحدد مكانك');
                  } else if (context.mounted) {
                    toast(
                      context,
                      'معرفناش نحدد الموقع، اتأكد من الإذن والـGPS أو اختار مدينة',
                    );
                  }
                } catch (_) {
                  if (context.mounted) toast(context, 'معرفناش نحدد الموقع');
                }
              },
              icon: const Icon(Icons.my_location),
              label: const Text('استخدم موقعي GPS'),
            ),
            const SectionTitle('طريقة حساب المواقيت'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in calcMethods)
                  ChoiceChip(
                    label: Text(m.name),
                    selected: app.method.id == m.id,
                    onSelected: (_) {
                      app.s['calcMethod'] = m.id;
                      app.save();
                      app.scheduleNotifications();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('العصر: '),
                ChoiceChip(
                  label: const Text('مثل الظل (شافعي/مالكي/حنبلي)'),
                  selected: app.asrFactor == 1,
                  onSelected: (_) {
                    app.s['asrFactor'] = 1;
                    app.save();
                    app.scheduleNotifications();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('مثلي الظل (حنفي)'),
                  selected: app.asrFactor == 2,
                  onSelected: (_) {
                    app.s['asrFactor'] = 2;
                    app.save();
                    app.scheduleNotifications();
                  },
                ),
              ],
            ),
            const SectionTitle('أو اختار مدينة يدويًا لو الموقع مقفول'),
            for (final c in cities)
              Card(
                child: ListTile(
                  title: Text(c[0] as String),
                  trailing: app.locName == c[0]
                      ? const Icon(Icons.check_circle, color: green2)
                      : null,
                  onTap: () {
                    app.s['lat'] = (c[1] as num).toDouble();
                    app.s['lng'] = (c[2] as num).toDouble();
                    app.s['locName'] = c[0];
                    app.save();
                    app.scheduleNotifications();
                    toast(context, 'اتظبط المكان: ${c[0]}');
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- التنبيهات ----------
class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});

  Future<TimeOfDay?> pickTime(BuildContext context, String hm) {
    final p = hm.split(':');
    return showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
  }

  String hmOf(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    Widget adhkarTile(String key, String defTime, String title) {
      final cfg = Map<String, dynamic>.from(
        (app.g(key, {'on': true, 'time': defTime}) as Map),
      );
      return Card(
        child: SwitchListTile(
          title: Text(title),
          subtitle: Text(
            'الساعة ${arNum(fmtTime(DateTime(2026, 1, 1, int.parse((cfg['time'] as String).split(':')[0]), int.parse((cfg['time'] as String).split(':')[1]))))} — دوس على الساعة للتعديل',
          ),
          value: cfg['on'] as bool,
          onChanged: (v) async {
            cfg['on'] = v;
            app.s[key] = cfg;
            app.save();
            if (v) {
              await _nativeCh.invokeMethod('requestPermissions', {});
            }
            app.scheduleNotifications();
          },
          secondary: IconButton(
            icon: const Icon(Icons.schedule),
            tooltip: 'غيّر الوقت',
            onPressed: () async {
              final t = await pickTime(context, cfg['time'] as String);
              if (t == null) return;
              cfg['time'] = hmOf(t);
              cfg['on'] = true;
              app.s[key] = cfg;
              app.save();
              app.scheduleNotifications();
            },
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: app,
      builder: (context, _) => subPage(
        'التنبيهات والصوت',
        ListView(
          padding: const EdgeInsets.all(14),
          children: [
            const _PermissionCards(),
            const _BatteryCard(),
            Card(
              child: SwitchListTile(
                title: const Text('تنبيه مواقيت الصلاة'),
                subtitle: Text(
                  'في ${app.locName}${(app.g('prayerBefore', 0) as num) > 0 ? ' قبل الأذان بـ${arNum(app.g('prayerBefore', 0))} دقيقة' : ' عند الأذان'}',
                ),
                value: app.g('prayerNotify', true) as bool,
                onChanged: (v) async {
                  app.s['prayerNotify'] = v;
                  app.save();
                  if (v) {
                    await _nativeCh.invokeMethod('requestPermissions', {});
                  }
                  app.scheduleNotifications();
                },
              ),
            ),
            Row(
              children: [
                const Text('التنبيه قبل الأذان بـ: '),
                DropdownButton<int>(
                  value: (app.g('prayerBefore', 0) as num).toInt(),
                  items: [
                    for (final m in [0, 5, 10, 15, 30])
                      DropdownMenuItem(
                        value: m,
                        child: Text(
                          m == 0 ? 'عند الأذان' : '${arNum(m)} دقيقة',
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    app.s['prayerBefore'] = v;
                    app.save();
                    app.scheduleNotifications();
                  },
                ),
              ],
            ),
            const SectionTitle('صوت تنبيه كل صلاة'),
            for (final k in PrayerTimes.order)
              if (k != 'sunrise')
                Card(
                  child: ListTile(
                    title: Text('صلاة ${PrayerTimes.names[k]}'),
                    trailing: DropdownButton<String>(
                      value:
                          (Map<String, dynamic>.from(
                                    app.g('prayerSounds', {}) as Map,
                                  )[k] ??
                                  'tone')
                              as String,
                      items: const [
                        DropdownMenuItem(value: 'adhan', child: Text('أذان')),
                        DropdownMenuItem(
                          value: 'tone',
                          child: Text('نغمة هادئة'),
                        ),
                        DropdownMenuItem(
                          value: 'vibrate',
                          child: Text('اهتزاز'),
                        ),
                        DropdownMenuItem(value: 'silent', child: Text('صامت')),
                        DropdownMenuItem(
                          value: 'none',
                          child: Text('من غير تنبيه'),
                        ),
                      ],
                      onChanged: (v) {
                        final ps = Map<String, dynamic>.from(
                          app.g('prayerSounds', {}) as Map,
                        );
                        ps[k] = v;
                        app.s['prayerSounds'] = ps;
                        app.save();
                        app.scheduleNotifications();
                      },
                    ),
                  ),
                ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'صوت الأذان: تسجيل «Beautiful adhan» برخصة CC0 (ملكية عامة) من ويكيميديا كومنز، ومذكور في صفحة المصادر.',
              ),
            ),
            adhkarTile('remMorning', '06:00', 'تنبيه أذكار الصباح'),
            adhkarTile('remEvening', '17:00', 'تنبيه أذكار المساء'),
            adhkarTile('remSleep', '22:30', 'تنبيه أذكار النوم'),
            Card(
              child: SwitchListTile(
                title: const Text('تنبيه أذكار بعد الصلاة'),
                subtitle: const Text(
                  'بعد كل صلاة بعشر دقائق، والدوس يفتحها مباشرة',
                ),
                value: app.g('remAfterPrayer', true) as bool,
                onChanged: (v) {
                  app.s['remAfterPrayer'] = v;
                  app.save();
                  app.scheduleNotifications();
                },
              ),
            ),
            adhkarTile('remKahf', '08:00', 'تنبيه سورة الكهف يوم الجمعة'),
            Card(
              child: SwitchListTile(
                title: const Text('تنبيه الأيام البيض'),
                subtitle: const Text('مساء يوم ١٢ من كل شهر هجري'),
                value: app.g('remWhite', true) as bool,
                onChanged: (v) {
                  app.s['remWhite'] = v;
                  app.save();
                  app.scheduleNotifications();
                },
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text('تنبيه صيام الاثنين والخميس'),
                subtitle: const Text('مساء الأحد والأربعاء'),
                value: app.g('remMonThu', true) as bool,
                onChanged: (v) {
                  app.s['remMonThu'] = v;
                  app.save();
                  app.scheduleNotifications();
                },
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text('تنبيه العشر الأوائل من ذي الحجة'),
                subtitle: const Text('كل صباح من ١ إلى ٩ ذي الحجة'),
                value: app.g('remTen', true) as bool,
                onChanged: (v) {
                  app.s['remTen'] = v;
                  app.save();
                  app.scheduleNotifications();
                },
              ),
            ),
            const SectionTitle('صوت التنبيه'),
            Wrap(
              spacing: 8,
              children: [
                for (final e in {
                  'tone': 'نغمة هادئة',
                  'vibrate': 'اهتزاز بس',
                  'silent': 'صامت',
                }.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: app.g('soundMode', 'tone') == e.key,
                    onSelected: (_) {
                      app.s['soundMode'] = e.key;
                      app.save();
                      app.scheduleNotifications();
                    },
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'ملحوظة: التنبيه بنغمة الجهاز الهادئة، ومفيش تسجيل أذان بصوت مؤذن في النسخة دي عشان حقوق التسجيلات.',
              ),
            ),
            const SectionTitle('ساعات هادئة'),
            Card(
              child: SwitchListTile(
                title: const Text('كتم صوت التنبيهات في أوقات محددة'),
                subtitle: Text(
                  'من ${arNum(app.g('quietFrom', '23:00'))} إلى ${arNum(app.g('quietTo', '05:00'))} — التنبيه يوصل صامت',
                ),
                value: app.g('quietOn', false) as bool,
                onChanged: (v) {
                  app.s['quietOn'] = v;
                  app.save();
                  app.scheduleNotifications();
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: const Text('من الساعة'),
                  onPressed: () async {
                    final t = await pickTime(
                      context,
                      app.g('quietFrom', '23:00') as String,
                    );
                    if (t == null) return;
                    app.s['quietFrom'] = hmOf(t);
                    app.save();
                    app.scheduleNotifications();
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: const Text('إلى الساعة'),
                  onPressed: () async {
                    final t = await pickTime(
                      context,
                      app.g('quietTo', '05:00') as String,
                    );
                    if (t == null) return;
                    app.s['quietTo'] = hmOf(t);
                    app.save();
                    app.scheduleNotifications();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'التنبيهات بتتجدول لعشرة أيام قدام كل ما تفتح التطبيق أو تغيّر إعداد. لو الموبايل اتقفل واتفتح، افتح التطبيق مرة عشان التنبيهات تتجدد.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- الإعدادات والخصوصية والدعم ----------
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) => subPage(
        'الإعدادات',
        ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              child: SwitchListTile(
                title: const Text('المظهر الغامق'),
                value: app.dark,
                onChanged: (v) {
                  app.s['dark'] = v;
                  app.save();
                },
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'حجم الخط: ${arNum(app.fs.round())}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in {
                          17.0: 'عادي',
                          20.0: 'كبير',
                          24.0: 'كبير جدًا',
                          28.0: 'الأكبر',
                        }.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: app.fs == e.key,
                            onSelected: (_) {
                              app.s['fs'] = e.key;
                              app.save();
                            },
                          ),
                      ],
                    ),
                    Slider(
                      value: app.fs,
                      min: 15,
                      max: 30,
                      divisions: 15,
                      onChanged: (v) {
                        app.s['fs'] = v;
                        app.save();
                      },
                    ),
                    const Text(
                      'حجم الخط بيأثر على البرنامج كله: الواجهة والأذكار والأدعية والمصحف.',
                    ),
                    Text(
                      'بسم الله الرحمن الرحيم',
                      style: const TextStyle(fontSize: 19, height: 1.8),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.calendar_month_outlined,
                  color: green2,
                ),
                title: const Text('ضبط التاريخ الهجري'),
                subtitle: Text(
                  'الحالي: ${arNum(app.hijri().d)} ${app.hijri().monthName} ${arNum(app.hijri().y)} هـ (ضبط ${app.hijriAdjust > 0 ? '+' : ''}${arNum(app.hijriAdjust)} يوم) — بيأثر على التقويم والمناسبات وتنبيهات الصيام',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      tooltip: 'يوم ناقص',
                      onPressed: () {
                        app.s['hijriAdjust'] = (app.hijriAdjust - 1).clamp(
                          -2,
                          2,
                        );
                        app.save();
                        app.scheduleNotifications();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      tooltip: 'يوم زيادة',
                      onPressed: () {
                        app.s['hijriAdjust'] = (app.hijriAdjust + 1).clamp(
                          -2,
                          2,
                        );
                        app.save();
                        app.scheduleNotifications();
                      },
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.swap_vert, color: green2),
                title: const Text('ترتيب كروت الرئيسية'),
                subtitle: const Text(
                  'من علامة الترتيب فوق في الرئيسية، اسحب الكروت زي ما تحب',
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'التحديثات',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const Text('النسخة الحالية: $appVersion'),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      icon: const Icon(Icons.system_update_alt),
                      label: const Text('فحص التحديثات'),
                      onPressed: () => checkForUpdate(context, manual: true),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('فحص تلقائي عند الفتح'),
                      subtitle: const Text(
                        'مرة في اليوم بالكتير، من غير إزعاج',
                      ),
                      value: app.g('autoUpdateCheck', true) == true,
                      onChanged: (v) {
                        app.s['autoUpdateCheck'] = v;
                        app.save();
                      },
                    ),
                  ],
                ),
              ),
            ),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline, color: green2),
                title: Text('أذكاري — النسخة ١٫٠٫٣'),
                subtitle: Text(
                  'تسبيح وأذكار وقرآن ومواقيت صلاة. إعداد محمد مجدي.\nمصدر القرآن والتفسير والصوت: AlQuran Cloud وIslamic Network (تلاوة مشاري راشد العفاسي، التفسير الميسّر). الأذكار من حصن المسلم.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});
  @override
  Widget build(BuildContext context) {
    return subPage(
      'الخصوصية',
      ListView(
        padding: const EdgeInsets.all(14),
        children: const [
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'بياناتك على موبايلك بس:\n\n'
                '• التسبيح والختمة والأذكار والأسماء في الصدقة الجارية محفوظة محليًا على جهازك، ومفيش حساب ولا تتبع ولا إعلانات.\n'
                '• موقعك بيتحسب على الجهاز لمواقيت الصلاة والقبلة، ومش بيتبعت لأي مكان.\n'
                '• القرآن والتفسير والصوت بيتحملوا أول مرة من مصدرهم (AlQuran Cloud وIslamic Network) وبعدها بيتحفظوا على موبايلك للاستخدام أوفلاين.\n'
                '• الختمة الجماعية تقسيم بالكود بس، من غير سيرفر ومن غير مزامنة لبيانات حد.',
                style: TextStyle(height: 1.9, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});
  @override
  Widget build(BuildContext context) {
    return subPage(
      'ادعم استمرار التطبيق',
      ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Image.asset('assets/logo.png', width: 110, height: 110),
                  const SizedBox(height: 12),
                  const Text(
                    'أذكاري تطبيق مجاني بالكامل ومن غير إعلانات منبثقة، وصدقة جارية بإذن الله.\n\n'
                    'خيار الدعم الاختياري هيتفعل مع نشر التطبيق على المتجر، ومفيش أي دفع دلوقتي. '
                    'أحسن دعم حاليًا إنك تشارك التطبيق مع أهلك وأصحابك وتدعي لصاحبه بظهر الغيب.',
                    style: TextStyle(height: 1.9, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => _nativeCh.invokeMethod('shareText', {
                      'text':
                          'تطبيق أذكاري: تسبيح وأذكار صباح ومساء وقرآن ومواقيت صلاة وقبلة، مجاني ومن غير إعلانات. إعداد محمد مجدي.',
                    }),
                    icon: const Icon(Icons.share),
                    label: const Text('شارك التطبيق'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- شعار المحراب وشاشة الدخلة ----------
/// تصميمات الدخلة المتاحة — تبديل الشكل النهائي بتغيير الثابت اللي تحت بس.
enum SplashDesign { mihrab, dawn, tasbih, mushaf }

const splashDesign = SplashDesign.dawn;

class LogoMark extends StatelessWidget {
  final double size;
  final SplashDesign design;
  const LogoMark({super.key, this.size = 150, this.design = splashDesign});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size * 1.28,
    child: CustomPaint(painter: _LogoPainter(design)),
  );
}

class _LogoPainter extends CustomPainter {
  final SplashDesign design;
  const _LogoPainter(this.design);
  Path _arch(double w, double h, double inset) {
    final l = inset, r = w - inset, top = inset, bottom = h - inset;
    final cx = w / 2;
    return Path()
      ..moveTo(l, bottom)
      ..lineTo(l, h * 0.42)
      ..quadraticBezierTo(l, h * 0.15, cx, top)
      ..quadraticBezierTo(r, h * 0.15, r, h * 0.42)
      ..lineTo(r, bottom)
      ..close();
  }

  Path _star(Offset c, double outer, double inner) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final ang = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? outer : inner;
      final pt = c + Offset(rad * math.cos(ang), rad * math.sin(ang));
      if (i == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    return p..close();
  }

  void _crescent(Canvas canvas, Offset center, double radius) {
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      Path()..addOval(
        Rect.fromCircle(
          center: center + Offset(radius * 0.55, -radius * 0.32),
          radius: radius * 0.86,
        ),
      ),
    );
    canvas.drawPath(crescent, Paint()..color = gold);
  }

  void _archFrame(Canvas canvas, double w, double h) {
    final frame = w * 0.045;
    final arch = _arch(w, h, frame / 2);
    canvas.drawPath(arch, Paint()..color = green);
    canvas.drawPath(
      arch,
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = frame,
    );
    canvas.drawPath(
      _arch(w, h, w * 0.10),
      Paint()
        ..color = gold.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    switch (design) {
      case SplashDesign.mihrab:
        _archFrame(canvas, w, h);
        _crescent(canvas, Offset(w * 0.46, h * 0.55), w * 0.27);
        canvas.drawPath(
          _star(Offset(w * 0.69, h * 0.31), w * 0.07, w * 0.029),
          Paint()..color = gold,
        );
      case SplashDesign.dawn:
        _archFrame(canvas, w, h);
        // شمس طالعة فوق أفق جوه المحراب
        final sunC = Offset(w / 2, h * 0.62);
        final sunR = w * 0.24;
        for (var i = 0; i < 7; i++) {
          final ang = math.pi + i * math.pi / 6;
          final p1 = sunC + Offset(math.cos(ang), math.sin(ang)) * sunR * 1.18;
          final p2 = sunC + Offset(math.cos(ang), math.sin(ang)) * sunR * 1.42;
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = gold
              ..strokeWidth = w * 0.022
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawArc(
          Rect.fromCircle(center: sunC, radius: sunR),
          math.pi,
          math.pi,
          true,
          Paint()..color = gold,
        );
        canvas.drawLine(
          Offset(w * 0.20, h * 0.62),
          Offset(w * 0.80, h * 0.62),
          Paint()
            ..color = gold
            ..strokeWidth = w * 0.03
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(w * 0.30, h * 0.72),
          Offset(w * 0.70, h * 0.72),
          Paint()
            ..color = gold.withValues(alpha: 0.6)
            ..strokeWidth = w * 0.02
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawPath(
          _star(Offset(w * 0.30, h * 0.26), w * 0.05, w * 0.021),
          Paint()..color = gold,
        );
        canvas.drawPath(
          _star(Offset(w * 0.70, h * 0.26), w * 0.05, w * 0.021),
          Paint()..color = gold,
        );
      case SplashDesign.tasbih:
        // سبحة: حبات دهبي في دايرة حوالين هلال (الدوران في حركة الدخلة)
        final c = Offset(w / 2, h * 0.50);
        final ringR = w * 0.38;
        for (var i = 0; i < 33; i++) {
          final ang = i * 2 * math.pi / 33 - math.pi / 2;
          final bead = c + Offset(math.cos(ang), math.sin(ang)) * ringR;
          canvas.drawCircle(
            bead,
            w * 0.032,
            Paint()..color = i % 11 == 0 ? green2 : gold,
          );
        }
        _crescent(canvas, Offset(w * 0.47, h * 0.50), w * 0.20);
        canvas.drawPath(
          _star(Offset(w * 0.63, h * 0.38), w * 0.055, w * 0.023),
          Paint()..color = gold,
        );
        // شرّابة السبحة تحت
        canvas.drawLine(
          Offset(w / 2, h * 0.50 + ringR),
          Offset(w / 2, h * 0.97),
          Paint()
            ..color = gold
            ..strokeWidth = w * 0.02
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          Offset(w / 2, h * 0.97),
          w * 0.035,
          Paint()..color = green2,
        );
      case SplashDesign.mushaf:
        // مصحف مفتوح ونجوم وهلال فوقه
        _crescent(canvas, Offset(w * 0.44, h * 0.24), w * 0.15);
        canvas.drawPath(
          _star(Offset(w * 0.64, h * 0.16), w * 0.06, w * 0.025),
          Paint()..color = gold,
        );
        canvas.drawPath(
          _star(Offset(w * 0.80, h * 0.30), w * 0.045, w * 0.019),
          Paint()..color = gold,
        );
        canvas.drawPath(
          _star(Offset(w * 0.18, h * 0.34), w * 0.045, w * 0.019),
          Paint()..color = gold,
        );
        final top = h * 0.48, bottom = h * 0.90, cx = w / 2;
        final book = Path()
          ..moveTo(cx, top + h * 0.06)
          ..quadraticBezierTo(
            w * 0.28,
            top - h * 0.03,
            w * 0.08,
            top + h * 0.02,
          )
          ..lineTo(w * 0.08, bottom - h * 0.04)
          ..quadraticBezierTo(
            w * 0.28,
            bottom - h * 0.11,
            cx,
            bottom - h * 0.05,
          )
          ..quadraticBezierTo(
            w * 0.72,
            bottom - h * 0.11,
            w * 0.92,
            bottom - h * 0.04,
          )
          ..lineTo(w * 0.92, top + h * 0.02)
          ..quadraticBezierTo(w * 0.72, top - h * 0.03, cx, top + h * 0.06)
          ..close();
        canvas.drawPath(book, Paint()..color = green);
        canvas.drawPath(
          book,
          Paint()
            ..color = gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.03,
        );
        canvas.drawLine(
          Offset(cx, top + h * 0.06),
          Offset(cx, bottom - h * 0.05),
          Paint()
            ..color = gold
            ..strokeWidth = w * 0.018,
        );
        for (var i = 0; i < 3; i++) {
          final y = top + h * (0.14 + i * 0.09);
          canvas.drawLine(
            Offset(w * 0.17, y),
            Offset(w * 0.42, y - h * 0.015),
            Paint()
              ..color = gold.withValues(alpha: 0.75)
              ..strokeWidth = w * 0.016
              ..strokeCap = StrokeCap.round,
          );
          canvas.drawLine(
            Offset(w * 0.58, y - h * 0.015),
            Offset(w * 0.83, y),
            Paint()
              ..color = gold.withValues(alpha: 0.75)
              ..strokeWidth = w * 0.016
              ..strokeCap = StrokeCap.round,
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant _LogoPainter oldDelegate) =>
      oldDelegate.design != design;
}

/// ظل مسجد أخضر غامق: قبة وسطية ومئذنتين، مرسوم رسمًا.
class MosqueSilhouette extends StatelessWidget {
  const MosqueSilhouette({super.key});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _MosquePainter(), size: Size.infinite);
}

class _MosquePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = green;
    final base = h; // خط الأرض
    // مبنى المسجد
    final buildingTop = h * 0.58;
    canvas.drawRect(Rect.fromLTRB(w * 0.16, buildingTop, w * 0.84, base), fill);
    // القبة الوسطية
    final domeCx = w / 2, domeBase = buildingTop, domeR = w * 0.20;
    final dome = Path()
      ..moveTo(domeCx - domeR, domeBase)
      ..quadraticBezierTo(
        domeCx - domeR,
        domeBase - domeR * 1.25,
        domeCx,
        domeBase - domeR * 1.55,
      )
      ..quadraticBezierTo(
        domeCx + domeR,
        domeBase - domeR * 1.25,
        domeCx + domeR,
        domeBase,
      )
      ..close();
    canvas.drawPath(dome, fill);
    // هلال صغير فوق القبة
    final finialY = domeBase - domeR * 1.55;
    canvas.drawLine(
      Offset(domeCx, finialY),
      Offset(domeCx, finialY - h * 0.07),
      Paint()
        ..color = green
        ..strokeWidth = w * 0.012,
    );
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(domeCx, finialY - h * 0.10),
          radius: w * 0.028,
        ),
      ),
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(domeCx + w * 0.014, finialY - h * 0.112),
          radius: w * 0.024,
        ),
      ),
    );
    canvas.drawPath(crescent, Paint()..color = gold);
    // قباب جانبية صغيرة
    for (final fx in [0.30, 0.70]) {
      final cx = w * fx, r = w * 0.085;
      final d = Path()
        ..moveTo(cx - r, buildingTop)
        ..quadraticBezierTo(
          cx - r,
          buildingTop - r * 1.2,
          cx,
          buildingTop - r * 1.5,
        )
        ..quadraticBezierTo(cx + r, buildingTop - r * 1.2, cx + r, buildingTop)
        ..close();
      canvas.drawPath(d, fill);
    }
    // المئذنتين
    for (final fx in [0.10, 0.90]) {
      final cx = w * fx;
      final shaftW = w * 0.045;
      final topY = h * 0.16;
      canvas.drawRect(
        Rect.fromLTRB(cx - shaftW / 2, topY + h * 0.10, cx + shaftW / 2, base),
        fill,
      );
      // شرفة
      canvas.drawRect(
        Rect.fromLTRB(
          cx - shaftW * 0.95,
          h * 0.34,
          cx + shaftW * 0.95,
          h * 0.40,
        ),
        fill,
      );
      // رأس مخروطي
      final cone = Path()
        ..moveTo(cx - shaftW * 0.85, topY + h * 0.10)
        ..lineTo(cx, topY)
        ..lineTo(cx + shaftW * 0.85, topY + h * 0.10)
        ..close();
      canvas.drawPath(cone, fill);
      canvas.drawCircle(
        Offset(cx, topY - h * 0.015),
        w * 0.011,
        Paint()..color = gold,
      );
    }
    // شبابيك مقوسة مضيئة
    final win = Paint()..color = gold.withValues(alpha: 0.9);
    for (final fx in [0.30, 0.42, 0.58, 0.70]) {
      final cx = w * fx;
      final winPath = Path()
        ..moveTo(cx - w * 0.022, base - h * 0.06)
        ..lineTo(cx - w * 0.022, buildingTop + h * 0.16)
        ..quadraticBezierTo(
          cx,
          buildingTop + h * 0.08,
          cx + w * 0.022,
          buildingTop + h * 0.16,
        )
        ..lineTo(cx + w * 0.022, base - h * 0.06)
        ..close();
      canvas.drawPath(winPath, win);
    }
    // باب وسطي مقوس
    final door = Path()
      ..moveTo(w * 0.465, base)
      ..lineTo(w * 0.465, buildingTop + h * 0.20)
      ..quadraticBezierTo(
        w / 2,
        buildingTop + h * 0.10,
        w * 0.535,
        buildingTop + h * 0.20,
      )
      ..lineTo(w * 0.535, base)
      ..close();
    canvas.drawPath(door, Paint()..color = gold.withValues(alpha: 0.95));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class SplashGate extends StatefulWidget {
  const SplashGate({super.key});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with SingleTickerProviderStateMixin {
  bool done = false;
  Timer? _timer;
  late final AnimationController _ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..forward();

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2500), _finish);
  }

  void _finish() {
    if (mounted && !done) {
      setState(() => done = true);
      // فحص تحديث خفيف مرة في اليوم بالكتير
      if (app.g('autoUpdateCheck', true) == true &&
          app.g('lastUpdateCheck', '') != todayKey()) {
        app.s['lastUpdateCheck'] = todayKey();
        app.save();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) checkForUpdate(context);
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  Animation<double> _seg(
    double begin,
    double end, [
    Curve curve = Curves.easeOut,
  ]) => CurvedAnimation(
    parent: _ctl,
    curve: Interval(begin, end, curve: curve),
  );

  Widget _riseFade(Animation<double> a, Widget child, [double dy = 26]) =>
      FadeTransition(
        opacity: a,
        child: AnimatedBuilder(
          animation: a,
          builder: (_, c) => Transform.translate(
            offset: Offset(0, dy * (1 - a.value)),
            child: c,
          ),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (done) return Shell();
    final logoA = _seg(0.0, 0.45, Curves.easeOutCubic);
    final nameA = _seg(0.32, 0.62);
    final tagA = _seg(0.50, 0.78);
    final barA = _seg(0.55, 0.98, Curves.easeInOut);
    final creditA = _seg(0.68, 0.95);
    if (splashDesign == SplashDesign.dawn) {
      return _buildDawn(nameA, tagA, barA, creditA);
    }
    // نجوم دهبي حوالين الشعار: (مكان أفقي، مكان رأسي، حجم، بداية الظهور)
    const stars = <(double, double, double, double)>[
      (0.20, 0.24, 15, 0.15),
      (0.80, 0.20, 12, 0.28),
      (0.13, 0.40, 11, 0.42),
      (0.87, 0.38, 14, 0.52),
      (0.26, 0.13, 10, 0.62),
      (0.74, 0.55, 10, 0.70),
    ];
    return Scaffold(
      backgroundColor: cream,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final logoW = (w * 0.40).clamp(118.0, 185.0);
            final nameSize = (w * 0.115).clamp(34.0, 48.0);
            final tagSize = (w * 0.052).clamp(16.0, 21.0);
            final barW = (w * 0.34).clamp(110.0, 160.0);
            return Stack(
              children: [
                // نجوم بتنوّر حوالين الشعار
                for (final (fx, fy, sz, at) in stars)
                  Positioned(
                    left: w * fx - sz / 2,
                    top: box.maxHeight * fy - sz / 2,
                    child: AnimatedBuilder(
                      animation: _ctl,
                      builder: (_, __) {
                        final t = ((_ctl.value - at) / 0.30).clamp(0.0, 1.0);
                        final twinkle = math.sin(t * math.pi);
                        return Opacity(
                          opacity: (0.25 + 0.75 * twinkle) * (t > 0 ? 1 : 0),
                          child: Transform.scale(
                            scale: 0.6 + 0.55 * twinkle,
                            child: Icon(Icons.star, color: gold, size: sz),
                          ),
                        );
                      },
                    ),
                  ),
                // المحتوى في النص بالظبط مهما كان اتجاه الواجهة
                Positioned.fill(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _riseFade(
                        logoA,
                        ScaleTransition(
                          scale: Tween(begin: 0.82, end: 1.0).animate(logoA),
                          child: splashDesign == SplashDesign.tasbih
                              ? AnimatedBuilder(
                                  animation: _ctl,
                                  builder: (_, c) => Transform.rotate(
                                    angle: _ctl.value * math.pi / 3,
                                    child: c,
                                  ),
                                  child: LogoMark(size: logoW),
                                )
                              : LogoMark(size: logoW),
                        ),
                        38,
                      ),
                      SizedBox(height: logoW * 0.16),
                      _riseFade(
                        nameA,
                        Text(
                          'أذكاري',
                          textAlign: TextAlign.center,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            color: green,
                            fontSize: nameSize,
                            fontWeight: FontWeight.bold,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _riseFade(
                        tagA,
                        Text(
                          'تسبيح • أذكار • قرآن',
                          textAlign: TextAlign.center,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            color: gold,
                            fontSize: tagSize,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 30),
                      FadeTransition(
                        opacity: _seg(0.52, 0.68),
                        child: Container(
                          width: barW,
                          height: 5,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5DCC3),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: AnimatedBuilder(
                            animation: barA,
                            builder: (_, __) => FractionallySizedBox(
                              alignment: Alignment.centerRight,
                              widthFactor: barA.value.clamp(0.0, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: gold,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // إعداد محمد مجدي في آخر الشاشة في النص
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 26),
                      child: FadeTransition(
                        opacity: creditA,
                        child: const Text(
                          'إعداد محمد مجدي',
                          textAlign: TextAlign.center,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(color: green, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// دخلة «نور الفجر»: سماء متدرجة وشمس بتطلع ورا ظل مسجد.
  Widget _buildDawn(
    Animation<double> nameA,
    Animation<double> tagA,
    Animation<double> barA,
    Animation<double> creditA,
  ) {
    final sunA = _seg(0.05, 0.85, Curves.easeOutCubic);
    return Scaffold(
      backgroundColor: green,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth, h = box.maxHeight;
            final nameSize = (w * 0.115).clamp(34.0, 48.0);
            final tagSize = (w * 0.052).clamp(16.0, 21.0);
            final barW = (w * 0.34).clamp(110.0, 160.0);
            final sunR = (w * 0.16).clamp(52.0, 92.0);
            return AnimatedBuilder(
              animation: _ctl,
              builder: (context, _) {
                final t = _ctl.value;
                // الشمس بتطلع من ورا المسجد لفوق القبة
                final sunBottom = h * (0.20 + 0.30 * sunA.value);
                return Stack(
                  children: [
                    // السماء المتدرجة: أخضر غامق فوق، دهبي وكريمي تحت
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: const [
                              green,
                              Color(0xFF14532D),
                              Color(0xFF8A6D1F),
                              gold,
                              cream,
                            ],
                            stops: [
                              0.0,
                              0.34 + 0.10 * t,
                              0.58 + 0.08 * t,
                              0.78,
                              1.0,
                            ],
                          ),
                        ),
                      ),
                    ),
                    // نجوم بتختفي مع طلوع الفجر
                    for (final (fx, fy, sz) in const [
                      (0.16, 0.10, 13.0),
                      (0.82, 0.08, 11.0),
                      (0.68, 0.18, 9.0),
                      (0.28, 0.20, 9.0),
                      (0.50, 0.06, 10.0),
                    ])
                      Positioned(
                        left: w * fx - sz / 2,
                        top: h * fy - sz / 2,
                        child: Opacity(
                          opacity: (1 - t * 1.6).clamp(0.0, 0.9),
                          child: Icon(Icons.star, color: cream, size: sz),
                        ),
                      ),
                    // الشمس المضيئة بتطلع
                    Positioned(
                      left: w / 2 - sunR,
                      bottom: sunBottom - sunR,
                      child: Container(
                        key: const ValueKey('splashMark'),
                        width: sunR * 2,
                        height: sunR * 2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [
                              Color(0xFFFFF3C4),
                              Color(0xFFF2C94C),
                              gold,
                            ],
                            stops: [0.0, 0.55, 1.0],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: gold.withValues(alpha: 0.55),
                              blurRadius: sunR * 0.9,
                              spreadRadius: sunR * 0.25,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // ظل المسجد تحت، الشمس وراه
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: h * 0.42,
                      child: const MosqueSilhouette(),
                    ),
                    // الاسم والوصف وشريط التقدم في النص
                    Positioned(
                      left: 0,
                      right: 0,
                      top: h * 0.13,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _riseFade(
                            nameA,
                            Text(
                              'أذكاري',
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                color: cream,
                                fontSize: nameSize,
                                fontWeight: FontWeight.bold,
                                height: 1.15,
                                shadows: const [
                                  Shadow(color: green, blurRadius: 18),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          _riseFade(
                            tagA,
                            Text(
                              'تسبيح • أذكار • قرآن',
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                color: const Color(0xFFF2C94C),
                                fontSize: tagSize,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 26),
                          FadeTransition(
                            opacity: _seg(0.52, 0.68),
                            child: Container(
                              width: barW,
                              height: 5,
                              decoration: BoxDecoration(
                                color: cream.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: FractionallySizedBox(
                                alignment: Alignment.centerRight,
                                widthFactor: barA.value.clamp(0.0, 1.0),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2C94C),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // إعداد محمد مجدي تحت في النص فوق ظل المسجد
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 22),
                          child: FadeTransition(
                            opacity: creditA,
                            child: const Text(
                              'إعداد محمد مجدي',
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(color: cream, fontSize: 15),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// ---------- أذكار خاصة ----------
class CustomAzkarView extends StatefulWidget {
  const CustomAzkarView({super.key});
  @override
  State<CustomAzkarView> createState() => _CustomAzkarViewState();
}

class _CustomAzkarViewState extends State<CustomAzkarView> {
  final textCtl = TextEditingController();
  final countCtl = TextEditingController(text: '33');
  int? editing;

  List<Map<String, dynamic>> get items => (app.g('customAzkar', []) as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  void persist(List<Map<String, dynamic>> list) {
    app.s['customAzkar'] = list;
    app.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final list = items;
    final zikrs = list
        .map((e) => Zikr(e['t'] as String, (e['n'] as num).toInt()))
        .toList();
    return Column(
      children: [
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'اعمل أذكارك بنفسك: اكتب الذكر وحدد عدده، وهيظهر هنا بعدّاد زي باقي الأذكار.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ZikrListView.wird(
                  kind: 'custom',
                  items: zikrs,
                  progressKey: 'custom',
                ),
        ),
        if (list.isNotEmpty)
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (var i = 0; i < list.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: InputChip(
                      label: Text(
                        '${(list[i]['t'] as String).length > 18 ? '${(list[i]['t'] as String).substring(0, 18)}…' : list[i]['t']} ×${arNum(list[i]['n'])}',
                      ),
                      onPressed: () => setState(() {
                        editing = i;
                        textCtl.text = list[i]['t'] as String;
                        countCtl.text = '${list[i]['n']}';
                      }),
                      onDeleted: () {
                        list.removeAt(i);
                        editing = null;
                        persist(list);
                      },
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: textCtl,
                  decoration: const InputDecoration(
                    hintText: 'نص الذكر…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: countCtl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'العدد',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final t = textCtl.text.trim();
                  final n = int.tryParse(countCtl.text.trim()) ?? 0;
                  if (t.isEmpty || n <= 0) {
                    toast(context, 'اكتب الذكر وعدد أكبر من صفر');
                    return;
                  }
                  if (editing != null && editing! < list.length) {
                    list[editing!] = {'t': t, 'n': n};
                  } else {
                    list.add({'t': t, 'n': n});
                  }
                  editing = null;
                  textCtl.clear();
                  persist(list);
                  toast(context, 'اتحفظ الذكر');
                },
                child: Text(editing == null ? 'إضافة' : 'حفظ التعديل'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------- أذونات التنبيهات ----------
class _PermissionCards extends StatefulWidget {
  const _PermissionCards();
  @override
  State<_PermissionCards> createState() => _PermissionCardsState();
}

class _PermissionCardsState extends State<_PermissionCards> {
  bool? notif;
  bool? exact;

  Future<void> refresh() async {
    try {
      final n = await _nativeCh.invokeMethod<bool>('notifPermission');
      final e = await _nativeCh.invokeMethod<bool>('canExactAlarm');
      if (mounted) {
        setState(() {
          notif = n ?? true;
          exact = e ?? true;
        });
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Card(
          color: notif == false ? gold.withValues(alpha: 0.2) : null,
          child: ListTile(
            leading: Icon(
              notif == false
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined,
              color: green2,
            ),
            title: Text(
              notif == false ? 'إذن الإشعارات مش مفعّل' : 'إذن الإشعارات مفعّل',
            ),
            subtitle: const Text(
              'تنبيهات أذكار الصباح والمساء هي أهم حاجة هتفكرك ترجع للبرنامج كل يوم، فمحتاجة إذن الإشعارات.',
            ),
            trailing: notif == false
                ? FilledButton(
                    onPressed: () async {
                      await _nativeCh.invokeMethod('requestPermissions', {});
                      await Future.delayed(const Duration(seconds: 1));
                      await refresh();
                      app.scheduleNotifications();
                    },
                    child: const Text('تفعيل'),
                  )
                : const Icon(Icons.check_circle, color: green2),
          ),
        ),
        if (exact == false)
          Card(
            color: gold.withValues(alpha: 0.2),
            child: ListTile(
              leading: const Icon(Icons.alarm_outlined, color: green2),
              title: const Text('المنبهات الدقيقة مش مفعّلة'),
              subtitle: const Text(
                'فعّلها عشان تنبيهات الأذكار والصلاة توصل في معادها بالظبط مش متأخرة.',
              ),
              trailing: FilledButton(
                onPressed: () async {
                  await _nativeCh.invokeMethod('requestExactAlarm');
                  await Future.delayed(const Duration(seconds: 2));
                  await refresh();
                  app.scheduleNotifications();
                },
                child: const Text('تفعيل'),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------- النسخة الاحتياطية ----------
class BackupPage extends StatelessWidget {
  const BackupPage({super.key});
  @override
  Widget build(BuildContext context) {
    return subPage(
      'النسخة الاحتياطية',
      ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'النسخة الاحتياطية فيها تقدمك والختمة وأسماء الصدقة الجارية وأذكارك الخاصة والمفضلة والإعدادات. صدّرها واحفظ الملف أو ابعته لنفسك، واستوردها على أي موبايل تاني عشان ترجع كل حاجة.',
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('تصدير نسخة احتياطية'),
            onPressed: () async {
              final payload = jsonEncode({
                'app': 'azkar',
                'version': 1,
                'exportedAt': DateTime.now().toIso8601String(),
                'state': app.s,
              });
              try {
                await _nativeCh.invokeMethod('exportBackup', {'json': payload});
              } catch (_) {
                if (context.mounted) toast(context, 'التصدير مكملش');
              }
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.download_outlined),
            label: const Text('استيراد نسخة احتياطية'),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('استيراد نسخة احتياطية'),
                  content: const Text(
                    'الاستيراد هيستبدل تقدمك وإعداداتك الحالية باللي في الملف. متأكد؟',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('إلغاء'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('استيراد'),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              try {
                await _nativeCh.invokeMethod('importBackup');
                if (context.mounted) {
                  toast(context, 'اختار ملف النسخة الاحتياطية');
                }
              } catch (_) {
                if (context.mounted) toast(context, 'الاستيراد مكملش');
              }
            },
          ),
        ],
      ),
    );
  }
}

// ---------- بحث في المصحف أوفلاين ----------
String normArabic(String s) => s
    .replaceAll(RegExp(r'[ً-ٰٟۖ-ۭ]'), '')
    .replaceAll('ٱ', 'ا')
    .replaceAll('إ', 'ا')
    .replaceAll('أ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي');

class QuranSearchPage extends StatefulWidget {
  const QuranSearchPage({super.key});
  @override
  State<QuranSearchPage> createState() => _QuranSearchPageState();
}

class _QuranSearchPageState extends State<QuranSearchPage> {
  List<Map<String, Object>> results = [];
  bool searching = false;
  String query = '';

  Future<void> search(String q) async {
    query = q.trim();
    if (query.length < 2) {
      setState(() => results = []);
      return;
    }
    setState(() => searching = true);
    _bundledQuran ??=
        jsonDecode(await rootBundle.loadString('assets/quran.json')) as List;
    final nq = normArabic(query);
    final found = <Map<String, Object>>[];
    for (var s = 0; s < 114 && found.length < 100; s++) {
      final ayahs = _bundledQuran![s] as List;
      for (var a = 0; a < ayahs.length && found.length < 100; a++) {
        final text = ayahs[a] as String;
        if (normArabic(text).contains(nq)) {
          found.add({'surah': s + 1, 'ayah': a + 1, 'text': text});
        }
      }
    }
    if (mounted) {
      setState(() {
        results = found;
        searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return subPage(
      'بحث في المصحف',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'ابحث بكلمة أو جزء من آية… (شغال أوفلاين)',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: search,
            ),
          ),
          if (searching) const LinearProgressIndicator(),
          if (query.length >= 2 && !searching)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'لقينا ${arNum(results.length)} نتيجة'
                  '${results.length >= 100 ? ' (أول ١٠٠)' : ''}',
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: results.length,
              itemBuilder: (context, i) {
                final r = results[i];
                return Card(
                  child: ListTile(
                    title: Text(
                      r['text'] as String,
                      style: const TextStyle(fontSize: 18, height: 1.9),
                    ),
                    subtitle: Text(
                      'سورة ${surahNames[(r['surah'] as int) - 1]} • الآية ${arNum(r['ayah']!)}',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReaderPage(
                          surah: r['surah'] as int,
                          ayah: r['ayah'] as int,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- توفير البطارية ----------
class _BatteryCard extends StatefulWidget {
  const _BatteryCard();
  @override
  State<_BatteryCard> createState() => _BatteryCardState();
}

class _BatteryCardState extends State<_BatteryCard> {
  bool? exempt;
  @override
  void initState() {
    super.initState();
    _nativeCh
        .invokeMethod<bool>('batteryExempt')
        .then((v) {
          if (mounted) setState(() => exempt = v ?? true);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: exempt == false ? gold.withValues(alpha: 0.2) : null,
      child: ListTile(
        leading: const Icon(Icons.battery_saver_outlined, color: green2),
        title: Text(
          exempt == false
              ? 'استثنِ أذكاري من توفير البطارية'
              : 'أذكاري مستثنى من توفير البطارية',
        ),
        subtitle: const Text(
          'بعض الموبايلات بتأخر التنبيهات عشان توفر بطارية. الاستثناء بيخلي تنبيهات الأذكار والصلاة توصل في معادها.',
        ),
        trailing: exempt == false
            ? FilledButton(
                onPressed: () async {
                  await _nativeCh.invokeMethod('requestBatteryExempt');
                  await Future.delayed(const Duration(seconds: 2));
                  final v = await _nativeCh.invokeMethod<bool>('batteryExempt');
                  if (mounted) setState(() => exempt = v ?? false);
                },
                child: const Text('استثناء'),
              )
            : const Icon(Icons.check_circle, color: green2),
      ),
    );
  }
}

// ---------- المصادر ----------
class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});
  @override
  Widget build(BuildContext context) {
    Widget src(String title, String body) => Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            const SizedBox(height: 6),
            Text(body, style: const TextStyle(height: 1.8)),
          ],
        ),
      ),
    );
    return subPage(
      'المصادر',
      ListView(
        padding: const EdgeInsets.all(14),
        children: [
          src(
            'نص القرآن الكريم',
            'الرسم العثماني من AlQuran Cloud (إصدار quran-uthmani)، مضمّن داخل التطبيق للقراءة أوفلاين: ١١٤ سورة و٦٢٣٦ آية.',
          ),
          src(
            'التفسير',
            'التفسير الميسّر (إصدار ar.muyassar من AlQuran Cloud)، يتحمل أول مرة لكل سورة ويتحفظ على الجهاز.',
          ),
          src(
            'الصوت',
            'تلاوة مشاري راشد العفاسي من Islamic Network CDN (cdn.islamic.network)، سورة كاملة وآية بآية، والتحميل أوفلاين اختياري.',
          ),
          src(
            'الأذكار والأدعية',
            'مكتبة حصن المسلم كاملة (١٣٢ بابًا و٢٦٧ ذكرًا) من الموقع الرسمي hisnmuslim.com API، للشيخ سعيد بن علي بن وهف القحطاني، مضمّنة في التطبيق وتشتغل أوفلاين. أذكار الصباح والمساء والنوم والاستيقاظ وبعد الصلاة بأعدادها وفضائلها من نفس الكتاب.',
          ),
          src(
            'خط المصحف',
            'خط «أميري قرآن» (Amiri Quran) لخالد حسني وسيباستيان كوش، مضمّن في التطبيق برخصة SIL Open Font License 1.1 المفتوحة، ونص الرخصة محفوظ مع ملفات المشروع.',
          ),
          src(
            'صوت الأذان',
            'تسجيل «Beautiful adhan» للمؤذن Adam-synagda، رخصة CC0 1.0 (ملكية عامة) من ويكيميديا كومنز — File:Beautiful_adhan.ogg.',
          ),
          src(
            'مواقيت الصلاة والقبلة والتاريخ الهجري',
            'حساب فلكي على الجهاز من غير نت: الهيئة المصرية افتراضيًا (فجر ١٩٫٥° وعشاء ١٧٫٥°) وطرق أخرى بزواياها المعروفة، والقبلة باتجاه الكعبة من موقعك، والتاريخ الهجري حسابي مع إمكانية ضبطه بيوم.',
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                'أذكاري — إعداد محمد مجدي',
                style: TextStyle(color: gold, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- مكتبة حصن المسلم ----------
class HisnView extends StatefulWidget {
  const HisnView({super.key});
  @override
  State<HisnView> createState() => _HisnViewState();
}

class _HisnViewState extends State<HisnView> {
  List<dynamic>? chapters;
  String q = '';

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/hisn.json').then((raw) {
      if (mounted) setState(() => chapters = jsonDecode(raw) as List);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (chapters == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final nq = normArabic(q);
    final shown = chapters!.where((c) {
      if (nq.isEmpty) return true;
      final m = c as Map;
      if (normArabic(m['title'] as String).contains(nq)) return true;
      return (m['items'] as List).any(
        (i) => normArabic((i as Map)['t'] as String).contains(nq),
      );
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'ابحث في أبواب وأذكار حصن المسلم…',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => q = v.trim()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              'حصن المسلم كامل: ${arNum(chapters!.length)} باب — شغال أوفلاين',
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final c = Map<String, dynamic>.from(shown[i] as Map);
              final items = (c['items'] as List)
                  .map(
                    (e) => Zikr(
                      (e as Map)['t'] as String,
                      ((e)['n'] as num).toInt(),
                    ),
                  )
                  .toList();
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: green,
                    child: Text(
                      arNum(c['id']),
                      style: const TextStyle(color: cream, fontSize: 12),
                    ),
                  ),
                  title: Text(
                    c['title'] as String,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text('${arNum(items.length)} ذكر'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AnimatedBuilder(
                        animation: app,
                        builder: (context, _) => subPage(
                          c['title'] as String,
                          ZikrListView.wird(
                            kind: 'hisn',
                            items: items,
                            progressKey: 'hisn${c['id']}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
