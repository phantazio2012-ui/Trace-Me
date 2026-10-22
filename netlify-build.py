# Construit le site web (supervision sur ordinateur) et le paquet de mise à jour de l'appli Android.
import os, re, shutil, json, zipfile

NOTIFY_JS = r'''// Envoie les notifications push (gratuit, sans formule Blaze).
// Variable Netlify requise : FIREBASE_SERVICE_ACCOUNT (contenu du fichier JSON de cle de service).
const admin = require('firebase-admin');

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};
const reply = (code, obj) => ({ statusCode: code, headers: { ...CORS, 'Content-Type': 'application/json' }, body: JSON.stringify(obj) });

function init() {
  if (admin.apps.length) return;
  admin.initializeApp({
    credential: admin.credential.cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT)),
    databaseURL: process.env.FIREBASE_DB_URL || 'https://traceme-9296f-default-rtdb.firebaseio.com'
  });
}

exports.handler = async (event) => {
  if (event.httpMethod === 'OPTIONS') return { statusCode: 204, headers: CORS, body: '' };
  if (event.httpMethod !== 'POST') return reply(405, { error: 'POST uniquement' });
  if (!process.env.FIREBASE_SERVICE_ACCOUNT) return reply(500, { error: 'FIREBASE_SERVICE_ACCOUNT manquant' });
  try {
    init();
    const h = event.headers || {};
    const tok = String(h.authorization || h.Authorization || '').replace(/^Bearer\s+/i, '');
    const dec = await admin.auth().verifyIdToken(tok);
    const me = dec.uid;
    const b = JSON.parse(event.body || '{}');
    const db = admin.database();
    const val = async (p) => (await db.ref(p).get()).val();
    const isAdmin = async (u) => (await val('admins/' + u)) === true;
    const related = async (a, c) => (await isAdmin(a)) || (await isAdmin(c)) ||
      !!(await val('grants/' + a + '/' + c)) || !!(await val('grants/' + c + '/' + a));
    const myName = String((await val('profiles/' + me + '/name')) || dec.email || 'Trace Me').slice(0, 40);

    let targets = [];
    let data;
    const type = String(b.type || '');
    if (type === 'chat' || type === 'ring' || type === 'start') {
      const to = String(b.to || '');
      const okChat = type === 'chat' && !!(await val('contacts/' + me + '/' + to));
      if (!to || to === me || !(okChat || (await related(me, to)))) return reply(403, { error: 'non autorise' });
      if (type !== 'chat' && (await val('profiles/' + to + '/cmdOk')) !== true) return reply(403, { error: 'commandes non autorisees' });
      targets = [to];
      if (type === 'chat') data = { type, title: '💬 ' + myName, body: b.pos ? '📍 Position partagée' : String(b.text || '').slice(0, 120), from: me };
      else if (type === 'ring') data = { type, title: '🔔 ' + myName, body: 'fait sonner votre téléphone', from: me };
      else data = { type, title: '▶ ' + myName, body: 'vous demande de démarrer le suivi. Touchez pour ouvrir Trace Me.', from: me };
    } else if (type === 'selftest') {
      targets = [me];
      data = { type, title: '✅ Test Trace Me', body: 'Les notifications fonctionnent sur ce téléphone.', from: me };
    } else if (type === 'invite') {
      const to = String(b.to || '');
      if (!to || to === me || !(await val('invreq/' + to + '/' + me))) return reply(403, { error: 'non autorise' });
      targets = [to];
      data = { type, title: '🤝 ' + myName, body: 'vous invite à échanger sur Trace Me.', from: me };
    } else if (type === 'sos' || type === 'zone') {
      const grants = (await val('grants/' + me)) || {};
      const admins = (await val('admins')) || {};
      targets = Array.from(new Set([...Object.keys(grants), ...Object.keys(admins)])).filter((u) => u !== me);
      if (type === 'sos') data = { type, title: '🆘 SOS de ' + myName, body: 'Touchez pour voir sa position.', from: me, lat: String(b.lat || ''), lng: String(b.lng || '') };
      else data = { type, title: '📍 ' + myName, body: (b.enter ? 'est arrivé(e) : ' : 'a quitté : ') + String(b.zone || 'zone').slice(0, 40), from: me };
    } else if (type === 'deluser') {
      const to = String(b.to || '');
      if (!(await isAdmin(me)) || !to || to === me || (await isAdmin(to))) return reply(403, { error: 'non autorise' });
      await db.ref('blocked/' + to).set(true);
      try { await admin.auth().deleteUser(to); } catch (e) { if (!/user-not-found/.test((e && e.code) || '')) throw e; }
      for (const p of ['profiles', 'data', 'directory', 'zones', 'events', 'views', 'commands', 'inbox', 'tokens', 'following', 'contacts', 'invreq', 'grants']) await db.ref(p + '/' + to).remove();
      const gr = (await val('grants')) || {};
      for (const t of Object.keys(gr)) if (gr[t] && gr[t][to]) await db.ref('grants/' + t + '/' + to).remove();
      const ch = (await val('chats')) || {};
      for (const k of Object.keys(ch)) if (k.indexOf(to) >= 0) await db.ref('chats/' + k).remove();
      return reply(200, { ok: true });
    } else return reply(400, { error: 'type inconnu' });

    let sent = 0, ntok = 0;
    const ttl = (type === 'ring' || type === 'start') ? 120000 : 86400000;
    for (const u of targets) {
      const toks = Object.keys((await val('tokens/' + u)) || {});
      if (!toks.length) continue;
      ntok += toks.length;
      const res = await admin.messaging().sendEachForMulticast({ tokens: toks, data, android: { priority: 'high', ttl } });
      sent += res.successCount;
      for (let i = 0; i < res.responses.length; i++) {
        const r = res.responses[i];
        if (!r.success && r.error && /registration-token-not-registered|invalid-registration-token/.test(r.error.code || '')) {
          await db.ref('tokens/' + u + '/' + toks[i]).remove().catch(() => {});
        }
      }
    }
    return reply(200, { sent, tokens: ntok });
  } catch (e) {
    return reply(500, { error: String((e && e.message) || e) });
  }
};
'''
os.makedirs('netlify/functions', exist_ok=True)
open('netlify/functions/notify.js', 'w', encoding='utf-8').write(NOTIFY_JS)

