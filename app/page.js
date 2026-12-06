'use client';
import { useEffect, useMemo, useState } from 'react';
import { createClient } from '@supabase/supabase-js';

const reactions = [
  ['LOVE','❤️','Love you'], ['MISS','🥺','Miss you'], ['KISS','😘','Kiss'],
  ['HUG','🫂','Hug'], ['SORRY','💗','Sorry'], ['MORNING','☀️','Good morning'],
  ['NIGHT','🌙','Good night']
];
const label = (p) => p.startsWith('TEXT:') ? p.slice(5) : reactions.find(r=>r[0]===p)?.[2] || p;
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;

function Panda({color}) {
  return <svg viewBox="0 0 120 120" role="img" aria-label={color+' panda'}>
    <circle cx="26" cy="27" r="19" fill="#292631"/><circle cx="94" cy="27" r="19" fill="#292631"/>
    <rect x="12" y="22" width="96" height="88" rx="40" fill="white" stroke="#e7dfe6"/>
    <ellipse cx="40" cy="57" rx="17" ry="21" fill="#292631" transform="rotate(18 40 57)"/>
    <ellipse cx="80" cy="57" rx="17" ry="21" fill="#292631" transform="rotate(-18 80 57)"/>
    <ellipse cx="40" cy="55" rx="6" ry="10" fill="white"/><ellipse cx="80" cy="55" rx="6" ry="10" fill="white"/>
    <circle cx="27" cy="83" r="7" fill={color}/><circle cx="93" cy="83" r="7" fill={color}/>
    <ellipse cx="60" cy="74" rx="6" ry="4" fill="#292631"/><path d="M49 83 Q60 96 71 83" stroke="#292631" strokeWidth="3" fill="none" strokeLinecap="round"/>
  </svg>;
}

