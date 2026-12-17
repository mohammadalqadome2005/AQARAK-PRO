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
 const {esc:E,format:F}=A;
 const kind=k=>({sale:'بيع',rent:'إيجار',investment:'استثمار'}[k]||k);
 const propertyState=k=>({available:'متاح',reserved:'محجوز',sold:'مباع',rented:'مؤجر',archived:'مؤرشف'}[k]||k);
 const button=(label,action,cls='secondary')=>{const b=document.createElement('button');b.type='button';b.className=cls;b.textContent=label;b.onclick=action;return b};
 const title='المشاريع والعقود والأقساط';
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
  });
 }
 function contractForm(contracts){
  const available=db.deals.filter(d=>!contracts.some(c=>Number(c.deal_id)===Number(d.id)));
  if(!available.length)return aqShow('إنشاء خطة عقد','<p>لا توجد صفقات بدون خطة عقد.</p>');
  editor('إنشاء خطة عقد من صفقة مسجلة',
   '<p>لا تسجل الدفعة الأولى تلقائيًا كمقبوضات. جميع الدفعات تسجل بعد استلامها فعليًا.</p>'+
   select('deal_id','الصفقة',available.map(d=>option(d.id,'#'+d.id+' · '+d.title+' · '+kind(d.kind)+' · '+F(d.amount))).join(''))+
   select('kind','نوع العقد',option('sale','بيع')+option('rent','إيجار')+option('investment','استثمار (صفقة بيع)'))+
   '<label>إجمالي عقد الإيجار (ليس القيمة الشهرية؛ اتركه فارغًا للبيع)<input name="rental_total" type="number" min="0.001" step="0.001"></label>'+
   input('down_payment','الدفعة الأولى المخططة','number','0','min="0" step="0.001"')+
   input('count','الأقساط بعد الدفعة الأولى','number','12','min="0" max="120" step="1"')+
   select('months','التكرار',option(1,'شهري')+option(3,'ربع سنوي')+option(12,'سنوي'))+
   input('first_due','تاريخ أول قسط بعد الدفعة الأولى','date',today()),'contract_create');
 }
 function projectForm(){editor('مشروع عقاري',input('name','اسم المشروع','text','','maxlength="120"')+input('location','الموقع','text','','maxlength="160"')+input('developer','المطور العقاري','text','','maxlength="120"'),'project_create')}
 function linkForm(projects){
  const linked=new Set(projects.flatMap(p=>p.units.map(u=>Number(u.id))));
  const props=db.properties.filter(p=>!linked.has(Number(p.id)));
  if(!projects.length||!props.length)return aqShow('ربط وحدة','<p>أنشئ مشروعًا أولًا وتأكد من توفر عقارات غير مرتبطة.</p>');
  editor('ربط عقار موجود بمشروع',select('project_id','المشروع',projects.map(p=>option(p.id,p.name)).join(''))+select('property_id','العقار',props.map(p=>option(p.id,'#'+p.id+' · '+p.title)).join('')),'unit_link');
 }
 function recordPayment(i){
  const request_id=crypto.randomUUID();
  const remaining=(A.fils(i.amount)-A.fils(i.paid))/1000;
  editor('تسجيل دفعة فعلية', '<p>المبلغ المتبقي: '+E(F(remaining))+'</p>'+input('amount','المبلغ المقبوض','number',remaining,'min="0.001" max="'+remaining+'" step="0.001"')+'<p>لا يغطي هذا السند عمولة المكتب. عند انقطاع الاتصال أعد المحاولة من النافذة نفسها.</p>','payment_record',(d,form)=>{
   // Retry the exact same payload with the same UUID if confirmation is lost.
   const field=form.elements.amount;if(field.dataset.attempt!=='1'){field.dataset.attempt='1';field.readOnly=true}
   return {installment_id:i.id,amount:d.amount,request_id};
  });
 }
 function archive(c){editor('أرشفة عقد','<p>سيبقى العقد وسجل الدفعات محفوظين. لن يسمح بتسجيل دفعات جديدة بعد الأرشفة.</p>','contract_archive',()=>({contract_id:c.id}))}
 function receipt(c,t){aqDoc('سند تحصيل قسط #'+t.id,'<p>العقد: '+E(c.id)+' · '+E(c.title)+'</p><p>المقبوض: '+E(F(t.amount))+'</p><p>التسجيل: '+E(t.recorded_at)+'</p><p>سند مستقل عن عمولة المكتب.</p>')}
 function printContract(c){aqDoc('ملخص عقد '+kind(c.kind)+' #'+c.id,'<p>مرجع الصفقة: '+E(c.deal_id)+' · '+E(c.title)+'</p><p>القيمة: '+E(F(c.total))+'</p><p>بداية العقد: '+E(c.start_date)+' · النهاية: '+E(c.end_date||'—')+'</p><h3>خطة السداد</h3>'+c.installments.map(i=>'<p>'+E(i.due_date)+' · '+E(F(i.amount))+' · محصل '+E(F(i.paid))+'</p>').join(''))}
 function renderPanel(data,user){
  const r=user.role, s=A.summary(data.contracts,today());
  aqShow(title,'<p>دفعات قيمة العقار منفصلة عن عمولات الوساطة والمصاريف الحالية.</p><div class="grid home-metrics">'+[['قيمة العقود',s.total],['المحصل',s.paid],['المتبقي',s.remaining],['المتأخر',s.overdue],['المحفظة الاستثمارية',s.investment],['محصل الاستثمار',s.investmentPaid]].map(([k,v])=>'<div class="card"><b>'+E(k)+'</b><p>'+E(F(v))+'</p></div>').join('')+'</div><div id="aqarak-expansion-content"></div>');
  const host=document.getElementById('aqarak-expansion-content');
  if(A.canManage(r))addActions(host,[['+ مشروع',projectForm],['ربط وحدة',()=>linkForm(data.projects)],['+ خطة عقد',()=>contractForm(data.contracts)]]);
  if(data.projects.length){
   const h=document.createElement('h3');h.textContent='المشاريع والوحدات';host.append(h);
   for(const p of data.projects){
    const box=document.createElement('div');box.className='card';
    box.innerHTML='<h3>'+E(p.name)+'</h3><p>'+E(p.location)+' · '+E(p.developer)+'</p><p>'+p.units.length+' وحدة</p>'+p.units.map(u=>'<p>'+E(u.title)+' · '+E(propertyState(u.status))+' · '+E(F(u.price))+'</p>').join('');host.append(box);
   }
  }
  const h=document.createElement('h3');h.textContent='العقود والاستثمارات';host.append(h);
  if(!data.contracts.length){const empty=document.createElement('p');empty.textContent='لا توجد عقود ذات خطة سداد في نطاق حسابك.';host.append(empty)}
  for(const c of data.contracts){
   const box=document.createElement('details');box.className='card';const cs=A.summary([c],today());
   box.innerHTML='<summary>'+E('#'+c.id+' · '+c.title+' · '+kind(c.kind))+' · '+E(A.state(c,today()))+'</summary><p>'+E(F(cs.total))+' · المتبقي '+E(F(cs.remaining))+'</p><p>بداية '+E(c.start_date)+' · نهاية '+E(c.end_date||'—')+'</p>';
   const actions=[['ملخص العقد / PDF',()=>printContract(c)]];
   if(A.canManage(r)&&!c.archived_at&&cs.remaining===0&&(!c.end_date||c.end_date<=today()))actions.push(['أرشفة',()=>archive(c)]);
   addActions(box,actions);
   for(const i of c.installments){
    const x=document.createElement('div');x.className='card';
    const balance=(A.fils(i.amount)-A.fils(i.paid))/1000;
    x.innerHTML='<p><b>'+E(i.sequence===0?'دفعة أولى':'قسط '+i.sequence)+'</b> · '+E(i.due_date)+' · '+E(F(i.amount))+'</p><p>محصل '+E(F(i.paid))+' · '+E(balance<=0?'مدفوع':i.due_date<today()?'متأخر':'غير مكتمل')+'</p>';
    if(A.canPay(r)&&balance>0&&!c.archived_at)x.append(button('تسجيل دفعة',()=>recordPayment(i)));
    for(const t of i.receipts)x.append(button('سند #'+t.id+' · '+F(t.amount),()=>receipt(c,t)));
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
   if(!Array.isArray(data?.contracts)||!Array.isArray(data?.projects))throw Error('استجابة غير صالحة');
   renderPanel(data,user);
  }catch(e){if(current()?.username===user.username)aqShow(title,'<p role="alert">تعذر تحميل الوحدة: '+E(e.message)+'</p>')}
 }
 function attach(container,label){
  if(!container||!A.roleAllowed(current()?.role)||container.querySelector('[data-expansion-entry]'))return;
  const section=document.createElement('div');section.className='card';section.dataset.expansionEntry='1';
  section.append(button(label,open));container.prepend(section);
 }
 const oldRender=render;
 render=function(...args){const result=oldRender(...args);if(['home','contracts','properties','finance','analytics'].includes(page))attach(document.querySelector('#main'),title);return result};
 const oldPublic=publicView;
 publicView=function(...args){const result=oldPublic(...args);if(current()?.role==='customer')attach(document.querySelector('.storefront main'),'محفظتي وعقودي وأقساطي');return result};
})();
