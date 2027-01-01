const {chromium}=require('playwright');(async()=>{const b=await chromium.launch(),p=await b.newPage({viewport:{width:1160,height:930},deviceScaleFactor:1.5});const er=[];p.on('pageerror',e=>er.push(e.message));await p.goto('file:///home/user/layout/index.html');await p.waitForTimeout(1200);
for(const h of ['loose','quiet','print']){await p.click(`[data-a="hint:${h}"]`);await p.evaluate(()=>{__mix.sel='work'});await p.waitForTimeout(900);await p.screenshot({path:'k-'+h+'.png',clip:{x:130,y:20,width:420,height:640}})}
await p.screenshot({path:'k-page.png'});console.log(er);await b.close()})()
