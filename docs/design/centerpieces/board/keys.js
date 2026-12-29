// The eight centerpieces. Each one draws the 402 x 232 band around the keystone slot (slot = 24,20 354x182).
// Contract: draw(g,t,dt) ; down/move/up(x,y) ; point(i) when a row below is touched ; act() for the foot word.
const RM=matchMedia('(prefers-reduced-motion: reduce)').matches;
const cl=(v,a=0,b=1)=>v<a?a:v>b?b:v, mix=(a,b,k)=>a+(b-a)*k, ez=k=>1-Math.pow(1-cl(k),3), sm=k=>{k=cl(k);return k*k*(3-2*k)};
const back=k=>{k=cl(k)-1;return 1+2.2*k*k*k+1.2*k*k};
const rnd=n=>{const s=Math.sin(n*127.1+311.7)*43758.5453;return s-Math.floor(s)};
const hx=c=>[1,3,5].map(i=>parseInt(c.slice(i,i+2),16)), rgb=(c,a=1)=>`rgba(${c.map(Math.round)},${a})`, mixc=(a,b,k)=>a.map((v,i)=>mix(v,b[i],k));
class Sp{constructor(v,k=170,c=20){this.v=v;this.to=v;this.s=0;this.k=k;this.c=c}
 step(dt){if(RM){this.v=this.to;this.s=0;return this.v}for(let i=0;i<2;i++){const h=dt/2;this.s+=((this.to-this.v)*this.k-this.s*this.c)*h;this.v+=this.s*h}return this.v}}
const L={ // tokens from the landing contract
 paper:{bg:'#F7F5F0',ink:'#1D1B19',ink2:'#66615A',ink3:'#A39D94',home:'#1D1B19',notes:'#5B2277',weather:'#FFFFFF',training:'#0B62AE',kitchen:'#8A5A15',routines:'#8E4A78',money:'#3F7A62',made:'#7A4B2A',green:'#25803D',gold:'#7E6A1E',wine:'#9A2541',slate:'#34506F',weather2:'#A85A1C',teal:'#1E6E77'},
 black:{bg:'#000000',ink:'#E8E3DA',ink2:'#A49E96',ink3:'#6A655E',home:'#E8E3DA',notes:'#BB70E1',weather:'#FFFFFF',training:'#8FB0EE',kitchen:'#C49A5E',routines:'#D59AC4',money:'#8DBFA7',made:'#D8A67C',green:'#8FC9A0',gold:'#D9C27A',wine:'#EE8E9C',slate:'#A7BCD6',weather2:'#E8A06A',teal:'#84C3C9'}};
let LOOK='paper',C=L.paper;
const app={cap(){},widget(){},receipt(){},sky(){},tick(){},a:9,x:0}; // the phone fills these in. a = seconds since this room arrived, x = 0..1 leaving
const en=(d,l=.6)=>RM?1-app.x:ez((app.a-d)/l)*(1-ez(app.x));
const font=(g,w,s,f='Figtree')=>{g.font=`${w} ${s}px "${f}", sans-serif`};
const hour=h=>{h=((h%24)+24)%24;let H=Math.floor(h),m=Math.floor((h-H)*60/5+.001)*5;const a=H<12?'am':'pm';H=H%12||12;return H+(m?':'+String(m).padStart(2,'0'):'')+' '+a};
const KEYS={};

/* ---------- Bridge: the mosaic holds the evening ---------- */
KEYS.home=(()=>{const W=101,H=58,NOW=17.17,cv=document.createElement('canvas');cv.width=W;cv.height=H;const o=cv.getContext('2d'),im=o.createImageData(W,H);
 EDGE=new Float32Array(W*H),DN=new Float32Array(W*H),STAR=new Float32Array(W*H),HILL=[],RCOL=[],KF=[[16,'4E8FC9','9CC6E0','F3DDB0'],[17.1,'34347F','C2567E','FF9B4C'],[18.4,'1F2263','53387F','C0607A'],[20,'10143C','222859','4A3E78'],[24,'080B22','10163A','20264F'],[29,'141A48','3A3570','8A5A86'],[31.2,'5B86C4','E8A9A0','FFD08A'],[33,'5C9BD6','A9D2EA','F6E9C8']].map(k=>[k[0],...k.slice(1).map(c=>hx('#'+c))]);
 const EV=[{h:18.5,k:'TRAINING',b:'6:30',u:'pm',m:'Push A, bench first',s:'About 45 minutes',c:'training',g:['1.......1','11.....11','111111111','11.....11','1.......1']},
  {h:19.75,k:'KITCHEN',b:'7:45',u:'pm',m:'Tacos, 25 minutes',s:'You have all 8 things',c:'kitchen',g:['..1.1.1..','...1.1...','.1111111.','.1111111.','..11111..']},
  {h:21,k:'ROUTINES',b:'9',u:'pm',m:'Stretch, then read',s:'Stretch takes 9 minutes',c:'routines',g:['...11....','..11.....','..11.....','..111..1.','...11111.']},
  {h:31,k:'TOMORROW',b:'7',u:'am',m:'A walk before work',s:'Dry until noon',c:'weather2',g:['....1....','.1.111.1.','..11111..','.1.111.1.','....1....']}];
 const h=new Sp(NOW,60,15);let sx=0,sh=0,hold=0,last=-1,drag=false,vel=0;
 function sky(H0){let i=0;while(i<KF.length-2&&KF[i+1][0]<H0)i++;const k=cl((H0-KF[i][0])/(KF[i+1][0]-KF[i][0]));return [1,2,3].map(j=>mixc(KF[i][j],KF[i+1][j],k))}
 const hill=x=>34-5*Math.sin(x*.055+.6)-4*Math.sin(x*.11+2)-1.5*Math.sin(x*.3);
 const HOUSES=[[13,8,7,1],[23,6,12,0],[31,9,6,1],[42,6,9,1]];
 for(let x=0;x<W;x++){HILL[x]=hill(x);RCOL[x]=rnd(x*9.1)>.62;for(let y=0;y<H;y++){const i=x+y*W,ds=Math.hypot(Math.max(0,Math.abs(x-50)-38)/12.5,Math.max(0,Math.abs(y-28)-12)/11.5);EDGE[i]=cl((1.02-ds)*1.75+(rnd(x*5+y*3)-.5)*.2);DN[i]=rnd(x*1.7+y*13.3)*.75+Math.hypot(x-50,y-29)/58*.25;STAR[i]=rnd(x*3.1+y*77)}}
 return {hint:'Drag across for the rest of the evening',
 enter(){h.v=h.to=NOW;h.s=0;last=-1;hold=0},
 down(x){sx=x;sh=h.v;drag=true},move(x){h.to=cl(sh+(x-sx)*.042,16.4,32.4);if(RM)h.v=h.to},up(){drag=false;hold=2.6},
 point(i){h.to=EV[i].h;hold=9},act(){h.to=NOW},
 draw(g,t,dt){if(!drag&&hold>0&&(hold-=dt)<=0)h.to=NOW;const Hh=h.step(dt);vel=h.s;
  const [a,b,c]=sky(Hh),bg=hx(C.bg),d=im.data,hz=37,night=sm((Hh-18)/1.6)*(1-sm((Hh-29.6)/1.4)),rain=sm((Hh-19)/.7)*(1-sm((Hh-23.4)/.8));
  const sx1=74-(Hh-16)*3,sy1=26+(Hh-16)*9,sun2=(Hh-30)*9,mo=cl((Hh-18.6)/10.5),mx=12+mo*80,my=22-Math.sin(mo*Math.PI)*13;
  let near=-1,best=9;EV.forEach((e,i)=>{const q=Math.abs(e.h-Hh);if(q<best){best=q;near=i}});let next=EV.findIndex(e=>e.h>=Hh-.35);if(next<0)next=3;
  if(next!==last){if(last>=0&&drag)app.tick();last=next;app.widget(EV[next])}
  const open=EV.slice(0,3).filter(e=>e.h>Hh-.05).length+(Hh<22.2?1:0);
  const ap=RM?1:ez(app.a/1.0),out=app.x;
  // plain numbers, no arrays: this loop runs once per cell per frame
  let r0,g0,b0;const mx3=(r,g,b,k)=>{r0+=(r-r0)*k;g0+=(g-g0)*k;b0+=(b-b0)*k};const hc=mixc(a,[20,20,52],.55),wc=mixc([34,26,52],mixc(a,[30,26,50],.55),1-night*.8),mxr=night>.5?mx:sx1,glow=night>.5||sy1<44,t3=Math.floor(t*3),t2=Math.floor(t*2);
  for(let y=0;y<H;y++){const rowc=y<hz?(y/hz<.55?mixc(a,b,y/hz/.55):mixc(b,c,(y/hz-.55)/.45)):mixc(c,a,cl((y-hz)/(H-hz)*1.25+.12)),w2=Math.sin(y*2.7-t*1.1);
  for(let x=0;x<W;x++){const i0=x+y*W,n=i0*4,al=EDGE[i0];if(al<=0||DN[i0]>ap||(out>0&&DN[i0]<out*1.05)){d[n]=bg[0];d[n+1]=bg[1];d[n+2]=bg[2];d[n+3]=255;continue}
   r0=rowc[0];g0=rowc[1];b0=rowc[2];
   if(y<hz){const st=STAR[i0];if(st>.988&&y<24&&night>0)mx3(255,250,235,night*(.55+.45*Math.sin(t*1.7+st*900))*(1-rain*.8));
    if(sy1<54){const q=Math.hypot(x-sx1,(y-sy1)*1.02);if(q<5.6)mx3(255,226,140,.95);else if(q<15)mx3(255,196,110,.4*(1-q/15))}
    if(sun2>0){const q=Math.hypot(x-26,y-(38-sun2));if(q<5.6){r0=255;g0=232;b0=160}else if(q<17)mx3(255,214,150,.45*(1-q/17))}
    if(night>.02&&Math.abs(x-mx)<5&&Math.hypot(x-mx,y-my)<4.4&&Math.hypot(x-mx-2.1,y-my+1)>3.7)mx3(250,240,214,night*(1-rain*.55));
    if(y>HILL[x]){mx3(hc[0],hc[1],hc[2],.72);if(y>HILL[x]+6+2*Math.sin(x*.2))mx3(14,16,40,.5)}}
   else{const wob=Math.sin(x*.5+y*1.9+t*1.6)+w2;if(glow&&Math.abs(x-mxr-wob*1.2)<2+(y-hz)*.42&&rnd(t3+x*7+y*31)>.42){const k=.62*(1-(y-hz)/(H-hz)*.5);night>.5?mx3(214,214,230,k):mx3(255,206,128,k)}if(wob>1.5)mx3(255,255,255,.07)}
   if(rain>.02&&y<hz+2&&RCOL[x]){const q=(x*37%53)/53;if((y+t*(38+q*20)+q*200)%26<3.2)mx3(190,205,240,.42*rain)}
   // the town: one lit window for each thing still ahead tonight
   if(x>12&&x<49&&y>hz-15&&y<hz+9)for(let i=0;i<4;i++){const [hx0,w,hh,rf]=HOUSES[i],top=hz+1-hh,off=Math.abs(x-hx0-(w-1)/2);if(off>w/2)continue;const roof=rf?top-(w/2-off):top;
    if(y>=roof&&y<hz+1){r0=wc[0];g0=wc[1];b0=wc[2];if(rf&&y<top)mx3(0,0,0,.25);const wx=hx0+Math.floor(w/2)-1;if(x>=wx&&x<wx+2&&y>=top+2&&y<top+4){if(i<open){const k=.5+.5*Math.sin(t*2+i*2);r0=255;g0=206+26*k;b0=108+62*k}else mx3(96,90,126,.3)}}
    else if(y>=hz+1&&y<hz+1+hh*.6){mx3(24,20,46,.32);if(i<open&&off<1.2&&(y+t2)%2)mx3(255,206,120,.45)}}
   // the thing at this hour, written in the sky
   if(best<.62&&y>=9&&y<19&&x>=W-34&&x<W-16){const G=EV[near].g,gx=(x-W+34)>>1,gy=(y-9)>>1;if(G[gy][gx]==='1'&&rnd(gx*5+gy*11)<(1-sm((best-.3)/.32))*1.02){r0=255;g0=240;b0=205}}
   // edge: the picture warms toward the horizon color, then toward the page
   if(al<1){mx3(mix(c[0],bg[0],.35),mix(c[1],bg[1],.35),mix(c[2],bg[2],.35),cl((1-al)*1.2));const e=al*al*(3-2*al);r0=mix(bg[0],r0,e);g0=mix(bg[1],g0,e);b0=mix(bg[2],b0,e)}
   d[n]=r0;d[n+1]=g0;d[n+2]=b0;d[n+3]=255}}
  o.putImageData(im,0,0);g.imageSmoothingEnabled=false;g.drawImage(cv,0,0,W,H,-1,0,W*4,H*4);
  g.fillStyle=rgb(bg,.2);for(let x=2.4;x<402;x+=4)g.fillRect(x,0,.6,232);for(let y=3.4;y<232;y+=4)g.fillRect(0,y,402,.6);
  app.cap(drag||hold>0?(best<.4?hour(EV[near].h):hour(Hh))+', '+(open?(['','one thing','two things','three things','four things'][open])+' still ahead':'nothing left tonight'):this.hint)}}})();

