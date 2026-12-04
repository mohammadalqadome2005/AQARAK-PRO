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
function chart(period=6){
 const dated=[...list('payments'),...list('expenses'),...list('payouts')].map(x=>monthKey(x.date)).filter(x=>/^\d{4}-\d{2}$/.test(x)).sort();const last=dated.at(-1)||day().slice(0,7);const months=Array.from({length:period},(_,i)=>{const d=new Date(last+'-01T12:00:00');d.setMonth(d.getMonth()-(period-1)+i);return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')});
 const vals=months.map(m=>({m,received:total(list('payments').filter(x=>monthKey(x.date)===m),'amount'),out:total(list('expenses').filter(x=>monthKey(x.date)===m),'amount')+total(list('payouts').filter(x=>monthKey(x.date)===m),'amount')}));
 const max=Math.max(1,...vals.flatMap(x=>[x.received,x.out])), wrap=el('div'),c=el('div','v3-chart');c.setAttribute('role','img');c.setAttribute('aria-label',vals.map(x=>x.m+': قبض '+money(x.received)+'، صرف '+money(x.out)).join('؛ '));
 for(const x of vals){const g=el('div','v3-bar-group');for(const [v,cl,label] of [[x.received,'','المقبوضات'],[x.out,'expense','المصروفات والصرف']]){const b=el('span','v3-bar '+cl);b.style.height=(v?Math.max(2,100*v/max):0)+'%';b.title=label+' '+money(v);g.append(b)}g.append(el('span','v3-month',x.m));c.append(g)}
 const legend=el('div','v3-legend');legend.innerHTML='<span><i class="v3-dot"></i>المقبوضات</span><span><i class="v3-dot expense"></i>المصاريف والعمولات المصروفة</span>';const controls=el('div','v41-control-row');for(const n of [3,6,12]){const b=btn(n+' أشهر',()=>wrap.replaceWith(chart(n)),'v41-control');b.setAttribute('aria-pressed',String(n===period));controls.append(b)}wrap.append(controls);wrap.append(el('p','v3-muted',dated.length?'الفترة: '+months[0]+' — '+months.at(-1)+' · حتى آخر حركة مالية مسجلة':'لا توجد حركات مالية مسجلة حتى الآن'),c,legend);return wrap
}
function propertyMix(){
 const rows=list('properties'),counts=new Map();for(const p of rows)counts.set(p.type,(counts.get(p.type)||0)+1);const wrap=el('div','v4-mix');for(const [name,count] of [...counts].sort((a,b)=>b[1]-a[1])){const b=btn('',()=>{go('properties')},'v4-mix-row');const line=el('span','v4-mix-label');line.append(el('span','',name),el('strong','',count+' عقار'));const track=el('span','v4-mix-track'),fill=el('span','v4-mix-fill');fill.style.width=(100*count/Math.max(1,rows.length))+'%';track.append(fill);b.append(line,track);wrap.append(b)}if(!rows.length)wrap.append(el('p','v3-muted','لا توجد عقارات مسجلة'));return wrap
}
function upcoming(){
 const rows=list('appointments').filter(a=>a.status==='scheduled'&&String(a.date).slice(0,10)>=day()).sort((a,b)=>String(a.date).localeCompare(String(b.date))).slice(0,5);
 return listNode(rows.length?rows.map(a=>[a.title,String(a.date).replace('T',' · '),'calendar']):[['لا توجد معاينات قادمة','فتح التقويم','calendar']])
}
function latestProperties(){
 const n=el('div','v4-property-grid');for(const p of list('properties').filter(x=>x.status==='available').sort((a,b)=>String(b.created||'').localeCompare(String(a.created||''))||b.id-a.id).slice(0,3)){const b=btn('',()=>go('properties'),'v4-property-preview'),picture=el('div');picture.innerHTML=propertyPhoto(p);const img=picture.querySelector('img');img.alt='صورة عقارية توضيحية';b.append(img,el('strong','',p.title),el('span','v3-muted',p.area),el('b','',money(p.price)));n.append(b)}if(!n.children.length)n.append(el('p','v3-muted','لا توجد عقارات متاحة'));return n
}
function summaryRows(rows){
 const box=el('div','v41-summary');for(const [name,value,detail] of rows){const line=el('div','v41-summary-line');const label=el('span','',name);if(detail)label.append(el('small','v3-muted',' · '+detail));line.append(label,el('strong','',String(value)));box.append(line)}return box
}
function breakdown(rows,group,label,p){
 const counts=new Map();for(const x of rows){const k=group(x)||'غير محدد';counts.set(k,(counts.get(k)||0)+1)}
 const box=el('div','v41-summary');for(const [k,n] of [...counts].sort((a,b)=>b[1]-a[1])){const line=el('div','v41-summary-line');line.append(el('span','',k),el('strong','',n+' '+label));const track=el('div','v41-progress'),bar=el('span');bar.style.width=(100*n/Math.max(rows.length,1))+'%';track.append(bar);box.append(line,track)}
 if(!rows.length)box.append(el('p','v3-muted','لا توجد سجلات لهذه الفترة'));if(p&&allowed(p))box.append(btn('عرض السجلات',nav(p),'secondary'));return box
}
function financialSummary(){
 const ledger=aqCommissionRows(),commission=total(ledger,'total'),received=total(ledger,'received'),remaining=Math.max(0,commission-received),pct=commission?100*received/commission:null;
 const n=summaryRows([['إجمالي العمولات المستحقة',money(commission)],['العمولات المحصلة',money(received)],['التحصيل المتبقي',money(remaining)],['عمولات الموظفين القابلة للصرف',money(total(ledger,'available'))],['حصة المكتب من التحصيل',money(total(ledger,'officeEarned'))]]);
 const track=el('div','v41-progress'),bar=el('span');bar.style.width=(pct===null?0:Math.min(100,pct))+'%';track.append(bar);n.append(el('p','v3-muted',pct===null?'لا توجد عمولات مسجلة':'نسبة التحصيل: '+pct.toFixed(1)+'%'),track,btn('تفاصيل الدفعات',nav('payments'),'secondary'));return n
}
function roleAnalytics(r,root){
 const grid=el('div','v41-analytics-grid');grid.dataset.role=r;
 if(r==='manager'){
  grid.append(panel('توزيع المخزون حسب المحافظة',breakdown(list('properties'),p=>by('areas',p.area_id)?.city,'عقار','properties')),panel('حالة العقارات',breakdown(list('properties'),p=>({available:'متاح',reserved:'محجوز',sold:'مباع',rented:'مؤجر',archived:'مؤرشف'})[p.status]||p.status,'عقار','properties')),panel('الصفقات حسب نوع العقد',breakdown(list('deals'),d=>d.kind==='sale'?'بيع':d.kind==='rent'?'إيجار':'غير محدد','صفقة','deals')),panel('ملخص التحصيل والعمولات',financialSummary()));
 }else if(r==='employee'){
  const rows=aqCommissionRows();
  grid.append(panel('أدائي الشخصي حسب نوع الصفقة',breakdown(rows,d=>d.kind==='sale'?'بيع':d.kind==='rent'?'إيجار':'غير محدد','صفقة','deals')),panel('عمولاتي الشخصية · جميع الفترات',summaryRows([['المستحقة',money(total(rows,'employee'))],['المصروفة',money(total(rows,'paid'))],['المتاحة للصرف',money(total(rows,'available'))],['غير المحصلة بعد',money(total(rows,'uncollected'))]])),panel('حالة معاينات المكتب',breakdown(list('appointments'),a=>({scheduled:'مجدولة',completed:'مكتملة',cancelled:'ملغاة'})[a.status]||a.status,'معاينة','appointments')));
 }else if(r==='accountant'){
  grid.append(panel('ملخص التحصيل والعمولات',financialSummary()),panel('المصروفات وحركات الصرف',summaryRows([['المصروفات المسجلة',money(total(list('expenses'),'amount'))],['العمولات المصروفة',money(total(list('payouts'),'amount'))],['عدد سندات القبض',list('payments').length],['عدد حركات الصرف',list('payouts').length]])));
 }else if(r==='admin'){
  const roles={manager:'مدير',employee:'موظف',accountant:'محاسب',admin:'مسؤول النظام',customer:'عميل'};
  grid.append(panel('الحسابات حسب الدور',breakdown(list('accounts'),a=>roles[a.role]||a.role,'حساب','accounts')),panel('حالة الحسابات وسلامة النظام',summaryRows([['حسابات نشطة',list('accounts').filter(a=>a.active).length],['حسابات معطلة',list('accounts').filter(a=>!a.active).length],['فحص العلاقات',integrity().length?integrity().length+' مشكلة':'سليم'],['مستودع البيانات المحلي',db.warehouse?.updated?'محسوب محليًا':'غير جاهز']]))); 
 }root.append(grid)
}
function dashboard(r,m){
 if(m.querySelector('.v3-dashboard'))return;
 const root=el('section','v3-dashboard');root.dataset.role=r;
 const title=el('div','v3-title'),heading=el('div'),labels={manager:'مركز إدارة المكتب',employee:'مساحة العمل اليومية',accountant:'المركز المالي',admin:'مركز التحكم في النظام'};
 heading.append(el('span','v3-kicker','AQARAK PRO · V7'),el('h1','',labels[r]),el('p','v3-muted','مرحبًا، '+own().name+' · بيانات النسخة التجريبية'));title.append(heading,el('span','v3-muted',day()));root.append(title);
 const metrics=el('div','v3-metrics'),two=el('div','v3-two'),month=day().slice(0,7);
 const pm=list('payments'),ex=list('expenses'),po=list('payouts');
 const received=total(pm,'amount'),expense=total(ex,'amount')+total(po,'amount'),newReq=list('requests').filter(x=>x.status==='جديد').length;
 const todayAppointments=list('appointments').filter(x=>String(x.date||'').slice(0,10)===day()&&x.status==='scheduled').length;
 const mks=(rows)=>rows.forEach(x=>metrics.append(metricNode(...x)));
 if(r==='manager'){
  mks([['العقارات المتاحة',list('properties').filter(x=>x.status==='available').length,'building','properties','المخزون الحالي'],['إجمالي المقبوضات',money(received),'wallet','payments','كل الفترات المسجلة'],['الصفقات المسجلة',list('deals').length,'file','deals','جميع الفترات'],['صافي التدفق النقدي',money(received-expense),'chart','finance','القبض ناقص الصرف']]);
  two.append(panel('التحصيل والصرف · حسب الفترة',chart()),panel('طلبات تحتاج متابعة',listNode([['طلبات موقع جديدة',newReq||'لا توجد','requests'],['معاينات اليوم',todayAppointments||'لا توجد','appointments'],['متابعات مستحقة',aqCrmRows().filter(x=>x.follow&&x.follow<=day()).length,'crm'],['العمولات المتبقية',money(total(list('deals'),'commission')-total(list('payments'),'amount')),'payments']])));
  root.append(metrics,two,panel('إجراءات سريعة',quick([['إضافة عقار','building',()=>openForm('property')],['إضافة عميل','users',()=>openForm('customer')],['حجز معاينة','calendar',()=>openForm('appointment')],['التقارير','chart',nav('analytics')],['الموظفون','users',nav('accounts')],['الأهداف','check',nav('targets')]])));
  const staff=list('accounts').filter(x=>x.role==='employee'&&x.active).map(a=>[a.name,list('deals').filter(d=>d.employee_id===a.id).length,'commissions']);
  root.append(panel('أداء الموظفين · عدد الصفقات المسجلة',listNode(staff.slice(0,8))),panel('توزيع العقارات حسب النوع',propertyMix()),panel('عقارات متاحة للمتابعة',latestProperties()));
 }else if(r==='employee'){
  const crm=aqCrmRows(),comm=aqCommissionRows();
  mks([['العقارات المتاحة بالمكتب',list('properties').filter(x=>x.status==='available').length,'building','properties'],['عملاء المكتب',crm.length,'users','crm'],['صفقاتي المسجلة',comm.length,'file','deals','حسب الموظف المسؤول'],['عمولاتي المسجلة',money(total(comm,'employee')),'wallet','commissions','حسابي فقط']]);
  two.append(panel('مهام اليوم',listNode([['المعاينات',todayAppointments||'لا توجد اليوم','calendar'],['العملاء للمتابعة',crm.filter(x=>x.follow&&x.follow<=day()).length,'crm'],['طلبات جديدة',newReq||'لا توجد طلبات جديدة','requests']])),panel('إجراءات سريعة',quick([['إضافة عقار','building',()=>openForm('property')],['إضافة عميل','users',()=>openForm('customer')],['حجز معاينة','calendar',()=>openForm('appointment')]])));
  const board=el('div','v3-pipeline');for(const st of aqStages){const col=el('div','v3-stage'),rows=crm.filter(c=>c.stage===st);col.append(el('span','v3-muted',st),el('b','',String(rows.length)));for(const c of rows.slice(0,2))col.append(btn(c.name,()=>aqCrmEdit(c.id)));col.append(btn('عرض الكل ←',nav('crm')));board.append(col)}root.append(metrics,two,panel('مراحل متابعة العملاء',board),panel('المعاينات القادمة',upcoming()),panel('عقارات متاحة للمتابعة',latestProperties()));
 }else if(r==='accountant'){
  const ledger=aqCommissionRows();
  mks([['إجمالي المقبوضات',money(received),'wallet','payments'],['العمولات المتبقية',money(total(list('deals'),'commission')-total(list('payments'),'amount')),'file','payments','كل الفترات'],['إجمالي المصاريف والصرف',money(expense),'wallet','finance'],['صافي التدفق النقدي',money(received-expense),'chart','finance']]);
  two.append(panel('التحصيل والصرف · حسب الفترة',chart()),panel('العمليات المالية',listNode([['عمولات قابلة للصرف',money(total(ledger,'available')),'commissions'],['دفعات مسجلة',list('payments').length,'payments'],['مصروفات مسجلة',list('expenses').length,'finance'],['العقود والسندات','عرض','contracts']])));
  root.append(metrics,two,panel('إجراءات مالية سريعة',quick([['تسجيل دفعة','wallet',()=>openForm('payment')],['إضافة مصروف','file',()=>aqExpenseForm()],['صرف عمولة','users',()=>aqPayoutForm()]])));
 }else if(r==='admin'){
  const checks=integrity();
  mks([['الحسابات النشطة',list('accounts').filter(x=>x.active).length,'users','accounts'],['الأدوار المسجلة',new Set(list('accounts').map(x=>x.role)).size,'shield','settings'],['سلامة العلاقات',checks.length?checks.length+' مشكلة':'سليمة','check','schema','فحص السجلات الحالية'],['مستودع البيانات',db.warehouse?.updated?'محسوب محليًا':'غير جاهز','database','schema','حالة العرض']]);
  two.append(panel('إدارة النظام',listNode([['المستخدمون والدعوات','إدارة','accounts'],['الأمان والصلاحيات','عرض','settings'],['هندسة البيانات','عرض','schema'],['سجل النشاطات','عرض','audit']])),panel('سلامة البيانات',listNode([['علاقات تحتاج مراجعة',checks.length||'لا توجد مشكلات','schema'],['الحسابات المعطلة',list('accounts').filter(x=>!x.active).length,'accounts'],['إشعارات سلامة النظام',aqNoticeRows().length,'notifications']])));
  root.append(metrics,two);
 }
 roleAnalytics(r,root);
 const legacy=el('details','v3-legacy');legacy.append(el('summary','','عرض الأدوات والتفاصيل الأصلية'));for(const child of [...m.children])if(!child.classList.contains('cw-crumb'))legacy.append(child);m.append(root,legacy);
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
const oldRender=render;render=function(){oldRender();const r=own()?.role,m=document.getElementById('main'),h=app.querySelector(':scope>header');if(!m||!h||!cwGroups[r])return;const side=app.querySelector('.cw-nav');if(side&&!side.querySelector('.v3-brand'))side.prepend(el('span','v3-brand','AQARAK PRO · V7'));searchBox(h);status();if(page==='home')dashboard(r,m);else{tabs(m,r);if(page==='accounts')accountTabs(m);if(page==='properties')propertyToggle(m)}restoreFilters()};
const priorCustomer=cwSelectCustomer;cwSelectCustomer=function(section){remember();priorCustomer(section);restoreFilters();customerEnhance()};
function customerEnhance(){
 const store=app.querySelector('.storefront');if(!store)return;status();const listEl=store.querySelector('#store-list'),type=document.getElementById('aq-type');
 if(listEl&&type&&!listEl.querySelector('.v3-store-filters')){const chips=el('div','v3-store-filters');for(const opt of type.options){const b=btn(opt.value?opt.textContent:'الكل',()=>{type.value=opt.value;aqPublicFilter();sync()});b.dataset.value=opt.value;chips.append(b)}function sync(){for(const b of chips.children)b.setAttribute('aria-pressed',String(b.dataset.value===type.value))}type.addEventListener('change',sync);listEl.prepend(chips);sync()}
 const profile=store.querySelector('.cw-customer-profile');if(profile&&own()?.role==='customer'&&!profile.querySelector('.v41-customer-stats')){const a=own(),c=list('customers').find(x=>x.account===a.username),rs=list('requests').filter(x=>x.username===a.username),fs=list('favorites').filter(x=>x.username===a.username),ds=c?list('deals').filter(x=>x.customer_id===c.id):[];const stats=el('div','v41-customer-stats');for(const [label,value,section] of [['المفضلة',fs.length,'favorites'],['طلباتي',rs.length,'requests'],['عقودي المسجلة',ds.length,'account']]){const b=btn('',()=>cwSelectCustomer(section),'v41-customer-stat');b.append(el('span','',label),el('strong','',value||'لا توجد'));stats.append(b)}profile.append(stats)}
 const profileDetails=profile;if(profileDetails&&!profileDetails.querySelector('.v3-profile-details')){const a=own();if(a?.role==='customer'){const d=el('div','v3-profile-details');d.append(el('p','v3-muted','اسم المستخدم: '+a.username),el('p','v3-muted','الدور: عميل'),el('p','','العقارات المفضلة: '+list('favorites').filter(f=>f.username===a.username).length),el('p','','طلبات المعاينة: '+list('requests').filter(f=>f.username===a.username).length));profile.append(d)}}
}
const priorPublic=publicView;publicView=function(...args){const result=priorPublic(...args);if(result&&typeof result.then==='function')return result.then(value=>{customerEnhance();return value});customerEnhance();return result};
const priorCards=publicCards;publicCards=function(...args){priorCards(...args);for(const card of document.querySelectorAll('#publicgrid .property')){const a=card.querySelector('.actions'),b=a?.querySelector('button[onclick^="aqDetails("]');if(a&&b){b.classList.add('v3-detail-button');b.textContent='عرض تفاصيل العقار';a.prepend(b)}}};
const priorDetails=aqDetails;aqDetails=function(id){priorDetails(id);if(!modal.open||own()?.role!=='customer')return;const form=modal.querySelector('form');if(!form)return;const group=el('div','v3-quick');group.append(btn('طلب معاينة',()=>{modal.close();customerAction(id,'معاينة')}),btn('المفضلة',()=>{modal.close();customerAction(id,'مفضلة')}),btn('مقارنة',()=>aqCompare(id)));form.prepend(group)};
const oldLogin=login;login=function(...args){filters.clear();owner='';const result=oldLogin(...args);const box=app.querySelector('.access-form');if(box&&!box.querySelector('.v3-auth-version'))box.prepend(el('p','v3-auth-version','AQARAK PRO V7 · Premium Workspace'));return result};
const oldRegister=registerView;registerView=function(...args){const result=oldRegister(...args);app.querySelector('#reg')?.prepend(el('p','v3-auth-version','AQARAK PRO V7'));return result};
const sourceObserver=new MutationObserver(()=>status());sourceObserver.observe(document.body,{childList:true,subtree:true,characterData:true});
/* Avoid observer feedback: only update the header when the source changes. */
sourceObserver.disconnect();
const cloudObserver=new MutationObserver(()=>status());
const cloudAttach=new MutationObserver(()=>{const n=document.getElementById('aq-cloud-status');if(n){cloudObserver.observe(n,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['data-v3-kind']});cloudAttach.disconnect();status()}});
const existing=document.getElementById('aq-cloud-status');if(existing)cloudObserver.observe(existing,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['data-v3-kind']});else cloudAttach.observe(document.body,{childList:true});
})();