// The Deck's picture as water. One swell for every set, its height is how close the weight is to his best. On the landing they lie inside
// each other; on an opened lift they part along the page. Same interface as Bar: open, draw(g, s, t, dt, seat), down, move, up.
const BEST={bench:90,press:55,incline:28,rope:27.5};
class Swell{
 constructor(e){this.e=e;this.num=new Sp(82.5,140,22);this.i=0;this.roll=new Sp(0,120,18);this.h=[];this.rip=[];this.fl=new Sp(0,16,7.6);this.bold=new Sp(0,90,16);this.up_=new Sp(0,60,8);this.go=0;this.now={}}

 ratio(w){return cl((w/BEST[this.lift.id]-.18)/.82,.04,1.16)}
 near(n){const o=[['rope',25],['bench',82.5],['press',50],['incline',26]],i=o.findIndex(q=>q[0]===this.lift.id)+n;return o[i]?[o[i][0],this.now[o[i][0]]||o[i][1]]:null}
 open(lift,swap){if(this.lift&&this.lift!==lift){this.roll.v=(swap||1)*190;this.roll.s=0}const first=!this.lift||this.lift!==lift;this.lift=lift;this.i=lift.now;this.w=lift.sets[this.i].w;this.num.to=this.w;if(first)this.num.set(this.w);this.h=lift.sets.map((q,j)=>this.h[j]&&!first?this.h[j]:new Sp(this.ratio(q.w),70,9));this.fit()}
 fit(){this.lift.sets.forEach((q,j)=>this.h[j].to=this.ratio(q.w));this.bold.to=this.ratio(this.w)}
 set(i){i=cl(i,0,this.lift.sets.length-1);if(i===this.i)return;this.i=i;this.w=this.lift.sets[i].w;this.num.to=this.w;this.fit();this.e.tick();this.e.point(i)}
 word(){const d=BEST[this.lift.id]-this.w;return d>0?`${d} kg under your best`:d===0?'The same as your best':'A new best if you lift it'}
 next(){return Bar.prototype.next.call(this)}list(a){return a.length<2?a.join(''):a.slice(0,-1).join(', ')+' and '+a[a.length-1]}
 touch(x,a){if(RM)return;this.rip.push({x,a,t:0});if(this.rip.length>5)this.rip.shift()}
 // The skin of the water: a slow breath, and a ring from wherever a finger went in.
 skin(x,t,z){let y=(Math.sin(x*.021+t*.55)*1.7+Math.sin(x*.047-t*.8)*.9)*z;for(const r of this.rip){const d=Math.abs(x-r.x);y+=r.a*Math.exp(-r.t*2.1)*Math.exp(-d/70)*Math.sin(d*.11-r.t*7)}return y}
 draw(g,s,t,dt,seat){this.s=s;const C=this.e.C(),L=this.lift;if(!L)return;if(RM)t=0;const dark=this.e.dark(),ac=hx(C.training),bg=hx(C.bg),ox=this.roll.step(dt),n=L.sets.length,k=sm((s-.12)/.8),f=cl(this.fl.step(dt),0,1.02);this.num.step(dt);this.bold.step(dt);this.h.forEach(q=>q.step(dt));this.rip.forEach(r=>r.t+=dt);this.rip=this.rip.filter(r=>r.t<2.4);const lift=this.up_.step(dt);
  const base=mix(TOP+168,TOP+80,k),H=mix(100,50,k),step=mix(0,(W-44)/(n-1||1),k);
  const hump=(cx,h,sg)=>x=>h*Math.exp(-Math.pow((x-cx)/sg,2));
  const layer=(fn,a,c=ac,line)=>{g.beginPath();g.moveTo(-6,base+60);for(let x=-6;x<=408;x+=6)g.lineTo(x,base-fn(x)+this.skin(x,t,mix(1,.55,k)));if(!line)g.lineTo(408,base+60);if(line){g.strokeStyle=rgb(c,a);g.lineWidth=line;g.stroke()}else{const G=g.createLinearGradient(0,base-H,0,base+mix(14,8,k));G.addColorStop(0,rgb(c,a));G.addColorStop(mix(.72,.62,k),rgb(c,a));G.addColorStop(1,rgb(c,0));g.fillStyle=G;g.fill()}};
  g.save();{g.beginPath();g.rect(0,TOP-12,402,mix(FULL,SMALL,s)+16);g.clip();
   // the lifts beside this one, lower and softer
   const na=1-sm(s/.4);if(na>0)for(const d of [-1,1]){const q=this.near(d);if(!q)continue;const cx=201+d*172+ox,h=cl((q[1]/BEST[q[0]]-.18)/.82)*H*.62;layer(hump(cx,h,46),.24*na);g.globalAlpha=na*.8;font(g,300,22,'Outfit');g.textAlign='center';g.fillStyle=C.ink2;g.fillText(q[1],cl(cx,44,358),base-h-9);g.textAlign='left';g.globalAlpha=1}
   // last time, one thin line behind
   const lw=L.id==='bench'?80:47.5,lr=cl((lw/BEST[L.id]-.18)/.82);
   const at=j=>mix(201+ox,X0+22+step*j,k),order=L.sets.map((q,j)=>j).sort((a,b)=>L.sets[a].w-L.sets[b].w||a-b);let same=0,lastW=0;
   const top=base-this.h[this.i].v*H+this.skin(at(this.i),t,1);
   // the number rides on the water; the last layer lies over its foot
   const num=()=>{const wk=sm((s-.1)/.78),wx=sm(s/.42),a=1-sm((s-.9)/.08);if(a<=0)return;const v=String(Math.round(this.num.v/2.5)*2.5),b=Math.round(mix(200,640,cl((this.bold.v-.3)/.7))/10)*10,size=mix(66,seat.rowSize,wk);g.globalAlpha=a;font(g,wk>.6?400:b,size,'Outfit');const qw=g.measureText(v).width;g.fillStyle=rgb(mixc(hx(C.ink),ac,wk));g.fillText(v,mix(194-qw/2+ox,seat.rowX-qw,wx),mix(top+7,seat.rowY,wk));g.globalAlpha=a*(1-sm(s/.3));font(g,400,22);g.fillStyle=C.ink2;g.fillText('kg',199+qw/2+ox,top-7);g.globalAlpha=1};
   order.forEach((j,q)=>{const w=L.sets[j].w;same=w===lastW?same+1:0;lastW=w;const cur=j===this.i,sg=mix(82-same*13,cl(step*.42,15,24),k),a=mix(dark?.16:.3,cur?.95:.34,k);if(q===order.length-1)num();layer(hump(at(j),this.h[j].v*H*mix(1-same*.13,1,k),sg),a)});
   if(na>0)layer(hump(201+ox,lr*H,82),.6*na,dark?hx(C.ink):bg,1.2);
   // its name lies in the deep part and becomes the title
   const nk=sm((s-.1)/.72),nx=sm(s/.42),qa=1-sm((s-.9)/.08);if(qa>0){g.globalAlpha=qa;font(g,700,mix(19,seat.size,nk));const nw=g.measureText(L.n).width;g.fillStyle=rgb(mixc(dark?hx(C.ink):bg,hx(C.ink),sm(s/.25)));g.fillText(L.n,mix(201-nw/2+ox,seat.x,nx),mix(base-22,seat.y,nk));g.globalAlpha=1}
   // on the opened page: what goes on each side, over the set he is on
   const pa=sm((s-.72)/.24);if(pa>0){const sd=Bar.side(this.w),tx=sd.length?sd.join(', ')+' a side':'Just the bar';g.globalAlpha=pa;font(g,500,17);const w=g.measureText(tx).width,cx=at(this.i);g.fillStyle=C.ink;g.fillText(tx,cl(cx-w/2,X0,X0+W-w),top-9);g.globalAlpha=1}
   // a new best throws a few lights
   if(this.w>BEST[L.id]&&!RM)for(let q=0;q<7;q++){const u=(t*.32+q*.143)%1;g.globalAlpha=Math.sin(u*Math.PI)*.9*(1-s*.4);g.fillStyle=C.gold;g.beginPath();{const d=(q%2?1:-1)*mix(92+q*11,15+q*2.4,k),x=at(this.i)+d,sg=mix(82,cl(step*.42,15,24),k);g.arc(x+Math.sin(u*5+q)*3,base-hump(at(this.i),this.h[this.i].v*H,sg)(x)-3-u*mix(46,16,k),1.9,0,7)};g.fill()}g.globalAlpha=1}
  g.restore();
  g.globalCompositeOperation='destination-out';for(const p of [[0,24],[402,378]]){const G=g.createLinearGradient(p[0],0,p[1],0);G.addColorStop(0,'#000');G.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=G;g.fillRect(Math.min(...p),TOP-20,24,FULL+32)}g.globalCompositeOperation='source-over';
  // Start: the same water comes up and is the workout. Training's first page (The tide): its blues, its surface, its places.
  const o=this.e.over;if(o.on||f>.004){const m=o.g;m.setTransform(2,0,0,2,0,0);m.clearRect(0,0,402,874);o.on=f>.004}
  if(f>.004){const g=o.g,top=mix(base-30,-60,sm(f)),q=L.sets[this.i],line=(x,k)=>top-20*k+(Math.sin(.016*x+t*(1.4-.25*k)+1.3*k)*8+Math.sin(.029*x-1.1*t+2*k)*4)+(k?0:this.skin(x,t,1)-hump(201,30*(1-f),82)(x)),fill=(k,c,a)=>{g.globalAlpha=a;g.beginPath();g.moveTo(-6,880);for(let x=-6;x<=408;x+=6)g.lineTo(x,line(x,k));g.lineTo(408,880);g.fillStyle=c;g.fill();g.globalAlpha=1};
   for(let k=5;k;k--)fill(k,C.training,dark?.17:.1);const G=g.createLinearGradient(0,0,0,874);G.addColorStop(0,dark?'#123F86':'#0B57A0');G.addColorStop(1,dark?'#0E346F':'#0A4F92');fill(0,G,1);
   const a=sm((f-.86)/.12),words=dark?'#9DBCF6':'#BAD5F7',put=(v,x,y,w,z,c,ff)=>{font(g,w,z,ff);g.fillStyle=c;g.fillText(v,x,y)};if(a>0){g.globalAlpha=a;put(L.n,24,122,700,44,'#F7F5F0');put(q.k,24,151,400,17,words);const v=String(this.w),wt=Math.round(mix(100,700,cl((this.bold.v-.3)/.7))/10)*10;font(g,wt,268,'Outfit');const z=Math.min(268,268*354/g.measureText(v).width);put(v,14,404,wt,z,'#F7F5F0','Outfit');put(`for ${q.r}`,24,496,300,72,'#F7F5F0','Outfit');const sd=Bar.side(this.w);put(sd.length?sd.join(', ')+' a side':'Just the bar',24,566,400,22,words);put('Tap to go back',24,826,600,22,words);g.globalAlpha=1}}}
 start(){this.go=1;this.touch(201,9);this.fl.to=1}drain(){this.go=0;this.fl.to=0}
 down(x,y){this.p={x,y,i:this.i,w:this.w,m:0,ax:0,lx:x};this.touch(x,2.6)}
 move(x,y){const p=this.p;if(!p)return;const dx=x-p.x,dy=y-p.y;p.m=Math.max(p.m,Math.hypot(dx,dy));if(Math.abs(x-p.lx)>26){p.lx=x;this.touch(x,2)}if(!p.ax&&p.m>9)p.ax=Math.abs(dx)>Math.abs(dy)?1:2;
  if(p.ax===1){if(this.s>.5){const n=this.lift.sets.length;this.set(Math.round((x-X0-22)/((W-44)/(n-1))))}else this.roll.v=this.roll.to=dx*.8}
  if(p.ax===2){const w=cl(Math.round((p.w-dy/16*2.5)/2.5)*2.5,20,BEST[this.lift.id]+10);if(w!==this.w){const L=this.lift.sets,was=L[this.i].w;L.forEach((r,j)=>{if(j===this.i||(L[this.i].k!=='Warm-up'&&r.k!=='Warm-up'&&r.w===was))r.w=w});this.w=w;this.now[this.lift.id]=w;this.num.to=w;this.fit();this.touch(201,3);this.e.tick();this.e.change();if(this.s<.5)this.e.say(this.word())}}}
 up(x,y){const p=this.p;this.p=null;if(!p)return;if(p.ax===1&&this.s<.5){this.roll.to=0;if(Math.abs(x-p.x)>46)this.e.across(x<p.x?1:-1)}else if(p.m<7){if(this.s>.5){const n=this.lift.sets.length;this.set(Math.round((x-X0-22)/((W-44)/(n-1))))}else this.e.tap(this.lift.id)}}
}