/* ---------- Log: the wall leans toward your thumb ---------- */
KEYS.notes=(()=>{const PAL={paper:['B5452B','8A4570','2F6A8F','7A4C9A','0F766E','1F4E8C','3F6B2A','1D1B19','2F6A8F','92400E','7A5A12','B5452B'],black:['F09A7E','E3A3CB','8DBAD6','B4A3E6','5FD0C0','9DB8F0','A9D48A','E8E3DA','8DBAD6','F0A875','E2C26A','F09A7E']};
 const N=[['TRIP PACKING','8 left, chargers and the blue jacket'],['TAXES','Two forms still to come'],['RUN PLAN','Easy 3 miles, then hills on Friday'],['GARDEN','Move the rosemary before the frost'],['WEEKEND','Lamp, library, call Maya'],['BOOK CLUB','Dune, up to the banquet'],['TACOS','Char the tortillas first'],['BENCH CUE','Feet first, then squeeze the bar'],['GIFT IDEAS','A good pepper mill for Dad'],['LAMP REPAIR','The switch, not the bulb'],['SLEEP','Dark room, phone in the kitchen']];
 let W=N.map(([w,l],i)=>({w,l,c:i,g:new Sp(1,120,16)})),rows=[[0,1],[2,3,4,5],[6],[7],[8,9,10]],m={},px=200,py=110,on=new Sp(0,150,18),fx=new Sp(200,260,28),fy=new Sp(110,260,28),hit=-1,down=false,moved=0,open=-1;
 const ms=(g,w)=>{if(!m[w]){font(g,900,100);const q=g.measureText(w);m[w]={l:q.actualBoundingBoxLeft,w:q.actualBoundingBoxLeft+q.actualBoundingBoxRight,h:g.measureText('H').actualBoundingBoxAscent}}return m[w]};
 let boxes=[];
 return {hint:'Slide your thumb over the wall to read it',enter(){on.v=on.to=0;hit=-1;m={}},
 down(x,y){px=x;py=y;fx.v=x;fy.v=y;fx.to=x;fy.to=y;on.to=1;down=true},move(x,y){fx.to=x;fy.to=y},up(){on.to=0;down=false;setTimeout(()=>{if(!down)hit=-1},1500)},
 point(i){const b=boxes[[0,2,3,4][i]];if(b){fx.to=b.cx;fy.to=b.cy;on.to=1;clearTimeout(this.q);this.q=setTimeout(()=>on.to=0,1400)}},
 act(){if(W.length>11){return app.receipt('Already on the wall')}W.push({w:'CALL MOM',l:'After six, she has news',c:9,g:new Sp(0,90,11)});W[11].g.to=1;rows[4].unshift(11);app.receipt('Call mom, written',()=>{W[11].g.to=0;setTimeout(()=>{rows[4].shift();W.pop()},500)})},
 draw(g,t,dt){const s=on.step(dt),x0=fx.step(dt),y0=fy.step(dt);W.forEach(w=>w.g.step(dt));const G=4,S=354,HH=182;
  let nat=rows.map(r=>{let k=0;r.forEach(i=>k+=ms(g,W[i].w).w/100*Math.max(.001,W[i].g.v));return (S-G*(r.length-1))/k*ms(g,'H').h/100});
  nat=nat.map((h,i)=>Math.pow(h,.93));let sum=nat.reduce((a,b)=>a+b),av=HH-G*(rows.length-1);nat=nat.map(h=>h/sum*av);
  let y=0;const cy=nat.map(h=>{const c=y+h/2;y+=h+G;return c+20});let ww=nat.map((h,i)=>h*(1+s*.95*Math.exp(-(((cy[i]-y0)/34)**2))+(RM?0:.012*Math.sin(t*.6+i*1.3))));sum=ww.reduce((a,b)=>a+b);ww=ww.map(h=>h/sum*av);
  y=20;boxes=[];let h0=-1;rows.forEach((r,ri)=>{const h=ww[ri];let a=r.map(i=>ms(g,W[i].w).w*Math.max(.001,W[i].g.v)),q=a.reduce((p,b)=>p+b),f=S-G*(r.length-1);a=a.map(v=>v/q*f);let x=24;
   const c=a.map(v=>{const k=x+v/2;x+=v+G;return k});let b=a.map((v,i)=>v*(1+s*(r.length>1?.5:0)*Math.exp(-(((c[i]-x0)/62)**2))));q=b.reduce((p,v)=>p+v);b=b.map(v=>v/q*f);x=24;
   r.forEach((i,k)=>{const o=W[i],M=ms(g,o.w),e=en(ri*.06+k*.045,.62),dy=(1-back(RM?1:(app.a-ri*.06-k*.045)/.7))*-70;boxes[i]={cx:x+b[k]/2,cy:y+h/2};
    if(x0>=x&&x0<x+b[k]+G&&y0>=y-2&&y0<y+h+G)h0=i;const inn=s>.05&&hit>=0&&hit!==i;
    g.save();g.beginPath();g.rect(x-1,y-90,b[k]+2,h+91);g.clip();g.globalAlpha=e*(1-.28*s*(inn?1:0));g.translate(x,y+h+dy+app.x*40);g.scale(b[k]/M.w,h/M.h);font(g,900,100);g.fillStyle='#'+PAL[LOOK][o.c];g.fillText(o.w,M.l,0);g.restore();x+=b[k]+G});y+=h+G});
  if(s>.4&&h0>=0&&h0!==hit){if(hit>=0&&down)app.tick();hit=h0}
  app.cap(hit>=0?W[hit].l:this.hint)}}})();

