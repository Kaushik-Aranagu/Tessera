# Home's ideas on the shared touchable phone. Usage: python3 -I build.py <the Log's built page> <out.html>
# The Log's page comes from /mnt/project-files/notes/build.py, run on docs/design/boards/r66/index.html (claude/project-thread-m2wt87)
import sys,os,re
s=open(sys.argv[1]).read()
def r(a,b,n=1):
    global s
    assert s.count(a)==n,(a[:70],s.count(a)); s=s.replace(a,b)
js=open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'home.js')).read()
# a second town whose houses, hour and stars can be led from outside
i=s.index("const townOf="); j=s.index("Object.assign(DRAFTKEYS,{h520:townOf",i); t=s[i:j]
def q(a,b,n=1):
    global t
    assert t.count(a)==n,(a[:70],t.count(a)); t=t.replace(a,b)
q("const townOf=(m,lit,ST)=>{","const townHm=(m,lit,ST,O)=>{const Lv=[1,1,1,1],Gv=[0,0,0,0];")
k=t.index(" const KF=["); e=t.index("\n",k)
t=t[:k]+" const KF=[[0,'#080B22','#10163A','#20264F'],[5,'#141A48','#3A3570','#8A5A86'],[7.4,'#5B86C4','#E8A9A0','#FFD08A'],[9.5,'#5C9BD6','#A9D2EA','#F6E9C8'],[15.6,'#4E8FC9','#9CC6E0','#F3DDB0'],[17,'#34347F','#C2567E','#FF9B4C'],[18.2,'#1F2263','#53387F','#C0607A'],[19.8,'#10143C','#222859','#4A3E78'],[24,'#080B22','#10163A','#20264F']].map(k=>[k[0],...k.slice(1).map(hx)]);"+t[e:]
q("return {hint:'',","return {hint:'',stars(a){ST=a;born=performance.now()},houseAt(){const c=(lx+1)/4,r=ly/4;if(c<11||c>50||r<18||r>46)return -1;let b=0,d=99;HO.forEach(([x,w],j)=>{const z=Math.abs(c-x-w/2);if(z<d){d=z;b=j}});return b},")
q("hv+=(HHR[m]-hv)*(RM?1:.035);const hr=hv;","{const w=O.hr??HHR[m];hv+=(w-hv)*(RM?1:O.k||.035)}const hr=((hv%24)+24)%24;for(let j=0;j<4;j++){Lv[j]+=((O.lit[j]?1:0)-Lv[j])*(RM?1:.08);Gv[j]+=((O.hot===j?1:0)-Gv[j])*(RM?1:.12)}")
q("night=sm((hr-17.8)/1.6)","night=Math.max(sm((hr-17.8)/1.6),1-sm((hr-6)/1.3))")
q("if(j<lit){const f=.5+.5*Math.sin(t*2+j*2);q=[255,206+26*f,108+62*f]}else mm(96,90,126,.3)}","mm(96,90,126,.3);const f=.5+.5*Math.sin(t*2+j*2);mm(255,206+26*f,108+62*f,Lv[j]*(.84+.16*Gv[j]))}else if(Gv[j]>.02){const z=Math.hypot(x-wx-.5,(y-top-2.5)*.9);if(z<6)mm(255,176,84,.78*Gv[j]*(1-z/6))}")
q("if(j<lit&&off<1.2&&(y+t2)%2)mm(255,206,120,.45)","if(Lv[j]>.1&&off<1.2+Gv[j]*2&&(y+t2)%2)mm(255,206,120,Lv[j]*(.35+.45*Gv[j]))")
s=s[:j]+t+s[j:]
# Home's own parts can be led by an idea
r("open=(pg,from)=>pg&&turn(el,m,'did',null,pg,from);el.dataset.m=m;el.dataset.ask='';el._up=()=>{};el._reach=354;","open=(pg,from)=>el._open?el._open(pg,from):pg&&turn(el,m,'did',null,pg,from);el.dataset.m=m;el.dataset.ask='';el._up=()=>{};el._reach=354;")
r("p.x==='stars'?'s'+m.slice(1):D.key(m,p)","p.x==='htown'?'hm1':p.x==='hdays'?'hm2':p.x==='stars'?'s'+m.slice(1):D.key(m,p)")
r("const n=S.one.length;let i=p.second?2:0,","let n=S.one.length,i=p.second?2:0,")
r("fill:'backwards'}))}}};put();\n const cur=","fill:'backwards'}))}}el._onput&&el._onput(i)};put();el._hm={S,get i(){return i},go(j,d){fr0=null;i=(j+n)%n;put(d)},set(a,j=0,d=1){S.one=a;n=a.length;i=Math.min(j||0,n-1);put(d)}};\n const cur=")
r("if(struck)return called(el);","if(struck)return el._called?el._called():called(el);")
r("dial(ap,HDOORS.map(","const DL=dial(ap,HDOORS.map(")
r("change:d=>{bf.textContent=S.fact[d.k]||'';","change:d=>{el._door=d.k;el._ondoor&&el._ondoor();bf.textContent=S.fact[d.k]||'';")
r("if(m==='h540'&&!p.quiet)","el._spin=k=>{const n=HDOORS.length;let c=0;const st=()=>{const f=DL.focus,w=HDOORS.findIndex(d=>d[0]===k);let o=((w-f)%n+n)%n;if(!o||c++>8||!el.isConnected)return;if(o>n/2)o-=n;DL.turn(o>0?1:-1);RM?st():setTimeout(st,90)};st()};\n if(m==='h540'&&!p.quiet)")
# the big title: one-line titles, theme colors, a pen line, a hint that can change
r("const lines=o.text.split(' '),","const lines=o.one?[o.text]:o.text.split(' '),")
r("size=Math.min(two?72:122,","size=Math.min(o.text.length>16?64:two?72:122,")
r("g.fillStyle=q.c==='var-l'","g.fillStyle=q.c[0]==='-'?css(q.c):q.c==='var-l'")
r("else g.fillText(l.ch,l.x,base[l.r]+l.y)})};fr();","else g.fillText(l.ch,l.x,base[l.r]+l.y);if(q.x){g.globalAlpha=1;g.fillRect(l.x-1,base[l.r]-size*.27,l.wd+2,3.5)}})};fr();")
r("y:RM?0:40,","y:RM?0:o.text.length>16?12:40,")
r("return {hop:i=>","return {hint:t=>{cp.textContent=t||o.hint},hop:i=>")
r("if(px!=null)at(e)};cv.onpointerup=cv.onpointercancel=()=>{px=null;","if(px!=null)at(e)};cv.onpointerup=cv.onpointercancel=()=>{if(px==null)return;px=null;")
r("document.head.appendChild(st)}\nconst LOGIDEAS=[","document.head.appendChild(st);\n"+js+"\nwindow.__home=HOMEIDEAS}\nconst LOGIDEAS=[")
r("ideas:LOGIDEAS","ideas:window.__home"); r("A bigger Log, six drawings'","Home, and what it opens'"); r("' of 6':'Home","' of 4':'Home")
head='''<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Home to play with</title><meta name="claude:search" content="Touchable drawing of a phone app's home screen with four ideas beside how it looks now: a pixel town whose houses hold what is ahead, a date you can pull to another day, a small picture that does things, and opened pages whose title is the control. Made-up evening, light and black looks.">'''
s=re.sub(r'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>.*?</title><meta name="claude:search" content=".*?">',lambda _:head,s,count=1,flags=re.S)
s=s.replace('<title>Tessera landings</title>','',1)
s=re.sub(r'<meta name="claude:search" content="A working prototype.*?">\n','',s,count=1,flags=re.S)
open(sys.argv[2],'w').write(s)
