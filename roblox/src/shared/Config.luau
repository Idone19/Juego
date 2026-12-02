-- ─────────────────────────────────────────────────────────────
-- CONFIGURACIÓN (Night Runner en Roblox)
-- Las medidas copian cómo se ve la versión web. Las imágenes y sonidos se
-- suben a Roblox y se pegan acá sus IDs (ver roblox/README.md).
-- ─────────────────────────────────────────────────────────────
local Config = {}

-- Medidas del mundo (en studs), iguales a la web:
--  - una casilla es ~2,5 veces más ancha que alta (la pared mide 0,4 casillas)
--  - la cámara está a media altura de la pared
--  - se ve 60° de ancho en una pantalla 4:3
Config.CELL = 10
Config.WALL_HEIGHT = 4
Config.EYE_HEIGHT = 2
Config.HORIZONTAL_FOV = 60 -- grados, como player.fov en la web
Config.SCREEN_ASPECT = 4 / 3 -- la pantalla de juego de la web (el resto, decoración)

-- Pasillo (igual que la web)
Config.MAP_H = 5 -- filas: 0 pared, 1 huecos, 2 pasillo, 3 huecos, 4 pared
Config.CORRIDOR_Y = 2
Config.NICHE_CHANCE = 0.22
Config.SHOP_DOOR_STEP = 1000
Config.DOOR_COL = 1 + Config.SHOP_DOOR_STEP + 1

-- Piso: el damero de imagenes/Piso.png (4x4 cuadros por casilla, corrido 1/8)
Config.FLOOR_SQUARES = 4
Config.FLOOR_OFFSET = 0.125

-- Oscuridad (como la web): todo se vuelve negro a 16 casillas
Config.FOG_CELLS = 16
Config.AMBIENT_DARKNESS = 0.35 -- penumbra general sin linterna

-- Cuántas columnas se construyen alrededor del jugador
Config.BUILD_BEHIND = 18
Config.BUILD_AHEAD = 20

-- Movimiento (como la web: 0.075 de avance por cuadro a 60 fps)
Config.STEP_TIME = 0.22
Config.BOB_HEIGHT = 0.16 -- 8 px de 450 de alto, pasado a studs
Config.LOOK_SMOOTH = 0.15

-- Imágenes (ID de cada imagen subida a Roblox: "rbxassetid://123...").
-- Mientras estén vacías se usan colores parecidos.
Config.IMAGES = {
	Gato = "rbxassetid://124572704905167", -- imagenes/Gatito.webp
	Piso = "rbxassetid://96387179166192", -- imagenes/Piso.png
	MarcoOjos = "rbxassetid://106785247059948", -- imagenes/marco_ojos.png (decoración alrededor de la pantalla)
	Linterna = "rbxassetid://75189748428265",
	Mapa = "rbxassetid://85274361470854",
	MapaActualizado = "rbxassetid://130823752945916",
	Llave = "rbxassetid://129444857081036",
	LlavePersonal = "rbxassetid://71967195785416",
	Escudo = "rbxassetid://93048452963760",
	Vineta = "rbxassetid://120536724510833", -- máscara: oscuro en los bordes
	Haz = "rbxassetid://132878807293441", -- máscara: el círculo de la linterna
	Brillo = "rbxassetid://81084255231554", -- el tinte cálido del haz
}

-- Sonidos
Config.SOUNDS = {
	Pasos = { -- sonidos/footstep_concrete_000..004.ogg
		"rbxassetid://90218199274308",
		"rbxassetid://100822542243433",
		"rbxassetid://86303942614326",
		"rbxassetid://108326724371113",
		"rbxassetid://84085339496303",
	},
	ZumbidoLinterna = "rbxassetid://86146442496403",
}

-- Efectos de sonido (mismos volúmenes, tonos y arranques que SFX_DEFS de la web)
Config.SFX = {
	linternaPrender = { ids = { "rbxassetid://110636755577441" }, volume = 0.9, rate = { 0.95, 1.08 } },
	linternaApagar = { ids = { "rbxassetid://131009337793005" }, volume = 0.45, rate = { 0.78, 0.86 } },
	linternaChispa = {
		ids = {
			"rbxassetid://107839859253760",
			"rbxassetid://118929149174003",
			"rbxassetid://117237424870897",
			"rbxassetid://127801252581509",
		},
		volume = 0.12,
		rate = { 0.6, 0.9 },
	},
	linternaLevantar = {
		ids = { "rbxassetid://121595298790929", "rbxassetid://107186254673072" },
		volume = 0.35,
		rate = { 1.05, 1.2 },
	},
	linternaManipular = { ids = { "rbxassetid://127712297745198" }, volume = 0.6, rate = { 0.9, 1.05 }, offset = 0.015 },
	mapaAbrir = { ids = { "rbxassetid://115987107178749" }, volume = 0.55, rate = { 0.95, 1.05 }, offset = 0.17 },
	mapaCerrar = {
		ids = { "rbxassetid://89879341137387", "rbxassetid://79510622234900" },
		volume = 0.7,
		rate = { 1.0, 1.15 },
		offset = 0.03,
	},
	mapaLevantar = { ids = { "rbxassetid://79510622234900" }, volume = 0.8, rate = { 0.9, 1.0 }, offset = 0.03 },
	mapaManipular = { ids = { "rbxassetid://98916597899484" }, volume = 0.7, rate = { 1.0, 1.1 }, offset = 0.07 },
}

-- Linterna (como la web)
Config.FLASHLIGHT_FOG_BONUS = 8 -- casillas extra de visibilidad
Config.FLASHLIGHT_RADIUS = 0.42 -- tamaño del haz (proporción de la pantalla)
Config.HUM_VOLUME = 0.03

-- Objetos de los huecos (como ITEM_TYPES de la web)
-- worldWidth: ancho en "alturas de pared" (la web lo mide así)
Config.ITEMS = {
	linterna = {
		name = "懐中電灯",
		image = "Linterna",
		aspect = 96 / 256,
		worldWidth = 0.6,
		minColumn = 6,
		respawnAhead = { 6, 18 },
		key = "F",
		hint = "Fで点ける",
	},
	mapa = {
		name = "地図",
		image = "Mapa",
		aspect = 112 / 256,
		worldWidth = 0.55,
		minColumn = 45,
		maxColumn = 90,
		respawnAhead = { 25, 50 },
		needsLight = true, -- en la oscuridad: hay que mirar con la linterna
		key = "M",
		hint = "Mで見る",
	},
}
Config.ITEM_ORDER = { "linterna", "mapa" } -- orden en que se revisan

Config.COLORS = {
	Pared = Color3.fromRGB(226, 226, 224), -- el fondo claro de la foto del gato
	ParedCostado = Color3.fromRGB(208, 208, 206), -- la web oscurece un poco las paredes laterales
	PisoClaro = Color3.fromRGB(245, 245, 245),
	PisoOscuro = Color3.fromRGB(0, 0, 0),
	Cielo = Color3.fromRGB(20, 24, 26), -- el cielo oscuro de la web (#101519 a #1b1b1a)
	Puerta = Color3.fromRGB(120, 18, 14),
	Marco = Color3.fromRGB(10, 2, 2), -- alrededor de la pantalla 4:3
}

return Config
