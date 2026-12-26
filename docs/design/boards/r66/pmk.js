// 395-397: make your own thing by talking. Blank, taking shape, first entry; Stop and Undo at each step; every part in its place. node pmk.js [paper|black] [rm]
const {chromium}=require('/opt/node22/lib/node_modules/playwright');
(async()=>{const [,,look='paper',rm]=process.argv,b=await chromium.launch(),pg=await b.newPage({viewport:{width:402,height:874},reducedMotion:rm?'reduce':'no-preference'}),errs=[],bad=[];pg.on('pageerror',e=>errs.push(e.message));
await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(500);await pg.evaluate(l=>{phone.dataset.look=l},look);
const ok=(c,m)=>{if(!c)bad.push(m)},T=s=>pg.evaluate(s=>current.querySelector(s)?.textContent??null,s);
const fit=async tag=>{const o=await pg.evaluate(()=>{const PL={title:[24,50,260,48],ask:[24,106,354,76],line:[24,106,354,76],key:[24,196,354,182],cap:[24,378,354,34],wid:[24,412,354,112],doors:[24,634,354,132]},r0=phone.getBoundingClientRect(),k=r0.width/402,out=[],bx=[];
 const R=e=>{const r=e.getBoundingClientRect();return [(r.left-r0.left)/k,(r.top-r0.top)/k,(r.right-r0.left)/k,(r.bottom-r0.top)/k]};
 current.querySelectorAll('.ch-c[data-p]').forEach(e=>{const [x,y,w,h]=PL[e.dataset.p],q=R(e);if(q[0]<x-1||q[1]<y-1||q[2]>x+w+1||q[3]>y+h+1)out.push(e.dataset.p+q.map(Math.round));if(e.scrollWidth>e.clientWidth+1)out.push('cut '+e.dataset.p);bx.push([e.dataset.p,q])});
 const v=current.querySelector('.mk-say'),vq=R(v);if(v.scrollHeight>v.clientHeight+1)out.push('voice too tall');bx.push(['voice',vq]);
 bx.forEach((a,i)=>bx.forEach((c,j)=>{if(i<j&&a[1][0]<c[1][2]-1&&c[1][0]<a[1][2]-1&&a[1][1]<c[1][3]-1&&c[1][1]<a[1][3]-1)out.push('overlap '+a[0]+'/'+c[0])}));
 // the keystone's own ink stays in its slot and its three texts don't touch
 const S=current.querySelector('.mk-key svg');if(S){const L=[...S.querySelectorAll('text')].map(t=>{const cs=getComputedStyle(t);mctx.font=cs.fontWeight+' '+cs.fontSize+' '+cs.fontFamily;const m=mctx.measureText(t.textContent),x=+t.getAttribute('x'),y=+t.getAttribute('y');return [t.getAttribute('class'),x-m.actualBoundingBoxLeft,y-m.actualBoundingBoxAscent,x+m.actualBoundingBoxRight,y+m.actualBoundingBoxDescent]});
  L.forEach((a,i)=>{if(a[1]<-4||a[2]<-3||a[3]>357||a[4]>185)out.push('key ink '+a.map(z=>typeof z==='number'?Math.round(z):z));L.forEach((c,j)=>{if(i<j&&a[1]<c[3]&&c[1]<a[3]&&a[2]<c[4]&&c[2]<a[4])out.push('key overlap '+a[0]+'/'+c[0])})})}
 return out});if(o.length)bad.push(tag+': '+o.join('; '))};
const at=(n,m)=>pg.waitForFunction(([n,m])=>__mk.at===n&&__mk.mode===m,[n,m],{timeout:9000}),tap=()=>pg.evaluate(()=>current.querySelector('.ch-act').click()),undo=()=>pg.evaluate(()=>current.querySelector('.receipt button').click());
for(const k of ['coffee','books','once']){await pg.evaluate(k=>{reset('home');go('make',{k})},k);await pg.waitForTimeout(rm?400:1700);await fit(k+' blank');ok(await T('[data-p="ask"]')==='What do you want to keep track of?',k+' question');
 ok(await pg.evaluate(()=>!current.querySelector('.mk-key')),k+' blank shows a number');
 // stop while it dries: nothing kept
 await tap();await at(0,'dry');ok(await pg.evaluate(()=>[...current.querySelectorAll('.ch-c[data-p]')].every(e=>e.classList.contains('gh'))),k+' not all ghosts while drying');await fit(k+' ghost');await tap();await at(0,'idle');ok(!await T('.ch-ttl'),k+' stop kept the thing');ok(await pg.evaluate(()=>!APPS.includes('make')),k+' stop left a door');
 await tap();const end=k==='once'?2:1;await at(end,'idle');await pg.waitForTimeout(900);await fit(k+' made');ok(await pg.evaluate(()=>!current.querySelector('.gh')&&APPS.includes('make')),k+' made: ghost left or no door');
 if(k!=='once'){ok(await pg.evaluate(()=>current.querySelector('.nm').getAttribute('fill')==='none'),k+' claims a zero');
  await tap();await at(2,'idle');await pg.waitForTimeout(900);await fit(k+' first entry');await undo();await at(1,'idle');ok(await pg.evaluate(()=>current.querySelector('.nm').getAttribute('fill')==='none'),k+' entry not undone');
  await tap();await at(2,'idle');await pg.waitForTimeout(300)}
 else{await undo();await at(0,'idle');ok(!await T('.ch-ttl'),'once: one undo leaves the thing');ok(await pg.evaluate(()=>!APPS.includes('make')),'once: door left')}}
// undo the making itself
await pg.evaluate(()=>{reset('home');go('make',{k:'coffee'})});await pg.waitForTimeout(400);await tap();await at(1,'idle');await undo();await at(0,'idle');ok(!await T('.ch-ttl'),'undo leaves the thing');
await pg.evaluate(()=>{go('make',{k:'coffee',at:2});});await pg.waitForTimeout(500);await fit('opened at first entry');await pg.evaluate(()=>reset('home'));await pg.waitForTimeout(500);ok(await pg.evaluate(()=>APPS.includes('make')&&ROOMS.make.fact==='2 cups today'),'Bridge row');
console.log(look,rm||'',bad.length||errs.length?'BAD':'ok',bad,errs);await b.close()})();
