/* AQARAK PRO V7 — presentation only; database scopes remain authoritative. */
(()=>{
"use strict";
const Elt=(tag,cls,text)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n};
const button=(label,fn,cls="secondary")=>{const n=Elt("button",cls,label);n.type="button";n.onclick=fn;return n};
const rows=k=>Array.isArray(db[k])?db[k]:[];
const sumOf=(a,k)=>a.reduce((n,x)=>n+(Number(x[k])||0),0);
const fmt=n=>money(n);
const roleOf=()=>current()?.role||"guest";
let sortBy={public:"default",office:"default"},sortOwner="";
function syncOwner(){let u=current()?.username||"guest";if(u!==sortOwner){sortOwner=u;sortBy={public:"default",office:"default"}}}
window.aqV7SortProperties=(items,kind)=>{syncOwner();const m=sortBy[kind];return m==="default"?items:items.slice().sort((a,b)=>m==="price-low"?a.price-b.price||a.id-b.id:m==="price-high"?b.price-a.price||a.id-b.id:m==="size"?b.size-a.size||a.id-b.id:m==="new"?String(b.created||"").localeCompare(String(a.created||""))||b.id-a.id:0)};
function sortControl(kind){
 syncOwner();const grid=document.getElementById(kind==="public"?"publicgrid":"propgrid");if(!grid||grid.parentElement.querySelector(".v7-sort[data-kind='"+kind+"']"))return;
 const bar=Elt("div","v7-sort");bar.dataset.kind=kind;const label=Elt("label","", "ترتيب العقارات");const select=Elt("select");select.setAttribute("aria-label","ترتيب العقارات");for(const [v,t] of [["default","الترتيب الافتراضي"],["new","الأحدث إضافة"],["price-low","الأقل سعرًا"],["price-high","الأعلى سعرًا"],["size","الأكبر مساحة"]]){const o=Elt("option","",t);o.value=v;select.append(o)}select.value=sortBy[kind];label.append(select);bar.append(label);
 if(kind==="public"){const b=button("إعادة ضبط الفلاتر",()=>{for(const id of ["publicsearch","publiccity","aq-type","aq-max","aq-minsize","aq-rooms"]){const e=document.getElementById(id);if(e)e.value=""}const offer=document.getElementById("publicoffer");if(offer)offer.value="all";sortBy.public="default";select.value="default";aqPublicFilter()});bar.append(b)}
 select.onchange=()=>{sortBy[kind]=select.value;if(kind==="public"){publicLimit=24;publicCards(grid.dataset.only==="true")}else{propLimit=24;drawProperties()}};
 grid.before(bar);
}
function markComparison(){for(const b of document.querySelectorAll('#publicgrid button[onclick^="aqCompare("]')){const id=Number(b.getAttribute("onclick").match(/aqCompare\((\d+)\)/)?.[1]);const selected=aqCompareIds.includes(id);b.setAttribute("aria-pressed",String(selected));b.textContent=selected?"ضمن المقارنة ✓":"مقارنة"}}
function tableTools(root){
 // Reuse the existing pagination controller, so search and navigation share one state.
 cwPageTables();
 for(const wrap of root.querySelectorAll(".tablewrap")){
  if(wrap.dataset.v7Ready||wrap.closest(".v3-legacy")||wrap.closest("dialog"))continue;
  const table=wrap.querySelector("table"),body=table?.tBodies[0];if(!body||typeof table.cwFilter!=="function")continue;
  const records=[...body.rows];if(records.length<26||table.querySelector("button,input,select,textarea,a,[onclick]"))continue;
  wrap.dataset.v7Ready="true";const controls=Elt("div","v7-table-controls");const search=Elt("input");search.type="search";search.placeholder="بحث في السجلات المعروضة…";search.setAttribute("aria-label","بحث في الجدول");
  const count=Elt("span","v7-subtle");const sync=()=>{const bar=wrap.nextElementSibling;count.textContent=bar?.classList.contains("cw-page-tools")?bar.querySelector('[role="status"]')?.textContent||"":""};
  search.oninput=()=>{table.cwFilter(search.value.trim().toLowerCase());sync()};controls.append(search,count);wrap.before(controls);sync();
 }
}
function notifications(){
 const h=app.querySelector(":scope>header");if(!h||!allowed("notifications"))return;const b=h.querySelector('button.cw-link')&&[...h.querySelectorAll("button.cw-link")].find(x=>x.textContent.includes("الإشعارات"));if(!b||b.querySelector(".v7-notice-count"))return;
 const count=aqNoticeRows().length;const badge=Elt("span","v7-notice-count",String(count));b.append(badge);b.setAttribute("aria-label","الإشعارات: "+count+" تنبيه حالي");if(!count)badge.classList.add("v7-zero");
}
function roleBanner(){
 const root=app.querySelector(".v3-dashboard");if(!root||root.querySelector(".v7-role-banner"))return;const role=roleOf();const config={
 manager:["نظرة عامة على المكتب","تتبّع المخزون والصفقات والتحصيل من مساحة واحدة","التقارير","analytics"],
 employee:["يوم العمل العقاري","تابع المعاينات والطلبات والصفقات المخصصة لك","الطلبات","requests"],
 accountant:["إدارة التحصيل والمصروفات","تابع المقبوضات والعمولات وحركات الصرف","الدفعات","payments"],
 admin:["إدارة النظام","الحسابات والصلاحيات وسلامة العلاقات","الحسابات","accounts"]}[role];if(!config)return;
 const bar=Elt("section","v7-role-banner");const left=Elt("div");left.append(Elt("span","v7-eyebrow","عقارك"),Elt("h2","",config[0]),Elt("p","",config[1]));bar.append(left);if(allowed(config[3]))bar.append(button(config[2]+" ←",()=>go(config[3]),"v7-primary"));root.querySelector(".v3-title")?.after(bar);
 if(["manager","accountant"].includes(role))financePanel(root);
 if(role==="employee"){const panel=Elt("section","v7-panel");panel.append(Elt("h2","","قائمة العمل الحالية"));const req=rows("requests").filter(x=>x.status==="جديد"),ap=rows("appointments").filter(x=>x.status==="scheduled");for(const [name,items,dest] of [["طلبات جديدة",req,"requests"],["معاينات مجدولة",ap,"appointments"]]){const line=Elt("div","v7-task");line.append(Elt("span","",name),Elt("strong","",String(items.length)));if(allowed(dest))line.append(button("عرض",()=>go(dest)));panel.append(line)}root.append(panel)}
}
function financePanel(root){
 if(root.querySelector(".v7-finance"))return;const panel=Elt("section","v7-panel v7-finance");const top=Elt("div","v7-panel-head");top.append(Elt("h2","","تحليل التدفق النقدي"));const period=Elt("select");period.setAttribute("aria-label","الفترة المالية");for(const [v,t] of [["3","آخر 3 أشهر مسجلة"],["6","آخر 6 أشهر مسجلة"],["12","آخر 12 شهرًا مسجلًا"]]){const o=Elt("option","",t);o.value=v;period.append(o)}period.value="6";top.append(period);const content=Elt("div","v7-finance-content");panel.append(top,content);
 function draw(){const dates=[...rows("payments"),...rows("expenses"),...rows("payouts")].map(x=>String(x.date||"").slice(0,7)).filter(x=>/^\d{4}-\d{2}$/.test(x)).sort();const last=dates.at(-1)||day().slice(0,7),n=Number(period.value);const months=Array.from({length:n},(_,i)=>{const d=new Date(last+"-01T12:00:00");d.setMonth(d.getMonth()-n+1+i);return d.getFullYear()+"-"+String(d.getMonth()+1).padStart(2,"0")});const vals=months.map(m=>({m,in:sumOf(rows("payments").filter(x=>String(x.date).startsWith(m)),"amount"),out:sumOf([...rows("expenses"),...rows("payouts")].filter(x=>String(x.date).startsWith(m)),"amount")}));
 const cashIn=sumOf(vals,"in"),cashOut=sumOf(vals,"out");const summary=Elt("div","v7-finance-kpis");for(const [label,v] of [["المقبوضات",cashIn],["المصروفات والصرف",cashOut],["الصافي",cashIn-cashOut]]){const cell=Elt("div");cell.append(Elt("span","v7-subtle",label),Elt("strong","",fmt(v)));summary.append(cell)}
 const ns="http://www.w3.org/2000/svg",svg=document.createElementNS(ns,"svg");svg.setAttribute("viewBox","0 0 640 180");svg.setAttribute("role","img");svg.setAttribute("aria-label",vals.map(x=>x.m+" قبض "+fmt(x.in)+" صرف "+fmt(x.out)).join("؛ "));const max=Math.max(1,...vals.flatMap(x=>[x.in,x.out]));const add=(tag,attrs)=>{const e=document.createElementNS(ns,tag);for(const [k,v] of Object.entries(attrs))e.setAttribute(k,v);svg.append(e);return e};
 for(const y of [20,60,100,140])add("line",{x1:16,x2:624,y1:y,y2:y,stroke:"#30363d","stroke-dasharray":"4 4"});const pts=(key)=>vals.map((x,i)=>[18+i*604/Math.max(1,n-1),140-x[key]/max*118]);const coords=pts("in");add("path",{d:"M"+coords.map(a=>a.join(",")).join(" L")+" L622,140 L18,140 Z",fill:"#f04b14","fill-opacity":".12"});for(const [key,color] of [["in","#ff6326"],["out","#9da7b4"]]){const points=pts(key);add("polyline",{points:points.map(a=>a.join(",")).join(" "),fill:"none",stroke:color,"stroke-width":"3","stroke-linejoin":"round"});points.forEach(([x,y],i)=>{const c=add("circle",{cx:x,cy:y,r:3.7,fill:color});const t=document.createElementNS(ns,"title");t.textContent=vals[i].m+" "+fmt(vals[i][key]);c.append(t)})}vals.forEach((x,i)=>{if(n>6&&i%2&&i!==n-1)return;const t=add("text",{x:18+i*604/Math.max(1,n-1),y:166,fill:"#b7bdc6","font-size":"10","text-anchor":i===0?"start":i===n-1?"end":"middle"});t.textContent=x.m});const legend=Elt("p","v7-subtle","● المقبوضات (أحمر) · ● المصروفات والصرف (رمادي) · "+months[0]+" — "+months.at(-1));content.replaceChildren(summary,svg,legend)
 }period.onchange=draw;draw();root.querySelector(".v3-two")?.after(panel)
}
function auth(){
 const form=document.querySelector("#reg");if(form&&!form.querySelector(".v7-password-toggle")){
 const pw=form.querySelector('[name="password"]'),confirm=form.querySelector('[name="confirm_password"]');if(pw&&confirm){const hint=Elt("div","v7-auth-hint","أدخل كلمة المرور ثم أكدها.");hint.setAttribute("aria-live","polite");const update=()=>{hint.textContent=!pw.value?"أدخل كلمة المرور ثم أكدها.":pw.value.length<8?"أدخل 8 أحرف على الأقل.":!confirm.value?"أعد إدخال كلمة المرور.":pw.value===confirm.value?"كلمتا المرور متطابقتان.":"كلمتا المرور غير متطابقتين."};pw.addEventListener("input",update);confirm.addEventListener("input",update);const toggle=button("إظهار كلمات المرور",()=>{const show=pw.type==="password";pw.type=confirm.type=show?"text":"password";toggle.textContent=show?"إخفاء كلمات المرور":"إظهار كلمات المرور";toggle.setAttribute("aria-pressed",String(show))},"secondary v7-password-toggle");toggle.setAttribute("aria-pressed","false");confirm.after(hint,toggle)}}
}
let installPrompt=null;window.addEventListener("beforeinstallprompt",e=>{e.preventDefault();installPrompt=e;installControl()});window.addEventListener("appinstalled",()=>{installPrompt=null;document.querySelectorAll(".v7-install").forEach(x=>x.remove())});
function installControl(){if(matchMedia("(display-mode: standalone)").matches||navigator.standalone)return;const h=app.querySelector(".access-foot,.store-header-actions,.cw-top-tools");if(!h||h.querySelector(".v7-install"))return;h.append(button("تثبيت التطبيق",async()=>{if(installPrompt){const p=installPrompt;installPrompt=null;await p.prompt()}else notify("من قائمة المتصفح اختر تثبيت التطبيق أو إضافة إلى الشاشة الرئيسية.")},"secondary v7-install"))}
function customerOverview(){
 const store=app.querySelector(".storefront"),nav=store?.querySelector(".cw-customer-nav");if(roleOf()!=="customer"||!nav||store.querySelector(".v7-customer-overview"))return;
 const a=current(),panel=Elt("section","v7-customer-overview"),intro=Elt("div");intro.append(Elt("span","v7-eyebrow","عقارك"),Elt("h2","","مرحبًا، "+a.name),Elt("p","v7-subtle","عقاراتك المفضلة وطلباتك وعقودك في مكان واحد."));panel.append(intro);
 const links=Elt("div","v7-customer-links");const counts=[["المفضلة",rows("favorites").filter(x=>x.username===a.username).length,"favorites"],["الطلبات",rows("requests").filter(x=>x.username===a.username).length,"requests"],["العقود",rows("deals").length,"account"]];for(const [label,count,dest] of counts){const b=button("",()=>cwSelectCustomer(dest),"v7-customer-card");b.append(Elt("strong","",String(count)),Elt("span","",label));links.append(b)}panel.append(links);nav.after(panel)
}
let officeHeaderObserver=null;
function officeHeaderSize(){
 if(officeHeaderObserver){officeHeaderObserver.disconnect();officeHeaderObserver=null}
 const h=app.querySelector(':scope>.aq-office-header');
 if(!h){app.style.removeProperty('--aq-office-header-height');return}
 const sync=()=>app.style.setProperty('--aq-office-header-height',Math.ceil(h.getBoundingClientRect().height)+'px');
 sync();
 if(typeof ResizeObserver!=='undefined'){officeHeaderObserver=new ResizeObserver(sync);officeHeaderObserver.observe(h)}
}
function enhance(){officeHeaderSize();notifications();roleBanner();customerOverview();const m=app.querySelector("#main");if(m){tableTools(m);if(page==="properties")sortControl("office")}if(app.querySelector("#publicgrid")){sortControl("public");markComparison()}auth();installControl()}
const oldRender=render;render=function(...a){const result=oldRender(...a);enhance();return result};
const oldPublic=publicView;publicView=function(...a){const result=oldPublic(...a);if(result&&typeof result.then==="function")return result.then(x=>{enhance();return x});enhance();return result};
const oldCards=publicCards;publicCards=function(...a){const result=oldCards(...a);markComparison();return result};
const oldCompare=aqCompareBar;aqCompareBar=function(...a){const result=oldCompare(...a);markComparison();return result};
const oldLogin=login;login=function(...a){sortOwner="";const result=oldLogin(...a);enhance();return result};
const oldReg=registerView;registerView=function(...a){const result=oldReg(...a);enhance();return result};
})();
