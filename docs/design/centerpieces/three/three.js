// Three pictures for the Deck, each in the place of today's bar. They share the number, the name and the finger rules (Pic); each draws
// itself in art(g, s, t, dt, C). s: 0 = full (354 x 182 at 24,196), 1 = small (354 x 84).
Object.assign(BEST,{fly:16});
Object.assign(ROOMS.deck.items,{
 incline:{t:'Incline Press',l:'3 sets of 12, rest 90 s',foot:['Start','at 14 kg'],facts:[['24','kg','Last'],['28','kg','Best','gold'],['39','kg','One rep max']],facts2:[['28','kg','best','gold']],now:1,sets:[['Warm-up',14,12],['Set 1',26,12],['Set 2',26,12],['Set 3',26,12]],last:'Last time: 24 kg x 12, 12, 11',last2:'Last time 24 kg, for 12, 12 and 11',note:'Elbows a little in',from:'From your note Bench cue'},
 rope:{t:'Rope Pushdown',l:'3 sets of 15, rest 60 s',foot:['Start','at 15 kg'],facts:[['25','kg','Last'],['27.5','kg','Best','gold'],['41','kg','One rep max']],facts2:[['27.5','kg','best','gold']],now:1,sets:[['Warm-up',15,15],['Set 1',25,15],['Set 2',25,15],['Set 3',25,15]],last:'Last time: 25 kg x 15, 14, 12',last2:'Last time 25 kg, for 15, 14 and 12',note:'Only the forearms move',from:'From your note Press cue'}});
const ORDER=['bench','press','incline','rope'],SHORT={bench:'Bench',press:'Overhead',incline:'Incline',rope:'Rope'};
const PAPER=[247,245,240],lum=(c,k)=>mixc(c,k>0?[255,255,255]:[0,0,0],Math.abs(k));

class Pic{
 constructor(e){this.e=e;this.num=new Sp(82.5,140,22);this.roll=new Sp(0,120,18);this.bold=new Sp(.9,90,16);this.i=0;this.now={}}
 ratio(w=this.w){return cl(w/BEST[this.lift.id],0,1.2)}
 open(lift,swap){if(this.lift&&this.lift!==lift){this.roll.v=(swap||1)*60;this.roll.s=0}const first=!this.lift;this.lift=lift;this.i=lift.now;this.w=lift.sets[this.i].w;this.num.to=this.w;if(first)this.num.set(this.w);this.bold.to=this.ratio();this.fresh(first,swap)}
 fresh(){}weigh(){}
 set(i){i=cl(i,0,this.lift.sets.length-1);if(i===this.i)return;this.i=i;this.w=this.lift.sets[i].w;this.num.to=this.w;this.bold.to=this.ratio();this.weigh();this.e.tick();this.e.point(i)}
 next(){return Bar.prototype.next.call(this)}list(a){return Bar.prototype.list(a)}
 word(){const d=BEST[this.lift.id]-this.w;return d>0?`${d} kg under your best`:d===0?'The same as your best':'A new best if you lift it'}
 heavier(p,dy){const w=cl(Math.round((p.w-dy/16*2.5)/2.5)*2.5,2.5,BEST[this.lift.id]+10);if(w===this.w)return;const L=this.lift.sets,was=L[this.i].w;L.forEach((r,j)=>{if(j===this.i||(L[this.i].k!=='Warm-up'&&r.k!=='Warm-up'&&r.w===was))r.w=w});this.w=w;this.now[this.lift.id]=w;this.num.to=w;this.bold.to=this.ratio();this.weigh();this.e.tick();this.e.change();if(this.s<.5)this.e.say(this.word())}
 wt(){return Math.round(mix(200,680,cl((this.bold.v-.35)/.65))/10)*10}
 // The number at its place on the landing, on its way into its row. The name on its way to be the title.
 words(g,s,seat,C,P){const ox=this.roll.v,fade=cl(1-Math.abs(ox)/60),a=(1-sm((s-.9)/.08))*fade,k=sm((s-.1)/.78),kx=sm(s/.42);if(a<=0)return;
  if(P.num){const v=String(Math.round(this.num.v/.5)*.5),size=mix(P.num[2],seat.rowSize,k);g.globalAlpha=a;font(g,k>.6?400:this.wt(),size,'Outfit');const w=g.measureText(v).width,x=P.mid?P.num[0]-w/2:P.num[0];g.fillStyle=rgb(mixc(hx(C.ink),hx(C.training),k));g.fillText(v,mix(x,seat.rowX-w,kx),mix(P.num[1],seat.rowY,k));g.globalAlpha=a*(1-sm(s/.3));font(g,400,P.num[2]/3);g.fillStyle=C.ink2;g.fillText('kg',x+w+5,P.num[1])}
  g.globalAlpha=a;font(g,700,mix(P.name[2],seat.size,k));const w=g.measureText(this.lift.n).width;g.fillStyle=rgb(mixc(hx(P.name[3]||C.training),hx(C.ink),k));g.fillText(this.lift.n,mix(P.mid?P.name[0]-w/2:P.name[0],seat.x,kx),mix(P.name[1],seat.y,k));g.globalAlpha=1}
 draw(g,s,t,dt,seat){this.s=s;if(!this.lift)return;if(RM)t=0;this.num.step(dt);this.bold.step(dt);this.roll.step(dt);const C=this.e.C();g.save();this.art(g,s,t,dt,C,seat);g.restore();g.globalAlpha=1}
 down(x,y){this.p={x,y,w:this.w,m:0,ax:0,t:performance.now()};this.touch&&this.touch(x,y)}
 slot(x){const n=this.lift.sets.length;return Math.round((x-X0-22)/((W-44)/(n-1)))}
 move(x,y){const p=this.p;if(!p)return;const dx=x-p.x,dy=y-p.y;p.lx=x;p.ly=y;p.m=Math.max(p.m,Math.hypot(dx,dy));if(!p.ax&&p.m>9)p.ax=Math.abs(dx)>Math.abs(dy)?1:2;if(this.own&&this.own(p,x,y,dx,dy))return;if(p.ax===1){if(this.s>.5)this.set(this.slot(x));else{this.roll.v=this.roll.to=dx*.35}}if(p.ax===2)this.heavier(p,dy)}
 up(x,y){const p=this.p;this.p=null;if(!p)return;if(this.drop&&this.drop(p,x,y))return;if(p.ax===1&&this.s<.5){this.roll.to=0;if(Math.abs(x-p.x)>46)this.e.across(x<p.x?1:-1)}else if(p.m<7){if(this.s>.5)this.set(this.slot(x));else this.e.tap(this.lift.id)}}
}

