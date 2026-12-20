// 3DBP 人物查看器（three.js）
// 思路照 3DViewerIDV：本地 gltf 模型 + 由宿主注入选人数据；角色摆位 / 归一化也沿用它的参数。
// 数据由宿主通过 WebView2.ExecuteScriptAsync 调 window.set3dbpPicks(json)。

import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

const canvas = document.getElementById('c');
const errBox = document.getElementById('err');
const namesBox = document.getElementById('names');

const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.05;

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(32, window.innerWidth / window.innerHeight, 0.1, 100);
camera.position.set(0, 2.9, 12.6);
camera.lookAt(0, 1.25, 1.0);

scene.add(new THREE.HemisphereLight(0xffffff, 0x3a3f55, 1.9));
const keyLight = new THREE.DirectionalLight(0xffffff, 2.4);
keyLight.position.set(3.5, 6.5, 5.5);
scene.add(keyLight);
const rimLight = new THREE.DirectionalLight(0x9db4ff, 1.5);
rimLight.position.set(-4.5, 3.5, -5);
scene.add(rimLight);

// 摆位：猎人在后排中间，四个求生者在前排（沿用 3DViewerIDV 的归一化思路）
const SLOT_POS = {
  hunter: [0, 0, -1.2],
  s0: [-3.25, 0, 1.9],
  s1: [-1.08, 0, 1.9],
  s2: [1.08, 0, 1.9],
  s3: [3.25, 0, 1.9],
};
// 各槽位归一化目标身高（米）
const SLOT_HEIGHT = { hunter: 3.0, s0: 2.4, s1: 2.4, s2: 2.4, s3: 2.4 };

const QUOTES = /^["'\u201c\u201d\u2018\u2019]+|["'\u201c\u201d\u2018\u2019]+$/g;
const cleanName = (n) => String(n || '').replace(QUOTES, '').trim();

const loader = new GLTFLoader();
const slots = {}; // key -> { name, group, mixer }
const tokens = {}; // 每个槽位独立的请求编号，后发请求作废先前同槽位请求

function removeSlot(key) {
  const s = slots[key];
  if (!s) return;
  scene.remove(s.group);
  if (s.mixer) s.mixer.stopAllAction();
  slots[key] = null;
}

function loadSlot(key, typeDir, rawName) {
  const name = cleanName(rawName);
  const cur = slots[key];
  if (cur && cur.name === name) return;
  removeSlot(key);
  if (!name) return;

  const token = (tokens[key] = (tokens[key] || 0) + 1);
  const url = `./models/${typeDir}/${encodeURIComponent(name)}/${encodeURIComponent(name)}.gltf`;
  loader.load(
    url,
    (gltf) => {
      // 过期请求丢弃（同一槽位后发起的请求会让先前的失效）
      if (tokens[key] !== token) return;
      const root = gltf.scene;
      root.updateMatrixWorld(true);
      let box = new THREE.Box3().setFromObject(root);
      const h = Math.max(box.max.y - box.min.y, 0.001);
      const s = (SLOT_HEIGHT[key] || 2.5) / h;
      root.scale.setScalar(s);
      root.updateMatrixWorld(true);
      box = new THREE.Box3().setFromObject(root);
      const c = box.getCenter(new THREE.Vector3());
      root.position.x -= c.x;
      root.position.z -= c.z;
      root.position.y -= box.min.y;

      const group = new THREE.Group();
      group.position.fromArray(SLOT_POS[key]);
      group.add(root);
      scene.add(group);

      let mixer = null;
      if (gltf.animations && gltf.animations.length > 0) {
        mixer = new THREE.AnimationMixer(root);
        const clip = gltf.animations[0];
        const action = mixer.clipAction(clip);
        action.setLoop(THREE.LoopRepeat, Infinity);
        action.play();
      }
      slots[key] = { name, group, mixer, token };
      errBox.style.display = 'none';
    },
    undefined,
    (e) => {
      errBox.style.display = 'block';
      errBox.textContent = `加载失败: ${name}\n${url}\n${e && e.message ? e.message : e}`;
      console.warn('[3dbp] load failed', url, e);
    }
  );
}

let lastPayload = '';
window.set3dbpPicks = function (p) {
  const json = JSON.stringify(p || {});
  if (json === lastPayload) return;
  lastPayload = json;
  const hunter = p && p.hunter;
  const survivors = (p && p.survivors) || [];
  loadSlot('hunter', 'hunters', hunter);
  for (let i = 0; i < 4; i++) loadSlot('s' + i, 'survivors', survivors[i]);

  const lines = [];
  if (hunter) lines.push('监管者  ' + cleanName(hunter));
  const ss = survivors.filter(Boolean).map(cleanName);
  if (ss.length) lines.push('求生者  ' + ss.join(' / '));
  namesBox.textContent = lines.join('\n');
  window.__3dbpPicks = p;
};

let _vw = 0, _vh = 0;
function ensureSize() {
  const w = canvas.clientWidth || window.innerWidth;
  const h = canvas.clientHeight || window.innerHeight;
  if (w <= 0 || h <= 0 || (w === _vw && h === _vh)) return;
  _vw = w; _vh = h;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}

const clock = new THREE.Clock();
function tick() {
  ensureSize();
  const dt = clock.getDelta();
  for (const k of Object.keys(slots)) {
    const s = slots[k];
    if (s && s.mixer) s.mixer.update(dt);
  }
  renderer.render(scene, camera);
  requestAnimationFrame(tick);
}
tick();

// 没收到宿主数据时先摆一组演示角色，方便单独打开页面看效果
setTimeout(() => {
  if (!window.__3dbpPicks) {
    window.set3dbpPicks({ hunter: '厂长', survivors: ['园丁', '医生', '律师', '慈善家'], demo: true });
  }
}, 500);

window.__3dbp_ready = true;
