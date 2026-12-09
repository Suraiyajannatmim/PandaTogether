// Unit tests for shared logic (payload validation, settings sanitising, dates).
import assert from 'node:assert/strict';
import { validPayload, payloadProto, normalizeText, EXPRESSIONS, isFresh } from '../lib/expressions.js';
import { sanitizeSettings, firmwareSettings } from '../lib/device-settings.js';
import { nextYearly, dayNumber, nowIn, daysBetween } from '../lib/dates.js';

let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

t('all 20 expressions are valid payloads', () => { assert.equal(EXPRESSIONS.length, 20); EXPRESSIONS.forEach(e => assert.ok(validPayload(e.code))); });
t('text payload rules match the database', () => {
  assert.ok(validPayload('TEXT:hi')); assert.ok(validPayload('TEXT:' + 'a'.repeat(80)));
  assert.ok(!validPayload('TEXT:' + 'a'.repeat(81))); assert.ok(!validPayload('TEXT:   ')); assert.ok(!validPayload('TEXT:héllo'));
  assert.ok(!validPayload('TEXT:')); assert.ok(!validPayload('love')); assert.ok(!validPayload(null));
});
t('V5 types need protocol 5, new types need 6', () => { assert.equal(payloadProto('LOVE'), 5); assert.equal(payloadProto('WATER'), 6); assert.equal(payloadProto('TEXT:x'), 5); });
t('text normalisation for the ASCII LCD', () => assert.equal(normalizeText(' “Hi”  it’s me… '), '"Hi" it\'s me...'));
t('heartbeat freshness window', () => { const now = Date.now(); assert.ok(isFresh(new Date(now - 60e3).toISOString(), now)); assert.ok(!isFresh(new Date(now - 200e3).toISOString(), now)); assert.ok(!isFresh(null)); });
t('settings: unknown values fall back, gestures validated', () => {
  const s = sanitizeSettings({ face: 'evil', idle: 'clock', gestures: { tap1: 'WATER', tap2: 'DROP TABLE' }, night: { enabled: true, start: '25:61', end: '06:30' }, name: 'Mim’s 🐼 Panda' }, 'pink');
  assert.equal(s.face, 'smile'); assert.equal(s.idle, 'clock'); assert.equal(s.gestures.tap1, 'WATER'); assert.equal(s.gestures.tap2, 'MISS');
  assert.equal(s.night.start, '23:00'); assert.equal(s.night.end, '06:30'); assert.equal(s.name, 'Mims  Panda');
  assert.ok(/^[\x20-\x7E]*$/.test(s.name));
  assert.throws(() => sanitizeSettings(null)); assert.throws(() => sanitizeSettings([]));
});
t('firmware settings resolve POSIX timezone', () => { assert.equal(firmwareSettings({ tz: 'Asia/Dhaka' }).tz, '<+06>-6'); assert.equal(firmwareSettings({ tz: 'Mars/Base' }).tz, '<+06>-6'); });
t('dates: day counter and anniversaries', () => {
  assert.equal(dayNumber('2023-02-14', '2023-02-14'), 1);
  assert.deepEqual(nextYearly('2023-02-14', '2026-12-09'), { date: '2027-02-14', days: 67, years: 4 });
  assert.equal(nextYearly('2024-02-29', '2027-02-27').date, '2027-02-28');
  assert.equal(nextYearly('2023-12-09', '2026-12-09').days, 0);
  assert.equal(daysBetween('2026-12-31', '2027-01-01'), 1);
  assert.deepEqual(nowIn('Asia/Dhaka', new Date('2026-12-09T18:30:00Z')), { date: '2026-12-10', hour: 0, minute: 30 });
});
console.log(`\n${n} logic tests passed`);
