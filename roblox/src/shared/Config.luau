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
Config.FOG_TENSION_LOSS = 8 -- con la tensión al máximo (paso 300) se ve hasta 16 - 8 = 8 casillas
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
	-- Los objetos usan las imágenes de los ítems clásicos de Roblox (gear y accesorios
	-- hechos por Roblox): la miniatura del catálogo, con fondo transparente. No hay
	-- nada que subir ni pagar. (Antes: Linterna 75189748428265, Mapa 85274361470854,
	-- MapaActualizado 130823752945916, Llave 129444857081036, LlavePersonal
	-- 71967195785416, Escudo 93048452963760.)
	Linterna = "rbxthumb://type=Asset&id=116040770&w=420&h=420", -- gear "Flashlight"
	Mapa = "rbxthumb://type=Asset&id=125013830&w=420&h=420", -- gear "Sevenless' Scroll"
	MapaActualizado = "rbxthumb://type=Asset&id=14864611&w=420&h=420", -- gear "Compass"
	Llave = "rbxthumb://type=Asset&id=2506343663&w=420&h=420", -- "Skeleton Back Key"
	LlavePersonal = "rbxthumb://type=Asset&id=1016142422&w=420&h=420", -- "Golden Wind-Up Key"
	Escudo = "rbxthumb://type=Asset&id=2257540882&w=420&h=420", -- "Redcliff Back Shield"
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
	entidadCrujido = { -- sonidos/entidades/creak1..3.ogg
		ids = {
			"rbxassetid://127002215606577",
			"rbxassetid://102925731707174",
			"rbxassetid://107250668221046",
		},
		volume = 0.35,
		rate = { 0.55, 0.75 },
	},
}

-- ─────────────────────────────────────────────────────────────
-- BOB, el ojo (STALKER de la web)
-- Aparece DETRÁS tuyo. Si no lo mirás se acerca; si lo mirás (S) se queda
-- quieto; si lo mirás con la linterna prendida se deshace. Si llega, te atrapa.
-- ─────────────────────────────────────────────────────────────
Config.BOB = {
	MIN_STEPS = 100,
	COOLDOWN = { 20, 45 }, -- segundos entre apariciones (se acorta con la tensión)
	START_DISTANCE = 6, -- casillas detrás tuyo
	KILL_DISTANCE = 0.7,
	SPEED = 0.28, -- casillas por segundo (+0.12 con la tensión al máximo)
	WIDTH = 1.05, -- en alturas de pared (como la web)
	FADE_OUT = 0.9,
	STRIPS = 24, -- tiras en las que se deshace (120 px / 24 = 5 px cada una)
	-- hoja de cuadros: 39 cuadros de 120x96 en 8 columnas (ojo ya recortado)
	SHEET = { frames = 39, columns = 8, w = 120, h = 96, frameMs = 100 },
	IMAGE = "rbxassetid://133104211731528", -- con el borde difuminado
	SCARE_IMAGE = "rbxassetid://91840268954950", -- sin difuminar (para el susto)
	SOUNDS = {
		Suspiro = "rbxassetid://113488664978605",
		Parpadeo = "rbxassetid://71452345640591",
		Latido = "rbxassetid://96884172353656",
		Desaparecer = "rbxassetid://121025073992605",
		-- "Jumpscare sound" (Tienda de creadores, gratis): golpe a 0,2 s, muy fuerte 2 s.
		-- Antes: "Eyes Scream Horror Hit" de APM (9041752524)
		Susto = "rbxassetid://139162107746216",
		Retumbo = "rbxassetid://104786745056123", -- bucle: 47 + 49,5 Hz a 0,45
		Chillido = "rbxassetid://134836797904802", -- bucle: 1700 Hz a 0,5 con temblor
		Respiracion = "rbxassetid://92321976412239", -- bucle: grabado x1,279
	},
	SCARE_DURATION = 2.1,
}

-- ─────────────────────────────────────────────────────────────
-- ENTIDADES DE LOS HUECOS (ENTITY_TYPES de la web)
-- Aparecen en un hueco unos pasos adelante. Mirarlas sin luz mucho tiempo, o
-- quedarse quieto al lado de su hueco, hace que te atrapen. Con la linterna,
-- mirarlas las deshace.
-- ─────────────────────────────────────────────────────────────
Config.ENTITY = {
	MIN_STEPS = 12,
	COOLDOWN = { 14, 30 },
	GAZE_LIMIT = 1.3,
	LINGER_LIMIT = 3.5,
	FADE_OUT = 0.9,
	STRIPS = 32,
}

Config.ENTITY_TYPES = {
	-- La Muñeca. En Roblox usa la foto de una muñeca antigua (CC0, ver
	-- roblox/imagenes/LEEME.txt): la cara de la web tiene sangre y Roblox la rechazó.
	muneca = {
		height = 0.55, -- en alturas de pared
		elevation = 0.3,
		sprite = { w = 512, h = 512 }, -- tamaño de la imagen difuminada
		scareStyle = "muneca",
		look = "oscura", -- "oscura" o "clara"
		looks = {
			oscura = { -- muneca_vidriera_03.jpg
				image = "rbxassetid://84671131386736",
				scare = "rbxassetid://74008131035138",
				negative = "rbxassetid://139522906180734",
			},
			clara = { -- muneca_vidriera_01.jpg
				image = "rbxassetid://126597039768650",
				scare = "rbxassetid://82982996795515",
				negative = "rbxassetid://108406662941819",
			},
		},
		-- "Evil Scary Jumpscare" (Tienda de creadores, gratis): golpe a 0,1 s, muy fuerte 2 s.
		-- Antes: "scream_06" (82821085221067)
		scareSound = "rbxassetid://126438019515433",
		scareVolume = 1.0,
		scareDuration = 2.2,
		sounds = {
			Nota = "rbxassetid://97346573740127", -- caja de música: La 440 Hz
			Risitas = {
				"rbxassetid://90690576231743",
				"rbxassetid://116774654910590",
				"rbxassetid://122720603494775",
			},
			Castaneteo = "rbxassetid://129959306918427", -- bucle (pulsos a 18 Hz)
			Pitido = "rbxassetid://119842035921541", -- bucle: 4186 + 4199 Hz a 0,45
		},
		-- notas MIDI de la caja de música
		melody = { 76, 79, 81, 79, 76, 72, 74, 76, 74, 71, 67, 69, 71, 72, 71, 69 },
	},
	-- Boba (imagenes/Entidad2.png; en el código de la web se llama "sombra")
	sombra = {
		height = 0.95,
		elevation = 0.0,
		sprite = { w = 410, h = 512 },
		scareStyle = "sombra",
		look = "normal",
		looks = {
			normal = {
				image = "rbxassetid://131144329425453", -- Entidad2.png difuminada
				scare = "rbxassetid://123860269921246", -- Entidad2.png tal cual
			},
		},
		-- "Loud Jumpscare Sound" (Tienda de creadores, gratis): golpe a 0,3 s y fuerte
		-- durante 4 s. Antes: "demonic-woman-scream" (77407468520162)
		scareSound = "rbxassetid://87688676927121",
		scareVolume = 1.0,
		scareDuration = 3.0,
		scareHit = 0.3, -- cuándo el ojo tapa la pantalla (el golpe del grito)
		scareEye = { 0.53, 0.37 }, -- dónde está el ojo en la imagen
		sounds = {
			Respiracion = "rbxassetid://121299236491337", -- bucle: grabado x1,961
			Retumbo = "rbxassetid://74212439893823", -- bucle: 32 + 35,5 Hz a 0,45
			Estertor = "rbxassetid://109237746967423", -- bucle: 24 Hz, grabado x1,758
			Acorde = "rbxassetid://93880633764114", -- bucle de 20 s, grabado x0,292
		},
	},
}
Config.ENTITY_POOL = { "muneca", "sombra" }

