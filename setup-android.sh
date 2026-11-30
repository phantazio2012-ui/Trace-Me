#!/usr/bin/env bash
# Génère le projet Android (thème bleu, icône, écran de démarrage) à partir de index.html
set -euo pipefail

mkdir -p www/lib
cp index.html www/index.html
cp node_modules/leaflet/dist/leaflet.js node_modules/leaflet/dist/leaflet.css www/lib/
cp -r node_modules/leaflet/dist/images www/lib/images
cp node_modules/firebase/firebase-app-compat.js node_modules/firebase/firebase-auth-compat.js node_modules/firebase/firebase-database-compat.js www/lib/
if [ -f firebase-config.js ]; then cp firebase-config.js www/firebase-config.js; else echo "window.FB_CONFIG={};" > www/firebase-config.js; fi

npx cap add android

# Permissions supplémentaires pour un suivi fiable en arrière-plan
python3 - <<'PY'
p='android/app/src/main/AndroidManifest.xml'
x=open(p,encoding='utf-8').read()
perms=['ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','ACCESS_BACKGROUND_LOCATION','WAKE_LOCK','POST_NOTIFICATIONS','FOREGROUND_SERVICE','FOREGROUND_SERVICE_LOCATION']
add=''.join('    <uses-permission android:name="android.permission.%s" />\n'%q for q in perms if 'android.permission.%s"'%q not in x)
if add and '</manifest>' in x:
    x=x.replace('</manifest>',add+'</manifest>')
    open(p,'w',encoding='utf-8').write(x)
print('manifest ok')
PY

python3 -c "import PIL" 2>/dev/null || pip install --quiet pillow || pip install --quiet --break-system-packages pillow

python3 - <<'PY'
import glob, os
from PIL import Image, ImageDraw

RES = 'android/app/src/main/res'
BLUE = (11, 61, 145, 255); GOLD = (255, 210, 63, 255); WHITE = (255, 255, 255, 255)

def pin(size, scale=1.0):
    S = size * 4
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    cx, cy = S / 2, S * 0.44; r = S * 0.20 * scale
    d.polygon([(cx - r * 0.88, cy + r * 0.48), (cx + r * 0.88, cy + r * 0.48), (cx, cy + r * 2.05)], fill=GOLD)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=GOLD)
    d.ellipse([cx - r * 0.42, cy - r * 0.42, cx + r * 0.42, cy + r * 0.42], fill=BLUE)
    d.arc([S * 0.14, S * 0.60, S * 0.62, S * 0.98], 200, 330, fill=WHITE, width=int(S * 0.025))
    return im.resize((size, size), Image.LANCZOS)

for f in glob.glob(RES + '/mipmap-*/ic_launcher_foreground.png'):
    s = Image.open(f).size[0]; pin(s, 0.78).save(f)
for f in glob.glob(RES + '/mipmap-*/ic_launcher.png') + glob.glob(RES + '/mipmap-*/ic_launcher_round.png'):
    s = Image.open(f).size[0]
    base = Image.new('RGBA', (s, s), BLUE); base.alpha_composite(pin(s, 0.9))
    if 'round' in f:
        m = Image.new('L', (s, s), 0); ImageDraw.Draw(m).ellipse([0, 0, s - 1, s - 1], fill=255)
        out = Image.new('RGBA', (s, s), (0, 0, 0, 0)); out.paste(base, (0, 0), m); base = out
    base.save(f)
