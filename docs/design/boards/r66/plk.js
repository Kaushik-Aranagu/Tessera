// Probe for sheets 401 to 406: the Deck's missing pages. node plk.js [paper|black] [rm]
const {chromium}=require('/opt/node22/lib/node_modules/playwright');
(async()=>{
const look=process.argv[2]||'paper',rm=process.argv[3]==='rm';
const b=await chromium.launch(),pg=await b.newPage({viewport:{width:402,height:874},reducedMotion:rm?'reduce':'no-preference'});
const bad=[];pg.on('pageerror',e=>bad.push('error '+e.message));
await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(500);
await pg.evaluate(l=>{phone.dataset.look=l;window.top1=()=>{const t=[...document.querySelectorAll('#phone .ldt')].pop();return t?t.parentElement:phone}},look);
const w=t=>pg.waitForTimeout(t),ok=(n,c,x)=>{if(!c)bad.push(n+(x!==undefined?' ('+x+')':''))};
const show=async(id,p)=>{await pg.evaluate(([id,p])=>{reset('home');const M=MAP.find(m=>/missing pages/.test(m.app)).screens;go(id,typeof p==='number'?{...M[p][2]}:p)},[id,p]);await w(1000)};
const q=s=>pg.evaluate(s=>{const e=top1().querySelector(s);return e?e.textContent:null},s);
const has=s=>pg.evaluate(s=>top1().textContent.includes(s),s);
const box=async(s,i)=>{const h=await pg.evaluateHandle(([s,i])=>top1().querySelectorAll(s)[i||0],[s,i]);return h.asElement().boundingBox()};
const click=async t=>{const h=await pg.evaluateHandle(t=>[...top1().querySelectorAll('.lvr,.lvw')].find(e=>e.querySelector('.lt').textContent===t),t);const e=h.asElement();if(!e){bad.push('no row '+t);return}await e.click();await w(900)};
const act=async()=>{const x=await box('.act');await pg.mouse.click(x.x+30,x.y+15);await w(900)};
const drag=async(x,y,dx,dy)=>{await pg.mouse.move(x,y);await pg.mouse.down();await pg.mouse.move(x+dx/2,y+dy/2,{steps:4});await pg.mouse.move(x+dx,y+dy,{steps:4});await w(60);await pg.mouse.up();await w(700)};
// every page: nothing overlaps, runs off the side, is under 10 pt, or ends in a full stop
const check=async n=>{const r=await pg.evaluate(()=>{
 const S=top1(),P=phone.getBoundingClientRect(),k=P.width/402||1,out=[],bx=[];
 S.querySelectorAll('.ldt b,.ldt span,.lcap,.lfx div > b,.lfx div > span,.lpg .lt,.lpg .lv,.lpg .ls,.lws,.lbd .lt,.lbd .lv,.lbd .ls,.lbd p,.lbk span,.lbk em,.lbk b,.led .ln,.tw2 > span,.lbig > span,.av,.ao').forEach(e=>{
  const t=e.textContent.trim();if(!t)return;let o=1,sc=1;
  for(let x=e;x&&x!==S;x=x.parentElement){const c=getComputedStyle(x);o*=+c.opacity;const m=/matrix\(([-\d.]+)/.exec(c.transform);if(m)sc*=+m[1]}
  if(o<.2)return;const g=document.createRange();g.selectNodeContents(e);const R=g.getBoundingClientRect(),f=parseFloat(getComputedStyle(e).fontSize)*sc;if(!R.width)return;
  if(f<9.9)out.push('small '+f.toFixed(1)+' '+t);
  if(R.left<P.left+20*k||R.right>P.right-20*k)out.push('off the side '+t);
  if(/\.$/.test(t))out.push('full stop '+t);
  const lines=Math.max(1,Math.round(R.height/(f*k*1.35))),c=lines>1?0:Math.max(0,(R.height-f*k*.8)/2);
  bx.push([t,R.left,R.top+c,R.right,R.bottom-c,e])});
 for(let i=0;i<bx.length;i++)for(let j=i+1;j<bx.length;j++){const a=bx[i],b=bx[j];if(a[5].contains(b[5])||b[5].contains(a[5]))continue;
  const x=Math.min(a[3],b[3])-Math.max(a[1],b[1]),y=Math.min(a[4],b[4])-Math.max(a[2],b[2]);if(x>1&&y>1)out.push('overlap '+a[0]+' / '+b[0]+' '+y.toFixed(1))}
 return out});r.forEach(x=>bad.push(n+': '+x))};
const ids=['l2_training','l2_training','l2_training','l2_training','l2_training','lx_training','lx_training','l2_training','l1_training'];
for(let i=0;i<9;i++){await show(ids[i],i);await check('page '+(i+1))}
for(const [d,l] of [[0,['Bench','Overhead press','Cable row','Dips']],[3,['Squat','Deadlift','5 k']],[1,['Monday','Wednesday','Thursday']]])
 for(const x of l){await show('l1_training',{door:d});await click(x);ok(x+' opens',(await q('.ldt b'))===x);await check(x)}
// a routine, a lift inside it, and back
await show('l1_training',{door:2});await click('Push A');ok('routine',(await q('.ldt b'))==='Push A');await click('Bench');
ok('lift in the routine',(await q('.ldt b'))==='Bench');ok('nav word is the routine',(await q('.lnav'))==='Push A',await q('.lnav'));
await pg.evaluate(()=>back());await w(900);ok('back to the routine',(await q('.ldt b'))==='Push A');
// change: the second word, turn a number, take a lift out, undo, add one, done
let x=await box('.act');await drag(x.x+90,x.y+15,-80,0);await act();ok('changing',await has('Add a lift'));
const sets=()=>pg.evaluate(()=>window.__ed&&__ed.n);ok('12 sets',(await sets())===12,await sets());
x=await box('.led .a');await drag(x.x+40,x.y+10,0,-26);ok('one more set',(await sets())===13,await sets());ok('facts keep up',(await q('.lfx div:nth-child(2) .nv'))==='13',await q('.lfx div:nth-child(2) .nv'));await check('changing');
x=await box('.led .ln',3);await drag(x.x+90,x.y+10,-80,0);ok('taken out',(await sets())===11,await sets());
ok('undo offered',await pg.evaluate(()=>{const u=[...phone.querySelectorAll('*')].filter(e=>e.textContent.trim()==='Undo').pop();if(u)u.click();return !!u}));await w(600);ok('undo puts it back',(await sets())===13,await sets());
await click('Add a lift');ok('wheel to add',(await q('.ldt b'))==='Add a lift');await pg.evaluate(()=>__wh.to(5));await w(700);ok('foot follows',(await q('.act .ao'))==='Face pull',await q('.act .ao'));
await act();ok('back with it in',await has('Face pull'));await check('changing five');await act();ok('done',!(await has('Add a lift')));await check('routine of five');
// the wheel at every place, and by drag
await show('l1_training',{door:2});await click('22 more');ok('22 more opens the wheel',(await q('.lvw .lt'))==='Push A');
for(let i=0;i<12;i++){await pg.evaluate(i=>__wh.to(i),i);await w(rm?60:460);await check('wheel '+i)}
x=await box('.lwh');const p0=await pg.evaluate(()=>__wh.p);await drag(x.x+100,x.y+100,0,90);const p1=await pg.evaluate(()=>__wh.p);ok('drag turns the wheel',p1<p0&&p1===Math.round(p1),p0+' to '+p1);
// a best by hand, and the first routine
await show('l1_training',{door:3});await act();ok('add a best',(await q('.ldt b'))==='Add a best');await act();ok('best page',await has('Reps'));
x=await box('.lbig b');await pg.mouse.click(x.x+x.width-15,x.y+20);await w(500);ok('weight turns',/^115 lb for 5/.test(await q('.act .ao')),await q('.act .ao'));await check('best turned');
await show('l1_training',{door:2,first:1});await click('Full body');ok('first routine',(await q('.ldt b'))==='Full body');await check('first routine');
console.log(look+(rm?' rm':''),bad.length?bad.join('\n'):'ok');await b.close()})();