/* ---------- The mover: a figure that does the lift ---------- */
const V=(x,y)=>[x,y],lerp=(a,b,k)=>[mix(a[0],b[0],k),mix(a[1],b[1],k)];
// Two bones from a to c; side picks which way the elbow goes.
const elbow=(a,c,l1,l2,side)=>{let dx=c[0]-a[0],dy=c[1]-a[1],d=Math.min(Math.hypot(dx,dy),l1+l2-.2);const h=Math.hypot(dx,dy)||1;dx/=h;dy/=h;const q=(l1*l1-l2*l2+d*d)/(2*d),r=Math.sqrt(Math.max(0,l1*l1-q*q))*side;return[a[0]+dx*q-dy*r,a[1]+dy*q+dx*r]};
const POSE={ // p: 0 at the chest, 1 locked. Each gives the still body, the arm and where the weight is.
 bench:{at:[279,330],z:1.02,make(p){const s=V(-44,-13),h=lerp(V(-27,-31),V(-40,-71),p);return{head:V(-72,-13),neck:V(-58,-12),s,hip:V(16,-10),knee:V(48,-31),foot:V(54,14),toe:V(69,15),h,l:[31,28],side:-1,seat:[-86,22,-1],w:'disc'}},mus:['chest','tri','delt']},
 press:{at:[285,360],z:.74,make(p){const s=V(0,-137),h=lerp(V(17,-141),V(3,-203),p);return{head:V(4,-164),neck:V(2,-148),s,hip:V(-4,-82),knee:V(1,-41),foot:V(-3,0),toe:V(16,1),h,l:[33,31],side:1,w:'disc'}},mus:['delt','tri']},
 incline:{at:[275,334],z:.94,make(p){const s=V(-34,-62),h=lerp(V(-11,-74),V(-19,-121),p);return{head:V(-52,-85),neck:V(-43,-73),s,hip:V(4,-17),knee:V(40,-22),foot:V(44,22),toe:V(59,23),h,l:[30,27],side:-1,back:[-52,-64,2,-6],seat:[-6,28,-3],w:'bell'}},mus:['chest','delt','tri']},
 rope:{at:[268,361],z:.79,make(p){const s=V(-6,-134),e=V(2,-103),an=mix(-1.02,1.22,p),h=V(2+Math.cos(an)*30,-103+Math.sin(an)*30);return{head:V(3,-160),neck:V(-2,-145),s,hip:V(-14,-81),knee:V(-6,-41),foot:V(-14,0),toe:V(6,1),h,e,l:[31,30],side:1,rope:V(42,-206),w:'rope'}},mus:['tri']}};
