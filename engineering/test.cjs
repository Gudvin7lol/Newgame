const assert=require('node:assert/strict')
const fs=require('node:fs')
let nodes={}
global.document={getElementById:id=>nodes[id]??={clientWidth:360,clientHeight:420,setAttribute(){}}}
global.window={}
global.localStorage={}
const code=fs.readFileSync(__dirname+'/assets/index.html','utf8').split('<script>')[1].split('</script>')[0]
eval(code+';'+fs.readFileSync(__dirname+'/assets/lab.js','utf8')+`
assert(db.items.every(valid))
assert.equal(lines().length,5)
for(let w=0;w<4;w++)for(let i=0;i<2;i++){
 let o=fixture(6,0,w,1100),r=route(o,i)
 assert.deepEqual(r.at(-1),point(w,1100+o.ports[i].offset,0))
 assert(r.every(([x,y],j)=>!j||x===r[j-1][0]||y===r[j-1][1]))
}
sel=1;begin(0);edit.p.via=[[500,450],[800,450]];done()
let l=lengthMM(obj(),0)
apply(()=>obj().a+=100)
assert.equal(lengthMM(obj(),0),l+100)
assert.deepEqual(obj().ports[0].via,[[500,450],[800,450]])
undo(-1);assert.equal(db.items[0].a,1300)
undo(1);assert.equal(db.items[0].a,1400)
assert.deepEqual(JSON.parse(localStorage.eng27),db)
assert(!valid(fixture(9,0,0,1400)))
for(let i=0;i<catalog.length;i++){reset(false);place(i);assert.equal(obj().t,i);assert(valid(obj()))}
console.log("Routing, move, manual pins, storage, undo/redo and catalog passed")
`)
eval(code+';'+fs.readFileSync(__dirname+'/assets/lab.js','utf8')+`
reset(true)
assert.equal(usedPorts(0,0).length,3)
swapSlot(1,0,1)
assert.equal(slot(db.items[0],0),1)
assert.equal(slot(db.items[1],0),0)
let o=db.items[0],s=sewer(o)
assert.equal(s.z,db.stack.z+s.run*.02)
o.drain.slope=-5
assert(issues().some(a=>a[0].includes('уклон')))
assert.equal(proximity([0,5,0],[10,5,0],[5,0,0],[5,10,0])[0],0)
assert.equal(proximity([0,5,0],[10,5,0],[5,0,100],[5,10,100])[0],100)
db.floor.on=true
console.log("Demo circuits:",coils().length);assert(coils().length<=5)
db.floor.areas.push([900,900,1200,1600])
for(let axis of [0,1]){
 db.floor.axis=axis
 assert(coils().length)
 for(let r of coils()){
 assert(len3(r)<=db.floor.limit*1000)
 for(let j=1;j<r.length;j++){
 let [x,y]=r[j-1],[u,v]=r[j]
 assert(Math.max(x,u)<900||Math.min(x,u)>1200||Math.max(y,v)<900||Math.min(y,v)>1600)
 }
 }
}
for(let t of [10,11,12,13,14]){
 reset(false);place(t)
 assert(networks().every(n=>len3(n.r)>0))
 for(let i=0;i<4;i++){showMode(i);assert(!v.innerHTML.includes('NaN'))}
}
reset(true)
for(let g=0;g<7;g++){
 selectSystem(g)
 for(let i=0;i<4;i++){showMode(i);assert(!v.innerHTML.includes('NaN'))}
}
console.log("P27: nodes, profiles, collisions, floor exclusions, HVAC, 28 views passed")
`)
