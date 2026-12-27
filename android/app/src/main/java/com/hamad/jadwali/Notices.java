package com.hamad.jadwali;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * تنبيهات الحصص: الصفحة تحسب المواعيد القادمة وترسلها قائمة مرتبة، وهنا منبّه واحد لأقربها،
 * وعند وصوله يُظهر التنبيه ويضبط الذي يليه. يُعاد ضبطه بعد تشغيل الجوال أو تحديث التطبيق أو تغيير الساعة.
 */
public class Notices extends BroadcastReceiver {
    private static final String CHANNEL = "lessons";
    /** تنبيه تأخر أكثر من هذا لا فائدة منه (كان الجوال مغلقًا). */
    private static final long LATE = 10 * 60_000;

    static void set(Context c, String json) {
        prefs(c).edit().putString("list", json).apply();
        arm(c, System.currentTimeMillis());
    }

    @Override
    public void onReceive(Context c, Intent intent) {
        long now = System.currentTimeMillis(), at = intent.getLongExtra("at", 0);
        if (at > 0 && now - at < LATE) show(c, at);
        arm(c, Math.max(now, at));
    }

    /** يضبط المنبّه لأول موعد بعد after، أو يلغيه إن لم يبق شيء. */
    private static void arm(Context c, long after) {
        AlarmManager alarms = c.getSystemService(AlarmManager.class);
        long next = 0;
        JSONArray list = list(c);
        for (int i = 0; i < list.length() && next == 0; i++) {
            long at = list.optJSONObject(i).optLong("at");
            if (at > after) next = at;
        }
        PendingIntent fire = PendingIntent.getBroadcast(c, 0, new Intent(c, Notices.class).putExtra("at", next),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        alarms.cancel(fire);
        if (next == 0) return;
        if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, fire);
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, fire);
        }
    }

    private static void show(Context c, long at) {
        NotificationManager manager = c.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, "تنبيهات الحصص", NotificationManager.IMPORTANCE_HIGH));
        PendingIntent open = PendingIntent.getActivity(c, 0, new Intent(c, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        JSONArray list = list(c);
        for (int i = 0; i < list.length(); i++) {
            JSONObject n = list.optJSONObject(i);
            if (n.optLong("at") != at) continue;
            manager.notify((int) (at / 60_000) * 10 + i % 10, new Notification.Builder(c, CHANNEL)
                    .setSmallIcon(R.drawable.ic_notice).setColor(c.getColor(R.color.navy))
                    .setContentTitle(n.optString("title")).setContentText(n.optString("body"))
                    .setContentIntent(open).setAutoCancel(true).build());
        }
    }

    private static JSONArray list(Context c) {
        try {
            return new JSONArray(prefs(c).getString("list", "[]"));
        } catch (JSONException e) {
            return new JSONArray();
        }
    }

    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("notices", Context.MODE_PRIVATE);
    }
}
