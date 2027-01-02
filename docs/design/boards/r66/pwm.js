// 392, 393: the Watch's and the Purse's pages agree with themselves. The Watch: Today's line counts its own rows, the
// week's fact counts the tended days, three plain facts sit under the week, nothing says missed or a run of days. The
// Purse: every amount has a small "about", an index has none, the foot is Log (Make on Mine) and swaps once, and the
// Food page's note has no full stop.
const {chromium}=require('/opt/node22/lib/node_modules/playwright');const look=process.argv[2]||'paper';
(async()=>{const b=await chromium.launch({executablePath:'/opt/pw-browsers/chromium'});const pg=await b.newPage({viewport:{width:402,height:874}});const errs=[];pg.on('pageerror',e=>errs.push(e.message));
 await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(500);await pg.evaluate(l=>{phone.dataset.look=l},look);
 let bad=0;const ok=(c,m)=>{console.log((c?'ok   ':'FAIL ')+m);if(!c)bad++};
 const open=async(id,p)=>{await pg.evaluate(([id,p])=>{reset('home');go(id,p)},[id,p]);await pg.waitForTimeout(700)};
 const rows=()=>pg.evaluate(()=>[...current.querySelectorAll('.lvr')].map(e=>({t:e.querySelector('.lt').textContent,v:(e.querySelector('.lv')||{}).textContent||'',about:!!e.querySelector('.lv small'),
  clash:(()=>{const a=e.querySelector('.lt'),v=e.querySelector('.lv');if(!v)return false;const r=document.createRange();r.selectNodeContents(a);return r.getBoundingClientRect().right>v.getBoundingClientRect().left-4})()})));
 const txt=()=>pg.evaluate(()=>current.innerText);const verb=()=>pg.evaluate(()=>[...current.querySelectorAll('.act')].map(a=>a.innerText.replace(/\s+/g,' ').trim()));
 await open('l1_routines',{door:0});let r=await rows();const done=r.filter(x=>x.v==='done').length;const line=await pg.evaluate(()=>current.querySelector('.ldt span').textContent);
 ok(line===done+' tended, '+(r.length-done)+' to go','Today counts its rows: '+line);ok(r.findIndex(x=>x.v==='done')===r.length-done,'what is left comes before what is done');
 for(const [d,row,it] of [[0,'Walk','walk'],[2,'Journal','journal']]){await open('l2_routines',{door:d,it,row});const g=await pg.evaluate(()=>({week:[...current.querySelectorAll('.lbw .y')].length,days:current.querySelectorAll('.lbw > div').length,fact:[...current.querySelectorAll('.lfx div')].find(x=>/this week/i.test(x.textContent)).querySelector('b').textContent,more:[...current.querySelectorAll('.lbd .lbk span')].map(x=>x.textContent)}));
  ok(g.days===7&&String(g.week)===g.fact,row+': '+g.fact+' this week matches the week');ok(g.more.join()==='Last time,Usually,In all',row+': three facts under the week');ok(!/missed|failed|in a row|streak/i.test(await txt()),row+': no missed, no run of days')}
 for(let d=0;d<6;d++){await open('l1_money',{door:d});r=await rows();const wrong=r.filter(x=>/\d/.test(x.v)&&!/^(74|102\.4|0|Oct 31)$/.test(x.v)&&!x.about);
  ok(!wrong.length&&!r.some(x=>x.clash),'Purse door '+d+': amounts say about, nothing overlaps'+(wrong.length?' '+JSON.stringify(wrong):''));const v=await verb();ok(v.length===1&&v[0].startsWith(d===5?'Make an index':'Log '),'Purse door '+d+': foot '+v)}
 await open('l1_money',{door:4});const across=async()=>{await pg.evaluate(()=>{const t=current.querySelector('.ldt'),q=t.getBoundingClientRect(),o={bubbles:true,pointerId:1,clientY:q.top+10};t.setPointerCapture=()=>{};t.dispatchEvent(new PointerEvent('pointerdown',{...o,clientX:q.right-20}));t.dispatchEvent(new PointerEvent('pointerup',{...o,clientX:q.right-140}))});await pg.waitForTimeout(700)};
 await across();let v=await verb();ok(v.length===1&&/^Make an index/.test(v[0]),'across to Mine: one foot, Make');await across();v=await verb();ok(v.length===1&&/^Log a spend/.test(v[0]),'across to This month: one foot, Log');
 await open('l2_money',{door:1,it:'food',row:'Food'});const n=await pg.evaluate(()=>[current.querySelector('.lbn').textContent,current.querySelectorAll('.lbd .lbk b small').length]);ok(n[0]==='The newest 5 of 12 this month'&&n[1]===5,'Food: note '+n[0]);
 ok(!errs.length,'no page errors '+errs.slice(0,3));console.log(bad?'FAILED '+bad:'all ok');await b.close();process.exit(bad?1:0)})();
