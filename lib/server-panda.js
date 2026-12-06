import 'server-only';
import { createClient } from '@supabase/supabase-js';
import mqtt from 'mqtt';
import { randomUUID, createHash, timingSafeEqual } from 'node:crypto';

const presets = new Set(['LOVE','MISS','SORRY','KISS','HUG','MORNING','NIGHT']);
export function valid(p) {
  return typeof p==='string' && (presets.has(p) || (p.startsWith('TEXT:') && /^[ -~]{1,80}$/.test(p.slice(5)) && p.slice(5).trim().length>0));
}

export function publish(topic,payload) {
  const {MQTT_HOST, MQTT_PORT='8883', MQTT_USERNAME, MQTT_PASSWORD, MQTT_CA_PEM}=process.env;
  if(!MQTT_HOST || !MQTT_USERNAME || !MQTT_PASSWORD) return Promise.resolve(false);
  return new Promise(resolve=>{
    let client, timer, done=false;
    function finish(ok){
      if(done)return;
      done=true;clearTimeout(timer);
      if(client)client.end(true);
      resolve(ok);
    }
    try {
      client=mqtt.connect({protocol:'mqtts',host:MQTT_HOST,port:Number(MQTT_PORT),username:MQTT_USERNAME,password:MQTT_PASSWORD,clientId:'web-'+randomUUID(),clean:true,reconnectPeriod:0,connectTimeout:5000,rejectUnauthorized:true,...(MQTT_CA_PEM?{ca:MQTT_CA_PEM.replace(/\\n/g,'\n')}:{})});
      timer=setTimeout(()=>finish(false),7000);
      client.on('error',()=>finish(false));
      client.on('close',()=>finish(false));
      client.once('connect',()=>client.publish(topic,payload,{qos:1,retain:false},err=>finish(!err)));
    }catch{finish(false);}
  });
}

export const isDevice = id => id==='PANDA_01' || id==='PANDA_02';
export const partner = id => id==='PANDA_01'?'PANDA_02':'PANDA_01';
export const isUuid = id => typeof id==='string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
export function adminClient(){
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key=process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY;
  if(!url || !key) throw Error('Missing server configuration');
  return createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
}
export function deviceAuth(request){
  const id=request.headers.get('x-device-id');
  if(!isDevice(id))return {id:null,status:401};
  const pink=process.env.PINK_DEVICE_TOKEN,blue=process.env.BLUE_DEVICE_TOKEN;
  const expected=id==='PANDA_01'?pink:blue;
  const name=id==='PANDA_01'?'PINK_DEVICE_TOKEN':'BLUE_DEVICE_TOKEN';
  if(!expected || expected.length<32 || (pink && blue && pink===blue)){
    console.warn('[device-auth] Invalid configuration for '+id+': '+(!expected?name+' missing':expected.length<32?name+' shorter than 32 characters':'device tokens must differ'));
    return {id:null,status:503};
  }
  const token=request.headers.get('authorization') || '';
  if(!token.startsWith('Bearer ') || token.length>1024)return {id:null,status:401};
  const hash=s=>createHash('sha256').update(s).digest();
  const ok=timingSafeEqual(hash(token.slice(7)),hash(expected));
  if(!ok)console.warn('[device-auth] Token mismatch for '+id);
  return {id:ok?id:null,status:ok?200:401};
}
export async function destination(db,id){
  const {data,error}=await db.from('devices').select('mqtt_topic,queue_enabled').eq('id',id).single();
  if(error || !data?.mqtt_topic)throw Error('Device configuration unavailable');
  return data;
}
