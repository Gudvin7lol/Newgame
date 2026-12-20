// Scene geometry in millimetres. Positive z above finished floor.
catalog.push(['Радиатор',800,120,240,2,'rad'],['Полотенцесушитель',500,150,950,2,'rad'],['Вытяжная решётка',300,150,2400,1,'vent'],['Приточный клапан',220,150,2250,1,'vent'],['Кондиционер',790,230,2200,2,'ac'])
$('fit').innerHTML='<svg width="22" height="22" viewBox="0 0 24 24"><path d="M4 10V4h6M14 4h6v6M20 14v6h-6M10 20H4v-6" stroke="currentColor" stroke-width="2" fill="none"/></svg>'
$('plus').innerHTML=icon(0).replace(icons[0],'M3 12H21M12 3V21')
let mode=0,system=0,angle=.66,xray=false,wallIndex=0,focus=null
const systems=['Вода','Канализация','Отопление','Тёплый пол','Вентиляция','Кондиционер','Все сети']
const typeOf=t=>t<10?0:t<12?2:t<14?4:5
const group=o=>typeOf(o.t)
const canDrain=o=>group(o)===0&&o.t<8
const portName=(o,i)=>[names,[],['Подача','Обратка'],[],[o.t===12?'Вытяжка':'Приток'],['Фреоновая пара','Дренаж']][group(o)][i]
const palette=[colors,['#bfd584'],['#ff9b50','#c496ff'],['#ffc367'],['#66dfca'],['#bcadff','#6ae4dc']]
function initPart(o){
 if(canDrain(o))o.drain={on:true,slope:20,dia:o.t===2?110:50,z:o.t===1?150:o.t===2?200:500}
 if(o.t>=10)o.ports.forEach((p,i)=>p.dia=group(o)===4?125:group(o)===5?(i?20:12):16)
}
const sections=['Кран','Фильтр','Счётчик','Редуктор','Манометр','Привод']
function cabinetDefault(){return {width:700,height:900,depth:270,n:4,z:300,parts:[0,1,2],manual:false}}
function initialise(){
 db.cabs??=[cabinetDefault(),{...cabinetDefault(),parts:[0,1],n:3,z:450}]
 db.stack??={x:170,y:380,z:50,depth:150}
 db.floor??={on:false,step:150,gap:130,limit:60,axis:2,areas:[]}
 db.duct??={x:200,y:150,z:2450}
 db.condensate??={x:170,y:380,z:120}
 db.ac??={x:120,y:600,z:2100}
 for(let o of db.items)if(canDrain(o)&&!o.drain)initPart(o)
 for(let g of [0,2]){
 let c=db.cabs[g/2],used=[new Set(),new Set()]
 for(let o of db.items.filter(o=>group(o)===g))o.ports.forEach((p,i)=>{
 if(!p.on){delete p.slot;return}
 if(!Number.isInteger(p.slot)||used[i].has(p.slot)){p.slot=0;while(used[i].has(p.slot))p.slot++}
 used[i].add(p.slot)
 if(!c.manual)c.n=Math.max(c.n,p.slot+1)
 })
 }
}
initialise()
const fitsRoom=d=>[d.stack,d.duct,d.ac,d.condensate].every(p=>p.x<=d.W&&p.y<=d.H)&&d.floor.areas.every(a=>a[2]<=d.W&&a[3]<=d.H)
const slot=(o,i)=>o.ports[i].slot||0
const cab=g=>db.cabs[g===2?1:0]
function pipeOrigin(o,i){
 let g=group(o)
 if(g>=4){let p=g===4?db.duct:i?db.condensate:db.ac;return [p.x,p.y]}
 return [60+slot(o,i)*320/Math.max(1,cab(g).n-1),g===2?300-i*70:205-i*85]
}
function level(o,i){let g=group(o);return g===4?db.duct.z:g===5?(i?db.condensate.z:db.ac.z):cab(g).z+150*i}
const len3=r=>r.slice(1).reduce((s,p,j)=>s+Math.hypot(...p.map((x,k)=>x-r[j][k])),0)
function sewer(o){
 let s=db.stack,d=o.drain,[x,y]=point(o.w,o.a,0)
 let xy=[[s.x,s.y],o.w%2?[s.x,y]:[x,s.y],[x,y]]
 let run=len3(xy),z=s.z+run*d.slope/1000
 return {run,z,r:xy.map((q,j)=>[...q,s.z+len3(xy.slice(0,j+1))*d.slope/1000]).concat([[x,y,d.z]])}
}
// Each strip is split at obstructions. Join only clear, adjacent ends.
function coils(){
 if(!db.floor.on)return []
 if(db.floor.axis!==2)return strips(db.floor.axis)
 let a=strips(0),b=strips(1)
 if(!a.length)return b
 if(!b.length)return a
 let length=r=>r.reduce((s,q)=>s+len3(q),0)
 let x=length(a),y=length(b)
 if(Math.min(x,y)<.85*Math.max(x,y))return x>=y?a:b
 return a.length===b.length?(x>=y?a:b):a.length<b.length?a:b
}
function strips(axis){
 let f=db.floor
 let {step,gap}=f,U=axis?db.H:db.W,V=axis?db.W:db.H
 let blocks=[[0,0,430,330],...db.items.filter(o=>o.t<10).map(box),...f.areas].map(([a,b,c,d])=>axis?[b,a,d,c]:[a,b,c,d])
 let runs=[],last=null,total=0
 const pt=(x,y)=>axis?[y,x,-45]:[x,y,-45]
 for(let y=gap,row=0;y<=V-gap;y+=step,row++){
 let spans=[[gap,U-gap]]
 for(let [a,b,c,d] of blocks)if(y>=b-gap&&y<=d+gap)
 spans=spans.flatMap(([l,r])=>[[l,Math.min(r,a-gap)],[Math.max(l,c+gap),r]].filter(([x,z])=>z>x))
 if(row%2)spans.reverse()
 for(let [a,b] of spans){
 if(b-a<step)continue
 if(row%2)[a,b]=[b,a]
 let p=pt(a,y),q=pt(b,y),len=Math.abs(a-b)
 // Trim the longer row at a step in the boundary, routing the return
 // through the shared free interval. Never bridge a blocked strip.
 let join=false
 if(last&&last[1-axis]===y-step){
 let prev=runs.at(-1),start=prev.at(-2)[axis],end=last[axis]
 let turn=row%2?Math.min(end,a):Math.max(end,a)
 let delta=Math.abs(turn-end)+Math.abs(turn-a)
 let clear=!blocks.some(([x,t,z,u])=>turn>x-gap&&turn<z+gap&&y>t-gap&&y-step<u+gap)
 join=clear&&(row%2?turn>=Math.max(start,b)+step:turn<=Math.min(start,b)-step)&&total+len+step-delta<=f.limit*1000
 if(join){
 prev[prev.length-1]=pt(turn,y-step)
 prev.push(pt(turn,y),q)
 total+=step+len-delta
 }
 }
 if(!join){runs.push([p,q]);total=len}
 last=q
 }
 }
 return runs
}
function networks(){
 let all=[]
 for(let o of db.items){
 let g=group(o)
 o.ports.forEach((p,i)=>{
 let active=edit&&sel===o.id&&i===edit.i
 if(active)p=edit.p
 if(!p.on)return
 let r=route(o,i,p).map(q=>[...q,level(o,i)])
 r.push([...r.at(-1).slice(0,2),p.z])
 all.push({o,i,g,p,r,active,name:title(o)+' · '+portName(o,i),c:palette[g][i]})
 })
 if(o.drain?.on)all.push({o,g:1,p:o.drain,r:sewer(o).r,name:title(o)+' · сток',c:palette[1][0]})
 }
 coils().forEach((r,j)=>all.push({g:3,r,p:{dia:16},name:'Контур '+(j+1),c:j%2?'#ea984f':'#ffd084'}))
 return all
}
function visible(){return networks().filter(n=>n.active||(system===6||system===n.g)&&(filter<0||n.i===filter)).sort((a,b)=>Number(a.o===obj())-Number(b.o===obj()))}
function deviceShape(o){
 let {b,d,t}=o,a=rect(0,0,b,d,'url(#white)',24)
 if(t===14)return a+rect(26,d*.65,b-52,36,'#413936',10)+circle(b-65,40,9,'#28b299')
 for(let j=25;j<b-10;j+=35)a+=rect(j,15,14,d-30,t<12?'#989086':'#373230',6)
 return a
}
function pipe(d,c,w){return path(d,'#130f0daa',w+10)+path(d,c,w)+path(d,'#ffffff60',w*.26)}
function overlayPlan(){
 let a=''
 if(system===3||system===6)for(let [x,y,b,d] of db.floor.areas)a+=rect(x,y,b-x,d-y,'#ffb18a22',0,'#ffb18a',10)
 if(opt.water||edit)for(let n of visible()){
 let r=n.r.map(p=>p.slice(0,2)),[x,y]=r.at(-1),opacity=n.active||!edit&&(!sel||n.o===obj())?1:.17
 a+='<g opacity="'+opacity+'">'+pipe('M'+r.join('L'),n.c,n.g===3?19:clamp(n.p.dia,28,90))+circle(x,y,34,n.c,'white',9)+'</g>'
 if(n.p.elbows)for(let [x,y] of bends(n))a+=rect(x-25,y-25,50,50,'url(#brass)',8)
 if(n.active)for(let q of n.p.via)a+=circle(...q,48,n.c,'white',13)
 }
 for(let [g,p,t] of [[1,db.stack,'К'],[4,db.duct,'В'],[5,db.ac,'А']])if(system===g||system===6)a+=circle(p.x,p.y,83,'#302722',palette[g][0],14)+txt(p.x,p.y,t)
 if(focus)a+=circle(...focus.slice(0,2),125,'#ff404044','#ff846b',18)+txt(focus[0],focus[1],'!','#fff',140)
 return a
}
function selectSystem(i){
 if(edit)return msg('Заверши трассу')
 system=i;filter=-1;sel=null;focus=null;mode=0;opt.water=true;closeSheet();fit()
}
function showMode(i){
 if(edit)return msg('Заверши трассу')
 mode=i;focus=null
 if(i===1&&obj())wallIndex=obj().w
 closeSheet();render()
}
function begin(i){mode=0;system=group(obj());startEdit(i)}
function undo(d){mode=0;focus=null;historyStep(d);initialise()}
function openFixture(){if(system===1&&canDrain(obj()))return drainForm(obj());fixtureForm()}
function add(){
 if(system===3)return floorForm()
 let ids=catalog.map((_,i)=>i).filter(i=>system===6||typeOf(i)===system||system===1&&i<8)
 modal('Добавить прибор',ids.map(t=>'<button class="item" onclick="place('+t+')"><span class="fill">'+catalog[t][0]+'<small>'+catalog[t][1]+' × '+catalog[t][2]+' мм</small></span>＋</button>').join(''))
}
function layers(){if(!edit)oldLayers()}
function draw(){if(mode===0)planDraw();else if(mode===1)elevation();else if(mode===2)spatial();else cabinetView()}
const btn=(s,f,c='')=>'<button class="'+c+'" onclick="'+f+'">'+s+'</button>'
const row=(...a)=>'<div class="row">'+a.join('')+'</div>'
const head=(s,h='')=>'<div class="fill"><b>'+s+'</b><small>'+h+'</small></div>'
function render(){
 let strip=$('systems'),left=strip.scrollLeft||0
 strip.innerHTML=systems.map((s,i)=>btn(s,'selectSystem('+i+')',system===i?'active':'')).join('');strip.scrollLeft=left
 $('views').innerHTML=['План','Стена','3D','Узел'].map((s,i)=>btn(s,'showMode('+i+')',mode===i?'on':'')).join('')
 $('nav').innerHTML=['План','Приборы','Трассы','Проверка','Метраж'].map((n,i)=>btn(icon([0,1,2,4,3][i])+n,'navigate('+i+')')).join('')
 planRender()
 $('filter').hidden=mode!==0||![0,2,5].includes(system)
 if(mode===0&&system!==0&&[2,5].includes(system))$('filter').innerHTML=['Все линии',...(system===2?['Подача','Обратка']:['Фреон','Дренаж'])].map((s,i)=>btn(s,edit?'':'filter='+(i-1)+';render()',filter===i-1?'active':'')).join('')
 $('plus').hidden=!!edit||mode!==0;$('fit').hidden=mode!==0
 let a='',o=obj(),ns=visible(),sum=m(ns.reduce((s,n)=>s+len3(n.r),0))
 if(mode===1)a=row(...walls.map((w,i)=>btn(w[0],'wallIndex='+i+';sel=null;render()',wallIndex===i?'active fill':'fill')))+row(head('Стена '+walls[wallIndex][0],'Высоты от чистого пола, мм'),btn('Выбрать прибор','navigate(1)'))
 else if(mode===2)a=row(head('Объёмный вид',ns.length+' линий · '+sum),btn('↶','angle-=.35;draw()'),btn('↷','angle+=.35;draw()'),btn('Рентген','xray=!xray;render()',xray?'active':''))
 else if(mode===3)a=nodeCard()
 else if(edit)return
 else if(system===3)a=row(head('Тёплый пол',db.floor.on?ns.length+' конт. · '+sum+' без подводов':'Задай шаг и зоны обхода'),btn('Раскладка','floorForm()','gold'))
 else if(system===1&&o&&canDrain(o))a=row(head(title(o),'Сток · '+o.drain.slope+' мм/м'),btn('Профиль','profile(obj())','gold'),btn('Правка','drainForm(obj())'))
 else if(o&&system!==6&&group(o)!==system)a=row(head(title(o),'Прибор другой системы'),btn('Открыть','jump('+o.id+')'))
 else if(o&&[0,2].includes(group(o)))a=$('card').innerHTML+'<small>'+o.ports.map((p,i)=>portName(o,i)+' · '+(p.on?'выход '+(slot(o,i)+1):'отключено')).join('　')+'</small>'
 else if(!o)a=row(head(systems[system],ns.length+' линий · '+sum),btn(system===6?'Сети':'Настроить','settingsForSystem()'),btn(system===3?'Контур':'＋ Прибор','add()','gold'))
 if(a)$('card').innerHTML=a
}
function jump(id,g){sel=id;system=g??group(obj());filter=-1;mode=0;focus=null;opt.body=opt.water=true;closeSheet();fit()}
function navigate(i){
 if(edit)return msg('Заверши трассу')
 if(i===0)return selectSystem(system)
 if(i===1)return modal('Приборы',btn('＋ Добавить','add()','item gold')+db.items.map(o=>btn(head(title(o),systems[group(o)]+' · '+walls[o.w]),'jump('+o.id+')','item')).join(''))
 if(i===3)return checkUI()
 let ns=networks()
 if(i===2)return modal('Трассы',ns.map(n=>btn(head(n.name,systems[n.g]+' · '+m(len3(n.r))),n.g===3?'floorForm()':n.g===1?'profile(db.items.find(x=>x.id==='+n.o.id+'))':'sel='+n.o.id+';begin('+n.i+')','item')).join('')||'<p>Нет подключений</p>')
 let sums={}
 for(let n of ns){let k=systems[n.g]+' · Ø'+n.p.dia;sums[k]=(sums[k]||0)+len3(n.r)}
 modal('Метраж',btn('Соединения и фитинги ›','fittings()','item gold')+Object.entries(sums).map(([k,l])=>'<div class="item">'+head(k)+m(l)+'</div>').join('')+'<p>По осям, включая вертикали. Без запаса и подводов пола. Для кондиционера указана длина пары. Расчёт предварительный.</p>')
}
function settingsForSystem(){
 if(system===3)return floorForm()
 if(system===6)return navigate(2)
 if([0,2].includes(system))return showMode(3)
 sourceForm()
}
function sourceForm(){
 let g=system,p=g===1?db.stack:g===4?db.duct:db.ac
 modal(['','Стояк','','','Вентшахта','Наружный блок'][g],'<form onsubmit="saveSource();return false"><div class="grid">'+field('sx','От левой стены, мм',p.x,0,db.W)+field('sy','От верхней стены, мм',p.y,0,db.H)+field('sz','Высота оси, мм',p.z,-1000,4000)+(g===1?field('sd','Пол до плиты, мм',p.depth,0,1000):g===5?field('drx','Слив слева, мм',db.condensate.x,0,db.W)+field('dry','Слив сверху, мм',db.condensate.y,0,db.H)+field('drz','Слив по высоте, мм',db.condensate.z,-1000,4000):'')+'</div><p>Координаты точки подключения. Ноль по высоте — чистый пол.</p><button class="gold">Применить</button></form>')
}
function saveSource(){let p=system===1?db.stack:system===4?db.duct:db.ac;apply(()=>{Object.assign(p,{x:val('sx'),y:val('sy'),z:val('sz')});if(system===1)p.depth=val('sd');if(system===5)db.condensate={x:val('drx'),y:val('dry'),z:val('drz')}})}
function drainForm(o){
 let d=o.drain
 modal('Сток · '+title(o),'<form onsubmit="saveDrain('+o.id+');return false"><label class="item"><input id="connected" type="checkbox" style="width:auto" '+(d.on?'checked':'')+'>Подключено к стояку</label><div class="grid">'+field('slope','Уклон, мм/м',d.slope,-200,300)+field('outlet','Ось выпуска, мм',d.z,-1000,3000)+field('dd','Диаметр, мм',d.dia,10,300)+'</div><p>Если расчётная отметка выше выпуска, на профиле появится предупреждение.</p><button class="gold">Применить</button></form>')
}
function saveDrain(id){let o=db.items.find(q=>q.id===id);apply(()=>o.drain={on:$('connected').checked,slope:val('slope'),z:val('outlet'),dia:val('dd')});if(o.drain.on)profile(o)}
function profile(o){
 let {run,z}=sewer(o),s=db.stack,d=o.drain
 let hi=Math.max(z,s.z,d.z,0)+150,lo=Math.min(-s.depth,s.z,z,d.z)-100,Y=h=>45+290*(hi-h)/(hi-lo)
 let a=rect(30,Y(0),640,Y(-s.depth)-Y(0),'#584639')+path('M30 '+Y(0)+'h640','#cab395',2)+path('M30 '+Y(-s.depth)+'h640','#b59d89',5)
 a+=pipe('M78 '+Y(s.z)+'L610 '+Y(z)+'V'+Y(d.z),z>d.z||d.slope<=0?'#ff785f':'#a6ce90',12)
 a+=txt(93,20,'Стояк','#fff0d9',21)+txt(570,20,'Выпуск','#fff0d9',21)+txt(95,Y(s.z)-28,s.z+' мм','#fff',21)+txt(512,Y(z)-25,Math.round(z)+' мм','#fff',21)+txt(325,365,m(run)+' · '+d.slope+' мм/м','#f3c793',24)
 modal('Профиль стока','<p>'+title(o)+' · Ø'+d.dia+' мм</p><svg viewBox="0 0 700 390">'+a+'</svg>'+head('До прибора '+m(run),'Плита −'+s.depth+' мм · выпуск '+d.z+' мм')+'<p class="warn">'+(d.slope<=0?'Нет положительного уклона. ':'')+(z>d.z?'Выпуск ниже расчётной оси на '+Math.ceil(z-d.z)+' мм. ':'')+(Math.min(z,s.z)-d.dia/2< -s.depth?'Труба заходит в плиту. ':'')+(!d.on?'Линия отключена. ':'')+'</p>'+row(btn('Уклон и выпуск','drainForm(db.items.find(x=>x.id==='+o.id+'))','gold'),btn('На план','jump('+o.id+',1)')))
}
function floorForm(){
 let f=db.floor
 modal('Тёплый пол','<form onsubmit="saveFloor();return false"><div class="grid">'+field('step','Шаг, мм',f.step,75,600)+field('gap','Отступ, мм',f.gap,50,1000)+field('lim','Предел контура, м',f.limit,12,250)+'<label>Змейка<select id="axis"><option value="2" '+(f.axis===2?'selected':'')+'>Авто</option><option value="0" '+(f.axis===0?'selected':'')+'>Поперёк</option><option value="1" '+(f.axis===1?'selected':'')+'>Вдоль</option></select></label></div>'+row('<button class="gold fill">Разложить</button>','<button type="button" onclick="apply(()=>db.floor.on=false)">Отключить</button>')+'</form><p>Сантехника и шкаф исключаются автоматически. Длина контура без подводов.</p>'+btn('＋ Исключить прямоугольник','areaForm()')+f.areas.map(([x,y,u,v],i)=>btn((u-x)+' × '+(v-y)+' мм　·　Убрать','apply(()=>db.floor.areas.splice('+i+',1));floorForm()','item')).join('')+coils().map((r,i)=>'<div class="item">Контур '+(i+1)+'　'+m(len3(r))+'</div>').join(''))
}
function saveFloor(){apply(()=>{system=3;mode=0;sel=null;filter=-1;Object.assign(db.floor,{on:true,step:val('step'),gap:val('gap'),limit:val('lim'),axis:val('axis')})});if(!coils().length)msg('Для заданного шага нет места')}
function areaForm(){modal('Зона без труб','<form onsubmit="saveArea();return false"><div class="grid">'+field('ax','Слева, мм',500,0,db.W)+field('ay','Сверху, мм',700,0,db.H)+field('aw','Ширина, мм',400,1,db.W)+field('ah','Глубина, мм',400,1,db.H)+'</div><button class="gold">Исключить</button></form>')}
function saveArea(){let x=val('ax'),y=val('ay'),u=x+val('aw'),v=y+val('ah');if(u>db.W||v>db.H)return msg('За пределами комнаты');apply(()=>db.floor.areas.push([x,y,u,v]));floorForm()}
function usedPorts(g,i){return db.items.filter(o=>group(o)===g&&o.ports[i]?.on).sort((a,b)=>slot(a,i)-slot(b,i))}
function cabinetSize(c){return [Math.max(350,160+55*c.n,130+83*c.parts.length),c.parts.length?750:540,210]}
function nodeCard(){
 if(![0,2].includes(system))return row(head(systems[system],'Точки подключения'),btn('Настроить','settingsForSystem()','gold'))
 let c=cab(system)
 return row(head(system===2?'Гребёнка отопления':'Коллекторный шкаф',c.width+' × '+c.height+' × '+c.depth+' мм'),btn('Выходы','assignments()'),btn('Состав','cabForm()','gold'))
}
function cabForm(){
 let c=cab(system)
 modal('Компоновка','<form onsubmit="saveCab();return false"><div class="grid">'+field('cw','Ширина, мм',c.width,300,2200)+field('ch','Высота, мм',c.height,400,2400)+field('cd','Глубина, мм',c.depth,100,650)+field('cn','Выходов на ряд',c.n,1,32)+field('cz','Ось нижнего ряда, мм',c.z,0,2400)+'</div><b>Вводные элементы</b><div class="grid">'+sections.map((s,i)=>'<label class="row"><input type="checkbox" style="width:20px" id="part'+i+'" '+(c.parts.includes(i)?'checked':'')+'>'+s+'</label>').join('')+'</div><p>Состав применяется к обоим рядам. Авто подбирает габариты по условным размерам элементов.</p>'+row('<button class="gold fill">Сохранить</button>','<button type="button" onclick="saveCab(true)">Авто</button>')+'</form>')
}
function saveCab(auto=false){
 let c={width:val('cw'),height:val('ch'),depth:val('cd'),n:val('cn'),z:val('cz'),parts:sections.flatMap((s,i)=>$('part'+i).checked?[i]:[]),manual:!auto}
 let need=Math.max(1,...[0,1].flatMap(i=>usedPorts(system,i).map(o=>slot(o,i)+1)))
 if(auto){c.n=need;[c.width,c.height,c.depth]=cabinetSize(c);c.z=cab(system).z}
 if(c.n<need)return msg('Требуется выходов на ряд: '+need)
 let [w,h,d]=cabinetSize(c)
 if(c.width<w||c.height<h||c.depth<d)return msg('Для макета нужно '+w+' × '+h+' × '+d+' мм')
 apply(()=>db.cabs[system/2]=c)
}
function assignments(){
 let c=cab(system)
 modal('Выходы', [0,1].map(i=>'<p>'+([names,['Подача','Обратка']][system/2][i])+'</p>'+usedPorts(system,i).map(o=>'<div class="item">'+btn(title(o),'jump('+o.id+')','fill')+'<select style="width:100px" onchange="swapSlot('+o.id+','+i+',Number(this.value))">'+Array.from({length:c.n},(_,j)=>'<option value="'+j+'" '+(j===slot(o,i)?'selected':'')+'>№ '+(j+1)+'</option>').join('')+'</select></div>').join('')).join('')+'<p>При выборе занятого выхода приборы меняются местами.</p>')
}
function swapSlot(id,i,to){let o=db.items.find(x=>x.id===id),other=usedPorts(group(o),i).find(x=>slot(x,i)===to);apply(()=>{if(other)other.ports[i].slot=slot(o,i);o.ports[i].slot=to});assignments()}
function cabinetView(){
 if(![0,2].includes(system)){drawSource();return}
 let c=cab(system),w=Math.max(640,150+c.n*75),h=795
 v.setAttribute('viewBox','-25 -45 '+(w+50)+' '+(h+95))
 let a=defs+grad('metal',['#615d58','#ebe3d8','#9e9894','#5f5954'])+rect(0,0,w,h,'url(#metal)',22)+rect(17,17,w-34,h-34,'#272420',14,'#5e554a')
 for(let j=40;j<w-20;j+=35)a+=path('M'+j+' 30V760','#2f2c29',3)
 for(let i of [1,0]){
 let y=i?300:535,col=palette[system][i],used=usedPorts(system,i)
 a+=txt(86,y-55,system===0?names[i]:i?'Обратка':'Подача',col,21)
 a+=rect(40,y-19,w-80,38,'url(#brass)',6)+rect(54,y-27,32,54,'url(#metal)',6)+rect(44,y-45,54,18,col,6)
 for(let j=0;j<c.n;j++){
 let x=135+(w-210)*(j+.5)/c.n,o=used.find(o=>slot(o,i)===j),chosen=o&&o===obj()
 a+='<g '+(o?'onclick="sel='+o.id+';render()"':'')+'>'
 if(o)a+=pipe('M'+x+' '+(y+48)+'v55l'+(i?28:-12)+' 32V771',col,16)
 a+=rect(x-17,y+14,34,65,'url(#brass)',5)+circle(x,y+47,15,o?col:'#5e544c','#d6bc8d',3)+rect(x-5,y+31,10,31,'url(#metal)',3)+txt(x,y-48,j+1,'#eed8bf',20)
 if(chosen)a+=rect(x-26,y-80,52,170,'none',17,'#ffcc91',4)
 a+='</g>'
 }
 let dx=(w-125)/Math.max(c.parts.length,1)
 if(c.parts.length)a+=path('M52 '+(i?84:177)+'H'+(w-55)+'V'+(y-38)+'H'+(w-40)+'V'+y,'#b99058',16)
 c.parts.forEach((k,j)=>{
 let x=60+(j+.5)*dx,y0=i?84:177
 a+=rect(x-27,y0-20,54,40,'url(#brass)',6)
 if(k===2||k===4)a+=circle(x,y0,28,'#f1e4ce','#888079',5)+path('M'+x+' '+y0+'l-12 -15','#413327',4)+circle(x,y0,4,col)
 else if(k===1)a+=rect(x-12,y0,24,39,'url(#metal)',3)
 else a+=rect(x-18,y0-33,36,25,k===0?col:'#877869',5)
 a+=txt(x,y0+48,sections[k],'#e9d8bd',15)
 })
 }
 a+=txt(w/2,-22,c.width+' × '+c.height+' мм · схема','#e6ccb1',22)+txt(w/2,h+28,obj()?title(obj()):'Выберите выход на гребёнке','#ffcd99',23)
 v.innerHTML=a
}
function drawSource(){
 let ns=visible(),h=Math.max(430,ns.length*86+150)
 v.setAttribute('viewBox','0 0 620 '+h)
 let a=defs+rect(15,20,590,77,'#41362c',16)+txt(310,60,({1:'Стояк',3:'Пол · без подводов',4:'Воздуховоды',5:'Наружный блок',6:'Обзор сетей'})[system],'#ffdaaf',26)
 ns.forEach((n,j)=>{let y=152+86*j;a+=path('M55 97V'+y+'H122',n.c,8)+rect(122,y-33,470,67,'#322b25',12)+txt(355,y,n.name+' · '+m(len3(n.r)),n.c,18)})
 v.innerHTML=a+(ns.length?'':txt(310,240,'Нет подключений','#d1c1ae',22))
}
function elevation(){
 let w=wallIndex,W=span(w),H=2700
 let a=defs+rect(0,0,W,H,'url(#tiles)',0,'#caaa88',12)+txt(W/2,-125,W+' мм','#ffe0bc',95)+path('M0 '+H+'H'+W,'#f1cca4',16)
 v.setAttribute('viewBox',[-260,-250,W+520,H+560].join(' '))
 let along=([x,y])=>[x,y,db.W-x,db.H-y][w]
 let gap=([x,y])=>[y,db.W-x,db.H-y,x][w]
 for(let o of db.items.filter(o=>o.w===w)){
 let h=[850,590,430,850,150,900,830,440,900,1400,800,1250,2550,2350,2400][o.t]
 let b=[160,0,0,0,0,150,0,0,700,600,170,690,2250,2130,2060][o.t]
 a+='<g onclick="sel='+o.id+';render()" opacity="'+(o===obj()?.85:.53)+'">'+rect(o.a-o.b/2,H-h,o.b,h-b,o.t===0?'url(#wood)':'url(#white)',40,o===obj()?'#ffd093':'#ddd4c6',13)
 if(o.t===0)a+=circle(o.a,H-1540,Math.min(o.b*.43,380),'#6b6660','#ffe3bd',20)+rect(o.a-o.b/2,H-920,o.b,100,'url(#white)',28)
 a+=txt(o.a,H-h-95,o.a+' мм','#fff2dd',75)+'</g>'
 }
 for(let n of visible()){
 if(n.g===3)continue
 for(let j=1;j<n.r.length;j++){
 let p=n.r[j-1],q=n.r[j]
 if(gap(p)>360||gap(q)>360)continue
 a+=pipe('M'+along(p)+' '+(H-p[2])+'L'+along(q)+' '+(H-q[2]),n.c,26)
 }
 if(n.o?.w!==w)continue
 let q=n.r.at(-1),x=along(q),y=H-q[2],side=n.i===1?-1:1
 a+=circle(x,y,40,n.c,'white',9)+path('M'+x+' '+y+'V'+H,n.c,6,'stroke-dasharray="18 18"')+rect(x+side*165-128,y-180,256,110,'#211b17',25)+txt(x+side*165,y-126,q[2],n.c,76)
 }
 v.innerHTML=a+txt(W/2,H+140,'Чистый пол  ±0,000','#e7c49c',80)
}
function spatial(){
 let {W,H}=db,C=Math.cos(angle),S=Math.sin(angle)
 let proj=([x,y,z])=>[(x-W/2)*C-(y-H/2)*S,((x-W/2)*S+(y-H/2)*C)*.53-z*.848]
 let corners=(x,y,b,d,z)=>[[x,y,z],[b,y,z],[b,d,z],[x,d,z]].map(proj)
 let upper=Math.max(1550,...db.items.map(o=>o.t>=12?o.ports[0].z+250:1450))
 let ns=visible(),ps=[...corners(0,0,W,H,0),...corners(0,0,W,H,upper),...ns.flatMap(n=>n.r.map(proj))]
 let X=ps.map(p=>p[0]),Y=ps.map(p=>p[1]),l=Math.min(...X)-140,t=Math.min(...Y)-130
 v.setAttribute('viewBox',[l,t,Math.max(...X)-l+140,Math.max(...Y)-t+140].join(' '))
 let poly=(p,f,s='#b09a80')=>'<polygon points="'+p.join(' ')+'" fill="'+f+'" stroke="'+s+'" stroke-width="5"/>'
 let a=defs+grad('glaze',['#fffaf2','#b3aca4','#ded7cc'])+grad('sides',['#786e66','#413b36'])+grad('panel',['#a1714c','#5b3821'])
 let base=corners(0,0,W,H,0),cap=corners(0,0,W,H,upper)
 for(let i=0;i<4;i++){
 let j=(i+1)%4
 if(base[i][0]>=base[j][0])continue
 a+=poly([base[i],base[j],cap[j],cap[i]],'url(#sides)')
 let len=span(i)
 for(let x=600;x<len;x+=600)a+=path('M'+proj([...point(i,x,0),0])+'L'+proj([...point(i,x,0),upper]),'#443931',5)
 for(let z=600;z<upper;z+=600)a+=path('M'+proj([...point(i,0,0),z])+'L'+proj([...point(i,len,0),z]),'#443931',5)
 }
 a+=poly(base,'#463f38')
 for(let x=0;x<W;x+=600)a+=path('M'+proj([x,0,0])+'L'+proj([x,H,0]),'#716456')
 for(let y=0;y<H;y+=600)a+=path('M'+proj([0,y,0])+'L'+proj([W,y,0]),'#716456')
 if([0,2,6].includes(system)){
 for(let i=0;i<2;i++){
 let z=cab(system).z+150*i
 a+=pipe('M'+proj([30,140,z])+'L'+proj([420,140,z]),'#d5a361',55)
 for(let j=0;j<4;j++)a+=circle(...proj([75+j*95,140,z]),21,palette[system===2?2:0][i],'#f4d0a6',6)
 }
 }
 let depth=o=>{let [x,y]=point(o.w,o.a,o.d/2);return proj([x,y,0])[1]}
 for(let o of [...db.items].sort((a,b)=>depth(a)-depth(b))){
 let {t,b,d}=o,at=(x,y,z)=>proj([...point(o.w,o.a+x,y),z])
 function ring(x,y,z,w,h,r){
 let out=[];r=Math.min(r,w/2,h/2)
 for(let k=0;k<4;k++)for(let j=0;j<=5;j++){
 let q=(k+j/5)*Math.PI/2
 out.push(at(x+([0,3].includes(k)?1:-1)*(w/2-r)+r*Math.cos(q),y+(k<2?1:-1)*(h/2-r)+r*Math.sin(q),z))
 }
 return out
 }
 function solid(x,y,z,w,h,height,r,wood=false){
 let u=ring(x,y,z,w,h,r),v=ring(x,y,z+height,w,h,r),s=''
 for(let i=0;i<u.length;i++){let j=(i+1)%u.length
 if(u[i][0]>u[j][0])s+=poly([u[i],u[j],v[j],v[i]],wood?'url(#panel)':'url(#glaze)','none')}
 return s+poly(v,wood?'url(#wood)':'#efe9df',wood?'#ba9168':'#fff9ee')
 }
 a+='<g opacity="'+(xray?.12:1)+'" onclick="sel='+o.id+';render()">'
 a+=poly(ring(0,d*.5,2,b+60,d+30,70),'#20191388','none')
 if(t===0||t===5){
 a+=solid(0,d/2,165,b,d,560,12,true)+solid(0,d*.55,725,b*.72,d*.72,110,66)
 a+=poly(ring(0,d*.55,838,b*.63,d*.58,55),'url(#well)')+circle(...at(0,d*.45,840),16,'#3b342e')
 a+=pipe('M'+at(0,55,728)+'L'+at(0,55,992)+'L'+at(0,d*.4,992),'#4d4a47',26)
 }else if(t===1||t===4){
 let h=t===1?580:110
 a+=solid(0,d/2,0,b,d,h,65)+poly(ring(0,d/2,h+2,b-105,d-110,235),'url(#well)')+circle(...at(-b*.3,d/2,h+4),23,'#756c60')
 }else if(t===2||t===7){
 a+=solid(0,95,0,b,190,760,25)+solid(0,d*.6,85,b*.91,d*.79,330,180)+solid(0,d*.6,415,b*.95,d*.8,30,170)
 }else{
 let h=t>=12?230:t===10?600:820,z=t>=12?o.ports[0].z-110:t===10?135:t===11?620:0
 a+=solid(0,d/2,z,b,d,h,22)
 if(t>=10)for(let k=-b/2+32;k<b/2;k+=42)a+=path('M'+at(k,d,z+30)+'L'+at(k,d,z+h-30),'#82766a',12)
 }
 a+='</g>'
 }
 for(let n of ns){
 let p=n.r.map(proj),w=Math.max(26,n.p.dia)
 a+='<g opacity="'+(obj()&&obj()!==n.o?.21:1)+'">'+pipe('M'+p.join('L'),n.c,w)+circle(...p.at(-1),w*.95,n.c,'white',7)+'</g>'
 }
 v.innerHTML=a
}
// Closest points on two finite segments, including vertical and sloping runs.
function proximity(a,b,c,d){
 const sub=(p,q)=>p.map((x,i)=>x-q[i]),dot=(p,q)=>p.reduce((s,x,i)=>s+x*q[i],0)
 let u=sub(b,a),v=sub(d,c),w=sub(a,c),A=dot(u,u),B=dot(u,v),C=dot(v,v),D=dot(u,w),E=dot(v,w),k=A*C-B*B
 let s=k>1e-6?clamp((B*E-C*D)/k,0,1):0,t=C?clamp((B*s+E)/C,0,1):0
 s=A?clamp((B*t-D)/A,0,1):0
 let p=a.map((x,i)=>x+s*u[i]),q=c.map((x,i)=>x+t*v[i])
 return [Math.hypot(...sub(p,q)),p]
}
function issues(){
 let out=[],ns=networks()
 for(let n of ns){
 if(n.g===5&&n.i===1&&n.p.z<=db.condensate.z)out.push(['Слив выше прибора',n.name,n.r.at(-1)])
 if(n.g===1){
 let d=sewer(n.o),s=db.stack
 if(n.p.z<d.z||n.p.slope<=0)out.push(['Проверь уклон и высоту выпуска',n.name,n.r.at(-1)])
 if(Math.min(s.z,d.z)-n.p.dia/2< -s.depth)out.push(['Сток пересекает плиту',n.name,n.r[0]])
 }
 if([0,2].includes(n.g)&&slot(n.o,n.i)>=cab(n.g).n)out.push(['Нет выхода на гребёнке',n.name,n.r[0]])
 }
 for(let i=0;i<ns.length;i++)for(let j=0;j<i;j++){
 let a=ns[i],b=ns[j]
 if(a.g===3&&b.g===3)continue
 outer:for(let u=1;u<a.r.length;u++)for(let v=1;v<b.r.length;v++){
 let [d,p]=proximity(a.r[u-1],a.r[u],b.r[v-1],b.r[v])
 if(d>=(a.p.dia+b.p.dia)/2)continue
 if(a.g===b.g&&a.i===b.i&&p[0]<=430&&p[1]<=330)continue
 if(a.g===1&&b.g===1&&dist(p,a.r[0])<100)continue
 out.push(['Пересечение · '+Math.round(p[2])+' мм',a.name+' / '+b.name,p]);break outer
 }
 }
 return out
}
function checkUI(){
 let list=issues()
 modal('Проверка · '+list.length,'<p>Предварительно по осям и диаметрам. Общие участки могут потребовать тройник. Проверка не учитывает изоляцию и монтажные нормы.</p>'+list.map(([a,b,p])=>btn(head(a,b),'locate('+JSON.stringify(p)+')','item warn')).join('')+(list.length?'':'<p>По этим критериям совпадений нет.</p>'))
}
function locate(p){selectSystem(6);focus=p;cam={k:1.55,x:(p[0]-db.W/2)*.75,y:(p[1]-db.H/2)*.75};render()}
// Connection takeoff from the actual bends. A bend may be formed or fitted.
function bends(n){
 let r=n.r.filter((p,j)=>!j||len3([p,n.r[j-1]])>.001)
 return r.filter((q,j)=>{
 if(!j||j===r.length-1)return false
 let a=r[j-1],b=r[j+1]
 let cosine=q.reduce((d,x,i)=>d+(x-a[i])*(b[i]-x),0)/(len3([a,q])*len3([q,b]))
 return Math.abs(cosine)<.999
 })
}
function fittings(){
 let parts={},rows=''
 for(let n of networks().filter(n=>[0,2].includes(n.g))){
 let p=n.p,k=' Ø'+p.dia+' мм',count=bends(n).length
 function inc(t,v){parts[t+k]=(parts[t+k]||0)+v}
 inc('К коллектору',1);inc(p.end||'Водорозетка',1)
 if(p.elbows)inc('Угольник',count)
 rows+=btn(head(n.name,(p.end||'Водорозетка')+' · '+count+(p.elbows?' угольн.':' изгиб.')),'jointForm('+n.o.id+','+n.i+')','item')
 }
 modal('Соединения',Object.entries(parts).map(([k,v])=>'<div class="item">'+head(k)+v+' шт.</div>').join('')+'<p>Вода и отопление. Коснись линии, чтобы выбрать оконечное соединение и способ поворота.</p>'+rows)
}
function jointForm(id,i){
 let o=db.items.find(o=>o.id===id),p=o.ports[i]
 modal(title(o),'<p>'+portName(o,i)+' · Ø'+p.dia+' мм</p><label>На приборе<select id="end">'+['Водорозетка','Муфта','Переходник','Угловой кран'].map(t=>'<option '+(p.end===t?'selected':'')+'>'+t+'</option>').join('')+'</select></label><p>Повороты</p><select id="elbows"><option value="0">Изгиб трубы</option><option value="1" '+(p.elbows?'selected':'')+'>Угольники</option></select><p></p>'+btn('Применить','saveJoint('+id+','+i+')','gold'))
}
function saveJoint(id,i){let p=db.items.find(o=>o.id===id).ports[i];apply(()=>{p.end=$('end').value;p.elbows=!!val('elbows')});fittings()}
