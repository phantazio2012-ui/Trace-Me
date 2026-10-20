# Construit le site web (supervision sur ordinateur) et le paquet de mise à jour de l'appli Android.
import os, re, shutil, json, zipfile

NM = 'node_modules'
shutil.rmtree('web', ignore_errors=True)
os.makedirs('web/update')
os.makedirs('www/lib', exist_ok=True)

html = open('index.html', encoding='utf-8').read()
m = re.search(r"APP_VERSION\s*=\s*'([^']+)'", html)
version = m.group(1) if m else '0.0.0'

cfg = open('firebase-config.js', encoding='utf-8').read() if os.path.exists('firebase-config.js') else 'window.FB_CONFIG={};'
site = os.environ.get('URL', '').rstrip('/')
if not site:
    mm = re.search(r"SITE_URL\s*:\s*[\"']([^\"']+)", cfg)
    site = mm.group(1).rstrip('/') if mm else ''

# --- paquet de mise à jour (même contenu que l'APK)
shutil.copy('index.html', 'www/index.html')
open('www/firebase-config.js', 'w', encoding='utf-8').write(cfg)
shutil.copy(NM + '/leaflet/dist/leaflet.js', 'www/lib/')
shutil.copy(NM + '/leaflet/dist/leaflet.css', 'www/lib/')
shutil.rmtree('www/lib/images', ignore_errors=True)
shutil.copytree(NM + '/leaflet/dist/images', 'www/lib/images')
for n in ('app', 'auth', 'database'):
    shutil.copy(NM + '/firebase/firebase-%s-compat.js' % n, 'www/lib/')
with zipfile.ZipFile('web/update/bundle.zip', 'w', zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk('www'):
        for f in files:
            full = os.path.join(root, f)
            z.write(full, os.path.relpath(full, 'www'))
note = open('update-note.txt', encoding='utf-8').read().strip() if os.path.exists('update-note.txt') else ''
json.dump({'version': version, 'url': site + '/update/bundle.zip', 'note': note}, open('web/update/version.json', 'w', encoding='utf-8'), ensure_ascii=False)

# --- version web (bibliothèques depuis des CDN)
w = html
w = w.replace('<head>', '<head>\n<meta name="referrer" content="strict-origin-when-cross-origin">', 1)
w = w.replace('lib/leaflet.css', 'https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.css')
w = w.replace('lib/leaflet.js', 'https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.js')
for n in ('app', 'auth', 'database'):
    w = w.replace('lib/firebase-%s-compat.js' % n, 'https://www.gstatic.com/firebasejs/10.14.1/firebase-%s-compat.js' % n)
open('web/index.html', 'w', encoding='utf-8').write(w)
open('web/firebase-config.js', 'w', encoding='utf-8').write(cfg)
print('Version', version, '| site', site or '(inconnu)')
