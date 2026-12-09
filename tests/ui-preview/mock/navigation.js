import { useEffect, useState } from 'react';
export function usePathname() {
  const [p, setP] = useState(location.hash.slice(1) || '/');
  useEffect(() => { const f = () => setP(location.hash.slice(1) || '/'); addEventListener('hashchange', f); return () => removeEventListener('hashchange', f); }, []);
  return p;
}
export const useRouter = () => ({ push: h => { location.hash = h; } });
