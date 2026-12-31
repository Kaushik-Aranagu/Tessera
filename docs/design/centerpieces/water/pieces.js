// Centerpieces that change with what is opened. One value, s: 0 = full (354 x 182 at 24,196), 1 = small (354 x 84 at 24,196).
// Everything is drawn in screen points (402 x 874). new Wall(env) | new Bar(env) | new Ticket(env), then:
//   open(id)  what is opened, or about to be      draw(g, s, t, dt, seat)  seat = where the flying words land
//   down/move/up(x, y, s)                         env = {C, dark, say(text), tick(), undo(text, fn), point(index), change()}
const RM=matchMedia('(prefers-reduced-motion: reduce)').matches;
const cl=(v,a=0,b=1)=>v<a?a:v>b?b:v, mix=(a,b,k)=>a+(b-a)*k, sm=k=>{k=cl(k);return k*k*(3-2*k)};
const hx=c=>[1,3,5].map(i=>parseInt(c.slice(i,i+2),16)), rgb=(c,a=1)=>`rgba(${c.map(Math.round)},${a})`, mixc=(a,b,k)=>a.map((v,i)=>mix(v,b[i],k));
class Sp{constructor(v,k=170,c=20){this.v=this.to=v;this.s=0;this.k=k;this.c=c}
 set(v){this.v=this.to=v;this.s=0}
 step(dt){if(RM){this.v=this.to;this.s=0;return this.v}for(let i=0;i<2;i++){const h=dt/2;this.s+=((this.to-this.v)*this.k-this.s*this.c)*h;this.v+=this.s*h}return this.v}}
const font=(g,w,s,f='Figtree')=>{g.font=`${w} ${s}px "${f}", sans-serif`};
const X0=24,W=354,TOP=196,FULL=182,SMALL=84;