-- ─────────────────────────────────────────────────────────────
-- EL OBSERVADOR (WATCHER de la web): no mata, solo incomoda. Se asoma desde
-- un hueco IZQUIERDO, lejos, susurra "I see you" y vuelve a esconderse.
-- ─────────────────────────────────────────────────────────────
Config.OBSERVADOR = {
	MIN_STEPS = 20,
	COOLDOWN = { 25, 55 },
	DISTANCE = { 5, 9 }, -- casillas adelante
	HIDE_DISTANCE = 3, -- si te acercás a menos de esto, se esconde
	HEIGHT = 1.0, -- en alturas de pared
	FACE_FRACTION = 0.38, -- parte de la imagen que ocupa la media cara
	IMAGE = "rbxassetid://71780579490477", -- imagenes/Observador.png (288x512)
	SPRITE = { w = 288, h = 512 },
	SOUNDS = {
		Viento = "rbxassetid://129903752707995", -- bucle de 7,69 s (silbido con vaivén)
		Pitido = "rbxassetid://122158552670747", -- bucle: 5200 + 5207 Hz a 0,035
		Susurro = "rbxassetid://105133915606767", -- "I see you" al oído
		Eco = "rbxassetid://135809205165837", -- su eco, desde donde está él
	},
}

-- ─────────────────────────────────────────────────────────────
-- EL CORREDOR (RUNNER de la web): desde el paso 600 se oyen, muy lejos
-- adelante, pasos de alguien que viene corriendo. A los 10 s llega. Solo se
-- salva quien se esconde en un hueco (mirarlo con A / D y apretar C).
-- ─────────────────────────────────────────────────────────────
Config.CORREDOR = {
	MIN_STEPS = 600,
	COOLDOWN = { 45, 90 },
	WARNING = 10, -- segundos hasta que llega
	START_AHEAD = 32, -- casillas adelante donde arranca
	HEIGHT = 1.05,
	ELEVATION = 0.12,
	-- hoja de cuadros a la mitad del tamaño de la web (Roblox no acepta más de 1024 px)
	SHEET = { frames = 16, columns = 4, w = 249, h = 200, frameMs = 80 },
	IMAGE = "rbxassetid://105041035325595",
	NEGATIVE = "rbxassetid://104090278986005",
	-- El grito de la web (sonidos/sustos/corredor.mp3) fue marcado por Roblox
	-- como infracción: no se usa. Va un jumpscare gratis de la Tienda de creadores
	-- ("Backrooms Monster Lifeform Jumpscare"): golpe a 0,1 s, muy fuerte casi 5 s.
	-- Antes: "blood-curdling horror scream" (132560717714270)
	SCARE_SOUND = "rbxassetid://130990524400761",
	SCARE_VOLUME = 1.0,
	SCARE_HIT = 0.12,
	SCARE_DURATION = 4.6,
	SOUNDS = {
		Pasos = { -- sonidos/corredor/footstep00..09.ogg
			"rbxassetid://73210051838908",
			"rbxassetid://133075893691934",
			"rbxassetid://74576686696192",
			"rbxassetid://124809828274731",
			"rbxassetid://78476559504561",
			"rbxassetid://111777925062414",
			"rbxassetid://91867950149841",
			"rbxassetid://71409365778856",
			"rbxassetid://103414419978298",
			"rbxassetid://133980465639354",
		},
		Pisoton = "rbxassetid://94935955141683", -- golpe grave (volumen 1)
		Jadeo = "rbxassetid://132014338322384", -- "hh" (volumen 1)
		Retumbo = "rbxassetid://119735411830987", -- bucle: sierra 36 Hz (volumen 1)
		Balbuceos = {
			"rbxassetid://129177799678517",
			"rbxassetid://115995894088905",
			"rbxassetid://136133734250440",
			"rbxassetid://121502157601866",
			"rbxassetid://99826089452627",
			"rbxassetid://111350600354793",
		},
		Huesos = { -- ráfagas de crujidos (grabadas a 0,5)
			"rbxassetid://124727795285356",
			"rbxassetid://70706588343460",
			"rbxassetid://101407062170174",
		},
		Pasa = "rbxassetid://129864242848864", -- cuando pasa al lado tuyo escondido
	},
}

