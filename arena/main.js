import * as THREE from "three";
import * as CANNON from "cannon-es";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";

const $=s=>document.querySelector(s);
const canvas=$("#game-canvas");
const report=message=>window.showGameError?.(message);
const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
const lerp=(a,b,t)=>a+(b-a)*t;
const V=(x=0,y=0,z=0)=>new THREE.Vector3(x,y,z);
const C=(x=0,y=0,z=0)=>new CANNON.Vec3(x,y,z);

const FIXED=1/60, HALF=50, R=.55;
let started=false, paused=false, last=0, elapsed=0, tags=0;
let shield=100, charge=100, cooldown=0, audio=null;
const keys=Object.create(null);
const input={x:0,y:0,yaw:0,pitch:0,jump:false,dash:false};
const bots=[], covers=[], particles=[], rings=[], beacons=[];
const scene=new THREE.Scene();
scene.background=new THREE.Color(0xcbd5e1);
scene.fog=new THREE.Fog(0xcbd5e1,40,115);

const camera=new THREE.PerspectiveCamera(75,innerWidth/innerHeight,.1,180);
camera.rotation.order="YXZ";

const renderer=new THREE.WebGLRenderer({canvas,antialias:Math.min(innerWidth,innerHeight)>650,powerPreference:"high-performance"});
renderer.setPixelRatio(Math.min(devicePixelRatio||1,1.5));
renderer.setSize(innerWidth,innerHeight);
renderer.outputColorSpace=THREE.SRGBColorSpace;
renderer.toneMapping=THREE.ACESFilmicToneMapping;
renderer.shadowMap.enabled=true;
renderer.shadowMap.type=THREE.PCFSoftShadowMap;
scene.add(camera);

const world=new CANNON.World({gravity:C(0,-24,0)});
world.broadphase=new CANNON.SAPBroadphase(world);
world.allowSleep=true;
world.solver.iterations=10;
world.solver.tolerance=.001;
const mat=new CANNON.Material("smooth");
world.defaultContactMaterial.friction=0;
world.defaultContactMaterial.restitution=0;
world.addContactMaterial(new CANNON.ContactMaterial(mat,mat,{friction:0,restitution:0,contactEquationStiffness:1e8,contactEquationRelaxation:3}));

const standard=(color,roughness=.7,metalness=.1)=>new THREE.MeshStandardMaterial({color,roughness,metalness});
const glow=(color,intensity=2)=>new THREE.MeshStandardMaterial({color,emissive:color,emissiveIntensity:intensity,roughness:.3,metalness:.2});

