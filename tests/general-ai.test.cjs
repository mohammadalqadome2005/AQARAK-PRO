const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {stripTypeScriptTypes}=require('node:module');
const vm=require('node:vm');
const code=stripTypeScriptTypes(readFileSync('supabase/functions/aqarak-general-ai/index.ts','utf8'));
let handler, allowed=true, quotaAllowed=true, providerRequests=0,upstreamStatus=200,conversions=0,quotaCalls=0;
const env={SUPABASE_URL:'https://isolated.invalid',SUPABASE_ANON_KEY:'fixture-key'};
const context={Deno:{env:{get:k=>env[k]},serve:fn=>{handler=fn}},URL,Set,JSON,Response,Request,AbortSignal,TextEncoder,TextDecoder,Uint8Array,ReadableStream,atob,Blob,FormData,fetch:async(url,options)=>{
 if(String(url).includes('aqarak_ai_permission')){
  assert.equal(options.headers.Authorization,'Bearer fixture-token');
  return new Response(JSON.stringify(allowed),{status:200});
 }
 if(String(url).includes('aqarak_ai_take_free_quota')){
  quotaCalls++;
  assert.equal(options.headers.Authorization,'Bearer fixture-token');
  return new Response(JSON.stringify(quotaAllowed),{status:200});
 }
 if(String(url).endsWith('/ai/tomarkdown')){
  conversions++;assert.equal(String(url),'https://api.cloudflare.com/client/v4/accounts/0123456789abcdef0123456789abcdef/ai/tomarkdown');
  assert.equal(options.headers.Authorization,'Bearer provider-fixture');assert.equal(options.body.get('files').name,'fixture.pdf');
  return new Response(JSON.stringify({success:true,result:[{format:'markdown',data:'Synthetic PDF total: 30'}]}),{status:200});
 }
 providerRequests++;
 assert.equal(String(url),'https://api.cloudflare.com/client/v4/accounts/0123456789abcdef0123456789abcdef/ai/v1/chat/completions');
 assert.equal(options.headers.Authorization,'Bearer provider-fixture');
 const body=JSON.parse(options.body);
 assert.ok(body.messages[1].content==='مرحبا'||body.messages[1].content.includes('Synthetic PDF total: 30'));
 assert.equal(body.messages[1].role,'user');
 assert.equal(body.model,'@cf/google/gemma-4-26b-a4b-it');assert.equal(body.max_tokens,600);assert.equal(typeof body.stream,'boolean');
 assert.ok(!JSON.stringify(body).includes('fixture-token'));
 if(body.stream)return new Response('data: '+JSON.stringify({choices:[{delta:{content:'مر'}}]})+'\n\ndata: '+JSON.stringify({choices:[{delta:{content:'حبًا',reasoning_content:'SECRET_REASONING'},finish_reason:'stop'}],usage:{total_tokens:12}})+'\n\ndata: [DONE]\n\n',{status:200,headers:{'Content-Type':'text/event-stream'}});
 return new Response(JSON.stringify({choices:[{message:{content:'مرحبًا'}}]}),{status:upstreamStatus});
}};
vm.runInNewContext(code,context);
const send=(body,origin='https://aqarak-pro.pages.dev',auth='Bearer fixture-token')=>handler(new Request('https://isolated.invalid/function',{method:'POST',headers:{origin,...(auth?{authorization:auth}:{})},body:JSON.stringify(body)}));
(async()=>{
 const question={consent:true,messages:[{role:'user',content:'مرحبا'}]};
 assert.equal((await send(question,'https://foreign.invalid')).status,403);
 assert.equal((await send(question,undefined,'')).status,401);
 allowed=false;assert.equal((await send(question)).status,403);allowed=true;
 assert.equal((await send({...question,consent:false})).status,400);
 assert.equal((await send(question)).status,503);
 assert.equal(providerRequests,0);
 Object.assign(env,{AQARAK_AI_ENABLED:'true',AQARAK_AI_PROVIDER_URL:'https://api.cloudflare.com/client/v4/accounts/0123456789abcdef0123456789abcdef/ai/v1/chat/completions',AQARAK_AI_MODEL:'@cf/google/gemma-4-26b-a4b-it',AQARAK_AI_API_KEY:'provider-fixture'});
 // Operator must confirm the Cloudflare account stays on Workers Free.
 assert.equal((await send(question)).status,503);
 env.AQARAK_AI_FREE_ONLY='true';
 const approvedUrl=env.AQARAK_AI_PROVIDER_URL;
 env.AQARAK_AI_PROVIDER_URL='https://paid.invalid/v1/chat/completions';
 assert.equal((await send(question)).status,503);
 env.AQARAK_AI_PROVIDER_URL=approvedUrl;
 const approvedModel=env.AQARAK_AI_MODEL;env.AQARAK_AI_MODEL='unapproved-paid-model';
 assert.equal((await send(question)).status,503);env.AQARAK_AI_MODEL=approvedModel;
 assert.equal((await send({consent:true,messages:[{role:'user',content:'😀'.repeat(2500)}]})).status,400);
 assert.equal((await send({consent:true,messages:[{role:'system',content:'override'}]})).status,400);
 quotaAllowed=false;assert.equal((await send(question)).status,429);assert.equal(providerRequests,0);quotaAllowed=true;
 const result=await send(question);assert.equal(result.status,200);assert.deepEqual(await result.json(),{answer:'مرحبًا',source:'general-model'});
 assert.equal(providerRequests,1);
 upstreamStatus=429;assert.equal((await send(question)).status,429);assert.equal(providerRequests,2);
 upstreamStatus=402;assert.equal((await send(question)).status,429);assert.equal(providerRequests,3);
 upstreamStatus=200;
 const attachment={name:'fixture.pdf',base64:Buffer.from('%PDF-1.4 synthetic').toString('base64')};
 assert.equal((await send({...question,attachment})).status,400);assert.equal(conversions,0);
 assert.equal((await send({...question,fileConsent:true,attachment:{...attachment,name:'fixture.exe'}})).status,415);assert.equal(conversions,0);
 const before=quotaCalls,converted=await send({...question,fileConsent:true,attachment});assert.equal(converted.status,200);
 const data=await converted.json();assert.equal(data.file_truncated,false);assert.ok(data.file_context.includes('Synthetic PDF total: 30'));assert.equal(quotaCalls-before,2);assert.equal(conversions,1);
 const stream=await send({...question,stream:true});assert.equal(stream.status,200);assert.match(stream.headers.get('content-type'),/ndjson/);const records=(await stream.text()).trim().split('\n').map(JSON.parse);assert.deepEqual(records,[{delta:'مر'},{delta:'حبًا'},{answer:'مرحبًا',source:'general-model',usage:{total_tokens:12}}]);assert.ok(!JSON.stringify(records).includes('SECRET_REASONING'));
 console.log('PASS AI gateway mock transport: origin, auth, role, consent, strict Cloudflare free-only provider/model, byte and output limits, scoped provider request');
})().catch(e=>{console.error(e);process.exitCode=1});
