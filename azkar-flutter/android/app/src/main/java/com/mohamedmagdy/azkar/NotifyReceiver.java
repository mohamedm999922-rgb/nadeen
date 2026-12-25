package com.mohamedmagdy.azkar;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;

public class NotifyReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context ctx, Intent intent) {
        String title = intent.getStringExtra("title");
        String body = intent.getStringExtra("body");
        String sound = intent.getStringExtra("sound"); // tone | vibrate | silent
        int id = intent.getIntExtra("id", 1);
        NotificationManager nm = (NotificationManager)
                ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        String channelId = "azkar_" + (sound == null ? "tone" : sound);
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(channelId, "تنبيهات أذكاري",
                    "silent".equals(sound)
                            ? NotificationManager.IMPORTANCE_LOW
                            : "adhan".equals(sound)
                                    ? NotificationManager.IMPORTANCE_HIGH
                                    : NotificationManager.IMPORTANCE_DEFAULT);
            if ("adhan".equals(sound)) {
                Uri uri = Uri.parse(
                        "android.resource://com.mohamedmagdy.azkar/raw/adhan");
                android.media.AudioAttributes attrs =
                        new android.media.AudioAttributes.Builder()
                                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION)
                                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build();
                ch.setSound(uri, attrs);
                ch.enableVibration(true);
            } else if ("tone".equals(sound)) {
                Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION);
                ch.setSound(uri, null);
                ch.enableVibration(true);
            } else if ("vibrate".equals(sound)) {
                ch.setSound(null, null);
                ch.enableVibration(true);
                ch.setVibrationPattern(new long[]{0, 250, 150, 250});
            } else {
                ch.setSound(null, null);
                ch.enableVibration(false);
            }
            nm.createNotificationChannel(ch);
        }
        Intent open = new Intent(ctx, MainActivity.class);
        String target = intent.getStringExtra("open");
        if (target != null && !target.isEmpty()) open.putExtra("open", target);
        open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pi = PendingIntent.getActivity(ctx, id, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(ctx, channelId)
                : new Notification.Builder(ctx);
        b.setContentTitle(title == null ? "أذكاري" : title)
                .setContentText(body == null ? "" : body)
                .setStyle(new Notification.BigTextStyle().bigText(body == null ? "" : body))
                .setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentIntent(pi)
                .setAutoCancel(true);
        if (Build.VERSION.SDK_INT < 26) {
            if ("adhan".equals(sound)) {
                b.setSound(Uri.parse(
                        "android.resource://com.mohamedmagdy.azkar/raw/adhan"));
                b.setVibrate(new long[]{0, 250, 150, 250});
            } else if ("tone".equals(sound)) {
                b.setDefaults(Notification.DEFAULT_SOUND | Notification.DEFAULT_VIBRATE);
            } else if ("vibrate".equals(sound)) {
                b.setVibrate(new long[]{0, 250, 150, 250});
            }
        }
        try {
            nm.notify(id, b.build());
        } catch (SecurityException ignored) {
        }
        AzkarWidgetProvider.refreshAll(ctx);
    }
}
