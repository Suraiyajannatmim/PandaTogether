'use client';
// SVG twin of the firmware's 240x240 LCD faces (same geometry as the sketch),
// so what you pick in the app is what the Panda shows.
import { memo } from 'react';

const EYE_L = 73, EYE_R = 167, EYE_Y = 70, CHEEK_Y = 116;

const heartPath = (x, y, r) =>
  `M${x} ${y + 2 * r + r / 2} L${x - 2 * r} ${y + r / 3} A${r} ${r} 0 1 1 ${x} ${y} A${r} ${r} 0 1 1 ${x + 2 * r} ${y + r / 3} Z`;
const starPoints = (x, y, r) => Array.from({ length: 10 }, (_, i) => {
  const a = -Math.PI / 2 + (i * Math.PI) / 5, rr = i % 2 ? r * 0.45 : r;
  return `${(x + Math.cos(a) * rr).toFixed(1)},${(y + Math.sin(a) * rr).toFixed(1)}`;
}).join(' ');
const drop = (x, y, r) => `M${x} ${y - 2 * r - 2} L${x + r} ${y} A${r} ${r} 0 1 1 ${x - r} ${y} Z`;

// Mirrors drawExpression() in firmware/template/panda_firmware.ino.in
const FACES = {
  idle:     { l: 'open', r: 'open', m: 'smile', blush: 1 },
  LOVE:     { l: 'heart', r: 'heart', m: 'big', blush: 2, fx: 'hearts' },
  MISS:     { l: 'teary', r: 'teary', m: 'pout', blush: 1, lookY: 6, fx: 'tears' },
  KISS:     { l: 'happy', r: 'closed', m: 'kiss', blush: 2, fx: 'kiss' },
  HUG:      { l: 'happy', r: 'happy', m: 'smile', blush: 2, fx: 'hug' },
  SORRY:    { l: 'sad', r: 'sad', m: 'wavy', blush: 1, lookY: 8, fx: 'sweat' },
  MORNING:  { l: 'happy', r: 'happy', m: 'big', blush: 1, fx: 'sun' },
  NIGHT:    { l: 'sleepy', r: 'sleepy', m: 'small', blush: 1, fx: 'moon' },
  THINKING: { l: 'open', r: 'open', m: 'flat', blush: 1, lookX: 10, lookY: -10, fx: 'bubbles' },
  OKAY:     { l: 'wide', r: 'wide', m: 'o', blush: 1, fx: 'question' },
  CALL:     { l: 'wide', r: 'wide', m: 'o', blush: 1, fx: 'phone' },
  HUNGRY:   { l: 'open', r: 'open', m: 'drool', blush: 1, lookY: 10, fx: 'bowl' },
  SLEEPY:   { l: 'closed', r: 'closed', m: 'o', blush: 1, fx: 'zzz' },
  ANGRY:    { l: 'angry', r: 'angry', m: 'frown', blush: 0, fx: 'steam', cheek: '#FF3B3B' },
  SAD:      { l: 'sad', r: 'sad', m: 'frown', blush: 1, lookY: 6, fx: 'tears' },
  HAPPY:    { l: 'happy', r: 'happy', m: 'big', blush: 1, fx: 'sparkles' },
  JEALOUS:  { l: 'side', r: 'side', m: 'pout', blush: 0, lookX: -12, fx: 'sweat', cheek: '#86F28A' },
  EXCITED:  { l: 'star', r: 'star', m: 'big', blush: 1, fx: 'confetti' },
  PROUD:    { l: 'happy', r: 'happy', m: 'smile', blush: 2, fx: 'medal' },
  TAKECARE: { l: 'happy', r: 'happy', m: 'smile', blush: 1, fx: 'care' },
  WATER:    { l: 'open', r: 'open', m: 'smile', blush: 1, fx: 'glass' },
  TEXT:     { l: 'open', r: 'open', m: 'smile', blush: 1, fx: 'letter' },
  sleep:    { l: 'closed', r: 'closed', m: 'small', blush: 1, fx: 'zzz' },
};