export default function Home() {
  const db = useMemo(()=>url && key ? createClient(url,key) : null,[]);
  const [session,setSession]=useState(null);
  const [ready,setReady]=useState(false);
  const [profile,setProfile]=useState(null);
  const [rows,setRows]=useState([]);
  const [email,setEmail]=useState('');
  const [password,setPassword]=useState('');
  const [message,setMessage]=useState('');
  const [notice,setNotice]=useState('');
  const [busy,setBusy]=useState(false);
  const [loading,setLoading]=useState(false);
  useEffect(()=>{
    if (!db) return;
    let active=true;
    db.auth.getSession().then(({data})=>{if(active){setSession(data.session);setReady(true);}});
    const {data:{subscription}}=db.auth.onAuthStateChange((_event,s)=>{setSession(s);setReady(true);});
    return ()=>{active=false;subscription.unsubscribe();};
  },[db]);
  const uid=session?.user?.id;
  useEffect(()=>{
    setProfile(null);setRows([]);
    if (!db || !uid) return;
    let active=true;
    setLoading(true);
    async function refresh(){
      const {data:p,error}=await db.from('profiles').select('display_name,device_id').eq('id',uid).maybeSingle();
      if(!active)return;
      if(error || !p){setProfile(null);setNotice('This account is not linked to a Panda. Contact the project owner.');setLoading(false);return;}
      setProfile(p);
      const {data,error:historyError}=await db.from('messages').select('id,sender_device,recipient_device,payload,created_at,delivered_at,read_at,delivery_mode').order('created_at',{ascending:false}).limit(50);
      if(active){if(!historyError)setRows(data||[]);setLoading(false);}
    }
    refresh();
    const visibleRefresh=()=>{if(document.visibilityState==='visible')refresh();};
    const timer=setInterval(visibleRefresh,20000);
    document.addEventListener('visibilitychange',visibleRefresh);
    return ()=>{active=false;clearInterval(timer);document.removeEventListener('visibilitychange',visibleRefresh);};
  },[db,uid]);
  async function login(e){
    e.preventDefault();setBusy(true);setNotice('');
    try {
      const {error}=await db.auth.signInWithPassword({email,password});
      if(error)setNotice('Unable to sign in. Check your email and password.');
      else setPassword('');
    } catch {setNotice('Connection failed. Please try again.');}
    finally{setBusy(false);}
  }
  async function send(payload){
    if(busy||!profile)return;
    if(payload.startsWith('TEXT:') && !/^[ -~]{1,80}$/.test(payload.slice(5))){
      setNotice('Use 1–80 printable English/ASCII characters.');return;
    }
    setBusy(true);setNotice('');
    try{
      const {data:{session:s}}=await db.auth.getSession();
      if(!s)throw Error('Sign in again.');
      const result=await fetch('/api/messages',{method:'POST',headers:{'Content-Type':'application/json','Authorization':'Bearer '+s.access_token},body:JSON.stringify({payload})});
      const data=await result.json();
      if(!result.ok){setNotice(data.error||'Unable to save message.');return;}
      setNotice(data.queued?'Saved. Your partner’s Panda will display this message when available.':data.brokerAccepted?'Saved and sent to MQTT. Device receipt not confirmed.':'Saved in history. Live delivery unavailable for the current firmware.');
      if(payload.startsWith('TEXT:'))setMessage('');
      const {data:history}=await db.from('messages').select('id,sender_device,recipient_device,payload,created_at,delivered_at,read_at,delivery_mode').order('created_at',{ascending:false}).limit(50);
      if(history)setRows(history);
    }catch{setNotice('Connection interrupted. Check history before sending again.');}
    finally{setBusy(false);}
  }
  async function logout(){
    const {error}=await db.auth.signOut();
    if(error){setNotice('Unable to sign out. Try again.');return;}
    setProfile(null);setRows([]);setNotice('');setMessage('');
  }
  const recipient=profile?.device_id==='PANDA_01'?'Blue Panda':'Pink Panda';
  return <main>
    <header><span className="wordmark">🐼 PandaTogether</span>{session&&<button className="quiet" onClick={logout}>Sign out</button>}</header>
    <section className="hero"><div className="pandas"><Panda color="#ed83ad"/><span>♡</span><Panda color="#64aff5"/></div><h1>Love, across the distance.</h1><p>Two little Pandas. One connection.</p></section>
    {!db ? <section className="panel">Set the Supabase environment variables to enable login.</section> : !ready ? <section className="panel">Loading…</section> : !session ? <form className="panel" onSubmit={login}><h2>Welcome back</h2><label>Email<input type="email" autoComplete="email" required value={email} onChange={e=>setEmail(e.target.value)}/></label><label>Password<input type="password" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)}/></label><button disabled={busy} className="primary">Sign in</button><p className="hint">Private accounts only.</p></form> : !profile ? <section className="panel">{loading?'Loading your Panda…':'No linked Panda.'}</section> : <>
    <section className="panel"><div className="eyebrow">HELLO, {profile.display_name}</div><h2>Send to {recipient}</h2><div className="reactions">{reactions.map(([code,emoji,text])=><button key={code} disabled={busy} onClick={()=>send(code)}><span>{emoji}</span>{text}</button>)}</div>
    <form onSubmit={e=>{e.preventDefault();if(message.trim())send('TEXT:'+message.trim());}}><label>Something special<textarea maxLength={80} rows={3} placeholder="Write a little message…" value={message} onChange={e=>setMessage(e.target.value)}/></label><p className="hint">{message.length}/80 · English/ASCII for the current LCD</p><button className="primary" disabled={busy||!message.trim()}>Send message</button></form></section>
    <section className="panel"><h2>Message history</h2><p className="hint">Queued messages wait for the receiving Panda. Older messages have no verified receipt.</p>{rows.length===0?<p>No messages yet.</p>:rows.map(r=><article key={r.id} className={'message '+(r.sender_device===profile.device_id?'out':'in')}><small>{r.sender_device===profile.device_id?'You':'Your partner'} · {new Date(r.created_at).toLocaleString()}</small><p>{label(r.payload)}</p><small className={r.read_at?'seen':''}>{r.read_at?'✓✓ Seen · '+new Date(r.read_at).toLocaleString():r.delivered_at?'✓✓ Delivered':r.delivery_mode==='queued'?'◷ Pending':'Saved · receipt unconfirmed'}</small></article>)}</section>
    </>}
    {notice&&<div className="notice" role="status">{notice}</div>}
    <footer>Made for little moments, wherever you are.</footer>
  </main>;
}
