// Live test of this repository's explicitly synthetic demo only.
// Never log bearer tokens, credentials, or database payloads.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const dns=require('node:dns').promises;
const src=fs.readFileSync('aqarak-cloud.js','utf8');
const html=fs.readFileSync('index.html','utf8');
const base=src.match(/const base="([^"]+)"/)[1];
const key=src.match(/key="(sb_publishable_[^"]+)"/)[1];
const fixture=html.match(/const seed=(\{[\s\S]*?\});let db(?:=|;)/);
if(!fixture)throw Error('Demo fixture not found');
let seed;try{seed=JSON.parse(fixture[1])}catch{throw Error('Demo fixture is not valid JSON')}
const roles=['admin','manager','employee','accountant','customer'];
const req=async(path,body,token)=>{
 const res=await fetch(base+path,{method:body===undefined?'GET':'POST',headers:{apikey:key,'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},...(body===undefined?{}:{body:JSON.stringify(body)}),signal:AbortSignal.timeout(20000)});
 const data=await res.json().catch(()=>null);
 if(!res.ok){const code=String(data?.code||data?.error_code||'').replace(/[^a-zA-Z0-9_]/g,'');throw Error(path.split('?')[0]+' HTTP '+res.status+' '+code);}
 return data;
};
const rpc=(name,body,token)=>req('/rest/v1/rpc/'+name,body,token);
(async()=>{
 const host=new URL(base).hostname;
 const addresses=await dns.lookup(host,{all:true});assert.ok(addresses.length);console.log('PASS DNS: hostname resolved');
 await req('/auth/v1/health');console.log('PASS HTTPS: Auth health');
 const catalog=await req('/rest/v1/aqarak_demo_catalog?id=eq.1&select=revision,payload');
 assert.ok(catalog[0]?.payload?.properties?.length);console.log('PASS public catalog');
 const sessions={};
 for(const role of roles){
  const demo=seed.accounts.find(x=>x.username===role);
  assert.ok(demo,'missing demo fixture');
  const auth=await req('/auth/v1/token?grant_type=password',{email:'aqarak-'+role+'@example.com',password:demo.password});
  assert.equal(auth.user.app_metadata.aqarak_role,role);
  assert.equal(auth.user.app_metadata.aqarak_username,role);
  assert.equal(auth.user.app_metadata.aqarak_demo,true);
  sessions[role]=auth.access_token;
  const read=await rpc('aqarak_demo_read',{p_revision:-1},auth.access_token);
  assert.ok(read.payload.properties.length>=480);console.log('PASS Auth and read: '+role);
 }
 const a=await rpc('aqarak_demo_read',{p_revision:-1},sessions.manager);
 const stale=await rpc('aqarak_demo_commit',{p_expected_revision:0,p_payload:a.payload},sessions.manager);
 assert.equal(stale.conflict,true);console.log('PASS stale revision rejected');
 // Submit identical payload; increments revision only, never edits a business record.
 const saved=await rpc('aqarak_demo_commit',{p_expected_revision:a.revision,p_payload:a.payload},sessions.manager);
 assert.equal(saved.conflict,false);assert.ok(saved.revision>a.revision);console.log('PASS cloud write (no business data changed)');
 const second=await rpc('aqarak_demo_read',{p_revision:a.revision},sessions.employee);
 assert.equal(second.revision,saved.revision);assert.deepEqual(second.payload,a.payload);console.log('PASS second independent session observes same revision');
 console.log('LIVE CLOUD CONNECTIVITY PASS');
})().catch(e=>{console.error('LIVE TEST FAILED:',e.message);process.exitCode=1});
