import { createClient } from '@supabase/supabase-js';
import mqtt from 'mqtt';
import { randomUUID } from 'node:crypto';

export const runtime = 'nodejs';
export const maxDuration = 20;

const presets = new Set(['LOVE','MISS','SORRY','KISS','HUG','MORNING','NIGHT']);
function valid(p) {
  return typeof p==='string' && (presets.has(p) || (p.startsWith('TEXT:') && /^[ -~]{1,80}$/.test(p.slice(5)) && p.slice(5).trim().length>0));
}
function publish(topic,payload) {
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
export async function POST(request){
  const auth=request.headers.get('authorization')||'';
  if(!auth.startsWith('Bearer '))return Response.json({error:'Sign in required.'},{status:401});
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if(!url||!key)return Response.json({error:'Server configuration missing.'},{status:503});
  const token=auth.slice(7);
  const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false},global:{headers:{Authorization:'Bearer '+token}}});
  try{
    const {data:{user},error:authError}=await db.auth.getUser(token);
    if(authError||!user)return Response.json({error:'Sign in again.'},{status:401});
    let body;try{body=await request.json();}catch{return Response.json({error:'Invalid request.'},{status:400});}
    if(!valid(body?.payload))return Response.json({error:'Unsupported message.'},{status:400});
    const {data:profile,error:profileError}=await db.from('profiles').select('device_id').eq('id',user.id).maybeSingle();
    if(profileError||!['PANDA_01','PANDA_02'].includes(profile?.device_id))return Response.json({error:'Account is not authorized.'},{status:403});
    const recipient=profile.device_id==='PANDA_01'?'PANDA_02':'PANDA_01';
    const {data:device,error:deviceError}=await db.from('devices').select('mqtt_topic').eq('id',recipient).single();
    if(deviceError||!device?.mqtt_topic)return Response.json({error:'Recipient configuration missing.'},{status:503});
    const {data:row,error:saveError}=await db.from('messages').insert({sender_device:profile.device_id,recipient_device:recipient,payload:body.payload}).select('id').single();
    if(saveError||!row)return Response.json({error:'Message could not be saved.'},{status:500});
    const brokerAccepted=await publish(device.mqtt_topic,body.payload);
    return Response.json({id:row.id,brokerAccepted});
  }catch{return Response.json({error:'Request interrupted. Check message history before retrying.'},{status:500});}
}
