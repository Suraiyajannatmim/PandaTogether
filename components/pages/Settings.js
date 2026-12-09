'use client';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { usePanda } from '../PandaProvider';
import { PandaHead } from '../LcdFace';
import { Field, Icon, Segmented, Sheet, Toggle, Empty, relTime } from '../ui';
import InstallGuide from '../InstallGuide';
import { api } from '../../lib/client/supabase';
import { DEVICES, EXPRESSIONS, expression, payloadLabel, validPayload, normalizeText } from '../../lib/expressions';
import { FACES, IDLE_MODES, ANIMATION_LEVELS, CHEEK_COLORS, TIMEZONES, GESTURE_KEYS, DEFAULT_SETTINGS } from '../../lib/device-settings';

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const NOTIFY = [
  ['message', 'New messages', 'When your partner sends something.'],
  ['seen', 'Seen', 'When your partner taps their Panda on your message.'],
  ['reconnect', 'Panda back online', 'After a Panda was offline for 10 minutes or more.'],
  ['birthday', 'Birthdays', 'The day before and on the day.'],
  ['anniversary', 'Anniversary', 'One week before, the day before and on the day.'],
  ['special', 'Special dates', 'On each special date you saved.'],
  ['hydration', 'Water reminders', 'Every two hours from 10 am to 8 pm.'],
  ['checkin', 'Evening check-in', 'A nudge at 9 pm to send something sweet.'],
];

function b64ToBytes(b64) { const s = atob(b64.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - (b64.length % 4)) % 4)); return Uint8Array.from(s, c => c.charCodeAt(0)); }

export default function SettingsPage() {
  const p = usePanda();
  const [panda, setPanda] = useState(p.myDevice);
  return (
    <main className="page settings">
      <header className="page-head"><h1 className="title">Settings</h1></header>
      <Segmented label="Which Panda" value={panda} onChange={setPanda}
        options={['PANDA_01', 'PANDA_02'].map(id => ({ id, label: id === p.myDevice ? 'Your Panda' : `${p.ownerName(id)}’s Panda` }))} />
      <DeviceStatus id={panda} />
      {p.schemaV6 ? <DeviceSettings key={panda} id={panda} /> : <p className="notice-line"><Icon.alert size={16} /> Panda settings appear after the v6 database update is applied.</p>}
      <AppSettings />
    </main>
  );
}

function DeviceStatus({ id }) {
  const p = usePanda();
  const st = p.status[id] || {};
  const on = p.online(id);
  const waiting = p.messages.filter(m => m.recipient_device === id && m.delivery_mode === 'queued' && !m.read_at);
  const undelivered = waiting.filter(m => !m.delivered_at).length;
  const color = DEVICES[id].color;
  const fmtUp = s => (s == null ? '—' : s < 3600 ? `${Math.round(s / 60)} min` : s < 86400 ? `${Math.round(s / 3600)} h` : `${Math.round(s / 86400)} ${Math.round(s / 86400) === 1 ? 'day' : 'days'}`);
  const signal = st.rssi == null ? '—' : st.rssi > -60 ? `Strong (${st.rssi} dBm)` : st.rssi > -72 ? `Good (${st.rssi} dBm)` : `Weak (${st.rssi} dBm)`;
  const conflict = st.identity_conflict_at && Date.now() - new Date(st.identity_conflict_at) < 7 * 864e5;
  return (
    <section className="card status-card">
      <div className="status-top">
        <PandaHead code={on ? 'idle' : 'sleep'} color={color} size={64} animated={false} online={on} />
        <div>
          <h2>{p.deviceName(id)}</h2>
          <p className={`presence ${on ? 'on' : 'off'}`}><span className="dot" aria-hidden />{on ? 'Online now' : st.last_seen ? `Offline since ${relTime(st.last_seen, p.now)}` : 'Has not connected yet'}</p>
        </div>
      </div>
      {conflict && <p className="warn-line"><Icon.alert size={16} /> Two different boards used this Panda’s identity on {new Date(st.identity_conflict_at).toLocaleString()}. Make sure each Panda has its own firmware folder and secrets.h.</p>}
      <dl className="facts">
        <div><dt>Last heartbeat</dt><dd>{st.last_seen ? new Date(st.last_seen).toLocaleString() : '—'}</dd></div>
        <div><dt>Firmware</dt><dd>{st.firmware ? `v${st.firmware}` : (st.last_seen ? 'V5 (update available)' : '—')}</dd></div>
        <div><dt>Wi-Fi signal</dt><dd>{signal}</dd></div>
        <div><dt>Live connection</dt><dd>{st.mqtt_connected == null ? '—' : st.mqtt_connected ? 'Connected' : 'Reconnecting'}</dd></div>
        <div><dt>Waiting for this Panda</dt><dd>{waiting.length ? `${waiting.length} unread${undelivered ? `, ${undelivered} not yet shown` : ''}` : 'Nothing'}</dd></div>
        <div><dt>Not yet synced on the Panda</dt><dd>{st.outbox == null ? '—' : `${st.outbox} to send, ${st.pending_acks || 0} seen taps`}</dd></div>
        <div><dt>Free memory</dt><dd>{st.free_heap ? `${Math.round(st.free_heap / 1024)} KB` : '—'}</dd></div>
        <div><dt>Running for</dt><dd>{fmtUp(st.uptime_s)}</dd></div>
        <div><dt>Offline delivery</dt><dd>{p.devices[id]?.queue_enabled ? 'On' : 'Off (live only)'}</dd></div>
      </dl>
    </section>
  );
}

