// Consistency checks across the web app, database and both firmware sketches.
// Usage: node scripts/check.mjs   (also run in CI before deploy)
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { EXPRESSION_CODES } from '../lib/expressions.js';

let failed = 0;
const ok = (cond, msg) => { console.log(`${cond ? 'ok  ' : 'FAIL'} - ${msg}`); if (!cond) failed++; };
const read = p => readFileSync(new URL('../' + p, import.meta.url), 'utf8');

const sql = read('database/v6_upgrade.sql');
const sqlCodes = [...sql.match(/select p in \(([\s\S]*?)\)/)[1].matchAll(/'([A-Z]+)'/g)].map(m => m[1]);
ok(JSON.stringify([...sqlCodes].sort()) === JSON.stringify([...EXPRESSION_CODES].sort()), `database accepts exactly the ${EXPRESSION_CODES.length} app expressions`);

for (const sketch of ['PinkPanda', 'BluePanda']) {
  const src = read(`firmware/${sketch}/${sketch}.ino`);
  const table = src.split('static const ExprInfo EXPRESSIONS[X_COUNT] = {')[1].split('};')[0];
  const fwCodes = [...table.matchAll(/\{"([A-Z]+)",/g)].map(m => m[1]);
  ok(JSON.stringify(fwCodes) === JSON.stringify(EXPRESSION_CODES), `${sketch} expression table matches lib/expressions.js (same order)`);
  ok(!/(DEVICE_TOKEN|MQTT_PASSWORD|SETUP_AP_PASSWORD)\s+"[^"]{8,}"/.test(src.replace(/#define (DEVICE_TOKEN|MQTT_PASSWORD|SETUP_AP_PASSWORD)\s+"replace[^"]*"/g, '')), `${sketch}.ino contains no hard-coded credentials`);
  ok(!/V5|V6/.test(src.match(/void drawBoot[\s\S]*?\n}\n/)[0]), `${sketch} startup screen shows no version number`);
}
const pink = read('firmware/PinkPanda/PinkPanda.ino'), blue = read('firmware/BluePanda/BluePanda.ino');
ok(/#define DEVICE_ID\s+"PANDA_01"/.test(pink) && /#define DEVICE_ID\s+"PANDA_02"/.test(blue), 'device IDs are unique per sketch');
ok(/PANDA_INBOX\s+"pandatogether\/pink\/inbox"/.test(pink) && /PANDA_INBOX\s+"pandatogether\/blue\/inbox"/.test(blue), 'MQTT inbox topics are correct');
ok(/PANDA_MQTT_USER\s+"panda_mim"/.test(pink) && /PANDA_MQTT_USER\s+"panda_ashraful"/.test(blue), 'MQTT usernames are correct');
ok(/PANDA_SETUP_AP\s+"PinkPanda-Setup"/.test(pink) && /PANDA_SETUP_AP\s+"BluePanda-Setup"/.test(blue), 'setup hotspots are separate');
ok(/mqttClientId = cid/.test(pink) && /panda-%s-%02x%02x%02x/.test(pink), 'MQTT client ID is unique per board');
try { execFileSync(process.execPath, [new URL('./build-firmware.mjs', import.meta.url).pathname, '--check'], { stdio: 'pipe' }); ok(true, 'generated sketches are up to date with the template'); }
catch { ok(false, 'generated sketches are up to date with the template (run npm run firmware)'); }

// Public repo hygiene: no secrets in tracked files.
const tracked = execFileSync('git', ['ls-files'], { cwd: new URL('..', import.meta.url).pathname }).toString().split('\n').filter(f => f && !/\.(png|jpg|ico)$/.test(f));
const leaks = tracked.filter(f => { const t = read(f); return new RegExp(['qwerty' + 'uiop', 'eyJhbGci' + 'Oi', 'sb_' + 'secret_[A-Za-z0-9_-]{20,}', '-----BEGIN (RSA |EC )?PRIVATE' + ' KEY'].join('|')).test(t); });
ok(leaks.length === 0, `no secrets in tracked files${leaks.length ? ': ' + leaks.join(', ') : ''}`);
ok(!tracked.some(f => /(^|\/)secrets\.h$|(^|\/)\.env(\.local)?$/.test(f)), 'secrets.h and .env files are not tracked');

console.log(failed ? `\n${failed} check(s) failed` : '\nall checks passed');
process.exit(failed ? 1 : 0);
