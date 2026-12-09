'use client';
import { Fragment, useEffect, useMemo, useRef, useState } from 'react';
import { usePanda } from '../PandaProvider';
import LcdFace, { PandaHead } from '../LcdFace';
import { Icon, Confirm, Segmented, Sheet, Empty, relTime, timeOf } from '../ui';
import { EXPRESSIONS, expression, payloadLabel, payloadProto, normalizeText, TEXT_MAX, validPayload } from '../../lib/expressions';

function dayLabel(iso) {
  const d = new Date(iso), t = new Date(), y = new Date(Date.now() - 864e5);
  if (d.toDateString() === t.toDateString()) return 'Today';
  if (d.toDateString() === y.toDateString()) return 'Yesterday';
  return d.toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' });
}

function Status({ m, partnerName }) {
  if (m.delivery_mode !== 'queued') return <span className="tick" title="Saved. This older message has no delivery receipt."><Icon.check size={14} /> Saved</span>;
  if (m.read_at) return <span className="tick seen" title={`Seen ${new Date(m.read_at).toLocaleString()}`}><Icon.checks size={15} /> Seen</span>;
  if (m.delivered_at) return <span className="tick" title={`On ${partnerName}’s Panda since ${timeOf(m.delivered_at)}`}><Icon.checks size={15} /> Delivered</span>;
  return <span className="tick waiting" title="Waiting for the Panda to come online"><Icon.check size={14} /> Sent</span>;
}

function Bubble({ m, mine, fav, onFav, cheek, heart, partnerName }) {
  const isText = m.payload.startsWith('TEXT:');
  const e = expression(m.payload);
  return (
    <article className={`bubble ${mine ? 'out' : 'in'} ${isText ? 'text' : 'expr'}`}>
      {!isText && <LcdFace code={m.payload} cheek={cheek} heart={heart} animated={false} title={e?.label} className="bubble-lcd" />}
      <div className="bubble-body">
        <p>{payloadLabel(m.payload)}</p>
        <div className="bubble-meta">
          <time dateTime={m.created_at}>{timeOf(m.created_at)}</time>
          {mine ? <Status m={m} partnerName={partnerName} /> : (m.delivery_mode === 'queued' && !m.read_at && <span className="tick waiting">On your Panda</span>)}
        </div>
      </div>
      <button className={`fav ${fav ? 'on' : ''}`} onClick={onFav} aria-pressed={fav} aria-label={fav ? 'Remove from favorites' : 'Add to favorites'}><Icon.star size={16} /></button>
    </article>
  );
}

