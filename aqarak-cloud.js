
const AqarakCloud = (() => {
 const base="https://zfqrrrnaoqpfiaslpfby.supabase.co", key="sb_publishable_ZAaODjSgJw6AiUg2s4ycpQ_YTk2Ziex";
 const canon=x=>JSON.stringify(x,(_k,v)=>v&&typeof v==="object"&&!Array.isArray(v)?Object.fromEntries(Object.keys(v).sort().map(k=>[k,v[k]])):v);
 const payload=db=>{const copy=JSON.parse(JSON.stringify(db));delete copy.warehouse;return copy;};
 function make({fetcher=fetch,storage=sessionStorage,status=()=>{},readDb,applyDb,refreshView=()=>{},canRefresh=()=>true}) {
 let session=null, revision=-1, baseline="", queued=null, running=null, conflict=false, refreshing=null, pulling=false, sessionEpoch=0, signingIn=false, signingOut=false;
 const sessionKey="aqarak-cloud-auth-v1";
 const setSession=s=>{session=s;try{s?storage.setItem(sessionKey,JSON.stringify(s)):storage.removeItem(sessionKey)}catch{}};
 async function request(path,{body,access}={}) {
 const response=await fetcher(base+path,{signal:typeof AbortSignal!=="undefined"&&typeof AbortSignal.timeout==="function"?AbortSignal.timeout(path.includes('/functions/v1/aqarak-general-ai')?55000:25000):undefined,method:body===undefined?"GET":"POST",headers:{apikey:key,"Content-Type":"application/json",...(access?{Authorization:"Bearer "+access}:{})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 if(response.ok&&body?.stream===true&&path==="/functions/v1/aqarak-general-ai"&&response.headers.get("Content-Type")?.includes("application/x-ndjson"))return response;
 const data=await response.json().catch(()=>null);
 if(!response.ok)throw Object.assign(Error(data?.message||data?.msg||data?.error_description||"تعذر الاتصال بالخادم"),{status:response.status});return data;
 }
 async function fresh(){
 if(!session)throw Error("سجل الدخول أولاً");
 if(session.expires_at>Date.now()/1000+45)return session.access_token;
 if(!refreshing){const epoch=sessionEpoch,old=session;refreshing=(async()=>{const data=await request("/auth/v1/token?grant_type=refresh_token",{body:{refresh_token:old.refresh_token}});if(epoch!==sessionEpoch||!session)throw Error("Session changed");setSession({...old,...data,expires_at:data.expires_at||Math.floor(Date.now()/1000)+data.expires_in});return session.access_token})().finally(()=>refreshing=null);}
 return refreshing;
 }
 async function rpc(name,body){return request("/rest/v1/rpc/"+name,{body,access:await fresh()})}
 async function pull(force=false){
 if(!session||pulling||running||queued||conflict||signingOut)return false;
 const epoch=sessionEpoch;pulling=true;try{
 const data=await rpc("aqarak_demo_read",{p_revision:force?-1:revision});
 if(!data||!Number.isSafeInteger(data.revision))throw Error("رد غير صالح");
 if(epoch!==sessionEpoch||!session||queued||running||conflict)return false;
 if(data.payload){if(!force&&!canRefresh())return false;applyDb(data.payload);baseline=canon(payload(readDb()));revision=data.revision;refreshView();}else revision=data.revision;
 status("synced","متزامن مع قاعدة البيانات · الإصدار "+revision);return true;
 }finally{pulling=false}
 }
 async function login(username,password){
 if(session||signingIn||signingOut||running||queued||pulling||refreshing)throw Error("انتظر اكتمال العملية الحالية أو سجل الخروج أولاً");
 signingIn=true;try{
 const identifier=String(username).trim().toLowerCase();
 const emailMode=identifier.includes("@");
 if(emailMode?!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(identifier):!/^[a-z0-9_.-]{3,40}$/.test(identifier))throw Error("اسم مستخدم أو بريد إلكتروني غير صالح");
 const data=await request("/auth/v1/token?grant_type=password",{body:{email:emailMode?identifier:"aqarak-"+identifier+"@example.com",password}});
 const verified=await request("/auth/v1/user",{access:data.access_token});
 const meta=verified?.app_metadata,u=meta?.aqarak_username;
 if(verified?.id!==data.user?.id||meta?.aqarak_demo!==true||typeof u!=="string"||!["admin","manager","employee","accountant","customer"].includes(meta.aqarak_role)||(!emailMode&&u!==identifier))throw Error("الحساب غير مفعّل في عقارك");
 sessionEpoch++;setSession({access_token:data.access_token,refresh_token:data.refresh_token,expires_at:data.expires_at||Math.floor(Date.now()/1000)+data.expires_in,username:u,role:meta.aqarak_role});
 revision=-1;baseline="";conflict=false;try{if(!await pull(true))throw Error("فشل تحميل البيانات");}catch(e){setSession(null);throw e}return {token:u,role:meta.aqarak_role};
 }finally{signingIn=false}
 }
 function changed(){
 if(!session||revision<0)return;
 const next=payload(readDb()), signature=canon(next);
 if(conflict){queued={next,signature};status("conflict","تعارض: نزّل نسخة التعديلات ثم أعد تحميل بيانات الخادم.");return;}
 if(signature===baseline&&!running){queued=null;return;}
 queued={next,signature};status("pending","تغييرات بانتظار الحفظ السحابي");
 Promise.resolve().then(()=>flush()).catch(()=>{});
 }
 async function flush(){
 if(running)return running;
 if(conflict)throw Error("تعارض مع تعديل جهاز آخر");
 if(!queued)return;
 running=(async()=>{while(queued&&!conflict){
 const job=queued;queued=null;
 if(job.signature===baseline)continue;
 try{
 const result=await rpc("aqarak_demo_commit",{p_expected_revision:revision,p_payload:job.next});
 if(result?.conflict){queued=queued||job;conflict=true;status("conflict","تعارض: تم الحفظ من جهاز آخر. لن تُستبدل بياناته. نزّل تعديلاتك ثم حدّث البيانات.");throw Error("تعارض مع تعديل جهاز آخر");}
 if(!Number.isSafeInteger(result?.revision)||result.revision<=revision)throw Error("الحفظ غير مؤكد");
 revision=result.revision;
 if(result.payload&&!queued){applyDb(result.payload);baseline=canon(payload(readDb()));}else baseline=job.signature;
 status("synced","تم الحفظ السحابي · الإصدار "+revision);
 }catch(e){queued=queued||job;if(!conflict)status("error","لم يتأكد الحفظ السحابي. أعد المحاولة؛ لا تغلق الصفحة.");throw e}
 }})().finally(()=>running=null);return running;
 }
 async function restore(){
 let saved;try{saved=JSON.parse(storage.getItem(sessionKey)||"null")}catch{}
 if(!saved?.access_token||!saved?.refresh_token)return null;
 if(signingIn||signingOut||session)throw Error("جلسة أخرى قيد التشغيل");signingIn=true;try{
 sessionEpoch++;setSession(saved);try{const verified=await request("/auth/v1/user",{access:await fresh()});const m=verified?.app_metadata;if(m?.aqarak_demo!==true||m.aqarak_username!==saved.username||m.aqarak_role!==saved.role)throw Error("جلسة غير صالحة");if(!await pull(true))throw Error("فشل تحميل البيانات");return {token:saved.username,role:saved.role}}catch(e){setSession(null);throw e}
 }finally{signingIn=false}
 }
 async function register({username,name,email,password,invite_code}){
 const u=String(username).trim().toLowerCase(),n=String(name).trim(),e=String(email).trim().toLowerCase();
 if(!/^[a-z0-9_.-]{3,40}$/.test(u)||!n||n.length>80||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)||password.length<8)throw Error("تحقق من البيانات وكلمة المرور");
 const data=await request("/auth/v1/signup",{body:{email:e,password,data:{aqarak_signup:"customer_v1",username:u,display_name:n,invite_code:String(invite_code||"").trim()}}});
 // The initial signup response can precede persisted trigger metadata.
 // Never use its role to grant access; the UI performs fresh password login.
 return {confirmed:!!data?.access_token};
 }
 async function inviteStaff({username,name,email,role}){await flush();return rpc("aqarak_invite_staff",{p_username:username,p_name:name,p_email:email,p_role:role});}
 async function catalog(){
 const data=await request("/rest/v1/aqarak_demo_catalog?id=eq.1&select=revision,payload");
 if(!Array.isArray(data)||!data[0]?.payload)throw Error("فشل تحميل كتالوج العقارات");return data[0];
 }
 async function logout(){
 if(signingIn||signingOut)throw Error("انتظر اكتمال العملية الحالية");signingOut=true;try{
 await flush();
 // Disable this browser's opted-in push endpoint before ending its local session.
 if(typeof navigator!=="undefined"&&navigator.serviceWorker&&typeof PushManager!=="undefined"){try{const reg=await navigator.serviceWorker.getRegistration();const sub=await reg?.pushManager.getSubscription();if(sub){try{await rpc("aqarak_push_subscription",{p_subscription:sub.toJSON(),p_enabled:false})}finally{await sub.unsubscribe()}}}catch{}}
 // Revoke this session only; other devices must remain signed in.
 const old=session;let access=old?.access_token;if(old){try{access=await fresh()}catch{}}
 await flush();
 sessionEpoch++;setSession(null);revision=-1;baseline="";queued=null;conflict=false;
 if(access){try{await request("/auth/v1/logout?scope=local",{body:{},access})}catch{}}
 }finally{signingOut=false}
 }
 async function discard(){if(running||pulling)throw Error("انتظر انتهاء العملية");const previous=queued,wasConflict=conflict;queued=null;conflict=false;try{if(!await pull(true))throw Error("تعذر استعادة البيانات")}catch(e){queued=previous;conflict=wasConflict;status(conflict?"conflict":"error","لم تتم الاستعادة؛ تغييراتك ما زالت محفوظة مؤقتًا.");throw e}}
 function contactSubscribe(onEvent){
  let socket,closed=false,beat=null,reconnect=null,refresh=null,ref=0;
  const send=(topic,event,payload)=>{if(socket?.readyState!==1)return;const id=String(++ref);socket.send(JSON.stringify({topic,event,payload,ref:id,...(event==='phx_join'?{join_ref:id}:{})}))};
  const stop=()=>{clearInterval(beat);clearTimeout(refresh);clearTimeout(reconnect);if(socket){socket.onclose=null;socket.close();socket=null}};
  async function start(){try{const token=await fresh();if(closed)return;socket=new WebSocket(base.replace(/^https:/,'wss:')+'/realtime/v1/websocket?apikey='+encodeURIComponent(key)+'&vsn=1.0.0');
   const topic='realtime:aqarak-contact-events';socket.onopen=()=>{send(topic,'phx_join',{config:{broadcast:{self:false,ack:false},presence:{enabled:false,key:''},private:false,postgres_changes:[{event:'INSERT',schema:'public',table:'aqarak_contact_events'}]},access_token:token});beat=setInterval(()=>send('phoenix','heartbeat',{}),25000);refresh=setTimeout(()=>{stop();start()},180000)};
   socket.onmessage=e=>{try{const m=JSON.parse(e.data);if(m.event==='postgres_changes')onEvent()}catch{}};
   socket.onclose=()=>{stop();if(!closed)reconnect=setTimeout(start,5000)};
  }catch{if(!closed)reconnect=setTimeout(start,5000)}}
  start();return ()=>{closed=true;stop()};
 }
 return {pushConfig:()=>rpc("aqarak_push_config",{}),pushSubscription:(subscription,enabled)=>rpc("aqarak_push_subscription",{p_subscription:subscription,p_enabled:enabled}),dueReminders:()=>rpc("aqarak_due_reminders",{}),noticeRead:id=>rpc("aqarak_notice_read",{p_id:id}),noticeSend:(recipient,role,title)=>rpc("aqarak_notice_send",{p_recipient:recipient,p_role:role,p_title:title}),aiHistory:id=>rpc("aqarak_ai_history",{p_id:id??null}),aiHistorySearch:query=>rpc("aqarak_ai_history_search",{p_query:query}),aiHistoryDelete:id=>rpc("aqarak_ai_history_delete",{p_id:id}),aiHistorySave:(id,question,answer,source)=>rpc("aqarak_ai_history_save",{p_id:id??null,p_question:question,p_answer:answer,p_source:source}),aiMetrics:()=>rpc("aqarak_ai_metrics",{}),callRead:()=>rpc("aqarak_call_read",{}),callWrite:(action,data)=>rpc("aqarak_call_write",{p_action:action,p_data:data}),contactRead:(thread=null,before=null)=>rpc("aqarak_contact_read",{p_thread:thread,p_before:before}),contactWrite:(action,data)=>rpc("aqarak_contact_write",{p_action:action,p_data:data}),contactAttachment:id=>rpc("aqarak_contact_attachment",{p_id:id}),contactSubscribe,workspaceRead:()=>rpc("aqarak_workspace_read",{}),workspaceWrite:async(action,data)=>{await flush();return rpc("aqarak_workspace_write",{p_action:action,p_data:data})},workspaceDocument:id=>rpc("aqarak_workspace_document",{p_id:id}),generalAI:async data=>request("/functions/v1/aqarak-general-ai",{body:data,access:await fresh()}),expansionRead:()=>rpc("aqarak_expansion_read",{}),expansionWrite:async(action,data)=>{await flush();return rpc("aqarak_expansion_write",{p_action:action,p_data:data})},login,register,inviteStaff,restore,catalog,changed,flush,pull,logout,discard,pending:()=>queued?.next||null,hasPending:()=>!!(queued||running||conflict),isSignedIn:()=>!!session,revision:()=>revision};
 }
 return {make,canon,payload};
})();