-- ─────────────────────────────────────────────────────────────
-- EL NIÑO (KID de la web): no mata, solo incomoda. Cruza el pasillo a lo lejos
-- de un hueco al de enfrente, se detiene a mirarte y sigue.
-- ─────────────────────────────────────────────────────────────
Config.NINO = {
	MIN_STEPS = 40,
	CHANCE = 0.25, -- cada cruce de huecos a la distancia justa se sortea una vez
	COOLDOWN = { 45, 90 },
	DISTANCE = { 4, 7 },
	SPEED = 0.7, -- casillas por segundo
	PAUSE = 1.3, -- segundos quieto en el medio
	HEIGHT = 0.7, -- en alturas de pared
	SHEET = { frames = 14, columns = 4, w = 220, h = 223, frameMs = 100, stepFrames = { 3, 10 } },
	IMAGE = "rbxassetid://87042470822423", -- mira a la izquierda (como el GIF)
	IMAGE_MIRROR = "rbxassetid://113570164891578", -- espejada: va a la derecha
	SOUNDS = { -- todo grabado de la web con su eco de pasillo
		Tarareos = { "rbxassetid://139939499790972", "rbxassetid://75712560492149", "rbxassetid://129887758764277" },
		Risitas = { "rbxassetid://136259983422017", "rbxassetid://128753747264062", "rbxassetid://80706347879725" },
		Carcajada = "rbxassetid://79623042086973",
	},
}

-- ─────────────────────────────────────────────────────────────
-- ALUCINACIONES (HALLUCINATIONS de la web): desde el paso 200, una cara al
-- fondo del pasillo parpadea en la oscuridad y de golpe se te tira encima.
-- No matan.
-- ─────────────────────────────────────────────────────────────
Config.ALUCINACION = {
	MIN_STEPS = 200,
	COOLDOWN = { 70, 150 },
	OMEN = { 2.2, 4.0 }, -- segundos al fondo antes de atacar
	DISTANCE = 8,
	SIZE = 0.8, -- alto de la cara al fondo (alturas de pared)
	ATTACK = 0.62,
	AFTER = 1.4,
	IMAGE = "rbxassetid://92931828566636", -- imagenes/alucin1_recorte.png (208x288)
	ASPECT = 208 / 288,
	SOUNDS = {
		Presagio = "rbxassetid://134325162323130", -- zumbido + susurros
		-- "Jumpscare" (Tienda de creadores, gratis): golpe a 0,1 s, muy fuerte el primer segundo.
		-- Antes: "Rising Fear Hit 1" de APM (1841353894)
		Ataque = "rbxassetid://131082829387722",
	},
}

-- ─────────────────────────────────────────────────────────────
-- EL ASALTADOR: desde el paso 1250 se asoma de golpe desde un hueco de
-- adelante. Tenés 5 s para empezar a alumbrarlo y 3 s seguidos para echarlo.
-- ─────────────────────────────────────────────────────────────
Config.ASALTADOR = {
	MIN_STEPS = 1250,
	COOLDOWN = { 45, 90 },
	DEADLINE = 5,
	LIGHT_NEEDED = 3,
	DISTANCE = { 2, 4 },
	HEIGHT = 0.8,
	POP = 0.45,
	-- 108 cuadros a la mitad (110x83) en 9 columnas
	SHEET = { frames = 108, columns = 9, w = 110, h = 83, frameMs = 100 },
	IMAGE = "rbxassetid://82567746262795",
	SOUNDS = {
		Pop = "rbxassetid://117878615867519",
		Espera = "rbxassetid://139316292556756", -- tono que sube + risa ronca (8 s)
		-- "jumpscare sound (LOUD)" (Tienda de creadores, gratis): golpe a 0,1 s, fuerte 2 s.
		-- Antes: "horror female scream wet" (93232280469148)
		Grito = "rbxassetid://126467167320450",
	},
	SCARE_DURATION = 2.2,
}

-- ─────────────────────────────────────────────────────────────
-- EL MANIQUÍ EN EL PASILLO (desde el paso 1500): se asoma desde un hueco,
-- con un travelling de cámara, y te ofrece un escudo. En Roblox es 3D de
-- verdad, armado con piezas igual que el modelo de la web.
-- ─────────────────────────────────────────────────────────────
Config.MANIQUI = {
	MIN_STEPS = 1500,
	COOLDOWN = { 240, 480 },
	CHANCE = 0.2,
	DISTANCE = { 2, 2 },
	SCALE = 1.15, -- el modelo mide en "alturas de pared"
	ZOOM_TIME = 1.9,
	FACE = "rbxassetid://113563938026475", -- la cara dibujada con fibra (256x352)
	SOUNDS = {
		Crujidos = { "rbxassetid://110659980559859", "rbxassetid://107319169695766", "rbxassetid://85715510086831" },
		Campana = "rbxassetid://98113012111444",
		Risa = "rbxassetid://116203389132093",
		Voz = "rbxassetid://79460242689938", -- clic grave por cada par de letras
	},
}

-- Lo que dice (VENDOR_TALK de la web, partes del pasillo)
Config.MANIQUI_TALK = {
	pasillo = {
		lines = { "……こんばんは :)", "迷っていますか？", "助けが 必要ですか？" },
		choices = { { "はい", "pasilloSi" }, { "いいえ", "pasilloNo" } },
	},
	pasilloSi = {
		lines = {
			"わかりました :)",
			{ text = "どうぞ。 盾です。", give = "escudo" },
			"一度だけ あなたを 守ってくれます。",
			"では…… 幸運を :)",
		},
	},
	pasilloNo = { lines = { "そうですか。", { text = "幸運を 祈ります :)", jerk = 0.35 } } },
	pasilloYa = {
		lines = { { text = "ふふ…… ふふふ :)", laugh = true }, "もう 盾を 持っていますね。", "……では、 もう一度。 幸運を :)" },
	},
}

-- El vendedor de la tienda (VENDOR_TALK de la web)
Config.MANIQUI_TALK.saludo = {
	lines = { "……いらっしゃいませ。", "ゆっくり 見ていってください :)", "時間は たくさん ありますから。" },
	choices = { { "奥の扉の 鍵は ある？", "llave" }, { "なんでもない", "nada" } },
}
Config.MANIQUI_TALK.saludoOtra = { lines = { "……おかえりなさい :)" }, choices = Config.MANIQUI_TALK.saludo.choices }
Config.MANIQUI_TALK.nada = { lines = { "そうですか :)" } }
Config.MANIQUI_TALK.llave = {
	lines = { "奥の扉……？", { text = "あそこには 何も ありませんよ。", jerk = 0.5 }, "……", "本当に 見たいのですか？" },
	choices = { { "見たい", "dar" }, { "やめておく", "nada2" } },
}
Config.MANIQUI_TALK.nada2 = { lines = { "それがいい :)" } }
Config.MANIQUI_TALK.dar = {
	lines = {
		"わかりました。",
		{ text = "どうぞ。 従業員の鍵です。", give = "llaveStaff" },
		"中のものには 触らないでくださいね。",
		{ text = "みんな そう 言われたのに :)", jerk = 0.62 },
	},
}
Config.MANIQUI_TALK.visto = { lines = { { text = "……見ましたね :)", jerk = 0.4 }, "大丈夫。", "まだ 決まっていません。" } }
Config.VENDOR_SMALLTALK = {
	"まだ 何か？ :)",
	"奥は 寒いでしょう :)",
	"あなたの顔、 いい顔ですね :)",
	"動いていませんよ。 ずっと ここに いました :)",
	"外は 長いでしょう。 ここに いれば いいのに :)",
}

