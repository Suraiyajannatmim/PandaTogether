'use client';
import { useEffect, useRef } from 'react';

const I = ({ children, size = 24, ...p }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden {...p}>{children}</svg>
);
export const Icon = {
  home: p => <I {...p}><path d="M4 11.5 12 5l8 6.5" /><path d="M6.5 10v8.5a1.5 1.5 0 0 0 1.5 1.5h8a1.5 1.5 0 0 0 1.5-1.5V10" /><path d="M10 20v-4.5h4V20" /></I>,
  chat: p => <I {...p}><path d="M20 12.5c0 3.9-3.6 7-8 7-1.2 0-2.3-.2-3.3-.6L4 20l1.2-3.6A6.6 6.6 0 0 1 4 12.5c0-3.9 3.6-7 8-7s8 3.1 8 7Z" /></I>,
  face: p => <I {...p}><rect x="3.5" y="4" width="17" height="16" rx="5" /><path d="M9 10v1.5M15 10v1.5M9.5 15.5c1.4 1.2 3.6 1.2 5 0" /></I>,
  heartHome: p => <I {...p}><path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z" /></I>,
  gear: p => <I {...p}><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1Z" /></I>,
  send: p => <I {...p}><path d="M5 12 3.5 4.5 21 12 3.5 19.5 5 12Zm0 0h7" /></I>,
  star: p => <I {...p}><path d="m12 3.8 2.5 5.1 5.6.8-4 4 .9 5.5-5-2.6-5 2.6.9-5.5-4-4 5.6-.8L12 3.8Z" /></I>,
  check: p => <I {...p}><path d="m5 12.5 4 4L19 7" /></I>,
  checks: p => <I {...p}><path d="m2.5 12.5 4 4 9-9.5M11 16l1 .5 9.5-9.5" /></I>,
  clock: p => <I {...p}><circle cx="12" cy="12" r="8" /><path d="M12 8v4l2.5 1.5" /></I>,
  alert: p => <I {...p}><circle cx="12" cy="12" r="8.5" /><path d="M12 7.5v5M12 16v.1" /></I>,
  retry: p => <I {...p}><path d="M4 12a8 8 0 0 1 14-5.3L20 9M20 4v5h-5M20 12a8 8 0 0 1-14 5.3L4 15M4 20v-5h5" /></I>,
  plus: p => <I {...p}><path d="M12 5v14M5 12h14" /></I>,
  close: p => <I {...p}><path d="M6 6l12 12M18 6 6 18" /></I>,
  trash: p => <I {...p}><path d="M4 7h16M9 7V4.5h6V7M6.5 7l1 13h9l1-13" /></I>,
  wifi: p => <I {...p}><path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.5 16a5 5 0 0 1 7 0" /><circle cx="12" cy="19" r=".8" fill="currentColor" /></I>,
  bell: p => <I {...p}><path d="M6 16V11a6 6 0 1 1 12 0v5l1.5 2h-15L6 16ZM10 20.5a2 2 0 0 0 4 0" /></I>,
  photo: p => <I {...p}><rect x="3.5" y="5" width="17" height="14" rx="3" /><circle cx="9" cy="10" r="1.6" /><path d="m4 17 5-4.5 4 3.5 3-2.5 4 3.5" /></I>,
  calendar: p => <I {...p}><rect x="4" y="5.5" width="16" height="14.5" rx="3" /><path d="M4 10h16M8.5 3.5v4M15.5 3.5v4" /></I>,
  note: p => <I {...p}><path d="M6 4h9l4 4v12H6z" /><path d="M14.5 4v4.5H19M9 12.5h6M9 16h4" /></I>,
  lock: p => <I {...p}><rect x="5" y="10.5" width="14" height="10" rx="3" /><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5" /></I>,
  share: p => <I {...p}><path d="M12 15V4M8 7.5 12 3.5l4 4M6 11.5v7.5a1.5 1.5 0 0 0 1.5 1.5h9a1.5 1.5 0 0 0 1.5-1.5v-7.5" /></I>,
  sparkle: p => <I {...p}><path d="M12 3.5 13.8 10 20.5 12l-6.7 2L12 20.5 10.2 14 3.5 12l6.7-2L12 3.5Z" /></I>,
  logout: p => <I {...p}><path d="M14 4.5h3.5A1.5 1.5 0 0 1 19 6v12a1.5 1.5 0 0 1-1.5 1.5H14M10 16l-4-4 4-4M6 12h9" /></I>,
};