class Mover extends Pic{
 constructor(e){super(e);this.hint='Slide across for each set';this.mid='Move the bar with your finger';this.p0=1;this.rep=0;this.ph=0;this.rest=1.2;this.tr=[];this.disc=new Sp(1,150,16);this.glow=new Sp(0,20,8);this.turn=1;this.kind='bench';this.hand=new Sp(1,220,24)}
 fresh(first){if(first)this.kind=this.lift.id;this.weigh();this.again()}
 weigh(){this.disc.to=mix(10,27,Math.sqrt(cl((this.w-2.5)/90)))*(this.lift.id==='bench'||this.lift.id==='press'?1:.8)}
 again(){this.rep=0;this.ph=0;this.rest=.9;this.tr=[]}
 // One rep: down with control, a beat, up. Close to his best the way up is slow in the middle.
 phase(u,r){const push=this.lift.id==='rope';if(u<.44)return 1-sm(u/.44);if(u<.5)return 0;let k=(u-.5)/.5;const stick=cl((r-.8)/.3)*.3;k=k+stick*Math.sin(k*Math.PI*2)*.5;return sm(k)}
 limb(g,a,b,r0,rm,r1){const dx=b[0]-a[0],dy=b[1]-a[1],l=Math.hypot(dx,dy)||1,nx=-dy/l,ny=dx/l,an=Math.atan2(dy,dx),R=k=>k<.4?mix(r0,rm,sm(k/.4)):mix(rm,r1,sm((k-.4)/.6));g.beginPath();g.arc(a[0],a[1],r0,an+Math.PI/2,an-Math.PI/2);for(let k=0;k<=1.001;k+=.1){const r=R(k);g.lineTo(a[0]+dx*k-nx*r,a[1]+dy*k-ny*r)}g.arc(b[0],b[1],r1,an-Math.PI/2,an+Math.PI/2);for(let k=1;k>=-.001;k-=.1){const r=R(k);g.lineTo(a[0]+dx*k+nx*r,a[1]+dy*k+ny*r)}g.closePath();g.fill()}
 load(g,o,c,a,D){const[x,y]=o.h;g.globalAlpha=a;g.fillStyle=c;if(o.w==='rope'){g.strokeStyle=c;g.lineWidth=2.4;g.lineCap='round';g.beginPath();g.moveTo(...o.rope);g.lineTo(x+1,y-3);g.stroke();this.limb(g,[x-2,y-4],[x+1,y+10],2.6,2.6,4)}else{const r=o.w==='bell'?D*.62:D;g.beginPath();g.arc(x,y,r,0,7);g.fill()}g.globalAlpha=1}
 arm(g,o,c,a){const e=o.e||elbow(o.s,o.h,o.l[0],o.l[1],o.side);g.globalAlpha=a;g.fillStyle=c;this.limb(g,o.s,e,8.6,8.2,5.6);this.limb(g,e,o.h,5.7,6.1,3.7);g.beginPath();g.arc(o.h[0],o.h[1],4.7,0,7);g.fill();g.globalAlpha=1;return e}
 art(g,s,t,dt,C,seat){const dark=this.e.dark(),ac=hx(C.training),r=this.ratio(),D=this.disc.step(dt),reps=this.lift.sets[this.i].r;
  if(this.kind!==this.lift.id){this.turn-=dt*5.5;if(this.turn<=0){this.kind=this.lift.id;this.turn=0;this.again()}}else this.turn=Math.min(1,this.turn+dt*4);
  const T=POSE[this.kind];if(this.grab!=null){this.p0=this.hand.step(dt)}else if(RM)this.p0=.72;else if(this.rest>0){this.rest-=dt;this.p0+=(1-this.p0)*Math.min(1,dt*8);if(this.rest<=0){this.ph=0;if(this.rep>=reps){this.rep=0;this.tr=[]}}}else{const len=mix(1.7,3.5,cl((r-.3)/.7));this.ph+=dt/len;if(this.ph>=1){this.ph=0;this.rep++;this.tr.push({k:(this.rep-.5)/reps,a:0});if(this.rep>=reps)this.rest=3.6}this.p0=this.phase(this.ph,r)}
  const work=this.grab!=null||this.rest<=0;this.glow.to=work?1:.45;const G=this.glow.step(dt);
  const z=T.z*mix(1,.5,sm(s/.8)),X=mix(T.at[0]+16,T.at[0]+36,sm(s)),Y=mix(T.at[1]+4,mix(T.at[1],196,.5)+(this.kind==='bench'?18:12),sm(s/.8)),br=RM||work?0:Math.sin(t*1.5)*.7;
  g.save();g.translate(X+this.roll.v*.6,Y);g.scale(z,z*(1+(1-this.turn)*-.06));g.globalAlpha=1;const A=this.turn;
  const body=dark?[92,104,128]:[190,199,213],back=dark?[58,66,84]:[214,219,227],warm=hx(C.warm),o=T.make(this.p0);o.s=[o.s[0],o.s[1]-br*.6];
  const f=(q,a=1)=>{g.globalAlpha=a*A;g.fillStyle=rgb(q)};
  // the bench he lies on, quiet
  f(back);if(o.back)this.limb(g,[o.back[0]-6,o.back[1]+7],[o.back[2]-6,o.back[3]+8],4,4,4);if(o.seat){g.beginPath();g.roundRect(o.seat[0],o.seat[2],o.seat[1]-o.seat[0]+4,7,3.5);g.fill();g.fillRect(o.seat[0]+14,o.seat[2]+6,4,24-o.seat[2]-6);g.fillRect(o.seat[1]-10,o.seat[2]+6,4,24-o.seat[2]-6)}
  // what each rep left behind
  this.tr.forEach(q=>{q.a+=(1-q.a)*Math.min(1,dt*4);const m=T.make(q.k),fa=(this.rest>0&&this.rep>=reps?cl(this.rest/1.6):1)*q.a*A;this.arm(g,m,rgb(ac),.1*fa);this.load(g,m,rgb(ac),.12*fa,D)});
  // the far leg, then the body
  f(back);this.limb(g,o.hip,[o.knee[0]-7,o.knee[1]+3],10,10,6.4);this.limb(g,[o.knee[0]-7,o.knee[1]+3],[o.foot[0]-9,o.foot[1]],6.4,7,3.6);
  f(body);this.limb(g,o.s,o.hip,14.5,13.2+br,11.5);this.limb(g,o.hip,o.knee,11.8,11.6,7);this.limb(g,o.knee,o.foot,7,8,4);this.limb(g,o.foot,o.toe,4,4,2.6);this.limb(g,o.neck,o.s,5.6,6,7);g.beginPath();g.ellipse(o.head[0],o.head[1],11,12.6,this.kind==='bench'?Math.PI/2:this.kind==='incline'?-.7:.12,0,7);g.fill();
  // what the lift works, warmer while it works
  const mus=(a,b,r0,rm,r1,k)=>{const q=g.createRadialGradient((a[0]+b[0])/2,(a[1]+b[1])/2,1,(a[0]+b[0])/2,(a[1]+b[1])/2,Math.hypot(a[0]-b[0],a[1]-b[1])*.62+rm);q.addColorStop(0,rgb(warm,k));q.addColorStop(.55,rgb(warm,k*.8));q.addColorStop(1,rgb(warm,0));g.globalAlpha=A;g.fillStyle=q;this.limb(g,a,b,r0,rm,r1)},sq=1-Math.abs(this.p0-.45)*.6,I=G*mix(.55,1,cl(r))*sq;
  if(T.mus.includes('chest')){const d=lerp(o.s,o.hip,.34);mus(lerp(o.s,d,.1),d,12,13,10,I)}
  const e=this.arm(g,o,rgb(lum(body,dark?.12:-.07)),A);
  if(T.mus.includes('tri'))mus(lerp(o.s,e,.2),lerp(o.s,e,.95),7.6,8,5,I*(T.mus[0]==='tri'?1:.75));if(T.mus.includes('delt'))mus(o.s,lerp(o.s,e,.3),8.4,8.8,7,I*(T.mus[0]==='delt'?1:.6));
  // the weight, and faintly how large his best is
  if(o.w!=='rope'){const b=mix(10,27,Math.sqrt(cl((BEST[this.kind]-2.5)/90)))*(o.w==='bell'?.8*.62:1);if(this.w<BEST[this.kind])this.load(g,{...o,w:'disc'},rgb(ac),.16*A,b+.01)}
  this.load(g,o,rgb(this.w>BEST[this.lift.id]?hx(C.gold):ac),A*(o.w==='disc'?.88:1),D);if(o.w!=='rope'){f(dark?[10,14,24]:PAPER,.9);g.beginPath();g.arc(o.h[0],o.h[1],2.6,0,7);g.fill()}
  g.restore();
  // which rep, beside the weight
  const n=this.rest>0&&this.rep>=reps?reps:this.rep+(this.rest>0?0:1),la=(1-sm(s/.4))*A;if(la>0&&this.grab==null&&!RM&&n){const hx0=X+o.h[0]*z,hy=Y+o.h[1]*z,side=1;g.globalAlpha=la;font(g,500,17,'Outfit');g.fillStyle=C.ink2;const wd=g.measureText(n).width;g.fillText(n,this.kind==='rope'?hx0+16:hx0+D*z+8,hy+6)}
  const pa=sm((s-.72)/.24);if(pa>0){const sd=Bar.side(this.w);g.globalAlpha=pa;font(g,300,30,'Outfit');g.fillStyle=C.ink;const free=this.lift.id==='incline'||this.lift.id==='rope',tx=free?String(this.w):sd.length?sd.join(', '):'Just the bar';g.fillText(tx,X0,TOP+42);font(g,400,17);g.fillStyle=C.ink2;g.fillText(this.lift.id==='incline'?'kg in each hand':free?'kg on the stack':sd.length?'on each side':'20 kg',X0,TOP+68)}
  g.globalAlpha=1;this.words(g,s,seat,C,{num:[22,TOP+66,58],name:[24,TOP+100,21]});const q=1-sm(s/.3);if(q>0){g.globalAlpha=q*cl(1-Math.abs(this.roll.v)/60);font(g,400,15);g.fillStyle=C.ink2;g.fillText(`${this.lift.sets.filter(q=>q.k!=='Warm-up').length} sets of ${reps}`,24,TOP+124)}}
 own(p,x,y,dx,dy){if(this.s>.5||p.x<196)return false;if(p.ax===2){if(this.grab==null){this.grab=this.p0;this.hand.set(this.p0);this.tr=[];this.rep=0}const T=POSE[this.kind],dir=this.kind==='rope'?1:-1,to=cl(this.grab+dy*dir/54);if((to===0||to===1)&&this.hand.to!==to)this.e.tick();this.hand.to=to;this.e.say(this.kind==='rope'?'Rope Pushdown works the back of your arms':this.kind==='press'?'Overhead Press works your shoulders':this.kind==='bench'?'Bench Press works chest, then triceps':'Incline Press works the upper chest');return true}return false}
 drop(p){if(this.grab!=null){this.grab=null;this.rest=.5;this.rep=0;return true}return false}
}

