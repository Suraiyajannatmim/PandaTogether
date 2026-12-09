'use client';
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { supabase, api, uuid } from '../lib/client/supabase';
import { DEVICES, partnerOf, isFresh } from '../lib/expressions';
import { DEFAULT_SETTINGS } from '../lib/device-settings';

const Ctx = createContext(null);
export const usePanda = () => useContext(Ctx);

const MSG_COLS = 'id,sender_device,recipient_device,payload,created_at,delivered_at,read_at,delivery_mode';
const OUTBOX_KEY = 'panda-outbox-v1';
const readOutbox = () => { try { return JSON.parse(localStorage.getItem(OUTBOX_KEY) || '[]'); } catch { return []; } };
const writeOutbox = list => { try { localStorage.setItem(OUTBOX_KEY, JSON.stringify(list.slice(-20))); } catch {} };

export function PandaProvider({ children }) {
  const db = useMemo(() => supabase(), []);
  const [session, setSession] = useState(null);
  const [ready, setReady] = useState(false);
  const [profiles, setProfiles] = useState([]);
  const [messages, setMessages] = useState([]);
  const [favorites, setFavorites] = useState(new Set());
  const [status, setStatus] = useState({});
  const [devices, setDevices] = useState({});
  const [settings, setSettings] = useState({});
  const [couple, setCouple] = useState(null);
  const [outbox, setOutbox] = useState([]);
  const [loaded, setLoaded] = useState(false);
  const [live, setLive] = useState(false);
  const [now, setNow] = useState(() => Date.now());
  const [toastMsg, setToastMsg] = useState(null);
  const [schemaV6, setSchemaV6] = useState(true);
  const toastTimer = useRef();

  const toast = useCallback((text, tone = 'info') => {
    clearTimeout(toastTimer.current);
    setToastMsg({ text, tone, key: Date.now() });
    toastTimer.current = setTimeout(() => setToastMsg(null), 3800);
  }, []);

  // ----- auth -----
  useEffect(() => {
    if (!db) { setReady(true); return; }
    let active = true;
    db.auth.getSession().then(({ data }) => { if (active) { setSession(data.session); setReady(true); } });
    const { data: { subscription } } = db.auth.onAuthStateChange((_e, s) => { setSession(s); setReady(true); });
    return () => { active = false; subscription.unsubscribe(); };
  }, [db]);
  const uid = session?.user?.id;
  const me = profiles.find(p => p.id === uid) || null;
  const myDevice = me?.device_id || null;
  const partnerDevice = myDevice ? partnerOf(myDevice) : null;
  const partner = profiles.find(p => p.device_id === partnerDevice) || null;

  // ----- data -----
  const loadMessages = useCallback(async (clearedAt) => {
    let q = db.from('messages').select(MSG_COLS).order('created_at', { ascending: false }).limit(200);
    if (clearedAt) q = q.gt('created_at', clearedAt);
    const { data, error } = await q;
    if (!error) setMessages(data || []);
  }, [db]);

  const refresh = useCallback(async () => {
    if (!db || !uid) return;
    const [{ data: ps }, { data: st }, { data: dv }] = await Promise.all([
      db.from('profiles').select('*'),
      db.from('device_status').select('*'),
      db.from('devices').select('id,name,color,queue_enabled'),
    ]);
    setProfiles(ps || []);
    setStatus(Object.fromEntries((st || []).map(s => [s.device_id, s])));
    setDevices(Object.fromEntries((dv || []).map(d => [d.id, d])));
    const mine = (ps || []).find(p => p.id === uid);
    await loadMessages(mine?.history_cleared_at);
    const [fav, ds, cp] = await Promise.all([
      db.from('message_favorites').select('message_id'),
      db.from('device_settings').select('*'),
      db.from('couple_profile').select('*').eq('id', 1).maybeSingle(),
    ]);
    setSchemaV6(!ds.error);
    if (!fav.error) setFavorites(new Set((fav.data || []).map(f => f.message_id)));
    if (!ds.error) setSettings(Object.fromEntries((ds.data || []).map(s => [s.device_id, { ...DEFAULT_SETTINGS, ...s.settings, rev: s.rev }])));
    if (!cp.error) setCouple(cp.data || null);
    setLoaded(true);
  }, [db, uid, loadMessages]);

  // Realtime first; polling only while realtime is down, and only when visible.
  useEffect(() => {
    if (!db || !uid) { setLoaded(false); setProfiles([]); setMessages([]); return; }
    setOutbox(readOutbox());
    refresh();
    let timer, pending;
    const soon = () => { clearTimeout(pending); pending = setTimeout(refresh, 250); };
    const channel = db.channel('panda-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'messages' }, soon)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'device_status' }, soon)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'device_settings' }, soon)
      .subscribe(s => setLive(s === 'SUBSCRIBED'));
    const onVisible = () => { if (document.visibilityState === 'visible') refresh(); };
    document.addEventListener('visibilitychange', onVisible);
    timer = setInterval(() => { if (document.visibilityState === 'visible') setNow(Date.now()); }, 30000);
    return () => { clearInterval(timer); clearTimeout(pending); document.removeEventListener('visibilitychange', onVisible); db.removeChannel(channel); };
  }, [db, uid, refresh]);
  useEffect(() => {
    if (live || !uid) return;
    const t = setInterval(() => { if (document.visibilityState === 'visible') refresh(); }, 30000);
    return () => clearInterval(t);
  }, [live, uid, refresh]);

  // ----- sending with an idempotent local outbox -----
  const updateOutbox = useCallback(fn => setOutbox(prev => { const next = fn(prev); writeOutbox(next); return next; }), []);
  const deliver = useCallback(async item => {
    updateOutbox(list => list.map(m => m.id === item.id ? { ...m, state: 'sending', error: null } : m));
    try {
      await api('/api/messages', { body: { payload: item.payload, id: item.id } });
      updateOutbox(list => list.filter(m => m.id !== item.id));
      refresh();
      return true;
    } catch (e) {
      const permanent = e.status === 400 || e.status === 403 || e.status === 409 || e.status === 422;
      if (permanent) { updateOutbox(list => list.filter(m => m.id !== item.id)); toast(e.message, 'warn'); }
      else updateOutbox(list => list.map(m => m.id === item.id ? { ...m, state: 'failed', error: navigator.onLine ? e.message : 'You are offline.' } : m));
      return false;
    }
  }, [updateOutbox, refresh, toast]);
  const send = useCallback(payload => {
    const item = { id: uuid(), payload, created_at: new Date().toISOString(), state: 'sending' };
    updateOutbox(list => [...list, item]);
    return deliver(item);
  }, [updateOutbox, deliver]);
  const retry = useCallback(id => { const item = outbox.find(m => m.id === id); if (item) deliver(item); }, [outbox, deliver]);
  const discard = useCallback(id => updateOutbox(list => list.filter(m => m.id !== id)), [updateOutbox]);
  useEffect(() => {
    const onOnline = () => readOutbox().filter(m => m.state === 'failed').forEach(deliver);
    window.addEventListener('online', onOnline);
    return () => window.removeEventListener('online', onOnline);
  }, [deliver]);
  // Messages that were "sending" when the app closed are retried with the same ID.
  useEffect(() => { if (uid) readOutbox().filter(m => m.state === 'sending').forEach(deliver); /* eslint-disable-next-line */ }, [uid]);

  // ----- other actions -----
  const toggleFavorite = useCallback(async id => {
    const on = !favorites.has(id);
    setFavorites(prev => { const n = new Set(prev); on ? n.add(id) : n.delete(id); return n; });
    const { error } = on ? await db.from('message_favorites').insert({ message_id: id, user_id: uid })
      : await db.from('message_favorites').delete().eq('message_id', id).eq('user_id', uid);
    if (error) { toast('Could not update favorites.', 'warn'); refresh(); }
  }, [db, uid, favorites, toast, refresh]);
  const markRead = useCallback(async ids => {
    if (!ids.length) return;
    try { await api('/api/messages', { method: 'PATCH', body: { action: 'read', ids } }); refresh(); }
    catch (e) { toast(e.message, 'warn'); }
  }, [refresh, toast]);
  const clearHistory = useCallback(async () => {
    const at = new Date().toISOString();
    const { error } = await db.from('profiles').update({ history_cleared_at: at }).eq('id', uid);
    if (error) return toast('Could not clear history.', 'warn');
    setMessages([]); toast('Chat cleared on this account.');
    refresh();
  }, [db, uid, toast, refresh]);
  const saveSettings = useCallback(async (deviceId, next) => {
    const res = await api('/api/settings', { body: { device_id: deviceId, settings: next } });
    setSettings(prev => ({ ...prev, [deviceId]: { ...DEFAULT_SETTINGS, ...res.settings, rev: res.rev } }));
    return res;
  }, []);
  const saveCouple = useCallback(async patch => {
    const { data, error } = await db.from('couple_profile').update(patch).eq('id', 1).select('*').maybeSingle();
    if (error) throw Error('Could not save. Check the date and try again.');
    setCouple(data);
    return data;
  }, [db]);
  const updateMe = useCallback(async patch => {
    const { error } = await db.from('profiles').update(patch).eq('id', uid);
    if (error) throw Error('Could not save your preference.');
    setProfiles(ps => ps.map(p => p.id === uid ? { ...p, ...patch } : p));
  }, [db, uid]);
  const signOut = useCallback(async () => { await db.auth.signOut(); setProfiles([]); setMessages([]); }, [db]);

  // ----- theme -----
  const theme = me?.theme || (typeof localStorage !== 'undefined' && localStorage.getItem('panda-theme')) || 'system';
  const color = myDevice ? DEVICES[myDevice].color : 'pink';
  useEffect(() => {
    const root = document.documentElement;
    root.dataset.accent = color;
    const apply = () => { root.dataset.mode = theme === 'system' ? (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light') : theme; };
    apply();
    try { localStorage.setItem('panda-theme', theme); } catch {}
    const mq = matchMedia('(prefers-color-scheme: dark)'); mq.addEventListener?.('change', apply);
    return () => mq.removeEventListener?.('change', apply);
  }, [theme, color]);

  const online = id => isFresh(status[id]?.last_seen, now);
  const deviceName = id => settings[id]?.name || DEVICES[id]?.defaultName || id;
  const ownerName = id => profiles.find(p => p.device_id === id)?.display_name || DEVICES[id]?.owner;

  const value = {
    db, session, ready, uid, me, partner, myDevice, partnerDevice, color, partnerColor: partnerDevice ? DEVICES[partnerDevice].color : 'blue',
    profiles, messages, favorites, status, devices, settings, couple, outbox, loaded, live, now, schemaV6,
    online, deviceName, ownerName, refresh, send, retry, discard, toggleFavorite, markRead, clearHistory,
    saveSettings, saveCouple, updateMe, signOut, toast, toastMsg, theme,
  };
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}
