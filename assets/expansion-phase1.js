/* AQARAK additive operations extension. No access to credentials or local database writes. */
(function(root,factory){
 const api=factory();
 if(typeof module==='object'&&module.exports)module.exports=api;
 else root.AqExpansion=api;
})(typeof globalThis==='object'?globalThis:this,function(){
 'use strict';
 const esc=s=>String(s??'').replace(/[&<>"']/g,ch=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
 const fils=n=>Math.round(Number(n)*1000);
 const format=n=>new Intl.NumberFormat('ar-JO',{style:'currency',currency:'JOD',minimumFractionDigits:3}).format(Number(n));
 const summary=(contracts,today)=>{
  let total=0,paid=0,overdue=0,investment=0,investmentPaid=0;
  for(const c of contracts){
   total+=fils(c.total);
   if(c.kind==='investment')investment+=fils(c.total);
   for(const i of c.installments){
    paid+=fils(i.paid);
    if(c.kind==='investment')investmentPaid+=fils(i.paid);
    if(i.due_date<today)overdue+=Math.max(0,fils(i.amount)-fils(i.paid));
   }
  }
  return {total:total/1000,paid:paid/1000,remaining:(total-paid)/1000,overdue:overdue/1000,investment:investment/1000,investmentPaid:investmentPaid/1000};
 };
 const state=(c,today)=>{
  if(c.archived_at)return 'مؤرشف';
  if(c.end_date&&c.end_date<today)return 'منتهي';
  if(c.installments.every(i=>fils(i.paid)>=fils(i.amount)))return 'مكتمل السداد';
  return 'نشط';
 };
 const roleAllowed=r=>['manager','employee','accountant','customer'].includes(r);
 const canPay=r=>['manager','accountant'].includes(r);
 const canManage=r=>r==='manager';
 return {esc,fils,format,summary,state,roleAllowed,canPay,canManage};
});
(function(){
 if(typeof window==='undefined')return;
 const A=window.AqExpansion;
 const {esc:E}=A;const T=(ar,en)=>document.documentElement.lang==='en'?en:ar;const F=n=>new Intl.NumberFormat(T('ar-JO','en-JO'),{style:'currency',currency:'JOD',minimumFractionDigits:3}).format(Number(n));const translateState=v=>({'مؤرشف':'Archived','منتهي':'Expired','مكتمل السداد':'Fully paid','نشط':'Active'}[v]||v);const localize=()=>{if(document.documentElement.lang==='en'){const a=modal.querySelector('#aq-form > .aq-actions');if(a){a.firstElementChild.textContent=a.children.length===2?'Save':'Close';if(a.children.length===2)a.lastElementChild.textContent='Cancel'}}};
 const kind=k=>({sale:T('بيع','Sale'),rent:T('إيجار','Rent'),investment:T('استثمار','Investment')}[k]||k);
 const propertyState=k=>({available:T('متاح','Available'),reserved:T('محجوز','Reserved'),sold:T('مباع','Sold'),rented:T('مؤجر','Rented'),archived:T('مؤرشف','Archived')}[k]||k);
 const button=(label,action,cls='secondary')=>{const b=document.createElement('button');b.type='button';b.className=cls;b.textContent=label;b.onclick=action;return b};
 const title=()=>T('المشاريع والعقود والأقساط','Projects, contracts & installments');
 const today=()=>{const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Amman',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date()).map(p=>[p.type,p.value]));return parts.year+'-'+parts.month+'-'+parts.day};
 function option(id,label){return '<option value="'+E(id)+'">'+E(label)+'</option>'}
 function input(name,label,type='text',value='',extra=''){return '<label>'+E(label)+'<input name="'+E(name)+'" type="'+type+'" value="'+E(value)+'" required '+extra+'></label>'}
 function select(name,label,options){return '<label>'+E(label)+'<select name="'+E(name)+'" required>'+options+'</select></label>'}
 function addActions(host,actions){
  const bar=document.createElement('div');bar.className='aq-actions';
  for(const [name,fn] of actions)bar.append(button(name,fn));host.append(bar);
 }
 function editor(label,html,action,dataMapper){
  aqShow(label,html,async(data,form)=>{
   await aqCloud.expansionWrite(action,dataMapper?dataMapper(data,form):data);
  });localize();
 }
 function contractForm(contracts){
  const available=db.deals.filter(d=>!contracts.some(c=>Number(c.deal_id)===Number(d.id)));
  if(!available.length)return aqShow(T('إنشاء خطة عقد','Create contract plan'),'<p>'+T('لا توجد صفقات بدون خطة عقد.','No deals without a contract plan.')+'</p>');
  editor(T('إنشاء خطة عقد من صفقة مسجلة','Create a contract plan from an existing deal'),
   '<p>'+T('لا تسجل الدفعة الأولى تلقائيًا كمقبوضات. جميع الدفعات تسجل بعد استلامها فعليًا.','The down payment is not collected automatically. Record payments only when actually received.')+'</p>'+
   select('deal_id',T('الصفقة','Deal'),available.map(d=>option(d.id,'#'+d.id+' · '+d.title+' · '+kind(d.kind)+' · '+F(d.amount))).join(''))+
   select('kind',T('نوع العقد','Contract type'),option('sale',T('بيع','Sale'))+option('rent',T('إيجار','Rent'))+option('investment',T('استثمار (صفقة بيع)','Investment (sale deal)')))+
   '<label>'+T('إجمالي عقد الإيجار (ليس القيمة الشهرية؛ اتركه فارغًا للبيع)','Total rent contract value (not monthly rent; leave blank for sale)')+'<input name="rental_total" type="number" min="0.001" step="0.001"></label>'+
   input('down_payment',T('الدفعة الأولى المخططة','Planned down payment'),'number','0','min="0" step="0.001"')+
   input('count',T('الأقساط بعد الدفعة الأولى','Installments after down payment'),'number','12','min="0" max="120" step="1"')+
   select('months',T('التكرار','Frequency'),option(1,T('شهري','Monthly'))+option(3,T('ربع سنوي','Quarterly'))+option(12,T('سنوي','Yearly')))+
   input('first_due',T('تاريخ أول قسط بعد الدفعة الأولى','First installment due date'),'date',today()),'contract_create');
 }
 function projectForm(){editor(T('مشروع عقاري','Real estate project'),input('name',T('اسم المشروع','Project name'),'text','','maxlength="120"')+input('location',T('الموقع','Location'),'text','','maxlength="160"')+input('developer',T('المطور العقاري','Developer'),'text','','maxlength="120"'),'project_create')}
 function linkForm(projects){
  const linked=new Set(projects.flatMap(p=>p.units.map(u=>Number(u.id))));
  const props=db.properties.filter(p=>!linked.has(Number(p.id)));
  if(!projects.length||!props.length)return aqShow(T('ربط وحدة','Link unit'),'<p>'+T('أنشئ مشروعًا أولًا وتأكد من توفر عقارات غير مرتبطة.','Create a project and ensure unlinked properties are available.')+'</p>');
  editor(T('ربط عقار موجود بمشروع','Link existing property to a project'),select('project_id',T('المشروع','Project'),projects.map(p=>option(p.id,p.name)).join(''))+select('property_id',T('العقار','Property'),props.map(p=>option(p.id,'#'+p.id+' · '+p.title)).join('')),'unit_link');
 }
 function recordPayment(i){
  const request_id=crypto.randomUUID();
  const remaining=(A.fils(i.amount)-A.fils(i.paid))/1000;
  editor(T('تسجيل دفعة فعلية','Record actual payment'), '<p>'+T('المبلغ المتبقي: ','Outstanding amount: ')+E(F(remaining))+'</p>'+input('amount',T('المبلغ المقبوض','Collected amount'),'number',remaining,'min="0.001" max="'+remaining+'" step="0.001"')+'<p>'+T('لا يغطي هذا السند عمولة المكتب. عند انقطاع الاتصال أعد المحاولة من النافذة نفسها.','This receipt excludes office commission. Retry in the same dialog if disconnected.')+'</p>','payment_record',(d,form)=>{
   // Retry the exact same payload with the same UUID if confirmation is lost.
   const field=form.elements.amount;if(field.dataset.attempt!=='1'){field.dataset.attempt='1';field.readOnly=true}
   return {installment_id:i.id,amount:d.amount,request_id};
  });
 }
 function archive(c){editor(T('أرشفة عقد','Archive contract'),'<p>'+T('سيبقى العقد وسجل الدفعات محفوظين. لن يسمح بتسجيل دفعات جديدة بعد الأرشفة.','The contract and payment history remain stored. New receipts are blocked after archiving.')+'</p>','contract_archive',()=>({contract_id:c.id}))}
 function receipt(c,t){aqDoc(T('سند تحصيل قسط #','Installment receipt #')+t.id,'<p>'+T('العقد: ','Contract: ')+E(c.id)+' · '+E(c.title)+'</p><p>'+T('المقبوض: ','Collected: ')+E(F(t.amount))+'</p><p>'+T('التسجيل: ','Recorded: ')+E(t.recorded_at)+'</p><p>'+T('سند مستقل عن عمولة المكتب.','Receipt excludes office commission.')+'</p>')}
 function printContract(c){aqDoc(T('ملخص عقد ','Contract summary ')+kind(c.kind)+' #'+c.id,'<p>'+T('مرجع الصفقة: ','Deal reference: ')+E(c.deal_id)+' · '+E(c.title)+'</p><p>'+T('القيمة: ','Value: ')+E(F(c.total))+'</p><p>'+T('بداية العقد: ','Contract start: ')+E(c.start_date)+' · '+T('النهاية: ','End: ')+E(c.end_date||'—')+'</p><h3>'+T('خطة السداد','Payment plan')+'</h3>'+c.installments.map(i=>'<p>'+E(i.due_date)+' · '+E(F(i.amount))+' · '+T('محصل ','Collected ')+E(F(i.paid))+'</p>').join(''))}
 function renderPanel(data,user){
  const r=user.role, s=A.summary(data.contracts,today());
  aqShow(title(),'<p>'+T('دفعات قيمة العقار منفصلة عن عمولات الوساطة والمصاريف الحالية.','Principal receipts are separate from brokerage commissions and existing expenses.')+'</p><div class="grid home-metrics">'+[[T('قيمة العقود','Contract value'),s.total],[T('المحصل','Collected'),s.paid],[T('المتبقي','Outstanding'),s.remaining],[T('المتأخر','Overdue'),s.overdue],[T('المحفظة الاستثمارية','Investment portfolio'),s.investment],[T('محصل الاستثمار','Investment receipts'),s.investmentPaid]].map(([k,v])=>'<div class="card"><b>'+E(k)+'</b><p>'+E(F(v))+'</p></div>').join('')+'</div><div id="aqarak-expansion-content"></div>');
  localize();const host=document.getElementById('aqarak-expansion-content');
  if(A.canManage(r))addActions(host,[[T('+ مشروع','+ Project'),projectForm],[T('ربط وحدة','Link unit'),()=>linkForm(data.projects)],[T('+ خطة عقد','+ Contract plan'),()=>contractForm(data.contracts)]]);
  if(data.projects.length){
   const h=document.createElement('h3');h.textContent=T('المشاريع والوحدات','Projects & units');host.append(h);
   for(const p of data.projects){
    const box=document.createElement('div');box.className='card';
    box.innerHTML='<h3>'+E(p.name)+'</h3><p>'+E(p.location)+' · '+E(p.developer)+'</p><p>'+p.units.length+' '+T('وحدة','units')+'</p>'+p.units.map(u=>'<p>'+E(u.title)+' · '+E(propertyState(u.status))+' · '+E(F(u.price))+'</p>').join('');host.append(box);
   }
  }
  const h=document.createElement('h3');h.textContent=T('العقود والاستثمارات','Contracts & investments');host.append(h);
  if(!data.contracts.length){const empty=document.createElement('p');empty.textContent=T('لا توجد عقود ذات خطة سداد في نطاق حسابك.','No contract plans in your account scope.');host.append(empty)}
  for(const c of data.contracts){
   const box=document.createElement('details');box.className='card';const cs=A.summary([c],today());
   box.innerHTML='<summary>'+E('#'+c.id+' · '+c.title+' · '+kind(c.kind))+' · '+E(T(A.state(c,today()),translateState(A.state(c,today()))))+'</summary><p>'+E(F(cs.total))+' · '+T('المتبقي','Outstanding')+' '+E(F(cs.remaining))+'</p><p>'+T('بداية ','Start ')+E(c.start_date)+' · '+T('نهاية','End')+' '+E(c.end_date||'—')+'</p>';
   const actions=[[T('ملخص العقد / PDF','Contract summary / PDF'),()=>printContract(c)]];
   if(A.canManage(r)&&!c.archived_at&&cs.remaining===0&&(!c.end_date||c.end_date<=today()))actions.push([T('أرشفة','Archive'),()=>archive(c)]);
   addActions(box,actions);
   for(const i of c.installments){
    const x=document.createElement('div');x.className='card';
    const balance=(A.fils(i.amount)-A.fils(i.paid))/1000;
    x.innerHTML='<p><b>'+E(i.sequence===0?T('دفعة أولى','Down payment'):T('قسط','Installment')+' '+i.sequence)+'</b> · '+E(i.due_date)+' · '+E(F(i.amount))+'</p><p>'+T('محصل ','Collected ')+E(F(i.paid))+' · '+E(balance<=0?T('مدفوع','Paid'):i.due_date<today()?T('متأخر','Overdue'):T('غير مكتمل','Outstanding'))+'</p>';
    if(A.canPay(r)&&balance>0&&!c.archived_at)x.append(button(T('تسجيل دفعة','Record payment'),()=>recordPayment(i)));
    for(const t of i.receipts)x.append(button(T('سند #','Receipt #')+t.id+' · '+F(t.amount),()=>receipt(c,t)));
    box.append(x);
   }
   host.append(box);
  }
 }
 async function open(){
  const user=current();if(!A.roleAllowed(user?.role))return;
  try{
   const data=await aqCloud.expansionRead();
   if(current()?.username!==user.username||current()?.role!==user.role)return;
   if(!Array.isArray(data?.contracts)||!Array.isArray(data?.projects))throw Error(T('استجابة غير صالحة','Invalid response'));
   renderPanel(data,user);
  }catch(e){if(current()?.username===user.username)aqShow(title(),'<p role="alert">'+T('تعذر تحميل الوحدة: ','Unable to load module: ')+E(e.message)+'</p>')}
 }
 function attach(container,label){
  if(!container||!A.roleAllowed(current()?.role)||container.querySelector('[data-expansion-entry]'))return;
  const section=document.createElement('div');section.className='card';section.dataset.expansionEntry='1';
  section.append(button(label,open));container.prepend(section);
 }
 const oldRender=render;
 render=function(...args){const result=oldRender(...args);if(['home','contracts','properties','finance','analytics'].includes(page))attach(document.querySelector('#main'),title());return result};
 const oldPublic=publicView;
 publicView=function(...args){const result=oldPublic(...args);if(current()?.role==='customer')attach(document.querySelector('.storefront main'),T('محفظتي وعقودي وأقساطي','My portfolio, contracts & installments'));return result};
})();
