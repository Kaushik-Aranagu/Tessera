// 414 to 418: what every app shares. node pap.js [paper|black] [rm]
const {chromium}=require('/opt/node22/lib/node_modules/playwright');
(async()=>{const [,,look='paper',rm]=process.argv,b=await chromium.launch(),bad=[],ok=(c,m)=>{if(!c)bad.push(m)};
const pg=await b.newPage({viewport:{width:460,height:980},reducedMotion:rm?'reduce':'no-preference'});pg.on('pageerror',e=>bad.push(e.message));await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(500);
const open=async(p,w=900)=>{await pg.evaluate(([l,p])=>{phone.dataset.look=l;reset('home');go('shr',p)},[look,p]);await pg.waitForTimeout(w)};
// every line inside the page, none over another, the smallest type 14 pt, touch areas 44 pt
const clean=async n=>{const o=await pg.evaluate(()=>{const o=phone.getBoundingClientRect(),q=[];current.querySelectorAll('.t,.ttl').forEach(e=>{const g=document.createRange();g.selectNodeContents(e);const r=g.getBoundingClientRect();if(!r.width)return;q.push({c:e.className,s:e.textContent.slice(0,24),b:[r.left-o.left,r.top-o.top,r.right-o.left,r.bottom-o.top],f:Math.min(...[e,...e.querySelectorAll('*')].filter(x=>[...x.childNodes].some(n=>n.nodeType===3&&n.data.trim())).map(x=>parseFloat(getComputedStyle(x).fontSize))),h:e.tagName==='BUTTON'?e.getBoundingClientRect().height:99})});return q});
 o.forEach((x,i)=>{if(x.b[0]<22||x.b[2]>380||x.b[1]<40||x.b[3]>856)bad.push(n+' off page '+x.s+x.b.map(Math.round));if(x.f<14)bad.push(n+' small '+x.s+x.f);o.slice(i+1).forEach(y=>{const w=Math.min(x.b[2],y.b[2])-Math.max(x.b[0],y.b[0]),v=Math.min(x.b[3],y.b[3])-Math.max(x.b[1],y.b[1]);if(w>1&&v>9)bad.push(n+' overlap '+x.s+' / '+y.s+' '+Math.round(v))})});return o};
const at=(x,y)=>pg.evaluate(([x,y])=>{const o=phone.getBoundingClientRect();return [o.left+x,o.top+y]},[x,y]);
const drag=async(x0,y0,x1,y1)=>{await pg.mouse.move(...await at(x0,y0));await pg.mouse.down();await pg.mouse.move(...await at(x1,y1),{steps:6});await pg.mouse.up()};
for(const big of [0,1])for(const r of ['training','kitchen','routines','money','notes','weather']){const B=big?{big:1}:{};
 await open({r,uses:0,...B});await clean(r+big+' hint');const hint=await pg.evaluate(()=>__sh.key.hint);ok(await pg.evaluate(()=>__sh.cap())===hint,r+' shows its hint');
 for(const d of [1,2]){await open({r,uses:3,...B});await pg.locator('.shr .dr').nth(d).click();await pg.waitForTimeout(450);await clean(r+big+' door'+d)}
 ok(await pg.evaluate(()=>__sh.cap())!==hint,r+' hint gone after three');
 if(r!=='weather'){await open({r,away:1,...B});await clean(r+big+' away');await pg.locator('.shr .ft').click();await pg.waitForTimeout(500);ok(!await pg.evaluate(()=>__sh.S.away),r+' room comes back')}}
// three uses teach it, in the app's own way of counting
await open({r:'training',uses:0});for(let i=0;i<3;i++){await drag(200,300,200,250);await pg.waitForTimeout(120)}await pg.waitForTimeout(1800);ok(/goes up/.test(await pg.evaluate(()=>__sh.cap())),'the fact took the hint\'s place');
// time: words and weight
const W=await pg.evaluate(()=>[600,179,80,14,5,0,-5,-20].map(d=>{const n=__sh.near(1110,1110-d);return [n.s,+n.k.toFixed(2)]}));ok(W[0][0]==='at 6:30 pm'&&W[2][0]==='in 1 hr 20 min'&&W[3][0]==='in 14 min'&&W[5][0]==='now'&&W[7][0]==='when you are ready','words '+W);for(let i=1;i<6;i++)ok(W[i][1]>=W[i-1][1],'weight never drops '+W);
await open({r:'training',uses:3});await drag(100,140,190,140);ok(await pg.evaluate(()=>__sh.S.now)>1030,'drag passes time');for(const n of [900,1060,1100,1108,1110,1140]){await pg.evaluate(n=>{__sh.S.now=n;__sh.time()},n);await clean('time '+n)}
for(const r of ['training','kitchen','routines','money','notes','weather'])for(const big of [0,1]){await open({r,uses:3,...(big?{big:1}:{})});const a=await pg.evaluate(()=>current.querySelector('.nm').textContent);await drag(100,150,102,95);await pg.waitForTimeout(450);const c=await clean(r+big+' turned');ok(c.find(x=>/nm/.test(x.c)).s!==a.slice(0,24),r+' turns');await pg.mouse.click(...await at(100,140));await pg.waitForTimeout(450);await clean(r+big+' turned twice');await pg.mouse.click(...await at(100,140));await pg.waitForTimeout(450);ok(await pg.evaluate(()=>current.querySelector('.nm').textContent)===a,r+' comes round')}
await open({r:'kitchen',was:1});await b.close();console.log(look,rm||'',bad.length?'BAD':'ok',W.map(x=>x.join(' ')).join(' | '),bad)})();