/* ---------- Log: the wall opens up into the note's own words ---------- */
class Wall{
 constructor(e){this.e=e;this.m={};this.lean=new Sp(0,150,18);this.fx=new Sp(200,260,28);this.fy=new Sp(280,260,28);this.hit=-1;this.used=false;this.boxes=[];
  this.rows=[['weekend'],['apartment'],['packing','tacos'],['gym','leaving','gifts'],['sleep','books','run','lamp']];
  this.names={weekend:'WEEKEND',apartment:'APARTMENT',packing:'PACKING',tacos:'TACOS',gym:'GYM BAG',leaving:'LEAVING',gifts:'GIFTS',sleep:'SLEEP',books:'BOOKS',run:'RUN PLAN',lamp:'LAMP'};
  const L=['B5452B','8A4570','2F6A8F','7A4C9A','0F766E','1F4E8C','3F6B2A','92400E','7A5A12','2F6A8F','B5452B'],D=['F09A7E','E3A3CB','9DB8F0','B4A3E6','5FD0C0','8DBAD6','A9D48A','F0A875','E2C26A','E8E3DA','F09A7E'];
  this.color={};Object.keys(this.names).forEach((k,i)=>this.color[k]=[L[i],D[i]]);this.ink=[L,D];this.words=[]}
 measure(g,w){return this.m[w]||(font(g,900,100),(q=>this.m[w]={l:q.actualBoundingBoxLeft,w:q.actualBoundingBoxLeft+q.actualBoundingBoxRight,h:g.measureText('H').actualBoundingBoxAscent})(g.measureText(w)))}
 // words = [{t:'CHARGERS', gone:false}]. swap: he went across to the next note, so the old words close up.
 open(id,words,swap){this.id=id;this.hit=-1;this.used=false;this.source=words;const old=swap?this.words.filter(w=>!w.out):[];old.forEach(w=>w.out=true);
  this.words=[...old,...words.map((w,i)=>({w,i,on:new Sp(w.gone?0:1,120,17),x:new Sp(0,190,24),y:new Sp(0,190,24),wd:new Sp(0,190,24),h:new Sp(0,190,24),fresh:true}))]}
 // Rows for the small wall: as many as fill 84 points without squashing the letters.
 pack(g,list){const N=list.map(w=>this.measure(g,w.w.t)),G=6;let best=null;const n=list.length;if(!n)return[];
  for(let k=1;k<=Math.min(4,n);k++){const total=N.reduce((a,m)=>a+m.w,0),rows=[];let i=0;for(let r=0;r<k;r++){const want=total*(r+1)/k;const row=[];let sum=N.slice(0,i).reduce((a,m)=>a+m.w,0);while(i<n&&(row.length===0||(sum+N[i].w/2<=want&&n-i>k-r-1))){sum+=N[i].w;row.push(i++)}rows.push(row)}while(i<n)rows[k-1].push(i++);
   const hs=rows.map(r=>(W-G*(r.length-1))/r.reduce((a,j)=>a+N[j].w,0)*72),tall=hs.reduce((a,b)=>a+b,0)+G*(k-1),score=Math.abs(Math.log(tall/SMALL))+Math.max(...hs)/Math.min(...hs)*.12;if(!best||score<best.score)best={score,rows,hs}}
  return best.rows.map((r,i)=>({r:r.map(j=>list[j]),n:r.map(j=>N[j].w),h:best.hs[i]}))}
 spread(rows,H,x0,y0,s,wide,tall){const G=H>SMALL?5:6,sum=rows.reduce((a,r)=>a+r.h,0),free=H-G*(rows.length-1);let y=0;const mid=rows.map(r=>{const h=r.h/sum*free,c=y+h/2;y+=h+G;return c+TOP});
  let hs=rows.map((r,i)=>r.h*(1+s*tall*Math.exp(-(((mid[i]-y0)/(H*.19))**2))));const q=hs.reduce((a,b)=>a+b,0);hs=hs.map(h=>h/q*free);y=TOP;
  return rows.flatMap((r,i)=>{const f=W-G*(r.r.length-1),t=r.n.reduce((a,b)=>a+b,0);let a=r.n.map(v=>v/t*f),x=X0;const c=a.map(v=>{const k=x+v/2;x+=v+G;return k});a=a.map((v,j)=>v*(1+s*(r.r.length>1?wide:0)*Math.exp(-(((c[j]-x0)/62)**2))));const z=a.reduce((p,v)=>p+v,0);x=X0;const out=r.r.map((w,j)=>{const b={w,x,y,wd:a[j]/z*f,h:hs[i]};x+=b.wd+G;return b});y+=hs[i]+G;return out})}
 word(g,t,x,y,w,h,color,a){if(w<.6||h<.6||a<.01)return;const M=this.measure(g,t);g.save();g.globalAlpha=a;g.translate(x,y+h);g.scale(w/M.w,h/M.h);font(g,900,100);g.fillStyle=color;g.fillText(t,M.l,0);g.restore()}
 draw(g,s,t,dt,seat){const d=this.e.dark()?1:0,ln=this.lean.step(dt),fx=this.fx.step(dt),fy=this.fy.step(dt);this.s=s;
  const full=this.spread(this.rows.map(r=>{const n=r.map(k=>this.measure(g,this.names[k]).w);return{r,n,h:((W-4*(r.length-1))/n.reduce((a,b)=>a+b,0)*72)**.93}}),FULL,fx,fy,ln*(1-s),.5,.95);
  this.boxes=full;const me=full.find(b=>b.w===this.id)||full[0];
  for(const b of full){if(b.w===this.id&&s>.001)continue;const k=sm(s/.62),up=b.y<me.y-2?-1:b.y>me.y+2?1:0;let {x,y,wd,h}=b;
   if(up){const ny=up<0?me.y:me.y+me.h;y=mix(y,ny,k);h=mix(h,0,k)}else{const left=b.x<me.x;x=left?X0:mix(x,X0+W,k);wd=mix(wd,0,k)}
   this.word(g,this.names[b.w],x,y,wd,h,'#'+this.color[b.w][d],(1-sm(s/.36))*(this.used&&ln>.1&&this.hit===b.w||ln<.1?1:mix(1,.72,ln)))}
  if(s<=.001)return;
  // the note's own words, born inside the word he touched
  const live=this.words.filter(w=>!w.out&&!w.w.gone),target=this.spread(this.pack(g,live),SMALL,fx,fy,ln,.55,.5);let sum=0;
  this.words.forEach(w=>{const b=target.find(q=>q.w===w);w.on.to=b?1:0;w.on.step(dt);if(b){if(w.fresh){for(const [k,v] of [['x',b.x],['y',b.y],['wd',b.wd],['h',b.h]])w[k].set(this.swapIn?(k==='wd'?0:v):v);w.fresh=false}w.x.to=b.x;w.y.to=b.y;w.wd.to=b.wd;w.h.to=b.h}else{w.wd.to=0}for(const k of ['x','y','wd','h'])w[k].step(dt)});
  const k=sm((s-.1)/.8);
  this.words.forEach(w=>{const kx=mix(me.wd/W,1,k),ky=mix(me.h/SMALL,1,k);this.word(g,w.w.t,mix(me.x,X0,k)+(w.x.v-X0)*kx,mix(me.y,TOP,k)+(w.y.v-TOP)*ky,Math.max(0,w.wd.v*kx),Math.max(0,w.h.v*ky),'#'+this.ink[d][(w.i*3+1)%10],sm((s-.2)/.3)*cl(w.on.v*1.3)*(ln>.1&&this.hit!==w.i?mix(1,.72,ln):1))});
  this.words=this.words.filter(w=>!(w.out&&w.on.v<.03));
  if(this.source&&this.source.length&&this.source.every(w=>w.gone)){this.end=this.end||new Sp(0,120,13);this.end.to=1;const e=cl(this.end.step(dt),0,1.1);this.word(g,'PACKED',X0+W*(1-e)/2,TOP+SMALL*(1-e)/2,W*e,SMALL*e,this.e.C().green,s)}else this.end=null;
  // the word he touched crosses to the title
  const f=sm(s/.82),M=this.measure(g,this.names[this.id]);this.word(g,this.names[this.id],mix(me.x,seat.x,f),mix(me.y,seat.y-seat.size*.72,f),mix(me.wd,seat.w,f),mix(me.h,seat.size*.72,f),rgb(mixc(hx('#'+this.color[this.id][d]),hx(this.e.C().ink),f)),1-sm((s-.66)/.14))}
 at(x,y){if(this.s<.5){const b=this.boxes.find(b=>x>=b.x-2&&x<=b.x+b.wd+2&&y>=b.y-2&&y<=b.y+b.h+3);return b?b.w:null}const b=this.words.find(w=>!w.out&&!w.w.gone&&x>=w.x.v-2&&x<=w.x.v+w.wd.v+3&&y>=w.y.v-2&&y<=w.y.v+w.h.v+3);return b?b.i:null}
 down(x,y){this.fx.set(x);this.fy.set(y);this.p={x,y,m:0};this.lean.to=1;this.see(x,y)}
 see(x,y){const h=this.at(x,y);if(h===null||h===this.hit)return;if(this.used)this.e.tick();this.hit=h;this.used=true;if(this.s>.5)this.e.point(h);else this.e.say(this.e.first(h))}
 move(x,y){if(!this.p)return;this.fx.to=x;this.fy.to=y;this.p.m=Math.max(this.p.m,Math.hypot(x-this.p.x,y-this.p.y));this.see(x,y)}
 up(x,y){const p=this.p;this.p=null;this.lean.to=0;if(!p)return;const h=this.at(x,y);if(p.m<7&&h!==null)this.e.tap(h);else if(this.s>.5)this.e.point(-1);this.hit=-1}
}

