const assert=require('node:assert/strict')
const fs=require('node:fs')
let nodes={}
global.document={getElementById:id=>nodes[id]??={clientWidth:360,clientHeight:420,setAttribute(){}}}
global.window={}
global.localStorage={}
const code=fs.readFileSync(__dirname+'/assets/index.html','utf8').split('<script>')[1].split('</script>')[0]
eval(code+`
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
assert.deepEqual(JSON.parse(localStorage.eng10),db)
assert(!valid(fixture(9,0,0,1400)))
for(let i=0;i<catalog.length;i++){reset(false);place(i);assert.equal(obj().t,i);assert(valid(obj()))}
console.log("Routing, move, manual pins, storage, undo/redo and catalog passed")
`)