/* ---------- Lookout: pull the evening across the glass ---------- */
KEYS.weather=(()=>{const NOW=17.17;const T=[[17,54],[18,53],[19,51],[20,50],[21,49],[22,48],[23,47],[24,46],[26,45],[28,44],[30,44],[31,45],[32,48],[33,51]],R=[[17,0],[18.6,0],[19,.35],[20,.9],[21,1],[22,.7],[23,.35],[24,.12],[24.6,0],[34,0]];
 const at=(A,h)=>{let i=0;while(i<A.length-2&&A[i+1][0]<h)i++;const k=cl((h-A[i][0])/(A[i+1][0]-A[i][0]));return mix(A[i][1],A[i+1][1],sm(k))};
 const KF=[[17,'2E4F86','8A6A93','C98A6E'],[18,'1F3566','4B4A7C','85607F'],[19.5,'18243F','2C3B59','46566F'],[22,'121A2F','202C45','33435A'],[25,'0C1226','18223E','293657'],[29.5,'1B2850','48508A','8A6E96'],[31.5,'2F62A6','4F7DB5','7A93B4'],[33,'2A66B0','4680BE','6B95BE']].map(k=>[k[0],...k.slice(1).map(c=>hx('#'+c))]);
 const h=new Sp(NOW,90,18);let drag=false,sx=0,sh=0,fx=-99,fy=-99,hold=0,lastH=17;const beads=Array.from({length:150},(_,i)=>({x:26+rnd(i*3.3)*350,y:24+rnd(i*7.7)*172,r:2.2+rnd(i*5.1)**2.4*7.2,on:0,q:rnd(i*9.7),v:0}));let sp={};
 function bead(r){const k=Math.round(r*2);if(sp[k])return sp[k];const c=document.createElement('canvas'),z=Math.ceil(r*2+4)*3;c.width=c.height=z;const q=c.getContext('2d');q.scale(3,3);const m=z/6;
  let f=q.createLinearGradient(0,m-r,0,m+r);f.addColorStop(0,'rgba(6,10,28,.6)');f.addColorStop(.55,'rgba(255,255,255,.06)');f.addColorStop(1,'rgba(255,255,255,.62)');q.fillStyle=f;q.beginPath();q.ellipse(m,m,r*.94,r,0,0,7);q.fill();q.fillStyle='rgba(255,255,255,.95)';q.beginPath();q.ellipse(m-r*.32,m-r*.42,r*.2,r*.14,-.6,0,7);q.fill();return sp[k]=c}
 const word=(hh,r)=>r>.75?'Rain':r>.2?'Light rain':hh<19?'Cloudy':hh<30?'Clearing':'Clear';
 const X=hh=>24+(hh-17)/16*354;
 return {hint:'Pull across to see the night coming',light:true,enter(){h.v=h.to=NOW;hold=0;beads.forEach(b=>b.on=0)},
 down(x,y){sx=x;sh=h.v;fx=x;fy=y;drag=true},move(x,y){fx=x;fy=y;h.to=cl(sh+(x-sx)*.05,17,33)},up(){drag=false;fx=-99;hold=3},
 point(i){h.to=[18,20,21,31][i];hold=9},act(){h.to=19.3;hold=5;app.receipt('Alert set, 30 min before rain',()=>{})},
 draw(g,t,dt){if(!drag&&hold>0&&(hold-=dt)<=0)h.to=NOW;const H=h.step(dt),r=at(R,H);if(Math.floor(H)!==lastH){lastH=Math.floor(H);if(drag)app.tick()}
  let i=0;while(i<KF.length-2&&KF[i+1][0]<H)i++;const k=cl((H-KF[i][0])/(KF[i+1][0]-KF[i][0]));app.sky([1,2,3].map(j=>rgb(mixc(KF[i][j],KF[i+1][j],k))));
  const e=en(.05,.7);g.save();g.globalAlpha=e;
  // clouds: three soft banks that slide with the hour
  const cover=H<24?1:1-sm((H-24)/3)*.85;for(let n=0;n<7;n++){const cx=((n*83+H*46+t*2.2)%560)-80,cy=70+rnd(n*4)*70,rr=60+rnd(n*8)*50,q=g.createRadialGradient(0,0,2,0,0,rr);q.addColorStop(0,`rgba(${r>.3?'150,164,188':'255,232,222'},${.2*cover})`);q.addColorStop(1,'rgba(255,255,255,0)');g.fillStyle=q;g.save();g.translate(cx,cy);g.scale(1.9,.6);g.beginPath();g.arc(0,0,rr,0,7);g.fill();g.restore()}
  // falling rain behind the glass, one path
  if(r>.02&&!RM){g.strokeStyle='rgba(220,232,255,.26)';g.lineWidth=1;g.beginPath();for(let n=0;n<110*r;n++){const q=rnd(n*2.7),x=(n*53.7)%400,y=((t*(300+q*160)+q*900)%240)-10;g.moveTo(x,y);g.lineTo(x-2,y+11)}g.stroke()}
  // the number
  const deg=Math.round(at(T,H));g.fillStyle='#fff';font(g,200,96,'Outfit');g.fillText(deg,20,100);const nw=g.measureText(deg).width;font(g,200,50,'Outfit');g.fillText('°',22+nw,72);
  font(g,600,26);g.textAlign='right';g.fillText(word(H,r),376,62);font(g,400,15);g.fillStyle='rgba(255,255,255,.86)';g.fillText(H<17.4?'now':(H>=24?'tomorrow, ':'')+hour(H),376,86);g.textAlign='left';
  // the night as one line, with the rain hanging from it
  const Y=hh=>152-(at(T,hh)-44)*1.9,ln=en(.25,.9);g.strokeStyle='rgba(255,255,255,.34)';g.lineWidth=1.2;g.beginPath();for(let hh=19;hh<24.6;hh+=.13){const q=at(R,hh);if(X(hh)>24+354*ln)break;const l=q*(26+7*Math.sin(hh*31+t*(RM?0:2)));g.moveTo(X(hh),Y(hh)+5);g.lineTo(X(hh),Y(hh)+5+l)}g.stroke();
  g.strokeStyle='#fff';g.lineWidth=2;g.beginPath();for(let hh=17;hh<=17+16*ln;hh+=.2)g.lineTo(X(hh),Y(hh));g.stroke();
  const x=X(H);g.beginPath();g.moveTo(x,Y(H)-13);g.lineTo(x,Y(H)+13);g.lineWidth=2.6;g.lineCap='round';g.stroke();
  font(g,500,13);g.fillStyle='rgba(255,255,255,.86)';[[17,'now'],[20,'8'],[24,'midnight'],[31,'7 am']].forEach(([hh,s])=>{g.textAlign=hh===17?'left':'center';g.fillText(s,hh===17?24:X(hh),199)});g.textAlign='left';
  // beads gather with the rain; your finger sweeps them away
  beads.forEach(b=>{const want=b.q<r*1.05?1:0;let near=Math.hypot(b.x-fx,b.y-fy)<34&&drag;b.on+=((near?0:want)-b.on)*(near?.35:dt*(want?1.4:2.2));if(b.on>.03){if(b.r>7.4&&want){b.v+=dt*4;b.y+=b.v*dt;if(b.y>200){b.y=24;b.v=0;b.on=0}}const c=bead(b.r),z=c.width/3*Math.min(1,b.on);g.drawImage(c,b.x-z/2,b.y-z/2,z,z)}});
  g.restore();app.cap(drag||hold>0?(r>.2?'Umbrella weather until about midnight':H<19?'Dry until 7':H<30?'Dry again after midnight':'Cold and bright, a jacket is enough'):this.hint)}}})();

