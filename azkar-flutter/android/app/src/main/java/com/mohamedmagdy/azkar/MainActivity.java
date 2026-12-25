package com.mohamedmagdy.azkar;

import android.Manifest;
import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.media.AudioAttributes;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.Settings;

import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.json.JSONArray;
import org.json.JSONObject;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    static String pendingOpen;
    private MethodChannel nativeChannel;
    private MediaPlayer player;
    private String playerSrc;
    private boolean playerReady;
    private boolean playerDone;
    boolean playerError;
    private SensorManager sensorManager;
    private SensorEventListener sensorListener;
    private final float[] accel = new float[3];
    private final float[] magnet = new float[3];
    private boolean hasAccel, hasMagnet;

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        SharedPreferences prefs = getSharedPreferences("azkar", Context.MODE_PRIVATE);

        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "azkar/store")
                .setMethodCallHandler((call, result) -> {
                    if ("load".equals(call.method)) {
                        Map<String, String> all = new HashMap<>();
                        for (Map.Entry<String, ?> e : prefs.getAll().entrySet()) {
                            if (e.getValue() instanceof String) {
                                all.put(e.getKey(), (String) e.getValue());
                            }
                        }
                        result.success(all);
                    } else if ("set".equals(call.method)) {
                        String key = call.argument("key");
                        String value = call.argument("value");
                        SharedPreferences.Editor ed = prefs.edit();
                        if (value == null) ed.remove(key); else ed.putString(key, value);
                        ed.apply();
                        result.success(null);
                    } else {
                        result.notImplemented();
                    }
                });

        nativeChannel = new MethodChannel(
                engine.getDartExecutor().getBinaryMessenger(), "azkar/native");
        nativeChannel.setMethodCallHandler((call, result) -> {
                    try {
                        handle(call.method, call.arguments, result);
                    } catch (Exception e) {
                        result.error("native", String.valueOf(e.getMessage()), null);
                    }
                });

        new EventChannel(engine.getDartExecutor().getBinaryMessenger(), "azkar/compass")
                .setStreamHandler(new EventChannel.StreamHandler() {
                    @Override
                    public void onListen(Object args, EventChannel.EventSink sink) {
                        startCompass(sink);
                    }
                    @Override
                    public void onCancel(Object args) {
                        stopCompass();
                    }
                });
    }

    @Override
    protected void onCreate(android.os.Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (getIntent() != null) {
            String open = getIntent().getStringExtra("open");
            if (open != null && !open.isEmpty()) pendingOpen = open;
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        String open = intent.getStringExtra("open");
        if (open != null && !open.isEmpty()) {
            pendingOpen = open;
            if (nativeChannel != null) {
                nativeChannel.invokeMethod("openTarget", open);
            }
        }
    }

    /** منبه دقيق لو الإذن متاح، وإلا أقرب منبه مسموح */
    public static void setAlarm(AlarmManager am, long when, PendingIntent pi) {
        try {
            if (Build.VERSION.SDK_INT >= 31 && am.canScheduleExactAlarms()) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, pi);
            } else if (Build.VERSION.SDK_INT >= 23) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, pi);
            } else {
                am.set(AlarmManager.RTC_WAKEUP, when, pi);
            }
        } catch (SecurityException e) {
            try {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, pi);
            } catch (Exception ignored) {
            }
        }
    }

    @SuppressWarnings("unchecked")
    private void handle(String method, Object argsObj, MethodChannel.Result result) throws Exception {
        Map<String, Object> args = argsObj instanceof Map
                ? (Map<String, Object>) argsObj : new HashMap<>();
        switch (method) {
            case "vibrate": {
                long ms = args.get("ms") instanceof Number
                        ? ((Number) args.get("ms")).longValue() : 15;
                Vibrator v = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);
                if (v != null) {
                    if (Build.VERSION.SDK_INT >= 26) {
                        v.vibrate(VibrationEffect.createOneShot(ms,
                                VibrationEffect.DEFAULT_AMPLITUDE));
                    } else {
                        v.vibrate(ms);
                    }
                }
                result.success(null);
                break;
            }
            case "openUrl": {
                Intent i = new Intent(Intent.ACTION_VIEW,
                        android.net.Uri.parse(String.valueOf(args.get("url"))));
                startActivity(i);
                result.success(null);
                break;
            }
            case "shareText": {
                Intent i = new Intent(Intent.ACTION_SEND);
                i.setType("text/plain");
                i.putExtra(Intent.EXTRA_TEXT, String.valueOf(args.get("text")));
                startActivity(Intent.createChooser(i, "مشاركة"));
                result.success(null);
                break;
            }
            case "shareImage": {
                byte[] bytes = (byte[]) args.get("bytes");
                String name = args.get("name") == null ? "ayah.png"
                        : String.valueOf(args.get("name"));
                File dir = new File(getCacheDir(), "shared");
                if (!dir.exists()) dir.mkdirs();
                File f = new File(dir, name);
                try (FileOutputStream out = new FileOutputStream(f)) {
                    out.write(bytes);
                }
                Uri uri = FileProvider.getUriForFile(this,
                        "com.mohamedmagdy.azkar.fileprovider", f);
                Intent i = new Intent(Intent.ACTION_SEND);
                i.setType("image/png");
                i.putExtra(Intent.EXTRA_STREAM, uri);
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                startActivity(Intent.createChooser(i, "مشاركة الآية"));
                result.success(null);
                break;
            }
            case "requestPermissions": {
                List<String> need = new ArrayList<>();
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(
                        Manifest.permission.POST_NOTIFICATIONS)
                        != PackageManager.PERMISSION_GRANTED) {
                    need.add(Manifest.permission.POST_NOTIFICATIONS);
                }
                if (Boolean.TRUE.equals(args.get("location"))
                        && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                        != PackageManager.PERMISSION_GRANTED) {
                    need.add(Manifest.permission.ACCESS_FINE_LOCATION);
                    need.add(Manifest.permission.ACCESS_COARSE_LOCATION);
                }
                if (!need.isEmpty() && Build.VERSION.SDK_INT >= 23) {
                    requestPermissions(need.toArray(new String[0]), 42);
                }
                result.success(null);
                break;
            }
            case "getLocation": {
                getLocation(result);
                break;
            }
            case "scheduleNotifications": {
                List<Map<String, Object>> items =
                        (List<Map<String, Object>>) args.get("items");
                schedule(items);
                result.success(items == null ? 0 : items.size());
                break;
            }
            case "audioPlay": {
                String src = String.valueOf(args.get("src"));
                long pos = args.get("position") instanceof Number
                        ? ((Number) args.get("position")).longValue() : 0;
                audioPlay(src, (int) pos);
                result.success(null);
                break;
            }
            case "audioPause":
                if (player != null && playerReady) {
                    try { player.pause(); } catch (Exception ignored) {}
                }
                result.success(null);
                break;
            case "audioResume":
                if (player != null && playerReady) {
                    try { player.start(); playerDone = false; } catch (Exception ignored) {}
                }
                result.success(null);
                break;
            case "audioStop":
                stopPlayer();
                result.success(null);
                break;
            case "audioSeek": {
                long pos = args.get("position") instanceof Number
                        ? ((Number) args.get("position")).longValue() : 0;
                if (player != null && playerReady) {
                    try { player.seekTo((int) pos); } catch (Exception ignored) {}
                }
                result.success(null);
                break;
            }
            case "audioState": {
                Map<String, Object> st = new HashMap<>();
                int pos = 0, dur = 0;
                boolean playing = false;
                if (player != null && playerReady) {
                    try {
                        pos = player.getCurrentPosition();
                        dur = player.getDuration();
                        playing = player.isPlaying();
                    } catch (Exception ignored) {}
                }
                st.put("position", pos);
                st.put("duration", dur);
                st.put("playing", playing);
                st.put("done", playerDone);
                st.put("error", playerError);
                st.put("ready", playerReady);
                st.put("src", playerSrc);
                result.success(st);
                break;
            }
            case "download": {
                String url = String.valueOf(args.get("url"));
                String name = String.valueOf(args.get("name"));
                new Thread(() -> {
                    try {
                        File dir = audioDir();
                        File tmp = new File(dir, name + ".part");
                        File dest = new File(dir, name);
                        HttpURLConnection c = (HttpURLConnection)
                                new URL(url).openConnection();
                        c.setConnectTimeout(20000);
                        c.setReadTimeout(60000);
                        try (InputStream in = c.getInputStream();
                             FileOutputStream out = new FileOutputStream(tmp)) {
                            byte[] buf = new byte[16384];
                            int n;
                            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                        }
                        if (dest.exists()) dest.delete();
                        boolean ok = tmp.renameTo(dest);
                        new Handler(Looper.getMainLooper()).post(() -> {
                            if (ok) result.success(dest.getAbsolutePath());
                            else result.error("download", "rename failed", null);
                        });
                    } catch (Exception e) {
                        new Handler(Looper.getMainLooper()).post(() ->
                                result.error("download", String.valueOf(e.getMessage()), null));
                    }
                }).start();
                break;
            }
            case "listDownloads": {
                List<Map<String, Object>> out = new ArrayList<>();
                File[] files = audioDir().listFiles();
                if (files != null) {
                    for (File f : files) {
                        if (f.getName().endsWith(".part")) continue;
                        Map<String, Object> m = new HashMap<>();
                        m.put("name", f.getName());
                        m.put("path", f.getAbsolutePath());
                        m.put("size", f.length());
                        out.add(m);
                    }
                }
                result.success(out);
                break;
            }
            case "deleteDownload": {
                File f = new File(audioDir(), String.valueOf(args.get("name")));
                result.success(f.exists() && f.delete());
                break;
            }
            case "vibratePattern": {
                List<Object> pattern = (List<Object>) args.get("pattern");
                Vibrator v = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);
                if (v != null && pattern != null) {
                    long[] p = new long[pattern.size()];
                    for (int i = 0; i < pattern.size(); i++) {
                        p[i] = ((Number) pattern.get(i)).longValue();
                    }
                    if (Build.VERSION.SDK_INT >= 26) {
                        v.vibrate(VibrationEffect.createWaveform(p, -1));
                    } else {
                        v.vibrate(p, -1);
                    }
                }
                result.success(null);
                break;
            }
            case "consumeOpenTarget": {
                String open = pendingOpen;
                pendingOpen = null;
                result.success(open);
                break;
            }
            case "notifPermission": {
                boolean granted = Build.VERSION.SDK_INT < 33
                        || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                        == PackageManager.PERMISSION_GRANTED;
                result.success(granted);
                break;
            }
            case "canExactAlarm": {
                AlarmManager am = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
                boolean can = Build.VERSION.SDK_INT < 31
                        || (am != null && am.canScheduleExactAlarms());
                result.success(can);
                break;
            }
            case "requestExactAlarm": {
                if (Build.VERSION.SDK_INT >= 31) {
                    try {
                        Intent i = new Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                Uri.parse("package:" + getPackageName()));
                        startActivity(i);
                    } catch (Exception ignored) {
                    }
                }
                result.success(null);
                break;
            }
            case "updateWidget": {
                SharedPreferences wp =
                        getSharedPreferences("azkar_widget", Context.MODE_PRIVATE);
                wp.edit()
                        .putString("lat", String.valueOf(args.get("lat")))
                        .putString("lng", String.valueOf(args.get("lng")))
                        .putString("city", String.valueOf(args.get("city")))
                        .putString("fajrAngle", String.valueOf(args.get("fajrAngle")))
                        .putString("ishaAngle", String.valueOf(args.get("ishaAngle")))
                        .putString("ishaMinutes",
                                String.valueOf(((Number) args.get("ishaMinutes")).intValue()))
                        .putString("asrFactor",
                                String.valueOf(((Number) args.get("asrFactor")).intValue()))
                        .apply();
                AzkarWidgetProvider.refreshAll(this);
                result.success(null);
                break;
            }
            case "exportBackup": {
                String json = String.valueOf(args.get("json"));
                File dir = new File(getCacheDir(), "shared");
                if (!dir.exists()) dir.mkdirs();
                File f = new File(dir, "azkar-backup.json");
                try (FileOutputStream out = new FileOutputStream(f)) {
                    out.write(json.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                }
                Uri uri = FileProvider.getUriForFile(this,
                        "com.mohamedmagdy.azkar.fileprovider", f);
                Intent i = new Intent(Intent.ACTION_SEND);
                i.setType("application/json");
                i.putExtra(Intent.EXTRA_STREAM, uri);
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                startActivity(Intent.createChooser(i, "حفظ النسخة الاحتياطية"));
                result.success(null);
                break;
            }
            case "importBackup": {
                Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                i.setType("*/*");
                i.addCategory(Intent.CATEGORY_OPENABLE);
                startActivityForResult(i, 77);
                result.success(null);
                break;
            }
            case "batteryExempt": {
                android.os.PowerManager pm =
                        (android.os.PowerManager) getSystemService(Context.POWER_SERVICE);
                boolean exempt = Build.VERSION.SDK_INT < 23 || pm == null
                        || pm.isIgnoringBatteryOptimizations(getPackageName());
                result.success(exempt);
                break;
            }
            case "requestBatteryExempt": {
                if (Build.VERSION.SDK_INT >= 23) {
                    try {
                        Intent i = new Intent(
                                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                Uri.parse("package:" + getPackageName()));
                        startActivity(i);
                    } catch (Exception e) {
                        try {
                            startActivity(new Intent(
                                    Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
                        } catch (Exception ignored) {
                        }
                    }
                }
                result.success(null);
                break;
            }
            case "openAppSettings": {
                try {
                    Intent i = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + getPackageName()));
                    startActivity(i);
                } catch (Exception ignored) {
                }
                result.success(null);
                break;
            }
            default:
                result.notImplemented();
        }
    }

    private File audioDir() {
        File dir = new File(getFilesDir(), "audio");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    private void schedule(List<Map<String, Object>> items) {
        AlarmManager am = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;
        // إلغاء النطاق المعروف من المعرفات قبل إعادة الجدولة
        for (int id = 1000; id < 1400; id++) {
            Intent i = new Intent(this, NotifyReceiver.class);
            PendingIntent pi = PendingIntent.getBroadcast(this, id, i,
                    PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
            if (pi != null) {
                am.cancel(pi);
                pi.cancel();
            }
        }
        // حفظ القائمة عشان إعادة الجدولة بعد إعادة التشغيل
        try {
            JSONArray arr = new JSONArray();
            if (items != null) {
                for (Map<String, Object> it : items) {
                    JSONObject o = new JSONObject();
                    o.put("id", ((Number) it.get("id")).intValue());
                    o.put("time", ((Number) it.get("time")).longValue());
                    o.put("title", String.valueOf(it.get("title")));
                    o.put("body", String.valueOf(it.get("body")));
                    o.put("sound", String.valueOf(it.get("sound")));
                    o.put("open", it.get("open") == null ? "" : String.valueOf(it.get("open")));
                    arr.put(o);
                }
            }
            getSharedPreferences("azkar", Context.MODE_PRIVATE).edit()
                    .putString("scheduled_items", arr.toString()).apply();
        } catch (Exception ignored) {
        }
        if (items == null) return;
        for (Map<String, Object> it : items) {
            int id = ((Number) it.get("id")).intValue();
            long when = ((Number) it.get("time")).longValue();
            if (when <= System.currentTimeMillis()) continue;
            Intent i = new Intent(this, NotifyReceiver.class);
            i.putExtra("id", id);
            i.putExtra("title", String.valueOf(it.get("title")));
            i.putExtra("body", String.valueOf(it.get("body")));
            i.putExtra("sound", String.valueOf(it.get("sound")));
            i.putExtra("open", it.get("open") == null ? "" : String.valueOf(it.get("open")));
            PendingIntent pi = PendingIntent.getBroadcast(this, id, i,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            setAlarm(am, when, pi);
        }
    }

    private void getLocation(MethodChannel.Result result) {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                != PackageManager.PERMISSION_GRANTED
                && checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
                != PackageManager.PERMISSION_GRANTED) {
            result.success(null);
            return;
        }
        LocationManager lm = (LocationManager) getSystemService(Context.LOCATION_SERVICE);
        if (lm == null) {
            result.success(null);
            return;
        }
        Location best = null;
        for (String p : new String[]{LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER}) {
            try {
                Location l = lm.getLastKnownLocation(p);
                if (l != null && (best == null || l.getTime() > best.getTime())) best = l;
            } catch (Exception ignored) {}
        }
        if (best != null && System.currentTimeMillis() - best.getTime() < 30 * 60 * 1000L) {
            Map<String, Object> m = new HashMap<>();
            m.put("lat", best.getLatitude());
            m.put("lng", best.getLongitude());
            result.success(m);
            return;
        }
        final boolean[] done = {false};
        LocationListener listener = new LocationListener() {
            @Override
            public void onLocationChanged(Location l) {
                if (done[0]) return;
                done[0] = true;
                try { lm.removeUpdates(this); } catch (Exception ignored) {}
                Map<String, Object> m = new HashMap<>();
                m.put("lat", l.getLatitude());
                m.put("lng", l.getLongitude());
                result.success(m);
            }
            @Override public void onStatusChanged(String p, int s, Bundle b) {}
            @Override public void onProviderEnabled(String p) {}
            @Override public void onProviderDisabled(String p) {}
        };
        try {
            String provider = lm.isProviderEnabled(LocationManager.GPS_PROVIDER)
                    ? LocationManager.GPS_PROVIDER : LocationManager.NETWORK_PROVIDER;
            lm.requestSingleUpdate(provider, listener, Looper.getMainLooper());
            new Handler(Looper.getMainLooper()).postDelayed(() -> {
                if (!done[0]) {
                    done[0] = true;
                    try { lm.removeUpdates(listener); } catch (Exception ignored) {}
                    result.success(null);
                }
            }, 12000);
        } catch (Exception e) {
            result.success(null);
        }
    }

    private void audioPlay(String src, int positionMs) throws Exception {
        stopPlayer();
        player = new MediaPlayer();
        playerReady = false;
        playerDone = false;
        playerError = false;
        playerSrc = src;
        player.setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build());
        player.setDataSource(src);
        player.setOnPreparedListener(mp -> {
            playerReady = true;
            if (positionMs > 0) {
                try { mp.seekTo(positionMs); } catch (Exception ignored) {}
            }
            mp.start();
        });
        player.setOnCompletionListener(mp -> playerDone = true);
        player.setOnErrorListener((mp, what, extra) -> {
            playerDone = true;
            playerError = true;
            return true;
        });
        player.prepareAsync();
    }

    private void stopPlayer() {
        if (player != null) {
            try { player.stop(); } catch (Exception ignored) {}
            try { player.release(); } catch (Exception ignored) {}
            player = null;
        }
        playerReady = false;
        playerDone = false;
        playerError = false;
        playerSrc = null;
    }

    private void startCompass(EventChannel.EventSink sink) {
        sensorManager = (SensorManager) getSystemService(Context.SENSOR_SERVICE);
        if (sensorManager == null) {
            sink.error("compass", "no sensors", null);
            return;
        }
        Sensor acc = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        Sensor mag = sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD);
        if (acc == null || mag == null) {
            sink.error("compass", "missing sensor", null);
            return;
        }
        sensorListener = new SensorEventListener() {
            @Override
            public void onSensorChanged(SensorEvent e) {
                if (e.sensor.getType() == Sensor.TYPE_ACCELEROMETER) {
                    System.arraycopy(e.values, 0, accel, 0, 3);
                    hasAccel = true;
                } else if (e.sensor.getType() == Sensor.TYPE_MAGNETIC_FIELD) {
                    System.arraycopy(e.values, 0, magnet, 0, 3);
                    hasMagnet = true;
                }
                if (!hasAccel || !hasMagnet) return;
                float[] r = new float[9];
                float[] orient = new float[3];
                if (SensorManager.getRotationMatrix(r, null, accel, magnet)) {
                    SensorManager.getOrientation(r, orient);
                    double azimuth = Math.toDegrees(orient[0]);
                    if (azimuth < 0) azimuth += 360;
                    sink.success(azimuth);
                }
            }
            @Override
            public void onAccuracyChanged(Sensor s, int accuracy) {}
        };
        sensorManager.registerListener(sensorListener, acc, SensorManager.SENSOR_DELAY_UI);
        sensorManager.registerListener(sensorListener, mag, SensorManager.SENSOR_DELAY_UI);
    }

    private void stopCompass() {
        if (sensorManager != null && sensorListener != null) {
            sensorManager.unregisterListener(sensorListener);
        }
        sensorListener = null;
        hasAccel = hasMagnet = false;
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == 77 && resultCode == RESULT_OK && data != null
                && data.getData() != null) {
            new Thread(() -> {
                try (InputStream in = getContentResolver().openInputStream(data.getData())) {
                    java.io.ByteArrayOutputStream bos =
                            new java.io.ByteArrayOutputStream();
                    byte[] buf = new byte[16384];
                    int n;
                    while (in != null && (n = in.read(buf)) > 0) {
                        bos.write(buf, 0, n);
                    }
                    String json = bos.toString("UTF-8");
                    new Handler(Looper.getMainLooper()).post(() -> {
                        if (nativeChannel != null) {
                            nativeChannel.invokeMethod("backupImported", json);
                        }
                    });
                } catch (Exception ignored) {
                }
            }).start();
        }
    }

    @Override
    protected void onDestroy() {
        stopCompass();
        stopPlayer();
        super.onDestroy();
    }
}
