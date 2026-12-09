'use client';
import { useEffect, useState } from 'react';
import { Icon } from './ui';

// Explains "Add to Home Screen" for iPhone and offers the native prompt on Android.
export default function InstallGuide({ compact }) {
  const [platform, setPlatform] = useState(null);
  const [prompt, setPrompt] = useState(null);
  const [dismissed, setDismissed] = useState(true);
  useEffect(() => {
    const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone;
    const ua = navigator.userAgent;
    setPlatform(standalone ? 'installed' : /iPhone|iPad|iPod/.test(ua) ? 'ios' : /Android/.test(ua) ? 'android' : 'desktop');
    try { setDismissed(compact && localStorage.getItem('panda-install-dismissed') === '1'); } catch { setDismissed(false); }
    const onPrompt = e => { e.preventDefault(); setPrompt(e); };
    window.addEventListener('beforeinstallprompt', onPrompt);
    return () => window.removeEventListener('beforeinstallprompt', onPrompt);
  }, [compact]);

  if (!platform || (compact && (platform === 'installed' || platform === 'desktop' || dismissed))) return null;
  if (platform === 'installed') return <p className="muted small">PandaTogether is installed on this device.</p>;
  const close = () => { setDismissed(true); try { localStorage.setItem('panda-install-dismissed', '1'); } catch {} };

  return (
    <section className={`install ${compact ? 'card' : ''}`} aria-label="Install the app">
      {compact && <button className="icon-btn install-close" onClick={close} aria-label="Hide"><Icon.close size={18} /></button>}
      <h2 className="section-title">Put PandaTogether on your home screen</h2>
      {platform === 'ios' && (
        <ol className="steps">
          <li>Open this page in <strong>Safari</strong>.</li>
          <li>Tap <strong>Share</strong> <Icon.share size={16} /> at the bottom of the screen.</li>
          <li>Choose <strong>Add to Home Screen</strong>, then <strong>Add</strong>.</li>
          <li>Open it from the home screen to turn on notifications (iOS 16.4 or later).</li>
        </ol>
      )}
      {platform !== 'ios' && (
        prompt ? <button className="btn primary" onClick={async () => { prompt.prompt(); await prompt.userChoice; setPrompt(null); }}>Install app</button>
          : <ol className="steps">
              <li>Open this page in <strong>Chrome</strong>.</li>
              <li>Tap the <strong>⋮</strong> menu, then <strong>Add to Home screen</strong> or <strong>Install app</strong>.</li>
              <li>Open PandaTogether from your home screen.</li>
            </ol>
      )}
    </section>
  );
}
