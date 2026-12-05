// Run: node tests/cloud-sync.test.cjs
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'..','aqarak-cloud.js'),'utf8');
const cloud=new Function(source+';return AqarakCloud')();
(async()=>{
let remote={revision:1,payload:{properties:[{id:1,price:100}],accounts:[]}},local={},messages=[],commits=0,readGate=null,failRead=false,loginGate=null,logouts=[];
const memory=new Map();const store={getItem:k=>memory.get(k)||null,setItem:(k,v)=>memory.set(k,v),removeItem:k=>memory.delete(k)};
const identity={id:'mock-user',app_metadata:{aqarak_demo:true,aqarak_username:'manager',aqarak_role:'manager'}};
const mock=async(url,o)=>{
 let body=o.body?JSON.parse(o.body):null,result;
 if(url.includes('grant_type=password')){if(loginGate)await loginGate;result={access_token:'mock',refresh_token:'mock',expires_at:Date.now()/1000+3600,user:identity};}
 else if(url.endsWith('/auth/v1/user'))result=identity;
 else if(url.endsWith('aqarak_demo_read')){if(readGate)await readGate;if(failRead)throw Error('offline');result={revision:remote.revision,payload:body.p_revision===remote.revision?null:JSON.parse(JSON.stringify(remote.payload))};}
 else if(url.endsWith('aqarak_demo_commit')){commits++;if(body.p_expected_revision!==remote.revision)result={conflict:true,revision:remote.revision};else{remote={revision:remote.revision+1,payload:body.p_payload};result={conflict:false,revision:remote.revision};}}
 else if(url.includes('/logout')){logouts.push(url);result={};}
 else throw Error(url);return {ok:true,json:async()=>result};
};
const c=cloud.make({fetcher:mock,storage:store,readDb:()=>local,applyDb:x=>local=x,status:(...a)=>messages.push(a)});
let loginRelease;loginGate=new Promise(r=>loginRelease=r);const signing=c.login('manager','mock-test-only');await assert.rejects(c.login('manager','mock-test-only'));await assert.rejects(c.logout());loginRelease();await signing;loginGate=null;assert.equal(local.properties[0].price,100);
await assert.rejects(c.login('manager','mock-test-only'));
local.properties[0].price=200;c.changed();await c.flush();assert.equal(remote.payload.properties[0].price,200);
remote={revision:3,payload:{properties:[{id:1,price:300}],accounts:[]}};await c.pull();assert.equal(local.properties[0].price,300);
remote={revision:4,payload:{properties:[{id:1,price:400}],accounts:[]}};local.properties[0].price=350;c.changed();await assert.rejects(c.flush());assert.equal(remote.payload.properties[0].price,400);assert.equal(c.pending().properties[0].price,350);
failRead=true;await assert.rejects(c.discard());assert.equal(c.pending().properties[0].price,350);assert.equal(c.hasPending(),true);failRead=false;
await c.discard();assert.equal(local.properties[0].price,400);assert.equal(c.hasPending(),false);
let release;readGate=new Promise(r=>release=r);remote={revision:5,payload:{properties:[{id:1,price:500}],accounts:[]}};const read=c.pull();await c.logout();release();assert.equal(await read,false);assert.equal(local.properties[0].price,400);assert.equal(c.isSignedIn(),false);assert.equal(memory.size,0);assert.ok(logouts.every(u=>u.endsWith('/logout?scope=local')));
await c.login('manager','mock-test-only');assert.equal(local.properties[0].price,500);
const second=cloud.make({fetcher:mock,storage:store,readDb:()=>local,applyDb:x=>local=x});assert.equal((await second.restore()).role,'manager');await second.logout();
console.log('PASS: login, save, pull, conflict, failed recovery preserves pending changes, recovery, logout during pull (mock transport)');
})().catch(e=>{console.error(e);process.exitCode=1});
