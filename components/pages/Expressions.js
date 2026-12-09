'use client';
import Link from 'next/link';
import { useState } from 'react';
import { usePanda } from '../PandaProvider';
import LcdFace from '../LcdFace';
import { Sheet, Icon } from '../ui';
import { EXPRESSIONS, payloadProto, expression } from '../../lib/expressions';
import { DEFAULT_SETTINGS, GESTURE_KEYS } from '../../lib/device-settings';

export default function ExpressionsPage() {
  const p = usePanda();
  const [picked, setPicked] = useState(null);
  const [busy, setBusy] = useState(false);
  const theirs = p.partnerDevice;
  const partnerName = p.ownerName(theirs);
  const partnerProto = p.status[theirs]?.protocol || 5;
  const [cheek, heart] = p.partnerColor === 'blue' ? ['#8FC2FF', '#3F83D4'] : ['#F4A6C3', '#F25A8C'];
  const gestures = { ...DEFAULT_SETTINGS.gestures, ...(p.settings[p.myDevice]?.gestures || {}) };
  const e = picked && expression(picked);
  const locked = picked && payloadProto(picked) > partnerProto;

  async function send() {
    setBusy(true);
    const ok = await p.send(picked);
    setBusy(false);
    if (ok) { p.toast(`${e.label} sent to ${partnerName}’s Panda.`); setPicked(null); }
  }

  return (
    <main className="page expressions">
      <header className="page-head">
        <h1 className="title">Expressions</h1>
        <p className="muted">Each one plays its own animation on {partnerName}’s Panda until they tap it.</p>
      </header>
      <div className="expr-grid">
        {EXPRESSIONS.map(x => {
          const lock = payloadProto(x.code) > partnerProto;
          return (
            <button key={x.code} className={`expr-card ${lock ? 'locked' : ''}`} onClick={() => setPicked(x.code)} aria-label={`${x.label}${lock ? ' (needs Panda update)' : ''}`}>
              <LcdFace code={x.code} cheek={cheek} heart={heart} animated={false} />
              <span>{x.label}</span>
            </button>
          );
        })}
      </div>

      <section className="card gesture-card">
        <h2 className="section-title">Touch shortcuts on your Panda</h2>
        <ul className="gesture-list">
          {GESTURE_KEYS.map(g => <li key={g.id}><span>{g.label}</span><strong>{gestures[g.id] === 'NONE' ? 'Nothing' : expression(gestures[g.id])?.label}</strong></li>)}
          <li><span>Hold 10 seconds</span><strong>Wi-Fi setup</strong></li>
        </ul>
        <Link href="/settings" className="text-link">Change shortcuts</Link>
      </section>

      <Sheet open={!!picked} onClose={() => setPicked(null)} title={e?.label || ''}
        footer={<button className="btn primary block" disabled={busy || locked} onClick={send}><Icon.send size={18} /> {busy ? 'Sending…' : `Send to ${partnerName}’s Panda`}</button>}>
        {e && <div className="expr-preview">
          <LcdFace code={picked} cheek={cheek} heart={heart} />
          <p className="muted center">{locked ? `${partnerName}’s Panda needs the v6 firmware before it can show this one.` : `This is exactly what ${partnerName}’s screen will show.`}</p>
        </div>}
      </Sheet>
    </main>
  );
}
