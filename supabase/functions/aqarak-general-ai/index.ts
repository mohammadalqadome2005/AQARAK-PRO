// General-mode LLM gateway: explicitly configured Cloudflare Workers Free only.
// The provider account must remain on Workers Free; never enable paid billing or fallback.
// No automatic database payload, files, client records, financial records or access tokens reach the provider.
const origins = new Set((Deno.env.get('AQARAK_AI_ALLOWED_ORIGINS') || 'https://aqarak-pro.pages.dev').split(',').map(x=>x.trim()).filter(Boolean));
const system = 'You are the AQARAK general-purpose assistant. Answer general and specialized questions in the language requested by the user, otherwise match their language and dialect. Be clear about uncertainty and limits. Do not invent sources, current information, or claim access to AQARAK records, files, web search or tools. Never request passwords, private account details, or secret keys.';
Deno.serve(async req => {
 const origin=req.headers.get('origin')||'';
 const headers: Record<string,string>={'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin','Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS'};
 if(origins.has(origin))headers['Access-Control-Allow-Origin']=origin;
 const response=(status: number,value: unknown)=>new Response(JSON.stringify(value),{status,headers});
 if(origin&&!origins.has(origin))return response(403,{message:'Origin not allowed'});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return response(405,{message:'Method not allowed'});
 try{
  const auth=req.headers.get('authorization');
  if(!auth?.startsWith('Bearer '))return response(401,{message:'Authentication required'});
  const url=Deno.env.get('SUPABASE_URL'), key=Deno.env.get('SUPABASE_ANON_KEY');
  if(!url||!key)return response(503,{message:'Authentication configuration unavailable'});
  const permission=await fetch(url+'/rest/v1/rpc/aqarak_ai_permission',{method:'POST',headers:{apikey:key,Authorization:auth,'Content-Type':'application/json'},body:'{}',signal:AbortSignal.timeout(8000)});
  if(!permission.ok||await permission.json()!==true)return response(403,{message:'Not authorized'});
  const body=await req.text();
  if(new TextEncoder().encode(body).length>16000)return response(413,{message:'Conversation too long'});
  let data;try{data=JSON.parse(body)}catch{return response(400,{message:'Invalid JSON'})}
  if(data?.consent!==true)return response(400,{message:'Explicit consent required'});
  const messages: {role:string;content:string}[]=data.messages;
  if(!Array.isArray(messages)||messages.length<1||messages.length>20||messages.at(-1)?.role!=='user'||messages.some(m=>!['user','assistant'].includes(m?.role)||typeof m.content!=='string'||!m.content.trim()||m.content.length>5000)||new TextEncoder().encode(messages.map(m=>m.content).join("\n")).length>8000)return response(400,{message:'Invalid conversation'});
  const provider=Deno.env.get('AQARAK_AI_PROVIDER_URL'),model=Deno.env.get('AQARAK_AI_MODEL'),secret=Deno.env.get('AQARAK_AI_API_KEY');
  if(Deno.env.get('AQARAK_AI_ENABLED')!=='true'||Deno.env.get('AQARAK_AI_FREE_ONLY')!=='true'||!provider||!model||!secret)return response(503,{message:'لم يتم تفعيل مزود نموذج اللغة المعتمد.'});
  let endpoint;try{endpoint=new URL(provider)}catch{return response(503,{message:'Invalid provider configuration'})}
  if(endpoint.origin!=='https://api.cloudflare.com'||endpoint.username||endpoint.password||endpoint.search||endpoint.hash||!/^\/client\/v4\/accounts\/[0-9a-f]{32}\/ai\/v1\/chat\/completions$/i.test(endpoint.pathname)||model!=='@cf/google/gemma-4-26b-a4b-it')return response(503,{message:'Invalid provider configuration'});
  const quota=await fetch(url+'/rest/v1/rpc/aqarak_ai_take_free_quota',{method:'POST',headers:{apikey:key,Authorization:auth,'Content-Type':'application/json'},body:'{}',signal:AbortSignal.timeout(5000)});
  if(!quota.ok)return response(503,{message:'تعذر التحقق من حد الاستخدام.'});
  if(await quota.json()!==true)return response(429,{message:'وصل عقارك إلى حد الاستخدام المجاني. حاول لاحقًا.'});
  const result=await fetch(endpoint,{method:'POST',redirect:'error',headers:{'Content-Type':'application/json',Authorization:'Bearer '+secret},body:JSON.stringify({model,messages:[{role:'system',content:system},...messages.map(m=>({role:m.role,content:m.content}))],max_tokens:600,stream:false}),signal:AbortSignal.timeout(22000)});
  if(!result.ok){if([402,429].includes(result.status))return response(429,{message:'الحصة المجانية غير متاحة الآن؛ لن تُرسل محاولة مدفوعة.'});return response(502,{message:'تعذر الحصول على إجابة من مزود النموذج.'});}
  const answer=(await result.json())?.choices?.[0]?.message?.content;
  if(typeof answer!=='string'||!answer.trim())return response(502,{message:'استجابة النموذج غير صالحة.'});
  return response(200,{answer:answer.slice(0,5000),source:'general-model'});
 }catch{return response(502,{message:'تعذر إكمال طلب المساعد.'})}
});