-- ─────────────────────────────────────────────────────────────
-- LA PUERTA DEL PASO 1000 Y LA TIENDA
-- ─────────────────────────────────────────────────────────────
Config.PUERTA = {
	CARA = "rbxassetid://78462102102933", -- puerta_abierta.png: la pared con el marco (1024)
	HOJA = "rbxassetid://85780296191034", -- puerta_hoja.png: la hoja que se abre
	CERRADA = "rbxassetid://117891173271312", -- puerta_cerrada.png: vista desde atrás, ya cerrada
	-- dónde está la hoja en la cara de la pared (fracciones del ancho y alto)
	HOJA_RECT = { x = 0.4227, y = 0.1233, w = 0.1538, h = 0.8622 },
	OPEN_ANGLE = math.rad(100),
	SOUNDS = {
		Cerradura = "rbxassetid://100853787684762",
		Luz = "rbxassetid://106687286363196", -- acorde brillante mientras entra la luz
		Condena = "rbxassetid://132815404115959", -- sin llave: zumbido que sube y latidos
	},
}
Config.TIENDA = {
	REST_SECONDS = 180,
	ORIGIN = Vector3.new(0, 0, -4000), -- la tienda se arma lejos del pasillo
	MAP = {
		"#####X#####", -- X: puerta de chapa "SOLO PERSONAL"
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#.........#",
		"#####E#####", -- E: puerta de salida "EXIT"
	},
	START = { x = 5.5, y = 6.2, angle = -math.pi / 2 },
	EXIT = { x = 5.5, y = 7.0 },
	VENDOR = { x = 1.7, y = 4.8 },
	STOCK = {
		{ type = "linterna", x = 4.5, y = 3.6 },
		{ type = "mapaPlus", x = 5.5, y = 3.0 },
		{ type = "mapa", x = 6.5, y = 3.6 },
	},
	MOVE_SPEED = 2.2, -- casillas por segundo
	TURN_SPEED = 2.4, -- radianes por segundo
	PLAYER_RADIUS = 0.22,
	TEXTURES = {
		tiles = "rbxassetid://129227069747938",
		tilesDamaged = "rbxassetid://139347822191568",
		concrete = "rbxassetid://76485139922196",
		concreteConduit = "rbxassetid://119397231830129",
		concretePoster = "rbxassetid://81988365237889",
		backDoor = "rbxassetid://94220353075712",
		exitDoor = "rbxassetid://74966969712944",
		piso = "rbxassetid://87987907518830",
		techo = "rbxassetid://70705135097920",
	},
	ETIQUETAS = { -- carteles de precio y etiquetas de los objetos (decal=N)
		"rbxassetid://108299221800238",
		"rbxassetid://73379783012829",
		"rbxassetid://100829073331197",
		"rbxassetid://71504130298315",
		"rbxassetid://86142168727816",
		"rbxassetid://109822177783979",
	},
	ACORDES = { -- Do, La menor, Fa, Sol: uno cada 4 s (la música tranquila de la web)
		"rbxassetid://101150794512916",
		"rbxassetid://71899284434984",
		"rbxassetid://103249529890271",
		"rbxassetid://83756320170831",
	},
	ACORDE_VOLUME = 0.11,
	-- cinemática de entrada: [x, y, ángulo] de / a, o mirando a un punto, o girando alrededor
	INTRO = {
		{ dur = 3.6, from = { 5.5, 6.4, -2.5 }, to = { 5.5, 6.2, -0.65 } },
		{ dur = 3.0, from = { 8.6, 6.3, -2.95 }, to = { 8.1, 5.9, -2.3 } },
		{ dur = 3.2, from = { 6.6, 4.7, 0 }, to = { 4.4, 4.7, 0 }, look = { 5.5, 3.2 } },
		{ dur = 2.8, from = { 9.3, 1.4, 2.05 }, to = { 9.1, 1.6, 2.55 } },
		{ dur = 3.0, from = { 4.0, 2.2, 0 }, to = { 4.9, 1.6, 0 }, look = { 5.5, 0.0 } },
		{ dur = 3.8, orbit = { x = 1.7, y = 4.8, r = 1.3, a0 = -0.95, a1 = -0.15 } },
		{ dur = 4.2, from = { 3.15, 4.8, math.pi }, to = { 2.65, 4.8, math.pi } },
	},
	INTRO_CUT = 0.28,
	STAFF_DOOR = { x = 5.5, y = 1.0 }, -- cara de la puerta "SOLO PERSONAL", desde la tienda
	-- los cajones con los multiplicadores (solo en las visitas de descanso)
	BOOST_STOCK = {
		{ type = "boost3", x = 4.0, y = 4.75 },
		{ type = "boost4", x = 5.5, y = 4.75 },
		{ type = "boost5", x = 7.0, y = 4.75 },
	},
}

-- La habitación de solo personal (detrás de la puerta X de la tienda)
Config.TRASTIENDA = {
	ORIGIN = Config.TIENDA.ORIGIN + Vector3.new(0, 0, 300),
	MAP = {
		"#####",
		"#...#",
		"#...#",
		"#...#",
		"##X##", -- X: la puerta, vista desde adentro
	},
	START = { x = 2.5, y = 3.45, angle = -math.pi / 2 },
	DOOR = { x = 2.5, y = 4.0 },
	-- lo que se mira de cerca (E): el texto de cada objeto (BACK_PROPS de la web)
	PROPS = {
		[0] = { "マネキンの頭が 箱いっぱい。", "どれも 同じ顔が 手で 描かれている :)", "ひとつだけ、 泣き顔が 塗りつぶされている。" },
		[1] = { "顔のない マネキン。", "首の札に 「次」 と 書いてある。", "……背の高さが あなたと 同じだ。" },
		[2] = { "タイムカードが 何十枚も。", "名前は 全部 黒く 塗りつぶされている。", "一番新しい 一枚だけ 名前がない。 打刻： 1000歩。" },
		[3] = { "電池の切れた 懐中電灯の山。", "片方だけの靴、 割れた眼鏡。", "前の 客たちの ものだろうか。" },
		[4] = { "店員の規則", "一、 客には いつも 笑顔で。", "二、 客を 外に 出さないこと。", "三、 新しい顔が 決まるまで 待つこと :)" },
		[5] = { "廊下の写真が 何十枚も 貼ってある。", "どの写真にも 奥に 小さな 人影。", "一番新しい 一枚には…… あなたの 背中が 写っている。" },
	},
}