/* ---------- The flock: every set he has done ---------- */
class Flock extends Pic{
 constructor(e){super(e);this.hint='Slide across to go through the year';this.mid='Touch the flock and it opens into your year';this.N=460;this.b=[];const c=document.createElement('canvas');c.width=354;c.height=130;this.c=c.getContext('2d',{willReadFrequently:true});this.year=new Sp(0,60,13);this.mode='num'}
 // Made-up history: about a year of sets for each lift, climbing with dips.
 past(id){if(this.H&&this.H[id])return this.H[id];this.H=this.H||{};let q=7+ORDER.indexOf(id)*31;const rnd=()=>(q=(q*16807)%2147483647)/2147483647,B=BEST[id],n=this.N,days=74,o=[];for(let i=0;i<n;i++){const d=Math.floor(i/n*days),u=d/(days-1),dip=Math.exp(-(((u-.52)/.05)**2))*.16,top=B*(.58+.42*Math.pow(u,.75)-dip)+(Math.sin(d*2.1)*.012)*B,warm=i%6<2;let w=Math.round((warm?top*(i%6?.72:.5):top)/2.5)*2.5;if(!warm)w=Math.min(w,B);o.push({u,w,warm,r:warm?10:5+Math.floor(rnd()*4),j:rnd(),best:false})}let m=0;o.forEach(s=>{if(s.w>m+.1&&!s.warm){m=s.w;s.best=true}});return this.H[id]=o}
 fresh(first){this.H1=this.past(this.lift.id);if(first)for(let i=0;i<this.N;i++){const a=i*2.399,r=Math.sqrt(i/this.N)*90;this.b.push({x:201+Math.cos(a)*r*1.6,y:280+Math.sin(a)*r*.6,vx:0,vy:0,tx:201,ty:280})}this.weigh()}
 weigh(){const c=this.c,w=String(this.w);c.clearRect(0,0,354,130);c.font=`${Math.round(mix(300,760,cl((this.ratio()-.35)/.65))/10)*10} 138px Outfit`;c.textAlign='center';c.fillStyle='#000';c.fillText(w,177,112);const d=c.getImageData(0,0,354,130).data,pts=[];for(let y=0;y<130;y+=2)for(let x=0;x<354;x+=2)if(d[(y*354+x)*4+3]>120)pts.push([x,y]);
  // even spread: a stride through the points in a shuffled but steady order
  const n=pts.length;let q=99;const rnd=()=>(q=(q*16807)%2147483647)/2147483647;for(let i=n-1;i>0;i--){const j=Math.floor(rnd()*(i+1));[pts[i],pts[j]]=[pts[j],pts[i]]}const keep=[],cell=new Map(),R=Math.sqrt(n*4/this.N)*.86;for(const p of pts){const gx=Math.floor(p[0]/R),gy=Math.floor(p[1]/R);let ok=true;for(let a=-1;a<2&&ok;a++)for(let b=-1;b<2;b++){const v=cell.get((gx+a)+','+(gy+b));if(v&&Math.hypot(v[0]-p[0],v[1]-p[1])<R){ok=false;break}}if(ok){cell.set(gx+','+gy,p);keep.push(p);if(keep.length>=this.N)break}}
  keep.sort((a,b)=>a[0]-b[0]);this.sh=Array.from({length:this.N},(_,i)=>{const p=keep.length?keep[Math.floor(i*keep.length/this.N)]:[177,60];return[p[0]+24+(i%3-1)*.6,p[1]+TOP-2]})}
 spot(h,s){const H=mix(150,72,s),B=BEST[this.lift.id];return[X0+6+h.u*(W-12)+(h.j-.5)*3,TOP+mix(158,80,s)-(h.w/B)*H*.94]}
 near(x){const u=cl((x-X0-6)/(W-12));let b=null;this.H1.forEach(h=>{if(h.warm)return;const d=Math.abs(h.u-u);if(!b||d<b.d-.0001||(Math.abs(d-b.d)<.0001&&h.w>b.h.w))b={d,h}});return b.h}
 day(h){const back=Math.round((1-h.u)*330),d=new Date(2026,11,30-back);return d.toLocaleDateString('en-US',{month:'short',day:'numeric'})}
 art(g,s,t,dt,C,seat){const ac=hx(C.training),dark=this.e.dark(),open=this.looking||s>.12;this.year.to=open?1:0;const Y=this.year.step(dt),ks=RM?1:Math.min(1,dt*60),p=this.p,ox=this.roll.v,pick=(this.looking||(s>.6&&p))&&p&&p.lx!=null?this.near(p.lx):null;
  if(!RM||!this.set0||Math.abs(this.year.s)>.01||p){this.set0=true}
  const ink=hx(C.ink),mid=1-.8*sm((s-.12)/.2)*(1-sm((s-.72)/.2));g.lineCap='round';
  for(let i=0;i<this.N;i++){const b=this.b[i],h=this.H1[i],m=this.sh[i],q=cl(Y*1.9-h.u*.9),y=this.spot(h,s),sway=Math.sin(t*.7+m[0]*.021+m[1]*.03),dr=Math.cos(t*.5+m[0]*.013-m[1]*.02);let tx=mix(m[0]+ox+sway*1.7,y[0],q),ty=mix(m[1]+dr*1.9,y[1],q);
   if(RM){b.x=tx;b.y=ty;b.vx=1;b.vy=0}else{let ax=(tx-b.x)*.05,ay=(ty-b.y)*.05;if(p&&!open&&p.lx!=null){const dx=b.x-p.lx,dy=b.y-p.ly,d=Math.hypot(dx,dy)||1;if(d<46){const f=(1-d/46)*2.4;ax+=dx/d*f;ay+=dy/d*f}}if(this.burst>0){ax+=Math.cos(i*2.4+t)*this.burst*1.5;ay+=Math.sin(i*1.7+t*1.3)*this.burst*.9}b.vx=(b.vx+ax*ks)*Math.pow(.8,ks);b.vy=(b.vy+ay*ks)*Math.pow(.8,ks);b.x+=b.vx*ks;b.y+=b.vy*ks}
   // each mark lies the way it flies; at rest all of them lean with one slow wind
   const sp=Math.hypot(b.vx,b.vy),wi=.5*Math.sin(t*.4+b.x*.011+b.y*.016)-.35,an=sp>.35?Math.atan2(b.vy,b.vx):wi*(1-q),len=(h.warm?2.2:3.3)+Math.min(sp*1.6,6),near=pick&&Math.abs(h.u-pick.u)<.004;g.globalAlpha=mid;g.strokeStyle=rgb(h.best?hx(C.gold):near?ink:ac,near?1:mix(h.warm?.62:.96,h.warm?.34:.85,q)*(pick&&!near?.55:1));g.lineWidth=near?3:h.best?2.8:h.warm?1.9:2.5;const cx=Math.cos(an)*len/2,cy=Math.sin(an)*len/2;g.beginPath();g.moveTo(b.x-cx,b.y-cy);g.lineTo(b.x+cx,b.y+cy);g.stroke()}
  g.globalAlpha=1;if(this.burst>0)this.burst=Math.max(0,this.burst-dt*2.2);
  if(pick&&s<.45){const tx=`${pick.w} kg for ${pick.r}`,q=this.spot(pick,s);font(g,500,17);const w=g.measureText(tx).width;g.fillStyle=C.ink;g.fillText(tx,cl(q[0]-w/2,X0,X0+W-w),Math.max(TOP+2,q[1]-14))}
  const la=(1-sm(s/.3))*(1-Y);if(la>0){g.globalAlpha=la;font(g,400,22);g.fillStyle=C.ink2;const mx=Math.max(...this.sh.map(q=>q[0]));g.fillText('kg',Math.min(mx+10,356)+ox,TOP+110);g.globalAlpha=1}
  g.globalAlpha=1;this.words(g,s,seat,C,{mid:true,name:[201,TOP+162,21]})}
 own(p,x,y,dx,dy){if(this.s>.5){const h=this.near(x);if(h!==this.last){this.last=h;this.e.say(`${this.day(h)}, ${h.w} kg for ${h.r}`);this.e.tick()}return true}
  if(p.ax===1&&!this.looking&&(performance.now()-p.t>190||p.held)){this.looking=true}if(this.looking){const h=this.near(x);if(!this.last||h.u!==this.last.u){this.last=h;this.e.tick();this.e.say(`${this.day(h)}${h.best?', your best until then':''}`)}return true}return false}
 heavier(p,dy){const w=this.w;super.heavier(p,dy);if(w!==this.w)this.burst=.35}
 drop(p,x,y){const l=this.looking;this.looking=false;if(l){this.last=null;this.e.say('Every set this year, slide to look back');return true};if(this.s>.5)return true;if(p.ax===1&&Math.abs(x-p.x)>40)this.burst=1;return false}
}

