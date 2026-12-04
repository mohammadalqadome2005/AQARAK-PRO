/* Premium Workspace V3. Existing business rules and cloud persistence remain authoritative. */
(()=>{
"use strict";
const icons={building:'<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M9 7h1m4 0h1M9 11h1m4 0h1M9 15h1m4 0h1M11 21v-3h2v3"/>',wallet:'<rect x="3" y="5" width="18" height="15" rx="3"/><path d="M16 10h5v5h-5a2.5 2.5 0 0 1 0-5Z"/>',chart:'<path d="M3 3v18h18M7 16l4-5 4 3 6-8"/>',users:'<circle cx="9" cy="8" r="3"/><path d="M3 20v-3a6 6 0 0 1 12 0v3m1-14a3 3 0 0 1 0 6m2 2a5 5 0 0 1 3 5"/>',calendar:'<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 10h18m-12 5h6"/>',shield:'<path d="M12 2 21 6v6c0 5-6 9-9 10-3-1-9-5-9-10V6zM8 12l3 3 5-6"/>',database:'<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14c0 4 18 4 18 0V5M3 12c0 4 18 4 18 0"/>',file:'<path d="M5 3h10l4 4v14H5zM14 3v5h5M8 13h8m-8 4h8"/>',bell:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 8-3 9h18c0-1-3-2-3-9m-8 12a2 2 0 0 0 4 0"/>',check:'<path d="m5 12 5 5L20 7"/>',search:'<circle cx="10" cy="10" r="6"/><path d="m15 15 5 5"/>'};
const icon=k=>'<span class="v3-icon" aria-hidden="true"><svg viewBox="0 0 24 24">'+(icons[k]||icons.file)+'</svg></span>';
const el=(tag,cls,txt)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(txt!==undefined)n.textContent=txt;return n};
const btn=(text,action,cls)=>{const n=el('button',cls||'',text);n.type='button';n.onclick=action;return n};
const list=(key)=>Array.isArray(db[key])?db[key]:[];
const total=(rows,key)=>rows.reduce((n,x)=>n+(Number(x[key])||0),0);
const monthKey=d=>String(d||'').slice(0,7);
const own=()=>current();
const panel=(title,body)=>{const n=el('section','v3-panel');n.append(el('h2','',title),body);return n};
const nav=(p)=>()=>{if(allowed(p))go(p)};
function metricNode(label,value,key,p,detail){
 const n=btn('',nav(p),'v3-metric');n.disabled=!allowed(p);n.append(el('span','v3-muted',label),el('strong','',String(value)),el('span','v3-muted',detail||'عرض التفاصيل'));n.prepend(makeIcon(key));return n
}
function makeIcon(k){const n=el('span');n.innerHTML=icon(k);return n.firstElementChild}
function listNode(rows){const n=el('div','v3-list');for(const [label,value,p] of rows){if(!allowed(p))continue;const b=btn('',nav(p));b.append(el('span','',label),el('b','',String(value)+' ←'));n.append(b)}if(!n.childElementCount)n.append(el('p','v3-muted','لا توجد عناصر متاحة'));return n}
function quick(rows){const n=el('div','v3-quick');for(const [label,key,action] of rows){const b=btn('',action);b.append(makeIcon(key),el('span','',label));n.append(b)}return n}
function chart(){
 const months=Array.from({length:6},(_,i)=>{const d=new Date();d.setDate(1);d.setMonth(d.getMonth()-5+i);return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')});
 const vals=months.map(m=>({m,received:total(list('payments').filter(x=>monthKey(x.date)===m),'amount'),out:total(list('expenses').filter(x=>monthKey(x.date)===m),'amount')+total(list('payouts').filter(x=>monthKey(x.date)===m),'amount')}));
 const max=Math.max(1,...vals.flatMap(x=>[x.received,x.out])), wrap=el('div'),c=el('div','v3-chart');c.setAttribute('role','img');c.setAttribute('aria-label',vals.map(x=>x.m+': قبض '+money(x.received)+'، صرف '+money(x.out)).join('؛ '));
 for(const x of vals){const g=el('div','v3-bar-group');for(const [v,cl,label] of [[x.received,'','المقبوضات'],[x.out,'expense','المصروفات والصرف']]){const b=el('span','v3-bar '+cl);b.style.height=(v?Math.max(2,100*v/max):0)+'%';b.title=label+' '+money(v);g.append(b)}g.append(el('span','v3-month',x.m));c.append(g)}
 const legend=el('div','v3-legend');legend.innerHTML='<span><i class="v3-dot"></i>المقبوضات</span><span><i class="v3-dot expense"></i>المصاريف والعمولات المصروفة</span>';wrap.append(c,legend);return wrap
}
function dashboard(r,m){
 if(m.querySelector('.v3-dashboard'))return;
 const root=el('section','v3-dashboard');root.dataset.role=r;
 const title=el('div','v3-title'),heading=el('div'),labels={manager:'مركز إدارة المكتب',employee:'مساحة العمل اليومية',accountant:'المركز المالي',admin:'مركز التحكم في النظام'};
 heading.append(el('span','v3-kicker','AQARAK PRO · V4'),el('h1','',labels[r]),el('p','v3-muted','مرحبًا، '+own().name+' · بيانات النسخة التجريبية'));title.append(heading,el('span','v3-muted',day()));root.append(title);
 const metrics=el('div','v3-metrics'),two=el('div','v3-two'),month=day().slice(0,7);
 const pm=list('payments').filter(x=>monthKey(x.date)===month),ex=list('expenses').filter(x=>monthKey(x.date)===month),po=list('payouts').filter(x=>monthKey(x.date)===month);
 const received=total(pm,'amount'),expense=total(ex,'amount')+total(po,'amount'),newReq=list('requests').filter(x=>x.status==='جديد').length;
 const todayAppointments=list('appointments').filter(x=>String(x.date||'').slice(0,10)===day()&&x.status==='scheduled').length;
 const mks=(rows)=>rows.forEach(x=>metrics.append(metricNode(...x)));
 if(r==='manager'){
  mks([['العقارات المتاحة',list('properties').filter(x=>x.status==='available').length,'building','properties','المخزون الحالي'],['المقبوضات هذا الشهر',money(received),'wallet','payments','قبض فعلي'],['الصفقات المسجلة',list('deals').length,'file','deals','جميع الفترات'],['صافي التدفق هذا الشهر',money(received-expense),'chart','finance','القبض ناقص الصرف']]);
  two.append(panel('التحصيل والصرف · آخر 6 أشهر',chart()),panel('طلبات تحتاج متابعة',listNode([['طلبات موقع جديدة',newReq,'requests'],['معاينات اليوم',todayAppointments,'appointments'],['متابعات مستحقة',aqCrmRows().filter(x=>x.follow&&x.follow<=day()).length,'crm'],['العمولات المتبقية',money(total(list('deals'),'commission')-total(list('payments'),'amount')),'payments']])));
  root.append(metrics,two,panel('إجراءات سريعة',quick([['إضافة عقار','building',()=>openForm('property')],['إضافة عميل','users',()=>openForm('customer')],['حجز معاينة','calendar',()=>openForm('appointment')],['التقارير','chart',nav('analytics')],['الموظفون','users',nav('accounts')],['الأهداف','check',nav('targets')]])));
  const staff=list('accounts').filter(x=>x.role==='employee'&&x.active).map(a=>[a.name,list('deals').filter(d=>d.employee_id===a.id).length,'commissions']);
  root.append(panel('أداء الموظفين · عدد الصفقات المسجلة',listNode(staff.slice(0,8))));
 }else if(r==='employee'){
  const crm=aqCrmRows(),comm=aqCommissionRows();
  mks([['معاينات المكتب اليوم',todayAppointments,'calendar','appointments'],['متابعات المكتب المستحقة',crm.filter(x=>x.follow&&x.follow<=day()).length,'users','crm'],['طلبات الموقع الجديدة',newReq,'bell','requests'],['عمولاتي القابلة للصرف',money(total(comm,'available')),'wallet','commissions','حسابي فقط']]);
  two.append(panel('مهام اليوم',listNode([['المعاينات',todayAppointments,'calendar'],['العملاء للمتابعة',crm.filter(x=>x.follow&&x.follow<=day()).length,'crm'],['طلبات جديدة',newReq,'requests']])),panel('إجراءات سريعة',quick([['إضافة عقار','building',()=>openForm('property')],['إضافة عميل','users',()=>openForm('customer')],['حجز معاينة','calendar',()=>openForm('appointment')]])));
  const board=el('div','v3-pipeline');for(const st of aqStages){const col=el('div','v3-stage'),rows=crm.filter(c=>c.stage===st);col.append(el('span','v3-muted',st),el('b','',String(rows.length)));for(const c of rows.slice(0,2))col.append(btn(c.name,()=>aqCrmEdit(c.id)));col.append(btn('عرض الكل ←',nav('crm')));board.append(col)}root.append(metrics,two,panel('مراحل متابعة العملاء',board));
 }else if(r==='accountant'){
  const ledger=aqCommissionRows();
  mks([['المقبوضات هذا الشهر',money(received),'wallet','payments'],['العمولات المتبقية',money(total(list('deals'),'commission')-total(list('payments'),'amount')),'file','payments','كل الفترات'],['المصاريف والصرف هذا الشهر',money(expense),'wallet','finance'],['صافي التدفق هذا الشهر',money(received-expense),'chart','finance']]);
  two.append(panel('التحصيل والصرف · آخر 6 أشهر',chart()),panel('العمليات المالية',listNode([['عمولات قابلة للصرف',money(total(ledger,'available')),'commissions'],['دفعات مسجلة',list('payments').length,'payments'],['مصروفات مسجلة',list('expenses').length,'finance'],['العقود والسندات','عرض','contracts']])));
  root.append(metrics,two,panel('إجراءات مالية سريعة',quick([['تسجيل دفعة','wallet',()=>openForm('payment')],['إضافة مصروف','file',()=>aqExpenseForm()],['صرف عمولة','users',()=>aqPayoutForm()]])));
 }else if(r==='admin'){
  const checks=integrity();
  mks([['الحسابات النشطة',list('accounts').filter(x=>x.active).length,'users','accounts'],['الأدوار المسجلة',new Set(list('accounts').map(x=>x.role)).size,'shield','settings'],['مشكلات سلامة العلاقات',checks.length,'check','schema','فحص السجلات الحالية'],['مستودع البيانات',db.warehouse?.updated?'متزامن':'غير جاهز','database','schema','حالة العرض']]);
  two.append(panel('إدارة النظام',listNode([['المستخدمون والدعوات','إدارة','accounts'],['الأمان والصلاحيات','عرض','settings'],['هندسة البيانات','عرض','schema'],['سجل النشاطات','عرض','audit']])),panel('سلامة البيانات',listNode([['علاقات تحتاج مراجعة',checks.length,'schema'],['الحسابات المعطلة',list('accounts').filter(x=>!x.active).length,'accounts'],['إشعارات سلامة النظام',aqNoticeRows().length,'notifications']])));
  root.append(metrics,two);
 }
 enhanceDashboard(r,root);
 const legacy=el('details','v3-legacy');legacy.append(el('summary','','عرض الأدوات والتفاصيل الأصلية'));for(const child of [...m.children])if(!child.classList.contains('cw-crumb'))legacy.append(child);m.append(root,legacy);
}

/* V4: compact workspaces, actual demo records only. */
function v4PropertyCard(p,action){const b=btn('',action,'v4-property-mini');const photo=el('div','v4-property-photo');photo.innerHTML=propertyPhoto(p);const body=el('div','v4-property-copy');body.append(el('strong','',p.title),el('span','v3-muted',p.area+' · '+p.type+' · '+p.size+' م²'),el('b','',money(p.price)+(p.offer==='rent'?' / شهر':'')));b.append(photo,body);return b}
function v4PropertyStrip(rows,action){const g=el('div','v4-property-strip');for(const p of rows)g.append(v4PropertyCard(p,()=>action(p)));if(!rows.length)g.append(el('p','v3-muted','لا توجد عقارات مطابقة'));return g}
function v4Breakdown(rows,key,title){const box=el('div','v4-breakdown');const counts=new Map();for(const r of rows){const k=String(r[key]||'أخرى');counts.set(k,(counts.get(k)||0)+1)}for(const [k,n] of [...counts].sort((a,b)=>b[1]-a[1])){const line=el('div','v4-breakdown-line'),label=el('div');label.append(el('span','',k),el('b','',String(n)));const track=el('div','v4-track'),bar=el('i');bar.style.width=(rows.length?n/rows.length*100:0)+'%';track.append(bar);line.append(label,track);box.append(line)}if(!rows.length)box.append(el('p','v3-muted','لا توجد سجلات'));return panel(title,box)}
function v4Notices(){const rows=aqNoticeRows(),box=el('div','v4-notice-list');for(const r of rows.slice(0,4)){const n=el('div','v4-notice');n.append(makeIcon('bell'),el('span','',r.kind+' · '+r.title));box.append(n)}if(!rows.length)box.append(el('p','v3-muted','لا توجد تنبيهات مستحقة حسب السجلات الحالية'));box.append(btn('مركز الإشعارات ('+rows.length+')',nav('notifications'),'secondary'));return panel('الإشعارات والمتابعة',box)}
function enhanceDashboard(r,root){
 const month=day().slice(0,7),row=el('div','v4-dashboard-pair');
 if(r==='manager'){
  const props=list('properties');const goal=list('goals').find(g=>g.month===month),g=el('div','v4-goals');
  if(goal){for(const [label,actual,target,fmt] of [['الصفقات',list('deals').filter(d=>monthKey(d.date)===month).length,Number(goal.sales),String],['التحصيل',total(list('payments').filter(p=>monthKey(p.date)===month),'amount'),Number(goal.commission),money]]){const line=el('div','v4-breakdown-line');line.append(el('p','',label+' · '+fmt(actual)+' / '+fmt(target)));const track=el('div','v4-track'),bar=el('i');bar.style.width=(target>0?Math.min(100,actual/target*100):0)+'%';track.append(bar);line.append(track);g.append(line)}}else g.append(el('p','v3-muted','لم يحدد هدف لهذا الشهر'));
  g.append(btn('إدارة الأهداف',nav('targets'),'secondary'));row.append(v4Breakdown(props,'type','توزيع المخزون حسب النوع'),panel('الأهداف الشهرية',g));root.append(row);
 }else if(r==='employee'){
  const crm=aqCrmRows(),appointments=list('appointments').filter(x=>x.status==='scheduled'&&String(x.date).slice(0,10)>=day()).sort((a,b)=>String(a.date).localeCompare(String(b.date))),schedule=el('div','v4-notice-list');
  for(const a of appointments.slice(0,4)){const b=btn('',nav('calendar'),'v4-schedule-row');b.append(makeIcon('calendar'),el('span','',a.title+' · '+a.customer),el('small','',String(a.date).replace('T',' ')));schedule.append(b)}
  if(!appointments.length)schedule.append(el('p','v3-muted','لا توجد معاينات قادمة مسجلة'));schedule.append(btn('فتح التقويم',nav('calendar'),'secondary'));
  const matches=el('div','v4-match');const sel=el('select');sel.setAttribute('aria-label','اختر عميلًا لمطابقة العقارات');for(const c of crm){const o=el('option','',c.name);o.value=c.id;sel.append(o)}
  const results=el('div');const draw=()=>{results.replaceChildren();const c=crm.find(c=>String(c.id)===sel.value);if(!c){results.append(el('p','v3-muted','لا يوجد عملاء للمطابقة'));return}const ps=aqMatchRows(c);results.append(v4PropertyStrip(ps.slice(0,3),()=>aqMatch(c.id)),btn('كل الاقتراحات ('+ps.length+')',()=>aqMatch(c.id),'secondary'))};sel.onchange=draw;matches.append(sel,results);draw();
  row.append(panel('تقويم المكتب · المعاينات القادمة',schedule),panel('عقارات تناسب العميل المختار',matches));root.append(row);
 }else if(r==='accountant'){
  const ex=list('expenses').filter(e=>monthKey(e.date)===month),g=el('div','v4-breakdown'),categories=new Map();for(const e of ex)categories.set(e.category||'أخرى',(categories.get(e.category||'أخرى')||0)+(Number(e.amount)||0));const sum=total(ex,'amount');for(const [name,value] of [...categories].sort((a,b)=>b[1]-a[1])){const line=el('div','v4-breakdown-line'),label=el('div');label.append(el('span','',name),el('b','',money(value)));const track=el('div','v4-track'),bar=el('i');bar.style.width=(sum>0?value/sum*100:0)+'%';track.append(bar);line.append(label,track);g.append(line)}if(!ex.length)g.append(el('p','v3-muted','لا توجد مصاريف مسجلة هذا الشهر'));g.append(btn('التقارير المالية والتصدير',nav('finance'),'secondary'));
  const ledger=aqCommissionRows(),l=listNode([['المتبقي من إجمالي العمولات',money(total(ledger,'total')-total(ledger,'received')),'payments'],['العمولات المصروفة',money(total(ledger,'paid')),'commissions'],['عمولات قابلة للصرف',money(total(ledger,'available')),'commissions']]);row.append(panel('توزيع المصاريف · الشهر الحالي',g),panel('التحصيل والعمولات',l));root.append(row)
 }else if(r==='admin'){
  const audit=el('div','v4-notice-list');for(const x of list('audit').slice(0,6)){const n=el('div','v4-notice');n.append(makeIcon('file'),el('span','',String(x.action)+' · '+(by('accounts',x.user_id)?.name||'حساب غير محدد')),el('small','',String(x.date||'').slice(0,16).replace('T',' ')));audit.append(n)}if(!audit.childElementCount)audit.append(el('p','v3-muted','لا توجد عمليات مسجلة'));audit.append(btn('سجل العمليات الكامل',nav('audit'),'secondary'));row.append(panel('آخر العمليات المسجلة',audit),v4Notices());root.append(row);return
 }
 root.append(v4Notices());
}
let workspaceObserver;
function decorateWorkspace(m,r){
 if(!m||page==='home')return;
 tabs(m,r);
 if(page==='properties'&&!m.querySelector('.v4-property-summary')){
  const row=el('section','v4-property-summary'),ps=list('properties');
  for(const [label,value] of [['إجمالي العقارات',ps.length],['متاحة',ps.filter(p=>p.status==='available').length],['محجوزة',ps.filter(p=>p.status==='reserved').length],['مباعة أو مؤجرة',ps.filter(p=>['sold','rented'].includes(p.status)).length]]){const n=el('div','v4-summary-chip');n.append(el('span','v3-muted',label),el('strong','',String(value)));row.append(n)}
  const title=m.querySelector('h1');if(title)title.after(row);
 }
}
function observeWorkspace(m,r){
 workspaceObserver?.disconnect();if(page==='home')return;
 decorateWorkspace(m,r);
 workspaceObserver=new MutationObserver(()=>{if(m.isConnected)decorateWorkspace(m,r)});
 workspaceObserver.observe(m,{childList:true});
}
function v4CustomerOverview(store){
 const a=own();if(a?.role!=='customer')return;
 let block=store.querySelector('.v4-customer-overview');
 if(!block){block=el('section','v4-customer-overview');store.querySelector('#store-list')?.before(block)}
 if(cwCustomerSection!=='home'){block.hidden=true;return}block.hidden=false;
 const fav=list('favorites').filter(f=>f.username===a.username),requests=list('requests').filter(r=>r.username===a.username);
 const available=fav.map(f=>by('properties',f.property_id)).filter(p=>p?.status==='available');
 block.replaceChildren();
 const summary=el('div','v4-customer-stat');summary.append(makeIcon('building'),el('strong','','استكشف حسب المحافظة'));const cities=el('div','v4-city-actions');for(const city of ['عمان','إربد','الزرقاء'])cities.append(btn(city,()=>browseCity(city),'secondary'));summary.append(cities);
 const f=el('div','v4-customer-stat');f.append(makeIcon('check'),el('strong','','المفضلة ('+fav.length+')'),v4PropertyStrip(available.slice(0,2),p=>aqDetails(p.id)),btn('عرض المفضلة',()=>cwSelectCustomer('favorites'),'secondary'));
 const q=el('div','v4-customer-stat');q.append(makeIcon('calendar'),el('strong','','طلباتي ('+requests.length+')'));for(const x of requests.slice(-3).reverse())q.append(el('p','',x.title+' · '+x.status));if(!requests.length)q.append(el('p','v3-muted','لا توجد طلبات بعد'));q.append(btn('متابعة الطلبات',()=>cwSelectCustomer('requests'),'secondary'));
 block.append(summary,f,q);
}

function searchBox(h){
 if(h.querySelector('.v3-page-search'))return;
 const wrap=el('div','v3-page-search'),input=el('input');input.type='search';input.placeholder='بحث في صفحات مساحة العمل...';input.setAttribute('aria-label','بحث في الصفحات المسموح بها');
 const results=el('div','v3-search-results');results.hidden=true;
 const show=()=>{const q=input.value.trim().toLowerCase();results.replaceChildren();if(!q){results.hidden=true;return}const ks=(rolePages[own()?.role]||[]).filter(k=>allowed(k)&&String(pages[k]||k).toLowerCase().includes(q));for(const k of ks.slice(0,10))results.append(btn(pages[k],nav(k)));if(!ks.length)results.append(el('p','v3-muted','لا توجد صفحات مطابقة'));results.hidden=false};
 input.addEventListener('input',show);input.addEventListener('keydown',e=>{if(e.key==='Escape'){results.hidden=true;input.blur()}if(e.key==='Enter'){const first=results.querySelector('button');if(first){e.preventDefault();first.click()}}});
 wrap.addEventListener('focusout',e=>{if(!wrap.contains(e.relatedTarget))results.hidden=true});wrap.append(input,results);h.insertBefore(wrap,h.querySelector('.cw-top-tools')||h.querySelector('.profile'));
}
function status(){
 const source=document.getElementById('aq-cloud-status'),h=app.querySelector(':scope>header,.store-header');
 if(!source||!h)return;let node=h.querySelector('.v3-status');if(!node){node=el('span','v3-status');node.setAttribute('role','status');h.append(node)}
 const kind=source.dataset.v3Kind||'';node.textContent=kind==='synced'?'متزامن سحابيًا':kind==='pending'?'جارٍ المزامنة':kind==='error'||kind==='conflict'?'تحتاج المزامنة متابعة':'';node.title=source.textContent;node.hidden=!node.textContent;
}
function tabs(m,r){
 if(m.querySelector('.v3-tabs'))return;
 const group=cwRoleGroups(r).find(g=>g[2].includes(page));if(!group||group[2].length<2)return;
 const n=el('nav','v3-tabs');n.setAttribute('aria-label',group[0]);for(const k of group[2]){const b=btn(pages[k],nav(k));if(k===page)b.setAttribute('aria-current','page');n.append(b)}
 const crumb=m.querySelector('.cw-crumb');if(crumb)crumb.after(n);else m.prepend(n)
}
function accountTabs(m){
 if(m.querySelector('.v3-account-tabs'))return;
 const form=m.querySelector('#accountform');if(!form)return;
 const cards=[...m.querySelectorAll(':scope>.card')];if(cards.length<2)return;
 const groups=[['الحسابات',[cards[1]]],['دعوة موظف',[cards[0]]],['الصلاحيات والتحكم',cards.slice(2)]].filter(x=>x[1].length),nav=el('div','v3-tabs v3-account-tabs');
 const panels=groups.map(([label,nodes])=>{const d=el('section','v3-account-tab-panel');m.append(d);d.append(...nodes);return d});
 const activate=i=>{panels.forEach((p,j)=>p.hidden=i!==j);[...nav.children].forEach((b,j)=>b.setAttribute('aria-selected',String(i===j)))};
 groups.forEach(([label],i)=>nav.append(btn(label,()=>activate(i))));m.querySelector('h1')?.after(nav);activate(0)
}
let view='grid';
function propertyToggle(m){
 const grid=m.querySelector('#propgrid');if(!grid)return;const wrap=el('div','v3-view-toggle');const a=btn('بطاقات',()=>set('grid'),'secondary'),b=btn('قائمة',()=>set('list'),'secondary');function set(v){view=v;grid.classList.toggle('v3-office-list',v==='list');a.setAttribute('aria-pressed',String(v==='grid'));b.setAttribute('aria-pressed',String(v==='list'))}wrap.append(a,b);grid.before(wrap);set(view)
}
const filters=new Map();let owner='';
const fieldIds=['search','pcity','poffer','filter','aq-crm-q','aq-fin-month','start','end','region','reportcity','jcity','jtype','publicsearch','publiccity','publicoffer','aq-type','aq-max','aq-minsize','aq-rooms'];
function scope(){return own()?.username||'guest'}
function remember(){const who=scope();if(owner!==who){filters.clear();owner=who}const values={};for(const id of fieldIds){const n=document.getElementById(id);if(n)values[id]=n.value}filters.set(who+':'+(app.querySelector('.storefront')?'store:'+cwCustomerSection:page),values)}
function restoreFilters(){const who=scope();if(owner!==who){filters.clear();owner=who}const store=!!app.querySelector('.storefront'),values=filters.get(who+':'+(store?'store:'+cwCustomerSection:page));if(!values)return;for(const [id,v] of Object.entries(values)){const n=document.getElementById(id);if(n)n.value=v}if(!store&&page==='properties'){filter=document.getElementById('filter')?.value||filter;drawProperties()}if(store&&document.getElementById('publicgrid'))aqPublicFilter()}
const oldGo=go;go=function(p){if(!allowed(p))return;remember();return oldGo(p)};
const oldRender=render;render=function(){oldRender();const r=own()?.role,m=document.getElementById('main'),h=app.querySelector(':scope>header');if(!m||!h||!cwGroups[r])return;const side=app.querySelector('.cw-nav');if(side&&!side.querySelector('.v3-brand'))side.prepend(el('span','v3-brand','AQARAK PRO · V3'));searchBox(h);status();workspaceObserver?.disconnect();if(page==='home')dashboard(r,m);else{tabs(m,r);if(page==='accounts')accountTabs(m);if(page==='properties')propertyToggle(m);observeWorkspace(m,r)}restoreFilters()};
const priorCustomer=cwSelectCustomer;cwSelectCustomer=function(section){remember();priorCustomer(section);restoreFilters();customerEnhance()};
function customerEnhance(){
 const store=app.querySelector('.storefront');if(!store)return;status();const listEl=store.querySelector('#store-list'),type=document.getElementById('aq-type');
 if(listEl&&type&&!listEl.querySelector('.v3-store-filters')){const chips=el('div','v3-store-filters');for(const opt of type.options){const b=btn(opt.value?opt.textContent:'الكل',()=>{type.value=opt.value;aqPublicFilter();sync()});b.dataset.value=opt.value;chips.append(b)}function sync(){for(const b of chips.children)b.setAttribute('aria-pressed',String(b.dataset.value===type.value))}type.addEventListener('change',sync);listEl.prepend(chips);sync()}
 v4CustomerOverview(store);const profile=store.querySelector('.cw-customer-profile');if(profile&&!profile.querySelector('.v3-profile-details')){const a=own();if(a?.role==='customer'){const d=el('div','v3-profile-details');d.append(el('p','v3-muted','اسم المستخدم: '+a.username),el('p','v3-muted','الدور: عميل'),el('p','','العقارات المفضلة: '+list('favorites').filter(f=>f.username===a.username).length),el('p','','طلبات المعاينة: '+list('requests').filter(f=>f.username===a.username).length));profile.append(d)}}
}
const priorPublic=publicView;publicView=function(...args){const result=priorPublic(...args);customerEnhance();return result};
const priorCards=publicCards;publicCards=function(...args){priorCards(...args);for(const card of document.querySelectorAll('#publicgrid .property')){const a=card.querySelector('.actions'),b=a?.querySelector('button[onclick^="aqDetails("]');if(a&&b){b.classList.add('v3-detail-button');b.textContent='عرض تفاصيل العقار';a.prepend(b)}}};
const priorDetails=aqDetails;aqDetails=function(id){priorDetails(id);if(!modal.open||own()?.role!=='customer')return;const form=modal.querySelector('form');if(!form)return;const group=el('div','v3-quick');group.append(btn('طلب معاينة',()=>{modal.close();customerAction(id,'معاينة')}),btn('المفضلة',()=>{modal.close();customerAction(id,'مفضلة')}),btn('مقارنة',()=>aqCompare(id)));form.prepend(group)};
const oldLogin=login;login=function(...args){filters.clear();owner='';const result=oldLogin(...args);const box=app.querySelector('.access-form');if(box&&!box.querySelector('.v3-auth-version'))box.prepend(el('p','v3-auth-version','AQARAK PRO V4 · Smart Workspace'));return result};
const oldRegister=registerView;registerView=function(...args){const result=oldRegister(...args);app.querySelector('#reg')?.prepend(el('p','v3-auth-version','AQARAK PRO V4'));return result};
const sourceObserver=new MutationObserver(()=>status());sourceObserver.observe(document.body,{childList:true,subtree:true,characterData:true});
/* Avoid observer feedback: only update the header when the source changes. */
sourceObserver.disconnect();
const cloudObserver=new MutationObserver(()=>status());
const cloudAttach=new MutationObserver(()=>{const n=document.getElementById('aq-cloud-status');if(n){cloudObserver.observe(n,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['data-v3-kind']});cloudAttach.disconnect();status()}});
const existing=document.getElementById('aq-cloud-status');if(existing)cloudObserver.observe(existing,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['data-v3-kind']});else cloudAttach.observe(document.body,{childList:true});
})();