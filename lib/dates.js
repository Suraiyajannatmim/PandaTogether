// Calendar math on plain 'YYYY-MM-DD' strings (no timezone drift).
// Shared by the app (counters) and the cron job (reminders).

const DAY = 86_400_000;
const toUTC = s => { const [y, m, d] = s.split('-').map(Number); return Date.UTC(y, m - 1, d); };
const fmt = t => new Date(t).toISOString().slice(0, 10);

export const isDateStr = s => typeof s === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(toUTC(s));

/** Today's date (and hour/minute) in an IANA timezone. */
export function nowIn(tz = 'Asia/Dhaka', at = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en-CA', {
    timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(at).map(p => [p.type, p.value]));
  return { date: `${parts.year}-${parts.month}-${parts.day}`, hour: Number(parts.hour), minute: Number(parts.minute) };
}

export const daysBetween = (from, to) => Math.round((toUTC(to) - toUTC(from)) / DAY);
export const addDays = (s, n) => fmt(toUTC(s) + n * DAY);

/** Day N together: the start date itself is day 1. */
export const dayNumber = (start, today) => daysBetween(start, today) + 1;

/** Next yearly occurrence of `date` on or after `today` (Feb 29 → Feb 28 in common years). */
export function nextYearly(date, today) {
  const [, m, d] = date.split('-').map(Number);
  const year = Number(today.slice(0, 4));
  for (const y of [year, year + 1]) {
    const leap = (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
    const dd = m === 2 && d === 29 && !leap ? 28 : d;
    const cand = `${y}-${String(m).padStart(2, '0')}-${String(dd).padStart(2, '0')}`;
    if (cand >= today) return { date: cand, days: daysBetween(today, cand), years: y - Number(date.slice(0, 4)) };
  }
  return null;
}

export function prettyDate(s, opts = { day: 'numeric', month: 'long', year: 'numeric' }) {
  if (!isDateStr(s)) return '';
  return new Date(toUTC(s)).toLocaleDateString(undefined, { ...opts, timeZone: 'UTC' });
}

export const ordinal = n => {
  const s = ['th', 'st', 'nd', 'rd'], v = n % 100;
  return n + (s[(v - 20) % 10] || s[v] || s[0]);
};