function staticBox(x,y,z,w,h,d,color=0x334155){
  const body=new CANNON.Body({mass:0,material:mat,shape:new CANNON.Box(C(w/2,h/2,d/2))});
  body.position.set(x,y,z);world.addBody(body);
  const mesh=new THREE.Mesh(new THREE.BoxGeometry(w,h,d),standard(color,.75,.12));
  mesh.position.set(x,y,z);mesh.castShadow=true;mesh.receiveShadow=true;scene.add(mesh);
  covers.push({mesh,body,position:V(x,y,z),size:V(w,h,d)});
  return {body,mesh};
}
function lighting(){
  scene.add(new THREE.HemisphereLight(0xeaf4ff,0x64748b,.7));
  scene.add(new THREE.AmbientLight(0xffffff,.2));
  const sunLight=new THREE.DirectionalLight(0xffffff,1.3);
  sunLight.position.set(50,75,-50);sunLight.castShadow=true;
  sunLight.shadow.mapSize.set(2048,2048);
  Object.assign(sunLight.shadow.camera,{left:-60,right:60,top:60,bottom:-60,near:1,far:180});
  sunLight.shadow.bias=-.00015;sunLight.shadow.normalBias=.025;
  scene.add(sunLight,sunLight.target);
  const sun=new THREE.Mesh(new THREE.SphereGeometry(3.4,24,16),new THREE.MeshBasicMaterial({color:0xfff7d6}));
  sun.position.set(50,75,-50);scene.add(sun);
}
function ground(){
  const floor=new THREE.Mesh(new THREE.PlaneGeometry(100,100),standard(0xeef2f6,.95));
  floor.rotation.x=-Math.PI/2;floor.position.y=-.04;floor.receiveShadow=true;scene.add(floor);
  const floorBody=new CANNON.Body({mass:0,material:mat,shape:new CANNON.Plane()});
  floorBody.quaternion.setFromEuler(-Math.PI/2,0,0);world.addBody(floorBody);
  const grid=new THREE.GridHelper(100,50,0x475569,0x94a3b8);
  grid.position.y=.012;grid.material.transparent=true;grid.material.opacity=.42;scene.add(grid);
}
function arena(){
  staticBox(0,6,-50,100,12,1.5);staticBox(0,6,50,100,12,1.5);
  staticBox(-50,6,0,1.5,12,100);staticBox(50,6,0,1.5,12,100);
  [
    [-15,-12,9,4.2,3],[15,-12,9,4.2,3],[-15,12,9,4.2,3],[15,12,9,4.2,3],
    [0,-22,12,3.5,3],[0,22,12,3.5,3],[-28,0,3,5,12],[28,0,3,5,12],[0,0,6,2.4,6]
  ].forEach(([x,z,w,h,d])=>staticBox(x,h/2,z,w,h,d));
}
function beacon(x,z){
  const g=new THREE.Group();
  const base=new THREE.Mesh(new THREE.CylinderGeometry(.65,.8,.25,20),standard(0x334155,.4,.4));
  base.position.y=.13;base.castShadow=true;g.add(base);
  const ring=new THREE.Mesh(new THREE.TorusGeometry(.78,.055,8,32),glow(0x67e8f9,2.5));
  ring.rotation.x=Math.PI/2;ring.position.y=.38;g.add(ring);
  const core=new THREE.Mesh(new THREE.SphereGeometry(.22,16,12),glow(0x67e8f9,3));
  core.position.y=.8;g.add(core);g.position.set(x,0,z);scene.add(g);beacons.push(g);
}
function createScanner(){
  const g=new THREE.Group();
  const chassis=new THREE.Mesh(new THREE.BoxGeometry(.19,.13,.4),standard(0x334155,.3,.75));
  chassis.position.set(.34,-.29,-.62);g.add(chassis);
  const top=new THREE.Mesh(new THREE.BoxGeometry(.13,.055,.2),standard(0x64748b,.35,.65));
  top.position.set(.34,-.205,-.64);g.add(top);
  const coil=new THREE.Mesh(new THREE.TorusGeometry(.07,.018,8,18),glow(0x67e8f9,3));
  coil.position.set(.34,-.29,-.43);g.add(coil);
  const lens=new THREE.Mesh(new THREE.SphereGeometry(.045,12,10),glow(0xf0abfc,2.5));
  lens.position.set(.34,-.29,-.39);g.add(lens);
  const grip=new THREE.Mesh(new THREE.BoxGeometry(.11,.2,.12),standard(0x1e293b,.55,.4));
  grip.position.set(.34,-.43,-.65);grip.rotation.x=-.25;g.add(grip);
  camera.add(g);return g;
}
const scanner=createScanner();

const playerBody=new CANNON.Body({mass:75,material:mat,shape:new CANNON.Sphere(R),linearDamping:.08,angularDamping:1});
playerBody.position.set(0,R+.08,35);playerBody.fixedRotation=true;playerBody.updateMassProperties();world.addBody(playerBody);

