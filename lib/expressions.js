// Single source of truth for PandaTogether message types (web + server).
// Keep in sync with: database/v6_upgrade.sql (panda_payload_valid) and both
// firmware sketches (EXPRESSIONS table). `npm run check` verifies all three.
//
// proto: minimum device protocol able to render the type.
//   5 = types understood by the original V5 firmware
//   6 = new types introduced with firmware v6

export const EXPRESSIONS = [
  { code: 'LOVE',     emoji: '❤️', label: 'I love you',      lcd: 'I love you',      proto: 5, face: 'love' },
  { code: 'MISS',     emoji: '🥺', label: 'I miss you',      lcd: 'I miss you',      proto: 5, face: 'miss' },
  { code: 'KISS',     emoji: '😘', label: 'Kiss',            lcd: 'Mwah!',           proto: 5, face: 'kiss' },
  { code: 'HUG',      emoji: '🫂', label: 'Hug',             lcd: 'Big hug',         proto: 5, face: 'hug' },
  { code: 'SORRY',    emoji: '🥹', label: 'Sorry',           lcd: "I'm sorry",       proto: 5, face: 'sorry' },
  { code: 'MORNING',  emoji: '☀️', label: 'Good morning',    lcd: 'Good morning',    proto: 5, face: 'morning' },
  { code: 'NIGHT',    emoji: '🌙', label: 'Good night',      lcd: 'Good night',      proto: 5, face: 'night' },
  { code: 'THINKING', emoji: '💭', label: 'Thinking of you', lcd: 'Thinking of you', proto: 6, face: 'thinking' },
  { code: 'OKAY',     emoji: '🫣', label: 'Are you okay?',   lcd: 'Are you okay?',   proto: 6, face: 'okay' },
  { code: 'CALL',     emoji: '📞', label: 'Call me',         lcd: 'Call me',         proto: 6, face: 'call' },
  { code: 'HUNGRY',   emoji: '🍜', label: 'I am hungry',     lcd: "I'm hungry",      proto: 6, face: 'hungry' },
  { code: 'SLEEPY',   emoji: '😴', label: 'I am sleepy',     lcd: "I'm sleepy",      proto: 6, face: 'sleepy' },
  { code: 'ANGRY',    emoji: '😤', label: 'I am angry',      lcd: "I'm angry",       proto: 6, face: 'angry' },
  { code: 'SAD',      emoji: '😢', label: 'I am sad',        lcd: "I'm sad",         proto: 6, face: 'sad' },
  { code: 'HAPPY',    emoji: '😊', label: 'I am happy',      lcd: "I'm happy",       proto: 6, face: 'happy' },
  { code: 'JEALOUS',  emoji: '😒', label: 'I am jealous',    lcd: "I'm jealous",     proto: 6, face: 'jealous' },
  { code: 'EXCITED',  emoji: '🤩', label: 'I am excited',    lcd: "I'm excited!",    proto: 6, face: 'excited' },
  { code: 'PROUD',    emoji: '🏅', label: 'Proud of you',    lcd: 'Proud of you',    proto: 6, face: 'proud' },
  { code: 'TAKECARE', emoji: '🫶', label: 'Take care',       lcd: 'Take care',       proto: 6, face: 'takecare' },
  { code: 'WATER',    emoji: '💧', label: 'Drink water',     lcd: 'Drink water',     proto: 6, face: 'water' },
];

export const EXPRESSION_CODES = EXPRESSIONS.map(e => e.code);
const byCode = new Map(EXPRESSIONS.map(e => [e.code, e]));
export const expression = code => byCode.get(code) || null;

export const TEXT_PREFIX = 'TEXT:';
export const TEXT_MAX = 80;
const ASCII_RE = /^[ -~]+$/;

/** Validates a wire payload exactly like the database constraint does. */
export function validPayload(p) {
  if (typeof p !== 'string') return false;
  if (byCode.has(p)) return true;
  if (!p.startsWith(TEXT_PREFIX)) return false;
  const body = p.slice(TEXT_PREFIX.length);
  return body.length >= 1 && body.length <= TEXT_MAX && ASCII_RE.test(body) && body.trim().length > 0;
}

/** Minimum device protocol needed to show this payload. TEXT has existed since V5. */
export const payloadProto = p => (p.startsWith(TEXT_PREFIX) ? 5 : byCode.get(p)?.proto ?? 99);

/** Normalizes user text for the 240x240 ASCII LCD: curly quotes → straight, collapses whitespace. */
export function normalizeText(s) {
  return String(s ?? '')
    .replace(/[‘’‛]/g, "'")
    .replace(/[“”]/g, '"')
    .replace(/[–—]/g, '-')
    .replace(/…/g, '...')
    .replace(/\s+/g, ' ')
    .trim();
}

export const payloadLabel = p => (p?.startsWith(TEXT_PREFIX) ? p.slice(TEXT_PREFIX.length) : byCode.get(p)?.label || p);
export const payloadEmoji = p => (p?.startsWith(TEXT_PREFIX) ? null : byCode.get(p)?.emoji || '💌');

export const DEVICES = {
  PANDA_01: { id: 'PANDA_01', color: 'pink', owner: 'Mim', defaultName: "Mim's Panda", topic: 'pandatogether/pink/inbox' },
  PANDA_02: { id: 'PANDA_02', color: 'blue', owner: 'Ashraful', defaultName: "Ashraful's Panda", topic: 'pandatogether/blue/inbox' },
};
export const isDeviceId = id => id === 'PANDA_01' || id === 'PANDA_02';
export const partnerOf = id => (id === 'PANDA_01' ? 'PANDA_02' : 'PANDA_01');

/** A device counts as online only if its heartbeat is fresh. Firmware v6 heartbeats every 60 s. */
export const ONLINE_WINDOW_MS = 150_000;
export const isFresh = (lastSeen, now = Date.now()) => !!lastSeen && now - new Date(lastSeen).getTime() < ONLINE_WINDOW_MS;
