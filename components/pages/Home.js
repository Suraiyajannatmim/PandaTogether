'use client';
import Link from 'next/link';
import { useEffect, useMemo, useState } from 'react';
import { usePanda } from '../PandaProvider';
import { PandaHead } from '../LcdFace';
import { Icon, relTime } from '../ui';
import { expression, payloadLabel, payloadEmoji, payloadProto } from '../../lib/expressions';
import { nowIn, dayNumber, nextYearly, isDateStr, ordinal } from '../../lib/dates';
import InstallGuide from '../InstallGuide';

const QUICK = ['LOVE', 'MISS', 'HUG', 'KISS', 'THINKING', 'MORNING', 'NIGHT', 'TAKECARE'];

function greeting(h) { return h < 5 ? 'Still up' : h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : h < 22 ? 'Good evening' : 'Good night'; }
const screenFor = m => (!m ? 'idle' : m.payload.startsWith('TEXT:') ? 'TEXT' : m.payload);

export default function HomePage() {
  const p = usePanda();
  const tz = p.couple?.timezone || 'Asia/Dhaka';
  const { date: today, hour } = nowIn(tz, new Date(p.now));
  const mine = p.myDevice, theirs = p.partnerDevice;
  const partnerName = p.ownerName(theirs);
  const partnerProto = p.status[theirs]?.protocol || 5;

  const incomingUnread = useMemo(() => p.messages.filter(m => m.recipient_device === mine && m.delivery_mode === 'queued' && !m.read_at), [p.messages, mine]);
  const lastIn = p.messages.find(m => m.recipient_device === mine);
  const lastOutUnread = p.messages.find(m => m.sender_device === mine && m.delivery_mode === 'queued' && !m.read_at);
  // Each Panda shows the oldest unread message it has, like the real device does.
  const myScreen = screenFor(incomingUnread[incomingUnread.length - 1]);
  const theirScreen = screenFor(p.messages.filter(m => m.sender_device === mine && m.delivery_mode === 'queued' && !m.read_at).at(-1));

  const start = isDateStr(p.couple?.relationship_start) ? p.couple.relationship_start : null;
  const annivBase = isDateStr(p.couple?.anniversary) ? p.couple.anniversary : start;
  const anniv = annivBase ? nextYearly(annivBase, today) : null;
  const [sent, setSent] = useState(null);
  useEffect(() => { if (!sent) return; const t = setTimeout(() => setSent(null), 1800); return () => clearTimeout(t); }, [sent]);

  async function quick(code) {
    navigator.vibrate?.(12);
    setSent(code);
    const ok = await p.send(code);
    if (ok) p.toast(`${expression(code).label} is on its way to ${partnerName}’s Panda.`);
  }

  return (
    <main className="page home">
      <header className="page-head">
        <div>
          <p className="greet">{greeting(hour)}, {p.me.display_name}</p>
          <h1 className="title">{incomingUnread.length ? `${partnerName} is waiting for you` : 'Your Pandas'}</h1>
        </div>
      </header>

      <section className="duo" aria-label="Both Pandas">
        {[[mine, myScreen, p.color], [theirs, theirScreen, p.partnerColor]].map(([id, screen, color], i) => {
          const on = p.online(id), st = p.status[id];
          return (
            <div key={id} className={`duo-panda ${i ? 'theirs' : 'mine'}`}>
              <PandaHead code={on ? screen : 'sleep'} color={color} size={128} online={on} title={`${p.deviceName(id)} screen`} />
              <p className="duo-name">{i ? `${partnerName}’s Panda` : 'Your Panda'}</p>
              <p className={`presence ${on ? 'on' : 'off'}`}>
                <span className="dot" aria-hidden />{on ? 'Online' : st?.last_seen ? `Offline, last seen ${relTime(st.last_seen, p.now)}` : 'Not connected yet'}
              </p>
            </div>
          );
        })}
        <svg className="duo-link" viewBox="0 0 80 20" aria-hidden><path d="M2 10 Q20 2 40 10 T78 10" /></svg>
      </section>

      {incomingUnread.length > 0 ? (
        <Link href="/messages" className="card unread-card">
          <span className="unread-emoji" aria-hidden>{payloadEmoji(incomingUnread.at(-1).payload) || '💌'}</span>
          <span className="unread-text">
            <strong>{incomingUnread.length === 1 ? `New from ${partnerName}` : `${incomingUnread.length} new from ${partnerName}`}</strong>
            <span>“{payloadLabel(incomingUnread.at(-1).payload)}” is on your Panda. Tap the Panda to say seen.</span>
          </span>
          <Icon.chat size={20} />
        </Link>
      ) : lastIn ? (
        <Link href="/messages" className="card last-card">
          <span className="muted small">Last from {partnerName}, {relTime(lastIn.created_at, p.now)}</span>
          <span className="last-text">{payloadEmoji(lastIn.payload)} {payloadLabel(lastIn.payload)}</span>
        </Link>
      ) : null}
      {lastOutUnread && !incomingUnread.length && (
        <p className="muted small pad-x">{lastOutUnread.delivered_at ? `${partnerName}’s Panda is showing your “${payloadLabel(lastOutUnread.payload)}”.` : `Your “${payloadLabel(lastOutUnread.payload)}” will appear when ${partnerName}’s Panda is online.`}</p>
      )}

      <section className="tray" aria-label="Quick send">
        <h2 className="section-title">Send to {partnerName}</h2>
        <div className="tray-row">
          {QUICK.map(code => {
            const e = expression(code), locked = payloadProto(code) > partnerProto;
            return (
              <button key={code} className={`chip ${sent === code ? 'pop' : ''}`} disabled={locked} onClick={() => quick(code)}
                title={locked ? `${partnerName}’s Panda needs the v6 firmware for this` : `Send ${e.label}`}>
                <span className="chip-emoji" aria-hidden>{e.emoji}</span>{e.label}
              </button>
            );
          })}
        </div>
        <Link href="/expressions" className="text-link">All 20 expressions</Link>
      </section>

      <section className="together" aria-label="Together">
        {start ? (
          <>
            <div className="together-main">
              <span className="together-num">{dayNumber(start, today).toLocaleString()}</span>
              <span className="together-label">days together</span>
            </div>
            {anniv && (
              <div className="together-side">
                {anniv.days === 0 ? <><strong>Happy {ordinal(anniv.years)} anniversary</strong><span>Today is your day.</span></>
                  : <><strong>{anniv.days === 1 ? 'Tomorrow' : `${anniv.days} days`}</strong><span>until your {anniv.years > 0 ? ordinal(anniv.years) + ' ' : ''}anniversary</span></>}
              </div>
            )}
          </>
        ) : (
          <Link href="/space" className="together-empty">Add the day you got together to start your counter.</Link>
        )}
      </section>

      <InstallGuide compact />
    </main>
  );
}
