const form=document.querySelector('#planner'),result=document.querySelector('#result');
form.addEventListener('submit',async e=>{
  e.preventDefault();
  const button=form.querySelector('button');button.disabled=true;
  try {
    const values=Object.fromEntries([...new FormData(form)].map(([k,v])=>[k,Number(v)]));
    const response=await fetch('/api/plan',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(values)});
    const data=await response.json();
    result.replaceChildren();
    if(!response.ok)throw new Error(data.error || 'Не вдалося виконати розрахунок.');
    for(const [label,value] of [['Енергія в батареї',data.batteryEnergyKwh+' кВт·год'],['Енергія з мережі',data.gridEnergyKwh+' кВт·год'],['Орієнтовний час',data.durationHours+' год'],['Вартість',data.cost+' грн']]){
      const p=document.createElement('p');p.textContent=label+': '+value;result.append(p);
    }
    const note=document.createElement('small');note.textContent=data.assumptions;result.append(note);
  }catch(error){result.textContent=error.message || 'Помилка з’єднання.';}
  finally{button.disabled=false;}
});