/* ---------- Deck: tonight's bar, already loaded ---------- */
KEYS.training=(()=>{const LIFTS=[{n:'Bench',w:185,l:185,r:'for 5'},{n:'Overhead press',w:95,l:90,r:'for 6'},{n:'Barbell row',w:135,l:135,r:'for 8'},{n:'Deadlift',w:315,l:305,r:'for 3'}];
 const PL={45:[154,20],35:[136,17],25:[112,14],10:[82,10],5:[60,8],2.5:[46,6]};let i=0,plates=[],num=new Sp(185,140,22),bend=new Sp(0,210,7.5),bx=new Sp(0,130,17),drag=null,wt=185,touched=0,swing=0;
 const set=w=>{let r=(w-45)/2,o=[];for(const p of [45,35,25,10,5,2.5])while(r>=p-.01){o.push(p);r-=p}return o};
 function load(w){wt=w;num.to=w;const s=set(w),live=plates.filter(p=>!p.gone);let k=0;while(k<s.length&&k<live.length&&live[k].p===s[k])k++;live.slice(k).forEach((p,j)=>{p.gone=1;p.x.to=150;p.x.s+=220});s.slice(k).forEach((p,j)=>{const x=new Sp(130+j*46,150-j*12,17);x.to=0;plates.push({p,x,gone:0})});bend.s-=(w-45)*.012+1.6;LIFTS[i].w=w}
 function lift(n,dir){i=(n+LIFTS.length)%LIFTS.length;bx.v=dir*-300;bx.s=0;bx.to=0;plates=[];load(LIFTS[i].w);num.v=LIFTS[i].w;plates.forEach((p,j)=>{p.x.v=70+j*34});app.tick()}
 const say=()=>{const L0=LIFTS[i],d=L0.w-L0.l;return d>0?d+' more than last time':d<0?-d+' less than last time':'Same as last time'};
 return {hint:'Up and down for weight, across for the next lift',enter(){i=0;LIFTS[0].w=185;plates=[];wt=0;load(185);num.v=185;bx.v=0;touched=0},
 down(x,y){drag={x,y,w:LIFTS[i].w,ax:0};touched=1},
 move(x,y){if(!drag)return;const dx=x-drag.x,dy=y-drag.y;if(!drag.ax&&Math.hypot(dx,dy)>9)drag.ax=Math.abs(dx)>Math.abs(dy)?1:2;if(drag.ax===1)bx.to=bx.v=dx*.8;if(drag.ax===2){const w=cl(Math.round((drag.w-dy/16*5)/5)*5,45,405);if(w!==LIFTS[i].w){load(w);app.tick()}bend.to=0}},
 up(x){if(drag&&drag.ax===1){const dx=x-drag.x;if(Math.abs(dx)>46)lift(i+(dx<0?1:-1),dx<0?-1:1);else bx.to=0}drag=null},
 point(k){if(k!==i){lift(k,k>i?-1:1);touched=1}},act(){bend.s-=46;app.receipt('Hold to start',null)},
 draw(g,t,dt){const e=en(0,.7),ox=bx.step(dt)+(1-e)*-420,cy=112;num.step(dt);const b=bend.step(dt);const load0=(num.v-45)/360,sag=(load0*load0*16+load0*5)+b;
  const y=x=>cy+sag*Math.pow(Math.abs(x-201)/177,2.1)-sag*.22;const steel=LOOK==='paper'?['#8F9297','#D9DBDD','#6E7177']:['#6F7378','#C9CCD0','#4A4D52'];
  g.save();g.translate(ox,0);
  const bar=(w,c,dy)=>{g.strokeStyle=c;g.lineWidth=w;g.beginPath();for(let x=-14;x<=416;x+=10)g.lineTo(x,y(x)+dy);g.stroke()};bar(7,steel[0],0);bar(2,steel[1],-1.6);bar(1.2,steel[2],3);
  // knurling, two short bands
  g.strokeStyle=steel[2];g.lineWidth=.7;g.beginPath();for(const s of [-1,1])for(let q=0;q<13;q++){const x=201+s*(34+q*3.4);g.moveTo(x-1.4,y(x)-3);g.lineTo(x+1.4,y(x)+3)}g.stroke();
  const col={45:C.training,35:C.gold,25:C.green,10:LOOK==='paper'?'#6B6761':'#A8A297',5:LOOK==='paper'?'#8D8880':'#C9C2B5',2.5:LOOK==='paper'?'#A9A39A':'#E0D9CC'};
  for(const s of [-1,1]){let at=0;const cx=201+s*96;g.save();g.translate(cx,y(cx));g.rotate(s*sag*.0052);
   g.fillStyle=steel[0];g.fillRect(s>0?-5:-3,-11,8,22);g.fillStyle=steel[1];g.fillRect(s>0?-5:-3,-11,2,22);g.fillStyle=steel[0];g.fillRect(s>0?0:-120,-5.5,120,11);g.fillStyle=steel[1];g.fillRect(s>0?0:-120,-3.6,120,2);
   plates.forEach(p=>{const [h,w]=PL[p.p],px=(at+(p.gone?p.x.v:Math.max(-1.5,p.x.v)))*s,a=p.gone?cl(1-p.x.v/120):cl(1.6-p.x.v/130);if(!p.gone)at+=w+1.6;if(a<=0)return;
    const x0=s>0?px+4:px-4-w,c=hx(col[p.p]);g.globalAlpha=a;g.fillStyle=col[p.p];g.beginPath();g.roundRect(x0,-h/2,w,h,Math.min(5,w*.32));g.fill();
    g.fillStyle=rgb(mixc(c,[255,255,255],.3));g.fillRect(x0+w*.2,-h/2+4,Math.max(1,w*.13),h-8);g.fillStyle=rgb(mixc(c,[0,0,0],.28));g.fillRect(x0+w*.72,-h/2+4,w*.16,h-8);g.fillRect(x0+1,-9,w-2,1.2);g.fillRect(x0+1,8,w-2,1.2);g.globalAlpha=1});
   g.restore()}
  plates.forEach(p=>p.x.step(dt));plates=plates.filter(p=>!(p.gone&&p.x.v>128));
  const L0=LIFTS[i],my=y(201);g.textAlign='center';g.fillStyle=C.ink;font(g,200,74,'Outfit');const tx=String(Math.round(num.v/5)*5),q=g.measureText(tx).width;g.fillText(tx,193,my-20);g.textAlign='left';g.fillStyle=C.ink2;font(g,400,22);g.fillText('lb',197+q/2,my-20);
  g.textAlign='center';font(g,700,21);g.fillStyle=C.training;g.fillText(L0.n,201,my+38);font(g,400,14);g.fillStyle=C.ink2;const s=set(L0.w),cnt=[];s.forEach(p=>{const k=cnt.find(z=>z[0]===p);k?k[1]++:cnt.push([p,1])});g.fillText(s.length?cnt.map(([p,n])=>n>1?n+' x '+p:p).join(', ')+' a side':'just the bar',201,my+58);g.textAlign='left';
  g.restore();g.globalCompositeOperation='destination-out';for(const p of [[0,24],[402,378]]){const q=g.createLinearGradient(p[0],0,p[1],0);q.addColorStop(0,'#000');q.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=q;g.fillRect(Math.min(...p),0,24,232)}g.globalCompositeOperation='source-over';
  app.cap(touched?say():this.hint)}}})();

