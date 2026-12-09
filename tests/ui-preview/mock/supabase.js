// In-memory stand-in for @supabase/supabase-js used only for UI previews.
const now = Date.now(), min = 6e4, h = 36e5, d = 864e5;
const iso = t => new Date(t).toISOString();
const as = new URLSearchParams(location.search).get('as') || 'mim';
const U = { mim: '11111111-1111-4111-8111-111111111111', ash: '22222222-2222-4222-8222-222222222222' };
const photo = (a, b) => 'data:image/svg+xml;utf8,' + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="600" height="400"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect width="600" height="400" fill="url(#g)"/><circle cx="430" cy="120" r="60" fill="#fff8" /><path d="M0 330 Q150 250 300 320 T600 300 V400 H0Z" fill="#fff6"/></svg>`);
const m = (id, from, to, payload, ago, extra = {}) => ({ id: `0000000${id}-0000-4000-8000-000000000000`.slice(-36), sender_device: from, recipient_device: to, payload, created_at: iso(now - ago), delivered_at: iso(now - ago + min), read_at: iso(now - ago + 5 * min), delivery_mode: 'queued', ...extra });
const P1 = 'PANDA_01', P2 = 'PANDA_02';
export const store = {
  profiles: [
    { id: U.mim, display_name: 'Mim', device_id: P1, theme: 'system', notify: {}, history_cleared_at: null },
    { id: U.ash, display_name: 'Ashraful', device_id: P2, theme: 'system', notify: {}, history_cleared_at: null },
  ],
  devices: [{ id: P1, name: 'Pink Panda', color: 'pink', queue_enabled: true }, { id: P2, name: 'Blue Panda', color: 'blue', queue_enabled: true }],
  device_status: [
    { device_id: P1, is_online: true, last_seen: iso(now - 20e3), firmware: '6.0.0', protocol: 6, rssi: -58, free_heap: 182000, uptime_s: 93000, outbox: 0, pending_acks: 0, mqtt_connected: true },
    { device_id: P2, is_online: true, last_seen: iso(now - 40e3), firmware: '6.0.0', protocol: 6, rssi: -67, free_heap: 176500, uptime_s: 41000, outbox: 0, pending_acks: 0, mqtt_connected: true },
  ],
  messages: [
    m(1, P1, P2, 'MORNING', 26 * h), m(2, P2, P1, 'TEXT:Morning! Have a great exam today, you got this', 25.5 * h), m(3, P1, P2, 'HUG', 25 * h),
    m(4, P2, P1, 'THINKING', 6 * h), m(5, P1, P2, 'TEXT:Dinner at 8? I booked our favourite place :)', 3 * h), m(6, P2, P1, 'LOVE', 2.8 * h),
    m(7, P1, P2, 'KISS', 50 * min, { read_at: null }), m(8, P2, P1, 'MISS', 12 * min, { delivered_at: iso(now - 11 * min), read_at: null }),
    m(9, P2, P1, 'WATER', 4 * min, { delivered_at: null, read_at: null }),
  ].reverse(),
  message_favorites: [{ message_id: '00000006-0000-4000-8000-000000000000'.slice(-36), user_id: U[as] }],
  device_settings: [{ device_id: P1, settings: { idle: 'rotate' }, rev: 3 }, { device_id: P2, settings: {}, rev: 1 }],
  couple_profile: [{ id: 1, relationship_start: '2023-02-14', anniversary: null, pink_birthday: '2003-12-24', blue_birthday: '2002-07-03', timezone: 'Asia/Dhaka', rev: 2 }],
  special_dates: [{ id: 's1', title: 'First date', date: '2023-01-28', yearly: true, emoji: '☕' }],
  countdowns: [{ id: 'c1', title: 'Next time we meet', target: iso(now + 4 * d + 5 * h), emoji: '✈️' }],
  memories: [
    { id: 'm1', title: 'Rainy walk by the lake', body: 'You held the umbrella the whole time and still got soaked.', happened_on: '2026-08-15', photo_path: 'a/p1.jpg', favorite: true },
    { id: 'm2', title: 'Our first panda', body: null, happened_on: '2026-12-01', photo_path: 'a/p2.jpg', favorite: true },
  ],
  notes: [
    { id: 'n1', body: 'Things to bring next visit: the blue scarf, chargers, your favourite tea.', visibility: 'shared', color: 'cream', created_by: U.ash, updated_at: iso(now - d) },
    { id: 'n2', body: 'Birthday surprise idea: midnight message to the Panda 🎂', visibility: 'me', color: 'pink', created_by: U[as], updated_at: iso(now - h) },
  ],
  scheduled_messages: [{ id: 'sc1', sender_device: as === 'mim' ? P1 : P2, payload: 'MORNING', kind: 'weekly', time_of_day: '07:30:00', weekdays: [1, 2, 3, 4, 5], enabled: true, created_at: iso(now) }],
};
const photos = { 'a/p1.jpg': photo('#9cc6f2', '#f6b8cf'), 'a/p2.jpg': photo('#ffd8a8', '#f6a6c8') };

class Query {
  constructor(t) { this.t = t; this.f = []; this.op = 'select'; this.one = 0; }
  select() { return this; } eq(c, v) { this.f.push(r => r[c] === v); return this; } is(c, v) { this.f.push(r => (r[c] ?? null) === v); return this; }
  in(c, a) { this.f.push(r => a.includes(r[c])); return this; } gt(c, v) { this.f.push(r => r[c] > v); return this; } lt(c, v) { this.f.push(r => r[c] < v); return this; }
  order(c, o = {}) { this.ord = [c, o.ascending !== false]; return this; } limit(n) { this.lim = n; return this; }
  maybeSingle() { this.one = 1; return this; } single() { this.one = 2; return this; }
  insert(row) { this.op = 'insert'; this.row = row; return this; } update(p) { this.op = 'update'; this.patch = p; return this; } delete() { this.op = 'delete'; return this; }
  then(ok, bad) { return Promise.resolve(this.run()).then(ok, bad); }
  run() {
    const rows = store[this.t] || (store[this.t] = []);
    if (this.op === 'insert') { const r = { id: crypto.randomUUID(), created_at: new Date().toISOString(), ...this.row }; rows.push(r); return { data: r, error: null }; }
    let hit = rows.filter(r => this.f.every(f => f(r)));
    if (this.op === 'update') { hit.forEach(r => Object.assign(r, this.patch)); return { data: hit[0] || null, error: null }; }
    if (this.op === 'delete') { store[this.t] = rows.filter(r => !hit.includes(r)); return { data: null, error: null }; }
    if (this.ord) { const [c, asc] = this.ord; hit = [...hit].sort((a, b) => (a[c] > b[c] ? 1 : -1) * (asc ? 1 : -1)); }
    if (this.lim) hit = hit.slice(0, this.lim);
    return { data: this.one ? hit[0] || null : hit, error: null };
  }
}
export function createClient() {
  const session = { access_token: 'preview', user: { id: U[as], email: as + '@example.com' } };
  const signedIn = !new URLSearchParams(location.search).has('login');
  return {
    auth: {
      getSession: async () => ({ data: { session: signedIn ? session : null } }),
      onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }),
      signInWithPassword: async () => ({ error: { message: 'x' } }), signOut: async () => ({}),
    },
    from: t => new Query(t),
    channel: () => ({ on() { return this; }, subscribe(cb) { cb && cb('SUBSCRIBED'); return this; } }),
    removeChannel() {},
    storage: { from: () => ({ createSignedUrls: async paths => ({ data: paths.map(p => ({ path: p, signedUrl: photos[p] })) }), upload: async () => ({}), remove: async () => ({}) }) },
  };
}
