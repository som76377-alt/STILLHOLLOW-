import "@babylonjs/loaders/glTF";
import {
  Engine, Scene, Camera, Vector3, Color3, Color4, HemisphericLight, DirectionalLight,
  ArcRotateCamera, MeshBuilder, StandardMaterial, TransformNode, Mesh,
  VertexData, Quaternion, Scalar, Animation, SceneLoader, DynamicTexture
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

// Fixed 2.5D isometric view: orthographic projection removes perspective
// distortion and keeps the diamond-shaped world visually consistent.
const camera = new ArcRotateCamera("isometric-follow-camera", -Math.PI / 4, Math.acos(1 / Math.sqrt(3)), 30, new Vector3(0, 1.1, 0), scene);
camera.mode = Camera.ORTHOGRAPHIC_CAMERA;
camera.lowerRadiusLimit = 24;
camera.upperRadiusLimit = 42;
camera.lowerBetaLimit = Math.acos(1 / Math.sqrt(3));
camera.upperBetaLimit = Math.acos(1 / Math.sqrt(3));
const isoViewHeight = 20;
function sizeIsometricView() {
  const aspect = engine.getRenderWidth() / Math.max(1, engine.getRenderHeight());
  camera.orthoTop = isoViewHeight / 2;
  camera.orthoBottom = -isoViewHeight / 2;
  camera.orthoLeft = -isoViewHeight * aspect / 2;
  camera.orthoRight = isoViewHeight * aspect / 2;
}
sizeIsometricView();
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

function makePhysicsForge() {
  // A small, fully modelled 3D landmark. The orthographic isometric camera
  // and depth buffer provide real occlusion as the player walks around it.
  const x=8, z=-7, y=terrainHeight(x,z);
  const root=new TransformNode("physics-forge",scene);
  root.position.set(x,y,z);
  root.parent=world;
  const stone=mat("forge-stone","#77796b");
  const stoneLight=mat("forge-stone-light","#a5a18a");
  const timber=mat("forge-timber","#65452f");
  const timberLight=mat("forge-timber-light","#98704a");
  const roof=mat("forge-roof","#46534b");
  const iron=mat("forge-iron","#343d3b");
  const ember=mat("forge-ember","#f18a38");
  ember.emissiveColor=new Color3(.95,.22,.035);
  const dark=mat("forge-opening","#211f1b");
  const shadow=mat("forge-shadow","#293b2a");
  shadow.alpha=.28;
  function box(name,w,h,d,px,py,pz,material,rz=0,ry=0) {
    const m=MeshBuilder.CreateBox(name,{width:w,height:h,depth:d},scene);
    m.parent=root; m.position.set(px,py,pz); m.rotation.set(0,ry,rz);
    m.material=material; m.isPickable=false; return m;
  }
  function cylinder(name,diameter,height,px,py,pz,material,segments=8) {
    const m=MeshBuilder.CreateCylinder(name,{diameter,height,tessellation:segments},scene);
    m.parent=root; m.position.set(px,py,pz); m.material=material; m.isPickable=false; return m;
  }
  const shade=MeshBuilder.CreateCylinder("forge-ground-shadow",{diameter:8.5,height:.025,tessellation:24},scene);
  shade.parent=root; shade.position.y=.035; shade.scaling.z=.78; shade.material=shadow; shade.isPickable=false;
  box("forge-foundation",6.5,.42,5.8,0,.24,0,stone);
  box("forge-main-hall",5.45,2.8,4.65,0,1.82,0,stoneLight);
  // Corner posts and horizontal timber framing give the walls a readable silhouette.
  for(const px of [-2.48,2.48]) {
    for(const pz of [-2.08,2.08]) box("forge-corner-post",.22,2.95,.22,px,1.85,pz,timber);
  }
  box("forge-front-beam",5.25,.2,.2,0,3.05,-2.16,timber);
  box("forge-side-beam",.2,.2,4.35,2.62,3.05,0,timber);
  // Two roof planes meet at a ridge, rather than a flat box roof.
  box("forge-roof-left",3.55,.32,5.45,-1.35,3.83,0,roof,.58);
  box("forge-roof-right",3.55,.32,5.45,1.35,3.83,0,roof,-.58);
  cylinder("forge-ridge-cap",.24,5.55,0,4.72,0,timberLight,6).rotation.x=Math.PI/2;
  // Door, lintel, forge opening and glowing furnace mouth.
  box("forge-door",1.18,2.18,.16,0,1.42,-2.39,timber);
  box("forge-door-inset",.86,1.82,.045,0,1.4,-2.49,dark);
  cylinder("forge-door-handle",.12,.08,.36,1.35,-2.54,iron,8).rotation.x=Math.PI/2;
  box("furnace-mouth",1.35,1.42,.16,2.73,1.18,-.8,iron,0,Math.PI/2);
  box("furnace-glow",.9,.98,.08,2.84,1.16,-.8,ember,0,Math.PI/2);
  box("furnace-dark-core",.56,.7,.035,2.9,1.13,-.8,dark,0,Math.PI/2);
  // Chimney stack and iron bands.
  box("forge-chimney",.88,2.15,.88,-1.7,4.65,.95,stone);
  box("forge-chimney-cap",1.12,.22,1.12,-1.7,5.78,.95,iron);
  for(const yy of [4.1,5.1]) box("chimney-iron-band",.96,.09,.96,-1.7,yy,.95,iron);
  // Small high windows and a hanging sign make the building identifiable.
  for(const px of [-1.65,1.65]) {
    box("forge-window-frame",.76,.82,.12,px,2.42,-2.39,timber);
    box("forge-window-glass",.48,.56,.045,px,2.42,-2.47,ember);
    box("forge-window-cross",.07,.62,.06,px,2.42,-2.51,iron);
    box("forge-window-crossbar",.55,.07,.06,px,2.42,-2.52,iron);
  }
  box("forge-sign-board",2.7,.58,.14,0,3.45,-2.43,timber);
  const signTex=new DynamicTexture("physics-forge-sign",{width:512,height:128},scene,false);
  const ctx=signTex.getContext();
  ctx.fillStyle="#2c241b"; ctx.fillRect(0,0,512,128);
  ctx.strokeStyle="#d6b77d"; ctx.lineWidth=8; ctx.strokeRect(8,8,496,112);
  ctx.fillStyle="#f1dfb8"; ctx.font="bold 48px Georgia"; ctx.textAlign="center";
  ctx.fillText("PHYSICS FORGE",256,82); signTex.update();
  const signMat=new StandardMaterial("physics-forge-sign-material",scene);
  signMat.diffuseTexture=signTex; signMat.emissiveColor=new Color3(.22,.17,.1); signMat.backFaceCulling=false;
  const sign=MeshBuilder.CreatePlane("physics-forge-sign-text",{width:2.48,height:.48},scene);
  sign.parent=root; sign.position.set(0,3.45,-2.515); sign.rotation.y=Math.PI;
  sign.material=signMat; sign.isPickable=false;
  // A visible anvil outside gives the forge a readable purpose at a glance.
  box("anvil-foot",.62,.24,.7,3.72,.38,-1.8,iron);
  box("anvil-body",.9,.42,.62,3.72,.7,-1.8,iron);
  box("anvil-horn",.56,.18,.28,4.38,.82,-1.8,iron,0,0);
  return root;
}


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
  makePhysicsForge();
  // Render a playable fallback immediately; network/asset loading is non-blocking.
  makeFallbackPlayer();
  updateChunks();
  const hint=document.getElementById("hint");
  if(window.matchMedia("(pointer:coarse)").matches) hint.textContent="DRAG THE JOYSTICK TO WANDER";
  document.getElementById("loading").classList.add("done");
  engine.runRenderLoop(()=>{
    const dt=Math.min(engine.getDeltaTime()/1000,.04); clock.t+=dt;
    const axis=inputAxis();
    // Joystick directions are screen-relative; rotate them into the isometric
    // world's two ground axes so up/right feel natural on the diamond grid.
    const desiredX=(axis.x-axis.z)*Math.SQRT1_2*player.speed;
    const desiredZ=(axis.x+axis.z)*Math.SQRT1_2*player.speed;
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
    camera.alpha=Scalar.Lerp(camera.alpha,-Math.PI/4+Math.sin(clock.t*.08)*.012,1-Math.exp(-.4*dt));
    updateChunks();
    for(const g of grassInstances){if(g.isDisposed())continue;const meta=g.metadata;if(meta)g.rotation.z=Math.sin(clock.t*1.25+meta.wind)*meta.lean;}
    for(const c of clouds){c.position.x+=c.metadata.drift*dt;if(c.position.x>90)c.position.x=-90;}
    scene.render();
  });
  loadAssets();
}
let toastTimer;
function toast(message){const el=document.getElementById("toast");el.textContent=message;el.classList.add("show");clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.classList.remove("show"),950);}
window.addEventListener("resize",()=>{engine.resize();sizeIsometricView();});
start();
