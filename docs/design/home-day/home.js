{const $=s=>document.querySelector(s),RM=matchMedia('(prefers-reduced-motion: reduce)').matches;
const cl=(v,a=0,b=1)=>Math.max(a,Math.min(b,v)),mix=(a,b,k)=>a+(b-a)*k,sm=k=>{k=cl(k);return k*k*(3-2*k)},rnd=n=>{const s=Math.sin(n*127.1+311.7)*43758.5453;return s-Math.floor(s)};
const hx=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)),mc=(a,b,k)=>a.map((v,i)=>mix(v,b[i],k));
const clock=(t,short)=>{const h=Math.floor(t/60),m=t%60,q=h%12||12;return q+(m||short?':'+String(m).padStart(2,'0'):'')+(short?'':h<12?' am':' pm')};
const ROOM={training:'--training',kitchen:'--kitchen',routines:'--routines',lists:'--lists',notes:'--log'};
const HEAD={training:'Deck',groceries:'Galley',task:'To do',list:'Log',routine:'Watch',meal:'Galley',tomorrow:'Tonight'};
let ver='after',time=1100,idx=0,shown='';
const at=(v,t)=>DAY[v].findLast(r=>r[0]<=t)||DAY[v][0];
const WHY={after:[
 [360,'The one thing left from Sunday','Nothing is near, so it can have the quiet morning, with a small way to start.'],
 [575,'A call at 12:30','From three hours out Home says how long you have, and how long the call takes.'],
 [765,'A free afternoon','Nothing starts for hours, so the old task gets its turn again. The top lines have the rain that starts at 5.'],
 [905,'Rice that goes out today','It shows up before dinner time, when you can still use it.'],
 [985,'Push A is getting close','Under three hours now, so it leads. The top lines have the dinner and what is still missing from 5 pm.'],
 [1110,'You’re in the workout','Home shows the set you’re on and when you started.'],
 [1135,'You stepped away','The workout waits at the top with the exact set you stopped at.'],
 [1165,'Dinner next','When to start it, and how long until then.'],
 [1225,'Read at 9:30','The last thing tonight.'],
 [1295,'The day is done','Tonight is clear, so Home names the first thing tomorrow and what you finished.']],
before:[
 [360,'The same task, all day','A task from Sunday stays on top from morning until 6:25 pm, whatever else is coming.'],
 [765,'Still the same task','The top lines repeat the workout that is also waiting in the big line.'],
 [1105,'“0:00” in the middle of a workout','Home doesn’t know you’ve started. It counts down to nothing.'],
 [1165,'Dinner starts in 15 minutes','Home still shows the library books.'],
 [1225,'Evening','No tomorrow and no sign of what you got done.']]};
const MO=[[480,'Morning'],[735,'Before the call'],[1070,'Before the gym'],[1120,'Mid workout'],[1140,'Set aside'],[1165,'Dinner'],[1310,'Night']];
const esc=s=>s.replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const color=o=>o[4]&&ROOM[o[4]]?`var(${ROOM[o[4]]})`:'var(--ink)';
function whole(big){if(ver==='after')return big;let w=big.split(' '),out=w[0];for(const x of w.slice(1)){if((out+' '+x).length>12)break;out+=' '+x}return out} // today's app cuts a long name to one line
function card(o,dir){const num=o[1].length<=8&&/\d/.test(o[1]),big=whole(o[1]),box=$('#thing'),old=box.lastElementChild,e=document.createElement('div');
 e.innerHTML=`<div class="k">${HEAD[o[0]].toUpperCase()}</div><div class="b ${num?'n':big.length>13?'w2':''}" style="color:${color(o)}">${esc(big)}</div><div class="m">${esc(o[2])}</div><div class="s">${esc(o[3])}</div>`;
 box.append(e);if(old){if(RM||!dir)old.remove();else{old.animate([{opacity:1,transform:'none'},{opacity:0,transform:`translateY(${-40*dir}px)`}],{duration:200,easing:'ease-in',fill:'forwards'}).onfinish=()=>old.remove();
  [...e.children].forEach((c,i)=>c.animate([{opacity:0,transform:`translateY(${36*dir}px)`},{opacity:1,transform:'none'}],{duration:360,delay:90+i*45,easing:'cubic-bezier(.2,.8,.2,1)',fill:'backwards'}))}}}