export default function MessagesPage() {
  const p = usePanda();
  const [filter, setFilter] = useState('all');
  const [text, setText] = useState('');
  const [tray, setTray] = useState(false);
  const [confirmClear, setConfirmClear] = useState(false);
  const endRef = useRef();
  const mine = p.myDevice, theirs = p.partnerDevice;
  const partnerName = p.ownerName(theirs);
  const partnerProto = p.status[theirs]?.protocol || 5;
  const cheekFor = id => (id === 'PANDA_01' ? ['#F4A6C3', '#F25A8C'] : ['#8FC2FF', '#3F83D4']);

  const list = useMemo(() => {
    const rows = [...p.messages].reverse();
    return filter === 'favorites' ? rows.filter(m => p.favorites.has(m.id)) : rows;
  }, [p.messages, p.favorites, filter]);
  const unreadIds = p.messages.filter(m => m.recipient_device === mine && m.delivery_mode === 'queued' && !m.read_at).map(m => m.id);
  const waiting = p.messages.filter(m => m.sender_device === mine && m.delivery_mode === 'queued' && !m.delivered_at).length;
  const pending = p.outbox.filter(o => !p.messages.some(m => m.id === o.id));
  const theirOnline = p.online(theirs);

  useEffect(() => { endRef.current?.scrollIntoView({ block: 'end' }); }, [list.length, pending.length]);

  const clean = normalizeText(text);
  const ascii = /^[ -~]*$/.test(clean);
  const canSend = clean.length > 0 && clean.length <= TEXT_MAX && ascii;
  async function submit(e) {
    e.preventDefault();
    if (!canSend) return;
    const payload = 'TEXT:' + clean;
    if (!validPayload(payload)) return;
    setText('');
    await p.send(payload);
  }

  let lastDay = '';
  return (
    <main className="page messages">
      <header className="chat-head">
        <PandaHead code={theirOnline ? 'idle' : 'sleep'} color={p.partnerColor} size={44} animated={false} online={theirOnline} />
        <div className="chat-who">
          <h1>{partnerName}</h1>
          <p className={`presence ${theirOnline ? 'on' : 'off'}`}><span className="dot" aria-hidden />
            {theirOnline ? 'Panda online' : `Panda offline${p.status[theirs]?.last_seen ? `, seen ${relTime(p.status[theirs].last_seen, p.now)}` : ''}`}
            {waiting > 0 && <>, {waiting} waiting</>}
          </p>
        </div>
        <button className="icon-btn" onClick={() => setConfirmClear(true)} aria-label="Clear chat history"><Icon.trash size={20} /></button>
      </header>

      <div className="chat-tools">
        <Segmented label="Show" value={filter} onChange={setFilter} options={[{ id: 'all', label: 'All' }, { id: 'favorites', label: 'Favorites' }]} />
        {unreadIds.length > 0 && <button className="btn small ghost" onClick={() => p.markRead(unreadIds)}>Mark {unreadIds.length} as seen</button>}
      </div>
      {!theirOnline && waiting > 0 && (
        <p className="notice-line"><Icon.clock size={16} /> {waiting === 1 ? 'One message is' : `${waiting} messages are`} saved and will appear when {partnerName}’s Panda reconnects.</p>
      )}

      <div className="chat-list" aria-live="polite">
        {list.length === 0 && pending.length === 0 && (
          filter === 'favorites'
            ? <Empty icon={<Icon.star />} title="No favorites yet">Tap the star on any message to keep it here.</Empty>
            : <Empty icon={<Icon.chat />} title="Say hello">Send a little something below, or tap your Panda.</Empty>
        )}
        {list.map(m => {
          const day = dayLabel(m.created_at); const head = day !== lastDay; lastDay = day;
          const [cheek, heart] = cheekFor(m.sender_device);
          return (
            <Fragment key={m.id}>
              {head && <p className="day-sep">{day}</p>}
              <Bubble m={m} mine={m.sender_device === mine} fav={p.favorites.has(m.id)} onFav={() => p.toggleFavorite(m.id)} cheek={cheek} heart={heart} partnerName={partnerName} />
            </Fragment>
          );
        })}
        {filter === 'all' && pending.map(o => (
          <article key={o.id} className={`bubble out pending ${o.state}`}>
            <div className="bubble-body">
              <p>{payloadLabel(o.payload)}</p>
              <div className="bubble-meta">
                {o.state === 'sending' ? <span className="tick waiting"><Icon.clock size={14} /> Sending…</span> : (
                  <>
                    <span className="tick failed"><Icon.alert size={14} /> Not sent{o.error ? `: ${o.error}` : ''}</span>
                    <button className="link-btn" onClick={() => p.retry(o.id)}><Icon.retry size={14} /> Retry</button>
                    <button className="link-btn" onClick={() => p.discard(o.id)}>Discard</button>
                  </>
                )}
              </div>
            </div>
          </article>
        ))}
        <div ref={endRef} className="chat-end" />
      </div>

      <form className="composer" onSubmit={submit}>
        <button type="button" className="icon-btn tray-btn" onClick={() => setTray(true)} aria-label="Choose an expression"><Icon.face size={22} /></button>
        <div className="composer-field">
          <input value={text} onChange={e => setText(e.target.value.slice(0, TEXT_MAX + 20))} placeholder={`Message ${partnerName}’s Panda`} aria-label="Message" enterKeyHint="send" />
          {text && <span className={`counter ${!ascii || clean.length > TEXT_MAX ? 'bad' : ''}`}>{!ascii ? 'English letters only' : `${clean.length}/${TEXT_MAX}`}</span>}
        </div>
        <button className="send-btn" disabled={!canSend} aria-label="Send"><Icon.send size={20} /></button>
      </form>

      <Sheet open={tray} onClose={() => setTray(false)} title={`Send to ${partnerName}`}>
        <div className="tray-grid">
          {EXPRESSIONS.map(e => {
            const locked = payloadProto(e.code) > partnerProto;
            return (
              <button key={e.code} className="tray-item" disabled={locked} onClick={() => { setTray(false); p.send(e.code); }}>
                <span aria-hidden>{e.emoji}</span>{e.label}
              </button>
            );
          })}
        </div>
        {partnerProto < 6 && <p className="muted small">Greyed-out expressions appear after {partnerName}’s Panda gets the v6 firmware.</p>}
      </Sheet>
      <Confirm open={confirmClear} onClose={() => setConfirmClear(false)} danger confirm="Clear chat"
        title="Clear chat history?" onConfirm={p.clearHistory}
        body={`Messages disappear from your app only. ${partnerName}’s history, the Pandas and favorites in the database stay as they are.`} />
    </main>
  );
}
