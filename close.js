const name="VPNBar · 速云用量";
const s=(await listTaskSpaces()).find(x=>x.name===name);
if(s && !['user','agentDelegatedToUser'].includes(s.ownership)){
 const t=await useTaskSpace(name);await t.finish({keep:[]});
}