function paint(dir=1){const r=at(ver,time),things=r[2];idx=Math.min(idx,things.length-1);const o=things[idx],near=/^In \d/.test(o[3])?left(o):o;
 $('#clock').textContent=clock(time,1);$('#at').textContent=clock(time);
 $('#board').innerHTML='<div style="color:var(--date)">Wed, Dec 30</div>'+r[1].map(([t,k,a])=>{const x=k&&t.startsWith(k)?k.length:0;let s=t;if(s.length>27&&s.includes(','))s=s.slice(0,s.lastIndexOf(','));return `<div>${x?`<b style="color:var(${ROOM[a]||'--ink'})">${esc(s.slice(0,x))}</b>`:''}${esc(s.slice(x)).replace(/\d[\d:]*/g,'<i>$&</i>')}</div>`}).join('');
 const key=ver+near.join('|');if(key!==shown){card(near,shown.split('|')[1]===near[1]&&shown.startsWith(ver)?0:dir);shown=key}
 fact();
 const w=WHY[ver].findLast(x=>x[0]<=time);const h=$('#why h2');if(h.textContent!==w[1]){h.textContent=w[1];$('#why p').textContent=w[2]}}
const left=o=>o;
const only=on=>{$('#ph').classList.toggle('only',!!on);$('#diff').setAttribute('aria-pressed',!!on);$('#diff').textContent=on?'Show all of Home':'Show only what changes'};$('#diff').onclick=()=>only(!$('#ph').classList.contains('only'));
/* the wheel, as in the app: three 40 pt places, the middle one 26 pt in its room's color, the others 20 pt with a depth blur; it loops */
const DOOR=[['Log','--log',0],['Lookout','--sun',-1],['Deck','--training',1],['Galley','--kitchen',2],['Watch','--routines',3],['Purse','--purse',-1],['To do','--ink',4],['Settings','--ink',-1]],N=DOOR.length,WH=$('#wheel');
WH.innerHTML='<div id="fact"></div>'+DOOR.map(d=>`<div class="n" role="option">${d[0]}</div>`).join('');const NM=[...WH.querySelectorAll('.n')];let pos=0,aim=0,held=null,raf=0;
const near=()=>((Math.round(pos)%N)+N)%N;let last0=-1;
function fact(){const i=near(),k=DOOR[i][2],t=k<0?'':(x=>x.length>28?x.split(',')[0]:x)(at(ver,time)[4][k]),f=$('#fact');if(f.textContent!==t||last0!==i){f.textContent=t;if(last0!==i&&last0>=0&&!RM)f.animate([{opacity:0,transform:'translateY(6px)'},{opacity:1,transform:'none'}],{duration:220,easing:'ease-out'});last0=i}}
function wheel(){NM.forEach((e,i)=>{let d=((i-pos)%N+N)%N;if(d>N/2)d-=N;const a=Math.min(1,Math.abs(d)),mid=a<.5;e.style.display=Math.abs(d)>2?'none':'';e.style.transform=`translateY(${d*40}px) scale(${1.3-.3*a})`;e.style.filter=RM?'none':`blur(${(1.6*a).toFixed(2)}px)`;e.style.fontWeight=mid?700:400;e.style.color=mid?`var(${DOOR[i][1]})`:'var(--ink2)';e.setAttribute('aria-selected',mid)});fact()}
let vel=0;const roll=()=>{raf=0;if(held!==null)return;vel=(vel+(aim-pos)*.16)*.66;pos+=vel;if(Math.abs(aim-pos)<.002&&Math.abs(vel)<.002)pos=aim;wheel();if(pos!==aim)raf=requestAnimationFrame(roll)};
const spin=k=>{aim=Math.round(aim)+k;if(RM){pos=aim;wheel()}else if(!raf)raf=requestAnimationFrame(roll);try{navigator.vibrate&&navigator.vibrate(4)}catch(e){}};
WH.onpointerdown=e=>{held={y:e.clientY,p:pos,t:performance.now(),k:$('#slot').clientWidth/402};try{WH.setPointerCapture(e.pointerId)}catch(_){}};
WH.onpointermove=e=>{if(held){pos=held.p-(e.clientY-held.y)/held.k/40;wheel()}};
WH.onpointerup=e=>{if(!held)return;const h=held,d=(e.clientY-h.y)/h.k;held=null;vel=0;if(Math.abs(d)<6){const y=(e.clientY-WH.getBoundingClientRect().top)/h.k;aim=Math.round(pos);spin(y<40?-1:y>80?1:0)}else{aim=Math.round(pos);if(aim===Math.round(h.p)&&Math.abs(d)>14&&performance.now()-h.t<250)aim+=d<0?1:-1;spin(0)}};WH.onpointercancel=()=>{held=null;aim=Math.round(pos);spin(0)};
let wt=0;WH.addEventListener('wheel',e=>{e.preventDefault();const n=performance.now();if(n-wt<130||Math.abs(e.deltaY)<4)return;wt=n;spin(e.deltaY>0?1:-1)},{passive:false});
WH.onkeydown=e=>{if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();spin(e.key==='ArrowDown'?1:-1)}};
$('#time').oninput=e=>{const d=+e.target.value>=time?1:-1;time=+e.target.value;idx=0;paint(d)};
$('#ver').onclick=e=>{const b=e.target.closest('button');if(!b)return;ver=b.dataset.v;idx=0;document.querySelectorAll('#ver button').forEach(x=>x.setAttribute('aria-pressed',x===b));$('#diff').disabled=ver==='before';only(0);paint()};
$('#mo').innerHTML=MO.map(([t,s])=>`<button data-t="${t}">${s}</button>`).join('');
let run=0;$('#mo').onclick=e=>{const b=e.target.closest('button');if(!b)return;const to=+b.dataset.t;cancelAnimationFrame(run);const step=()=>{const gap=to-time;const by=RM?gap:Math.sign(gap)*Math.max(5,Math.min(Math.abs(gap),Math.ceil(Math.abs(gap)/60)*5));time+=by;idx=0;$('#time').value=time;paint(Math.sign(gap)||1);if(time!==to)run=requestAnimationFrame(()=>run=requestAnimationFrame(step))};step()};
const turn=d=>{const n=at(ver,time)[2].length;if(n<2)return;idx=(idx+d+n)%n;paint(d);try{navigator.vibrate&&navigator.vibrate(4)}catch(e){}};
let x0=null;const T=$('#thing');T.onpointerdown=e=>{x0=e.clientX;try{T.setPointerCapture(e.pointerId)}catch(_){}};T.onpointerup=e=>{if(x0===null)return;const d=e.clientX-x0;x0=null;if(Math.abs(d)>36)turn(d<0?1:-1)};T.onpointercancel=()=>x0=null;
T.onkeydown=e=>{if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();turn(e.key==='ArrowRight'?1:-1)}};

