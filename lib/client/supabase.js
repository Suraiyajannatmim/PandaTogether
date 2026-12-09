'use client';
import { createClient } from '@supabase/supabase-js';

let client;
/** Browser Supabase client. Only the URL and publishable key are public. */
export function supabase() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) return null;
  // Session persists in localStorage and refreshes itself: "stay signed in".
  client ||= createClient(url, key, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'panda-auth' } });
  return client;
}

/** fetch() to our own API with the user's access token. */
export async function api(path, { method = 'POST', body } = {}) {
  const db = supabase();
  const { data: { session } } = await db.auth.getSession();
  if (!session) throw Object.assign(Error('Sign in again.'), { status: 401 });
  const res = await fetch(path, {
    method,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + session.access_token },
    body: body ? JSON.stringify(body) : undefined,
  });
  let data = {};
  try { data = await res.json(); } catch {}
  if (!res.ok) throw Object.assign(Error(data.error || 'Something went wrong. Try again.'), { status: res.status, code: data.code });
  return data;
}

export const uuid = () => (crypto.randomUUID ? crypto.randomUUID() : '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, c => (c ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (c / 4)))).toString(16)));
