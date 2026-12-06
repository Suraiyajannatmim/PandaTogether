import { createClient } from '@supabase/supabase-js';
import { adminClient, valid, publish, destination } from '../../../lib/server-panda';

export const runtime = 'nodejs';
export const maxDuration = 20;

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
    const device=await destination(db,recipient);
    const queued=device.queue_enabled===true;
    const message={sender_device:profile.device_id,recipient_device:recipient,payload:body.payload};
    // Legacy devices keep the existing user-scoped insert and MQTT behavior.
    const writer=queued?adminClient():db;
    if(queued)message.delivery_mode='queued';
    const {data:row,error:saveError}=await writer.from('messages').insert(message).select('id').single();
    if(saveError||!row)return Response.json({error:'Message could not be saved.'},{status:500});
    const brokerAccepted=await publish(device.mqtt_topic,queued?'QUEUE':body.payload);
    return Response.json({id:row.id,brokerAccepted,queued});
  }catch{return Response.json({error:'Request interrupted. Check message history before retrying.'},{status:500});}
}