-- ─────────────────────────────────────────────────────────────
-- PAREDES ESPECIALES Y EVENTOS (todo dibujado o sintetizado por código; sin sangre)
-- ─────────────────────────────────────────────────────────────
-- Bloques de pared con ojos animados (desde el paso 300; cada vez más)
Config.OJOS = {
	IMAGE = "rbxassetid://125811659152756", -- 41 cuadros de 128x136, 8 columnas
	SHEET = { w = 128, h = 136, columns = 8, frames = 41, frameMs = 100 },
	START_STEP = 300,
	CHANCE_START = 0.12,
	CHANCE_MAX = 0.4,
	CHANCE_RAMP = 400,
}
-- Huecos con el círculo de ojos (desde el paso 250). No mata.
Config.CIRCULO = {
	IMAGES = { "rbxassetid://75465504703675", "rbxassetid://93348931387067" }, -- 16 cuadros de 256 cada una (4x4)
	FRAMES = 32,
	FRAME_MS = 50,
	START_STEP = 250,
	CHANCE = 0.12,
	HEAR = 7,
	SOUNDS = {
		Zumbido = "rbxassetid://82799335904515", -- bucle normalizado (x5,24)
		ZUMBIDO_K = 5.24,
		Parpadeos = { "rbxassetid://96186492490174", "rbxassetid://134376563054827", "rbxassetid://126393095421137" },
		PARPADEO_K = 16,
	},
}
-- Pared "help": una silueta sin cara detrás de un vidrio empañado que golpea para
-- salir (reemplaza el GIF de la web, que tenía una cara gritando sobre rojo)
Config.HELP = {
	IMAGE = "rbxassetid://123543727794297", -- 4 cuadros de 256x320 en fila
	SHEET = { w = 256, h = 320, frames = 4, frameMs = 50, hitFrame = 2 },
	GRIETAS = "rbxassetid://131486946060152", -- 4 etapas del vidrio rajado (transparentes)
	ROTA = "rbxassetid://135806927403105", -- sin vidrio: la figura quieta con el brazo afuera
	START_STEP = 1100,
	CHANCE = 0.006,
	HEAR = 11,
	BREAK_CHANCE = 0.035,
	BREAK_DISTANCE = 4.5,
	BREAK_KNOCKS = 13,
	STARE_SECONDS = 15, -- mirarla de frente tanto tiempo: pestañeás
	SOUNDS = {
		Golpes = { "rbxassetid://94070671758839", "rbxassetid://133250880927643", "rbxassetid://87740389590422" },
		Raja = { "rbxassetid://138546126362327", "rbxassetid://72449011819529" },
		Estalla = "rbxassetid://115367410163519",
		Respiracion = "rbxassetid://123227279636839", -- normalizada (x9,9)
		RESPIRACION_K = 9.9,
	},
}
-- Pared del gatito bebé (rarísima). Los maullidos son sintetizados.
Config.GATITO = {
	IMAGE = "rbxassetid://97048896798172",
	CHANCE = 0.0005,
	HEAR = 12,
	-- Maullidos de gatos de verdad, públicos y gratis en la Tienda de creadores
	-- (antes eran los sintetizados de la web: 118143670176280, 115709912603395,
	-- 123876455920187, 101127945821387, 125050430534007)
	MAULLIDOS = {
		{ id = "rbxassetid://134699420140804", len = 0.86 }, -- "cat-meow short"
		{ id = "rbxassetid://136138461897866", len = 1.22 }, -- "Cat Meow"
		{ id = "rbxassetid://126490792075332", len = 1.0 }, -- "cat purr meow 1"
		{ id = "rbxassetid://83535348088908", len = 0.74 }, -- "cat meow"
		{ id = "rbxassetid://122027456708472", len = 0.89 }, -- "cat's meow"
	},
	MAULLIDO_K = 1.0, -- (los viejos venían amplificados x1,45)
}
-- Temblor (desde el paso 1600)
Config.TEMBLOR = {
	STEP = 1600,
	DURATION = 6,
	COOLDOWN = { 120, 240 },
	CHANCE = 0.25,
	SOUND = "rbxassetid://119449908824896",
}
-- Tensión final (pasos 950 a 1000)
Config.TENSION = {
	START_STEP = 950,
	TEXTS = { "見ているよ", "うしろにいる", "ふりむくな", "ずっとここにいた", "もうここにいる", "あるきつづけて", "なぜもどってきた", "いれて", "もうすぐそこ", "もうおそい" },
	-- frases en tiza blanca (4 por hoja de 1024, en 2x2)
	FRASES = { "rbxassetid://124735703407624", "rbxassetid://105438276652262", "rbxassetid://122707054966248" },
	SOUNDS = {
		Baja = "rbxassetid://116731183609051", -- zumbido en bucle (nivel 0,25)
		Alta = "rbxassetid://98129288396683", -- zumbido en bucle (nivel 1)
		Latido = "rbxassetid://121869414728922",
		Susurros = { "rbxassetid://70542448283218", "rbxassetid://134582530168797", "rbxassetid://78557556791790", "rbxassetid://86134568822216" },
		SUSURRO_K = 20,
		Golpes = { "rbxassetid://106946202663463", "rbxassetid://127996402585267" },
	},
}
-- Aviso cuando hay 4 entidades o más a la vez
Config.AVISO = {
	MIN = 4,
	COOLDOWN = 25,
	IMAGE = "rbxassetid://112646004017455", -- triángulo amarillo dibujado por código
	SOUND = "rbxassetid://95485651133730",
}
-- Batería de la linterna (después de los 1000 pasos)
Config.BATERIA = {
	MAX = 10,
	COOLDOWN = 5,
	REGEN = 1,
	CARD_SECONDS = 8,
	SOUNDS = {
		Aviso = "rbxassetid://111016794580548",
		Lista = "rbxassetid://72878229316533",
		Vacia = "rbxassetid://126245375930233",
	},
}
-- Sonido ambiente (sintetizado: la web usa grabaciones; acá todo hecho por código)
Config.AMBIENTE = {
	cueva = { id = "rbxassetid://71485031514866", volume = 0.22 },
	viento = { id = "rbxassetid://101375413294785", volume = 0.2 },
	silbido = { id = "rbxassetid://92899747570977", volume = 0.14 },
	fondo = { id = "rbxassetid://101395301904397", volume = 0.12 },
}

