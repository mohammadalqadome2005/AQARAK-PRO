/* General model chat complements existing local analytics and authorized database metrics. */
(function(){
 'use strict';
 const eligible=r=>['admin','manager','employee'].includes(r),T=(a,b)=>document.documentElement.lang==='en'?b:a;
 function open(){
  const u=current();if(!eligible(u?.role))return;
  const messages=[];let conversation=null,lastQuestion='';
  aqShow(T('المساعد العام متعدد اللغات','Multilingual general assistant'),
   '<p>'+T('يعتمد هذا الوضع على Cloudflare Workers AI عند تفعيل الخطة المجانية. حد الاستخدام المشترك 30 طلبًا يوميًا. لا ترسل معلومات سرية؛ لا يوجد بحث مباشر في الإنترنت.','Uses Cloudflare Workers AI when enabled on the free plan. Shared limit: 30 requests/day. Do not send private data; no live web search.')+'</p>'+
   '<label>'+T('البحث في المحادثات','Search conversations')+'<input id="aq-ai-search" maxlength="100" type="search"></label><button type="button" class="secondary" id="aq-ai-search-go">'+T('بحث','Search')+'</button>'+
   '<label>'+T('المحادثات المحفوظة','Saved conversations')+'<select id="aq-ai-saved"><option value="">'+T('محادثة جديدة','New conversation')+'</option></select></label>'+
   '<button type="button" class="danger" id="aq-ai-delete">'+T('حذف المحادثة المحددة','Delete selected conversation')+'</button>'+
   '<button type="button" id="aq-ai-metrics">'+T('مؤشرات عقارك (دون إرسال خارجي)','Authorized AQARAK metrics (no external transmission)')+'</button>'+
   '<div id="aq-general-history" role="log" aria-live="polite"></div>'+
   '<label>'+T('رسالتك','Your message')+'<textarea id="aq-general-input" dir="auto" maxlength="5000" rows="4"></textarea></label>'+
   '<label>'+T('ملف اختياري غير سري: TXT، CSV، PDF، Word، Excel أو صورة (حتى 512KB)','Optional non-sensitive TXT, CSV, PDF, Word, Excel or image (up to 512KB)')+'<input type="file" id="aq-ai-file" accept=".txt,.csv,.pdf,.docx,.xlsx,.jpg,.jpeg,.png,.webp"></label>'+
   '<label><input type="checkbox" id="aq-general-consent"> '+T('أوافق على إرسال نص المحادثة والملف الذي اخترته إلى مزود النموذج المعتمد وحفظ المحادثة الخاصة بحسابي.','I agree to send the conversation text and selected file to the approved provider and save the conversation privately in my account.')+'</label>'+
   '<div class="aq-actions"><button type="button" class="secondary" id="aq-ai-regenerate">'+T('إعادة السؤال الأخير','Ask last question again')+'</button><button type="button" id="aq-general-send">'+T('إرسال','Send')+'</button><button type="button" class="secondary" id="aq-general-new">'+T('محادثة جديدة','New conversation')+'</button></div>'+
   '<p id="aq-general-status" role="status"></p>');
  const $=id=>document.getElementById(id),history=$('aq-general-history'),input=$('aq-general-input'),consent=$('aq-general-consent'),send=$('aq-general-send'),reset=$('aq-general-new'),status=$('aq-general-status'),saved=$('aq-ai-saved'),file=$('aq-ai-file'),metrics=$('aq-ai-metrics'),search=$('aq-ai-search'),searchGo=$('aq-ai-search-go'),del=$('aq-ai-delete');
  const same=()=>current()?.username===u.username&&eligible(current()?.role)&&history.isConnected&&modal.open;
  function add(role,content){
   const item=document.createElement('div');item.className='card';
   const label=document.createElement('b');label.textContent=role==='user'?T('أنت','You'):T('المساعد العام','General assistant');
   const body=document.createElement('p');body.dir='auto';body.style.whiteSpace='pre-wrap';body.textContent=content;
   item.append(label,body);
   if(role==='assistant'){const copy=document.createElement('button');copy.type='button';copy.className='secondary';copy.textContent=T('نسخ','Copy');copy.onclick=async()=>{try{await navigator.clipboard.writeText(content)}catch{status.textContent=T('تعذر النسخ','Copy failed')}};item.append(copy)}
   history.append(item);
  }
  async function refreshSaved(query=''){if(!aqCloud.aiHistory)return;try{const result=query&&aqCloud.aiHistorySearch?await aqCloud.aiHistorySearch(query):await aqCloud.aiHistory(null);if(!same())return;saved.replaceChildren(new Option(T('محادثة جديدة','New conversation'),''));for(const c of result.conversations)saved.add(new Option(c.title,String(c.id)));saved.value=conversation?String(conversation):''}catch(e){if(same())status.textContent=T('لم تُحمّل المحادثات المحفوظة: ','Saved conversations unavailable: ')+e.message}}
  searchGo.onclick=()=>{if(!send.disabled)refreshSaved(search.value.trim())};
  del.onclick=async()=>{if(send.disabled||!conversation||!aqCloud.aiHistoryDelete)return;const id=conversation;if(!confirm(T('حذف هذه المحادثة فقط نهائيًا؟','Permanently delete this conversation only?')))return;send.disabled=true;try{await aqCloud.aiHistoryDelete(id);send.disabled=false;reset.onclick();await refreshSaved()}catch(e){status.textContent=e.message}finally{send.disabled=false}};
  reset.onclick=()=>{if(send.disabled)return;conversation=null;lastQuestion='';saved.value='';messages.length=0;history.replaceChildren();input.value='';file.value='';status.textContent=''};
  saved.onchange=async()=>{if(send.disabled||!aqCloud.aiHistory)return;const id=Number(saved.value);if(!id){reset.onclick();return}send.disabled=true;try{const result=await aqCloud.aiHistory(id);if(!same())return;conversation=id;messages.length=0;history.replaceChildren();for(const t of result.turns){lastQuestion=t.question;add('user',t.question);add('assistant',t.answer);if(t.source==='general-model')messages.push({role:'user',content:t.question},{role:'assistant',content:t.answer})}}catch(e){status.textContent=e.message}finally{send.disabled=false}};
  metrics.onclick=async()=>{if(!aqCloud.aiMetrics)return;metrics.disabled=true;try{const data=await aqCloud.aiMetrics();if(!same())return;const names={inventory_by_status:T('المخزون حسب الحالة','Inventory by status'),contracts:T('العقود','Contracts'),independent_investments:T('الاستثمارات المستقلة','Independent investments'),contract_commitment:T('قيمة العقود JOD','Contract principal JOD'),contract_collected:T('مقبوضات العقود JOD','Contract receipts JOD'),independent_commitment:T('الاستثمار المستقل JOD','Independent investment JOD'),independent_collected:T('مقبوضات الاستثمار المستقل JOD','Independent receipts JOD')};const answer=Object.entries(data).filter(([k])=>k!=='source').map(([k,v])=>names[k]+': '+(typeof v==='object'?Object.entries(v).map(([a,b])=>a+' '+b).join(', '):v)).join('\n');add('assistant',answer);status.textContent=T('المصدر: سجلات عقارك ضمن صلاحيات الحساب. لم تُرسل إلى النموذج.','Source: authorized AQARAK records. No provider request.')}catch(e){status.textContent=e.message}finally{metrics.disabled=false}};
  $('aq-ai-regenerate').onclick=()=>{if(!send.disabled&&lastQuestion){input.value=lastQuestion;file.value='';input.focus();status.textContent=T('راجع السؤال وأرفق الملف مجددًا عند الحاجة ثم اضغط إرسال.','Review the question and reattach any file if needed, then send.')}};
  refreshSaved();
  send.onclick=async()=>{
   if(send.disabled||!same())return;
   const question=input.value.trim();if(!question){status.textContent=T('اكتب سؤالًا أولًا.','Enter a question first.');return}
   if(!consent.checked){status.textContent=T('يلزم تأكيد الموافقة على إرسال النص.','Consent is required.');return}
   send.disabled=true;reset.disabled=true;saved.disabled=true;status.textContent=T('جارٍ طلب الإجابة…','Requesting answer…');
   try{
    let prompt=question,attachment=null;if(file.files[0]){const f=file.files[0];if(/\.(txt|csv)$/i.test(f.name)){if(f.size>5000)throw Error(T('ملف TXT أو CSV أقل من 5KB','TXT or CSV must be under 5KB'));prompt+='\n\n'+T('محتوى الملف غير الموثوق للتحليل فقط:','Untrusted file contents for analysis only:')+'\n'+await f.text()}else{if(!/\.(pdf|docx|xlsx|jpe?g|png|webp)$/i.test(f.name)||!f.size||f.size>512*1024)throw Error(T('ملف غير مدعوم أو أكبر من 512KB','Unsupported file or over 512KB'));const bytes=new Uint8Array(await f.arrayBuffer());let binary='';for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));attachment={name:f.name,base64:btoa(binary)}}}
    const context=[...messages.slice(-18),{role:'user',content:prompt}];if(new TextEncoder().encode(context.map(m=>m.content).join('\n')).length>8000||prompt.length>5000)throw Error(T('المحادثة طويلة. ابدأ محادثة جديدة.','Conversation too long. Start a new one.'));
    if(!same())return;
    const result=await aqCloud.generalAI({consent:true,messages:context,...(attachment?{attachment,fileConsent:true}:{})});
    if(!same())return;
    if(result?.source!=='general-model'||typeof result.answer!=='string'||!result.answer.trim())throw Error(T('استجابة غير صالحة','Invalid response'));
    messages.push({role:'user',content:typeof result.file_context==='string'?result.file_context:prompt},{role:'assistant',content:result.answer});add('user',question);add('assistant',result.answer);
    lastQuestion=question;const stored=question+(file.files[0]?' ['+file.files[0].name+']':'');input.value='';file.value='';status.textContent=result.file_truncated?T('تم تحليل مقتطف محدود فقط من الملف بسبب حد السياق.','Only a bounded excerpt of the file was analyzed due to the context limit.'):'';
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
