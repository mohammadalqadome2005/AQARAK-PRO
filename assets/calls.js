/* Peer to peer WebRTC: private signaling, explicit permissions, no recording. */
(()=>{
 const T=(a,b)=>document.documentElement.lang==='en'?b:a;
 async function open(thread,mode){
  const user=current();let pc=null,local=null,id=null,busy=false,closed=false,timer=null,remoteSet=false;
  aqShow(T('المكالمات','Calls'),'<div id="aq-call-host"></div>');
  const root=document.getElementById('aq-call-host'),status=document.createElement('p'),history=document.createElement('div'),controls=document.createElement('div');
  const remote=document.createElement('video'),preview=document.createElement('video');
  for(const v of [remote,preview]){v.autoplay=true;v.playsInline=true;v.controls=true;v.style.maxWidth='100%';v.hidden=true}preview.muted=true;
  root.append(status,preview,remote,controls,history);
  function button(label,fn){const b=document.createElement('button');b.type='button';b.className='secondary';b.textContent=label;b.onclick=async()=>{b.disabled=true;try{await fn()}catch(x){status.textContent=x.message;await finish(false)}finally{b.disabled=false}};return b}
  async function finish(send=true){if(send&&id)try{await aqCloud.callWrite('end',{id})}catch{};pc?.close();local?.getTracks().forEach(t=>t.stop());pc=null;local=null;id=null;preview.srcObject=null;remote.srcObject=null;preview.hidden=true;remote.hidden=true;remoteSet=false}
  async function setup(m){local=await navigator.mediaDevices.getUserMedia({audio:true,video:m==='video'});if(closed){local.getTracks().forEach(t=>t.stop());throw Error(T('أغلقت المكالمة','Call closed'))}
   preview.srcObject=local;preview.hidden=m!=='video';
   pc=new RTCPeerConnection({iceServers:location.hostname==='127.0.0.1'||location.hostname==='localhost'?[]:[{urls:'stun:stun.cloudflare.com:3478'}]});local.getTracks().forEach(t=>pc.addTrack(t,local));
   pc.ontrack=e=>{remote.srcObject=e.streams[0];remote.hidden=false;remote.play().catch(()=>{})};
   pc.onconnectionstatechange=()=>{if(pc)status.textContent=T('حالة الاتصال: ','Connection: ')+pc.connectionState;if(pc?.connectionState==='failed')finish(true)};
  }
  async function gather(){if(pc.iceGatheringState==='complete')return;await new Promise(resolve=>{const done=()=>{clearTimeout(wait);pc?.removeEventListener('icegatheringstatechange',check);resolve()};const check=()=>{if(pc?.iceGatheringState==='complete')done()};const wait=setTimeout(done,6000);pc.addEventListener('icegatheringstatechange',check)})}
  async function start(){await setup(mode);await pc.setLocalDescription(await pc.createOffer());await gather();id=(await aqCloud.callWrite('start',{thread_id:thread,mode,offer:pc.localDescription.sdp})).id;status.textContent=T('جارٍ الاتصال','Ringing');await refresh()}
  async function accept(c){id=c.id;await setup(c.mode);await pc.setRemoteDescription({type:'offer',sdp:c.offer});remoteSet=true;await pc.setLocalDescription(await pc.createAnswer());await gather();await aqCloud.callWrite('accept',{id,answer:pc.localDescription.sdp});await refresh()}
  controls.append(button(T('إنهاء','Hang up'),async()=>{await finish(true);await refresh()}),button(T('الميكروفون تشغيل/إيقاف','Toggle microphone'),()=>local?.getAudioTracks().forEach(t=>t.enabled=!t.enabled)),button(T('الكاميرا تشغيل/إيقاف','Toggle camera'),()=>local?.getVideoTracks().forEach(t=>t.enabled=!t.enabled)));
  const titles={ringing:T('رنين','Ringing'),accepted:T('مقبولة','Accepted'),ended:T('منتهية','Ended'),rejected:T('مرفوضة','Rejected')};
  async function refresh(){if(busy||closed)return;busy=true;try{const calls=await aqCloud.callRead();if(closed)return;history.replaceChildren();for(const c of calls){const p=document.createElement('p');p.textContent='#'+c.id+' · '+c.mode+' · '+titles[c.state]+' · '+new Date(c.started_at).toLocaleString();history.append(p);
    if(c.state==='ringing'&&!id&&dataActor===c.callee){p.append(button(T('قبول','Accept'),()=>accept(c)),button(T('رفض','Reject'),async()=>{await aqCloud.callWrite('reject',{id:c.id});await refresh()}))}
    if(c.id===id){if(c.state==='accepted'&&pc&&!remoteSet&&c.answer){await pc.setRemoteDescription({type:'answer',sdp:c.answer});remoteSet=true}if(['ended','rejected'].includes(c.state)){status.textContent=titles[c.state];await finish(false)}}}
   }catch(x){if(!closed)status.textContent=x.message}finally{busy=false}}
  const dataActor=(await aqCloud.contactRead()).actor;
  function close(){if(closed)return;closed=true;clearInterval(timer);finish(current()?.username===user?.username)}
  timer=setInterval(()=>{if(!root.isConnected||!modal.open||current()?.username!==user?.username)close();else refresh()},2000);modal.addEventListener('close',()=>{if(!root.isConnected||!modal.open)close()},{once:true});
  if(thread&&mode){try{await start()}catch(x){status.textContent=x.message;await finish(false)}}else await refresh()
 }
 window.AqCalls={open};
})();