function DeviceSettings({ id }) {
  const p = usePanda();
  const saved = useMemo(() => ({ ...DEFAULT_SETTINGS, ...(p.settings[id] || {}) }), [p.settings, id]);
  const [s, setS] = useState(saved);
  const [busy, setBusy] = useState(false);
  useEffect(() => setS(saved), [saved]);
  const color = DEVICES[id].color;
  const dirty = JSON.stringify(strip(s)) !== JSON.stringify(strip(saved));
  const set = (k, v) => setS(x => ({ ...x, [k]: v }));
  const cheek = s.cheek || CHEEK_COLORS[color][0];
  async function save() {
    setBusy(true);
    try { const r = await p.saveSettings(id, strip(s)); p.toast(r.woke ? 'Saved. The Panda is updating now.' : 'Saved. The Panda will update the next time it checks in.'); }
    catch (e) { p.toast(e.message, 'warn'); } finally { setBusy(false); }
  }
  return (
    <>
      <section className="card">
        <h2 className="section-title">Look and feel</h2>
        <Field label="Name in the app"><input value={s.name} maxLength={24} placeholder={DEVICES[id].defaultName} onChange={e => set('name', e.target.value)} /></Field>
        <div className="field"><span className="field-label">Cheek colour</span>
          <div className="swatches" role="radiogroup" aria-label="Cheek colour">
            {CHEEK_COLORS[color].map(c => <button key={c} role="radio" aria-checked={cheek === c} aria-label={c} className={`swatch ${cheek === c ? 'on' : ''}`} style={{ background: c }} onClick={() => set('cheek', c)} />)}
          </div>
        </div>
        <Field label="Resting face"><select value={s.face} onChange={e => set('face', e.target.value)}>{FACES.map(f => <option key={f.id} value={f.id}>{f.label}</option>)}</select></Field>
        <Field label="When there are no messages, show"><select value={s.idle} onChange={e => set('idle', e.target.value)}>{IDLE_MODES.map(f => <option key={f.id} value={f.id}>{f.label}</option>)}</select></Field>
        <Field label="Animation"><Segmented label="Animation" value={s.anim} onChange={v => set('anim', v)} options={ANIMATION_LEVELS} /></Field>
        <Toggle label="24-hour clock" checked={s.clock24} onChange={v => set('clock24', v)} />
        <Field label="Time zone"><select value={s.tz} onChange={e => set('tz', e.target.value)}>{TIMEZONES.map(([z]) => <option key={z}>{z}</option>)}</select></Field>
        <Toggle label="Show the status light only when something is wrong" hint="Green is hidden; yellow and red still show." checked={s.statusDot === 'problems'} onChange={v => set('statusDot', v ? 'problems' : 'always')} />
      </section>
      <section className="card">
        <h2 className="section-title">Night mode</h2>
        <Toggle label="Sleep at night" hint="A dim sleeping face. New messages still wake it." checked={s.night.enabled} onChange={v => set('night', { ...s.night, enabled: v })} />
        {s.night.enabled && <div className="field-row">
          <Field label="From"><input type="time" value={s.night.start} onChange={e => set('night', { ...s.night, start: e.target.value })} /></Field>
          <Field label="Until"><input type="time" value={s.night.end} onChange={e => set('night', { ...s.night, end: e.target.value })} /></Field>
        </div>}
        <p className="muted small">The screen has no brightness control wired, so night mode uses darker colours instead.</p>
      </section>
      <section className="card">
        <h2 className="section-title">Touch shortcuts</h2>
        {GESTURE_KEYS.map(g => (
          <Field key={g.id} label={g.label}>
            <select value={s.gestures[g.id]} onChange={e => set('gestures', { ...s.gestures, [g.id]: e.target.value })}>
              <option value="NONE">Do nothing</option>
              {EXPRESSIONS.map(x => <option key={x.code} value={x.code}>{x.label}</option>)}
            </select>
          </Field>
        ))}
        <p className="muted small">Holding for 10 seconds always opens Wi-Fi setup. When a message is on screen, a tap marks it seen instead.</p>
      </section>
      {dirty && <div className="savebar"><span>Unsaved changes for {p.deviceName(id)}</span><button className="btn ghost small" onClick={() => setS(saved)}>Undo</button><button className="btn primary small" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save'}</button></div>}
    </>
  );
}
function strip(s) { const { rev, ...rest } = s; return rest; }

function AppSettings() {
  const p = usePanda();
  return (
    <>
      <section className="card">
        <h2 className="section-title">Appearance</h2>
        <Segmented label="Theme" value={p.theme} onChange={v => p.updateMe({ theme: v }).catch(e => p.toast(e.message, 'warn'))}
          options={[{ id: 'system', label: 'Automatic' }, { id: 'light', label: 'Light' }, { id: 'dark', label: 'Dark' }]} />
      </section>
      <Notifications />
      <Schedules />
      <section className="card"><InstallGuide /></section>
      <ServerCheck />
      <section className="card account">
        <p className="muted small">Signed in as {p.session?.user?.email}</p>
        <button className="btn ghost" onClick={p.signOut}><Icon.logout size={18} /> Sign out</button>
      </section>
    </>
  );
}

function Notifications() {
  const p = usePanda();
  const [state, setState] = useState('checking');
  const prefs = { message: true, seen: true, reconnect: true, birthday: true, anniversary: true, special: true, hydration: false, checkin: false, ...(p.me?.notify || {}) };
  const check = useCallback(async () => {
    if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) {
      const ios = /iPhone|iPad/.test(navigator.userAgent);
      return setState(ios && !navigator.standalone ? 'ios-install' : 'unsupported');
    }
    if (Notification.permission === 'denied') return setState('blocked');
    const reg = await navigator.serviceWorker.getRegistration();
    const sub = await reg?.pushManager.getSubscription();
    setState(sub ? 'on' : 'off');
  }, []);
  useEffect(() => { check(); }, [check]);
  async function enable() {
    try {
      const cfg = await fetch('/api/push').then(r => r.json());
      if (!cfg.enabled) return p.toast('Notifications are not set up on the server yet (VAPID keys).', 'warn');
      if (await Notification.requestPermission() !== 'granted') return check();
      const reg = await navigator.serviceWorker.ready;
      const sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: b64ToBytes(cfg.publicKey) });
      await api('/api/push', { body: { subscription: sub.toJSON(), test: true } });
      p.toast('Notifications are on. A test one is on its way.');
      check();
    } catch (e) { p.toast(e.message || 'Could not turn on notifications.', 'warn'); }
  }
  async function disable() {
    const reg = await navigator.serviceWorker.getRegistration();
    const sub = await reg?.pushManager.getSubscription();
    if (sub) { await api('/api/push', { method: 'DELETE', body: { endpoint: sub.endpoint } }).catch(() => {}); await sub.unsubscribe(); }
    check();
  }
  const setPref = (k, v) => p.updateMe({ notify: { ...prefs, [k]: v } }).catch(e => p.toast(e.message, 'warn'));
  return (
    <section className="card">
      <h2 className="section-title">Notifications</h2>
      {state === 'on' && <div className="row"><span className="row-text"><span>On for this device</span></span><button className="btn ghost small" onClick={disable}>Turn off</button></div>}
      {state === 'off' && <button className="btn primary" onClick={enable}><Icon.bell size={18} /> Turn on notifications</button>}
      {state === 'blocked' && <p className="muted">Notifications are blocked for this site. Allow them in your browser’s site settings, then come back.</p>}
      {state === 'ios-install' && <p className="muted">On iPhone, add PandaTogether to your home screen first, then open it from there to turn on notifications.</p>}
      {state === 'unsupported' && <p className="muted">This browser can’t receive notifications. Try Chrome on Android or the installed app on iPhone.</p>}
      <div className="pref-list">
        {NOTIFY.map(([k, label, hint]) => <Toggle key={k} label={label} hint={hint} checked={prefs[k]} onChange={v => setPref(k, v)} />)}
      </div>
      <p className="muted small">Water reminders, the check-in and scheduled messages need the 5-minute scheduler described in the README.</p>
    </section>
  );
}

