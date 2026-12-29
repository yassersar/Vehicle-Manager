const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const code=fs.readFileSync(path.join(__dirname,'../web/index.html'),'utf8').match(/<script>([\s\S]*?)<\/script>/)[1];
function boot(initial={}){
 const store={...initial},els={},events={},alerts=[];
 let failing=false;
 const el=s=>els[s]??={value:'',checked:false,innerHTML:'',textContent:'',style:{},classList:{add(){},remove(){}},addEventListener(n,f){events[s+':'+n]=f}};
 const win={};
 const ctx=vm.createContext({console,crypto:require('crypto').webcrypto,localStorage:{getItem:k=>store[k]??null,setItem:(k,v)=>{if(failing)throw Error('quota');store[k]=v}},document:{body:el('body'),querySelector:s=>s.endsWith('_y')&&!els[s]?null:el(s),addEventListener(n,f){events['doc:'+n]=f}},confirm:()=>true,alert:m=>alerts.push(m),scrollTo(){},window:win});
 const run=s=>vm.runInContext(s,ctx);run(code);
 run("onboard=false;S.cal='gregorian';S.bike={brand:'Honda',model:'CB 500',cc:'500',tank:'15',logo:'',type:'motorcycle'};save();render()");
 const submit=(kind,values,id)=>{run('open('+JSON.stringify(kind)+','+JSON.stringify(id||null)+')');for(const k of Object.keys(els))if(k.startsWith('#x_')){els[k].value='';els[k].checked=false}for(const [k,v] of Object.entries(values)){el('#x_'+k).value=String(v);el('#x_'+k).checked=v===true}events['#f:submit']({preventDefault(){}})};
 const del=(kind,id)=>{run('open('+JSON.stringify(kind)+','+JSON.stringify(id)+')');const t={id:'dl',dataset:{},textContent:''};events['doc:click']({target:{closest:()=>t}});events['doc:click']({target:{closest:()=>t}})};
 return {run,store,el,alerts,window:win,submit,del,fail:()=>failing=true,success:()=>failing=false};
}
const json=x=>JSON.parse(JSON.stringify(x));
test('full-to-full fuel with partial refueling and missing gap',()=>{
 const t=boot();
 t.run("S.fuel=[{km:1000,date:'2026-12-01',l:10,full:true},{km:1100,date:'2026-12-02',l:2,full:false},{km:1200,date:'2026-12-03',l:4,full:true},{km:1300,date:'2026-12-04',l:5,full:true,miss:true}]");
 assert.deepEqual(json(t.run('cons()')),[{date:'2026-12-03',d:200,l:6,v:3}]);
});
test('oil edits and deletion recalculate service and preserve prior record',()=>{
 const t=boot();
 t.submit('oil',{date:'2026-12-01',km:1000,qty:1.4,ik:3000,idays:30,filter:true});
 const first=t.run('S.ops[0].id');assert.equal(t.run('nextKm(oilSched())'),4000);
 t.submit('oil',{date:'2026-12-10',km:1300,qty:1.4,ik:3000,idays:30,filter:true});
 const second=t.run('S.ops[1].id');assert.equal(t.run('nextKm(oilSched())'),4300);
 t.submit('oil',{date:'2026-12-10',km:1400,qty:1.5,ik:3000,idays:30,filter:false},second);
 assert.equal(t.run('nextKm(oilSched())'),4400);
 assert.equal(t.run("S.sched.find(s=>s.name==='فیلتر روغن').lk"),'1000');
 t.del('oil',second);assert.equal(t.run('nextKm(oilSched())'),4000);
 t.del('oil',first);assert.equal(t.run('nextKm(oilSched())'),null);
});
test('ordinary service association updates after edit and deletion',()=>{
 const t=boot();
 t.submit('op',{date:'2026-12-01',km:1500,title:'سرویس',cat:'maintenance',svc:'زنجیر',sik:500,sdays:15});
 const id=t.run('S.ops[0].id');
 assert.equal(t.run("nextKm(S.sched.find(s=>s.name==='زنجیر'))"),2000);
 t.submit('op',{date:'2026-12-02',km:1600,title:'سرویس',cat:'maintenance',svc:'باتری',sik:1000,sdays:90},id);
 assert.equal(t.run("nextKm(S.sched.find(s=>s.name==='زنجیر'))"),null);
 assert.equal(t.run("nextKm(S.sched.find(s=>s.name==='باتری'))"),2600);
 t.del('op',id);assert.equal(t.run("nextKm(S.sched.find(s=>s.name==='باتری'))"),null);
});
test('date-only and exact odometer due status',()=>{
 const t=boot();
 assert.equal(t.run("sstat({ik:'',lk:'',idays:30,ld:'2020-01-01'})[1]"),'bd');
 assert.equal(t.run("nextDate({idays:30,ld:'2026-01-01'})"),'2026-01-31');
 t.run('S.odo=1000');assert.equal(t.run("sstat({ik:500,lk:500,idays:'',ld:''})[1]"),'bd');
});
test('currency conversion changes every amount and survives reload',()=>{
 const t=boot();
 t.submit('fuel',{date:'2026-12-01',km:1000,l:10,ppl:3000,full:true});
 t.submit('exp',{date:'2026-12-01',title:'بیمه',cat:'insurance',amount:5000});
 t.submit('op',{date:'2026-12-01',title:'تعمیر',cat:'repair',labor:500,parts:500});
 assert.equal(t.run('ledger().reduce((s,e)=>s+e.a,0)'),36000);
 t.run("setCurrency('ریال')");
 assert.equal(t.run('ledger().reduce((s,e)=>s+e.a,0)'),360000);
 assert.equal(t.run('S.cur'),'ریال');
 const r=boot(t.store);assert.equal(r.run('S.cur'),'ریال');
 r.run("setCurrency('تومان')");assert.equal(r.run('ledger().reduce((s,e)=>s+e.a,0)'),36000);
});
test('rejects invalid restore and leaves saved data unchanged',()=>{
 const t=boot();const old=t.store.mm_multi;
 assert.equal(t.run("doRestore(JSON.stringify({active:'a',vehicles:{a:{}}}))"),false);assert.equal(t.store.mm_multi,old);
 const attack=JSON.parse(old);attack.vehicles[attack.active].sched[0].id='invalid"attribute';
 assert.equal(t.run('doRestore('+JSON.stringify(JSON.stringify(attack))+')'),false);assert.equal(t.store.mm_multi,old);
});
test('storage quota error rolls back mutation and preserves stored data',()=>{
 const t=boot();const old=t.store.mm_multi;
 t.fail();assert.equal(t.run("S.odo=999;save()"),false);
 assert.equal(t.run('S.odo'),0);assert.equal(t.store.mm_multi,old);assert.equal(t.alerts.length,1);
 const replacement=JSON.parse(old);replacement.vehicles[replacement.active].odo=12;
 assert.equal(t.run('doRestore('+JSON.stringify(JSON.stringify(replacement))+')'),false);
 assert.equal(t.run('S.odo'),0);
 t.success();assert.equal(t.run('doRestore('+JSON.stringify(JSON.stringify(replacement))+')'),true);assert.equal(t.run('S.odo'),12);
});
test('odometer cannot be below existing records',()=>{
 const t=boot();t.submit('fuel',{date:'2026-12-01',km:1300,l:5,full:true});
 t.submit('odo',{odo:200});
 assert.equal(t.run('S.odo'),1300);assert.match(t.el('#err').textContent,/کیلومتر فعلی/);
});
test('legacy oil and backup migrate without losing prior records',()=>{
 const t=boot();t.submit('oil',{date:'2026-01-01',km:1000,ik:3000,idays:30,filter:true});
 const legacy=JSON.parse(t.store.mm_multi);delete legacy.schema;
 const v=legacy.vehicles[legacy.active];
 v.ops=v.ops.map(e=>{delete e.services;delete e.oil;delete e.filter;return e});
 v.sched.forEach(s=>{delete s.manualLk;delete s.manualLd});
 const r=boot({mm_multi:JSON.stringify(legacy)});
 assert.equal(r.run('nextKm(oilSched())'),4000);r.del('oil',r.run('S.ops[0].id'));assert.equal(r.run('nextKm(oilSched())'),null);
});
test('native backup does not claim success before callback',()=>{
 const t=boot();t.window.AndroidBackup={save(){},supportsResult(){return true}};
 t.run("tab='more';render();doBackup()");assert.match(t.el('#bkp_msg').textContent,/محل ذخیره/);
 t.run("backupResult('cancel')");assert.match(t.el('#bkp_msg').textContent,/لغو/);
 t.run("doBackup();backupResult('ok')");assert.match(t.el('#bkp_msg').textContent,/ذخیره شد/);
});

