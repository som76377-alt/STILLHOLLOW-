import "@babylonjs/loaders/glTF";
import {
  Engine, Scene, Vector3, Color3, Color4, HemisphericLight, DirectionalLight,
  ArcRotateCamera, MeshBuilder, StandardMaterial, TransformNode, Mesh,
  VertexData, Quaternion, Scalar, Animation, SceneLoader
} from "@babylonjs/core";
import "./style.css";

const canvas = document.getElementById("renderCanvas");
const engine = new Engine(canvas, true, { preserveDrawingBuffer: false, stencil: true, antialias: true, adaptToDeviceRatio: true });
engine.setHardwareScalingLevel(Math.min(1.35, Math.max(1, window.devicePixelRatio / 1.5)));
const scene = new Scene(engine);
scene.clearColor = new Color4(0.69, 0.82, 0.79, 1);
scene.fogMode = Scene.FOGMODE_EXP2;
scene.fogColor = new Color3(0.69, 0.82, 0.75);
scene.fogDensity = 0.0028;
scene.skipPointerMovePicking = true;

const camera = new ArcRotateCamera("follow-camera", -Math.PI / 2, 1.08, 12.5, new Vector3(0, 1.1, 0), scene);
camera.lowerRadiusLimit = 9.5;
camera.upperRadiusLimit = 15;
camera.lowerBetaLimit = 0.78;
camera.upperBetaLimit = 1.3;
camera.fov = 0.72;
camera.inputs.clear();
camera.attachControl(canvas, true);
camera.panningSensibility = 0;
camera.wheelPrecision = 80;
camera.inertia = 0.82;

const skyLight = new HemisphericLight("soft-sky", new Vector3(0.2, 1, 0.1), scene);
skyLight.intensity = 0.9;
skyLight.groundColor = new Color3(0.31, 0.39, 0.25);
const sun = new DirectionalLight("late-afternoon-sun", new Vector3(-0.45, -1, 0.3), scene);
sun.position = new Vector3(35, 55, -25);
sun.intensity = 1.35;

const mats = {};
function mat(name, color, roughness = 1) {
  const m = new StandardMaterial(name, scene);
  m.diffuseColor = Color3.FromHexString(color);
  m.specularColor = new Color3(0.035, 0.035, 0.035);
  m.roughness = roughness;
  mats[name] = m;
  return m;
}
mat("meadow", "#719c55");
mat("meadow-light", "#83aa61");
mat("soil", "#a0a06a");
mat("flower-white", "#f5edd4");
mat("flower-gold", "#f0c46e");
mat("flower-lilac", "#c8a9d5");
mat("stone", "#8b9a7c");
mat("bark", "#80634a");
mat("leaf", "#527c49");
mat("shadow", "#34543b");

const world = new TransformNode("world", scene);
const playerRoot = new TransformNode("player-root", scene);
playerRoot.position.set(0, 0, 0);
let playerVisual = null;
let playerAnimations = [];
let grassPrototype = null;
let grassInstances = [];
let decor = [];
const CHUNK = 42;
const RANGE = 1;
const chunks = new Map();
const clock = { t: 0 };
const player = { velocity: new Vector3(0,0,0), grounded: true, jumpLock: 0, facing: 0, speed: 5.4, bob: 0 };
const keys = new Set();
let touchVector = { x: 0, y: 0 };
let jumpQueued = false;
let lastChunkX = 99999, lastChunkZ = 99999;