function Eye({ kind, cx, side, lookX = 0, lookY = 0, heart, animated }) {
  const x = cx + lookX, y = EYE_Y + lookY;
  switch (kind) {
    case 'happy': return <path d={`M${x - 21} ${y + 10} Q${x} ${y - 30} ${x + 21} ${y + 10}`} className="lcd-stroke" strokeWidth="8" />;
    case 'closed': return <rect x={x - 22} y={y} width="44" height="7" rx="3.5" className="lcd-white" />;
    case 'sleepy': return <path d={`M${x - 20} ${y + 4} Q${x} ${y + 28} ${x + 20} ${y + 4}`} className="lcd-stroke" strokeWidth="6" />;
    case 'heart': return <path d={heartPath(x, y - 8, 12)} fill={heart} className={animated ? 'lcd-pulse' : ''} style={{ transformOrigin: `${x}px ${y}px` }} />;
    case 'star': return <polygon points={starPoints(x, y, 24)} fill="#FFD43B" className={animated ? 'lcd-pulse' : ''} style={{ transformOrigin: `${x}px ${y}px` }} />;
    default: {
      const w = kind === 'wide' ? 54 : 46, h = kind === 'wide' ? 72 : 64;
      return (
        <g className={animated && (kind === 'open' || kind === 'wide') ? 'lcd-blink' : ''} style={{ transformOrigin: `${x}px ${y}px` }}>
          <rect x={x - w / 2} y={y - h / 2} width={w} height={h} rx={w / 2} className="lcd-white" />
          {kind === 'sad' && <polygon points={`${x - side * (w / 2 + 2)},${y - h / 2 - 2} ${x + side * (w / 2 + 2)},${y - h / 2 - 2} ${x - side * (w / 2 + 2)},${y - h / 2 + 22}`} className="lcd-black" />}
          {kind === 'angry' && <polygon points={`${x - side * (w / 2 + 2)},${y - h / 2 - 2} ${x + side * (w / 2 + 2)},${y - h / 2 - 2} ${x + side * (w / 2 + 2)},${y - h / 2 + 24}`} className="lcd-black" />}
          {kind === 'side' && <rect x={x - w / 2 - 2} y={y - h / 2 - 2} width={w + 4} height={h / 2 + 2} className="lcd-black" />}
          {kind === 'teary' && <circle cx={x - 8} cy={y + h / 2 - 10} r="6" fill="#62BCFF" />}
        </g>
      );
    }
  }
}

function Mouth({ kind, heart, cheek }) {
  const cx = 120, cy = 132;
  switch (kind) {
    case 'big': return <g><path d={`M${cx - 17} ${cy - 8} A17 17 0 0 0 ${cx + 17} ${cy - 8} Z`} className="lcd-white" /><circle cx={cx} cy={cy + 3} r="6" fill={cheek} /></g>;
    case 'flat': return <rect x={cx - 14} y={cy - 4} width="28" height="5" rx="2.5" className="lcd-white" />;
    case 'frown': return <path d={`M${cx - 15} ${cy + 4} Q${cx} ${cy - 14} ${cx + 15} ${cy + 4}`} className="lcd-stroke" strokeWidth="6" />;
    case 'pout': return <path d={`M${cx - 9} ${cy + 2} Q${cx} ${cy - 8} ${cx + 9} ${cy + 2}`} className="lcd-stroke" strokeWidth="6" />;
    case 'o': return <circle cx={cx} cy={cy - 2} r="7" className="lcd-stroke" strokeWidth="5" />;
    case 'small': return <circle cx={cx} cy={cy - 2} r="5" className="lcd-white" />;
    case 'kiss': return <path d={heartPath(cx, cy - 10, 6)} fill={heart} />;
    case 'wavy': return <polyline points={`${cx - 20},${cy + 3} ${cx - 10},${cy - 4} ${cx},${cy + 3} ${cx + 10},${cy - 4} ${cx + 20},${cy + 3}`} className="lcd-stroke" strokeWidth="4" fill="none" />;
    case 'drool': return <g><path d={`M${cx - 15} ${cy - 4} Q${cx} ${cy + 16} ${cx + 15} ${cy - 4}`} className="lcd-stroke" strokeWidth="6" /><path d={drop(cx + 14, cy + 12, 4)} fill="#62BCFF" className="lcd-fall" /></g>;
    default: return <path d={`M${cx - 15} ${cy - 4} Q${cx} ${cy + 16} ${cx + 15} ${cy - 4}`} className="lcd-stroke" strokeWidth="6" />;
  }
}

