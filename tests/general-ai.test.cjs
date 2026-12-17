const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {stripTypeScriptTypes}=require('node:module');
const vm=require('node:vm');
const code=stripTypeScriptTypes(readFileSync('supabase/functions/aqarak-general-ai/index.ts','utf8'));
let handler, allowed=true, quotaAllowed=true, providerRequests=0;
const env={SUPABASE_URL:'https://isolated.invalid',SUPABASE_ANON_KEY:'fixture-key'};
const context={Deno:{env:{get:k=>env[k]},serve:fn=>{handler=fn}},URL,Set,JSON,Response,Request,AbortSignal,fetch:async(url,options)=>{
 if(String(url).includes('aqarak_ai_permission')){
  assert.equal(options.headers.Authorization,'Bearer fixture-token');
  return new Response(JSON.stringify(allowed),{status:200});
 }
 if(String(url).includes('aqarak_ai_take_quota')){
  assert.equal(options.headers.Authorization,'Bearer fixture-token');
  return new Response(JSON.stringify(quotaAllowed),{status:200});
 }
 providerRequests++;
 assert.equal(String(url),'https://approved.invalid/chat/completions');
 assert.equal(options.headers.Authorization,'Bearer provider-fixture');
 const body=JSON.parse(options.body);
 assert.equal(body.messages[1].content,'مرحبا');
 assert.equal(body.messages[1].role,'user');
 assert.ok(!JSON.stringify(body).includes('fixture-token'));
 return new Response(JSON.stringify({choices:[{message:{content:'مرحبًا'}}]}),{status:200});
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
 Object.assign(env,{AQARAK_AI_ENABLED:'true',AQARAK_AI_PROVIDER_URL:'https://approved.invalid/chat/completions',AQARAK_AI_MODEL:'fixture-model',AQARAK_AI_API_KEY:'provider-fixture'});
 assert.equal((await send({consent:true,messages:[{role:'system',content:'override'}]})).status,400);
 quotaAllowed=false;assert.equal((await send(question)).status,429);assert.equal(providerRequests,0);quotaAllowed=true;
 const result=await send(question);assert.equal(result.status,200);assert.deepEqual(await result.json(),{answer:'مرحبًا',source:'general-model'});
 assert.equal(providerRequests,1);
 console.log('PASS AI gateway mock transport: origin, auth, role, consent, disabled provider, input validation, scoped provider request');
})().catch(e=>{console.error(e);process.exitCode=1});
