package com.mohamedmagdy.azkar;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.widget.RemoteViews;

import java.util.Calendar;

/** ودجت الشاشة الرئيسية: الصلاة الجاية ووقتها وباقي عليها قد إيه.
 *  بيحسب المواقيت على الجهاز وبيتحدث مع كل صلاة. */
public class AzkarWidgetProvider extends AppWidgetProvider {
    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        for (int id : ids) {
            mgr.updateAppWidget(id, buildViews(ctx));
        }
        scheduleNextRefresh(ctx);
    }

    @Override
    public void onReceive(Context ctx, Intent intent) {
        super.onReceive(ctx, intent);
        if ("com.mohamedmagdy.azkar.WIDGET_REFRESH".equals(intent.getAction())) {
            AppWidgetManager mgr = AppWidgetManager.getInstance(ctx);
            int[] ids = mgr.getAppWidgetIds(
                    new ComponentName(ctx, AzkarWidgetProvider.class));
            onUpdate(ctx, mgr, ids);
        }
    }

    public static void refreshAll(Context ctx) {
        Intent i = new Intent(ctx, AzkarWidgetProvider.class);
        i.setAction("com.mohamedmagdy.azkar.WIDGET_REFRESH");
        ctx.sendBroadcast(i);
    }

    private static RemoteViews buildViews(Context ctx) {
        SharedPreferences prefs = ctx.getSharedPreferences("azkar_widget", Context.MODE_PRIVATE);
        double lat = Double.parseDouble(prefs.getString("lat", "30.0444"));
        double lng = Double.parseDouble(prefs.getString("lng", "31.2357"));
        String city = prefs.getString("city", "القاهرة");
        PrayerCalc.fajrAngle = Double.parseDouble(prefs.getString("fajrAngle", "19.5"));
        PrayerCalc.ishaAngle = Double.parseDouble(prefs.getString("ishaAngle", "17.5"));
        PrayerCalc.ishaMinutes = Integer.parseInt(prefs.getString("ishaMinutes", "0"));
        PrayerCalc.asrFactor = Integer.parseInt(prefs.getString("asrFactor", "1"));

        long now = System.currentTimeMillis();
        Calendar today = Calendar.getInstance();
        long[] times = PrayerCalc.timesFor(today, lat, lng);
        int nextIdx = -1;
        for (int i = 0; i < 6; i++) {
            if (i == 1) continue; // الشروق مش صلاة
            if (times[i] > now) { nextIdx = i; break; }
        }
        long nextTime;
        String nextName;
        if (nextIdx >= 0) {
            nextTime = times[nextIdx];
            nextName = PrayerCalc.NAMES[nextIdx];
        } else {
            Calendar tomorrow = Calendar.getInstance();
            tomorrow.add(Calendar.DAY_OF_MONTH, 1);
            nextTime = PrayerCalc.timesFor(tomorrow, lat, lng)[0];
            nextName = PrayerCalc.NAMES[0];
        }
        Calendar nt = Calendar.getInstance();
        nt.setTimeInMillis(nextTime);
        int h = nt.get(Calendar.HOUR);
        if (h == 0) h = 12;
        String timeStr = h + ":" + String.format("%02d", nt.get(Calendar.MINUTE))
                + (nt.get(Calendar.AM_PM) == Calendar.AM ? " ص" : " م");
        long diffMin = Math.max(0, (nextTime - now) / 60000);
        String remain = diffMin >= 60
                ? "باقي " + (diffMin / 60) + " ساعة و" + (diffMin % 60) + " دقيقة"
                : "باقي " + diffMin + " دقيقة";

        RemoteViews views = new RemoteViews(ctx.getPackageName(), R.layout.widget_azkar);
        views.setTextViewText(R.id.widget_next,
                "الصلاة الجاية: " + nextName + "  " + timeStr);
        views.setTextViewText(R.id.widget_remain, remain + " • " + city);
        Intent open = new Intent(ctx, MainActivity.class);
        open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pi = PendingIntent.getActivity(ctx, 7000, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        views.setOnClickPendingIntent(R.id.widget_root, pi);
        return views;
    }

    /** تحديث الودجت عند الصلاة الجاية وبعدها بدقيقة */
    private static void scheduleNextRefresh(Context ctx) {
        try {
            SharedPreferences prefs =
                    ctx.getSharedPreferences("azkar_widget", Context.MODE_PRIVATE);
            double lat = Double.parseDouble(prefs.getString("lat", "30.0444"));
            double lng = Double.parseDouble(prefs.getString("lng", "31.2357"));
            long now = System.currentTimeMillis();
            long[] times = PrayerCalc.timesFor(Calendar.getInstance(), lat, lng);
            long next = Long.MAX_VALUE;
            for (int i = 0; i < 6; i++) {
                if (i == 1) continue;
                if (times[i] > now && times[i] < next) next = times[i];
            }
            if (next == Long.MAX_VALUE) {
                Calendar tomorrow = Calendar.getInstance();
                tomorrow.add(Calendar.DAY_OF_MONTH, 1);
                next = PrayerCalc.timesFor(tomorrow, lat, lng)[0];
            }
            AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;
            Intent i = new Intent(ctx, AzkarWidgetProvider.class);
            i.setAction("com.mohamedmagdy.azkar.WIDGET_REFRESH");
            PendingIntent pi = PendingIntent.getBroadcast(ctx, 7001, i,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            long when = next + 60000;
            if (Build.VERSION.SDK_INT >= 23) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, when, pi);
            } else {
                am.set(AlarmManager.RTC_WAKEUP, when, pi);
            }
        } catch (Exception ignored) {
        }
    }
}
