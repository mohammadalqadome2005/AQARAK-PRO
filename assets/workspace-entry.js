/* Lazy additive workspace, with the existing layout and session. */
(()=>{
 const label=()=>document.documentElement.lang==='en'?'Portfolio, projects & documents':'المحفظة والمشاريع والمستندات';
 let pending;
 function attach(host){
  if(!host||!['manager','employee','accountant','customer'].includes(current()?.role)||host.querySelector('[data-workspace-entry]'))return;
  const card=document.createElement('div'),b=document.createElement('button');card.className='card';card.dataset.workspaceEntry='1';b.type='button';b.dataset.workspaceOperations='1';b.className='secondary';b.textContent=label();
  b.onclick=async()=>{b.disabled=true;try{if(!window.AqWorkspace){pending??=new Promise((resolve,reject)=>{const s=document.createElement('script');s.src='./assets/workspace-ops.js';s.onload=resolve;s.onerror=()=>{pending=null;s.remove();reject(Error('Workspace unavailable'))};document.head.append(s)});await pending}await window.AqWorkspace.open()}catch(e){aqShow(label(),'<p role="alert">'+E(e.message)+'</p>')}finally{b.disabled=false}};
  const comm=document.createElement('button');comm.type='button';comm.className='secondary';comm.textContent=document.documentElement.lang==='en'?'Messages, support & offers':'المحادثات والدعم والعروض';
  comm.onclick=async()=>{comm.disabled=true;try{if(!window.AqContact)await new Promise((resolve,reject)=>{const s=document.createElement('script');s.src='./assets/contact.js';s.onload=resolve;s.onerror=reject;document.head.append(s)});await window.AqContact.open()}catch(e){aqShow(comm.textContent,'<p role="alert">'+E(e.message||'Unavailable')+'</p>')}finally{comm.disabled=false}};
  card.append(b,comm);host.prepend(card)
 }
 const old=render;render=function(...args){const result=old(...args);if(['home','contracts','properties','finance','analytics'].includes(page))attach(document.querySelector('#main'));return result};
 const shop=publicView;publicView=function(...args){const result=shop(...args);if(current()?.role==='customer')attach(document.querySelector('.storefront main'));return result};
})();