test('string odometers crossing 10,000 and weighted mean survive an upgrade',()=>{
 const t=boot();
 t.run(`S.fuel=[
 {id:'c',km:'10200',date:'2026-12-04',l:'5',full:true},
 {id:'a',km:'9900',date:'2026-12-01',l:'9',full:true},
 {id:'p',km:'9999',date:'2026-12-02',l:'2.5',full:false},
 {id:'b',km:'10100',date:'2026-12-03',l:'3.5',full:true}];save()`);
 const u=boot(t.store);
 assert.deepEqual(json(u.run('cons().map(x=>x.v)')),[3,5]);
 assert.equal(u.run('averageFuel(cons())'),11/300*100);
 const view=u.run('fuel()');
 assert.match(view,/۶ لیتر در ۲۰۰ کیلومتر/);
 assert.match(view,/میانگین ۳٫۶۷|میانگین ۳\.۶۷/);
 assert.doesNotMatch(view,/میانگین قیمت/);
 assert.equal(u.run('S.fuel.length'),4);
});
test('ignore zero distance and incomplete ranges, resume at next full tank',()=>{
 const t=boot();
 t.run(`S.fuel=['100','100','110','120','220','240'].map((km,i)=>({
 km,date:'2026-12-0'+(i+1),l:'4',full:i!==2&&i!==5,miss:i===2}))`);
 assert.deepEqual(json(t.run('cons().map(x=>x.v)')),[4]);
 assert.equal(t.run('averageFuel([])'),null);
});