/* the pixel town, from the approved Bridge piece: the sky is the hour, a window is lit for each thing still ahead */
const W=101,H=58,cv=document.createElement('canvas');cv.width=W;cv.height=H;const o=cv.getContext('2d'),im=o.createImageData(W,H),sk=$('#sky'),g=sk.getContext('2d'),dpr=Math.min(3,Math.max(2,devicePixelRatio||1));sk.width=402*dpr;sk.height=232*dpr;
const KF=[[5,'#141A48','#3A3570','#8A5A86'],[7.4,'#5B86C4','#E8A9A0','#FFD08A'],[9.5,'#5C9BD6','#A9D2EA','#F6E9C8'],[15.6,'#4E8FC9','#9CC6E0','#F3DDB0'],[17,'#34347F','#C2567E','#FF9B4C'],[18.2,'#1F2263','#53387F','#C0607A'],[19.8,'#10143C','#222859','#4A3E78'],[24,'#080B22','#10163A','#20264F']].map(k=>[k[0],...k.slice(1).map(hx)]);
const HILL=[],EDGE=[],STAR=[],RC=[];for(let x=0;x<W;x++){HILL[x]=34-5*Math.sin(x*.055+.6)-4*Math.sin(x*.11+2)-1.5*Math.sin(x*.3);RC[x]=rnd(x*9.1)>.62;for(let y=0;y<H;y++){const i=x+y*W,ds=Math.hypot(Math.max(0,Math.abs(x-50)-38)/12.5,Math.max(0,Math.abs(y-28)-12)/11.5);EDGE[i]=cl((1.02-ds)*1.75+(rnd(x*5+y*3)-.5)*.2);STAR[i]=rnd(x*3.1+y*77)}}
const HO=[[13,8,7,1],[23,6,12,0],[31,9,6,1],[42,6,9,1]];let hv=time/60;
function town(t){hv+=(time/60-hv)*(RM?1:.14);const h=hv;let i=0;while(i<KF.length-2&&KF[i+1][0]<h)i++;const k=cl((h-KF[i][0])/(KF[i+1][0]-KF[i][0])),[a,b,c]=[1,2,3].map(j=>mc(KF[i][j],KF[i+1][j],k)),bg=getComputedStyle(document.body).backgroundColor.match(/\d+/g).map(Number),d=im.data,hz=37;
 const night=Math.max(sm((h-17.8)/1.6),1-sm((h-6)/1.3)),rain=sm((h-16.95)/.3)*(1-sm((h-21.5)/.8)),up=(h-7.4)/9.6,sx=16+up*66,sy=44-Math.sin(cl(up,-.2,1.2)*Math.PI)*34,mo=cl((h-18)/8),mx=12+mo*70,my=22-Math.sin(mo*Math.PI)*13,open=Math.min(4,at(ver,time)[3].length),t3=Math.floor(t*3),t2=Math.floor(t*2),hc=mc(a,[20,20,52],.55),wc=mc([34,26,52],mc(a,[30,26,50],.55),1-night*.8);
 for(let y=0;y<H;y++){const row=y<hz?(y/hz<.55?mc(a,b,y/hz/.55):mc(b,c,(y/hz-.55)/.45)):mc(c,a,cl((y-hz)/(H-hz)*1.25+.12));for(let x=0;x<W;x++){const p=x+y*W,n=p*4,al=EDGE[p];let q=row.slice();const m=(r,g,b,k)=>{q[0]+=(r-q[0])*k;q[1]+=(g-q[1])*k;q[2]+=(b-q[2])*k};
  if(al>0){if(y<hz){if(STAR[p]>.988&&y<24)m(255,250,235,night*(.55+.45*Math.sin(t*1.7+STAR[p]*900))*(1-rain*.8));const s=Math.hypot(x-sx,y-sy);if(s<5.6)m(255,232,150,.95*(1-night)*(1-rain*.7));else if(s<15)m(255,206,130,.4*(1-s/15)*(1-night));
    if(h>18&&Math.hypot(x-mx,y-my)<4.4&&Math.hypot(x-mx-2.1,y-my+1)>3.7)m(250,240,214,night*(1-rain*.55));if(y>HILL[x]){m(hc[0],hc[1],hc[2],.72);if(y>HILL[x]+6+2*Math.sin(x*.2))m(14,16,40,.5)}}
   else{const w=Math.sin(x*.5+y*1.9+t*1.6)+Math.sin(y*2.7-t*1.1),gx=night>.5?mx:sx;if(Math.abs(x-gx-w*1.2)<2+(y-hz)*.42&&rnd(t3+x*7+y*31)>.42)night>.5?m(214,214,230,.45):m(255,214,140,.5);if(w>1.5)m(255,255,255,.07)}
   if(rain>.02&&y<hz+2&&RC[x]&&(y+t*(38+(x*37%53)/53*20)+x*7)%26<3.2)m(190,205,240,.42*rain);
   if(x>12&&x<49&&y>hz-15&&y<hz+9)for(let j=0;j<4;j++){const [h0,w,hh,rf]=HO[j],top=hz+1-hh,off=Math.abs(x-h0-(w-1)/2);if(off>w/2)continue;const roof=rf?top-(w/2-off):top;if(y>=roof&&y<hz+1){q=wc.slice();if(rf&&y<top)m(0,0,0,.25);const wx=h0+Math.floor(w/2)-1;if(x>=wx&&x<wx+2&&y>=top+2&&y<top+4){if(j<open){const f=.5+.5*Math.sin(t*2+j*2);q=[255,206+26*f,108+62*f]}else m(96,90,126,.3)}}else if(y>=hz+1&&y<hz+1+hh*.6){m(24,20,46,.32);if(j<open&&off<1.2&&(y+t2)%2)m(255,206,120,.45)}}
   if(al<1){m(mix(c[0],bg[0],.35),mix(c[1],bg[1],.35),mix(c[2],bg[2],.35),cl((1-al)*1.2));const e=al*al*(3-2*al);q=mc(bg,q,e)}}else q=bg;
  d[n]=q[0];d[n+1]=q[1];d[n+2]=q[2];d[n+3]=255}}
 o.putImageData(im,0,0);g.setTransform(dpr,0,0,dpr,0,0);g.imageSmoothingEnabled=false;g.drawImage(cv,0,0,W,H,-1,0,W*4,H*4);g.fillStyle=`rgba(${bg},.2)`;for(let x=2.4;x<402;x+=4)g.fillRect(x,0,.6,232);for(let y=3.4;y<232;y+=4)g.fillRect(0,y,402,.6)}
const sg=$('#sign').getContext('2d');function sign(t){const r=at(ver,time)[2][idx];if(!r)return;const f=SIGN[r[0]][RM?0:Math.floor(t/.24)%10],e=$('#thing').lastElementChild?.querySelector('.b');if(!e)return;sg.clearRect(0,0,240,240);sg.fillStyle=getComputedStyle(e).color;for(let i=0;i<400;i++)if(f[i]!=='0'){sg.globalAlpha=f[i]/9;sg.fillRect(i%20*12,Math.floor(i/20)*12,10.4,10.4)}sg.globalAlpha=1}
let seen=true,last=0;new IntersectionObserver(e=>seen=e[0].isIntersecting).observe($('#ph'));
const frame=n=>{requestAnimationFrame(frame);if(!seen||n-last<30)return;last=n;town(RM?0:n/1000);sign(n/1000)};
const size=()=>{const k=Math.min(1,$('#slot').clientWidth/402);$('#ph').style.transform=`scale(${k})`;$('#slot').style.height=874*k+'px'};addEventListener('resize',size);size();wheel();paint(0);requestAnimationFrame(frame);
window.__set=(t,v,i=0)=>{time=t;ver=v;idx=i;hv=t/60;$('#time').value=t;paint(0)}}