-- ─────────────────────────────────────────────────────────────
-- ENTIDADES NUEVAS (solo en Roblox). Imágenes y sonidos gratis de la Tienda de
-- creadores (revisados: sin sangre). Los sonidos de presencia son de Pro Sound
-- Effects, la librería con licencia que Roblox da para cualquier juego.
-- ─────────────────────────────────────────────────────────────
Config.NUEVAS = {
	-- La Novia: camina hacia vos por el pasillo. Alumbrala 2 s seguidos para deshacerla.
	novia = {
		MIN_STEPS = 350,
		COOLDOWN = { 70, 140 },
		IMAGE = "rbxassetid://18762040705", -- fantasma con velo (decal 18762040728)
		HEIGHT = 2.1, -- alto en alturas de pared (más alta que las paredes)
		ASPECT = 1, -- ancho / alto de la imagen
		START = 7, -- casillas adelante (dentro de lo que se ve)
		SPEED = 0.8, -- casillas por segundo
		LIGHT_NEEDED = 2.0,
		LIGHT_RANGE = 6, -- (más cerca que la oscuridad: hay que verla para alumbrarla)
		KILL = 0.7,
		SOUNDS = {
			Presencia = "rbxassetid://9114170124", -- susurros y lamentos (Pro Sound Effects)
			Aparicion = "rbxassetid://9043346336", -- "HORROR SCREAM 14" (APM, Horror Tools)
		},
		COLOR = Color3.fromRGB(110, 150, 255), -- el aviso en los bordes de la pantalla
		SCARE = "rbxassetid://79670392047363", -- "Scary Loud Horror Scream"
		SCARE_DURATION = 2.4,
		HINT = "……照らして",
	},
	-- El Colgado: se lo ve siempre a lo lejos, adelante, bajando del techo cabeza abajo.
	-- Nunca lo alcanzás (se mantiene a DISTANCE casillas). Si toca el piso y no estás
	-- escondido en un hueco, te mata.
	colgado = {
		MIN_STEPS = 550,
		COOLDOWN = { 80, 160 },
		IMAGE = "rbxassetid://9586201283", -- niña de pelo largo (decal 9586201292)
		HEIGHT = 3.0,
		ASPECT = 420 / 256,
		DISTANCE = 6, -- casillas adelante: lejos, pero bien a la vista
		FALL = 8, -- segundos desde que asoma del techo hasta que toca el piso
		NICHE_RANGE = 12, -- solo aparece si hay un hueco libre a esta distancia como mucho
		SOUNDS = {
			Presencia = "rbxassetid://9118714001", -- sogas que crujen (Pro Sound Effects)
			Risa = "rbxassetid://9114571613", -- risita (cuando no te encuentra)
			Aparicion = "rbxassetid://9043344382", -- "REVERSE NOISE HARD END 26" (APM, Horror Tools)
		},
		COLOR = Color3.fromRGB(150, 0, 0),
		SCARE = "rbxassetid://107706274016838", -- "jumpscare LOUD"
		SCARE_DURATION = 2.0,
		HINT = "……隠れて",
	},
	-- El del Hueco: una sonrisa espera en un hueco de adelante. Pará a su lado y
	-- alumbrala 1 s antes de pasar; si pasás de largo o tardás, te agarra.
	hueco = {
		MIN_STEPS = 250,
		COOLDOWN = { 50, 110 },
		-- "scary face png" (Tienda de creadores, gratis, fondo transparente): ojos humanos
		-- muy abiertos y una sonrisa de dientes, flotando en la oscuridad (sin sangre).
		-- Antes: 1510958380 (sonrisa de dientes dibujada)
		IMAGE = "rbxthumb://type=Asset&id=16810110096&w=420&h=420",
		HEIGHT = 0.95,
		ASPECT = 1,
		DISTANCE = { 4, 8 },
		GRAB_TIME = 2.4,
		LIGHT_NEEDED = 1.0,
		SOUNDS = {
			Risas = { "rbxassetid://9114571307", "rbxassetid://9114571613", "rbxassetid://9114571144" },
			Aparicion = "rbxassetid://9043347318", -- "DISTURBED WHISPERS 09": susurra "someone is here" (APM)
		},
		COLOR = Color3.fromRGB(255, 240, 180),
		SCARE = "rbxassetid://116969678101231", -- "Raging Scream Horror"
		SCARE_DURATION = 2.2,
		HINT = "……通り過ぎる前に照らして",
	},
	-- El Oyente: viene despacio por detrás, respirando. Escondete en un hueco con la
	-- linterna APAGADA hasta que pase: si ve la luz, te encuentra.
	oyente = {
		MIN_STEPS = 800,
		COOLDOWN = { 90, 180 },
		IMAGE = "rbxassetid://103604784338335", -- ojos y sonrisa (decal 114420231235202)
		HEIGHT = 0.7,
		ASPECT = 1,
		START_BEHIND = 14,
		SPEED = 1.5,
		SOUNDS = {
			Presencia = "rbxassetid://9120494464", -- respiración lenta y honda (Pro Sound Effects)
			Pasa = "rbxassetid://9113586280", -- un soplido al pasar
			Aparicion = "rbxassetid://9043350339", -- "HORROR BREATH OUT 10" (APM, Horror Tools)
		},
		COLOR = Color3.fromRGB(120, 0, 30),
		SCARE = "rbxassetid://132287165710104", -- "Monster Jumpscare"
		SCARE_DURATION = 2.0,
		HINT = "……隠れて。明かりは消して",
	},
	-- La Devoradora: se apaga todo y no podés caminar. Aparece de un lado o del otro
	-- (se oye su risa): mirá hacia ahí con la linterna en 1,6 s. Tres veces y se va.
	devoradora = {
		MIN_STEPS = 650,
		COOLDOWN = { 80, 160 },
		IMAGE = "rbxassetid://97223616903339", -- cara de sombra (decal 96879745657235)
		HEIGHT = 0.9,
		ASPECT = 1,
		ROUNDS = 3,
		REACT = 1.6,
		GAP = { 1.2, 2.5 },
		SOUNDS = {
			Presencia = "rbxassetid://9114353038", -- zumbido oscuro (Pro Sound Effects)
			Aparece = "rbxassetid://9114571144", -- risita
			Aparicion = "rbxassetid://9043338954", -- "FEAR HIT 12" (APM, Horror Tools)
		},
		COLOR = Color3.fromRGB(110, 0, 170),
		SCARE = "rbxassetid://139354034524746", -- "HORROR_SCREAM_200"
		SCARE_DURATION = 2.2,
		HINT = "……声のする方を照らして",
	},
}
Config.NUEVAS_ORDER = { "hueco", "novia", "colgado", "devoradora", "oyente" }

