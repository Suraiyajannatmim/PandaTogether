import { adminClient, deviceAuth, destination, partner, valid, isUuid, publish } from '../../../lib/server-panda';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export const maxDuration=20;

const reply=(data,status=200)=>Response.json(data,{status,headers:{'Cache-Control':'no-store'}});
export async function GET(){return reply({service:'PandaTogether device API',version:5});}

export async function POST(request){
  const {id,status}=deviceAuth(request);
  if(!id)return reply({error:status===503?'Device service configuration unavailable.':'Device authentication failed.'},status);
  let body;
  try{body=await request.json();}catch{return reply({error:'Invalid JSON.'},400);}
  if(!body || !['poll','delivered','read','send'].includes(body.action))return reply({error:'Invalid action.'},400);
  if(body.action!=='poll' && !isUuid(body.id))return reply({error:'Invalid message ID.'},400);
  try{
    const db=adminClient();
    const self=await destination(db,id);
    if(body.action==='poll'){
      const now=new Date().toISOString();
      const {error:statusError}=await db.from('device_status').update({is_online:true,last_seen:now,updated_at:now}).eq('device_id',id);
      if(statusError)throw Error('Heartbeat failed');
      if(!self.queue_enabled)return reply({enabled:false,message:null,pending:0});
      // Delivered but unread messages remain in the queue across reboot.
      const {data,error,count}=await db.from('messages').select('id,payload,created_at,delivered_at',{count:'exact'})
        .eq('recipient_device',id).eq('delivery_mode','queued').is('read_at',null)
        .order('created_at',{ascending:true}).order('id',{ascending:true}).limit(1);
      if(error)throw Error('Queue unavailable');
      return reply({enabled:true,message:data?.[0]||null,pending:count||0});
    }
    if(!self.queue_enabled)return reply({error:'Queue not enabled for this device.'},409);
    if(body.action==='send'){
      if(!valid(body.payload))return reply({error:'Unsupported payload.'},400);
      const target=partner(id);
      const device=await destination(db,target);
      const queued=device.queue_enabled===true;
      // The device generates and persists its UUID before first transmission.
      const record={id:body.id,sender_device:id,recipient_device:target,payload:body.payload,delivery_mode:queued?'queued':'legacy'};
      const {data:inserted,error}=await db.from('messages').insert(record).select('id').single();
      if(error){
        if(error.code!=='23505')throw Error('Save failed');
        const {data:prior,error:lookupError}=await db.from('messages').select('id,sender_device,recipient_device,payload,delivery_mode').eq('id',body.id).maybeSingle();
        if(lookupError||!prior||prior.sender_device!==id||prior.recipient_device!==target||prior.payload!==body.payload)return reply({error:'Message ID conflict.'},409);
        return reply({ok:true,id:prior.id,queued:prior.delivery_mode==='queued',duplicate:true});
      }
      const brokerAccepted=await publish(device.mqtt_topic,queued?'QUEUE':body.payload);
      return reply({ok:true,id:inserted.id,queued,brokerAccepted});
    }
    // Acknowledgments can affect only this authenticated device's queued inbox.
    const {data:message,error:lookupError}=await db.from('messages').select('id,sender_device,delivered_at,read_at')
      .eq('id',body.id).eq('recipient_device',id).eq('delivery_mode','queued').maybeSingle();
    if(lookupError)throw Error('Lookup failed');
    if(!message)return reply({error:'Message not found.'},404);
    const now=new Date().toISOString();
    // Idempotent, conditional updates preserve the first recorded timestamp.
    if(!message.delivered_at){
      const {error}=await db.from('messages').update({delivered_at:now}).eq('id',message.id)
        .eq('recipient_device',id).eq('delivery_mode','queued').is('delivered_at',null);
      if(error)throw Error('Delivery acknowledgment failed');
    }
    if(body.action==='delivered')return reply({ok:true,id:message.id});
    if(message.read_at)return reply({ok:true,id:message.id,duplicate:true});
    const {data:updated,error}=await db.from('messages').update({read_at:now}).eq('id',message.id)
      .eq('recipient_device',id).eq('delivery_mode','queued').is('read_at',null).select('id').maybeSingle();
    if(error)throw Error('Read acknowledgment failed');
    // Website reads the durable timestamp. The sender's LCD gets a best-effort MQTT hint.
    if(updated){
      try{const sender=await destination(db,message.sender_device);
        if(sender.queue_enabled)await publish(sender.mqtt_topic,'SEEN:'+message.id);
      }catch{/* Database acknowledgment is already durable. */}
    }
    return reply({ok:true,id:message.id,duplicate:!updated});
  }catch{return reply({error:'Device service unavailable. Retry later.'},503);}
}