function fallbackCharacter(){
  const g=new THREE.Group(), armor=standard(0x1e293b,.4,.5), body=standard(0x475569,.7,.2);
  const add=(geo,matr,x,y,z)=>{const m=new THREE.Mesh(geo,matr);m.position.set(x,y,z);m.castShadow=true;m.receiveShadow=true;g.add(m);return m;};
  add(new THREE.CapsuleGeometry(.34,.65,4,8),body,0,1.25,0);
  add(new THREE.BoxGeometry(.52,.4,.16),armor,0,1.35,-.23);
  add(new THREE.SphereGeometry(.24,16,12),armor,0,2,0);
  add(new THREE.BoxGeometry(.28,.075,.12),glow(0x67e8f9,2),0,2.02,-.19);
  add(new THREE.CapsuleGeometry(.11,.48,3,7),body,-.48,1.35,0).rotation.z=-.16;
  add(new THREE.CapsuleGeometry(.11,.48,3,7),body,.48,1.35,0).rotation.z=.16;
  add(new THREE.CapsuleGeometry(.14,.5,3,7),armor,-.19,.45,0);
  add(new THREE.CapsuleGeometry(.14,.5,3,7),armor,.19,.45,0);
  return g;
}
function botBar(){
  const g=new THREE.Group();
  const bg=new THREE.Mesh(new THREE.PlaneGeometry(.9,.09),new THREE.MeshBasicMaterial({color:0x0f172a,transparent:true,opacity:.75,depthWrite:false}));
  const fill=new THREE.Mesh(new THREE.PlaneGeometry(.84,.045),new THREE.MeshBasicMaterial({color:0x67e8f9,depthWrite:false}));
  fill.position.z=.006;g.add(bg,fill);g.position.y=2.65;return {group:g,fill};
}
const loader=new GLTFLoader();
function loadModel(bot){
  loader.load("./assets/Soldier.glb",gltf=>{
    const model=gltf.scene;model.rotation.y=Math.PI;model.traverse(o=>{if(o.isMesh){o.castShadow=true;o.receiveShadow=true;if(o.material)o.material=o.material.clone();}});
    bot.character.remove(bot.fallback);bot.character.add(model);bot.model=model;
    if(gltf.animations?.length){
      bot.mixer=new THREE.AnimationMixer(model);
      const idle=gltf.animations.find(a=>/idle/i.test(a.name));
      const run=gltf.animations.find(a=>/run/i.test(a.name));
      if(idle){bot.idle=bot.mixer.clipAction(idle);bot.idle.play();}
      if(run){bot.run=bot.mixer.clipAction(run);bot.run.play();bot.run.setEffectiveWeight(0);}
    }
  },undefined,()=>{bot.model=null;});
}
function spawnBot(i,p){
  const root=new THREE.Group();scene.add(root);
  const character=new THREE.Group();root.add(character);
  const fallback=fallbackCharacter();fallback.rotation.y=Math.PI;character.add(fallback);
  const body=new CANNON.Body({mass:65,material:mat,shape:new CANNON.Sphere(.52),linearDamping:.18,angularDamping:1});
  body.position.set(p.x,.62,p.z);body.fixedRotation=true;body.updateMassProperties();world.addBody(body);
  const bar=botBar();root.add(bar.group);
  const bot={i,root,character,fallback,body,bar,state:"ROAM",stateTime:0,target:V(p.x,0,p.z),speed:0,bob:Math.random()*6,mixer:null,idle:null,run:null,tagged:false,respawn:0,cooldown:0,strafe:i%2?1:-1};
  bots.push(bot);loadModel(bot);return bot;
}
function spawnBots(){
  [[-30,-30],[30,-30],[-30,30],[30,30],[0,-38]].forEach((p,i)=>spawnBot(i,V(p[0],0,p[1])));
}
function nearestBeacon(bot){
  return beacons.reduce((best,b)=>{
    const d=bot.body.position.distanceTo(C(b.position.x,0,b.position.z));
    return !best||d<best.d?{b,d}:best;
  },null)?.b;
}
const rayResult=new CANNON.RaycastResult();
function blocked(from,to,ignore){
  rayResult.reset();
  world.raycastClosest(from,to,{skipBackfaces:true,collisionFilterMask:-1,collisionFilterGroup:1},rayResult);
  return rayResult.hasHit&&rayResult.body!==ignore;
}
function lineOfSight(bot){
  const a=C(bot.body.position.x,bot.body.position.y+.8,bot.body.position.z);
  const b=C(playerBody.position.x,playerBody.position.y+.4,playerBody.position.z);
  return !blocked(a,b,bot.body);
}
function obstacleAvoidance(bot,dir){
  if(dir.lengthSq()<.001)return V();
  dir=dir.clone().normalize();
  const right=V(dir.z,0,-dir.x),o=bot.body.position,from=C(o.x,o.y+.9,o.z),len=3.2;
  const ends=[
    C(o.x+dir.x*len,o.y+.9,o.z+dir.z*len),
    C(o.x+(dir.x-right.x*.65)*len,o.y+.9,o.z+(dir.z-right.z*.65)*len),
    C(o.x+(dir.x+right.x*.65)*len,o.y+.9,o.z+(dir.z+right.z*.65)*len)
  ];
  const avoid=V();
  if(blocked(from,ends[0],bot.body))avoid.addScaledVector(dir,-1.2);
  if(blocked(from,ends[1],bot.body))avoid.addScaledVector(right,1);
  if(blocked(from,ends[2],bot.body))avoid.addScaledVector(right,-1);
  for(const other of bots){if(other===bot||other.tagged)continue;const dx=o.x-other.body.position.x,dz=o.z-other.body.position.z,d2=dx*dx+dz*dz;if(d2>0&&d2<7.84){const inv=1/Math.sqrt(d2);avoid.x+=dx*inv;avoid.z+=dz*inv;}}
  return avoid;
}
function chooseRoam(bot){
  bot.target.set(THREE.MathUtils.randFloat(-38,38),0,THREE.MathUtils.randFloat(-38,38));
  bot.state="ROAM";bot.stateTime=0;
}
function evadeTarget(bot){
  const away=V(bot.body.position.x-playerBody.position.x,0,bot.body.position.z-playerBody.position.z);
  if(away.lengthSq()<.01)away.set(Math.random()-.5,0,Math.random()-.5);
  away.normalize();
  const side=V(-away.z,0,away.x).multiplyScalar(bot.strafe);
  bot.target.set(
    clamp(bot.body.position.x+away.x*9+side.x*7,-42,42),0,
    clamp(bot.body.position.z+away.z*9+side.z*7,-42,42)
  );
  bot.state="EVADE_TAG";bot.stateTime=0;
}
function updateBotState(bot,dt){
  if(bot.tagged){bot.respawn-=dt;if(bot.respawn<=0){const p=randomSpawn(18);bot.body.position.set(p.x,.62,p.z);bot.body.velocity.set(0,0,0);bot.root.position.copy(p);bot.tagged=false;bot.cooldown=2.5;chooseRoam(bot);}return;}
  bot.stateTime+=dt;bot.cooldown=Math.max(0,bot.cooldown-dt);
  const d=Math.hypot(playerBody.position.x-bot.body.position.x,playerBody.position.z-bot.body.position.z);
  if(d<10&&bot.cooldown<=0)evadeTarget(bot);
  if(bot.state==="ROAM"){
    if(Math.hypot(bot.target.x-bot.body.position.x,bot.target.z-bot.body.position.z)<3||bot.stateTime>7){
      const b=nearestBeacon(bot);if(b){bot.target.set(b.position.x,0,b.position.z);bot.state="SEEK_BEACON";bot.stateTime=0;}else chooseRoam(bot);
    }
  }else if(bot.state==="SEEK_BEACON"){
    if(Math.hypot(bot.target.x-bot.body.position.x,bot.target.z-bot.body.position.z)<3.2){bot.state="HOLD_POSITION";bot.stateTime=0;}
    if(bot.stateTime>12)chooseRoam(bot);
  }else if(bot.state==="HOLD_POSITION"){
    if(bot.stateTime>3.5)chooseRoam(bot);
  }else if(bot.state==="EVADE_TAG"){
    if(Math.hypot(bot.target.x-bot.body.position.x,bot.target.z-bot.body.position.z)<2.5||bot.stateTime>3.5){bot.cooldown=2;chooseRoam(bot);}
  }
}
function updateBot(bot,dt){
  updateBotState(bot,dt);if(bot.tagged){bot.body.velocity.x*=.9;bot.body.velocity.z*=.9;return;}
  const moving=bot.state!=="HOLD_POSITION";
  const speed=bot.state==="SEEK_BEACON"||bot.state==="EVADE_TAG"?8.5:6.5;
  const dir=V(bot.target.x-bot.body.position.x,0,bot.target.z-bot.body.position.z);
  if(dir.lengthSq()>.01)dir.normalize();
  dir.add(obstacleAvoidance(bot,dir));
  if(dir.lengthSq()>.001)dir.normalize();
  const blend=Math.min(1,dt*5);
  bot.body.velocity.x=lerp(bot.body.velocity.x,moving?dir.x*speed:0,blend);
  bot.body.velocity.z=lerp(bot.body.velocity.z,moving?dir.z*speed:0,blend);
  bot.speed=Math.hypot(bot.body.velocity.x,bot.body.velocity.z);
  const facing=bot.speed>.15?V(bot.body.position.x+dir.x,0,bot.body.position.z+dir.z):V(playerBody.position.x,0,playerBody.position.z);
  bot.root.position.set(bot.body.position.x,bot.body.position.y-.62,bot.body.position.z);
  bot.root.lookAt(facing);
  bot.bob+=dt*Math.min(bot.speed*1.8,14);
  if(bot.mixer){bot.mixer.update(dt);if(bot.idle&&bot.run){const run=bot.speed>.5;bot.idle.setEffectiveWeight(run?0:1);bot.run.setEffectiveWeight(run?1:0);if(run)bot.run.timeScale=bot.speed/6.5;}}
  else bot.character.position.y=bot.speed>.5?Math.sin(bot.bob)*.025:0;
  bot.bar.group.quaternion.copy(camera.quaternion);
  bot.bar.fill.material.color.setHex(bot.state==="HOLD_POSITION"?0xa78bfa:bot.state==="EVADE_TAG"?0xfbbf24:0x67e8f9);
}
function randomSpawn(min=15){
  for(let i=0;i<40;i++){const p=V(THREE.MathUtils.randFloat(-39,39),0,THREE.MathUtils.randFloat(-39,39));if(Math.hypot(p.x-playerBody.position.x,p.z-playerBody.position.z)>=min)return p;}
  return V(35,0,-35);
}
function cameraForward(){return V(-Math.sin(input.yaw),0,-Math.cos(input.yaw)).normalize();}
function cameraRight(){return V(Math.cos(input.yaw),0,-Math.sin(input.yaw)).normalize();}
let grounded=false,bob=0,roll=0,dashCooldown=0;
function playerMove(dt){
  const kf=(keys.KeyW||keys.ArrowUp?1:0)-(keys.KeyS||keys.ArrowDown?1:0);
  const ks=(keys.KeyD||keys.ArrowRight?1:0)-(keys.KeyA||keys.ArrowLeft?1:0);
  let f=kf-input.y,s=ks+input.x,n=Math.hypot(f,s);if(n>1){f/=n;s/=n;}
  const forward=cameraForward(),right=cameraRight(),dir=V().addScaledVector(forward,f).addScaledVector(right,s);
  if(dir.lengthSq()>.001)dir.normalize();
  const blend=Math.min(1,dt*(grounded?16:5));
  playerBody.velocity.x=lerp(playerBody.velocity.x,dir.x*8,blend);
  playerBody.velocity.z=lerp(playerBody.velocity.z,dir.z*8,blend);
  grounded=playerBody.position.y<=R+.14&&playerBody.velocity.y<=.5;
  if(input.jump){input.jump=false;if(grounded){playerBody.velocity.y=10.5;sound(220,620,.18);}}
  if(input.dash){input.dash=false;if(dashCooldown<=0){const d=dir.lengthSq()>.001?dir:forward;playerBody.velocity.x=d.x*16;playerBody.velocity.z=d.z*16;dashCooldown=1;sound(480,90,.23);}}
  dashCooldown=Math.max(0,dashCooldown-dt);
  const speed=Math.hypot(playerBody.velocity.x,playerBody.velocity.z);bob+=dt*Math.min(speed*1.8,15);
  roll=lerp(roll,clamp(-s*.055,-.06,.06),Math.min(1,dt*8));
  camera.position.set(playerBody.position.x,playerBody.position.y+.34+(grounded&&speed>.3?Math.sin(bob)*.035:0),playerBody.position.z);
  camera.rotation.set(input.pitch,input.yaw,roll,"YXZ");
  scanner.position.y=Math.sin(bob)*.012;scanner.rotation.z=-roll*.8;
}
function sound(start,end,duration){
  if(!audio)return;
  if(audio.state==="suspended")audio.resume().catch(()=>{});
  const o=audio.createOscillator(),g=audio.createGain(),t=audio.currentTime;
  o.type="sine";o.frequency.setValueAtTime(start,t);o.frequency.exponentialRampToValueAtTime(Math.max(1,end),t+duration);
  g.gain.setValueAtTime(.045,t);g.gain.exponentialRampToValueAtTime(.001,t+duration);
  o.connect(g);g.connect(audio.destination);o.start();o.stop(t+duration);
}
function particlesAt(p){
  const count=22,positions=new Float32Array(count*3),vel=[];
  for(let i=0;i<count;i++){positions[i*3]=p.x;positions[i*3+1]=p.y;positions[i*3+2]=p.z;vel.push(V((Math.random()-.5)*5,Math.random()*4,(Math.random()-.5)*5));}
  const geo=new THREE.BufferGeometry();geo.setAttribute("position",new THREE.BufferAttribute(positions,3));
  const points=new THREE.Points(geo,new THREE.PointsMaterial({color:0x67e8f9,size:.11,transparent:true,opacity:.95,depthWrite:false,blending:THREE.AdditiveBlending}));
  scene.add(points);particles.push({points,vel,age:0,life:.65});
}
function ringAt(p){
  const mesh=new THREE.Mesh(new THREE.TorusGeometry(.65,.045,8,32),glow(0x67e8f9,3));
  mesh.position.copy(p);mesh.position.y+=.9;scene.add(mesh);rings.push({mesh,age:0,life:.48});
}
function updateEffects(dt){
  for(let i=particles.length-1;i>=0;i--){const s=particles[i];s.age+=dt;const a=s.points.geometry.attributes.position;
    for(let j=0;j<s.vel.length;j++){const v=s.vel[j];v.y-=dt*5;a.array[j*3]+=v.x*dt;a.array[j*3+1]+=v.y*dt;a.array[j*3+2]+=v.z*dt;}
    a.needsUpdate=true;s.points.material.opacity=Math.max(0,1-s.age/s.life);
    if(s.age>=s.life){scene.remove(s.points);s.points.geometry.dispose();s.points.material.dispose();particles.splice(i,1);}
  }
  for(let i=rings.length-1;i>=0;i--){const r=rings[i];r.age+=dt;const t=r.age/r.life;r.mesh.scale.setScalar(1+t*2.2);r.mesh.material.opacity=1-t;r.mesh.material.transparent=true;
    if(r.age>=r.life){scene.remove(r.mesh);r.mesh.geometry.dispose();r.mesh.material.dispose();rings.splice(i,1);}
  }
}
let feedback=0,flash=0;
function feedbackText(text,hit){$("#tag-feedback").textContent=text;$("#tag-feedback").classList.add("visible");$("#crosshair").classList.toggle("hit",hit);$("#crosshair").classList.toggle("miss",!hit);feedback=.8;flash=.22;}
function tagPulse(){
  if(!started||paused)return;
  if(cooldown>0||charge<25){feedbackText("PULSE RECHARGING",false);return;}
  cooldown=.85;charge-=25;sound(720,240,.2);
  camera.updateMatrixWorld();const origin=camera.position.clone(),direction=V(0,0,-1).applyQuaternion(camera.quaternion).normalize();
  let best=null,bestD=23;
  for(const bot of bots){if(bot.tagged||bot.cooldown>0)continue;
    const target=V(bot.root.position.x,bot.root.position.y+1.2,bot.root.position.z);
    const delta=target.clone().sub(origin),dist=delta.length();if(dist>bestD)continue;
    const alignment=delta.normalize().dot(direction);if(alignment<.975)continue;
    const from=C(origin.x,origin.y,origin.z),to=C(target.x,target.y,target.z);
    if(blocked(from,to,bot.body))continue;
    best=bot;bestD=dist;
  }
  if(best){best.tagged=true;best.respawn=2.2;best.body.velocity.set(0,0,0);tags++;$("#tag-count").textContent=String(tags).padStart(2,"0");
    const p=V(best.root.position.x,best.root.position.y,best.root.position.z);particlesAt(p);ringAt(p);feedbackText("ENERGY TAG CONFIRMED",true);$("#status-message").textContent="SIGNAL TAGGED";
  }else{feedbackText("NO SIGNAL LOCK",false);$("#status-message").textContent="SEARCH FOR A SIGNAL";}
}
function recharge(){charge=Math.min(100,charge+35);sound(400,900,.2);$("#status-message").textContent="PULSE SYSTEM RECHARGED";}
function updateHud(dt){
  cooldown=Math.max(0,cooldown-dt);charge=Math.min(100,charge+15*dt);
  $("#shield-fill").style.width=shield+"%";$("#shield-text").textContent=Math.round(shield)+"%";
  $("#charge-fill").style.width=charge+"%";$("#charge-text").textContent=charge>=99?"READY":Math.round(charge)+"%";
  if(feedback>0){feedback-=dt;if(feedback<=0)$("#tag-feedback").classList.remove("visible");}
  if(flash>0){flash-=dt;if(flash<=0)$("#crosshair").classList.remove("hit","miss");}
}
function update(dt){
  elapsed+=dt;playerMove(dt);
  for(const b of bots)updateBot(b,dt);
  world.step(FIXED,dt,3);
  for(const b of bots){if(!b.tagged)b.root.position.set(b.body.position.x,b.body.position.y-.62,b.body.position.z);}
  updateEffects(dt);updateHud(dt);
  beacons.forEach((b,i)=>{b.rotation.y+=dt*.25;b.children[2].position.y=.8+Math.sin(elapsed*2+i)*.08;});
}
function animate(now){
  if(!started||paused)return;requestAnimationFrame(animate);
  const dt=Math.min((now-last)/1000,.05);last=now;
  try{update(dt);renderer.render(scene,camera);}catch(e){report(e.stack||e);paused=true;}
}
function start(){
  if(started)return;started=true;audio=new (window.AudioContext||window.webkitAudioContext)();
  if(audio.state==="suspended")audio.resume().catch(()=>{});
  $("#start-screen").style.display="none";$("#status-message").textContent="FIND THE ROAMING SIGNALS";
  last=performance.now();animate(last);
}
$("#start-button").addEventListener("click",start);
function button(id,fn){$(id).addEventListener("pointerdown",e=>{e.preventDefault();fn();});}
button("#primary-tag",tagPulse);button("#secondary-tag",tagPulse);
button("#jump-button",()=>input.jump=true);button("#dash-button",()=>input.dash=true);button("#reload-button",recharge);