/** Bottom sheet with focus handling and Escape to close. */
export function Sheet({ open, onClose, title, children, footer }) {
  const ref = useRef();
  useEffect(() => {
    if (!open) return;
    const prev = document.activeElement;
    ref.current?.querySelector('input,textarea,select,button')?.focus();
    const onKey = e => { if (e.key === 'Escape') onClose(); };
    document.addEventListener('keydown', onKey);
    document.body.classList.add('sheet-open');
    return () => { document.removeEventListener('keydown', onKey); document.body.classList.remove('sheet-open'); prev?.focus?.(); };
  }, [open, onClose]);
  if (!open) return null;
  return (
    <div className="sheet-backdrop" onClick={onClose}>
      <div className="sheet" role="dialog" aria-modal="true" aria-label={title} ref={ref} onClick={e => e.stopPropagation()}>
        <div className="sheet-grip" aria-hidden />
        <div className="sheet-head"><h2>{title}</h2><button className="icon-btn" onClick={onClose} aria-label="Close"><Icon.close size={20} /></button></div>
        <div className="sheet-body">{children}</div>
        {footer && <div className="sheet-foot">{footer}</div>}
      </div>
    </div>
  );
}

export function Confirm({ open, title, body, confirm = 'Confirm', danger, onConfirm, onClose }) {
  return (
    <Sheet open={open} onClose={onClose} title={title}
      footer={<><button className="btn ghost" onClick={onClose}>Cancel</button><button className={`btn ${danger ? 'danger' : 'primary'}`} onClick={() => { onConfirm(); onClose(); }}>{confirm}</button></>}>
      <p className="muted">{body}</p>
    </Sheet>
  );
}

export function Toggle({ checked, onChange, label, hint, disabled }) {
  return (
    <label className={`row toggle-row ${disabled ? 'is-disabled' : ''}`}>
      <span className="row-text"><span>{label}</span>{hint && <small>{hint}</small>}</span>
      <input type="checkbox" role="switch" className="switch" checked={!!checked} disabled={disabled} onChange={e => onChange(e.target.checked)} />
    </label>
  );
}

export function Segmented({ value, options, onChange, label }) {
  return (
    <div className="segmented" role="radiogroup" aria-label={label}>
      {options.map(o => (
        <button key={o.id} role="radio" aria-checked={value === o.id} className={value === o.id ? 'on' : ''} onClick={() => onChange(o.id)}>{o.label}</button>
      ))}
    </div>
  );
}

export function Field({ label, hint, children }) {
  return <label className="field"><span className="field-label">{label}</span>{children}{hint && <small className="field-hint">{hint}</small>}</label>;
}

export function Empty({ icon, title, children, action }) {
  return <div className="empty">{icon && <div className="empty-icon">{icon}</div>}<p className="empty-title">{title}</p>{children && <p className="muted">{children}</p>}{action}</div>;
}

export function relTime(iso, now = Date.now()) {
  if (!iso) return 'never';
  const s = Math.round((now - new Date(iso).getTime()) / 1000);
  if (s < 45) return 'just now';
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  if (s < 86400) return `${Math.round(s / 3600)} h ago`;
  const d = Math.round(s / 86400);
  return d === 1 ? 'yesterday' : `${d} days ago`;
}
export const timeOf = iso => new Date(iso).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
