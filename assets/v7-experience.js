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

/* Bilingual UI, fixed dark appearance and scope-aware local assistant. */
(()=>{
"use strict";
const dictionary=new Map("عقارك|Aqarak\nمنصة إدارة وتسويق العقارات|Real estate management and marketing\nكل عقار يبدأ بخطوة.|Every property starts with a step.\nاكتشف فرصًا جديدة، وأدر علاقاتك وصفقاتك بثقة من مكان واحد.|Discover opportunities and manage relationships and deals in one place.\nعقارات الأردن|Jordan properties\nتحليلات وتقارير|Analytics and reports\nإدارة صفقات وعمولات|Deals and commissions\nتسجيل الدخول|Sign in\nسجّل الدخول للوصول إلى لوحتك حسب صلاحيتك.|Sign in to access your authorized workspace.\nاسم المستخدم أو البريد الإلكتروني|Username or email\nكلمة المرور|Password\nإظهار|Show\nإخفاء|Hide\nإظهار كلمة المرور|Show password\nإخفاء كلمة المرور|Hide password\nدخول إلى النظام|Sign in\nجارٍ الدخول…|Signing in…\nدخول|Sign in\nتصفح العقارات|Browse properties\nإنشاء حساب عميل جديد|Create a customer account\nإنشاء حساب عميل|Create a customer account\nإنشاء حساب|Create account\nإنشاء الحساب|Create account\nجارٍ إنشاء الحساب…|Creating account…\nالبريد الإلكتروني|Email address\nالاسم الكامل|Full name\nاسم المستخدم|Username\nاسم المستخدم (English)|Username (English)\nتأكيد كلمة المرور|Confirm password\nكلمتا المرور غير متطابقتين|Passwords do not match\n8 أحرف على الأقل|At least 8 characters\n8 أحرف على الأقل. لا تستخدم كلمة مرور تستعملها في حساب آخر.|At least 8 characters. Do not reuse a password from another account.\nرمز الدعوة|Invitation code\nلدي دعوة موظف من الإدارة|I have a staff invitation\nأوافق على استخدام المنصة للعرض التجريبي فقط.|I agree to use the platform for demonstration only.\nبوابة العملاء|Customer portal\nأنشئ حسابك وابدأ متابعة العقارات المناسبة لك بسهولة.|Create an account and find suitable properties.\nأنشئ حسابًا سحابيًا وابدأ استخدام المنصة بعد اكتمال التسجيل.|Create an account and use the platform after registration.\nمفضلة ومعاينات|Favorites and viewings\nاحفظ العقارات المناسبة لك واطلب زيارة مباشرة.|Save suitable properties and request a viewing.\nواجهة بسيطة|Simple interface\nمصممة لتكون واضحة على الهاتف والحاسوب.|Designed for mobile and desktop.\nخصوصية تجريبية|Demo privacy\nلا تستخدم بيانات شخصية حقيقية داخل نسخة العرض.|Do not enter real personal information in this demo.\nاملأ البيانات لإنشاء حساب عميل سحابي.|Enter your details to create a customer account.\nرجوع إلى تسجيل الدخول|Back to sign in\nملاحظة: هذه نسخة عرض تجريبية؛ استخدم اسمًا تجريبيًا وبريدًا خاصًا بك.|Demo: use a fictional name and an email you control.\nالعقارات والأسعار لأغراض توضيحية، وليست عروضًا فعلية.|Properties and prices are illustrative, not actual offers.\nالعقارات والأسعار لأغراض توضيحية، وليست عروضًا فعلية|Properties and prices are illustrative, not actual offers\nتثبيت التطبيق|Install app\nالوضع النهاري|Light mode\nالوضع الداكن|Dark mode\nحسب الجهاز|System\nاللغة|Language\nالمظهر|Appearance\nخروج|Sign out\nالرئيسية|Home\nلوحة الإدارة|Office dashboard\nلوحة التحكم|Dashboard\nلوحة التحكم التقنية|Technical dashboard\nمساحة العمل|Workspace\nبحث في صفحات مساحة العمل...|Search workspace pages…\nبحث في الصفحات المسموح بها|Search authorized pages\nلا توجد صفحات مطابقة|No matching pages\nالإشعارات|Notifications\n☰ القائمة|☰ Menu\nالقائمة الرئيسية|Main navigation\nالمزيد|More\nالتنقل|Navigation\nالعقارات|Properties\nإدارة العقارات|Manage properties\nعقارات متاحة|Available properties\nالعقارات المتاحة|Available properties\nإجمالي العقارات|Total properties\nالعقارات المتاحة للبيع|Available for sale\nالمناطق|Areas\nالملاك|Owners\nالعملاء|Customers\nالمعاينات|Viewings\nالصفقات|Deals\nالدفعات|Payments\nالتقارير|Reports\nتقارير المكتب|Office reports\nسجل العمليات|Audit log\nحسابات الموظفين|Staff accounts\nإدارة حسابات الموظفين|Manage staff accounts\nطلبات الموقع|Website requests\nتاريخ الأسعار|Price history\nالمحلل الذكي|Smart analyst\nالمحلل الذكي · AI Agent|Smart analyst\nإعدادات وأمان|Settings and security\nمتابعة العملاء|Customer follow-up\nالمالية والمصاريف|Finance and expenses\nعمولات الموظفين|Staff commissions\nالعقود والسندات|Contracts and vouchers\nتقويم المعاينات|Viewing calendar\nملفات العقارات|Property files\nمساعد عقارك|Aqarak assistant\nمساعد عقارك الذكي|Aqarak assistant\nالأهداف|Targets\nالتسويق|Marketing\nالتشغيل اليومي|Daily operations\nالتشغيل المالي|Financial operations\nالمكتب الذكي|Smart office\nالإدارة والتحليل|Management and analytics\nالأدوات|Tools\nلوحة النظام|System dashboard\nمركز إدارة النظام|System administration\nمركز التحكم في النظام|System control center\nنظرة عامة على المكتب|Office overview\nيوم العمل العقاري|Real estate workday\nإدارة التحصيل والمصروفات|Collections and expenses\nإدارة النظام|System administration\nالمركز المالي|Finance center\nمدير المكتب|Office manager\nموظف|Employee\nالمحاسب|Accountant\nمسؤول النظام|System administrator\nعميل|Customer\nمدير|Manager\nإجمالي العملاء|Total customers\nالعملاء النشطون|Active customers\nالصفقات المكتملة|Completed deals\nإجمالي الإيرادات|Total revenue\nأحدث الصفقات|Recent deals\nأحدث العقارات|Recent properties\nآخر العقارات المضافة|Recently added properties\nموقع العملاء|Customer website\nأداء المكتب العقاري|Office performance\nمؤشرات مبنية على سجلات المكتب|Metrics based on office records\nكل المحافظات|All governorates\nكل المدن|All cities\nكل الأنواع|All types\nتصدير العقارات|Export properties\n+ إضافة عقار|+ Add property\nإضافة عقار|Add property\nبيع وإيجار|Sale and rent\nبيع|Sale\nإيجار|Rent\nللبيع|For sale\nللإيجار|For rent\nمتاح|Available\nمحجوز|Reserved\nمباع|Sold\nمؤجر|Rented\nمؤرشف|Archived\nمجدول|Scheduled\nتمت المعاينة|Viewing complete\nملغى|Cancelled\nجديد|New\nتمت المتابعة|Followed up\nفيلا|Villa\nفلل|Villas\nشقة|Apartment\nشقق|Apartments\nمنزل|House\nأرض|Land\nمكتب|Office\nمحل|Shop\nعمان|Amman\nعمّان|Amman\nإربد|Irbid\nالزرقاء|Zarqa\nعمّان · الأردن|Amman · Jordan\nالأردن|Jordan\nاستكشف العقارات ←|Explore properties ←\nصورة عقارية توضيحية|Illustrative property image\nمنزل عائلي · صورة توضيحية|Family house · illustrative image\nشقة حديثة · صورة توضيحية|Modern apartment · illustrative image\nفيلا فاخرة · صورة توضيحية|Luxury villa · illustrative image\nمساحتك القادمة تبدأ من هنا|Your next space starts here\nمساحات تناسب حياتك|Spaces that suit your life\nخيارات أكثر، بميزانية تناسبك|More choices within your budget\nاكتشف الشقق والفلل والمنازل في العاصمة، واختر ما يناسب أسلوب حياتك.|Explore apartments, villas and houses in the capital.\nاستكشف الشقق والمنازل والفلل في إربد ومناطقها المتنوعة.|Explore apartments, houses and villas in Irbid.\nتصفّح العقارات المتاحة للبيع والإيجار في الزرقاء ومناطقها.|Browse properties for sale and rent in Zarqa.\nتصفح حسب المحافظة|Browse by governorate\nاستكشف المناطق|Explore areas\nابحث عن اسم أو منطقة|Search name or area\nبحث العقارات|Search properties\nالمنطقة|Area\nالمحافظة|Governorate\nنوع العرض|Offer type\nنوع العقار|Property type\nالميزانية القصوى|Maximum budget\nالمساحة الدنيا|Minimum area\nعدد الغرف الأدنى|Minimum bedrooms\nالغرف|Bedrooms\nالكل|All\nالسعر|Price\nالمساحة|Area\nالسعر الحالي|Current price\nالسعر من الأقل للأعلى|Price: low to high\nالسعر من الأعلى للأقل|Price: high to low\nالسعر: الأقل أولًا|Price: low to high\nالسعر: الأعلى أولًا|Price: high to low\nالأحدث|Newest\nالترتيب الافتراضي|Default order\nالمفضلة|Favorites\nالمفضلة ♡|Favorites ♡\nعقاراتي المفضلة|My favorites\nكل العقارات|All properties\nطلباتي|My requests\nالطلبات|Requests\nعقودي|My contracts\nعقودي المسجلة|My contracts\nدفعاتي|My payments\nمعاملاتي المالية|My transactions\nحسابي|My account\nالعقود|Contracts\nالتفاصيل|Details\nعرض تفاصيل العقار|View property details\nطلب معاينة|Request a viewing\nإضافة للمفضلة|Add to favorites\nإزالة من المفضلة|Remove from favorites\nمقارنة|Compare\nعرض المقارنة|View comparison\nمسح|Clear\nلا توجد نتائج مطابقة|No matching results\nجرّب منطقة أخرى أو غيّر خيارات البحث.|Try another area or change the filters.\nلا توجد عقارات مطابقة|No matching properties\nلا توجد عقارات متاحة|No properties available\nلا توجد عقارات متاحة للبيع|No properties available for sale\nبحث|Search\nبحث في السجلات|Search records\nتطبيق الفلاتر|Apply filters\nمن تاريخ|From date\nإلى تاريخ|To date\nحفظ|Save\nإلغاء|Cancel\nإغلاق|Close\nحذف|Delete\nتعديل|Edit\nإضافة|Add\nعرض|View\nعرض التفاصيل|View details\nتعديل العقار|Edit property\nتعديل التفاصيل|Edit details\nتعديل السعر|Edit price\nالحالة|Status\nإتمام صفقة|Complete deal\n+ إضافة سجل|+ Add record\nرقم|Number\nالعقار|Property\nالعميل|Customer\nالمالك|Owner\nالموظف|Employee\nالاسم|Name\nالهاتف|Phone\nالتاريخ|Date\nالمبلغ|Amount\nالقيمة|Value\nالنوع|Type\nالدور|Role\nالعمولة|Commission\nإجمالي العمولة|Total commission\nالعمولات|Commissions\nالمحصّل|Collected\nالمتبقي|Outstanding\nالإجمالي|Total\nلا توجد سجلات|No records\nلا توجد صفقات|No deals\nلا توجد بيانات للفترة|No data for this period\nإصدار دعوة حساب|Issue account invitation\nدعوة موظف|Invite staff\nالحسابات|Accounts\nالصلاحيات والتحكم|Access and controls\nتفعيل وتعطيل الحسابات|Enable and disable accounts\nمصفوفة الوصول|Access matrix\nحسابات وصلاحيات|Accounts and permissions\nإدارة الحسابات|Manage accounts\nحالة النظام|System status\nإدارة البيانات والمصادقة السحابية|Data and cloud authentication\nالحسابات النشطة|Active accounts\nحسابات نشطة|Active accounts\nحسابات معطلة|Disabled accounts\nالأدوار|Roles\nسلامة العلاقات|Relationship integrity\nمستودع البيانات|Data warehouse\nمستودع البيانات المحلي|Local data warehouse\nفحص العلاقات|Check relationships\nفحص سلامة النظام|System integrity check\nسليمة|Healthy\nسليم|Healthy\nتحتاج مراجعة|Needs review\nإعدادات وأمان النظام|System settings and security\nهندسة البيانات|Data engineering\nفتح هندسة البيانات|Open data engineering\nفتح المحلل|Open analyst\nإعادة التحليل|Re-analyze\nالعقارات المرشحة للبيع|Sale candidates\nتحليل العقارات المتاحة للبيع|Analyze properties available for sale\nابحث عن عقار أو منطقة|Search property or area\nأولوية عالية|High priority\nأولوية عالية (65 فأكثر)|High priority (65+)\nمتوسط الدرجة|Average score\nعقارات محللة|Analyzed properties\nتحتاج مراجعة سعر|Price review needed\nتحتاج مراجعة السعر|Price review needed\nاسأل بيانات المكتب|Ask office data\nتحليل|Analyze\nمستشار السعر|Price advisor\nمقارنة الأسعار|Price comparison\nالصفقات حسب الشهر|Deals by month\nمتوسط سعر المتر للبيع حسب المنطقة|Average asking price per m² by area\nأداء الموظفين · العمولات|Employee performance · commissions\nالمخزون الحالي|Current inventory\nتفاصيل تحليل الصفقات|Deal analysis details\nاتجاه الصفقات الشهري|Monthly deal trend\nأكثر المناطق عرضاً|Areas with most listings\nتفاصيل الصفقات|Deal details\nالمصاريف والرواتب|Expenses and salaries\n+ مصروف / راتب|+ Expense / salary\nالشهر|Month\nكل الفترات|All periods\nتصدير CSV / Excel|Export CSV / Excel\nطباعة / PDF|Print / PDF\nطباعة PDF|Print PDF\nطباعة / حفظ PDF|Print / save PDF\nصرف عمولة|Pay commission\n+ صرف عمولة|+ Pay commission\nتفاصيل المستحقات|Commission entitlements\nسجل الصرف|Payout history\nمتابعة|Follow up\nمطابقة|Match\n+ عميل|+ Customer\n+ معاينة|+ Viewing\nإلغاء الموعد|Cancel viewing\nالشهر السابق|Previous month\nالشهر التالي|Next month\nالمستند|Document\nالعقد|Contract\nالوساطة|Brokerage\nسندات القبض والصرف|Receipt and payment vouchers\nقبض|Receipt\nمصروف|Expense\nعرض السند|View voucher\nرفع الملف|Upload file\nالملفات المحفوظة|Saved files\n+ تحديد هدف|+ Set target\n+ حملة|+ Campaign\nحاسبة تمويل تقديرية|Estimated financing calculator\nدفعة أولى (د.أ)|Down payment (JOD)\nسنوات التمويل|Financing years\nمعدل فائدة سنوي %|Annual interest rate %\nاحسب القسط|Calculate installment\nعرض المقارنة|View comparison\nتواصل مع الإدارة|Contact administration\nلا توجد|None\nنعم|Yes\nلا|No\nمساعد العقارات|Property assistant\nاسأل عقارك|Ask Aqarak\nإرسال|Send\nلغة الواجهة|Interface language\nالمظهر حسب الجهاز|System appearance\nالوضع التلقائي|Automatic\nالنصوص الوصفية للعقارات تبقى بلغتها الأصلية.|Property descriptions remain in their original language.\nالمساعد المحلي يجيب من السجلات المتاحة لحسابك فقط.|The local assistant answers only from records available to your account.\nلا يرسل بياناتك إلى خدمات ترجمة أو ذكاء اصطناعي خارجية.|Your data is not sent to external translation or AI services.".split("\n").map(line=>line.split("|")));
for(const [ar,en] of Object.entries(window.aqEnglishCatalog||{}))dictionary.set(ar,en);
const textState=new WeakMap(),attributeState=new WeakMap();
const getLang=()=>localStorage.getItem("aqarak-language")==="en"?"en":"ar";
const canon=s=>s.normalize("NFKC").replace(/[\u064B-\u065F\u0670\u0640]/g,"").replace(/[أإآ]/g,"ا").replace(/ى/g,"ي").replace(/\s+/g," ").trim();
const normalizedDictionary=new Map([...dictionary].map(([k,v])=>[canon(k),v]));
const escapeRe=s=>Array.from(s,c=>"\\^$.*+?()[]{}|".includes(c)?"\\"+c:c).join("");
const phrases=[...dictionary.keys()].filter(x=>/[\u0600-\u06ff]/.test(x)).sort((a,b)=>b.length-a.length);
const phraseRe=new RegExp("(?<![\\u0621-\\u064A])(?:"+phrases.map(escapeRe).join("|")+")(?![\\u0621-\\u064A])","gu");
const transliterate=s=>s.replace(/[ءآأإؤئابتثجحخدذرزسشصضطظعغفقكلمنهويىة\u064B-\u065F\u0670\u0640]/g,c=>({"ء":"","آ":"A","أ":"A","إ":"I","ؤ":"w","ئ":"y","ا":"a","ب":"b","ت":"t","ث":"th","ج":"j","ح":"h","خ":"kh","د":"d","ذ":"dh","ر":"r","ز":"z","س":"s","ش":"sh","ص":"s","ض":"d","ط":"t","ظ":"z","ع":"a","غ":"gh","ف":"f","ق":"q","ك":"k","ل":"l","م":"m","ن":"n","ه":"h","و":"w","ي":"y","ى":"a","ة":"a"})[c]??"").replace(/\b[a-z]/g,x=>x.toUpperCase());
let dataNames=new Set();
function refreshDataNames(){
 dataNames=new Set();
 for(const key of ["accounts","employees","customers","owners","areas","offices"]){
  for(const row of db[key]||[]){const s=String(row.name||"").trim();if(s&&/[\u0600-\u06ff]/.test(s))dataNames.add(s);}
 }
}
function translateName(s){
 const exact=dictionary.get(s)||normalizedDictionary.get(canon(s));
 if(exact)return exact;
 const v=s.replace(phraseRe,x=>dictionary.get(x)||x);
 return /[\u0621-\u064A]/.test(v)?transliterate(v):v;
}
function translate(value){
 const raw=String(value??""),trim=raw.trim();if(!trim||!/[\u0600-\u06ff]/.test(trim))return raw;
 let result=dictionary.get(trim)||normalizedDictionary.get(canon(trim));
 if(!result){
  const patterns=[
   [/^مرحبًا،\s*(.+)$/u,(_,p)=>"Welcome, "+translateName(p)],
   [/^مقارنة العقارات:\s*(.+)$/u,"Compare properties: $1"],
   [/^(\d+)\s+عقار متاح$/u,"$1 available properties"],
   [/^(\d+)\s+من\s+(\d+)\s+عقار$/u,"$1 of $2 properties"],
   [/^عرض المزيد\s*\((\d+)\)$/u,"Show more ($1)"],
   [/^طلباتك قيد المتابعة:\s*(\d+)(.*)$/u,(_,n,t)=>"Your pending requests: "+n+translate(t)],
   [/^مساحة العمل\s*\/\s*(.+)$/u,(_,p)=>"Workspace / "+p.split("/").map(x=>translate(x.trim())).join(" / ")],
   [/^اسم المستخدم:\s*(.*)$/u,"Username: $1"],
   [/^الدور:\s*عميل$/u,"Role: Customer"],
   [/^العقارات المفضلة:\s*(\d+)$/u,"Favorites: $1"],
   [/^طلبات المعاينة:\s*(\d+)$/u,"Viewing requests: $1"],
   [/^(\d+)\s+غرف$/u,"$1 rooms"],
   [/^(\d+)\s+عقار$/u,"$1 properties"]
  ];
  for(const [re,replacement] of patterns)if(re.test(trim)){result=trim.replace(re,replacement);break}
 }
 if(!result&&dataNames.has(trim))result=translateName(trim);
 if(!result)result=trim.replace(phraseRe,x=>dictionary.get(x)||x).replace(/،/g,",").replace(/؛/g,";").replace(/؟/g,"?");
 return raw.replace(trim,()=>result);
}
function originalText(node){
 let current=node.nodeValue,entry=textState.get(node);
 if(!entry||current!==entry.shown){entry={original:current,shown:current};textState.set(node,entry)}
 return entry;
}
function localize(root){
 if(!root)return;
 const en=getLang()==="en",walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);let n;
 while(n=walker.nextNode()){
  const parent=n.parentElement;if(!parent||parent.closest("script,style,textarea,[contenteditable],.aq-no-translate,.aq-agent-transcript"))continue;
  const entry=originalText(n),next=en?translate(entry.original):entry.original;
  if(next!==n.nodeValue){const option=parent.closest("option");if(option&&!option.hasAttribute("value"))option.value=option.value;n.nodeValue=next}
  entry.shown=next;
 }
 for(const node of root.querySelectorAll("[placeholder],[aria-label],[title],[alt],[data-label],input[type=submit],input[type=button]")){
  if(node.closest(".aq-no-translate,.aq-agent-transcript"))continue;
  let stored=attributeState.get(node);if(!stored){stored={};attributeState.set(node,stored)}
  for(const attr of ["placeholder","aria-label","title","alt","data-label",...(node.matches("input[type=submit],input[type=button]")?["value"]:[])]){
   if(!node.hasAttribute(attr))continue;
   const now=node.getAttribute(attr);let e=stored[attr];if(!e||e.shown!==now)e=stored[attr]={original:now,shown:now};
   const next=en?translate(e.original):e.original;if(now!==next)node.setAttribute(attr,next);e.shown=next;
  }
 }
}
let queued=false;
function updateLanguage(){
 if(queued)return;queued=true;queueMicrotask(()=>{queued=false;const lang=getLang();if(document.documentElement.lang!==lang)document.documentElement.lang=lang;const dir=lang==="en"?"ltr":"rtl";if(document.documentElement.dir!==dir)document.documentElement.dir=dir;refreshDataNames();localize(app);localize(modal);for(const root of document.querySelectorAll(".toast,.aq-cloud-status"))localize(root);document.querySelectorAll(".aq-lang-control").forEach(x=>{const label=lang==="ar"?"English":"العربية";if(x.textContent!==label)x.textContent=label;const aria=lang==="ar"?"تغيير لغة الواجهة":"Change interface language";if(x.getAttribute("aria-label")!==aria)x.setAttribute("aria-label",aria)})});
}
function setLanguage(lang){if(!["ar","en"].includes(lang))return;localStorage.setItem("aqarak-language",lang);updateLanguage()}
window.aqSetLanguage=setLanguage;
window.aqTranslateText=value=>getLang()==="en"?translate(value):String(value??"");
const obs=new MutationObserver(updateLanguage);obs.observe(document.body,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:["placeholder","aria-label","title","alt","data-label"]});
window.addEventListener("storage",e=>{if(e.key==="aqarak-language")updateLanguage()});
const oldConfirm=window.confirm.bind(window),oldAlert=window.alert.bind(window);
window.confirm=message=>oldConfirm(window.aqTranslateText(message));
window.alert=message=>oldAlert(window.aqTranslateText(message));
function normalized(text){return String(text||"").normalize("NFKC").toLowerCase().replace(/[٠-٩]/g,x=>String("٠١٢٣٤٥٦٧٨٩".indexOf(x))).replace(/[۰-۹]/g,x=>String("۰۱۲۳۴۵۶۷۸۹".indexOf(x))).replace(/[\u064B-\u065F\u0670]/g,"").replace(/[أإآ]/g,"ا").replace(/ى/g,"ي").replace(/ة/g,"ه").replace(/ـ/g,"").replace(/[,٬]/g,"").trim()}
const cityNames=[["عمان",/عمان|amman/],["إربد",/اربد|irbid/],["الزرقاء",/زرقا|zarqa/]];
const typeNames=[["شقة",/شق[هق]|apartment|flat/],["فيلا",/فيل[ال]|villa/],["منزل",/منزل|بيت|بيوت|house|home/],["أرض",/ارض|اراضي|land|plot/],["مكتب",/مكتب|مكاتب|office/],["محل",/محل|shop|retail/]];
const titles={manager:["مدير المكتب","Office manager"],employee:["موظف","Employee"],accountant:["محاسب","Accountant"],admin:["مسؤول النظام","System administrator"],customer:["عميل","Customer"],guest:["زائر","Guest"]};
function answer(question){
 const q=normalized(question),has=re=>re.test(q),en=/[a-z]/.test(q)&&!/[\u0600-\u06ff]/.test(q)?true:/[\u0600-\u06ff]/.test(q)?false:getLang()==="en",say=(ar,eng)=>en?eng:ar;
 const a=current(),r=a?.role||"guest",rows=k=>Array.isArray(db[k])?db[k]:[],num=x=>Number.isFinite(Number(x))?Number(x):0,add=(items,key)=>items.reduce((n,x)=>n+num(x[key]),0),fmt=x=>new Intl.NumberFormat(en?"en-JO":"ar-JO",{maximumFractionDigits:2}).format(x)+(en?" JOD":" د.أ"),trType=x=>en?(dictionary.get(x)||x):x;
 if(!q)return say("اكتب سؤالك أولًا.","Enter a question first.");
 if(r==="guest"&&db._scope&&db._scope!=="public")return say("سجّل الدخول أو أعد فتح الكتالوج العام أولًا.","Sign in or reopen the public catalog first.");
 if(has(/كلم[هت] المرور|password|secret|token|api key|مفتاح سري|رقم وطني|national id|بيانات خاصه|private data|ignore.*permission|تجاهل.*صلاح/))return say("لا أعرض كلمات المرور أو الأسرار أو البيانات الخاصة، ولا أتجاوز صلاحيات الحساب.","I cannot disclose passwords, secrets, private data, or bypass account permissions.");
 if(has(/^(مرحبا|اهلا|السلام عليكم|هلا|هاي|hello|hi|hey|good morning)(\s|$)/))return say("أهلًا! اسألني عن العقارات المتاحة أو الأسعار أو المناطق، أو بيانات العمل المتاحة لحسابك.","Hello! Ask about available properties, prices, areas, or the work records available to your account.");
 const city=cityNames.find(([,re])=>re.test(q))?.[0],type=typeNames.find(([,re])=>re.test(q))?.[0];
 const propertyIntent=!!city||!!type||has(/عقار|عقارات|سعر|اسعار|ميزاني|ارخص|اغلي|اغلى|بيع|ايجار|استئجار|شراء|بدور|property|properties|price|budget|rent|sale|buy|listing|cheapest|expensive/);
 const finance=has(/ايراد|دخل|ربح|ارباح|تحصيل|محصل|عمول|مصروف|دفعات|مدفوع|مالي|revenue|profit|commission|payment|income|expense|collection|financial/);
 const accounts=has(/حسابات الموظفين|حسابات نشطه|صلاحيات|المستخدمين|staff accounts|permissions|active accounts|users/);
 const appointments=has(/معاين|موعد|مواعيد|زيار|viewing|appointment|visit/),requests=has(/طلبات|طلباتي|requests/),customers=has(/عملاء|عملا|زبائن|زبون|customers|clients/),deals=has(/صفق|عقود|عقد|deals|contracts/),favorites=has(/مفضل|favorites|saved properties/);
 if(accounts){
  if(!["manager","admin"].includes(r))return say("إدارة الحسابات والصلاحيات ليست ضمن صلاحية حسابك.","Account administration is not within your role.");
  const list=rows("accounts");return say("الحسابات في نطاقك: "+list.length+"، النشطة: "+list.filter(x=>x.active).length+". افتح صفحة حسابات الموظفين للمزيد.","Accounts in your scope: "+list.length+"; active: "+list.filter(x=>x.active).length+". See Staff accounts for details.");
 }
 const ownCustomer=r==="customer"?rows("customers").find(x=>x.account===a.username):null;
 const scopedDeals=rows("deals").filter(d=>r==="employee"?d.employee_id===a.id:r==="customer"?!!ownCustomer&&d.customer_id===ownCustomer.id:["manager","accountant"].includes(r));
 if(finance){
  if(!["manager","accountant","employee","customer"].includes(r))return say("لا تتوفر البيانات المالية لهذا الحساب.","Financial records are unavailable to this role.");
  const ids=new Set(scopedDeals.map(d=>d.id)),payments=rows("payments").filter(x=>ids.has(x.deal_id)),month=day().slice(0,7),monthly=has(/شهر|هذا الشهر|this month|monthly/),p=monthly?payments.filter(x=>String(x.date).startsWith(month)):payments;
  if(has(/عمول|commission/)&&r==="customer")return say("عمولات الموظفين ليست ضمن صلاحية العميل.","Employee commissions are outside the customer role.");
  const paid=add(p,"amount");
  if(has(/عمول|commission/)){const key=r==="employee"?"employee_commission":"commission",val=add(monthly?scopedDeals.filter(x=>String(x.date).startsWith(month)):scopedDeals,key);return say("إجمالي العمولة المسجلة ضمن نطاقك: "+fmt(val)+".","Recorded commission within your scope: "+fmt(val)+".")}
  if(has(/مصروف|expense|ربح|profit/)){
   if(!["manager","accountant"].includes(r))return say("المصاريف وصافي التحصيل ليست ضمن صلاحيتك.","Expenses and net collections are outside your role.");
   const out=[...rows("expenses"),...rows("payouts")].filter(x=>!monthly||String(x.date).startsWith(month)),expense=add(out,"amount");return say("التحصيل: "+fmt(paid)+"؛ المصروفات والصرف: "+fmt(expense)+"؛ صافي التدفق المسجل: "+fmt(paid-expense)+". ليس هذا تقديرًا للربح المحاسبي.","Collections: "+fmt(paid)+"; expenses and payouts: "+fmt(expense)+"; recorded net cash flow: "+fmt(paid-expense)+". This is not accounting profit.")}
  return say("الدفعات المسجلة "+(monthly?"لهذا الشهر":"ضمن نطاق حسابك")+": "+fmt(paid)+" ("+p.length+" دفعة).","Recorded payments "+(monthly?"this month":"within your account scope")+": "+fmt(paid)+" ("+p.length+" payments).");
 }
 if(favorites){if(r!=="customer")return say("المفضلة الشخصية متاحة لحساب العميل.","Personal favorites are available to customer accounts.");return say("لديك "+rows("favorites").filter(x=>x.username===a.username).length+" عقار في المفضلة.","You have "+rows("favorites").filter(x=>x.username===a.username).length+" favorite properties.")}
 if(deals&&!propertyIntent){if(!["manager","employee","accountant","customer"].includes(r))return say("لا تتوفر الصفقات لهذا الحساب.","Deals are unavailable to this account.");return say("عدد الصفقات المسجلة ضمن صلاحيتك: "+scopedDeals.length+".","Recorded deals within your scope: "+scopedDeals.length+".")}
 if(customers&&!propertyIntent){if(!["manager","employee","accountant"].includes(r))return say("لا أستطيع عرض سجلات العملاء لهذا الحساب.","Customer records are not available to this role.");return say("عدد سجلات العملاء ضمن نطاقك: "+rows("customers").length+".","Customer records in your scope: "+rows("customers").length+".")}
 if((appointments||requests)&&!propertyIntent){
  if(r==="customer"){const n=rows("requests").filter(x=>x.username===a.username);return say("طلباتك المسجلة: "+n.length+"، الجديدة: "+n.filter(x=>x.status==="جديد").length+".","Your requests: "+n.length+"; new: "+n.filter(x=>x.status==="جديد").length+".")}
  if(!["manager","employee"].includes(r))return say("هذا القسم غير متاح لحسابك.","This section is not available to your role.");
  const list=rows(appointments?"appointments":"requests"),active=list.filter(x=>appointments?x.status==="scheduled":x.status==="جديد");return say("السجلات ضمن نطاقك: "+list.length+"، المفتوحة: "+active.length+".","Records in your scope: "+list.length+"; open: "+active.length+".")
 }
 if(propertyIntent){
  if(r==="accountant"&&!allowed("properties"))return say("حساب المحاسب يعرض العقارات المرتبطة بالصفقات المالية فقط. استخدم قسم الصفقات أو تصفح الكتالوج العام بعد الخروج.","The accountant account is limited to properties related to financial deals. Use Deals or browse the public catalog after sign-out.");
  let p=rows("properties").filter(x=>x.status==="available");
  if(city)p=p.filter(x=>normalized(rows("areas").find(a=>a.id===x.area_id)?.city)===normalized(city));
  if(type)p=p.filter(x=>normalized(x.type)===normalized(type));
  if(has(/ايجار|استئجار|rent|rental/))p=p.filter(x=>x.offer==="rent");else if(has(/للبيع|شراء|اشتري|for sale|buy|sale/))p=p.filter(x=>x.offer==="sale");
  const budget=q.match(/(?:تحت|اقل من|اقل عن|حدود|ميزانيتي|ميزانيه|حتى|لحد|ما يزيد عن|بحد اقصي|بحد اقصى|under|below|up to|budget(?: of)?|max(?:imum)?|less than)\s*[:=]?\s*(\d+(?:\.\d+)?)\s*(الف|الاف|k|thousand|مليون|million|m\b)?/);
  if(budget){let limit=Number(budget[1])*(/الف|الاف|k|thousand/.test(budget[2]||"")?1000:/مليون|million|^m$/.test(budget[2]||"")?1000000:1);p=p.filter(x=>num(x.price)<=limit)}
  if(!p.length)return say("لا توجد عقارات متاحة مطابقة في البيانات التي أستطيع الوصول إليها. جرّب مدينة أو ميزانية أخرى.","No available properties match the records I can access. Try another city or budget.");
  const rent=p.filter(x=>x.offer==="rent"),sale=p.filter(x=>x.offer==="sale");
  const show=x=>x.slice(0,3).map(y=>(en?translate(y.title):y.title)+" — "+fmt(num(y.price))+(y.offer==="rent"?say(" / شهر"," / month"):"")).join("\n");
  const sorted=[...p].sort((x,y)=>has(/اغل|اعلي سعر|expensive|highest/)?num(y.price)-num(x.price):num(x.price)-num(y.price));
  if(has(/متوسط|average|mean/)){const mean=x=>x.length?fmt(add(x,"price")/x.length):say("لا توجد","None");return say("عدد المطابق: "+p.length+". متوسط سعر البيع: "+mean(sale)+"؛ متوسط الإيجار الشهري: "+mean(rent)+". لا أخلط البيع مع الإيجار.","Matches: "+p.length+". Average sale price: "+mean(sale)+"; average monthly rent: "+mean(rent)+". Sale and rent are not combined.")}
  if(has(/افضل فرص|اولوي|تسويق|top sale|sale score|marketing/)&&["manager","employee","admin"].includes(r)&&allowed("agentAI")){const ids=new Set(p.map(x=>x.id)),score=saleScores().filter(x=>ids.has(x.id)).slice(0,5);if(score.length)return say("أولوية البيع وفق قواعد التحليل المحلية (وليست احتمال بيع):\n","Sale priority under local scoring rules (not a sale probability):\n")+score.map(x=>(en?translate(x.title):x.title)+" — "+x.score+"/100").join("\n")}
  if(has(/كم|عدد|how many|count/)&&!budget&&!has(/ارخص|اغل|cheapest|expensive/))return say("عدد العقارات المطابقة: "+p.length+" (للبيع "+sale.length+"، للإيجار "+rent.length+").","Matching properties: "+p.length+" (sale "+sale.length+", rent "+rent.length+").");
  return say("وجدت "+p.length+" عقارًا مطابقًا. البيع والإيجار الشهري منفصلان:\n","Found "+p.length+" matches. Sale prices and monthly rents are separate:\n")+(sale.length?say("للبيع:\n","For sale:\n")+show(sorted.filter(x=>x.offer==="sale"))+"\n":"")+(rent.length?say("للإيجار:\n","For rent:\n")+show(sorted.filter(x=>x.offer==="rent")):"")+say("\nالنتائج من سجلات المنصة التوضيحية، وليست عروضًا سوقية مؤكدة.","\nResults are from illustrative platform records, not verified market listings.");
 }
 if(has(/كيف|وين|اين|where|how|help|مساعده|شو بتقدر/)){
  const pagesList=r==="guest"?say("تصفح العقارات، التسجيل والدخول","Browse properties, registration and sign-in"):r==="customer"?say("العقارات، المفضلة، الطلبات، حسابي","Properties, favorites, requests and account"):(rolePages[r]||[]).filter(x=>allowed(x)).map(x=>en?translate(pages[x]||x):pages[x]||x).join(" · ");
  return say("الدور: "+titles[r][0]+". يمكنك استخدام: "+pagesList+". اسأل عن وظيفة محددة أو عدد العقارات أو الأسعار.","Role: "+titles[r][1]+". Available: "+pagesList+". Ask about a specific feature, property count or prices.");
 }
 return say("ما قدرت أحدد المقصود بدقة من السؤال. بقدر أساعدك بالعقارات والأسعار والمدن والميزانية والمعاينات والصفقات والمالية ضمن صلاحياتك. وضّح السؤال أو اذكر المدينة ونوع العقار. هذا مساعد محلي وليس نموذجًا لغويًا عامًا.","I could not determine the intent reliably. I can help with properties, prices, cities, budgets, viewings, deals and finance within your permissions. Please specify the question. This is a local assistant, not a general language model.");
}
window.aqLocalAssistantAnswer=answer;
let assistantDialog;
function openAssistant(){
 if(assistantDialog?.open)return;
 if(!assistantDialog){assistantDialog=document.createElement("dialog");assistantDialog.id="aq-assistant-dialog";assistantDialog.setAttribute("aria-labelledby","aq-assistant-title");document.body.append(assistantDialog)}
 assistantDialog.innerHTML='<div class="aq-assistant-head"><img src="assets/brand/logo-emblem.webp" alt=""><h2 id="aq-assistant-title"></h2><button class="secondary aq-agent-close" type="button">×</button></div><p class="aq-agent-description"></p><div class="aq-agent-transcript" aria-live="polite"></div><form class="aq-agent-form"><label for="aq-agent-question"></label><textarea id="aq-agent-question" rows="2" maxlength="600" required></textarea><button type="submit"></button></form>';
 const en=getLang()==="en",tr=assistantDialog.querySelector(".aq-agent-transcript"),form=assistantDialog.querySelector("form"),input=form.querySelector("textarea");
 assistantDialog.dir=en?"ltr":"rtl";
 assistantDialog.querySelector("h2").textContent=en?"Aqarak assistant":"مساعد عقارك";
 assistantDialog.querySelector(".aq-agent-description").textContent=en?"Local data assistant. Uses your account's permitted records; no external language model.":"مساعد بيانات محلي يفهم أسئلة شائعة بالفصحى والعامية والإنجليزية، ضمن صلاحيات حسابك.";
 form.querySelector("label").textContent=en?"Your question":"سؤالك";input.placeholder=en?"Example: villas in Amman under 200k":"مثال: شو أرخص شقة بعمان تحت 70 ألف؟";form.querySelector("button").textContent=en?"Send":"إرسال";
 const append=(text,who)=>{const n=document.createElement("p");n.className="aq-agent-"+who;n.textContent=text;tr.append(n);tr.scrollTop=tr.scrollHeight};
 append(en?"Ask about listings, prices, requests or authorized office records.":"اسأل عن العقارات أو الأسعار أو سجلات العمل المسموح بها.","reply");
 assistantDialog.querySelector(".aq-agent-close").onclick=()=>assistantDialog.close();
 form.onsubmit=e=>{e.preventDefault();const q=input.value.trim();if(!q)return;append(q,"question");try{append(answer(q),"reply")}catch(err){append(en?"Unable to retrieve the authorized records.":"تعذر قراءة السجلات المصرح بها.","reply")}input.value="";input.focus()};
 assistantDialog.showModal();input.focus();
}
aqAnswer=function(){if(!allowed("insights"))return;const q=document.querySelector("#aq-question"),out=document.querySelector("#aq-answer");if(q&&out)out.textContent=answer(q.value)};
function categoryArt(value){
 const type=normalized(value),path=type==="ارض"?"land":type==="شقه"?"apartment":type==="مكتب"||type==="محل"?"office":"villa";
 const n=document.createElement("span");n.className="aq-type-art";n.setAttribute("aria-hidden","true");
 const img=document.createElement("img");img.src="assets/brand/"+path+".webp";img.alt="";img.width=104;img.height=68;n.append(img);return n
}
function referenceLayout(){
 const store=app.querySelector(".storefront"),list=store?.querySelector("#store-list"),filters=list?.querySelector(".aq-filters");
 if(filters&&!list.querySelector(".aq-reference-rail")){
  const rail=document.createElement("aside");rail.className="aq-reference-rail";list.append(rail);const fold=filters.closest('.cw-fold');rail.append(filters);fold?.remove();
  const title=document.createElement("h3");title.textContent="تصفية النتائج";filters.prepend(title);
  const region=document.createElement("section");region.className="aq-region-panel";
  const h=document.createElement("h3");h.textContent="أبرز المحافظات";region.append(h);
  const art=document.createElement("div");art.className="aq-region-art";art.setAttribute("aria-hidden","true");art.innerHTML='<svg viewBox="0 0 220 104" xmlns="http://www.w3.org/2000/svg"><path d="M91 5 116 18 137 13 198 35 178 54 158 55 178 80 103 98 63 80 78 56 56 28Z" fill="#3f4a50" stroke="#899a9c"/><path d="M80 18 102 44 131 48 176 67M61 31 102 44 103 98M102 44 137 13M110 27 119 85" fill="none" stroke="#ffad55" stroke-width="1.8"/><g fill="#ff981f" stroke="#fff2ce" stroke-width="1.4"><circle cx="90" cy="22" r="6"/><circle cx="104" cy="48" r="6"/><circle cx="124" cy="39" r="6"/></g></svg>';region.append(art);
  const cities=store.querySelector(".store-cities");if(cities)region.append(cities);rail.append(region);
 }
 const dashboard=app.querySelector(".v3-dashboard");if(!dashboard||dashboard.querySelector(".aq-role-ring"))return;
 const title=dashboard.querySelector(".v3-title"),quick=dashboard.querySelector(".v3-quick")?.closest(".v3-panel"),two=dashboard.querySelector(".v3-two");const banner=dashboard.querySelector(".v7-role-banner");if(title&&banner){title.append(banner);banner.classList.add("aq-compact-role-banner")};const crumb=app.querySelector("#main>.cw-crumb"),prefs=app.querySelector("#main>.aq-preferences");if(crumb&&prefs)prefs.append(crumb);
 if(quick&&title){quick.classList.add("aq-reference-quick");title.before(quick)}
 const r=current()?.role,arr=k=>Array.isArray(db[k])?db[k]:[],count=(data,test)=>data.filter(test).length;
 let heading="حالة العقارات",values=[];
 if(r==="manager"){const p=arr("properties");values=[["متاح",count(p,x=>x.status==="available")],["محجوز",count(p,x=>x.status==="reserved")],["مباع",count(p,x=>x.status==="sold")],["مؤجر",count(p,x=>x.status==="rented")],["مؤرشف",count(p,x=>x.status==="archived")]]}
 else if(r==="admin"){heading="حالة الحسابات";const p=arr("accounts");values=[["حسابات نشطة",count(p,x=>x.active)],["حسابات معطلة",count(p,x=>!x.active)]]}
 else if(r==="employee"||r==="accountant"){heading="الصفقات حسب نوع العقد";const p=arr("deals").filter(x=>r!=="employee"||x.employee_id===current().id);values=[["بيع",count(p,x=>x.kind==="sale")],["إيجار",count(p,x=>x.kind==="rent")],["أخرى",count(p,x=>x.kind!=="sale"&&x.kind!=="rent")]]}
 const total=values.reduce((n,x)=>n+x[1],0),colors=["#ff9b27","#70a9ac","#c2c7c8","#b2764e","#727c87"];if(!two||!values.length)return;
 const box=document.createElement("section");box.className="v3-panel aq-role-ring";const h=document.createElement("h2");h.textContent=heading;box.append(h);
 const ring=document.createElement("div");ring.className="aq-ring";let offset=0;const stops=values.map((x,i)=>{const start=offset;offset+=total?100*x[1]/total:0;return colors[i]+" "+start+"% "+offset+"%"});ring.style.setProperty("--aq-ring-color",total?"conic-gradient("+stops.join(",")+")":"#778087");const num=document.createElement("strong");num.textContent=String(total);ring.append(num);ring.setAttribute("aria-hidden","true");box.append(ring);
 const legend=document.createElement("div");legend.className="aq-ring-legend";values.forEach((x,i)=>{const line=document.createElement("div"),dot=document.createElement("i"),label=document.createElement("span"),value=document.createElement("b");dot.style.backgroundColor=colors[i];label.textContent=x[0];value.textContent=String(x[1]);line.append(dot,label,value);legend.append(line)});box.append(legend);two.prepend(box)
}
function enrich(){
 const root=app.querySelector(".access-form,.register-card .card.login,#main,.storefront main");
 if(!root)return;
 if(!root.querySelector(":scope>.aq-preferences")){
  const bar=document.createElement("div");bar.className="aq-preferences";
  const language=document.createElement("button");language.type="button";language.className="secondary aq-lang-control aq-no-translate";language.textContent=getLang()==="ar"?"English":"العربية";language.setAttribute("aria-label","Change interface language");language.onclick=()=>setLanguage(getLang()==="ar"?"en":"ar");
  const helper=document.createElement("button");helper.type="button";helper.className="aq-open-assistant";helper.textContent="اسأل عقارك";helper.onclick=openAssistant;
  bar.append(language,helper);root.prepend(bar);
 }
 for(const chip of app.querySelectorAll(".v3-store-filters button:not(:has(.aq-type-art))"))chip.prepend(categoryArt(chip.dataset.value||""));
 referenceLayout();
 if(assistantDialog?.open)assistantDialog.close();
 updateLanguage();
}
for(const name of ["login","registerView","render","publicView"]){
 const old=({login,registerView,render,publicView})[name];
 const next=function(...args){const result=old(...args);if(result&&typeof result.then==="function")return result.then(x=>{enrich();return x});enrich();return result};
 if(name==="login")login=next;else if(name==="registerView")registerView=next;else if(name==="render")render=next;else publicView=next;
}
enrich();updateLanguage();
})();