function Fx({ kind, heart }) {
  switch (kind) {
    case 'hearts': return <g>{[40, 120, 200].map((x, i) => <path key={x} d={heartPath(x, 190, 5)} fill={heart} className="lcd-rise" style={{ animationDelay: `${i * 0.9}s` }} />)}</g>;
    case 'tears': return <g><path d={drop(62, 112, 4)} fill="#62BCFF" className="lcd-fall" /><path d={drop(178, 112, 4)} fill="#62BCFF" className="lcd-fall" style={{ animationDelay: '.6s' }} /></g>;
    case 'kiss': return <path d={heartPath(150, 104, 5)} fill={heart} className="lcd-fly" />;
    case 'hug': return <g><path d="M6 178 L46 150" className="lcd-stroke lcd-hug-l" strokeWidth="12" /><path d="M234 178 L194 150" className="lcd-stroke lcd-hug-r" strokeWidth="12" /><path d={heartPath(120, 150, 8)} fill={heart} className="lcd-pulse" style={{ transformOrigin: '120px 160px' }} /></g>;
    case 'sweat': return <path d={drop(196, 40, 5)} fill="#62BCFF" className="lcd-bob" />;
    case 'sun': return <g className="lcd-spin" style={{ transformOrigin: '194px 34px' }}><circle cx="194" cy="34" r="12" fill="#FFD43B" />{Array.from({ length: 8 }, (_, i) => { const a = (i * Math.PI) / 4; return <line key={i} x1={194 + Math.cos(a) * 18} y1={34 + Math.sin(a) * 18} x2={194 + Math.cos(a) * 25} y2={34 + Math.sin(a) * 25} stroke="#FFD43B" strokeWidth="3" strokeLinecap="round" />; })}</g>;
    case 'moon': return <g><circle cx="194" cy="30" r="13" fill="#FFD43B" /><circle cx="202" cy="24" r="12" className="lcd-black" />{[[24, 16], [48, 30], [72, 14]].map(([x, y], i) => <polygon key={i} points={starPoints(x, y, 5)} fill="#fff" className="lcd-twinkle" style={{ animationDelay: `${i * 0.5}s` }} />)}</g>;
    case 'bubbles': return <g className="lcd-bob"><circle cx="170" cy="40" r="4" className="lcd-white" /><circle cx="182" cy="30" r="6" className="lcd-white" /><circle cx="200" cy="20" r="14" className="lcd-white" /><path d={heartPath(200, 16, 4)} fill={heart} /></g>;
    case 'question': return <text x="200" y="54" textAnchor="middle" fontSize="48" fontWeight="900" fill={heart} className="lcd-bob">?</text>;
    case 'phone': return <g className="lcd-shake"><rect x="208" y="42" width="20" height="34" rx="5" className="lcd-white" /><rect x="211" y="47" width="14" height="20" className="lcd-black" /><circle cx="218" cy="59" r="22" fill="none" stroke={heart} strokeWidth="1.5" className="lcd-ring" /></g>;
    case 'bowl': return <g><path d="M200 64 h36 a18 18 0 0 1 -36 0z" className="lcd-white" /><rect x="198" y="62" width="40" height="4" fill="#FF8C2E" />{[208, 218, 228].map((x, i) => <path key={x} d={`M${x} 56 q4 -8 0 -16`} stroke="#8a8a8a" strokeWidth="2" fill="none" className="lcd-bob" style={{ animationDelay: `${i * 0.2}s` }} />)}</g>;
    case 'zzz': return <g fill="#fff" fontWeight="900">{[0, 1, 2].map(i => <text key={i} x={158 + i * 14} y={52 - i * 14} fontSize={12 + i * 5} className="lcd-rise-z" style={{ animationDelay: `${i * 0.5}s` }}>z</text>)}</g>;
    case 'steam': return <g fill="#9a9a9a">{[[24, 20], [216, 20]].map(([x, y], i) => <circle key={i} cx={x} cy={y} r="9" className="lcd-puff" style={{ animationDelay: `${i * 0.4}s` }} />)}</g>;
    case 'sparkles': return <g fill="#FFD43B">{[[24, 22], [216, 30], [26, 170], [214, 168]].map(([x, y], i) => <polygon key={i} points={starPoints(x, y, 6)} className="lcd-twinkle" style={{ animationDelay: `${i * 0.3}s` }} />)}</g>;
    case 'confetti': return <g>{[18, 46, 74, 102, 130, 158, 186, 214].map((x, i) => <rect key={x} x={x} y="0" width="5" height="9" fill={['#FFD43B', heart, '#62BCFF'][i % 3]} className="lcd-confetti" style={{ animationDelay: `${i * 0.25}s` }} />)}</g>;
    case 'medal': return <g className="lcd-bob"><polygon points="180,12 192,12 186,32" fill={heart} /><polygon points="194,12 206,12 200,32" fill={heart} /><circle cx="193" cy="40" r="12" fill="#FFD43B" /><polygon points={starPoints(193, 40, 7)} fill="#fff" /></g>;
    case 'care': return <g><path d="M84 178 L101 162" className="lcd-stroke" strokeWidth="10" /><path d="M156 178 L139 162" className="lcd-stroke" strokeWidth="10" /><path d={heartPath(120, 152, 8)} fill={heart} className="lcd-pulse" style={{ transformOrigin: '120px 160px' }} /></g>;
    case 'glass': return <g><rect x="204" y="34" width="28" height="42" className="lcd-white" /><rect x="207" y="34" width="22" height="39" className="lcd-black" /><rect x="207" y="52" width="22" height="21" fill="#62BCFF" className="lcd-fill" /></g>;
    case 'letter': return <g className="lcd-bob"><rect x="196" y="24" width="32" height="22" rx="3" className="lcd-white" /><path d="M196 26 L212 38 L228 26" stroke="#121016" strokeWidth="2" fill="none" /></g>;
    default: return null;
  }
}

