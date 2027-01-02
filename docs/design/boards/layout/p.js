const {chromium}=require('playwright');(async()=>{const b=await chromium.launch(),p=await b.newPage({viewport:{width:1160,height:930}});await p.goto('file:///home/user/layout/index.html');await p.waitForTimeout(1000);
const f=()=>p.evaluate(()=>{const q=performance.now();for(let i=0;i<15;i++)__mix.frame(16);document.querySelector('#cv').getContext('2d').getImageData(0,0,1,1);return Math.round((performance.now()-q)/15)});
console.log('rest',await f());await p.click('#mode');await p.waitForTimeout(600);console.log('loose',await f());
const r=await p.locator('#cv').boundingBox();await p.mouse.move(r.x+80,r.y+600);await p.mouse.down();await p.mouse.move(r.x+150,r.y+300,{steps:8});await p.waitForTimeout(600);console.log('moving',await f());await b.close()})()
