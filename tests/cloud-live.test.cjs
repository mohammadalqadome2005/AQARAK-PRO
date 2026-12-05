// Read-only live smoke of the synthetic demo. Never print passwords or tokens.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const dns=require('node:dns').promises;
const src=fs.readFileSync('aqarak-cloud.js','utf8');
const base=src.match(/const base="([^"]+)"/)[1];
const key=src.match(/key="([^"]+)"/)[1];
const roles=['admin','manager','employee','accountant','customer'];
const req=async(path,body,token)=>{
 const res=await fetch(base+path,{method:body===undefined?'GET':'POST',headers:{apikey:key,'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},...(body===undefined?{}:{body:JSON.stringify(body)}),signal:AbortSignal.timeout(25000)});
 if(!res.ok)throw Error(path.split('?')[0]+' HTTP '+res.status);
 return res.json().catch(()=>null);
};
(async()=>{
 assert.ok((await dns.lookup(new URL(base).hostname,{all:true})).length);
 console.log('PASS DNS');
 const catalog=await req('/rest/v1/aqarak_demo_catalog?id=eq.1&select=revision,payload');
 assert.ok(catalog[0]?.payload?.properties?.length);console.log('PASS public catalog HTTPS');
 const accounts=JSON.parse(process.env.AQARAK_TEST_ACCOUNTS||'{}');
 assert.deepEqual(Object.keys(accounts).sort(),roles.slice().sort(),'BLOCKED: configure private AQARAK_TEST_ACCOUNTS; live authentication not tested');
 for(const role of roles){
  const a=accounts[role];assert.ok(a.username&&a.email&&a.password,'Missing test account fields');
  let session;
  try{
   session=await req('/auth/v1/token?grant_type=password',{email:a.email,password:a.password});
   const token=session.access_token;
   const user=await req('/auth/v1/user',undefined,token);
   assert.equal(user.app_metadata.aqarak_username,a.username);
   assert.equal(user.app_metadata.aqarak_role,role);
   assert.equal(user.app_metadata.aqarak_demo,true);
   const read=await req('/rest/v1/rpc/aqarak_demo_read',{p_revision:-1},token);
   assert.equal(read.payload._scope,role);
   assert.ok(read.payload.accounts.every(a=>!('password' in a)));
   const stale=await req('/rest/v1/rpc/aqarak_demo_commit',{p_expected_revision:-1,p_payload:read.payload},token);
   assert.equal(stale.conflict,true);
   console.log('PASS '+role+' live identity, scoped read and stale revision denial');
  }finally{if(session?.access_token)try{await req('/auth/v1/logout?scope=local',{},session.access_token)}catch{}}
 }
 console.log('PASS live read-only verification; no business records modified');
})().catch(e=>{console.error('LIVE TEST FAILED:',e.message);process.exitCode=1});
