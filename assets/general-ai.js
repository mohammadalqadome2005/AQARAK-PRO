/* General model chat complements, rather than replaces, the existing local analytics. */
(function(){
 'use strict';
 const eligible=r=>['admin','manager','employee'].includes(r);
 function open(){
  const u=current();if(!eligible(u?.role))return;
  const messages=[];
  aqShow('المساعد العام متعدد اللغات',
   '<p>يعتمد هذا الوضع على Cloudflare Workers AI عند تفعيل الخطة المجانية. حد الاستخدام المشترك 30 طلبًا يوميًا. لا يرسل بيانات المكتب تلقائيًا، ولا يتيح البحث الحالي في الإنترنت. لا تدخل أسماء العملاء أو أرقامهم أو أي معلومات سرية.</p>'+
   '<div id="aq-general-history" role="log" aria-live="polite"></div>'+
   '<label>رسالتك<textarea id="aq-general-input" dir="auto" maxlength="5000" rows="4"></textarea></label>'+
   '<label><input type="checkbox" id="aq-general-consent"> أوافق على إرسال نص المحادثة إلى مزود النموذج المعتمد.</label>'+
   '<div class="aq-actions"><button type="button" id="aq-general-send">إرسال</button><button type="button" class="secondary" id="aq-general-new">محادثة جديدة</button></div>'+
   '<p id="aq-general-status" role="status"></p>');
  const history=document.getElementById('aq-general-history'),input=document.getElementById('aq-general-input'),consent=document.getElementById('aq-general-consent'),send=document.getElementById('aq-general-send'),reset=document.getElementById('aq-general-new'),status=document.getElementById('aq-general-status');
  const same=()=>current()?.username===u.username&&eligible(current()?.role)&&history.isConnected&&modal.open;
  function add(role,content){
   const item=document.createElement('div');item.className='card';
   const label=document.createElement('b');label.textContent=role==='user'?'أنت':'المساعد العام';
   const body=document.createElement('p');body.dir='auto';body.style.whiteSpace='pre-wrap';body.textContent=content;
   item.append(label,body);
   if(role==='assistant'){const copy=document.createElement('button');copy.type='button';copy.className='secondary';copy.textContent='نسخ';copy.onclick=async()=>{try{await navigator.clipboard.writeText(content)}catch{status.textContent='تعذر النسخ'}};item.append(copy)}
   history.append(item);
  }
  reset.onclick=()=>{if(send.disabled)return;messages.length=0;history.replaceChildren();input.value='';status.textContent=''};
  send.onclick=async()=>{
   if(send.disabled||!same())return;
   const question=input.value.trim();if(!question){status.textContent='اكتب سؤالًا أولًا.';return}
   if(!consent.checked){status.textContent='يلزم تأكيد الموافقة على إرسال النص.';return}
   const context=[...messages.slice(-18),{role:'user',content:question}];if(new TextEncoder().encode(context.map(m=>m.content).join('\n')).length>8000){status.textContent='المحادثة طويلة. ابدأ محادثة جديدة.';return}
   send.disabled=true;reset.disabled=true;status.textContent='جارٍ طلب الإجابة…';
   try{
    const result=await aqCloud.generalAI({consent:true,messages:context});
    if(!same())return;
    if(result?.source!=='general-model'||typeof result.answer!=='string'||!result.answer.trim())throw Error('استجابة غير صالحة');
    messages.push({role:'user',content:question},{role:'assistant',content:result.answer});add('user',question);add('assistant',result.answer);input.value='';status.textContent='';
   }catch(e){if(same())status.textContent='لم تصل إجابة: '+e.message}
   finally{send.disabled=false;reset.disabled=false}
  };
 }
 const previous=render;
 render=function(...args){
  const result=previous(...args);
  if(['agentAI','insights'].includes(page)&&eligible(current()?.role)){
   const host=document.querySelector('#main');
   if(host&&!host.querySelector('[data-aq-general-ai]')){
    const area=document.createElement('div');area.className='card';area.dataset.aqGeneralAi='1';
    const button=document.createElement('button');button.type='button';button.textContent='المساعد العام متعدد اللغات';button.onclick=open;area.append(button);host.prepend(area);
   }
  }
  return result;
 };
})();
