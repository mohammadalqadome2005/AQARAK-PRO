/* AQARAK's scoped portfolio, reservations, document store and reports. */
(()=>{
 'use strict';
 const en=()=>document.documentElement.lang==='en', T=(ar,eng)=>en()?eng:ar, M=v=>new Intl.NumberFormat(en()?'en-JO':'ar-JO',{style:'currency',currency:'JOD',minimumFractionDigits:3}).format(Number(v)), n=v=>Math.round(Number(v)*1000), title=()=>T('المحفظة والمشاريع والمستندات','Portfolio, projects & documents');
 const esc=window.AqExpansion.esc, e=esc;
 const label=(ar,eng)=>T(ar,eng);
 const input=(key,caption,value='',type='text',attrs='required')=>'<label>'+e(caption)+'<input name="'+key+'" type="'+type+'" value="'+e(value)+'" '+attrs+'></label>';
 const area=(key,caption,value='',attrs='')=>'<label>'+e(caption)+'<textarea name="'+key+'" '+attrs+'>'+e(value)+'</textarea></label>';
 const opt=(v,t)=>'<option value="'+e(v)+'">'+e(t)+'</option>';
 const select=(key,caption,items,optional=false)=>'<label>'+e(caption)+'<select name="'+key+'" '+(optional?'':'required')+'>'+opt('',T('اختر','Select'))+items.map(([v,t])=>opt(v,t)).join('')+'</select></label>';
 const status=v=>({active:T('نشط','Active'),completed:T('مكتمل','Completed'),cancelled:T('ملغى','Cancelled'),pending:T('قيد المراجعة','Pending'),approved:T('مقبول','Approved'),rejected:T('مرفوض','Rejected'),available:T('متاح','Available'),reserved:T('محجوز','Reserved'),sold:T('مباع','Sold'),rented:T('مؤجر','Rented'),archived:T('مؤرشف','Archived')}[v]||v);
 const button=(text,fn)=>{const b=document.createElement('button');b.type='button';b.className='secondary';b.textContent=text;b.onclick=async()=>{b.disabled=true;try{await fn()}catch(x){notify(x.message)}finally{b.disabled=false}};return b};
 const node=(tag,txt,cls)=>{const el=document.createElement(tag);if(txt!==undefined)el.textContent=txt;if(cls)el.className=cls;return el};
 const group=(host,actions)=>{if(!actions.length)return;const bar=node('div',undefined,'aq-actions');for(const [l,f] of actions)bar.append(button(l,f));host.append(bar)};
 function card(host,heading,body){const c=node('div',undefined,'card');c.append(node('h3',heading));if(body)c.append(node('p',body));host.append(c);return c}
 function localizeModal(){const buttons=modal.querySelector('#aq-form > .aq-actions');if(buttons){buttons.firstElementChild.textContent=buttons.children.length===2?T('حفظ','Save'):T('إغلاق','Close');if(buttons.children.length===2)buttons.lastElementChild.textContent=T('إلغاء','Cancel')}}
 function edit(heading,html,action,map){const user=current()?.username;aqShow(heading,html,async(d,f)=>{if(current()?.username!==user)throw Error(T('انتهت الجلسة','Session expired'));await aqCloud.workspaceWrite(action,map?await map(d,f):d)});localizeModal()}
 function update(heading,action,data){edit(heading,'<p>'+e(T('أكد العملية للحفظ.','Confirm to save.'))+'</p>',action,()=>data)}
 function download(blob,name){const url=URL.createObjectURL(blob),a=node('a');a.href=url;a.download=name;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000)}
 async function getDocument(id){const d=await aqCloud.workspaceDocument(id);const b=Uint8Array.from(atob(d.base64),c=>c.charCodeAt(0));download(new Blob([b],{type:d.media_type}),d.filename)}
 function upload(key,id){
  edit(T('إرفاق مستند','Attach document'),'<label>'+e(T('الملف (حتى 1 MiB)','File (up to 1 MiB)'))+'<input name="file" type="file" required accept="'+(key==='project_id'?'image/png,image/jpeg,image/webp':'application/pdf,image/png,image/jpeg,image/webp,text/plain,text/csv')+'"></label>','document_upload',async(d,f)=>{
   const file=f.elements.file.files[0];if(!file||file.size<1||file.size>1048576)throw Error(T('حجم الملف غير مقبول','Invalid file size'));
   const base64=await new Promise((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(r.result.split(',')[1]);r.onerror=reject;r.readAsDataURL(file)});
   return {[key]:id,filename:file.name,media_type:file.type||'text/plain',base64};
  });
 }
 function projectEdit(p){edit(T('تعديل المشروع','Edit project'),input('name',T('الاسم','Name'),p.name)+input('location',T('الموقع','Location'),p.location)+input('developer',T('المطور','Developer'),p.developer)+area('description',T('الوصف','Description'),p.description,'maxlength="2000"'),'project_edit',d=>({...d,id:p.id}))}
 function portfolioCreate(data){
  const choices=r=>data.choices.filter(x=>x.role===r).map(x=>[x.id,x.name||('#'+x.id)]);
  const props=db.properties.map(x=>[x.id,'#'+x.id+' · '+x.title]);
  edit(T('استثمار جديد','New investment'),input('title',T('العنوان','Title'),'','text','required maxlength="160"')+select('customer_account',T('العميل','Client'),choices('customer'))+select('employee_account',T('الموظف','Employee'),choices('employee'),true)+select('property_id',T('العقار','Property'),props,true)+select('project_id',T('المشروع','Project'),data.projects.map(p=>[p.id,p.name]),true)+select('contract_id',T('عقد استثماري موجود (اختياري)','Existing investment contract (optional)'),data.report.contracts.filter(c=>c.kind==='investment').map(c=>[c.id,c.title]),true)+input('commitment',T('الالتزام المستقل (JOD)','Independent commitment (JOD)'),'','number','min="0.001" step="0.001"')+'<p>'+e(T('عند اختيار عقد، يحتسب المبلغ والمدفوع من العقد نفسه.','Linked contracts use their own principal and receipts.'))+'</p>','investment_create');
 }
 function payment(i){
  const request_id=crypto.randomUUID(),balance=(n(i.commitment)-n(i.paid))/1000;
  edit(T('تسجيل مقبوضات الاستثمار','Record investment receipt'),input('amount',T('المبلغ (JOD)','Amount (JOD)'),balance,'number','required min="0.001" max="'+balance+'" step="0.001"'),'investment_payment',d=>({...d,investment_id:i.id,request_id}));
 }
 function reschedule(c){edit(T('جدول أقساط مخصص','Custom installment schedule'),'<p>'+e(T('أدخل كل قسط في سطر: YYYY-MM-DD,amount. المجموع يجب أن يساوي قيمة العقد.','One installment per line: YYYY-MM-DD,amount. Sum must equal the contract.'))+'</p>'+area('schedule',T('التواريخ والمبالغ','Dates and amounts'),c.installments.map(i=>i.due_date+','+i.amount).join('\n'),'required'),'contract_reschedule',d=>({id:c.id,schedule:d.schedule.trim().split(/\r?\n/).map(row=>{const parts=row.split(',');if(parts.length!==2||!/^\d{4}-\d{2}-\d{2}$/.test(parts[0])||!/^\d+(\.\d{1,3})?$/.test(parts[1].trim()))throw Error(T('صيغة قسط غير صحيحة','Invalid installment format'));return {due_date:parts[0],amount:parts[1].trim()}})}))}
 function report(data,host){
  const all=data.report.contracts,ind=data.report.independent_investments;
  const day=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Amman',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
  const rows=[...all.map(c=>{const paid=c.installments.reduce((s,i)=>s+n(i.paid),0),over=c.installments.filter(i=>i.due_date<day&&!c.archived_at).reduce((s,i)=>s+Math.max(0,n(i.amount)-n(i.paid)),0);return [T('عقد','Contract'),c.id,c.title,c.kind,Number(c.total),paid/1000,(n(c.total)-paid)/1000,over/1000]}),...ind.filter(i=>i.status!=='cancelled').map(i=>[T('استثمار مستقل','Independent investment'),i.id,i.title,i.status,Number(i.commitment),Number(i.paid),(n(i.commitment)-n(i.paid))/1000,0])];
  const metrics=[T('إجمالي الالتزامات','Total commitments'),T('المقبوض','Collected'),T('المتبقي','Outstanding'),T('المتأخر','Overdue')].map((k,i)=>[k,rows.reduce((s,r)=>s+n(r[4+i]),0)/1000,'JOD']);
  const cols=[T('المصدر','Source'),T('المعرف','ID'),T('العنوان','Title'),T('النوع / الحالة','Type / state'),...metrics.map(x=>x[0])].map((label,i)=>({label,width:i===2?40:22,type:i>=4?'money':i===1?'integer':'text'}));
  const d={kind:'report',lang:en()?'en':'ar',title:T('المحفظة والالتزامات المالية','Portfolio commitments'),period:T('كافة السجلات المصرح بها','All authorized records'),generated:day,columns:cols,rows,summary:metrics};
  const c=card(host,d.title,T('مبالغ العقود والاستثمار المستقل؛ ليست عمولة أو ربح المكتب.','Contract and independent investment amounts, not office commissions or profit.'));
  metrics.forEach(([k,v])=>c.append(node('p',k+': '+M(v))));
  group(c,[['CSV',()=>download(new Blob([aqExportCSV(d)],{type:'text/csv;charset=utf-8'}),'aqarak-portfolio.csv')],['Excel',()=>download(aqExportXLSX(d),'aqarak-portfolio.xlsx')],[T('طباعة / PDF','Print / PDF'),()=>aqExportPrint(d)]]);
 }
 function renderPanel(data,role){
  aqShow(title(),'<div id="aq-workspace-host"></div>');localizeModal();
  const host=document.getElementById('aq-workspace-host'),m=role==='manager',pay=m||role==='accountant';
  if(role!=='accountant'){
   const p=card(host,T('المشاريع والحجوزات','Projects and reservations'));
   if(role==='manager'||role==='customer')p.append(node('p',T('الحجز هنا طلب مشروع وليس عقد بيع أو دفعة.','Project reservations are requests, not sales contracts or payments.')));
   for(const j of data.projects){const c=card(p,j.name,[j.location,j.developer,j.description].filter(Boolean).join(' · '));
    if(m)group(c,[[T('تعديل المشروع','Edit project'),()=>projectEdit(j)],[T('إضافة صورة','Add image'),()=>upload('project_id',j.id)]]);
    for(const u of j.units){const q=card(c,u.title,status(u.status)+' · '+M(u.price));if(role==='customer'&&u.status==='available')group(q,[[T('طلب حجز','Request reservation'),()=>edit(T('طلب حجز','Request reservation'),area('note',T('ملاحظة','Note'),'','maxlength="500"'),'reservation_create',d=>({...d,property_id:u.id}))]]);}
    for(const d of data.documents.filter(x=>x.project_id===j.id))group(c,[[d.filename,()=>getDocument(d.id)]]);
   }
   for(const r of data.reservations){const c=card(p,T('طلب حجز #','Reservation #')+r.id,status(r.status)+' · #'+r.property_id+' · '+r.note);
    if(m&&r.status==='pending')group(c,['approved','rejected'].map(s=>[s==='approved'?T('قبول','Approve'):T('رفض','Reject'),()=>update(status(s),'reservation_review',{id:r.id,status:s})]));
    if(role==='customer'&&['pending','approved'].includes(r.status))group(c,[[T('إلغاء الطلب','Cancel request'),()=>update(T('إلغاء الطلب','Cancel request'),'reservation_cancel',{id:r.id})]]);
   }
  }
  const portfolio=card(host,T('المحفظة الاستثمارية','Investment portfolio'));
  if(m)group(portfolio,[[T('استثمار جديد','New investment'),()=>portfolioCreate(data)]]);
  for(const i of data.investments){const c=card(portfolio,i.title,status(i.status)+' · '+M(i.commitment)+' · '+T('محصل','Collected')+' '+M(i.paid));
   for(const r of i.receipts)c.append(node('p','#'+r.id+' · '+M(r.amount)+' · '+r.recorded_at.slice(0,10)));
   if(pay&&i.status==='active'&&!i.contract_id&&n(i.paid)<n(i.commitment))group(c,[[T('تسجيل مقبوض','Record receipt'),()=>payment(i)]]);
   if(m&&i.status==='active'){if(n(i.paid)===n(i.commitment))group(c,[[T('إكمال الاستثمار','Complete investment'),()=>update(status('completed'),'investment_status',{id:i.id,status:'completed'})]]);if(n(i.paid)===0&&!i.contract_id)group(c,[[T('إلغاء الاستثمار','Cancel investment'),()=>update(status('cancelled'),'investment_status',{id:i.id,status:'cancelled'})]])}
  }
  const docs=card(host,T('العقود والمستندات','Contracts and documents'));
  for(const c of data.report.contracts){const k=card(docs,c.title,'#'+c.id+' · '+M(c.total));
   if(m){group(k,[[T('إرفاق مستند','Attach document'),()=>upload('contract_id',c.id)]]);if(!c.archived_at&&c.installments.every(i=>n(i.paid)===0))group(k,[[T('تخصيص الأقساط','Customize installments'),()=>reschedule(c)]])}
   for(const d of data.documents.filter(x=>x.contract_id===c.id))group(k,[[d.filename+' ('+Math.ceil(d.bytes/1024)+' KiB)',()=>getDocument(d.id)]]);
  }
  report(data,host);
 }
 async function open(){const user=current();if(!['manager','employee','accountant','customer'].includes(user?.role))return;try{const data=await aqCloud.workspaceRead();if(current()?.username===user.username&&current()?.role===user.role)renderPanel(data,user.role)}catch(error){if(current()?.username===user.username)aqShow(title(),'<p role="alert">'+e(error.message)+'</p>')}}
 window.AqWorkspace={open};
})();
