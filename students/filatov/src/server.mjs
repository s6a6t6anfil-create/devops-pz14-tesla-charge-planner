import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';

const publicDir = new URL('./public/', import.meta.url);
const assets = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/style.css', ['style.css', 'text/css; charset=utf-8']],
]);
const round = n => Math.round(n * 100) / 100;
export function calculatePlan(input) {
  const ranges = { capacityKwh:[1,250], currentPercent:[0,100], targetPercent:[0,100],
    powerKw:[0.1,350], pricePerKwh:[0,1000], efficiencyPercent:[50,100] };
  if (!input || Array.isArray(input) || typeof input !== 'object') throw new Error('Передайте JSON з параметрами заряджання.');
  for (const [key,[min,max]] of Object.entries(ranges)) {
    if (typeof input[key] !== 'number' || !Number.isFinite(input[key]) || input[key] < min || input[key] > max)
      throw new Error('Некоректний параметр: ' + key);
  }
  if (input.targetPercent <= input.currentPercent) throw new Error('Цільовий рівень має бути вищим за поточний.');
  const batteryEnergyKwh = input.capacityKwh * (input.targetPercent-input.currentPercent)/100;
  const gridEnergyKwh = batteryEnergyKwh / (input.efficiencyPercent/100);
  return { batteryEnergyKwh:round(batteryEnergyKwh), gridEnergyKwh:round(gridEnergyKwh),
    durationHours:round(gridEnergyKwh/input.powerKw), cost:round(gridEnergyKwh*input.pricePerKwh),
    assumptions:'Оцінка для постійної потужності; не враховано taper, температуру й балансування батареї.' };
}
function send(res,status,data,type='application/json; charset=utf-8') {
  const body = typeof data === 'string' || Buffer.isBuffer(data) ? data : JSON.stringify(data);
  res.writeHead(status, { 'Content-Type':type, 'Content-Length':Buffer.byteLength(body),
    'Cache-Control':'no-store','X-Content-Type-Options':'nosniff',
    'Content-Security-Policy':"default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'" });
  res.end(body);
}
export function createApp() {
  return createServer({requestTimeout:10000,headersTimeout:10000,maxHeaderSize:8192}, async (req,res)=>{
    const url = new URL(req.url,'http://localhost');
    if (req.method === 'GET' && url.pathname === '/healthz') return send(res,200,{status:'ok',service:'tesla-charge-planner'});
    if (req.method === 'POST' && url.pathname === '/api/plan') {
      if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] || '')) return send(res,415,{error:'Потрібен application/json.'});
      try {
        let bytes=0; const chunks=[];
        for await (const chunk of req) {bytes+=chunk.length;if(bytes>4096)return send(res,413,{error:'Завеликий запит.'});chunks.push(chunk);}
        return send(res,200,calculatePlan(JSON.parse(Buffer.concat(chunks).toString('utf8'))));
      } catch {return send(res,400,{error:'Перевірте JSON та числові параметри заряджання.'});}
    }
    if (req.method === 'GET' && assets.has(url.pathname)) {
      const [file,type]=assets.get(url.pathname);
      try {return send(res,200,await readFile(new URL(file,publicDir)),type);}
      catch {return send(res,500,{error:'Файл застосунку недоступний.'});}
    }
    return send(res,404,{error:'Маршрут не знайдено.'});
  });
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port=Number(process.env.PORT || 3000);
  if (!Number.isInteger(port) || port<1 || port>65535) throw new Error('Invalid PORT');
  createApp().listen(port,process.env.HOST || '127.0.0.1',()=>console.log('Tesla Charge Planner started'));
}
