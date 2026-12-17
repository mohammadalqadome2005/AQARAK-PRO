// Only an authenticated scheduler invokes this function; no private content is sent.
// Free web push protocol, disabled by default. No automatic retries or paid fallback.
import webpush from 'npm:web-push@3.6.7';
Deno.serve(async req=>{
 const json=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
 const secret=Deno.env.get('AQARAK_PUSH_DISPATCH_SECRET'),pub=Deno.env.get('AQARAK_PUSH_VAPID_PUBLIC'),priv=Deno.env.get('AQARAK_PUSH_VAPID_PRIVATE'),subject=Deno.env.get('AQARAK_PUSH_VAPID_SUBJECT'),base=Deno.env.get('SUPABASE_URL'),service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
 if(req.method!=='POST')return json(405,{message:'Method not allowed'});
 if(!secret||req.headers.get('x-aqarak-dispatch')!==secret)return json(403,{message:'Not authorized'});
 if(Deno.env.get('AQARAK_PUSH_ENABLED')!=='true'||!pub||!priv||!subject||!base||!service)return json(503,{message:'Push disabled'});
 const rpc=async(name:string,body:unknown)=>{const r=await fetch(base+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(8000)});if(!r.ok)throw Error('RPC failed');return r.json().catch(()=>null)};
 try {
  await rpc('aqarak_scheduled_notices',{});
  const batch=await rpc('aqarak_push_claim',{});
  if(!Array.isArray(batch)||batch.length>10)return json(502,{message:'Invalid queue'});
  let sent=0,failed=0;
  // Generic notification; no message content, account details, financial amount or IDs leave the database.
  for(const s of batch){
   let state='failed';
   try{
    const u=new URL(s.endpoint);
    if(u.protocol!=='https:'||u.username||u.password||u.port||!['fcm.googleapis.com','updates.push.services.mozilla.com','web.push.apple.com'].includes(u.hostname))throw Error('Invalid push endpoint');
    await webpush.sendNotification({endpoint:s.endpoint,keys:s.keys},JSON.stringify({title:'AQARAK | عقارك',body:'New notification / إشعار جديد'}),{TTL:300,timeout:4000,vapidDetails:{subject,publicKey:pub,privateKey:priv}});state='sent';sent++;
   }catch(e){const code=(e as {statusCode?:number})?.statusCode;if(code===404||code===410)state='expired';failed++}
   await rpc('aqarak_push_finish',{p_subscription:s.subscription_id,p_event:s.event_id,p_status:state});
  }
  return json(200,{sent,failed});
 }catch{return json(502,{message:'Push dispatch failed'})}
});