for f in glob.glob(RES + '/drawable*/splash.png'):
    w, h = Image.open(f).size; im = Image.new('RGBA', (w, h), BLUE); k = min(w, h) // 3
    im.alpha_composite(pin(k * 2, 0.9).resize((k, k)), ((w - k) // 2, (h - k) // 2)); im.convert('RGB').save(f)

def w(name, txt):
    open(os.path.join(RES, 'values', name), 'w', encoding='utf-8').write(txt)

w('colors.xml', '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="colorPrimary">#0B3D91</color>\n    <color name="colorPrimaryDark">#082D6B</color>\n    <color name="colorAccent">#FFD23F</color>\n</resources>\n')
w('ic_launcher_background.xml', '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">#0B3D91</color>\n</resources>\n')
w('strings.xml', '''<?xml version='1.0' encoding='utf-8'?>
<resources>
    <string name="app_name">Trace Me</string>
    <string name="title_activity_main">Trace Me</string>
    <string name="package_name">com.cyrille.traceme</string>
    <string name="custom_url_scheme">com.cyrille.traceme</string>
    <string name="capacitor_background_geolocation_notification_channel_name">Suivi des déplacements</string>
    <string name="capacitor_background_geolocation_notification_icon">drawable/ic_notif</string>
    <string name="capacitor_background_geolocation_notification_color">#F5B301</string>
</resources>
''')
# icône monochrome (épingle) pour la barre d'état : une icône colorée s'afficherait en carré blanc
os.makedirs(os.path.join(RES, 'drawable'), exist_ok=True)
open(os.path.join(RES, 'drawable', 'ic_notif.xml'), 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFF" android:pathData="M12,2C8.13,2 5,5.13 5,9c0,5.25 7,13 7,13s7,-7.75 7,-13c0,-3.87 -3.13,-7 -7,-7zM12,11.5c-1.38,0 -2.5,-1.12 -2.5,-2.5s1.12,-2.5 2.5,-2.5 2.5,1.12 2.5,2.5 -1.12,2.5 -2.5,2.5z"/>
</vector>
''')

p = RES + '/values/styles.xml'; s = open(p, encoding='utf-8').read()
s = s.replace('Theme.AppCompat.Light.DarkActionBar', 'Theme.AppCompat.DayNight.DarkActionBar')
s = s.replace('<item name="android:background">@null</item>', '<item name="android:background">@null</item>\n        <item name="android:statusBarColor">@color/colorPrimaryDark</item>\n        <item name="android:navigationBarColor">@color/colorPrimaryDark</item>\n        <item name="android:windowBackground">@color/colorPrimary</item>')
s = s.replace('<item name="android:background">@drawable/splash</item>', '<item name="android:background">@drawable/splash</item>\n        <item name="android:statusBarColor">@color/colorPrimaryDark</item>')
open(p, 'w', encoding='utf-8').write(s)
print('Ressources bleues appliquées')
PY

# ===== v5 : code natif (sonnerie), notifications push, signature, numero de version =====
JAVA_DIR=android/app/src/main/java/com/cyrille/traceme
mkdir -p "$JAVA_DIR"
cat > "$JAVA_DIR/RingHelper.java" <<'JAVAEOF'
package com.cyrille.traceme;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;

/** Fait sonner le telephone (sonnerie d'alarme, volume maximum) pour le retrouver. */
public class RingHelper {
    private static MediaPlayer player = null;
    private static int savedVolume = -1;
    private static Runnable stopper = null;
    private static final Handler handler = new Handler(Looper.getMainLooper());

    public static synchronized void ring(Context ctx, int seconds) {
        stop(ctx);
        final Context app = ctx.getApplicationContext();
        try {
            AudioManager am = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
            try {
                savedVolume = am.getStreamVolume(AudioManager.STREAM_ALARM);
                am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0);
            } catch (Exception e) {
                savedVolume = -1;
            }
            Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
            if (uri == null) {
                uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE);
            }
            MediaPlayer mp = new MediaPlayer();
            mp.setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build());
            mp.setDataSource(app, uri);
            mp.setLooping(true);
            mp.prepare();
            mp.start();
            player = mp;
        } catch (Exception e) {
            player = null;
        }
        try {
            Vibrator v = (Vibrator) app.getSystemService(Context.VIBRATOR_SERVICE);
            if (v != null) {
                long[] pattern = new long[] {0, 800, 400};
                if (Build.VERSION.SDK_INT >= 26) {
                    v.vibrate(VibrationEffect.createWaveform(pattern, 0));
                } else {
                    v.vibrate(pattern, 0);
                }
            }
        } catch (Exception e) {
            // ignore
        }
        final int secs = seconds > 0 ? seconds : 30;
        stopper = new Runnable() {
            @Override
            public void run() {
                stop(app);
            }
        };
        handler.postDelayed(stopper, secs * 1000L);
    }

    public static synchronized void stop(Context ctx) {
        try {
            if (stopper != null) {
                handler.removeCallbacks(stopper);
                stopper = null;
            }
            if (player != null) {
                try {
                    player.stop();
                } catch (Exception e) {
                    // ignore
                }
                player.release();
                player = null;
            }
            Context app = ctx.getApplicationContext();
            Vibrator v = (Vibrator) app.getSystemService(Context.VIBRATOR_SERVICE);
            if (v != null) {
                v.cancel();
            }
            if (savedVolume >= 0) {
                AudioManager am = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
                am.setStreamVolume(AudioManager.STREAM_ALARM, savedVolume, 0);
                savedVolume = -1;
            }
        } catch (Exception e) {
            // ignore
        }
    }
}
JAVAEOF
cat > "$JAVA_DIR/RingPlugin.java" <<'JAVAEOF'
package com.cyrille.traceme;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

@CapacitorPlugin(name = "Ring")
public class RingPlugin extends Plugin {

    @PluginMethod
    public void ring(PluginCall call) {
        Integer s = call.getInt("seconds", 30);
        RingHelper.ring(getContext(), s == null ? 30 : s.intValue());
        call.resolve();
    }

    @PluginMethod
    public void stop(PluginCall call) {
        RingHelper.stop(getContext());
        call.resolve();
    }

    @PluginMethod
    public void batteryExempt(PluginCall call) {
        boolean ok = true;
        try {
            if (Build.VERSION.SDK_INT >= 23) {
                PowerManager pm = (PowerManager) getContext().getSystemService(Context.POWER_SERVICE);
                ok = pm.isIgnoringBatteryOptimizations(getContext().getPackageName());
            }
        } catch (Exception e) {
            ok = true;
        }
        JSObject r = new JSObject();
        r.put("ok", ok);
        call.resolve(r);
    }

    @PluginMethod
    public void deviceInfo(PluginCall call) {
        JSObject r = new JSObject();
        r.put("brand", Build.BRAND == null ? "" : Build.BRAND);
        r.put("manufacturer", Build.MANUFACTURER == null ? "" : Build.MANUFACTURER);
        r.put("model", Build.MODEL == null ? "" : Build.MODEL);
        call.resolve(r);
    }

    @PluginMethod
    public void openNotifSettings(PluginCall call) {
        try {
            Intent i = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
            i.putExtra(Settings.EXTRA_APP_PACKAGE, getContext().getPackageName());
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            getContext().startActivity(i);
        } catch (Exception e) {
            // ignore
        }
        call.resolve();
    }

    /** Ouvre l'ecran de demarrage automatique du constructeur (Infinix, Itel, Tecno, Xiaomi, Oppo, Vivo, Huawei, Samsung). */
    @PluginMethod
    public void openAutostart(PluginCall call) {
        Context ctx = getContext();
        PackageManager pm = ctx.getPackageManager();
        String[][] comps = new String[][] {
            {"com.transsion.phonemaster", "com.cyin.himgr.autostart.AutoStartActivity"},
            {"com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"},
            {"com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"},
            {"com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"},
            {"com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"},
            {"com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"},
            {"com.samsung.android.lool", "com.samsung.android.sm.battery.ui.BatteryActivity"}
        };
        String opened = "";
        for (String[] c : comps) {
            try {
                Intent i = new Intent();
                i.setComponent(new ComponentName(c[0], c[1]));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                if (i.resolveActivity(pm) != null) {
                    ctx.startActivity(i);
                    opened = "component";
                    break;
                }
            } catch (Exception e) {
                // essayer le suivant
            }
        }
        if (opened.isEmpty()) {
            String[] pk = new String[] {"com.transsion.phonemaster", "com.miui.securitycenter", "com.coloros.safecenter", "com.oppo.safe", "com.vivo.permissionmanager", "com.huawei.systemmanager", "com.samsung.android.lool"};
            for (String p : pk) {
                try {
                    Intent i = pm.getLaunchIntentForPackage(p);
                    if (i != null) {
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                        ctx.startActivity(i);
                        opened = "app";
                        break;
                    }
                } catch (Exception e) {
                    // essayer le suivant
                }
            }
        }
        if (opened.isEmpty()) {
            try {
                Intent i = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
                i.setData(Uri.parse("package:" + ctx.getPackageName()));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                ctx.startActivity(i);
                opened = "settings";
            } catch (Exception e) {
                // ignore
            }
        }
        JSObject r = new JSObject();
        r.put("opened", opened);
        call.resolve(r);
    }

    @PluginMethod
    public void requestBatteryExempt(PluginCall call) {
        try {
            Intent i = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            i.setData(Uri.parse("package:" + getContext().getPackageName()));
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            getContext().startActivity(i);
        } catch (Exception e) {
            try {
                Intent j = new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS);
                j.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(j);
            } catch (Exception e2) {
                // ignore
            }
        }
        call.resolve();
    }
}
JAVAEOF
cat > "$JAVA_DIR/MainActivity.java" <<'JAVAEOF'
package com.cyrille.traceme;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    /** vrai quand l'appli est affichee (evite les notifications en double) */
    public static volatile boolean visible = false;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(RingPlugin.class);
        super.onCreate(savedInstanceState);
    }

    @Override
    public void onStart() {
        super.onStart();
        visible = true;
    }

    @Override
    public void onStop() {
        super.onStop();
        visible = false;
    }
}
JAVAEOF
cat > "$JAVA_DIR/TraceMessagingService.java" <<'JAVAEOF'
package com.cyrille.traceme;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import androidx.core.app.NotificationCompat;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.Map;

/** Recoit les notifications push (messages, SOS, zones, sonnerie, demande de suivi). */
public class TraceMessagingService extends FirebaseMessagingService {
    private static final String CHANNEL = "tm_push";

    @Override
    public void onMessageReceived(RemoteMessage message) {
        Map<String, String> d = message.getData();
        if (d == null) {
            return;
        }
        String type = d.get("type");
        String title = d.get("title");
        String body = d.get("body");
        if (title == null) {
            title = "Trace Me";
        }
        if (body == null) {
            body = "";
        }
        if ("ring".equals(type)) {
            RingHelper.ring(this, 30);
        }
        if (MainActivity.visible && !"ring".equals(type)) {
            return; // l'appli est ouverte : elle affiche deja l'alerte
        }
        show(type, title, body);
    }

    private void show(String type, String title, String body) {
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) {
            return;
        }
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Alertes et messages", NotificationManager.IMPORTANCE_HIGH);
            nm.createNotificationChannel(ch);
        }
        Intent open = getPackageManager().getLaunchIntentForPackage(getPackageName());
        PendingIntent pi = null;
        if (open != null) {
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            int flags = PendingIntent.FLAG_UPDATE_CURRENT;
            if (Build.VERSION.SDK_INT >= 23) {
                flags = flags | PendingIntent.FLAG_IMMUTABLE;
            }
            pi = PendingIntent.getActivity(this, 0, open, flags);
        }
        NotificationCompat.Builder b = new NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(getApplicationInfo().icon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_HIGH);
        if (pi != null) {
            b.setContentIntent(pi);
        }
        nm.notify((int) (System.currentTimeMillis() % 100000000L), b.build());
    }
}
JAVAEOF
if [ -f google-services.json ]; then cp google-services.json android/app/google-services.json; echo "google-services.json copie (notifications push actives)"; else echo "Pas de google-services.json : notifications push desactivees"; fi

python3 - <<'PYEOF'
import re
# --- manifeste : service de notifications + vibration
p='android/app/src/main/AndroidManifest.xml'
x=open(p,encoding='utf-8').read()
if 'xmlns:tools' not in x:
    x=x.replace('<manifest ','<manifest xmlns:tools="http://schemas.android.com/tools" ',1)
if 'TraceMessagingService' not in x:
    svc=('        <service android:name=".TraceMessagingService" android:exported="false">\n'
         '            <intent-filter><action android:name="com.google.firebase.MESSAGING_EVENT" /></intent-filter>\n'
         '        </service>\n'
         '        <service android:name="com.capacitorjs.plugins.pushnotifications.MessagingService" tools:node="remove" />\n')
    x=x.replace('</application>',svc+'    </application>',1)
if 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS' not in x:
    x=x.replace('</manifest>','    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />\n</manifest>',1)
if 'android.permission.VIBRATE' not in x:
    x=x.replace('</manifest>','    <uses-permission android:name="android.permission.VIBRATE" />\n</manifest>',1)
open(p,'w',encoding='utf-8').write(x)

# --- gradle : signature stable, numero de version, firebase-messaging
g='android/app/build.gradle'
s=open(g,encoding='utf-8').read()
sign="""
    signingConfigs {
        release {
            if (System.getenv('KEYSTORE_PATH')) {
                storeFile file(System.getenv('KEYSTORE_PATH'))
                storePassword System.getenv('KEYSTORE_PASSWORD')
                keyAlias 'traceme'
                keyPassword System.getenv('KEYSTORE_PASSWORD')
            }
        }
    }
"""
assert 'android {' in s
s=s.replace('android {','android {'+sign,1)
assert 'buildTypes {' in s
s=s.replace('buildTypes {',"buildTypes {\n        debug {\n            if (System.getenv('KEYSTORE_PATH')) {\n                signingConfig signingConfigs.release\n            }\n        }",1)
s=re.sub(r'versionCode\s+\d+',"versionCode Integer.parseInt(System.getenv('GITHUB_RUN_NUMBER') ?: '1')",s,count=1)
s=re.sub(r'versionName\s+"[^"]*"','versionName "5.0.${System.getenv(\'GITHUB_RUN_NUMBER\') ?: \'1\'}"',s,count=1)
s=s.replace('\ndependencies {',"\ndependencies {\n    implementation platform('com.google.firebase:firebase-bom:33.1.2')\n    implementation 'com.google.firebase:firebase-messaging'",1)
open(g,'w',encoding='utf-8').write(s)
print('--- build.gradle (extrait) ---')
for l in s.splitlines():
    if any(k in l for k in ('versionCode','versionName','signingConfig','firebase','KEYSTORE')): print(l)
PYEOF

npx cap sync android