window.addEventListener("keydown",e=>{keys[e.code]=true;if(["Space","ArrowUp","ArrowDown"].includes(e.code))e.preventDefault();if(e.code==="Space")input.jump=true;if(e.code==="ShiftLeft"||e.code==="ShiftRight")input.dash=true;if(e.code==="KeyE")tagPulse();if(e.code==="KeyR")recharge();});
window.addEventListener("keyup",e=>keys[e.code]=false);
window.addEventListener("blur",()=>Object.keys(keys).forEach(k=>keys[k]=false));

let joyId=null;
const joy=$("#joystick-zone"),knob=$("#joystick-knob");
function moveJoy(x,y){const r=joy.getBoundingClientRect(),cx=r.left+r.width/2,cy=r.top+r.height/2;let dx=x-cx,dy=y-cy;const max=r.width*.34,d=Math.hypot(dx,dy);if(d>max){dx*=max/d;dy*=max/d;}input.x=dx/max;input.y=dy/max;knob.style.transform="translate("+dx+"px,"+dy+"px)";}
function resetJoy(){joyId=null;input.x=0;input.y=0;knob.style.transform="translate(0,0)";}
joy.addEventListener("pointerdown",e=>{e.preventDefault();joyId=e.pointerId;joy.setPointerCapture(e.pointerId);moveJoy(e.clientX,e.clientY);});
joy.addEventListener("pointermove",e=>{if(e.pointerId===joyId)moveJoy(e.clientX,e.clientY);});
joy.addEventListener("pointerup",e=>{if(e.pointerId===joyId)resetJoy();});joy.addEventListener("pointercancel",resetJoy);