function Schedules() {
  const p = usePanda();
  const [rows, setRows] = useState([]);
  const [open, setOpen] = useState(false);
  const load = useCallback(async () => { const { data } = await p.db.from('scheduled_messages').select('*').order('created_at'); setRows(data || []); }, [p.db]);
  useEffect(() => { load(); }, [load]);
  async function toggle(r) { await p.db.from('scheduled_messages').update({ enabled: !r.enabled }).eq('id', r.id); load(); }
  async function remove(r) { await p.db.from('scheduled_messages').delete().eq('id', r.id); load(); }
  const describe = r => r.kind === 'once' ? `Once, ${new Date(r.run_at).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' })}`
    : r.kind === 'daily' ? `Every day at ${r.time_of_day.slice(0, 5)}` : `${r.weekdays.map(d => DAYS[d]).join(', ')} at ${r.time_of_day.slice(0, 5)}`;
  return (
    <section className="card">
      <div className="block-head"><h2 className="section-title">Scheduled messages</h2><button className="icon-btn" aria-label="Schedule a message" onClick={() => setOpen(true)}><Icon.plus size={20} /></button></div>
      {rows.length === 0 ? <Empty title="Nothing scheduled">Send good morning and good night automatically, or plan a surprise.</Empty> : (
        <ul className="sched-list">
          {rows.map(r => {
            const own = r.sender_device === p.myDevice;
            return (
              <li key={r.id} className={r.enabled ? '' : 'is-off'}>
                <span className="sched-emoji" aria-hidden>{expression(r.payload)?.emoji || '💌'}</span>
                <span className="sched-text"><strong>{payloadLabel(r.payload)}</strong><small>{describe(r)}{own ? '' : `, from ${p.ownerName(r.sender_device)}`}</small></span>
                {own && <><input type="checkbox" role="switch" className="switch" checked={r.enabled} onChange={() => toggle(r)} aria-label="Enabled" />
                  <button className="icon-btn" aria-label="Delete schedule" onClick={() => remove(r)}><Icon.trash size={16} /></button></>}
              </li>
            );
          })}
        </ul>
      )}
      <ScheduleSheet open={open} onClose={() => setOpen(false)} onSaved={load} />
    </section>
  );
}

