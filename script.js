const canvas = document.getElementById('gameCanvas');
const ctx = canvas.getContext('2d');

// El canvas se dibuja a la resolución real de la pantalla (incluye pantallas HiDPI).
// WIDTH y HEIGHT están en píxeles CSS; el contexto se escala por devicePixelRatio.
let WIDTH = 0;
let HEIGHT = 0;
let DPR = 1;

// La pantalla de juego es más cuadrada (4:3) y va centrada; alrededor se ve
// la decoración de la página (style.css).
const SCREEN_ASPECT = 4 / 3;

function resizeCanvas() {
  DPR = window.devicePixelRatio || 1;
  const margin = Math.min(window.innerWidth, window.innerHeight) * 0.03;
  const maxW = window.innerWidth - margin * 2;
  const maxH = window.innerHeight - margin * 2;
  WIDTH = Math.floor(Math.min(maxW, maxH * SCREEN_ASPECT));
  // Si la barra de volumen (abajo a la izquierda) quedaría encima del juego,
  // achicar la pantalla lo justo para que entre debajo (ventanas chicas)
  const bar = document.getElementById('volume');
  if (bar) {
    const barRight = bar.offsetLeft + bar.offsetWidth + 8;
    const barTop = window.innerHeight - (bar.offsetHeight + 20);
    const left = (window.innerWidth - WIDTH) / 2;
    const bottom = (window.innerHeight + WIDTH / SCREEN_ASPECT) / 2;
    if (left < barRight && bottom > barTop) {
      const gap = window.innerHeight - barTop;
      WIDTH = Math.floor(Math.min(maxW, (window.innerHeight - gap * 2) * SCREEN_ASPECT));
    }
  }
  HEIGHT = Math.floor(WIDTH / SCREEN_ASPECT);
  canvas.style.width = `${WIDTH}px`;
  canvas.style.height = `${HEIGHT}px`;
  canvas.width = Math.round(WIDTH * DPR);
  canvas.height = Math.round(HEIGHT * DPR);
  ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = 'high';
}

resizeCanvas();
window.addEventListener('resize', resizeCanvas);

const MAX_DIST = 30;

// ─────────────────────────────────────────────────────────────
// PASILLO INFINITO (generación procedural)
//
// El pasillo tiene 5 filas de alto, como el mapa original:
//   fila 0: pared exterior
//   fila 1: huecos laterales de arriba
//   fila 2: el pasillo por donde se camina
//   fila 3: huecos laterales de abajo
//   fila 4: pared exterior
//
// No se guarda ningún mapa: cada columna se calcula a partir de su número
// con una función hash determinista. La misma columna siempre da el mismo
// resultado, así que mirar atrás muestra exactamente lo que ya pasaste,
// y el pasillo no ocupa memoria por más lejos que llegues.
// ─────────────────────────────────────────────────────────────

const MAP_H = 5;
const CORRIDOR_Y = 2;
const NICHE_CHANCE = 0.22; // probabilidad de que una columna tenga hueco lateral
const SEED = Math.floor(Math.random() * 0x7fffffff); // pasillo distinto en cada partida

// Hash entero -> número en [0, 1)
function hash(n, salt) {
  let h = (n * 374761393 + salt * 668265263 + SEED) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}

const forcedBothNiches = new Set(); // columnas con huecos a ambos lados forzados por /entidad nino

function isNicheColumn(cx) {
  if (cx < 3) return false; // el inicio queda limpio
  // Sin huecos pegados: la columna anterior no puede ser hueco también
  return hash(cx, 1) < NICHE_CHANCE && hash(cx - 1, 1) >= NICHE_CHANCE;
}

// Modo de juego: 'pasillo' o 'tienda' (ver MODO REPOSO más abajo)
let gameMode = 'pasillo';
const SHOP_DOOR_STEP = 1000; // en este paso el pasillo termina en la puerta de la tienda
const DOOR_COL = 1 + SHOP_DOOR_STEP + 1; // el jugador arranca en la columna 1 y avanza una por paso
let doorPassed = false; // después de la tienda, la puerta queda detrás y el pasillo sigue

function tileAt(cx, cy) {
  if (gameMode === 'tienda') return shopTileAt(cx, cy);
  if (cy <= 0 || cy >= MAP_H - 1) return '#';
  if (cx <= 0) return '#'; // pared detrás del punto de inicio
  // Fin del pasillo: la puerta ('D') y, hasta pasarla, nada más allá
  if (cx === DOOR_COL) return cy === CORRIDOR_Y ? 'D' : '#';
  if (cx > DOOR_COL && !doorPassed) return '#';
  if (cy === CORRIDOR_Y) return '.';

  if (!isNicheColumn(cx)) return '#';
  if (forcedBothNiches.has(cx)) return '.'; // /entidad nino: hueco enfrentado abierto a la fuerza
  const side = hash(cx, 2);
  const top = side < 0.45 || side >= 0.9; // 45% arriba, 45% abajo, 10% ambos
  const bottom = side >= 0.45;
  return (cy === 1 ? top : bottom) ? '.' : '#';
}

function isWall(x, y) {
  return tileAt(Math.floor(x), Math.floor(y)) !== '.';
}

const START = { x: 1.5, y: CORRIDOR_Y + 0.5 };

const player = {
  x: START.x,
  y: START.y,
  angle: 0, // dirección fija: siempre hacia adelante
  lookOffset: 0, // giro actual de la cámara respecto al frente
  lookTarget: 0, // giro deseado: 0 adelante, PI atrás, -PI/2 izquierda, PI/2 derecha
  fov: Math.PI / 3,
  bob: 0,
  step: 0,
  walking: false,
  move: null,
};

// ─────────────────────────────────────────────────────────────
// TENSIÓN
// Sube de a poco con los pasos (0 = calma, 1 = máximo).
// Por ahora solo achica la visibilidad: la oscuridad se acerca.
// Sirve como base para enganchar más efectos después.
// ─────────────────────────────────────────────────────────────
const STEPS_TO_MAX_TENSION = 300;

function getTension() {
  return Math.min(1, player.step / STEPS_TO_MAX_TENSION);
}

// ─────────────────────────────────────────────────────────────
// TEXTURAS DE PARED
// Para agregar imágenes, sumalas a esta lista. Cada bloque de pared elige
// una de forma fija según su posición, así se combinan sin repetirse igual.
// ─────────────────────────────────────────────────────────────
const WALL_IMAGES = [
  'imagenes/Gatito.webp',
];

// Si una imagen es chica, se reescala una sola vez con suavizado de alta
// calidad para que las paredes cercanas no se vean pixeladas.
const TEXTURE_MIN_SIZE = 1024;
const wallTextures = [];

WALL_IMAGES.forEach((src) => {
  const img = new Image();
  img.addEventListener('load', () => {
    const scale = Math.max(1, TEXTURE_MIN_SIZE / Math.max(img.naturalWidth, img.naturalHeight));
    const tex = document.createElement('canvas');
    tex.width = Math.round(img.naturalWidth * scale);
    tex.height = Math.round(img.naturalHeight * scale);
    const tctx = tex.getContext('2d');
    tctx.imageSmoothingEnabled = true;
    tctx.imageSmoothingQuality = 'high';
    tctx.drawImage(img, 0, 0, tex.width, tex.height);
    wallTextures.push(tex);
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${src}`));
  img.src = src;
});

// ─────────────────────────────────────────────────────────────
// TEXTURA DEL PISO
// El piso se dibuja fila por fila: cada fila de la pantalla se rellena con la
// imagen como "pattern", transformada para que coincida con el piso en
// perspectiva. No se leen píxeles de la imagen, así que funciona igual
// abriendo index.html directo desde la carpeta (file://) que con un servidor.
// Se generan versiones reducidas (mipmaps) para que a lo lejos los cuadros
// no titilen ni hagan efecto moiré.
// ─────────────────────────────────────────────────────────────
const FLOOR_IMAGE = 'imagenes/Piso.png';
const FLOOR_TILE_SIZE = 1; // cuántas casillas del mapa cubre una copia de la imagen
const FLOOR_TEX_SIZE = 512; // tamaño de la textura base (potencia de 2)
// Desplazamiento de la textura (en casillas). Medio cuadro del damero hacia el
// costado (en ambos ejes), así la línea de visión no cae justo sobre un borde
// entre cuadros (que se vería como una raya fina al mirar de frente o a un hueco).
const FLOOR_OFFSET_X = 0.125;
const FLOOR_OFFSET_Y = 0.125;
let floorMips = null; // [{ size, pattern }] de mayor a menor

(function loadFloorTexture() {
  const img = new Image();
  img.addEventListener('load', () => {
    const mips = [];
    let source = img;
    for (let size = FLOOR_TEX_SIZE; size >= 4; size /= 2) {
      const c = document.createElement('canvas');
      c.width = size;
      c.height = size;
      const cctx = c.getContext('2d');
      cctx.imageSmoothingEnabled = true;
      cctx.imageSmoothingQuality = 'high';
      cctx.drawImage(source, 0, 0, size, size);
      mips.push({ size, pattern: ctx.createPattern(c, 'repeat') });
      source = c;
    }
    floorMips = mips;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${FLOOR_IMAGE}`));
  img.src = FLOOR_IMAGE;
})();

function getWallScale() {
  return HEIGHT * 0.465;
}

function getFogDistance() {
  if (gameMode === 'tienda') return 24; // iluminada, pero los rincones quedan en penumbra
  // Distancia a la que todo se vuelve negro: se acerca a medida que sube la tensión.
  // Con la linterna prendida se ve más lejos.
  const base = 16 - getTension() * 8;
  return flashlight.on ? base + FLASHLIGHT_FOG_BONUS * flashlight.intensity : base;
}

// ─────────────────────────────────────────────────────────────
// LINTERNA
// Se prende y apaga con F (solo si ya la recogiste).
// Sin linterna el ambiente queda en penumbra; prendida, ilumina un círculo
// en el centro de la vista y deja ver más lejos. A veces parpadea, y más
// seguido cuanto mayor es la tensión.
// ─────────────────────────────────────────────────────────────
const AMBIENT_DARKNESS = 0.35; // oscuridad general al empezar (0 = nada, 1 = negro)
const AMBIENT_DARKNESS_TENSION = 0.35; // cuánto más oscuro se pone con la tensión
const FLASHLIGHT_FOG_BONUS = 8; // casillas extra de visibilidad con la linterna
const FLASHLIGHT_RADIUS = 0.42; // tamaño del haz (proporción de la pantalla)

const flashlight = {
  on: false,
  intensity: 1, // baja durante los parpadeos
  flickerUntil: 0,
};

function drawFloor() {
  drawPlane(gameMode === 'tienda' ? shopFloorMips : floorMips, false);
}

// Cielorraso (solo en la tienda): el mismo proceso que el piso, espejado hacia arriba
function drawCeiling() {
  drawPlane(shopCeilingMips, true);
}

function drawPlane(floorSet, ceiling) {
  if (!floorSet) return;

  const horizon = HEIGHT / 2 + player.bob;
  const wallScale = getWallScale();
  const fogDistance = getFogDistance();
  const viewAngle = player.angle + player.lookOffset;
  const tanHalf = Math.tan(player.fov / 2);
  const lastMip = floorSet.length - 1;

  // Vectores de la cámara: adelante (f) y hacia la derecha de la pantalla (r)
  const fX = Math.cos(viewAngle);
  const fY = Math.sin(viewAngle);
  const rX = -Math.sin(viewAngle);
  const rY = Math.cos(viewAngle);

  const camX = player.x + FLOOR_OFFSET_X;
  const camY = player.y + FLOOR_OFFSET_Y;

  // Se recorre el piso en filas de un píxel físico
  const rowH = 1 / DPR;
  const firstRow = ceiling ? 0 : Math.max(0, Math.ceil(horizon * DPR));
  const lastRow = ceiling ? Math.min(Math.ceil(HEIGHT * DPR), Math.floor(horizon * DPR)) : Math.ceil(HEIGHT * DPR);

  ctx.save();
  for (let row = firstRow; row < lastRow; row += 1) {
    const y = row / DPR;
    const p = ceiling ? horizon - (y + rowH / 2) : y + rowH / 2 - horizon; // distancia en px al horizonte
    if (p <= 0) continue;

    const dist = wallScale / (2 * p); // misma fórmula que el borde inferior de las paredes
    if (dist >= fogDistance) continue; // ahí la niebla ya es negra total

    // Elegir el mipmap según cuántos texels caen en un píxel físico
    const texelsPerCell0 = FLOOR_TEX_SIZE / FLOOR_TILE_SIZE;
    const horizontal = ((2 * dist * tanHalf) / (WIDTH * DPR)) * texelsPerCell0;
    const vertical = (dist / p / DPR) * texelsPerCell0;
    const footprint = Math.sqrt(horizontal * vertical);
    const level = Math.max(0, Math.min(lastMip, Math.floor(Math.log2(Math.max(footprint, 1)))));
    const mip = floorSet[level];
    const k = mip.size / FLOOR_TILE_SIZE; // texels por casilla en este mipmap

    // Para esta fila: textura = C + Tx * sx + Ty * (sy - y)
    //   Tx: cuánto avanza la textura por cada píxel hacia la derecha
    //   Ty: cuánto avanza por cada píxel hacia abajo (para el suavizado)
    const sx = (2 * dist * tanHalf) / WIDTH;
    const txX = k * rX * sx;
    const txY = k * rY * sx;
    const dir = ceiling ? 1 : -1; // en el techo, bajar en pantalla es alejarse
    const tyX = dir * k * (dist / p) * fX;
    const tyY = dir * k * (dist / p) * fY;
    const cX = k * (camX + dist * fX - dist * tanHalf * rX);
    const cY = k * (camY + dist * fY - dist * tanHalf * rY);

    // Invertir la relación para obtener textura -> pantalla (lo que pide el pattern)
    const det = txX * tyY - tyX * txY;
    if (Math.abs(det) < 1e-12) continue;
    const a = tyY / det;
    const c = -tyX / det;
    const b = -txY / det;
    const d = txX / det;
    const e = -(a * cX + c * cY);
    const f = -(b * cX + d * cY) + y;

    // Cerca (textura agrandada) se muestrea sin suavizar para bordes nítidos;
    // lejos (textura achicada) se suaviza para evitar parpadeo.
    ctx.imageSmoothingEnabled = footprint >= 1;
    mip.pattern.setTransform(new DOMMatrix([a, b, c, d, e, f]));
    ctx.fillStyle = mip.pattern;
    ctx.fillRect(0, y, WIDTH, rowH);
  }

  // Niebla: oscurece cada fila según su distancia (un solo degradado)
  const fog = ceiling ? ctx.createLinearGradient(0, horizon, 0, 0) : ctx.createLinearGradient(0, horizon, 0, HEIGHT);
  const stops = 48;
  for (let i = 0; i <= stops; i += 1) {
    const t = i / stops;
    const p = t * (ceiling ? horizon : HEIGHT - horizon);
    const dist = p <= 0 ? Infinity : wallScale / (2 * p);
    const darkness = Math.min(1, dist / fogDistance);
    fog.addColorStop(t, `rgba(0,0,0,${darkness.toFixed(3)})`);
  }
  ctx.fillStyle = fog;
  if (ceiling) ctx.fillRect(0, 0, WIDTH, horizon);
  else ctx.fillRect(0, horizon, WIDTH, HEIGHT - horizon);
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// PAREDES CON OJOS (GIF animado)
// A partir de EYES_START_STEP pasos, algunos bloques de pared al azar dejan
// de mostrar al gato y muestran los ojos animados. Cuanto más avanzás, más
// bloques con ojos aparecen. Como también cambian los bloques que ya pasaste,
// al mirar atrás (S) puede haber ojos donde antes había gatos.
//
// El canvas solo puede dibujar el primer cuadro de un GIF, así que el GIF se
// convirtió en una "hoja" PNG con todos sus cuadros (imagenes/ojos_cuadros.png)
// y acá se va mostrando cuadro por cuadro. Funciona con file://.
// Si cambiás el GIF, hay que volver a generar la hoja (pedímelo).
// ─────────────────────────────────────────────────────────────
const EYES_SHEET = {
  src: 'imagenes/ojos_cuadros.png', // generada a partir de imagenes/ojos.gif
  frames: 41,
  columns: 8,
  frameWidth: 220,
  frameHeight: 234,
  frameMs: 100,
};
const EYES_START_STEP = 300; // desde cuántos pasos empiezan a aparecer
const EYES_CHANCE_START = 0.12; // proporción de bloques con ojos al empezar
const EYES_CHANCE_MAX = 0.4; // proporción máxima
const EYES_CHANCE_RAMP = 400; // pasos que tarda en llegar al máximo

const eyesTexture = document.createElement('canvas'); // cuadro actual, ampliado
const eyesTextureCtx = eyesTexture.getContext('2d');
let eyesSheetImg = null;
let eyesFrameShown = -1;

(function loadEyesSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    const scale = Math.max(1, TEXTURE_MIN_SIZE / Math.max(EYES_SHEET.frameWidth, EYES_SHEET.frameHeight));
    eyesTexture.width = Math.round(EYES_SHEET.frameWidth * scale);
    eyesTexture.height = Math.round(EYES_SHEET.frameHeight * scale);
    eyesTextureCtx.imageSmoothingEnabled = true;
    eyesTextureCtx.imageSmoothingQuality = 'high';
    eyesSheetImg = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${EYES_SHEET.src}`));
  img.src = EYES_SHEET.src;
})();

function eyesActive() {
  return eyesSheetImg && player.step >= EYES_START_STEP;
}

function eyesChance() {
  const p = Math.min(1, (player.step - EYES_START_STEP) / EYES_CHANCE_RAMP);
  return EYES_CHANCE_START + (EYES_CHANCE_MAX - EYES_CHANCE_START) * p;
}

// Copia el cuadro que corresponde a este momento (solo cuando cambia)
function updateEyesTexture() {
  if (!eyesActive()) return;
  const frame = Math.floor(performance.now() / EYES_SHEET.frameMs) % EYES_SHEET.frames;
  if (frame === eyesFrameShown) return;
  eyesFrameShown = frame;
  const sx = (frame % EYES_SHEET.columns) * EYES_SHEET.frameWidth;
  const sy = Math.floor(frame / EYES_SHEET.columns) * EYES_SHEET.frameHeight;
  eyesTextureCtx.drawImage(
    eyesSheetImg,
    sx,
    sy,
    EYES_SHEET.frameWidth,
    EYES_SHEET.frameHeight,
    0,
    0,
    eyesTexture.width,
    eyesTexture.height,
  );
}

function textureFor(cellX, cellY) {
  if (tileAt(cellX, cellY) === 'D') {
    renderDoorTexture(); // se actualiza solo si cambió la apertura o el tamaño de pantalla
    return doorTexture;
  }
  if (gameMode === 'tienda') return shopTextureFor(cellX, cellY);
  if (isHelpWall(cellX, cellY)) return isBrokenHelpCell(cellX, cellY) && helpBreakTexture ? helpBreakTexture : helpTexture; // pared "help" (después del paso 1100)
  if (isCircleWall(cellX, cellY)) return circleTexture; // huecos con el círculo de ojos (después del paso 250)
  if (isRareCatWall(cellX, cellY)) return rareCatTexture; // el gatito bebé (rarísimo)
  const scrawl = tensionWallTexture(cellX, cellY); // tensión final: frases que aparecen y desaparecen
  if (scrawl) return scrawl;
  // Bloques al azar (fijos por posición) se vuelven ojos después de los 300 pasos
  if (eyesActive() && hash(cellX * 13 + cellY * 5, 7) < eyesChance()) return eyesTexture;
  if (wallTextures.length === 0) return null;
  const index = Math.floor(hash(cellX * 7 + cellY, 3) * wallTextures.length);
  return wallTextures[index];
}

// ─────────────────────────────────────────────────────────────
// MOVIMIENTO
// ─────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────
// MIRAR ALREDEDOR
// S: mirar atrás (siempre). A / D: mirar a izquierda / derecha, SOLO si
// el jugador está parado justo al lado de un hueco de ese lado.
// Se mantiene la tecla apretada para mirar; al soltarla vuelve al frente.
// Mirando hacia adelante (+x), la izquierda es la fila de arriba del
// minimapa y la derecha la de abajo.
// ─────────────────────────────────────────────────────────────
const LOOK_KEYS = {
  KeyS: { angle: Math.PI, row: null },
  KeyA: { angle: -Math.PI / 2, row: CORRIDOR_Y - 1 },
  KeyD: { angle: Math.PI / 2, row: CORRIDOR_Y + 1 },
};

const heldLookKeys = []; // orden en que se apretaron; manda la última

function canLook(code) {
  const look = LOOK_KEYS[code];
  if (look.row === null) return true;
  if (player.move) return false; // solo parado, no a mitad de paso
  const cx = Math.floor(player.x);
  if (tileAt(cx, look.row) !== '#') return true; // hueco
  return isHelpWall(cx, look.row); // la pared "help" también se puede mirar de frente
}

function sideOpenings() {
  if (player.move) return { left: false, right: false };
  return { left: canLook('KeyA'), right: canLook('KeyD') };
}

// ─────────────────────────────────────────────────────────────
// SONIDO DE PASOS
// Para usar archivos de audio, ponelos en la carpeta "sonidos" y sumalos a
// FOOTSTEP_SOUNDS. En cada paso se elige uno al azar con una leve variación
// de tono y volumen, así no suena siempre igual.
// Se usa new Audio(), que funciona también abriendo index.html desde file://.
// Si la lista está vacía (o un archivo no carga) se usa un paso sintetizado.
// ─────────────────────────────────────────────────────────────
// Pasos sobre concreto del pack "Impact Sounds" de Kenney (licencia CC0,
// ver sonidos/LICENCIA-kenney.txt)
const FOOTSTEP_SOUNDS = [
  'sonidos/footstep_concrete_000.ogg',
  'sonidos/footstep_concrete_001.ogg',
  'sonidos/footstep_concrete_002.ogg',
  'sonidos/footstep_concrete_003.ogg',
  'sonidos/footstep_concrete_004.ogg',
];
const FOOTSTEP_VOLUME = 0.6;
const FOOTSTEP_MOMENT = 0.55; // en qué punto del paso (0 a 1) apoya el pie

const footstepAudios = FOOTSTEP_SOUNDS.map((src) => {
  const audio = new Audio(src);
  audio.preload = 'auto';
  audio.addEventListener('error', () => console.warn(`No se pudo cargar ${src}`));
  return audio;
});

let lastFootstep = null;
let audioCtx = null;
let noiseBuffer = null;

// Contexto de audio para sonidos generados por código (no usa archivos)
// ─────────────────────────────────────────────────────────────
// VOLUMEN GENERAL
// Todo el sonido sintetizado pasa por un volumen maestro (masterGain) y los
// archivos (new Audio) se escalan solos: su "volume" se multiplica por
// masterVolume sin tener que tocar cada sonido. Se guarda entre partidas.
// ─────────────────────────────────────────────────────────────
let masterVolume = 0.8;
try {
  const saved = parseFloat(localStorage.getItem('nightRunnerVolumen'));
  if (!Number.isNaN(saved)) masterVolume = Math.max(0, Math.min(1, saved));
} catch (e) {
  // sin almacenamiento: queda el volumen por defecto
}
let masterGain = null;
const mediaVolume = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'volume');
const playingMedia = new Set();
Object.defineProperty(HTMLMediaElement.prototype, 'volume', {
  configurable: true,
  get() {
    return this._rawVolume !== undefined ? this._rawVolume : mediaVolume.get.call(this);
  },
  set(v) {
    this._rawVolume = v;
    playingMedia.add(this);
    mediaVolume.set.call(this, Math.max(0, Math.min(1, v * masterVolume)));
  },
});
const mediaPlay = HTMLMediaElement.prototype.play;
HTMLMediaElement.prototype.play = function play() {
  // al empezar a sonar, con el volumen general de ese momento
  this.volume = this._rawVolume === undefined ? 1 : this._rawVolume;
  return mediaPlay.call(this);
};

function setMasterVolume(v) {
  masterVolume = Math.max(0, Math.min(1, v));
  if (masterGain) masterGain.gain.setTargetAtTime(masterVolume, audioCtx.currentTime, 0.03);
  for (const el of playingMedia) {
    if (el.paused || el.ended) playingMedia.delete(el);
    else mediaVolume.set.call(el, Math.max(0, Math.min(1, el._rawVolume * masterVolume)));
  }
  try {
    localStorage.setItem('nightRunnerVolumen', String(masterVolume));
  } catch (e) {
    // sin almacenamiento
  }
}

// La barra: al máximo, el ícono se convierte en el ojo de Bob
(function setupVolumeBar() {
  const slider = document.getElementById('volumeSlider');
  const icon = document.getElementById('volumeIcon');
  if (!slider || !icon) return;
  const speaker = (waves) =>
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
    '<path d="M4 9h4l5-4v14l-5-4H4z" fill="currentColor"/>' +
    (waves === 0 ? '<path d="M17 9l5 6M22 9l-5 6"/>' : '') +
    (waves >= 1 ? '<path d="M16.5 9.5a3.5 3.5 0 0 1 0 5"/>' : '') +
    (waves >= 2 ? '<path d="M19 7a7 7 0 0 1 0 10"/>' : '') +
    '</svg>';
  const show = () => {
    const v = Math.round(masterVolume * 100);
    slider.value = String(v);
    slider.style.setProperty('--fill', `${v}%`);
    if (v >= 100) {
      icon.className = 'volume-icon eye';
      icon.innerHTML = '';
    } else {
      icon.className = 'volume-icon';
      icon.innerHTML = speaker(v === 0 ? 0 : v < 50 ? 1 : 2);
    }
  };
  slider.addEventListener('input', () => {
    setMasterVolume(Number(slider.value) / 100);
    show();
  });
  // que las teclas vuelvan al juego después de mover la barra
  slider.addEventListener('change', () => slider.blur());
  show();
})();

function getAudioCtx() {
  if (!audioCtx) {
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return null;
    audioCtx = new AC();
    // Todo lo que se conecta a "destination" pasa en realidad por el volumen maestro
    masterGain = audioCtx.createGain();
    masterGain.gain.value = masterVolume;
    masterGain.connect(audioCtx.destination);
    Object.defineProperty(audioCtx, 'destination', { value: masterGain, configurable: true });
    noiseBuffer = audioCtx.createBuffer(1, Math.floor(audioCtx.sampleRate * 0.25), audioCtx.sampleRate);
    const data = noiseBuffer.getChannelData(0);
    for (let i = 0; i < data.length; i += 1) data[i] = Math.random() * 2 - 1;
  }
  if (audioCtx.state === 'suspended') audioCtx.resume();
  return audioCtx;
}

function synthFootstep(volume) {
  // Golpe sordo: ruido filtrado con caída rápida (no necesita archivos)
  if (!getAudioCtx()) return;

  const now = audioCtx.currentTime;
  const src = audioCtx.createBufferSource();
  src.buffer = noiseBuffer;
  src.playbackRate.value = 0.8 + Math.random() * 0.4;

  const filter = audioCtx.createBiquadFilter();
  filter.type = 'lowpass';
  filter.frequency.value = 500 + Math.random() * 250;

  const gain = audioCtx.createGain();
  gain.gain.setValueAtTime(0, now);
  gain.gain.linearRampToValueAtTime(volume, now + 0.008);
  gain.gain.exponentialRampToValueAtTime(0.001, now + 0.18);

  src.connect(filter).connect(gain).connect(audioCtx.destination);
  src.start(now);
  src.stop(now + 0.25);
}

function playFootstep() {
  const volume = FOOTSTEP_VOLUME * (0.85 + Math.random() * 0.15);
  const ready = footstepAudios.filter((a) => !a.error);

  if (ready.length === 0) {
    synthFootstep(volume);
    return;
  }

  // Elegir uno al azar, evitando repetir el último
  let index = Math.floor(Math.random() * ready.length);
  if (ready.length > 1 && ready[index] === lastFootstep) index = (index + 1) % ready.length;
  const base = ready[index];
  lastFootstep = base;
  const sound = base.cloneNode(); // copia para que los pasos puedan superponerse
  sound.volume = Math.min(1, volume);
  sound.preservesPitch = false; // la velocidad cambia también el tono
  sound.playbackRate = 0.92 + Math.random() * 0.16;
  sound.play().catch(() => synthFootstep(volume));
}

// ─────────────────────────────────────────────────────────────
// EFECTOS DE SONIDO (archivos)
// Cada efecto puede tener varias variantes; se elige una al azar y se varía
// un poco el tono y el volumen. "offset" salta el silencio inicial del archivo.
// Todo con new Audio(), compatible con file://.
// ─────────────────────────────────────────────────────────────
const SFX_DEFS = {
  linternaPrender: { files: ['sonidos/linterna/metalClick.ogg'], volume: 0.9, rate: [0.95, 1.08] },
  linternaApagar: { files: ['sonidos/linterna/metalLatch.ogg'], volume: 0.45, rate: [0.78, 0.86] },
  linternaChispa: {
    files: [
      'sonidos/linterna/glitch_001.ogg',
      'sonidos/linterna/glitch_002.ogg',
      'sonidos/linterna/glitch_003.ogg',
      'sonidos/linterna/glitch_004.ogg',
    ],
    volume: 0.12,
    rate: [0.6, 0.9],
  },
  linternaLevantar: {
    files: ['sonidos/linterna/impactMetal_light_000.ogg', 'sonidos/linterna/impactMetal_light_001.ogg'],
    volume: 0.35,
    rate: [1.05, 1.2],
  },
  linternaManipular: { files: ['sonidos/linterna/beltHandle1.ogg'], volume: 0.6, rate: [0.9, 1.05], offset: 0.015 },
  mapaAbrir: { files: ['sonidos/mapa/bookFlip1.ogg'], volume: 0.55, rate: [0.95, 1.05], offset: 0.17 },
  mapaCerrar: {
    files: ['sonidos/mapa/bookFlip3.ogg', 'sonidos/mapa/bookFlip2.ogg'],
    volume: 0.7,
    rate: [1.0, 1.15],
    offset: 0.03,
  },
  mapaLevantar: { files: ['sonidos/mapa/bookFlip2.ogg'], volume: 0.8, rate: [0.9, 1.0], offset: 0.03 },
  mapaManipular: { files: ['sonidos/mapa/cloth2.ogg'], volume: 0.7, rate: [1.0, 1.1], offset: 0.07 },
  // Crujido lento y grave cuando aparece una entidad
  entidadCrujido: {
    files: ['sonidos/entidades/creak1.ogg', 'sonidos/entidades/creak2.ogg', 'sonidos/entidades/creak3.ogg'],
    volume: 0.35,
    rate: [0.55, 0.75],
  },
};

const sfxAudios = {};
Object.entries(SFX_DEFS).forEach(([name, def]) => {
  sfxAudios[name] = def.files.map((src) => {
    const audio = new Audio(src);
    audio.preload = 'auto';
    audio.addEventListener('error', () => console.warn(`No se pudo cargar ${src}`));
    return audio;
  });
});

// Reproduce un efecto. delay en segundos; volumeScale multiplica el volumen.
function playSfx(name, { delay = 0, volumeScale = 1 } = {}) {
  const def = SFX_DEFS[name];
  const variants = (sfxAudios[name] || []).filter((a) => !a.error);
  if (!def || variants.length === 0) return;
  const play = () => {
    const sound = variants[Math.floor(Math.random() * variants.length)].cloneNode();
    sound.volume = Math.min(1, def.volume * volumeScale * (0.88 + Math.random() * 0.12));
    sound.preservesPitch = false;
    sound.playbackRate = def.rate[0] + Math.random() * (def.rate[1] - def.rate[0]);
    if (def.offset) sound.currentTime = def.offset;
    sound.play().catch(() => {});
  };
  if (delay > 0) setTimeout(play, delay * 1000);
  else play();
}

// Zumbido del foco: muy bajo, generado por código, sigue la intensidad de la luz
let hum = null;

function startHum() {
  const ac = getAudioCtx();
  if (!ac || hum) return;
  const gain = ac.createGain();
  gain.gain.value = 0;
  const filter = ac.createBiquadFilter();
  filter.type = 'bandpass';
  filter.frequency.value = 240;
  filter.Q.value = 1.2;
  const base = ac.createOscillator();
  base.type = 'sawtooth';
  base.frequency.value = 100; // zumbido eléctrico (red de 50 Hz -> 100 Hz)
  const harmonic = ac.createOscillator();
  harmonic.type = 'sine';
  harmonic.frequency.value = 200;
  const harmonicGain = ac.createGain();
  harmonicGain.gain.value = 0.4;
  base.connect(filter);
  harmonic.connect(harmonicGain).connect(filter);
  filter.connect(gain).connect(ac.destination);
  base.start();
  harmonic.start();
  hum = { gain, oscillators: [base, harmonic] };
  gain.gain.setTargetAtTime(HUM_VOLUME, ac.currentTime + 0.05, 0.08);
}

function stopHum() {
  if (!hum) return;
  const ac = getAudioCtx();
  const h = hum;
  hum = null;
  h.gain.gain.cancelScheduledValues(ac.currentTime);
  h.gain.gain.setTargetAtTime(0, ac.currentTime, 0.03);
  h.oscillators.forEach((o) => o.stop(ac.currentTime + 0.3));
}

function updateHum(intensity) {
  if (!hum) return;
  const ac = getAudioCtx();
  hum.gain.gain.setTargetAtTime(HUM_VOLUME * intensity * intensity, ac.currentTime, 0.015);
}

const HUM_VOLUME = 0.018;

function startStep() {
  // No se puede caminar mientras se mira hacia otro lado (ni a medio giro)
  if (player.move || player.lookTarget !== 0 || Math.abs(player.lookOffset) > 0.01) return;

  const nextX = player.x + Math.round(Math.cos(player.angle));
  const nextY = player.y + Math.round(Math.sin(player.angle));

  if (isWall(nextX, nextY)) return;

  player.move = {
    fromX: player.x,
    fromY: player.y,
    toX: nextX,
    toY: nextY,
    progress: 0,
    soundPlayed: false,
  };
  player.walking = true;
  player.step += 1;
}

function updateLook() {
  // La última tecla de mirar que siga apretada y sea válida decide hacia dónde mirar
  let target = 0;
  for (let i = heldLookKeys.length - 1; i >= 0; i -= 1) {
    if (canLook(heldLookKeys[i])) {
      target = LOOK_KEYS[heldLookKeys[i]].angle;
      break;
    }
  }
  // Escondido en un hueco: la vista queda mirando al pasillo
  const hideTarget = typeof hideLookTarget === 'function' ? hideLookTarget() : null;
  if (hideTarget !== null) target = hideTarget;
  player.lookTarget = target;

  // Gira la cámara suavemente hacia el objetivo
  player.lookOffset += (target - player.lookOffset) * 0.15;
  if (Math.abs(target - player.lookOffset) < 0.001) player.lookOffset = target;
}

function updateMovement() {
  updateLook();

  if (!player.move) {
    player.walking = false;
    player.bob *= 0.82;
    return;
  }

  player.move.progress = Math.min(1, player.move.progress + 0.075);
  const progress = player.move.progress;

  if (!player.move.soundPlayed && progress >= FOOTSTEP_MOMENT) {
    player.move.soundPlayed = true;
    playFootstep();
  }
  const eased = progress * progress * (3 - 2 * progress);
  player.x = player.move.fromX + (player.move.toX - player.move.fromX) * eased;
  player.y = player.move.fromY + (player.move.toY - player.move.fromY) * eased;
  player.bob = Math.sin(progress * Math.PI) * 8;

  if (progress >= 1) {
    player.x = player.move.toX;
    player.y = player.move.toY;
    player.move = null;
    player.walking = false;
  }
}

// ─────────────────────────────────────────────────────────────
// RENDER
// ─────────────────────────────────────────────────────────────

// Raycasting con DDA: salta de celda en celda y calcula el punto exacto de choque,
// así la textura queda nítida y sin "escalones".
function castRay(angle) {
  const dirX = Math.cos(angle);
  const dirY = Math.sin(angle);

  let cellX = Math.floor(player.x);
  let cellY = Math.floor(player.y);

  const deltaX = dirX === 0 ? Infinity : Math.abs(1 / dirX);
  const deltaY = dirY === 0 ? Infinity : Math.abs(1 / dirY);

  const stepX = dirX < 0 ? -1 : 1;
  const stepY = dirY < 0 ? -1 : 1;

  let sideDistX = dirX < 0 ? (player.x - cellX) * deltaX : (cellX + 1 - player.x) * deltaX;
  let sideDistY = dirY < 0 ? (player.y - cellY) * deltaY : (cellY + 1 - player.y) * deltaY;

  let side = 0;
  let distance = 0;

  while (distance < MAX_DIST) {
    if (sideDistX < sideDistY) {
      distance = sideDistX;
      sideDistX += deltaX;
      cellX += stepX;
      side = 0;
    } else {
      distance = sideDistY;
      sideDistY += deltaY;
      cellY += stepY;
      side = 1;
    }

    if (tileAt(cellX, cellY) !== '.') {
      let wallX = side === 0 ? player.y + distance * dirY : player.x + distance * dirX;
      wallX -= Math.floor(wallX);
      // Voltear según la cara para que la imagen nunca se vea espejada
      // (el lado izquierdo de la textura queda a la izquierda de quien la mira)
      if ((side === 0 && dirX < 0) || (side === 1 && dirY > 0)) wallX = 1 - wallX;
      return { distance, wallX, side, cellX, cellY };
    }
  }

  return { distance: MAX_DIST, wallX: 0, side: 0, cellX: 0, cellY: 0 };
}

function drawBackground() {
  if (gameMode === 'tienda') {
    // Techo cálido de la tienda
    const ceil = ctx.createLinearGradient(0, 0, 0, HEIGHT / 2);
    ceil.addColorStop(0, '#2a2924');
    ceil.addColorStop(1, '#3e3c33');
    ctx.fillStyle = ceil;
    ctx.fillRect(0, 0, WIDTH, HEIGHT / 2);
    ctx.fillStyle = '#2f2b23';
    ctx.fillRect(0, HEIGHT / 2, WIDTH, HEIGHT / 2);
    return;
  }
  const sky = ctx.createLinearGradient(0, 0, 0, HEIGHT / 2);
  sky.addColorStop(0, '#101519');
  sky.addColorStop(1, '#1b1b1a');
  ctx.fillStyle = sky;
  ctx.fillRect(0, 0, WIDTH, HEIGHT / 2);

  const floor = ctx.createLinearGradient(0, HEIGHT / 2, 0, HEIGHT);
  floor.addColorStop(0, '#131719');
  floor.addColorStop(1, '#050709');
  ctx.fillStyle = floor;
  ctx.fillRect(0, HEIGHT / 2, WIDTH, HEIGHT / 2);

  for (let i = 0; i < 120; i += 1) {
    const x = ((i * 67) + player.x * 90) % (WIDTH + 40);
    const y = ((i * 41) + player.y * 100) % (HEIGHT / 2 + 30);
    ctx.fillStyle = 'rgba(255,255,255,0.04)';
    ctx.fillRect(x, y, 2, 2);
  }
}

let zBuffer = new Float32Array(0); // distancia a la pared en cada columna de pantalla

function drawMaze() {
  // Un rayo por cada píxel físico de ancho: máxima nitidez horizontal
  const rayCount = Math.ceil(WIDTH * DPR);
  const wallHeightBase = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const fogDistance = getFogDistance();
  const tanHalf = Math.tan(player.fov / 2);
  if (zBuffer.length !== rayCount) zBuffer = new Float32Array(rayCount);

  for (let i = 0; i < rayCount; i += 1) {
    // Proyección plana (rectilínea), la misma que usa el piso
    const offset = Math.atan(((i / rayCount) * 2 - 1) * tanHalf);
    const rayAngle = player.angle + player.lookOffset + offset;
    const hit = castRay(rayAngle);
    const dist = hit.distance;

    const correctDist = dist * Math.cos(offset);
    zBuffer[i] = hit.distance >= MAX_DIST ? Infinity : correctDist; // para tapar objetos detrás de paredes
    const projectedHeight = Math.min(HEIGHT * 1.8, wallHeightBase / Math.max(correctDist, 0.2));
    const x = (i / rayCount) * WIDTH;
    const wallWidth = WIDTH / rayCount + 0.5 / DPR; // leve solape para evitar líneas entre columnas
    const top = horizon - projectedHeight / 2;

    if (hit.distance >= MAX_DIST) continue; // el rayo no tocó ninguna pared

    const darkness = Math.min(1, correctDist / fogDistance + (hit.side === 1 ? 0.08 : 0));
    if (darkness >= 1) {
      ctx.fillStyle = '#000';
      ctx.fillRect(x, top, wallWidth, projectedHeight);
      continue;
    }

    // La pared ES la imagen: se dibuja la columna de la textura a opacidad completa
    const texture = textureFor(hit.cellX, hit.cellY);
    if (texture) {
      const sourceX = Math.min(texture.width - 1, Math.floor(hit.wallX * texture.width));
      ctx.drawImage(texture, sourceX, 0, 1, texture.height, x, top, wallWidth, projectedHeight);
    } else {
      ctx.fillStyle = '#888';
      ctx.fillRect(x, top, wallWidth, projectedHeight);
    }

    // Oscurecer según la distancia (y un poco más las caras laterales) para dar profundidad
    ctx.fillStyle = `rgba(0,0,0,${darkness})`;
    ctx.fillRect(x, top, wallWidth, projectedHeight);
  }
}

// ─────────────────────────────────────────────────────────────
// OBJETOS EN LOS HUECOS
// Cada objeto aparece en un hueco lateral (izquierda o derecha) y se dibuja
// como "sprite" (imagen plana que siempre mira a la cámara), tapado por las
// paredes que tenga delante. Para recogerlo hay que pararse frente al hueco,
// mirar hacia él (A o D) y apretar E.
// ─────────────────────────────────────────────────────────────

// Dibujo de la linterna hecho por código (funciona también con file://).
// Para usar una imagen propia: cargala con new Image() y usala como "sprite".
function createFlashlightSprite() {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 96;
  const g = c.getContext('2d');

  // Sombra en el piso
  g.fillStyle = 'rgba(0,0,0,0.45)';
  g.beginPath();
  g.ellipse(135, 84, 110, 9, 0, 0, Math.PI * 2);
  g.fill();

  // Cuerpo
  const body = g.createLinearGradient(0, 32, 0, 66);
  body.addColorStop(0, '#5a5f66');
  body.addColorStop(0.35, '#2b2f34');
  body.addColorStop(1, '#0e1013');
  g.fillStyle = body;
  g.beginPath();
  g.roundRect(30, 34, 160, 30, 8);
  g.fill();

  // Estrías del mango
  g.strokeStyle = 'rgba(0,0,0,0.6)';
  g.lineWidth = 2;
  for (let x = 50; x < 100; x += 7) {
    g.beginPath();
    g.moveTo(x, 37);
    g.lineTo(x, 61);
    g.stroke();
  }

  // Botón
  g.fillStyle = '#b3261e';
  g.beginPath();
  g.roundRect(125, 28, 20, 8, 3);
  g.fill();

  // Cabezal
  const head = g.createLinearGradient(0, 20, 0, 78);
  head.addColorStop(0, '#8a9098');
  head.addColorStop(0.4, '#3a3f45');
  head.addColorStop(1, '#15181b');
  g.fillStyle = head;
  g.beginPath();
  g.moveTo(186, 34);
  g.lineTo(232, 20);
  g.lineTo(232, 78);
  g.lineTo(186, 64);
  g.closePath();
  g.fill();

  // Lente con brillo
  const lens = g.createRadialGradient(236, 49, 2, 236, 49, 28);
  lens.addColorStop(0, '#fffbe6');
  lens.addColorStop(0.5, '#f3e3a1');
  lens.addColorStop(1, 'rgba(243,227,161,0)');
  g.fillStyle = lens;
  g.beginPath();
  g.ellipse(236, 49, 8, 28, 0, 0, Math.PI * 2);
  g.fill();

  // Reflejo en el cuerpo
  g.fillStyle = 'rgba(255,255,255,0.18)';
  g.fillRect(36, 38, 148, 3);

  return c;
}

// Mapa de papel doblado, apoyado en el piso (dibujado por código)
function createMapSprite() {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 112;
  const g = c.getContext('2d');

  // Sombra
  g.fillStyle = 'rgba(0,0,0,0.45)';
  g.beginPath();
  g.ellipse(128, 100, 118, 10, 0, 0, Math.PI * 2);
  g.fill();

  // Papel en perspectiva (trapecio: está acostado en el piso)
  const paper = g.createLinearGradient(0, 20, 0, 100);
  paper.addColorStop(0, '#cdbf98');
  paper.addColorStop(1, '#e9dcb4');
  g.fillStyle = paper;
  g.beginPath();
  g.moveTo(44, 22);
  g.lineTo(212, 22);
  g.lineTo(244, 96);
  g.lineTo(12, 96);
  g.closePath();
  g.fill();

  // Pliegues
  g.strokeStyle = 'rgba(90,70,40,0.35)';
  g.lineWidth = 2;
  g.beginPath();
  g.moveTo(100, 22);
  g.lineTo(90, 96);
  g.moveTo(156, 22);
  g.lineTo(166, 96);
  g.moveTo(28, 59);
  g.lineTo(228, 59);
  g.stroke();

  // Pasillo dibujado a mano
  g.strokeStyle = 'rgba(40,40,60,0.7)';
  g.lineWidth = 3;
  g.beginPath();
  g.moveTo(40, 72);
  g.lineTo(120, 72);
  g.lineTo(120, 44);
  g.lineTo(196, 44);
  g.stroke();

  // Cruz roja
  g.strokeStyle = '#b3261e';
  g.lineWidth = 4;
  g.beginPath();
  g.moveTo(186, 34);
  g.lineTo(206, 54);
  g.moveTo(206, 34);
  g.lineTo(186, 54);
  g.stroke();

  // Borde
  g.strokeStyle = 'rgba(80,60,30,0.6)';
  g.lineWidth = 2;
  g.beginPath();
  g.moveTo(44, 22);
  g.lineTo(212, 22);
  g.lineTo(244, 96);
  g.lineTo(12, 96);
  g.closePath();
  g.stroke();

  return c;
}

const ITEM_TYPES = {
  linterna: {
    name: '懐中電灯',
    article: '',
    sprite: createFlashlightSprite(),
    worldWidth: 0.6, // tamaño en casillas del mapa
    minColumn: 6, // primera aparición: primer hueco libre a partir de esta columna
    respawnAhead: [6, 18], // si lo dejás pasar, reaparece entre 6 y 18 casillas más adelante
    key: 'F',
    hint: 'Fで点ける',
    isOn: () => flashlight.on,
  },
  mapa: {
    name: '地図',
    article: '',
    sprite: createMapSprite(),
    worldWidth: 0.55,
    // Más difícil de conseguir: aparece en un hueco al azar bastante más adelante
    // (entre estas columnas) y en la oscuridad, así que solo se ve con la linterna prendida.
    minColumn: 45,
    maxColumn: 90,
    respawnAhead: [25, 50], // si lo dejás pasar, reaparece bastante más adelante
    needsLight: true,
    key: 'M',
    hint: 'Mで見る',
    isOn: () => mapVisible,
  },
};

// Mapa actualizado: solo se consigue en la tienda. Funciona como el mapa y
// además marca con un punto rojo parpadeante dónde hay una entidad (o una
// flecha en el borde si está fuera del mapa: adelante o detrás tuyo).
function createUpdatedMapSprite() {
  const c = createMapSprite();
  const g = c.getContext('2d');
  // Marcas rojas y un sello
  [[70, 50], [150, 78], [205, 60]].forEach(([x, y]) => {
    g.fillStyle = 'rgba(220,20,30,0.35)';
    g.beginPath();
    g.arc(x, y, 10, 0, Math.PI * 2);
    g.fill();
    g.fillStyle = '#d81e2c';
    g.beginPath();
    g.arc(x, y, 5, 0, Math.PI * 2);
    g.fill();
  });
  g.strokeStyle = '#d81e2c';
  g.lineWidth = 3;
  g.strokeRect(24, 28, 30, 20);
  return c;
}

ITEM_TYPES.mapaPlus = {
  name: '最新の地図',
  article: '',
  sprite: createUpdatedMapSprite(),
  worldWidth: 0.55,
  shopOnly: true, // no aparece en los huecos del pasillo
  key: 'M',
  hint: 'Mで見る：存在を赤く示す',
  isOn: () => mapVisible,
};

function hasAnyMap() {
  return inventory.includes('mapa') || inventory.includes('mapaPlus');
}

let usedKey = false; // la llave ya abrió la puerta
let mapVisible = false; // el minimapa solo se ve si tenés un mapa y lo abrís con M

const items = []; // objetos colocados en el pasillo
const inventory = []; // nombres de los objetos recogidos
let toast = null; // mensaje temporal en pantalla { text, until }

// ─────────────────────────────────────────────────────────────
// APARICIÓN DE OBJETOS
// Cada objeto que todavía NO tenés está siempre esperándote en algún hueco
// más adelante. Si lo dejás pasar, desaparece y vuelve a aparecer en otro
// hueco al azar más adelante (respawnAhead). Recién cuando lo recogés deja
// de aparecer. Funciona igual para cualquier objeto de ITEM_TYPES.
// ─────────────────────────────────────────────────────────────
function spawnItem(type, fromColumn, toColumn) {
  const def = ITEM_TYPES[type];
  // Se arranca a buscar desde una columna al azar del rango, y se toma el primer hueco libre
  const start = fromColumn + Math.floor(Math.random() * Math.max(1, toColumn - fromColumn + 1));
  for (let cx = start; cx < start + 2000; cx += 1) {
    if (def.maxSpawnColumn && cx > def.maxSpawnColumn) return; // (la llave: nunca después de la puerta)
    if (!isNicheColumn(cx)) continue;
    if (items.some((other) => !other.picked && other.cellX === cx)) continue; // un objeto por hueco
    if (entity && entity.cellX === cx) continue; // ni donde hay una entidad
    const left = tileAt(cx, CORRIDOR_Y - 1) !== '#';
    const right = tileAt(cx, CORRIDOR_Y + 1) !== '#';
    if (!left && !right) continue;
    // Si el hueco está de los dos lados, se elige uno al azar
    const useLeft = left && (!right || Math.random() < 0.5);
    items.push({
      type,
      def,
      cellX: cx,
      row: useLeft ? CORRIDOR_Y - 1 : CORRIDOR_Y + 1,
      side: useLeft ? 'izquierda' : 'derecha',
      picked: false,
    });
    return;
  }
}

function updateItemSpawns() {
  const px = Math.floor(player.x);

  // Sacar los que ya se recogieron y los que quedaron atrás (el jugador no vuelve)
  for (let i = items.length - 1; i >= 0; i -= 1) {
    if (items[i].picked || items[i].cellX < px - 1) items.splice(i, 1);
  }

  for (const type of Object.keys(ITEM_TYPES)) {
    if (ITEM_TYPES[type].shopOnly) continue; // los de la tienda no aparecen en el pasillo
    if (type === 'mapa' && inventory.includes('mapaPlus')) continue; // el actualizado ya lo reemplaza
    if (inventory.includes(type)) continue; // ya lo tenés: no aparece más
    if (type === 'llave' && (doorPassed || usedKey)) continue; // la puerta ya se abrió
    if (type === 'escudo' && !doorPassed) continue; // recién después del paso 1000
    if (items.some((it) => it.type === type)) continue; // ya hay uno esperando adelante
    const def = ITEM_TYPES[type];
    if (!def.spawnedOnce) {
      // Primera aparición
      def.spawnedOnce = true;
      spawnItem(type, Math.max(def.minColumn, px + 3), Math.max(def.maxColumn || def.minColumn, px + 3));
    } else {
      // Lo dejaste pasar: reaparece más adelante
      spawnItem(type, px + def.respawnAhead[0], px + def.respawnAhead[1]);
    }
  }
}

// Los objetos "needsLight" solo se ven con la linterna prendida (y no en pleno parpadeo)
function isItemLit(item) {
  if (!item.def.needsLight) return true;
  return flashlight.on && flashlight.intensity > 0.5;
}

// Devuelve el objeto que el jugador está mirando de frente (y puede recoger)
function itemInView() {
  if (gameMode === 'tienda' || transition) return null;
  if (player.move) return null;
  for (const item of items) {
    if (item.picked || Math.floor(player.x) !== item.cellX) continue;
    if (!isItemLit(item)) continue; // en la oscuridad no se ve, no se puede recoger
    const look = LOOK_KEYS[item.row < CORRIDOR_Y ? 'KeyA' : 'KeyD'];
    if (player.lookTarget === look.angle && Math.abs(player.lookOffset - look.angle) < 0.2) {
      return item;
    }
  }
  return null;
}

function playPickupSound(type) {
  if (type === 'linterna') {
    // Metal que se levanta del piso + la linterna en la mano
    playSfx('linternaLevantar');
    playSfx('linternaManipular', { delay: 0.12 });
  } else if (type === 'mapa') {
    // Papel que se levanta + roce
    playSfx('mapaLevantar');
    playSfx('mapaManipular', { delay: 0.1, volumeScale: 0.8 });
  } else {
    playClicks([1400, 950], 0.12);
  }
}

function playClicks(frequencies, volume) {
  const ac = getAudioCtx();
  if (!ac) return;
  const now = ac.currentTime;
  frequencies.forEach((freq, i) => {
    const delay = i * 0.07;
    const osc = ac.createOscillator();
    osc.type = 'square';
    osc.frequency.value = freq;
    const gain = ac.createGain();
    gain.gain.setValueAtTime(0, now + delay);
    gain.gain.linearRampToValueAtTime(volume, now + delay + 0.003);
    gain.gain.exponentialRampToValueAtTime(0.001, now + delay + 0.05);
    osc.connect(gain).connect(ac.destination);
    osc.start(now + delay);
    osc.stop(now + delay + 0.06);
  });
}

function tryPickup() {
  const item = itemInView();
  if (!item) return;
  item.picked = true;
  inventory.push(item.type);
  playPickupSound(item.type);
  const hint = item.def.hint ? `（${item.def.hint}）` : '';
  toast = { text: `${item.def.name}を拾った${hint}`, until: performance.now() + 3000 };
}

// Devuelve el sprite del objeto oscurecido según la niebla. Se guarda en caché
// y solo se regenera cuando la oscuridad cambia de forma apreciable.
function getShadedSprite(item, darkness) {
  const level = Math.round(darkness * 40) / 40;
  if (item.shaded && item.shadedLevel === level) return item.shaded;
  const sprite = item.def.sprite;
  if (!item.shaded) {
    item.shaded = document.createElement('canvas');
    item.shaded.width = sprite.width;
    item.shaded.height = sprite.height;
  }
  const g = item.shaded.getContext('2d');
  g.globalCompositeOperation = 'source-over';
  g.clearRect(0, 0, sprite.width, sprite.height);
  g.drawImage(sprite, 0, 0);
  if (level > 0) {
    // Oscurecer solo donde hay dibujo (respeta la transparencia)
    g.globalCompositeOperation = 'source-atop';
    g.fillStyle = `rgba(0,0,0,${level})`;
    g.fillRect(0, 0, sprite.width, sprite.height);
  }
  item.shadedLevel = level;
  return item.shaded;
}

function drawItems() {
  const wallScale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const fogDistance = getFogDistance();
  const tanHalf = Math.tan(player.fov / 2);
  const viewAngle = player.angle + player.lookOffset;
  const fX = Math.cos(viewAngle);
  const fY = Math.sin(viewAngle);
  const rX = -Math.sin(viewAngle);
  const rY = Math.cos(viewAngle);
  const rayCount = zBuffer.length;
  if (rayCount === 0) return;

  for (const item of items) {
    if (item.picked || !isItemLit(item)) continue;

    // Posición relativa a la cámara: adelante (forward) y al costado (lateral)
    const relX = item.cellX + 0.5 - player.x;
    const relY = item.row + 0.5 - player.y;
    const forward = relX * fX + relY * fY;
    const lateral = relX * rX + relY * rY;
    if (forward < 0.15) continue; // detrás de la cámara

    const darkness = forward / fogDistance;
    if (darkness >= 1) continue;

    const sprite = item.def.sprite;
    const unit = wallScale / forward; // píxeles por casilla a esa distancia
    const w = item.def.worldWidth * unit;
    const h = w * (sprite.height / sprite.width);
    const centerX = (WIDTH / 2) * (1 + lateral / (forward * tanHalf));
    const floorY = horizon + unit / 2; // el piso a esa distancia
    const left = centerX - w / 2;
    const top = floorY - h;

    const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
    const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
    const colW = WIDTH / rayCount + 0.5 / DPR;

    // Versión oscurecida del sprite (se reutiliza entre cuadros; ctx.filter era muy lento)
    const shaded = getShadedSprite(item, darkness);
    for (let i = first; i <= last; i += 1) {
      if (zBuffer[i] < forward) continue; // hay una pared delante
      const x = (i / rayCount) * WIDTH;
      const u = (x - left) / w;
      if (u < 0 || u >= 1) continue;
      const srcX = Math.floor(u * shaded.width);
      ctx.drawImage(shaded, srcX, 0, 1, shaded.height, x, top, colW, h);
    }
  }
}

function drawInteraction() {
  // Indicación para recoger
  const item = itemInView();
  if (item) queuePrompt('E', `${item.def.name}を拾う`);

  // Mensaje temporal
  if (toast && performance.now() < toast.until) {
    const alpha = Math.min(1, (toast.until - performance.now()) / 500);
    ctx.textAlign = 'center';
    ctx.font = `18px ${UI_FONT}`;
    ctx.fillStyle = `rgba(255,255,255,${0.85 * alpha})`;
    ctx.fillText(toast.text, WIDTH / 2, HEIGHT * 0.18);
    ctx.textAlign = 'left';
  }

  drawInventory();
}

// ── Inventario (abajo a la izquierda) ──
// TAB lo oculta y lo vuelve a mostrar: cada casilla se desliza hacia la
// izquierda (una detrás de otra) con una curva suave y un pequeño rebote al
// volver. Oculto, queda una pestaña chiquita "TAB" en el borde.
const inventoryUi = { visible: true, progress: 1, lastTime: performance.now() };

function easeOutBack(t) {
  const c1 = 1.4;
  const c3 = c1 + 1;
  return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2);
}

function easeInCubic(t) {
  return t * t * t;
}

function drawInventory() {
  const now = performance.now();
  const dt = Math.min(0.1, (now - inventoryUi.lastTime) / 1000);
  inventoryUi.lastTime = now;
  // El progreso general avanza hacia 1 (visible) o 0 (oculto) en ~0.45 s
  const target = inventoryUi.visible ? 1 : 0;
  const speed = 1 / 0.45;
  if (inventoryUi.progress < target) inventoryUi.progress = Math.min(target, inventoryUi.progress + dt * speed);
  else if (inventoryUi.progress > target) inventoryUi.progress = Math.max(target, inventoryUi.progress - dt * speed);

  const count = inventory.length;
  const stagger = 0.12; // cada casilla arranca un poquito después que la anterior
  const span = 1 + stagger * Math.max(0, count - 1);

  // Pestaña "TAB" cuando está oculto (aparece a medida que se esconde)
  const tabShow = 1 - inventoryUi.progress;
  if (count > 0 && tabShow > 0.01) {
    const tx = -40 + 40 * easeInCubic(tabShow) + 0;
    const ty = HEIGHT - 70;
    ctx.fillStyle = 'rgba(8,2,2,0.75)';
    ctx.fillRect(tx, ty, 40, 46);
    ctx.strokeStyle = 'rgba(120,10,10,0.6)';
    ctx.strokeRect(tx, ty, 40, 46);
    ctx.font = `bold 11px ${UI_FONT}`;
    ctx.textAlign = 'center';
    ctx.fillStyle = 'rgba(233,225,212,0.8)';
    ctx.fillText('TAB', tx + 20, ty + 22);
    ctx.fillText('▸', tx + 20, ty + 36);
    ctx.textAlign = 'left';
  }

  inventory.forEach((type, i) => {
    // Progreso propio de esta casilla (escalonado)
    const local = Math.max(0, Math.min(1, (inventoryUi.progress * span - i * stagger)));
    if (local <= 0) return;
    const shown = inventoryUi.visible ? easeOutBack(local) : easeInCubic(local);
    const sprite = ITEM_TYPES[type].sprite;
    const x = 24 - (1 - shown) * 200;
    const y = HEIGHT - 70 - i * 56;
    ctx.fillStyle = 'rgba(0,0,0,0.45)';
    ctx.fillRect(x, y, 150, 46);
    // Ícono ajustado para entrar en la caja (máx. 108 x 40)
    const scale = Math.min(108 / sprite.width, 40 / sprite.height);
    const iw = sprite.width * scale;
    const ih = sprite.height * scale;
    ctx.drawImage(sprite, x + 6 + (108 - iw) / 2, y + 3 + (40 - ih) / 2, iw, ih);

    const def = ITEM_TYPES[type];
    if (def.key) {
      // Tecla y estado del objeto (ON / OFF)
      const on = def.isOn();
      ctx.font = `bold 14px ${UI_FONT}`;
      ctx.textAlign = 'center';
      ctx.fillStyle = on ? '#ffe9a8' : 'rgba(255,255,255,0.55)';
      ctx.fillText(def.key, x + 132, y + 21);
      ctx.font = `10px ${UI_FONT}`;
      ctx.fillText(on ? 'ON' : 'OFF', x + 132, y + 36);
      ctx.textAlign = 'left';
    }
  });
}

function toggleFlashlight() {
  if (!inventory.includes('linterna')) return;
  // Con batería (después de los 1000 pasos): no prende si está recargando o vacía
  if (!flashlight.on && !batteryCanTurnOn()) {
    battery.denyUntil = performance.now() + 700;
    playClicks([220, 160], 0.08); // clic seco: no hay batería
    return;
  }
  flashlight.on = !flashlight.on;
  flashlight.intensity = 1;
  flashlight.flickerUntil = 0;
  if (flashlight.on) {
    // Clic del botón + chispa del foco al encender + zumbido
    playSfx('linternaPrender');
    playSfx('linternaChispa', { delay: 0.06, volumeScale: 0.7 });
    startHum();
  } else {
    playSfx('linternaApagar');
    stopHum();
  }
}

function updateFlashlight() {
  if (!flashlight.on) return;
  const now = performance.now();
  if (now < flashlight.flickerUntil) {
    // Durante un parpadeo la luz tiembla, con chisporroteos del foco
    const wasBright = flashlight.intensity > 0.7;
    flashlight.intensity = Math.random() < 0.5 ? 0.15 + Math.random() * 0.3 : 0.8;
    if (wasBright && flashlight.intensity < 0.5 && Math.random() < 0.3) playSfx('linternaChispa');
    updateHum(flashlight.intensity);
    return;
  }
  if (flashlight.intensity !== 1) updateHum(1);
  flashlight.intensity = 1;
  // Probabilidad de parpadeo por cuadro: baja, y sube con la tensión
  if (Math.random() < 0.0015 + getTension() * 0.008) {
    flashlight.flickerUntil = now + 80 + Math.random() * 280;
    playSfx('linternaChispa', { volumeScale: 1.3 });
  }
}

function drawLighting() {
  if (gameMode === 'tienda') return;
  // Al abrir la puerta de la tienda, la luz que entra va borrando la oscuridad
  const doorLight = typeof doorAnim === 'number' && !doorPassed ? doorAnim : 0;
  if (doorLight >= 1) return;
  const ambient = Math.min(0.95, AMBIENT_DARKNESS + getTension() * AMBIENT_DARKNESS_TENSION) * (1 - doorLight);
  const cx = WIDTH / 2;
  const cy = HEIGHT / 2 + player.bob * 0.6; // el haz se mueve un poco al caminar
  const radius = Math.min(WIDTH, HEIGHT) * FLASHLIGHT_RADIUS * (0.9 + 0.1 * flashlight.intensity);

  ctx.save();
  if (!flashlight.on) {
    // Penumbra pareja con viñeta en los bordes
    const vignette = ctx.createRadialGradient(cx, cy, radius * 0.4, cx, cy, Math.hypot(WIDTH, HEIGHT) / 2);
    vignette.addColorStop(0, `rgba(0,0,0,${ambient * 0.85})`);
    vignette.addColorStop(1, `rgba(0,0,0,${Math.min(1, ambient + 0.25)})`);
    ctx.fillStyle = vignette;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  } else {
    // Oscuridad con un "agujero" de luz en el centro
    const i = flashlight.intensity;
    const outside = Math.min(1, ambient + 0.2);
    const dark = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius);
    dark.addColorStop(0, `rgba(0,0,0,${(1 - i) * outside})`);
    dark.addColorStop(0.6, `rgba(0,0,0,${(1 - i * 0.85) * outside})`);
    dark.addColorStop(1, `rgba(0,0,0,${outside})`);
    ctx.fillStyle = dark;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);

    // Tinte cálido de la lámpara
    ctx.globalCompositeOperation = 'lighter';
    const warm = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius);
    warm.addColorStop(0, `rgba(255,220,160,${0.12 * i})`);
    warm.addColorStop(1, 'rgba(255,220,160,0)');
    ctx.fillStyle = warm;
    ctx.fillRect(cx - radius, cy - radius, radius * 2, radius * 2);
  }
  ctx.restore();
}

// El minimapa muestra una ventana del pasillo que se desplaza con el jugador
const MINIMAP_COLS = 24;
const MINIMAP_BEHIND = 6; // columnas visibles detrás del jugador

function toggleMap() {
  if (!hasAnyMap()) return;
  mapVisible = !mapVisible;
  if (mapVisible) {
    // Desplegar: roce en la mano + hoja que se abre
    playSfx('mapaManipular', { volumeScale: 0.6 });
    playSfx('mapaAbrir', { delay: 0.05 });
  } else {
    // Plegar: dos dobleces rápidos
    playSfx('mapaCerrar');
    playSfx('mapaCerrar', { delay: 0.13, volumeScale: 0.6 });
  }
}

function drawMinimap() {
  if (!mapVisible || !hasAnyMap() || gameMode === 'tienda') return;
  const minimapSize = 160;
  const cell = minimapSize / MINIMAP_COLS;
  const startCol = Math.floor(player.x) - MINIMAP_BEHIND;

  ctx.fillStyle = 'rgba(0,0,0,0.42)';
  ctx.fillRect(20, 20, minimapSize + 18, MAP_H * cell + 18);

  for (let y = 0; y < MAP_H; y += 1) {
    for (let i = 0; i < MINIMAP_COLS; i += 1) {
      const tile = tileAt(startCol + i, y);
      ctx.fillStyle = tile === '#' ? '#dfe4dc' : tile === 'D' ? '#c8873a' : '#111612';
      ctx.fillRect(28 + i * cell, 28 + y * cell, cell - 1, cell - 1);
    }
  }

  // Puntos amarillos: objetos sin recoger en los huecos (laten suavemente)
  const pulse = 0.8 + 0.2 * Math.sin(performance.now() / 250);
  for (const item of items) {
    if (item.picked) continue;
    const col = item.cellX - startCol;
    if (col < 0 || col >= MINIMAP_COLS) continue;
    const ix = 28 + (col + 0.5) * cell - 0.5;
    const iy = 28 + (item.row + 0.5) * cell - 0.5;
    ctx.fillStyle = `rgba(255,214,10,${0.35 * pulse})`;
    ctx.beginPath();
    ctx.arc(ix, iy, cell * 0.75, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = `rgba(255,214,10,${pulse})`;
    ctx.beginPath();
    ctx.arc(ix, iy, Math.max(1.8, cell * 0.32), 0, Math.PI * 2);
    ctx.fill();
  }

  // Mapa actualizado: entidades en rojo parpadeante
  const upgraded = inventory.includes('mapaPlus');
  if (upgraded) drawMinimapThreats(startCol, cell, minimapSize);

  // Vos: rojo en el mapa común; blanco en el actualizado (para no confundirte con las entidades)
  const meColor = upgraded ? '#ffffff' : '#ff4d4d';
  const px = 28 + (player.x - startCol) * cell;
  const py = 28 + player.y * cell;
  ctx.fillStyle = meColor;
  ctx.beginPath();
  ctx.arc(px, py, 4, 0, Math.PI * 2);
  ctx.fill();

  ctx.strokeStyle = meColor;
  ctx.beginPath();
  ctx.moveTo(px, py);
  const viewAngle = player.angle + player.lookOffset;
  ctx.lineTo(px + Math.cos(viewAngle) * 12, py + Math.sin(viewAngle) * 12);
  ctx.stroke();
}

// Posiciones de todas las entidades activas (en coordenadas del pasillo)
function activeThreats() {
  const list = [];
  if (entity && !entity.fading) list.push({ x: entity.cellX + 0.5, y: entity.row + 0.5 });
  if (watcher) list.push({ x: watcher.cellX + 0.5, y: CORRIDOR_Y - 0.5 });
  if (stalker && !stalker.fading) list.push({ x: player.x - stalker.dist, y: CORRIDOR_Y + 0.5 });
  if (runner) list.push({ x: runner.x, y: CORRIDOR_Y + 0.5 });
  return list;
}

function drawMinimapThreats(startCol, cell, minimapSize) {
  const now = performance.now();
  const blink = 0.5 + 0.5 * Math.sin(now / 110); // parpadeo rápido y llamativo
  const left = 28;
  const right = 28 + MINIMAP_COLS * cell;
  for (const t of activeThreats()) {
    const col = t.x - startCol;
    const y = 28 + t.y * cell;
    if (col >= 0 && col < MINIMAP_COLS) {
      const x = 28 + col * cell;
      ctx.fillStyle = `rgba(255,20,30,${0.25 + 0.35 * blink})`;
      ctx.beginPath();
      ctx.arc(x, y, cell * (1 + blink * 0.6), 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = `rgba(255,${40 + 60 * blink},${40 + 60 * blink},${0.6 + 0.4 * blink})`;
      ctx.beginPath();
      ctx.arc(x, y, Math.max(2.5, cell * 0.45), 0, Math.PI * 2);
      ctx.fill();
    } else {
      // Fuera del mapa: flecha roja en el borde (detrás = izquierda, adelante = derecha)
      const behind = col < 0;
      const ax = behind ? left - 4 : right + 4;
      const dir = behind ? -1 : 1;
      ctx.fillStyle = `rgba(255,30,40,${0.4 + 0.6 * blink})`;
      ctx.beginPath();
      ctx.moveTo(ax + dir * 8, y);
      ctx.lineTo(ax - dir * 2, y - 7);
      ctx.lineTo(ax - dir * 2, y + 7);
      ctx.closePath();
      ctx.fill();
      ctx.font = `bold 11px ${UI_FONT}`;
      ctx.textAlign = behind ? 'left' : 'right';
      ctx.fillText(behind ? '後ろ！' : '前', behind ? left : right, 28 + MAP_H * cell + 14);
      ctx.textAlign = 'left';
    }
  }
}

function drawCrosshair() {
  const cx = WIDTH / 2;
  const cy = HEIGHT / 2 + player.bob * 0.35;
  ctx.strokeStyle = 'rgba(255,255,255,0.75)';
  ctx.lineWidth = 1.2;
  ctx.beginPath();
  ctx.moveTo(cx - 10, cy);
  ctx.lineTo(cx + 10, cy);
  ctx.moveTo(cx, cy - 10);
  ctx.lineTo(cx, cy + 10);
  ctx.stroke();
}

function drawHud() {
  if (gameMode === 'tienda') return;
  ctx.fillStyle = 'rgba(255,255,255,0.8)';
  ctx.font = `18px ${UI_FONT}`;
  ctx.textAlign = 'right';
  ctx.fillText(`${player.step} 歩`, WIDTH - 24, 36);
  ctx.textAlign = 'left';

  // Aviso discreto cuando hay un hueco al costado (solo mirando al frente)
  if (player.lookTarget !== 0) return;
  const openings = sideOpenings();
  ctx.fillStyle = 'rgba(255,255,255,0.55)';
  ctx.font = `16px ${UI_FONT}`;
  if (openings.left) {
    ctx.textAlign = 'left';
    ctx.fillText('◀ A', 24, HEIGHT / 2 + 6);
  }
  if (openings.right) {
    ctx.textAlign = 'right';
    ctx.fillText('D ▶', WIDTH - 24, HEIGHT / 2 + 6);
  }
  ctx.textAlign = 'left';
}

// ─────────────────────────────────────────────────────────────
// ENTIDADES
// De vez en cuando aparece una entidad en un hueco unos pasos adelante.
//  - Mirarla sin luz por mucho tiempo, o quedarse quieto al lado de su hueco,
//    hace que te atrape.
//  - Para evitarla: volver la vista al pasillo (soltar A / D) y seguir caminando.
//  - Con la linterna prendida, alumbrarla (mirarla) la desvanece.
//
// Cada TIPO de entidad tiene su propia imagen, su propio sonido de tensión
// (mientras está cerca) y su propio susto (imagen + grito al atraparte).
// Todos los sonidos se generan por código (Web Audio, anda con file://) y se
// ubican a izquierda o derecha según dónde esté la entidad.
//
// Para agregar una entidad nueva: sumá un objeto a ENTITY_TYPES. Si no le
// das "presence" / "scare" propios, se le genera automáticamente un sonido y
// un susto únicos a partir del nombre del archivo.
// ─────────────────────────────────────────────────────────────
const ENTITY_MIN_STEPS = 12; // pasos antes de que pueda aparecer la primera
const ENTITY_COOLDOWN = [14, 30]; // segundos entre apariciones (se acorta con la tensión)
const ENTITY_GAZE_LIMIT = 1.3; // segundos mirándola sin luz antes de que ataque
const ENTITY_LINGER_LIMIT = 3.5; // segundos quieto al lado de su hueco antes de que ataque
const ENTITY_FADE_OUT = 0.9; // segundos que tarda en desvanecerse con la luz

const entitySprites = [];

// Copia de la imagen con los bordes difuminados, para que el fondo de la imagen
// original no se vea como un cuadrado (la Muñeca y la Sombra usan sus imágenes
// originales, con fondo). Sin leer píxeles: anda con file://.
function createMaskedSprite(img) {
  const scale = Math.min(1, 512 / Math.max(img.naturalWidth, img.naturalHeight));
  const w = Math.round(img.naturalWidth * scale);
  const h = Math.round(img.naturalHeight * scale);
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  const g = c.getContext('2d');
  g.drawImage(img, 0, 0, w, h);
  g.globalCompositeOperation = 'destination-in';
  // Máscara elíptica que llega a transparente antes de los bordes (sin "cuadrado" visible)
  g.save();
  g.translate(w / 2, h * 0.46);
  g.scale(w / 2, h / 2);
  const mask = g.createRadialGradient(0, 0, 0.35, 0, 0, 0.98);
  mask.addColorStop(0, 'rgba(0,0,0,1)');
  mask.addColorStop(0.55, 'rgba(0,0,0,0.75)');
  mask.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = mask;
  g.fillRect(-1, -1, 2, 2);
  g.restore();
  return c;
}

let entity = null;
let nextEntityAt = performance.now() + randomBetween(ENTITY_COOLDOWN) * 1000;
let gameOver = null;

function randomBetween([min, max]) {
  return min + Math.random() * (max - min);
}

function entitySideAngle(e) {
  return e.row < CORRIDOR_Y ? LOOK_KEYS.KeyA.angle : LOOK_KEYS.KeyD.angle;
}

function spawnEntity(forcedTypeId) {
  const pool = forcedTypeId ? entitySprites.filter((s) => s.type.id === forcedTypeId) : entitySprites;
  if (pool.length === 0) return false;
  const px = Math.floor(player.x);
  const candidates = [];
  for (let cx = px + 2; cx <= px + 7; cx += 1) {
    if (!isNicheColumn(cx)) continue;
    if (items.some((it) => !it.picked && it.cellX === cx)) continue; // no ocupar huecos con objetos
    if (player.hide && player.hide.cellX === cx) continue; // ni donde estás escondido
    for (const row of [CORRIDOR_Y - 1, CORRIDOR_Y + 1]) {
      if (tileAt(cx, row) !== '#') candidates.push({ cx, row });
    }
  }
  if (candidates.length === 0) return false;

  const spot = candidates[Math.floor(Math.random() * candidates.length)];
  const look = pool[Math.floor(Math.random() * pool.length)];
  entity = {
    type: look.type,
    cellX: spot.cx,
    row: spot.row,
    def: { sprite: look.canvas },
    img: look.img,
    height: look.type.height,
    elevation: look.type.elevation,
    alpha: 1, // solo baja al deshacerse con la luz (cuántas tiras quedan), nunca su opacidad
    fading: false,
    gaze: 0,
    linger: 0,
    danger: 0,
    lastBeat: 0,
  };
  startEntityAudio(entity);
  playSfx('entidadCrujido');
  return true;
}

function removeEntity() {
  stopEntityAudio();
  entity = null;
  const shorten = 1 - getTension() * 0.5; // con más tensión aparecen más seguido
  nextEntityAt = performance.now() + randomBetween(ENTITY_COOLDOWN) * shorten * spawnWaitFactor() * 1000;
}

function updateEntities(dt) {
  if (gameOver) return;
  const now = performance.now();

  if (!entity) {
    if (player.step >= ENTITY_MIN_STEPS && now >= nextEntityAt && !player.move && !entitySpawnBlocked()) {
      if (!spawnEntity()) nextEntityAt = now + 1500; // no había hueco libre: probar en un rato
    }
    return;
  }

  const e = entity;
  const px = Math.floor(player.x);
  if (px > e.cellX + 2) {
    removeEntity(); // quedó atrás
    return;
  }

  if (e.fading) {
    e.alpha -= dt / ENTITY_FADE_OUT;
    e.danger = Math.max(0, e.danger - dt * 2);
    if (e.alpha <= 0) {
      removeEntity();
      return;
    }
    updateEntityAudio(e);
    return;
  }


  const adjacent = px === e.cellX && !player.move && !player.hide;
  const side = entitySideAngle(e);
  const looking = adjacent && player.lookTarget === side && Math.abs(player.lookOffset - side) < 0.35;
  const lit = flashlight.on && flashlight.intensity > 0.5;

  if (looking && lit) {
    // La luz la desvanece
    e.fading = true;
    e.gaze = 0;
    e.linger = 0;
    playBanishSound();
    return;
  }

  e.gaze = looking ? e.gaze + dt : Math.max(0, e.gaze - dt * 1.5);
  e.linger = adjacent ? e.linger + dt : Math.max(0, e.linger - dt * 2);

  const tension = getTension();
  const gazeLimit = ENTITY_GAZE_LIMIT - tension * 0.4;
  const lingerLimit = ENTITY_LINGER_LIMIT - tension * 1.0;
  e.looking = looking;
  e.danger = Math.min(1, Math.max(e.gaze / gazeLimit, e.linger / lingerLimit));

  if (e.gaze >= gazeLimit || e.linger >= lingerLimit) {
    killPlayer(e);
    return;
  }
  updateEntityAudio(e);
}

// Posición de la entidad respecto de la cámara
function entityView(e) {
  const viewAngle = player.angle + player.lookOffset;
  const relX = e.cellX + 0.5 - player.x;
  const relY = e.row + 0.5 - player.y;
  return {
    forward: relX * Math.cos(viewAngle) + relY * Math.sin(viewAngle),
    lateral: relX * -Math.sin(viewAngle) + relY * Math.cos(viewAngle),
  };
}

function drawEntities() {
  const e = entity;
  if (!e || zBuffer.length === 0) return;

  const { forward, lateral } = entityView(e);
  if (forward < 0.15) return;
  const darkness = forward / getFogDistance();
  if (darkness >= 1) return;

  const wallScale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const tanHalf = Math.tan(player.fov / 2);
  const rayCount = zBuffer.length;

  const shaded = getShadedSprite(e, darkness);
  const unit = wallScale / forward;
  const h = e.height * unit;
  const w = h * (shaded.width / shaded.height);
  const centerX = (WIDTH / 2) * (1 + lateral / (forward * tanHalf));
  const bottom = horizon + unit / 2 - e.elevation * unit;
  const top = bottom - h;
  const left = centerX - w / 2;
  const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;

  // Con peligro la imagen "se rompe" (columnas corridas); al desvanecerse se desintegra
  const glitch = e.danger;
  const bandShift = glitch > 0.2 && Math.random() < glitch * 0.5 ? (Math.random() - 0.5) * glitch * 0.25 : 0;

  for (let i = first; i <= last; i += 1) {
    if (zBuffer[i] < forward) continue;
    // Al alumbrarla se deshace en tiras (cada vez faltan más columnas), siempre a opacidad completa
    if (e.fading && Math.random() > e.alpha) continue;
    const x = (i / rayCount) * WIDTH;
    let u = (x - left) / w + bandShift;
    if (glitch > 0.4 && Math.random() < glitch * 0.08) u += (Math.random() - 0.5) * 0.2;
    if (u < 0 || u >= 1) continue;
    const srcX = Math.floor(u * shaded.width);
    ctx.drawImage(shaded, srcX, 0, 1, shaded.height, x, top, colW, h);
  }
}

// Efectos de pantalla cuando hay peligro: viñeta roja que late y estática
function drawEntityEffects() {
  const e = entity;
  if (!e || e.danger <= 0.05) return;
  const d = e.danger;
  const beat = 0.6 + 0.4 * Math.sin(performance.now() / (120 - d * 60));
  const vignette = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, Math.min(WIDTH, HEIGHT) * 0.25, WIDTH / 2, HEIGHT / 2, Math.hypot(WIDTH, HEIGHT) / 2);
  vignette.addColorStop(0, 'rgba(120,0,0,0)');
  vignette.addColorStop(1, `rgba(120,0,0,${0.55 * d * beat})`);
  ctx.fillStyle = vignette;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);

  const lines = Math.floor(d * 14);
  for (let i = 0; i < lines; i += 1) {
    ctx.fillStyle = `rgba(255,255,255,${Math.random() * 0.08 * d})`;
    ctx.fillRect(0, Math.random() * HEIGHT, WIDTH, 1 + Math.random() * 2);
  }
}

// ═════════════════════════════════════════════════════════════
// AUDIO DE LAS ENTIDADES
// ═════════════════════════════════════════════════════════════
let entityAudio = null;

// Utilidades de síntesis
function makeNoise(ac) {
  const n = ac.createBufferSource();
  n.buffer = noiseBuffer;
  n.loop = true;
  return n;
}

function makeOsc(ac, type, freq) {
  const o = ac.createOscillator();
  o.type = type;
  o.frequency.value = freq;
  return o;
}

function makeFilter(ac, type, freq, q = 1) {
  const f = ac.createBiquadFilter();
  f.type = type;
  f.frequency.value = freq;
  f.Q.value = q;
  return f;
}

function makeGain(ac, value) {
  const g = ac.createGain();
  g.gain.value = value;
  return g;
}

function makeDistortion(ac, amount) {
  const shaper = ac.createWaveShaper();
  const curve = new Float32Array(1024);
  for (let i = 0; i < curve.length; i += 1) {
    const x = (i / (curve.length - 1)) * 2 - 1;
    curve[i] = ((1 + amount) * x) / (1 + amount * Math.abs(x));
  }
  shaper.curve = curve;
  return shaper;
}

// Nota con envolvente (para melodías, campanas, risas, etc.)
function playTone(ac, out, { type = 'sine', freq, start, duration, volume, attack = 0.005, endFreq = null }) {
  const o = makeOsc(ac, type, freq);
  if (endFreq) o.frequency.exponentialRampToValueAtTime(endFreq, start + duration);
  const g = ac.createGain();
  g.gain.setValueAtTime(0, start);
  g.gain.linearRampToValueAtTime(volume, start + attack);
  g.gain.exponentialRampToValueAtTime(0.0008, start + duration);
  o.connect(g).connect(out);
  o.start(start);
  o.stop(start + duration + 0.05);
  return o;
}

function startEntityAudio(e) {
  const ac = getAudioCtx();
  if (!ac || entityAudio) return;
  const master = makeGain(ac, 0);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) master.connect(panner).connect(ac.destination);
  else master.connect(ac.destination);
  // Cada tipo arma sus propias capas de sonido sobre "master"
  const layer = e.type.presence(ac, master);
  entityAudio = { master, panner, layer };
}

function updateEntityAudio(e) {
  if (!entityAudio) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  const now = performance.now();
  const a = entityAudio;

  // Volumen según cercanía; ubicación izquierda / derecha según la vista
  const near = Math.max(0, 1 - Math.abs(e.cellX + 0.5 - player.x) / 7);
  a.master.gain.setTargetAtTime(0.34 * near * near * Math.max(0, e.alpha), t, 0.1);
  if (a.panner) {
    const { forward, lateral } = entityView(e);
    const pan = lateral / Math.max(0.6, Math.hypot(forward, lateral));
    a.panner.pan.setTargetAtTime(Math.max(-1, Math.min(1, pan)), t, 0.05);
  }

  a.layer.update(e, t, now);

  // Latidos (comunes a todas): se aceleran con el peligro
  if (e.danger > 0.12) {
    const interval = (1.0 - e.danger * 0.6) * 1000;
    if (now - e.lastBeat > interval) {
      e.lastBeat = now;
      playHeartbeat(0.4 + e.danger * 0.6);
    }
  }
}

function stopEntityAudio() {
  if (!entityAudio) return;
  const ac = getAudioCtx();
  const a = entityAudio;
  entityAudio = null;
  a.master.gain.cancelScheduledValues(ac.currentTime);
  a.master.gain.setTargetAtTime(0, ac.currentTime, 0.12);
  a.layer.sources.forEach((s) => {
    try {
      s.stop(ac.currentTime + 0.8);
    } catch (err) {
      // ya estaba detenido
    }
  });
}

function playHeartbeat(volume) {
  const ac = getAudioCtx();
  if (!ac) return;
  const now = ac.currentTime;
  [0, 0.17].forEach((delay, i) => {
    playTone(ac, ac.destination, {
      freq: 75,
      endFreq: 38,
      start: now + delay,
      duration: 0.18,
      volume: volume * (i === 0 ? 0.55 : 0.4),
      attack: 0.01,
    });
  });
}

// Al alumbrarla: un chillido que cae de tono y un soplido que se apaga
function playBanishSound() {
  const ac = getAudioCtx();
  if (!ac) return;
  const now = ac.currentTime;

  const o = makeOsc(ac, 'sawtooth', 950);
  o.frequency.exponentialRampToValueAtTime(55, now + 1.1);
  const bp = makeFilter(ac, 'bandpass', 1800, 3);
  bp.frequency.exponentialRampToValueAtTime(200, now + 1.1);
  const g = makeGain(ac, 0);
  g.gain.linearRampToValueAtTime(0.18, now + 0.05);
  g.gain.exponentialRampToValueAtTime(0.001, now + 1.2);
  o.connect(bp).connect(g).connect(ac.destination);
  o.start(now);
  o.stop(now + 1.25);

  const n = makeNoise(ac);
  const hp = makeFilter(ac, 'highpass', 5000);
  hp.frequency.exponentialRampToValueAtTime(150, now + 1.0);
  const ng = makeGain(ac, 0.25);
  ng.gain.exponentialRampToValueAtTime(0.001, now + 1.0);
  n.connect(hp).connect(ng).connect(ac.destination);
  n.start(now);
  n.stop(now + 1.05);
}

// ─────────────────────────────────────────────────────────────
// VOZ SINTETIZADA PARA GRITOS
// Fuente de voz (cuerdas vocales) + filtros de vocales (formantes) que pueden
// cambiar durante el grito, con temblor natural de tono (jitter), vibrato,
// soplo de aire y "aspereza" (modulación de 40-110 Hz: es lo que hace que un
// grito real resulte tan incómodo de escuchar).
// ─────────────────────────────────────────────────────────────
const VOWELS = {
  // [frecuencia, Q, ganancia] de los tres primeros formantes
  a: [[800, 7, 1], [1200, 9, 0.6], [2800, 11, 0.3]],
  e: [[500, 7, 1], [1900, 11, 0.55], [2600, 11, 0.35]],
  i: [[300, 7, 1], [2300, 13, 0.75], [3100, 13, 0.45]],
  o: [[450, 7, 1], [800, 9, 0.5], [2600, 11, 0.15]],
  u: [[330, 7, 1], [700, 9, 0.3], [2400, 11, 0.1]],
};

// pitch: [[segundos, Hz], ...]  vowels: [[segundos, 'a'], ...]
function screamVoice(ac, dest, opts) {
  const {
    start,
    duration,
    pitch,
    vowels,
    volume = 0.4,
    wave = 'sawtooth',
    detuneCents = 0,
    jitter = 0.03, // inestabilidad del tono (proporción)
    vibratoRate = 6,
    vibratoCents = 40,
    roughRate = 70, // aspereza
    roughDepth = 0.5,
    breath = 0.15, // aire mezclado con la voz
    attack = 0.03,
    formantShift = 1, // >1 = tracto vocal más corto (voz de mujer: ~1.18)
  } = opts;
  const end = start + duration;

  const osc = makeOsc(ac, wave, pitch[0][1]);
  osc.detune.value = detuneCents;
  osc.frequency.setValueAtTime(pitch[0][1], start);
  pitch.slice(1).forEach(([t, f]) => osc.frequency.linearRampToValueAtTime(f, start + t));

  const vib = makeOsc(ac, 'sine', vibratoRate);
  const vibDepth = makeGain(ac, vibratoCents);
  vib.connect(vibDepth).connect(osc.detune);

  const jitterNoise = makeNoise(ac);
  const jitterLp = makeFilter(ac, 'lowpass', 22);
  const jitterDepth = makeGain(ac, jitter * 2400);
  jitterNoise.connect(jitterLp).connect(jitterDepth).connect(osc.detune);

  const breathNoise = makeNoise(ac);
  const breathGain = makeGain(ac, breath);
  breathNoise.connect(breathGain);

  const sum = makeGain(ac, 1);
  VOWELS[vowels[0][1]].forEach(([freq, q, gain], k) => {
    const f = makeFilter(ac, 'bandpass', freq * formantShift, q);
    const g = makeGain(ac, gain * 3);
    f.frequency.setValueAtTime(freq * formantShift, start);
    g.gain.setValueAtTime(gain * 3, start);
    vowels.slice(1).forEach(([t, v]) => {
      const [nf, , ng] = VOWELS[v][k];
      f.frequency.linearRampToValueAtTime(nf * formantShift, start + t);
      g.gain.linearRampToValueAtTime(ng * 3, start + t);
    });
    osc.connect(f);
    breathGain.connect(f);
    f.connect(g).connect(sum);
  });

  // Aspereza: la voz "vibra" en amplitud muy rápido
  const rough = makeGain(ac, 1 - roughDepth / 2);
  const roughLfo = makeOsc(ac, 'sine', roughRate);
  const roughAmount = makeGain(ac, roughDepth / 2);
  roughLfo.connect(roughAmount).connect(rough.gain);

  const env = makeGain(ac, 0);
  env.gain.setValueAtTime(0, start);
  env.gain.linearRampToValueAtTime(volume, start + attack);
  env.gain.setValueAtTime(volume, end - duration * 0.25);
  env.gain.exponentialRampToValueAtTime(0.001, end);
  sum.connect(rough).connect(env).connect(dest);

  [osc, vib, jitterNoise, breathNoise, roughLfo].forEach((s) => {
    s.start(start);
    s.stop(end + 0.05);
  });
}

// Limitador: evita que los gritos saturen los parlantes
function makeLimiter(ac) {
  const c = ac.createDynamicsCompressor();
  c.threshold.value = -6;
  c.knee.value = 0;
  c.ratio.value = 20;
  c.attack.value = 0.002;
  c.release.value = 0.15;
  c.connect(ac.destination);
  return c;
}

// Distorsión "de juguete roto": cuantiza la onda en pocos escalones
function makeCrusher(ac, steps) {
  const shaper = ac.createWaveShaper();
  const curve = new Float32Array(2048);
  for (let i = 0; i < curve.length; i += 1) {
    const x = (i / (curve.length - 1)) * 2 - 1;
    curve[i] = Math.round(x * steps) / steps;
  }
  shaper.curve = curve;
  return shaper;
}

// ── Recursos comunes para los gritos (voz de mujer y sonidos inquietantes) ──
const FEMALE = 1.18; // corrimiento de formantes: voz de mujer

// Inhalación entrecortada antes de gritar (como un sollozo que agarra aire)
function sobIntake(ac, out, start, duration, volume) {
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 900, 1.2);
  bp.frequency.setValueAtTime(700, start);
  bp.frequency.linearRampToValueAtTime(2200, start + duration);
  const g = makeGain(ac, 0);
  const chop = makeOsc(ac, 'square', 11);
  const chopDepth = makeGain(ac, volume * 0.5);
  chop.connect(chopDepth).connect(g.gain);
  g.gain.setValueAtTime(volume * 0.5, start);
  g.gain.setValueAtTime(0, start + duration);
  n.connect(bp).connect(g).connect(out);
  n.start(start);
  n.stop(start + duration + 0.02);
  chop.start(start);
  chop.stop(start + duration + 0.02);
}

// Sollozos ahogados de mujer: "ah... ah... ah"
function chokedSobs(ac, out, start, count, volume) {
  for (let i = 0; i < count; i += 1) {
    const st = start + i * (0.22 + Math.random() * 0.08);
    const f = 520 - i * 45;
    screamVoice(ac, out, {
      start: st,
      duration: 0.16,
      pitch: [[0, f], [0.16, f * 0.78]],
      vowels: [[0, 'a'], [0.16, 'o']],
      volume: volume * (1 - i * 0.18),
      attack: 0.01,
      vibratoRate: 9,
      vibratoCents: 40,
      jitter: 0.06,
      roughRate: 60,
      roughDepth: 0.6,
      breath: 0.55,
      formantShift: FEMALE,
    });
  }
}

// ─────────────────────────────────────────────────────────────
// TIPO 1: LA MUÑECA (Entidad1.png)
// Tensión: una caja de música desafinada que se va "quedando sin cuerda",
// risitas infantiles entrecortadas y castañeteo de dientes cuando hay peligro.
// Susto: destello blanco, la cara se abalanza de golpe y la pantalla parpadea
// en negativo; chillido agudo entrecortado con risa distorsionada.
// ─────────────────────────────────────────────────────────────
const MUNECA_MELODY = [76, 79, 81, 79, 76, 72, 74, 76, 74, 71, 67, 69, 71, 72, 71, 69]; // notas MIDI

function midiToFreq(m) {
  return 440 * Math.pow(2, (m - 69) / 12);
}

function playGiggle(ac, out, start, volume, pitch = 1) {
  // "Je-je-je": voz chillona (formante) con pulsos rápidos
  const pulses = 4 + Math.floor(Math.random() * 3);
  for (let i = 0; i < pulses; i += 1) {
    const t = start + i * (0.11 + Math.random() * 0.03);
    const base = (330 + Math.random() * 60) * pitch * (1 - i * 0.03);
    const o = makeOsc(ac, 'sawtooth', base);
    o.frequency.exponentialRampToValueAtTime(base * 0.82, t + 0.08);
    const f1 = makeFilter(ac, 'bandpass', 1100 * pitch, 6);
    const f2 = makeFilter(ac, 'bandpass', 2700 * pitch, 8);
    const g = ac.createGain();
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(volume, t + 0.012);
    g.gain.exponentialRampToValueAtTime(0.0008, t + 0.09);
    o.connect(f1).connect(g);
    o.connect(f2).connect(g);
    g.connect(out);
    o.start(t);
    o.stop(t + 0.12);
  }
}

function presenceMuneca(ac, out) {
  const now = ac.currentTime;
  const musicBox = makeGain(ac, 0.5);
  const giggleBus = makeGain(ac, 0.9);
  musicBox.connect(out);
  giggleBus.connect(out);

  // Castañeteo de dientes: clics de ruido agudo, pulsados rápido
  const chatterNoise = makeNoise(ac);
  const chatterHp = makeFilter(ac, 'highpass', 3200);
  const chatterGain = makeGain(ac, 0);
  const chatterAm = makeGain(ac, 0);
  const chatterLfo = makeOsc(ac, 'square', 22);
  const chatterDepth = makeGain(ac, 0.5);
  chatterLfo.connect(chatterDepth).connect(chatterAm.gain);
  chatterNoise.connect(chatterHp).connect(chatterAm).connect(chatterGain).connect(out);
  chatterNoise.start(now);
  chatterLfo.start(now);

  // Pitido agudo con batido (oídos zumbando)
  const ringGain = makeGain(ac, 0);
  ringGain.connect(out);
  const rings = [4186, 4199].map((f) => {
    const o = makeOsc(ac, 'sine', f);
    o.connect(ringGain);
    o.start(now);
    return o;
  });

  const state = { noteIndex: 0, nextNote: 0, nextGiggle: performance.now() + 1500 + Math.random() * 2500 };

  return {
    sources: [chatterNoise, chatterLfo, ...rings],
    update(e, t, nowMs) {
      // Caja de música: cada vez más lenta y desafinada con el peligro
      if (nowMs >= state.nextNote) {
        const midi = MUNECA_MELODY[state.noteIndex % MUNECA_MELODY.length];
        const detune = (Math.random() - 0.5) * (0.4 + e.danger * 1.6); // en semitonos
        const freq = midiToFreq(midi + detune) * (1 - e.danger * 0.08);
        playTone(ac, musicBox, { freq, start: t, duration: 1.4, volume: 0.22 });
        playTone(ac, musicBox, { freq: freq * 2.76, start: t, duration: 0.5, volume: 0.06 }); // brillo de campana
        state.noteIndex += 1;
        state.nextNote = nowMs + (340 + e.danger * 420) * (0.9 + Math.random() * 0.3);
      }
      // Risitas al azar, más seguidas y más agudas con el peligro
      if (nowMs >= state.nextGiggle) {
        playGiggle(ac, giggleBus, t, 0.16 + e.danger * 0.2, 1 + e.danger * 0.25);
        state.nextGiggle = nowMs + (2200 + Math.random() * 4000) * (1 - e.danger * 0.7);
      }
      chatterGain.gain.setTargetAtTime(e.danger > 0.25 ? 0.25 * e.danger : 0, t, 0.08);
      chatterLfo.frequency.setTargetAtTime(18 + e.danger * 14, t, 0.2);
      ringGain.gain.setTargetAtTime(0.03 * e.danger * e.danger, t, 0.1);
    },
  };
}

const scareMuneca = {
  duration: 2.2,
  // Grito: chillido de niña, agudo y áspero, con quiebres de voz hacia arriba,
  // una segunda voz desafinada (tritono) encima, todo pasado por una
  // distorsión de "juguete roto". Termina en una risa-grito que se cae de tono.
  // Al principio, la caja de música se rompe (notas que se desploman).
  // Grito: mujer que solloza, toma aire y grita agudo con la voz quebrándose
  // hacia arriba; una segunda voz desafinada encima; la caja de música se
  // desarma y al final una risita infantil distorsionada que se apaga.
  // Lo inquietante: la risa de nena después del grito.
  sound(ac) {
    const now = ac.currentTime;
    const out = makeLimiter(ac);
    const crusher = makeCrusher(ac, 14);
    const dist = makeDistortion(ac, 18);
    const master = makeGain(ac, 0.6);
    crusher.connect(dist).connect(master).connect(out);

    sobIntake(ac, out, now, 0.22, 0.5);
    // Caja de música que se desarma, notas que se arrastran hacia abajo
    [84, 83, 79, 78, 73, 72].forEach((m, i) => {
      playTone(ac, out, { freq: midiToFreq(m - i * 0.4), endFreq: midiToFreq(m - 14), start: now + i * 0.04, duration: 0.6, volume: 0.1 });
    });
    const hit = now + 0.24;
    // Grito de mujer: "aaAAAH" que se quiebra dos veces hacia arriba
    screamVoice(ac, crusher, {
      start: hit,
      duration: 1.3,
      pitch: [[0, 720], [0.14, 1250], [0.36, 1180], [0.37, 1720], [0.46, 1640], [0.47, 1260], [0.85, 1380], [1.3, 980]],
      vowels: [[0, 'a'], [0.3, 'e'], [0.8, 'a'], [1.3, 'e']],
      volume: 0.5,
      vibratoRate: 8,
      vibratoCents: 70,
      jitter: 0.05,
      roughRate: 85,
      roughDepth: 0.75,
      breath: 0.3,
      formantShift: FEMALE,
    });
    // Segunda voz un tritono arriba: disonancia
    screamVoice(ac, crusher, {
      start: hit + 0.06,
      duration: 1.1,
      pitch: [[0, 720], [0.14, 1250], [0.7, 1350], [1.1, 1000]],
      vowels: [[0, 'e'], [1.1, 'a']],
      detuneCents: 600,
      volume: 0.2,
      vibratoRate: 6,
      vibratoCents: 50,
      jitter: 0.05,
      roughRate: 70,
      roughDepth: 0.6,
      breath: 0.25,
      formantShift: FEMALE,
    });
    // Risita de nena, lenta y distorsionada, que se va apagando
    playGiggle(ac, crusher, hit + 1.25, 0.35, 1.5);
    playGiggle(ac, crusher, hit + 1.7, 0.18, 1.2);
    playTone(ac, out, { freq: 90, endFreq: 30, start: hit, duration: 0.5, volume: 0.6, attack: 0.002 });
  },
  draw(t, img) {
    // Destello blanco
    if (t < 0.07) {
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      return;
    }
    // La cara se abalanza de golpe y queda temblando
    const lunge = Math.min(1, (t - 0.07) / 0.3);
    const eased = lunge * lunge;
    const scale = 0.35 + eased * 1.35 + Math.max(0, t - 0.37) * 0.15;
    const shake = 6 + 22 * (1 - Math.min(1, t / 1.5));
    const h = HEIGHT * scale;
    const w = h * (img.naturalWidth / img.naturalHeight);
    const x = (WIDTH - w) / 2 + (Math.random() - 0.5) * shake;
    const y = (HEIGHT - h) / 2 + (Math.random() - 0.5) * shake;
    ctx.drawImage(img, x, y, w, h);
    // Parpadeo en negativo
    if (t > 0.4 && Math.random() < 0.25) {
      ctx.save();
      ctx.globalCompositeOperation = 'difference';
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      ctx.restore();
    }
    drawStatic(14, 0.15);
  },
};

// ─────────────────────────────────────────────────────────────
// TIPO 2: LA SOMBRA (Entidad2.png)
// Tensión: respiración lenta y pesada muy cerca, retumbo sub-grave y un
// estertor de garganta (traqueteo) que aparece al exhalar cuando hay peligro.
// Susto: todo se oscurece, la figura parpadea a lo lejos en silencio... y de
// golpe el ojo llena la pantalla con un rugido grave y el estertor.
// ─────────────────────────────────────────────────────────────
function presenceSombra(ac, out) {
  const now = ac.currentTime;

  // Respiración: ruido filtrado que sube (inhala) y baja (exhala)
  const breathNoise = makeNoise(ac);
  const breathBp = makeFilter(ac, 'bandpass', 500, 0.9);
  const breathLp = makeFilter(ac, 'lowpass', 1800);
  const breathGain = makeGain(ac, 0);
  breathNoise.connect(breathBp).connect(breathLp).connect(breathGain).connect(out);
  breathNoise.start(now);

  // Retumbo sub-grave con batido
  const rumbleGain = makeGain(ac, 0.55);
  rumbleGain.connect(out);
  const rumbles = [32, 35.5].map((f) => {
    const o = makeOsc(ac, 'sine', f);
    o.connect(rumbleGain);
    o.start(now);
    return o;
  });

  // Estertor: tren de pulsos graves filtrado (garganta que traquetea)
  const rattle = makeOsc(ac, 'square', 24);
  const rattleBp = makeFilter(ac, 'bandpass', 850, 2.5);
  const rattleGain = makeGain(ac, 0);
  rattle.connect(rattleBp).connect(rattleGain).connect(out);
  rattle.start(now);

  // Acorde grave disonante que crece con el peligro
  const clusterLp = makeFilter(ac, 'lowpass', 200);
  const clusterGain = makeGain(ac, 0);
  clusterLp.connect(clusterGain).connect(out);
  const cluster = [41.2, 43.65, 61.7].map((f) => {
    const o = makeOsc(ac, 'sawtooth', f);
    o.connect(clusterLp);
    o.start(now);
    return o;
  });

  const state = { cycleStart: performance.now(), inhale: 1.6, exhale: 2.2 };

  return {
    sources: [breathNoise, ...rumbles, rattle, ...cluster],
    update(e, t, nowMs) {
      // La respiración se acelera con el peligro
      const speed = 1 + e.danger * 1.3;
      const inhale = state.inhale / speed;
      const exhale = state.exhale / speed;
      let phase = (nowMs - state.cycleStart) / 1000;
      if (phase > inhale + exhale) {
        state.cycleStart = nowMs;
        phase = 0;
      }
      let level;
      let filterFreq;
      const exhaling = phase >= inhale;
      if (!exhaling) {
        const p = phase / inhale;
        level = Math.sin(p * Math.PI) * 0.55;
        filterFreq = 400 + p * 700;
      } else {
        const p = (phase - inhale) / exhale;
        level = Math.sin(p * Math.PI) * 0.85;
        filterFreq = 1100 - p * 700;
      }
      breathGain.gain.setTargetAtTime(level * (0.7 + e.danger * 0.6), t, 0.06);
      breathBp.frequency.setTargetAtTime(filterFreq, t, 0.08);

      // Estertor al exhalar (y siempre que el peligro es alto)
      const rattling = (exhaling && e.danger > 0.1) || e.danger > 0.6;
      rattleGain.gain.setTargetAtTime(rattling ? 0.12 + e.danger * 0.35 : 0, t, 0.05);
      rattle.frequency.setTargetAtTime(18 + Math.random() * 14, t, 0.03);

      clusterGain.gain.setTargetAtTime(0.25 * e.danger, t, 0.2);
    },
  };
}

const scareSombra = {
  duration: 2.3,
  // Grito: después de una inhalación entrecortada, un coro de voces graves
  // que arranca como un gruñido de garganta (voz rasposa) y se estira hasta un
  // alarido inhumano, con una voz una octava abajo, aspereza lenta y el
  // estertor de garganta. Termina en un jadeo que traquetea.
  // Grito: mujer ahogándose. Primero un gorgoteo con burbujas en el
  // silencio; en el golpe, un alarido que sale "de abajo del agua" (filtro
  // que se abre) con un temblor de burbujeo, y se vuelve a hundir.
  // Lo inquietante: el burbujeo y el agua que la tapa.
  sound(ac) {
    const now = ac.currentTime;
    const hit = now + 0.65; // momento del golpe
    const out = makeLimiter(ac);

    // Antes del golpe: burbujas que suben y un gorgoteo
    for (let i = 0; i < 14; i += 1) {
      const bt = now + 0.05 + Math.random() * 0.55;
      const f = 260 + Math.random() * 300;
      playTone(ac, out, { freq: f, endFreq: f * 2.6, start: bt, duration: 0.05, volume: 0.09, attack: 0.003 });
    }
    const gurgle = makeNoise(ac);
    const gbp = makeFilter(ac, 'bandpass', 420, 3);
    const gg = makeGain(ac, 0);
    const gAm = makeOsc(ac, 'square', 17);
    const gAmDepth = makeGain(ac, 0.12);
    gAm.connect(gAmDepth).connect(gg.gain);
    gg.gain.setValueAtTime(0.12, now + 0.1);
    gg.gain.setValueAtTime(0, hit);
    gurgle.connect(gbp).connect(gg).connect(out);
    gurgle.start(now + 0.1);
    gurgle.stop(hit + 0.02);
    gAm.start(now + 0.1);
    gAm.stop(hit + 0.02);

    // El alarido: sale del agua (filtro que se abre) y se vuelve a hundir
    const water = makeFilter(ac, 'lowpass', 500, 2);
    water.frequency.setValueAtTime(500, hit);
    water.frequency.exponentialRampToValueAtTime(7000, hit + 0.35);
    water.frequency.setValueAtTime(7000, hit + 1.0);
    water.frequency.exponentialRampToValueAtTime(350, hit + 1.6);
    const bubble = makeGain(ac, 0.75);
    const bubbleLfo = makeOsc(ac, 'sine', 26);
    const bubbleDepth = makeGain(ac, 0.25);
    bubbleLfo.connect(bubbleDepth).connect(bubble.gain);
    bubbleLfo.start(hit);
    bubbleLfo.stop(hit + 1.8);
    const dist = makeDistortion(ac, 14);
    const master = makeGain(ac, 0.6);
    water.connect(bubble).connect(dist).connect(master).connect(out);
    screamVoice(ac, water, {
      start: hit,
      duration: 1.6,
      pitch: [[0, 560], [0.2, 940], [0.75, 1120], [1.1, 1040], [1.6, 640]],
      vowels: [[0, 'o'], [0.25, 'a'], [1.2, 'a'], [1.6, 'o']],
      volume: 0.55,
      attack: 0.02,
      vibratoRate: 5.5,
      vibratoCents: 80,
      jitter: 0.07,
      roughRate: 55,
      roughDepth: 0.8,
      breath: 0.35,
      formantShift: FEMALE,
    });
    playTone(ac, out, { freq: 55, endFreq: 20, start: hit, duration: 0.9, volume: 0.75, attack: 0.002 });
  },
  draw(t, img) {
    const hitAt = 0.8; // coincide con el golpe de sonidos/sustos/boba.mp3
    if (t < hitAt) {
      // Oscuridad: la figura parpadea (aparece y desaparece) chiquita a lo lejos
      if (Math.random() < 0.35) {
        const h = HEIGHT * (0.25 + t * 0.25);
        const w = h * (img.naturalWidth / img.naturalHeight);
        ctx.drawImage(img, (WIDTH - w) / 2, (HEIGHT - h) / 2, w, h);
      }
      return;
    }
    // Golpe: el ojo llena la pantalla y se sigue acercando
    const k = t - hitAt;
    const zoom = 2.6 + k * 0.5;
    const h = HEIGHT * zoom;
    const w = h * (img.naturalWidth / img.naturalHeight);
    const eyeX = 0.53; // posición del ojo en la imagen (proporción)
    const eyeY = 0.37;
    const shake = 14 * Math.max(0.25, 1 - k);
    const x = WIDTH / 2 - w * eyeX + (Math.random() - 0.5) * shake;
    const y = HEIGHT / 2 - h * eyeY + (Math.random() - 0.5) * shake;
    ctx.save();
    ctx.filter = 'none';
    ctx.drawImage(img, x, y, w, h);
    // Destellos de contraste
    if (Math.random() < 0.3) {
      ctx.globalCompositeOperation = 'lighter';
      ctx.fillStyle = 'rgba(255,255,255,0.18)';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
    }
    ctx.restore();
    drawStatic(10, 0.12);
  },
};

// ─────────────────────────────────────────────────────────────
// PERFIL AUTOMÁTICO para entidades nuevas sin sonido/susto propio.
// Usa el nombre del archivo como semilla, así cada imagen nueva tiene una
// combinación distinta (tonos, velocidad de susurros, tipo de golpe, etc.).
// ─────────────────────────────────────────────────────────────
function seedFromText(text) {
  let h = 2166136261;
  for (let i = 0; i < text.length; i += 1) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return () => {
    h = Math.imul(h ^ (h >>> 15), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    h ^= h >>> 16;
    return (h >>> 0) / 4294967296;
  };
}

function makeGenericPresence(src) {
  const rnd = seedFromText(src);
  const base = 40 + rnd() * 40;
  const ratios = [1, 1 + 0.03 + rnd() * 0.08, 1.4 + rnd() * 0.3];
  const whisperRate = 60 + rnd() * 200;
  const ringFreq = 2500 + rnd() * 2500;
  const breathRate = 0.1 + rnd() * 0.4;

  return function presenceGeneric(ac, out) {
    const now = ac.currentTime;
    const droneFilter = makeFilter(ac, 'lowpass', 220 + rnd() * 120);
    const droneGain = makeGain(ac, 0.5);
    droneFilter.connect(droneGain).connect(out);
    const drones = ratios.map((r) => {
      const o = makeOsc(ac, 'sawtooth', base * r);
      const g = makeGain(ac, 0.3);
      o.connect(g).connect(droneFilter);
      o.start(now);
      return o;
    });
    const breath = makeOsc(ac, 'sine', breathRate);
    const breathDepth = makeGain(ac, 0.3);
    breath.connect(breathDepth).connect(droneGain.gain);
    breath.start(now);

    const noise = makeNoise(ac);
    const formant1 = makeFilter(ac, 'bandpass', 900, 5);
    const formant2 = makeFilter(ac, 'bandpass', 2400, 7);
    const whisperGain = makeGain(ac, 0);
    noise.connect(formant1).connect(whisperGain);
    noise.connect(formant2).connect(whisperGain);
    whisperGain.connect(out);
    noise.start(now);

    const ringGain = makeGain(ac, 0);
    ringGain.connect(out);
    const rings = [ringFreq, ringFreq + 13].map((f) => {
      const o = makeOsc(ac, 'sine', f);
      o.connect(ringGain);
      o.start(now);
      return o;
    });

    let whisperUntil = 0;
    return {
      sources: [...drones, breath, noise, ...rings],
      update(e, t, nowMs) {
        drones.forEach((o) => o.detune.setTargetAtTime(-e.danger * 150, t, 0.2));
        if (nowMs > whisperUntil) {
          const speaking = Math.random() < 0.55 + e.danger * 0.4;
          whisperGain.gain.setTargetAtTime(speaking ? 0.5 + Math.random() * 0.6 : 0.02, t, 0.04);
          formant1.frequency.setTargetAtTime(500 + Math.random() * 900, t, 0.05);
          formant2.frequency.setTargetAtTime(1800 + Math.random() * 1600, t, 0.05);
          whisperUntil = nowMs + whisperRate + Math.random() * whisperRate * 2;
        }
        ringGain.gain.setTargetAtTime(0.035 * e.danger * e.danger, t, 0.1);
      },
    };
  };
}

function makeGenericScare(src) {
  const rnd = seedFromText(src + '#susto');
  const vibratoRate = 5 + rnd() * 9;
  const style = rnd() < 0.5 ? 'abalanza' : 'corte';
  const vowelNames = Object.keys(VOWELS);
  const voiceSeed = {
    base: 180 + rnd() * 700,
    contour: ['sube', 'cae', 'quiebre'][Math.floor(rnd() * 3)],
    vowelA: vowelNames[Math.floor(rnd() * vowelNames.length)],
    vowelB: vowelNames[Math.floor(rnd() * vowelNames.length)],
    roughRate: 40 + rnd() * 70,
    drive: rnd(),
    voices: [0, (rnd() < 0.5 ? 1 : -1) * (300 + Math.floor(rnd() * 500)), rnd() < 0.5 ? -1200 : 25],
  };

  return {
    duration: 1.4,
    // Grito con voz sintetizada; vocales, tono, forma y aspereza salen de la semilla
    sound(ac) {
      const now = ac.currentTime;
      const dist = makeDistortion(ac, 20 + voiceSeed.drive * 40);
      const out = makeLimiter(ac);
      const master = makeGain(ac, 0.55);
      dist.connect(master).connect(out);
      const f0 = voiceSeed.base;
      const contours = {
        sube: [[0, f0 * 0.6], [0.3, f0], [1.0, f0 * 1.6], [1.3, f0 * 1.3]],
        cae: [[0, f0 * 1.8], [0.2, f0 * 1.6], [1.0, f0 * 0.7], [1.3, f0 * 0.5]],
        quiebre: [[0, f0], [0.3, f0 * 1.1], [0.31, f0 * 1.9], [0.5, f0 * 1.8], [0.51, f0 * 1.15], [1.3, f0 * 0.9]],
      };
      voiceSeed.voices.forEach((detune, i) => {
        screamVoice(ac, dist, {
          start: now + i * 0.03,
          duration: 1.3,
          pitch: contours[voiceSeed.contour],
          vowels: [[0, voiceSeed.vowelA], [0.5, voiceSeed.vowelB], [1.3, voiceSeed.vowelA]],
          detuneCents: detune,
          volume: i === 0 ? 0.42 : 0.25,
          vibratoRate: vibratoRate,
          vibratoCents: 40 + voiceSeed.drive * 60,
          jitter: 0.03 + voiceSeed.drive * 0.05,
          roughRate: voiceSeed.roughRate,
          roughDepth: 0.55 + voiceSeed.drive * 0.35,
          breath: 0.2,
          formantShift: FEMALE,
        });
      });
      playTone(ac, out, { freq: 60, endFreq: 22, start: now, duration: 0.8, volume: 0.7, attack: 0.002 });
    },
    draw(t, img) {
      const scale = style === 'abalanza' ? 1.05 + t * 0.6 : 1.6 + (Math.random() < 0.2 ? 0.3 : 0);
      const shake = 18 * (1 - t / 1.4) + 4;
      const h = HEIGHT * scale;
      const w = h * (img.naturalWidth / img.naturalHeight);
      const x = (WIDTH - w) / 2 + (Math.random() - 0.5) * shake;
      const y = (HEIGHT - h) / 2 + (Math.random() - 0.5) * shake;
      if (style === 'corte' && Math.random() < 0.2) return; // cortes a negro
      ctx.drawImage(img, x, y, w, h);
      if (Math.random() < 0.35) {
        ctx.fillStyle = 'rgba(160,0,0,0.35)';
        ctx.fillRect(0, 0, WIDTH, HEIGHT);
      }
      drawStatic(18, 0.15);
    },
  };
}

function drawStatic(lines, maxAlpha) {
  for (let i = 0; i < lines; i += 1) {
    ctx.fillStyle = `rgba(255,255,255,${Math.random() * maxAlpha})`;
    ctx.fillRect(0, Math.random() * HEIGHT, WIDTH, 1 + Math.random() * 3);
  }
}

// ─────────────────────────────────────────────────────────────
// LISTA DE TIPOS DE ENTIDAD (al final, porque usa los perfiles de arriba)
// ─────────────────────────────────────────────────────────────
const ENTITY_TYPES = [
  {
    id: 'muneca',
    src: 'imagenes/Entidad1.png',
    height: 0.55, // alto en casillas
    elevation: 0.3, // cuánto flota sobre el piso (la cara queda a la altura de los ojos)
    presence: presenceMuneca,
    scare: scareMuneca,
  },
  {
    id: 'sombra',
    src: 'imagenes/Entidad2.png',
    height: 0.95,
    elevation: 0.0,
    presence: presenceSombra,
    scare: scareSombra,
  },
];

ENTITY_TYPES.forEach((type) => {
  // Tipos sin sonido o susto propio: se generan únicos a partir del archivo
  if (!type.presence) type.presence = makeGenericPresence(type.src);
  if (!type.scare) type.scare = makeGenericScare(type.src);
  const img = new Image();
  img.addEventListener('load', () => {
    entitySprites.push({ type, img, canvas: createMaskedSprite(img) });
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${type.src}`));
  img.src = type.src;
});

// ─────────────────────────────────────────────────────────────
// MUERTE
// ─────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────
// SONIDOS DE SUSTO EN ARCHIVO (sonidos/sustos/)
// La Muñeca, Boba y el Corredor usan sus propios audios al atraparte. Si un
// archivo no carga, se usa el grito sintetizado de esa entidad. Bob sigue con
// el suyo sintetizado. new Audio() anda también con file://.
// ─────────────────────────────────────────────────────────────
const SCARE_FILES = {
  muneca: { src: 'sonidos/sustos/muneca.mp3', volume: 1.0 },
  sombra: { src: 'sonidos/sustos/boba.mp3', volume: 1.0 }, // Boba
  corredor: { src: 'sonidos/sustos/corredor.mp3', volume: 0.75 }, // viene muy fuerte
};
const scareAudios = {};
let currentScareAudio = null;

Object.entries(SCARE_FILES).forEach(([id, def]) => {
  const a = new Audio(def.src);
  a.preload = 'auto';
  a.addEventListener('error', () => console.warn(`No se pudo cargar ${def.src}`));
  scareAudios[id] = a;
});

// Devuelve true si sonó el archivo; false para usar el grito sintetizado
function playScareFile(typeId) {
  const a = scareAudios[typeId];
  if (!a || a.error || a.readyState < 2) return false;
  stopScareFile();
  a.currentTime = 0;
  a.volume = SCARE_FILES[typeId].volume;
  a.play().catch(() => {});
  currentScareAudio = a;
  return true;
}

function stopScareFile() {
  if (!currentScareAudio) return;
  currentScareAudio.pause();
  currentScareAudio = null;
}

function killPlayer(e) {
  if (shieldSaves(e)) return; // el escudo se rompe y la entidad se va herida
  signFreeze = null;
  if (corrMannequin && corrMannequin.phase === 'zoom') {
    player.x = corrMannequin.cam.x;
    player.y = corrMannequin.cam.y;
  }
  corrMannequin = null;
  dialogue = null;
  player.fov = BASE_FOV;
  quake = null;
  stopSignHum();
  sign = null;
  gameOver = { at: performance.now(), img: e.img, type: e.type, steps: player.step, text: pickDeathText(e.type.id) };
  stopEntityAudio();
  stopWatcherAudio();
  watcher = null;
  stopStalkerAudio();
  stalker = null;
  stopRunnerAudio();
  runner = null;
  stopKidAudio();
  kid = null;
  stopHallucination();
  stopAsaltador();
  stopTensionAudio(true);
  if ('speechSynthesis' in window) window.speechSynthesis.cancel();
  stopHum();
  entity = null;
  heldLookKeys.length = 0;
  const ac = getAudioCtx();
  if (!playScareFile(e.type.id) && ac) e.type.scare.sound(ac); // archivo propio o grito sintetizado
}

function drawGameOver() {
  const t = (performance.now() - gameOver.at) / 1000;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, WIDTH, HEIGHT);

  const scare = gameOver.type.scare;
  if (t < scare.duration) {
    scare.draw(t, gameOver.img);
    return;
  }

  // Pantalla final: frase según quién te atrapó, con la letra cruda
  const end = t - scare.duration;
  const fade = Math.min(1, end / 1.6);
  const flicker = Math.random() < 0.06 ? 0.4 : 1; // parpadea como una lámpara mala
  ctx.textAlign = 'center';
  ctx.fillStyle = `rgba(170,12,12,${fade * flicker})`;
  ctx.font = `bold ${Math.round(Math.min(WIDTH, HEIGHT) * 0.075)}px ${UI_FONT}`;
  ctx.fillText(gameOver.text.title, WIDTH / 2, HEIGHT / 2 - 14);
  ctx.fillStyle = `rgba(225,215,200,${0.75 * fade})`;
  ctx.font = `18px ${UI_FONT}`;
  ctx.fillText(gameOver.text.sub, WIDTH / 2, HEIGHT / 2 + 26);
  ctx.fillStyle = `rgba(160,150,140,${0.6 * fade})`;
  ctx.font = `15px ${UI_FONT}`;
  ctx.fillText(`${gameOver.steps} 歩`, WIDTH / 2, HEIGHT / 2 + 54);
  if (end > 1.2) {
    ctx.fillStyle = `rgba(255,255,255,${0.35 + 0.25 * Math.sin(t * 3)})`;
    ctx.font = `14px ${UI_FONT}`;
    ctx.fillText('W  でもう一度廊下へ', WIDTH / 2, HEIGHT / 2 + 96);
  }
  ctx.textAlign = 'left';
}

function canRestart() {
  return gameOver && (performance.now() - gameOver.at) / 1000 > gameOver.type.scare.duration + 1.2;
}

// ─────────────────────────────────────────────────────────────
// EL OBSERVADOR (Observador.png)
// No mata: solo incomoda. De vez en cuando se asoma desde un hueco del lado
// IZQUIERDO, lejos (5 a 9 casillas adelante). Sale despacio de costado,
// te mira, susurra "I see you" y vuelve a meterse en el hueco. Si te acercás
// demasiado, se esconde antes.
// La imagen es un PNG con fondo transparente y la cara cortada a la mitad: el
// lado cortado queda pegado a la esquina del hueco, como si la otra mitad
// estuviera escondida detrás de la pared. Se dibuja después de la oscuridad
// (a opacidad completa) para que se vea a lo lejos.
// Sonido propio: un silbido hueco de viento, un pitido lejano que bate y la
// voz susurrada + grave diciendo "I see you" con eco.
// ─────────────────────────────────────────────────────────────
const WATCHER_IMAGE = 'imagenes/Observador.png';
const WATCHER_MIN_STEPS = 20; // pasos antes de que pueda aparecer
const WATCHER_COOLDOWN = [25, 55]; // segundos entre apariciones
const WATCHER_DISTANCE = [5, 9]; // casillas adelante donde puede aparecer
const WATCHER_HIDE_DISTANCE = 3; // si te acercás a menos de esto, se esconde
const WATCHER_HEIGHT = 1.0; // alto en casillas
const WATCHER_USE_TTS = false; // true: suma la voz de Windows (más clara, pero no susurra)

const watcherSprite = { img: null, canvas: null };
(function loadWatcher() {
  const img = new Image();
  img.addEventListener('load', () => {
    // Imagen tal cual (PNG con fondo transparente, sin espejar)
    const c = document.createElement('canvas');
    const scale = Math.min(1, 512 / Math.max(img.naturalWidth, img.naturalHeight));
    c.width = Math.round(img.naturalWidth * scale);
    c.height = Math.round(img.naturalHeight * scale);
    const g = c.getContext('2d');
    g.drawImage(img, 0, 0, c.width, c.height);
    watcherSprite.img = img;
    watcherSprite.canvas = c;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${WATCHER_IMAGE}`));
  img.src = WATCHER_IMAGE;
})();

let watcher = null;
let nextWatcherAt = performance.now() + randomBetween(WATCHER_COOLDOWN) * 1000;
let ttsVoice = null;

function pickTtsVoice() {
  if (!('speechSynthesis' in window)) return;
  const voices = window.speechSynthesis.getVoices().filter((v) => v.lang && v.lang.startsWith('en'));
  ttsVoice = voices.find((v) => /david|male|guy|mark|george/i.test(v.name)) || voices[0] || null;
}
if ('speechSynthesis' in window) {
  pickTtsVoice();
  window.speechSynthesis.addEventListener('voiceschanged', pickTtsVoice);
}

function spawnWatcher() {
  if (!watcherSprite.canvas) return false;
  const px = Math.floor(player.x);
  const leftRow = CORRIDOR_Y - 1;
  const options = [];
  for (let cx = px + WATCHER_DISTANCE[0]; cx <= px + WATCHER_DISTANCE[1]; cx += 1) {
    if (!isNicheColumn(cx) || tileAt(cx, leftRow) === '#') continue; // solo huecos izquierdos
    if (items.some((it) => !it.picked && it.cellX === cx)) continue;
    if (entity && entity.cellX === cx) continue;
    options.push(cx);
  }
  if (options.length === 0) return false;
  watcher = {
    cellX: options[Math.floor(Math.random() * options.length)],
    def: { sprite: watcherSprite.canvas },
    phase: 'asoma', // asoma -> mira -> vuelve
    t: 0,
    stare: 2.6 + Math.random() * 1.4,
    out: 0, // 0 = escondido en el hueco, 1 = asomado al pasillo
    spoke: false,
  };
  startWatcherAudio();
  return true;
}

function updateWatcher(dt) {
  const now = performance.now();
  if (!watcher) {
    if (player.step >= WATCHER_MIN_STEPS && now >= nextWatcherAt && !player.move && !entitySpawnBlocked()) {
      if (!spawnWatcher()) nextWatcherAt = now + 2000;
    }
    return;
  }

  const w = watcher;
  w.t += dt;
  const distance = w.cellX + 0.5 - player.x;

  // Si te acercás mucho (o lo pasaste), se mete enseguida
  if (w.phase !== 'vuelve' && distance < WATCHER_HIDE_DISTANCE) {
    w.phase = 'vuelve';
    w.t = 0;
    w.fast = true;
  }

  if (w.phase === 'asoma') {
    w.out = Math.min(1, w.t / 1.6);
    w.out = w.out * w.out * (3 - 2 * w.out);
    if (w.t >= 1.6) {
      w.phase = 'mira';
      w.t = 0;
    }
  } else if (w.phase === 'mira') {
    w.out = 1 + Math.sin(w.t * 1.7) * 0.03; // leve balanceo
    if (!w.spoke && w.t > 0.5) {
      w.spoke = true;
      sayISeeYou();
    }
    if (w.t >= w.stare) {
      w.phase = 'vuelve';
      w.t = 0;
    }
  } else {
    const dur = w.fast ? 0.35 : 1.1;
    const startOut = w.startOut !== undefined ? w.startOut : (w.startOut = w.out);
    const p = Math.min(1, w.t / dur);
    w.out = startOut * (1 - p * p);
    if (p >= 1) {
      stopWatcherAudio();
      watcher = null;
      nextWatcherAt = now + randomBetween(WATCHER_COOLDOWN) * (1 - getTension() * 0.4) * spawnWaitFactor() * 1000;
      return;
    }
  }
  updateWatcherAudio();
}

// Posición en el mundo: sale desde adentro del hueco izquierdo hacia el pasillo
function watcherWorldPos(w) {
  const insideY = CORRIDOR_Y - 0.55; // escondido en el hueco
  const outY = CORRIDOR_Y + 0.2; // asomado al pasillo
  return { x: w.cellX + 0.55, y: insideY + (outY - insideY) * w.out };
}

// Proyecta un punto del mundo a la pantalla
function projectPoint(x, y) {
  const viewAngle = player.angle + player.lookOffset;
  const relX = x - player.x;
  const relY = y - player.y;
  const forward = relX * Math.cos(viewAngle) + relY * Math.sin(viewAngle);
  const lateral = relX * -Math.sin(viewAngle) + relY * Math.cos(viewAngle);
  const tanHalf = Math.tan(player.fov / 2);
  return { forward, screenX: (WIDTH / 2) * (1 + lateral / (Math.max(forward, 0.001) * tanHalf)) };
}

// Proporción del ancho de la imagen que ocupa la media cara (el resto es transparente)
const WATCHER_FACE_FRACTION = 0.38;

function drawWatcher() {
  const w = watcher;
  if (!w || zBuffer.length === 0) return;

  // La media cara se asoma desde atrás de la esquina cercana del hueco
  // (donde termina la pared del pasillo antes del hueco). Su lado cortado
  // (el borde izquierdo de la imagen, en la nariz) queda pegado a esa esquina:
  // parece que la otra mitad está escondida detrás de la pared.
  const corner = projectPoint(w.cellX, CORRIDOR_Y);
  const anchor = projectPoint(w.cellX + 0.25, CORRIDOR_Y - 0.05);
  if (corner.forward < 0.3 || anchor.forward < 0.3) return;
  const forward = anchor.forward;

  // Se ve de lejos: la niebla lo oscurece mucho menos que a lo demás
  const darkness = Math.min(0.85, (forward / getFogDistance()) * 0.55);
  const shaded = getShadedSprite(w, darkness);
  const unit = getWallScale() / forward;
  const rayCount = zBuffer.length;
  const h = WATCHER_HEIGHT * unit;
  const sw = h * (shaded.width / shaded.height);
  const bottom = HEIGHT / 2 + player.bob + unit / 2;
  const top = bottom - h;
  // out = 0: toda la cara detrás de la esquina; out = 1: la media cara asomada
  const left = corner.screenX - (1 - Math.min(1, w.out)) * sw * WATCHER_FACE_FRACTION;
  const first = Math.max(0, Math.floor((Math.max(left, corner.screenX) / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + sw) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;

  for (let i = first; i <= last; i += 1) {
    const x = (i / rayCount) * WIDTH;
    if (x < corner.screenX) continue; // escondido detrás de la esquina
    if (zBuffer[i] < forward) continue; // tapado por otra pared
    const u = (x - left) / sw;
    if (u < 0 || u >= 1) continue;
    ctx.drawImage(shaded, Math.floor(u * shaded.width), 0, 1, shaded.height, x, top, colW, h);
  }
}

// ── Sonido del Observador ──
let watcherAudio = null;

function startWatcherAudio() {
  const ac = getAudioCtx();
  if (!ac || watcherAudio) return;
  const now = ac.currentTime;
  const master = makeGain(ac, 0);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) master.connect(panner).connect(ac.destination);
  else master.connect(ac.destination);

  // Silbido hueco, como viento pasando por un caño
  const wind = makeNoise(ac);
  const whistle = makeFilter(ac, 'bandpass', 680, 28);
  const windGain = makeGain(ac, 1.6);
  wind.connect(whistle).connect(windGain).connect(master);
  const drift = makeOsc(ac, 'sine', 0.13);
  const driftDepth = makeGain(ac, 90);
  drift.connect(driftDepth).connect(whistle.frequency);

  // Pitido lejano que bate
  const ringGain = makeGain(ac, 0.035);
  ringGain.connect(master);
  const rings = [5200, 5207].map((f) => {
    const o = makeOsc(ac, 'sine', f);
    o.connect(ringGain);
    return o;
  });

  [wind, drift, ...rings].forEach((s) => s.start(now));
  master.gain.setTargetAtTime(0.22, now, 0.6);
  watcherAudio = { master, panner, sources: [wind, drift, ...rings] };
}

function updateWatcherAudio() {
  if (!watcherAudio || !watcher) return;
  const ac = getAudioCtx();
  if (watcherAudio.panner) {
    const pos = watcherWorldPos(watcher);
    const viewAngle = player.angle + player.lookOffset;
    const relX = pos.x - player.x;
    const relY = pos.y - player.y;
    const forward = relX * Math.cos(viewAngle) + relY * Math.sin(viewAngle);
    const lateral = relX * -Math.sin(viewAngle) + relY * Math.cos(viewAngle);
    const pan = lateral / Math.max(0.6, Math.hypot(forward, lateral));
    watcherAudio.panner.pan.setTargetAtTime(Math.max(-1, Math.min(1, pan)), ac.currentTime, 0.1);
  }
}

function stopWatcherAudio() {
  if (!watcherAudio) return;
  const ac = getAudioCtx();
  const a = watcherAudio;
  watcherAudio = null;
  a.master.gain.cancelScheduledValues(ac.currentTime);
  a.master.gain.setTargetAtTime(0, ac.currentTime, 0.25);
  a.sources.forEach((s) => s.stop(ac.currentTime + 1.5));
}

// "I see you" SUSURRADO.
// Un susurro no tiene tono: es solo aire pasando por la boca. Por eso se arma
// con ruido filtrado por las vocales (formantes), sin voz. Se dice lento:
// "Ai…  s-iii…  yuuu…", con una inhalación antes, un chasquido de boca y una
// exhalación al final. Suena pegado al oído izquierdo (aunque la entidad esté
// lejos) y un eco tenue llega desde donde está ella.
const WHISPER_PATH = [
  // [segundos, vocal]
  [0.0, 'a'],
  [0.22, 'a'],
  [0.55, 'i'],
  [1.0, 'i'],
  [1.45, 'i'],
  [1.6, 'i'],
  [1.9, 'u'],
  [2.35, 'u'],
];
const WHISPER_VOWELS = [[0.04, 0.58], [1.0, 1.42], [1.5, 2.35]]; // tramos con vocal
const WHISPER_S = [0.74, 1.04]; // la "s"

function sayISeeYou() {
  const ac = getAudioCtx();
  if (!ac || !watcherAudio) return;
  const t0 = ac.currentTime + 0.55; // deja lugar para la inhalación

  // Salida "al oído": casi todo a la izquierda
  const ear = makeGain(ac, 1);
  const earPan = ac.createStereoPanner ? ac.createStereoPanner() : null;
  const earHp = makeFilter(ac, 'highpass', 220); // sin retumbe: suena cercano
  if (earPan) {
    earPan.pan.value = -0.85;
    ear.connect(earHp).connect(earPan).connect(ac.destination);
  } else {
    ear.connect(earHp).connect(ac.destination);
  }

  // Eco tenue desde la posición de la entidad
  const delay = ac.createDelay(1);
  delay.delayTime.value = 0.32;
  const feedback = makeGain(ac, 0.3);
  const echoLp = makeFilter(ac, 'lowpass', 2200);
  const echoSend = makeGain(ac, 0.35);
  ear.connect(echoSend).connect(delay).connect(echoLp).connect(feedback).connect(delay);
  echoLp.connect(watcherAudio.master);

  const stops = [];

  // Inhalación antes de hablar
  const inhale = makeNoise(ac);
  const inBp = makeFilter(ac, 'bandpass', 900, 1.2);
  inBp.frequency.setValueAtTime(700, t0 - 0.5);
  inBp.frequency.linearRampToValueAtTime(1800, t0 - 0.1);
  const inGain = makeGain(ac, 0);
  inGain.gain.setValueAtTime(0, t0 - 0.5);
  inGain.gain.linearRampToValueAtTime(0.16, t0 - 0.18);
  inGain.gain.linearRampToValueAtTime(0, t0 - 0.06);
  inhale.connect(inBp).connect(inGain).connect(ear);
  inhale.start(t0 - 0.5);
  stops.push([inhale, t0]);

  // Chasquido de boca justo antes de la primera palabra
  const click = makeNoise(ac);
  const clickHp = makeFilter(ac, 'bandpass', 2500, 2);
  const clickGain = makeGain(ac, 0);
  clickGain.gain.setValueAtTime(0.35, t0 - 0.03);
  clickGain.gain.exponentialRampToValueAtTime(0.001, t0 - 0.015);
  click.connect(clickHp).connect(clickGain).connect(ear);
  click.start(t0 - 0.03);
  stops.push([click, t0]);

  // El susurro: aire por los formantes (en el susurro el primer formante es
  // débil y los agudos más marcados; se agrega un cuarto formante para nitidez)
  const air = makeNoise(ac);
  const airGain = makeGain(ac, 0);
  airGain.gain.setValueAtTime(0, t0);
  WHISPER_VOWELS.forEach(([s, e]) => {
    airGain.gain.setValueAtTime(0, t0 + s);
    airGain.gain.linearRampToValueAtTime(1, t0 + s + 0.07);
    airGain.gain.setValueAtTime(1, t0 + e - 0.12);
    airGain.gain.linearRampToValueAtTime(0, t0 + e);
  });
  air.connect(airGain);

  const formantBus = makeGain(ac, 0.55);
  formantBus.connect(ear);
  const weights = [0.45, 1.1, 0.9];
  VOWELS.a.forEach((_, k) => {
    const f = makeFilter(ac, 'bandpass', VOWELS[WHISPER_PATH[0][1]][k][0], 9 + k * 3);
    const g = makeGain(ac, 0);
    WHISPER_PATH.forEach(([t, v]) => {
      f.frequency.linearRampToValueAtTime(VOWELS[v][k][0], t0 + t);
      g.gain.linearRampToValueAtTime(VOWELS[v][k][2] * 4 * weights[k], t0 + t);
    });
    airGain.connect(f).connect(g).connect(formantBus);
  });
  const f4 = makeFilter(ac, 'bandpass', 3600, 10);
  const g4 = makeGain(ac, 0.5);
  airGain.connect(f4).connect(g4).connect(formantBus);
  // Un poco de aire sin filtrar para que suene a respiración
  const breathy = makeFilter(ac, 'highpass', 1500);
  const breathyGain = makeGain(ac, 0.05);
  airGain.connect(breathy).connect(breathyGain).connect(ear);
  air.start(t0);
  stops.push([air, t0 + 2.45]);

  // La "s", larga y siseante
  const s = makeNoise(ac);
  const sFilter = makeFilter(ac, 'bandpass', 6200, 1.4);
  const sGain = makeGain(ac, 0);
  sGain.gain.setValueAtTime(0, t0 + WHISPER_S[0]);
  sGain.gain.linearRampToValueAtTime(0.45, t0 + WHISPER_S[0] + 0.08);
  sGain.gain.setValueAtTime(0.45, t0 + WHISPER_S[1] - 0.06);
  sGain.gain.linearRampToValueAtTime(0, t0 + WHISPER_S[1]);
  s.connect(sFilter).connect(sGain).connect(ear);
  s.start(t0 + WHISPER_S[0] - 0.01);
  stops.push([s, t0 + WHISPER_S[1] + 0.02]);

  // Exhalación lenta al final, como una risita sin voz
  const exhale = makeNoise(ac);
  const exBp = makeFilter(ac, 'bandpass', 1300, 1);
  exBp.frequency.setValueAtTime(1400, t0 + 2.4);
  exBp.frequency.linearRampToValueAtTime(600, t0 + 3.2);
  const exGain = makeGain(ac, 0);
  const exAm = makeOsc(ac, 'sine', 7); // entrecortada: "hhh-hhh-hhh"
  const exAmDepth = makeGain(ac, 0.06);
  exAm.connect(exAmDepth).connect(exGain.gain);
  exGain.gain.setValueAtTime(0, t0 + 2.4);
  exGain.gain.linearRampToValueAtTime(0.1, t0 + 2.5);
  exGain.gain.linearRampToValueAtTime(0, t0 + 3.2);
  exhale.connect(exBp).connect(exGain).connect(ear);
  exhale.start(t0 + 2.4);
  exAm.start(t0 + 2.4);
  stops.push([exhale, t0 + 3.25], [exAm, t0 + 3.25]);

  stops.forEach(([src, t]) => src.stop(t));

  // La voz del sistema no puede susurrar: solo se usa si se activa a mano
  if (WATCHER_USE_TTS && 'speechSynthesis' in window) {
    try {
      const u = new SpeechSynthesisUtterance('I... see you');
      if (ttsVoice) u.voice = ttsVoice;
      u.lang = 'en-US';
      u.pitch = 0.1;
      u.rate = 0.6;
      u.volume = 0.25 * masterVolume;
      window.speechSynthesis.cancel();
      window.speechSynthesis.speak(u);
    } catch (err) {
      // sin voz del sistema
    }
  }
}

// ─────────────────────────────────────────────────────────────
// EL OJO (bob-eye-horror-evil.gif)
// Aparece en el pasillo DETRÁS tuyo, a varias casillas, flotando a la altura
// de los ojos. Te avisa con un suspiro que llega desde atrás.
//  - Si NO lo mirás, se va acercando de a poco (aunque camines, te sigue).
//  - Si te das vuelta y lo mirás (S), se queda quieto.
//  - Si lo mirás con la linterna prendida, se deshace y desaparece.
//  - Si llega hasta vos, te atrapa.
// Aparece desde el paso STALKER_MIN_STEPS.
// Sonido propio: retumbo grave, un chillido agudo que sube a medida que se
// acerca, parpadeos húmedos, respiración cuando está cerca; todo apagado
// ("de espaldas") cuando está detrás y nítido cuando lo mirás.
// ─────────────────────────────────────────────────────────────
const STALKER_SHEET = {
  src: 'imagenes/ojo_cuadros.png', // generada a partir de imagenes/bob-eye-horror-evil.gif
  frames: 39,
  columns: 8,
  frameWidth: 220,
  frameHeight: 176,
  frameMs: 100,
  crop: { x: 55, y: 40, w: 120, h: 96 }, // zona del ojo dentro de cada cuadro
};
const STALKER_MIN_STEPS = 100; // desde qué paso puede aparecer
const STALKER_COOLDOWN = [20, 45]; // segundos entre apariciones (se acorta con la tensión)
const STALKER_START_DISTANCE = 6; // casillas detrás tuyo donde aparece
const STALKER_KILL_DISTANCE = 0.7; // si llega a esta distancia, te atrapa
const STALKER_SPEED = 0.28; // casillas por segundo mientras no lo mirás (camina lento: tarda unos 19 s en llegar)
const STALKER_WIDTH = 1.05; // ancho del ojo en casillas (casi todo el ancho del pasillo)
const STALKER_FADE_OUT = 0.9; // segundos que tarda en deshacerse con la linterna

let stalkerSheet = null;
(function loadStalkerSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    stalkerSheet = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${STALKER_SHEET.src}`));
  img.src = STALKER_SHEET.src;
})();

// Cuadro actual del ojo, recortado, con borde difuminado y oscurecido por la niebla
const stalkerCanvas = document.createElement('canvas');
stalkerCanvas.width = STALKER_SHEET.crop.w * 4;
stalkerCanvas.height = STALKER_SHEET.crop.h * 4;
const stalkerCtx = stalkerCanvas.getContext('2d');
let stalkerCanvasKey = '';

function stalkerFrameIndex(speed = 1) {
  return Math.floor((performance.now() * speed) / STALKER_SHEET.frameMs) % STALKER_SHEET.frames;
}

function drawStalkerFrame(g, frame, x, y, w, h) {
  const c = STALKER_SHEET.crop;
  const sx = (frame % STALKER_SHEET.columns) * STALKER_SHEET.frameWidth + c.x;
  const sy = Math.floor(frame / STALKER_SHEET.columns) * STALKER_SHEET.frameHeight + c.y;
  g.drawImage(stalkerSheet, sx, sy, c.w, c.h, x, y, w, h);
}

function updateStalkerCanvas(darkness) {
  const frame = stalkerFrameIndex();
  const level = Math.round(darkness * 40) / 40;
  const key = `${frame}|${level}`;
  if (key === stalkerCanvasKey) return;
  stalkerCanvasKey = key;
  const w = stalkerCanvas.width;
  const h = stalkerCanvas.height;
  const g = stalkerCtx;
  g.globalCompositeOperation = 'source-over';
  g.clearRect(0, 0, w, h);
  g.imageSmoothingEnabled = true;
  g.imageSmoothingQuality = 'high';
  drawStalkerFrame(g, frame, 0, 0, w, h);
  // Borde difuminado (como la Muñeca y la Sombra)
  g.globalCompositeOperation = 'destination-in';
  g.save();
  g.translate(w / 2, h / 2);
  g.scale(w / 2, h / 2);
  const mask = g.createRadialGradient(0, 0, 0.35, 0, 0, 0.98);
  mask.addColorStop(0, 'rgba(0,0,0,1)');
  mask.addColorStop(0.55, 'rgba(0,0,0,0.75)');
  mask.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = mask;
  g.fillRect(-1, -1, 2, 2);
  g.restore();
  if (level > 0) {
    g.globalCompositeOperation = 'source-atop';
    g.fillStyle = `rgba(0,0,0,${level})`;
    g.fillRect(0, 0, w, h);
  }
  g.globalCompositeOperation = 'source-over';
}

const STALKER_TYPE = { id: 'ojo', scare: null }; // el susto se asigna más abajo

let stalker = null;
let nextStalkerAt = performance.now() + randomBetween(STALKER_COOLDOWN) * 1000;

function isWatchingStalker() {
  // Mirando hacia atrás (S) y con el giro casi terminado
  return Math.abs(player.lookOffset - Math.PI) < 0.35;
}

function spawnStalker() {
  if (!stalkerSheet) return false;
  if (player.x - STALKER_START_DISTANCE < 1.5) return false; // no hay pasillo atrás
  stalker = {
    dist: STALKER_START_DISTANCE,
    alpha: 1, // solo baja al deshacerse (cuántas tiras quedan), nunca su opacidad
    fading: false,
    closeness: 0,
    watched: false,
    lastBeat: 0,
  };
  startStalkerAudio();
  return true;
}

function removeStalker() {
  stopStalkerAudio();
  stalker = null;
  const shorten = 1 - getTension() * 0.4;
  nextStalkerAt = performance.now() + randomBetween(STALKER_COOLDOWN) * shorten * spawnWaitFactor() * 1000;
}

function updateStalker(dt) {
  const now = performance.now();
  if (!stalker) {
    if (player.step >= STALKER_MIN_STEPS && now >= nextStalkerAt && !entitySpawnBlocked()) {
      if (!spawnStalker()) nextStalkerAt = now + 2000;
    }
    return;
  }
  const s = stalker;

  if (s.fading) {
    s.alpha -= dt / STALKER_FADE_OUT;
    if (s.alpha <= 0) {
      removeStalker();
      return;
    }
    updateStalkerAudio(s);
    return;
  }

  s.watched = isWatchingStalker();
  const lit = flashlight.on && flashlight.intensity > 0.5;

  if (s.watched && lit) {
    s.fading = true;
    playBanishSound();
    return;
  }

  if (!s.watched) {
    // Se acerca de a poco (más rápido con la tensión). Te sigue aunque camines.
    s.dist -= (STALKER_SPEED + getTension() * 0.12) * dt;
  }
  s.closeness = Math.max(0, Math.min(1, 1 - (s.dist - STALKER_KILL_DISTANCE) / (STALKER_START_DISTANCE - STALKER_KILL_DISTANCE)));

  if (s.dist <= STALKER_KILL_DISTANCE) {
    killPlayer({ img: stalkerSheet, type: STALKER_TYPE });
    return;
  }
  updateStalkerAudio(s);
}

function drawStalker() {
  const s = stalker;
  if (!s || !stalkerSheet || zBuffer.length === 0) return;
  const p = projectPoint(player.x - s.dist, CORRIDOR_Y + 0.5);
  if (p.forward < 0.2) return; // está detrás de la cámara: no se ve

  // Brilla un poco en la oscuridad: la niebla lo oscurece menos que al resto
  const darkness = Math.min(0.85, (p.forward / getFogDistance()) * 0.6);
  updateStalkerCanvas(darkness);

  const unit = getWallScale() / p.forward;
  const w = STALKER_WIDTH * unit;
  const h = w * (stalkerCanvas.height / stalkerCanvas.width);
  const centerY = HEIGHT / 2 + player.bob; // flota a la altura de los ojos
  const top = centerY - h / 2;
  const left = p.screenX - w / 2;
  const rayCount = zBuffer.length;
  const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;

  for (let i = first; i <= last; i += 1) {
    if (zBuffer[i] < p.forward) continue;
    if (s.fading && Math.random() > s.alpha) continue; // se deshace en tiras
    const x = (i / rayCount) * WIDTH;
    const u = (x - left) / w;
    if (u < 0 || u >= 1) continue;
    ctx.drawImage(stalkerCanvas, Math.floor(u * stalkerCanvas.width), 0, 1, stalkerCanvas.height, x, top, colW, h);
  }
}

// Advertencia en pantalla cuando se acerca y no lo estás mirando
function drawStalkerEffects() {
  const s = stalker;
  if (!s || s.fading || s.watched || s.closeness < 0.35) return;
  const d = (s.closeness - 0.35) / 0.65;
  const beat = 0.6 + 0.4 * Math.sin(performance.now() / 140);
  const vignette = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, Math.min(WIDTH, HEIGHT) * 0.3, WIDTH / 2, HEIGHT / 2, Math.hypot(WIDTH, HEIGHT) / 2);
  vignette.addColorStop(0, 'rgba(0,0,0,0)');
  vignette.addColorStop(1, `rgba(40,0,0,${0.6 * d * beat})`);
  ctx.fillStyle = vignette;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
}

// ── Sonido del Ojo ──
let stalkerAudio = null;

// Suspiro largo que llega desde atrás (apagado, con eco de pasillo)
function playSigh(volume = 0.5) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t0 = ac.currentTime + 0.05;
  const out = makeGain(ac, volume);
  const muffle = makeFilter(ac, 'lowpass', 1400); // "de espaldas": sin agudos
  out.connect(muffle).connect(ac.destination);
  const delay = ac.createDelay(1);
  delay.delayTime.value = 0.21;
  const fb = makeGain(ac, 0.32);
  muffle.connect(delay).connect(fb).connect(delay);
  delay.connect(ac.destination);

  // Aire: "haaaaahhh" que se cierra en "uuuh"
  const air = makeNoise(ac);
  const airGain = makeGain(ac, 0);
  airGain.gain.setValueAtTime(0, t0);
  airGain.gain.linearRampToValueAtTime(1, t0 + 0.35);
  airGain.gain.setValueAtTime(1, t0 + 0.9);
  airGain.gain.linearRampToValueAtTime(0, t0 + 1.8);
  air.connect(airGain);
  const path = [[0, 'a'], [0.8, 'a'], [1.6, 'u']];
  VOWELS.a.forEach((_, k) => {
    const f = makeFilter(ac, 'bandpass', VOWELS.a[k][0], 6 + k * 2);
    const g = makeGain(ac, VOWELS.a[k][2] * 3);
    path.forEach(([t, v]) => {
      f.frequency.linearRampToValueAtTime(VOWELS[v][k][0], t0 + t);
      g.gain.linearRampToValueAtTime(VOWELS[v][k][2] * 3, t0 + t);
    });
    airGain.connect(f).connect(g).connect(out);
  });
  // Un poco de voz grave, cansada, que baja
  const voice = makeOsc(ac, 'sawtooth', 105);
  voice.frequency.linearRampToValueAtTime(72, t0 + 1.7);
  const vf = makeFilter(ac, 'lowpass', 500);
  const vg = makeGain(ac, 0);
  vg.gain.setValueAtTime(0, t0);
  vg.gain.linearRampToValueAtTime(0.06, t0 + 0.4);
  vg.gain.linearRampToValueAtTime(0, t0 + 1.7);
  voice.connect(vf).connect(vg).connect(out);
  [air, voice].forEach((src) => {
    src.start(t0);
    src.stop(t0 + 1.9);
  });
}

// Parpadeo húmedo: dos chasquidos blandos
function playWetBlink(dest, volume) {
  const ac = getAudioCtx();
  const t = ac.currentTime;
  [[0, 750, 1], [0.09, 430, 0.7]].forEach(([d, freq, v]) => {
    const n = makeNoise(ac);
    const bp = makeFilter(ac, 'bandpass', freq, 2.5);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, t + d);
    g.gain.linearRampToValueAtTime(volume * v, t + d + 0.006);
    g.gain.exponentialRampToValueAtTime(0.001, t + d + 0.06);
    n.connect(bp).connect(g).connect(dest);
    n.start(t + d);
    n.stop(t + d + 0.08);
  });
}

function startStalkerAudio() {
  const ac = getAudioCtx();
  if (!ac || stalkerAudio) return;
  const now = ac.currentTime;
  playSigh();

  const master = makeGain(ac, 0);
  const muffle = makeFilter(ac, 'lowpass', 900); // apagado cuando está detrás
  master.connect(muffle).connect(ac.destination);

  // Retumbo grave con batido
  const droneGain = makeGain(ac, 0);
  droneGain.connect(master);
  const drones = [47, 49.5].map((f) => {
    const o = makeOsc(ac, 'sine', f);
    o.connect(droneGain);
    return o;
  });

  // Chillido agudo que sube de tono a medida que se acerca, con temblor
  const whine = makeOsc(ac, 'sine', 1700);
  const whineGain = makeGain(ac, 0);
  const trem = makeOsc(ac, 'sine', 6);
  const tremDepth = makeGain(ac, 0);
  trem.connect(tremDepth).connect(whineGain.gain);
  whine.connect(whineGain).connect(master);

  // Respiración cuando está cerca
  const breath = makeNoise(ac);
  const breathBp = makeFilter(ac, 'bandpass', 800, 1);
  const breathGain = makeGain(ac, 0);
  const breathLfo = makeOsc(ac, 'sine', 0.45);
  const breathDepth = makeGain(ac, 0);
  breathLfo.connect(breathDepth).connect(breathGain.gain);
  breath.connect(breathBp).connect(breathGain).connect(master);

  const sources = [...drones, whine, trem, breath, breathLfo];
  sources.forEach((s) => s.start(now));
  master.gain.setTargetAtTime(0.55, now + 1.2, 0.8); // entra después del suspiro
  stalkerAudio = { master, muffle, droneGain, whine, whineGain, tremDepth, breathGain, breathDepth, sources, nextBlink: performance.now() + 2500 };
}

function updateStalkerAudio(s) {
  if (!stalkerAudio) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  const a = stalkerAudio;
  const c = s.fading ? 0 : s.closeness;

  // Detrás: apagado. Al mirarlo: nítido
  a.muffle.frequency.setTargetAtTime(s.watched ? 7000 : 700 + c * 900, t, 0.1);
  a.droneGain.gain.setTargetAtTime(0.25 + c * 0.55, t, 0.2);
  a.whine.frequency.setTargetAtTime(1700 + c * 1700, t, 0.3);
  const whineLevel = s.watched ? 0.015 : 0.02 + 0.07 * c * c;
  a.whineGain.gain.setTargetAtTime(whineLevel, t, 0.2);
  a.tremDepth.gain.setTargetAtTime(whineLevel * 0.8, t, 0.2);
  const breath = c > 0.5 ? (c - 0.5) * 0.9 : 0;
  a.breathGain.gain.setTargetAtTime(breath, t, 0.3);
  a.breathDepth.gain.setTargetAtTime(breath * 0.8, t, 0.3);

  // Parpadeos húmedos, más seguidos cuanto más cerca
  const now = performance.now();
  if (now >= a.nextBlink) {
    playWetBlink(a.master, 0.5 + c * 0.6);
    a.nextBlink = now + (3500 - c * 2700) * (0.7 + Math.random() * 0.6);
  }

  // Latidos cuando ya está muy cerca y no lo mirás
  if (!s.watched && c > 0.55) {
    const interval = (1.1 - c * 0.6) * 1000;
    if (now - s.lastBeat > interval) {
      s.lastBeat = now;
      playHeartbeat(0.3 + c * 0.6);
    }
  }
}

function stopStalkerAudio() {
  if (!stalkerAudio) return;
  const ac = getAudioCtx();
  const a = stalkerAudio;
  stalkerAudio = null;
  a.master.gain.cancelScheduledValues(ac.currentTime);
  a.master.gain.setTargetAtTime(0, ac.currentTime, 0.15);
  a.sources.forEach((src) => src.stop(ac.currentTime + 1));
}

// Susto del Ojo: negro, un chasquido húmedo... y el ojo se pega a la pantalla,
// parpadeando rápido, mientras se mete en la pupila hasta que todo es negro.
// Grito: jadeo húmedo y después un chillido agudísimo y áspero, con una voz
// grave debajo y un gorgoteo.
STALKER_TYPE.scare = {
  duration: 2.1,
  // Grito: empieza como un susurro de aire que crece hasta volverse un
  // chillido de mujer; dos voces separadas apenas medio tono (chocan entre sí)
  // y al final la cinta "se frena": todo baja de tono hasta morir.
  // Lo inquietante: el dúo desafinado y el frenado de cinta.
  sound(ac) {
    const now = ac.currentTime;
    const out = makeLimiter(ac);
    playWetBlink(out, 1.2);

    // Susurro "haaaa" que crece
    const air = makeNoise(ac);
    const airGain = makeGain(ac, 0);
    airGain.gain.linearRampToValueAtTime(0.5, now + 0.35);
    airGain.gain.linearRampToValueAtTime(0, now + 0.45);
    air.connect(airGain);
    VOWELS.a.forEach(([f, q, gain]) => {
      const bp = makeFilter(ac, 'bandpass', f * FEMALE, q + 4);
      const fg = makeGain(ac, gain * 3);
      airGain.connect(bp).connect(fg).connect(out);
    });
    air.start(now);
    air.stop(now + 0.5);

    const hit = now + 0.3;
    // Frenado de cinta al final: todo baja de tono
    const tape = [[0, 1], [1.05, 1], [1.5, 0.25]];
    const dist = makeDistortion(ac, 22);
    const master = makeGain(ac, 0.55);
    dist.connect(master).connect(out);
    [0, 100].forEach((detune, i) => {
      const base = [[0, 880], [0.25, 1350], [0.7, 1560], [1.05, 1450]];
      const pitch = [...base, ...tape.slice(1).map(([t, k]) => [t, 1450 * k])];
      screamVoice(ac, dist, {
        start: hit + i * 0.03,
        duration: 1.5,
        pitch,
        vowels: [[0, 'i'], [0.2, 'e'], [1.0, 'a'], [1.5, 'o']],
        detuneCents: detune, // medio tono de diferencia: chocan
        volume: i === 0 ? 0.42 : 0.32,
        attack: 0.05,
        vibratoRate: 7 + i,
        vibratoCents: 60,
        jitter: 0.05,
        roughRate: 95,
        roughDepth: 0.85,
        breath: 0.3,
        formantShift: FEMALE,
      });
    });
    playTone(ac, out, { freq: 70, endFreq: 25, start: hit, duration: 0.7, volume: 0.7, attack: 0.002 });
  },
  draw(t) {
    if (t < 0.3 || !stalkerSheet) return; // negro
    const k = t - 0.3;
    // El ojo pegado a la pantalla, parpadeando el triple de rápido
    const frame = stalkerFrameIndex(3);
    const scale = 1.3 + k * k * 1.6; // se mete en la pupila
    const h = HEIGHT * scale;
    const w = h * (STALKER_SHEET.crop.w / STALKER_SHEET.crop.h);
    const shake = 16 * Math.max(0.2, 1 - k);
    const x = (WIDTH - w) / 2 + (Math.random() - 0.5) * shake;
    const y = (HEIGHT - h) / 2 + (Math.random() - 0.5) * shake;
    ctx.imageSmoothingEnabled = true;
    drawStalkerFrame(ctx, frame, x, y, w, h);
    // Venas rojas que laten
    if (Math.random() < 0.45) {
      ctx.save();
      ctx.globalCompositeOperation = 'multiply';
      ctx.fillStyle = 'rgb(255,70,70)';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      ctx.restore();
    }
    // Al final se apaga en negro desde los bordes
    if (k > 1.2) {
      const v = Math.min(1, (k - 1.2) / 0.5);
      ctx.fillStyle = `rgba(0,0,0,${v})`;
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
    }
    drawStatic(10, 0.12);
  },
};

// ─────────────────────────────────────────────────────────────
// EL CORREDOR (f6c2031c8ba24052feb6049687c22e8d.gif)
// Desde el paso RUNNER_MIN_STEPS, de vez en cuando se escuchan, MUY lejos
// adelante, los pasos de alguien que viene corriendo. Tenés RUNNER_WARNING
// segundos antes de que llegue.
//  - La única forma de salvarse es ESCONDERSE EN UN HUECO (izquierda o
//    derecha): parate al lado de un hueco, miralo (A / D) y apretá C.
//    Esconderse se puede mientras el Corredor está viniendo, y después de
//    los 1000 pasos, en cualquier momento (ver freeHideUnlocked).
//  - Si en ese hueco hay una entidad (Muñeca o Sombra) y apretás C, te
//    atrapa ella... salvo que la alumbres con la linterna primero, que la
//    hace desaparecer, y ahí sí podés esconderte.
//  - Escondido, mirás hacia el pasillo y lo ves pasar de largo.
//    Cuando se fue, C de nuevo para salir del hueco.
// Sonido propio: pasos corriendo, jadeo entrecortado, balbuceos guturales,
// crujidos de huesos y un retumbo que crece a medida que se acerca.
// ─────────────────────────────────────────────────────────────
const RUNNER_SHEET = {
  src: 'imagenes/corredor_cuadros.png', // generada (sin el fondo blanco) a partir del GIF
  frames: 16,
  columns: 8,
  frameWidth: 498,
  frameHeight: 401,
  frameMs: 80,
};
const RUNNER_MIN_STEPS = 600; // desde qué paso puede aparecer
const RUNNER_COOLDOWN = [45, 90]; // segundos entre ataques
const RUNNER_WARNING = 10; // segundos desde que se oyen los pasos hasta que llega
const RUNNER_START_AHEAD = 32; // casillas adelante donde arranca (muy lejos)
const RUNNER_HEIGHT = 1.05; // alto en casillas
const RUNNER_ELEVATION = 0.12; // cuánto flota sobre el piso
const RUNNER_STEP_SOUNDS = [
  'sonidos/corredor/footstep00.ogg',
  'sonidos/corredor/footstep01.ogg',
  'sonidos/corredor/footstep02.ogg',
  'sonidos/corredor/footstep03.ogg',
  'sonidos/corredor/footstep04.ogg',
  'sonidos/corredor/footstep05.ogg',
  'sonidos/corredor/footstep06.ogg',
  'sonidos/corredor/footstep07.ogg',
  'sonidos/corredor/footstep08.ogg',
  'sonidos/corredor/footstep09.ogg',
];

const runnerStepAudios = RUNNER_STEP_SOUNDS.map((src) => {
  const a = new Audio(src);
  a.preload = 'auto';
  return a;
});

let runnerSheet = null;
(function loadRunnerSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    runnerSheet = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${RUNNER_SHEET.src}`));
  img.src = RUNNER_SHEET.src;
})();

const runnerCanvas = document.createElement('canvas');
runnerCanvas.width = RUNNER_SHEET.frameWidth;
runnerCanvas.height = RUNNER_SHEET.frameHeight;
const runnerCtx = runnerCanvas.getContext('2d');
let runnerCanvasKey = '';

function drawRunnerFrame(g, frame, x, y, w, h) {
  const sx = (frame % RUNNER_SHEET.columns) * RUNNER_SHEET.frameWidth;
  const sy = Math.floor(frame / RUNNER_SHEET.columns) * RUNNER_SHEET.frameHeight;
  g.drawImage(runnerSheet, sx, sy, RUNNER_SHEET.frameWidth, RUNNER_SHEET.frameHeight, x, y, w, h);
}

function runnerFrame(speed = 1) {
  return Math.floor((performance.now() * speed) / RUNNER_SHEET.frameMs) % RUNNER_SHEET.frames;
}

// Cuadro actual oscurecido por la niebla (sin bajar opacidad: se oscurece el color)
function updateRunnerCanvas(darkness) {
  const frame = runnerFrame();
  const level = Math.round(darkness * 40) / 40;
  const key = `${frame}|${level}`;
  if (key === runnerCanvasKey) return;
  runnerCanvasKey = key;
  const g = runnerCtx;
  g.globalCompositeOperation = 'source-over';
  g.clearRect(0, 0, runnerCanvas.width, runnerCanvas.height);
  drawRunnerFrame(g, frame, 0, 0, runnerCanvas.width, runnerCanvas.height);
  if (level > 0) {
    g.globalCompositeOperation = 'source-atop';
    g.fillStyle = `rgba(0,0,0,${level})`;
    g.fillRect(0, 0, runnerCanvas.width, runnerCanvas.height);
    g.globalCompositeOperation = 'source-over';
  }
}

const RUNNER_TYPE = { id: 'corredor', scare: null }; // el susto se asigna más abajo

let runner = null;
let nextRunnerAt = performance.now() + randomBetween(RUNNER_COOLDOWN) * 1000;

function runnerSpeed() {
  return RUNNER_START_AHEAD / RUNNER_WARNING;
}

function spawnRunner() {
  if (!runnerSheet || player.hide) return false;
  runner = {
    x: player.x + RUNNER_START_AHEAD,
    passed: false, // ya pasó al lado del jugador escondido
    nextStep: 0,
    stepIndex: 0,
  };
  startRunnerAudio();
  return true;
}

function endRunner() {
  stopRunnerAudio();
  runner = null;
  nextRunnerAt = performance.now() + randomBetween(RUNNER_COOLDOWN) * spawnWaitFactor() * 1000;
}

function isPlayerHidden() {
  return player.hide && (player.hide.phase === 'dentro' || (player.hide.phase === 'entrando' && player.hide.p > 0.5));
}

function updateRunner(dt) {
  if (doorDoom) return; // final sin llave: lo maneja updateDoorDoom
  if (corrMannequin && !runner) {
    nextRunnerAt = Math.max(nextRunnerAt, performance.now() + 8000); // el maniquí bloquea el camino
    return;
  }
  const now = performance.now();
  if (!runner) {
    if (player.step >= RUNNER_MIN_STEPS && now >= nextRunnerAt && !player.move && !entitySpawnBlocked()) {
      if (!spawnRunner()) nextRunnerAt = now + 3000;
    }
    return;
  }
  const r = runner;
  r.x -= runnerSpeed() * dt;

  // Llegó a donde está el jugador
  if (!r.passed && r.x <= player.x + 0.4) {
    if (isPlayerHidden()) {
      r.passed = true;
      playRunnerPassBy();
    } else {
      killPlayer({ img: runnerSheet, type: RUNNER_TYPE });
      return;
    }
  }

  // Pasos corriendo: suenan desde que aparece, más fuertes cuanto más cerca
  const dist = Math.abs(r.x - player.x);
  if (now >= r.nextStep) {
    playRunnerStep(dist);
    r.stepIndex += 1;
    r.nextStep = now + 260 + (r.stepIndex % 2) * 30;
  }

  updateRunnerAudio(dist);

  if (r.x < player.x - 8) endRunner(); // ya se fue lejos por detrás
}

function drawRunner() {
  const r = runner;
  if (!r || !runnerSheet || zBuffer.length === 0) return;
  const p = projectPoint(r.x, CORRIDOR_Y + 0.5);
  if (p.forward < 0.2) return;

  // Se lo ve venir de lejos: la niebla lo oscurece menos que al resto
  const darkness = Math.min(0.9, (p.forward / getFogDistance()) * 0.5);
  updateRunnerCanvas(darkness);

  const unit = getWallScale() / p.forward;
  const h = RUNNER_HEIGHT * unit;
  const w = h * (runnerCanvas.width / runnerCanvas.height);
  const bounce = Math.abs(Math.sin(performance.now() / 130)) * 0.05 * unit; // trote
  const bottom = HEIGHT / 2 + player.bob + unit / 2 - RUNNER_ELEVATION * unit - bounce;
  const top = bottom - h;
  const left = p.screenX - w / 2;
  const rayCount = zBuffer.length;
  const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;
  for (let i = first; i <= last; i += 1) {
    if (zBuffer[i] < p.forward) continue;
    const x = (i / rayCount) * WIDTH;
    const u = (x - left) / w;
    if (u < 0 || u >= 1) continue;
    ctx.drawImage(runnerCanvas, Math.floor(u * runnerCanvas.width), 0, 1, runnerCanvas.height, x, top, colW, h);
  }
}

// ── Esconderse en los huecos ──
// player.hide = { cellX, row, faceAngle, phase: 'entrando' | 'dentro' | 'saliendo', p }
// Después de los 1000 pasos (pasada la tienda) podés esconderte en los huecos
// cuando quieras, sin esperar al Corredor.
function freeHideUnlocked() {
  return gameMode === 'pasillo' && (doorPassed || player.step > SHOP_DOOR_STEP);
}

function hideSideAvailable() {
  const runnerComing = runner && !runner.passed;
  if (!(runnerComing || freeHideUnlocked()) || player.move || player.hide) return null;
  for (const code of ['KeyA', 'KeyD']) {
    const look = LOOK_KEYS[code];
    if (player.lookTarget === look.angle && Math.abs(player.lookOffset - look.angle) < 0.3 && canLook(code) && tileAt(Math.floor(player.x), look.row) !== '#') {
      return { code, row: look.row };
    }
  }
  return null;
}

function enterNiche() {
  const side = hideSideAvailable();
  if (!side) return false;
  const cx = Math.floor(player.x);
  // Si en ese hueco hay una entidad, te atrapa ella
  if (entity && !entity.fading && entity.cellX === cx && entity.row === side.row) {
    killPlayer(entity);
    return true;
  }
  player.hide = {
    cellX: cx,
    row: side.row,
    // Adentro del hueco se mira hacia el pasillo (para verlo pasar)
    faceAngle: side.row < CORRIDOR_Y ? LOOK_KEYS.KeyD.angle : LOOK_KEYS.KeyA.angle,
    phase: 'entrando',
    p: 0,
  };
  heldLookKeys.length = 0;
  playFootstep();
  return true;
}

function exitNiche() {
  if (!player.hide || player.hide.phase !== 'dentro' || runner) return false;
  player.hide.phase = 'saliendo';
  player.hide.p = 0;
  playFootstep();
  return true;
}

function updateHide(dt) {
  const h = player.hide;
  if (!h) return;
  const nicheY = h.row + 0.5;
  const corridorY = CORRIDOR_Y + 0.5;
  if (h.phase === 'entrando') {
    h.p = Math.min(1, h.p + dt / 0.4);
    const e = h.p * h.p * (3 - 2 * h.p);
    player.y = corridorY + (nicheY - corridorY) * e;
    if (h.p >= 1) h.phase = 'dentro';
  } else if (h.phase === 'saliendo') {
    h.p = Math.min(1, h.p + dt / 0.4);
    const e = h.p * h.p * (3 - 2 * h.p);
    player.y = nicheY + (corridorY - nicheY) * e;
    if (h.p >= 1) {
      player.y = corridorY;
      player.hide = null;
    }
  }
}

// Dirección de la vista mientras estás en el hueco (o saliendo)
function hideLookTarget() {
  const h = player.hide;
  if (!h) return null;
  if (h.phase === 'saliendo') return 0;
  if (h.phase === 'entrando' && h.p < 0.5) return player.lookTarget; // primero entra, después se da vuelta
  // Mirar al pasillo desde adentro: girar hacia el lado contrario por el camino corto
  return h.faceAngle;
}

function drawRunnerHud() {
  const side = hideSideAvailable();
  let text = null;
  if (side) text = '隠れる';
  else if (player.hide && player.hide.phase === 'dentro' && !runner) text = '隙間から出る';
  if (text) queuePrompt('C', text);
}

// ── Sonido del Corredor ──
let runnerAudio = null;

function runnerCloseness(dist) {
  return Math.max(0, Math.min(1, 1 - dist / RUNNER_START_AHEAD));
}

function playRunnerStep(dist) {
  const c = runnerCloseness(dist);
  // Archivo de paso real
  const ready = runnerStepAudios.filter((a) => !a.error);
  if (ready.length) {
    const s = ready[Math.floor(Math.random() * ready.length)].cloneNode();
    s.volume = Math.min(1, 0.05 + 0.9 * c * c);
    s.preservesPitch = false;
    s.playbackRate = 0.85 + Math.random() * 0.2;
    s.play().catch(() => {});
  }
  // Golpe grave del pisotón, apagado cuando está lejos
  const ac = getAudioCtx();
  if (!ac || !runnerAudio) return;
  const t = ac.currentTime;
  playTone(ac, runnerAudio.stepBus, { freq: 95, endFreq: 45, start: t, duration: 0.12, volume: 0.25 + c * 0.5, attack: 0.002 });
  // Jadeo en cada paso: "hh" entrecortado
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 1100 + Math.random() * 500, 2);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0, t + 0.04);
  g.gain.linearRampToValueAtTime(0.35 * c, t + 0.07);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.2);
  n.connect(bp).connect(g).connect(runnerAudio.master);
  n.start(t + 0.04);
  n.stop(t + 0.22);
}

function startRunnerAudio() {
  const ac = getAudioCtx();
  if (!ac || runnerAudio) return;
  const now = ac.currentTime;
  const master = makeGain(ac, 0.6);
  const muffle = makeFilter(ac, 'lowpass', 500); // lejos: apagado
  master.connect(muffle).connect(makeLimiter(ac)); // limitador: nunca satura
  const stepBus = makeGain(ac, 1);
  stepBus.connect(muffle);

  // Retumbo que crece
  const rumbleGain = makeGain(ac, 0);
  rumbleGain.connect(master);
  const rumble = makeOsc(ac, 'sawtooth', 36);
  const rumbleLp = makeFilter(ac, 'lowpass', 120);
  rumble.connect(rumbleLp).connect(rumbleGain);
  rumble.start(now);

  // Balbuceos guturales (voz distorsionada)
  const voiceBus = makeGain(ac, 0);
  const dist = makeDistortion(ac, 18);
  voiceBus.connect(dist).connect(master);

  runnerAudio = {
    master,
    muffle,
    stepBus,
    rumble,
    rumbleGain,
    voiceBus,
    sources: [rumble],
    nextVoice: performance.now() + 1500,
    nextCrack: performance.now() + 2500,
  };
}

function updateRunnerAudio(dist) {
  if (!runnerAudio) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  const a = runnerAudio;
  const c = runnerCloseness(dist);
  const now = performance.now();

  a.muffle.frequency.setTargetAtTime(450 + c * c * 11000, t, 0.15);
  a.rumbleGain.gain.setTargetAtTime(0.05 + c * 0.4, t, 0.2);
  a.rumble.frequency.setTargetAtTime(36 + c * 26, t, 0.3);
  a.voiceBus.gain.setTargetAtTime(0.1 + c * 0.55, t, 0.2);

  // Balbuceos: sílabas guturales sueltas, cada vez más seguidas
  if (now >= a.nextVoice) {
    const vowels = Object.keys(VOWELS);
    const v1 = vowels[Math.floor(Math.random() * vowels.length)];
    const v2 = vowels[Math.floor(Math.random() * vowels.length)];
    const f = 150 + Math.random() * 260;
    const d = 0.15 + Math.random() * 0.35;
    screamVoice(ac, a.voiceBus, {
      start: t,
      duration: d,
      pitch: [[0, f], [d, f * (0.6 + Math.random() * 0.9)]],
      vowels: [[0, v1], [d, v2]],
      volume: 0.35,
      attack: 0.01,
      vibratoRate: 8,
      vibratoCents: 60,
      jitter: 0.1,
      roughRate: 40 + Math.random() * 40,
      roughDepth: 0.9,
      breath: 0.35,
    });
    a.nextVoice = now + (900 - c * 650) * (0.6 + Math.random() * 0.8);
  }

  // Crujidos de huesos: ráfagas de chasquidos secos
  if (now >= a.nextCrack) {
    const count = 2 + Math.floor(Math.random() * 4);
    for (let i = 0; i < count; i += 1) {
      const ct = t + i * (0.03 + Math.random() * 0.05);
      const n = makeNoise(ac);
      const hp = makeFilter(ac, 'bandpass', 1800 + Math.random() * 2500, 3);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0.5 * (0.3 + c), ct);
      g.gain.exponentialRampToValueAtTime(0.001, ct + 0.025);
      n.connect(hp).connect(g).connect(a.master);
      n.start(ct);
      n.stop(ct + 0.03);
    }
    a.nextCrack = now + (2200 - c * 1600) * (0.5 + Math.random());
  }
}

function stopRunnerAudio() {
  if (!runnerAudio) return;
  const ac = getAudioCtx();
  const a = runnerAudio;
  runnerAudio = null;
  a.master.gain.setTargetAtTime(0, ac.currentTime, 0.3);
  a.stepBus.gain.setTargetAtTime(0, ac.currentTime, 0.3);
  a.sources.forEach((s) => s.stop(ac.currentTime + 1.5));
}

// Cuando pasa al lado tuyo (escondido): ráfaga de aire y un chillido que cae de tono
function playRunnerPassBy() {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 3000, 0.8);
  bp.frequency.exponentialRampToValueAtTime(400, t + 0.7);
  const g = makeGain(ac, 0);
  g.gain.linearRampToValueAtTime(0.5, t + 0.08);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.8);
  n.connect(bp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.85);
  const dist = makeDistortion(ac, 25);
  const vg = makeGain(ac, 0.5);
  dist.connect(vg).connect(out);
  screamVoice(ac, dist, {
    start: t,
    duration: 0.75,
    pitch: [[0, 980], [0.15, 1050], [0.75, 430]], // efecto Doppler: baja al alejarse
    vowels: [[0, 'a'], [0.75, 'o']],
    volume: 0.4,
    attack: 0.01,
    vibratoRate: 10,
    vibratoCents: 80,
    jitter: 0.08,
    roughRate: 70,
    roughDepth: 0.85,
    breath: 0.3,
  });
}

// Susto del Corredor: se te viene encima, el golpe te tira al piso (la
// pantalla gira y cae) y queda encima tuyo balbuceando.
// Grito: golpe tremendo + crujido de huesos + un alarido frenético que salta
// de tono sin control (como una risa-chillido desquiciada) y jadeo rápido.
RUNNER_TYPE.scare = {
  duration: 4.6, // lo que dura su grito (sonidos/sustos/corredor.mp3)
  // Grito: jadeo rápido de alguien que corre, golpe seco con crujido de
  // huesos y un grito de mujer a todo pulmón, con la voz que se rompe tres
  // veces; termina en sollozos ahogados.
  // Lo inquietante: el jadeo pegado al oído y los sollozos del final.
  sound(ac) {
    const now = ac.currentTime;
    const out = makeLimiter(ac);
    // Jadeo rápido acercándose
    for (let i = 0; i < 5; i += 1) {
      const pt = now + i * 0.07;
      const n = makeNoise(ac);
      const bp = makeFilter(ac, 'bandpass', 1300, 2);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0, pt);
      g.gain.linearRampToValueAtTime(0.15 + i * 0.05, pt + 0.02);
      g.gain.exponentialRampToValueAtTime(0.001, pt + 0.06);
      n.connect(bp).connect(g).connect(out);
      n.start(pt);
      n.stop(pt + 0.07);
    }
    const hit = now + 0.36;
    // Golpe + huesos
    playTone(ac, out, { freq: 80, endFreq: 22, start: hit, duration: 0.9, volume: 0.9, attack: 0.002 });
    for (let i = 0; i < 6; i += 1) {
      const ct = hit + 0.02 + i * 0.03 + Math.random() * 0.02;
      const n = makeNoise(ac);
      const bp = makeFilter(ac, 'bandpass', 1500 + Math.random() * 3000, 3);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0.6, ct);
      g.gain.exponentialRampToValueAtTime(0.001, ct + 0.03);
      n.connect(bp).connect(g).connect(out);
      n.start(ct);
      n.stop(ct + 0.035);
    }
    // Grito a todo pulmón con tres quiebres de voz
    const dist = makeDistortion(ac, 30);
    const master = makeGain(ac, 0.55);
    dist.connect(master).connect(out);
    screamVoice(ac, dist, {
      start: hit + 0.04,
      duration: 1.35,
      pitch: [[0, 820], [0.1, 1300], [0.3, 1240], [0.31, 1640], [0.42, 1600], [0.43, 1180], [0.7, 1320], [0.71, 1720], [0.85, 1650], [0.86, 1260], [1.35, 900]],
      vowels: [[0, 'a'], [0.5, 'a'], [0.9, 'e'], [1.35, 'a']],
      volume: 0.52,
      attack: 0.008,
      vibratoRate: 11,
      vibratoCents: 70,
      jitter: 0.08,
      roughRate: 105,
      roughDepth: 0.9,
      breath: 0.35,
      formantShift: FEMALE,
    });
    chokedSobs(ac, out, hit + 1.45, 3, 0.35);
  },
  draw(t) {
    // Sin movimientos raros: negro, un destello y la cara clavada de frente,
    // quieta, que se acerca muy despacio. Cortes secos a rojo y a negativo.
    const hit = scareAudios.corredor && !scareAudios.corredor.error ? 0.12 : 0.36; // golpe del audio
    if (!runnerSheet || t < hit) return; // negro
    const k = t - hit;
    if (k < 0.06) {
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      return;
    }
    const fw = RUNNER_SHEET.frameWidth;
    const fh = RUNNER_SHEET.frameHeight;
    const scale = 1.75 + k * 0.1; // acercamiento lento
    const h = HEIGHT * scale;
    const w = h * (fw / fh);
    // Centrada en los ojos; apenas un temblor de 1 px
    const x = WIDTH / 2 - w * 0.5 + (Math.random() - 0.5) * 2;
    const y = HEIGHT * 0.42 - h * 0.3 + (Math.random() - 0.5) * 2;
    drawRunnerFrame(ctx, runnerFrame(), x, y, w, h);
    const cut = Math.floor(k / 0.11) % 7; // cortes secos, no titileo constante
    if (cut === 3) {
      ctx.save();
      ctx.globalCompositeOperation = 'multiply';
      ctx.fillStyle = 'rgb(255,40,40)';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      ctx.restore();
    } else if (cut === 5) {
      ctx.save();
      ctx.globalCompositeOperation = 'difference';
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
      ctx.restore();
    }
    // Al final se apaga en negro
    if (k > 4.0) {
      ctx.fillStyle = `rgba(0,0,0,${Math.min(1, (k - 4.0) / 0.5)})`;
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
    }
    drawStatic(8, 0.1);
  },
};

// ═════════════════════════════════════════════════════════════
// MODO REPOSO: LA PUERTA Y LA TIENDA
// En el paso SHOP_DOOR_STEP el pasillo termina en una puerta (columna
// DOOR_COL). Parado frente a ella, E la abre: se abre con un crujido, detrás
// hay luz blanca, la pantalla se pone toda blanca y aparecés en la TIENDA.
// En la tienda te movés libre con WASD (W/S avanzar y retroceder, A/D girar),
// no aparecen entidades y tenés SHOP_REST_SECONDS de descanso. Hay artículos
// para agarrar con E (sin precio por ahora). Cuando se termina el tiempo,
// otra transición blanca te devuelve al pasillo, del otro lado de la puerta.
// ═════════════════════════════════════════════════════════════
const SHOP_REST_SECONDS = 180; // 3 minutos de descanso
const SHOP_CALM_COLUMNS = 40; // casillas antes de la puerta donde ya no aparecen entidades

// Plano de la tienda: '#' pared, '.' piso. El jugador arranca abajo mirando hacia arriba.
const SHOP_MAP = [
  '#####X#####', // X: puerta de chapa "SOLO PERSONAL" (decorado)
  '#.........#',
  '#.........#', // (las estanterías son góndolas 3D: ver SHOP_OBJECTS)
  '#.........#',
  '#.........#',
  '#.........#',
  '#.........#',
  '#####E#####', // E: puerta de salida con cartel "EXIT" (detrás de donde aparecés)
];
// Centro de la cara de la puerta de salida (para saber si la estás mirando)
const SHOP_EXIT = { x: 5.5, y: 7.0 };
const SHOP_START = { x: 5.5, y: 6.2, angle: -Math.PI / 2 };
// Artículos de la tienda: arriba de cajones de madera, entre las estanterías
const SHOP_STOCK = [
  { type: 'linterna', x: 4.5, y: 3.6 },
  { type: 'mapaPlus', x: 5.5, y: 3.0 },
  { type: 'mapa', x: 6.5, y: 3.6 },
];

function shopTileAt(cx, cy) {
  const map = shopRoom === 'trastienda' ? BACK_MAP : SHOP_MAP;
  if (cy < 0 || cy >= map.length || cx < 0 || cx >= map[0].length) return '#';
  return map[cy][cx];
}

function calmZone() {
  // Cerca de la puerta (y en la tienda) no aparecen entidades: es la zona de reposo
  if (gameMode === 'tienda' || transition) return true;
  return !doorPassed && player.x > DOOR_COL - SHOP_CALM_COLUMNS;
}

// ─────────────────────────────────────────────────────────────
// PRESIÓN DE LOS HUECOS SALTEADOS
// Cada hueco con una entidad que dejás atrás (la Muñeca, Boba, el Observador,
// el Niño, el Asaltador) sube de a poco la frecuencia de TODAS las entidades
// (menos el maniquí, que sigue igual). Para que siga siendo pasable: cuando ya
// hay varias a la vez, el aumento se frena, y con 3 o más no aparece ninguna
// nueva hasta que se vaya alguna.
// ─────────────────────────────────────────────────────────────
const PRESSURE_STEP = 0.07; // cuánto sube por cada hueco salteado
const PRESSURE_MAX = 1.2; // tope: las esperas llegan a ser ~2,2 veces más cortas
let skippedNiches = 0;
const skippedThreats = new WeakSet();

function nichePressure() {
  return Math.min(PRESSURE_MAX, skippedNiches * PRESSURE_STEP);
}

function activeThreatCount() {
  return [entity, watcher, stalker, runner, kid, asalt, hallu].filter(Boolean).length;
}

// Multiplicador de las esperas entre apariciones (1 = normal, menos = más seguido)
function spawnWaitFactor() {
  let p = nichePressure();
  const n = activeThreatCount();
  if (n >= 2) p *= 0.5; // ya hay varias: el aumento se frena
  return 1 / (1 + p);
}

// Multiplicador de las probabilidades por tirada (1 = normal, más = más seguido)
function spawnChanceFactor() {
  return 1 / spawnWaitFactor();
}

// Equilibrio: con la presión alta y 3 entidades o más a la vez, no aparece ninguna nueva
function crowdBrake() {
  return skippedNiches > 0 && activeThreatCount() >= 3;
}

// Donde las entidades no deben aparecer (zona tranquila o demasiadas a la vez)
function entitySpawnBlocked() {
  return calmZone() || crowdBrake();
}

// Cuenta los huecos con entidad que quedaron atrás (cada entidad una sola vez)
function updateNichePressure() {
  if (gameMode !== 'pasillo' || gameOver) return;
  const px = Math.floor(player.x);
  for (const e of [entity, watcher, kid, asalt]) {
    if (e && typeof e.cellX === 'number' && !skippedThreats.has(e) && px > e.cellX) {
      skippedThreats.add(e);
      skippedNiches += 1;
    }
  }
}

// ── Texturas dibujadas por código (andan con file://) ──
function createDoorTexture() {
  const s = 512;
  const c = document.createElement('canvas');
  c.width = s;
  c.height = s;
  const g = c.getContext('2d');
  // Pared alrededor
  g.fillStyle = '#2a2622';
  g.fillRect(0, 0, s, s);
  // Marco
  g.fillStyle = '#3b2a1a';
  g.fillRect(70, 20, 372, 492);
  // Hoja de la puerta
  const wood = g.createLinearGradient(90, 0, 422, 0);
  wood.addColorStop(0, '#5a3b22');
  wood.addColorStop(0.5, '#6e4a2c');
  wood.addColorStop(1, '#4e331d');
  g.fillStyle = wood;
  g.fillRect(90, 40, 332, 472);
  // Vetas
  g.strokeStyle = 'rgba(30,18,8,0.25)';
  g.lineWidth = 2;
  for (let x = 100; x < 420; x += 14) {
    g.beginPath();
    g.moveTo(x, 40);
    g.bezierCurveTo(x + 6, 200, x - 6, 330, x + 3, 512);
    g.stroke();
  }
  // Paneles
  g.strokeStyle = 'rgba(20,12,5,0.6)';
  g.lineWidth = 6;
  g.strokeRect(125, 75, 262, 170);
  g.strokeRect(125, 285, 262, 190);
  g.strokeStyle = 'rgba(255,220,170,0.12)';
  g.lineWidth = 2;
  g.strokeRect(131, 81, 250, 158);
  g.strokeRect(131, 291, 250, 178);
  // Picaporte de bronce
  const knob = g.createRadialGradient(380, 300, 2, 385, 305, 16);
  knob.addColorStop(0, '#f5d58a');
  knob.addColorStop(1, '#7a5a1e');
  g.fillStyle = knob;
  g.beginPath();
  g.arc(385, 305, 14, 0, Math.PI * 2);
  g.fill();
  // Luz que se escapa por debajo de la puerta
  const leak = g.createLinearGradient(0, 500, 0, 512);
  leak.addColorStop(0, 'rgba(255,255,240,0)');
  leak.addColorStop(1, 'rgba(255,255,240,0.95)');
  g.fillStyle = leak;
  g.fillRect(90, 500, 332, 12);
  return c;
}

// ── Texturas de la tienda (dibujadas por código, todas con desgaste) ──
// Estilo: almacén viejo y usado. Azulejos amarillentos con sarro, concreto
// pintado con manchas de humedad, estanterías de chapa con mercadería, piso
// de vinílico gastado y cielorraso de placas con tubos fluorescentes.

function grime(g, S, rnd, amount) {
  // Manchas, puntos y suciedad que baja desde arriba y sube desde el piso
  for (let i = 0; i < amount; i += 1) {
    g.fillStyle = `rgba(${30 + rnd() * 40},${25 + rnd() * 30},${10 + rnd() * 20},${0.03 + rnd() * 0.08})`;
    g.beginPath();
    g.ellipse(rnd() * S, rnd() * S, 4 + rnd() * 40, 3 + rnd() * 30, rnd() * Math.PI, 0, Math.PI * 2);
    g.fill();
  }
  for (let i = 0; i < amount * 6; i += 1) {
    g.fillStyle = `rgba(20,15,8,${0.08 + rnd() * 0.2})`;
    g.fillRect(rnd() * S, rnd() * S, 1 + rnd() * 2, 1 + rnd() * 2);
  }
  const bottom = g.createLinearGradient(0, S * 0.7, 0, S);
  bottom.addColorStop(0, 'rgba(30,22,10,0)');
  bottom.addColorStop(1, 'rgba(30,22,10,0.45)');
  g.fillStyle = bottom;
  g.fillRect(0, S * 0.7, S, S * 0.3);
}

function waterStain(g, S, rnd, x) {
  // Chorreado de humedad desde el techo
  const w = 30 + rnd() * 70;
  const h = S * (0.25 + rnd() * 0.5);
  const st = g.createLinearGradient(0, 0, 0, h);
  st.addColorStop(0, 'rgba(70,55,25,0.45)');
  st.addColorStop(1, 'rgba(70,55,25,0)');
  g.fillStyle = st;
  g.beginPath();
  g.moveTo(x - w / 2, 0);
  for (let k = 0; k <= 8; k += 1) {
    const px = x - w / 2 + (w / 8) * k;
    g.lineTo(px, h * (0.5 + rnd() * 0.5));
  }
  g.lineTo(x + w / 2, 0);
  g.closePath();
  g.fill();
}

function createTileWall(seed, damaged) {
  const S = 512;
  const c = document.createElement('canvas');
  c.width = S;
  c.height = S;
  const g = c.getContext('2d');
  const rnd = seededRandom(seed);
  const T = 42; // azulejo
  g.fillStyle = '#4a4436'; // pastina sucia
  g.fillRect(0, 0, S, S);
  for (let y = 0; y < S; y += T) {
    for (let x = 0; x < S; x += T) {
      if (damaged && rnd() < 0.06) {
        // Azulejo que falta: se ve el revoque
        g.fillStyle = '#5b5446';
        g.fillRect(x + 2, y + 2, T - 4, T - 4);
        for (let k = 0; k < 18; k += 1) {
          g.fillStyle = `rgba(30,25,18,${rnd() * 0.4})`;
          g.fillRect(x + 2 + rnd() * (T - 6), y + 2 + rnd() * (T - 6), 2, 2);
        }
        continue;
      }
      const tone = 196 + rnd() * 26;
      g.fillStyle = `rgb(${tone},${tone - 6 - rnd() * 8},${tone - 32 - rnd() * 16})`;
      g.fillRect(x + 2, y + 2, T - 4, T - 4);
      // brillo del esmalte
      g.fillStyle = 'rgba(255,255,240,0.18)';
      g.fillRect(x + 4, y + 4, T - 14, 3);
      if (damaged && rnd() < 0.12) {
        // rajadura
        g.strokeStyle = 'rgba(40,35,25,0.7)';
        g.lineWidth = 1.2;
        g.beginPath();
        let px = x + 3 + rnd() * (T - 6);
        let py = y + 2;
        g.moveTo(px, py);
        while (py < y + T - 2) {
          px += (rnd() - 0.5) * 8;
          py += 3 + rnd() * 6;
          g.lineTo(px, py);
        }
        g.stroke();
      }
    }
  }
  // Óxido que chorrea desde un caño
  if (rnd() < 0.7) {
    const rx = 60 + rnd() * (S - 120);
    const rust = g.createLinearGradient(0, 0, 0, S * 0.6);
    rust.addColorStop(0, 'rgba(120,60,20,0.5)');
    rust.addColorStop(1, 'rgba(120,60,20,0)');
    g.fillStyle = rust;
    g.fillRect(rx, 0, 6 + rnd() * 6, S * 0.6);
  }
  grime(g, S, rnd, 40);
  return c;
}

function createConcreteWall(seed, extra) {
  const S = 512;
  const c = document.createElement('canvas');
  c.width = S;
  c.height = S;
  const g = c.getContext('2d');
  const rnd = seededRandom(seed);
  // Pintura verde agua gastada arriba, más oscura abajo
  g.fillStyle = '#8a9784';
  g.fillRect(0, 0, S, S);
  g.fillStyle = '#5f6b5a';
  g.fillRect(0, S * 0.58, S, S * 0.42);
  g.fillStyle = 'rgba(40,45,35,0.6)';
  g.fillRect(0, S * 0.58, S, 4);
  // Textura de revoque
  for (let i = 0; i < 6000; i += 1) {
    const v = rnd() < 0.5 ? 0 : 255;
    g.fillStyle = `rgba(${v},${v},${v},${rnd() * 0.05})`;
    g.fillRect(rnd() * S, rnd() * S, 2, 2);
  }
  // Pintura descascarada
  for (let i = 0; i < 9; i += 1) {
    const x = rnd() * S;
    const y = rnd() * S * 0.55;
    g.fillStyle = 'rgba(150,140,120,0.85)';
    g.beginPath();
    for (let k = 0; k < 9; k += 1) {
      const a = (k / 9) * Math.PI * 2;
      const r = 6 + rnd() * 22;
      g.lineTo(x + Math.cos(a) * r, y + Math.sin(a) * r * 0.7);
    }
    g.closePath();
    g.fill();
  }
  waterStain(g, S, rnd, 80 + rnd() * (S - 160));
  if (rnd() < 0.5) waterStain(g, S, rnd, rnd() * S);
  // Marcas de golpes y zapatillas abajo
  for (let i = 0; i < 25; i += 1) {
    g.strokeStyle = `rgba(20,20,20,${0.15 + rnd() * 0.25})`;
    g.lineWidth = 1 + rnd() * 3;
    const x = rnd() * S;
    const y = S * 0.75 + rnd() * S * 0.22;
    g.beginPath();
    g.moveTo(x, y);
    g.lineTo(x + (rnd() - 0.5) * 50, y + (rnd() - 0.5) * 8);
    g.stroke();
  }
  if (extra === 'cartel') {
    // Cartel de papel pegado con cinta, medio caído
    g.save();
    g.translate(S * 0.52, S * 0.3);
    g.rotate(-0.06);
    g.fillStyle = '#d9d0b4';
    g.fillRect(-90, -70, 180, 140);
    g.fillStyle = 'rgba(120,100,60,0.25)';
    g.fillRect(-90, 40, 180, 30);
    g.fillStyle = '#2a2620';
    g.font = 'bold 26px "Courier New", monospace';
    g.textAlign = 'center';
    g.fillText('廊下を', 0, -28);
    g.font = '16px "Courier New", monospace';
    g.fillText('走らないこと', 0, -4);
    g.fillStyle = 'rgba(42,38,32,0.6)';
    for (let k = 0; k < 4; k += 1) g.fillRect(-70, 18 + k * 10, 140 - rnd() * 60, 3);
    g.fillStyle = 'rgba(230,225,200,0.6)';
    g.fillRect(-100, -78, 40, 16);
    g.fillRect(60, -78, 40, 16);
    g.restore();
  } else if (extra === 'cano') {
    // Caño eléctrico con caja de paso
    g.fillStyle = '#5c5f5a';
    g.fillRect(0, S * 0.18, S, 14);
    g.fillStyle = 'rgba(255,255,255,0.15)';
    g.fillRect(0, S * 0.18, S, 3);
    g.fillStyle = '#4a4c48';
    g.fillRect(S * 0.62, S * 0.14, 60, 46);
    g.fillStyle = '#2c2d2a';
    g.fillRect(S * 0.62 + 6, S * 0.14 + 6, 48, 34);
  }
  grime(g, S, rnd, 30);
  return c;
}

function createShelfWall(seed) {
  const S = 512;
  const c = document.createElement('canvas');
  c.width = S;
  c.height = S;
  const g = c.getContext('2d');
  const rnd = seededRandom(seed);
  g.fillStyle = '#1b1c1b'; // fondo oscuro del estante
  g.fillRect(0, 0, S, S);
  // Parantes
  g.fillStyle = '#5b5e5c';
  g.fillRect(0, 0, 18, S);
  g.fillRect(S - 18, 0, 18, S);
  for (let y = 10; y < S; y += 16) {
    g.fillStyle = '#2a2b2a';
    g.fillRect(6, y, 6, 6);
    g.fillRect(S - 12, y, 6, 6);
  }
  const shelves = [0.12, 0.38, 0.64, 0.9];
  const palette = ['#8c3b2e', '#c7a046', '#3d5f7a', '#6d7d3f', '#b35a2b', '#d6d0c0', '#4c3f62', '#9b2f3b'];
  shelves.forEach((sy, si) => {
    const baseY = S * sy;
    // Mercadería sobre el estante
    let x = 26;
    while (x < S - 40) {
      const kind = rnd();
      const color = palette[Math.floor(rnd() * palette.length)];
      if (rnd() < 0.08) {
        x += 30 + rnd() * 40; // hueco vacío
        continue;
      }
      if (kind < 0.45) {
        // latas
        const w = 26;
        const h = 44 + rnd() * 10;
        g.fillStyle = color;
        g.fillRect(x, baseY - h, w, h);
        g.fillStyle = 'rgba(255,255,255,0.22)';
        g.fillRect(x + 4, baseY - h, 4, h);
        g.fillStyle = '#9a9a96';
        g.fillRect(x, baseY - h, w, 4);
        g.fillStyle = 'rgba(240,235,220,0.8)';
        g.fillRect(x + 3, baseY - h * 0.6, w - 6, h * 0.25);
        x += w + 2;
      } else if (kind < 0.8) {
        // cajas
        const w = 40 + rnd() * 40;
        const h = 50 + rnd() * 50;
        g.fillStyle = color;
        g.fillRect(x, baseY - h, w, h);
        g.fillStyle = 'rgba(0,0,0,0.25)';
        g.fillRect(x + w - 6, baseY - h, 6, h);
        g.fillStyle = 'rgba(245,240,225,0.75)';
        g.fillRect(x + 6, baseY - h + 10, w - 16, 10);
        x += w + 3;
      } else {
        // botellas
        const w = 20;
        const h = 70 + rnd() * 20;
        g.fillStyle = color;
        g.fillRect(x, baseY - h * 0.75, w, h * 0.75);
        g.fillRect(x + 6, baseY - h, 8, h * 0.25);
        g.fillStyle = 'rgba(255,255,255,0.25)';
        g.fillRect(x + 3, baseY - h * 0.7, 3, h * 0.6);
        x += w + 3;
      }
    }
    // Bandeja de chapa con etiquetas de precio (sin números legibles)
    g.fillStyle = '#6f7270';
    g.fillRect(0, baseY, S, 14);
    g.fillStyle = 'rgba(255,255,255,0.2)';
    g.fillRect(0, baseY, S, 3);
    for (let k = 0; k < 6; k += 1) {
      g.fillStyle = '#e8e2c8';
      g.fillRect(40 + k * 78 + rnd() * 20, baseY + 3, 22, 9);
    }
    if (si === 3) {
      g.fillStyle = '#121212';
      g.fillRect(0, baseY + 14, S, S - baseY);
    }
  });
  // Polvo
  for (let i = 0; i < 1500; i += 1) {
    g.fillStyle = `rgba(200,190,160,${rnd() * 0.06})`;
    g.fillRect(rnd() * S, rnd() * S, 2, 2);
  }
  return c;
}

function createBackDoorWall() {
  // Puerta de chapa "SOLO PERSONAL" en la pared del fondo
  const c = createConcreteWall(3301, null);
  const g = c.getContext('2d');
  const S = c.width;
  const rnd = seededRandom(3302);
  const dx = S * 0.3;
  const dw = S * 0.4;
  const dy = S * 0.12;
  g.fillStyle = '#3e4441';
  g.fillRect(dx - 10, dy - 10, dw + 20, S - dy + 10);
  const metal = g.createLinearGradient(dx, 0, dx + dw, 0);
  metal.addColorStop(0, '#5d6662');
  metal.addColorStop(0.5, '#7a837e');
  metal.addColorStop(1, '#4f5753');
  g.fillStyle = metal;
  g.fillRect(dx, dy, dw, S - dy);
  for (let i = 0; i < 400; i += 1) {
    g.fillStyle = `rgba(110,60,25,${rnd() * 0.25})`;
    g.fillRect(dx + rnd() * dw, dy + rnd() * (S - dy), 2 + rnd() * 4, 2 + rnd() * 4);
  }
  g.fillStyle = '#c9c9c4';
  g.fillRect(dx + dw - 40, S * 0.56, 26, 8); // barral
  // Cartel
  g.fillStyle = '#e9e4d0';
  g.fillRect(dx + 30, dy + 40, dw - 60, 56);
  g.fillStyle = '#9b1c1c';
  g.font = 'bold 22px Arial, Helvetica, sans-serif';
  g.textAlign = 'center';
  g.fillText('関係者', dx + dw / 2, dy + 64);
  g.fillText('以外立入禁止', dx + dw / 2, dy + 88);
  return c;
}

function createExitDoorWall() {
  // Puerta de salida: chapa pintada de gris, barral antipánico y cartel "EXIT" verde encendido
  const c = createTileWall(3401, false);
  const g = c.getContext('2d');
  const S = c.width;
  const rnd = seededRandom(3402);
  const dx = S * 0.28;
  const dw = S * 0.44;
  const dy = S * 0.2;
  // Marco
  g.fillStyle = '#2c302e';
  g.fillRect(dx - 12, dy - 12, dw + 24, S - dy + 12);
  // Hoja de chapa
  const metal = g.createLinearGradient(dx, 0, dx + dw, 0);
  metal.addColorStop(0, '#6b706b');
  metal.addColorStop(0.5, '#8a8f88');
  metal.addColorStop(1, '#5d625d');
  g.fillStyle = metal;
  g.fillRect(dx, dy, dw, S - dy);
  for (let i = 0; i < 250; i += 1) {
    g.fillStyle = `rgba(40,40,35,${rnd() * 0.25})`;
    g.fillRect(dx + rnd() * dw, dy + rnd() * (S - dy), 2 + rnd() * 3, 1 + rnd() * 3);
  }
  // Mirilla de vidrio con alambre
  g.fillStyle = '#1d2422';
  g.fillRect(dx + dw * 0.3, dy + 30, dw * 0.4, 70);
  g.strokeStyle = 'rgba(200,210,200,0.35)';
  g.lineWidth = 1;
  for (let k = 0; k < 6; k += 1) {
    g.beginPath();
    g.moveTo(dx + dw * 0.3, dy + 30 + k * 14);
    g.lineTo(dx + dw * 0.7, dy + 30 + k * 14);
    g.stroke();
  }
  // Barral antipánico
  g.fillStyle = '#c9cbc4';
  g.fillRect(dx + 14, S * 0.6, dw - 28, 16);
  g.fillStyle = '#7b2a22';
  g.fillRect(dx + 14, S * 0.6 + 4, dw - 28, 5);
  // Cartel "EXIT" encendido, arriba de la puerta
  const sx = S * 0.34;
  const sw = S * 0.32;
  const sy = S * 0.05;
  const sh = S * 0.1;
  const glow = g.createRadialGradient(S / 2, sy + sh / 2, 10, S / 2, sy + sh / 2, sw * 0.9);
  glow.addColorStop(0, 'rgba(80,255,140,0.35)');
  glow.addColorStop(1, 'rgba(80,255,140,0)');
  g.fillStyle = glow;
  g.fillRect(0, 0, S, S * 0.4);
  g.fillStyle = '#e8ece4';
  g.fillRect(sx - 6, sy - 6, sw + 12, sh + 12);
  g.fillStyle = '#0d7a3a';
  g.fillRect(sx, sy, sw, sh);
  g.fillStyle = '#d8ffe4';
  g.font = `bold ${Math.round(sh * 0.72)}px Arial, Helvetica, sans-serif`;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText('出口', S / 2, sy + sh / 2 + 2);
  return c;
}

const shopTextures = {};

function shopTextureFor(cellX, cellY) {
  const tile = shopTileAt(cellX, cellY);
  if (shopRoom === 'trastienda') {
    // habitación de atrás: cemento pelado y caños
    if (tile === 'X') return shopTextures.backDoor;
    return hash(cellX * 5 + cellY * 11, 41) < 0.6 ? shopTextures.concrete : shopTextures.concreteConduit;
  }
  if (tile === 'S') return hash(cellX * 3 + cellY, 31) < 0.5 ? shopTextures.shelfA : shopTextures.shelfB;
  if (tile === 'X') return shopTextures.backDoor;
  if (tile === 'E') return shopTextures.exitDoor;
  const r = hash(cellX * 7 + cellY * 13, 21);
  if (r < 0.3) return shopTextures.tiles;
  if (r < 0.48) return shopTextures.tilesDamaged;
  if (r < 0.66) return shopTextures.concrete;
  if (r < 0.82) return shopTextures.concreteConduit;
  return shopTextures.concretePoster;
}

function createShopWallTexture() {
  shopTextures.tiles = createTileWall(1101, false);
  shopTextures.tilesDamaged = createTileWall(1102, true);
  shopTextures.concrete = createConcreteWall(1201, null);
  shopTextures.concreteConduit = createConcreteWall(1202, 'cano');
  shopTextures.concretePoster = createConcreteWall(1203, 'cartel');
  shopTextures.shelfA = createShelfWall(1301);
  shopTextures.shelfB = createShelfWall(1302);
  shopTextures.backDoor = createBackDoorWall();
  shopTextures.exitDoor = createExitDoorWall();
  return shopTextures.tiles;
}

function planeMips(base) {
  const mips = [];
  let source = base;
  for (let size = FLOOR_TEX_SIZE; size >= 4; size /= 2) {
    const m = document.createElement('canvas');
    m.width = size;
    m.height = size;
    const mg = m.getContext('2d');
    mg.imageSmoothingEnabled = true;
    mg.imageSmoothingQuality = 'high';
    mg.drawImage(source, 0, 0, size, size);
    mips.push({ size, pattern: ctx.createPattern(m, 'repeat') });
    source = m;
  }
  return mips;
}

function createShopFloorMips() {
  // Baldosas de vinílico gastado, con tonos distintos y marcas de suela
  const S = FLOOR_TEX_SIZE;
  const base = document.createElement('canvas');
  base.width = S;
  base.height = S;
  const g = base.getContext('2d');
  const rnd = seededRandom(1401);
  const T = S / 2;
  for (let y = 0; y < 2; y += 1) {
    for (let x = 0; x < 2; x += 1) {
      const v = 128 + rnd() * 26;
      g.fillStyle = `rgb(${v},${v - 6},${v - 18})`;
      g.fillRect(x * T, y * T, T, T);
      // vetas del vinílico
      for (let k = 0; k < 220; k += 1) {
        g.fillStyle = `rgba(${rnd() < 0.5 ? 60 : 200},${rnd() < 0.5 ? 55 : 190},40,${rnd() * 0.08})`;
        g.fillRect(x * T + rnd() * T, y * T + rnd() * T, 2 + rnd() * 6, 1 + rnd() * 2);
      }
    }
  }
  g.strokeStyle = 'rgba(40,35,25,0.6)';
  g.lineWidth = 3;
  g.strokeRect(0, 0, T, T);
  g.strokeRect(T, 0, T, T);
  g.strokeRect(0, T, T, T);
  g.strokeRect(T, T, T, T);
  for (let i = 0; i < 30; i += 1) {
    g.strokeStyle = `rgba(20,18,14,${0.1 + rnd() * 0.25})`;
    g.lineWidth = 1 + rnd() * 3;
    const x = rnd() * S;
    const y = rnd() * S;
    g.beginPath();
    g.moveTo(x, y);
    g.quadraticCurveTo(x + (rnd() - 0.5) * 60, y + (rnd() - 0.5) * 60, x + (rnd() - 0.5) * 90, y + (rnd() - 0.5) * 30);
    g.stroke();
  }
  grime(g, S, rnd, 25);
  return planeMips(base);
}

function createShopCeilingMips() {
  // Cielorraso de placas con agujeritos; algunas manchadas; tubo fluorescente
  const S = FLOOR_TEX_SIZE;
  const base = document.createElement('canvas');
  base.width = S;
  base.height = S;
  const g = base.getContext('2d');
  const rnd = seededRandom(1501);
  g.fillStyle = '#b9b5a6';
  g.fillRect(0, 0, S, S);
  for (let i = 0; i < 2500; i += 1) {
    g.fillStyle = 'rgba(70,65,55,0.35)';
    g.fillRect(rnd() * S, rnd() * S, 2, 2);
  }
  // Mancha de humedad
  const st = g.createRadialGradient(S * 0.7, S * 0.3, 5, S * 0.7, S * 0.3, S * 0.22);
  st.addColorStop(0, 'rgba(110,85,40,0.45)');
  st.addColorStop(1, 'rgba(110,85,40,0)');
  g.fillStyle = st;
  g.fillRect(0, 0, S, S);
  // Perfiles de la grilla
  g.fillStyle = '#d8d6cf';
  g.fillRect(0, 0, S, 8);
  g.fillRect(0, 0, 8, S);
  // Tubo fluorescente (una de cada cuatro placas)
  g.fillStyle = '#e9ecdf';
  g.fillRect(S * 0.3, S * 0.2, S * 0.4, S * 0.6);
  g.fillStyle = '#fbfff2';
  g.fillRect(S * 0.36, S * 0.24, S * 0.08, S * 0.52);
  g.fillRect(S * 0.56, S * 0.24, S * 0.08, S * 0.52);
  return planeMips(base);
}

// Cajón de madera con el objeto arriba (en lugar de mesitas con paño)
function createCrate(g, rnd) {
  const top = 132;
  const wood = (x, y, w, h, tone) => {
    g.fillStyle = `rgb(${tone},${tone * 0.72},${tone * 0.45})`;
    g.fillRect(x, y, w, h);
    for (let k = 0; k < 6; k += 1) {
      g.fillStyle = `rgba(40,25,10,${0.15 + rnd() * 0.2})`;
      g.fillRect(x, y + rnd() * h, w, 1);
    }
  };
  // Tablas horizontales con separaciones
  for (let k = 0; k < 4; k += 1) wood(36, top + k * 31, 184, 27, 120 + rnd() * 30);
  // Parantes de las esquinas
  wood(36, top, 18, 124, 95);
  wood(202, top, 18, 124, 95);
  // Clavos
  g.fillStyle = '#2b2b2b';
  for (let k = 0; k < 4; k += 1) {
    g.fillRect(44, top + 10 + k * 31, 3, 3);
    g.fillRect(209, top + 10 + k * 31, 3, 3);
  }
  // Estampa vieja
  g.fillStyle = 'rgba(30,20,10,0.35)';
  g.font = 'bold 20px "Courier New", monospace';
  g.textAlign = 'center';
  g.fillText('割れ物注意', 128, top + 76);
  // Sombra en el piso
  g.fillStyle = 'rgba(0,0,0,0.35)';
  g.fillRect(30, top + 122, 196, 6);
}

function createShopDisplaySprite(type) {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 256;
  const g = c.getContext('2d');
  const rnd = seededRandom(type.length * 97 + 5);
  createCrate(g, rnd);
  // Cartón escrito a mano apoyado (sin precio por ahora)
  g.save();
  g.translate(178, 122);
  g.rotate(0.12);
  g.fillStyle = '#b8955f';
  g.fillRect(-26, -20, 52, 30);
  g.strokeStyle = 'rgba(30,20,10,0.75)';
  g.lineWidth = 2;
  g.beginPath();
  g.moveTo(-18, -8);
  g.lineTo(16, -10);
  g.moveTo(-16, 2);
  g.lineTo(8, 1);
  g.stroke();
  g.restore();
  // El objeto
  const sprite = ITEM_TYPES[type].sprite;
  const w = 170;
  const h = w * (sprite.height / sprite.width);
  g.drawImage(sprite, 118 - w / 2, 136 - h, w, h);
  return c;
}

function createEmptyDisplay() {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 256;
  createCrate(c.getContext('2d'), seededRandom(4242));
  return c;
}

const shopCeilingMips = createShopCeilingMips();

// Tubos fluorescentes: a veces titilan
const shopLight = { level: 1, flickerUntil: 0 };

function updateShopLight() {
  const now = performance.now();
  if (now < shopLight.flickerUntil) {
    shopLight.level = Math.random() < 0.5 ? 0.55 + Math.random() * 0.2 : 1;
  } else {
    shopLight.level = 1;
    if (Math.random() < 0.004) shopLight.flickerUntil = now + 80 + Math.random() * 300;
  }
}

function drawShopAtmosphere() {
  // Luz verdosa de tubo y bajones de luz cuando titila
  ctx.save();
  ctx.globalCompositeOperation = 'multiply';
  ctx.fillStyle = 'rgb(232,238,214)';
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  ctx.restore();
  if (shopLight.level < 1) {
    ctx.fillStyle = `rgba(0,0,0,${(1 - shopLight.level) * 0.7})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  // Viñeta suave
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, Math.min(WIDTH, HEIGHT) * 0.35, WIDTH / 2, HEIGHT / 2, Math.hypot(WIDTH, HEIGHT) / 2);
  v.addColorStop(0, 'rgba(0,0,0,0)');
  v.addColorStop(1, 'rgba(0,0,0,0.45)');
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
}




let doorTexture = null;
let shopWallTexture = null;
let shopFloorMips = null;
const shopDisplays = [];

// ── Puerta roja en 3D ──
// La misma puerta roja de imagenes/originales/Puerta.png, pero dibujada por
// código en alta resolución (se ve nítida de cerca) y con la HOJA como un
// objeto 3D del mundo: gira sobre sus bisagras (lado derecho), con perspectiva,
// sombreado según el ángulo y el canto visible. El marco queda en la pared.
// Medidas tomadas de la imagen original (en sus píxeles):
const DOOR_FRAME = { x: 134, y: 12, w: 298, h: 530 }; // marco completo
const DOOR_LEAF = { x: 177, y: 58, w: 211, h: 476 }; // hoja (la parte que se abre)
const DOOR_FACE_SIZE = 1024; // resolución de la cara de la pared con el marco
const DOOR_OPEN_ANGLE = (100 * Math.PI) / 180; // cuánto gira la hoja al abrirse
const DOOR_THICKNESS = 0.035; // grosor de la hoja (en casillas)

// Generador pseudoaleatorio con semilla: el desgaste de la pintura es siempre igual
function seededRandom(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function bevelRect(g, x, y, w, h, depth) {
  // Panel hundido: sombra arriba/izquierda, luz abajo/derecha
  g.fillStyle = 'rgba(0,0,0,0.5)';
  g.fillRect(x, y, w, depth);
  g.fillRect(x, y, depth, h);
  g.fillStyle = 'rgba(255,120,120,0.22)';
  g.fillRect(x, y + h - depth, w, depth);
  g.fillRect(x + w - depth, y, depth, h);
  g.fillStyle = 'rgba(0,0,0,0.25)';
  g.fillRect(x + depth, y + depth, w - depth * 2, depth * 0.6);
}

// Hoja de la puerta (frente), en alta resolución
function createDoorLeafTexture() {
  const W = 512;
  const H = Math.round(W * (DOOR_LEAF.h / DOOR_LEAF.w));
  const c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  const g = c.getContext('2d');
  const rnd = seededRandom(7331);

  // Pintura roja con luz desde arriba al centro
  const base = g.createLinearGradient(0, 0, 0, H);
  base.addColorStop(0, '#6e0910');
  base.addColorStop(0.25, '#a8111c');
  base.addColorStop(0.6, '#8a0c15');
  base.addColorStop(1, '#4e060b');
  g.fillStyle = base;
  g.fillRect(0, 0, W, H);
  const shine = g.createRadialGradient(W * 0.5, H * 0.22, 20, W * 0.5, H * 0.3, H * 0.55);
  shine.addColorStop(0, 'rgba(255,70,70,0.35)');
  shine.addColorStop(1, 'rgba(255,70,70,0)');
  g.fillStyle = shine;
  g.fillRect(0, 0, W, H);

  // Veta de la madera (vertical)
  for (let x = 0; x < W; x += 2) {
    const a = rnd() * 0.08;
    g.strokeStyle = rnd() < 0.5 ? `rgba(30,0,0,${a})` : `rgba(255,120,120,${a * 0.6})`;
    g.lineWidth = 1 + rnd();
    g.beginPath();
    g.moveTo(x, 0);
    g.bezierCurveTo(x + (rnd() - 0.5) * 6, H * 0.33, x + (rnd() - 0.5) * 6, H * 0.66, x + (rnd() - 0.5) * 4, H);
    g.stroke();
  }

  // Largueros y travesaños un poco más oscuros
  g.fillStyle = 'rgba(0,0,0,0.16)';
  g.fillRect(0, 0, 44, H);
  g.fillRect(W - 44, 0, 44, H);
  g.fillRect(0, 0, W, 48);
  g.fillRect(0, H * 0.555, W, H * 0.13);
  g.fillRect(0, H - 50, W, 50);

  // Panel de arriba con tres tablas verticales
  const up = { x: 70, y: 70, w: W - 140, h: H * 0.5 };
  bevelRect(g, up.x, up.y, up.w, up.h, 12);
  for (let k = 1; k < 3; k += 1) {
    const gx = up.x + (up.w / 3) * k;
    g.fillStyle = 'rgba(20,0,0,0.65)';
    g.fillRect(gx - 2, up.y + 12, 4, up.h - 24);
    g.fillStyle = 'rgba(255,110,110,0.18)';
    g.fillRect(gx + 2, up.y + 12, 2, up.h - 24);
  }

  // Ranura de correo de bronce
  const slot = { x: W * 0.3, y: H * 0.6, w: W * 0.4, h: 52 };
  const brass = g.createLinearGradient(0, slot.y, 0, slot.y + slot.h);
  brass.addColorStop(0, '#d8b46a');
  brass.addColorStop(0.5, '#8a6a33');
  brass.addColorStop(1, '#4e3818');
  g.fillStyle = brass;
  g.beginPath();
  g.roundRect(slot.x, slot.y, slot.w, slot.h, 8);
  g.fill();
  g.fillStyle = '#140d06';
  g.fillRect(slot.x + 18, slot.y + 18, slot.w - 36, slot.h - 36);

  // Panel de abajo
  const low = { x: 70, y: H * 0.7, w: W - 140, h: H * 0.24 };
  bevelRect(g, low.x, low.y, low.w, low.h, 12);

  // Placa con cerradura y manija (del lado izquierdo)
  const iron = (x0, x1) => {
    const ir = g.createLinearGradient(x0, 0, x1, 0);
    ir.addColorStop(0, '#202020');
    ir.addColorStop(0.5, '#7a7a78');
    ir.addColorStop(1, '#202020');
    return ir;
  };
  g.fillStyle = iron(20, 62);
  g.beginPath();
  g.roundRect(20, H * 0.4, 42, 95, 8);
  g.fill();
  g.fillStyle = '#050505';
  g.beginPath();
  g.arc(41, H * 0.4 + 35, 7, 0, Math.PI * 2);
  g.fill();
  g.fillRect(38, H * 0.4 + 38, 6, 22);
  // Manija tipo palanca
  g.fillStyle = iron(22, 60);
  g.beginPath();
  g.roundRect(22, H * 0.63, 38, 140, 8);
  g.fill();
  g.strokeStyle = '#9a9894';
  g.lineWidth = 13;
  g.lineCap = 'round';
  g.beginPath();
  g.moveTo(41, H * 0.63 + 30);
  g.quadraticCurveTo(78, H * 0.63 + 50, 62, H * 0.63 + 120);
  g.stroke();
  g.strokeStyle = 'rgba(255,255,255,0.45)';
  g.lineWidth = 3;
  g.beginPath();
  g.moveTo(39, H * 0.63 + 26);
  g.quadraticCurveTo(72, H * 0.63 + 44, 58, H * 0.63 + 112);
  g.stroke();
  g.fillStyle = '#b8b6b0';
  g.beginPath();
  g.arc(41, H * 0.63 + 30, 11, 0, Math.PI * 2);
  g.fill();

  // Pintura gastada: motas, rayones y saltaduras (más en los bordes y abajo)
  for (let i = 0; i < 2600; i += 1) {
    const x = rnd() * W;
    const y = rnd() * H;
    g.fillStyle = `rgba(25,0,0,${0.15 + rnd() * 0.4})`;
    g.fillRect(x, y, 1 + rnd() * 2.5, 1 + rnd() * 2.5);
  }
  for (let i = 0; i < 260; i += 1) {
    const x = rnd() * W;
    const y = rnd() * H;
    g.strokeStyle = `rgba(255,170,170,${0.05 + rnd() * 0.08})`;
    g.lineWidth = 1;
    g.beginPath();
    g.moveTo(x, y);
    g.lineTo(x + (rnd() - 0.5) * 10, y + 6 + rnd() * 26);
    g.stroke();
  }
  for (let i = 0; i < 120; i += 1) {
    const edge = rnd() < 0.5;
    const x = edge ? (rnd() < 0.5 ? rnd() * 50 : W - rnd() * 50) : rnd() * W;
    const y = edge ? rnd() * H : H - rnd() * 160;
    const r = 2 + rnd() * 9;
    g.fillStyle = `rgba(${45 + rnd() * 30},${15 + rnd() * 10},10,0.55)`;
    g.beginPath();
    for (let k = 0; k < 7; k += 1) {
      const ang = (k / 7) * Math.PI * 2;
      const rr = r * (0.5 + rnd() * 0.7);
      g.lineTo(x + Math.cos(ang) * rr, y + Math.sin(ang) * rr);
    }
    g.closePath();
    g.fill();
  }
  // Bordes y parte de abajo más sucios
  const edgeL = g.createLinearGradient(0, 0, 40, 0);
  edgeL.addColorStop(0, 'rgba(0,0,0,0.45)');
  edgeL.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = edgeL;
  g.fillRect(0, 0, 40, H);
  const edgeR = g.createLinearGradient(W, 0, W - 40, 0);
  edgeR.addColorStop(0, 'rgba(0,0,0,0.45)');
  edgeR.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = edgeR;
  g.fillRect(W - 40, 0, 40, H);
  const grime = g.createLinearGradient(0, H - 200, 0, H);
  grime.addColorStop(0, 'rgba(0,0,0,0)');
  grime.addColorStop(1, 'rgba(0,0,0,0.45)');
  g.fillStyle = grime;
  g.fillRect(0, H - 200, W, 200);
  return c;
}

const doorLeafTexture = createDoorLeafTexture();

// Marco (pilastras acanaladas, dintel con rosetas y zócalos), en coordenadas de la imagen original
function drawDoorFrame(g, map) {
  const { X, Y, SX, SY } = map; // convierten coordenadas de la imagen a la textura
  const fx = DOOR_FRAME.x;
  const fy = DOOR_FRAME.y;
  const pil = DOOR_LEAF.x - DOOR_FRAME.x; // ancho de cada pilastra
  const rightX = DOOR_LEAF.x + DOOR_LEAF.w;
  const bottom = DOOR_FRAME.y + DOOR_FRAME.h;
  const pilaster = (x0) => {
    const gr = g.createLinearGradient(X(x0), 0, X(x0 + pil), 0);
    gr.addColorStop(0, '#24030a');
    gr.addColorStop(0.45, '#5e0a12');
    gr.addColorStop(1, '#1c0206');
    g.fillStyle = gr;
    g.fillRect(X(x0), Y(DOOR_LEAF.y - 4), SX(pil), Y(bottom) - Y(DOOR_LEAF.y - 4));
    // Acanaladuras
    for (let k = 1; k <= 3; k += 1) {
      const gx = x0 + (pil / 4) * k;
      g.fillStyle = 'rgba(0,0,0,0.55)';
      g.fillRect(X(gx) - 1.5, Y(DOOR_LEAF.y + 20), 3, Y(bottom - 50) - Y(DOOR_LEAF.y + 20));
      g.fillStyle = 'rgba(255,90,90,0.18)';
      g.fillRect(X(gx) + 1.5, Y(DOOR_LEAF.y + 20), 1.5, Y(bottom - 50) - Y(DOOR_LEAF.y + 20));
    }
    // Zócalo
    g.fillStyle = '#3a060c';
    g.fillRect(X(x0 - 2), Y(bottom - 40), SX(pil + 4), Y(bottom) - Y(bottom - 40));
    g.fillStyle = 'rgba(255,90,90,0.15)';
    g.fillRect(X(x0 - 2), Y(bottom - 40), SX(pil + 4), 3);
  };
  pilaster(fx);
  pilaster(rightX);
  // Dintel
  const head = g.createLinearGradient(0, Y(fy), 0, Y(DOOR_LEAF.y));
  head.addColorStop(0, '#6a0c14');
  head.addColorStop(0.3, '#3e060c');
  head.addColorStop(1, '#22030a');
  g.fillStyle = head;
  g.fillRect(X(fx - 4), Y(fy), SX(DOOR_FRAME.w + 8), Y(DOOR_LEAF.y) - Y(fy));
  g.fillStyle = 'rgba(255,120,120,0.25)';
  g.fillRect(X(fx - 4), Y(fy), SX(DOOR_FRAME.w + 8), 4);
  // Rosetas
  [fx + pil / 2, rightX + pil / 2].forEach((cx) => {
    const cy = (fy + DOOR_LEAF.y) / 2;
    g.fillStyle = '#2a0408';
    g.fillRect(X(cx - pil / 2 + 3), Y(fy + 6), SX(pil - 6), Y(DOOR_LEAF.y - 4) - Y(fy + 6));
    g.fillStyle = '#7a1018';
    g.beginPath();
    g.ellipse(X(cx), Y(cy), SX(pil * 0.3), SY(pil * 0.3), 0, 0, Math.PI * 2);
    g.fill();
    g.fillStyle = 'rgba(0,0,0,0.5)';
    g.beginPath();
    g.ellipse(X(cx), Y(cy), SX(pil * 0.12), SY(pil * 0.12), 0, 0, Math.PI * 2);
    g.fill();
  });
}

// Las caras de pared se ven más anchas que altas (depende del tamaño de la
// pantalla). Este factor angosta la puerta para que conserve sus proporciones.
let doorDrawnRatio = -1;
let doorDrawnAnim = -1;
function doorAspectFix() {
  return Math.min(1, (HEIGHT * 0.465 * 2 * Math.tan(player.fov / 2)) / WIDTH);
}

// Conversión de coordenadas de la imagen original a la cara de la pared (0..1)
function doorMapping(size) {
  const scale = (size * 0.96) / DOOR_FRAME.h;
  const scaleX = scale * doorAspectFix();
  const ox = size / 2 - (DOOR_FRAME.x + DOOR_FRAME.w / 2) * scaleX;
  const oy = size - (DOOR_FRAME.y + DOOR_FRAME.h) * scale;
  return {
    X: (x) => ox + x * scaleX,
    Y: (y) => oy + y * scale,
    SX: (w) => w * scaleX,
    SY: (h) => h * scale,
  };
}

const doorWork = document.createElement('canvas');
doorWork.width = DOOR_FACE_SIZE;
doorWork.height = DOOR_FACE_SIZE;

// Para que la apertura no dé lag, la cara de la pared NO se redibuja en cada
// cuadro: se arma una sola vez cerrada y una sola vez abierta (por tamaño de
// pantalla) y se elige cuál usar. El resplandor de la luz va aparte (drawTransition).
const doorFaceCache = { ratio: -1, closed: null, open: null };

function renderDoorTexture() {
  const ratio = doorAspectFix();
  if (Math.abs(doorFaceCache.ratio - ratio) >= 0.005) {
    doorFaceCache.ratio = ratio;
    doorFaceCache.closed = buildDoorFace(false);
    doorFaceCache.open = buildDoorFace(true);
  }
  doorTexture = doorAnim > 0 ? doorFaceCache.open : doorFaceCache.closed;
}

function buildDoorFace(open) {
  const S = DOOR_FACE_SIZE;
  const g = doorWork.getContext('2d');
  g.setTransform(1, 0, 0, 1, 0, 0);
  // Pared oscura alrededor
  const wall = g.createLinearGradient(0, 0, 0, S);
  wall.addColorStop(0, '#1d1a17');
  wall.addColorStop(1, '#100e0c');
  g.fillStyle = wall;
  g.fillRect(0, 0, S, S);
  const m = doorMapping(S);
  // Hueco de la puerta: con la hoja cerrada se ve pintada (para cuando se mira
  // desde atrás); abierta, detrás hay luz blanca
  const lx = m.X(DOOR_LEAF.x);
  const ly = m.Y(DOOR_LEAF.y);
  const lw = m.SX(DOOR_LEAF.w);
  const lh = m.SY(DOOR_LEAF.h);
  if (open) {
    g.fillStyle = '#fffef6';
    g.fillRect(lx, ly, lw, lh);
  } else {
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';
    g.drawImage(doorLeafTexture, lx, ly, lw, lh);
    // hilo de luz por debajo
    g.fillStyle = 'rgba(255,255,240,0.85)';
    g.fillRect(lx, ly + lh - 3, lw, 4);
  }
  drawDoorFrame(g, m);
  // Copia final (las paredes ya no se ven espejadas, así que va tal cual)
  const face = document.createElement('canvas');
  face.width = S;
  face.height = S;
  face.getContext('2d').drawImage(doorWork, 0, 0);
  return face;
}

// Hoja ya sombreada en pocos niveles de luz (se guardan): así cada columna de
// la hoja es un solo dibujo, sin una capa de sombra encima
const DOOR_SHADE_LEVELS = 10;
const DOOR_SHADE_WIDTH = 384; // de sobra para lo que ocupa la hoja en pantalla
const doorLeafShades = new Map();

function doorLeafShaded(light) {
  const level = Math.max(0, Math.min(DOOR_SHADE_LEVELS, Math.round(light * DOOR_SHADE_LEVELS)));
  let c = doorLeafShades.get(level);
  if (!c) {
    c = document.createElement('canvas');
    c.width = DOOR_SHADE_WIDTH;
    c.height = Math.round(DOOR_SHADE_WIDTH * (doorLeafTexture.height / doorLeafTexture.width));
    const g = c.getContext('2d');
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';
    g.drawImage(doorLeafTexture, 0, 0, c.width, c.height);
    const dark = 1 - level / DOOR_SHADE_LEVELS;
    if (dark > 0) {
      g.fillStyle = `rgba(0,0,0,${dark.toFixed(3)})`;
      g.fillRect(0, 0, c.width, c.height);
    }
    doorLeafShades.set(level, c);
  }
  return c;
}

// Preparar todo de antemano (de a poco, sin trabar), así la primera apertura no da tirones
setTimeout(function prewarmDoor(level = 0) {
  doorLeafShaded(level / DOOR_SHADE_LEVELS);
  if (level < DOOR_SHADE_LEVELS) setTimeout(() => prewarmDoor(level + 1), 30);
  else renderDoorTexture();
}, 1500);

// Posición de la hoja en el mundo (la cara de la pared va de y=2 a y=3)
function doorLeafGeometry() {
  const m = doorMapping(1); // en unidades de la cara (0..1)
  const yL = CORRIDOR_Y + m.X(DOOR_LEAF.x); // lado del picaporte (izquierda)
  const yR = CORRIDOR_Y + m.X(DOOR_LEAF.x + DOOR_LEAF.w); // bisagras (derecha)
  const hTop = 1 - m.Y(DOOR_LEAF.y);
  const hBottom = 1 - m.Y(DOOR_LEAF.y + DOOR_LEAF.h);
  const w = yR - yL;
  const theta = Math.min(1, doorAnim) * DOOR_OPEN_ANGLE;
  const X0 = DOOR_COL - 0.002; // apenas delante de la pared
  const hinge = { x: X0, y: yR };
  const free = { x: X0 + w * Math.sin(theta), y: yR - w * Math.cos(theta) };
  return { hinge, free, hTop, hBottom, theta, yL, yR };
}

// Intersección de un rayo con un segmento: devuelve { s (distancia), t (0..1 en el segmento) }
function raySegment(px, py, dx, dy, ax, ay, bx, by) {
  const ex = bx - ax;
  const ey = by - ay;
  const den = dx * ey - dy * ex;
  if (Math.abs(den) < 1e-9) return null;
  const s = ((ax - px) * ey - (ay - py) * ex) / den;
  const t = ((ax - px) * dy - (ay - py) * dx) / den;
  if (s <= 0 || t < 0 || t > 1) return null;
  return { s, t };
}

function drawDoorLeaf() {
  if (gameMode !== 'pasillo' || zBuffer.length === 0) return;
  if (Math.abs(player.x - DOOR_COL) > 30) return;
  const geo = doorLeafGeometry();
  const rayCount = zBuffer.length;
  const tanHalf = Math.tan(player.fov / 2);
  const wallScale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const fog = getFogDistance();
  const step = 2; // la hoja se dibuja de a 2 columnas de pantalla (no se nota y es la mitad de trabajo)
  const colW = (WIDTH / rayCount) * step + 0.5 / DPR;
  const view = player.angle + player.lookOffset;

  // Normal de la hoja (para el sombreado) y el canto (grosor)
  const ex = geo.free.x - geo.hinge.x;
  const ey = geo.free.y - geo.hinge.y;
  const len = Math.hypot(ex, ey);
  const nx = -ey / len;
  const ny = ex / len;
  const edgeA = geo.free;
  const edgeB = { x: geo.free.x - nx * DOOR_THICKNESS, y: geo.free.y - ny * DOOR_THICKNESS };

  for (let i = 0; i < rayCount; i += step) {
    const offset = Math.atan(((i / rayCount) * 2 - 1) * tanHalf);
    const ang = view + offset;
    const dx = Math.cos(ang);
    const dy = Math.sin(ang);
    const cosOff = Math.cos(offset);

    // Hoja y canto: se dibuja el más cercano
    const leafHit = raySegment(player.x, player.y, dx, dy, geo.hinge.x, geo.hinge.y, geo.free.x, geo.free.y);
    const edgeHit = geo.theta > 0.02 ? raySegment(player.x, player.y, dx, dy, edgeA.x, edgeA.y, edgeB.x, edgeB.y) : null;
    let hit = leafHit;
    let isEdge = false;
    if (edgeHit && (!hit || edgeHit.s < hit.s)) {
      hit = edgeHit;
      isEdge = true;
    }
    if (!hit) continue;
    const perp = hit.s * cosOff;
    // El vano de la puerta está abierto: ahí la hoja puede verse detrás del plano de la pared
    let limit = zBuffer[i];
    if (dx > 0) {
      const sPlane = (DOOR_COL - player.x) / dx;
      const yAt = player.y + dy * sPlane;
      if (sPlane > 0 && yAt >= geo.yL && yAt <= geo.yR) limit = Math.max(limit, sPlane * cosOff + 1);
    }
    if (perp >= limit + 0.0015) continue; // tapada por otra pared

    const unit = wallScale / Math.max(perp, 0.05);
    const floorY = horizon + unit / 2;
    const top = floorY - geo.hTop * unit;
    const bottom = floorY - geo.hBottom * unit;
    const x = (i / rayCount) * WIDTH;

    // Sombreado: de frente más clara, de canto más oscura; más la niebla
    const facing = Math.abs(nx * dx + ny * dy);
    const light = (isEdge ? 0.35 : 0.45 + 0.55 * facing) * (1 - Math.min(1, perp / fog));
    if (isEdge) {
      const v = Math.round(58 * light);
      ctx.fillStyle = `rgb(${v},${Math.round(v * 0.14)},${Math.round(v * 0.22)})`;
      ctx.fillRect(x, top, colW, bottom - top);
    } else {
      const tex = doorLeafShaded(light);
      const u = 1 - hit.t; // 0 = lado del picaporte, 1 = bisagras
      const sx = Math.min(tex.width - 1, Math.floor(u * tex.width));
      ctx.drawImage(tex, sx, 0, 1, tex.height, x, top, colW, bottom - top);
    }
  }
}

(function prepareShop() {
  doorTexture = createDoorTexture(); // se redibuja como la puerta roja al verla (renderDoorTexture)
  shopWallTexture = createShopWallTexture();
  shopFloorMips = createShopFloorMips();
  SHOP_STOCK.forEach((s) => shopDisplays.push({ ...s, def: { sprite: createShopDisplaySprite(s.type) } }));
})();

// ── Puerta ──
let doorAnim = 0; // 0 = cerrada, 1 = abierta del todo
let transition = null; // { kind: 'entrar' | 'salir', phase, t }
let shopTimeLeft = 0;

function doorPanelFraction() {
  // La hoja se abre hacia adentro: ocupa cada vez menos y deja ver la luz
  return 1 - 0.88 * doorAnim;
}

function atShopDoor() {
  return (
    gameMode === 'pasillo' &&
    !doorPassed &&
    !transition &&
    !player.move &&
    !player.hide &&
    Math.floor(player.x) === DOOR_COL - 1 &&
    Math.abs(player.lookOffset) < 0.1
  );
}

function openShopDoor() {
  if (!atShopDoor()) return false;
  if (doorDoom) return true;
  const keyIndex = inventory.indexOf('llave');
  if (keyIndex === -1) {
    startDoorDoom(); // sin llave
    return true;
  }
  inventory.splice(keyIndex, 1);
  usedKey = true;
  toast = { text: '鍵を使った', until: performance.now() + 2500 };
  playClicks([700, 420, 1300], 0.14); // cerradura
  transition = { kind: 'entrar', phase: 'puerta', t: 0 };
  heldLookKeys.length = 0;
  playSfx('entidadCrujido', { volumeScale: 1.4 });
  playDoorLightSound();
  return true;
}

function playDoorLightSound() {
  // Acorde brillante que crece mientras entra la luz
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  [523.25, 659.25, 783.99, 1046.5].forEach((f, i) => {
    const o = makeOsc(ac, 'sine', f);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, t + 0.3);
    g.gain.linearRampToValueAtTime(0.07 - i * 0.01, t + 1.9);
    g.gain.linearRampToValueAtTime(0, t + 3.2);
    o.connect(g).connect(out);
    o.start(t + 0.3);
    o.stop(t + 3.3);
  });
}

// ── Transiciones ──
// entrar: puerta (1.3 s abriéndose) -> blanco (0.9 s) -> [tienda] -> aclarar (1.1 s)
// salir:  blanco (1.2 s) -> [pasillo] -> aclarar (1.1 s)
function updateTransition(dt) {
  const tr = transition;
  if (!tr) return;
  tr.t += dt;
  if (tr.phase === 'puerta') {
    doorAnim = Math.min(1, tr.t / 1.3);
    renderDoorTexture();
    if (tr.t >= 1.3) {
      tr.phase = 'blanco';
      tr.t = 0;
    }
  } else if (tr.phase === 'blanco') {
    const dur = tr.kind === 'entrar' ? 0.9 : 1.2;
    if (tr.t >= dur) {
      if (tr.kind === 'entrar') enterShop();
      else leaveShop();
      tr.phase = 'aclarar';
      tr.t = 0;
    }
  } else if (tr.phase === 'aclarar') {
    if (tr.t >= 1.1) transition = null;
  }
}

function transitionWhiteness() {
  const tr = transition;
  if (!tr) return 0;
  if (tr.phase === 'puerta') return Math.max(0, (tr.t - 0.8) / 0.5) * 0.35;
  if (tr.phase === 'blanco') return Math.min(1, 0.35 + tr.t / (tr.kind === 'entrar' ? 0.9 : 1.2));
  return Math.max(0, 1 - tr.t / 1.1);
}

function drawTransition() {
  const tr = transition;
  if (!tr) return;
  // Luz que sale de la puerta mientras se abre
  if (tr.phase === 'puerta' || (tr.phase === 'blanco' && tr.kind === 'entrar')) {
    const glow = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, 0, WIDTH / 2, HEIGHT / 2, Math.max(WIDTH, HEIGHT) * 0.6);
    glow.addColorStop(0, `rgba(255,255,250,${0.5 * doorAnim})`);
    glow.addColorStop(1, 'rgba(255,255,250,0)');
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  const white = transitionWhiteness();
  if (white > 0) {
    ctx.fillStyle = `rgba(255,255,255,${white})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
}

// ── Entrar y salir de la tienda ──
function silenceDanger() {
  // Se van todas las amenazas (es una zona de reposo)
  if (entity) {
    stopEntityAudio();
    entity = null;
  }
  if (watcher) {
    stopWatcherAudio();
    watcher = null;
  }
  if (stalker) {
    stopStalkerAudio();
    stalker = null;
  }
  if (runner) {
    stopRunnerAudio();
    runner = null;
  }
  if (kid) {
    stopKidAudio();
    kid = null;
  }
  stopHallucination();
  stopAsaltador();
}

function enterShop() {
  silenceDanger();
  shopRoom = 'tienda';
  dialogue = null;
  inspecting = null;
  roomFade = null;
  gameMode = 'tienda';
  player.x = SHOP_START.x;
  player.y = SHOP_START.y;
  player.angle = SHOP_START.angle;
  player.lookOffset = 0;
  player.lookTarget = 0;
  player.move = null;
  heldLookKeys.length = 0;
  shopTimeLeft = SHOP_REST_SECONDS;
  startShopMusic();
  startShopIntro(); // la cámara recorre la tienda
}

function leaveShop() {
  stopShopMusic();
  shopIntro = null;
  shopRoom = 'tienda';
  dialogue = null;
  inspecting = null;
  roomFade = null;
  gameMode = 'pasillo';
  doorPassed = true; // la puerta queda cerrada detrás y el pasillo sigue
  doorAnim = 0;
  renderDoorTexture(); // la puerta queda cerrada detrás
  player.x = DOOR_COL + 1.5;
  player.y = CORRIDOR_Y + 0.5;
  player.angle = 0;
  player.lookOffset = 0;
  player.lookTarget = 0;
  player.move = null;
  heldLookKeys.length = 0;
  // Que las amenazas tarden un poco en volver
  const now = performance.now();
  nextEntityAt = Math.max(nextEntityAt, now + 12000);
  nextWatcherAt = Math.max(nextWatcherAt, now + 20000);
  nextStalkerAt = Math.max(nextStalkerAt, now + 20000);
  nextRunnerAt = Math.max(nextRunnerAt, now + 40000);
}

// ─────────────────────────────────────────────────────────────
// VENDEDOR: un maniquí con cara ":)" detrás del mostrador, al fondo de la tienda
// y CINEMÁTICA al entrar: la cámara recorre algunos rincones y termina en él.
// ─────────────────────────────────────────────────────────────
// El vendedor está a la izquierda, contra la pared, mirando hacia la tienda (+x).
const VENDOR = { x: 1.7, y: 4.8, facing: 0, radius: 0.6 };
// Modelo 3D (esferas, cápsulas y cajas) renderizado por trazado de rayos en un
// canvas chico, desde el ángulo en que lo mira la cámara. Fibra de vidrio vieja:
// manchas, saltaduras, uniones marcadas y la cara dibujada a mano con fibra.
const VENDOR_IMG = { w: 220, h: 200, half: 0.55, top: 1.0 };
const vendorCanvas = document.createElement('canvas');
vendorCanvas.width = VENDOR_IMG.w;
vendorCanvas.height = VENDOR_IMG.h;
const vendorCtx = vendorCanvas.getContext('2d');
const vendorPixels = vendorCtx.createImageData(VENDOR_IMG.w, VENDOR_IMG.h);
let vendorKey = null;
let vendorLastRender = 0;

// Estado del maniquí
const vendorState = {
  pose: 'apoyado', // apoyado | ladeado | brazoArriba | manos | silencio
  wave: 0, // 1 = saludando (cinemática)
  tilt: 0,
  yaw: 0, // giro de la cabeza (hacia vos)
  unseen: 0, // segundos sin que lo mires
};
const VENDOR_POSES = ['apoyado', 'ladeado', 'brazoArriba', 'manos', 'silencio'];

// ── Ruido para las texturas ──
function vhash(x, y, z) {
  let h = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ Math.imul(z, 1274126177);
  h = Math.imul(h ^ (h >>> 13), 1103515245);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967295;
}

function vnoise(x, y, z) {
  const xi = Math.floor(x), yi = Math.floor(y), zi = Math.floor(z);
  const xf = x - xi, yf = y - yi, zf = z - zi;
  const u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf), w = zf * zf * (3 - 2 * zf);
  const a = vhash(xi, yi, zi) + (vhash(xi + 1, yi, zi) - vhash(xi, yi, zi)) * u;
  const b = vhash(xi, yi + 1, zi) + (vhash(xi + 1, yi + 1, zi) - vhash(xi, yi + 1, zi)) * u;
  const c = vhash(xi, yi, zi + 1) + (vhash(xi + 1, yi, zi + 1) - vhash(xi, yi, zi + 1)) * u;
  const d = vhash(xi, yi + 1, zi + 1) + (vhash(xi + 1, yi + 1, zi + 1) - vhash(xi, yi + 1, zi + 1)) * u;
  const ab = a + (b - a) * v;
  const cd = c + (d - c) * v;
  return ab + (cd - ab) * w;
}

function lerp3(a, b, k) {
  return [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k];
}

// Posiciones de codo y mano según la pose
function vendorArm(side) {
  const sx = side; // -1 izquierda, 1 derecha
  const pose = vendorState.pose;
  const counter = [[0.17 * sx, 0.05, 0.48], [0.1 * sx, 0.19, 0.47]];
  if (side === 1 && vendorState.wave > 0) {
    const k = vendorState.wave;
    const osc = Math.sin((performance.now() / 1000) * 9) * k;
    return [lerp3(counter[0], [0.27, 0.03, 0.67], k), lerp3(counter[1], [0.29 + osc * 0.06, 0.05, 0.85], k)];
  }
  if (pose === 'brazoArriba' && side === 1) return [[0.26, 0.02, 0.68], [0.27, 0.04, 0.87]];
  if (pose === 'manos') return [[0.17 * sx, 0.07, 0.5], [0.022 * sx, 0.15, 0.585]];
  if (pose === 'silencio' && side === -1) return [[-0.16, 0.1, 0.53], [-0.012, 0.115, 0.745]];
  return counter;
}

// Partes del modelo (x, y del plano; z = altura; mira hacia +y)
function buildVendorParts() {
  const parts = [];
  const ell = (c, r, mat, extra) => parts.push({ kind: 'e', c, r, mat, br: Math.max(r[0], r[1], r[2]), ...extra });
  const cap = (a, b, r, mat, extra) =>
    parts.push({ kind: 'c', a, b, r, mat, c: lerp3(a, b, 0.5), br: Math.hypot(b[0] - a[0], b[1] - a[1], b[2] - a[2]) / 2 + r, ...extra });
  const box = (lo, hi, mat) =>
    parts.push({ kind: 'b', lo, hi, mat, c: lerp3(lo, hi, 0.5), br: Math.hypot(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) / 2 });

  // Pie y caño del maniquí
  ell([0, 0, 0.012], [0.13, 0.13, 0.012], 'base');
  cap([0, 0, 0.02], [0, 0, 0.27], 0.017, 'base');
  // Cuerpo
  ell([0, 0, 0.3], [0.115, 0.075, 0.06], 'skin');
  ell([0, 0, 0.41], [0.095, 0.066, 0.085], 'skin', { apron: true });
  ell([0, 0, 0.545], [0.135, 0.08, 0.11], 'skin', { apron: true });
  cap([-0.14, 0, 0.622], [0, 0, 0.655], 0.034, 'skin');
  cap([0.14, 0, 0.622], [0, 0, 0.655], 0.034, 'skin');
  cap([0, 0, 0.64], [0, 0.004, 0.71], 0.027, 'skin');
  // Cabeza (inclinación y giro hacia vos)
  const t = vendorState.tilt;
  const yaw = vendorState.yaw;
  const hc = [Math.sin(t) * 0.085, 0.006, 0.7 + Math.cos(t) * 0.085];
  const head = { head: true, hc, tilt: t, yaw };
  ell(hc, [0.064, 0.072, 0.088], 'skin', head);
  const jy = 0.014;
  ell([hc[0] - 0.04 * Math.sin(t) - Math.sin(yaw) * jy, hc[1] + Math.cos(yaw) * jy, hc[2] - 0.04 * Math.cos(t)], [0.047, 0.05, 0.05], 'skin', head);
  // Brazos
  [-1, 1].forEach((sx) => {
    const sh = [0.15 * sx, 0, 0.62];
    const [el, hd] = vendorArm(sx);
    ell(sh, [0.04, 0.04, 0.04], 'skin', { seam: true });
    cap(sh, el, 0.029, 'skin');
    cap(el, hd, 0.024, 'skin', { forearm: true });
    ell(hd, [0.024, 0.032, 0.02], 'skin', { hand: true });
  });
  // Mostrador y caja registradora
  box([-0.46, 0.13, 0], [0.46, 0.42, 0.44], 'wood');
  box([-0.49, 0.11, 0.44], [0.49, 0.44, 0.47], 'woodTop');
  box([-0.42, 0.17, 0.47], [-0.25, 0.32, 0.53], 'metal');
  box([-0.4, 0.17, 0.53], [-0.29, 0.22, 0.6], 'metal');
  box([-0.39, 0.165, 0.545], [-0.3, 0.17, 0.59], 'screen');
  return parts;
}

// ── Intersecciones rayo / figura (devuelven la distancia o -1) ──
function hitEllipsoid(o, d, p) {
  const r = p.r;
  const ox = (o[0] - p.c[0]) / r[0], oy = (o[1] - p.c[1]) / r[1], oz = (o[2] - p.c[2]) / r[2];
  const dx = d[0] / r[0], dy = d[1] / r[1], dz = d[2] / r[2];
  const a = dx * dx + dy * dy + dz * dz;
  const b = ox * dx + oy * dy + oz * dz;
  const c = ox * ox + oy * oy + oz * oz - 1;
  const h = b * b - a * c;
  if (h < 0) return -1;
  return (-b - Math.sqrt(h)) / a;
}

function hitCapsule(o, d, p) {
  const pa = p.a, pb = p.b, r = p.r;
  const bx = pb[0] - pa[0], by = pb[1] - pa[1], bz = pb[2] - pa[2];
  const ax = o[0] - pa[0], ay = o[1] - pa[1], az = o[2] - pa[2];
  const baba = bx * bx + by * by + bz * bz;
  const bard = bx * d[0] + by * d[1] + bz * d[2];
  const baoa = bx * ax + by * ay + bz * az;
  const rdoa = d[0] * ax + d[1] * ay + d[2] * az;
  const oaoa = ax * ax + ay * ay + az * az;
  const a = baba - bard * bard;
  if (a > 1e-9) {
    const b = baba * rdoa - baoa * bard;
    const c = baba * oaoa - baoa * baoa - r * r * baba;
    const h = b * b - a * c;
    if (h < 0) return -1;
    const t = (-b - Math.sqrt(h)) / a;
    const y = baoa + t * bard;
    if (y > 0 && y < baba) return t;
    const cx = y <= 0 ? ax : o[0] - pb[0];
    const cy = y <= 0 ? ay : o[1] - pb[1];
    const cz = y <= 0 ? az : o[2] - pb[2];
    const b2 = d[0] * cx + d[1] * cy + d[2] * cz;
    const h2 = b2 * b2 - (cx * cx + cy * cy + cz * cz - r * r);
    return h2 > 0 ? -b2 - Math.sqrt(h2) : -1;
  }
  let best = -1;
  [pa, pb].forEach((q) => {
    const cx = o[0] - q[0], cy = o[1] - q[1], cz = o[2] - q[2];
    const b2 = d[0] * cx + d[1] * cy + d[2] * cz;
    const h2 = b2 * b2 - (cx * cx + cy * cy + cz * cz - r * r);
    if (h2 > 0) {
      const tt = -b2 - Math.sqrt(h2);
      if (tt > 0 && (best < 0 || tt < best)) best = tt;
    }
  });
  return best;
}

function hitBox(o, d, p) {
  let tmin = -Infinity;
  let tmax = Infinity;
  for (let i = 0; i < 3; i += 1) {
    if (Math.abs(d[i]) < 1e-9) {
      if (o[i] < p.lo[i] || o[i] > p.hi[i]) return -1;
      continue;
    }
    let t1 = (p.lo[i] - o[i]) / d[i];
    let t2 = (p.hi[i] - o[i]) / d[i];
    if (t1 > t2) [t1, t2] = [t2, t1];
    if (t1 > tmin) tmin = t1;
    if (t2 < tmax) tmax = t2;
    if (tmin > tmax) return -1;
  }
  return tmin > 0 ? tmin : -1;
}

function partNormal(p, x) {
  let n;
  if (p.kind === 'v') {
    if (x[2] > p.z1 - 1e-4) return [0, 0, 1];
    if (x[2] < p.z0 + 1e-4) return [0, 0, -1];
    const l = Math.sqrt((x[0] - p.cx) ** 2 + (x[1] - p.cy) ** 2) || 1;
    return [(x[0] - p.cx) / l, (x[1] - p.cy) / l, 0];
  }
  if (p.kind === 'e') {
    n = [(x[0] - p.c[0]) / (p.r[0] * p.r[0]), (x[1] - p.c[1]) / (p.r[1] * p.r[1]), (x[2] - p.c[2]) / (p.r[2] * p.r[2])];
  } else if (p.kind === 'c') {
    const bx = p.b[0] - p.a[0], by = p.b[1] - p.a[1], bz = p.b[2] - p.a[2];
    const k = Math.max(0, Math.min(1, ((x[0] - p.a[0]) * bx + (x[1] - p.a[1]) * by + (x[2] - p.a[2]) * bz) / (bx * bx + by * by + bz * bz)));
    n = [x[0] - p.a[0] - bx * k, x[1] - p.a[1] - by * k, x[2] - p.a[2] - bz * k];
  } else {
    n = [0, 0, 0];
    let best = Infinity;
    for (let i = 0; i < 3; i += 1) {
      const dl = Math.abs(x[i] - p.lo[i]);
      const dh = Math.abs(x[i] - p.hi[i]);
      if (dl < best) {
        best = dl;
        n = [0, 0, 0];
        n[i] = -1;
      }
      if (dh < best) {
        best = dh;
        n = [0, 0, 0];
        n[i] = 1;
      }
    }
  }
  const l = Math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]) || 1;
  return [n[0] / l, n[1] / l, n[2] / l];
}

function mixColor(c, ink, k) {
  return [c[0] + (ink[0] - c[0]) * k, c[1] + (ink[1] - c[1]) * k, c[2] + (ink[2] - c[2]) * k];
}

// Cara dibujada con fibra: ojos desparejos, sonrisa torcida, una cara anterior
// mal borrada y una lágrima corrida.
function faceInk(p, x, base) {
  const vx = x[0] - p.hc[0], vy = x[1] - p.hc[1], vz = x[2] - p.hc[2];
  const ct = Math.cos(p.tilt), st = Math.sin(p.tilt);
  const x0 = vx * ct - vz * st;
  const z0 = vx * st + vz * ct;
  const cy = Math.cos(p.yaw), sy = Math.sin(p.yaw);
  const lx = x0 * cy + vy * sy;
  const ly = -x0 * sy + vy * cy;
  if (ly < 0.028) return base;
  const wob = (vnoise(lx * 260, z0 * 260, 3) - 0.5) * 0.004;
  const ink = [34, 29, 27];
  // ojos (el derecho más chico y un poco más alto)
  if (Math.hypot(lx + 0.027, z0 - 0.014) < 0.0125 + wob) return mixColor(base, ink, 0.9);
  if (Math.hypot(lx - 0.029, z0 - 0.019) < 0.0098 + wob) return mixColor(base, ink, 0.9);
  // sonrisa, un poco caída de un lado
  const rr = Math.hypot(lx - 0.002, z0 - 0.002);
  if (Math.abs(rr - 0.039) < 0.0055 + wob && z0 - 0.002 < -0.011 + lx * 0.16) return mixColor(base, ink, 0.88);
  // la cara anterior, borrada (una boca triste)
  const rg = Math.hypot(lx + 0.004, z0 + 0.075);
  if (Math.abs(rg - 0.036) < 0.007 && z0 + 0.075 > 0.019) return mixColor(base, [110, 100, 92], 0.32);
  // lágrima corrida bajo el ojo izquierdo
  if (Math.abs(lx + 0.026 + Math.sin(z0 * 140) * 0.002) < 0.0026 && z0 < 0.0 && z0 > -0.05) return mixColor(base, [90, 84, 80], 0.42 - z0 * -4);
  return base;
}

// Cabeza sin cara (marcas de lápiz) o con la cara tachada
function otherFace(p, x, base) {
  const yaw = p.yaw || 0;
  const vx = x[0] - p.hc[0], vy = x[1] - p.hc[1], lz = x[2] - p.hc[2];
  const lx = vx * Math.cos(yaw) + vy * Math.sin(yaw);
  const ly = -vx * Math.sin(yaw) + vy * Math.cos(yaw);
  if (ly < 0.02) return base;
  if (p.loose === 'sad') {
    if (lz < 0.035 && lz > -0.05 && Math.abs(lx) < 0.045 && Math.sin(lx * 380 + lz * 120) > 0.1) return mixColor(base, [30, 22, 20], 0.85);
    return base;
  }
  if (Math.abs(lx) < 0.0014 || Math.abs(lz - 0.008) < 0.0014) return mixColor(base, [80, 72, 66], 0.55); // dónde va la cara
  return base;
}

// Color del punto
function partColor(p, x, n) {
  if (p.mat === 'skin') {
    // fibra de vidrio amarillenta, con manchas y mugre
    const fine = vhash(Math.floor(x[0] * 140), Math.floor(x[1] * 140), Math.floor(x[2] * 140)); // grano (barato)
    const grime = vnoise(x[0] * 9 + 7, x[1] * 9, x[2] * 9);
    let c = [226, 213, 190];
    const k = 0.92 + fine * 0.1 - grime * 0.14 - (p.hand ? 0.1 : 0) - Math.max(0, 0.5 - x[2]) * 0.2;
    c = [c[0] * k, c[1] * k, c[2] * k * 0.98];
    // saltaduras de pintura
    const chip = vnoise(x[0] * 160 + 11, x[1] * 160, x[2] * 160);
    if (chip > 0.86 && !p.head) c = [150, 143, 132];
    if (p.head && chip > 0.9) c = mixColor(c, [150, 143, 132], 0.7);
    // uniones (cintura, hombros, muñecas)
    if (p.apron === undefined && p.seam && n[2] < 0.2) c = mixColor(c, [90, 80, 70], 0.35);
    if (Math.abs(x[2] - 0.468) < 0.0028) c = mixColor(c, [70, 62, 55], 0.6);
    if (p.forearm && x[2] > 0.5 && vnoise(x[0] * 40, x[1] * 40, x[2] * 40) > 0.75) c = mixColor(c, [196, 180, 120], 0.25); // cinta vieja
    if (p.head) c = faceInk(p, x, c);
    else if (p.blank || p.loose) c = otherFace(p, x, c);
    if (p.apron && n[1] > 0.15 && x[2] < 0.6 && x[2] > 0.33) {
      // delantal de tela, gastado, con una mancha
      const weave = (Math.floor(x[0] * 400) + Math.floor(x[2] * 400)) % 2 ? 0.96 : 1;
      const stain = vnoise(x[0] * 22 + 3, x[1] * 22, x[2] * 22) > 0.68 ? 0.72 : 1;
      let ap = [118, 40, 33].map((v) => v * weave * stain * (0.9 + fine * 0.15));
      if (Math.abs(x[2] - 0.595) < 0.003 || Math.abs(Math.abs(x[0]) - 0.085) < 0.002) ap = mixColor(ap, [190, 150, 120], 0.5); // costuras
      if (Math.abs(x[0] + 0.03) < 0.03 && x[2] > 0.47 && x[2] < 0.5 && n[1] > 0.6) {
        ap = [226, 218, 196];
        if (vnoise(x[0] * 600, 1, x[2] * 600) > 0.62) ap = [40, 36, 40]; // nombre escrito a mano
      }
      return ap;
    }
    return c;
  }
  if (p.mat === 'wood' || p.mat === 'woodTop') {
    const plankW = 0.1 + vhash(Math.floor((x[0] + x[1]) * 9), 4, 4) * 0.02;
    const gap = Math.abs(((x[0] + x[1] + 10) % plankW) - plankW / 2) < 0.003;
    const grain = vnoise(x[0] * 8, x[1] * 8, x[2] * 120);
    const scratch = vhash(Math.floor((x[0] + x[1]) * 300), Math.floor(x[2] * 10), 9) > 0.93;
    let c = p.mat === 'wood' ? [98, 64, 38] : [128, 88, 54];
    c = c.map((v) => v * (0.82 + grain * 0.3));
    if (gap) c = [56, 36, 22];
    if (scratch) c = mixColor(c, [170, 130, 90], 0.4);
    if (p.mat === 'wood' && x[2] < 0.05) c = c.map((v) => v * 0.6); // patada
    return c;
  }
  if (p.mat === 'metal') return [78, 78, 86].map((v) => v * (0.85 + vhash(Math.floor(x[0] * 60), Math.floor(x[1] * 60), Math.floor(x[2] * 60)) * 0.2));
  if (p.mat === 'screen') return [120, 230, 140];
  return [58, 58, 64];
}

// Renderiza el modelo visto en la dirección `angle` (ya en el espacio del modelo)

// Ángulo de la cámara hacia el maniquí, pasado al espacio del modelo (que mira a +y)
function vendorModelAngle() {
  return Math.atan2(VENDOR.y - player.y, VENDOR.x - player.x) + (Math.PI / 2 - VENDOR.facing);
}


// ¿Lo estás mirando?
function vendorOnScreen() {
  if (gameMode !== 'tienda' || shopRoom !== 'tienda') return false;
  const p = projectPoint(VENDOR.x, VENDOR.y);
  return p.forward > 0.2 && p.screenX > -WIDTH * 0.1 && p.screenX < WIDTH * 1.1;
}

// El maniquí te sigue con la cabeza. Y cuando no lo mirás, cambia de pose.
function updateVendor(dt) {
  const vs = vendorState;
  vs.wave = 0;
  // la cabeza gira hacia vos (con un poco de retraso), hasta casi de costado
  const toCam = vendorModelAngle() + Math.PI;
  let target = Math.atan2(Math.sin(toCam - Math.PI / 2), Math.cos(toCam - Math.PI / 2));
  target = Math.max(-1.35, Math.min(1.35, target));
  if (shopRoom === 'tienda') vs.yaw += (target - vs.yaw) * Math.min(1, dt * 1.6);
  let tilt = vs.pose === 'ladeado' ? 0.44 : 0;
  if (dialogue) tilt = dialogue.tilt;
  if (shopIntro && shopIntro.shot === SHOP_INTRO_SHOTS.length - 1) {
    const raise = Math.min(1, Math.max(0, (shopIntro.shotT - 0.6) / 0.5));
    vs.wave = raise;
    tilt = raise * 0.18;
  }
  vs.tilt += (tilt - vs.tilt) * Math.min(1, dt * 6);
  // cambio de pose a escondidas
  if (shopIntro || dialogue) {
    vs.unseen = 0;
    return;
  }
  if (vendorOnScreen()) vs.unseen = 0;
  else {
    vs.unseen += dt;
    if (vs.unseen > 2.5) {
      vs.unseen = -4 - Math.random() * 6; // no cambia todo el tiempo
      if (Math.random() < 0.7) {
        const options = VENDOR_POSES.filter((p) => p !== vs.pose);
        vs.pose = options[Math.floor(Math.random() * options.length)];
        vs.yaw = target; // cuando volvés a mirar, ya te está mirando
        if (shopRoom === 'tienda') playPlasticCreak(Math.max(0.15, 1 - Math.hypot(player.x - VENDOR.x, player.y - VENDOR.y) / 9));
      }
    }
  }
}

// Crujido de plástico (cuando se mueve sin que lo veas)
function playPlasticCreak(volume = 1) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  for (let i = 0; i < 3; i += 1) {
    const at = t + i * (0.05 + Math.random() * 0.07);
    const n = makeNoise(ac, 0.12);
    const bp = makeFilter(ac, 'bandpass', 600 + Math.random() * 900, 9);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, at);
    g.gain.linearRampToValueAtTime(0.22 * volume, at + 0.006);
    g.gain.exponentialRampToValueAtTime(0.001, at + 0.09);
    n.connect(bp).connect(g).connect(out);
    n.start(at);
    n.stop(at + 0.12);
  }
}

// ── Cinemática de entrada ──
// Toma normal: cámara de `from` a `to` ([x, y, ángulo]). Con `look` mira siempre
// a ese punto. Con `orbit` gira alrededor de un punto mirándolo.
const SHOP_INTRO_SHOTS = [
  { dur: 3.6, from: [5.5, 6.4, -2.5], to: [5.5, 6.2, -0.65] }, // la tienda entera, desde la entrada
  { dur: 3.0, from: [8.6, 6.3, -2.95], to: [8.1, 5.9, -2.3] }, // rincón de la izquierda
  { dur: 3.2, from: [6.6, 4.7, 0], to: [4.4, 4.7, 0], look: [5.5, 3.2] }, // travelling por los cajones
  { dur: 2.8, from: [9.3, 1.4, 2.05], to: [9.1, 1.6, 2.55] }, // del fondo hacia la salida
  { dur: 3.0, from: [4.0, 2.2, 0], to: [4.9, 1.6, 0], look: [5.5, 0.0] }, // la puerta de solo personal
  { dur: 3.8, orbit: { x: VENDOR.x, y: VENDOR.y, r: 1.3, a0: -0.95, a1: -0.15 } }, // el vendedor te sigue con la cabeza
  { dur: 4.2, from: [3.15, 4.8, Math.PI], to: [2.65, 4.8, Math.PI] }, // el vendedor saluda
];
const SHOP_INTRO_CUT = 0.28;
let shopIntro = null;

function startShopIntro() {
  shopIntro = { shot: 0, shotT: 0, chimed: false, greeted: false };
  vendorState.pose = 'apoyado';
  applyShopIntroCamera();
}

function smoothStep(k) {
  return k * k * (3 - 2 * k);
}

function applyShopIntroCamera() {
  const s = SHOP_INTRO_SHOTS[shopIntro.shot];
  const k = smoothStep(Math.min(1, shopIntro.shotT / s.dur));
  if (s.orbit) {
    const o = s.orbit;
    const a = o.a0 + (o.a1 - o.a0) * k;
    player.x = o.x + Math.cos(a) * o.r;
    player.y = o.y + Math.sin(a) * o.r;
    player.angle = Math.atan2(o.y - player.y, o.x - player.x);
  } else {
    player.x = s.from[0] + (s.to[0] - s.from[0]) * k;
    player.y = s.from[1] + (s.to[1] - s.from[1]) * k;
    player.angle = s.look ? Math.atan2(s.look[1] - player.y, s.look[0] - player.x) : s.from[2] + (s.to[2] - s.from[2]) * k;
  }
  player.lookOffset = 0;
  player.lookTarget = 0;
  player.bob = 0;
}

function updateShopIntro(dt) {
  const si = shopIntro;
  if (!si) return;
  si.shotT += dt;
  const last = si.shot === SHOP_INTRO_SHOTS.length - 1;
  if (last && !si.chimed && si.shotT > 0.3) {
    si.chimed = true;
    playShopBell();
  }
  if (last && !si.greeted && si.shotT > 1.1) {
    si.greeted = true;
    toast = { text: 'いらっしゃいませ :)', until: performance.now() + 2800 };
  }
  if (si.shotT >= SHOP_INTRO_SHOTS[si.shot].dur) {
    if (last) {
      endShopIntro();
      return;
    }
    si.shot += 1;
    si.shotT = 0;
  }
  applyShopIntroCamera();
}

function endShopIntro() {
  shopIntro = null;
  player.x = SHOP_START.x;
  player.y = SHOP_START.y;
  player.angle = SHOP_START.angle;
  player.lookOffset = 0;
  player.bob = 0;
  keysDown.clear();
  toast = null;
}

// ─────────────────────────────────────────────────────────────
// DIÁLOGO CON EL VENDEDOR, LLAVE DEL PERSONAL Y LA HABITACIÓN DE ATRÁS
// ─────────────────────────────────────────────────────────────
let shopRoom = 'tienda'; // 'tienda' | 'trastienda'
let sawBackRoom = false;

// Habitación de solo personal (detrás de la puerta X)
const BACK_MAP = [
  '#####',
  '#...#',
  '#...#',
  '#...#',
  '##X##', // X: la puerta, vista desde adentro
];
const BACK_START = { x: 2.5, y: 3.45, angle: -Math.PI / 2 };
const BACK_DOOR = { x: 2.5, y: 4.0 }; // cara de la puerta, desde adentro
const STAFF_DOOR = { x: 5.5, y: 1.0 }; // cara de la puerta, desde la tienda

// Llave del personal (no aparece en el pasillo)
ITEM_TYPES.llaveStaff = {
  name: '従業員の鍵',
  article: '',
  sprite: (() => {
    const base = createKeySprite();
    const g = base.getContext('2d');
    g.globalCompositeOperation = 'source-atop';
    g.fillStyle = 'rgba(160,170,180,0.75)'; // plateada y vieja
    g.fillRect(0, 0, base.width, base.height);
    g.globalCompositeOperation = 'source-over';
    g.fillStyle = '#d8d0b8'; // etiqueta de cartón atada al aro
    g.fillRect(18, 6, 38, 22);
    g.fillStyle = '#3a2a20';
    g.fillRect(24, 15, 26, 3);
    return base;
  })(),
  shopOnly: true,
  hint: '関係者以外立入禁止の扉',
};

// ── Diálogo ──
const VENDOR_TALK = {
  saludo: {
    lines: ['……いらっしゃいませ。', 'ゆっくり 見ていってください :)', '時間は たくさん ありますから。'],
    choices: [
      ['奥の扉の 鍵は ある？', 'llave'],
      ['なんでもない', 'nada'],
    ],
  },
  nada: { lines: ['そうですか :)'] },
  llave: {
    lines: ['奥の扉……？', { text: 'あそこには 何も ありませんよ。', jerk: 0.5 }, '……', '本当に 見たいのですか？'],
    choices: [
      ['見たい', 'dar'],
      ['やめておく', 'nada2'],
    ],
  },
  nada2: { lines: ['それがいい :)'] },
  dar: {
    lines: ['わかりました。', { text: 'どうぞ。 従業員の鍵です。', give: 'llaveStaff' }, '中のものには 触らないでくださいね。', { text: 'みんな そう 言われたのに :)', jerk: 0.62 }],
  },
  visto: {
    lines: [{ text: '……見ましたね :)', jerk: 0.4 }, '大丈夫。', 'まだ 決まっていません。'],
  },
};
const VENDOR_SMALLTALK = [
  'まだ 何か？ :)',
  '奥は 寒いでしょう :)',
  'あなたの顔、 いい顔ですね :)',
  '動いていませんよ。 ずっと ここに いました :)',
  '外は 長いでしょう。 ここに いれば いいのに :)',
];
let dialogue = null; // { node, index, shown, choice, tilt, done }
let talkedOnce = false;
let seenVisto = false;

function vendorInView() {
  if (gameMode !== 'tienda' || shopRoom !== 'tienda' || transition || shopIntro || dialogue || inspecting) return false;
  const dx = VENDOR.x - player.x;
  const dy = VENDOR.y - player.y;
  if (Math.hypot(dx, dy) > 1.9) return false;
  let diff = Math.atan2(dy, dx) - player.angle;
  diff = Math.atan2(Math.sin(diff), Math.cos(diff));
  return Math.abs(diff) < 0.5;
}

function startDialogue() {
  let node = 'saludo';
  if (inventory.includes('llaveStaff') || usedStaffKey) {
    if (sawBackRoom && !seenVisto) {
      node = 'visto';
      seenVisto = true;
    } else {
      VENDOR_TALK.charla = { lines: [VENDOR_SMALLTALK[Math.floor(Math.random() * VENDOR_SMALLTALK.length)]] };
      node = 'charla';
    }
  } else if (talkedOnce) {
    VENDOR_TALK.saludoOtra = { lines: ['……おかえりなさい :)'], choices: VENDOR_TALK.saludo.choices };
    node = 'saludoOtra';
  }
  talkedOnce = true;
  dialogue = { node, index: 0, shown: 0, tilt: 0, blip: 0 };
  keysDown.clear();
  vendorState.pose = 'apoyado';
  applyDialogueLine();
}

function dialogueLine() {
  const l = VENDOR_TALK[dialogue.node].lines[dialogue.index];
  return typeof l === 'string' ? { text: l } : l;
}

function applyDialogueLine() {
  const l = dialogueLine();
  dialogue.shown = 0;
  if (l.laugh) {
    playMannequinLaugh();
    if (corrMannequin) corrMannequin.pose = 'silencio'; // se tapa la boca
  } else if (corrMannequin && corrMannequin.pose === 'silencio') corrMannequin.pose = 'manos';
  if (l.jerk) {
    dialogue.tilt = l.jerk; // la cabeza se ladea de golpe
    vendorState.tilt = l.jerk;
    playPlasticCreak(0.9);
  }
  if (l.give && !inventory.includes(l.give)) {
    inventory.push(l.give);
    playPickupSound('llave');
    toast = { text: `${ITEM_TYPES[l.give].name}を手に入れた`, until: performance.now() + 3000 };
  }
}

function dialogueAtChoices() {
  const node = VENDOR_TALK[dialogue.node];
  return node.choices && dialogue.index === node.lines.length - 1 && dialogue.shown >= dialogueLine().text.length;
}

// E / Space: completar la línea o pasar a la siguiente
function advanceDialogue() {
  const node = VENDOR_TALK[dialogue.node];
  const l = dialogueLine();
  if (dialogue.shown < l.text.length) {
    dialogue.shown = l.text.length;
    return;
  }
  if (node.choices && dialogue.index === node.lines.length - 1) return; // hay que elegir
  if (dialogue.index < node.lines.length - 1) {
    dialogue.index += 1;
    applyDialogueLine();
  } else dialogue = null;
}

function chooseDialogue(n) {
  if (!dialogue || !dialogueAtChoices()) return;
  const c = VENDOR_TALK[dialogue.node].choices[n];
  if (!c) return;
  dialogue = { node: c[1], index: 0, shown: 0, tilt: dialogue.tilt * 0.5, blip: 0 };
  applyDialogueLine();
}

function updateDialogue(dt) {
  if (!dialogue) return;
  if (gameMode === 'tienda') {
    // la cámara gira hacia el maniquí
    const target = Math.atan2(VENDOR.y - player.y, VENDOR.x - player.x);
    let diff = target - player.angle;
    diff = Math.atan2(Math.sin(diff), Math.cos(diff));
    player.angle += diff * Math.min(1, dt * 4);
  }
  player.bob *= 0.85;
  const l = dialogueLine();
  if (dialogue.shown < l.text.length) {
    const before = Math.floor(dialogue.shown);
    dialogue.shown = Math.min(l.text.length, dialogue.shown + dt * 16);
    if (Math.floor(dialogue.shown) !== before && before % 2 === 0 && l.text[before] !== ' ') playVendorBlip();
  }
}

// "Voz": un clic seco y grave por cada par de letras
function playVendorBlip() {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const o = makeOsc(ac, 'triangle', 150 + Math.random() * 40);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0, t);
  g.gain.linearRampToValueAtTime(0.05, t + 0.004);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.05);
  o.connect(makeFilter(ac, 'lowpass', 900)).connect(g).connect(ac.destination);
  o.start(t);
  o.stop(t + 0.06);
}

function drawDialogue() {
  if (!dialogue) return;
  const l = dialogueLine();
  const boxH = 150;
  const x = WIDTH * 0.1;
  const y = HEIGHT - boxH - 30;
  const w = WIDTH * 0.8;
  ctx.fillStyle = 'rgba(8,6,5,0.88)';
  ctx.fillRect(x, y, w, boxH);
  ctx.strokeStyle = 'rgba(200,180,150,0.45)';
  ctx.lineWidth = 2;
  ctx.strokeRect(x, y, w, boxH);
  ctx.textAlign = 'left';
  ctx.font = `bold 15px ${UI_FONT}`;
  ctx.fillStyle = '#c9a77a';
  ctx.fillText('店員', x + 20, y + 28);
  ctx.font = `22px ${UI_FONT}`;
  ctx.fillStyle = '#efe6d6';
  ctx.fillText(l.text.slice(0, Math.floor(dialogue.shown)), x + 20, y + 64);
  if (dialogueAtChoices()) {
    ctx.font = `17px ${UI_FONT}`;
    VENDOR_TALK[dialogue.node].choices.forEach((c, i) => {
      ctx.fillStyle = i === 0 ? '#ffe9a8' : 'rgba(239,230,214,0.8)';
      ctx.fillText(`${i + 1}  ${c[0]}`, x + 40, y + 98 + i * 26);
    });
  } else if (dialogue.shown >= l.text.length && Math.floor(performance.now() / 400) % 2 === 0) {
    ctx.font = `14px ${UI_FONT}`;
    ctx.fillStyle = 'rgba(239,230,214,0.7)';
    ctx.textAlign = 'right';
    ctx.fillText('E ▸', x + w - 18, y + boxH - 16);
    ctx.textAlign = 'left';
  }
}

// ── Puerta de solo personal ──
let usedStaffKey = false;
let roomFade = null; // { t, to }

function lookingAt(target, maxDist, maxAngle) {
  const dx = target.x - player.x;
  const dy = target.y - player.y;
  if (Math.hypot(dx, dy) > maxDist) return false;
  let diff = Math.atan2(dy, dx) - player.angle;
  diff = Math.atan2(Math.sin(diff), Math.cos(diff));
  return Math.abs(diff) < maxAngle;
}

function staffDoorInView() {
  if (gameMode !== 'tienda' || transition || shopIntro || dialogue || inspecting || roomFade) return false;
  if (shopRoom === 'tienda') return lookingAt(STAFF_DOOR, 1.4, 0.6);
  return lookingAt(BACK_DOOR, 1.4, 0.6);
}

function useStaffDoor() {
  if (!staffDoorInView()) return false;
  if (shopRoom === 'trastienda') {
    roomFade = { t: 0, to: 'tienda' };
    playSfx('entidadCrujido', { volumeScale: 1 });
    return true;
  }
  const k = inventory.indexOf('llaveStaff');
  if (k === -1 && !usedStaffKey) {
    toast = { text: '鍵がかかっている。', until: performance.now() + 2000 };
    playClicks([300, 260, 340], 0.12); // picaporte trabado
    return true;
  }
  if (k !== -1) {
    inventory.splice(k, 1);
    usedStaffKey = true;
    toast = { text: '従業員の鍵を使った', until: performance.now() + 2000 };
    playClicks([700, 420, 1300], 0.14);
  }
  roomFade = { t: 0, to: 'trastienda' };
  playSfx('entidadCrujido', { volumeScale: 1.3 });
  return true;
}

function updateRoomFade(dt) {
  const f = roomFade;
  if (!f) return;
  const before = f.t;
  f.t += dt;
  if (before < 0.6 && f.t >= 0.6) {
    // a oscuras: cambiar de habitación
    shopRoom = f.to;
    if (f.to === 'trastienda') {
      player.x = BACK_START.x;
      player.y = BACK_START.y;
      player.angle = BACK_START.angle;
      sawBackRoom = true;
    } else {
      player.x = STAFF_DOOR.x;
      player.y = STAFF_DOOR.y + 0.7;
      player.angle = Math.PI / 2;
    }
    player.bob = 0;
    keysDown.clear();
  }
  if (f.t >= 1.2) roomFade = null;
}

function drawRoomFade() {
  if (!roomFade) return;
  const t = roomFade.t;
  const a = t < 0.6 ? t / 0.6 : 1 - (t - 0.6) / 0.6;
  ctx.fillStyle = `rgba(0,0,0,${Math.max(0, Math.min(1, a))})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
}

// La habitación de atrás: oscura, un foco que titila
function drawBackRoomAtmosphere() {
  if (shopRoom !== 'trastienda') return;
  const flick = Math.random() < 0.05 ? 0.25 : 0;
  ctx.save();
  ctx.globalCompositeOperation = 'multiply';
  ctx.fillStyle = 'rgb(200,160,120)'; // un solo foco amarillento
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  ctx.restore();
  ctx.fillStyle = `rgba(6,4,3,${0.32 + flick})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT * 0.45, HEIGHT * 0.08, WIDTH / 2, HEIGHT / 2, Math.hypot(WIDTH, HEIGHT) / 2);
  v.addColorStop(0, 'rgba(255,200,120,0.05)');
  v.addColorStop(1, 'rgba(0,0,0,0.85)');
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
}

// ── Objetos de la habitación (no se agarran: se miran) ──
function propCanvas(w, h) {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  return [c, c.getContext('2d')];
}

// Generador pseudoaleatorio con semilla (para que el trazo "a mano" sea siempre igual)
function seededRand(seed) {
  let s = seed;
  return () => {
    s = (s * 16807) % 2147483647;
    return (s - 1) / 2147483646;
  };
}

// Línea temblorosa, como dibujada a mano
function shakyLine(g, rnd, x1, y1, x2, y2, j = 1.5) {
  g.beginPath();
  g.moveTo(x1, y1);
  const steps = 6;
  for (let i = 1; i <= steps; i += 1) {
    const k = i / steps;
    g.lineTo(x1 + (x2 - x1) * k + (rnd() - 0.5) * j, y1 + (y2 - y1) * k + (rnd() - 0.5) * j);
  }
  g.stroke();
}

function drawMarkerFace(g, rnd, cx, cy, s, kind) {
  g.strokeStyle = '#231d1a';
  g.fillStyle = '#231d1a';
  g.lineWidth = Math.max(1.5, s * 0.09);
  g.lineCap = 'round';
  if (kind === 'blank') return;
  g.beginPath();
  g.arc(cx - s * 0.3 + (rnd() - 0.5) * 2, cy - s * 0.15, s * (0.08 + rnd() * 0.04), 0, Math.PI * 2);
  g.arc(cx + s * 0.3 + (rnd() - 0.5) * 2, cy - s * 0.18, s * (0.07 + rnd() * 0.04), 0, Math.PI * 2);
  g.fill();
  g.beginPath();
  if (kind === 'sad') g.arc(cx, cy + s * 0.45, s * 0.3, 1.15 * Math.PI, 1.85 * Math.PI);
  else g.arc(cx + (rnd() - 0.5) * 2, cy + s * 0.05, s * 0.36, 0.15 * Math.PI, 0.85 * Math.PI);
  g.stroke();
}

function createHeadsCrate() {
  const [c, g] = propCanvas(256, 200);
  const rnd = seededRand(77);
  const heads = [
    [62, 82, 'smile'],
    [118, 70, 'smile'],
    [176, 80, 'smile'],
    [92, 104, 'smile'],
    [150, 102, 'sad'],
    [204, 100, 'blank'],
  ];
  heads.forEach(([x, y, kind]) => {
    const grad = g.createRadialGradient(x - 8, y - 12, 4, x, y, 34);
    grad.addColorStop(0, '#efe4cf');
    grad.addColorStop(1, '#a8987e');
    g.fillStyle = grad;
    g.beginPath();
    g.ellipse(x, y, 25, 31, (rnd() - 0.5) * 0.6, 0, Math.PI * 2);
    g.fill();
    drawMarkerFace(g, rnd, x, y - 2, 22, kind);
    if (kind === 'sad') {
      // tachada con fuerza
      g.strokeStyle = 'rgba(30,20,18,0.85)';
      g.lineWidth = 2;
      for (let i = 0; i < 6; i += 1) shakyLine(g, rnd, x - 20, y - 18 + i * 7, x + 20, y - 22 + i * 7, 3);
    }
  });
  // cajón de madera
  g.fillStyle = '#6b4a2c';
  g.fillRect(20, 112, 216, 86);
  g.strokeStyle = '#3c2814';
  g.lineWidth = 3;
  for (let i = 0; i < 3; i += 1) shakyLine(g, rnd, 20, 112 + i * 29, 236, 112 + i * 29, 2);
  g.strokeRect(20, 112, 216, 86);
  g.fillStyle = '#e8e0cc';
  g.fillRect(96, 140, 70, 26);
  g.fillStyle = '#2a2420';
  g.font = 'bold 16px "MS Gothic", "Yu Gothic", monospace';
  g.textAlign = 'center';
  g.fillText('顔 / 予備', 131, 159);
  return c;
}

function createFacelessMannequin() {
  const [c, g] = propCanvas(160, 300);
  const rnd = seededRand(31);
  const skin = g.createLinearGradient(40, 0, 120, 0);
  skin.addColorStop(0, '#a39478');
  skin.addColorStop(0.5, '#e6dac3');
  skin.addColorStop(1, '#b3a389');
  g.fillStyle = '#3c3c42';
  g.fillRect(76, 220, 8, 74);
  g.beginPath();
  g.ellipse(80, 294, 36, 6, 0, 0, Math.PI * 2);
  g.fill();
  g.fillStyle = skin;
  g.beginPath();
  g.moveTo(44, 92);
  g.quadraticCurveTo(80, 82, 116, 92);
  g.lineTo(108, 170);
  g.lineTo(112, 224);
  g.lineTo(48, 224);
  g.lineTo(52, 170);
  g.closePath();
  g.fill();
  g.fillRect(36, 96, 14, 96); // brazos
  g.fillRect(110, 96, 14, 96);
  g.fillRect(72, 66, 16, 22); // cuello
  g.beginPath();
  g.ellipse(80, 40, 26, 32, 0, 0, Math.PI * 2);
  g.fill();
  // marcas de lápiz: donde va la cara
  g.strokeStyle = 'rgba(60,50,45,0.6)';
  g.lineWidth = 1;
  shakyLine(g, rnd, 80, 14, 80, 68, 1);
  shakyLine(g, rnd, 58, 38, 102, 38, 1);
  // etiqueta colgada del cuello
  g.strokeStyle = '#5a4a3a';
  shakyLine(g, rnd, 74, 84, 66, 112, 1);
  g.fillStyle = '#ddd2b6';
  g.fillRect(52, 110, 30, 22);
  g.fillStyle = '#7a1a14';
  g.font = 'bold 15px "MS Gothic", "Yu Gothic", monospace';
  g.textAlign = 'center';
  g.fillText('次', 67, 127);
  return c;
}

function createTimecards() {
  const [c, g] = propCanvas(220, 260);
  const rnd = seededRand(5);
  g.fillStyle = '#4b4e50';
  g.fillRect(20, 40, 180, 210);
  g.fillStyle = '#2c2e30';
  g.fillRect(28, 48, 164, 194);
  // reloj de fichar arriba
  g.fillStyle = '#6c6f6a';
  g.fillRect(70, 0, 80, 44);
  g.fillStyle = '#d9d4c2';
  g.beginPath();
  g.arc(110, 22, 15, 0, Math.PI * 2);
  g.fill();
  g.strokeStyle = '#222';
  g.lineWidth = 2;
  shakyLine(g, rnd, 110, 22, 110, 11, 0.5);
  shakyLine(g, rnd, 110, 22, 118, 26, 0.5);
  for (let r = 0; r < 4; r += 1) {
    for (let k = 0; k < 4; k += 1) {
      const x = 36 + k * 38;
      const y = 56 + r * 46;
      const newest = r === 3 && k === 3;
      g.fillStyle = newest ? '#f1ecdc' : `rgb(${190 - rnd() * 30},${178 - rnd() * 30},${150 - rnd() * 30})`;
      g.fillRect(x, y - (rnd() * 6), 30, 40);
      g.fillStyle = '#1c1a1a';
      if (!newest) g.fillRect(x + 3, y + 3, 24, 6); // nombre tapado
      g.strokeStyle = 'rgba(40,30,30,0.6)';
      g.lineWidth = 1;
      for (let i = 0; i < 4; i += 1) shakyLine(g, rnd, x + 3, y + 14 + i * 6, x + 26, y + 14 + i * 6, 0.6);
    }
  }
  return c;
}

function createDeadFlashlights() {
  const [c, g] = propCanvas(256, 120);
  const rnd = seededRand(13);
  g.fillStyle = 'rgba(0,0,0,0.35)';
  g.beginPath();
  g.ellipse(128, 108, 118, 12, 0, 0, Math.PI * 2);
  g.fill();
  for (let i = 0; i < 16; i += 1) {
    const x = 30 + rnd() * 196;
    const y = 50 + rnd() * 52;
    g.save();
    g.translate(x, y);
    g.rotate((rnd() - 0.5) * 2.6);
    g.fillStyle = ['#2b2b30', '#5a2220', '#404850', '#6b6a50'][Math.floor(rnd() * 4)];
    g.fillRect(-22, -6, 44, 12);
    g.fillStyle = '#8a8a8a';
    g.fillRect(18, -8, 8, 16);
    g.restore();
  }
  // un zapato y anteojos rotos
  g.fillStyle = '#3a2618';
  g.beginPath();
  g.ellipse(70, 92, 30, 12, -0.2, 0, Math.PI * 2);
  g.fill();
  g.strokeStyle = '#999';
  g.lineWidth = 2;
  g.beginPath();
  g.arc(180, 88, 9, 0, Math.PI * 2);
  g.arc(202, 88, 9, 0, Math.PI * 2);
  g.stroke();
  shakyLine(g, rnd, 176, 82, 186, 94, 0.5);
  return c;
}

function createRulesClipboard() {
  const [c, g] = propCanvas(160, 220);
  const rnd = seededRand(91);
  // banquito
  g.fillStyle = '#4a3220';
  g.fillRect(30, 120, 8, 100);
  g.fillRect(122, 120, 8, 100);
  g.fillRect(20, 110, 120, 14);
  // tablilla con hoja
  g.save();
  g.translate(80, 64);
  g.rotate(-0.08);
  g.fillStyle = '#7a5a36';
  g.fillRect(-46, -58, 92, 116);
  g.fillStyle = '#e9e2cf';
  g.fillRect(-40, -46, 80, 100);
  g.fillStyle = '#888';
  g.fillRect(-14, -62, 28, 12);
  g.fillStyle = '#2a2420';
  g.font = 'bold 11px "MS Gothic", "Yu Gothic", monospace';
  g.textAlign = 'center';
  g.fillText('店員の規則', 0, -30);
  g.strokeStyle = 'rgba(40,30,30,0.75)';
  g.lineWidth = 1;
  for (let i = 0; i < 6; i += 1) shakyLine(g, rnd, -32, -16 + i * 11, 24 + rnd() * 8, -16 + i * 11, 0.8);
  drawMarkerFace(g, rnd, 22, 46, 8, 'smile');
  g.restore();
  return c;
}

function createPhotoBoard() {
  const [c, g] = propCanvas(240, 260);
  const rnd = seededRand(57);
  g.fillStyle = '#4a3a26';
  g.fillRect(40, 150, 8, 110);
  g.fillRect(192, 150, 8, 110);
  g.fillStyle = '#9a7650';
  g.fillRect(10, 10, 220, 160);
  g.fillStyle = '#b48c5e';
  g.fillRect(16, 16, 208, 148);
  const photos = [];
  for (let i = 0; i < 9; i += 1) photos.push([24 + (i % 3) * 66 + rnd() * 8, 22 + Math.floor(i / 3) * 48 + rnd() * 6]);
  photos.forEach(([x, y], i) => {
    g.save();
    g.translate(x + 24, y + 20);
    g.rotate((rnd() - 0.5) * 0.3);
    g.fillStyle = '#efeadc';
    g.fillRect(-26, -20, 52, 42);
    // foto del pasillo: oscuridad con un punto de fuga
    g.fillStyle = '#16120f';
    g.fillRect(-22, -16, 44, 30);
    g.strokeStyle = '#4a3c2e';
    g.lineWidth = 1;
    g.beginPath();
    g.moveTo(-22, -16);
    g.lineTo(-2, -2);
    g.lineTo(-22, 14);
    g.moveTo(22, -16);
    g.lineTo(2, -2);
    g.lineTo(22, 14);
    g.stroke();
    g.fillStyle = i === 8 ? '#cdbfa8' : '#5c5046';
    g.fillRect(-1, -6, 2, 6); // figura al fondo
    if (i !== 8) {
      g.strokeStyle = '#8a1010';
      g.lineWidth = 2;
      shakyLine(g, rnd, -18, -12, 18, 10, 1);
      shakyLine(g, rnd, 18, -12, -18, 10, 1);
    }
    g.fillStyle = '#b01818';
    g.beginPath();
    g.arc(0, -20, 2.5, 0, Math.PI * 2);
    g.fill();
    g.restore();
  });
  return c;
}

const BACK_PROPS = [
  {
    x: 1.4, y: 1.3, height: 0.55, make: createHeadsCrate,
    text: ['マネキンの頭が 箱いっぱい。', 'どれも 同じ顔が 手で 描かれている :)', 'ひとつだけ、 泣き顔が 塗りつぶされている。'],
  },
  {
    x: 2.5, y: 1.2, height: 0.95, make: createFacelessMannequin,
    text: ['顔のない マネキン。', '首の札に 「次」 と 書いてある。', '……背の高さが あなたと 同じだ。'],
  },
  {
    x: 3.6, y: 1.2, height: 0.85, make: createTimecards,
    text: ['タイムカードが 何十枚も。', '名前は 全部 黒く 塗りつぶされている。', '一番新しい 一枚だけ 名前がない。 打刻： 1000歩。'],
  },
  {
    x: 1.4, y: 3.5, height: 0.32, make: createDeadFlashlights,
    text: ['電池の切れた 懐中電灯の山。', '片方だけの靴、 割れた眼鏡。', '前の 客たちの ものだろうか。'],
  },
  {
    x: 3.6, y: 3.3, height: 0.62, make: createRulesClipboard,
    text: ['店員の規則', '一、 客には いつも 笑顔で。', '二、 客を 外に 出さないこと。', '三、 新しい顔が 決まるまで 待つこと :)'],
  },
  {
    x: 1.15, y: 2.4, height: 0.85, make: createPhotoBoard,
    text: ['廊下の写真が 何十枚も 貼ってある。', 'どの写真にも 奥に 小さな 人影。', '一番新しい 一枚には…… あなたの 背中が 写っている。'],
  },
];
BACK_PROPS.forEach((p) => {
  p.sprite = p.make();
});


function backPropInView() {
  if (gameMode !== 'tienda' || shopRoom !== 'trastienda' || inspecting || roomFade) return null;
  let best = null;
  for (const d of BACK_PROPS) {
    const dist = Math.hypot(d.x - player.x, d.y - player.y);
    if (dist > 1.6 || !lookingAt(d, 1.6, 0.45)) continue;
    if (!best || dist < best.dist) best = { d, dist };
  }
  return best && best.d;
}

// Mirar un objeto de cerca (no se guarda en el inventario)
let inspecting = null;

function inspectBackProp() {
  const d = backPropInView();
  if (!d) return false;
  inspecting = d;
  keysDown.clear();
  playSfx('mapaLevantar', { volumeScale: 0.6 });
  return true;
}

function drawInspect() {
  const d = inspecting;
  if (!d) return;
  ctx.fillStyle = 'rgba(4,3,2,0.86)';
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  const model = BACK_OBJECTS.find((o) => o.prop === BACK_PROPS.indexOf(d));
  const side = Math.min(WIDTH * 0.42, HEIGHT * 0.7);
  if (model) {
    const turn = -Math.PI / 2 + Math.sin(performance.now() / 1400) * 0.75; // gira despacio
    ctx.drawImage(renderObjectCloseup(model, turn), WIDTH * 0.25 - side / 2, HEIGHT * 0.5 - side / 2, side, side);
  }
  ctx.textAlign = 'left';
  ctx.font = `19px ${UI_FONT}`;
  ctx.fillStyle = '#e9dfcc';
  // Cortar los renglones para que no se salgan de la pantalla
  const tx = WIDTH * 0.48;
  const lineW = WIDTH * 0.47;
  const rows = [];
  d.text.forEach((line) => {
    let cur = '';
    for (const ch of line) {
      if (cur && ctx.measureText(cur + ch).width > lineW) {
        rows.push(cur);
        cur = ch === ' ' ? '' : ch;
      } else cur += ch;
    }
    rows.push(cur);
  });
  const ty = HEIGHT * 0.5 - rows.length * 17;
  rows.forEach((row, i) => ctx.fillText(row, tx, ty + i * 34));
  ctx.font = `14px ${UI_FONT}`;
  ctx.fillStyle = 'rgba(233,223,204,0.55)';
  ctx.fillText('E  閉じる', tx, ty + rows.length * 34 + 24);
}

// Avisos de la tienda nueva (hablar, puerta del personal, mirar)
function drawShopExtraPrompts() {
  if (vendorInView()) queuePrompt('E', '話す');
  if (staffDoorInView()) {
    if (shopRoom === 'trastienda') queuePrompt('E', '店に戻る');
    else if (inventory.includes('llaveStaff') || usedStaffKey) queuePrompt('E', '従業員の鍵で 開ける');
    else queuePrompt('E', '関係者以外立入禁止');
  }
  if (backPropInView()) queuePrompt('E', '調べる');
}

// ═════════════════════════════════════════════════════════════
// OBJETOS 3D DE LA TIENDA
// Todo lo que hay en la tienda (estanterías, cajones, artículos, el maniquí y
// lo de la habitación de atrás) es un modelo 3D de verdad: se traza un rayo con
// perspectiva por cada píxel, se tapa con las paredes y tiene colisión a su medida.
// Cada objeto: { x, y, turn (cuartos de vuelta), parts, aabb (huella en el piso) }
// Coordenadas locales: x, y del plano, z = altura; el frente mira a +y.
// ═════════════════════════════════════════════════════════════
const RT_SCALE = 0.75; // resolución del render 3D respecto de la pantalla
const oneKid = [null];
let rtQuality = 1; // baja sola si la compu no da abasto
const RT_MAX_W = 560;
const rtCanvas = document.createElement('canvas');
const rtCtx = rtCanvas.getContext('2d');
let rtImage = null;
let rtDepth = null; // distancia de cada píxel del render 3D
const WORLD_LIGHT = (() => {
  const l = [0.12, 0.3, 0.95];
  const m = Math.hypot(l[0], l[1], l[2]);
  return [l[0] / m, l[1] / m, l[2] / m];
})();

// ── Constructores de piezas ──
function mkBox(lo, hi, mat, extra) {
  return { kind: 'b', lo, hi, mat, c: lerp3(lo, hi, 0.5), br: Math.hypot(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) / 2, ...extra };
}
function mkEll(c, r, mat, extra) {
  return { kind: 'e', c, r, mat, br: Math.max(r[0], r[1], r[2]), ...extra };
}
function mkCyl(cx, cy, z0, z1, r, mat, extra) {
  return { kind: 'v', cx, cy, z0, z1, r, mat, c: [cx, cy, (z0 + z1) / 2], br: Math.sqrt(r * r + ((z1 - z0) / 2) ** 2), lo: [cx - r, cy - r, z0], hi: [cx + r, cy + r, z1], ...extra };
}

function hitCylinder(o, d, p) {
  const ox = o[0] - p.cx;
  const oy = o[1] - p.cy;
  const a = d[0] * d[0] + d[1] * d[1];
  let best = -1;
  if (a > 1e-12) {
    const b = ox * d[0] + oy * d[1];
    const c = ox * ox + oy * oy - p.r * p.r;
    const h = b * b - a * c;
    if (h < 0) return -1;
    const t = (-b - Math.sqrt(h)) / a;
    const z = o[2] + d[2] * t;
    if (t > 0 && z >= p.z0 && z <= p.z1) return t;
  }
  if (d[2] > 1e-9 || d[2] < -1e-9) {
    for (const zc of [p.z1, p.z0]) {
      const t = (zc - o[2]) / d[2];
      if (t <= 0) continue;
      const x = ox + d[0] * t;
      const y = oy + d[1] * t;
      if (x * x + y * y <= p.r * p.r && (best < 0 || t < best)) best = t;
    }
  }
  return best;
}

function mkCap(a, b, r, mat, extra) {
  return { kind: 'c', a, b, r, mat, c: lerp3(a, b, 0.5), br: Math.hypot(b[0] - a[0], b[1] - a[1], b[2] - a[2]) / 2 + r, ...extra };
}
// Grupo (para no probar todas las piezas en cada píxel)
// axis: si los hijos son cajas ordenadas sobre ese eje (productos de un estante)
function mkGroup(children, axis) {
  let lo = [Infinity, Infinity, Infinity];
  let hi = [-Infinity, -Infinity, -Infinity];
  children.forEach((p) => {
    for (let i = 0; i < 3; i += 1) {
      lo[i] = Math.min(lo[i], p.lo && p.kind !== 'g' ? p.lo[i] : p.kind === 'g' ? p.lo[i] : p.c[i] - p.br);
      hi[i] = Math.max(hi[i], p.hi && p.kind !== 'g' ? p.hi[i] : p.kind === 'g' ? p.hi[i] : p.c[i] + p.br);
    }
  });
  let maxW = 0;
  if (axis !== undefined) {
    children.sort((a, b) => a.lo[axis] - b.lo[axis]);
    children.forEach((q) => {
      maxW = Math.max(maxW, q.hi[axis] - q.lo[axis]);
    });
  }
  const c = lerp3(lo, hi, 0.5);
  let br = 0;
  children.forEach((p) => {
    br = Math.max(br, Math.hypot(p.c[0] - c[0], p.c[1] - c[1], p.c[2] - c[2]) + p.br);
  });
  return { kind: 'g', children, c, br, lo, hi, axis, maxW };
}

// Calcomanía: un canvas pegado en una cara de una caja
// axis: eje de la normal (0 x, 1 y, 2 z), sign: +1/-1, u/v: ejes de la imagen
function canvasData(c) {
  const g = c.getContext('2d');
  return { w: c.width, h: c.height, data: g.getImageData(0, 0, c.width, c.height).data };
}
function decal(canvas, axis, sign, u, v, flipU = false) {
  return { img: canvasData(canvas), axis, sign, u, v, flipU };
}

function sampleDecal(p, x, n) {
  const d = p.decal;
  if (Math.abs(n[d.axis]) < 0.9 || Math.sign(n[d.axis]) !== d.sign) return null;
  let u = (x[d.u] - p.lo[d.u]) / (p.hi[d.u] - p.lo[d.u]);
  const v = 1 - (x[d.v] - p.lo[d.v]) / (p.hi[d.v] - p.lo[d.v]);
  if (d.flipU) u = 1 - u;
  const px = Math.min(d.img.w - 1, Math.max(0, Math.floor(u * d.img.w)));
  const py = Math.min(d.img.h - 1, Math.max(0, Math.floor(v * d.img.h)));
  const k = (py * d.img.w + px) * 4;
  if (d.img.data[k + 3] < 128) return null;
  return [d.img.data[k], d.img.data[k + 1], d.img.data[k + 2]];
}

// ── Materiales ──
function plankColor(base, along, across, seed) {
  const plankW = 0.09;
  const idx = Math.floor((across + 10) / plankW);
  const gap = Math.abs(((across + 10) % plankW) - plankW / 2) > plankW / 2 - 0.003;
  const tone = 0.82 + vhash(idx, seed, 3) * 0.28;
  const grain = 0.9 + vnoise(along * 9, idx * 3.1, seed) * 0.2;
  if (gap) return [base[0] * 0.45, base[1] * 0.45, base[2] * 0.45];
  return [base[0] * tone * grain, base[1] * tone * grain, base[2] * tone * grain];
}

const MATS = {
  crate: (p, x, n) => {
    if (n[2] > 0.9 && p.openTop) return [40, 28, 18]; // adentro del cajón
    const horiz = Math.abs(n[2]) < 0.5;
    return horiz ? plankColor([150, 112, 70], x[0] + x[1], x[2], 7) : plankColor([150, 112, 70], x[1], x[0], 8);
  },
  cratePost: (p, x) => [92, 66, 40].map((v) => v * (0.85 + vhash(Math.floor(x[2] * 40), 1, 1) * 0.2)),
  shelf: (p, x) => [118, 124, 128].map((v) => v * (0.9 + vhash(Math.floor(x[0] * 50), Math.floor(x[1] * 50), Math.floor(x[2] * 50)) * 0.12)),
  shelfDark: () => [62, 64, 68],
  pegboard: (p, x) => {
    const hole = Math.hypot(((x[1] + 10) % 0.05) - 0.025, ((x[2] + 10) % 0.05) - 0.025) < 0.007;
    return hole ? [30, 30, 32] : [170, 160, 140].map((v) => v * (0.9 + vnoise(x[1] * 6, x[2] * 6, 2) * 0.15));
  },
  priceStrip: (p, x) => {
    const tag = ((x[1] + 10) % 0.2) < 0.06;
    return tag ? [236, 232, 214] : [200, 60, 50];
  },
  product: (p, x, n) => {
    const c = p.col;
    const zr = (x[2] - p.lo[2]) / (p.hi[2] - p.lo[2]);
    if (n[2] > 0.9) return p.cap || [c[0] * 1.1, c[1] * 1.1, c[2] * 1.1]; // tapa
    if (zr > p.l0 && zr < p.l1) {
      // etiqueta: franja clara con una raya del nombre y un logo redondo
      const lab = p.lab;
      const mid = (p.l0 + p.l1) / 2;
      const across = p.kind === 'v' ? Math.atan2(x[1] - p.cy, x[0] - p.cx) * 0.03 : x[0] + x[1];
      if (Math.abs(zr - mid) < (p.l1 - p.l0) * 0.12 && ((across * 60) % 1 + 1) % 1 < 0.7) return p.ink;
      return lab;
    }
    const shade = 0.92 + vhash(Math.floor(zr * 6), p.seed || 1, 3) * 0.08;
    return [c[0] * shade, c[1] * shade, c[2] * shade];
  },
  paper: () => [228, 220, 196],
  redPlastic: (p, x) => [120, 26, 22].map((v) => v * (0.9 + vhash(Math.floor(x[0] * 200), 2, 2) * 0.15)),
  black: () => [28, 28, 30],
  lens: () => [240, 236, 200],
  cork: (p, x) => [176, 136, 92].map((v) => v * (0.85 + vhash(Math.floor(x[0] * 300), Math.floor(x[2] * 300), 4) * 0.25)),
  shoe: (p, x) => [58, 38, 24].map((v) => v * (0.9 + vnoise(x[0] * 40, x[1] * 40, 1) * 0.2)),
  glass: () => [160, 170, 175],
  battery: (p, x) => (x[0] > p.c[0] ? [196, 150, 40] : [36, 36, 36]),
  string: () => [190, 170, 130],
  stool: (p, x) => plankColor([110, 78, 46], x[0], x[1], 12),
};

// ── Intersección de un rayo (en coordenadas locales) con las piezas ──
// Rayo contra caja (slab): deja la entrada en slabIn y la salida en slabOut
let slabIn = 0;
let slabOut = 0;
function slab(o, d, lo, hi) {
  let t0 = -Infinity;
  let t1 = Infinity;
  for (let i = 0; i < 3; i += 1) {
    const di = d[i];
    if (di > -1e-9 && di < 1e-9) {
      if (o[i] < lo[i] || o[i] > hi[i]) return false;
      continue;
    }
    const inv = 1 / di;
    let a = (lo[i] - o[i]) * inv;
    let b = (hi[i] - o[i]) * inv;
    if (a > b) {
      const tmp = a;
      a = b;
      b = tmp;
    }
    if (a > t0) t0 = a;
    if (b < t1) t1 = b;
    if (t0 > t1) return false;
  }
  if (t1 < 0) return false;
  slabIn = t0;
  slabOut = t1;
  return true;
}

function traceParts(parts, o, d, best, out) {
  for (let i = 0; i < parts.length; i += 1) {
    const p = parts[i];
    if (p.kind === 'v') {
      const tv = hitCylinder(o, d, p);
      if (tv > 0 && tv < best) {
        best = tv;
        out.part = p;
      }
      continue;
    }
    if (p.kind === 'g' || p.kind === 'b') {
      // grupos y cajas: prueba con la caja que los envuelve
      if (!slab(o, d, p.lo, p.hi) || slabIn > best) continue;
      if (p.kind === 'b') {
        if (slabIn > 0 && slabIn < best) {
          best = slabIn;
          out.part = p;
        }
        continue;
      }
      if (p.axis !== undefined) {
        // hijos ordenados sobre un eje: probar solo los que cruza el rayo
        const ax = p.axis;
        const ta = Math.max(0, slabIn);
        const tb = Math.min(best, slabOut);
        const va = o[ax] + d[ax] * ta;
        const vb = o[ax] + d[ax] * tb;
        const vmin = Math.min(va, vb) - 1e-4;
        const vmax = Math.max(va, vb) + 1e-4;
        const ch = p.children;
        // búsqueda binaria del primer hijo que puede cruzar el rayo
        const target = vmin - p.maxW;
        let a0 = 0;
        let a1 = ch.length;
        while (a0 < a1) {
          const m = (a0 + a1) >> 1;
          if (ch[m].lo[ax] < target) a0 = m + 1;
          else a1 = m;
        }
        for (let k = a0; k < ch.length; k += 1) {
          const q = ch[k];
          if (q.hi[ax] < vmin) continue;
          if (q.lo[ax] > vmax) break;
          if (q.kind === 'v') {
            const tv = hitCylinder(o, d, q);
            if (tv > 0 && tv < best) {
              best = tv;
              out.part = q;
            }
            continue;
          }
          if (!slab(o, d, q.lo, q.hi)) continue;
          if (slabIn > 0 && slabIn < best) {
            best = slabIn;
            out.part = q;
          }
        }
        continue;
      }
      best = traceParts(p.children, o, d, best, out);
      continue;
    }
    // esferas y cápsulas: descarte rápido con la esfera que las envuelve
    const ox = o[0] - p.c[0], oy = o[1] - p.c[1], oz = o[2] - p.c[2];
    const b = ox * d[0] + oy * d[1] + oz * d[2];
    const c = ox * ox + oy * oy + oz * oz - p.br * p.br;
    if (c > 0 && b > 0) continue;
    const disc = b * b - c;
    if (disc < 0 || -b - Math.sqrt(disc) > best) continue;
    const t = p.kind === 'e' ? hitEllipsoid(o, d, p) : hitCapsule(o, d, p);
    if (t > 0 && t < best) {
      best = t;
      out.part = p;
    }
  }
  return best;
}

// Color con luz para un punto del objeto (todo en coordenadas locales)
function shadeLocal(obj, part, x, d, L, Hv) {
  const n = partNormal(part, x);
  let base = null;
  if (part.decal) base = sampleDecal(part, x, n);
  if (!base) base = MATS[part.mat] ? MATS[part.mat](part, x, n) : partColor(part, x, n);
  if (part.mat === 'screen' || part.mat === 'lens') return base;
  const diff = Math.max(0, n[0] * L[0] + n[1] * L[1] + n[2] * L[2]);
  const fill = Math.max(0, -(n[0] * d[0] + n[1] * d[1])) * 0.22;
  const ao = 0.82 + 0.18 * n[2];
  const light = (0.22 + diff * 0.78 + fill) * ao;
  const glossy = part.mat === 'skin' && !part.apron;
  const spec = glossy || part.mat === 'metal' || part.mat === 'redPlastic' || part.mat === 'glass'
    ? Math.pow(Math.max(0, n[0] * Hv[0] + n[1] * Hv[1] + n[2] * Hv[2]), 12) * (glossy ? 38 : 30)
    : 0;
  return [Math.min(255, base[0] * light + spec), Math.min(255, base[1] * light + spec), Math.min(255, base[2] * light + spec)];
}

// Pasar de mundo a local (giros de 90°)
function objRot(obj) {
  const a = (obj.turn || 0) * (Math.PI / 2);
  obj.cos = Math.round(Math.cos(a));
  obj.sin = Math.round(Math.sin(a));
}
// El motor de paredes estira el mundo a lo ancho: una celda mide ~2,5 veces su
// altura. Los modelos se hacen con medidas reales (en "alturas de pared") y se
// achican en el plano con este factor, igual que las paredes y los sprites.
let shopSXY = 0.4;
function updateShopSXY() {
  shopSXY = (getWallScale() * Math.tan(player.fov / 2) * 2) / WIDTH;
}
function toLocal(obj, wx, wy) {
  const k = shopSXY * (obj.scale || 1);
  const dx = (wx - obj.x) / k;
  const dy = (wy - obj.y) / k;
  return [dx * obj.cos + dy * obj.sin, -dx * obj.sin + dy * obj.cos];
}
function toWorld(obj, lx, ly) {
  const k = shopSXY * (obj.scale || 1);
  return [obj.x + (lx * obj.cos - ly * obj.sin) * k, obj.y + (lx * obj.sin + ly * obj.cos) * k];
}
// Huella en el piso (mundo), según la escala actual
function objAabbs(obj) {
  if (!obj.boxes) return [];
  return obj.boxes.map(([x0, y0, x1, y1]) => {
    const a = toWorld(obj, x0, y0);
    const b = toWorld(obj, x1, y1);
    return [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[0], b[0]), Math.max(a[1], b[1])];
  });
}

function objBounds(obj) {
  const g = mkGroup(obj.parts.slice());
  obj.bc = g.c;
  obj.br = g.br;
  obj.lo = g.lo;
  obj.hi = g.hi;
}

// Esfera que envuelve al objeto (local) y su huella en el piso (mundo)
function finishObject(obj) {
  objRot(obj);
  objBounds(obj);
  return obj;
}

// ¿Choca con algún objeto de la habitación actual?
function shop3DBlocked(x, y, r) {
  for (const obj of shop3DObjects()) {
    for (const [x0, y0, x1, y1] of objAabbs(obj)) {
      if (x > x0 - r && x < x1 + r && y > y0 - r && y < y1 + r) return true;
    }
  }
  return false;
}

// ── Render con perspectiva ──
function drawShop3D() {
  const objs = shop3DObjects();
  if (rtDepth) rtDepth.fill(Infinity);
  if (objs.length === 0 || zBuffer.length === 0) return;
  const t3d = performance.now();
  const RW = Math.max(80, Math.min(RT_MAX_W, Math.round(WIDTH * DPR * RT_SCALE * rtQuality)));
  const RH = Math.max(60, Math.round((RW * HEIGHT) / WIDTH));
  if (rtCanvas.width !== RW || rtCanvas.height !== RH) {
    rtCanvas.width = RW;
    rtCanvas.height = RH;
    rtImage = rtCtx.createImageData(RW, RH);
    rtDepth = new Float32Array(RW * RH);
  }
  const data = rtImage.data;
  data.fill(0);
  rtDepth.fill(Infinity);
  const view = player.angle + player.lookOffset;
  const F = [Math.cos(view), Math.sin(view)];
  const R = [-Math.sin(view), Math.cos(view)];
  const tanHalf = Math.tan(player.fov / 2);
  const scale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const O = [player.x, player.y, 0.5];
  const zLen = zBuffer.length;
  updateShopSXY();
  const isx = 1 / shopSXY;

  // Preparar cada objeto: rectángulo en pantalla, rayo local, luz local
  const live = [];
  for (const obj of objs) {
    if (obj.update) obj.update(obj);
    const sc = obj.scale || 1;
    const brw = obj.br * sc;
    const [wcx, wcy] = toWorld(obj, obj.bc[0], obj.bc[1]);
    const rx = wcx - O[0];
    const ry = wcy - O[1];
    const f = rx * F[0] + ry * F[1];
    const lat = rx * R[0] + ry * R[1];
    if (f + brw < 0.05) continue;
    let x0 = 0, x1 = WIDTH, y0 = 0, y1 = HEIGHT;
    if (f - brw > 0.12) {
      const sx = (WIDTH / 2) * (1 + lat / (f * tanHalf));
      const hw = (brw / (f - brw)) * (WIDTH / 2) / tanHalf;
      const sy = horizon - ((obj.bc[2] * sc - 0.5) * scale) / f;
      const hh = (brw / (f - brw)) * scale;
      x0 = sx - hw;
      x1 = sx + hw;
      y0 = sy - hh;
      y1 = sy + hh;
    }
    if (x1 < 0 || x0 > WIDTH || y1 < 0 || y0 > HEIGHT) continue;
    const ol = toLocal(obj, O[0], O[1]);
    const Ll = [WORLD_LIGHT[0] * obj.cos + WORLD_LIGHT[1] * obj.sin, -WORLD_LIGHT[0] * obj.sin + WORLD_LIGHT[1] * obj.cos, WORLD_LIGHT[2]];
    live.push({ obj, x0, x1, y0, y1, fmin: f - brw, o: [ol[0], ol[1], 0.5 / sc], isc: 1 / sc, L: Ll, kids: [] });
  }
  if (live.length === 0) return;

  const out = { part: null };
  const d = [0, 0, 0];
  const dl = [0, 0, 0];
  const col = [];
  for (let ci = 0; ci < RW; ci += 1) {
    const sx = ((ci + 0.5) / RW) * WIDTH;
    const wallZ = zBuffer[Math.min(zLen - 1, Math.floor((sx / WIDTH) * zLen))];
    const latF = ((sx / WIDTH) * 2 - 1) * tanHalf;
    const dx = F[0] + R[0] * latF;
    const dy = F[1] + R[1] * latF;
    // Objetos que cruza esta columna: prueba en el plano (s = distancia hacia adelante)
    col.length = 0;
    for (const l of live) {
      if (sx < l.x0 || sx > l.x1 || l.fmin > wallZ) continue;
      const ob = l.obj;
      const ldx = (dx * ob.cos + dy * ob.sin) * isx * l.isc;
      const ldy = (-dx * ob.sin + dy * ob.cos) * isx * l.isc;
      let s0 = 0;
      let s1 = wallZ === Infinity ? 60 : wallZ;
      let miss = false;
      for (let ax = 0; ax < 2; ax += 1) {
        const di = ax === 0 ? ldx : ldy;
        const oi = l.o[ax];
        if (di > -1e-9 && di < 1e-9) {
          if (oi < ob.lo[ax] || oi > ob.hi[ax]) miss = true;
          continue;
        }
        let ta = (ob.lo[ax] - oi) / di;
        let tb = (ob.hi[ax] - oi) / di;
        if (ta > tb) {
          const tmp = ta;
          ta = tb;
          tb = tmp;
        }
        if (ta > s0) s0 = ta;
        if (tb < s1) s1 = tb;
      }
      if (miss || s0 > s1) continue;
      l.s0 = s0;
      l.s1 = s1;
      l.ldx = ldx;
      l.ldy = ldy;
      // piezas grandes (grupos y cajas) que cruza esta columna, con su tramo
      l.kids.length = 0;
      for (const q of ob.parts) {
        if (!q.lo) {
          l.kids.push(q, s0, s1);
          continue;
        }
        let q0 = s0;
        let q1 = s1;
        let qmiss = false;
        for (let ax = 0; ax < 2; ax += 1) {
          const di = ax === 0 ? ldx : ldy;
          const oi = l.o[ax];
          if (di > -1e-9 && di < 1e-9) {
            if (oi < q.lo[ax] || oi > q.hi[ax]) qmiss = true;
            continue;
          }
          let ta = (q.lo[ax] - oi) / di;
          let tb = (q.hi[ax] - oi) / di;
          if (ta > tb) {
            const tmp = ta;
            ta = tb;
            tb = tmp;
          }
          if (ta > q0) q0 = ta;
          if (tb < q1) q1 = tb;
        }
        if (!qmiss && q0 <= q1) l.kids.push(q, q0, q1);
      }
      if (l.kids.length === 0) continue;
      col.push(l);
    }
    if (col.length === 0) continue;
    let ry0 = HEIGHT, ry1 = 0;
    for (const l of col) {
      if (l.y0 < ry0) ry0 = l.y0;
      if (l.y1 > ry1) ry1 = l.y1;
    }
    const r0 = Math.max(0, Math.floor((ry0 / HEIGHT) * RH));
    const r1 = Math.min(RH - 1, Math.ceil((ry1 / HEIGHT) * RH));
    for (let ri = r0; ri <= r1; ri += 1) {
      const sy = ((ri + 0.5) / RH) * HEIGHT;
      const dz = (horizon - sy) / scale;
      const len = Math.sqrt((dx * dx + dy * dy) * isx * isx + dz * dz); // largo del rayo en medidas locales
      let best = (wallZ === Infinity ? 60 : wallZ) * len; // hasta la pared
      let hit = null;
      let hitPart = null;
      for (const l of col) {
        // ¿a qué altura entra y sale el rayo de la caja del objeto?
        const dzl = dz * l.isc; // en medidas del modelo (escala propia)
        const za = l.o[2] + l.s0 * dzl;
        const zb = l.o[2] + l.s1 * dzl;
        if ((za > l.obj.hi[2] && zb > l.obj.hi[2]) || (za < l.obj.lo[2] && zb < l.obj.lo[2])) continue;
        if (l.s0 * len > best) continue;
        const lenL = len * l.isc;
        dl[0] = l.ldx / lenL;
        dl[1] = l.ldy / lenL;
        dl[2] = dzl / lenL;
        const kids = l.kids;
        for (let q = 0; q < kids.length; q += 3) {
          const part = kids[q];
          if (part.lo) {
            const qa = l.o[2] + kids[q + 1] * dzl;
            const qb = l.o[2] + kids[q + 2] * dzl;
            if ((qa > part.hi[2] && qb > part.hi[2]) || (qa < part.lo[2] && qb < part.lo[2])) continue;
            if (kids[q + 1] * len > best) continue;
          }
          oneKid[0] = part;
          out.part = null;
          const t = traceParts(oneKid, l.o, dl, best * l.isc, out) / l.isc; // de vuelta a medidas comunes
          if (out.part && t < best) {
            best = t;
            hit = l;
            hitPart = out.part;
          }
        }
      }
      if (!hit) continue;
      const hlen = len * hit.isc;
      dl[0] = hit.ldx / hlen;
      dl[1] = hit.ldy / hlen;
      dl[2] = (dz * hit.isc) / hlen;
      const tl = best * hit.isc;
      const x = [hit.o[0] + dl[0] * tl, hit.o[1] + dl[1] * tl, hit.o[2] + dl[2] * tl];
      const hx = hit.L[0] - dl[0], hy = hit.L[1] - dl[1], hz = hit.L[2] - dl[2];
      const hl = Math.sqrt(hx * hx + hy * hy + hz * hz) || 1;
      const c = shadeLocal(hit.obj, hitPart, x, dl, hit.L, [hx / hl, hy / hl, hz / hl]);
      // un poco de niebla con la distancia
      const fog = Math.max(0.55, 1 - (best / len) * 0.035);
      const k = (ri * RW + ci) * 4;
      data[k] = c[0] * fog;
      data[k + 1] = c[1] * fog;
      data[k + 2] = c[2] * fog;
      data[k + 3] = 255;
      rtDepth[ri * RW + ci] = best / len;
    }
  }
  rtCtx.putImageData(rtImage, 0, 0);
  const spent = performance.now() - t3d;
  if (spent > 14) rtQuality = Math.max(0.45, rtQuality - 0.07);
  else if (spent < 8) rtQuality = Math.min(1, rtQuality + 0.02);
  drawShop3DShadows(live);
  ctx.save();
  ctx.imageSmoothingEnabled = true;
  ctx.drawImage(rtCanvas, 0, 0, WIDTH, HEIGHT);
  ctx.restore();
}

// Sombra suave en el piso, debajo de cada objeto
function drawShop3DShadows(live) {
  const tanHalf = Math.tan(player.fov / 2);
  const scale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  for (const { obj } of live) {
    for (const [x0, y0, x1, y1] of objAabbs(obj)) {
      [[0.09, 0.18], [0.03, 0.22]].forEach(([grow, alpha]) => {
        const pts = [];
        const cx = (x0 + x1) / 2;
        const cy = (y0 + y1) / 2;
        const rx = (x1 - x0) / 2 + grow;
        const ry = (y1 - y0) / 2 + grow;
        for (let i = 0; i < 16; i += 1) {
          const a = (i / 16) * Math.PI * 2;
          // forma de caja redondeada
          const ca = Math.cos(a);
          const sa = Math.sin(a);
          const k = 1 / Math.pow(Math.pow(Math.abs(ca), 4) + Math.pow(Math.abs(sa), 4), 0.25);
          const p = projectPoint(cx + ca * rx * k, cy + sa * ry * k);
          if (p.forward < 0.15) return;
          pts.push([p.screenX, horizon + (0.5 * scale) / p.forward]);
        }
        const center = projectPoint(cx, cy);
        const zi = Math.min(zBuffer.length - 1, Math.max(0, Math.floor((center.screenX / WIDTH) * zBuffer.length)));
        if (zBuffer[zi] < center.forward - 0.4) return;
        ctx.fillStyle = `rgba(0,0,0,${alpha})`;
        ctx.beginPath();
        pts.forEach(([px, py], i) => (i ? ctx.lineTo(px, py) : ctx.moveTo(px, py)));
        ctx.closePath();
        ctx.fill();
      });
    }
  }
  void tanHalf;
}

// Vista de cerca (al revisar un objeto): el modelo girando, sin perspectiva
const inspectCanvas = document.createElement('canvas');
inspectCanvas.width = 190;
inspectCanvas.height = 190;
const inspectCtx = inspectCanvas.getContext('2d');
const inspectImage = inspectCtx.createImageData(190, 190);

function renderObjectCloseup(obj, angle) {
  const W = 190;
  const H = 190;
  const data = inspectImage.data;
  data.fill(0);
  const half = obj.br * 1.05;
  const d = [Math.cos(angle) * 0.94, Math.sin(angle) * 0.94, -0.34];
  const dlen = Math.hypot(d[0], d[1], d[2]);
  d[0] /= dlen;
  d[1] /= dlen;
  d[2] /= dlen;
  const R = [-Math.sin(angle), Math.cos(angle), 0];
  const U = [R[1] * d[2] - R[2] * d[1], R[2] * d[0] - R[0] * d[2], R[0] * d[1] - R[1] * d[0]];
  if (U[2] < 0) {
    U[0] = -U[0];
    U[1] = -U[1];
    U[2] = -U[2];
  }
  const L = WORLD_LIGHT;
  const Hv = [L[0] - d[0], L[1] - d[1], L[2] - d[2]];
  const hl = Math.hypot(Hv[0], Hv[1], Hv[2]);
  Hv[0] /= hl;
  Hv[1] /= hl;
  Hv[2] /= hl;
  const out = { part: null };
  const o = [0, 0, 0];
  for (let j = 0; j < H; j += 1) {
    const v = (1 - (j + 0.5) / H) * 2 * half - half;
    for (let i = 0; i < W; i += 1) {
      const u = ((i + 0.5) / W) * 2 * half - half;
      o[0] = obj.bc[0] + R[0] * u + U[0] * v - d[0] * 4;
      o[1] = obj.bc[1] + R[1] * u + U[1] * v - d[1] * 4;
      o[2] = obj.bc[2] + R[2] * u + U[2] * v - d[2] * 4;
      out.part = null;
      const t = traceParts(obj.parts, o, d, Infinity, out);
      if (!out.part) continue;
      const x = [o[0] + d[0] * t, o[1] + d[1] * t, o[2] + d[2] * t];
      const c = shadeLocal(obj, out.part, x, d, L, Hv);
      const k = (j * W + i) * 4;
      data[k] = c[0];
      data[k + 1] = c[1];
      data[k + 2] = c[2];
      data[k + 3] = 255;
    }
  }
  inspectCtx.putImageData(inspectImage, 0, 0);
  return inspectCanvas;
}

// ═════════════════════════════════════════════════════════════
// MODELOS
// ═════════════════════════════════════════════════════════════
// Cajón de madera abierto (w = ancho en x, dp = fondo en y, h = alto)
function crateParts(w, dp, h) {
  const parts = [mkBox([-w / 2, -dp / 2, 0], [w / 2, dp / 2, h], 'crate', { openTop: true })];
  [[-1, -1], [1, -1], [-1, 1], [1, 1]].forEach(([sx, sy]) => {
    parts.push(mkBox([sx * w / 2 - 0.022 - (sx > 0 ? 0 : -0.0), sy * dp / 2 - 0.022, 0], [sx * w / 2 + 0.008, sy * dp / 2 + 0.008, h + 0.006], 'cratePost'));
  });
  // listón alrededor del borde
  parts.push(mkBox([-w / 2 - 0.006, -dp / 2 - 0.006, h - 0.03], [w / 2 + 0.006, -dp / 2 + 0.004, h], 'cratePost'));
  parts.push(mkBox([-w / 2 - 0.006, dp / 2 - 0.004, h - 0.03], [w / 2 + 0.006, dp / 2 + 0.006, h], 'cratePost'));
  return parts;
}

// Linterna acostada (z = altura del piso donde está apoyada)
function flashlightParts(cx, cy, z, dir = 1, mat = 'redPlastic', lens = 'lens') {
  const r = 0.028;
  const zz = z + r;
  const p = [];
  p.push(mkCap([cx - 0.09 * dir, cy, zz], [cx + 0.06 * dir, cy, zz], r, mat));
  p.push(mkCap([cx + 0.06 * dir, cy, zz + 0.006], [cx + 0.105 * dir, cy, zz + 0.006], 0.04, 'metal'));
  p.push(mkEll([cx + 0.142 * dir, cy, zz + 0.006], [0.008, 0.033, 0.033], lens));
  p.push(mkBox([cx - 0.02, cy - 0.01, zz + r - 0.004], [cx + 0.01, cy + 0.01, zz + r + 0.008], 'black'));
  return p;
}

function mapCanvas(plus) {
  const [c, g] = propCanvas(256, 180);
  const rnd = seededRand(plus ? 404 : 202);
  g.fillStyle = '#e4dcc4';
  g.fillRect(0, 0, 256, 180);
  g.fillStyle = 'rgba(120,100,70,0.25)';
  g.fillRect(126, 0, 4, 180); // doblez
  g.fillRect(0, 88, 256, 3);
  g.strokeStyle = '#3a3026';
  g.lineWidth = 6;
  shakyLine(g, rnd, 14, 90, 242, 90, 4); // el pasillo
  g.lineWidth = 2;
  for (let x = 24; x < 240; x += 18 + rnd() * 16) {
    const up = rnd() < 0.5;
    shakyLine(g, rnd, x, 90, x, up ? 70 : 110, 1.5);
  }
  g.font = 'bold 14px "MS Gothic", "Yu Gothic", monospace';
  g.fillStyle = '#3a3026';
  g.fillText('1000', 206, 140);
  g.strokeStyle = '#7a1a14';
  g.lineWidth = 3;
  shakyLine(g, rnd, 228, 80, 240, 100, 1);
  shakyLine(g, rnd, 240, 80, 228, 100, 1);
  if (plus) {
    g.fillStyle = '#b01818';
    for (let i = 0; i < 7; i += 1) {
      g.beginPath();
      g.arc(30 + rnd() * 190, 70 + rnd() * 40, 5, 0, Math.PI * 2);
      g.fill();
    }
  }
  return c;
}

// Cajón con un artículo arriba (linterna / mapa / mapa actualizado)
function displayParts(type, owned) {
  const h = 0.3;
  const parts = crateParts(0.5, 0.4, h);
  if (owned) {
    // solo queda el cartelito vacío
    parts.push(mkBox([-0.07, -0.205, h - 0.12], [0.07, -0.2, h - 0.05], 'paper'));
    return parts;
  }
  // (el artículo se dibuja como imagen arriba del cajón: drawShopItemSprites)
  return parts;
}

// Góndola de dos caras (largo en y, frente de productos hacia +x y -x)
function gondolaParts(seed) {
  const rnd = seededRand(seed);
  const LY = 2.35;
  const DX = 0.3;
  const H = 0.88;
  const parts = [];
  parts.push(mkBox([-DX, -LY, 0], [DX, LY, 0.06], 'shelfDark'));
  parts.push(mkBox([-0.015, -LY, 0.06], [0.015, LY, H], 'pegboard'));
  parts.push(mkBox([-DX, -LY - 0.02, 0], [DX, -LY + 0.01, H], 'shelf'));
  parts.push(mkBox([-DX, LY - 0.01, 0], [DX, LY + 0.02, H], 'shelf'));
  const palette = [
    [[150, 40, 36], [230, 214, 170]],
    [[40, 80, 120], [220, 220, 200]],
    [[200, 170, 60], [60, 40, 30]],
    [[70, 110, 60], [230, 225, 200]],
    [[120, 90, 140], [240, 230, 210]],
    [[210, 120, 50], [250, 240, 220]],
    [[60, 60, 64], [210, 200, 160]],
    [[170, 160, 150], [120, 30, 30]],
  ];
  const levels = [0.06, 0.27, 0.48, 0.69];
  levels.forEach((z, li) => {
    [-1, 1].forEach((side) => {
      const group = [];
      const shelfParts = [];
      const x0 = side > 0 ? 0.015 : -DX;
      const x1 = side > 0 ? DX : -0.015;
      if (li > 0) {
        shelfParts.push(mkBox([x0, -LY + 0.01, z - 0.015], [x1, LY - 0.01, z], 'shelf'));
        shelfParts.push(mkBox(side > 0 ? [DX - 0.004, -LY + 0.01, z - 0.04] : [-DX - 0.002, -LY + 0.01, z - 0.04], side > 0 ? [DX + 0.002, LY - 0.01, z] : [-DX + 0.004, LY - 0.01, z], 'priceStrip'));
      }
      // productos: cajas, latas y botellas (con huecos donde falta mercadería)
      let y = -LY + 0.05;
      const maxH = 0.15;
      while (y < LY - 0.1) {
        const kind = rnd();
        const pal = palette[Math.floor(rnd() * palette.length)];
        const extra = { col: pal[0], lab: pal[1], ink: pal[0].map((v) => v * 0.55), l0: 0.3 + rnd() * 0.1, l1: 0.62 + rnd() * 0.1, seed: Math.floor(rnd() * 99) };
        if (rnd() < 0.14) {
          y += 0.1 + rnd() * 0.12; // hueco
          continue;
        }
        const count = 1 + Math.floor(rnd() * 3); // del mismo producto, uno al lado del otro
        for (let i = 0; i < count && y < LY - 0.1; i += 1) {
          if (kind < 0.45) {
            const w = 0.06 + rnd() * 0.05;
            const ph = 0.06 + rnd() * (maxH - 0.06);
            const depth = 0.1 + rnd() * 0.1;
            const front = side > 0 ? DX - 0.03 : -DX + 0.03;
            const lo = side > 0 ? [front - depth, y, z] : [front, y, z];
            const hi = side > 0 ? [front, y + w, z + ph] : [front + depth, y + w, z + ph];
            group.push(mkBox(lo, hi, 'product', extra));
            y += w + 0.012;
          } else if (kind < 0.8) {
            const r = 0.026 + rnd() * 0.012;
            const ph = 0.07 + rnd() * 0.05;
            const cx = side > 0 ? DX - 0.035 - r : -DX + 0.035 + r;
            group.push(mkCyl(cx, y + r, z, z + ph, r, 'product', { ...extra, cap: [150, 150, 154] }));
            y += r * 2 + 0.01;
          } else {
            const r = 0.022 + rnd() * 0.008;
            const ph = 0.1 + rnd() * 0.04;
            const cx = side > 0 ? DX - 0.035 - r : -DX + 0.035 + r;
            group.push(mkCyl(cx, y + r, z, z + ph, r, 'product', { ...extra, l0: 0.25, l1: 0.55 }));
            group.push(mkCyl(cx, y + r, z + ph, z + ph + 0.035, r * 0.4, 'product', { ...extra, l0: 2, l1: 3, cap: pal[1] }));
            y += r * 2 + 0.012;
          }
        }
        y += 0.01;
      }
      shelfParts.push(mkGroup(group, 1)); // productos ordenados a lo largo
      parts.push(mkGroup(shelfParts));
    });
  });
  // techo de la góndola
  parts.push(mkBox([-DX, -LY, H - 0.015], [DX, LY, H], 'shelf'));
  return [mkGroup(parts.slice(0, 4).concat(parts.slice(-1))), ...parts.slice(4, -1)];
}

// ── Habitación de atrás ──
function labelCanvas(text, w = 160, h = 56, bg = '#e8e0cc', fg = '#2a2420', font = 22) {
  const [c, g] = propCanvas(w, h);
  g.fillStyle = bg;
  g.fillRect(0, 0, w, h);
  g.fillStyle = fg;
  g.font = `bold ${font}px "MS Gothic", "Yu Gothic", monospace`;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText(text, w / 2, h / 2 + 2);
  return c;
}

function cropCanvas(src, x, y, w, h) {
  const [c, g] = propCanvas(w, h);
  g.drawImage(src, x, y, w, h, 0, 0, w, h);
  return c;
}

// Cabeza de maniquí con cara dibujada (para el cajón)
function headPart(c, yaw, kind) {
  return mkEll(c, [0.058, 0.064, 0.075], 'skin', { head: kind === 'smile', loose: kind, hc: c, tilt: 0, yaw });
}

function headsCrateParts() {
  const h = 0.3;
  const parts = crateParts(0.56, 0.4, h);
  parts.push(mkBox([-0.08, 0.2, 0.1], [0.08, 0.206, 0.17], 'paper', { decal: decal(labelCanvas('顔 / 予備'), 1, 1, 0, 2) }));
  const heads = [
    [[-0.17, -0.06, h + 0.02], 0.3, 'smile'],
    [[-0.04, -0.09, h + 0.04], -0.2, 'smile'],
    [[0.12, -0.07, h + 0.03], 0.5, 'smile'],
    [[-0.12, 0.08, h + 0.01], -0.6, 'smile'],
    [[0.04, 0.07, h + 0.02], 0.1, 'sad'],
    [[0.18, 0.09, h + 0.0], -0.9, 'blank'],
  ];
  heads.forEach(([c, yaw, kind]) => parts.push(headPart(c, yaw, kind)));
  return parts;
}

// Maniquí sin cara, de cuerpo entero (mismo modelo que el vendedor)
function facelessParts() {
  const S = 0.86;
  const Z = 0.2;
  const P = (x, y, z) => [x * S, y * S, z * S + Z];
  const parts = [];
  // piernas
  [-1, 1].forEach((sx) => {
    parts.push(mkCap([0.055 * sx, 0, 0.44], [0.058 * sx, 0.006, 0.24], 0.04, 'skin'));
    parts.push(mkCap([0.058 * sx, 0.006, 0.24], [0.056 * sx, 0, 0.05], 0.03, 'skin'));
    parts.push(mkEll([0.056 * sx, 0.03, 0.022], [0.03, 0.06, 0.022], 'skin'));
  });
  parts.push(mkEll(P(0, 0, 0.3), [0.115 * S, 0.075 * S, 0.06 * S], 'skin'));
  parts.push(mkEll(P(0, 0, 0.41), [0.095 * S, 0.066 * S, 0.085 * S], 'skin'));
  parts.push(mkEll(P(0, 0, 0.545), [0.135 * S, 0.08 * S, 0.11 * S], 'skin'));
  parts.push(mkCap(P(-0.14, 0, 0.622), P(0, 0, 0.655), 0.034 * S, 'skin'));
  parts.push(mkCap(P(0.14, 0, 0.622), P(0, 0, 0.655), 0.034 * S, 'skin'));
  parts.push(mkCap(P(0, 0, 0.64), P(0, 0.004, 0.71), 0.027 * S, 'skin'));
  const hc = P(0, 0.006, 0.785);
  parts.push(mkEll(hc, [0.064 * S, 0.072 * S, 0.088 * S], 'skin', { blank: true, hc }));
  parts.push(mkEll(P(0, 0.02, 0.745), [0.047 * S, 0.05 * S, 0.05 * S], 'skin'));
  [-1, 1].forEach((sx) => {
    const sh = P(0.15 * sx, 0, 0.62);
    const el = P(0.17 * sx, 0.0, 0.43);
    const hd = P(0.16 * sx, 0.02, 0.27);
    parts.push(mkEll(sh, [0.04 * S, 0.04 * S, 0.04 * S], 'skin', { seam: true }));
    parts.push(mkCap(sh, el, 0.029 * S, 'skin'));
    parts.push(mkCap(el, hd, 0.024 * S, 'skin', { forearm: true }));
    parts.push(mkEll(hd, [0.024 * S, 0.02 * S, 0.034 * S], 'skin', { hand: true }));
  });
  // etiqueta "次" colgada del cuello
  parts.push(mkCap(P(-0.02, 0.06, 0.66), P(-0.05, 0.085, 0.56), 0.002, 'string'));
  parts.push(mkBox(P(-0.09, 0.085, 0.49), P(-0.01, 0.09, 0.56), 'paper', { decal: decal(labelCanvas('次', 80, 64, '#ddd2b6', '#7a1a14', 38), 1, 1, 0, 2) }));
  return parts;
}

function timecardParts() {
  const cards = cropCanvas(createTimecards(), 20, 40, 180, 210);
  const parts = [];
  parts.push(mkBox([-0.22, -0.02, 0.22], [0.22, 0.03, 0.78], 'metal', { decal: decal(cards, 1, 1, 0, 2) }));
  // reloj de fichar arriba
  const clock = cropCanvas(createTimecards(), 70, 0, 80, 44);
  parts.push(mkBox([-0.1, -0.03, 0.79], [0.1, 0.05, 0.9], 'shelfDark', { decal: decal(clock, 1, 1, 0, 2) }));
  parts.push(mkCap([-0.18, 0, 0], [-0.18, 0, 0.23], 0.012, 'shelfDark'));
  parts.push(mkCap([0.18, 0, 0], [0.18, 0, 0.23], 0.012, 'shelfDark'));
  parts.push(mkBox([-0.24, -0.1, 0], [0.24, 0.1, 0.015], 'shelfDark'));
  return parts;
}

function flashlightPileParts() {
  const rnd = seededRand(13);
  const parts = [];
  for (let i = 0; i < 9; i += 1) {
    const cx = (rnd() - 0.5) * 0.36;
    const cy = (rnd() - 0.5) * 0.26;
    const a = rnd() * Math.PI;
    const z = i < 5 ? 0 : 0.04;
    const r = 0.024;
    const mat = ['redPlastic', 'black', 'metal', 'shelfDark'][Math.floor(rnd() * 4)];
    const dx = Math.cos(a) * 0.08;
    const dy = Math.sin(a) * 0.08;
    parts.push(mkCap([cx - dx, cy - dy, z + r], [cx + dx, cy + dy, z + r], r, mat));
    parts.push(mkCap([cx + dx, cy + dy, z + r + 0.004], [cx + dx * 1.4, cy + dy * 1.4, z + r + 0.004], 0.034, 'metal'));
  }
  for (let i = 0; i < 6; i += 1) {
    const cx = (rnd() - 0.5) * 0.4;
    const cy = (rnd() - 0.5) * 0.3;
    parts.push(mkCap([cx - 0.022, cy, 0.012], [cx + 0.022, cy, 0.012], 0.012, 'battery'));
  }
  parts.push(mkEll([-0.24, 0.1, 0.03], [0.05, 0.11, 0.03], 'shoe'));
  parts.push(mkEll([-0.24, 0.06, 0.05], [0.04, 0.05, 0.02], 'shoe'));
  parts.push(mkEll([0.2, 0.12, 0.004], [0.022, 0.022, 0.003], 'glass'));
  parts.push(mkEll([0.25, 0.12, 0.004], [0.022, 0.022, 0.003], 'glass'));
  parts.push(mkCap([0.222, 0.12, 0.005], [0.228, 0.12, 0.005], 0.003, 'black'));
  return parts;
}

function rulesCanvas() {
  const [c, g] = propCanvas(200, 260);
  const rnd = seededRand(91);
  g.fillStyle = '#e9e2cf';
  g.fillRect(0, 0, 200, 260);
  g.fillStyle = '#2a2420';
  g.font = 'bold 22px "MS Gothic", "Yu Gothic", monospace';
  g.textAlign = 'center';
  g.fillText('店員の規則', 100, 40);
  g.font = '15px "MS Gothic", "Yu Gothic", monospace';
  g.textAlign = 'left';
  ['一、笑顔で', '二、外に出さない', '三、顔が決まる', '　　まで待つ'].forEach((t, i) => g.fillText(t, 18, 84 + i * 34));
  drawMarkerFace(g, rnd, 160, 226, 16, 'smile');
  return c;
}

function stoolClipboardParts() {
  const parts = [];
  parts.push(mkBox([-0.16, -0.16, 0.34], [0.16, 0.16, 0.37], 'stool'));
  [[-1, -1], [1, -1], [-1, 1], [1, 1]].forEach(([sx, sy]) => parts.push(mkCap([sx * 0.13, sy * 0.13, 0], [sx * 0.12, sy * 0.12, 0.34], 0.014, 'stool')));
  parts.push(mkBox([-0.1, -0.13, 0.37], [0.1, 0.13, 0.382], 'stool'));
  parts.push(mkBox([-0.088, -0.115, 0.382], [0.088, 0.11, 0.386], 'paper', { decal: decal(rulesCanvas(), 2, 1, 0, 1) }));
  parts.push(mkBox([-0.03, 0.1, 0.382], [0.03, 0.125, 0.395], 'metal'));
  return parts;
}

function photoBoardParts() {
  const photos = cropCanvas(createPhotoBoard(), 10, 10, 220, 160);
  const parts = [];
  parts.push(mkBox([-0.32, -0.02, 0.34], [0.32, 0.02, 0.8], 'cork', { decal: decal(photos, 1, 1, 0, 2) }));
  parts.push(mkCap([-0.26, 0.02, 0], [-0.26, 0.0, 0.34], 0.013, 'stool'));
  parts.push(mkCap([0.26, 0.02, 0], [0.26, 0.0, 0.34], 0.013, 'stool'));
  parts.push(mkCap([0, -0.22, 0], [0, -0.02, 0.7], 0.013, 'stool'));
  return parts;
}

// ── Escena ──
const SHOP_OBJECTS = [];
const BACK_OBJECTS = [];

function addObject(list, obj) {
  list.push(finishObject(obj));
  return obj;
}

// Góndolas (reemplazan a las paredes con estanterías)
addObject(SHOP_OBJECTS, { x: 3.0, y: 3.0, turn: 0, parts: gondolaParts(1301), boxes: [[-0.31, -2.38, 0.31, 2.38]] });
addObject(SHOP_OBJECTS, { x: 8.0, y: 3.0, turn: 0, parts: gondolaParts(1302), boxes: [[-0.31, -2.38, 0.31, 2.38]] });

// Cajones con artículos (se rearman cuando agarrás uno)
const displayObjects = SHOP_STOCK.map((s) =>
  addObject(SHOP_OBJECTS, {
    x: s.x,
    y: s.y,
    turn: 0,
    type: s.type,
    owned: false,
    parts: displayParts(s.type, false),
    boxes: [[-0.27, -0.22, 0.27, 0.22]],
    update(o) {
      const owned = inventory.includes(o.type);
      if (owned !== o.owned) {
        o.owned = owned;
        o.parts = displayParts(o.type, owned);
        objBounds(o);
      }
    },
  }),
);

// El vendedor: sus piezas cambian de pose en cada cuadro
const vendorObject = addObject(SHOP_OBJECTS, {
  x: VENDOR.x,
  y: VENDOR.y,
  turn: 3, // mira hacia +x
  parts: groupVendorParts(),
  boxes: [[-0.5, 0.1, 0.5, 0.45], [-0.17, -0.12, 0.17, 0.12]],
  update(o) {
    o.parts = groupVendorParts();
    objBounds(o);
  },
});

addObject(BACK_OBJECTS, { x: 1.4, y: 1.3, turn: 0, parts: headsCrateParts(), boxes: [[-0.3, -0.22, 0.3, 0.22]], prop: 0 });
addObject(BACK_OBJECTS, { x: 2.5, y: 1.2, turn: 0, parts: facelessParts(), boxes: [[-0.16, -0.1, 0.16, 0.1]], prop: 1 });
addObject(BACK_OBJECTS, { x: 3.6, y: 1.2, turn: 0, parts: timecardParts(), boxes: [[-0.25, -0.1, 0.25, 0.1]], prop: 2 });
addObject(BACK_OBJECTS, { x: 1.4, y: 3.5, turn: 0, parts: flashlightPileParts(), boxes: [[-0.3, -0.2, 0.3, 0.2]], prop: 3 });
addObject(BACK_OBJECTS, { x: 3.6, y: 3.3, turn: 0, parts: stoolClipboardParts(), boxes: [[-0.17, -0.17, 0.17, 0.17]], prop: 4 });
addObject(BACK_OBJECTS, { x: 1.15, y: 2.4, turn: 3, parts: photoBoardParts(), boxes: [[-0.33, -0.24, 0.33, 0.04]], prop: 5 });

function groupVendorParts() {
  const v = buildVendorParts();
  // 0-7 cuerpo, 8-9 cabeza, 10-13 brazo izq., 14-17 brazo der., 18-22 mostrador
  return [mkGroup(v.slice(0, 8)), mkGroup(v.slice(8, 10)), mkGroup(v.slice(10, 14)), mkGroup(v.slice(14, 18)), mkGroup(v.slice(18))];
}

function shop3DObjects() {
  if (gameMode !== 'tienda') return corrMannequin ? [corrMannequin.obj] : [];
  return shopRoom === 'trastienda' ? BACK_OBJECTS : SHOP_OBJECTS;
}

// Barras de cine, fundidos entre tomas y aviso para saltear
function drawShopIntro() {
  const si = shopIntro;
  if (!si) return;
  const s = SHOP_INTRO_SHOTS[si.shot];
  const fadeIn = si.shot === 0 ? 1 : Math.min(1, si.shotT / SHOP_INTRO_CUT);
  const fadeOut = Math.min(1, (s.dur - si.shotT) / SHOP_INTRO_CUT);
  const dark = 1 - Math.min(fadeIn, fadeOut);
  if (dark > 0) {
    ctx.fillStyle = `rgba(0,0,0,${dark})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  const bar = HEIGHT * 0.11;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, WIDTH, bar);
  ctx.fillRect(0, HEIGHT - bar, WIDTH, bar);
  ctx.textAlign = 'right';
  ctx.font = `14px ${UI_FONT}`;
  ctx.fillStyle = 'rgba(230,220,200,0.55)';
  ctx.fillText('Space  スキップ', WIDTH - 24, HEIGHT - bar / 2 + 5);
  ctx.textAlign = 'left';
}

// Campanita de la puerta del negocio
function playShopBell() {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  [[1318.5, 0], [987.8, 0.32]].forEach(([f, at]) => {
    [1, 2.76, 5.4].forEach((m, i) => {
      const o = makeOsc(ac, 'sine', f * m);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0, t + at);
      g.gain.linearRampToValueAtTime(0.09 / (i + 1), t + at + 0.005);
      g.gain.exponentialRampToValueAtTime(0.0005, t + at + 1.6 / (i + 1));
      o.connect(g).connect(out);
      o.start(t + at);
      o.stop(t + at + 1.7);
    });
  });
}

// ── Movimiento libre en la tienda ──
const keysDown = new Set();
const SHOP_MOVE_SPEED = 2.2; // casillas por segundo
const SHOP_TURN_SPEED = 2.4; // radianes por segundo
const PLAYER_RADIUS = 0.22;
let shopStepTimer = 0;
let shopWalkTime = 0;

function shopBlocked(x, y) {
  return (
    isWall(x - PLAYER_RADIUS, y - PLAYER_RADIUS) ||
    isWall(x + PLAYER_RADIUS, y - PLAYER_RADIUS) ||
    isWall(x - PLAYER_RADIUS, y + PLAYER_RADIUS) ||
    isWall(x + PLAYER_RADIUS, y + PLAYER_RADIUS) ||
    shop3DBlocked(x, y, PLAYER_RADIUS)
  );
}

function updateShop(dt) {
  if (gameMode !== 'tienda') return;
  updateShopLight();
  updateVendor(dt);
  if (shopIntro) {
    updateShopIntro(dt);
    return; // durante la cinemática no te movés ni corre el reloj
  }
  if (!transition) {
    shopTimeLeft -= dt;
    if (shopTimeLeft <= 0) {
      shopTimeLeft = 0;
      transition = { kind: 'salir', phase: 'blanco', t: 0 };
      playDoorLightSound();
    }
  }
  if (transition) return; // durante la transición no te movés
  updateRoomFade(dt);
  if (roomFade || inspecting) return;
  if (dialogue) {
    updateDialogue(dt);
    return;
  }

  if (keysDown.has('KeyA')) player.angle -= SHOP_TURN_SPEED * dt;
  if (keysDown.has('KeyD')) player.angle += SHOP_TURN_SPEED * dt;
  let move = 0;
  if (keysDown.has('KeyW')) move += 1;
  if (keysDown.has('KeyS')) move -= 1;

  if (move !== 0) {
    const dx = Math.cos(player.angle) * SHOP_MOVE_SPEED * move * dt;
    const dy = Math.sin(player.angle) * SHOP_MOVE_SPEED * move * dt;
    // Deslizar contra las paredes: cada eje por separado
    if (!shopBlocked(player.x + dx, player.y)) player.x += dx;
    if (!shopBlocked(player.x, player.y + dy)) player.y += dy;
    shopWalkTime += dt;
    player.bob = Math.sin(shopWalkTime * 9) * 4;
    shopStepTimer -= dt;
    if (shopStepTimer <= 0) {
      playFootstep();
      shopStepTimer = 0.42;
    }
  } else {
    player.bob *= 0.85;
    shopStepTimer = 0;
  }
}

// ── Artículos de la tienda ──
function shopDisplayInView() {
  if (gameMode !== 'tienda' || transition || shopRoom !== 'tienda' || dialogue || inspecting) return null;
  let best = null;
  for (const d of shopDisplays) {
    const dx = d.x - player.x;
    const dy = d.y - player.y;
    const dist = Math.hypot(dx, dy);
    if (dist > 1.5) continue;
    let diff = Math.atan2(dy, dx) - player.angle;
    diff = Math.atan2(Math.sin(diff), Math.cos(diff));
    if (Math.abs(diff) > 0.5) continue;
    if (!best || dist < best.dist) best = { display: d, dist };
  }
  return best && best.display;
}

// ¿Estás cerca de la puerta de salida y mirándola?
function shopExitInView() {
  if (gameMode !== 'tienda' || transition || shopRoom !== 'tienda' || dialogue || inspecting) return false;
  const dx = SHOP_EXIT.x - player.x;
  const dy = SHOP_EXIT.y - player.y;
  if (Math.hypot(dx, dy) > 1.4) return false;
  let diff = Math.atan2(dy, dx) - player.angle;
  diff = Math.atan2(Math.sin(diff), Math.cos(diff));
  return Math.abs(diff) < 0.6;
}

// Salir antes de que termine el descanso
function leaveShopEarly() {
  if (!shopExitInView()) return false;
  transition = { kind: 'salir', phase: 'blanco', t: 0 };
  keysDown.clear();
  playSfx('entidadCrujido', { volumeScale: 1.2 });
  playDoorLightSound();
  return true;
}

function shopPickup() {
  if (leaveShopEarly()) return; // E frente a la puerta "EXIT": salir
  const d = shopDisplayInView();
  if (!d) return;
  const def = ITEM_TYPES[d.type];
  if (inventory.includes(d.type)) {
    toast = { text: `${def.name}はもう持っている`, until: performance.now() + 2000 };
    return;
  }
  inventory.push(d.type);
  // Si ese objeto estaba esperando en el pasillo, deja de aparecer
  for (const it of items) if (it.type === d.type) it.picked = true;
  playPickupSound(d.type);
  const hint = def.hint ? `（${def.hint}）` : '';
  toast = { text: `${def.name}を手に入れた${hint}`, until: performance.now() + 3000 };
}



function drawShopHud() {
  // Reloj de LED rojo (como el de un negocio viejo) con el tiempo de descanso
  const m = Math.floor(shopTimeLeft / 60);
  const sec = Math.floor(shopTimeLeft % 60);
  const blinkColon = Math.floor(performance.now() / 500) % 2 === 0 ? ':' : ' ';
  const text = `${String(m).padStart(2, '0')}${blinkColon}${String(sec).padStart(2, '0')}`;
  ctx.save();
  ctx.textAlign = 'center';
  ctx.fillStyle = '#0d0b0a';
  ctx.fillRect(WIDTH / 2 - 74, 14, 148, 50);
  ctx.strokeStyle = '#2b2622';
  ctx.lineWidth = 3;
  ctx.strokeRect(WIDTH / 2 - 74, 14, 148, 50);
  ctx.font = 'bold 34px "Courier New", monospace';
  ctx.fillStyle = 'rgba(255,40,30,0.18)';
  crudeText = false; // el reloj LED se ve prolijo
  ctx.fillText('88:88', WIDTH / 2, 51); // segmentos apagados
  ctx.shadowColor = 'rgba(255,40,30,0.8)';
  ctx.shadowBlur = 10;
  ctx.fillStyle = shopTimeLeft <= 15 && Math.floor(performance.now() / 250) % 2 === 0 ? '#ff7a6a' : '#ff2a1e';
  ctx.fillText(text, WIDTH / 2, 51);
  crudeText = true;
  ctx.shadowBlur = 0;
  ctx.font = '11px "Courier New", monospace';
  ctx.fillStyle = 'rgba(230,220,200,0.55)';
  ctx.fillText('休憩', WIDTH / 2, 78);
  ctx.restore();
  ctx.textAlign = 'center';

  // Indicación para salir por la puerta "EXIT"
  if (shopExitInView()) {
    queuePrompt('E', '店を出る');
    ctx.textAlign = 'left';
    return;
  }

  // Indicación para agarrar
  const d = shopDisplayInView();
  if (d) {
    const def = ITEM_TYPES[d.type];
    if (inventory.includes(d.type)) queuePrompt(null, `${def.name}はもう持っている`);
    else queuePrompt('E', `${def.name}を取る`);
  }
  ctx.textAlign = 'left';
}

// Aviso frente a la puerta del pasillo
function drawDoorPrompt() {
  if (!atShopDoor() || doorDoom) return;
  if (inventory.includes('llave')) queuePrompt('E', '鍵を持っている：使って開ける');
  else queuePrompt('E', '扉を開ける（鍵がかかっている）');
}

// ── Música tranquila de la tienda (generada por código) ──
let shopMusic = null;

function startShopMusic() {
  if (shopMusic) return;
  if (shopSong) {
    // "safe room" (sonidos/tienda/): entra suave y queda en bucle
    shopMusic = { song: true };
    shopSong.currentTime = 0;
    shopSong.volume = 0;
    shopSong.play().catch(() => {});
    fadeShopSong(SHOP_SONG_VOLUME, 2);
    return;
  }
  const ac = getAudioCtx();
  if (!ac) return;
  const master = makeGain(ac, 0);
  const lp = makeFilter(ac, 'lowpass', 1400);
  master.connect(lp).connect(ac.destination);
  master.gain.setTargetAtTime(0.09, ac.currentTime + 0.5, 1.2);
  shopMusic = { master, nextChord: 0, index: 0 };
}

const SHOP_CHORDS = [
  [261.63, 329.63, 392.0], // Do
  [220.0, 261.63, 329.63], // La menor
  [174.61, 220.0, 261.63], // Fa
  [196.0, 246.94, 293.66], // Sol
];

function updateShopMusic() {
  if (!shopMusic || shopMusic.song) return;
  if (shopSong) {
    // La canción terminó de cargar después de entrar: pasar a "safe room"
    stopShopMusic();
    startShopMusic();
    return;
  }
  const ac = getAudioCtx();
  const now = performance.now();
  if (now < shopMusic.nextChord) return;
  const t = ac.currentTime;
  const chord = SHOP_CHORDS[shopMusic.index % SHOP_CHORDS.length];
  chord.forEach((f, i) => {
    const o = makeOsc(ac, 'triangle', f / 2);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(0.5 - i * 0.08, t + 1.2);
    g.gain.linearRampToValueAtTime(0, t + 4.6);
    o.connect(g).connect(shopMusic.master);
    o.start(t);
    o.stop(t + 4.7);
  });
  // Una notita suave arriba
  playTone(ac, shopMusic.master, { freq: chord[2] * 2, start: t + 1.6, duration: 1.8, volume: 0.25, attack: 0.05 });
  shopMusic.index += 1;
  shopMusic.nextChord = now + 4000;
}

function stopShopMusic() {
  if (!shopMusic) return;
  if (shopMusic.song) {
    shopMusic = null;
    fadeShopSong(0, 1.2, () => shopSong.pause());
    return;
  }
  const ac = getAudioCtx();
  shopMusic.master.gain.setTargetAtTime(0, ac.currentTime, 0.4);
  shopMusic = null;
}

// ═════════════════════════════════════════════════════════════
// TENSIÓN FINAL (pasos 950 a 1000)
// Antes de llegar a la puerta todo se vuelve mucho más incómodo, SIN subir la
// dificultad (en esta zona no aparecen entidades): mensajes subliminales que
// destellan una fracción de segundo, frases escritas que aparecen en las
// paredes y desaparecen, la imagen que tiembla y se tiñe, estática, un zumbido
// que crece, latidos y susurros. Todo se corta de golpe al entrar a la tienda.
// ═════════════════════════════════════════════════════════════
const TENSION_START_STEP = 950;
const TENSION_TEXTS = [
  '見ているよ',
  'うしろにいる',
  'ふりむくな',
  'ずっとここにいた',
  'もうここにいる',
  'あるきつづけて',
  'なぜもどってきた',
  'いれて',
  'もうすぐそこ',
  'もうおそい',
];

function tensionLevel() {
  // 0 = sin tensión extra; de 0.25 (paso 950) a 1 (frente a la puerta)
  if (gameMode !== 'pasillo' || doorPassed || gameOver) return 0;
  if (transition) return 0; // al abrir la puerta, se corta
  if (player.step < TENSION_START_STEP) return 0;
  return Math.min(1, 0.25 + ((player.step - TENSION_START_STEP) / (SHOP_DOOR_STEP - TENSION_START_STEP)) * 0.75);
}

// ── Frases escritas en las paredes (texturas hechas por código) ──
function createScrawlTexture(text, seed) {
  const S = 512;
  const c = document.createElement('canvas');
  c.width = S;
  c.height = S;
  const g = c.getContext('2d');
  const rnd = seededRandom(seed);
  g.fillStyle = '#0c0606';
  g.fillRect(0, 0, S, S);
  // Manchas
  for (let i = 0; i < 40; i += 1) {
    g.fillStyle = `rgba(${60 + rnd() * 40},0,0,${0.08 + rnd() * 0.12})`;
    g.beginPath();
    g.arc(rnd() * S, rnd() * S, 10 + rnd() * 60, 0, Math.PI * 2);
    g.fill();
  }
  // Texto rasguñado, en varias líneas si hace falta
  const sep = text.includes(' ') ? ' ' : '';
  const words = sep ? text.split(' ') : [...text];
  const lines = [];
  let line = '';
  g.font = 'bold 92px Impact, "Arial Black", sans-serif';
  words.forEach((w) => {
    const test = line ? `${line}${sep}${w}` : w;
    if (g.measureText(test).width > S * 0.86 && line) {
      lines.push(line);
      line = w;
    } else line = test;
  });
  lines.push(line);
  const size = Math.min(110, Math.floor((S * 0.8) / lines.length));
  g.font = `bold ${size}px Impact, "Arial Black", sans-serif`;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  lines.forEach((l, k) => {
    const y = S / 2 + (k - (lines.length - 1) / 2) * size * 1.05;
    // varias pasadas temblorosas, como escrito con los dedos
    for (let p = 0; p < 4; p += 1) {
      g.fillStyle = `rgba(${150 + rnd() * 60},${rnd() * 15},${rnd() * 15},${0.35 + rnd() * 0.3})`;
      g.fillText(l, S / 2 + (rnd() - 0.5) * 8, y + (rnd() - 0.5) * 8);
    }
    // chorreados
    for (let d = 0; d < 10; d += 1) {
      const x = S / 2 + (rnd() - 0.5) * g.measureText(l).width;
      g.fillStyle = 'rgba(140,0,0,0.55)';
      g.fillRect(x, y + size * 0.3, 3, 20 + rnd() * 80);
    }
  });
  return c;
}

const scrawlTextures = TENSION_TEXTS.map((t, i) => createScrawlTexture(t, 900 + i));

// Algunos bloques de pared muestran una frase por un instante (cambia cada pocos décimos)
function tensionWallTexture(cellX, cellY) {
  const lvl = tensionLevel();
  if (lvl <= 0) return null;
  const bucket = Math.floor(performance.now() / 160);
  if (hash(cellX * 31 + cellY * 17 + bucket * 7, 11) < 0.03 + lvl * 0.12) {
    return scrawlTextures[Math.floor(hash(cellX + bucket, 12) * scrawlTextures.length)];
  }
  return null;
}

// ── Mensajes subliminales en pantalla ──
let subliminal = null; // { text, until, style, x, y, size }

function updateTensionFlashes() {
  const lvl = tensionLevel();
  const now = performance.now();
  if (subliminal && now > subliminal.until) subliminal = null;
  if (lvl <= 0 || subliminal) return;
  // probabilidad por cuadro: sube a medida que te acercás a la puerta
  if (Math.random() < 0.004 + lvl * 0.025) {
    const styles = ['centro', 'suelto', 'repetido', 'centro', 'suelto'];
    subliminal = {
      text: TENSION_TEXTS[Math.floor(Math.random() * TENSION_TEXTS.length)],
      until: now + 45 + Math.random() * 110, // apenas un parpadeo
      style: styles[Math.floor(Math.random() * styles.length)],
      x: 0.15 + Math.random() * 0.7,
      y: 0.2 + Math.random() * 0.6,
      size: 0.6 + Math.random() * 0.8,
    };
    playTensionSting(lvl);
  }
}

function drawTensionOverlay() {
  const lvl = tensionLevel();
  if (lvl <= 0) return;
  const now = performance.now();

  // Tinte rojo que late y bordes que se cierran
  const pulse = 0.5 + 0.5 * Math.sin(now / (520 - lvl * 300));
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, Math.min(WIDTH, HEIGHT) * (0.35 - lvl * 0.15), WIDTH / 2, HEIGHT / 2, Math.hypot(WIDTH, HEIGHT) / 2);
  v.addColorStop(0, 'rgba(60,0,0,0)');
  v.addColorStop(1, `rgba(25,0,0,${0.35 + 0.35 * lvl * pulse})`);
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);

  // Estática y líneas
  const lines = Math.floor(4 + lvl * 22);
  for (let i = 0; i < lines; i += 1) {
    ctx.fillStyle = `rgba(255,255,255,${Math.random() * 0.06 * lvl})`;
    ctx.fillRect(0, Math.random() * HEIGHT, WIDTH, 1 + Math.random() * 2);
  }
  // Cortes de imagen: a veces una franja se corre de lado
  if (Math.random() < 0.02 + lvl * 0.06) {
    const y = Math.random() * HEIGHT;
    const h = 6 + Math.random() * 40;
    const shift = (Math.random() - 0.5) * 40 * lvl;
    ctx.drawImage(canvas, 0, y * DPR, canvas.width, h * DPR, shift, y, WIDTH, h);
  }

  // Mensaje subliminal
  const s = subliminal;
  if (!s) return;
  ctx.save();
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  if (s.style === 'centro') {
    // Pantalla oscura con el texto enorme en el medio
    ctx.fillStyle = 'rgba(0,0,0,0.85)';
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
    ctx.font = `bold ${Math.round(Math.min(WIDTH, HEIGHT) * 0.13)}px Impact, "Arial Black", sans-serif`;
    ctx.fillStyle = Math.random() < 0.5 ? '#ffffff' : '#d01020';
    ctx.fillText(s.text, WIDTH / 2 + (Math.random() - 0.5) * 10, HEIGHT / 2 + (Math.random() - 0.5) * 10);
  } else if (s.style === 'suelto') {
    ctx.font = `bold ${Math.round(Math.min(WIDTH, HEIGHT) * 0.07 * s.size)}px Impact, "Arial Black", sans-serif`;
    ctx.fillStyle = '#e8e8e8';
    ctx.fillText(s.text, WIDTH * s.x, HEIGHT * s.y);
  } else {
    // Repetido por toda la pantalla
    ctx.font = `bold ${Math.round(Math.min(WIDTH, HEIGHT) * 0.045)}px Impact, "Arial Black", sans-serif`;
    ctx.fillStyle = 'rgba(200,20,30,0.85)';
    const rows = 9;
    for (let r = 0; r < rows; r += 1) {
      const y = ((r + 0.5) / rows) * HEIGHT;
      const off = (r % 2) * 80;
      for (let x = -off; x < WIDTH + 200; x += ctx.measureText(s.text).width + 40) {
        ctx.fillText(s.text, x, y);
      }
    }
  }
  ctx.restore();
}

// Temblor de cámara (se aplica a todo el dibujo del pasillo)
function tensionShake() {
  const lvl = tensionLevel();
  if (lvl <= 0) return { x: 0, y: 0 };
  const amp = 0.6 + lvl * 2.4;
  return { x: (Math.random() - 0.5) * amp, y: (Math.random() - 0.5) * amp };
}

// ── Sonido de la tensión (generado por código) ──
let tensionAudio = null;

function startTensionAudio() {
  const ac = getAudioCtx();
  if (!ac || tensionAudio) return;
  const now = ac.currentTime;
  const master = makeGain(ac, 0);
  master.connect(makeLimiter(ac));
  // Zumbido grave que sube de tono y volumen
  const drone = [43, 45.5, 64.5].map((f) => {
    const o = makeOsc(ac, 'sawtooth', f);
    o.start(now);
    return o;
  });
  const droneLp = makeFilter(ac, 'lowpass', 180);
  const droneGain = makeGain(ac, 0.35);
  drone.forEach((o) => o.connect(droneLp));
  droneLp.connect(droneGain).connect(master);
  // Tono agudo disonante, como un pitido de oídos
  const high = [3600, 3611].map((f) => {
    const o = makeOsc(ac, 'sine', f);
    o.start(now);
    return o;
  });
  const highGain = makeGain(ac, 0);
  high.forEach((o) => o.connect(highGain));
  highGain.connect(master);
  // Aire / ruido de fondo
  const air = makeNoise(ac);
  const airBp = makeFilter(ac, 'bandpass', 700, 0.7);
  const airGain = makeGain(ac, 0.12);
  air.connect(airBp).connect(airGain).connect(master);
  air.start(now);
  tensionAudio = { master, drone, droneLp, highGain, sources: [...drone, ...high, air], nextBeat: 0, nextWhisper: 0 };
}

function stopTensionAudio(fast) {
  if (!tensionAudio) return;
  const ac = getAudioCtx();
  const a = tensionAudio;
  tensionAudio = null;
  a.master.gain.cancelScheduledValues(ac.currentTime);
  a.master.gain.setTargetAtTime(0, ac.currentTime, fast ? 0.02 : 0.3);
  a.sources.forEach((s) => s.stop(ac.currentTime + (fast ? 0.2 : 1.5)));
}

function updateTensionAudio() {
  const lvl = tensionLevel();
  if (lvl <= 0) {
    if (tensionAudio) stopTensionAudio(!!transition || gameMode === 'tienda');
    return;
  }
  if (!tensionAudio) startTensionAudio();
  const a = tensionAudio;
  if (!a) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  a.master.gain.setTargetAtTime(0.2 + lvl * 0.35, t, 0.5);
  a.drone.forEach((o, i) => o.detune.setTargetAtTime(lvl * 120 * (i + 1), t, 1));
  a.droneLp.frequency.setTargetAtTime(160 + lvl * 260, t, 0.5);
  a.highGain.gain.setTargetAtTime(0.006 + lvl * 0.02, t, 0.5);

  const now = performance.now();
  // Latidos que se aceleran
  if (now >= a.nextBeat) {
    playHeartbeat(0.35 + lvl * 0.5);
    a.nextBeat = now + 1100 - lvl * 550;
  }
  // Susurros de un lado o del otro
  if (now >= a.nextWhisper) {
    playTensionWhisper();
    a.nextWhisper = now + (2600 - lvl * 1700) * (0.5 + Math.random());
  }
}

// Un susurro corto, ininteligible, de un costado
function playTensionWhisper() {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const pan = ac.createStereoPanner ? ac.createStereoPanner() : null;
  const out = makeGain(ac, 0.5);
  if (pan) {
    pan.pan.value = Math.random() < 0.5 ? -0.9 : 0.9;
    out.connect(pan).connect(ac.destination);
  } else out.connect(ac.destination);
  const n = makeNoise(ac);
  const g = makeGain(ac, 0);
  const syl = 2 + Math.floor(Math.random() * 4);
  for (let k = 0; k < syl; k += 1) {
    const s = t + k * 0.16;
    g.gain.setValueAtTime(0, s);
    g.gain.linearRampToValueAtTime(0.6, s + 0.04);
    g.gain.linearRampToValueAtTime(0, s + 0.14);
  }
  n.connect(g);
  const vowels = Object.keys(VOWELS);
  const v = VOWELS[vowels[Math.floor(Math.random() * vowels.length)]];
  v.forEach(([f, q, gain]) => {
    const bp = makeFilter(ac, 'bandpass', f * (0.9 + Math.random() * 0.2), q + 4);
    const fg = makeGain(ac, gain * 2);
    g.connect(bp).connect(fg).connect(out);
  });
  n.start(t);
  n.stop(t + syl * 0.16 + 0.1);
}

// Golpe corto que acompaña a cada mensaje subliminal
function playTensionSting(lvl) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  playTone(ac, out, { type: 'sawtooth', freq: 900 + Math.random() * 900, endFreq: 200, start: t, duration: 0.18, volume: 0.12 + lvl * 0.12, attack: 0.002 });
  const n = makeNoise(ac);
  const hp = makeFilter(ac, 'highpass', 2500);
  const g = makeGain(ac, 0.25 * lvl);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.12);
  n.connect(hp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.13);
  if (Math.random() < 0.5) playSfx('linternaChispa', { volumeScale: 2 });
}

// ═════════════════════════════════════════════════════════════
// CANCIÓN DE LA TIENDA
// "safe room" de nicopatty. Poné el archivo en sonidos/tienda/ con alguno de
// estos nombres. Si no está, suena la música tranquila generada por código.
// ═════════════════════════════════════════════════════════════
const SHOP_SONG_FILES = ['sonidos/tienda/safe_room.mp3', 'sonidos/tienda/safe_room.ogg', 'sonidos/tienda/safe_room.wav', 'sonidos/tienda/safe_room.m4a'];
const SHOP_SONG_VOLUME = 0.55;
let shopSong = null; // <audio> que cargó bien
let shopSongFade = null;

// Se prueban los formatos de a uno: el primero que carga es el que se usa
(function loadShopSong(index = 0) {
  if (index >= SHOP_SONG_FILES.length) return; // no hay canción: queda la música generada
  const a = new Audio();
  a.preload = 'auto';
  a.loop = true;
  const ready = () => {
    if (!shopSong) shopSong = a;
  };
  a.addEventListener('canplaythrough', ready, { once: true });
  a.addEventListener('loadeddata', ready, { once: true }); // alcanza para empezar a sonar
  a.addEventListener('error', () => loadShopSong(index + 1), { once: true });
  a.src = SHOP_SONG_FILES[index];
})();

function fadeShopSong(target, seconds, after) {
  if (!shopSong) return;
  clearInterval(shopSongFade);
  const start = shopSong.volume;
  const t0 = performance.now();
  shopSongFade = setInterval(() => {
    const p = Math.min(1, (performance.now() - t0) / (seconds * 1000));
    shopSong.volume = Math.max(0, Math.min(1, start + (target - start) * p));
    if (p >= 1) {
      clearInterval(shopSongFade);
      if (after) after();
    }
  }, 30);
}

// ═════════════════════════════════════════════════════════════
// TIPOGRAFÍA CRUDA
// Todo el texto en pantalla usa una letra de máquina de escribir vieja y se
// dibuja "mal a propósito": cada letra un poco corrida, torcida y de distinto
// tamaño, con tinta corrida, y las letras tiemblan apenas. Así incomoda sin
// dejar de leerse. (Hecho por código: no necesita archivos de fuentes y anda
// con file://.) El reloj LED de la tienda se dibuja normal.
// ═════════════════════════════════════════════════════════════
const UI_FONT = '"Courier New", "MS Gothic", "Yu Gothic", "Meiryo", monospace'; // con letra japonesa de respaldo
let crudeText = true; // se apaga momentáneamente para el reloj LED
const nativeFillText = CanvasRenderingContext2D.prototype.fillText;

function crudeRandom(a, b) {
  return hash(a * 131 + b * 7919, 41);
}

function textSeed(text) {
  let h = 0;
  for (let i = 0; i < text.length; i += 1) h = (h * 31 + text.charCodeAt(i)) | 0;
  return h;
}

ctx.fillText = function crudeFillText(text, x, y, maxWidth) {
  text = String(text);
  if (!crudeText || text.length > 80) return nativeFillText.call(ctx, text, x, y, maxWidth);
  const sizeMatch = /(\d+(?:\.\d+)?)px/.exec(ctx.font);
  const size = sizeMatch ? parseFloat(sizeMatch[1]) : 16;
  const total = ctx.measureText(text).width;
  let startX = x;
  if (ctx.textAlign === 'center') startX = x - total / 2;
  else if (ctx.textAlign === 'right' || ctx.textAlign === 'end') startX = x - total;
  const seed = textSeed(text);
  const bucket = Math.floor(performance.now() / 140); // las letras tiemblan de a ratos
  const fill = ctx.fillStyle;

  ctx.save();
  ctx.textAlign = 'left';
  let cx = startX;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    const w = ctx.measureText(ch).width;
    if (ch !== ' ') {
      const r1 = crudeRandom(seed + i, 1);
      const r2 = crudeRandom(seed + i, 2);
      const r3 = crudeRandom(seed + i, 3);
      const t1 = crudeRandom(seed + i, bucket);
      const dx = (r1 - 0.5) * size * 0.08 + (t1 - 0.5) * size * 0.03;
      const dy = (r2 - 0.5) * size * 0.14;
      const rot = (r3 - 0.5) * 0.16;
      const sc = 0.92 + crudeRandom(seed + i, 4) * 0.18;
      ctx.save();
      ctx.translate(cx + w / 2 + dx, y + dy);
      ctx.rotate(rot);
      ctx.scale(sc, sc);
      // tinta corrida por detrás
      ctx.globalAlpha *= 0.35;
      ctx.fillStyle = 'rgba(90,0,0,1)';
      nativeFillText.call(ctx, ch, -w / 2 + size * 0.06, size * 0.05);
      ctx.globalAlpha /= 0.35;
      ctx.fillStyle = fill;
      nativeFillText.call(ctx, ch, -w / 2, 0);
      ctx.restore();
    }
    cx += w;
  }
  ctx.restore();
  return undefined;
};

// Frases de la pantalla de muerte, según quién te atrapó
const DEATH_LINES = {
  muneca: ['ずっといっしょにあそぼう', 'もうわたしのにんぎょう'],
  sombra: ['見てはいけなかった', '今度は彼女があなたを見ている'],
  ojo: ['ずっと後ろにいた', '一度も目を離さなかった'],
  corredor: ['隠れる場所はなかった', '息の音が聞こえた'],
  asaltador: ['照らすべきだった', '光は遅すぎた'],
};
const DEATH_SUBLINES = [
  '誰も探しに来ない。',
  '廊下はもうあなたを忘れた。',
  'あなたの居場所はここだ。',
  'もう出られない。',
];

function pickDeathText(typeId) {
  const lines = DEATH_LINES[typeId] || ['廊下に見つかった'];
  return {
    title: lines[Math.floor(Math.random() * lines.length)],
    sub: DEATH_SUBLINES[Math.floor(Math.random() * DEATH_SUBLINES.length)],
  };
}

// ═════════════════════════════════════════════════════════════
// CONSOLA DE PRUEBAS
// Abrila con la tecla T.
//   /tp 1000   -> te lleva al paso 1000 (frente a la tienda)
//   /help      -> lista de comandos
// Todo lo que depende de los pasos (alucinaciones, tensión, entidades, ojos
// en las paredes, la puerta) se aplica como si hubieras caminado hasta ahí.
// ═════════════════════════════════════════════════════════════
const devConsole = {
  open: false,
  box: null,
  input: null,
  log: null,
};

(function createConsole() {
  const box = document.createElement('div');
  box.style.cssText =
    'position:fixed;left:16px;bottom:16px;width:min(520px,calc(100vw - 32px));z-index:10;' +
    'background:rgba(6,2,2,0.88);border:1px solid #5a0c0c;padding:8px 10px;display:none;' +
    `font:14px ${UI_FONT};color:#e9e1d4;box-shadow:0 0 18px rgba(120,0,0,0.4)`;
  const log = document.createElement('div');
  log.style.cssText = 'white-space:pre-wrap;color:#b9a99a;margin-bottom:6px;max-height:140px;overflow:auto';
  log.textContent = 'テスト用コンソール — /help と入力';
  const input = document.createElement('input');
  input.type = 'text';
  input.spellcheck = false;
  input.autocomplete = 'off';
  input.style.cssText =
    `width:100%;background:#000;color:#ff4a3a;border:1px solid #3a0808;padding:6px 8px;font:bold 15px ${UI_FONT};outline:none`;
  box.append(log, input);
  document.body.appendChild(box);
  devConsole.box = box;
  devConsole.input = input;
  devConsole.log = log;

  input.addEventListener('keydown', (event) => {
    event.stopPropagation(); // que el juego no reciba las teclas mientras escribís
    if (event.key === 'Enter') {
      runConsoleCommand(input.value.trim());
      input.value = '';
    } else if (event.key === 'Escape') {
      closeConsole();
    }
  });
  input.addEventListener('keyup', (event) => event.stopPropagation());
})();

function openConsole(prefill = '/') {
  devConsole.open = true;
  devConsole.box.style.display = 'block';
  heldLookKeys.length = 0;
  keysDown.clear();
  devConsole.input.value = prefill;
  setTimeout(() => devConsole.input.focus(), 0);
}

function closeConsole() {
  devConsole.open = false;
  devConsole.box.style.display = 'none';
  devConsole.input.blur();
  canvas.focus && canvas.focus();
}

function consolePrint(text) {
  devConsole.log.textContent = text;
}

// /entidad <nombre>: la hace aparecer como lo haría sola en el mapa (con sus reglas de siempre)
function spawnByCommand(id) {
  const norm = id.normalize('NFD').replace(/[̀-ͯ]/g, '');
  if (gameMode !== 'pasillo') return consolePrint('存在は廊下にしか現れない。');
  let ok = false;
  let nombre = '';
  if (norm === 'bob') { nombre = 'Bob'; ok = !stalker && spawnStalker(); }
  else if (norm === 'muneca') { nombre = 'La Muñeca'; ok = !entity && spawnEntity('muneca'); }
  else if (norm === 'boba') { nombre = 'Boba'; ok = !entity && spawnEntity('sombra'); }
  else if (norm === 'observador') { nombre = 'El Observador'; ok = !watcher && spawnWatcher(); }
  else if (norm === 'corredor') { nombre = 'El Corredor'; ok = !runner && spawnRunner(); }
  else if (norm === 'nino') {
    nombre = 'Niño';
    if (!kid) {
      const px = Math.floor(player.x);
      // Los cruces naturales son raros: si no hay uno a la distancia justa, se abre el hueco
      // del lado opuesto en un hueco que ya exista (queda igual que un cruce generado)
      const free = (cx) => isNicheColumn(cx) && !items.some((it) => !it.picked && it.cellX === cx) &&
        !(entity && entity.cellX === cx) && !(watcher && watcher.cellX === cx);
      const both = (cx) => tileAt(cx, CORRIDOR_Y - 1) !== '#' && tileAt(cx, CORRIDOR_Y + 1) !== '#';
      let cx = null;
      for (let c = px + KID_DISTANCE[0]; c <= px + KID_DISTANCE[1] + 8 && cx === null; c += 1) if (free(c)) cx = c;
      if (cx !== null && cx < DOOR_COL - 2) {
        forcedBothNiches.add(cx);
        ok = spawnKid(cx);
      }
    }
  } else if (norm === 'gatito') {
    // lleva al jugador justo antes de la próxima pared del gatito (para probarla)
    nombre = 'El gatito';
    let n = player.step;
    const found = () => [CORRIDOR_Y - 1, CORRIDOR_Y + 1].some((row) => tileAt(stepToColumn(n) + 2, row) === '#' && isRareCatWall(stepToColumn(n) + 2, row));
    while (n < player.step + 60000 && !found()) n += 1;
    ok = found();
    if (ok) teleportToStep(n);
  } else if (norm === 'aviso') {
    nombre = 'El aviso';
    startCrowdWarning(Math.max(CROWD_MIN, nearbyEntityCount()));
    ok = true;
  } else if (norm === 'cartel') {
    nombre = 'El cartel';
    ok = startSign();
  } else if (norm === 'temblor') {
    nombre = 'El temblor';
    ok = startQuake();
  } else if (norm === 'vidrio') {
    nombre = 'El vidrio';
    const wall = nearestHelpWall();
    ok = !helpBreak && !!wall && wall.d < HELP_HEAR_DISTANCE && startHelpBreak(Math.floor(wall.x), Math.floor(wall.y));
  } else if (norm === 'maniqui') {
    nombre = 'El Maniquí';
    ok = spawnCorrMannequin(12); // con el comando busca más lejos
  } else if (norm === 'asaltador') {
    nombre = 'El Asaltador';
    ok = spawnAsaltador();
  } else if (HALLUCINATIONS.some((h) => h.id === norm)) {
    nombre = HALLUCINATIONS.find((h) => h.id === norm).name;
    ok = spawnHallucination(norm);
  } else {
    return consolePrint('使い方: /entidad <nombre>   (bob, muneca, observador, boba, corredor, nino, asaltador, maniqui, ' + HALLUCINATIONS.map((h) => h.id).join(', ') + ')');
  }
  if (ok) {
    consolePrint(`${nombre} が現れた。`);
    closeConsole();
  } else {
    consolePrint(`${nombre} は今は現れない（もういるか、近くに場所がない）。少し歩いてからもう一度。`);
  }
}

function runConsoleCommand(cmd) {
  if (!cmd) return;
  const parts = cmd.split(/\s+/);
  const name = parts[0].toLowerCase();
  if (name === '/tp') {
    const n = Number(parts[1]);
    if (!Number.isInteger(n) || n < 0) {
      consolePrint('使い方: /tp <歩数>   (例: /tp 1000)');
      return;
    }
    teleportToStep(n);
    consolePrint(`${n} 歩目へ移動した。`);
    closeConsole();
    return;
  }
  if (name === '/llave') {
    if (!inventory.includes('llave')) inventory.push('llave');
    consolePrint('鍵を手に入れた。');
    return;
  }
  if (name === '/give') {
    const GIVE = { linterna: 'linterna', mapa: 'mapa', actualizado: 'mapaPlus', llave: 'llave', escudo: 'escudo' };
    const arg = (parts[1] || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
    const list = arg === 'todo' ? Object.values(GIVE) : GIVE[arg] ? [GIVE[arg]] : null;
    if (!list) {
      consolePrint('使い方: /give <item>   (linterna, mapa, actualizado, llave, escudo, todo)');
      return;
    }
    list.forEach((type) => {
      if (!inventory.includes(type)) inventory.push(type);
    });
    consolePrint(`渡した: ${list.map((t) => ITEM_TYPES[t].name).join('、')}`);
    return;
  }
  if (name === '/entidad') {
    spawnByCommand((parts[1] || '').toLowerCase());
    return;
  }
  if (name === '/help') {
    consolePrint(
      'コマンド:\n' +
        '  /entidad <nombre>   存在を出現させる (bob, muneca, observador, boba, corredor, nino, asaltador, maniqui, alucin1)\n' +
        '  /give <item>   アイテムを得る: linterna, mapa, actualizado, llave, escudo, todo\n' +
        '  /tp <pasos>   その歩数へ移動 (例: /tp 950 最後の緊張, /tp 1000 店, /tp 600 Corredor)\n' +
        '  Esc           コンソールを閉じる',
    );
    return;
  }
  consolePrint(`不明なコマンド: ${name}。/help と入力`);
}

function teleportToStep(n) {
  signFreeze = null;
  stopSignHum();
  sign = null;
  quake = null;
  blink = null;
  helpStare = 0;
  helpBreakShards = [];
  corrMannequin = null;
  player.fov = BASE_FOV;
  stopDoomAudio();
  doorDoom = null;
  // Volver al pasillo, sin amenazas activas ni transiciones a medias
  stopScareFile();
  if (gameMode === 'tienda') stopShopMusic();
  shopIntro = null;
  shopRoom = 'tienda';
  dialogue = null;
  inspecting = null;
  roomFade = null;
  gameMode = 'pasillo';
  gameOver = null;
  transition = null;
  doorAnim = 0;
  silenceDanger();
  stopTensionAudio(true);
  subliminal = null;
  player.hide = null;
  player.move = null;
  player.y = CORRIDOR_Y + 0.5;
  player.angle = 0;
  player.lookOffset = 0;
  player.lookTarget = 0;
  heldLookKeys.length = 0;
  keysDown.clear();
  // Antes de la tienda: la columna es 1.5 + pasos. Después de la tienda el
  // pasillo sigue del otro lado de la puerta (2 columnas más adelante).
  if (n <= SHOP_DOOR_STEP) {
    doorPassed = false;
    player.x = 1.5 + n;
  } else {
    doorPassed = true;
    player.x = n + 3.5;
  }
  player.step = n;
  toast = { text: `${n} 歩目`, until: performance.now() + 1800 };
}

// ═════════════════════════════════════════════════════════════
// BATERÍA DE LA LINTERNA (después de los 1000 pasos)
// Pasada la tienda, la linterna ya no dura para siempre:
//  - Prendida, gasta 1 segundo de batería por segundo (máximo BATTERY_MAX).
//  - Si se gasta toda, se apaga sola y hay BATTERY_COOLDOWN segundos de
//    recarga en los que no prende (números en rojo). Después vuelve llena.
//  - Si la apagás antes de gastarla toda, lo que falta se recupera solo,
//    de a 1 segundo por segundo, mientras está apagada.
// La primera vez se muestra un cartel explicando la nueva regla.
// Abajo a la derecha se ven los segundos, la recarga y el cooldown.
// ═════════════════════════════════════════════════════════════
const BATTERY_MAX = 10; // segundos de luz
const BATTERY_COOLDOWN = 5; // segundos sin poder prenderla cuando se agota
const BATTERY_REGEN = 1; // segundos que recupera por segundo apagada

const battery = {
  charge: BATTERY_MAX,
  cooldown: 0,
  announced: false,
  denyUntil: 0, // tiembla el indicador si intentás prenderla sin batería
  cardAt: 0, // cuándo apareció el cartel de la nueva regla
};

function batteryActive() {
  return gameMode === 'pasillo' && (doorPassed || player.step > SHOP_DOOR_STEP);
}

function batteryCanTurnOn() {
  if (!batteryActive()) return true;
  return battery.cooldown <= 0 && battery.charge > 0.05;
}

function updateBattery(dt) {
  if (!batteryActive()) return;
  if (!battery.announced) {
    battery.announced = true;
    battery.cardAt = performance.now();
    playClicks([660, 880], 0.07);
  }
  if (battery.cooldown > 0) {
    battery.cooldown -= dt;
    if (battery.cooldown <= 0) {
      battery.cooldown = 0;
      battery.charge = BATTERY_MAX;
      playClicks([520, 780], 0.06); // lista otra vez
    }
    return;
  }
  if (flashlight.on) {
    battery.charge -= dt;
    // Con poca batería la luz titila más
    if (battery.charge < 2 && Math.random() < 0.04) flashlight.flickerUntil = performance.now() + 60 + Math.random() * 120;
    if (battery.charge <= 0) {
      battery.charge = 0;
      battery.cooldown = BATTERY_COOLDOWN;
      flashlight.on = false;
      stopHum();
      playSfx('linternaChispa', { volumeScale: 1.6 });
      playSfx('linternaApagar', { delay: 0.08 });
    }
  } else if (battery.charge < BATTERY_MAX) {
    battery.charge = Math.min(BATTERY_MAX, battery.charge + BATTERY_REGEN * dt);
  }
}

// Indicador abajo a la derecha
function drawBatteryHud() {
  if (!batteryActive() || !inventory.includes('linterna')) return;
  const now = performance.now();
  const w = 178;
  const h = 64;
  let x = WIDTH - w - 22;
  const y = HEIGHT - h - 22;
  if (now < battery.denyUntil) x += Math.sin(now / 18) * 5; // temblor al no poder prenderla

  ctx.save();
  ctx.fillStyle = 'rgba(8,2,2,0.72)';
  ctx.fillRect(x, y, w, h);
  ctx.strokeStyle = battery.cooldown > 0 ? 'rgba(200,20,20,0.75)' : 'rgba(120,10,10,0.5)';
  ctx.lineWidth = 1;
  ctx.strokeRect(x, y, w, h);
  ctx.textAlign = 'left';

  const segX = x + 12;
  const segY = y + 44;
  const segW = (w - 24 - 9 * 3) / 10;

  if (battery.cooldown > 0) {
    // Sin batería: cuenta regresiva en rojo que late
    const pulse = 0.6 + 0.4 * Math.abs(Math.sin(now / 160));
    ctx.font = `bold 12px ${UI_FONT}`;
    ctx.fillStyle = `rgba(255,60,50,${0.7 + 0.3 * pulse})`;
    ctx.fillText('電池切れ', x + 12, y + 18);
    ctx.font = `bold 26px ${UI_FONT}`;
    ctx.fillStyle = `rgba(255,${30 + 40 * pulse},${20 + 30 * pulse},1)`;
    ctx.textAlign = 'right';
    ctx.fillText(battery.cooldown.toFixed(1), x + w - 12, y + 34);
    ctx.textAlign = 'left';
    // Barra de recarga (se llena en rojo oscuro)
    const done = 1 - battery.cooldown / BATTERY_COOLDOWN;
    for (let i = 0; i < 10; i += 1) {
      ctx.fillStyle = (i + 1) / 10 <= done ? 'rgba(160,15,15,0.95)' : 'rgba(60,8,8,0.6)';
      ctx.fillRect(segX + i * (segW + 3), segY, segW, 10);
    }
  } else {
    const regenerating = !flashlight.on && battery.charge < BATTERY_MAX;
    ctx.font = `bold 12px ${UI_FONT}`;
    ctx.fillStyle = 'rgba(233,225,212,0.75)';
    ctx.fillText(flashlight.on ? '懐中電灯' : regenerating ? '充電中' : '電池', x + 12, y + 18);
    // Segundos
    const low = battery.charge < 3;
    ctx.font = `bold 24px ${UI_FONT}`;
    ctx.fillStyle = low ? '#ff9a7a' : '#f1e8d6';
    ctx.textAlign = 'right';
    ctx.fillText(`${battery.charge.toFixed(1)}s`, x + w - 12, y + 34);
    ctx.textAlign = 'left';
    if (regenerating) {
      ctx.font = `bold 12px ${UI_FONT}`;
      ctx.fillStyle = `rgba(150,230,150,${0.5 + 0.4 * Math.sin(now / 200)})`;
      ctx.fillText('▲', x + 112, y + 18);
    }
    // Barra de 10 segmentos
    for (let i = 0; i < 10; i += 1) {
      const fill = Math.max(0, Math.min(1, battery.charge - i));
      ctx.fillStyle = 'rgba(60,50,40,0.55)';
      ctx.fillRect(segX + i * (segW + 3), segY, segW, 10);
      if (fill > 0) {
        ctx.fillStyle = low ? 'rgba(230,110,70,0.95)' : 'rgba(240,220,160,0.95)';
        ctx.fillRect(segX + i * (segW + 3), segY, segW * fill, 10);
      }
    }
  }
  ctx.restore();
}

// Cartel de la nueva regla (aparece una vez, al superar los 1000 pasos)
const BATTERY_CARD_SECONDS = 8;

function drawBatteryCard() {
  if (!battery.cardAt) return;
  const t = (performance.now() - battery.cardAt) / 1000;
  if (t > BATTERY_CARD_SECONDS) return;
  // Entra cayendo desde arriba y se va subiendo
  const enter = Math.min(1, t / 0.6);
  const leave = Math.max(0, (t - (BATTERY_CARD_SECONDS - 0.6)) / 0.6);
  const ease = (k) => 1 - Math.pow(1 - k, 3);
  const offset = (1 - ease(enter)) * -160 + ease(leave) * -160;
  const w = Math.min(WIDTH - 40, 470);
  const h = 168;
  const x = (WIDTH - w) / 2;
  const y = HEIGHT * 0.16 + offset;

  ctx.save();
  ctx.fillStyle = 'rgba(10,3,3,0.9)';
  ctx.fillRect(x, y, w, h);
  ctx.strokeStyle = 'rgba(170,20,20,0.8)';
  ctx.lineWidth = 2;
  ctx.strokeRect(x, y, w, h);
  ctx.textAlign = 'center';
  ctx.font = `bold 22px ${UI_FONT}`;
  ctx.fillStyle = '#d4231d';
  ctx.fillText('新しいルール', WIDTH / 2, y + 34);
  ctx.font = `16px ${UI_FONT}`;
  ctx.fillStyle = '#e9e1d4';
  const lines = [
    '懐中電灯に電池ができた。',
    `点けていると ${BATTERY_MAX} 秒もつ。`,
    `切れたら ${BATTERY_COOLDOWN} 秒間 光なし。`,
    '消していると 自然に充電される。',
  ];
  lines.forEach((l, i) => ctx.fillText(l, WIDTH / 2, y + 66 + i * 24));
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// AVISOS DE ACCIÓN ("E Recoger", "C Esconderse", ...)
// Cada parte del juego anota su aviso con queuePrompt() y al final del cuadro
// se dibujan todos juntos, apilados de abajo hacia arriba, compactos y sin
// pisarse. La tecla va en una cajita aparte.
// ─────────────────────────────────────────────────────────────
const promptQueue = [];
const PROMPT_MAX = 3;

function queuePrompt(key, text) {
  if (promptQueue.some((p) => p.key === key && p.text === text)) return;
  promptQueue.push({ key, text });
}

function flushPrompts() {
  if (promptQueue.length === 0) return;
  const list = promptQueue.splice(0, promptQueue.length).slice(0, PROMPT_MAX);
  const rowH = 30;
  const gap = 6;
  let y = HEIGHT * 0.93; // base del aviso de más abajo
  ctx.save();
  ctx.textBaseline = 'middle';
  list.forEach(({ key, text }) => {
    ctx.font = `bold 16px ${UI_FONT}`;
    const tw = ctx.measureText(text).width;
    const keyW = key ? 26 : 0;
    const total = keyW + (key ? 10 : 0) + tw + 24;
    const x = WIDTH / 2 - total / 2;
    const top = y - rowH;
    ctx.fillStyle = 'rgba(8,2,2,0.72)';
    ctx.fillRect(x, top, total, rowH);
    ctx.strokeStyle = 'rgba(120,10,10,0.55)';
    ctx.lineWidth = 1;
    ctx.strokeRect(x, top, total, rowH);
    let tx = x + 12;
    if (key) {
      // Cajita con la tecla
      ctx.fillStyle = 'rgba(160,20,20,0.85)';
      ctx.fillRect(tx - 4, top + 4, keyW, rowH - 8);
      ctx.fillStyle = '#f4ece0';
      ctx.textAlign = 'center';
      ctx.fillText(key, tx - 4 + keyW / 2, top + rowH / 2 + 1);
      tx += keyW + 6;
    }
    ctx.textAlign = 'left';
    ctx.fillStyle = '#e9e1d4';
    ctx.fillText(text, tx, top + rowH / 2 + 1);
    y = top - gap;
  });
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// PARED "HELP" (imagenes/help.gif)
// Desde el paso HELP_START_STEP, muy de vez en cuando un bloque de pared
// muestra a alguien golpeando un vidrio para salir. En el paso 1100 aparece
// SÍ O SÍ uno (en la pared, un poco adelante). Después es raro: cuesta verlo.
// Se escuchan golpes a una puerta al ritmo del GIF (cuando el puño pega),
// apagados como si vinieran de detrás de la pared, más fuertes al acercarse.
// ─────────────────────────────────────────────────────────────
const HELP_SHEET = {
  src: 'imagenes/help_cuadros.png', // generada a partir de imagenes/help.gif
  frames: 4,
  columns: 4,
  frameWidth: 398,
  frameHeight: 498,
  frameMs: 50,
  hitFrame: 2, // el cuadro en el que el puño pega contra el vidrio
};
const HELP_START_STEP = 1100;
const HELP_CHANCE = 0.006; // probabilidad por bloque de pared después del primero (rarísimo)
const HELP_HEAR_DISTANCE = 11; // casillas a las que se empiezan a oír los golpes

const helpTexture = document.createElement('canvas');
const helpTextureCtx = helpTexture.getContext('2d');
let helpSheetImg = null;
let helpFrameShown = -1;

(function loadHelpSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    const scale = Math.max(1, TEXTURE_MIN_SIZE / Math.max(HELP_SHEET.frameWidth, HELP_SHEET.frameHeight));
    helpTexture.width = Math.round(HELP_SHEET.frameWidth * scale);
    helpTexture.height = Math.round(HELP_SHEET.frameHeight * scale);
    helpTextureCtx.imageSmoothingEnabled = true;
    helpTextureCtx.imageSmoothingQuality = 'high';
    helpSheetImg = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${HELP_SHEET.src}`));
  img.src = HELP_SHEET.src;
})();

function helpFrameIndex() {
  return Math.floor(performance.now() / HELP_SHEET.frameMs) % HELP_SHEET.frames;
}

function updateHelpTexture() {
  if (!helpSheetImg) return;
  const frame = helpFrameIndex();
  if (frame === helpFrameShown) return;
  helpFrameShown = frame;
  const sx = (frame % HELP_SHEET.columns) * HELP_SHEET.frameWidth;
  const sy = Math.floor(frame / HELP_SHEET.columns) * HELP_SHEET.frameHeight;
  helpTextureCtx.drawImage(helpSheetImg, sx, sy, HELP_SHEET.frameWidth, HELP_SHEET.frameHeight, 0, 0, helpTexture.width, helpTexture.height);
}

// Columna del pasillo que corresponde a un número de pasos
function stepToColumn(step) {
  return Math.floor(step <= SHOP_DOOR_STEP ? 1.5 + step : step + 3.5);
}

// El bloque fijo del paso 1100: en una pared (no en un hueco), dos casillas adelante
let helpGuaranteed = null;
function helpGuaranteedCell() {
  if (helpGuaranteed) return helpGuaranteed;
  for (let cx = stepToColumn(HELP_START_STEP) + 2; cx < stepToColumn(HELP_START_STEP) + 12; cx += 1) {
    for (const row of [CORRIDOR_Y - 1, CORRIDOR_Y + 1]) {
      if (tileAt(cx, row) === '#') {
        helpGuaranteed = { x: cx, y: row };
        return helpGuaranteed;
      }
    }
  }
  return null;
}

function isHelpWall(cellX, cellY) {
  if (gameMode !== 'pasillo' || !helpSheetImg) return false;
  if (cellX < stepToColumn(HELP_START_STEP)) return false;
  const g = helpGuaranteedCell();
  if (g && g.x === cellX && g.y === cellY) return true;
  return hash(cellX * 17 + cellY * 29, 51) < HELP_CHANCE;
}

// ── Golpes a una puerta, al ritmo del puño ──
let helpLastFrame = -1;

function nearestHelpWall() {
  const px = Math.floor(player.x);
  let best = null;
  for (let cx = px - HELP_HEAR_DISTANCE; cx <= px + HELP_HEAR_DISTANCE; cx += 1) {
    for (let cy = 0; cy < MAP_H; cy += 1) {
      if (tileAt(cx, cy) !== '#' || !isHelpWall(cx, cy)) continue;
      const d = Math.hypot(cx + 0.5 - player.x, cy + 0.5 - player.y);
      if (!best || d < best.d) best = { x: cx + 0.5, y: cy + 0.5, d };
    }
  }
  return best;
}

function updateHelpKnocks() {
  if (gameMode !== 'pasillo' || player.step < HELP_START_STEP - 15) return;
  const frame = helpFrameIndex();
  if (frame === helpLastFrame) return;
  helpLastFrame = frame;
  if (frame !== HELP_SHEET.hitFrame) return;
  const wall = nearestHelpWall();
  if (!wall || wall.d > HELP_HEAR_DISTANCE) return;
  if (helpBreak && Math.floor(wall.x) === helpBreak.x && Math.floor(wall.y) === helpBreak.y) return; // esa tiene sus propios golpes (o ya está rota)
  const closeness = 1 - wall.d / HELP_HEAR_DISTANCE;
  const p = projectPoint(wall.x, wall.y);
  const pan = Math.max(-1, Math.min(1, (p.screenX / WIDTH) * 2 - 1));
  playDoorKnock(closeness * closeness, p.forward < 0 ? 0 : pan);
}

function playDoorKnock(volume, pan) {
  const ac = getAudioCtx();
  if (!ac || volume <= 0.01) return;
  const t = ac.currentTime;
  const accent = 0.75 + Math.random() * 0.4; // cada golpe un poco distinto
  const out = makeGain(ac, volume * accent);
  const muffle = makeFilter(ac, 'lowpass', 900 + volume * 1400); // detrás de la pared
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) {
    panner.pan.value = pan;
    out.connect(muffle).connect(panner).connect(ac.destination);
  } else out.connect(muffle).connect(ac.destination);

  // Cuerpo de la puerta: golpe grave de madera
  playTone(ac, out, { freq: 120 + Math.random() * 25, endFreq: 70, start: t, duration: 0.16, volume: 0.55, attack: 0.002 });
  playTone(ac, out, { type: 'triangle', freq: 230 + Math.random() * 40, endFreq: 150, start: t, duration: 0.09, volume: 0.25, attack: 0.002 });
  // Chasquido del nudillo
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 1100 + Math.random() * 300, 1.5);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0.6, t);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.05);
  n.connect(bp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.06);
}

// ── El vidrio que se rompe (rarísimo) ──
// Muy de vez en cuando, al acercarte a una pared "help", la figura golpea cada
// vez más rápido y más fuerte: el vidrio se raja golpe a golpe hasta que
// estalla. Vuelan los vidrios, la figura se queda quieta mirándote con el brazo
// pasado por el agujero, y después solo se oye una respiración. No mata.
const HELP_BREAK_CHANCE = 0.035; // por cada pared "help" que te cruzás (y ya son raras)
const HELP_BREAK_DISTANCE = 4.5;
const HELP_BREAK_KNOCKS = 13; // golpes hasta que se rompe
const HELP_IMPACT = [0.14, 0.34]; // dónde pega el puño (en la imagen)
const helpRolled = new Set(); // paredes a las que ya se les tiró la suerte
let helpBreak = null; // { x, y, phase, t, knocks, cracks, lastFrame, broken }
let helpBreakTexture = null;
let helpBreakShards = []; // vidrios en el aire
const helpGlassFloor = []; // vidrios que quedaron en el piso (no se van)
let helpBreakCheckAt = 0;

function startHelpBreak(cellX, cellY) {
  helpBreakTexture = document.createElement('canvas');
  helpBreakTexture.width = helpTexture.width;
  helpBreakTexture.height = helpTexture.height;
  helpBreak = { x: cellX, y: cellY, phase: 'golpes', t: 0, knocks: 0, cracks: [], clock: 0, lastFrame: -1, rings: [] };
  return true;
}

function isBrokenHelpCell(cellX, cellY) {
  return !!helpBreak && helpBreak.x === cellX && helpBreak.y === cellY;
}

// Grietas que salen del golpe (en coordenadas de la imagen, 0..1)
function addHelpCracks(strength) {
  const b = helpBreak;
  const [ix, iy] = HELP_IMPACT;
  const count = 2 + Math.floor(Math.random() * 3);
  for (let i = 0; i < count; i += 1) {
    let a = Math.random() * Math.PI * 2;
    let x = ix;
    let y = iy;
    const pts = [[x, y]];
    const len = 0.08 + strength * (0.12 + Math.random() * 0.25);
    const segs = 4 + Math.floor(Math.random() * 4);
    for (let s = 0; s < segs; s += 1) {
      a += (Math.random() - 0.5) * 0.7;
      x += Math.cos(a) * (len / segs);
      y += Math.sin(a) * (len / segs) * 0.8;
      pts.push([x, y]);
      if (Math.random() < 0.25) b.cracks.push([[x, y], [x + Math.cos(a + 1) * 0.04, y + Math.sin(a + 1) * 0.04]]); // ramita
    }
    b.cracks.push(pts);
  }
  b.rings.push(0.02 + strength * 0.09 * (0.6 + Math.random() * 0.4)); // anillo alrededor del golpe
}

function drawHelpGlass(g, W, H, broken) {
  const b = helpBreak;
  g.save();
  g.lineCap = 'round';
  if (!broken) {
    // vidrio rajado
    g.strokeStyle = 'rgba(235,240,245,0.85)';
    g.lineWidth = Math.max(1.5, W * 0.003);
    for (const c of b.cracks) {
      g.beginPath();
      c.forEach(([x, y], i) => (i ? g.lineTo(x * W, y * H) : g.moveTo(x * W, y * H)));
      g.stroke();
    }
    g.strokeStyle = 'rgba(235,240,245,0.6)';
    for (const r of b.rings) {
      g.beginPath();
      for (let i = 0; i <= 14; i += 1) {
        const a = (i / 14) * Math.PI * 2;
        const rr = r * (0.8 + ((i * 7) % 5) * 0.08);
        const px = (HELP_IMPACT[0] + Math.cos(a) * rr) * W;
        const py = (HELP_IMPACT[1] + Math.sin(a) * rr * 0.8) * H;
        if (i) g.lineTo(px, py);
        else g.moveTo(px, py);
      }
      g.stroke();
    }
    // brillo del vidrio
    g.fillStyle = 'rgba(255,255,255,0.05)';
    g.fillRect(0, 0, W, H);
  } else {
    // solo quedan pedazos filosos en el marco
    const rnd = seededRand(b.x * 31 + b.y);
    const edge = (x, y, nx, ny) => {
      const len = 0.04 + rnd() * 0.16;
      const w = 0.03 + rnd() * 0.06;
      g.beginPath();
      g.moveTo(x * W, y * H);
      g.lineTo((x + nx * len + (rnd() - 0.5) * 0.04) * W, (y + ny * len + (rnd() - 0.5) * 0.04) * H);
      g.lineTo((x + (ny !== 0 ? w : 0)) * W, (y + (nx !== 0 ? w : 0)) * H);
      g.closePath();
      g.fillStyle = 'rgba(200,220,230,0.28)';
      g.fill();
      g.strokeStyle = 'rgba(245,250,255,0.75)';
      g.lineWidth = Math.max(1, W * 0.002);
      g.stroke();
    };
    for (let i = 0; i < 9; i += 1) {
      const k = i / 9 + rnd() * 0.05;
      edge(k, 0, 0, 1);
      edge(k, 1, 0, -1);
      edge(0, k, 1, 0);
      edge(1, k, -1, 0);
    }
  }
  g.restore();
}

// Textura de esa pared: la figura (más rápida mientras golpea, quieta al final) + el vidrio
function updateHelpBreakTexture() {
  const b = helpBreak;
  if (!b || !helpSheetImg || !helpBreakTexture) return;
  const W = helpBreakTexture.width;
  const H = helpBreakTexture.height;
  const g = helpBreakTexture.getContext('2d');
  const frame = b.phase === 'golpes' ? b.frame || 0 : HELP_SHEET.hitFrame; // el brazo queda pasado por el agujero
  const sx = (frame % HELP_SHEET.columns) * HELP_SHEET.frameWidth;
  const sy = Math.floor(frame / HELP_SHEET.columns) * HELP_SHEET.frameHeight;
  g.drawImage(helpSheetImg, sx, sy, HELP_SHEET.frameWidth, HELP_SHEET.frameHeight, 0, 0, W, H);
  if (b.phase !== 'golpes') {
    // sin el vidrio, todo se ve más oscuro y quieto
    const dark = Math.min(0.55, b.t * 0.05);
    g.fillStyle = `rgba(0,0,0,${0.15 + dark})`;
    g.fillRect(0, 0, W, H);
  }
  drawHelpGlass(g, W, H, b.phase !== 'golpes');
}

function updateHelpBreak(dt) {
  if (gameMode !== 'pasillo') return;
  const now = performance.now();
  if (!helpBreak) {
    if (player.step < HELP_START_STEP || now < helpBreakCheckAt || !helpSheetImg) return;
    helpBreakCheckAt = now + 400;
    const wall = nearestHelpWall();
    if (!wall || wall.d > HELP_BREAK_DISTANCE) return;
    const key = `${Math.floor(wall.x)},${Math.floor(wall.y)}`;
    if (helpRolled.has(key)) return;
    const p = projectPoint(wall.x, wall.y);
    if (p.forward < 0.6 || p.screenX < 0 || p.screenX > WIDTH) return; // que lo estés viendo
    helpRolled.add(key);
    if (Math.random() < HELP_BREAK_CHANCE) startHelpBreak(Math.floor(wall.x), Math.floor(wall.y));
    return;
  }
  const b = helpBreak;
  b.t += dt;
  const wx = b.x + 0.5;
  const wy = b.y + 0.5;
  const dist = Math.hypot(wx - player.x, wy - player.y);
  const closeness = Math.max(0, 1 - dist / HELP_HEAR_DISTANCE);
  const p = projectPoint(wx, wy);
  const pan = p.forward < 0 ? 0 : Math.max(-1, Math.min(1, (p.screenX / WIDTH) * 2 - 1));
  if (b.phase === 'golpes') {
    // golpea cada vez más rápido
    const frameMs = Math.max(30, 175 - b.knocks * 11); // empieza lento y se desespera
    b.clock += dt * 1000;
    const frame = Math.floor(b.clock / frameMs) % HELP_SHEET.frames;
    if (frame !== b.frame) {
      b.frame = frame;
      if (frame === HELP_SHEET.hitFrame) {
        b.knocks += 1;
        const k = b.knocks / HELP_BREAK_KNOCKS;
        playDoorKnock(Math.min(1, 0.35 + closeness * closeness + k * 0.4), pan);
        playGlassCrack(Math.max(0.15, closeness) * (0.4 + k * 0.6), pan);
        addHelpCracks(k);
        if (b.knocks >= HELP_BREAK_KNOCKS) {
          b.phase = 'rota';
          b.t = 0;
          playGlassShatter(Math.max(0.25, closeness), pan);
          spawnHelpShards();
        }
      }
    }
  } else if (b.phase === 'rota' && b.t > 2.2 && !b.breathed) {
    b.breathed = true;
    playHoleBreath(Math.max(0.12, closeness), pan);
  }
  // los vidrios vuelan y caen
  for (const s of helpBreakShards) {
    s.x += s.vx * dt;
    s.y += s.vy * dt;
    s.z += s.vz * dt;
    s.vz -= 5.5 * dt; // gravedad
    s.rot += s.spin * dt;
    // no atraviesan la pared de enfrente
    if (s.y < CORRIDOR_Y + 0.03) s.y = CORRIDOR_Y + 0.03;
    if (s.y > CORRIDOR_Y + 0.97) s.y = CORRIDOR_Y + 0.97;
    if (s.z <= 0.004) {
      s.z = 0.004;
      s.landed = true;
      helpGlassFloor.push({ x: s.x, y: s.y, z: 0.004, size: s.size, rot: s.rot, tone: s.tone });
    }
  }
  helpBreakShards = helpBreakShards.filter((s) => !s.landed);
}

function spawnHelpShards() {
  const b = helpBreak;
  const dir = b.y < CORRIDOR_Y ? 1 : -1; // hacia el pasillo
  const face = b.y < CORRIDOR_Y ? b.y + 1 : b.y;
  for (let i = 0; i < 70; i += 1) {
    const big = i < 14; // pedazos grandes que se caen casi derecho, pegados a la pared
    helpBreakShards.push({
      x: b.x + 0.05 + Math.random() * 0.9,
      y: face + dir * 0.01,
      z: 0.08 + Math.random() * 0.85,
      vx: (Math.random() - 0.5) * (big ? 0.2 : 0.9),
      vy: dir * (big ? 0.05 + Math.random() * 0.25 : 0.5 + Math.random() * 1.8),
      vz: big ? 0 : Math.random() * 0.9,
      size: big ? 0.07 + Math.random() * 0.07 : 0.015 + Math.random() * 0.04,
      rot: Math.random() * 6,
      spin: (Math.random() - 0.5) * (big ? 4 : 16),
      tone: 0.6 + Math.random() * 0.4,
    });
  }
}

function drawHelpBreakShards() {
  if (helpBreakShards.length === 0 && helpGlassFloor.length === 0) return;
  const rayCount = zBuffer.length;
  if (rayCount === 0) return;
  const scale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const fog = getFogDistance();
  const draw = (s, lying) => {
    const p = projectPoint(s.x, s.y);
    if (p.forward < 0.15 || p.forward > fog) return;
    const col = Math.floor((p.screenX / WIDTH) * rayCount);
    if (col < 0 || col >= rayCount || zBuffer[col] < p.forward - 0.02) return; // tapado por una pared
    const unit = scale / p.forward;
    const sy = horizon - (s.z - 0.5) * unit;
    const r = s.size * unit;
    const light = flashlight.on ? 1 : 0.55;
    ctx.save();
    ctx.translate(p.screenX, sy);
    ctx.globalAlpha = Math.max(0.12, (1 - p.forward / fog) * light) * s.tone;
    if (lying) ctx.scale(1, 0.28); // apoyado en el piso
    ctx.rotate(s.rot);
    ctx.fillStyle = 'rgba(205,225,235,0.5)';
    ctx.strokeStyle = 'rgba(255,255,255,0.9)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(-r * 0.6, -r * 0.4);
    ctx.lineTo(r * 0.7, -r * 0.1);
    ctx.lineTo(-r * 0.1, r * 0.8);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
    // un brillo que titila según desde dónde lo mires
    if (lying && Math.sin(s.rot * 7 + player.x * 3 + player.lookOffset * 5) > 0.85) {
      ctx.fillStyle = 'rgba(255,255,255,0.9)';
      ctx.fillRect(-1.5, -1.5, 3, 3);
    }
    ctx.restore();
  };
  helpBreakShards.forEach((s) => draw(s, false));
  helpGlassFloor.forEach((s) => draw(s, true));
}

// Vidrio que se raja: chasquido agudo y seco
function playGlassCrack(volume, pan) {
  const ac = getAudioCtx();
  if (!ac || volume <= 0.01) return;
  const t = ac.currentTime + 0.01;
  const out = makeGain(ac, volume);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) {
    panner.pan.value = pan;
    out.connect(panner).connect(ac.destination);
  } else out.connect(ac.destination);
  const n = makeNoise(ac);
  const hp = makeFilter(ac, 'highpass', 2500);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0.7, t);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.12);
  n.connect(hp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.14);
  for (let i = 0; i < 3; i += 1) playTone(ac, out, { freq: 2400 + Math.random() * 3000, start: t + i * 0.015, duration: 0.18, volume: 0.06, attack: 0.001 });
}

// Vidrio que estalla: golpe, lluvia de vidrios y tintineos que caen
function playGlassShatter(volume, pan) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime + 0.01;
  const out = makeGain(ac, volume);
  const lim = makeLimiter(ac);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) {
    panner.pan.value = pan * 0.6;
    out.connect(panner).connect(lim);
  } else out.connect(lim);
  playTone(ac, out, { freq: 110, endFreq: 45, start: t, duration: 0.35, volume: 0.9, attack: 0.002 });
  const n = makeNoise(ac);
  const hp = makeFilter(ac, 'highpass', 1800);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(1, t);
  g.gain.exponentialRampToValueAtTime(0.25, t + 0.25);
  g.gain.exponentialRampToValueAtTime(0.001, t + 1.4);
  n.connect(hp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 1.5);
  for (let i = 0; i < 38; i += 1) {
    const at = t + 0.05 + Math.pow(Math.random(), 1.6) * 1.8; // pedacitos que caen al piso
    playTone(ac, out, { freq: 1800 + Math.random() * 5200, start: at, duration: 0.08 + Math.random() * 0.25, volume: 0.05 + Math.random() * 0.08, attack: 0.001 });
  }
}

// Después: silencio, y una respiración lenta que sale del agujero
function playHoleBreath(volume, pan) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime + 0.05;
  const out = makeGain(ac, volume);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  if (panner) {
    panner.pan.value = pan;
    out.connect(panner).connect(ac.destination);
  } else out.connect(ac.destination);
  for (let i = 0; i < 3; i += 1) {
    const at = t + i * 2.6;
    [[0, 1.1, 700], [1.2, 1.3, 520]].forEach(([off, dur, f]) => {
      const n = makeNoise(ac);
      const bp = makeFilter(ac, 'bandpass', f, 1.2);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0, at + off);
      g.gain.linearRampToValueAtTime(0.35, at + off + dur * 0.4);
      g.gain.linearRampToValueAtTime(0, at + off + dur);
      n.connect(bp).connect(g).connect(out);
      n.start(at + off);
      n.stop(at + off + dur + 0.05);
    });
  }
}

// ─────────────────────────────────────────────────────────────
// NIÑO (imagenes/niño.gif) — no mata, solo incomoda
// Muy de vez en cuando, cuando adelante hay dos huecos enfrentados (uno a la
// izquierda y otro a la derecha en la misma columna), se lo ve A LO LEJOS
// cruzar el pasillo de un hueco al otro. A mitad de camino se detiene un
// momento, de frente, y después sigue. No tiene piernas: flota a la altura de
// un nene. Si te acercás demasiado, termina de cruzar rápido y desaparece.
// Sonido propio: tarareo infantil desafinado, risitas que se frenan y bajan
// de tono, una carcajada distorsionada cuando se detiene a mirarte, y pasitos
// sincronizados con su caminata (cuando balancea el brazo).
// ─────────────────────────────────────────────────────────────
const KID_SHEET = {
  src: 'imagenes/nino_cuadros.png', // generada (fondo recortado) a partir de imagenes/niño.gif
  frames: 14,
  columns: 8,
  frameWidth: 220,
  frameHeight: 223,
  frameMs: 100,
  stepFrames: [3, 10], // cuadros en los que "pisa" (extremos del balanceo del brazo)
};
const KID_MIN_STEPS = 40; // desde qué paso puede aparecer
const KID_CHANCE = 0.25; // probabilidad cada vez que aparece un cruce de huecos a la distancia justa (~4 veces cada 1000 pasos)
const KID_COOLDOWN = [45, 90]; // segundos mínimos entre apariciones
const KID_DISTANCE = [4, 7]; // a cuántas casillas adelante está el cruce (un poco más cerca que el Observador)
const KID_SPEED = 0.7; // casillas por segundo al cruzar
const KID_PAUSE = 1.3; // segundos que se queda quieto mirándote en el medio
const KID_HEIGHT = 0.7; // alto del medio cuerpo, en casillas
const KID_ELEVATION = 0; // el corte del GIF apoya justo en el piso: se arrastra

let kidSheet = null;
(function loadKidSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    kidSheet = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${KID_SHEET.src}`));
  img.src = KID_SHEET.src;
})();

const kidCanvas = document.createElement('canvas');
kidCanvas.width = KID_SHEET.frameWidth;
kidCanvas.height = KID_SHEET.frameHeight;
const kidCtx = kidCanvas.getContext('2d');
let kidCanvasKey = '';

let kid = null;
let nextKidAt = performance.now() + randomBetween(KID_COOLDOWN) * 1000;
const kidRolledColumns = new Set(); // cruces ya sorteados (cada uno se sortea una sola vez)

function kidFrame() {
  return Math.floor(performance.now() / KID_SHEET.frameMs) % KID_SHEET.frames;
}

function findKidCrossing() {
  const px = Math.floor(player.x);
  for (let cx = px + KID_DISTANCE[0]; cx <= px + KID_DISTANCE[1]; cx += 1) {
    if (!isNicheColumn(cx)) continue;
    if (tileAt(cx, CORRIDOR_Y - 1) === '#' || tileAt(cx, CORRIDOR_Y + 1) === '#') continue; // tienen que ser los dos
    return cx;
  }
  return null;
}

function spawnKid(cx) {
  const leftToRight = Math.random() < 0.5;
  kid = {
    cellX: cx,
    y: leftToRight ? CORRIDOR_Y - 0.5 : CORRIDOR_Y + 1.5, // empieza en el centro de un hueco
    dir: leftToRight ? 1 : -1, // +1: de izquierda a derecha (en pantalla, mirando adelante)
    phase: 'cruza', // cruza -> quieto (en el medio) -> sigue
    pauseLeft: KID_PAUSE,
    hurry: false,
    lastFrame: -1,
  };
  startKidAudio();
  return true;
}

function updateKid(dt) {
  const now = performance.now();
  if (!kid) {
    if (player.step < KID_MIN_STEPS || now < nextKidAt || entitySpawnBlocked()) return;
    const cx = findKidCrossing();
    if (cx === null || kidRolledColumns.has(cx)) return;
    kidRolledColumns.add(cx);
    if (Math.random() >= Math.min(0.6, KID_CHANCE * spawnChanceFactor())) return;
    if (items.some((it) => !it.picked && it.cellX === cx)) return;
    if (entity && entity.cellX === cx) return;
    spawnKid(cx);
    return;
  }

  const k = kid;
  const distance = k.cellX + 0.5 - player.x;
  if (!k.hurry && distance < 2.5) {
    k.hurry = true; // te acercaste: se va rápido
    if (k.phase === 'quieto') k.phase = 'sigue';
  }
  // Se arrastra: avanza a tirones, con cada brazada del GIF (rápido al tirar, casi quieto entre tirones)
  const pull = 0.25 + 1.5 * Math.pow(Math.max(0, Math.sin((kidFrame() / KID_SHEET.frames) * Math.PI * 4)), 2);
  const speed = KID_SPEED * pull * (k.hurry ? 3 : 1);
  const middle = CORRIDOR_Y + 0.5;
  const target = k.dir > 0 ? CORRIDOR_Y + 1.5 : CORRIDOR_Y - 0.5;

  if (k.phase === 'cruza') {
    k.y += k.dir * speed * dt;
    if ((k.dir > 0 && k.y >= middle) || (k.dir < 0 && k.y <= middle)) {
      k.y = middle;
      k.phase = k.hurry ? 'sigue' : 'quieto';
      if (!k.hurry) playKidStareLaugh();
    }
  } else if (k.phase === 'quieto') {
    k.pauseLeft -= dt;
    if (k.pauseLeft <= 0) k.phase = 'sigue';
  } else {
    k.y += k.dir * speed * dt;
    if ((k.dir > 0 && k.y >= target) || (k.dir < 0 && k.y <= target)) {
      stopKidAudio();
      kid = null;
      nextKidAt = now + randomBetween(KID_COOLDOWN) * spawnWaitFactor() * 1000;
      return;
    }
  }

  // Pasitos al ritmo del balanceo (no pisa mientras está quieto)
  const frame = kidFrame();
  if (frame !== k.lastFrame) {
    k.lastFrame = frame;
    if (k.phase !== 'quieto' && KID_SHEET.stepFrames.includes(frame)) playKidStep();
  }
  updateKidAudio();
}

function drawKid() {
  const k = kid;
  if (!k || !kidSheet || zBuffer.length === 0) return;
  const p = projectPoint(k.cellX + 0.5, k.y);
  if (p.forward < 0.3) return;
  const darkness = Math.min(0.85, (p.forward / getFogDistance()) * 0.55);
  const frame = k.phase === 'quieto' ? 0 : kidFrame(); // quieto: cuadro fijo, de frente
  const key = `${frame}|${Math.round(darkness * 40)}|${k.dir}`;
  if (key !== kidCanvasKey) {
    kidCanvasKey = key;
    const g = kidCtx;
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = 'source-over';
    g.clearRect(0, 0, kidCanvas.width, kidCanvas.height);
    if (k.dir > 0) g.setTransform(-1, 0, 0, 1, kidCanvas.width, 0); // el GIF original mira a la izquierda: se espeja al ir a la derecha
    const sx = (frame % KID_SHEET.columns) * KID_SHEET.frameWidth;
    const sy = Math.floor(frame / KID_SHEET.columns) * KID_SHEET.frameHeight;
    g.drawImage(kidSheet, sx, sy, KID_SHEET.frameWidth, KID_SHEET.frameHeight, 0, 0, kidCanvas.width, kidCanvas.height);
    g.setTransform(1, 0, 0, 1, 0, 0);
    const level = Math.round(darkness * 40) / 40;
    if (level > 0) {
      g.globalCompositeOperation = 'source-atop';
      g.fillStyle = `rgba(0,0,0,${level})`;
      g.fillRect(0, 0, kidCanvas.width, kidCanvas.height);
      g.globalCompositeOperation = 'source-over';
    }
  }
  const unit = getWallScale() / p.forward;
  const h = KID_HEIGHT * unit;
  const w = h * (kidCanvas.width / kidCanvas.height);
  const bob = 0; // pegado al piso, sin flotar
  const bottom = HEIGHT / 2 + player.bob + unit / 2 - KID_ELEVATION * unit + bob;
  const top = bottom - h;
  const left = p.screenX - w / 2;
  const rayCount = zBuffer.length;
  const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;
  for (let i = first; i <= last; i += 1) {
    if (zBuffer[i] < p.forward) continue; // tapado por las paredes del hueco
    const x = (i / rayCount) * WIDTH;
    const u = (x - left) / w;
    if (u < 0 || u >= 1) continue;
    ctx.drawImage(kidCanvas, Math.floor(u * kidCanvas.width), 0, 1, kidCanvas.height, x, top, colW, h);
  }
}

// ── Sonidos del Niño ──
let kidAudio = null;

function kidPan() {
  if (!kid) return 0;
  const p = projectPoint(kid.cellX + 0.5, kid.y);
  if (p.forward <= 0) return 0;
  return Math.max(-1, Math.min(1, (p.screenX / WIDTH) * 2 - 1));
}

function kidCloseness() {
  if (!kid) return 0;
  return Math.max(0.15, 1 - Math.abs(kid.cellX + 0.5 - player.x) / 14);
}

function startKidAudio() {
  const ac = getAudioCtx();
  if (!ac || kidAudio) return;
  const master = makeGain(ac, 0.9);
  const panner = ac.createStereoPanner ? ac.createStereoPanner() : null;
  // Eco de pasillo largo
  const delay = ac.createDelay(1);
  delay.delayTime.value = 0.28;
  const fb = makeGain(ac, 0.35);
  const echoLp = makeFilter(ac, 'lowpass', 2200);
  const out = makeLimiter(ac);
  if (panner) master.connect(panner).connect(out);
  else master.connect(out);
  master.connect(delay).connect(echoLp).connect(fb).connect(delay);
  echoLp.connect(out);
  kidAudio = { master, panner, nextHum: performance.now() + 300, nextGiggle: performance.now() + 1400 };
}

function updateKidAudio() {
  if (!kidAudio || !kid) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  if (kidAudio.panner) kidAudio.panner.pan.setTargetAtTime(kidPan(), t, 0.1);
  kidAudio.master.gain.setTargetAtTime(0.9 * kidCloseness(), t, 0.2);
  const now = performance.now();
  // Tarareo de cancioncita, desafinado (mientras camina)
  if (kid.phase !== 'quieto' && now >= kidAudio.nextHum) {
    playKidHum(kidAudio.master);
    kidAudio.nextHum = now + 2600 + Math.random() * 1200;
  }
  // Risitas que se frenan y bajan de tono
  if (now >= kidAudio.nextGiggle) {
    playKidSlowGiggle(kidAudio.master);
    kidAudio.nextGiggle = now + 1800 + Math.random() * 2000;
  }
}

function stopKidAudio() {
  if (!kidAudio) return;
  const ac = getAudioCtx();
  kidAudio.master.gain.setTargetAtTime(0, ac.currentTime, 0.3);
  kidAudio = null;
}

// "Na-na-na-naa-na": cancioncita burlona de chicos, con voz de nene y desafinada
function playKidHum(dest) {
  const ac = getAudioCtx();
  const t0 = ac.currentTime;
  const notes = [67, 64, 69, 67, 64]; // sol, mi, la, sol, mi
  const lens = [0.32, 0.32, 0.24, 0.32, 0.5];
  let t = t0;
  notes.forEach((m, i) => {
    const f = midiToFreq(m + (Math.random() - 0.5) * 0.9); // desafinado
    screamVoice(ac, dest, {
      start: t,
      duration: lens[i],
      pitch: [[0, f], [lens[i], f * 0.98]],
      vowels: [[0, 'a'], [lens[i], 'a']],
      volume: 0.16,
      attack: 0.03,
      vibratoRate: 5,
      vibratoCents: 25,
      jitter: 0.02,
      roughRate: 30,
      roughDepth: 0.15,
      breath: 0.35,
      formantShift: 1.32, // voz de nene
    });
    t += lens[i] + 0.04;
  });
}

// Risita de nene que se va frenando y baja de tono (como un juguete sin pilas)
function playKidSlowGiggle(dest) {
  const ac = getAudioCtx();
  const t0 = ac.currentTime;
  const pulses = 5 + Math.floor(Math.random() * 3);
  let t = t0;
  for (let i = 0; i < pulses; i += 1) {
    const slow = 1 + i * 0.22; // cada "je" más lento y más grave
    const f = 520 / slow;
    screamVoice(ac, dest, {
      start: t,
      duration: 0.09 * slow,
      pitch: [[0, f], [0.09 * slow, f * 0.85]],
      vowels: [[0, 'e'], [0.09 * slow, 'i']],
      volume: 0.22,
      attack: 0.008,
      vibratoCents: 10,
      jitter: 0.03,
      roughRate: 40,
      roughDepth: 0.3,
      breath: 0.5,
      formantShift: 1.32,
    });
    t += 0.13 * slow;
  }
}

// Cuando se detiene a mirarte: carcajada infantil distorsionada que se quiebra
function playKidStareLaugh() {
  const ac = getAudioCtx();
  if (!ac || !kidAudio) return;
  const t0 = ac.currentTime + 0.1;
  const dist = makeDistortion(ac, 30);
  const crush = makeCrusher(ac, 8);
  const g = makeGain(ac, 0.7);
  crush.connect(dist).connect(g).connect(kidAudio.master);
  for (let i = 0; i < 6; i += 1) {
    const f = 620 - i * 30 + (i % 2) * 140; // salta arriba y abajo
    screamVoice(ac, crush, {
      start: t0 + i * 0.15,
      duration: 0.12,
      pitch: [[0, f], [0.12, f * 0.8]],
      vowels: [[0, 'a'], [0.12, 'a']],
      volume: 0.35,
      attack: 0.006,
      vibratoRate: 14,
      vibratoCents: 60,
      jitter: 0.06,
      roughRate: 70,
      roughDepth: 0.7,
      breath: 0.4,
      formantShift: 1.32,
    });
  }
  // y al final se le cae la voz como una cinta que se frena
  screamVoice(ac, crush, {
    start: t0 + 0.95,
    duration: 0.7,
    pitch: [[0, 560], [0.7, 120]],
    vowels: [[0, 'a'], [0.7, 'o']],
    volume: 0.3,
    attack: 0.01,
    vibratoCents: 20,
    jitter: 0.05,
    roughRate: 40,
    roughDepth: 0.6,
    breath: 0.3,
    formantShift: 1.32,
  });
}

// Pasito liviano (con eco), sincronizado con el balanceo del brazo
function playKidStep() {
  const ready = runnerStepAudios.filter((a) => !a.error);
  if (ready.length === 0) return;
  const s = ready[Math.floor(Math.random() * ready.length)].cloneNode();
  s.volume = Math.min(1, 0.08 + 0.4 * kidCloseness() * kidCloseness());
  s.preservesPitch = false;
  s.playbackRate = 1.35 + Math.random() * 0.15; // pasos chiquitos
  s.play().catch(() => {});
}

// ─────────────────────────────────────────────────────────────
// ALUCINACIONES (estilo "phantoms"): desde el paso 200, cada tanto una cara
// aparece al fondo del pasillo parpadeando en la oscuridad y de golpe se te
// tira encima con un susto corto y apagado. NO matan: solo incomodan.
// Para agregar otra alucinación con el mismo comportamiento, sumá una entrada
// a HALLUCINATIONS (id, nombre e imagen recortada en PNG).
// ─────────────────────────────────────────────────────────────
const HALLUCINATIONS = [
  { id: 'alucin1', name: 'Alucin1', src: 'imagenes/alucin1_recorte.png', pitch: 1 },
];
const HALLU_MIN_STEPS = 200;
const HALLU_COOLDOWN = [70, 150]; // segundos entre alucinaciones
const HALLU_OMEN = [2.2, 4.0]; // segundos que se la ve al fondo antes de "atacar"
const HALLU_DISTANCE = 8; // casillas adelante donde aparece
const HALLU_SIZE = 0.8; // alto de la cara al fondo, en casillas
const HALLU_ATTACK = 0.62; // duración del susto (corto y sutil)
const HALLU_AFTER = 1.4; // estática que queda después

HALLUCINATIONS.forEach((h) => {
  h.img = new Image();
  h.img.src = h.src;
});

let hallu = null;
let nextHalluAt = performance.now() + randomBetween(HALLU_COOLDOWN) * 1000;
const halluCanvas = document.createElement('canvas');
halluCanvas.width = 208;
halluCanvas.height = 288;
const halluCtx = halluCanvas.getContext('2d');
let halluCanvasKey = '';

function spawnHallucination(id) {
  const pool = id ? HALLUCINATIONS.filter((h) => h.id === id) : HALLUCINATIONS;
  const def = pool[Math.floor(Math.random() * pool.length)];
  if (!def || !def.img.complete || !def.img.naturalWidth || hallu) return false;
  hallu = { def, phase: 'presagio', t: 0, omen: randomBetween(HALLU_OMEN), x: player.x + HALLU_DISTANCE, audio: null };
  startHalluOmenAudio();
  return true;
}

function stopHallucination() {
  stopHalluOmenAudio();
  hallu = null;
}

function updateHallucination(dt) {
  const now = performance.now();
  if (!hallu) {
    if (player.step < HALLU_MIN_STEPS || now < nextHalluAt || entitySpawnBlocked() || runner || gameOver) return;
    nextHalluAt = now + randomBetween(HALLU_COOLDOWN) * spawnWaitFactor() * 1000;
    spawnHallucination();
    return;
  }
  const h = hallu;
  h.t += dt;
  if (h.phase === 'presagio') {
    if (runner) return stopHallucination(); // el Corredor tiene prioridad
    h.x = Math.max(h.x, player.x + 5); // no se la puede alcanzar: es una alucinación
    if (h.t >= h.omen) {
      stopHalluOmenAudio();
      h.phase = 'ataque';
      h.t = 0;
      playHalluAttack(h.def);
    }
  } else if (h.phase === 'ataque') {
    if (h.t >= HALLU_ATTACK) {
      h.phase = 'resaca';
      h.t = 0;
    }
  } else if (h.t >= HALLU_AFTER) {
    stopHallucination();
  }
}

// Cara oscurecida (se cachea por nivel de oscuridad)
function halluSprite(def, darkness) {
  const key = `${def.id}|${Math.round(darkness * 20)}`;
  if (key !== halluCanvasKey) {
    halluCanvasKey = key;
    const g = halluCtx;
    g.globalCompositeOperation = 'source-over';
    g.clearRect(0, 0, halluCanvas.width, halluCanvas.height);
    g.drawImage(def.img, 0, 0, halluCanvas.width, halluCanvas.height);
    const level = Math.round(darkness * 20) / 20;
    if (level > 0) {
      g.globalCompositeOperation = 'source-atop';
      g.fillStyle = `rgba(0,0,0,${level})`;
      g.fillRect(0, 0, halluCanvas.width, halluCanvas.height);
      g.globalCompositeOperation = 'source-over';
    }
  }
  return halluCanvas;
}

// Al fondo del pasillo, en la oscuridad: aparece y desaparece de a cortes
function drawHallucination() {
  const h = hallu;
  if (!h || h.phase !== 'presagio' || zBuffer.length === 0) return;
  if (player.lookTarget !== 0) return; // solo existe mirando hacia adelante
  const flick = Math.floor(h.t * 14);
  if (hash(flick, 77) < 0.28) return; // parpadeo: cortes enteros, nunca transparencia
  const p = projectPoint(h.x, CORRIDOR_Y + 0.5);
  if (p.forward < 0.5) return;
  const col = zBuffer[Math.max(0, Math.min(zBuffer.length - 1, Math.round((p.screenX / WIDTH) * zBuffer.length)))];
  if (col < p.forward) return;
  const unit = getWallScale() / p.forward;
  const hgt = HALLU_SIZE * unit;
  const w = hgt * (halluCanvas.width / halluCanvas.height);
  const jitter = (hash(flick, 78) - 0.5) * unit * 0.04;
  const center = HEIGHT / 2 + player.bob - unit * 0.06;
  ctx.drawImage(halluSprite(h.def, 0.2), p.screenX - w / 2 + jitter, center - hgt / 2, w, hgt);
}

// El susto: la cara se te tira encima, tiembla y se corta de golpe
function drawHallucinationScare() {
  const h = hallu;
  if (!h || h.phase === 'presagio') return;
  if (h.phase === 'ataque') {
    const k = h.t / HALLU_ATTACK;
    const grow = Math.min(1, h.t / 0.09); // llega en 0,09 s
    const scale = 0.35 + grow * 0.75 + k * 0.08;
    const hgt = HEIGHT * scale * 1.15;
    const w = hgt * (halluCanvas.width / halluCanvas.height);
    const sx = (Math.random() - 0.5) * 14 * (1 - k * 0.5);
    const sy = (Math.random() - 0.5) * 10 * (1 - k * 0.5);
    ctx.fillStyle = 'rgba(0,0,0,0.55)';
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
    // cortes rápidos: en algunos cuadros no está (imagen que falla)
    if (Math.random() > 0.18) {
      ctx.drawImage(halluSprite(h.def, 0.12), WIDTH / 2 - w / 2 + sx, HEIGHT * 0.52 - hgt / 2 + sy, w, hgt);
    }
    // tinte rojo apagado en los bordes
    const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.25, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.85);
    v.addColorStop(0, 'rgba(90,0,0,0)');
    v.addColorStop(1, 'rgba(90,0,0,0.55)');
    ctx.fillStyle = v;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
    drawHalluStatic(0.22);
  } else {
    drawHalluStatic(0.18 * (1 - h.t / HALLU_AFTER));
  }
}

function drawHalluStatic(amount) {
  if (amount <= 0.01) return;
  for (let i = 0; i < 46; i += 1) {
    const y = Math.random() * HEIGHT;
    const shade = Math.random() < 0.5 ? 255 : 0;
    ctx.fillStyle = `rgba(${shade},${shade},${shade},${amount * Math.random()})`;
    ctx.fillRect(0, y, WIDTH, 1 + Math.random() * 3);
  }
}

// Zumbido grave + susurros mientras está al fondo
function startHalluOmenAudio() {
  const ac = getAudioCtx();
  if (!ac || !noiseBuffer) return;
  const t = ac.currentTime;
  const out = makeGain(ac, 0);
  out.connect(makeLimiter(ac));
  out.gain.linearRampToValueAtTime(0.9, t + 0.8);
  const drone = makeOsc(ac, 'sawtooth', 46);
  drone.connect(makeFilter(ac, 'lowpass', 160, 2)).connect(makeGain(ac, 0.07)).connect(out);
  const whisper = makeNoise(ac);
  const wg = makeGain(ac, 0);
  whisper.connect(makeFilter(ac, 'bandpass', 2400, 3)).connect(wg).connect(out);
  for (let s = 0.2; s < 4.5; s += 0.18 + Math.random() * 0.3) {
    wg.gain.setValueAtTime(0, t + s);
    wg.gain.linearRampToValueAtTime(0.02 + Math.random() * 0.03, t + s + 0.05);
    wg.gain.linearRampToValueAtTime(0, t + s + 0.14);
  }
  drone.start(t);
  whisper.start(t);
  hallu.audio = { out, nodes: [drone, whisper] };
}

function stopHalluOmenAudio() {
  const a = hallu && hallu.audio;
  if (!a) return;
  const t = getAudioCtx().currentTime;
  a.out.gain.cancelScheduledValues(t);
  a.out.gain.setValueAtTime(a.out.gain.value, t);
  a.out.gain.linearRampToValueAtTime(0, t + 0.05);
  a.nodes.forEach((n) => n.stop(t + 0.08));
  hallu.audio = null;
}

// Susto sutil: grito de mujer ahogado (como a través de una pared) + golpe sordo + estática
function playHalluAttack(def) {
  const ac = getAudioCtx();
  if (!ac || !noiseBuffer) return;
  const t = ac.currentTime + 0.01;
  const lim = makeLimiter(ac);
  const muffle = makeFilter(ac, 'lowpass', 1500, 0.8);
  muffle.connect(makeGain(ac, 0.5)).connect(lim);
  const p = def.pitch || 1;
  screamVoice(ac, muffle, {
    start: t,
    duration: 0.55,
    pitch: [[0, 620 * p], [0.08, 900 * p], [0.55, 520 * p]],
    vowels: [[0, 'a'], [0.3, 'e'], [0.55, 'i']],
    volume: 0.5,
    attack: 0.01,
    jitter: 0.08,
    vibratoRate: 11,
    vibratoCents: 60,
    roughRate: 70,
    roughDepth: 0.5,
    breath: 0.5,
    formantShift: FEMALE,
  });
  const thump = makeOsc(ac, 'sine', 90);
  const tg = makeGain(ac, 0);
  thump.frequency.setValueAtTime(90, t);
  thump.frequency.exponentialRampToValueAtTime(35, t + 0.3);
  tg.gain.setValueAtTime(0.6, t);
  tg.gain.exponentialRampToValueAtTime(0.001, t + 0.35);
  thump.connect(tg).connect(lim);
  thump.start(t);
  thump.stop(t + 0.4);
  const n = makeNoise(ac);
  const ng = makeGain(ac, 0);
  ng.gain.setValueAtTime(0.12, t);
  ng.gain.linearRampToValueAtTime(0.05, t + HALLU_ATTACK);
  ng.gain.linearRampToValueAtTime(0, t + HALLU_ATTACK + HALLU_AFTER);
  n.connect(makeFilter(ac, 'highpass', 1200, 0.7)).connect(ng).connect(lim);
  n.start(t);
  n.stop(t + HALLU_ATTACK + HALLU_AFTER + 0.05);
}

// ─────────────────────────────────────────────────────────────
// CÍRCULO DE OJOS (imagenes/circuloDeOjos.gif -> circulo_ojos_cuadros.jpg)
// Desde el paso 250, algunos huecos tienen sus paredes (fondo y costados)
// cubiertas por el círculo de ojos animado. Cerca de esos huecos se oye un
// zumbido disonante, parpadeos húmedos y una respiración. No mata.
// ─────────────────────────────────────────────────────────────
const CIRCLE_SHEET = {
  src: 'imagenes/circulo_ojos_cuadros.jpg',
  frames: 32,
  columns: 8,
  frameWidth: 540,
  frameHeight: 540,
  frameMs: 50,
};
const CIRCLE_START_STEP = 250;
const CIRCLE_CHANCE = 0.12; // proporción de huecos con ojos (de vez en cuando)
const CIRCLE_HEAR_DISTANCE = 7; // casillas a las que se empieza a oír

const circleTexture = document.createElement('canvas');
const circleTextureCtx = circleTexture.getContext('2d');
let circleSheetImg = null;
let circleFrameShown = -1;

(function loadCircleSheet() {
  const img = new Image();
  img.addEventListener('load', () => {
    circleTexture.width = CIRCLE_SHEET.frameWidth;
    circleTexture.height = CIRCLE_SHEET.frameHeight;
    circleTextureCtx.imageSmoothingEnabled = true;
    circleTextureCtx.imageSmoothingQuality = 'high';
    circleSheetImg = img;
  });
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${CIRCLE_SHEET.src}`));
  img.src = CIRCLE_SHEET.src;
})();

function updateCircleTexture() {
  if (!circleSheetImg) return;
  const frame = Math.floor(performance.now() / CIRCLE_SHEET.frameMs) % CIRCLE_SHEET.frames;
  if (frame === circleFrameShown) return;
  circleFrameShown = frame;
  const sx = (frame % CIRCLE_SHEET.columns) * CIRCLE_SHEET.frameWidth;
  const sy = Math.floor(frame / CIRCLE_SHEET.columns) * CIRCLE_SHEET.frameHeight;
  circleTextureCtx.drawImage(circleSheetImg, sx, sy, CIRCLE_SHEET.frameWidth, CIRCLE_SHEET.frameHeight, 0, 0, circleTexture.width, circleTexture.height);
}

// ¿Este hueco (columna, fila) tiene ojos?
function isCircleNiche(cx, row) {
  if (cx < stepToColumn(CIRCLE_START_STEP)) return false;
  if (tileAt(cx, row) === '#') return false;
  return hash(cx * 31 + row * 7, 93) < CIRCLE_CHANCE;
}

// Paredes de un hueco con ojos: el fondo y los dos costados
function isCircleWall(cellX, cellY) {
  if (gameMode !== 'pasillo' || !circleSheetImg) return false;
  for (const row of [CORRIDOR_Y - 1, CORRIDOR_Y + 1]) {
    const back = row + (row < CORRIDOR_Y ? -1 : 1);
    if (cellY === back && isCircleNiche(cellX, row)) return true;
    if (cellY === row && (isCircleNiche(cellX - 1, row) || isCircleNiche(cellX + 1, row))) return true;
  }
  return false;
}

// Sonido incómodo: dos tonos que chocan, parpadeos húmedos y una respiración
let circleAudio = null;
function startCircleAudio(ac) {
  const out = makeGain(ac, 0);
  out.connect(makeLimiter(ac));
  const t = ac.currentTime;
  const nodes = [];
  [[233.1, 0.05], [246.9, 0.05], [466.2, 0.015], [58.3, 0.06]].forEach(([f, v]) => {
    const o = makeOsc(ac, 'sine', f);
    o.connect(makeGain(ac, v)).connect(out);
    o.start(t);
    nodes.push(o);
  });
  // respiración lenta (ruido grave que sube y baja)
  const breath = makeNoise(ac);
  const bg = makeGain(ac, 0.02);
  const lfo = makeOsc(ac, 'sine', 0.28);
  lfo.connect(makeGain(ac, 0.02)).connect(bg.gain);
  breath.connect(makeFilter(ac, 'bandpass', 420, 1.2)).connect(bg).connect(out);
  breath.start(t);
  lfo.start(t);
  nodes.push(breath, lfo);
  circleAudio = { out, nodes, nextBlink: 0, level: 0 };
}

// Parpadeo húmedo: un chasquido corto y blando
function playCircleBlink(ac, out, at) {
  const n = makeNoise(ac);
  const g = makeGain(ac, 0);
  const f = makeFilter(ac, 'bandpass', 500 + Math.random() * 1800, 9);
  g.gain.setValueAtTime(0, at);
  g.gain.linearRampToValueAtTime(0.35 + Math.random() * 0.25, at + 0.006);
  g.gain.exponentialRampToValueAtTime(0.001, at + 0.05 + Math.random() * 0.04);
  n.connect(f).connect(g).connect(out);
  n.start(at, Math.random() * 1.5);
  n.stop(at + 0.12);
}

function updateCircleAudio() {
  const ac = getAudioCtx();
  if (!ac || !noiseBuffer) return;
  let target = 0;
  if (!gameOver && !transition && gameMode === 'pasillo' && circleSheetImg) {
    const px = Math.floor(player.x);
    let best = Infinity;
    for (let cx = px - CIRCLE_HEAR_DISTANCE; cx <= px + CIRCLE_HEAR_DISTANCE; cx += 1) {
      for (const row of [CORRIDOR_Y - 1, CORRIDOR_Y + 1]) {
        if (!isCircleNiche(cx, row)) continue;
        best = Math.min(best, Math.abs(cx + 0.5 - player.x));
      }
    }
    if (best < CIRCLE_HEAR_DISTANCE) {
      target = Math.pow(1 - best / CIRCLE_HEAR_DISTANCE, 1.5) * 0.8;
      if (player.lookTarget !== 0 && best < 1.5) target = Math.min(1, target * 1.6); // mirándolos de frente
    }
  }
  if (!circleAudio) {
    if (target === 0) return;
    startCircleAudio(ac);
  }
  const a = circleAudio;
  const t = ac.currentTime;
  if (Math.abs(target - a.level) > 0.01) {
    a.out.gain.setTargetAtTime(target, t, 0.35);
    a.level = target;
  }
  // parpadeos en ráfagas, más seguidos cuanto más cerca
  if (target > 0.05 && t >= a.nextBlink) {
    const burst = 1 + Math.floor(Math.random() * 4);
    for (let i = 0; i < burst; i += 1) playCircleBlink(ac, a.out, t + 0.02 + i * (0.05 + Math.random() * 0.07));
    a.nextBlink = t + 0.25 + Math.random() * (1.6 - target);
  }
}

// ─────────────────────────────────────────────────────────────
// ASALTADOR (imagenes/Asaltador.gif -> asaltador_cuadros.png)
// Desde el paso 1250 se asoma de golpe desde un hueco de adelante con un
// pequeño screamer. Desde que aparece tenés 5 s para empezar a alumbrarlo
// (linterna prendida mirando al frente) y tenés que mantenerlo alumbrado 3 s
// seguidos. Si la luz se corta antes, se vuelve a empezar; si se pasan los
// 5 s sin estar alumbrándolo, te mata.
// ─────────────────────────────────────────────────────────────
const ASALT_SHEET = { src: 'imagenes/asaltador_recorte.png', frames: 108, columns: 12, frameWidth: 220, frameHeight: 165, frameMs: 100 };
const ASALT_MIN_STEPS = 1250;
const ASALT_COOLDOWN = [45, 90]; // segundos entre apariciones
const ASALT_DEADLINE = 5; // segundos para empezar a alumbrarlo
const ASALT_LIGHT_NEEDED = 3; // segundos seguidos de luz para echarlo
const ASALT_DISTANCE = [2, 4]; // casillas adelante (el hueco desde el que sale)
const ASALT_HEIGHT = 0.8; // alto de la cara, en casillas
const ASALT_POP = 0.45; // duración del screamer al aparecer
const ASALTADOR_TYPE = { id: 'asaltador', scare: null };

let asaltSheet = null;
(function loadAsaltSheet() {
  const img = new Image();
  img.addEventListener('load', () => (asaltSheet = img));
  img.addEventListener('error', () => console.warn(`No se pudo cargar ${ASALT_SHEET.src}`));
  img.src = ASALT_SHEET.src;
})();
const asaltCanvas = document.createElement('canvas');
asaltCanvas.width = ASALT_SHEET.frameWidth;
asaltCanvas.height = ASALT_SHEET.frameHeight;
const asaltCtx = asaltCanvas.getContext('2d');

let asalt = null;
let nextAsaltAt = performance.now() + randomBetween(ASALT_COOLDOWN) * 1000;

function asaltFrameCanvas(frame) {
  const sx = (frame % ASALT_SHEET.columns) * ASALT_SHEET.frameWidth;
  const sy = Math.floor(frame / ASALT_SHEET.columns) * ASALT_SHEET.frameHeight;
  asaltCtx.clearRect(0, 0, asaltCanvas.width, asaltCanvas.height);
  asaltCtx.drawImage(asaltSheet, sx, sy, ASALT_SHEET.frameWidth, ASALT_SHEET.frameHeight, 0, 0, asaltCanvas.width, asaltCanvas.height);
  return asaltCanvas;
}

function asaltFrame() {
  return Math.floor(performance.now() / ASALT_SHEET.frameMs) % ASALT_SHEET.frames;
}

function spawnAsaltador() {
  if (!asaltSheet || asalt || runner || player.hide) return false;
  const px = Math.floor(player.x);
  const options = [];
  for (let cx = px + ASALT_DISTANCE[0]; cx <= px + ASALT_DISTANCE[1]; cx += 1) {
    if (!isNicheColumn(cx)) continue;
    if (entity && entity.cellX === cx) continue;
    for (const row of [CORRIDOR_Y - 1, CORRIDOR_Y + 1]) if (tileAt(cx, row) !== '#') options.push({ cx, row });
  }
  if (options.length === 0) return false;
  const o = options[Math.floor(Math.random() * options.length)];
  asalt = { cellX: o.cx, row: o.row, t: 0, lit: 0, phase: 'acecha', leave: 0, audio: null };
  playAsaltPop();
  startAsaltAudio();
  return true;
}

function stopAsaltador() {
  stopAsaltAudio();
  asalt = null;
}

function asaltIsLit() {
  if (!asalt || !flashlight.on) return false;
  if (player.lookTarget !== 0 || Math.abs(player.lookOffset) > 0.5) return false; // hay que mirarlo de frente
  return asalt.cellX + 0.5 > player.x;
}

function updateAsaltador(dt) {
  const now = performance.now();
  if (!asalt) {
    if (player.step < ASALT_MIN_STEPS || now < nextAsaltAt || entitySpawnBlocked() || gameOver) return;
    if (!spawnAsaltador()) {
      nextAsaltAt = now + 1500; // no había hueco: probar en un rato
      return;
    }
    nextAsaltAt = now + randomBetween(ASALT_COOLDOWN) * spawnWaitFactor() * 1000;
    return;
  }
  const a = asalt;
  a.t += dt;
  if (a.phase === 'se_va') {
    a.leave += dt;
    if (a.leave >= 0.6) stopAsaltador();
    return;
  }
  // No se lo puede dejar atrás: se queda en un hueco de adelante
  if (a.cellX + 0.5 < player.x + 1.2) a.cellX = Math.floor(player.x) + 2;
  if (asaltIsLit()) {
    a.caught = true; // lo alumbraste antes de los 5 s: ya no te puede matar
    a.lit += dt;
    if (a.lit >= ASALT_LIGHT_NEEDED) {
      a.phase = 'se_va';
      a.leave = 0;
      stopAsaltAudio();
      playBanishSound();
      return;
    }
  } else {
    // Sin luz: si ya lo habías alumbrado a tiempo no pasa nada (la cuenta queda en pausa)
    if (!a.caught && a.t >= ASALT_DEADLINE) {
      killPlayer({ img: asaltSheet, type: ASALTADOR_TYPE });
      return;
    }
  }
  updateAsaltAudio();
}

// Asomado desde el borde del hueco, al costado del pasillo
function drawAsaltador() {
  const a = asalt;
  if (!a || !asaltSheet || zBuffer.length === 0) return;
  const edge = a.row < CORRIDOR_Y ? CORRIDOR_Y + 0.12 : CORRIDOR_Y + 0.88;
  const p = projectPoint(a.cellX + 0.5, edge);
  if (p.forward < 0.3) return;
  const unit = getWallScale() / p.forward;
  const sink = a.phase === 'se_va' ? Math.min(1, a.leave / 0.6) : 0; // al irse se hunde de a tiras
  const h = ASALT_HEIGHT * unit;
  const w = h * (asaltCanvas.width / asaltCanvas.height);
  const shake = a.phase === 'acecha' ? (Math.random() - 0.5) * unit * 0.015 * (1 + a.t) : 0;
  const top = HEIGHT / 2 + player.bob - h * 0.55 + shake;
  const left = p.screenX - w / 2 + shake;
  const img = asaltFrameCanvas(asaltFrame());
  const rayCount = zBuffer.length;
  const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
  const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
  const colW = WIDTH / rayCount + 0.5 / DPR;
  ctx.save();
  for (let i = first; i <= last; i += 1) {
    if (zBuffer[i] < p.forward - 0.5) continue;
    const x = (i / rayCount) * WIDTH;
    const u = (x - left) / w;
    if (u < 0 || u >= 1) continue;
    if (sink > 0 && hash(Math.floor(u * 24), 61) < sink) continue; // se deshace de a tiras
    ctx.drawImage(img, Math.floor(u * img.width), 0, 1, img.height, x, top, colW, h);
  }
  ctx.restore();
}

// Screamer al aparecer + aviso mientras corre el tiempo
function drawAsaltadorOverlay() {
  const a = asalt;
  if (!a || !asaltSheet) return;
  if (a.t < ASALT_POP && a.phase === 'acecha') {
    const k = a.t / ASALT_POP;
    const h = HEIGHT * (0.9 + k * 0.25);
    const w = h * (asaltCanvas.width / asaltCanvas.height);
    const sx = (Math.random() - 0.5) * 18;
    const sy = (Math.random() - 0.5) * 12;
    ctx.save();
    ctx.drawImage(asaltFrameCanvas(asaltFrame()), WIDTH / 2 - w / 2 + sx, HEIGHT / 2 - h / 2 + sy, w, h);
    ctx.restore();
    return;
  }
  if (a.phase !== 'acecha') return;
  // Bordes rojos que laten más rápido a medida que se acaba el tiempo
  const left = Math.max(0, ASALT_DEADLINE - a.t);
  const pulse = 0.5 + 0.5 * Math.sin(a.t * (6 + (ASALT_DEADLINE - left) * 3));
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.3, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.8);
  v.addColorStop(0, 'rgba(120,0,0,0)');
  v.addColorStop(1, `rgba(120,0,0,${a.caught ? 0.15 : 0.25 + pulse * 0.3})`);
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  ctx.textAlign = 'center';
  ctx.font = `bold 20px ${UI_FONT}`;
  if (a.caught) {
    ctx.fillStyle = 'rgba(240,230,200,0.9)';
    ctx.fillText(`照らし続けろ… ${Math.ceil(ASALT_LIGHT_NEEDED - a.lit)}`, WIDTH / 2, HEIGHT - 60);
  } else {
    ctx.fillStyle = `rgba(200,20,20,${0.6 + pulse * 0.4})`;
    ctx.fillText('照らせ！', WIDTH / 2, HEIGHT - 60);
  }
  ctx.textAlign = 'left';
}

// ── Sonidos del Asaltador ──
// Golpe al aparecer: chillido corto distorsionado + golpe
function playAsaltPop() {
  const ac = getAudioCtx();
  if (!ac || !noiseBuffer) return;
  const t = ac.currentTime + 0.01;
  const lim = makeLimiter(ac);
  const out = makeGain(ac, 0.55);
  out.connect(lim);
  screamVoice(ac, out, {
    start: t,
    duration: 0.4,
    pitch: [[0, 380], [0.06, 760], [0.4, 600]],
    vowels: [[0, 'a'], [0.4, 'e']],
    volume: 0.6,
    attack: 0.005,
    jitter: 0.12,
    roughRate: 90,
    roughDepth: 0.8,
    breath: 0.35,
  });
  const n = makeNoise(ac);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0.5, t);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.3);
  n.connect(makeFilter(ac, 'lowpass', 900, 0.7)).connect(g).connect(lim);
  n.start(t);
  n.stop(t + 0.35);
}

// Mientras espera: un tono que sube y una risa ronca entrecortada
function startAsaltAudio() {
  const ac = getAudioCtx();
  if (!ac || !noiseBuffer || !asalt) return;
  const t = ac.currentTime;
  const out = makeGain(ac, 0);
  out.connect(makeLimiter(ac));
  out.gain.linearRampToValueAtTime(0.5, t + 0.6);
  const tone = makeOsc(ac, 'sawtooth', 70);
  tone.frequency.linearRampToValueAtTime(210, t + ASALT_DEADLINE);
  tone.connect(makeFilter(ac, 'lowpass', 500, 4)).connect(makeGain(ac, 0.12)).connect(out);
  const rasp = makeNoise(ac);
  const rg = makeGain(ac, 0);
  rasp.connect(makeFilter(ac, 'bandpass', 700, 2)).connect(rg).connect(out);
  for (let s = 0.5; s < ASALT_DEADLINE + 3; s += 0.11 + Math.random() * 0.12) {
    rg.gain.setValueAtTime(0, t + s);
    rg.gain.linearRampToValueAtTime(0.12, t + s + 0.02);
    rg.gain.linearRampToValueAtTime(0, t + s + 0.08);
  }
  tone.start(t);
  rasp.start(t);
  asalt.audio = { out, nodes: [tone, rasp] };
}

function updateAsaltAudio() {
  const a = asalt;
  if (!a || !a.audio) return;
  const ac = getAudioCtx();
  a.audio.out.gain.setTargetAtTime(a.caught ? 0.25 : 0.5, ac.currentTime, 0.1);
}

function stopAsaltAudio() {
  const au = asalt && asalt.audio;
  if (!au) return;
  const t = getAudioCtx().currentTime;
  au.out.gain.cancelScheduledValues(t);
  au.out.gain.setValueAtTime(au.out.gain.value, t);
  au.out.gain.linearRampToValueAtTime(0, t + 0.08);
  au.nodes.forEach((n) => n.stop(t + 0.1));
  asalt.audio = null;
}

// Susto al matarte: la cara encima, temblando, con un grito de mujer desgarrado
ASALTADOR_TYPE.scare = {
  duration: 2.2,
  sound(ac) {
    const t = ac.currentTime + 0.01;
    const lim = makeLimiter(ac);
    const out = makeGain(ac, 0.8);
    out.connect(lim);
    screamVoice(ac, out, {
      start: t,
      duration: 1.9,
      pitch: [[0, 700], [0.1, 1150], [0.9, 980], [1.9, 620]],
      vowels: [[0, 'a'], [0.8, 'e'], [1.9, 'i']],
      volume: 0.9,
      attack: 0.005,
      jitter: 0.1,
      vibratoRate: 13,
      vibratoCents: 90,
      roughRate: 80,
      roughDepth: 0.7,
      breath: 0.3,
      formantShift: FEMALE,
    });
    const n = makeNoise(ac);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0.4, t);
    g.gain.linearRampToValueAtTime(0, t + 2);
    n.connect(makeFilter(ac, 'highpass', 900, 0.7)).connect(g).connect(lim);
    n.start(t);
    n.stop(t + 2.05);
  },
  draw(t, img) {
    if (!img) return;
    const h = HEIGHT * (1.15 + t * 0.12);
    const w = h * (ASALT_SHEET.frameWidth / ASALT_SHEET.frameHeight);
    const sx = (Math.random() - 0.5) * 30;
    const sy = (Math.random() - 0.5) * 20;
    const frame = Math.floor(t * 12) % ASALT_SHEET.frames;
    ctx.drawImage(asaltFrameCanvas(frame), WIDTH / 2 - w / 2 + sx, HEIGHT / 2 - h / 2 + sy, w, h);
    if (Math.random() < 0.2) {
      ctx.fillStyle = 'rgba(120,0,0,0.35)';
      ctx.fillRect(0, 0, WIDTH, HEIGHT);
    }
  },
};

// ─────────────────────────────────────────────────────────────
// LLAVE DE LA PUERTA DEL PASO 1000
// Aparece en un hueco desde el paso 500, solo se ve con la linterna prendida
// y, si la dejás pasar, reaparece más adelante (siempre antes de la puerta).
// Con la llave: la puerta se abre. Sin la llave: todo se pone tenso, mirás
// para atrás y el Corredor viene a buscarte.
// ─────────────────────────────────────────────────────────────
const KEY_START_STEP = 500;

function createKeySprite() {
  const c = document.createElement('canvas');
  c.width = 256;
  c.height = 112;
  const g = c.getContext('2d');
  // sombra
  g.fillStyle = 'rgba(0,0,0,0.35)';
  g.beginPath();
  g.ellipse(128, 96, 100, 9, 0, 0, Math.PI * 2);
  g.fill();
  const brass = g.createLinearGradient(0, 30, 0, 90);
  brass.addColorStop(0, '#e3c56b');
  brass.addColorStop(0.5, '#a7802f');
  brass.addColorStop(1, '#5e4215');
  g.fillStyle = brass;
  g.strokeStyle = '#3a2808';
  g.lineWidth = 3;
  // aro
  g.beginPath();
  g.arc(62, 58, 30, 0, Math.PI * 2);
  g.arc(62, 58, 15, 0, Math.PI * 2, true);
  g.fill('evenodd');
  g.stroke();
  // caña
  g.fillRect(90, 51, 120, 14);
  g.strokeRect(90, 51, 120, 14);
  // dientes
  g.fillRect(170, 65, 12, 22);
  g.strokeRect(170, 65, 12, 22);
  g.fillRect(192, 65, 16, 30);
  g.strokeRect(192, 65, 16, 30);
  // brillo y óxido
  g.fillStyle = 'rgba(255,245,200,0.5)';
  g.fillRect(94, 53, 110, 3);
  g.fillStyle = 'rgba(70,40,10,0.45)';
  for (let i = 0; i < 18; i += 1) g.fillRect(40 + Math.random() * 170, 40 + Math.random() * 40, 3, 3);
  return c;
}

ITEM_TYPES.llave = {
  name: '鍵',
  article: '',
  sprite: createKeySprite(),
  worldWidth: 0.42,
  minColumn: stepToColumn(KEY_START_STEP),
  maxColumn: stepToColumn(KEY_START_STEP) + 60,
  respawnAhead: [18, 40], // si la dejás pasar, vuelve a aparecer más adelante
  maxSpawnColumn: DOOR_COL - 4, // nunca después de la puerta
  needsLight: true, // en la oscuridad: hay que mirar los huecos con la linterna
  hint: '1000歩目の扉を開ける',
};

// ── Final sin llave ──
let doorDoom = null;

function startDoorDoom() {
  if (doorDoom) return;
  doorDoom = { t: 0, phase: 'tension', heard: false, audio: null };
  heldLookKeys.length = 0;
  player.move = null;
  toast = { text: '開かない。鍵を持っていない。', until: performance.now() + 2800 };
  startDoomAudio();
}

function updateDoorDoom(dt) {
  const d = doorDoom;
  if (!d) {
    // Si te quedás parado frente a la puerta sin llave, igual empieza
    if (atShopDoor() && !inventory.includes('llave')) {
      doorWait += dt;
      if (doorWait > 4) startDoorDoom();
    } else doorWait = 0;
    return;
  }
  d.t += dt;
  player.move = null;
  if (d.phase === 'tension') {
    heldLookKeys.length = 0;
    if (!d.heard && d.t > 2.2) {
      d.heard = true;
      playRunnerStep(14); // algo atrás tuyo
    }
    if (d.t >= 3.4) {
      d.phase = 'mira';
      d.t = 0;
      runner = { x: player.x - 16, passed: false, nextStep: 0, stepIndex: 0 };
      startRunnerAudio();
    }
    return;
  }
  // El jugador gira y mira para atrás: el Corredor aparece al fondo y se acerca
  heldLookKeys.length = 0;
  heldLookKeys.push('KeyS');
  const r = runner;
  if (!r) return;
  const speed = d.t < 1.8 ? 1.3 : 1.3 + (d.t - 1.8) * 7;
  r.x += speed * dt;
  const dist = Math.abs(player.x - r.x);
  const now = performance.now();
  if (now >= r.nextStep) {
    playRunnerStep(dist);
    r.stepIndex += 1;
    r.nextStep = now + (d.t < 1.8 ? 420 : 240);
  }
  updateRunnerAudio(dist);
  if (r.x >= player.x - 0.7) {
    stopDoomAudio();
    doorDoom = null;
    killPlayer({ img: runnerSheet, type: RUNNER_TYPE, unblockable: true }); // (el escudo no salva acá)
  }
}
let doorWait = 0;

function drawDoorDoom() {
  const d = doorDoom;
  if (!d) return;
  const k = d.phase === 'tension' ? Math.min(1, d.t / 3.4) : 1;
  // la luz falla
  if (Math.random() < 0.08 + k * 0.12) {
    ctx.fillStyle = `rgba(0,0,0,${0.5 + Math.random() * 0.4})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.2, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.8);
  v.addColorStop(0, 'rgba(110,0,0,0)');
  v.addColorStop(1, `rgba(110,0,0,${0.3 + k * 0.4})`);
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  drawHalluStatic(0.08 + k * 0.12);
  if (d.phase === 'tension' && d.t > 1.2) {
    ctx.textAlign = 'center';
    ctx.font = `bold ${Math.round(HEIGHT * 0.07)}px ${UI_FONT}`;
    ctx.fillStyle = `rgba(190,15,15,${Math.random() < 0.15 ? 0.3 : 0.9})`;
    ctx.fillText('鍵なしで来るべきではなかった', WIDTH / 2 + (Math.random() - 0.5) * 6, HEIGHT * 0.3);
    ctx.textAlign = 'left';
  }
}

// Zumbido que sube + latidos cada vez más rápidos
function startDoomAudio() {
  const ac = getAudioCtx();
  if (!ac || !doorDoom) return;
  const t = ac.currentTime;
  const out = makeGain(ac, 0);
  out.connect(makeLimiter(ac));
  out.gain.linearRampToValueAtTime(0.8, t + 2);
  const nodes = [];
  [[41, 0.12], [43.5, 0.12], [87, 0.04]].forEach(([f, v]) => {
    const o = makeOsc(ac, 'sawtooth', f);
    o.frequency.linearRampToValueAtTime(f * 1.6, t + 8);
    o.connect(makeFilter(ac, 'lowpass', 260, 2)).connect(makeGain(ac, v)).connect(out);
    o.start(t);
    nodes.push(o);
  });
  // latidos
  let at = t + 0.3;
  let gap = 0.9;
  while (at < t + 9) {
    [0, 0.16].forEach((off, i) => {
      const o = makeOsc(ac, 'sine', 55);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0, at + off);
      g.gain.linearRampToValueAtTime(i ? 0.35 : 0.5, at + off + 0.01);
      g.gain.exponentialRampToValueAtTime(0.001, at + off + 0.22);
      o.connect(g).connect(out);
      o.start(at + off);
      o.stop(at + off + 0.25);
      nodes.push(o);
    });
    at += gap;
    gap = Math.max(0.34, gap * 0.88);
  }
  doorDoom.audio = { out, nodes };
}

function stopDoomAudio() {
  const a = doorDoom && doorDoom.audio;
  if (!a) return;
  const t = getAudioCtx().currentTime;
  a.out.gain.cancelScheduledValues(t);
  a.out.gain.setValueAtTime(a.out.gain.value, t);
  a.out.gain.linearRampToValueAtTime(0, t + 0.1);
  a.nodes.forEach((n) => {
    try {
      n.stop(t + 0.12);
    } catch (e) {}
  });
  doorDoom.audio = null;
}

// ─────────────────────────────────────────────────────────────
// ARTÍCULOS DE LA TIENDA: imágenes (como antes), apoyadas sobre los cajones 3D
// ─────────────────────────────────────────────────────────────
function drawShopItemSprites() {
  if (gameMode !== 'tienda' || shopRoom !== 'tienda' || zBuffer.length === 0) return;
  const rayCount = zBuffer.length;
  const colW = WIDTH / rayCount + 0.5 / DPR;
  const scale = getWallScale();
  const horizon = HEIGHT / 2 + player.bob;
  const list = displayObjects
    .filter((o) => !inventory.includes(o.type))
    .map((o) => ({ o, p: projectPoint(o.x, o.y) }))
    .filter((v) => v.p.forward > 0.2)
    .sort((a, b) => b.p.forward - a.p.forward);
  for (const { o, p } of list) {
    const sprite = ITEM_TYPES[o.type].sprite;
    const unit = scale / p.forward;
    const w = 0.42 * unit;
    const h = w * (sprite.height / sprite.width);
    const bottom = horizon - (0.29 - 0.5) * unit; // arriba del cajón
    const top = bottom - h;
    const left = p.screenX - w / 2;
    const midRow = rtDepth ? Math.min(rtCanvas.height - 1, Math.max(0, Math.floor(((top + h * 0.5) / HEIGHT) * rtCanvas.height))) : 0;
    const first = Math.max(0, Math.floor((left / WIDTH) * rayCount));
    const last = Math.min(rayCount - 1, Math.ceil(((left + w) / WIDTH) * rayCount));
    for (let i = first; i <= last; i += 1) {
      if (zBuffer[i] < p.forward) continue; // pared adelante
      const x = (i / rayCount) * WIDTH;
      if (rtDepth) {
        // algo en 3D adelante (una góndola, el mostrador)
        const rc = Math.min(rtCanvas.width - 1, Math.floor((x / WIDTH) * rtCanvas.width));
        if (rtDepth[midRow * rtCanvas.width + rc] < p.forward - 0.1) continue;
      }
      const u = (x - left) / w;
      if (u < 0 || u >= 1) continue;
      ctx.drawImage(sprite, Math.floor(u * sprite.width), 0, 1, sprite.height, x, top, colW, h);
    }
  }
}

// ─────────────────────────────────────────────────────────────
// ESCUDO
// Aparece en los huecos después de la puerta del paso 1000. Te salva UNA vez
// de cualquier ataque que mate: la entidad queda herida, grita de dolor y se va.
// ─────────────────────────────────────────────────────────────
function createShieldSprite() {
  const c = document.createElement('canvas');
  c.width = 200;
  c.height = 200;
  const g = c.getContext('2d');
  const rnd = seededRand(1999);
  const cx = 100;
  const cy = 100;
  // madera vieja en tablas
  g.save();
  g.beginPath();
  g.arc(cx, cy, 86, 0, Math.PI * 2);
  g.clip();
  for (let i = 0; i < 6; i += 1) {
    const tone = 92 + rnd() * 34;
    g.fillStyle = `rgb(${tone + 30},${tone},${tone * 0.6})`;
    g.fillRect(14 + i * 29, 10, 29, 180);
    g.fillStyle = 'rgba(40,24,12,0.7)';
    g.fillRect(14 + i * 29, 10, 2, 180);
  }
  // vetas y golpes
  g.strokeStyle = 'rgba(50,30,14,0.35)';
  g.lineWidth = 1;
  for (let i = 0; i < 30; i += 1) shakyLine(g, rnd, 14 + rnd() * 170, 10 + rnd() * 160, 14 + rnd() * 170, 30 + rnd() * 160, 3);
  // 守 pintado a mano, rojo y gastado
  g.fillStyle = 'rgba(150,20,16,0.88)';
  g.font = 'bold 92px "MS Gothic", "Yu Gothic", serif';
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText('守', cx + 2, cy + 6);
  g.fillStyle = 'rgba(120,80,40,0.5)';
  for (let i = 0; i < 40; i += 1) g.fillRect(40 + rnd() * 120, 40 + rnd() * 120, 3 + rnd() * 5, 2); // pintura saltada
  g.restore();
  // aro de hierro con remaches
  g.strokeStyle = '#4a4a4e';
  g.lineWidth = 12;
  g.beginPath();
  g.arc(cx, cy, 86, 0, Math.PI * 2);
  g.stroke();
  g.strokeStyle = 'rgba(200,200,205,0.35)';
  g.lineWidth = 2;
  g.beginPath();
  g.arc(cx, cy, 89, Math.PI * 1.1, Math.PI * 1.6);
  g.stroke();
  for (let i = 0; i < 12; i += 1) {
    const a = (i / 12) * Math.PI * 2;
    g.fillStyle = '#2c2c30';
    g.beginPath();
    g.arc(cx + Math.cos(a) * 86, cy + Math.sin(a) * 86, 4, 0, Math.PI * 2);
    g.fill();
    g.fillStyle = 'rgba(230,230,230,0.5)';
    g.fillRect(cx + Math.cos(a) * 86 - 1.5, cy + Math.sin(a) * 86 - 2, 2, 2);
  }
  // óxido
  g.fillStyle = 'rgba(140,70,30,0.5)';
  for (let i = 0; i < 16; i += 1) {
    const a = rnd() * Math.PI * 2;
    g.beginPath();
    g.arc(cx + Math.cos(a) * 86, cy + Math.sin(a) * 86, 3 + rnd() * 4, 0, Math.PI * 2);
    g.fill();
  }
  return c;
}

ITEM_TYPES.escudo = {
  name: '盾',
  article: '',
  sprite: createShieldSprite(),
  worldWidth: 0.45,
  minColumn: DOOR_COL + 4, // recién del otro lado de la puerta (después del paso 1000)
  maxColumn: DOOR_COL + 40,
  respawnAhead: [40, 80], // si lo dejás pasar (o lo gastás), vuelve bastante más adelante
  hint: '一度だけ 致命的な攻撃を防ぐ',
};

// Ataque bloqueado: la entidad queda herida y se va
let shieldBlock = null; // { at, id }

function shieldSaves(e) {
  if (!inventory.includes('escudo') || doorDoom || e.unblockable) return false; // (el final sin llave no se salva)
  inventory.splice(inventory.indexOf('escudo'), 1);
  shieldBlock = { at: performance.now(), id: e.type.id };
  silenceDanger();
  stopTensionAudio(true);
  heldLookKeys.length = 0;
  // que las amenazas tarden en volver
  const now = performance.now();
  nextEntityAt = Math.max(nextEntityAt, now + 15000);
  nextWatcherAt = Math.max(nextWatcherAt, now + 15000);
  nextStalkerAt = Math.max(nextStalkerAt, now + 20000);
  nextRunnerAt = Math.max(nextRunnerAt, now + 40000);
  nextAsaltAt = Math.max(nextAsaltAt, now + 30000);
  toast = { text: '盾が 攻撃を 防いだ…… 盾は 壊れた', until: now + 3200 };
  playShieldImpact();
  playWoundScream(e.type.id);
  return true;
}

// Golpe contra el escudo: madera que se parte y hierro
function playShieldImpact() {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime;
  const out = makeLimiter(ac);
  const n = makeNoise(ac);
  const lp = makeFilter(ac, 'lowpass', 1800);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0.9, t);
  g.gain.exponentialRampToValueAtTime(0.001, t + 0.5);
  n.connect(lp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.55);
  const thud = makeOsc(ac, 'sine', 90);
  thud.frequency.exponentialRampToValueAtTime(40, t + 0.3);
  const tg = makeGain(ac, 0.8);
  tg.gain.exponentialRampToValueAtTime(0.001, t + 0.4);
  thud.connect(tg).connect(out);
  thud.start(t);
  thud.stop(t + 0.45);
  playClicks([1300, 700, 2100, 480, 950], 0.2); // astillas
  [523, 741].forEach((f) => {
    const o = makeOsc(ac, 'triangle', f);
    const og = makeGain(ac, 0.12);
    og.gain.exponentialRampToValueAtTime(0.001, t + 1.2);
    o.connect(og).connect(out);
    o.start(t);
    o.stop(t + 1.3);
  });
}

// Cada entidad grita distinto cuando se lastima
function playWoundScream(id) {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime + 0.12;
  const voice = (start, duration, pitch, vowels, extra = {}) =>
    screamVoice(ac, out, { start: t + start, duration, pitch, vowels, ...extra });
  if (id === 'muneca') {
    // llanto agudo de muñeca rota, que se corta y vuelve
    voice(0, 1.3, [[0, 900], [0.25, 1350], [0.9, 700], [1.3, 420]], [[0, 'i'], [0.5, 'a']], { volume: 0.4, formantShift: FEMALE * 1.15, vibratoRate: 11, vibratoCents: 90, jitter: 0.06 });
    voice(1.45, 1.6, [[0, 1100], [0.4, 600], [1.6, 300]], [[0, 'a'], [0.8, 'u']], { volume: 0.35, formantShift: FEMALE * 1.15, roughDepth: 0.8, vibratoRate: 14 });
  } else if (id === 'sombra') {
    // Boba: gemido grave y gorgoteo que se ahoga
    voice(0, 2.2, [[0, 150], [0.4, 260], [1.4, 120], [2.2, 70]], [[0, 'o'], [0.9, 'u']], { volume: 0.5, roughRate: 30, roughDepth: 0.95, breath: 0.4, jitter: 0.08 });
    voice(0.3, 1.8, [[0, 310], [0.6, 520], [1.8, 200]], [[0, 'a'], [1, 'o']], { volume: 0.25, roughRate: 45, roughDepth: 0.9, breath: 0.3 });
  } else if (id === 'ojo') {
    // Bob: chillido húmedo, como algo que se revienta
    voice(0, 1.5, [[0, 1500], [0.15, 2100], [1.5, 900]], [[0, 'i'], [0.6, 'e']], { volume: 0.32, roughRate: 120, roughDepth: 0.7, jitter: 0.1, breath: 0.3 });
    voice(0.9, 1.6, [[0, 400], [1.6, 180]], [[0, 'u']], { volume: 0.35, roughRate: 25, roughDepth: 1, breath: 0.5 });
  } else if (id === 'corredor') {
    // Corredor: rugido roto que se va alejando
    voice(0, 2.4, [[0, 220], [0.3, 420], [1.2, 300], [2.4, 110]], [[0, 'a'], [1.3, 'o']], { volume: 0.55, roughRate: 55, roughDepth: 1, breath: 0.35, jitter: 0.07 });
    voice(0.15, 2.0, [[0, 330], [0.4, 610], [2, 180]], [[0, 'e'], [1, 'a']], { volume: 0.3, roughRate: 80, roughDepth: 0.8, detuneCents: 35 });
  } else {
    // Asaltador (y cualquier otra): alarido doble y desafinado
    voice(0, 1.9, [[0, 700], [0.2, 1250], [1.9, 380]], [[0, 'a'], [0.7, 'i']], { volume: 0.42, roughRate: 90, roughDepth: 0.85, detuneCents: -40, jitter: 0.09 });
    voice(0.05, 1.8, [[0, 520], [0.25, 980], [1.8, 260]], [[0, 'e'], [0.9, 'a']], { volume: 0.3, roughRate: 60, roughDepth: 0.9, detuneCents: 45 });
  }
}

// Destello del escudo: luz, el escudo que se parte y la pantalla que tiembla
function drawShieldBlock() {
  const b = shieldBlock;
  if (!b) return;
  const t = (performance.now() - b.at) / 1000;
  if (t > 1.6) {
    shieldBlock = null;
    return;
  }
  const k = Math.max(0, 1 - t / 1.6);
  ctx.fillStyle = `rgba(255,250,235,${Math.max(0, 0.75 - t * 2.2)})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.15, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.8);
  v.addColorStop(0, 'rgba(120,0,0,0)');
  v.addColorStop(1, `rgba(120,0,0,${0.55 * k})`);
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  // el escudo se parte en dos mitades que se separan
  const s = ITEM_TYPES.escudo.sprite;
  const size = Math.min(WIDTH, HEIGHT) * 0.42;
  const spread = t * 160;
  const shake = (Math.random() - 0.5) * 14 * k;
  ctx.save();
  ctx.globalAlpha = k;
  ctx.drawImage(s, 0, 0, s.width / 2, s.height, WIDTH / 2 - size / 2 - spread + shake, HEIGHT / 2 - size / 2 + spread * 0.4, size / 2, size);
  ctx.drawImage(s, s.width / 2, 0, s.width / 2, s.height, WIDTH / 2 + spread + shake, HEIGHT / 2 - size / 2 + spread * 0.6, size / 2, size);
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// EL MANIQUÍ EN EL PASILLO (desde el paso 1500)
// Se asoma desde un hueco (cabeza y parte del torso, sin pararse en el medio),
// con un pequeño zoom de cámara al aparecer. Mientras está no se puede avanzar
// y el Corredor no aparece (las demás entidades sí). Te pregunta si necesitás
// ayuda: si decís que sí, te da un escudo; si ya tenés uno, se ríe.
// ─────────────────────────────────────────────────────────────
const CORR_MANNEQUIN_MIN_STEPS = 1500;
const CORR_MANNEQUIN_COOLDOWN = [240, 480]; // después de la primera vez: cada cuánto se tira la suerte (segundos)
const CORR_MANNEQUIN_CHANCE = 0.2; // y aun así, solo 1 de cada 5 veces aparece
let corrMannequinMet = false; // la primera aparición (paso 1500) ya pasó
let corrMannequinLucky = null; // resultado de la última tirada (null = sin tirar)
const CORR_MANNEQUIN_DISTANCE = [2, 2]; // columnas adelante: bien cerca, para reconocerlo
const CORR_MANNEQUIN_SCALE = 1.15; // un poco más grande que el vendedor
const BASE_FOV = Math.PI / 3;
const CORR_ZOOM_TIME = 1.9;

let corrMannequin = null; // { cellX, row, side, phase, t, out, pose, wave, tilt, yaw, obj }
let nextCorrMannequinAt = performance.now() + randomBetween(CORR_MANNEQUIN_COOLDOWN) * 1000;

VENDOR_TALK.pasillo = {
  lines: ['……こんばんは :)', '迷っていますか？', '助けが 必要ですか？'],
  choices: [
    ['はい', 'pasilloSi'],
    ['いいえ', 'pasilloNo'],
  ],
};
VENDOR_TALK.pasilloSi = {
  lines: ['わかりました :)', { text: 'どうぞ。 盾です。', give: 'escudo' }, '一度だけ あなたを 守ってくれます。', 'では…… 幸運を :)'],
};
VENDOR_TALK.pasilloNo = { lines: ['そうですか。', { text: '幸運を 祈ります :)', jerk: 0.35 }] };
VENDOR_TALK.pasilloYa = {
  lines: [{ text: 'ふふ…… ふふふ :)', laugh: true }, 'もう 盾を 持っていますね。', '……では、 もう一度。 幸運を :)'],
};

function corrMannequinFree(cx) {
  if (!isNicheColumn(cx)) return false;
  if (items.some((it) => !it.picked && it.cellX === cx)) return false;
  if (entity && entity.cellX === cx) return false;
  if (watcher && watcher.cellX === cx) return false;
  if (asalt && asalt.cellX === cx) return false;
  return true;
}

function spawnCorrMannequin(maxAhead = CORR_MANNEQUIN_DISTANCE[1]) {
  if (corrMannequin || runner || doorDoom || gameMode !== 'pasillo' || player.hide) return false;
  const px = Math.floor(player.x);
  for (let cx = px + CORR_MANNEQUIN_DISTANCE[0]; cx <= px + maxAhead; cx += 1) {
    if (!doorPassed && cx >= DOOR_COL - 1) return false;
    if (!corrMannequinFree(cx)) continue;
    const left = tileAt(cx, CORRIDOR_Y - 1) !== '#';
    const right = tileAt(cx, CORRIDOR_Y + 1) !== '#';
    if (!left && !right) continue;
    const useLeft = left && (!right || Math.random() < 0.5);
    corrMannequin = {
      cellX: cx,
      row: useLeft ? CORRIDOR_Y - 1 : CORRIDOR_Y + 1,
      side: useLeft ? -1 : 1,
      phase: 'zoom',
      t: 0,
      out: 0,
      pose: 'manos',
      wave: 0,
      tilt: 0,
      yaw: 0,
      obj: finishObject({ x: cx + 0.14, y: CORRIDOR_Y, turn: 1, scale: CORR_MANNEQUIN_SCALE, parts: [mkEll([0, 0, 0.5], [0.1, 0.1, 0.1], 'skin')] }),
      cam: { x: player.x, y: player.y }, // dónde vuelve la cámara después del travelling
    };
    heldLookKeys.length = 0;
    playPlasticCreak(0.9);
    playShopBell();
    return true;
  }
  return false;
}

// Posición: dentro del hueco, pegado al borde más cercano, y sale un poco al pasillo
function corrMannequinPlace(m) {
  const inside = m.side < 0 ? CORRIDOR_Y - 0.4 : CORRIDOR_Y + 1.4;
  const outY = m.side < 0 ? CORRIDOR_Y + 0.04 : CORRIDOR_Y + 0.96; // apenas en el pasillo: no en el medio
  m.obj.x = m.cellX + 0.14;
  m.obj.y = inside + (outY - inside) * m.out;
}

// Piezas del modelo: el mismo maniquí del vendedor, sin mostrador, inclinado hacia el pasillo
function buildCorrMannequinParts(m) {
  const saved = { ...vendorState };
  vendorState.pose = m.pose;
  vendorState.wave = m.wave;
  vendorState.tilt = m.tilt;
  vendorState.yaw = m.yaw;
  const parts = buildVendorParts().slice(0, 18); // sin el mostrador
  Object.assign(vendorState, saved);
  // inclinación hacia el pasillo (en el modelo, el pasillo queda hacia +x o -x)
  const L = -m.side * 0.3 * m.out;
  const cl = Math.cos(L);
  const sl = Math.sin(L);
  const lean = (p) => [p[0] * cl + p[2] * sl, p[1], -p[0] * sl + p[2] * cl];
  parts.forEach((p) => {
    if (p.kind === 'e') p.c = lean(p.c);
    else if (p.kind === 'c') {
      p.a = lean(p.a);
      p.b = lean(p.b);
      p.c = lean(p.c);
    }
    if (p.hc) {
      p.hc = lean(p.hc);
      p.tilt = (p.tilt || 0) + L;
    }
  });
  return [mkGroup(parts)];
}


function updateCorrMannequin(dt) {
  const now = performance.now();
  if (!corrMannequin) {
    if (gameMode !== 'pasillo' || player.step < CORR_MANNEQUIN_MIN_STEPS || player.move || calmZone()) return;
    if (!corrMannequinMet) {
      // la primera vez es segura: apenas llegás al paso 1500 (en el primer hueco que quede a 2 casillas)
      if (spawnCorrMannequin()) corrMannequinMet = true;
      return;
    }
    if (now < nextCorrMannequinAt) return;
    // después, muy de vez en cuando
    if (corrMannequinLucky === null) corrMannequinLucky = Math.random() < CORR_MANNEQUIN_CHANCE;
    if (!corrMannequinLucky) {
      corrMannequinLucky = null;
      nextCorrMannequinAt = now + randomBetween(CORR_MANNEQUIN_COOLDOWN) * 1000;
      return;
    }
    if (spawnCorrMannequin()) corrMannequinLucky = null;
    else nextCorrMannequinAt = now + 3000; // le tocó, pero falta un hueco cerca: espera uno
    return;
  }
  const m = corrMannequin;
  m.t += dt;
  // la cabeza te sigue
  updateShopSXY();
  const toCamModel = Math.atan2(m.obj.y - player.y, m.obj.x - player.x) + (Math.PI / 2 - Math.PI) + Math.PI;
  let target = Math.atan2(Math.sin(toCamModel - Math.PI / 2), Math.cos(toCamModel - Math.PI / 2));
  target = Math.max(-1.35, Math.min(1.35, target));
  m.yaw += (target - m.yaw) * Math.min(1, dt * 2);
  const tiltTarget = dialogue ? dialogue.tilt : m.side * 0.12;
  m.tilt += (tiltTarget - m.tilt) * Math.min(1, dt * 6);

  if (m.phase === 'zoom') {
    // sale del hueco mientras la cámara se acerca, y después vuelve a su lugar
    const k0 = Math.min(1, m.t / 1.0);
    m.out = k0 * k0 * (3 - 2 * k0);
    corrMannequinPlace(m);
    const t = m.t;
    const zk = t < 0.6 ? smoothStep(t / 0.6) : t < 1.3 ? 1 : 1 - smoothStep(Math.min(1, (t - 1.3) / 0.6));
    // travelling: avanza por el pasillo hasta quedar frente al hueco, corrido hacia ese lado
    const tx = Math.max(m.cam.x, m.obj.x - 0.85);
    const ty = CORRIDOR_Y + 0.5 + (m.side < 0 ? -0.2 : 0.2);
    player.x = m.cam.x + (tx - m.cam.x) * zk;
    player.y = m.cam.y + (ty - m.cam.y) * zk;
    player.bob = 0;
    let dir = Math.atan2(m.obj.y - player.y, m.obj.x - player.x) - player.angle;
    dir = Math.atan2(Math.sin(dir), Math.cos(dir));
    player.fov = BASE_FOV;
    player.lookOffset = dir * zk;
    if (m.t >= CORR_ZOOM_TIME) {
      player.x = m.cam.x;
      player.y = m.cam.y;
      player.lookOffset = 0;
      m.phase = 'habla';
      m.t = 0;
      startCorrTalk();
    }
  } else if (m.phase === 'habla') {
    m.out = 1;
    corrMannequinPlace(m);
    if (!dialogue) {
      // se despide saludando y vuelve al hueco
      m.phase = 'adios';
      m.t = 0;
      m.pose = 'manos';
    }
  } else if (m.phase === 'adios') {
    m.wave = m.t < 1.6 ? Math.min(1, m.t / 0.4) : Math.max(0, 1 - (m.t - 1.6) / 0.3);
    if (m.t > 1.9) {
      const p = Math.min(1, (m.t - 1.9) / 0.9);
      m.out = 1 - p * p;
      corrMannequinPlace(m);
      if (p >= 1) {
        corrMannequin = null;
        nextCorrMannequinAt = now + randomBetween(CORR_MANNEQUIN_COOLDOWN) * 1000;
        playPlasticCreak(0.5);
        return;
      }
    }
  }
  m.obj.parts = buildCorrMannequinParts(m);
  objBounds(m.obj);
}

function startCorrTalk() {
  const node = inventory.includes('escudo') ? 'pasilloYa' : 'pasillo';
  dialogue = { node, index: 0, shown: 0, tilt: 0, blip: 0, corridor: true };
  applyDialogueLine();
}

// Risa contenida, con la mano tapando la boca
function playMannequinLaugh() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime + 0.05;
  for (let i = 0; i < 7; i += 1) {
    const at = t + i * (0.13 + Math.random() * 0.04);
    const f = 300 - i * 14 + Math.random() * 20;
    screamVoice(ac, out, {
      start: at,
      duration: 0.09,
      pitch: [[0, f * 1.1], [0.09, f * 0.85]],
      vowels: [[0, i % 2 ? 'u' : 'o']],
      volume: 0.2,
      breath: 0.6,
      roughDepth: 0.3,
      attack: 0.008,
      vibratoCents: 10,
    });
  }
  playPlasticCreak(0.5);
}

// Barras de cine durante el zoom de aparición
function drawCorrMannequinZoom() {
  const m = corrMannequin;
  if (!m || m.phase !== 'zoom') return;
  const t = m.t;
  const k = t < 0.4 ? t / 0.4 : t > CORR_ZOOM_TIME - 0.4 ? Math.max(0, (CORR_ZOOM_TIME - t) / 0.4) : 1;
  const bar = HEIGHT * 0.09 * k;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, WIDTH, bar);
  ctx.fillRect(0, HEIGHT - bar, WIDTH, bar);
}


// ── Parpadeo: si te quedás mirando una pared "help" 15 segundos, pestañeás ──
const HELP_STARE_SECONDS = 15;
let helpStare = 0; // segundos seguidos mirándola de frente
let blink = null; // { t }

function lookingAtHelpWall() {
  if (gameMode !== 'pasillo' || player.move) return false;
  const cx = Math.floor(player.x);
  for (const code of ['KeyA', 'KeyD']) {
    const look = LOOK_KEYS[code];
    if (player.lookTarget !== look.angle || Math.abs(player.lookOffset - look.angle) > 0.2) continue;
    if (tileAt(cx, look.row) === '#' && isHelpWall(cx, look.row)) return true;
  }
  return false;
}

function updateHelpStare(dt) {
  if (blink) {
    blink.t += dt;
    if (blink.t > 0.42) blink = null;
  }
  if (!lookingAtHelpWall()) {
    helpStare = 0;
    return;
  }
  helpStare += dt;
  if (helpStare >= HELP_STARE_SECONDS) {
    helpStare = 0;
    blink = { t: 0 };
  }
}

// Párpados: bajan y suben (rápido al cerrar, más lento al abrir)
function drawBlink() {
  if (!blink) return;
  const t = blink.t;
  const close = t < 0.12 ? t / 0.12 : t < 0.2 ? 1 : Math.max(0, 1 - (t - 0.2) / 0.22);
  const k = close * close * (3 - 2 * close);
  if (k <= 0) return;
  const half = HEIGHT / 2;
  const reach = half * 1.08 * k; // hasta dónde llega cada párpado
  const curve = HEIGHT * 0.12 * (1 - k * 0.6); // el borde del párpado es curvo
  ctx.save();
  ctx.fillStyle = '#050101';
  // de arriba
  ctx.beginPath();
  ctx.moveTo(0, 0);
  ctx.lineTo(WIDTH, 0);
  ctx.lineTo(WIDTH, reach - curve);
  ctx.quadraticCurveTo(WIDTH / 2, reach + curve, 0, reach - curve);
  ctx.closePath();
  ctx.fill();
  // de abajo
  ctx.beginPath();
  ctx.moveTo(0, HEIGHT);
  ctx.lineTo(WIDTH, HEIGHT);
  ctx.lineTo(WIDTH, HEIGHT - reach + curve);
  ctx.quadraticCurveTo(WIDTH / 2, HEIGHT - reach - curve, 0, HEIGHT - reach + curve);
  ctx.closePath();
  ctx.fill();
  // con los ojos cerrados se ve un poco rojo, como la luz a través de la piel
  if (k > 0.85) {
    ctx.fillStyle = `rgba(60,4,4,${(k - 0.85) * 2})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// TEMBLOR (desde el paso 1600)
// En el paso 1600 tiembla SÍ O SÍ. Después, muy de vez en cuando. No mata:
// la imagen se sacude, las luces fallan y se oyen ruidos
// extraños (un rugido grave, metal que cruje, golpes, traqueteo y un lamento
// lejano).
// ─────────────────────────────────────────────────────────────
const QUAKE_STEP = 1600;
const QUAKE_DURATION = 6;
const QUAKE_COOLDOWN = [120, 240]; // segundos entre tiradas (después del primero)
const QUAKE_CHANCE = 0.25; // y solo 1 de cada 4 tiradas tiembla
let quake = null; // { t, dur }
let quakeMet = false;
let nextQuakeAt = 0;

function startQuake() {
  if (quake || gameMode !== 'pasillo') return false;
  quake = { t: 0, dur: QUAKE_DURATION };
  playQuakeSounds(QUAKE_DURATION);
  return true;
}

// Fuerza del temblor en este momento (0 a 1): sube, golpea y se apaga
function quakeLevel() {
  if (!quake) return 0;
  const t = quake.t;
  const d = quake.dur;
  const up = Math.min(1, t / 0.7);
  const down = Math.min(1, Math.max(0, (d - t) / 2.2));
  const surge = 0.75 + 0.25 * Math.sin(t * 2.3) * Math.sin(t * 5.1); // vaivén
  return up * down * surge;
}

function quakeShake() {
  const k = quakeLevel();
  if (k <= 0) return { x: 0, y: 0, yaw: 0, zoom: 1 };
  const t = quake.t;
  const amp = 11 * k;
  return {
    x: (Math.random() - 0.5) * amp + Math.sin(t * 31) * amp * 0.3,
    y: (Math.random() - 0.5) * amp * 0.8 + Math.sin(t * 23) * amp * 0.35,
    yaw: Math.sin(t * 17) * 0.012 * k + (Math.random() - 0.5) * 0.008 * k, // la cámara se ladea apenas
    zoom: 1 + 0.035 * k, // un poco de acercamiento para que no se vean los bordes
  };
}

function updateQuake(dt) {
  const now = performance.now();
  if (!quake) {
    if (gameMode !== 'pasillo' || player.step < QUAKE_STEP || doorDoom) return;
    if (!quakeMet) {
      quakeMet = true; // el del paso 1600: seguro
      nextQuakeAt = now + randomBetween(QUAKE_COOLDOWN) * 1000;
      startQuake();
      return;
    }
    if (now < nextQuakeAt) return;
    nextQuakeAt = now + randomBetween(QUAKE_COOLDOWN) * 1000;
    if (Math.random() < QUAKE_CHANCE) startQuake();
    return;
  }
  quake.t += dt;
  if (quake.t >= quake.dur) quake = null;
}

// Luz que falla y un velo de tierra
function drawQuake() {
  if (!quake) return;
  const k = quakeLevel();
  if (k > 0.2 && Math.random() < 0.07 * k) {
    ctx.fillStyle = `rgba(0,0,0,${0.35 + Math.random() * 0.4})`; // la luz se corta un instante
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  ctx.fillStyle = `rgba(70,60,48,${0.1 * k})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
}

// Ruidos extraños del temblor
function playQuakeSounds(dur) {
  const ac = getAudioCtx();
  if (!ac) return;
  const t = ac.currentTime + 0.05;
  const out = makeLimiter(ac);
  const end = t + dur;

  // 1) rugido grave de la tierra
  const rumble = makeNoise(ac);
  const lp = makeFilter(ac, 'lowpass', 110, 1.5);
  const rg = makeGain(ac, 0);
  rg.gain.setValueAtTime(0, t);
  rg.gain.linearRampToValueAtTime(1.1, t + 0.8);
  rg.gain.setValueAtTime(1.1, end - 2.2);
  rg.gain.linearRampToValueAtTime(0, end);
  rumble.connect(lp).connect(rg).connect(out);
  rumble.start(t);
  rumble.stop(end + 0.1);
  [31, 43].forEach((f) => {
    const o = makeOsc(ac, 'sine', f);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(0.35, t + 1);
    g.gain.linearRampToValueAtTime(0, end);
    const trem = makeOsc(ac, 'sine', 6 + Math.random() * 3);
    const td = makeGain(ac, 0.15);
    trem.connect(td).connect(g.gain);
    o.connect(g).connect(out);
    o.start(t);
    trem.start(t);
    o.stop(end + 0.1);
    trem.stop(end + 0.1);
  });

  // 2) metal que cruje (vigas, caños)
  for (let i = 0; i < 4; i += 1) {
    const at = t + 0.6 + Math.random() * (dur - 2);
    const len = 0.7 + Math.random() * 0.9;
    const o = makeOsc(ac, 'sawtooth', 70 + Math.random() * 60);
    o.frequency.linearRampToValueAtTime(160 + Math.random() * 140, at + len * 0.6);
    o.frequency.linearRampToValueAtTime(90 + Math.random() * 40, at + len);
    const bp = makeFilter(ac, 'bandpass', 600 + Math.random() * 600, 7);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0, at);
    g.gain.linearRampToValueAtTime(0.22, at + 0.1);
    g.gain.linearRampToValueAtTime(0, at + len);
    const flutter = makeOsc(ac, 'square', 18 + Math.random() * 20); // chirrido entrecortado
    const fd = makeGain(ac, 0.12);
    flutter.connect(fd).connect(g.gain);
    o.connect(bp).connect(g).connect(out);
    o.start(at);
    flutter.start(at);
    o.stop(at + len + 0.05);
    flutter.stop(at + len + 0.05);
  }

  // 3) golpes sordos (algo que cae en algún lado)
  for (let i = 0; i < 6; i += 1) {
    const at = t + 0.3 + Math.random() * (dur - 1.2);
    playTone(ac, out, { freq: 70 + Math.random() * 30, endFreq: 32, start: at, duration: 0.45, volume: 0.6 + Math.random() * 0.3, attack: 0.003 });
  }

  // 4) traqueteo (todo vibra)
  for (let k = 0; k < 2; k += 1) {
    const at = t + 0.8 + k * (dur * 0.35);
    for (let i = 0; i < 26; i += 1) {
      const tt = at + i * 0.035 + Math.random() * 0.01;
      const n = makeNoise(ac);
      const bp = makeFilter(ac, 'bandpass', 2200 + Math.random() * 2500, 4);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0.12 + Math.random() * 0.1, tt);
      g.gain.exponentialRampToValueAtTime(0.001, tt + 0.025);
      n.connect(bp).connect(g).connect(out);
      n.start(tt);
      n.stop(tt + 0.03);
    }
  }

  // 5) un lamento lejano y deformado, como si algo enorme gimiera bajo el piso
  const moan = makeFilter(ac, 'lowpass', 420, 1);
  const mg = makeGain(ac, 0.9);
  moan.connect(mg).connect(out);
  screamVoice(ac, moan, {
    start: t + dur * 0.35,
    duration: 2.8,
    pitch: [[0, 85], [1.2, 120], [2.8, 58]],
    vowels: [[0, 'o'], [1.4, 'u']],
    volume: 0.5,
    roughRate: 25,
    roughDepth: 0.9,
    breath: 0.3,
    vibratoRate: 3,
    vibratoCents: 60,
  });

  // 6) al final, un silbido de aire que sube y se corta
  const hiss = makeNoise(ac);
  const hp = makeFilter(ac, 'bandpass', 900, 3);
  hp.frequency.setValueAtTime(900, end - 1.6);
  hp.frequency.linearRampToValueAtTime(3200, end - 0.2);
  const hg = makeGain(ac, 0);
  hg.gain.setValueAtTime(0, end - 1.6);
  hg.gain.linearRampToValueAtTime(0.18, end - 0.25);
  hg.gain.linearRampToValueAtTime(0, end - 0.2);
  hiss.connect(hp).connect(hg).connect(out);
  hiss.start(end - 1.6);
  hiss.stop(end);
}

// ─────────────────────────────────────────────────────────────
// EL CARTEL (desde el paso 1700) — luz roja, luz verde
// De golpe cae un cartel viejo de metal colgado de cadenas, rebota y se
// balancea. Se prende la luz roja: 「動くな」 (no te muevas). Después cambia a
// verde 「進め」 y se va. Por ahora es solo un cartel: si avanzás en rojo no
// te mata, pero reacciona (falla, zumbido fuerte y 「見ていた」).
// ─────────────────────────────────────────────────────────────
const SIGN_MIN_STEPS = 1700;
const SIGN_COOLDOWN = [60, 150]; // segundos entre apariciones
const SIGN_FIRST_DELAY = [8, 30]; // la primera, poco después del paso 1700
const SIGN_RED_TIME = [3.5, 7]; // cuánto dura la luz roja
let sign = null; // { phase, t, red, sway, swayV, caught, sparks, audio }
let nextSignAt = null;

// (el dibujo del cartel está más abajo: hecho a mano)

function startSign() {
  if (sign || gameMode !== 'pasillo' || doorDoom || dialogue) return false;
  sign = {
    phase: 'cae',
    t: 0,
    red: randomBetween(SIGN_RED_TIME),
    sway: 0.18,
    swayV: 0,
    caught: false,
    sparks: [],
    text: '動くな',
  };
  playSignDrop();
  return true;
}

function signLanded() {
  return sign && (sign.phase !== 'cae' || sign.t > 0.42);
}

function updateSign(dt) {
  const now = performance.now();
  if (!sign) {
    if (gameMode !== 'pasillo' || player.step < SIGN_MIN_STEPS) return;
    if (nextSignAt === null) nextSignAt = now + randomBetween(SIGN_FIRST_DELAY) * 1000;
    if (now < nextSignAt || doorDoom || dialogue || corrMannequin) return;
    if (startSign()) nextSignAt = null;
    else nextSignAt = now + 3000;
    return;
  }
  const s = sign;
  s.t += dt;
  // balanceo (péndulo que se va frenando)
  s.swayV += (-s.sway * 38 - s.swayV * 2.2) * dt;
  s.sway += s.swayV * dt;
  // chispas
  s.sparks.forEach((p) => {
    p.x += p.vx * dt;
    p.y += p.vy * dt;
    p.vy += 900 * dt;
    p.life -= dt;
  });
  s.sparks = s.sparks.filter((p) => p.life > 0);

  if (s.phase === 'cae') {
    if (!s.hit && s.t >= 0.42) {
      s.hit = true;
      s.sway = (Math.random() < 0.5 ? -1 : 1) * 0.22;
      spawnSignSparks(26);
    }
    if (s.t >= 1.0) {
      s.phase = 'rojo';
      s.t = 0;
      startSignHum();
      playSignRelay(false);
    }
  } else if (s.phase === 'rojo') {
    if (s.t >= s.red) {
      s.phase = 'verde';
      s.t = 0;
      s.text = '進め';
      stopSignHum();
      playSignRelay(true);
    }
  } else if (s.phase === 'verde') {
    if (s.t >= 1.6) {
      s.phase = 'sube';
      s.t = 0;
      playSignRise();
    }
  } else if (s.phase === 'sube') {
    if (s.t >= 0.6) {
      sign = null;
      nextSignAt = now + randomBetween(SIGN_COOLDOWN) * 1000;
    }
  }
}

// Si avanzás con la luz roja: el cartel se da cuenta
function signCaughtYou() {
  const s = sign;
  if (!s || s.phase !== 'rojo') return;
  if (s.caught && s.t - s.caughtAt < 0.9) return;
  s.caught = true;
  s.caughtAt = s.t;
  s.text = '見ていた';
  s.sway += (Math.random() < 0.5 ? -1 : 1) * 0.12;
  spawnSignSparks(14);
  startSignFreeze(); // sanción: 15 segundos sin moverte y una risa horrible
}

function spawnSignSparks(n) {
  const g = signGeometry();
  for (let i = 0; i < n; i += 1) {
    const fromTop = Math.random() < 0.5;
    sign.sparks.push({
      x: g.cx + (Math.random() - 0.5) * g.w,
      y: fromTop ? g.top + 4 : g.top + g.h * (0.3 + Math.random() * 0.6),
      vx: (Math.random() - 0.5) * 520,
      vy: -120 - Math.random() * 360,
      life: 0.3 + Math.random() * 0.6,
    });
  }
}

// Dónde está el cartel en pantalla
function signGeometry() {
  const s = sign;
  const w = Math.min(WIDTH * 0.32, HEIGHT * 0.36);
  const h = w * (signPlate.height / signPlate.width);
  const restTop = HEIGHT * 0.1;
  let top = restTop;
  if (s.phase === 'cae') {
    // cae de golpe y rebota
    const k = Math.min(1, s.t / 0.42);
    if (s.t < 0.42) top = -h - 40 + (restTop + h + 40) * (k * k);
    else {
      const b = s.t - 0.42;
      top = restTop - Math.abs(Math.sin(b * 11)) * 46 * Math.exp(-b * 6);
    }
  } else if (s.phase === 'sube') {
    const k = s.t / 0.6;
    top = restTop - (restTop + h + 60) * k * k;
  }
  return { cx: WIDTH / 2, top, w, h };
}


// ── Dibujo "a mano": trazos temblorosos ──
function wobblyCirclePath(g, rnd, x, y, r, wob = 0.06) {
  g.beginPath();
  const n = 26;
  const phase = rnd() * 6;
  for (let i = 0; i <= n; i += 1) {
    const a = (i / n) * Math.PI * 2;
    const rr = r * (1 + Math.sin(a * 3 + phase) * wob * 0.6 + (rnd() - 0.5) * wob);
    const px = x + Math.cos(a) * rr;
    const py = y + Math.sin(a) * rr;
    if (i) g.lineTo(px, py);
    else g.moveTo(px, py);
  }
  g.closePath();
}

// Tabla de madera cortada a mano (se dibuja una vez)
const signPlate = (() => {
  const c = document.createElement('canvas');
  c.width = 360;
  c.height = 520;
  const g = c.getContext('2d');
  const rnd = seededRand(1717);
  // contorno desparejo (cortado con serrucho)
  const pts = [];
  const edge = (x0, y0, x1, y1, n) => {
    for (let i = 0; i < n; i += 1) {
      const k = i / n;
      pts.push([x0 + (x1 - x0) * k + (rnd() - 0.5) * 7, y0 + (y1 - y0) * k + (rnd() - 0.5) * 7]);
    }
  };
  edge(18, 16, 344, 22, 9);
  edge(344, 22, 340, 506, 12);
  edge(340, 506, 22, 500, 9);
  edge(22, 500, 18, 16, 12);
  g.beginPath();
  pts.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y)));
  g.closePath();
  g.save();
  g.clip();
  // tablas
  for (let i = 0; i < 4; i += 1) {
    const tone = 0.75 + rnd() * 0.3;
    g.fillStyle = `rgb(${Math.round(138 * tone)},${Math.round(104 * tone)},${Math.round(70 * tone)})`;
    g.fillRect(0, i * 130, 360, 132);
    // vetas
    g.strokeStyle = `rgba(70,45,25,${0.25 + rnd() * 0.2})`;
    for (let k = 0; k < 14; k += 1) {
      g.lineWidth = 0.6 + rnd() * 1.4;
      const y = i * 130 + 6 + rnd() * 120;
      shakyLine(g, rnd, 0, y, 360, y + (rnd() - 0.5) * 14, 3);
    }
    // nudo
    g.fillStyle = 'rgba(60,35,20,0.6)';
    g.beginPath();
    g.ellipse(40 + rnd() * 280, i * 130 + 30 + rnd() * 70, 6 + rnd() * 8, 3 + rnd() * 4, rnd(), 0, Math.PI * 2);
    g.fill();
    // unión entre tablas
    g.fillStyle = 'rgba(30,18,10,0.7)';
    g.fillRect(0, i * 130 - 1, 360, 3);
  }
  // manchas de humedad y pintura vieja
  for (let i = 0; i < 26; i += 1) {
    g.fillStyle = `rgba(${40 + rnd() * 40},${25 + rnd() * 20},${15},${0.08 + rnd() * 0.18})`;
    wobblyCirclePath(g, rnd, rnd() * 360, rnd() * 520, 6 + rnd() * 30, 0.4);
    g.fill();
  }
  // bordes quemados / sucios
  const burn = g.createRadialGradient(180, 260, 140, 180, 260, 330);
  burn.addColorStop(0, 'rgba(0,0,0,0)');
  burn.addColorStop(1, 'rgba(25,12,5,0.7)');
  g.fillStyle = burn;
  g.fillRect(0, 0, 360, 520);
  g.restore();
  // contorno pintado a mano
  g.strokeStyle = 'rgba(20,12,8,0.85)';
  g.lineWidth = 3;
  g.beginPath();
  pts.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y)));
  g.closePath();
  g.stroke();
  // marco pintado con pincel (tembloroso, se sale un poco)
  g.strokeStyle = 'rgba(25,20,18,0.8)';
  g.lineWidth = 7;
  g.lineCap = 'round';
  shakyLine(g, rnd, 36, 36, 324, 40, 4);
  shakyLine(g, rnd, 324, 40, 322, 386, 4);
  shakyLine(g, rnd, 322, 386, 38, 384, 4);
  shakyLine(g, rnd, 38, 384, 36, 36, 4);
  // huecos de las luces: pintados en negro, desparejos
  [[180, 130], [182, 288]].forEach(([x, y]) => {
    g.fillStyle = '#120c0a';
    wobblyCirclePath(g, rnd, x, y, 84, 0.08);
    g.fill();
    g.strokeStyle = 'rgba(200,180,150,0.25)'; // pincelada clara alrededor
    g.lineWidth = 2;
    wobblyCirclePath(g, rnd, x, y, 90, 0.1);
    g.stroke();
  });
  // cartón pegado abajo para el texto, con cinta
  g.save();
  g.translate(180, 446);
  g.rotate(-0.025);
  g.fillStyle = '#c9b48d';
  g.beginPath();
  g.moveTo(-138, -40);
  g.lineTo(140, -44);
  g.lineTo(142, 42);
  g.lineTo(-140, 40);
  g.closePath();
  g.fill();
  g.strokeStyle = 'rgba(90,70,40,0.6)';
  g.lineWidth = 1;
  for (let i = 0; i < 6; i += 1) shakyLine(g, rnd, -130, -30 + i * 14, 130, -32 + i * 14, 1.5); // corrugado
  g.restore();
  const tape = (x, y, a, w = 70) => {
    g.save();
    g.translate(x, y);
    g.rotate(a);
    g.fillStyle = 'rgba(190,190,180,0.72)';
    g.fillRect(-w / 2, -11, w, 22);
    g.fillStyle = 'rgba(255,255,255,0.18)';
    g.fillRect(-w / 2, -11, w, 5);
    g.restore();
  };
  tape(50, 412, -0.6);
  tape(312, 410, 0.55);
  tape(70, 22, 0.15, 90); // donde se ata la soga
  tape(290, 24, -0.1, 90);
  // clavos
  [[30, 60], [332, 64], [34, 470], [330, 476]].forEach(([x, y]) => {
    g.fillStyle = '#2b2622';
    g.beginPath();
    g.arc(x, y, 5, 0, Math.PI * 2);
    g.fill();
    g.fillStyle = 'rgba(120,60,30,0.6)'; // óxido que chorrea
    g.fillRect(x - 1, y + 4, 2, 10 + rnd() * 14);
  });
  return c;
})();

// Texto pintado a pincel: cada letra torcida, con chorreaduras
const signTexts = {};
function paintedText(text, color) {
  const key = text + color;
  if (signTexts[key]) return signTexts[key];
  const c = document.createElement('canvas');
  c.width = 300;
  c.height = 150;
  const g = c.getContext('2d');
  const rnd = seededRand(text.length * 131 + color.length);
  const chars = [...text];
  const size = chars.length > 3 ? 54 : 66;
  const step = Math.min(size * 1.05, 270 / chars.length);
  let x = 150 - (step * (chars.length - 1)) / 2;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  chars.forEach((ch) => {
    g.save();
    g.translate(x + (rnd() - 0.5) * 6, 62 + (rnd() - 0.5) * 8);
    g.rotate((rnd() - 0.5) * 0.25);
    g.scale(1 + (rnd() - 0.5) * 0.15, 1 + (rnd() - 0.5) * 0.2);
    g.font = `bold ${size}px "MS Gothic", "Yu Gothic", "Meiryo", serif`;
    // dos pasadas un poco corridas: pintura despareja
    g.fillStyle = color;
    g.globalAlpha = 0.55;
    g.fillText(ch, 2, 1);
    g.globalAlpha = 0.95;
    g.fillText(ch, 0, 0);
    g.restore();
    // chorreaduras
    for (let i = 0; i < 2; i += 1) {
      if (rnd() < 0.35) continue;
      const dx = x + (rnd() - 0.5) * size * 0.6;
      const len = 10 + rnd() * 40;
      g.strokeStyle = color;
      g.lineWidth = 2 + rnd() * 3;
      g.lineCap = 'round';
      g.beginPath();
      g.moveTo(dx, 80);
      g.lineTo(dx + (rnd() - 0.5) * 2, 80 + len);
      g.stroke();
      g.fillStyle = color;
      g.beginPath();
      g.arc(dx, 80 + len, g.lineWidth * 0.9, 0, Math.PI * 2);
      g.fill();
    }
    x += step;
  });
  // pincel seco: raspones donde no llegó la pintura
  g.globalCompositeOperation = 'destination-out';
  for (let i = 0; i < 90; i += 1) {
    g.fillStyle = `rgba(0,0,0,${0.3 + rnd() * 0.5})`;
    g.fillRect(rnd() * 300, rnd() * 150, 2 + rnd() * 14, 1 + rnd() * 2);
  }
  g.globalCompositeOperation = 'source-over';
  signTexts[key] = c;
  return c;
}

// Luz pintada (forma despareja fija, sin brillos perfectos)
function drawPaintedLamp(x, y, r, color, on, buzz) {
  const rnd = seededRand(color === 'red' ? 31 : 57);
  if (on) {
    // resplandor desparejo, como luz de lamparita a través de pintura
    ctx.save();
    ctx.shadowColor = color === 'red' ? 'rgba(255,40,20,0.9)' : 'rgba(60,255,120,0.8)';
    ctx.shadowBlur = r * 1.4 * buzz;
    ctx.fillStyle = color === 'red' ? `rgba(215,30,20,${buzz})` : `rgba(40,200,80,${buzz})`;
    wobblyCirclePath(ctx, rnd, x, y, r, 0.07);
    ctx.fill();
    ctx.restore();
    // la lamparita detrás: un filamento en zigzag, dibujado a mano
    const lr = seededRand(color === 'red' ? 91 : 93);
    ctx.strokeStyle = color === 'red' ? `rgba(255,200,160,${0.85 * buzz})` : `rgba(210,255,215,${0.85 * buzz})`;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.lineWidth = Math.max(1.5, r * 0.05);
    ctx.beginPath();
    const fx = x - r * 0.3;
    for (let i = 0; i <= 7; i += 1) {
      const px = fx + (i / 7) * r * 0.6 + (lr() - 0.5) * r * 0.04;
      const py = y + (i % 2 ? -1 : 1) * r * 0.12 + (lr() - 0.5) * r * 0.05;
      if (i) ctx.lineTo(px, py);
      else ctx.moveTo(px, py);
    }
    ctx.stroke();
    // los dos alambres que lo sostienen
    ctx.lineWidth = Math.max(1, r * 0.03);
    ctx.beginPath();
    ctx.moveTo(fx, y + r * 0.12);
    ctx.lineTo(fx - r * 0.05, y + r * 0.55);
    ctx.moveTo(fx + r * 0.6, y - r * 0.12);
    ctx.lineTo(fx + r * 0.65, y + r * 0.55);
    ctx.stroke();
  } else {
    ctx.fillStyle = color === 'red' ? '#3a1612' : '#163020';
    wobblyCirclePath(ctx, rnd, x, y, r, 0.07);
    ctx.fill();
    // sombreado rayado a lápiz
    ctx.save();
    wobblyCirclePath(ctx, seededRand(color === 'red' ? 31 : 57), x, y, r, 0.07);
    ctx.clip();
    ctx.strokeStyle = 'rgba(0,0,0,0.45)';
    ctx.lineWidth = 1.2;
    for (let i = -r; i < r; i += r * 0.13) {
      ctx.beginPath();
      ctx.moveTo(x + i, y - r);
      ctx.lineTo(x + i + r * 0.6, y + r);
      ctx.stroke();
    }
    ctx.restore();
  }
  // contorno de fibrón, que no cierra del todo
  ctx.strokeStyle = 'rgba(15,10,8,0.9)';
  ctx.lineWidth = Math.max(2, r * 0.07);
  ctx.beginPath();
  const n = 22;
  for (let i = 0; i <= n - 1; i += 1) {
    const a = (i / n) * Math.PI * 2 + 0.3;
    const rr = r * (1.02 + (rnd() - 0.5) * 0.08);
    if (i) ctx.lineTo(x + Math.cos(a) * rr, y + Math.sin(a) * rr);
    else ctx.moveTo(x + Math.cos(a) * rr, y + Math.sin(a) * rr);
  }
  ctx.stroke();
}

// Soga (dos hilos retorcidos)
function drawRope(x0, y0, x1, y1) {
  const len = Math.hypot(x1 - x0, y1 - y0);
  const nx = (x1 - x0) / len;
  const ny = (y1 - y0) / len;
  ctx.strokeStyle = '#6b5638';
  ctx.lineWidth = 4;
  ctx.beginPath();
  ctx.moveTo(x0, y0);
  ctx.lineTo(x1, y1);
  ctx.stroke();
  ctx.strokeStyle = 'rgba(40,30,18,0.8)';
  ctx.lineWidth = 1.2;
  for (let d = 0; d < len; d += 6) {
    const px = x0 + nx * d;
    const py = y0 + ny * d;
    ctx.beginPath();
    ctx.moveTo(px - 2, py - 1);
    ctx.lineTo(px + 2, py + 3);
    ctx.stroke();
  }
}

function drawSign() {
  const s = sign;
  if (!s) return;
  const g = signGeometry();
  const shakeK = s.phase === 'cae' && s.t > 0.42 ? Math.exp(-(s.t - 0.42) * 7) : s.caught && s.t - s.caughtAt < 0.5 ? 0.5 : 0;
  if (shakeK > 0.02) {
    ctx.fillStyle = `rgba(255,235,210,${0.3 * shakeK})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  const lit = s.phase === 'rojo' ? 'red' : s.phase === 'verde' ? 'green' : null;
  const buzz = lit && Math.random() < 0.08 ? 0.35 + Math.random() * 0.3 : 1; // la lamparita falla
  if (lit === 'red') {
    const pulse = 0.5 + 0.5 * Math.sin(s.t * 4.5);
    const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.2, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.85);
    v.addColorStop(0, 'rgba(140,0,0,0)');
    v.addColorStop(1, `rgba(140,0,0,${(0.28 + 0.14 * pulse + (s.caught ? 0.2 : 0)) * buzz})`);
    ctx.fillStyle = v;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  } else if (lit === 'green') {
    ctx.fillStyle = `rgba(0,70,25,${0.12 * buzz})`;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }
  const jx = (Math.random() - 0.5) * 18 * shakeK;
  const jy = (Math.random() - 0.5) * 12 * shakeK;
  ctx.save();
  ctx.translate(g.cx + jx, jy);
  ctx.rotate(s.sway);
  const sc = g.w / signPlate.width;
  // sogas desde arriba hasta la cinta
  drawRope(-g.w * 0.3, -40, -g.w * 0.3, g.top + 22 * sc);
  drawRope(g.w * 0.3, -40, g.w * 0.3, g.top + 24 * sc);
  ctx.translate(0, g.top);
  ctx.drawImage(signPlate, -g.w / 2, 0, g.w, g.h);
  const ox = -g.w / 2;
  drawPaintedLamp(ox + 180 * sc, 130 * sc, 70 * sc, 'red', lit === 'red' && !(s.caught && Math.random() < 0.35), buzz);
  drawPaintedLamp(ox + 182 * sc, 288 * sc, 70 * sc, 'green', lit === 'green', buzz);
  if (lit) {
    const visible = s.phase === 'rojo' && s.t < 0.5 ? Math.random() < 0.5 : true;
    if (visible) {
      const tex = paintedText(s.text, lit === 'red' ? '#9e1410' : '#1d6b2c');
      const tw = 270 * sc;
      const th = tw * (tex.height / tex.width);
      const shake = s.caught ? (Math.random() - 0.5) * 5 : 0;
      ctx.drawImage(tex, -tw / 2 + shake, 446 * sc - th * 0.42, tw, th);
    }
  }
  ctx.restore();
  for (const p of s.sparks) {
    // astillas de madera y polvo de la soga (no chispas)
    ctx.fillStyle = `rgba(${120 + Math.random() * 40},${90 + Math.random() * 30},60,${Math.min(1, p.life * 2)})`;
    ctx.fillRect(p.x + jx, p.y + jy, 3, 1.6);
  }
}

// ── Sonidos del cartel (madera, soga, una lamparita, alguien tarareando) ──
function woodKnock(ac, out, at, vol = 0.5, pitch = 1) {
  // golpe de madera: dos resonancias cortas + ruido seco
  [190 * pitch, 410 * pitch, 720 * pitch].forEach((f, i) => {
    const n = makeNoise(ac);
    const bp = makeFilter(ac, 'bandpass', f, 9 - i * 2);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(vol * (1 - i * 0.25), at);
    g.gain.exponentialRampToValueAtTime(0.001, at + 0.12 - i * 0.02);
    n.connect(bp).connect(g).connect(out);
    n.start(at);
    n.stop(at + 0.14);
  });
}

function ropeCreak(ac, out, at, len, vol = 0.12) {
  // soga que cruje: un sonido grave y granulado que sube y baja
  const o = makeOsc(ac, 'sawtooth', 55 + Math.random() * 25);
  o.frequency.linearRampToValueAtTime(90 + Math.random() * 40, at + len * 0.5);
  o.frequency.linearRampToValueAtTime(60, at + len);
  const bp = makeFilter(ac, 'bandpass', 700 + Math.random() * 500, 6);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0, at);
  g.gain.linearRampToValueAtTime(vol, at + len * 0.3);
  g.gain.linearRampToValueAtTime(0, at + len);
  const grain = makeOsc(ac, 'square', 22 + Math.random() * 18);
  const gd = makeGain(ac, vol * 0.8);
  grain.connect(gd).connect(g.gain);
  o.connect(bp).connect(g).connect(out);
  o.start(at);
  grain.start(at);
  o.stop(at + len + 0.05);
  grain.stop(at + len + 0.05);
}

function playSignDrop() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime;
  // la soga se suelta (zumbido de aire)
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 500, 1.5);
  bp.frequency.linearRampToValueAtTime(1400, t + 0.4);
  const g = makeGain(ac, 0);
  g.gain.linearRampToValueAtTime(0.25, t + 0.3);
  g.gain.linearRampToValueAtTime(0, t + 0.42);
  n.connect(bp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.45);
  // golpe seco de madera al tensarse la soga + un tablón que vibra
  const hit = t + 0.42;
  woodKnock(ac, out, hit, 1.0, 0.8);
  playTone(ac, out, { freq: 80, endFreq: 40, start: hit, duration: 0.35, volume: 0.7, attack: 0.002 });
  playTone(ac, out, { type: 'triangle', freq: 233, endFreq: 228, start: hit, duration: 0.9, volume: 0.12, attack: 0.002 });
  // rebotes y la soga crujiendo mientras se balancea
  woodKnock(ac, out, hit + 0.18, 0.35, 0.9);
  woodKnock(ac, out, hit + 0.33, 0.18, 1);
  ropeCreak(ac, out, hit + 0.1, 0.9, 0.14);
  ropeCreak(ac, out, hit + 1.0, 0.8, 0.09);
}

let signHum = null;
// En rojo: una lamparita que chisporrotea y alguien tarareando bajito, desafinado
function startSignHum() {
  const ac = getAudioCtx();
  if (!ac || signHum) return;
  const t = ac.currentTime;
  const out = makeGain(ac, 0);
  out.connect(makeLimiter(ac));
  out.gain.linearRampToValueAtTime(1, t + 0.4);
  const nodes = [];
  // filamento: chasquidos irregulares
  for (let i = 0; i < 40; i += 1) {
    const at = t + Math.random() * 8;
    const nn = makeNoise(ac);
    const hp = makeFilter(ac, 'highpass', 3000);
    const g = makeGain(ac, 0);
    g.gain.setValueAtTime(0.05 + Math.random() * 0.08, at);
    g.gain.exponentialRampToValueAtTime(0.001, at + 0.015);
    nn.connect(hp).connect(g).connect(out);
    nn.start(at);
    nn.stop(at + 0.02);
    nodes.push(nn);
  }
  // tarareo con la boca cerrada, tres notas que no terminan de afinar
  const notes = [[0.3, 196], [1.3, 185], [2.2, 207], [3.4, 174], [4.6, 196], [5.8, 165]];
  notes.forEach(([at, f]) => {
    screamVoice(ac, out, {
      start: t + at,
      duration: 0.95,
      pitch: [[0, f * 0.97], [0.3, f], [0.95, f * 0.94]],
      vowels: [[0, 'u']],
      volume: 0.09,
      breath: 0.35,
      roughDepth: 0.15,
      vibratoCents: 25,
      jitter: 0.04,
      attack: 0.12,
    });
  });
  signHum = { out, nodes };
}
function stopSignHum() {
  if (!signHum) return;
  const ac = getAudioCtx();
  const t = ac.currentTime;
  signHum.out.gain.cancelScheduledValues(t);
  signHum.out.gain.setValueAtTime(signHum.out.gain.value, t);
  signHum.out.gain.linearRampToValueAtTime(0, t + 0.05); // se corta de golpe
  signHum.nodes.forEach((n) => {
    try {
      n.stop(t + 0.06);
    } catch (e) {}
  });
  signHum = null;
}

// Cambio de luz: en rojo un "tic" de lamparita; en verde, una cajita musical que se queda sin cuerda
function playSignRelay(green) {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime;
  playTone(ac, out, { type: 'triangle', freq: 3100, start: t, duration: 0.05, volume: 0.08, attack: 0.001 });
  if (!green) return;
  const melody = [659, 587, 659, 523, 494];
  let at = t + 0.05;
  let gap = 0.17;
  melody.forEach((f, i) => {
    const detune = 1 + (Math.random() - 0.5) * 0.03 - i * 0.008; // cada vez más desafinada
    playTone(ac, out, { type: 'triangle', freq: f * detune, start: at, duration: 0.5, volume: 0.1, attack: 0.002 });
    playTone(ac, out, { freq: f * 2.01 * detune, start: at, duration: 0.25, volume: 0.03, attack: 0.002 });
    at += gap;
    gap *= 1.35; // la cuerda se acaba
  });
}

// Avanzaste en rojo: golpes rápidos en la madera y una bocina de juguete que se desinfla
function playSignBuzzer() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime;
  for (let i = 0; i < 6; i += 1) woodKnock(ac, out, t + i * 0.07, 0.6, 1 + i * 0.05);
  const o = makeOsc(ac, 'sawtooth', 420);
  o.frequency.setValueAtTime(420, t + 0.45);
  o.frequency.exponentialRampToValueAtTime(120, t + 1.4);
  const bp = makeFilter(ac, 'bandpass', 900, 3);
  bp.frequency.linearRampToValueAtTime(500, t + 1.4);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0, t + 0.45);
  g.gain.linearRampToValueAtTime(0.35, t + 0.5);
  g.gain.linearRampToValueAtTime(0.25, t + 1.1);
  g.gain.linearRampToValueAtTime(0, t + 1.45);
  const wob = makeOsc(ac, 'sine', 9);
  const wd = makeGain(ac, 30);
  wob.connect(wd).connect(o.frequency);
  o.connect(bp).connect(g).connect(out);
  o.start(t + 0.45);
  wob.start(t + 0.45);
  o.stop(t + 1.5);
  wob.stop(t + 1.5);
}

function playSignRise() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime;
  ropeCreak(ac, out, t, 0.55, 0.18); // tiran de la soga
  const n = makeNoise(ac);
  const bp = makeFilter(ac, 'bandpass', 350, 2);
  bp.frequency.linearRampToValueAtTime(1200, t + 0.5);
  const g = makeGain(ac, 0);
  g.gain.linearRampToValueAtTime(0.2, t + 0.15);
  g.gain.linearRampToValueAtTime(0, t + 0.55);
  n.connect(bp).connect(g).connect(out);
  n.start(t);
  n.stop(t + 0.6);
  woodKnock(ac, out, t + 0.5, 0.3, 1.2); // golpea contra algo arriba
}

// ── Sanción del cartel: avanzar en rojo = 15 segundos sin poder moverte ──
const SIGN_FREEZE_SECONDS = 15;
let signFreeze = null; // { at, until, denied }

function startSignFreeze() {
  const now = performance.now();
  signFreeze = { at: now, until: now + SIGN_FREEZE_SECONDS * 1000, denied: 0 };
  heldLookKeys.length = 0; // ni siquiera podés mirar para otro lado
  playUglyLaugh();
}

function updateSignFreeze() {
  if (!signFreeze) return;
  heldLookKeys.length = 0;
  if (performance.now() >= signFreeze.until) {
    signFreeze = null;
    playSnicker(); // se ríe una vez más cuando te suelta
  }
}

function drawSignFreeze() {
  const f = signFreeze;
  if (!f) return;
  const now = performance.now();
  const t = (now - f.at) / 1000;
  const left = Math.max(0, (f.until - now) / 1000);
  const fadeIn = Math.min(1, t / 0.4);
  const fadeOut = Math.min(1, left / 0.6);
  const k = fadeIn * fadeOut;
  // el mundo pierde el color y se cierra en rojo
  ctx.save();
  ctx.globalCompositeOperation = 'saturation';
  ctx.fillStyle = `rgba(128,128,128,${0.85 * k})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  ctx.restore();
  const v = ctx.createRadialGradient(WIDTH / 2, HEIGHT / 2, HEIGHT * 0.25, WIDTH / 2, HEIGHT / 2, HEIGHT * 0.8);
  v.addColorStop(0, 'rgba(90,0,0,0)');
  v.addColorStop(1, `rgba(90,0,0,${0.6 * k})`);
  ctx.fillStyle = v;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  // si intentás moverte, todo se sacude
  const tried = Math.max(0, 1 - (now - f.denied) / 350);
  const jx = (Math.random() - 0.5) * 14 * tried;
  const jy = (Math.random() - 0.5) * 8 * tried;
  // 「動けない」 pintado y la cuenta regresiva
  const tex = paintedText('動けない', '#e0281c');
  const tw = Math.min(WIDTH * 0.46, 330);
  const th = tw * (tex.height / tex.width);
  ctx.globalAlpha = k * (Math.random() < 0.05 ? 0.4 : 1);
  ctx.save();
  ctx.shadowColor = 'rgba(0,0,0,0.95)';
  ctx.shadowBlur = 12;
  ctx.drawImage(tex, WIDTH / 2 - tw / 2 + jx, HEIGHT * 0.6 + jy, tw, th);
  ctx.restore();
  ctx.textAlign = 'center';
  ctx.font = `bold ${Math.round(HEIGHT * 0.09)}px ${UI_FONT}`;
  ctx.shadowColor = 'rgba(0,0,0,0.95)';
  ctx.shadowBlur = 10;
  ctx.fillStyle = 'rgba(235,45,35,0.95)';
  ctx.fillText(`${Math.ceil(left)}`, WIDTH / 2 + jx, HEIGHT * 0.6 + th + HEIGHT * 0.07 + jy);
  ctx.shadowBlur = 0;
  ctx.textAlign = 'left';
  ctx.globalAlpha = 1;
}

// Risa fea: una voz aguda que se quiebra, otra grave por debajo, jadeos y distorsión
function playUglyLaugh() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const dirty = makeCrusher(ac, 9); // suena como un parlante roto
  const dg = makeGain(ac, 0.9);
  dirty.connect(dg).connect(out);
  const t = ac.currentTime + 0.25; // un silencio antes, que se hace largo
  let at = t;
  let gap = 0.2;
  for (let i = 0; i < 13; i += 1) {
    const f = 360 - i * 9 + (Math.random() - 0.5) * 60;
    const len = 0.09 + Math.random() * 0.06;
    // "ji" agudo que se quiebra
    screamVoice(ac, dirty, {
      start: at,
      duration: len,
      pitch: [[0, f * 1.15], [len, f * 0.8]],
      vowels: [[0, i % 3 === 0 ? 'i' : 'e']],
      volume: 0.28,
      breath: 0.45,
      roughRate: 80,
      roughDepth: 0.9,
      jitter: 0.12,
      attack: 0.006,
      formantShift: 1.1,
      detuneCents: (Math.random() - 0.5) * 80,
    });
    // la voz grave, un poco atrasada (como si fueran dos)
    if (i % 2 === 0) {
      screamVoice(ac, out, {
        start: at + 0.03,
        duration: len * 1.4,
        pitch: [[0, 118], [len, 92]],
        vowels: [[0, 'o']],
        volume: 0.22,
        breath: 0.5,
        roughRate: 35,
        roughDepth: 1,
        attack: 0.01,
      });
    }
    at += gap;
    gap = i < 6 ? gap * 0.88 : gap * 1.12; // se acelera y después se va frenando
    // jadeo para tomar aire en el medio
    if (i === 6) {
      const n = makeNoise(ac);
      const bp = makeFilter(ac, 'bandpass', 1400, 2);
      bp.frequency.linearRampToValueAtTime(2600, at + 0.35);
      const g = makeGain(ac, 0);
      g.gain.setValueAtTime(0, at);
      g.gain.linearRampToValueAtTime(0.3, at + 0.2);
      g.gain.linearRampToValueAtTime(0, at + 0.4);
      n.connect(bp).connect(g).connect(out);
      n.start(at);
      n.stop(at + 0.42);
      at += 0.42;
    }
  }
  // termina en un chillido largo que se ahoga
  screamVoice(ac, dirty, {
    start: at + 0.1,
    duration: 1.4,
    pitch: [[0, 520], [0.4, 430], [1.4, 180]],
    vowels: [[0, 'i'], [0.7, 'a']],
    volume: 0.24,
    breath: 0.5,
    roughDepth: 0.95,
    vibratoRate: 11,
    vibratoCents: 120,
    jitter: 0.15,
  });
}

// Una risita corta y ahogada cuando te suelta
function playSnicker() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime + 0.05;
  for (let i = 0; i < 4; i += 1) {
    const at = t + i * 0.13;
    screamVoice(ac, out, {
      start: at,
      duration: 0.07,
      pitch: [[0, 300 - i * 15], [0.07, 240 - i * 15]],
      vowels: [[0, 'u']],
      volume: 0.15,
      breath: 0.7,
      roughDepth: 0.5,
      attack: 0.005,
    });
  }
}

// ─────────────────────────────────────────────────────────────
// SONIDO AMBIENTE (todo el juego) — tranquilo e incómodo
// Grabaciones reales CC0 de OpenGameArt (ver sonidos/ambiente/LEEME.txt).
// Capas: la cueva (viento grave y gotas) siempre de fondo; el viento grabado
// que sube y baja despacio; de vez en cuando una ráfaga que silba; y cada
// tanto un fondo oscuro, muy bajo, que aparece un rato y se va.
// En la tienda baja (suena "safe room") y en la pantalla de muerte casi no se oye.
// ─────────────────────────────────────────────────────────────
const AMBIENCE = {
  cueva: { src: 'sonidos/ambiente/cueva_viento_gotas.ogg', volume: 0.32 },
  viento: { src: 'sonidos/ambiente/viento_campo.wav', volume: 0.3 },
  silbido: { src: 'sonidos/ambiente/viento_silbido.ogg', volume: 0.22 },
  fondo: { src: 'sonidos/ambiente/fondo_insistente.ogg', volume: 0.16 },
};
const ambience = { started: false, tracks: {}, gust: 0, gustTarget: 0, nextGustAt: 0, dark: 0, darkUntil: 0, nextDarkAt: 0, mix: 1, t: 0 };

Object.entries(AMBIENCE).forEach(([key, def]) => {
  const a = new Audio(def.src);
  a.loop = true;
  a.preload = 'auto';
  a.addEventListener('error', () => console.warn(`No se pudo cargar ${def.src}`));
  ambience.tracks[key] = a;
});

function updateAmbience(dt) {
  if (!audioCtx) return; // el navegador no deja sonar nada hasta la primera tecla
  const now = performance.now();
  const A = ambience;
  if (!A.started) {
    A.started = true;
    A.nextGustAt = now + 12000 + Math.random() * 15000;
    A.nextDarkAt = now + 45000 + Math.random() * 60000;
    Object.values(A.tracks).forEach((a) => {
      a.volume = 0;
      // cada capa arranca en un punto distinto, así no suenan siempre iguales
      a.addEventListener('loadedmetadata', () => {
        if (a.duration) a.currentTime = Math.random() * a.duration * 0.8;
      }, { once: true });
      if (a.readyState >= 1 && a.duration) a.currentTime = Math.random() * a.duration * 0.8;
      a.play().catch(() => {});
    });
  }
  A.t += dt;
  // cuánto se oye según dónde estás
  let mix = 1;
  if (gameMode === 'tienda') mix = 0.3; // suena la canción de la tienda
  if (gameOver) mix = 0.15;
  A.mix += (mix - A.mix) * Math.min(1, dt * 1.5);

  // ráfagas que silban, de vez en cuando
  if (now >= A.nextGustAt) {
    A.gustTarget = A.gustTarget > 0 ? 0 : 1;
    A.nextGustAt = now + (A.gustTarget ? 4000 + Math.random() * 5000 : 20000 + Math.random() * 25000);
  }
  A.gust += (A.gustTarget - A.gust) * Math.min(1, dt * 0.5);

  // el fondo oscuro: aparece un rato largo y se va
  if (now >= A.nextDarkAt) {
    A.darkUntil = now + 30000 + Math.random() * 40000;
    A.nextDarkAt = A.darkUntil + 60000 + Math.random() * 90000;
  }
  const darkTarget = now < A.darkUntil ? 1 : 0;
  A.dark += (darkTarget - A.dark) * Math.min(1, dt * 0.12);

  // el viento grabado sube y baja despacio (dos ondas lentas que no coinciden)
  const swell = 0.55 + 0.25 * Math.sin(A.t * 0.13) + 0.2 * Math.sin(A.t * 0.051 + 1.7);
  const T = A.tracks;
  T.cueva.volume = AMBIENCE.cueva.volume * A.mix;
  T.viento.volume = AMBIENCE.viento.volume * swell * A.mix;
  T.silbido.volume = AMBIENCE.silbido.volume * A.gust * A.mix;
  T.fondo.volume = AMBIENCE.fondo.volume * A.dark * A.mix;
}

// ─────────────────────────────────────────────────────────────
// AVISO: VARIAS ENTIDADES CERCA
// Cuando hay 4 o más entidades a la vez, aparece un triángulo de advertencia
// (imagenes/advertencia.png, dominio público) que late y falla, con
// 「警告」 y 「近くに 何かが いる」, y una chica dice 「危ない……」 y después
// 「危険」 en voz baja (grabaciones reales, ver sonidos/voces/LEEME.txt).
// ─────────────────────────────────────────────────────────────
const CROWD_MIN = 4; // cuántas entidades a la vez para avisar
const CROWD_COOLDOWN = 25000; // ms entre avisos
let crowdWarn = null; // { t, count }
let crowdNextAt = 0;
let crowdLastCount = 0;

const warnImg = new Image();
warnImg.src = 'imagenes/advertencia.png';
const warnVoices = {
  abunai: Object.assign(new Audio('sonidos/voces/abunai.wav'), { preload: 'auto' }),
  kiken: Object.assign(new Audio('sonidos/voces/kiken.wav'), { preload: 'auto' }),
};

function nearbyEntityCount() {
  return [entity, watcher, stalker, runner, kid, asalt, hallu].filter(Boolean).length;
}

function startCrowdWarning(count) {
  crowdWarn = { t: 0, count };
  crowdNextAt = performance.now() + CROWD_COOLDOWN;
  playCrowdVoice();
}

// La chica lo dice dos veces: 「危ない」 cerca, y 「危険」 más bajo, con un eco atrás
function playCrowdVoice() {
  const say = (a, delay, volume, rate = 1) => {
    setTimeout(() => {
      if (gameOver) return;
      const c = a.cloneNode();
      c.volume = volume;
      c.playbackRate = rate;
      c.play().catch(() => {});
    }, delay);
  };
  say(warnVoices.abunai, 350, 0.9);
  say(warnVoices.abunai, 520, 0.25, 0.94); // eco, un poco más grave
  say(warnVoices.kiken, 1900, 0.55);
  say(warnVoices.kiken, 2120, 0.15, 0.9);
  playCrowdSting();
}

// Un golpe grave y un pitido agudo que tiembla (como un oído que zumba)
function playCrowdSting() {
  const ac = getAudioCtx();
  if (!ac) return;
  const out = makeLimiter(ac);
  const t = ac.currentTime;
  playTone(ac, out, { freq: 62, endFreq: 38, start: t, duration: 0.7, volume: 0.6, attack: 0.004 });
  const o = makeOsc(ac, 'sine', 4200);
  const g = makeGain(ac, 0);
  g.gain.setValueAtTime(0, t + 0.1);
  g.gain.linearRampToValueAtTime(0.035, t + 0.6);
  g.gain.linearRampToValueAtTime(0, t + 3.2);
  const wob = makeOsc(ac, 'sine', 5);
  const wd = makeGain(ac, 25);
  wob.connect(wd).connect(o.frequency);
  o.connect(g).connect(out);
  o.start(t + 0.1);
  wob.start(t + 0.1);
  o.stop(t + 3.3);
  wob.stop(t + 3.3);
}

function updateCrowdWarning(dt) {
  if (crowdWarn) {
    crowdWarn.t += dt;
    if (crowdWarn.t > 4.2) crowdWarn = null;
  }
  if (gameMode !== 'pasillo' || gameOver) {
    crowdLastCount = 0;
    return;
  }
  const count = nearbyEntityCount();
  // avisa cuando se juntan (o se suma otra) y pasó el tiempo de espera
  if (count >= CROWD_MIN && count > crowdLastCount && !crowdWarn && performance.now() >= crowdNextAt) startCrowdWarning(count);
  crowdLastCount = count;
}

function drawCrowdWarning() {
  const w = crowdWarn;
  if (!w || !warnImg.complete || !warnImg.naturalWidth) return;
  const t = w.t;
  // entra de golpe (se agranda), late tres veces y se apaga
  const appear = Math.min(1, t / 0.18);
  const fade = Math.min(1, Math.max(0, (4.2 - t) / 0.6));
  const beat = Math.pow(Math.max(0, Math.sin(t * Math.PI * 1.6)), 6);
  const glitch = Math.random() < 0.08;
  const alpha = appear * fade * (glitch ? 0.35 : 1);
  if (alpha <= 0) return;
  // la pantalla se tiñe de ámbar en cada latido
  ctx.fillStyle = `rgba(120,70,0,${0.18 * beat * fade})`;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  const size = Math.min(WIDTH, HEIGHT) * (0.2 + 0.12 * (1 - appear) + 0.02 * beat);
  const cx = WIDTH / 2 + (glitch ? (Math.random() - 0.5) * 16 : 0);
  const cy = HEIGHT * 0.32;
  ctx.save();
  ctx.globalAlpha = alpha;
  ctx.shadowColor = 'rgba(255,170,0,0.8)';
  ctx.shadowBlur = 20 + 25 * beat;
  const ih = size * (warnImg.naturalHeight / warnImg.naturalWidth);
  ctx.drawImage(warnImg, cx - size / 2, cy - size / 2, size, ih);
  ctx.shadowBlur = 0;
  // el signo de exclamación (el triángulo original viene vacío)
  ctx.fillStyle = '#111';
  ctx.beginPath();
  ctx.moveTo(cx - size * 0.045, cy - size / 2 + ih * 0.36);
  ctx.lineTo(cx + size * 0.045, cy - size / 2 + ih * 0.36);
  ctx.lineTo(cx + size * 0.028, cy - size / 2 + ih * 0.7);
  ctx.lineTo(cx - size * 0.028, cy - size / 2 + ih * 0.7);
  ctx.closePath();
  ctx.fill();
  ctx.beginPath();
  ctx.arc(cx, cy - size / 2 + ih * 0.8, size * 0.042, 0, Math.PI * 2);
  ctx.fill();
  // un corte rojo que lo atraviesa cuando falla
  if (glitch) {
    ctx.fillStyle = 'rgba(200,20,20,0.6)';
    ctx.fillRect(cx - size * 0.6, cy - size * 0.05 + (Math.random() - 0.5) * size * 0.6, size * 1.2, 3);
  }
  ctx.textAlign = 'center';
  ctx.font = `bold ${Math.round(size * 0.24)}px ${UI_FONT}`;
  ctx.fillStyle = '#ffb400';
  ctx.shadowColor = 'rgba(0,0,0,0.9)';
  ctx.shadowBlur = 8;
  ctx.fillText('警告', cx, cy + size * 0.68);
  ctx.font = `${Math.round(size * 0.13)}px ${UI_FONT}`;
  ctx.fillStyle = 'rgba(240,220,190,0.95)';
  ctx.fillText(`近くに 何かが いる（${w.count}）`, cx, cy + size * 0.88);
  ctx.textAlign = 'left';
  ctx.restore();
}

// ─────────────────────────────────────────────────────────────
// PARED DEL GATITO BEBÉ (rarísima)
// Muy, muy de vez en cuando un bloque de pared es un gatito bebé sobre fondo
// blanco (imagenes/gatito_bebe.png, ver sonidos/gatito/LEEME.txt). Maúlla sin
// parar: se lo oye desde lejos y más fuerte al acercarte.
// ─────────────────────────────────────────────────────────────
const RARE_CAT_CHANCE = 0.0005; // por bloque de pared (casi nunca)
const RARE_CAT_HEAR = 12; // casillas a las que se lo empieza a oír
let rareCatTexture = null;
// maullidos reales (sonidos/gatito/LEEME.txt): se van alternando, sin repetir el mismo dos veces seguidas
const rareCatMeows = ['maullido.ogg', 'cat_mewfood.wav', 'cat_softmew.wav', 'cat_mewpurr.wav', 'cat_mewpurr2.wav'].map((f) => Object.assign(new Audio('sonidos/gatito/' + f), { preload: 'auto' }));
const rareCat = { nearest: null, checkAt: 0, nextMeowAt: 0, last: -1 };

(function loadRareCat() {
  const img = new Image();
  img.addEventListener('load', () => {
    // el gatito sobre fondo blanco, con una sombra suave en el piso
    const S = TEXTURE_MIN_SIZE;
    const c = document.createElement('canvas');
    c.width = S;
    c.height = S;
    const g = c.getContext('2d');
    const bg = g.createRadialGradient(S / 2, S * 0.45, S * 0.1, S / 2, S / 2, S * 0.75);
    bg.addColorStop(0, '#ffffff');
    bg.addColorStop(1, '#ececec');
    g.fillStyle = bg;
    g.fillRect(0, 0, S, S);
    const w = S * 0.86;
    const h = w * (img.naturalHeight / img.naturalWidth);
    const x = (S - w) / 2;
    const y = S * 0.93 - h;
    g.fillStyle = 'rgba(0,0,0,0.12)';
    g.beginPath();
    g.ellipse(S / 2, S * 0.92, w * 0.42, S * 0.035, 0, 0, Math.PI * 2);
    g.fill();
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';
    g.drawImage(img, x, y, w, h);
    rareCatTexture = c;
  });
  img.addEventListener('error', () => console.warn('No se pudo cargar imagenes/gatito_bebe.png'));
  img.src = 'imagenes/gatito_bebe.png';
})();

function isRareCatWall(cellX, cellY) {
  if (gameMode !== 'pasillo' || !rareCatTexture) return false;
  return hash(cellX * 19 + cellY * 23, 77) < RARE_CAT_CHANCE;
}

// Maúlla sin parar mientras estés cerca
function updateRareCat() {
  if (gameMode !== 'pasillo' || gameOver || !audioCtx || !rareCatTexture) return;
  const now = performance.now();
  if (now >= rareCat.checkAt) {
    rareCat.checkAt = now + 500;
    rareCat.nearest = null;
    const px = Math.floor(player.x);
    for (let cx = px - RARE_CAT_HEAR; cx <= px + RARE_CAT_HEAR; cx += 1) {
      for (let cy = 0; cy < MAP_H; cy += 1) {
        if (tileAt(cx, cy) !== '#' || !isRareCatWall(cx, cy)) continue;
        const d = Math.hypot(cx + 0.5 - player.x, cy + 0.5 - player.y);
        if (!rareCat.nearest || d < rareCat.nearest.d) rareCat.nearest = { d };
      }
    }
  }
  const n = rareCat.nearest;
  if (!n || n.d > RARE_CAT_HEAR || now < rareCat.nextMeowAt) return;
  const closeness = 1 - n.d / RARE_CAT_HEAR;
  let pick = Math.floor(Math.random() * rareCatMeows.length);
  if (pick === rareCat.last) pick = (pick + 1) % rareCatMeows.length;
  rareCat.last = pick;
  const src = rareCatMeows[pick];
  const m = src.cloneNode();
  m.volume = Math.min(1, 0.08 + 0.85 * closeness * closeness); // tal cual se grabó: sin cambiar el tono
  m.play().catch(() => {});
  const len = src.duration || 1.5;
  rareCat.nextMeowAt = now + len * 1000 + 250 + Math.random() * 900;
}

function render() {
  if (gameOver) {
    drawGameOver();
    return;
  }
  if (gameMode === 'tienda') {
    drawBackground();
    drawFloor();
    drawCeiling();
    drawMaze();
    drawShop3D(); // estanterías, cajones, el maniquí y la habitación de atrás: todo en 3D
    drawShopItemSprites(); // los artículos: imágenes arriba de los cajones
    drawShopAtmosphere();
    drawBackRoomAtmosphere();
    if (shopIntro) {
      drawInteraction(); // solo el saludo
      flushPrompts();
      drawShopIntro();
      drawTransition();
      return;
    }
    // sin cruz en el centro de la pantalla
    drawShopHud();
    if (!dialogue && !inspecting) drawShopExtraPrompts();
    drawInteraction();
    flushPrompts(); // todos los avisos apilados
    drawDialogue();
    drawInspect();
    drawRoomFade();
    drawTransition();
    return;
  }
  updateEyesTexture();
  updateHelpTexture();
  updateHelpBreakTexture();
  updateCircleTexture();
  const shake = tensionShake(); // tensión final: la imagen tiembla
  const qs = quakeShake(); // temblor de tierra (paso 1600 y de vez en cuando)
  player.angle += qs.yaw;
  ctx.save();
  if (qs.zoom !== 1) {
    ctx.translate(WIDTH / 2, HEIGHT / 2);
    ctx.scale(qs.zoom, qs.zoom);
    ctx.translate(-WIDTH / 2, -HEIGHT / 2);
  }
  ctx.translate(shake.x + qs.x, shake.y + qs.y);
  drawBackground();
  drawFloor();
  drawMaze();
  drawDoorLeaf(); // hoja de la puerta roja en 3D
  drawItems();
  drawEntities();
  drawLighting();
  drawShop3D(); // el maniquí asomado (modelo 3D): se ve en la oscuridad, como el Observador
  drawHelpBreakShards(); // vidrios de la pared help: en el aire y en el piso
  drawWatcher(); // después de la oscuridad: se ve a lo lejos
  drawStalker(); // el Ojo también brilla en la oscuridad
  drawRunner(); // al Corredor se lo ve venir de lejos
  drawKid(); // el Niño cruzando a lo lejos
  drawHallucination(); // alucinación al fondo del pasillo
  drawAsaltador(); // asomado desde un hueco
  drawEntityEffects();
  drawStalkerEffects();
  ctx.restore(); // fin del temblor
  player.angle -= qs.yaw;
  drawQuake(); // luz que falla
  drawSign(); // el cartel
  drawSignFreeze(); // sanción: 動けない
  drawCrowdWarning(); // 警告: varias entidades cerca
  // sin cruz en el centro de la pantalla
  drawMinimap();
  drawHud();
  drawInteraction();
  drawRunnerHud();
  drawBatteryHud(); // batería de la linterna (después de los 1000 pasos)
  drawBatteryCard();
  drawTensionOverlay(); // mensajes subliminales y estática (pasos 950-1000)
  drawHallucinationScare(); // susto de la alucinación (no mata)
  drawAsaltadorOverlay(); // screamer y aviso de linterna
  drawDoorDoom(); // final sin llave
  drawShieldBlock(); // el escudo frenó un ataque
  drawDoorPrompt();
  flushPrompts(); // todos los avisos apilados
  drawBlink(); // pestañeo frente a la pared help
  drawCorrMannequinZoom();
  drawDialogue(); // el maniquí te habla
  drawTransition();
}

let lastFrameTime = performance.now();

function gameLoop() {
  const now = performance.now();
  const dt = Math.min(0.1, (now - lastFrameTime) / 1000);
  lastFrameTime = now;
  if (!gameOver) {
    updateTransition(dt);
    updateFlashlight();
    updateTensionFlashes();
    updateBattery(dt);
    updateTensionAudio();
    if (gameMode === 'tienda') {
      updateShop(dt);
      updateShopMusic();
    } else if (!transition) {
      updateItemSpawns();
      updateMovement();
      updateDoorDoom(dt);
      updateCorrMannequin(dt);
      if (dialogue) updateDialogue(dt);
      updateEntities(dt);
      updateWatcher(dt);
      updateStalker(dt);
      updateRunner(dt);
      updateKid(dt);
      updateHallucination(dt);
      updateAsaltador(dt);
      updateNichePressure(); // huecos con entidad que quedaron atrás
      updateHide(dt);
      updateHelpKnocks();
      updateHelpBreak(dt); // rarísimo: el vidrio se rompe
      updateHelpStare(dt); // mirarla mucho tiempo: pestañeás
      updateQuake(dt); // temblor
      updateSign(dt); // el cartel: luz roja, luz verde
      updateSignFreeze(); // sanción por avanzar en rojo
    }
  }
  render();
  updateCircleAudio();
  updateAmbience(dt); // viento y ambiente de fondo
  updateCrowdWarning(dt); // aviso: varias entidades cerca
  updateRareCat(); // el gatito bebé maúlla sin parar
  requestAnimationFrame(gameLoop);
}

window.addEventListener('keydown', (event) => {
  if (devConsole.open) return;
  if (event.code === 'KeyT') {
    // T abre la consola de pruebas
    event.preventDefault();
    openConsole('/');
    return;
  }
  if (event.code === 'Tab') {
    // TAB muestra / oculta el inventario (sin que el navegador cambie el foco)
    event.preventDefault();
    if (!event.repeat) inventoryUi.visible = !inventoryUi.visible;
    return;
  }
  keysDown.add(event.code); // para el movimiento libre de la tienda
  if (event.repeat) return;

  // Preparar el audio con la primera tecla, así no se traba al recoger un objeto
  if (!audioCtx) getAudioCtx();

  if (gameOver) {
    // Después del susto, W reinicia (pasillo nuevo)
    if (event.code === 'KeyW' && canRestart()) window.location.reload();
    return;
  }

  // En la tienda: WASD se maneja en updateShop; E agarra, F linterna, M mapa
  if (gameMode === 'tienda' || transition) {
    if (shopIntro) {
      if (event.code === 'Space' && !transition) endShopIntro();
      return;
    }
    if (gameMode === 'tienda' && !transition && inspecting) {
      if (['KeyE', 'Space', 'Escape'].includes(event.code)) inspecting = null;
      return;
    }
    if (gameMode === 'tienda' && !transition && dialogue) {
      if (event.code === 'KeyE' || event.code === 'Space') advanceDialogue();
      if (event.code === 'Digit1' || event.code === 'Numpad1') chooseDialogue(0);
      if (event.code === 'Digit2' || event.code === 'Numpad2') chooseDialogue(1);
      return;
    }
    if (roomFade) return;
    if (gameMode === 'tienda' && !transition) {
      if (event.code === 'KeyE') {
        if (vendorInView()) startDialogue();
        else if (!useStaffDoor() && !inspectBackProp()) shopPickup();
      }
      if (event.code === 'KeyF') toggleFlashlight();
      if (event.code === 'KeyM') toggleMap();
    }
    return;
  }

  if (doorDoom) return; // final sin llave: no se puede hacer nada
  if (dialogue) {
    if (event.code === 'KeyE' || event.code === 'Space') advanceDialogue();
    if (event.code === 'Digit1' || event.code === 'Numpad1') chooseDialogue(0);
    if (event.code === 'Digit2' || event.code === 'Numpad2') chooseDialogue(1);
    if (['KeyE', 'Space', 'Digit1', 'Digit2', 'Numpad1', 'Numpad2', 'KeyW'].includes(event.code)) return;
  }
  if (event.code === 'KeyW' && corrMannequin) {
    toast = { text: '道を ふさがれている', until: performance.now() + 1500 }; // el maniquí bloquea el camino
    return;
  }
  if (signFreeze && (event.code === 'KeyW' || event.code === 'KeyC' || LOOK_KEYS[event.code])) {
    signFreeze.denied = performance.now(); // sancionado: no te podés mover ni mirar
    return;
  }
  if (event.code === 'KeyW' && !player.hide) {
    if (sign && sign.phase === 'rojo') {
      signCaughtYou(); // avanzaste en rojo: no hay paso, hay sanción
      return;
    }
    startStep(); // solo se puede avanzar (escondido no)
  }
  if (event.code === 'KeyC') {
    // Durante el ataque del Corredor: C mirando un hueco = esconderse; escondido = salir
    if (!enterNiche()) exitNiche();
  }
  if (event.code === 'KeyE' && !openShopDoor()) tryPickup(); // E: entrar por la puerta o recoger
  if (event.code === 'KeyF') toggleFlashlight(); // prender / apagar la linterna
  if (event.code === 'KeyM') toggleMap(); // mostrar / ocultar el mapa
  if (LOOK_KEYS[event.code] && !heldLookKeys.includes(event.code)) {
    heldLookKeys.push(event.code); // mantener S / A / D para mirar
  }
});

window.addEventListener('keyup', (event) => {
  keysDown.delete(event.code);
  const index = heldLookKeys.indexOf(event.code);
  if (index !== -1) heldLookKeys.splice(index, 1);
});

// Si la ventana pierde el foco con una tecla apretada, volver a mirar adelante
window.addEventListener('blur', () => {
  heldLookKeys.length = 0;
  keysDown.clear();
});

gameLoop();