-- Monedas: una por cada entidad que echás con la luz o frenás con el escudo
Config.MONEDAS = {
	ICON = "rbxassetid://89662831669760", -- "Shiny Gold Game Coin Icon" (decal 115455121657197)
	SOUND = "rbxassetid://130378474223829", -- "Coin Pickup - Daily Sounds" (sintetizado, sin IA)
}

-- ─────────────────────────────────────────────────────────────
-- OFERTAS: cada 500 pasos aparece una "ventana de error" para comprar con monedas
--   paso 500 (antes de la puerta): escudo y llave
--   desde el paso 1500: escudo (si no lo tenés) y un boost de pasos x2…x7 por 1 minuto
-- Los pasos se cuentan caminados de verdad (las casillas), así el boost no
-- adelanta las ventanas ni la dificultad.
-- ─────────────────────────────────────────────────────────────
Config.OFERTAS = {
	EVERY = 500,
	PRECIO = { escudo = 3, llave = 4 },
	BOOST_SECONDS = 60,
	-- el boost que se ofrece crece con la distancia: 1500 -> x2, 2000 -> x3 … 4000 -> x7
	BOOST_PRICE = { [2] = 3, [3] = 4, [4] = 5, [5] = 6, [6] = 7, [7] = 8 },
	SONIDO = "rbxassetid://9113085764", -- Alarm Buzzer 5 (Pro Sound Effects): zumbido de error
	GRACE = 4, -- segundos sin entidades nuevas después de cerrar la ventana
}

-- Más pasos, entidades más seguidas (pero siempre pasable): desde el paso 1000,
-- cada 1000 pasos caminados las esperas entre apariciones bajan un 8 %, con un
-- tope de 35 %. Con 2 entidades a la vez el aumento se frena a la mitad, y con
-- 3 no aparece ninguna nueva (como la presión de los huecos).
Config.AGRESIVIDAD = { DESDE = 1000, POR_MIL = 0.08, TOPE = 0.35 }

-- ─────────────────────────────────────────────────────────────
-- MENÚ
-- ─────────────────────────────────────────────────────────────
-- La tienda vuelve a aparecer como descanso (sin llave: ya está desbloqueada)
-- a estos pasos caminados. Adentro, además, los multiplicadores x3, x4 y x5 gratis.
Config.DESCANSOS = { 3000, 5000 }

Config.TITULO = "RUNSteps"

-- Sonidos del menú (Pro Sound Effects, librería con licencia de Roblox, gratis)
Config.MENU_SONIDOS = {
	-- de fondo, en loop: un tono metálico hueco y un retumbe grave
	Tono = { id = "rbxassetid://9114228148", volume = 0.28 }, -- Eerie Tone Metallic Swirling Tubular 2
	Retumbe = { id = "rbxassetid://9112795571", volume = 0.35 }, -- Hollow Rumble 2
	-- cada tanto, muy lejos, una risita (cada 18 a 40 s)
	Lejos = { id = "rbxassetid://9114571144", volume = 0.07, every = { 18, 40 } },
	Pasar = { id = "rbxassetid://9120300134", volume = 0.45 }, -- Typewriter Key 2 (al pasar por una opción)
	Elegir = { id = "rbxassetid://9120300066", volume = 0.6 }, -- Typewriter Key 1 (al hacer click)
	Jugar = { id = "rbxassetid://9120300236", volume = 0.7 }, -- Typewriter Key 3 (al empezar)
}

-- Donaciones: cada monto es un producto de desarrollador (crearlos es gratis).
-- A diferencia de un gamepass, un producto de desarrollador se puede comprar
-- todas las veces que se quiera: se puede donar el mismo monto una y otra vez.
-- (Creados en el panel de creador, con "Precios administrados" apagado para que
-- el monto sea el mismo en todos los países.)
Config.DONACIONES = {
	{ robux = 5, product = 3741792691 },
	{ robux = 10, product = 3741792801 },
	{ robux = 50, product = 3741792980 },
	{ robux = 100, product = 3741793136 },
	{ robux = 1000, product = 3741793243 },
	{ robux = 10000, product = 3741793299 },
	{ robux = 100000, product = 3741793357 },
	{ robux = 1000000, product = 3741793420 },
}

-- ─────────────────────────────────────────────────────────────
-- EL CARTEL (desde el paso 1700): luz roja, luz verde. Si avanzás en rojo,
-- 15 segundos sin poder moverte y una risa horrible.
-- ─────────────────────────────────────────────────────────────
Config.CARTEL = {
	MIN_STEPS = 1700,
	COOLDOWN = { 60, 150 },
	FIRST_DELAY = { 8, 30 },
	RED_TIME = { 3.5, 7 },
	FREEZE_SECONDS = 15,
	IMAGES = {
		Tabla = "rbxassetid://101341293479336", -- 360x520, hecha a mano
		LuzRoja = "rbxassetid://84427376144066",
		LuzRojaApagada = "rbxassetid://90626848698513",
		LuzVerde = "rbxassetid://115888809695886",
		LuzVerdeApagada = "rbxassetid://92354702350329",
		-- textos pintados a pincel (300x150), sin chorreaduras para que no parezcan sangre
		["動くな"] = "rbxassetid://75779557107587",
		["進め"] = "rbxassetid://129528513904726",
		["見ていた"] = "rbxassetid://92274912220027",
		["動けない"] = "rbxassetid://131674100280000",
	},
	SOUNDS = {
		Cae = "rbxassetid://94464591435347",
		Rojo = "rbxassetid://113067929495917", -- lamparita y tarareo (8 s)
		Tic = "rbxassetid://96849207178117",
		Verde = "rbxassetid://104309923575978",
		Sube = "rbxassetid://86721969148652",
		RisaFea = "rbxassetid://116878796626309",
		Risita = "rbxassetid://120502218739782",
	},
}