function ScheduleSheet({ open, onClose, onSaved }) {
  const p = usePanda();
  const [payload, setPayload] = useState('MORNING'), [custom, setCustom] = useState(''), [kind, setKind] = useState('daily');
  const [time, setTime] = useState('07:30'), [days, setDays] = useState([1, 2, 3, 4, 5]), [date, setDate] = useState('');
  useEffect(() => { if (open) { setPayload('MORNING'); setCustom(''); setKind('daily'); setTime('07:30'); setDays([1, 2, 3, 4, 5]); setDate(''); } }, [open]);
  async function save() {
    const msg = payload === 'TEXT' ? 'TEXT:' + normalizeText(custom) : payload;
    if (!validPayload(msg)) return p.toast('Write a short message in English letters (up to 80).', 'warn');
    const tz = p.couple?.timezone || 'Asia/Dhaka';
    const row = { sender_device: p.myDevice, payload: msg, kind, timezone: tz, label: null };
    if (kind === 'once') { if (!date) return p.toast('Pick a date.', 'warn'); row.run_at = new Date(`${date}T${time}`).toISOString(); }
    else { row.time_of_day = time; if (kind === 'weekly') { if (!days.length) return p.toast('Pick at least one day.', 'warn'); row.weekdays = days; } }
    const { error } = await p.db.from('scheduled_messages').insert(row);
    if (error) return p.toast('Could not schedule it. Check the time and try again.', 'warn');
    p.toast('Scheduled.'); onSaved(); onClose();
  }
  return (
    <Sheet open={open} onClose={onClose} title="Schedule a message" footer={<button className="btn primary block" onClick={save}>Schedule</button>}>
      <Field label="Message"><select value={payload} onChange={e => setPayload(e.target.value)}>
        {EXPRESSIONS.map(x => <option key={x.code} value={x.code}>{x.emoji} {x.label}</option>)}
        <option value="TEXT">Write my own…</option>
      </select></Field>
      {payload === 'TEXT' && <Field label="Your words" hint="English letters, up to 80 characters."><input value={custom} maxLength={80} onChange={e => setCustom(e.target.value)} /></Field>}
      <Field label="Repeat"><Segmented label="Repeat" value={kind} onChange={setKind} options={[{ id: 'daily', label: 'Every day' }, { id: 'weekly', label: 'Some days' }, { id: 'once', label: 'Once' }]} /></Field>
      {kind === 'weekly' && <div className="day-chips" role="group" aria-label="Days">{DAYS.map((d, i) => (
        <button key={d} aria-pressed={days.includes(i)} className={days.includes(i) ? 'on' : ''} onClick={() => setDays(x => x.includes(i) ? x.filter(y => y !== i) : [...x, i].sort())}>{d}</button>))}</div>}
      <div className="field-row">
        {kind === 'once' && <Field label="Date"><input type="date" value={date} onChange={e => setDate(e.target.value)} /></Field>}
        <Field label="Time"><input type="time" value={time} onChange={e => setTime(e.target.value)} /></Field>
      </div>
      <p className="muted small">Times use {p.couple?.timezone || 'Asia/Dhaka'}. If the scheduler is more than 30 minutes late, that one is skipped instead of arriving late.</p>
    </Sheet>
  );
}

