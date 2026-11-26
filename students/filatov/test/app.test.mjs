import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp, calculatePlan } from '../src/server.mjs';

const input={capacityKwh:75,currentPercent:20,targetPercent:80,powerKw:7.4,pricePerKwh:8,efficiencyPercent:90};
test('charge energy, charging loss, time and tariff calculation',()=>{
  const plan=calculatePlan(input);
  assert.equal(plan.batteryEnergyKwh,45);assert.equal(plan.gridEnergyKwh,50);
  assert.equal(plan.durationHours,6.76);assert.equal(plan.cost,400);
  assert.equal(calculatePlan({...input,pricePerKwh:0}).cost,0);
});
test('input validation rejects unsafe and physically invalid inputs',()=>{
  for(const bad of [{...input,targetPercent:10},{...input,powerKw:0},{...input,capacityKwh:Infinity},{...input,efficiencyPercent:0},{...input,currentPercent:-1},{...input,pricePerKwh:'8'},null,[]])
    assert.throws(()=>calculatePlan(bad));
});
test('actual loopback HTTP API, UI, invalid request and no path traversal',async t=>{
  const server=createApp();await new Promise(ok=>server.listen(0,'127.0.0.1',ok));
  t.after(()=>new Promise(ok=>server.close(ok)));
  const base='http://127.0.0.1:'+server.address().port;
  const health=await fetch(base+'/healthz');assert.equal(health.status,200);
  assert.equal((await health.json()).service,'tesla-charge-planner');
  const page=await fetch(base+'/');assert.equal(page.status,200);assert.match(await page.text(),/Планувальник заряджання Tesla/);
  assert.equal(page.headers.get('x-content-type-options'),'nosniff');
  const result=await fetch(base+'/api/plan',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)});
  assert.equal(result.status,200);assert.equal((await result.json()).cost,400);
  const bad=await fetch(base+'/api/plan',{method:'POST',headers:{'Content-Type':'application/json'},body:'{"bad":true}'});
  assert.equal(bad.status,400);
  const type=await fetch(base+'/api/plan',{method:'POST',body:'other'});assert.equal(type.status,415);
  assert.equal((await fetch(base+'/../infra/terraform.tfstate')).status,404);
  assert.equal((await fetch(base+'/unknown')).status,404);
});