/* ---------- Galley: tickets with weight ---------- */
KEYS.kitchen=(()=>{const mk=()=>[{n:'TACOS',c:'B5452B',cd:'B5452B',big:'25',u:'min',s:'tonight, for 2',l:['Tortillas, 8','Chicken thighs, 1 lb','Onions, 2','Limes, 3','Char the tortillas first']},{n:'GET',c:'4F6A1C',big:'11',u:'things',s:'on the way home',l:['Limes','Cilantro','Feta','Milk','8 more']},{n:'RICE',c:'9A2541',big:'1',u:'day left',s:'cooked Sunday',l:['Fried rice, 12 min','or freeze it tonight']},{n:'DISHES',c:'1E6E77',big:'7',u:'waiting',s:'since lunch',l:['The big pan first','then the rest']}].map(o=>({...o,sh:new Sp(1,130,18),a:new Sp(0,62,3.4),pull:new Sp(0,260,22),drop:null}));
 let T=mk(),f=0,fx=80,drag=null,vx=0,lx=0,gone=[],used=0;const arrive=t0=>T.forEach((k,i)=>{k.a.s=(i%2?1:-1)*(2.4+i*.4);k.born=t0+i*.09});
 function tear(i){const k=T[i];k.drop={y:k.pull.v,v:120,r:0,w:(rnd(i+3)-.5)*2.2,x:0};gone.push(k);T.splice(i,1);f=cl(f,0,T.length-1);T.forEach(q=>q.a.s+=(rnd(q.big*3)-.5)*3);app.tick();app.receipt(k.n[0]+k.n.slice(1).toLowerCase()+', done',()=>{k.drop=null;k.pull.v=k.pull.to=0;k.sh.v=0;k.born=app.a;k.a.s=3;gone=gone.filter(z=>z!==k);T.splice(Math.min(i,T.length),0,k)})}
 function paper(g,k,w,h,t){ // origin at the clip
  const dark=LOOK!=='paper',pa=dark?'#E6DECD':'#FFFDF6',ed=dark?'#CFC5B0':'#E9E2D2';g.fillStyle=dark?'rgba(255,255,255,.07)':'rgba(60,44,20,.10)';g.beginPath();g.roundRect(-w/2+3,8,w,h-2,2);g.fill();
  const z=()=>{g.beginPath();g.moveTo(-w/2,5);g.lineTo(w/2,5);g.lineTo(w/2,h);const n=Math.round(w/6);for(let q=0;q<=n;q++)g.lineTo(w/2-w*q/n,h+(q%2?-3.4:0));g.closePath()};z();g.fillStyle=pa;g.fill();g.save();z();g.clip();g.fillStyle=ed;g.fillRect(-w/2,5,w,5);g.fillRect(w/2-2,5,2,h);
  const x=-w/2+mix(8,12,sm((w-92)/46)),wide=sm((w-92)/46);font(g,700,14,'IBM Plex Sans Condensed');try{g.letterSpacing='.4px'}catch(e){}g.fillStyle='#'+k.c;g.fillText(k.n,x,30);try{g.letterSpacing='0px'}catch(e){}
  g.fillStyle='#26221C';font(g,300,mix(32,44,wide),'Outfit');g.fillText(k.big,x-1,mix(68,74,wide));const bw=g.measureText(k.big).width;font(g,400,15,'IBM Plex Sans Condensed');g.fillStyle='#625B50';if(wide>.5){g.globalAlpha*=wide;g.fillText(k.u,x+bw+5,74)}else{g.globalAlpha*=1-wide;k.u.split(' ').forEach((s,q)=>g.fillText(s,x,87+q*17))}
  g.restore();if(wide>.02){g.save();z();g.clip();g.globalAlpha*=wide;font(g,400,14,'IBM Plex Sans Condensed');k.l.forEach((s,q)=>{g.fillStyle=q===k.l.length-1&&k.l.length>3?'#'+k.c:'#38332B';g.fillText(s,x,95+q*16)});g.restore()}
  g.fillStyle=dark?'#8E9298':'#6F7379';g.fillRect(-8,-5,16,14);g.fillStyle=dark?'#C6C9CE':'#B4B7BC';g.fillRect(-8,-5,16,3)}
 return {hint:'Slide along the rail, pull a ticket down when it is done',enter(){T=mk();f=0;gone=[];used=0;arrive(0)},
 idx(x){let q=24,tot=T.reduce((a,k)=>a+k.sh.v,0),W0=354-8*(T.length-1);for(let i=0;i<T.length;i++){q+=T[i].sh.v/tot*W0+8;if(x<q)return i}return T.length-1},
 down(x,y){drag={x,y,ax:0};lx=x;used=1;const n=this.idx(x);if(n!==f){f=n;app.tick();T.forEach((k,i)=>k.a.s+=(i<n?1:-1)*1.3)}},
 move(x,y){if(!drag)return;const dx=x-drag.x,dy=y-drag.y;if(!drag.ax&&Math.hypot(dx,dy)>8)drag.ax=Math.abs(dx)>Math.abs(dy)?1:2;if(drag.ax===1){vx=x-lx;lx=x;T.forEach(k=>k.a.s-=vx*.045);const n=this.idx(x);if(n!==f){f=n;app.tick()}}else if(drag.ax===2&&T[f]){T[f].pull.to=dy>0?dy*.55:dy*.1;T[f].pull.v=T[f].pull.to;T[f].a.to=cl(dx*.002,-.12,.12);if(T[f].pull.v>44&&T.length>1){tear(f);drag=null}}},
 up(){drag=null;T.forEach(k=>{k.pull.to=0;k.a.to=0})},
 point(i){f=cl(i,0,T.length-1);used=1;T.forEach((k,q)=>k.a.s+=(q%2?1:-1)*1.1)},
 act(){f=T.findIndex(k=>k.n==='TACOS');if(f<0)f=0;if(T[f])T[f].a.s+=4;app.receipt('Tacos first, 25 minutes',null)},
 draw(g,t,dt){const e=en(0,.45);g.save();g.beginPath();g.rect(0,0,402,232);g.clip();
  const dark=LOOK!=='paper',rx=24,rw=354*e;g.fillStyle=dark?'#5B5F65':'#8B8F95';g.beginPath();g.roundRect(rx,20,rw,8,4);g.fill();g.fillStyle=dark?'#A6ABB2':'#D5D8DB';g.fillRect(rx+3,21.6,Math.max(0,rw-6),1.8);
  T.forEach((k,i)=>{k.sh.to=i===f?2.35:1;k.sh.step(dt)});const tot=T.reduce((a,k)=>a+k.sh.v,0),W0=354-8*(T.length-1);let x=24;
  T.forEach((k,i)=>{const w=k.sh.v/tot*W0,a=k.a.step(dt)+(RM?0:.006*Math.sin(t*1.1+i*2)),p=k.pull.step(dt),d=RM?1:ez((app.a-k.born)/.5);k.w=w;k.cx=x+w/2;g.save();g.translate(k.cx,26);g.globalAlpha=cl(d*3)*(1-app.x);g.rotate(a*.16);if(d<1){g.beginPath();g.rect(-w,-10,w*2,10+190*d);g.clip()}g.translate(0,app.x*60);const st=1+p*.0028;g.scale(1-p*.0012,st);paper(g,k,w,172,t);g.restore();x+=w+8});
  gone.forEach(k=>{const q=k.drop;if(!q)return;q.v+=1500*dt;q.y+=q.v*dt;q.r+=q.w*dt;if(q.y>260)return;g.save();g.translate(k.cx,26+q.y);g.rotate(q.r);g.globalAlpha=cl(1-q.y/250);g.scale(1,.98);paper(g,k,k.w,172,t);g.restore()});
  g.restore();app.cap(used&&T[f]?T[f].s[0].toUpperCase()+T[f].s.slice(1):this.hint)}}})();

