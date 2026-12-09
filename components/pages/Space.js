'use client';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { usePanda } from '../PandaProvider';
import { Sheet, Field, Icon, Empty, Confirm, Segmented, Toggle } from '../ui';
import { uuid } from '../../lib/client/supabase';
import { nowIn, dayNumber, nextYearly, isDateStr, prettyDate, ordinal, daysBetween } from '../../lib/dates';
import { TIMEZONES } from '../../lib/device-settings';

const NOTE_COLORS = ['pink', 'blue', 'cream', 'mint', 'lilac'];

async function compressImage(file, max = 1600) {
  const bmp = await createImageBitmap(file);
  const k = Math.min(1, max / Math.max(bmp.width, bmp.height));
  const c = document.createElement('canvas');
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
  c.getContext('2d').drawImage(bmp, 0, 0, c.width, c.height);
  return await new Promise(r => c.toBlob(r, 'image/jpeg', 0.82));
}

function useTable(db, table, order) {
  const [rows, setRows] = useState([]);
  const [ready, setReady] = useState(false);
  const load = useCallback(async () => {
    const { data, error } = await db.from(table).select('*').order(order.col, { ascending: order.asc });
    if (!error) setRows(data || []);
    setReady(true);
  }, [db, table, order.col, order.asc]);
  useEffect(() => { load(); }, [load]);
  return [rows, load, ready];
}