/* ---------- Deck: the bar carries whichever set he is on ---------- */
class Bar{
 constructor(e){this.e=e;this.plates=[];this.num=new Sp(82.5,140,22);this.bend=new Sp(0,210,7.5);this.roll=new Sp(0,130,17);this.i=0}
 static size={25:[154,20],20:[136,17],15:[112,14],10:[90,11],5:[82,10],2.5:[60,8],1.25:[46,6]};
 static side(w){let r=(w-20)/2;const o=[];for(const p of [25,20,15,10,5,2.5,1.25])while(r>=p-.001){o.push(p);r-=p}return o}
 load(w){this.w=w;this.num.to=w;const s=Bar.side(w),live=this.plates.filter(p=>!p.gone);let k=0;while(k<s.length&&k<live.length&&live[k].p===s[k])k++;live.slice(k).forEach(p=>{p.gone=true;p.x.to=150;p.x.s+=220});s.slice(k).forEach((p,j)=>{const x=new Sp(130+j*46,150-j*12,17);x.to=0;this.plates.push({p,x})});this.bend.s-=(w-20)*.026+1.6}
 open(lift,swap){if(this.lift&&this.lift!==lift){this.roll.v=(swap||1)*300;this.roll.s=0;this.plates=[]}const first=!this.lift;this.lift=lift;this.i=lift.now;this.load(lift.sets[this.i].w);if(first||swap)this.num.set(this.w);if(first)this.plates.forEach(p=>p.x.set(0))}
 set(i){i=cl(i,0,this.lift.sets.length-1);if(i===this.i)return;this.i=i;this.e.tick();if(this.lift.sets[i].w!==this.w)this.load(this.lift.sets[i].w);this.e.point(i)}
 list(a){return a.length<2?a.join(''):a.slice(0,-1).join(', ')+' and '+a[a.length-1]}
 // What to change before the next set: the one thing the rows can't say.
 next(){const L=this.lift.sets,a=L[this.i],b=L[this.i+1];if(!b)return 'The last one';if(a.w===b.w)return 'Same plates for the next set';const A=Bar.side(a.w),B=Bar.side(b.w);let k=0;while(k<A.length&&k<B.length&&A[k]===B[k])k++;const off=A.slice(k),on=B.slice(k);return on.length&&off.length?`Next, swap ${this.list(off)} for ${this.list(on)}`:on.length?`Next, add ${this.list(on)} a side`:`Next, take ${this.list(off)} off`}
 draw(g,s,t,dt,seat){this.s=s;const C=this.e.C(),L=this.lift;if(!L)return;const z=mix(1,.52,s),cy=mix(TOP+92,TOP+42,s),ox=this.roll.step(dt);this.num.step(dt);const b=this.bend.step(dt)*z,q=(this.num.v-20)/165,sag=(q*q*16+q*5)*z+b,y=x=>cy+sag*Math.pow(Math.abs(x-201)/177,2.1)-sag*.22,st=this.e.dark()?['#6F7378','#C9CCD0','#4A4D52']:['#8F9297','#D9DBDD','#6E7177'];
  g.save();g.translate(ox,0);const bar=(w,c,dy)=>{g.strokeStyle=c;g.lineWidth=w;g.beginPath();for(let x=-14;x<=416;x+=10)g.lineTo(x,y(x)+dy);g.stroke()},th=mix(1,.8,s);bar(7*th,st[0],0);bar(2*th,st[1],-1.6*th);bar(1.2,st[2],3*th);
  const c5=this.e.dark()?['#A8A297','#C9C2B5','#E0D9CC']:['#6B6761','#8D8880','#A9A39A'],col={25:C.training,20:C.gold,15:C.green,10:c5[0],5:c5[0],2.5:c5[1],1.25:c5[2]};
  for(const d of [-1,1]){let at=0;const cx=201+d*mix(96,104,s);g.save();g.translate(cx,y(cx));g.rotate(d*sag*.0052);g.fillStyle=st[0];g.fillRect(d>0?-5:-3,-11*th,8,22*th);g.fillStyle=st[1];g.fillRect(d>0?-5:-3,-11*th,2,22*th);g.fillStyle=st[0];g.fillRect(d>0?0:-120,-5.5*th,120,11*th);g.fillStyle=st[1];g.fillRect(d>0?0:-120,-3.6*th,120,2);
   for(const p of this.plates){const S=Bar.size[p.p],h=S[0]*z,w=S[1]*mix(1,.86,s),px=(at+(p.gone?p.x.v:Math.max(-1.5,p.x.v)))*d,a=p.gone?cl(1-p.x.v/120):cl(1.6-p.x.v/130);if(!p.gone)at+=w+1.6;if(a<=0)continue;const x0=d>0?px+4:px-4-w,c=hx(col[p.p]);g.globalAlpha=a;g.fillStyle=col[p.p];g.beginPath();g.roundRect(x0,-h/2,w,h,Math.min(5,w*.32)*z+1);g.fill();g.fillStyle=rgb(mixc(c,[255,255,255],.3));g.fillRect(x0+w*.2,-h/2+4*z,Math.max(1,w*.13),h-8*z);g.fillStyle=rgb(mixc(c,[0,0,0],.28));g.fillRect(x0+w*.72,-h/2+4*z,w*.16,h-8*z);g.globalAlpha=1}g.restore()}
  this.plates.forEach(p=>p.x.step(dt));this.plates=this.plates.filter(p=>!(p.gone&&p.x.v>128));
  // what a side needs: small under the name, then the biggest thing on the small bar
  const my=y(201),k=sm((s-.1)/.8),sd=Bar.side(this.w),pl=sd.join(', '),sz=mix(14,27,k);g.fillStyle=rgb(mixc(hx(C.ink2),hx(C.ink),k));
  if(!pl){font(g,400,mix(14,18,k));g.textAlign='center';g.fillText('Just the bar',201,mix(my+58,my-14,k));g.textAlign='left'}else{font(g,k>.5?300:400,sz,k>.5?'Outfit':'Figtree');const w1=g.measureText(pl).width;font(g,400,14);const w2=g.measureText('a side').width,xa=201-(w1+4+w2)/2;font(g,k>.5?300:400,sz,k>.5?'Outfit':'Figtree');g.fillText(pl,mix(xa,201-w1/2,k),mix(my+58,my-13,k));g.fillStyle=C.ink2;font(g,400,14);g.fillText('a side',mix(xa+w1+4,201-w2/2,k),mix(my+58,my+23,k))}
  g.restore();
  g.globalCompositeOperation='destination-out';for(const p of [[0,24],[402,378]]){const f=g.createLinearGradient(p[0],0,p[1],0);f.addColorStop(0,'#000');f.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=f;g.fillRect(Math.min(...p),TOP-20,24,FULL+32)}g.globalCompositeOperation='source-over';
  // the name crosses to the title, the weight drops into its set
  const nk=sm((s-.1)/.72),nx=sm(s/.42),na=1-sm((s-.9)/.08);if(na>0){g.globalAlpha=na;font(g,700,mix(21,seat.size,nk));const nw=g.measureText(L.n).width;g.fillStyle=rgb(mixc(hx(C.training),hx(C.ink),nk));g.fillText(L.n,mix(201-nw/2+ox,seat.x,nx),mix(my+38,seat.y,nk))
   const wk=sm((s-.1)/.78),wx=sm(s/.42),n=String(Math.round(this.num.v/2.5)*2.5),big=mix(74,seat.rowSize,wk);font(g,wk>.6?400:200,big,'Outfit');const qw=g.measureText(n).width;g.fillStyle=rgb(mixc(hx(C.ink),hx(C.training),wk));g.fillText(n,mix(193-qw/2+ox,seat.rowX-qw,wx),mix(my-20,seat.rowY,wk));g.globalAlpha=na*(1-sm(s/.3));font(g,400,22);g.fillStyle=C.ink2;g.fillText('kg',197+qw/2+ox,my-20);g.globalAlpha=1}}
 down(x,y){this.p={x,y,i:this.i,w:this.w,m:0,ax:0}}
 move(x,y){const p=this.p;if(!p)return;const dx=x-p.x,dy=y-p.y;p.m=Math.max(p.m,Math.hypot(dx,dy));if(!p.ax&&p.m>9)p.ax=Math.abs(dx)>Math.abs(dy)?1:2;
  if(p.ax===1){if(this.s>.5)this.set(p.i+Math.round(dx/40));else{this.roll.v=this.roll.to=dx*.8}}
  if(p.ax===2){const w=cl(Math.round((p.w-dy/16*2.5)/2.5)*2.5,20,185);if(w!==this.w){const L=this.lift.sets,was=L[this.i].w;L.forEach((r,j)=>{if(j===this.i||(L[this.i].k!=='Warm-up'&&r.k!=='Warm-up'&&r.w===was))r.w=w});this.load(w);this.e.tick();this.e.change()}}}
 up(x,y){const p=this.p;this.p=null;if(!p)return;if(p.ax===1&&this.s<.5){this.roll.to=0;if(Math.abs(x-p.x)>46)this.e.across(x<p.x?1:-1)}else if(p.m<7)this.e.tap(this.lift.id)}
}