/* ---------- Watch: the meadow ---------- */
KEYS.routines=(()=>{const mk=()=>[{n:'Walk',x:56,st:1,h:134,k:0,c:'C2577F',cd:'EE9ABB',l:'Done at 7:10 am, 212 walks in all'},{n:'Tidy',x:128,st:0,h:92,k:1,c:'C08A1E',cd:'EBC56E',l:'Next, around 6:40'},{n:'Stretch',x:201,st:0,h:122,k:2,c:'6E58B0',cd:'B9A7EE',l:'9 pm, 9 minutes'},{n:'Journal',x:274,st:-1,h:104,k:3,c:'2F6FA8',cd:'92BFEA',l:'Thirsty, last time on Friday'},{n:'Read',x:346,st:0,h:84,k:4,c:'C4583A',cd:'F2A88C',l:'10 pm, two chapters left'}].map(o=>({...o,o:new Sp(o.st>0?1:0,26,6),d:new Sp(o.st<0?1:0,18,8),b:new Sp(0,42,4.6)}));
 let F=mk(),px=-99,py=0,pv=0,lx=0,drag=false,sel=-1,held=0,wet=0,wx=0,drops=[],moth=new Sp(128,26,8),mothY=new Sp(70,26,8),mt=1;
 const GR={paper:['#2F5B3A','#43754A','#5F8F58','#86A968'],black:['#2C5A3C','#3F7A50','#5C9A66','#8DBE80']};
 const B=Array.from({length:520},(_,i)=>{const x=6+390*((i*.618034)%1),r=rnd(i*3.7),e=sm((x-4)/60)*sm((398-x)/60);const row=i/520;return {x,y:172+row*13,h:(30+r*44+18*Math.sin(x*.045+1)+(1-row)*24)*(.35+.65*e),c:Math.min(3,Math.floor(row*2.4+rnd(i*8.1)*1.7)),w:1.3+rnd(i*5.5)*1.7,p:rnd(i*1.9)*6,a:0,s:0,e}});
 const wind=(x,t)=>RM?0:.13*Math.sin(t*.8+x*.016)+.07*Math.sin(t*1.9+x*.041)+.05;
 function flower(g,f,X,Y,ang,t){const c=LOOK==='paper'?'#'+f.c:'#'+f.cd,c0=hx(c),o=f.o.v,d=f.d.v,pale=mixc(c0,hx(C.ink3),d*.75),c1=rgb(pale),c2=rgb(mixc(pale,[255,255,255],LOOK==='paper'?.32:.22)),c3=rgb(mixc(pale,[0,0,0],.25));g.save();g.translate(X,Y);g.rotate(ang);if(o<.12)g.scale(1.55,1.55);const R=mix(6,f.k===2?12:21,cl(o,0,1.2));
  if(o<.12){g.fillStyle=c1;g.beginPath();g.ellipse(0,-5,3.6,7,0,0,7);g.fill();g.fillStyle=c2;g.beginPath();g.ellipse(-1.1,-6,1.2,4.6,0,0,7);g.fill();g.fillStyle=GR[LOOK][1];g.beginPath();g.moveTo(-3.6,-2);g.quadraticCurveTo(0,4,3.6,-2);g.quadraticCurveTo(0,-1,-3.6,-2);g.fill();g.restore();return}
  const pet=(n,len,wd,col,off=0)=>{g.fillStyle=col;for(let i=0;i<n;i++){g.save();g.rotate(i/n*6.283+off);g.beginPath();g.moveTo(0,0);g.bezierCurveTo(-wd,-len*.45,-wd*.8,-len,0,-len);g.bezierCurveTo(wd*.8,-len,wd,-len*.45,0,0);g.fill();g.restore()}};
  if(f.k===0){pet(8,R*1.12,4.6,c3,.39);pet(8,R*1.12,4.3,c1);g.fillStyle=LOOK==='paper'?'#E2B23C':'#F2D27A';g.beginPath();g.arc(0,0,R*.3,0,7);g.fill()}
  else if(f.k===1){pet(13,R,2.7,c1);pet(13,R*.72,2.3,c2,.24);g.fillStyle=c3;g.beginPath();g.arc(0,0,R*.3,0,7);g.fill()}
  else if(f.k===2){for(let i=0;i<9;i++){const s=(9-i)/9;g.fillStyle=i%2?c1:c2;for(const q of [-1,1]){g.beginPath();g.ellipse(q*3.4*s,6-i*4.4*o,3.4*s+.8,2.5,q*.5,0,7);g.fill()}}}
  else if(f.k===3){pet(5,R*1.05,7.2,c1);pet(5,R*.6,3.6,c2,.63);g.fillStyle='#F4E3A8';g.beginPath();g.arc(0,0,R*.18,0,7);g.fill()}
  else{g.scale(1,.9);pet(4,R*1.15,10.5,c3,.78);pet(4,R*1.05,9.6,c1);g.fillStyle='#2B2226';g.beginPath();g.arc(0,0,R*.24,0,7);g.fill()}g.restore()}
 function water(i){const f=F[i];if(f.st>0)return;f.was=f.st;f.st=1;f.was_l=f.l;f.l='Done just now';f.o.to=1;f.d.to=0;app.tick();for(let q=0;q<26;q++)drops.push({x:f.x+(rnd(q+t9)-.5)*44,y:-10-rnd(q*3)*70,v:170+rnd(q)*60});app.receipt(f.n+', done',()=>{f.st=f.was;f.l=f.was_l;f.o.to=0;f.d.to=f.was<0?1:0;go()});go()}let t9=1;
 function go(){const n=F.findIndex(f=>f.st===0);const m=n<0?F[2]:F[n];moth.to=m.x+9;mothY.to=172-m.h-12}
 return {hint:'Hold a flower when its routine is done',enter(){F=mk();sel=-1;drops=[];go();moth.v=430;mothY.v=30},
 down(x,y){drag=true;px=lx=x;py=y;held=0;sel=F.reduce((b,f,i)=>Math.abs(f.x-x)<Math.abs(F[b].x-x)?i:b,0)},move(x,y){pv=cl((x-lx)/6,-1.4,1.4);if(Math.abs(x-lx)>2)held=0;lx=px=x;py=y;const n=F.reduce((b,f,i)=>Math.abs(f.x-x)<Math.abs(F[b].x-x)?i:b,0);if(n!==sel){sel=n;app.tick()}},up(){drag=false;px=-99;held=0},
 point(i){sel=i;F[i].b.s+=5;moth.to=F[i].x+9;mothY.to=172-F[i].h-12},act(){const i=F.findIndex(f=>f.st<0);sel=i<0?F.findIndex(f=>f.st===0):i;if(sel>=0)water(sel)},
 draw(g,t,dt){t9=t;const gr=GR[LOOK];pv*=.9;if(drag){held+=dt;if(held>.6&&sel>=0&&F[sel].st<=0&&Math.abs(F[sel].x-px)<30){held=-9;water(sel)}}
  // one path per green: 520 blades, 4 fills
  const paths=[0,1,2,3].map(()=>new Path2D());for(const b of B){const near=drag?Math.exp(-(((b.x-px)/30)**2)):0,to=near*((b.x<px?-1:1)*.75+pv*.7);if(RM)b.a=to;else{b.s+=((to-b.a)*70-b.s*6.5)*dt;b.a+=b.s*dt}const a=b.a+wind(b.x,t+b.p*.12),gw=back(RM?1:(app.a-.05-b.x/402*.35-b.p*.03)/.8)*(1-app.x),h=b.h*gw;if(h<1)continue;const tx=b.x+Math.sin(a)*h,ty=b.y-Math.cos(a)*h,mx=b.x+Math.sin(a*.35)*h*.55,my=b.y-h*.55,p=paths[b.c];p.moveTo(b.x-b.w,b.y);p.quadraticCurveTo(mx-b.w*.7,my,tx,ty);p.quadraticCurveTo(mx+b.w*.7,my,b.x+b.w,b.y);p.closePath()}
  g.fillStyle=gr[0];g.fill(paths[0]);g.fillStyle=gr[1];g.fill(paths[1]);
  F.forEach((f,i)=>{const near=drag?Math.exp(-(((f.x-px)/34)**2)):0;f.b.to=near*((f.x<px?-1:1)*.4+pv*.5);const o=f.o.step(dt),d=f.d.step(dt),b=f.b.step(dt),e=back(RM?1:(app.a-.35-i*.09)/.8)*(1-app.x),H=f.h*e;if(H<2)return;const a=b+wind(f.x,t)*.8+d*.35,x1=f.x+Math.sin(a)*H,y1=176-Math.cos(a)*H+d*9,cx=f.x+Math.sin(a*.3)*H*.5,cy=176-H*(.62+d*.2);
   g.strokeStyle=d>.4?rgb(mixc(hx(gr[2]),hx(C.ink3),.6)):gr[1];g.lineWidth=2.8;g.lineCap='round';g.beginPath();g.moveTo(f.x,176);g.quadraticCurveTo(cx,cy,x1,y1);g.stroke();g.fillStyle=g.strokeStyle;g.beginPath();g.ellipse((f.x+cx)/2+6,176-H*.36,8,2.6,-.6+a,0,7);g.fill();flower(g,f,x1,y1,a*1.1+d*1.5,t)});
  g.fillStyle=gr[2];g.fill(paths[2]);g.fillStyle=gr[3];g.fill(paths[3]);
  g.fillStyle=LOOK==='paper'?'#5B8FC0':'#A9CCF2';drops=drops.filter(d=>{d.v+=500*dt;d.y+=d.v*dt;if(d.y<0||RM)return d.y<176&&!RM;g.beginPath();g.ellipse(d.x,d.y,1.2,4.2,0,0,7);g.fill();return d.y<174});
  // ground melts into the page
  const q=g.createLinearGradient(0,164,0,187),b0=hx(C.bg);q.addColorStop(0,rgb(b0,0));q.addColorStop(1,rgb(b0,1));g.fillStyle=q;g.fillRect(0,164,402,24);g.fillStyle=C.bg;g.fillRect(0,186,402,46);
  F.forEach((f,i)=>{const s=i===sel;g.textAlign='center';font(g,s?700:500,14);g.globalAlpha=en(.3+i*.06,.4);g.fillStyle=f.st<0?C.wine:s?C.routines:C.ink2;g.fillText(f.n,f.x,203)});g.globalAlpha=1;g.textAlign='left';
  // the moth rests on whatever is next
  const X=moth.step(dt),Y=mothY.step(dt),fl=Math.abs(moth.s)+Math.abs(mothY.s)>5?Math.abs(Math.sin(t*22)):RM?.8:.62+.3*Math.sin(t*1.6);g.save();g.globalAlpha=en(.5,.4);g.translate(X,Y+Math.sin(t*3)*(fl>.9?2:.6));g.rotate(-.25);g.scale(1.35,1.35);for(const s of [-1,1]){g.save();g.scale(s*(.25+.75*fl),1);g.fillStyle=C.routines;g.beginPath();g.moveTo(0,0);g.bezierCurveTo(3,-10,13,-11,11,-3);g.bezierCurveTo(10,1,4,2,0,0);g.fill();g.fillStyle=rgb(mixc(hx(C.routines),[255,255,255],.35));g.beginPath();g.moveTo(0,0);g.bezierCurveTo(4,1,9,3,7,7);g.bezierCurveTo(4,8,1,5,0,0);g.fill();g.restore()}g.fillStyle=C.ink;g.fillRect(-.8,-4,1.6,8);g.restore();
  app.cap(sel>=0?F[sel].l:this.hint)}}})();