let lookId=null,lastX=0,lastY=0;
const look=$("#look-zone");
look.addEventListener("pointerdown",e=>{e.preventDefault();lookId=e.pointerId;lastX=e.clientX;lastY=e.clientY;look.setPointerCapture(e.pointerId);});
look.addEventListener("pointermove",e=>{if(e.pointerId!==lookId)return;const dx=e.clientX-lastX,dy=e.clientY-lastY;lastX=e.clientX;lastY=e.clientY;input.yaw-=dx*.004;input.pitch=clamp(input.pitch-dy*.004,-1.35,1.35);});
look.addEventListener("pointerup",e=>{if(e.pointerId===lookId)lookId=null;});look.addEventListener("pointercancel",()=>lookId=null);
canvas.addEventListener("click",()=>{if(started&&matchMedia("(pointer:fine)").matches&&canvas.requestPointerLock)canvas.requestPointerLock();});
document.addEventListener("mousemove",e=>{if(document.pointerLockElement===canvas){input.yaw-=e.movementX*.0022;input.pitch=clamp(input.pitch-e.movementY*.0022,-1.35,1.35);}});

function resize(){camera.aspect=innerWidth/innerHeight;camera.updateProjectionMatrix();renderer.setPixelRatio(Math.min(devicePixelRatio||1,1.5));renderer.setSize(innerWidth,innerHeight);}
window.addEventListener("resize",resize);window.addEventListener("orientationchange",()=>setTimeout(resize,150));

try{
  lighting();ground();arena();
  beacon(-35,-32);beacon(35,-32);beacon(-35,32);beacon(35,32);
  spawnBots();
  camera.position.set(playerBody.position.x,playerBody.position.y+.34,playerBody.position.z);
  renderer.render(scene,camera);
}catch(e){report(e.stack||e);}
