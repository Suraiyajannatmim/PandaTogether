// Device settings that the v6 firmware actually implements. The server validates
// against this schema before storing; the firmware ignores unknown keys.
// Not exposed on purpose: brightness. The documented wiring has no backlight
// (BLK) GPIO, so the firmware cannot dim the panel. "Night mode" instead switches
// to a dark, low-light sleeping face.

import { EXPRESSION_CODES } from './expressions.js';

export const FACES = [
  { id: 'smile', label: 'Gentle smile' },
  { id: 'happy', label: 'Happy' },
  { id: 'shy', label: 'Shy blush' },
  { id: 'love', label: 'Heart eyes' },
  { id: 'calm', label: 'Calm' },
];

// What the screen shows when no message is waiting. The clock is the default;
// an arriving message always replaces it until it is tapped as seen.
export const IDLE_MODES = [
  { id: 'clock', label: 'Clock' },
  { id: 'face', label: 'Animated panda face' },
  { id: 'days', label: 'Relationship day counter' },
  { id: 'anniversary', label: 'Anniversary countdown' },
  { id: 'sleep', label: 'Sleeping mode' },
  { id: 'rotate', label: 'Rotate through all' },
];

export const ANIMATION_LEVELS = [
  { id: 'lively', label: 'Lively', hint: 'Blinks, glances around, little hearts' },
  { id: 'calm', label: 'Calm', hint: 'Slow blinks only' },
  { id: 'still', label: 'Still', hint: 'No idle motion (messages still animate)' },
];

// Cheek colors the 16-bit LCD reproduces well.
export const CHEEK_COLORS = {
  pink: ['#FF8FB8', '#FFA6C9', '#FF7AA8', '#F78FD0'],
  blue: ['#7EC8FF', '#8FB8FF', '#6FD3F7', '#A9B8FF'],
};

// IANA → POSIX TZ for the ESP32 (it has no tz database). Asia/Dhaka is the default.
export const TIMEZONES = [
  ['Asia/Dhaka', '<+06>-6'], ['Asia/Kolkata', 'IST-5:30'], ['Asia/Kathmandu', '<+0545>-5:45'],
  ['Asia/Dubai', '<+04>-4'], ['Asia/Riyadh', '<+03>-3'], ['Asia/Singapore', '<+08>-8'],
  ['Asia/Kuala_Lumpur', '<+08>-8'], ['Asia/Tokyo', 'JST-9'], ['Australia/Sydney', 'AEST-10AEDT,M10.1.0,M4.1.0/3'],
  ['Europe/London', 'GMT0BST,M3.5.0/1,M10.5.0'], ['Europe/Berlin', 'CET-1CEST,M3.5.0,M10.5.0/3'],
  ['America/New_York', 'EST5EDT,M3.2.0,M11.1.0'], ['America/Toronto', 'EST5EDT,M3.2.0,M11.1.0'],
  ['America/Chicago', 'CST6CDT,M3.2.0,M11.1.0'], ['America/Los_Angeles', 'PST8PDT,M3.2.0,M11.1.0'],
  ['UTC', 'UTC0'],
];
const tzMap = new Map(TIMEZONES);

export const GESTURE_KEYS = [
  { id: 'tap1', label: 'Single tap' },
  { id: 'tap2', label: 'Double tap' },
  { id: 'tap3', label: 'Triple tap' },
  { id: 'hold', label: 'Hold 2–3 seconds' },
];

export const DEFAULT_SETTINGS = Object.freeze({
  name: '',
  cheek: '',
  face: 'smile',
  idle: 'clock',
  clock24: false,
  tz: 'Asia/Dhaka',
  anim: 'lively',
  statusDot: 'always',
  night: { enabled: false, start: '23:00', end: '07:00' },
  gestures: { tap1: 'LOVE', tap2: 'MISS', tap3: 'KISS', hold: 'HUG' },
});

const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;
const HEX = /^#[0-9A-Fa-f]{6}$/;
const pick = (v, allowed, fallback) => (allowed.includes(v) ? v : fallback);

/** Returns a clean settings object or throws Error with a user-facing message. */
export function sanitizeSettings(input, deviceColor) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw Error('Settings must be an object.');
  const d = DEFAULT_SETTINGS;
  const out = {};
  const name = typeof input.name === 'string' ? input.name.replace(/[^\x20-\x7E]/g, '').trim().slice(0, 24) : '';
  out.name = name;
  out.cheek = typeof input.cheek === 'string' && HEX.test(input.cheek) ? input.cheek.toUpperCase() : (CHEEK_COLORS[deviceColor]?.[0] || '');
  out.face = pick(input.face, FACES.map(f => f.id), d.face);
  out.idle = pick(input.idle, IDLE_MODES.map(f => f.id), d.idle);
  out.clock24 = input.clock24 === true;
  out.tz = tzMap.has(input.tz) ? input.tz : d.tz;
  out.anim = pick(input.anim, ANIMATION_LEVELS.map(a => a.id), d.anim);
  out.statusDot = pick(input.statusDot, ['always', 'problems'], d.statusDot);
  const n = input.night && typeof input.night === 'object' ? input.night : {};
  out.night = {
    enabled: n.enabled === true,
    start: HHMM.test(n.start) ? n.start : d.night.start,
    end: HHMM.test(n.end) ? n.end : d.night.end,
  };
  const g = input.gestures && typeof input.gestures === 'object' ? input.gestures : {};
  out.gestures = {};
  for (const { id } of GESTURE_KEYS) {
    const v = g[id];
    out.gestures[id] = v === 'NONE' || EXPRESSION_CODES.includes(v) ? v : d.gestures[id];
  }
  return out;
}

/** Shape sent to the firmware: compact keys, POSIX timezone resolved server-side. */
export function firmwareSettings(s) {
  const c = sanitizeSettings(s);
  return {
    cheek: c.cheek, face: c.face, idle: c.idle, clock24: c.clock24,
    tz: tzMap.get(c.tz) || '<+06>-6', anim: c.anim, dot: c.statusDot,
    night: c.night.enabled ? 1 : 0, nStart: c.night.start, nEnd: c.night.end,
    g1: c.gestures.tap1, g2: c.gestures.tap2, g3: c.gestures.tap3, gH: c.gestures.hold,
  };
}