/* ---------- Purse: pull the line ---------- */
KEYS.money=(()=>{const D=31,TOD=14,V=[3890,3866,3790,3742,3742,3610,3560,3480,3180,3150,3020,2890,2610,2210,2125],BILL=[[17,1450,'Rent','rent on Thursday'],[19,45,'Phone','phone on Saturday'],[25,60,'Gym','gym on the 9th']],day=d=>{const m=d+15;return m>31?'Jan '+(m-31):'Dec '+m};
 let sp=new Sp(0,150,11),wob=new Sp(0,320,6),drag=null,rd=-1,rx=0,kept=0,shown=new Sp(120,120,20),used=0;
 const base=d=>{if(d<=TOD){const i=Math.floor(d),k=d-i;return mix(V[i],V[Math.min(TOD,i+1)],k)}let v=V[TOD]-(d-TOD)*26.5;BILL.forEach(b=>{v-=b[1]*sm((d-b[0]+.5)/1)});return v};
 const X=d=>24+d/D*354,Y=v=>158-v/4000*128;
 const val=d=>base(d)-(d<TOD-1?0:sm((d-TOD+1)/1))*(sp.v+kept);
 return {hint:'Pull the line down to try a spend, across to read a day',enter(){sp.v=sp.to=0;kept=0;rd=-1;used=0;shown.v=shown.to=base(D)},
 down(x,y){drag={x,y,ax:0}},
 move(x,y){if(!drag)return;const dx=x-drag.x,dy=y-drag.y;if(!drag.ax&&Math.hypot(dx,dy)>8)drag.ax=Math.abs(dx)>Math.abs(dy)?1:2;if(drag.ax===2){const s=cl(Math.round(dy*4.4/10)*10,-400,600);if(s!==sp.to)app.tick();sp.to=s;sp.v=s;rd=-1;used=1}else if(drag.ax===1){const d=cl(Math.round((x-24)/354*D),0,D);if(d!==rd)app.tick();rd=d}},
 up(){if(drag&&drag.ax===2){wob.v=sp.v*.03;wob.s=0;sp.to=0}drag=null;clearTimeout(this.q);this.q=setTimeout(()=>{rd=-1;used=0},1600)},
 point(i){rd=[14,31,17,19][i];clearTimeout(this.q);this.q=setTimeout(()=>rd=-1,1800)},
 act(){kept+=40;wob.s-=90;app.receipt('About 40 on lunch, kept',()=>{kept-=40;wob.s+=60})},
 draw(g,t,dt){sp.step(dt);const w=wob.step(dt),e=en(.05,1.0),end=val(D);shown.to=end;shown.step(dt);const col=C.money,c=hx(col),b0=hx(C.bg),lim=D*e;
  const yy=d=>{let y=Y(val(d));if(!RM)y+=w*Math.sin(Math.PI*cl((d-2)/(D-2)))*Math.cos(d*.9)*1.2;return y};
  // the mass under the line
  const N=120,pts=[];for(let i=0;i<=N;i++){const d=i/N*D;if(d>lim)break;pts.push([X(d),yy(d),d])}if(pts.length<2)return;
  const fill=(a,b,al)=>{const q=pts.filter(p=>p[2]>=a-.15&&p[2]<=b+.15);if(q.length<2)return;const G=g.createLinearGradient(0,30,0,160);G.addColorStop(0,rgb(c,al));G.addColorStop(1,rgb(c,al*.12));g.fillStyle=G;g.beginPath();g.moveTo(q[0][0],158);q.forEach(p=>g.lineTo(p[0],p[1]));g.lineTo(q[q.length-1][0],158);g.fill()};
  g.globalAlpha=1-app.x;fill(0,TOD,LOOK==='paper'?.62:.7);fill(TOD,D,LOOK==='paper'?.22:.26);
  g.lineJoin='round';g.lineCap='round';g.strokeStyle=col;g.lineWidth=2.6;g.beginPath();pts.filter(p=>p[2]<=TOD).forEach(p=>g.lineTo(p[0],p[1]));g.stroke();g.lineWidth=2;g.beginPath();pts.filter(p=>p[2]>=TOD-.3).forEach(p=>g.lineTo(p[0],p[1]));g.globalAlpha=.75*(1-app.x);g.stroke();
  // where the untouched line was
  if(Math.abs(sp.v)>12){g.globalAlpha=.4;g.strokeStyle=C.ink2;g.lineWidth=1.2;g.beginPath();for(let d=TOD;d<=D;d+=.25)g.lineTo(X(d),Y(base(d)-kept));g.stroke()}
  g.globalAlpha=en(.5,.4);font(g,500,13);g.fillStyle=C.ink2;BILL.forEach(([d,a,n],i)=>{if(i<1){g.fillText(n,X(d)+7,yy(d)-6)}});
  g.textAlign='left';g.fillText('Payday',24,178);g.textAlign='center';g.fillStyle=C.ink;font(g,600,13);g.fillText('today',X(TOD),178);g.textAlign='right';font(g,500,13);g.fillStyle=C.ink2;g.fillText('Jan 15',378,178);
  // today's grip
  const ty=yy(TOD);g.strokeStyle=C.ink;g.lineWidth=2.6;g.beginPath();g.moveTo(X(TOD),ty-11-Math.abs(sp.v)*.01);g.lineTo(X(TOD),ty+11);g.stroke();
  // the answer
  let v=shown.v,sub='left on Jan 15';if(rd>=0){v=val(rd);sub=rd===TOD?'still yours today':rd===D?'left on Jan 15':rd<TOD?'on '+day(rd):'by '+day(rd)}
  const n=Math.round(v/5)*5,short=n<0;font(g,200,58,'Outfit');g.fillStyle=short?C.slate:C.ink;const s=Math.abs(n).toLocaleString('en-US');g.fillText(s,380,68);const sw=g.measureText(s).width;font(g,400,15);g.fillStyle=C.ink2;g.fillText(short?'short by about':'about',374-sw,68);g.fillText(short&&rd<0?'before Jan 15':sub,378,90);g.textAlign='left';
  if(rd>=0){const x=X(rd),y=yy(rd);g.strokeStyle=C.ink;g.lineWidth=1.4;g.beginPath();g.moveTo(x,y-4);g.lineTo(x,160);g.stroke()}
  g.globalAlpha=1;const s2=Math.round(sp.v/10)*10,b=BILL.find(q=>q[0]===rd);
  app.cap(used&&Math.abs(s2)>=10?(s2>0?'If you spend about '+s2+' today':'If about '+(-s2)+' comes in today'):b?'Includes '+b[3]+', about '+b[1].toLocaleString('en-US'):this.hint)}}})();