function terrainHeight(x, z) {
  return Math.sin(x * 0.045) * 0.42 + Math.cos(z * 0.052) * 0.34 +
    Math.sin((x + z) * 0.024) * 0.25 + Math.cos((x - z) * 0.018) * 0.18;
}
function makeTerrain(cx, cz) {
  const key = cx + "," + cz;
  if (chunks.has(key)) return chunks.get(key);
  const size = CHUNK, steps = 18, positions = [], indices = [], normals = [], uvs = [];
  for (let iz=0; iz<=steps; iz++) for (let ix=0; ix<=steps; ix++) {
    const x = cx*size + (ix/steps)*size - size/2;
    const z = cz*size + (iz/steps)*size - size/2;
    positions.push(x, terrainHeight(x,z), z);
    uvs.push(ix/steps, iz/steps);
  }
  for (let iz=0; iz<steps; iz++) for (let ix=0; ix<steps; ix++) {
    const a=iz*(steps+1)+ix,b=a+1,c=a+steps+1,d=c+1;
    indices.push(a,c,b,b,c,d);
  }
  const vd = new VertexData();
  vd.positions=positions; vd.indices=indices; vd.uvs=uvs;
  VertexData.ComputeNormals(positions, indices, normals); vd.normals=normals;
  const ground = new Mesh("meadow-ground-"+key, scene);
  vd.applyToMesh(ground);
  ground.material = mats.meadow;
  ground.parent = world;
  ground.isPickable = false;
  const tile = { ground, grass: [], flowers: [], props: [], key };
  const seed = Math.abs(Math.imul(cx+97, 73856093) ^ Math.imul(cz+131,19349663));
  let state = seed || 1;
  const rand = () => { state = (state*1664525+1013904223)>>>0; return state/4294967296; };
  for (let i=0;i<118;i++) {
    const x=cx*size+(rand()-.5)*size, z=cz*size+(rand()-.5)*size;
    const y=terrainHeight(x,z);
    if (grassPrototype) {
      const g=grassPrototype.createInstance("grass-"+key+"-"+i);
      g.parent=world; g.position.set(x,y,z);
      const s=.58+rand()*.72; g.scaling.set(s,s,s);
      g.rotation.y=rand()*Math.PI*2;
      g.metadata={wind:rand()*6.28, lean:.035+rand()*.065, baseY:y};
      tile.grass.push(g); grassInstances.push(g);
    }
    if (rand()>.83) {
      const flower=MeshBuilder.CreateSphere("wildflower",{diameter:.105+rand()*.08,segments:5},scene);
      flower.parent=world; flower.position.set(x,y+.25+rand()*.12,z);
      flower.material=[mats["flower-white"],mats["flower-gold"],mats["flower-lilac"]][Math.floor(rand()*3)];
      const stem=MeshBuilder.CreateCylinder("stem",{height:.28,diameter:.025,tessellation:5},scene);
      stem.parent=world; stem.position.set(x,y+.13,z); stem.material=mats.leaf;
      tile.flowers.push(flower,stem); decor.push(flower,stem);
    }
    if (rand()>.986) {
      const rock=MeshBuilder.CreatePolyhedron("meadow-stone",{type:1,size:.25+rand()*.35},scene);
      rock.parent=world; rock.position.set(x,y+.12,z); rock.scaling.y=.55+rand()*.8; rock.material=mats.stone;
      tile.props.push(rock); decor.push(rock);
    }
  }
  chunks.set(key,tile);
  return tile;
}
function updateChunks() {
  const cx=Math.floor(playerRoot.position.x/CHUNK), cz=Math.floor(playerRoot.position.z/CHUNK);
  if (cx===lastChunkX && cz===lastChunkZ) return;
  lastChunkX=cx; lastChunkZ=cz;
  for(let z=cz-RANGE;z<=cz+RANGE;z++) for(let x=cx-RANGE;x<=cx+RANGE;x++) makeTerrain(x,z);
  for(const [key,tile] of chunks) {
    const [x,z]=key.split(",").map(Number);
    if(Math.abs(x-cx)>RANGE || Math.abs(z-cz)>RANGE) {
      tile.ground.dispose();
      for(const m of [...tile.grass,...tile.flowers,...tile.props]) { m.dispose(); }
      chunks.delete(key);
    }
  }
  document.getElementById("coords").textContent = "MEADOW · "+String(cx).padStart(3,"0")+", "+String(cz).padStart(3,"0");
}
function makeCloud(x,y,z,scale) {
  const root=new TransformNode("cloud",scene); root.position.set(x,y,z);
  for(let i=0;i<5;i++) {
    const p=MeshBuilder.CreateSphere("cloud-puff",{diameter:1,segments:8},scene);
    p.parent=root; p.position.set((i-2)*.65,Math.sin(i*2)*.12,0);
    p.scaling.set(1.15,.48,.72); p.material=cloudMat;
  }
  root.scaling.setAll(scale); root.metadata={drift:.12+scale*.025,phase:Math.random()*6.28,origin:x};
  return root;
}
const cloudMat=new StandardMaterial("cloud-soft",scene); cloudMat.diffuseColor=new Color3(.95,.96,.87); cloudMat.emissiveColor=new Color3(.2,.22,.18); cloudMat.alpha=.88;
const clouds=[];
for(let i=0;i<9;i++) clouds.push(makeCloud((Math.random()-.5)*150,15+Math.random()*12,(Math.random()-.5)*130,1.8+Math.random()*2.6));

