package com.mohamedmagdy.azkar;

import java.util.Calendar;
import java.util.TimeZone;

/** حساب مواقيت الصلاة بطريقة الهيئة المصرية، على الجهاز ومن غير نت.
 *  نفس معادلات نسخة Dart في lib/astro.dart. */
public class PrayerCalc {
    public static final String[] KEYS = {"fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"};
    public static final String[] NAMES = {"الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء"};

    private static double rad(double d) { return d * Math.PI / 180; }
    private static double deg(double r) { return r * 180 / Math.PI; }
    private static double fix360(double a) { return a - 360 * Math.floor(a / 360); }
    private static double fix24(double a) { return a - 24 * Math.floor(a / 24); }

    private static double julian(int y, int m, int d) {
        if (m <= 2) { y -= 1; m += 12; }
        int a = y / 100;
        int b = 2 - a + a / 4;
        return Math.floor(365.25 * (y + 4716)) + Math.floor(30.6001 * (m + 1)) + d + b - 1524.5;
    }

    private static double sunDeclination(double jd) {
        double d = jd - 2451545.0;
        double g = fix360(357.529 + 0.98560028 * d);
        double q = fix360(280.459 + 0.98564736 * d);
        double l = fix360(q + 1.915 * Math.sin(rad(g)) + 0.020 * Math.sin(rad(2 * g)));
        double e = 23.439 - 0.00000036 * d;
        return deg(Math.asin(Math.sin(rad(e)) * Math.sin(rad(l))));
    }

    private static double midDay(double jd) {
        double d = jd - 2451545.0;
        double g = fix360(357.529 + 0.98560028 * d);
        double q = fix360(280.459 + 0.98564736 * d);
        double l = fix360(q + 1.915 * Math.sin(rad(g)) + 0.020 * Math.sin(rad(2 * g)));
        double ra = deg(Math.atan2(Math.cos(rad(23.439)) * Math.sin(rad(l)),
                Math.cos(rad(l)))) / 15;
        ra = fix24(ra);
        double eqt = q / 15 - ra;
        return fix24(12 - eqt);
    }

    /** أوقات اليوم بالميللي ثانية، بنفس ترتيب KEYS */
    public static double fajrAngle = 19.5;
    public static double ishaAngle = 17.5;
    public static int ishaMinutes = 0;
    public static int asrFactor = 1;

    public static long[] timesFor(Calendar day, double lat, double lng) {
        double tz = TimeZone.getDefault().getOffset(day.getTimeInMillis()) / 3600000.0;
        final double jd = julian(day.get(Calendar.YEAR), day.get(Calendar.MONTH) + 1,
                day.get(Calendar.DAY_OF_MONTH)) - lng / (15 * 24);

        double[] est = {5.0 / 24, 6.0 / 24, 0.5, 13.0 / 24, 18.0 / 24, 18.0 / 24};
        double[] angles = {fajrAngle, 0.833, 0, 0, 0.833, ishaAngle};
        boolean[] ccw = {true, true, false, false, false, false};
        double[] hours = new double[6];
        for (int iter = 0; iter < 2; iter++) {
            for (int i = 0; i < 6; i++) {
                double t = iter == 0 ? est[i] : hours[i] / 24;
                if (i == 2) {
                    hours[i] = midDay(jd + 0.5);
                } else if (i == 3) {
                    double decl = sunDeclination(jd + t);
                    double angle = -deg(Math.atan(1 / (asrFactor + Math.tan(rad(Math.abs(lat - decl))))));
                    hours[i] = angleTime(jd, lat, angle, t, false);
                } else {
                    hours[i] = angleTime(jd, lat, angles[i], t, ccw[i]);
                }
            }
        }
        if (ishaMinutes > 0) hours[5] = hours[4] + ishaMinutes / 60.0;
        long[] out = new long[6];
        Calendar base = (Calendar) day.clone();
        base.set(Calendar.HOUR_OF_DAY, 0);
        base.set(Calendar.MINUTE, 0);
        base.set(Calendar.SECOND, 0);
        base.set(Calendar.MILLISECOND, 0);
        for (int i = 0; i < 6; i++) {
            double local = fix24(hours[i] + tz - lng / 15);
            long mins = Math.round(local * 60);
            out[i] = base.getTimeInMillis() + mins * 60000L;
        }
        return out;
    }

    private static double angleTime(double jd, double lat, double angle, double t, boolean ccw) {
        double decl = sunDeclination(jd + t);
        double noon = midDay(jd + t);
        double cosH = (-Math.sin(rad(angle)) - Math.sin(rad(decl)) * Math.sin(rad(lat)))
                / (Math.cos(rad(decl)) * Math.cos(rad(lat)));
        cosH = Math.max(-1, Math.min(1, cosH));
        double h = deg(Math.acos(cosH)) / 15;
        return noon + (ccw ? -h : h);
    }
}