/**
 * <LcdFace code="LOVE" cheek="#F4A6C3" />  code: an expression code, 'idle', 'sleep' or 'TEXT'.
 */
function LcdFace({ code = 'idle', cheek = '#F4A6C3', heart = '#F25A8C', animated = true, title, className = '' }) {
  const f = FACES[code] || FACES.idle;
  const cheekColor = f.cheek || cheek;
  const r = f.blush === 2 ? 15 : 11;
  return (
    <svg viewBox="0 0 240 240" className={`lcd ${animated ? 'lcd-live' : ''} ${className}`} role="img" aria-label={title || code}>
      <rect width="240" height="240" rx="34" className="lcd-black" />
      <Eye kind={f.l} cx={EYE_L} side={-1} lookX={f.lookX} lookY={f.lookY} heart={heart} animated={animated} />
      <Eye kind={f.r} cx={EYE_R} side={1} lookX={f.lookX} lookY={f.lookY} heart={heart} animated={animated} />
      {(f.blush > 0 || f.cheek) && <g>
        <circle cx="40" cy={CHEEK_Y} r={f.cheek ? 12 : r} fill={cheekColor} />
        <circle cx="200" cy={CHEEK_Y} r={f.cheek ? 12 : r} fill={cheekColor} />
        {f.blush === 2 && [0, 7, 14].map(d => <g key={d}><line x1={30 + d} y1="110" x2={26 + d} y2="120" stroke="#121016" strokeWidth="1.6" /><line x1={190 + d} y1="110" x2={186 + d} y2="120" stroke="#121016" strokeWidth="1.6" /></g>)}
      </g>}
      <Mouth kind={f.m} heart={heart} cheek={cheekColor} />
      {f.fx && <Fx kind={f.fx} heart={heart} />}
    </svg>
  );
}
export default memo(LcdFace);

/** The physical robot: white panda head with black ears, LCD as the face. */
export function PandaHead({ code, color = 'pink', size = 132, animated = true, online, title }) {
  const cheek = color === 'blue' ? '#8FC2FF' : '#F4A6C3';
  const heart = color === 'blue' ? '#3F83D4' : '#F25A8C';
  return (
    <div className={`panda-head panda-${color} ${online === false ? 'is-offline' : ''}`} style={{ '--size': size + 'px' }}>
      <span className="ear ear-l" aria-hidden /><span className="ear ear-r" aria-hidden />
      <div className="head-shell">
        <LcdFace code={code} cheek={cheek} heart={heart} animated={animated && online !== false} title={title} />
      </div>
    </div>
  );
}