function setupInput() {
  window.addEventListener("keydown",e=>{keys.add(e.code);if(["Space","ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(e.code))e.preventDefault();});
  window.addEventListener("keyup",e=>keys.delete(e.code));
  const zone=document.getElementById("stick-zone"), base=document.getElementById("stick-base"), knob=document.getElementById("stick-knob");
  let active=null, rect=null;
  const reset=()=>{active=null;touchVector={x:0,y:0};knob.style.transform="translate(-50%,-50%)";};
  zone.addEventListener("pointerdown",e=>{active=e.pointerId;zone.setPointerCapture(active);rect=base.getBoundingClientRect();move(e);});
  zone.addEventListener("pointermove",e=>{if(active===e.pointerId)move(e);});
  zone.addEventListener("pointerup",reset); zone.addEventListener("pointercancel",reset);
  function move(e){const cx=rect.left+rect.width/2,cy=rect.top+rect.height/2;let dx=e.clientX-cx,dy=e.clientY-cy;const len=Math.hypot(dx,dy),max=42;if(len>max){dx=dx/len*max;dy=dy/len*max;}touchVector={x:dx/max,y:dy/max};knob.style.transform=`translate(calc(-50% + ${dx}px),calc(-50% + ${dy}px))`;}
  const jump=document.getElementById("jump");
  jump.addEventListener("pointerdown",e=>{e.preventDefault();jumpQueued=true;jump.setPointerCapture(e.pointerId);});
}
function inputAxis() {
  let x=(keys.has("KeyD")||keys.has("ArrowRight")?1:0)-(keys.has("KeyA")||keys.has("ArrowLeft")?1:0)+touchVector.x;
  let z=(keys.has("KeyS")||keys.has("ArrowDown")?1:0)-(keys.has("KeyW")||keys.has("ArrowUp")?1:0)+touchVector.y;
  const l=Math.hypot(x,z); if(l>1){x/=l;z/=l;} return {x,z};
}

async function loadAssets() {
  // The game is already running while optional models load. A slow or unavailable
  // asset request must never hold the player on the startup screen.
  try {
    const char = await SceneLoader.ImportMeshAsync("", "./assets/kenney/", "character.glb", scene);
    for (const child of playerRoot.getChildren()) {
      if (child.name.startsWith("wanderer-")) child.dispose();
    }
    const root=char.meshes[0];
    root.name="kenney-adventurer";
    root.parent=playerRoot;
    root.scaling.setAll(.82);
    root.position.y=0;
    playerVisual=root;
    playerAnimations=char.animationGroups||[];
    playerAnimations.forEach(a=>a.start(true));
  } catch(err) {
    console.warn("Kenney character unavailable; keeping fallback character",err);
  }
  try {
    const grass = await SceneLoader.ImportMeshAsync("", "./assets/kenney/", "grass.glb", scene);
    grass.meshes.forEach(m=>{if(m instanceof Mesh && m.geometry && m.getTotalVertices()>0){if(!grassPrototype)grassPrototype=m;}});
    if(grassPrototype){
      grassPrototype.isVisible=false;
      grassPrototype.isPickable=false;
      grassPrototype.material=grassPrototype.material||mats.leaf;
      grassPrototype.parent=world;
      // Replace nearby chunks once so the newly loaded grass is instanced into them.
      for(const tile of chunks.values()) {
        tile.ground.dispose();
        for(const m of [...tile.grass,...tile.flowers,...tile.props]) m.dispose();
      }
      chunks.clear();
      grassInstances=[];
      lastChunkX=99999; lastChunkZ=99999;
      updateChunks();
    }
  } catch(err) {
    console.warn("Kenney grass unavailable; continuing with meadow ground and flowers",err);
  }
}
function makeFallbackPlayer() {
  const body=MeshBuilder.CreateCapsule("wanderer-body",{height:1.5,radius:.36},scene);
  body.material=mat("wanderer-cloth","#e5b96f");
  body.parent=playerRoot; body.position.y=.9;
  const head=MeshBuilder.CreateSphere("wanderer-head",{diameter:.56,segments:12},scene);
  head.material=mat("wanderer-face","#e9c7a2"); head.parent=playerRoot; head.position.y=1.75;
  playerVisual=playerRoot;
}

function start() {
  setupInput();
  // Render a playable fallback immediately; network/asset loading is non-blocking.
  makeFallbackPlayer();
  updateChunks();
  const hint=document.getElementById("hint");
  if(window.matchMedia("(pointer:coarse)").matches) hint.textContent="DRAG THE JOYSTICK TO WANDER";
  document.getElementById("loading").classList.add("done");
  engine.runRenderLoop(()=>{
    const dt=Math.min(engine.getDeltaTime()/1000,.04); clock.t+=dt;
    const axis=inputAxis();
    const desiredX=axis.x*player.speed, desiredZ=axis.z*player.speed;
    const accel=player.grounded?17:7;
    player.velocity.x=Scalar.Lerp(player.velocity.x,desiredX,1-Math.exp(-accel*dt));
    player.velocity.z=Scalar.Lerp(player.velocity.z,desiredZ,1-Math.exp(-accel*dt));
    if(Math.abs(axis.x)+Math.abs(axis.z)<.02){player.velocity.x*=Math.exp(-5.2*dt);player.velocity.z*=Math.exp(-5.2*dt);}
    if(jumpQueued && player.grounded && player.jumpLock<=0){player.velocity.y=7.2;player.grounded=false;player.jumpLock=.18;toast("A LITTLE HOP");}
    jumpQueued=false; player.jumpLock-=dt;
    player.velocity.y-=18.5*dt;
    playerRoot.position.x+=player.velocity.x*dt;
    playerRoot.position.z+=player.velocity.z*dt;
    const floor=terrainHeight(playerRoot.position.x,playerRoot.position.z);
    playerRoot.position.y+=player.velocity.y*dt;
    if(playerRoot.position.y<=floor){playerRoot.position.y=floor;player.velocity.y=0;player.grounded=true;}
    const moving=Math.hypot(player.velocity.x,player.velocity.z)>.25;
    if(moving){player.facing=Math.atan2(player.velocity.x,player.velocity.z);playerRoot.rotation.y=Scalar.Lerp(playerRoot.rotation.y,player.facing,1-Math.exp(-12*dt));}
    if(playerVisual && playerVisual!==playerRoot){
      player.bob+=dt*(moving?11:2.1);
      playerVisual.position.y=(moving?Math.abs(Math.sin(player.bob))*.045:Math.sin(player.bob)*.012);
    }
    camera.target=Vector3.Lerp(camera.target,new Vector3(playerRoot.position.x,playerRoot.position.y+1.05,playerRoot.position.z),1-Math.exp(-4.5*dt));
    camera.alpha=Scalar.Lerp(camera.alpha,-Math.PI/2+Math.sin(clock.t*.08)*.025,1-Math.exp(-.4*dt));
    updateChunks();
    for(const g of grassInstances){if(g.isDisposed())continue;const meta=g.metadata;if(meta)g.rotation.z=Math.sin(clock.t*1.25+meta.wind)*meta.lean;}
    for(const c of clouds){c.position.x+=c.metadata.drift*dt;if(c.position.x>90)c.position.x=-90;}
    scene.render();
  });
  loadAssets();
}
let toastTimer;
function toast(message){const el=document.getElementById("toast");el.textContent=message;el.classList.add("show");clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.classList.remove("show"),950);}
window.addEventListener("resize",()=>engine.resize());
start();