/* ---------- Chart room: every entry is a thread ---------- */
KEYS.made=(()=>{const SUB={
  Coffee:{c:['7A4B2A','D8A67C'],pick:{'flat white':['A8683C','E0B188'],espresso:['4A2A1A','A8714E'],decaf:['5F7F8C','9CC0CC']},unit:'cups',lag:0,one:'cup',rows:()=>Array.from({length:27},(_,i)=>{const r=rnd(i*4.4+1);return {v:1+Math.floor(rnd(i*2.3)*3),p:r<.58?'flat white':r<.86?'espresso':'decaf',g:1+(rnd(i*9)>.8?1:0)}}).slice(0,23).concat([['decaf',1],['espresso',3],['flat white',1],['flat white',2]].map(([p,v])=>({p,v,g:1}))),add:{v:2,p:'flat white',g:0},said:'2 flat whites, kept'},
  Swims:{c:['1E6E77','84C3C9'],pick:{pool:['1E6E77','84C3C9'],sea:['2B4F9E','93AEF0']},unit:'laps',lag:2,one:'lap',rows:()=>Array.from({length:15},(_,i)=>({v:16+Math.floor(rnd(i*3.1+2)*28),p:rnd(i*6.7)>.72?'sea':'pool',g:2+Math.floor(rnd(i*5.3)*3)})),add:{v:36,p:'sea',g:3},said:'36 laps in the sea, kept'},
  'Lent books':{c:['3E4A9E','A9B2F0'],pick:{Maya:['3E4A9E','A9B2F0'],Sam:['9A5A1C','E0AC6E'],Dad:['2F6B4C','8FCBA8']},unit:'days',lag:0,one:'day',rows:()=>[['Emma','Sam',21],['Circe','Maya',34],['Educated','Dad',12],['Pachinko','Maya',26],['Kindred','Sam',44],['Dune','Maya',5,1],['Beloved','Dad',18,1]].map(([bk,p,v,o])=>({v,p,bk,o,g:3})),add:{v:1,p:'Sam',bk:'Piranesi',o:1,g:3},said:'Piranesi to Sam, kept'}};
 let name='Coffee',S=SUB.Coffee,E=[],px=-99,py=0,drag=false,sel=-1,clock=0;
 function use(n){name=n;S=SUB[n];S.lagNow=S.lag;E=S.rows().map((e,i)=>({...e,x:0,s:0,b:i*.022}));sel=-1;clock=0}
 const ago=i=>S.lagNow+E.slice(i+1).reduce((a,q)=>a+q.g,0),when=n=>n===0?'today':n===1?'yesterday':n+' days ago';
 return {hint:'Slide across the cloth, each thread is one entry',subs:Object.keys(SUB),get name(){return name},get color(){return '#'+S.c[LOOK==='paper'?0:1]},enter(n){use(n||name)},use,get entries(){return E.map((e,i)=>({...e,ago:ago(i),when:when(ago(i)),unit:e.v===1?S.one:S.unit}))},
 down(x,y){drag=true;px=x;py=y},move(x,y){px=x;py=y},up(){drag=false;px=-99;clearTimeout(this.q);this.q=setTimeout(()=>{if(!drag)sel=-1},1500)},
 point(i){sel=E.length-1-i;const e=E[sel];if(e)e.s+=260;clearTimeout(this.q);this.q=setTimeout(()=>{if(!drag)sel=-1},1800)},
 act(){E.push({...S.add,x:0,s:0,b:clock+.05,nw:1});const n=E.length,lg=S.lagNow;S.lagNow=0;app.refresh();app.receipt(S.said,()=>{if(E.length===n){E.pop();S.lagNow=lg;app.refresh()}});sel=-1},
 draw(g,t,dt){clock+=dt;const vmax=Math.max(...E.map(e=>e.v)),li=LOOK==='paper'?0:1,warp=LOOK==='paper'?'#CFC8BB':'#5A564F',warp2=LOOK==='paper'?'#E6E0D4':'#3A3732';
  // widths by the number, gaps by the days between
  let u=E.map(e=>({w:.55+1.5*e.v/vmax,g:.16+.1*(e.g-1)})),tot=u.reduce((a,q)=>a+q.w+q.g,0),k=Math.min(318/tot,26),x=34;const XS=E.map((e,i)=>{const w=u[i].w*k;x+=u[i].g*k;const c=x+w/2;x+=w;return {c,w}});const right=x;
  // a pluck runs through the neighbours
  if(!RM)for(let r=0;r<2;r++)E.forEach((e,i)=>{const l=E[i-1]?E[i-1].x:0,q=E[i+1]?E[i+1].x:0;let f=(l+q-2*e.x)*90-e.x*46-e.s*3.6;if(drag){const d=XS[i].c-px;f+=Math.exp(-((d/22)**2))*(d<0?-1:1)*900}e.s+=f*dt/2;e.x+=e.s*dt/2});
  if(drag){let b=-1,bd=30;XS.forEach((q,i)=>{const d=Math.abs(q.c-px);if(d<Math.max(q.w/2+3,8)&&d<bd){bd=d;b=i}});if(b>=0&&b!==sel){sel=b;app.tick()}}
  const R=20,P=8.9,top=24,bulge=y=>Math.sin((y-top)/(R*P)*Math.PI),wy=(x,r)=>top+r*P+P/2+(RM?0:1.5*Math.sin(x*.02+t*.9+r*.25)),e0=en(0,.7);
  const col=e=>'#'+S.pick[e.p][li],dx=(e,y)=>e.x*(.35+.65*bulge(y))+(RM?0:.9*Math.sin(y*.035+t*.7));
  const shown=E.map((e,i)=>RM?1:ez((clock-e.b)/(e.nw?1.1:.5)));
  // a loose end on whatever is still open
  E.forEach((e,i)=>{const q=XS[i],s=shown[i]*(1-app.x);if(s<=0)return;if(!e.o||s<1)return;const c=mixc(hx(col(e)),hx(C.bg),.15);g.strokeStyle=rgb(c);g.lineWidth=Math.min(6,q.w*.4);g.lineCap='butt';const y1=top+R*P*s+(e.o&&s>=1?7:0);g.beginPath();for(let y=top+R*P-14;y<=y1+4;y+=4)g.lineTo(q.c+dx(e,y)+(e.o&&y>top+R*P?Math.sin(t*1.2+i)*3*(y-top-R*P)/14:0),Math.min(y,y1+4));g.stroke()});
  // the loom's own threads
  for(let r=0;r<R;r++){const l=26-rnd(r*3)*14,rr=right+8+rnd(r*7)*26;g.lineWidth=2.4;g.strokeStyle=warp;g.globalAlpha=e0;g.beginPath();for(let x=l;x<=l+(Math.min(rr,392)-l)*e0;x+=12)g.lineTo(x,wy(x,r)+(x>right+4?Math.sin(x*.12+t+r)*2.2:0));g.stroke();g.strokeStyle=warp2;g.lineWidth=.8;g.stroke()}g.globalAlpha=1;
  // the thread itself, whole, then a small stitch wherever the loom crosses over it
  E.forEach((e,i)=>{const q=XS[i],s=shown[i]*(1-app.x),on=sel===i,dim=sel>=0&&!on;if(s<=0)return;const c0=hx(col(e)),c=dim?mixc(c0,hx(C.bg),.3):c0,end=top+R*P*s,w=q.w+(on?2:0);
   const strand=(off,wd,cc)=>{g.strokeStyle=rgb(cc);g.lineWidth=wd;g.lineCap=wd>3?'round':'butt';g.beginPath();const a0=wd>3?w/2:0,z0=Math.max(top+a0+.1,end-a0);for(let y=top+a0;y<z0;y+=6)g.lineTo(q.c+off+dx(e,y),y);g.lineTo(q.c+off+dx(e,z0),z0);g.stroke()};
   strand(0,w,mixc(c,[0,0,0],LOOK==='paper'?.2:.3));strand(-w*.09,w*.74,c);if(w>5)strand(-w*.2,Math.max(1,w*.13),mixc(c,[255,255,255],.32));
   g.strokeStyle=dim?rgb(mixc(hx(warp),hx(C.bg),.3)):warp;g.lineWidth=2.6;g.lineCap='round';g.beginPath();for(let r=0;r<R;r++){if((r+i)%2)continue;const y=top+r*P+P/2;if(y>end)break;const X=q.c+dx(e,y),Y=wy(q.c,r);g.moveTo(X-w/2+.6,Y+.5);g.quadraticCurveTo(X,Y-1.6,X+w/2-.6,Y+.5)}g.stroke()});
  const e=E[sel];if(e){app.cap((e.bk?e.bk+', '+e.p+', ':'')+e.v+' '+(e.v===1?S.one:S.unit)+(e.bk?(e.o?', still out':', back home'):', '+e.p+', '+when(ago(sel))))}else app.cap(this.hint)}}})();