/* ---------- Galley: the ticket turns into a strip, one stub for each thing ---------- */
class Ticket{
 constructor(e){this.e=e;this.rail=[{id:'tacos',n:'BLACK BEAN TACOS',c:['B5452B','EE9A7F'],b:[24,184]},{id:'get',n:'TO GET',c:['4F6A1C','B9C27E'],b:[216,77],l:['7 on the list','banana','red onion','avocado']},{id:'out',n:'RUNS OUT',c:['9A2541','EE8E9C'],b:[301,77],l:['First to go','Avocado','Lime']}];this.sw=this.rail.map(()=>new Sp(0,62,4));this.stubs=[];this.gone=[];this.f=-1}
 open(dish,swap){this.dish=dish;this.f=-1;this.gone=[];this.used=false;this.slide=new Sp(swap?swap*380:0,120,18);this.slide.to=0;this.stubs=dish.need.map((q,i)=>({q,i,x:new Sp(0,190,23),w:new Sp(0,190,23),a:new Sp(0,70,4.4),fresh:true}))}
 paper(g,x,y,w,h){const d=this.e.dark();g.beginPath();g.moveTo(x,y);g.lineTo(x+w,y);g.lineTo(x+w,y+h);const n=Math.max(2,Math.round(w/6));for(let q=0;q<=n;q++)g.lineTo(x+w-w*q/n,y+h-(q%2?3.4:0));g.closePath();g.fillStyle=d?'#2B2824':'#FFFDF6';g.fill();if(!d){g.strokeStyle='rgba(60,44,20,.16)';g.lineWidth=.8;g.stroke()}}
 text(g,s,x,y,w,size,c,a=1){const was=g.globalAlpha;g.globalAlpha=was*a;font(g,w,size,'IBM Plex Sans Condensed');g.fillStyle=c;g.fillText(s,x,y);g.globalAlpha=was}
 draw(g,s,t,dt,seat){this.s=s;const d=this.e.dark()?1:0,ink=d?'#EFE8DA':'#26221C',ink2=d?'#B4AC9E':'#625B50',C=this.e.C(),D=this.dish;if(!D)return;const off=this.slide.step(dt);
  g.save();g.beginPath();g.rect(0,TOP-8,402,mix(FULL,SMALL,s)+12+(this.gone.length?500:0));g.clip();
  g.strokeStyle=d?'#5B5F65':'#8B8F95';g.lineWidth=1.4;g.beginPath();g.moveTo(X0,TOP+3);g.lineTo(X0+W,TOP+3);g.stroke();
  this.rail.slice(1).forEach((k,i)=>{const a=1-sm(s/.55);if(a<=0)return;const x=k.b[0]+sm(s/.7)*220;g.save();g.globalAlpha=a;g.translate(x+k.b[1]/2,TOP);g.rotate(this.sw[i+1].step(dt)*.16);g.translate(-k.b[1]/2,0);this.paper(g,0,5,k.b[1],172);this.text(g,k.n,10,32,700,13,'#'+k.c[d]);k.l.forEach((q,j)=>this.text(g,q,10,48+j*16,400,j?14:11,j?ink:ink2));g.fillStyle=d?'#C6C9CE':'#8E9298';g.fillRect(k.b[1]/2-9,0,18,6);g.restore()});
  // the opened ticket: tall and narrow, then one long strip
  const kx=sm(s/.55),k=sm((s-.28)/.66),x=X0+off,w=mix(184,W,kx),y=TOP+5,h=mix(172,SMALL-6,k),all=this.stubs.length&&this.stubs.every(q=>q.q.out),rk=sm(s/.8);
  this.paper(g,x,y,w,h);g.fillStyle=d?'#C6C9CE':'#8E9298';for(const cx of [mix(x+w/2,x+58,kx),mix(x+w/2,x+w-58,kx)])g.fillRect(cx-9,TOP,18,6);
  this.text(g,'Start '+D.start,x+10,TOP+48,400,11,ink2,1-sm(s/.35));
  const live=this.stubs.filter(q=>!q.q.out),each=W/Math.max(1,live.length),f=live.findIndex(q=>q.i===this.f);let X=0;const tot=live.length+(f>=0?.55:0);
  live.forEach((q,j)=>{const wd=W*(j===f?1.55:1)/tot;if(q.fresh){q.x.set(X);q.w.set(wd);q.fresh=false}q.x.to=X;q.w.to=wd;X+=wd});
  this.stubs.forEach((q,j)=>{if(q.q.out)return;const xx=q.x.step(dt),ww=q.w.step(dt),an=q.a.step(dt)+(q.pull||0)*.0,pd=q.pull||0,n=live.indexOf(q);
   if(n>0&&k>.3){g.globalAlpha=sm((s-.4)/.4);g.strokeStyle=d?'#6B645A':'#B9AF9C';g.lineWidth=1.2;g.setLineDash([3,4]);g.beginPath();g.moveTo(x+xx,y+5);g.lineTo(x+xx,y+h-6);g.stroke();g.setLineDash([]);g.globalAlpha=1}
   const need=q.q.missing?'#'+this.rail[1].c[d]:ink,hot=q.i===this.f;g.save();g.translate(0,pd*k);
   font(g,400,14,'IBM Plex Sans Condensed');const aw=g.measureText(q.q.a+' ').width;font(g,700,22,'IBM Plex Sans Condensed');const bw=g.measureText(q.q.a).width,fit=Math.min(1,(ww-8)/bw);font(g,hot?700:400,hot?17:15,'IBM Plex Sans Condensed');const nw=g.measureText(q.q.n).width,fn=Math.min(1,(ww-6)/nw);
   const cx=x+xx+ww/2;this.text(g,q.q.a,mix(x+10,cx-bw*fit/2,kx),mix(TOP+64+q.i*16,y+36,k),k>.5?700:400,mix(14,22*fit,k),need);
   this.text(g,q.q.n,mix(x+10+aw,cx-bw*fit/2+aw,kx)+(bw*fit/2-aw-nw*fn/2)*sm((s-.4)/.4),mix(TOP+64+q.i*16,y+57,k),k>.5&&hot?700:400,mix(14,(hot?17:15)*fn,k),k>.5?need:ink);g.restore()});
  if(all){this.text(g,'READY, CHEF',x+W/2-((font(g,700,34,'IBM Plex Sans Condensed'),g.measureText('READY, CHEF').width))/2,y+51,700,34,C.kitchen,s)}
  this.gone.forEach(o=>{o.v+=1500*dt;o.y+=o.v*dt;o.r+=o.w*dt;if(o.y>420)return;g.save();g.globalAlpha=cl(1-o.y/380)*s;g.translate(o.x+o.wd/2,y+h/2+o.y);g.rotate(o.r);g.translate(-o.wd/2,-h/2);this.paper(g,0,0,o.wd,h);font(g,700,22,'IBM Plex Sans Condensed');const bw=Math.min(g.measureText(o.q.a).width,o.wd-8);g.fillStyle=ink;g.fillText(o.q.a,(o.wd-bw)/2,36,o.wd-8);font(g,400,15,'IBM Plex Sans Condensed');const nw=g.measureText(o.q.n).width;g.fillText(o.q.n,(o.wd-nw)/2,57);g.restore()});this.gone=this.gone.filter(o=>o.y<420);g.restore();
  // the dish's name crosses to the title
  const fa=1-sm((s-.66)/.14);if(fa>0){font(g,700,mix(13,seat.size,rk),'IBM Plex Sans Condensed');g.globalAlpha=fa;g.fillStyle=rgb(mixc(hx('#'+this.rail[0].c[d]),hx(C.ink),rk));g.fillText(D.t.toUpperCase(),mix(x+10,seat.x,rk),mix(TOP+32,seat.y,rk),mix(170,seat.w*1.06,rk));g.globalAlpha=1}}
 at(x){return this.stubs.find(q=>!q.q.out&&x>=X0+q.x.v&&x<X0+q.x.v+q.w.v)}
 down(x,y){this.p={x,y,m:0,ax:0};if(this.s>.5)this.see(x);else this.sw.forEach((a,i)=>a.s+=(i%2?1:-1)*1.4)}
 see(x){const q=this.at(x);if(!q||q.i===this.f)return;if(this.f>=0)this.e.tick();this.f=q.i;this.e.point(q.i)}
 move(x,y){const p=this.p;if(!p)return;const dx=x-p.x,dy=y-p.y;p.m=Math.max(p.m,Math.hypot(dx,dy));if(this.s<.5)return;if(!p.ax&&p.m>9)p.ax=Math.abs(dx)>Math.abs(dy)?1:2;if(p.ax===1)this.see(x);if(p.ax===2){const q=this.stubs.find(q=>q.i===this.f&&!q.q.out);if(!q)return;q.pull=Math.max(0,dy*.6);if(q.pull>30){q.pull=0;this.tear(q);this.p=null}}}
 tear(q){this.gone.push({q:q.q,x:X0+q.x.v,wd:q.w.v,y:24,v:80,r:0,w:(q.i%2?1:-1)*1.1});q.q.out=true;this.f=-1;this.e.tick();this.e.point(-1);this.e.change();this.e.undo(q.q.n[0].toUpperCase()+q.q.n.slice(1)+' is out',()=>{q.q.out=false;q.fresh=false;q.w.set(0);this.e.change()})}
 up(x,y){const p=this.p;this.p=null;this.stubs.forEach(q=>q.pull=0);if(!p)return;if(this.s<.5&&p.m<7)this.e.tap(x<212?'tacos':null)}
}