export default function SpacePage() {
  const p = usePanda();
  const tz = p.couple?.timezone || 'Asia/Dhaka';
  const { date: today } = nowIn(tz, new Date(p.now));
  const [specials, reloadSpecials] = useTable(p.db, 'special_dates', { col: 'date', asc: true });
  const [countdowns, reloadCountdowns] = useTable(p.db, 'countdowns', { col: 'target', asc: true });
  const [memories, reloadMemories] = useTable(p.db, 'memories', { col: 'happened_on', asc: false });
  const [notes, reloadNotes] = useTable(p.db, 'notes', { col: 'updated_at', asc: false });
  const [photoUrls, setPhotoUrls] = useState({});
  const [sheet, setSheet] = useState(null);       // {type, row?}
  const [confirmDel, setConfirmDel] = useState(null);

  const c = p.couple || {};
  const start = isDateStr(c.relationship_start) ? c.relationship_start : null;
  const annivBase = isDateStr(c.anniversary) ? c.anniversary : start;
  const anniv = annivBase && nextYearly(annivBase, today);
  const pinkName = p.ownerName('PANDA_01'), blueName = p.ownerName('PANDA_02');

  useEffect(() => {
    const paths = memories.map(m => m.photo_path).filter(Boolean).filter(x => !photoUrls[x]);
    if (!paths.length) return;
    p.db.storage.from('our-space').createSignedUrls(paths, 3600).then(({ data }) => {
      if (data) setPhotoUrls(u => ({ ...u, ...Object.fromEntries(data.filter(d => d.signedUrl).map(d => [d.path, d.signedUrl])) }));
    });
  }, [memories, p.db, photoUrls]);

  const upcoming = useMemo(() => {
    const items = [];
    if (anniv) items.push({ key: 'anniv', emoji: '💞', title: anniv.years > 0 ? `${ordinal(anniv.years)} anniversary` : 'Anniversary', date: anniv.date, days: anniv.days });
    [['PANDA_01', c.pink_birthday, pinkName], ['PANDA_02', c.blue_birthday, blueName]].forEach(([id, d, n]) => {
      if (isDateStr(d)) { const nx = nextYearly(d, today); items.push({ key: id, emoji: '🎂', title: `${n}’s birthday`, date: nx.date, days: nx.days }); }
    });
    specials.forEach(s => {
      const nx = s.yearly ? nextYearly(s.date, today) : (s.date >= today ? { date: s.date, days: daysBetween(today, s.date) } : null);
      if (nx) items.push({ key: s.id, emoji: s.emoji || '✨', title: s.title, date: nx.date, days: nx.days, row: s, kind: 'special' });
    });
    return items.sort((a, b) => a.days - b.days);
  }, [anniv, c.pink_birthday, c.blue_birthday, specials, today, pinkName, blueName]);

  async function remove(kind, row) {
    const table = { special: 'special_dates', countdown: 'countdowns', memory: 'memories', note: 'notes' }[kind];
    const { error } = await p.db.from(table).delete().eq('id', row.id);
    if (error) return p.toast('Could not delete. Only the person who wrote a private note can delete it.', 'warn');
    if (kind === 'memory' && row.photo_path) await p.db.storage.from('our-space').remove([row.photo_path]);
    ({ special: reloadSpecials, countdown: reloadCountdowns, memory: reloadMemories, note: reloadNotes })[kind]();
    p.toast('Deleted.');
  }
  async function toggleFavorite(m) {
    const { error } = await p.db.from('memories').update({ favorite: !m.favorite }).eq('id', m.id);
    if (!error) reloadMemories();
  }

  const favPhotos = memories.filter(m => m.photo_path && m.favorite);

  return (
    <main className="page space">
      <header className="space-hero">
        {start ? <>
          <p className="greet">Together since {prettyDate(start)}</p>
          <h1 className="space-num">{dayNumber(start, today).toLocaleString()} days</h1>
          {anniv && <p className="muted">{anniv.days === 0 ? `Happy ${ordinal(anniv.years)} anniversary, you two.` : `${anniv.days} ${anniv.days === 1 ? 'day' : 'days'} until your ${anniv.years ? ordinal(anniv.years) + ' ' : ''}anniversary on ${prettyDate(anniv.date, { day: 'numeric', month: 'long' })}.`}</p>}
        </> : <>
          <h1 className="title">Our space</h1>
          <p className="muted">Start with the day you got together. Everything here is private to the two of you.</p>
        </>}
        <button className="btn ghost small" onClick={() => setSheet({ type: 'dates' })}><Icon.calendar size={16} /> {start ? 'Edit our dates' : 'Add our dates'}</button>
      </header>

      <section className="block">
        <div className="block-head"><h2 className="section-title">Coming up</h2><button className="icon-btn" aria-label="Add a special date" onClick={() => setSheet({ type: 'special' })}><Icon.plus size={20} /></button></div>
        {upcoming.length === 0 ? <Empty title="No dates yet">Add birthdays, your anniversary or any day that matters.</Empty> : (
          <ul className="date-list">
            {upcoming.map(u => (
              <li key={u.key}>
                <span className="date-emoji" aria-hidden>{u.emoji}</span>
                <span className="date-text"><strong>{u.title}</strong><small>{prettyDate(u.date, { weekday: 'short', day: 'numeric', month: 'short' })}</small></span>
                <span className={`date-days ${u.days === 0 ? 'today' : ''}`}>{u.days === 0 ? 'Today' : u.days === 1 ? 'Tomorrow' : `${u.days} days`}</span>
                {u.kind === 'special' && <button className="icon-btn" aria-label={`Delete ${u.title}`} onClick={() => setConfirmDel({ kind: 'special', row: u.row })}><Icon.trash size={16} /></button>}
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="block">
        <div className="block-head"><h2 className="section-title">Countdowns</h2><button className="icon-btn" aria-label="Add a countdown" onClick={() => setSheet({ type: 'countdown' })}><Icon.plus size={20} /></button></div>
        {countdowns.length === 0 ? <Empty title="Waiting for something?">Count down to the next time you meet, a trip or a call.</Empty> : (
          <div className="countdowns">
            {countdowns.map(cd => {
              const ms = new Date(cd.target) - p.now; const d = Math.floor(ms / 864e5), h = Math.floor((ms % 864e5) / 36e5);
              return (
                <div key={cd.id} className="countdown">
                  <span className="countdown-emoji" aria-hidden>{cd.emoji || '⏳'}</span>
                  <strong>{ms <= 0 ? 'It’s time' : d > 0 ? `${d}d ${h}h` : `${h}h ${Math.max(0, Math.floor((ms % 36e5) / 6e4))}m`}</strong>
                  <span>{cd.title}</span>
                  <button className="icon-btn" aria-label={`Delete ${cd.title}`} onClick={() => setConfirmDel({ kind: 'countdown', row: cd })}><Icon.close size={16} /></button>
                </div>
              );
            })}
          </div>
        )}
      </section>

      {favPhotos.length > 0 && (
        <section className="block">
          <h2 className="section-title">Favorite pictures</h2>
          <div className="photo-strip">{favPhotos.map(m => photoUrls[m.photo_path] && <img key={m.id} src={photoUrls[m.photo_path]} alt={m.title} loading="lazy" />)}</div>
        </section>
      )}

      <section className="block">
        <div className="block-head"><h2 className="section-title">Memories</h2><button className="icon-btn" aria-label="Add a memory" onClick={() => setSheet({ type: 'memory' })}><Icon.plus size={20} /></button></div>
        {memories.length === 0 ? <Empty icon={<Icon.photo />} title="Your first memory">Save a moment with a photo, a date and a few words.</Empty> : (
          <ol className="timeline">
            {memories.map(m => (
              <li key={m.id} className="memory">
                {m.photo_path && photoUrls[m.photo_path] && <img src={photoUrls[m.photo_path]} alt="" loading="lazy" />}
                <div className="memory-body">
                  <small>{m.happened_on ? prettyDate(m.happened_on) : 'Some day'}</small>
                  <h3>{m.title}</h3>
                  {m.body && <p>{m.body}</p>}
                  <div className="memory-actions">
                    <button className={`fav ${m.favorite ? 'on' : ''}`} aria-pressed={m.favorite} aria-label="Favorite" onClick={() => toggleFavorite(m)}><Icon.star size={16} /></button>
                    <button className="icon-btn" aria-label="Delete memory" onClick={() => setConfirmDel({ kind: 'memory', row: m })}><Icon.trash size={16} /></button>
                  </div>
                </div>
              </li>
            ))}
          </ol>
        )}
      </section>

      <section className="block">
        <div className="block-head"><h2 className="section-title">Notes</h2><button className="icon-btn" aria-label="Write a note" onClick={() => setSheet({ type: 'note' })}><Icon.plus size={20} /></button></div>
        {notes.length === 0 ? <Empty icon={<Icon.note />} title="Leave a note">Shared notes are for both of you. “Only me” notes stay yours.</Empty> : (
          <div className="notes">
            {notes.map(n => (
              <button key={n.id} className={`note note-${n.color}`} onClick={() => setSheet({ type: 'note', row: n })}>
                <p>{n.body}</p>
                <small>{n.visibility === 'me' ? <><Icon.lock size={12} /> Only me</> : n.created_by === p.uid ? 'You' : p.ownerName(p.partnerDevice)}</small>
              </button>
            ))}
          </div>
        )}
      </section>

      <DatesSheet open={sheet?.type === 'dates'} onClose={() => setSheet(null)} couple={c} pinkName={pinkName} blueName={blueName} />
      <SimpleSheet open={sheet?.type === 'special'} onClose={() => setSheet(null)} kind="special" onSaved={reloadSpecials} />
      <SimpleSheet open={sheet?.type === 'countdown'} onClose={() => setSheet(null)} kind="countdown" onSaved={reloadCountdowns} />
      <MemorySheet open={sheet?.type === 'memory'} onClose={() => setSheet(null)} onSaved={reloadMemories} />
      <NoteSheet open={sheet?.type === 'note'} row={sheet?.row} onClose={() => setSheet(null)} onSaved={reloadNotes} onDelete={row => setConfirmDel({ kind: 'note', row })} />
      <Confirm open={!!confirmDel} onClose={() => setConfirmDel(null)} danger confirm="Delete" title="Delete this?"
        body="It will be gone for both of you. This can’t be undone." onConfirm={() => remove(confirmDel.kind, confirmDel.row)} />
    </main>
  );
}

function DatesSheet({ open, onClose, couple, pinkName, blueName }) {
  const p = usePanda();
  const [f, setF] = useState({});
  const [busy, setBusy] = useState(false);
  useEffect(() => { if (open) setF({ relationship_start: couple.relationship_start || '', anniversary: couple.anniversary || '', pink_birthday: couple.pink_birthday || '', blue_birthday: couple.blue_birthday || '', timezone: couple.timezone || 'Asia/Dhaka' }); }, [open, couple]);
  const set = k => e => setF(v => ({ ...v, [k]: e.target.value }));
  async function save() {
    setBusy(true);
    try {
      const patch = Object.fromEntries(Object.entries(f).map(([k, v]) => [k, v === '' ? null : v]));
      await p.saveCouple(patch); p.toast('Dates saved. Your Pandas will pick them up within a minute.'); onClose();
    } catch (e) { p.toast(e.message, 'warn'); } finally { setBusy(false); }
  }
  return (
    <Sheet open={open} onClose={onClose} title="Our dates" footer={<button className="btn primary block" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save dates'}</button>}>
      <Field label="The day you got together" hint="Day 1 of your counter."><input type="date" value={f.relationship_start || ''} onChange={set('relationship_start')} /></Field>
      <Field label="Anniversary" hint="Leave empty to use the day you got together."><input type="date" value={f.anniversary || ''} onChange={set('anniversary')} /></Field>
      <Field label={`${pinkName}’s birthday`}><input type="date" value={f.pink_birthday || ''} onChange={set('pink_birthday')} /></Field>
      <Field label={`${blueName}’s birthday`}><input type="date" value={f.blue_birthday || ''} onChange={set('blue_birthday')} /></Field>
      <Field label="Time zone for reminders"><select value={f.timezone} onChange={set('timezone')}>{TIMEZONES.map(([z]) => <option key={z}>{z}</option>)}</select></Field>
    </Sheet>
  );
}

function SimpleSheet({ open, onClose, kind, onSaved }) {
  const p = usePanda();
  const [title, setTitle] = useState(''), [date, setDate] = useState(''), [time, setTime] = useState(''), [emoji, setEmoji] = useState(''), [yearly, setYearly] = useState(true);
  useEffect(() => { if (open) { setTitle(''); setDate(''); setTime(''); setEmoji(''); setYearly(true); } }, [open]);
  const isCountdown = kind === 'countdown';
  async function save() {
    if (!title.trim() || !date) return p.toast('Add a name and a date.', 'warn');
    const row = isCountdown ? { title: title.trim(), target: new Date(`${date}T${time || '00:00'}`).toISOString(), emoji: emoji || null }
      : { title: title.trim(), date, yearly, emoji: emoji || null };
    const { error } = await p.db.from(isCountdown ? 'countdowns' : 'special_dates').insert(row);
    if (error) return p.toast('Could not save. Check the fields and try again.', 'warn');
    onSaved(); onClose();
  }
  return (
    <Sheet open={open} onClose={onClose} title={isCountdown ? 'New countdown' : 'New special date'} footer={<button className="btn primary block" onClick={save}>Save</button>}>
      <Field label="Name"><input value={title} maxLength={60} onChange={e => setTitle(e.target.value)} placeholder={isCountdown ? 'Next time we meet' : 'First date'} /></Field>
      <div className="field-row">
        <Field label="Date"><input type="date" value={date} onChange={e => setDate(e.target.value)} /></Field>
        {isCountdown && <Field label="Time"><input type="time" value={time} onChange={e => setTime(e.target.value)} /></Field>}
        <Field label="Emoji"><input value={emoji} maxLength={4} onChange={e => setEmoji(e.target.value)} placeholder={isCountdown ? '✈️' : '✨'} className="emoji-input" /></Field>
      </div>
      {!isCountdown && <Toggle label="Every year" hint="Remind you on this day each year." checked={yearly} onChange={setYearly} />}
    </Sheet>
  );
}

function MemorySheet({ open, onClose, onSaved }) {
  const p = usePanda();
  const [title, setTitle] = useState(''), [day, setDay] = useState(''), [body, setBody] = useState(''), [file, setFile] = useState(null), [busy, setBusy] = useState(false);
  useEffect(() => { if (open) { setTitle(''); setDay(''); setBody(''); setFile(null); } }, [open]);
  async function save() {
    if (!title.trim()) return p.toast('Give the memory a title.', 'warn');
    setBusy(true);
    try {
      let photo_path = null;
      if (file) {
        const blob = await compressImage(file);
        photo_path = `${p.uid}/${uuid()}.jpg`;
        const { error } = await p.db.storage.from('our-space').upload(photo_path, blob, { contentType: 'image/jpeg' });
        if (error) throw Error('The photo could not be uploaded.');
      }
      const { error } = await p.db.from('memories').insert({ title: title.trim(), body: body.trim() || null, happened_on: day || null, photo_path, favorite: !!file });
      if (error) throw Error('Could not save the memory.');
      onSaved(); onClose();
    } catch (e) { p.toast(e.message, 'warn'); } finally { setBusy(false); }
  }
  return (
    <Sheet open={open} onClose={onClose} title="New memory" footer={<button className="btn primary block" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save memory'}</button>}>
      <Field label="Title"><input value={title} maxLength={80} onChange={e => setTitle(e.target.value)} placeholder="Rainy walk by the lake" /></Field>
      <Field label="When"><input type="date" value={day} onChange={e => setDay(e.target.value)} /></Field>
      <Field label="A few words"><textarea rows={3} maxLength={2000} value={body} onChange={e => setBody(e.target.value)} /></Field>
      <Field label="Photo" hint="Resized on your phone before upload. Private to you two."><input type="file" accept="image/*" onChange={e => setFile(e.target.files?.[0] || null)} /></Field>
    </Sheet>
  );
}

function NoteSheet({ open, row, onClose, onSaved, onDelete }) {
  const p = usePanda();
  const [body, setBody] = useState(''), [vis, setVis] = useState('shared'), [color, setColor] = useState('pink');
  useEffect(() => { if (open) { setBody(row?.body || ''); setVis(row?.visibility || 'shared'); setColor(row?.color || (p.color === 'blue' ? 'blue' : 'pink')); } }, [open, row, p.color]);
  const mine = !row || row.created_by === p.uid;
  async function save() {
    if (!body.trim()) return p.toast('Write something first.', 'warn');
    const data = { body: body.trim(), color, ...(mine ? { visibility: vis } : {}) };
    const { error } = row ? await p.db.from('notes').update(data).eq('id', row.id) : await p.db.from('notes').insert(data);
    if (error) return p.toast('Could not save the note.', 'warn');
    onSaved(); onClose();
  }
  return (
    <Sheet open={open} onClose={onClose} title={row ? 'Note' : 'New note'}
      footer={<>{row && mine && <button className="btn ghost" onClick={() => { onClose(); onDelete(row); }}>Delete</button>}<button className="btn primary" onClick={save}>Save note</button></>}>
      <Field label="Note"><textarea rows={5} maxLength={2000} value={body} onChange={e => setBody(e.target.value)} /></Field>
      {mine && <Segmented label="Who can see it" value={vis} onChange={setVis} options={[{ id: 'shared', label: 'Both of us' }, { id: 'me', label: 'Only me' }]} />}
      <div className="swatches" role="radiogroup" aria-label="Note colour">
        {NOTE_COLORS.map(c => <button key={c} role="radio" aria-checked={color === c} aria-label={c} className={`swatch note-${c} ${color === c ? 'on' : ''}`} onClick={() => setColor(c)} />)}
      </div>
    </Sheet>
  );
}
