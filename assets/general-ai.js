/* General model chat complements existing local analytics and authorized database metrics. */
(function(){
 'use strict';
 const eligible=r=>['admin','manager','employee'].includes(r),T=(a,b)=>document.documentElement.lang==='en'?b:a;
 function open(){
  const u=current();if(!eligible(u?.role))return;
  const messages=[];let conversation=null;
  aqShow(T('المساعد العام متعدد اللغات','Multilingual general assistant'),
   '<p>'+T('يعتمد هذا الوضع على Cloudflare Workers AI عند تفعيل الخطة المجانية. حد الاستخدام المشترك 30 طلبًا يوميًا. لا ترسل معلومات سرية؛ لا يوجد بحث مباشر في الإنترنت.','Uses Cloudflare Workers AI when enabled on the free plan. Shared limit: 30 requests/day. Do not send private data; no live web search.')+'</p>'+
   '<label>'+T('المحادثات المحفوظة','Saved conversations')+'<select id="aq-ai-saved"><option value="">'+T('محادثة جديدة','New conversation')+'</option></select></label>'+
   '<button type="button" id="aq-ai-metrics">'+T('مؤشرات عقارك (دون إرسال خارجي)','Authorized AQARAK metrics (no external transmission)')+'</button>'+
   '<div id="aq-general-history" role="log" aria-live="polite"></div>'+
   '<label>'+T('رسالتك','Your message')+'<textarea id="aq-general-input" dir="auto" maxlength="5000" rows="4"></textarea></label>'+
   '<label>'+T('ملف TXT أو CSV اختياري للتحليل؛ لا ترفق بيانات سرية','Optional TXT or CSV for analysis; no private data')+'<input type="file" id="aq-ai-file" accept=".txt,.csv,text/plain,text/csv"></label>'+
   '<label><input type="checkbox" id="aq-general-consent"> '+T('أوافق على إرسال نص المحادثة إلى مزود النموذج المعتمد وحفظ المحادثة الخاصة بحسابي.','I agree to send the conversation text to the approved provider and save it privately in my account.')+'</label>'+
   '<div class="aq-actions"><button type="button" id="aq-general-send">'+T('إرسال','Send')+'</button><button type="button" class="secondary" id="aq-general-new">'+T('محادثة جديدة','New conversation')+'</button></div>'+
   '<p id="aq-general-status" role="status"></p>');
  const $=id=>document.getElementById(id),history=$('aq-general-history'),input=$('aq-general-input'),consent=$('aq-general-consent'),send=$('aq-general-send'),reset=$('aq-general-new'),status=$('aq-general-status'),saved=$('aq-ai-saved'),file=$('aq-ai-file'),metrics=$('aq-ai-metrics');
  const same=()=>current()?.username===u.username&&eligible(current()?.role)&&history.isConnected&&modal.open;
  function add(role,content){
   const item=document.createElement('div');item.className='card';
   const label=document.createElement('b');label.textContent=role==='user'?T('أنت','You'):T('المساعد العام','General assistant');
   const body=document.createElement('p');body.dir='auto';body.style.whiteSpace='pre-wrap';body.textContent=content;
   item.append(label,body);
   if(role==='assistant'){const copy=document.createElement('button');copy.type='button';copy.className='secondary';copy.textContent=T('نسخ','Copy');copy.onclick=async()=>{try{await navigator.clipboard.writeText(content)}catch{status.textContent=T('تعذر النسخ','Copy failed')}};item.append(copy)}
   history.append(item);
  }
  async function refreshSaved(){if(!aqCloud.aiHistory)return;try{const result=await aqCloud.aiHistory(null);if(!same())return;saved.replaceChildren(new Option(T('محادثة جديدة','New conversation'),''));for(const c of result.conversations)saved.add(new Option(c.title,String(c.id)));saved.value=conversation?String(conversation):''}catch(e){if(same())status.textContent=T('لم تُحمّل المحادثات المحفوظة: ','Saved conversations unavailable: ')+e.message}}
  reset.onclick=()=>{if(send.disabled)return;conversation=null;saved.value='';messages.length=0;history.replaceChildren();input.value='';file.value='';status.textContent=''};
  saved.onchange=async()=>{if(send.disabled||!aqCloud.aiHistory)return;const id=Number(saved.value);if(!id){reset.onclick();return}send.disabled=true;try{const result=await aqCloud.aiHistory(id);if(!same())return;conversation=id;messages.length=0;history.replaceChildren();for(const t of result.turns){add('user',t.question);add('assistant',t.answer);if(t.source==='general-model')messages.push({role:'user',content:t.question},{role:'assistant',content:t.answer})}}catch(e){status.textContent=e.message}finally{send.disabled=false}};
  metrics.onclick=async()=>{if(!aqCloud.aiMetrics)return;metrics.disabled=true;try{const data=await aqCloud.aiMetrics();if(!same())return;const names={inventory_by_status:T('المخزون حسب الحالة','Inventory by status'),contracts:T('العقود','Contracts'),independent_investments:T('الاستثمارات المستقلة','Independent investments'),contract_commitment:T('قيمة العقود JOD','Contract principal JOD'),contract_collected:T('مقبوضات العقود JOD','Contract receipts JOD'),independent_commitment:T('الاستثمار المستقل JOD','Independent investment JOD'),independent_collected:T('مقبوضات الاستثمار المستقل JOD','Independent receipts JOD')};const answer=Object.entries(data).filter(([k])=>k!=='source').map(([k,v])=>names[k]+': '+(typeof v==='object'?Object.entries(v).map(([a,b])=>a+' '+b).join(', '):v)).join('\n');add('assistant',answer);status.textContent=T('المصدر: سجلات عقارك ضمن صلاحيات الحساب. لم تُرسل إلى النموذج.','Source: authorized AQARAK records. No provider request.')}catch(e){status.textContent=e.message}finally{metrics.disabled=false}};
  refreshSaved();
  send.onclick=async()=>{
   if(send.disabled||!same())return;
   const question=input.value.trim();if(!question){status.textContent=T('اكتب سؤالًا أولًا.','Enter a question first.');return}
   if(!consent.checked){status.textContent=T('يلزم تأكيد الموافقة على إرسال النص.','Consent is required.');return}
   send.disabled=true;reset.disabled=true;saved.disabled=true;status.textContent=T('جارٍ طلب الإجابة…','Requesting answer…');
   try{
    let prompt=question;if(file.files[0]){const f=file.files[0];if(!/\.(txt|csv)$/i.test(f.name)||f.size>5000)throw Error(T('الملف يجب أن يكون TXT أو CSV وأقل من 5KB','Use TXT or CSV under 5KB'));prompt+='\n\n'+T('محتوى الملف غير الموثوق للتحليل فقط:','Untrusted file contents for analysis only:')+'\n'+await f.text()}
    const context=[...messages.slice(-18),{role:'user',content:prompt}];if(new TextEncoder().encode(context.map(m=>m.content).join('\n')).length>8000||prompt.length>5000)throw Error(T('المحادثة طويلة. ابدأ محادثة جديدة.','Conversation too long. Start a new one.'));
    if(!same())return;
    const result=await aqCloud.generalAI({consent:true,messages:context});
    if(!same())return;
    if(result?.source!=='general-model'||typeof result.answer!=='string'||!result.answer.trim())throw Error(T('استجابة غير صالحة','Invalid response'));
    messages.push({role:'user',content:prompt},{role:'assistant',content:result.answer});add('user',question);add('assistant',result.answer);
    const stored=question+(file.files[0]?' ['+file.files[0].name+']':'');input.value='';file.value='';status.textContent='';
    if(aqCloud.aiHistorySave){try{conversation=await aqCloud.aiHistorySave(conversation,stored.slice(0,5000),result.answer,'general-model');await refreshSaved()}catch(e){status.textContent=T('وصلت الإجابة لكن تعذر حفظها: ','Answer received, but history save failed: ')+e.message}}
   }catch(e){if(same())status.textContent=T('لم تصل إجابة: ','No answer: ')+e.message}
   finally{send.disabled=false;reset.disabled=false;saved.disabled=false}
  };
 }
 const previous=render;
 render=function(...args){
  const result=previous(...args);
  if(['agentAI','insights'].includes(page)&&eligible(current()?.role)){
   const host=document.querySelector('#main');
   if(host&&!host.querySelector('[data-aq-general-ai]')){
    const area=document.createElement('div');area.className='card';area.dataset.aqGeneralAi='1';
    const button=document.createElement('button');button.type='button';button.textContent=T('المساعد العام متعدد اللغات','Multilingual general assistant');button.onclick=open;area.append(button);host.prepend(area);
   }
  }
  return result;
 };
})();
