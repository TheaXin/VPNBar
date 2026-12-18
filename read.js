const name="VPNBar · 速云用量";
const existing=(await listTaskSpaces()).find(s=>s.name===name);
if(existing && existing.ownership!=="agent" && existing.ownership!=="agentOwned"){
 console.log("RESULT busy"); 
}else{
 const t=existing?await useTaskSpace(name):await createTaskSpace(name);
 const p=t.page("p1");
 try{
 await p.goto("https://www.suyun1.cc/#/more");
 await p.waitForFunction(()=>/流量[：:]\s*已用/.test(document.body.innerText)||!!document.querySelector('input[type=password]'),undefined,{timeout:35000});
 const value=await p.evaluate(()=>{
 if(location.origin!=="https://www.suyun1.cc")return "error";
 const m=document.body.innerText.match(/流量[：:]\s*已用\s*([\d.]+)\s*GB\s*\/\s*总计\s*([\d.]+)\s*GB/i);
 if(m&&+m[2]>0&&+m[1]>=0)return m[1]+" "+m[2];
 return document.querySelector('input[type=password]')&&document.body.innerText.includes('登录')?"login":"error";
 });
 console.log("RESULT "+value);
 }catch{console.log("RESULT error")}
}
