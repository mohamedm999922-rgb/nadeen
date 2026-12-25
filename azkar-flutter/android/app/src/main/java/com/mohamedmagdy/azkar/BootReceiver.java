package com.mohamedmagdy.azkar;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

/** إعادة جدولة التنبيهات بعد إعادة تشغيل الموبايل، من القائمة المحفوظة
 *  على الجهاز، وتحديث الودجت. */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context ctx, Intent intent) {
        String action = intent.getAction();
        if (!Intent.ACTION_BOOT_COMPLETED.equals(action)
                && !"android.intent.action.QUICKBOOT_POWERON".equals(action)
                && !Intent.ACTION_TIME_CHANGED.equals(action)
                && !Intent.ACTION_TIMEZONE_CHANGED.equals(action)) {
            return;
        }
        reschedule(ctx);
        AzkarWidgetProvider.refreshAll(ctx);
    }

    public static void reschedule(Context ctx) {
        try {
            SharedPreferences prefs =
                    ctx.getSharedPreferences("azkar", Context.MODE_PRIVATE);
            String raw = prefs.getString("scheduled_items", null);
            if (raw == null) return;
            JSONArray items = new JSONArray(raw);
            AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;
            long now = System.currentTimeMillis();
            for (int i = 0; i < items.length(); i++) {
                JSONObject it = items.getJSONObject(i);
                long when = it.getLong("time");
                if (when <= now) continue;
                int id = it.getInt("id");
                Intent in = new Intent(ctx, NotifyReceiver.class);
                in.putExtra("id", id);
                in.putExtra("title", it.optString("title"));
                in.putExtra("body", it.optString("body"));
                in.putExtra("sound", it.optString("sound", "tone"));
                in.putExtra("open", it.optString("open", ""));
                PendingIntent pi = PendingIntent.getBroadcast(ctx, id, in,
                        PendingIntent.FLAG_UPDATE_CURRENT
                                | PendingIntent.FLAG_IMMUTABLE);
                MainActivity.setAlarm(am, when, pi);
            }
        } catch (Exception ignored) {
        }
    }
}
