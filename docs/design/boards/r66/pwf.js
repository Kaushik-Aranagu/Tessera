// 394: the word wall with a few notes. Every title once, rows meet both edges, inside the band, nothing overlaps, private never a filler
const {chromium}=require('/opt/node22/lib/node_modules/playwright');
(async()=>{const b=await chromium.launch(),pg=await b.newPage({viewport:{width:402,height:874}}),errs=[];pg.on('pageerror',e=>errs.push(e.message));
await pg.goto('file://'+__dirname+'/index.html');await pg.waitForTimeout(600);
const r=await pg.evaluate(async()=>{await document.fonts.load('900 100px Figtree','TACOS');const A=NOTES.filter(n=>!n.priv).map(n=>({t:n.t.replace('Voice: ',''),id:n.id,a:n.a,b:n.tess||n.b})),bad=[],left=[];let n0=0;const C=metrics().cap;
 for(const H of [182,124])for(let n=1;n<=6;n++)for(let s=0;s+n<=A.length;s++){n0++;const L=A.slice(s,s+n),P=packFew(L,354,H),tag=H+' '+L.map(x=>x.t).join(', ');if(!P){bad.push('none: '+tag);continue}left.push([+P.left.toFixed(1),tag]);
  const bs=[...new Set(P.map(p=>p.b))],real=bs.filter(b=>!b.f).map(b=>b.w.id);if(real.length!==n||new Set(real).size!==n)bad.push('titles: '+tag);
  const box=P.map(p=>({t:p.t,x:p.x,y:p.y,r:p.x+aw(p.t)*p.s,b:p.y+p.s*C,s:p.s}));if(box.some(q=>q.r>354.5||q.b>H+.5||q.s<12.9))bad.push('outside: '+tag);
  box.forEach((q,i)=>box.forEach((z,j)=>{if(i<j&&q.x<z.r-.5&&z.x<q.r-.5&&q.y<z.b-.5&&z.y<q.b-.5)bad.push('overlap '+q.t+'/'+z.t+': '+tag)}))}
 left.sort((a,b)=>b[0]-a[0]);return{n0,bad,over8:left.filter(x=>x[0]>8).length,worst:left.slice(0,4)}});
console.log(JSON.stringify(r),errs,r.bad.length||errs.length?'BAD':'ok');await b.close()})();