/* ---------- The stones: tonight as a pile, one stone for each lift ---------- */
class Stones extends Pic{
 constructor(e){super(e);this.hint='Slide across for each set';this.mid='Pick a stone up and feel its weight';this.st=ORDER.map((id,i)=>({id,x:new Sp(0,90,13),y:new Sp(0,90,13),r:new Sp(0,60,7),z:new Sp(1,120,15),seed:i*1.7+.4}));this.pile=['bench','press','incline','rope'];this.dust=[];this.first=true;this.wob=new Sp(0,34,3.2)}
 kg(id){return id===this.lift.id?this.w:this.now[id]||{bench:82.5,press:50,incline:26,rope:25}[id]}
 size(id){const v=Math.pow(this.kg(id)/90,.42),i=ORDER.indexOf(id);return[mix(24,70,v)*[1.06,.98,1.04,.9][i],mix(12,25,v)*[1,1.06,.88,1.05][i]]}
 seats(){let y=TOP+158;const o={};this.pile.forEach((id,i)=>{const[a,b]=this.size(id);o[id]=[288+[2,-7,6,-3,4][i],y-b,[-.03,.05,-.06,.04][i]];y-=b*2-3.4});return o}
 path(g,a,b,seed){g.beginPath();for(let i=0;i<=40;i++){const u=i/40*Math.PI*2,c=Math.cos(u),s=Math.sin(u),n=.84,w=1+.035*Math.sin(u*2+seed)+.022*Math.sin(u*3+seed*2.3);g.lineTo(Math.sign(c)*Math.pow(Math.abs(c),n)*a*w,Math.sign(s)*Math.pow(Math.abs(s),n)*b*w)}g.closePath()}
 color(id,C){const d=this.e.dark(),i=ORDER.indexOf(id);return(d?[[112,108,104],[139,134,124],[98,96,94],[168,160,146]]:[[138,134,130],[168,160,148],[150,147,144],[200,191,177]])[i]}
 weigh(){this.st.forEach(q=>{if(q.id===this.lift.id){q.z.s+=1.4}})}
 art(g,s,t,dt,C,seat){const ac=hx(C.training),dark=this.e.dark(),S=this.seats(),k=sm((s-.05)/.75),wob=this.wob.step(dt),n=this.pile.length,ox=0;
  // quiet water at the foot, and the light it lies in
  const wy=x=>TOP+160+Math.sin(x*.03+t*.7)*1.2+Math.sin(x*.071-t*.5)*.7,la=1-sm(s/.45);if(la>0){const G=g.createLinearGradient(0,TOP+156,0,TOP+182);G.addColorStop(0,rgb(ac,.24*la));G.addColorStop(1,rgb(ac,0));g.fillStyle=G;g.beginPath();g.moveTo(130,TOP+190);for(let x=130;x<=402;x+=6)g.lineTo(x,wy(x)+Math.max(0,(150-x)*.0));g.lineTo(402,TOP+190);g.fill();g.globalCompositeOperation='destination-out';const F=g.createLinearGradient(130,0,190,0);F.addColorStop(0,'#000');F.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=F;g.fillRect(126,TOP+150,64,44);g.globalCompositeOperation='source-over'}
  const list=this.pile.map(id=>this.st.find(q=>q.id===id)),held=this.held;
  list.forEach((q,i)=>{const p=S[q.id];if(q!==held){q.x.to=p[0];q.y.to=p[1];q.r.to=p[2]+wob*.012*(i+1);if(this.first){q.x.set(p[0]);q.y.set(p[1]);q.r.set(p[2])}}q.x.k=q===held?this.pull:90;q.x.c=q===held?2*Math.sqrt(this.pull)*.9:13;q.y.k=q.x.k;q.y.c=q.x.c;const vy=q.y.s;q.x.step(dt);q.y.step(dt);q.r.step(dt);q.z.step(dt);
   if(q.fall&&q!==held&&Math.abs(q.y.v-p[1])<3){q.fall=false;const m=this.kg(q.id)/90;this.wob.s+=(q.x.s>0?1:-1)*(14+m*46);list.slice(0,i).forEach(o=>o.y.s+=m*170);this.e.tick();for(let d=0;d<10;d++)this.dust.push({x:q.x.v+(d%2?1:-1)*(12+Math.random()*30),y:q.y.v+this.size(q.id)[1],v:(d%2?1:-1)*(18+Math.random()*34*m),t:0})}});this.first=false;
  const paint=q=>{const cur=q.id===this.lift.id,[a0,b0]=this.size(q.id),m=q.z.v,al=cur?1:1-sm(s/.4);if(al<=0)return;const i=this.pile.indexOf(q.id),sway=wob*(i+1)*.55;let x=q.x.v+sway,y=q.y.v,a=a0*m,b=b0/m,sc=1;if(cur){x=mix(x,300,k);y=mix(y,TOP+46,k);sc=mix(1,mix(.8,1.06,cl(this.w/90)),k)}const c=mixc(this.color(q.id,C),ac,cur?(dark?.62:.8):0),dim=cur||s>.4?1:.86;g.save();g.globalAlpha=al*dim;g.translate(x,y);g.rotate(q.r.v*(1-k));g.scale(sc,sc);
    this.path(g,a,b,q.seed);const G=g.createRadialGradient(-a*.32,-b*.7,b*.15,0,b*.1,a*1.02);G.addColorStop(0,rgb(lum(c,.3)));G.addColorStop(.5,rgb(c));G.addColorStop(1,rgb(lum(c,-.3)));g.fillStyle=G;g.fill();g.clip();
    // a vein of quartz, once for each set he will do with it, and grain
    g.lineCap='round';const sets=(cur?this.lift.sets.filter(z=>z.k!=='Warm-up').length:3);for(let v=0;v<sets;v++){const vx=mix(-a*.42,a*.5,sets>1?v/(sets-1):.5);g.strokeStyle=rgb(lum(c,.55),.5);g.lineWidth=1.5+((v*7+q.seed)%1.3);g.beginPath();g.moveTo(vx-b*.28,-b*1.1);g.quadraticCurveTo(vx+b*.3*Math.sin(q.seed+v*2),0,vx-b*.1,b*1.1);g.stroke()}for(let v=0;v<46;v++){const u=Math.sin(v*12.9+q.seed*78)*43758,w=Math.sin(v*39.3+q.seed*11)*24634,px=(u-Math.floor(u)-.5)*2*a,py=(w-Math.floor(w)-.5)*2*b;g.fillStyle=rgb(lum(c,v%2?.35:-.35),.32);g.fillRect(px,py,1.3,1.1)}g.restore()};
  list.filter(q=>q!==held).forEach(paint);if(held)paint(held);
  this.dust=this.dust.filter(d=>(d.t+=dt)<.7);this.dust.forEach(d=>{g.globalAlpha=(1-d.t/.7)*.5*la;g.fillStyle=C.ink2;g.beginPath();g.arc(d.x+d.v*d.t,d.y-6*d.t*(1-d.t)*6,1.5+d.t*2.4,0,7);g.fill()});g.globalAlpha=1;
  // opened: a small stone for each set, across the space
  const pa=sm((s-.7)/.25);if(pa>0){const sets=this.lift.sets,st=(214)/(sets.length);sets.forEach((q,j)=>{const v=Math.pow(q.w/90,.42),on=j===this.i,b=mix(4,11,v)*(on?1.18:1),x=X0+14+st*j,c=on?ac:this.color(this.lift.id,C);g.save();g.globalAlpha=pa*(on?1:.55);g.translate(x,TOP+58-b);this.path(g,b*1.42,b,j*1.3);g.fillStyle=rgb(c);g.fill();g.restore()});g.globalAlpha=pa;font(g,400,17);g.fillStyle=C.ink;const sd=Bar.side(this.w);g.fillText(this.lift.id==='incline'?`${this.w} kg in each hand`:this.lift.id==='rope'?`${this.w} kg on the stack`:sd.length?sd.join(', ')+' a side':'Just the bar',X0,TOP+20);g.globalAlpha=1}
  this.words(g,s,seat,C,{num:[22,TOP+66,58],name:[24,TOP+100,21]});const q=1-sm(s/.3);if(q>0){g.globalAlpha=q*cl(1-Math.abs(this.roll.v)/60);font(g,400,15);g.fillStyle=C.ink2;const L={bench:80,press:47.5,incline:24,rope:25}[this.lift.id];g.fillText(`${L} kg last time`,24,TOP+124);g.globalAlpha=1}}
 at(x,y){return[...this.st].reverse().find(q=>{const[a,b]=this.size(q.id);return Math.abs(x-q.x.v)<a+3&&Math.abs(y-q.y.v)<b+3})}
 touch(x,y){if(this.s>.5)return;const q=this.at(x,y);this.hit=q||null}
 own(p,x,y,dx,dy){if(this.s>.5||!this.hit)return false;if(!this.held&&p.m>7){this.held=this.hit;this.e.tick();if(this.held.id!==this.lift.id)this.e.pick(this.held.id);const m=this.kg(this.held.id)/90;this.pull=mix(150,16,cl(m));this.gx=x-this.held.x.v;this.gy=y-this.held.y.v;const m2=this.kg(this.held.id);this.e.say(m2>60?'The heaviest tonight':m2>=50?'Heavy, it follows slowly':'Light, it goes where you go')}if(this.held){this.held.x.to=cl(x-this.gx,60,350);this.held.y.to=cl(y-this.gy,TOP-6,TOP+130);const id=this.held.id,rest=this.pile.filter(q=>q!==id);let at=rest.length;const S=this.seats();for(let i=0;i<rest.length;i++)if(this.held.y.v>S[rest[i]][1]-4){at=i;break}const np=[...rest.slice(0,at),id,...rest.slice(at)];if(np.join()!==this.pile.join()){this.pile=np;this.moved=true;this.e.tick();this.wob.s+=9}return true}return true}
 drop(p,x,y){if(this.held){this.held.fall=true;this.held.y.s=60;this.held=null;this.hit=null;if(this.moved){this.moved=false;this.e.say(`${up1({bench:'Bench',press:'Overhead',incline:'Incline',rope:'Rope'}[this.pile[0]])} first tonight`)}return true}if(this.hit&&this.s<.5&&p.m<7){const id=this.hit.id;this.hit=null;if(id!==this.lift.id){this.e.pick(id);return true}}this.hit=null;return false}
}
