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
</resources>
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
cp native/*.java "$JAVA_DIR/"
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
