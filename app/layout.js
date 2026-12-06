import './globals.css';
export const metadata = { title: 'PandaTogether', description: 'A little love across the distance.' };
export const viewport = { width: 'device-width', initialScale: 1, themeColor: '#fff6f9' };
export default function RootLayout({ children }) {
  return <html lang="en"><body>{children}</body></html>;
}
