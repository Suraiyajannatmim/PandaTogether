'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect, useState } from 'react';
import { usePanda } from './PandaProvider';
import { PandaHead } from './LcdFace';
import { Icon } from './ui';

const TABS = [
  { href: '/', label: 'Home', icon: Icon.home },
  { href: '/messages', label: 'Messages', icon: Icon.chat },
  { href: '/expressions', label: 'Expressions', icon: Icon.face },
  { href: '/space', label: 'Our space', icon: Icon.heartHome },
  { href: '/settings', label: 'Settings', icon: Icon.gear },
];

function Splash({ leaving }) {
  return (
    <div className={`splash ${leaving ? 'leaving' : ''}`} aria-hidden={leaving}>
      <div className="splash-pandas">
        <PandaHead code="idle" color="pink" size={96} />
        <PandaHead code="idle" color="blue" size={96} />
      </div>
      <p className="splash-word">PandaTogether</p>
    </div>
  );
}

function Login() {
  const { db } = usePanda();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  async function submit(e) {
    e.preventDefault(); setBusy(true); setError('');
    try {
      const { error } = await db.auth.signInWithPassword({ email: email.trim(), password });
      if (error) setError('That email and password don’t match. Check both and try again.');
    } catch { setError('No connection. Check your internet and try again.'); }
    finally { setBusy(false); }
  }
  return (
    <main className="login">
      <div className="login-pandas">
        <PandaHead code="LOVE" color="pink" size={112} />
        <PandaHead code="HAPPY" color="blue" size={112} />
      </div>
      <h1>Two Pandas,<br />one little line between you.</h1>
      <form onSubmit={submit} className="login-form">
        <label className="field"><span className="field-label">Email</span>
          <input type="email" autoComplete="username" inputMode="email" required value={email} onChange={e => setEmail(e.target.value)} /></label>
        <label className="field"><span className="field-label">Password</span>
          <input type="password" autoComplete="current-password" required value={password} onChange={e => setPassword(e.target.value)} /></label>
        {error && <p className="form-error" role="alert">{error}</p>}
        <button className="btn primary block" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
        <p className="muted small center">Private app for Mim and Ashraful. You’ll stay signed in on this device.</p>
      </form>
    </main>
  );
}

export default function Shell({ children }) {
  const p = usePanda();
  const path = usePathname();
  const [splash, setSplash] = useState(true);
  const [leaving, setLeaving] = useState(false);
  const booting = !p.db ? false : !p.ready || (p.session && !p.loaded);

  useEffect(() => {
    if (booting) return;
    const t1 = setTimeout(() => setLeaving(true), 450), t2 = setTimeout(() => setSplash(false), 900);
    return () => { clearTimeout(t1); clearTimeout(t2); };
  }, [booting]);
  useEffect(() => {
    if ('serviceWorker' in navigator && location.protocol === 'https:') navigator.serviceWorker.register('/sw.js').catch(() => {});
  }, []);

  const unread = p.messages.filter(m => m.recipient_device === p.myDevice && m.delivery_mode === 'queued' && !m.read_at).length;

  let content;
  if (!p.db) content = <main className="page"><div className="card"><h2>Almost there</h2><p className="muted">Add the Supabase URL and publishable key to the environment to turn on sign-in.</p></div></main>;
  else if (!p.session && p.ready) content = <Login />;
  else if (p.session && p.loaded && !p.me) content = (
    <main className="page"><div className="card"><h2>This account isn’t linked to a Panda</h2>
      <p className="muted">Only Mim’s and Ashraful’s accounts can use this app. Sign out and use your own account.</p>
      <button className="btn ghost" onClick={p.signOut}>Sign out</button></div></main>);
  else if (p.me) content = (
    <>
      <div className="app-body">{children}</div>
      <nav className="tabbar" aria-label="Main">
        {TABS.map(t => {
          const active = t.href === '/' ? path === '/' : path?.startsWith(t.href);
          return (
            <Link key={t.href} href={t.href} className={`tab ${active ? 'active' : ''}`} aria-current={active ? 'page' : undefined}>
              <span className="tab-icon"><t.icon size={23} />{t.href === '/messages' && unread > 0 && <span className="badge" aria-label={`${unread} unread`}>{unread > 9 ? '9+' : unread}</span>}</span>
              <span className="tab-label">{t.label}</span>
            </Link>
          );
        })}
      </nav>
    </>
  );

  return (
    <>
      {content}
      {p.toastMsg && <div key={p.toastMsg.key} className={`toast tone-${p.toastMsg.tone}`} role="status">{p.toastMsg.text}</div>}
      {splash && <Splash leaving={leaving} />}
    </>
  );
}
