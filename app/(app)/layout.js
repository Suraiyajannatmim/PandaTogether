'use client';
import { PandaProvider } from '../../components/PandaProvider';
import Shell from '../../components/Shell';

export default function AppLayout({ children }) {
  return <PandaProvider><Shell>{children}</Shell></PandaProvider>;
}
