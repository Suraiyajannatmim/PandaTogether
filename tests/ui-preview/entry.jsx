import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { PandaProvider } from '../../components/PandaProvider';
import Shell from '../../components/Shell';
import Home from '../../components/pages/Home';
import Messages from '../../components/pages/Messages';
import Expressions from '../../components/pages/Expressions';
import Space from '../../components/pages/Space';
import Settings from '../../components/pages/Settings';
import { usePathname } from 'next/navigation';

window.fetch = async (url) => new Response(JSON.stringify(url.includes('/api/push') ? { enabled: true, publicKey: 'x' } : { ok: true }), { status: 200 });
const pages = { '/': Home, '/messages': Messages, '/expressions': Expressions, '/space': Space, '/settings': Settings };
function Router() { const p = usePathname(); const P = pages[p] || Home; return <P />; }
createRoot(document.getElementById('root')).render(<PandaProvider><Shell><Router /></Shell></PandaProvider>);