NM = 'node_modules'
shutil.rmtree('web', ignore_errors=True)
os.makedirs('web/update')
os.makedirs('www/lib', exist_ok=True)

html = open('index.html', encoding='utf-8').read()
m = re.search(r"__BV\s*=\s*'([^']+)'", html)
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
app = html.replace('href="lib/', 'href="/lib/').replace('src="lib/', 'src="/lib/').replace('src="firebase-config.js"', 'src="/firebase-config.js"')
open('web/update/app.html', 'w', encoding='utf-8').write(app)
note = open('update-note.txt', encoding='utf-8').read().strip() if os.path.exists('update-note.txt') else ''
json.dump({'version': version, 'url': site + '/update/bundle.zip', 'app': site + '/update/app.html', 'note': note}, open('web/update/version.json', 'w', encoding='utf-8'), ensure_ascii=False)

# --- page de telechargement de l'application (APK publie par GitHub Actions)
os.makedirs('web/download', exist_ok=True)
has_apk = os.path.exists('apk/TraceMe.apk')
if has_apk:
    shutil.copy('apk/TraceMe.apk', 'web/download/TraceMe.apk')
size = round(os.path.getsize('apk/TraceMe.apk') / 1048576, 1) if has_apk else 0
PAGE = '''<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Installer Trace Me</title>
<style>body{margin:0;background:#0b3d91;color:#fff;font-family:system-ui,Segoe UI,Roboto,sans-serif}main{max-width:520px;margin:0 auto;padding:28px 18px}h1{margin:0 0 6px}.c{background:#12408f;border:1px solid #2a5cc0;border-radius:14px;padding:14px 16px;margin:14px 0}a.b{display:block;text-align:center;background:#ffd23f;color:#0b2a66;font-weight:700;font-size:18px;text-decoration:none;padding:16px;border-radius:12px}ol{padding-left:20px;line-height:1.6}.m{color:#b9cdf5;font-size:14px}</style></head><body><main>
<h1>📍 Trace Me</h1><div class="m">Tracez vos déplacements et suivez uniquement les personnes qui y consentent.</div>
@@BTN@@
<div class="c"><b>Installation (Android)</b><ol><li>Touchez « Télécharger » ci-dessus.</li><li>Ouvrez le fichier téléchargé. Si Android le demande, autorisez « Installer des applications inconnues » pour votre navigateur.</li><li>Touchez « Installer ». Si Play Protect affiche un avertissement, choisissez « Installer quand même ».</li><li>Ouvrez Trace Me, créez votre compte et acceptez les autorisations (localisation « Toujours », notifications, batterie sans restriction).</li></ol></div>
<div class="c"><b>Mises à jour</b><div class="m" style="margin-top:6px">Ensuite, tout se met à jour depuis l'application : Compte → Inviter → Mise à jour → « Installer maintenant ». Pas besoin de revenir ici.</div></div>
</main></body></html>'''
btn = ('<div class="c"><a class="b" href="TraceMe.apk" download>⬇ Télécharger Trace Me (APK, %s Mo)</a><div class="m" style="margin-top:8px;text-align:center">Version %s</div></div>' % (size, version)) if has_apk else '<div class="c">Le fichier d\'installation sera disponible dans quelques minutes.</div>'
open('web/download/index.html', 'w', encoding='utf-8').write(PAGE.replace('@@BTN@@', btn))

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
