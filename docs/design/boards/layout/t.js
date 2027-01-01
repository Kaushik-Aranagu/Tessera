const {chromium}=require('playwright');(async()=>{const mob=process.argv[2]==='m';const b=await chromium.launch(),p=await b.newPage(mob?{viewport:{width:393,height:760}}:{viewport:{width:1160,height:930}});const er=[];p.on('pageerror',e=>er.push(e.message));p.on('console',m=>m.type()==='error'&&er.push(m.text()));await p.goto('file:///home/user/layout/index.html');await p.waitForTimeout(1300);
const r=await p.locator('#cv').boundingBox(),k=r.width/402,at=(x,y)=>[r.x+x*k,r.y+y*k],st=()=>p.evaluate(()=>({M:__mix.M,bands:JSON.stringify(__mix.S.lay.home.bands),under:__mix.S.lay.home.under,B:Object.fromEntries(Object.entries(__mix.B).map(([i,b])=>[i,b.key])),face:__mix.S.face,open:__mix.S.open,say:document.querySelector('#say').textContent}));
const C=id=>p.evaluate(id=>{const b=__mix.B[id];return [b.x+b.w/2,b.y+b.h/2,b]},id);
let n=0;const shot=async t=>p.screenshot({path:(mob?'m':'d')+(n++)+'-'+t+'.png'});
const M=p.mouse,drag=async(a,z,wait=0,mid)=>{await M.move(...at(...a));await M.down();await M.move(...at(a[0]+(z[0]-a[0])*.5,a[1]+(z[1]-a[1])*.5),{steps:6});await M.move(...at(...z),{steps:8});await p.waitForTimeout(wait);if(mid)await shot(mid);await M.up();await p.waitForTimeout(700)};
await shot('rest');
await M.move(...at(290,300));await M.down();await p.waitForTimeout(700);await M.up();await p.waitForTimeout(500);console.log('hold',await st());await shot('mode');
let c=await C('stretch');await drag([c[0],c[1]],[c[0]+186,c[1]-2],60);console.log('trade',(await st()).bands);
c=await C('rain');await drag([c[2].x+c[2].w,c[1]],[c[2].x+c[2].w+150,c[1]],200,'stretching');console.log('stretch',await st());await shot('stretched');
await p.click('#undo');await p.waitForTimeout(500);
c=await C('dinner');const c2=await C('club');await drag([c[0],c[1]],[c2[0],c2[1]],800,'joining');let s=await st();console.log('join',s.bands,s.under,s.say);
c=await C('work');await M.click(...at(c[0],c[1]-120));await p.waitForTimeout(700);console.log('face',(await st()).face);await shot('face');
c=await C('todo');await drag([c[0],c[1]],[412,c[1]],50);console.log('out',(await st()).bands);
await M.click(...at(365,42));await p.waitForTimeout(700);await shot('tray');
const ty=await p.evaluate(()=>__mix.tray);console.log('tray',ty);await M.click(...at(60,874-96+44));await p.waitForTimeout(700);console.log('add',(await st()).bands);
await M.move(...at(290,300));await M.down();await p.waitForTimeout(700);await M.up();console.log('leave',(await st()).M);await p.waitForTimeout(400);
c=await C('dinner');await drag([c[0]+60,c[1]],[c[0]-60,c[1]],0);console.log('turn',(await st()).under,(await st()).bands);
await M.click(...at(290,300));await p.waitForTimeout(700);console.log('open',(await st()).open);await shot('end');
console.log('errors',er,'w',await p.evaluate(()=>document.documentElement.scrollWidth));await b.close()})()