function ServerCheck() {
  const [d, setD] = useState(null), [busy, setBusy] = useState(false);
  async function run() { setBusy(true); try { setD(await api('/api/diagnostics', { method: 'GET' })); } catch (e) { setD({ error: e.message }); } finally { setBusy(false); } }
  const ok = v => (v === true || v === 'ok' ? 'ok' : 'bad');
  return (
    <section className="card">
      <div className="block-head"><h2 className="section-title">Connection check</h2><button className="btn ghost small" onClick={run} disabled={busy}>{busy ? 'Checking…' : 'Run check'}</button></div>
      {!d && <p className="muted small">Checks the server setup without showing any passwords or keys.</p>}
      {d?.error && <p className="warn-line">{d.error}</p>}
      {d?.server && <ul className="checks">
        {[['Database admin key', d.server.supabaseServiceKey], ['Live messaging (MQTT)', d.server.mqtt], ['Pink Panda key', d.server.pinkToken], ['Blue Panda key', d.server.blueToken],
          ['Notifications', d.server.push], ['Scheduler secret', d.server.cron], ['Database version', d.schema === 'v6' ? 'ok' : 'Apply v6 update']].map(([k, v]) => (
          <li key={k} className={ok(v)}><span>{k}</span><strong>{v === true ? 'Ready' : v === false ? 'Missing' : v === 'ok' ? 'Ready' : v}</strong></li>))}
        {d.server.rotationInProgress && <li className="bad"><span>Key rotation</span><strong>In progress</strong></li>}
      </ul>}
    </section>
  );
}
