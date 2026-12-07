import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { clone } from 'three/addons/utils/SkeletonUtils.js';

const $ = (selector) => document.querySelector(selector);
const statusEl = $('#status');
const scoreEl = $('#score');
const shieldEl = $('#shield');
const shieldFill = $('#shield-fill');
const showError = (message) => {
  if (window.showGameError) window.showGameError(message);
  else console.error(message);
};

try {
  const SKY = 0xcbd5e1;
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(SKY);
  scene.fog = new THREE.Fog(SKY, 42, 135);

  const camera = new THREE.PerspectiveCamera(76, innerWidth / innerHeight, 0.1, 220);
  camera.rotation.order = 'YXZ';

  const renderer = new THREE.WebGLRenderer({
    antialias: Math.min(innerWidth, innerHeight) > 700,
    alpha: false,
    powerPreference: 'high-performance'
  });
  renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 1.5));
  renderer.setSize(innerWidth, innerHeight);
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  renderer.domElement.setAttribute('aria-label', 'STILLHOLLOW 3D arena');
  $('#game').prepend(renderer.domElement);

  scene.add(new THREE.HemisphereLight(0xffffff, 0x718096, 0.7));

  const sunlight = new THREE.DirectionalLight(0xffffff, 1.3);
  sunlight.position.set(50, 75, -50);
  sunlight.castShadow = true;
  sunlight.shadow.mapSize.set(2048, 2048);
  sunlight.shadow.camera.left = -60;
  sunlight.shadow.camera.right = 60;
  sunlight.shadow.camera.top = 60;
  sunlight.shadow.camera.bottom = -60;
  sunlight.shadow.camera.near = 1;
  sunlight.shadow.camera.far = 220;
  sunlight.shadow.bias = -0.00018;
  sunlight.shadow.normalBias = 0.025;
  sunlight.target.position.set(0, 0, 0);
  scene.add(sunlight, sunlight.target);

  const sunDisc = new THREE.Mesh(
    new THREE.SphereGeometry(3.2, 24, 16),
    new THREE.MeshBasicMaterial({ color: 0xfff2c2, toneMapped: false })
  );
  sunDisc.position.set(50, 75, -50);
  scene.add(sunDisc);

  const floor = new THREE.Mesh(
    new THREE.PlaneGeometry(100, 100),
    new THREE.MeshStandardMaterial({ color: 0xeef2f6, roughness: 0.94, metalness: 0.02 })
  );
  floor.rotation.x = -Math.PI / 2;
  floor.receiveShadow = true;
  floor.castShadow = true;
  scene.add(floor);

  const grid = new THREE.GridHelper(100, 50, 0x475569, 0x94a3b8);
  grid.position.y = 0.012;
  grid.castShadow = true;
  grid.receiveShadow = true;
  scene.add(grid);

  const cover = [];
  const coverMeshes = [];
  const coverMaterial = new THREE.MeshStandardMaterial({ color: 0x334155, roughness: 0.82, metalness: 0.12 });
  const trimMaterial = new THREE.MeshStandardMaterial({ color: 0x64748b, roughness: 0.55, metalness: 0.35 });

  function addCover(x, z, width, height, depth) {
    const block = new THREE.Mesh(new THREE.BoxGeometry(width, height, depth), coverMaterial);
    block.position.set(x, height / 2, z);
    block.castShadow = true;
    block.receiveShadow = true;
    scene.add(block);
    block.updateMatrixWorld(true);
    cover.push({ mesh: block, box: new THREE.Box3().setFromObject(block), x, z, width, height, depth });

    const topTrim = new THREE.Mesh(new THREE.BoxGeometry(width + 0.04, 0.08, depth + 0.04), trimMaterial);
    topTrim.position.set(x, height + 0.035, z);
    topTrim.castShadow = true;
    topTrim.receiveShadow = true;
    scene.add(topTrim);
    coverMeshes.push(block);
  }

  const coverLayout = [
    [-18,-16,8,3.2,2.2],[-5,-20,3,2.6,7],[12,-17,7,4,2.5],[28,-12,3,3,8],
    [-30,4,3,3.8,9],[-16,9,8,2.8,2.5],[-2,7,3,4.2,8],[14,8,9,3.1,2.4],
    [30,13,3,3.6,9],[-23,29,8,2.7,2.5],[-5,30,3,3.4,8],[17,29,8,4,2.5]
  ];
  for (const item of coverLayout) addCover(...item);

  // Four solid perimeter walls close the 100 x 100 playable area.
  const boundaryWalls = [];
  const wallMaterial = new THREE.MeshStandardMaterial({ color: 0x64748b, roughness: 0.72, metalness: 0.28 });
  const wallTrimMaterial = new THREE.MeshStandardMaterial({ color: 0x263746, roughness: 0.55, metalness: 0.45 });
  function addWall(x, z, width, depth) {
    const wall = new THREE.Mesh(new THREE.BoxGeometry(width, 12, depth), wallMaterial);
    wall.position.set(x, 6, z);
    wall.castShadow = true;
    wall.receiveShadow = true;
    scene.add(wall);
    wall.updateMatrixWorld(true);
    boundaryWalls.push({ mesh: wall, box: new THREE.Box3().setFromObject(wall) });

    const trim = new THREE.Mesh(new THREE.BoxGeometry(width, 0.22, depth + 0.03), wallTrimMaterial);
    trim.position.set(x, 10.9, z);
    trim.castShadow = true;
    trim.receiveShadow = true;
    scene.add(trim);
  }
  addWall(0, -50, 100, 1.2);
  addWall(0, 50, 100, 1.2);
  addWall(-50, 0, 1.2, 100);
  addWall(50, 0, 1.2, 100);

  const player = { x: 0, z: 0, y: 1.7, yaw: 0, pitch: 0, vy: 0, score: 0, shield: 100, dashUntil: 0, dashTime: 0 };
  camera.position.set(player.x, player.y, player.z);

  const weapon = new THREE.Group();
  camera.add(weapon);
  weapon.position.set(0.38, -0.38, -0.62);
  weapon.rotation.set(-0.08, -0.12, 0);
  const weaponDark = new THREE.MeshStandardMaterial({ color: 0x172431, metalness: 0.55, roughness: 0.35 });
  const weaponSteel = new THREE.MeshStandardMaterial({ color: 0x718096, metalness: 0.65, roughness: 0.3 });
  const energyAccent = new THREE.MeshStandardMaterial({ color: 0x43dfff, emissive: 0x0d7a9b, emissiveIntensity: 1.8 });
  function weaponPart(geometry, material, position, rotation) {
    const mesh = new THREE.Mesh(geometry, material);
    mesh.position.set(...position);
    if (rotation) mesh.rotation.set(...rotation);
    mesh.castShadow = true;
    mesh.receiveShadow = true;
    weapon.add(mesh);
    return mesh;
  }
  weaponPart(new THREE.BoxGeometry(0.18,0.2,0.62), weaponDark, [0,0,0]);
  weaponPart(new THREE.BoxGeometry(0.13,0.12,0.34), weaponSteel, [0,0.12,-0.25]);
  weaponPart(new THREE.CylinderGeometry(0.045,0.055,0.36,12), weaponDark, [0,0.03,-0.48], [Math.PI/2,0,0]);
  weaponPart(new THREE.BoxGeometry(0.21,0.06,0.18), weaponSteel, [0,-0.11,0.16]);
  weaponPart(new THREE.BoxGeometry(0.06,0.08,0.3), energyAccent, [0,0.11,-0.2]);

  const bots = [];
  const botMaterial = new THREE.MeshStandardMaterial({ color: 0x8aa6b8, roughness: 0.72, metalness: 0.08 });
  const botAccent = new THREE.MeshStandardMaterial({ color: 0x38bdf8, emissive: 0x075985, emissiveIntensity: 0.7 });
  let modelTemplate = null;
  let modelAnimations = [];

  function makeFallbackSoldier() {
    const root = new THREE.Group();
    const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.34, 0.65, 4, 8), botMaterial);
    body.position.y = 1.02;
    body.castShadow = true;
    body.receiveShadow = true;
    root.add(body);
    const head = new THREE.Mesh(new THREE.SphereGeometry(0.23, 12, 10), botMaterial);
    head.position.y = 1.75;
    head.castShadow = true;
    head.receiveShadow = true;
    root.add(head);
    const visor = new THREE.Mesh(new THREE.BoxGeometry(0.32,0.1,0.08), botAccent);
    visor.position.set(0,1.78,-0.19);
    visor.castShadow = true;
    root.add(visor);
    for (const side of [-1,1]) {
      const arm = new THREE.Mesh(new THREE.CapsuleGeometry(0.11,0.48,3,7), botMaterial);
      arm.position.set(side*0.43,1.12,0);
      arm.rotation.z = side*0.12;
      arm.castShadow = true;
      arm.receiveShadow = true;
      root.add(arm);
      const leg = new THREE.Mesh(new THREE.CapsuleGeometry(0.13,0.48,3,7), botMaterial);
      leg.position.set(side*0.17,0.38,0);
      leg.castShadow = true;
      leg.receiveShadow = true;
      root.add(leg);
    }
    return root;
  }

  function addBot(i) {
    const bot = {
      x: (i % 3 - 1) * 22 + (Math.random() - 0.5) * 7,
      z: (Math.floor(i / 3) - 0.5) * 34 + (Math.random() - 0.5) * 7,
      alive: true,
      respawn: 0,
      targetX: (Math.random() - 0.5) * 68,
      targetZ: (Math.random() - 0.5) * 68,
      phase: Math.random() * Math.PI * 2,
      root: null,
      mixer: null
    };
    bot.root = makeFallbackSoldier();
    bot.root.position.set(bot.x, 0, bot.z);
    scene.add(bot.root);
    bots.push(bot);
    if (modelTemplate) replaceWithModel(bot);
    return bot;
  }

  function replaceWithModel(bot) {
    if (!modelTemplate || !bot.alive) return;
    const previous = bot.root;
    const model = clone(modelTemplate);
    model.scale.setScalar(1);
    model.traverse((object) => {
      if (object.isMesh) {
        object.castShadow = true;
        object.receiveShadow = true;
        if (object.material) {
          object.material = object.material.clone();
          if (object.material.color) object.material.color.set(0x8aa6b8);
        }
      }
    });
    model.position.set(bot.x, 0, bot.z);
    scene.add(model);
    if (previous) scene.remove(previous);
    bot.root = model;
    if (modelAnimations.length) {
      bot.mixer = new THREE.AnimationMixer(model);
      const idle = modelAnimations.find((clip) => /idle/i.test(clip.name));
      const walk = modelAnimations.find((clip) => /walk|run/i.test(clip.name));
      const action = walk || idle;
      if (action) bot.mixer.clipAction(action).play();
    }
  }

  for (let i = 0; i < 6; i++) addBot(i);

  // Loading is optional: fallback characters are already visible before the request starts.
  const loader = new GLTFLoader();
  try {
    loader.load(
      'https://threejs.org/examples/models/gltf/Soldier.glb',
      (gltf) => {
        try {
          modelTemplate = gltf.scene;
          modelAnimations = gltf.animations || [];
          for (const bot of bots) replaceWithModel(bot);
          statusEl.textContent = 'ARENA READY';
        } catch (error) {
          console.error('Soldier model setup failed:', error);
          statusEl.textContent = 'ARENA READY · FALLBACK CHARACTERS';
        }
      },
      undefined,
      (error) => {
        console.warn('Soldier.glb unavailable; using fallback characters.', error);
        statusEl.textContent = 'ARENA READY · FALLBACK CHARACTERS';
      }
    );
  } catch (error) {
    console.warn('Soldier.glb request could not start:', error);
    statusEl.textContent = 'ARENA READY · FALLBACK CHARACTERS';
  }

  function collidesAt(x, z, radius = 0.42) {
    const playerBox = new THREE.Box3(
      new THREE.Vector3(x-radius, 0, z-radius),
      new THREE.Vector3(x+radius, 2, z+radius)
    );
    for (const boundary of boundaryWalls) if (playerBox.intersectsBox(boundary.box)) return true;
    for (const obstacle of cover) {
      if (obstacle.height < 1.5) continue;
      const expanded = obstacle.box.clone();
      expanded.min.x -= radius; expanded.max.x += radius;
      expanded.min.z -= radius; expanded.max.z += radius;
      if (playerBox.intersectsBox(expanded)) return true;
    }
    return false;
  }

  function moveWithCollision(entity, dx, dz, radius) {
    const nextX = entity.x + dx;
    if (!collidesAt(nextX, entity.z, radius)) entity.x = nextX;
    const nextZ = entity.z + dz;
    if (!collidesAt(entity.x, nextZ, radius)) entity.z = nextZ;
    entity.x = THREE.MathUtils.clamp(entity.x, -48.2, 48.2);
    entity.z = THREE.MathUtils.clamp(entity.z, -48.2, 48.2);
  }

  const raycaster = new THREE.Raycaster();
  let fireCooldown = 0;
  let recoil = 0;
  function fireTag() {
    if (fireCooldown > 0) return;
    fireCooldown = 0.24;
    recoil = 0.08;
    const direction = new THREE.Vector3(
      -Math.sin(player.yaw) * Math.cos(player.pitch),
      Math.sin(player.pitch),
      -Math.cos(player.yaw) * Math.cos(player.pitch)
    ).normalize();
    raycaster.set(camera.position.clone(), direction);
    raycaster.far = 75;
    const objects = bots.filter((bot) => bot.alive && bot.root);
    const hits = [];
    for (const bot of objects) {
      bot.root.updateMatrixWorld(true);
      const hit = raycaster.intersectObject(bot.root, true)[0];
      if (hit) hits.push({ bot, hit });
    }
    const coverHits = raycaster.intersectObjects(coverMeshes, false);
    hits.sort((a,b) => a.hit.distance - b.hit.distance);
    if (hits.length && (!coverHits.length || hits[0].hit.distance < coverHits[0].distance)) {
      const target = hits[0].bot;
      target.alive = false;
      target.respawn = 2.8;
      if (target.root) scene.remove(target.root);
      player.score += 1;
      scoreEl.textContent = String(player.score).padStart(2,'0');
      document.body.classList.add('hit');
      setTimeout(() => document.body.classList.remove('hit'), 180);
      statusEl.textContent = 'ENERGY TAG CONFIRMED';
    } else {
      statusEl.textContent = 'ENERGY TAG';
    }
  }

  function respawnBot(bot) {
    bot.x = (Math.random()-0.5)*70;
    bot.z = (Math.random()-0.5)*70;
    bot.targetX = (Math.random()-0.5)*70;
    bot.targetZ = (Math.random()-0.5)*70;
    bot.alive = true;
    bot.root = makeFallbackSoldier();
    bot.root.position.set(bot.x,0,bot.z);
    scene.add(bot.root);
    if (modelTemplate) replaceWithModel(bot);
  }

  function jump() {
    if (player.y <= 1.71) player.vy = 5.2;
  }
  function dash() {
    const now = performance.now();
    if (now < player.dashUntil) return;
    player.dashUntil = now + 900;
    player.dashTime = 0.16;
  }

  $('#fire').addEventListener('pointerdown', (event) => { event.preventDefault(); fireTag(); });
  $('#fire-left').addEventListener('pointerdown', (event) => { event.preventDefault(); fireTag(); });
  $('#jump').addEventListener('pointerdown', (event) => { event.preventDefault(); jump(); });
  $('#dash').addEventListener('pointerdown', (event) => { event.preventDefault(); dash(); });

  const keys = Object.create(null);
  addEventListener('keydown', (event) => {
    keys[event.code] = true;
    if (event.code === 'Space') { event.preventDefault(); jump(); }
    if (event.code === 'ShiftLeft' || event.code === 'ShiftRight') dash();
  });
  addEventListener('keyup', (event) => { keys[event.code] = false; });

  let pointerLocked = false;
  renderer.domElement.addEventListener('click', () => {
    if (matchMedia('(pointer:fine)').matches && renderer.domElement.requestPointerLock) renderer.domElement.requestPointerLock();
  });
  document.addEventListener('pointerlockchange', () => { pointerLocked = document.pointerLockElement === renderer.domElement; });
  document.addEventListener('mousemove', (event) => {
    if (!pointerLocked) return;
    player.yaw -= event.movementX * 0.0022;
    player.pitch = THREE.MathUtils.clamp(player.pitch - event.movementY * 0.0022, -1.15, 1.15);
  });

  const lookZone = $('#look-zone');
  let lookPointer = null;
  let lastLookX = 0, lastLookY = 0;
  lookZone.addEventListener('pointerdown', (event) => {
    lookPointer = event.pointerId;
    lastLookX = event.clientX; lastLookY = event.clientY;
    lookZone.setPointerCapture(event.pointerId);
  });
  lookZone.addEventListener('pointermove', (event) => {
    if (event.pointerId !== lookPointer) return;
    player.yaw -= (event.clientX-lastLookX)*0.0055;
    player.pitch = THREE.MathUtils.clamp(player.pitch-(event.clientY-lastLookY)*0.0045,-1.15,1.15);
    lastLookX = event.clientX; lastLookY = event.clientY;
  });
  for (const eventName of ['pointerup','pointercancel']) {
    lookZone.addEventListener(eventName, (event) => { if (event.pointerId === lookPointer) lookPointer = null; });
  }

  const moveZone = $('#move-zone');
  const stick = $('#stick');
  let movePointer = null;
  let joystick = { x: 0, y: 0 };
  let joystickCenter = { x: 0, y: 0 };
  function updateJoystick(event) {
    const dx = event.clientX - joystickCenter.x;
    const dy = event.clientY - joystickCenter.y;
    const length = Math.hypot(dx,dy);
    const scale = Math.min(1, 44/(length || 1));
    joystick.x = dx*scale/44;
    joystick.y = dy*scale/44;
    stick.style.transform = 'translate('+dx*scale+'px,'+dy*scale+'px)';
  }
  moveZone.addEventListener('pointerdown', (event) => {
    movePointer = event.pointerId;
    const rect = $('#joystick').getBoundingClientRect();
    joystickCenter = { x: rect.left+rect.width/2, y: rect.top+rect.height/2 };
    moveZone.setPointerCapture(event.pointerId);
    updateJoystick(event);
  });
  moveZone.addEventListener('pointermove', (event) => { if (event.pointerId === movePointer) updateJoystick(event); });
  function resetJoystick(event) {
    if (event.pointerId !== movePointer) return;
    movePointer = null;
    joystick = { x: 0, y: 0 };
    stick.style.transform = 'translate(0,0)';
  }
  for (const eventName of ['pointerup','pointercancel']) moveZone.addEventListener(eventName, resetJoystick);

  const clock = new THREE.Clock();
  function updatePlayer(delta) {
    let forward = (keys.KeyW || keys.ArrowUp ? 1 : 0) - (keys.KeyS || keys.ArrowDown ? 1 : 0) - joystick.y;
    let side = (keys.KeyD || keys.ArrowRight ? 1 : 0) - (keys.KeyA || keys.ArrowLeft ? 1 : 0) + joystick.x;
    const length = Math.hypot(forward,side);
    if (length > 1) { forward /= length; side /= length; }
    const speed = performance.now() < player.dashUntil ? 12 : 6.2;
    const forwardX = -Math.sin(player.yaw), forwardZ = -Math.cos(player.yaw);
    const rightX = Math.cos(player.yaw), rightZ = -Math.sin(player.yaw);
    moveWithCollision(player, (forwardX*forward+rightX*side)*speed*delta, (forwardZ*forward+rightZ*side)*speed*delta, 0.42);

    player.vy -= 13*delta;
    player.y += player.vy*delta;
    if (player.y < 1.7) { player.y = 1.7; player.vy = 0; }
    camera.position.set(player.x,player.y,player.z);
    camera.rotation.set(player.pitch,player.yaw,0,'YXZ');
    if (player.dashTime > 0) player.dashTime = Math.max(0,player.dashTime-delta);
    fireCooldown = Math.max(0,fireCooldown-delta);
    recoil = Math.max(0,recoil-delta*3);
    weapon.position.z = -0.62 + recoil*0.08;
  }

  function updateBots(delta, elapsed) {
    for (const bot of bots) {
      if (!bot.alive) {
        bot.respawn -= delta;
        if (bot.respawn <= 0) respawnBot(bot);
        continue;
      }
      let dx = bot.targetX-bot.x, dz = bot.targetZ-bot.z;
      if (Math.hypot(dx,dz) < 2.4 || collidesAt(bot.targetX,bot.targetZ,0.55)) {
        bot.targetX = THREE.MathUtils.clamp((Math.random()-0.5)*84,-45,45);
        bot.targetZ = THREE.MathUtils.clamp((Math.random()-0.5)*84,-45,45);
        dx = bot.targetX-bot.x; dz = bot.targetZ-bot.z;
      }
      const distance = Math.hypot(dx,dz) || 1;
      const speed = 2.0;
      moveWithCollision(bot,dx/distance*speed*delta,dz/distance*speed*delta,0.55);
      if (bot.root) {
        bot.root.position.set(bot.x,0,bot.z);
        bot.root.rotation.y = Math.atan2(dx,dz);
        if (bot.mixer) bot.mixer.update(delta);
        else bot.root.position.y = Math.abs(Math.sin(elapsed*5+bot.phase))*0.035;
      }
    }
  }

  function resize() {
    const width = Math.max(1,innerWidth);
    const height = Math.max(1,innerHeight);
    camera.aspect = width/height;
    camera.updateProjectionMatrix();
    renderer.setSize(width,height);
    renderer.setPixelRatio(Math.min(devicePixelRatio || 1,1.5));
  }
  addEventListener('resize',resize);
  addEventListener('orientationchange',()=>setTimeout(resize,120));

  statusEl.textContent = 'ARENA READY';
  let elapsed = 0;
  function animate() {
    requestAnimationFrame(animate);
    const delta = Math.min(clock.getDelta(),0.04);
    elapsed += delta;
    updatePlayer(delta);
    updateBots(delta,elapsed);
    renderer.render(scene,camera);
  }
  animate();
} catch (error) {
  console.error('Arena initialization failed:', error);
  showError(error && error.stack ? error.stack : error);
}
