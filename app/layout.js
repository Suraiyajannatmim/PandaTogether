import './globals.css';
import { Nunito } from 'next/font/google';

const nunito = Nunito({ subsets: ['latin'], weight: ['500', '600', '700', '800', '900'], display: 'swap', variable: '--font' });

const SPLASH = [[1320, 2868, 3], [1290, 2796, 3], [1206, 2622, 3], [1179, 2556, 3], [1170, 2532, 3], [1284, 2778, 3], [1125, 2436, 3], [1242, 2688, 3], [828, 1792, 2], [750, 1334, 2]];
const startupImage = SPLASH.flatMap(([w, h, r]) => [
  { url: `/splash/splash-${w}x${h}.png`, media: `(device-width: ${w / r}px) and (device-height: ${h / r}px) and (-webkit-device-pixel-ratio: ${r}) and (orientation: portrait) and (prefers-color-scheme: light)` },
  { url: `/splash/splash-${w}x${h}-dark.png`, media: `(device-width: ${w / r}px) and (device-height: ${h / r}px) and (-webkit-device-pixel-ratio: ${r}) and (orientation: portrait) and (prefers-color-scheme: dark)` },
]);

export const metadata = {
  title: 'PandaTogether',
  description: 'Little messages between two Pandas.',
  applicationName: 'PandaTogether',
  robots: { index: false, follow: false },
  appleWebApp: { capable: true, title: 'Pandas', statusBarStyle: 'default', startupImage },
  icons: { icon: [{ url: '/icons/favicon-32.png', sizes: '32x32' }, { url: '/icon.svg', type: 'image/svg+xml' }], apple: '/icons/apple-touch-icon.png' },
  formatDetection: { telephone: false },
};
export const viewport = {
  width: 'device-width', initialScale: 1, viewportFit: 'cover',
  themeColor: [{ media: '(prefers-color-scheme: light)', color: '#FFFBFC' }, { media: '(prefers-color-scheme: dark)', color: '#17121C' }],
};

export default function RootLayout({ children }) {
  return (
    <html lang="en" className={nunito.variable} data-accent="pink" suppressHydrationWarning>
      <head>
        {/* Apply the saved theme before first paint to avoid a flash. */}
        <script dangerouslySetInnerHTML={{ __html: "try{var t=localStorage.getItem('panda-theme')||'system';document.documentElement.dataset.mode=t==='system'?(matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light'):t}catch(e){}" }} />
      </head>
      <body>{children}</body>
    </html>
  );
}