Config.STEPS_TO_MAX_TENSION = 300
Config.SHOP_CALM_COLUMNS = 40 -- antes de la puerta no aparecen entidades

-- Pantalla de muerte (frases de la web)
Config.DEATH_LINES = {
	muneca = { "ずっといっしょにあそぼう", "もうわたしのにんぎょう" },
	sombra = { "見てはいけなかった", "今度は彼女があなたを見ている" },
	ojo = { "ずっと後ろにいた", "一度も目を離さなかった" },
	corredor = { "隠れる場所はなかった", "息の音が聞こえた" },
	asaltador = { "照らすべきだった", "光は遅すぎた" },
	novia = { "ヴェールの下を見てしまった", "花嫁はあなたを選んだ" },
	colgado = { "上を見るべきだった", "縄はまだ揺れている" },
	hueco = { "笑い声は穴の中から", "照らさずに通り過ぎた" },
	oyente = { "光が見えた", "息を止めるべきだった" },
	devoradora = { "暗闇に食べられた", "目をそらした" },
}
Config.DEATH_SUBLINES = {
	"誰も探しに来ない。",
	"廊下はもうあなたを忘れた。",
	"あなたの居場所はここだ。",
	"もう出られない。",
}

-- Linterna (como la web)
Config.FLASHLIGHT_FOG_BONUS = 8 -- casillas extra de visibilidad
Config.FLASHLIGHT_RADIUS = 0.42 -- tamaño del haz (proporción de la pantalla)
Config.HUM_VOLUME = 0.03

-- Las miniaturas del catálogo (rbxthumb, 420x420) traen mucho borde vacío: en los
-- íconos 2D (inventario, ventana de compra, botones) se recorta el centro.
function Config.cropIcon(img: ImageLabel)
	if string.find(img.Image, "^rbxthumb") then
		img.ImageRectOffset = Vector2.new(70, 70)
		img.ImageRectSize = Vector2.new(280, 280)
	else
		img.ImageRectOffset = Vector2.zero
		img.ImageRectSize = Vector2.zero
	end
end

-- Objetos de los huecos (como ITEM_TYPES de la web)
-- worldWidth: ancho en "alturas de pared" (la web lo mide así)
Config.ITEMS = {
	linterna = {
		name = "懐中電灯",
		image = "Linterna",
		aspect = 1, -- (miniatura cuadrada)
		worldWidth = 0.45,
		minColumn = 6,
		respawnAhead = { 6, 18 },
		key = "F",
		hint = "Fで点ける",
	},
	mapa = {
		name = "地図",
		image = "Mapa",
		aspect = 1, -- (miniatura cuadrada)
		worldWidth = 0.45,
		minColumn = 45,
		maxColumn = 90,
		respawnAhead = { 25, 50 },
		needsLight = true, -- en la oscuridad: hay que mirar con la linterna
		key = "M",
		hint = "Mで見る",
	},
}
Config.ITEMS.escudo = {
	name = "盾",
	image = "Escudo",
	aspect = 1, -- (miniatura cuadrada)
	worldWidth = 0.45,
	minColumn = Config.DOOR_COL + 4, -- recién del otro lado de la puerta (después del paso 1000)
	maxColumn = Config.DOOR_COL + 40,
	respawnAhead = { 40, 80 },
	afterDoor = true,
	hint = "一度だけ 致命的な攻撃を防ぐ",
}
-- La llave abre la puerta del paso 1000 (aparece desde el paso 500, en la oscuridad)
Config.ITEMS.llave = {
	name = "鍵",
	image = "Llave",
	aspect = 1, -- (miniatura cuadrada)
	worldWidth = 0.42,
	minColumn = 501, -- paso 500
	maxColumn = 561,
	respawnAhead = { 18, 40 },
	maxSpawnColumn = Config.DOOR_COL - 4, -- nunca después de la puerta
	beforeDoor = true, -- deja de aparecer cuando la puerta ya se abrió
	needsLight = true,
	hint = "1000歩目の扉を開ける",
}
-- Solo en la tienda
Config.ITEMS.mapaPlus = {
	name = "最新の地図",
	image = "MapaActualizado",
	aspect = 1, -- (miniatura cuadrada)
	worldWidth = 0.45,
	shopOnly = true,
	key = "M",
	hint = "Mで見る：存在を赤く示す",
}
Config.ITEMS.llaveStaff = {
	name = "従業員の鍵",
	image = "LlavePersonal",
	aspect = 1, -- (miniatura cuadrada)
	worldWidth = 0.42,
	shopOnly = true,
	hint = "関係者以外立入禁止の扉",
}
-- Multiplicadores de pasos: gratis en la tienda de descanso (pasos 3000 y 5000).
-- Se activan al salir de la tienda (o cuando se acaba su tiempo), uno detrás
-- del otro, del más fuerte al más débil, 1 minuto cada uno.
for _, m in { 3, 4, 5 } do
	Config.ITEMS["boost" .. m] = {
		name = "歩数 x" .. m,
		badge = "x" .. m, -- se dibuja como texto (no tiene imagen)
		boost = m,
		aspect = 1,
		worldWidth = 0.4,
		shopOnly = true,
		hint = "店を出ると始まる",
	}
end
Config.ITEM_ORDER = { "linterna", "mapa", "llave", "escudo" } -- orden en que se revisan

-- El escudo frena un ataque mortal: la entidad grita herida y se va
Config.ESCUDO = {
	SOUNDS = {
		Golpe = "rbxassetid://131606018562497",
		Herida = {
			muneca = "rbxassetid://135535231731958",
			sombra = "rbxassetid://131853564164590",
			ojo = "rbxassetid://128800851920995",
			corredor = "rbxassetid://82420858054465",
			otra = "rbxassetid://104264754591569", -- el Asaltador y cualquier otra
		},
	},
}
Config.SOUNDS.Recoger = "rbxassetid://124314290492018" -- clic al recibir algo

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
