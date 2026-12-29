// 409 to 412: Tess and her experts at work. node ptm.js [paper|black] [rm]
const {chromium}=require('/opt/node22/lib/node_modules/playwright');
(async()=>{const [,,look='paper',rm]=process.argv,b=await chromium.launch(),bad=[],ok=(c,m)=>{if(!c)bad.push(m)};
const pg=await b.newPage({viewport:{width:402,height:874},reducedMotion:rm==='rm'?'reduce':'no-preference'});pg.on('pageerror',e=>bad.push(e.message));await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(400);
const open=async(id,p={},w=1500)=>{await pg.evaluate(([l,id,p])=>{phone.dataset.look=l;reset('home');go(id,p)},[look,id,p]);await pg.waitForTimeout(w)};
const S=()=>pg.evaluate(()=>{const r=e=>{const b=e.getBoundingClientRect();return [b.left,b.top,b.right,b.bottom].map(Math.round)},c=current;return {s:c.querySelector('.tms')?.textContent,act:c.querySelector('.act')?.textContent,un:c.querySelector('.un3')?.textContent,all:c.textContent,
 boxes:[...c.querySelectorAll('.tms,.tmq,.tmn,.tml,.tr,.tw3 button,.trq,.tf3,.act .av,.act .ao,.un3')].filter(e=>e.textContent.trim()&&getComputedStyle(e).visibility!=='hidden').map(e=>{const q=document.createRange();q.selectNodeContents(e);const b=e.matches('.tr')?e.querySelector('.a').getBoundingClientRect():q.getBoundingClientRect();return {t:e.textContent.slice(0,24),b:[b.left,b.top,b.right,b.bottom].map(Math.round),c:e.className}}),
 k:K,tess:r($('#tess'))}});
const clean=async(n)=>{const s=await S(),B=s.boxes;B.forEach((x,i)=>{if(x.b[0]<20||x.b[2]>384||x.b[3]>868)bad.push(n+' off the page '+JSON.stringify(x));B.slice(i+1).forEach(y=>{const w=Math.min(x.b[2],y.b[2])-Math.max(x.b[0],y.b[0]),v=Math.min(x.b[3],y.b[3])-Math.max(x.b[1],y.b[1]);if(w>2&&v>9)bad.push(n+' overlap '+x.t+' / '+y.t+' '+v)})});return s};
for(let i=0;i<5;i++){await open('tm',{i});const s=await clean('ask '+i);if(i===4)ok(!/bench days, logged/.test(s.s)&&/Private room/.test(s.all),'private')}
await open('tm',{first:1});await clean('first');
await open('tm',{},1300);await pg.mouse.move(250,370);await pg.mouse.down();await pg.mouse.move(330,370,{steps:4});await pg.mouse.up();await pg.waitForTimeout(900);let s=await clean('dragged');ok(/This afternoon/.test(s.s),'drag goes back '+s.s);ok(Math.abs(((s.tess[0]+s.tess[2])/2-24)/s.k-62)<4,'she stands with them '+s.tess);
await open('tm',{live:1},4000);s=await clean('live');ok(/2 at work/.test(s.s)&&/^Stop/.test(s.act),'live '+s.s);
const g=await pg.evaluate(()=>{const r=__tm.A.Galley.e.getBoundingClientRect();return [r.left+20,r.top+15]});await pg.mouse.move(...g);await pg.mouse.down();await pg.mouse.move(g[0]+90,g[1],{steps:5});await pg.mouse.up();await pg.waitForTimeout(500);s=await S();ok(/1 at work/.test(s.s)&&/Galley won’t be/.test(s.s),'one stopped '+s.s);await pg.waitForTimeout(1400);s=await clean('one gone');ok(await pg.evaluate(()=>__tm.A.Galley.at==='hm'),'the stopped one went home');
await pg.waitForFunction(()=>__tm.st.phase==='done',null,{timeout:15000});s=await S();ok(/without the Galley/.test(s.s),'says who is missing '+s.s);
await open('tm',{live:1},7300);const a=await pg.evaluate(()=>{const r=current.querySelector('.act').getBoundingClientRect();return [r.left+15,r.top+16]});await pg.mouse.click(...a);await pg.waitForTimeout(700);s=await clean('all stopped');ok(/Stopped, nothing changed/.test(s.s)&&/took the bench set back/.test(s.all)&&!s.un&&/^Again/.test(s.act)&&!(await pg.evaluate(()=>__tm.live)),'stop all '+JSON.stringify([s.s,s.un,s.act]));
for(const who of ['Deck','Galley','Tess','Private room','Lookout'])for(const f of [0,1,2]){await open('tm_one',{who,f},900);await clean(who+' '+f)}
await open('tm_one',{who:'Deck',f:1},900);await pg.evaluate(()=>__one.forget(1));await pg.waitForTimeout(300);s=await S();ok(!/skip dips/.test(s.all)&&/Forgotten/.test(s.un),'forget');await pg.click('.un3 button');await pg.waitForTimeout(300);ok(/skip dips/.test((await S()).all),'forget undone');
for(let r=0;r<9;r++){await open('tm_run',{r},1300);await clean('run '+r)}
await open('tm_run',{r:0},1200);await pg.evaluate(()=>{});const u=await pg.evaluate(()=>{const r=current.querySelector('.act').getBoundingClientRect();return [r.left+15,r.top+16]});await pg.mouse.click(...u);await pg.waitForTimeout(500);s=await S();ok(/taken back/.test(s.all)&&/^Put back/.test(s.act),'undo a run '+s.act);
await pg.evaluate(()=>{const m=MAP.find(g=>/409/.test(g.app)).screens.find(x=>x[1]==='A long question');reset('home');go(m[0],m[2])});await pg.waitForTimeout(1300);await clean('long');
/* nothing runs at rest: the letters stop */
await open('tm',{},2500);ok(await pg.evaluate(()=>new Promise(r=>{const w=()=>JSON.stringify(Object.values(__tm.A).map(a=>a.v.w));const x=w();setTimeout(()=>r(w()===x),500)})),'letters still move at rest');
await pg.evaluate(()=>back());await pg.waitForTimeout(1900);ok((await S()).tess[1]>650,'she goes back to her corner '+(await S()).tess);
console.log(look,rm||'',bad.length?'BAD':'ok',bad);await b.close()})();
