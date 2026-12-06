-- ─────────────────────────────────────────────────────────────
-- NIGHT RUNNER (Roblox)
--   Parte 1: el pasillo, caminar (W) y mirar (S / A / D)
--   Parte 2: la linterna (F), objetos de los huecos (E), inventario (TAB) y mapa (M)
--   Parte 3: Bob (el ojo que te sigue por detrás), su susto y la pantalla de muerte
-- Copia cómo se ve la web: pantalla 4:3, paredes bajas y anchas, piso a
-- cuadros, cielo oscuro, penumbra con viñeta y niebla negra a 16 casillas.
-- Todo se construye en el cliente (es un juego para una sola persona).
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")
local GuiService = game:GetService("GuiService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Corridor = require(Shared:WaitForChild("Corridor"))
local Lang = require(Shared:WaitForChild("Lang"))
local L = Lang.t -- traduce una frase al idioma elegido (ver Lang.luau)
local Menu = require(script.Parent:WaitForChild("Menu"))
local Ventana = require(script.Parent:WaitForChild("Ventana"))
local Tactil = require(script.Parent:WaitForChild("Tactil"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local C = Config.CELL
local CY = Config.CORRIDOR_Y
local UI_FONT = Font.fromName("RobotoMono")

-- Sin la interfaz de Roblox (lista de jugadores, chat, etc.)
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)
-- ...pero las Capturas sí, para que los jugadores puedan grabar clips y subirlos a Momentos
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Captures, true)
end)

Lighting.FogColor = Color3.new(0, 0, 0)
Lighting.FogStart = 0
Lighting.FogEnd = Config.FOG_CELLS * C

local function now(): number
	return os.clock()
end

-- ── Estado del jugador (en casillas, como en la web) ──
local state = {
	x = 1.5,
	y = CY + 0.5,
	angle = 0,
	lookOffset = 0,
	lookTarget = 0,
	step = 0,
	move = nil, -- { fromX, toX, t, sound } mientras da un paso
	bob = 0,
}
local inventory = {} -- tipos de objetos recogidos, en orden
local function has(item: string): boolean
	return table.find(inventory, item) ~= nil
end

local LOOK_KEYS = {
	[Enum.KeyCode.S] = { angle = math.pi, row = nil },
	[Enum.KeyCode.A] = { angle = -math.pi / 2, row = CY - 1 },
	[Enum.KeyCode.D] = { angle = math.pi / 2, row = CY + 1 },
}
local heldLookKeys = {}
-- Teclas virtuales (los botones del celular): press/release son las mismas
-- funciones que usa el teclado (se conectan más abajo); held = las que se mantienen.
local virtualKeys = { held = {}, press = nil, release = nil }
local function keyDown(k: Enum.KeyCode): boolean
	return UserInputService:IsKeyDown(k) or virtualKeys.held[k] == true
end
local lookAnywhere = { on = false } -- la Devoradora: se puede mirar a los costados aunque haya pared

local function canLook(key: Enum.KeyCode): boolean
	local look = LOOK_KEYS[key]
	if look.row == nil or lookAnywhere.on then
		return true
	end
	if state.move then
		return false
	end
	return Corridor.isOpen(math.floor(state.x), look.row)
end

-- ─────────────────────────────────────────────────────────────
-- SONIDOS
-- ─────────────────────────────────────────────────────────────
local function playSound(id: string, volume: number, speed: number, offset: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Parent = camera
	if offset then
		s.TimePosition = offset
	end
	s:Play()
	s.Ended:Once(function()
		s:Destroy()
	end)
	task.delay(10, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- Como playSfx de la web: elige una variante al azar, con un poco de tono distinto
local function playSfx(name: string, delay: number?, volumeScale: number?)
	local def = Config.SFX[name]
	if not def then
		return
	end
	local function go()
		local id = def.ids[math.random(1, #def.ids)]
		local vol = def.volume * (volumeScale or 1) * (0.88 + math.random() * 0.12)
		local rate = def.rate[1] + math.random() * (def.rate[2] - def.rate[1])
		playSound(id, vol, rate, def.offset)
	end
	if delay and delay > 0 then
		task.delay(delay, go)
	else
		go()
	end
end

-- Los gritos de los sustos se cargan al empezar, así suenan en el momento justo
task.spawn(function()
	local ids = { Config.BOB.SOUNDS.Susto, Config.CORREDOR.SCARE_SOUND, Config.ASALTADOR.SOUNDS.Grito, Config.ALUCINACION.SOUNDS.Ataque }
	for _, n in Config.NUEVAS do
		table.insert(ids, n.SCARE)
	end
	-- la puerta y la tienda: así no se ven en blanco al entrar
	local images = { Config.PUERTA.CARA, Config.PUERTA.HOJA, Config.PUERTA.CERRADA }
	for _, id in Config.TIENDA.TEXTURES do
		table.insert(images, id)
	end
	for _, id in Config.TIENDA.ETIQUETAS do
		table.insert(images, id)
	end
	for _, n in Config.NUEVAS do
		table.insert(images, n.IMAGE)
	end
	table.insert(images, Config.MONEDAS.ICON)
	for _, def in Config.ENTITY_TYPES do
		table.insert(ids, def.scareSound)
	end
	local list = {}
	for _, id in ids do
		if id ~= "" then
			local snd = Instance.new("Sound")
			snd.SoundId = id
			table.insert(list, snd)
		end
	end
	-- (las imágenes se precargan como Decal)
	for _, id in images do
		local d = Instance.new("Decal")
		d.Texture = id
		table.insert(list, d)
	end
	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)

	-- Después, TODOS los demás sonidos (los de cada entidad, la tienda, los objetos...).
	-- En Studio ya están guardados en la PC y suenan al toque, pero en Roblox se bajan
	-- recién cuando se usan: una entidad que dura pocos segundos se iba sin sonar.
	local seen = {}
	for _, id in ids do
		seen[id] = true
	end
	local rest = {}
	local function isSoundKey(k: any): boolean
		if typeof(k) ~= "string" then
			return false
		end
		local low = string.lower(k)
		return string.find(low, "sound", 1, true) ~= nil
			or string.find(low, "sonido", 1, true) ~= nil
			or low == "sfx"
			or low == "ids"
			or k == "SCARE"
			or k == "ACORDES"
			or k == "AMBIENTE"
			or k == "MAULLIDOS"
	end
	local function collect(v: any, inSound: boolean, depth: number)
		if depth > 8 then
			return
		end
		if typeof(v) == "string" then
			if inSound and string.sub(v, 1, 13) == "rbxassetid://" and not seen[v] then
				seen[v] = true
				local snd = Instance.new("Sound")
				snd.SoundId = v
				table.insert(rest, snd)
			end
		elseif typeof(v) == "table" then
			for k, child in v do
				collect(child, inSound or isSoundKey(k), depth + 1)
			end
		end
	end
	collect(Config, false, 0)
	-- de a tandas, para no trabar la carga del resto del juego
	for i = 1, #rest, 12 do
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(table.move(rest, i, math.min(i + 11, #rest), 1, {}))
		end)
	end
end)

local function playFootstep()
	local list = Config.SOUNDS.Pasos
	if #list == 0 then
		return
	end
	playSound(list[math.random(1, #list)], 0.6 * (0.85 + math.random() * 0.15), 0.92 + math.random() * 0.16)
end

-- ─────────────────────────────────────────────────────────────
-- CONSTRUCCIÓN DEL PASILLO
-- ─────────────────────────────────────────────────────────────
local world = Instance.new("Folder")
world.Name = "Pasillo"
world.Parent = workspace

local columns = {}
local doorHooks = { build = nil } -- la celda 'D' (la puerta del paso 1000) la arma el juego más abajo
-- Las paredes especiales (ojos, círculo de ojos, "help", gatito) las decide el juego más
-- abajo; wallParts guarda la pieza de cada bloque de pared construido (clave cx * 10 + cy)
local wallHooks = { decorate = nil }
local wallParts = {}

local function makePart(parent: Instance, size: Vector3, pos: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Position = pos
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function decorateWall(part: Part, cx: number, cy: number)
	if Config.IMAGES.Gato == "" then
		return
	end
	local faces = {
		{ Enum.NormalId.Back, cx, cy + 1 },
		{ Enum.NormalId.Front, cx, cy - 1 },
		{ Enum.NormalId.Right, cx + 1, cy },
		{ Enum.NormalId.Left, cx - 1, cy },
	}
	for _, f in faces do
		if Corridor.tileAt(f[2], f[3]) == "." then
			local d = Instance.new("Decal")
			d.Texture = Config.IMAGES.Gato
			d.Face = f[1]
			d.Parent = part
		end
	end
end

local function buildFloor(model: Model, cx: number, cy: number)
	if Config.IMAGES.Piso ~= "" then
		local p = makePart(model, Vector3.new(C, 1, C), Vector3.new((cx + 0.5) * C, -0.5, (cy + 0.5) * C), Color3.new(1, 1, 1))
		local t = Instance.new("Texture")
		t.Texture = Config.IMAGES.Piso
		t.Face = Enum.NormalId.Top
		t.StudsPerTileU = C
		t.StudsPerTileV = C
		t.OffsetStudsU = C * Config.FLOOR_OFFSET
		t.OffsetStudsV = C * Config.FLOOR_OFFSET
		t.Parent = p
		return
	end
	local n = Config.FLOOR_SQUARES
	local q = C / n
	for i = 1, n do
		for j = 1, n do
			local gx = cx * n + i
			local gz = cy * n + j
			local light = (gx + gz) % 2 == 0
			makePart(
				model,
				Vector3.new(q, 1, q),
				Vector3.new(gx * q - q / 2 + C * Config.FLOOR_OFFSET, -0.5, gz * q - q / 2 + C * Config.FLOOR_OFFSET),
				if light then Config.COLORS.PisoClaro else Config.COLORS.PisoOscuro
			)
		end
	end
end

local function buildColumn(cx: number)
	local model = Instance.new("Model")
	model.Name = "Columna" .. cx
	local x = (cx + 0.5) * C
	for cy = 0, Config.MAP_H - 1 do
		local z = (cy + 0.5) * C
		local tile = Corridor.tileAt(cx, cy)
		if tile == "." then
			buildFloor(model, cx, cy)
		elseif tile == "D" then
			if doorHooks.build then
				doorHooks.build(model, cx, cy)
			else
				makePart(model, Vector3.new(C, Config.WALL_HEIGHT, C), Vector3.new(x, Config.WALL_HEIGHT / 2, z), Config.COLORS.Puerta)
			end
		else
			local touches = Corridor.tileAt(cx, cy - 1) == "."
				or Corridor.tileAt(cx, cy + 1) == "."
				or Corridor.tileAt(cx - 1, cy) == "."
				or Corridor.tileAt(cx + 1, cy) == "."
			if touches then
				local color = if cy == CY - 1 or cy == CY + 1 then Config.COLORS.ParedCostado else Config.COLORS.Pared
				local wall = makePart(model, Vector3.new(C, Config.WALL_HEIGHT, C), Vector3.new(x, Config.WALL_HEIGHT / 2, z), color)
				wallParts[cx * 10 + cy] = wall
				if not (wallHooks.decorate and wallHooks.decorate(wall, cx, cy)) then
					decorateWall(wall, cx, cy)
				end
			end
		end
	end
	model.Parent = world
	columns[cx] = model
end

local function updateWorld()
	local px = math.floor(state.x)
	local from = px - Config.BUILD_BEHIND
	local to = px + Config.BUILD_AHEAD
	for cx = math.max(-1, from), to do
		if not columns[cx] then
			buildColumn(cx)
		end
	end
	for cx, model in columns do
		if cx < from - 4 or cx > to + 4 then
			model:Destroy()
			columns[cx] = nil
		end
	end
end

local sky = makePart(workspace, Vector3.new(2048, 1, 2048), Vector3.new(0, 60, 0), Config.COLORS.Cielo)
sky.Name = "Cielo"

-- ─────────────────────────────────────────────────────────────
-- LINTERNA
-- Se prende y apaga con F (solo si la recogiste). Ilumina un círculo en el
-- centro y deja ver más lejos. A veces parpadea con chispazos del foco.
-- ─────────────────────────────────────────────────────────────
local flashlight = { on = false, intensity = 1, flickerUntil = 0 }
local hum = Instance.new("Sound")
hum.SoundId = Config.SOUNDS.ZumbidoLinterna
hum.Looped = true
hum.Volume = 0
hum.Parent = camera

-- La batería (después de los 1000 pasos) la maneja el juego más abajo
local battery = { canTurnOn = function(): boolean
	return true
end, deny = function() end }

local function toggleFlashlight()
	if not has("linterna") then
		return
	end
	if not flashlight.on and not battery.canTurnOn() then
		battery.deny() -- clic seco: no hay batería
		return
	end
	flashlight.on = not flashlight.on
	flashlight.intensity = 1
	flashlight.flickerUntil = 0
	if flashlight.on then
		playSfx("linternaPrender")
		playSfx("linternaChispa", 0.06, 0.7)
		hum.Volume = Config.HUM_VOLUME
		hum:Play()
	else
		playSfx("linternaApagar")
		hum:Stop()
	end
end

local function updateFlashlight(dt: number)
	if not flashlight.on then
		return
	end
	local t = now()
	if t < flashlight.flickerUntil then
		local wasBright = flashlight.intensity > 0.7
		flashlight.intensity = if math.random() < 0.5 then 0.15 + math.random() * 0.3 else 0.8
		if wasBright and flashlight.intensity < 0.5 and math.random() < 0.3 then
			playSfx("linternaChispa")
		end
		hum.Volume = Config.HUM_VOLUME * flashlight.intensity * flashlight.intensity
		return
	end
	flashlight.intensity = 1
	hum.Volume = Config.HUM_VOLUME
	-- probabilidad de parpadeo: 0,15% por cuadro a 60 fps (como la web, sin tensión todavía)
	if math.random() < 1 - (1 - 0.0015) ^ (dt * 60) then
		flashlight.flickerUntil = t + (80 + math.random() * 280) / 1000
		playSfx("linternaChispa", nil, 1.3)
	end
end

-- ─────────────────────────────────────────────────────────────
-- OBJETOS EN LOS HUECOS
-- Cada objeto que no tenés está esperándote en algún hueco más adelante.
-- Si lo dejás pasar, reaparece más adelante. Se recoge mirando el hueco con
-- A o D y apretando E.
-- ─────────────────────────────────────────────────────────────
local items = {} -- { type, def, cellX, row, part, decal, picked }
local spawnedOnce = {}
local keyState = { used = false } -- la llave ya abrió la puerta del paso 1000
local itemsFolder = Instance.new("Folder")
itemsFolder.Name = "Objetos"
itemsFolder.Parent = workspace

local function itemLit(item): boolean
	if not item.def.needsLight then
		return true
	end
	return flashlight.on and flashlight.intensity > 0.5
end

local function spawnItem(itemType: string, fromColumn: number, toColumn: number)
	local def = Config.ITEMS[itemType]
	local start = fromColumn + math.floor(math.random() * math.max(1, toColumn - fromColumn + 1))
	for cx = start, start + 2000 do
		if def.maxSpawnColumn and cx > def.maxSpawnColumn then
			return -- (la llave: nunca después de la puerta)
		end
		if Corridor.isNicheColumn(cx) then
			local taken = false
			for _, other in items do
				if not other.picked and other.cellX == cx then
					taken = true
				end
			end
			local left = Corridor.tileAt(cx, CY - 1) ~= "#"
			local right = Corridor.tileAt(cx, CY + 1) ~= "#"
			if not taken and (left or right) then
				local useLeft = left and (not right or math.random() < 0.5)
				local row = if useLeft then CY - 1 else CY + 1
				-- la imagen: una tarjeta que siempre mira a la cámara, apoyada en el piso
				local w = def.worldWidth * Config.WALL_HEIGHT
				local h = w * def.aspect
				local part = Instance.new("Part")
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Transparency = 1
				part.Size = Vector3.new(w, h, 0.05)
				part.Position = Vector3.new((cx + 0.5) * C, h / 2, (row + 0.5) * C)
				part.Parent = itemsFolder
				local decal = Instance.new("Decal")
				decal.Texture = Config.IMAGES[def.image]
				decal.Face = Enum.NormalId.Front
				decal.Parent = part
				table.insert(items, { type = itemType, def = def, cellX = cx, row = row, part = part, decal = decal, picked = false })
				return
			end
		end
	end
end

local function updateItemSpawns()
	local px = math.floor(state.x)
	for i = #items, 1, -1 do
		local it = items[i]
		if it.picked or it.cellX < px - 1 then
			it.part:Destroy()
			table.remove(items, i)
		end
	end
	for _, itemType in Config.ITEM_ORDER do
		local def = Config.ITEMS[itemType]
		local waiting = false
		for _, it in items do
			if it.type == itemType then
				waiting = true
			end
		end
		local skip = (def.afterDoor and state.x < Config.DOOR_COL)
			or (def.beforeDoor and (keyState.used or Corridor.doorPassed))
			or (itemType == "mapa" and has("mapaPlus")) -- el actualizado ya lo reemplaza
		if not has(itemType) and not waiting and not skip then
			if not spawnedOnce[itemType] then
				spawnedOnce[itemType] = true
				spawnItem(itemType, math.max(def.minColumn, px + 3), math.max(def.maxColumn or def.minColumn, px + 3))
			else
				spawnItem(itemType, px + def.respawnAhead[1], px + def.respawnAhead[2])
			end
		end
	end
end

local function itemInView()
	if state.move then
		return nil
	end
	for _, it in items do
		if not it.picked and math.floor(state.x) == it.cellX and itemLit(it) then
			local look = LOOK_KEYS[if it.row < CY then Enum.KeyCode.A else Enum.KeyCode.D]
			if state.lookTarget == look.angle and math.abs(state.lookOffset - look.angle) < 0.2 then
				return it
			end
		end
	end
	return nil
end

local toast = nil -- { text, untilTime }

local function playPickupSound(itemType: string)
	if itemType == "linterna" then
		playSfx("linternaLevantar")
		playSfx("linternaManipular", 0.12)
	elseif itemType == "mapa" or itemType == "mapaPlus" then
		playSfx("mapaLevantar")
		playSfx("mapaManipular", 0.1, 0.8)
	else
		playSound(Config.SOUNDS.Recoger, 1, 1)
	end
end

local function tryPickup()
	local it = itemInView()
	if not it then
		return
	end
	it.picked = true
	it.decal.Transparency = 1 -- desaparece del hueco en el acto
	table.insert(inventory, it.type)
	playPickupSound(it.type)
	local hint = if it.def.hint then L("（%s）", L(it.def.hint)) else ""
	toast = { text = L("%sを拾った", L(it.def.name)) .. hint, untilTime = now() + 3 }
end

local function updateItemVisuals()
	local camPos = camera.CFrame.Position
	for _, it in items do
		local p = it.part.Position
		it.part.CFrame = CFrame.lookAt(p, Vector3.new(camPos.X, p.Y, camPos.Z))
		it.decal.Transparency = if itemLit(it) and not it.picked then 0 else 1
	end
end

-- ── Mapa ──
local mapVisible = false
local function hasAnyMap(): boolean
	return has("mapa") or has("mapaPlus")
end
local function toggleMap()
	if not hasAnyMap() then
		return
	end
	mapVisible = not mapVisible
	if mapVisible then
		playSfx("mapaManipular", nil, 0.6)
		playSfx("mapaAbrir", 0.05)
	else
		playSfx("mapaCerrar")
		playSfx("mapaCerrar", 0.13, 0.6)
	end
end

-- ─────────────────────────────────────────────────────────────
-- PANTALLA
-- ─────────────────────────────────────────────────────────────
-- ── Pantalla en el mundo ──
-- Las capturas de Roblox (videos para Momentos) no graban la interfaz en pantalla
-- (ScreenGui). Por eso las capas que son parte de cómo se ve el juego (oscuridad,
-- linterna, sustos, muerte...) van en una lámina invisible pegada delante de la
-- cámara: para el jugador se ve igual, pero Roblox la graba como parte del mundo.
-- Las que se tocan o se leen (HUD, botones, menú, tienda, diálogos) siguen en pantalla.
local WORLD_LAYERS = {
	Oscuridad = true, Devoradora = true, Eventos = true, Parpados = true, Marco = true,
	Cartel = true, Alucinacion = true, Asaltador = true, AvisoEntidad = true,
	Sancion = true, Escudo = true, Puerta = true, Muerte = true,
}
local WORLD_SCREEN_DIST = 0.2 -- (studs delante de la cámara; el plano cercano está a 0.1)
-- mide el tamaño real de la pantalla entera (lo que ocupaba un ScreenGui sin márgenes)
local screenMeasure = Instance.new("ScreenGui")
screenMeasure.Name = "MedidaPantalla"
screenMeasure.IgnoreGuiInset = true
screenMeasure.ScreenInsets = Enum.ScreenInsets.None
screenMeasure.ResetOnSpawn = false
screenMeasure.Parent = player:WaitForChild("PlayerGui")
local worldScreen = Instance.new("Part")
worldScreen.Name = "PantallaMundo"
worldScreen.Anchored = true
worldScreen.CanCollide = false
worldScreen.CanQuery = false
worldScreen.CanTouch = false
worldScreen.CastShadow = false
worldScreen.Transparency = 1
worldScreen.Size = Vector3.new(1, 1, 0.01)
worldScreen.Parent = camera
local worldGuis: { SurfaceGui } = {}

local function screenSize(): Vector2
	local vp = screenMeasure.AbsoluteSize
	if vp.X <= 0 or vp.Y <= 0 then
		vp = camera.ViewportSize
	end
	return vp
end

-- pone la lámina justo delante de la cámara, cubriendo exactamente lo que se ve
local function placeWorldScreen()
	local vp = screenSize()
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	-- Las esquinas de la pantalla se proyectan con la cámara misma (no con la cuenta
	-- del FOV): en el Roblox de verdad el área 3D y la pantalla entera no siempre
	-- miden lo mismo, y así la lámina calza justo con los píxeles de la pantalla.
	-- (las posiciones de la interfaz están corridas por la barra de arriba de Roblox:
	-- se pasan a coordenadas de la vista 3D sumándole ese margen)
	local inset = GuiService:GetGuiInset()
	local origin = screenMeasure.AbsolutePosition + inset
	local cf = camera.CFrame
	local function corner(px: number, py: number): Vector3
		local ray = camera:ViewportPointToRay(px, py, 0)
		local dir = cf:VectorToObjectSpace(ray.Direction)
		if dir.Z > -1e-4 then
			return Vector3.zero
		end
		return dir * (WORLD_SCREEN_DIST / -dir.Z) -- (en el plano a esa distancia, visto desde la cámara)
	end
	local tl = corner(origin.X, origin.Y)
	local br = corner(origin.X + vp.X, origin.Y + vp.Y)
	local w, h = math.abs(br.X - tl.X), math.abs(br.Y - tl.Y)
	if w <= 0 or h <= 0 then
		return
	end
	worldScreen.Size = Vector3.new(w, h, 0.01)
	worldScreen.CFrame = cf * CFrame.new((tl.X + br.X) / 2, (tl.Y + br.Y) / 2, -WORLD_SCREEN_DIST)
	for _, g in worldGuis do
		if g.CanvasSize ~= vp then
			g.CanvasSize = vp
		end
	end
end
camera:GetPropertyChangedSignal("CFrame"):Connect(placeWorldScreen)
camera:GetPropertyChangedSignal("FieldOfView"):Connect(placeWorldScreen)
screenMeasure:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeWorldScreen)

local function worldGui(name: string, order: number): SurfaceGui
	local g = Instance.new("SurfaceGui")
	g.Name = name
	g.Adornee = worldScreen
	g.Face = Enum.NormalId.Back -- (la cara que mira a la cámara)
	g.AlwaysOnTop = true
	g.LightInfluence = 0
	g.Brightness = 1
	g.MaxDistance = 0
	g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	g.CanvasSize = screenSize()
	g.ZOffset = order -- (el orden entre capas, como DisplayOrder)
	g.ClipsDescendants = true
	g.ResetOnSpawn = false
	g:SetAttribute("CapaDePantalla", true)
	g.Parent = player:WaitForChild("PlayerGui")
	table.insert(worldGuis, g)
	return g
end

local function screenGui(name: string, order: number): any
	if WORLD_LAYERS[name] then
		return worldGui(name, order)
	end
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.IgnoreGuiInset = true
	-- toda la pantalla, también debajo de la muesca del celular (el juego deja
	-- franjas libres arriba y abajo por su cuenta)
	g.ScreenInsets = Enum.ScreenInsets.None
	g.ResetOnSpawn = false
	g.DisplayOrder = order
	g.Parent = player:WaitForChild("PlayerGui")
	return g
end

local function frame(parent: Instance, color: Color3, transparency: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local BLACK = Color3.new(0, 0, 0)

-- ── Oscuridad (drawLighting de la web) ──
local darkGui = screenGui("Oscuridad", 1)
local darkView = frame(darkGui, BLACK, 1) -- la zona 4:3
darkView.ClipsDescendants = true

-- Sin linterna: penumbra pareja con viñeta en los bordes
local ambientDark = frame(darkView, BLACK, 1 - Config.AMBIENT_DARKNESS * 0.85)
ambientDark.Size = UDim2.fromScale(1, 1)
local vignette = Instance.new("ImageLabel")
vignette.BackgroundTransparency = 1
vignette.Image = Config.IMAGES.Vineta
vignette.ImageColor3 = BLACK
vignette.ImageTransparency = 0.57
vignette.Size = UDim2.fromScale(1, 1)
vignette.Parent = darkView

-- Con linterna: oscuridad con un "agujero" de luz en el centro
local outsideDark = math.min(1, Config.AMBIENT_DARKNESS + 0.2)
-- El círculo y los cuatro lados de afuera se tocan justo en el borde, en píxeles
-- enteros: si se superponen queda una raya más oscura, y si queda un hueco, una clara.
local beam = Instance.new("ImageLabel")
beam.BackgroundTransparency = 1
beam.Image = Config.IMAGES.Haz
beam.ImageColor3 = BLACK
beam.ImageTransparency = 1 - outsideDark
beam.Parent = darkView
local beamOut = {} -- los cuatro lados de afuera del círculo
for i = 1, 4 do
	beamOut[i] = frame(darkView, BLACK, 1 - outsideDark)
end
local flickerDark = frame(darkView, BLACK, 1) -- durante un parpadeo todo se oscurece
flickerDark.Size = UDim2.fromScale(1, 1)
local warm = Instance.new("ImageLabel") -- tinte cálido de la lámpara
warm.BackgroundTransparency = 1
warm.Image = Config.IMAGES.Brillo
warm.ImageColor3 = Color3.fromRGB(255, 220, 160)
warm.AnchorPoint = Vector2.new(0.5, 0.5)
warm.Parent = darkView

-- ── Marco alrededor de la pantalla 4:3 ──
local frameGui = screenGui("Marco", 5)
local bars = {}
for i = 1, 2 do
	local b = frame(frameGui, Config.COLORS.Marco, 0)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(26, 4, 4)
	stroke.Thickness = 2
	stroke.Parent = b
	if Config.IMAGES.MarcoOjos ~= "" then
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Image = Config.IMAGES.MarcoOjos
		img.ImageColor3 = Color3.fromRGB(120, 40, 40)
		img.ImageTransparency = 0.55
		img.ScaleType = Enum.ScaleType.Tile
		img.TileSize = UDim2.fromOffset(170, 170)
		img.Size = UDim2.fromScale(1, 1)
		img.Parent = b
	end
	bars[i] = b
end

-- ── HUD ──
local hud = screenGui("HUD", 10)
local view = frame(hud, BLACK, 1)

local function label(parent: Instance, text: string, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = UI_FONT
	l.TextColor3 = Color3.fromRGB(233, 225, 212)
	l.TextStrokeTransparency = 0.75
	l.TextSize = size
	l.Text = L(text)
	if Lang.has(text) then
		l:SetAttribute("LangKey", text) -- se vuelve a traducir si cambia el idioma
	end
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.Parent = parent
	return l
end

-- Hace que tocar (o clickear) un elemento sea como apretar una tecla: los
-- avisos "E ...", los objetos del inventario, el diálogo, la pantalla de muerte.
local function tapKey(obj: GuiObject, keyFn: () -> Enum.KeyCode?): TextButton
	local b = Instance.new("TextButton")
	b.Name = "Toque"
	b.Text = ""
	b.BackgroundTransparency = 1
	b.AutoButtonColor = false
	b.Size = UDim2.fromScale(1, 1)
	b.ZIndex = obj.ZIndex + 1
	b.Parent = obj
	b.Activated:Connect(function()
		local k = keyFn()
		if k and virtualKeys.press then
			virtualKeys.press(k)
			virtualKeys.release(k)
		end
	end)
	return b
end

-- Al cambiar el idioma se vuelven a traducir los textos fijos (los que se
-- escriben una sola vez al armar la pantalla)
Lang.onChange(function()
	for _, d in player:WaitForChild("PlayerGui"):GetDescendants() do
		local key = d:GetAttribute("LangKey")
		if typeof(key) == "string" and (d:IsA("TextLabel") or d:IsA("TextButton")) then
			d.Text = L(key)
		end
	end
end)

local stepsLabel = label(view, "0 歩", 20)
stepsLabel.AnchorPoint = Vector2.new(1, 0)
stepsLabel.Position = UDim2.new(1, -24, 0, 24)
local leftHint = label(view, "◄ A", 16)
leftHint.AnchorPoint = Vector2.new(0, 0.5)
leftHint.Position = UDim2.new(0, 22, 0.5, 0)
leftHint.TextTransparency = 0.45
local rightHint = label(view, "D ►", 16)
rightHint.AnchorPoint = Vector2.new(1, 0.5)
rightHint.Position = UDim2.new(1, -22, 0.5, 0)
rightHint.TextTransparency = 0.45

-- Mensaje temporal (arriba, al centro)
local toastLabel = label(view, "", 18)
toastLabel.TextColor3 = Color3.new(1, 1, 1)
toastLabel.AnchorPoint = Vector2.new(0.5, 0)
toastLabel.Position = UDim2.fromScale(0.5, 0.18)
-- ancho fijo y en varias líneas: un mensaje largo no se mete debajo de las monedas
toastLabel.AutomaticSize = Enum.AutomaticSize.Y
toastLabel.Size = UDim2.new(1, -60, 0, 0)
toastLabel.TextWrapped = true

-- Avisos de acción ("E 懐中電灯を拾う"), apilados de abajo hacia arriba
local promptQueue = {}
local function queuePrompt(key: string?, text: string)
	for _, p in promptQueue do
		if p.key == key and p.text == text then
			return
		end
	end
	table.insert(promptQueue, { key = key, text = text })
end
local promptBoxes = {}
for i = 1, 3 do
	local box = frame(view, Color3.fromRGB(8, 2, 2), 0.28)
	box.AutomaticSize = Enum.AutomaticSize.X
	box.Size = UDim2.fromOffset(0, 30)
	box.AnchorPoint = Vector2.new(0.5, 1)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(120, 10, 10)
	stroke.Transparency = 0.45
	stroke.Parent = box
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = box
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 8)
	list.Parent = box
	local keyBox = frame(box, Color3.fromRGB(160, 20, 20), 0.15)
	keyBox.Size = UDim2.fromOffset(26, 22)
	local keyText = label(keyBox, "", 16)
	keyText.AutomaticSize = Enum.AutomaticSize.None
	keyText.Size = UDim2.fromScale(1, 1)
	keyText.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	keyText.TextColor3 = Color3.fromRGB(244, 236, 224)
	local text = label(box, "", 16)
	text.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	box.Visible = false
	local entry = { box = box, keyBox = keyBox, keyText = keyText, text = text, key = nil }
	-- la zona para tocar va encima (no adentro: la caja ordena a sus hijos en fila)
	local hit = Instance.new("Frame")
	hit.BackgroundTransparency = 1
	hit.AnchorPoint = Vector2.new(0.5, 1)
	hit.ZIndex = 3
	hit.Visible = false
	hit.Parent = view
	tapKey(hit, function()
		return entry.key
	end)
	entry.hit = hit
	promptBoxes[i] = entry
end
local function flushPrompts(viewH: number, viewW: number?, bottomFree: number?)
	local y = viewH * 0.93
	-- si la pantalla es angosta, los avisos suben por encima del inventario y la
	-- batería (abajo a los costados) para que no se tapen
	local widest = 0
	for i, b in promptBoxes do
		if promptQueue[i] then
			widest = math.max(widest, b.box.AbsoluteSize.X)
		end
	end
	if viewW and (viewW - widest) / 2 < 210 then
		y = math.min(y, viewH - 100, bottomFree or viewH)
	end
	for i, b in promptBoxes do
		local p = promptQueue[i]
		if p then
			b.box.Visible = true
			b.box.Position = UDim2.new(0.5, 0, 0, y)
			b.keyBox.Visible = p.key ~= nil and not Tactil.on() -- (en el celu se toca el aviso)
			b.keyText.Text = p.key or ""
			b.key = if p.key then (Enum.KeyCode :: any)[p.key] else nil
			b.hit.Visible = true
			b.hit.Position = b.box.Position
			b.hit.Size = UDim2.fromOffset(b.box.AbsoluteSize.X, b.box.AbsoluteSize.Y)
			b.text.Text = L(p.text)
			y -= 36
		else
			b.box.Visible = false
			b.hit.Visible = false
		end
	end
	table.clear(promptQueue)
end

-- ── Inventario (abajo a la izquierda; TAB lo oculta con una animación) ──
local inventoryUi = { visible = true, progress = 1 }
local function easeOutBack(t: number): number
	local c1 = 1.4
	local c3 = c1 + 1
	return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end
local function easeInCubic(t: number): number
	return t * t * t
end
local slots = {}
local function getSlot(i: number)
	if slots[i] then
		return slots[i]
	end
	local s = frame(view, BLACK, 0.55)
	s.Size = UDim2.fromOffset(150, 46)
	local icon = Instance.new("ImageLabel")
	icon.BackgroundTransparency = 1
	icon.ScaleType = Enum.ScaleType.Fit
	icon.Size = UDim2.fromOffset(108, 40)
	icon.Position = UDim2.fromOffset(6, 3)
	icon.Parent = s
	local keyL = label(s, "", 14)
	keyL.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	keyL.AnchorPoint = Vector2.new(0.5, 0.5)
	keyL.Position = UDim2.fromOffset(132, 16)
	local stateL = label(s, "", 10)
	stateL.AnchorPoint = Vector2.new(0.5, 0.5)
	stateL.Position = UDim2.fromOffset(132, 32)
	local slot = { frame = s, icon = icon, key = keyL, state = stateL, tapKey = nil }
	tapKey(s, function()
		return slot.tapKey
	end)
	slots[i] = slot
	return slot
end
local tabTab = frame(view, Color3.fromRGB(8, 2, 2), 0.25)
tabTab.Size = UDim2.fromOffset(40, 46)
do
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(120, 10, 10)
	stroke.Transparency = 0.4
	stroke.Parent = tabTab
	local l = label(tabTab, "TAB\n►", 11)
	l.Name = "Texto"
	l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	l.AutomaticSize = Enum.AutomaticSize.None
	l.Size = UDim2.fromScale(1, 1)
	tapKey(tabTab, function()
		return Enum.KeyCode.Tab
	end)
end
-- en el celu no hay TAB: una pestañita "◄" al lado de los objetos los esconde
local hideTab = frame(view, Color3.fromRGB(8, 2, 2), 0.25)
hideTab.Size = UDim2.fromOffset(34, 46)
do
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(120, 10, 10)
	stroke.Transparency = 0.4
	stroke.Parent = hideTab
	local l = label(hideTab, "◄", 24)
	l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	l.AutomaticSize = Enum.AutomaticSize.None
	l.Size = UDim2.fromScale(1, 1)
	tapKey(hideTab, function()
		return Enum.KeyCode.Tab
	end)
end

local function updateInventory(dt: number)
	local target = if inventoryUi.visible then 1 else 0
	local speed = 1 / 0.45
	if inventoryUi.progress < target then
		inventoryUi.progress = math.min(target, inventoryUi.progress + dt * speed)
	elseif inventoryUi.progress > target then
		inventoryUi.progress = math.max(target, inventoryUi.progress - dt * speed)
	end
	local count = #inventory
	local stagger = 0.12
	local span = 1 + stagger * math.max(0, count - 1)
	local tabShow = 1 - inventoryUi.progress
	tabTab.Visible = count > 0 and tabShow > 0.01
	tabTab.Position = UDim2.new(0, -40 + 40 * easeInCubic(tabShow), 1, -70)
	local touch = Tactil.on()
	tabTab.Texto.Text = if touch then "►" else "TAB\n►"
	tabTab.Texto.TextSize = if touch then 24 else 11
	hideTab.Visible = touch and count > 0 and inventoryUi.visible and inventoryUi.progress > 0.99
	hideTab.Position = UDim2.new(0, 24 + 150 + 6, 1, -70)
	for i, itemType in inventory do
		local s = getSlot(i)
		local loc = math.clamp(inventoryUi.progress * span - (i - 1) * stagger, 0, 1)
		s.frame.Visible = loc > 0
		local shown = if inventoryUi.visible then easeOutBack(loc) else easeInCubic(loc)
		s.frame.Position = UDim2.new(0, 24 - (1 - shown) * 200, 1, -70 - (i - 1) * 56)
		local def = Config.ITEMS[itemType]
		s.icon.Image = if def.image then Config.IMAGES[def.image] else ""
		Config.cropIcon(s.icon)
		s.key.Text = def.key or def.badge or ""
		s.tapKey = if def.key then (Enum.KeyCode :: any)[def.key] else nil
		local on = (itemType == "linterna" and flashlight.on) or ((itemType == "mapa" or itemType == "mapaPlus") and mapVisible)
		s.state.Text = if def.key then (if on then "ON" else "OFF") else ""
		local col = if on then Color3.fromRGB(255, 233, 168) else Color3.fromRGB(150, 150, 150)
		s.key.TextColor3 = col
		s.state.TextColor3 = col
	end
	for i = count + 1, #slots do
		slots[i].frame.Visible = false
	end
end

-- ── Minimapa (arriba a la izquierda) ──
-- Cada cuadrado de pared muestra en chiquito la imagen que tiene esa pared en el
-- pasillo (solo las que ya se construyeron), y vos sos tu cara con una flechita.
local MINIMAP_COLS = 18
local MINIMAP_BEHIND = 5
local mcell = 13
local minimapSize = MINIMAP_COLS * mcell
local mapPanel = frame(view, Color3.fromRGB(8, 5, 5), 0.25)
mapPanel.Position = UDim2.fromOffset(20, 20)
mapPanel.Size = UDim2.fromOffset(minimapSize + 16, Config.MAP_H * mcell + 16)
do
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = mapPanel
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(90, 22, 22)
	stroke.Thickness = 2
	stroke.Parent = mapPanel
end
local MAP_WALL = Color3.fromRGB(223, 228, 220)
local MAP_DOOR = Color3.fromRGB(200, 135, 58)
local MAP_FLOOR = Color3.fromRGB(17, 22, 18)
local mapCells = {}
for y = 0, Config.MAP_H - 1 do
	for i = 0, MINIMAP_COLS - 1 do
		local f = Instance.new("ImageLabel")
		f.BackgroundColor3 = MAP_FLOOR
		f.BorderSizePixel = 0
		f.ScaleType = Enum.ScaleType.Crop
		f.Image = ""
		f.Position = UDim2.fromOffset(8 + i * mcell, 8 + y * mcell)
		f.Size = UDim2.fromOffset(mcell - 1, mcell - 1)
		f.Parent = mapPanel
		mapCells[y * MINIMAP_COLS + i] = f
	end
end
-- la imagen que se ve de una pared ya construida (la del lado que da al pasillo)
local function wallImage(cx: number, cy: number): string
	local part = wallParts[cx * 10 + cy]
	if not part or not part.Parent then
		return ""
	end
	local want = if Corridor.tileAt(cx, cy + 1) == "." then Enum.NormalId.Back
		elseif Corridor.tileAt(cx, cy - 1) == "." then Enum.NormalId.Front
		else nil
	local any = ""
	for _, d in part:GetChildren() do
		if d:IsA("Decal") and d.Texture ~= "" and d.Transparency < 1 then
			if d.Face == want then
				return d.Texture
			end
			if any == "" then
				any = d.Texture
			end
		end
	end
	return any
end
local function dot(color: Color3, size: number): Frame
	local f = frame(mapPanel, color, 0)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = UDim2.fromOffset(size, size)
	f.ZIndex = 3
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = f
	return f
end
-- vos: tu cara (la foto de tu avatar) en un círculo, con una flechita que dice hacia dónde mirás
local ME_SIZE = 18
local meDot = Instance.new("ImageLabel")
meDot.AnchorPoint = Vector2.new(0.5, 0.5)
meDot.Size = UDim2.fromOffset(ME_SIZE, ME_SIZE)
meDot.BackgroundColor3 = Color3.fromRGB(255, 77, 77)
meDot.BorderSizePixel = 0
meDot.ScaleType = Enum.ScaleType.Crop
meDot.ZIndex = 5
meDot.Parent = mapPanel
do
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = meDot
end
local meRing = Instance.new("UIStroke")
meRing.Thickness = 2
meRing.Color = Color3.fromRGB(255, 77, 77)
meRing.Parent = meDot
task.spawn(function()
	local ok, img = pcall(function()
		return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
	end)
	if ok and img then
		meDot.Image = img
	end
end)
local meLine = label(mapPanel, "▶", 13) -- la flechita
meLine.AnchorPoint = Vector2.new(0.5, 0.5)
meLine.AutomaticSize = Enum.AutomaticSize.None
meLine.Size = UDim2.fromOffset(14, 14)
meLine.TextColor3 = Color3.fromRGB(255, 77, 77)
meLine.TextStrokeTransparency = 0.3
meLine.TextStrokeColor3 = BLACK
meLine.ZIndex = 6
local itemDots = {}
-- Mapa actualizado: entidades en rojo parpadeante (la lista la arma el juego más abajo)
local minimapThreats = { list = function()
	return {}
end }
local threatDots = {}
local threatArrows = {}
local threatLabels = {}

local function updateMinimap()
	mapPanel.Visible = mapVisible and hasAnyMap()
	if not mapPanel.Visible then
		return
	end
	local startCol = math.floor(state.x) - MINIMAP_BEHIND
	for y = 0, Config.MAP_H - 1 do
		for i = 0, MINIMAP_COLS - 1 do
			local cx = startCol + i
			local tile = Corridor.tileAt(cx, y)
			local cell = mapCells[y * MINIMAP_COLS + i]
			cell.BackgroundColor3 = if tile == "#" then MAP_WALL elseif tile == "D" then MAP_DOOR else MAP_FLOOR
			local img = if tile == "#" then wallImage(cx, y) else ""
			if cell.Image ~= img then
				cell.Image = img
			end
		end
	end
	-- puntos amarillos: objetos sin recoger (laten suavemente)
	local pulse = 0.8 + 0.2 * math.sin(now() * 4)
	local n = 0
	for _, it in items do
		local col = it.cellX - startCol
		if not it.picked and col >= 0 and col < MINIMAP_COLS then
			n += 1
			if not itemDots[n] then
				itemDots[n] = dot(Color3.fromRGB(255, 214, 10), math.max(3.6, mcell * 0.64))
			end
			local d = itemDots[n]
			d.Visible = true
			d.BackgroundTransparency = 1 - pulse
			d.Position = UDim2.fromOffset(8 + (col + 0.5) * mcell - 0.5, 8 + (it.row + 0.5) * mcell - 0.5)
		end
	end
	for i = n + 1, #itemDots do
		itemDots[i].Visible = false
	end
	-- mapa actualizado: amenazas en rojo; flechas en el borde si están fuera del mapa
	local upgraded = has("mapaPlus")
	local blink = 0.5 + 0.5 * math.sin(now() * 1000 / 110)
	local nd, na = 0, 0
	local behindText, aheadText = false, false
	if upgraded then
		for _, th in minimapThreats.list() do
			local col = th.x - startCol
			local y = 8 + th.y * mcell
			if col >= 0 and col < MINIMAP_COLS then
				nd += 1
				if not threatDots[nd] then
					local glow = dot(Color3.fromRGB(255, 20, 30), 10)
					local core = dot(Color3.fromRGB(255, 70, 70), 5)
					threatDots[nd] = { glow = glow, core = core }
				end
				local d = threatDots[nd]
				local gs = mcell * 2 * (1 + blink * 0.6)
				d.glow.Visible = true
				d.glow.Size = UDim2.fromOffset(gs, gs)
				d.glow.BackgroundTransparency = 1 - (0.25 + 0.35 * blink)
				d.glow.Position = UDim2.fromOffset(8 + col * mcell, y)
				d.core.Visible = true
				local cs = math.max(5, mcell * 0.9)
				d.core.Size = UDim2.fromOffset(cs, cs)
				d.core.BackgroundColor3 = Color3.fromRGB(255, 40 + 60 * blink, 40 + 60 * blink)
				d.core.BackgroundTransparency = 1 - (0.6 + 0.4 * blink)
				d.core.Position = d.glow.Position
			else
				na += 1
				if not threatArrows[na] then
					local l = label(mapPanel, "", 14)
					l.AnchorPoint = Vector2.new(0.5, 0.5)
					l.TextColor3 = Color3.fromRGB(255, 30, 40)
					l.TextStrokeTransparency = 1
					l.ZIndex = 4
					threatArrows[na] = l
				end
				local behind = col < 0
				local a = threatArrows[na]
				a.Visible = true
				a.Text = if behind then "◀" else "▶"
				a.TextTransparency = 1 - (0.4 + 0.6 * blink)
				a.Position = UDim2.fromOffset(if behind then 2 else 14 + MINIMAP_COLS * mcell, y)
				if behind then
					behindText = true
				else
					aheadText = true
				end
			end
		end
	end
	for i = nd + 1, #threatDots do
		threatDots[i].glow.Visible = false
		threatDots[i].core.Visible = false
	end
	for i = na + 1, #threatArrows do
		threatArrows[i].Visible = false
	end
	if #threatLabels == 0 then
		for i = 1, 2 do
			local l = label(mapPanel, if i == 1 then "後ろ！" else "前", 11)
			l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
			l.TextColor3 = Color3.fromRGB(255, 30, 40)
			l.TextStrokeTransparency = 1
			l.AnchorPoint = Vector2.new(if i == 1 then 0 else 1, 0)
			l.Position = if i == 1 then UDim2.new(0, 8, 1, 2) else UDim2.new(1, -8, 1, 2)
			threatLabels[i] = l
		end
	end
	threatLabels[1].Visible = behindText
	threatLabels[2].Visible = aheadText
	threatLabels[1].TextTransparency = 1 - (0.4 + 0.6 * blink)
	threatLabels[2].TextTransparency = 1 - (0.4 + 0.6 * blink)
	-- vos: rojo en el mapa común; blanco en el actualizado (para no confundirte)
	local meColor = if upgraded then Color3.new(1, 1, 1) else Color3.fromRGB(255, 77, 77)
	meDot.BackgroundColor3 = meColor
	meRing.Color = meColor
	meLine.TextColor3 = meColor
	-- vos y hacia dónde mirás
	local px = 8 + (state.x - startCol) * mcell
	local py = 8 + state.y * mcell
	meDot.Position = UDim2.fromOffset(px, py)
	local a = state.angle + state.lookOffset
	local r = ME_SIZE / 2 + 6
	meLine.Position = UDim2.fromOffset(px + math.cos(a) * r, py + math.sin(a) * r)
	meLine.Rotation = math.deg(a)
end

-- ── Ubicar la zona 4:3, el campo de visión y la luz ──
local viewW, viewH = 800, 600
-- Cómo quedó repartida la pantalla (los botones del celular lo usan)
local screenLayout = { portrait = false, top = 0, bottom = 0, button = 64, safeBottom = 0, size = Vector2.new(800, 600) }
-- Un marco invisible dentro de la zona segura del teléfono: dice cuánto ocupan la
-- muesca de arriba y la barra de inicio de abajo
local safeProbe = Instance.new("ScreenGui")
safeProbe.Name = "ZonaSegura"
safeProbe.IgnoreGuiInset = true
safeProbe.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
safeProbe.ResetOnSpawn = false
safeProbe.Parent = player:WaitForChild("PlayerGui")
-- el celular puede girar: el juego se adapta a horizontal y a vertical
pcall(function()
	player:WaitForChild("PlayerGui").ScreenOrientation = Enum.ScreenOrientation.Sensor
end)

local function layoutScreen()
	-- (en un iPhone camera.ViewportSize deja afuera la muesca y la barra de inicio,
	-- pero el pasillo se dibuja en toda la pantalla: se usa el tamaño real)
	local vp = screenSize()
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	screenLayout.size = vp
	screenLayout.portrait = false
	local aspect = vp.X / vp.Y
	local tanH = math.tan(math.rad(Config.HORIZONTAL_FOV / 2))
	local tanV = tanH / Config.SCREEN_ASPECT
	local w, h
	-- MODO FOTO (solo para sacar capturas en Studio): workspace:SetAttribute("PruebaFoto", true)
	-- -> el pasillo ocupa toda la pantalla y no se ve ninguna interfaz (ni el marco de ojos)
	local photo = workspace:GetAttribute("PruebaFoto") == true
	if photo or hud:GetAttribute("Foto") then
		hud.Enabled = not photo
		hud:SetAttribute("Foto", if photo then true else nil)
	end
	if photo then
		w, h = vp.X, vp.Y
		camera.FieldOfView = math.deg(2 * math.atan(tanH / aspect))
		for _, b in bars do
			b.Size = UDim2.fromOffset(0, 0)
		end
		viewW, viewH = w, h
		view.Position = UDim2.fromOffset(0, 0)
		view.Size = UDim2.fromOffset(w, h)
		darkView.Position = UDim2.fromOffset(0, 0)
		darkView.Size = UDim2.fromOffset(w, h)
		return
	end
	if aspect >= Config.SCREEN_ASPECT then
		h = vp.Y
		w = h * Config.SCREEN_ASPECT
		camera.FieldOfView = math.deg(2 * math.atan(tanV))
		bars[1].Position = UDim2.fromOffset(0, 0)
		bars[1].Size = UDim2.fromOffset((vp.X - w) / 2, vp.Y)
		bars[2].Position = UDim2.fromOffset((vp.X + w) / 2, 0)
		bars[2].Size = UDim2.fromOffset((vp.X - w) / 2, vp.Y)
	elseif vp.Y > vp.X then
		-- CELULAR EN VERTICAL: la vista usa todo el ancho y casi todo el alto.
		-- Arriba, una franja finita (la barra del teléfono); abajo, una más alta
		-- para los botones (dos filas). La cámara mira un poco más alto que el centro
		-- de la vista, casi no se nota.
		w = vp.X
		local size = math.clamp(vp.X * 0.16, 52, 84)
		-- la zona segura comparada con la pantalla entera
		local screenTop = screenMeasure.AbsolutePosition.Y
		local safeTop = math.clamp(safeProbe.AbsolutePosition.Y - screenTop, 0, vp.Y * 0.1)
		local safeBottom = math.clamp((screenTop + vp.Y) - (safeProbe.AbsolutePosition.Y + safeProbe.AbsoluteSize.Y), 0, vp.Y * 0.045) -- (la barra de inicio del iPhone: ~34 px)
		local top = math.max(safeTop + 6, 44)
		local bottom = 2 * size + size * 0.18 + 2 * math.max(14, size * 0.3) + safeBottom
		screenLayout.safeBottom = safeBottom
		h = math.max(w, vp.Y - top - bottom)
		screenLayout.portrait = true
		screenLayout.top = top
		screenLayout.bottom = vp.Y - top - h
		screenLayout.button = size
		-- un poco más de campo vertical que en horizontal (si no, se ve como un tubo)
		camera.FieldOfView = math.deg(2 * math.atan(tanV * 1.25 * vp.Y / h))
		bars[1].Position = UDim2.fromOffset(0, 0)
		bars[1].Size = UDim2.fromOffset(vp.X, top)
		bars[2].Position = UDim2.fromOffset(0, top + h)
		bars[2].Size = UDim2.fromOffset(vp.X, vp.Y - top - h)
		viewW, viewH = w, h
		local pos = UDim2.fromOffset(0, math.floor(top))
		view.Position = pos
		view.Size = UDim2.fromOffset(w, h)
		darkView.Position = pos
		darkView.Size = UDim2.fromOffset(w, h)
		return
	else
		w = vp.X
		h = w / Config.SCREEN_ASPECT
		camera.FieldOfView = math.deg(2 * math.atan(tanV * vp.Y / h))
		bars[1].Position = UDim2.fromOffset(0, 0)
		bars[1].Size = UDim2.fromOffset(vp.X, (vp.Y - h) / 2)
		bars[2].Position = UDim2.fromOffset(0, (vp.Y + h) / 2)
		bars[2].Size = UDim2.fromOffset(vp.X, (vp.Y - h) / 2)
	end
	viewW, viewH = w, h
	-- en píxeles enteros: así las capas de la oscuridad no se ven con rayas en las uniones
	local pos = UDim2.fromOffset(math.floor((vp.X - w) / 2), math.floor((vp.Y - h) / 2))
	view.Position = pos
	view.Size = UDim2.fromOffset(w, h)
	darkView.Position = pos
	darkView.Size = UDim2.fromOffset(w, h)
end

local function updateLighting()
	local on = flashlight.on
	ambientDark.Visible = not on
	vignette.Visible = not on
	beam.Visible = on
	warm.Visible = on
	flickerDark.Visible = on
	for _, f in beamOut do
		f.Visible = on
	end
	-- la oscuridad se acerca a medida que sube la tensión (de 16 a 8 casillas en 300 pasos)
	local tension = math.min(1, state.step / Config.STEPS_TO_MAX_TENSION)
	local fogCells = Config.FOG_CELLS - tension * Config.FOG_TENSION_LOSS
	Lighting.FogEnd = (fogCells + (if on then Config.FLASHLIGHT_FOG_BONUS * flashlight.intensity else 0)) * C
	if not on then
		return
	end
	local i = flashlight.intensity
	-- el haz se mueve un poco al caminar (como la web: 60% del balanceo)
	local cx = viewW / 2
	local cy = viewH / 2 + (state.bob / Config.BOB_HEIGHT) * 8 * (viewH / 450) * 0.6
	local r = math.round(math.min(viewW, viewH) * Config.FLASHLIGHT_RADIUS * (0.9 + 0.1 * i))
	-- todo en píxeles enteros (la zona 4:3 también puede empezar en medio píxel)
	local W, Hh = math.round(viewW), math.round(viewH)
	local l, t = math.round(cx - r), math.round(cy - r)
	local rr, b = l + 2 * r, t + 2 * r
	beam.Position = UDim2.fromOffset(l, t)
	beam.Size = UDim2.fromOffset(2 * r, 2 * r)
	warm.Position = UDim2.fromOffset(l + r, t + r)
	warm.Size = beam.Size
	warm.ImageTransparency = 1 - 0.12 * i
	flickerDark.BackgroundTransparency = 1 - (1 - i) * outsideDark
	-- afuera del círculo: arriba, abajo, izquierda y derecha (pegados al borde, sin superponerse)
	beamOut[1].Position = UDim2.fromOffset(0, 0)
	beamOut[1].Size = UDim2.fromOffset(W, math.max(0, t))
	beamOut[2].Position = UDim2.fromOffset(0, b)
	beamOut[2].Size = UDim2.fromOffset(W, math.max(0, Hh - b))
	beamOut[3].Position = UDim2.fromOffset(0, t)
	beamOut[3].Size = UDim2.fromOffset(math.max(0, l), 2 * r)
	beamOut[4].Position = UDim2.fromOffset(rr, t)
	beamOut[4].Size = UDim2.fromOffset(math.max(0, W - rr), 2 * r)
end

-- Todo lo que sigue va dentro de una función: así cada parte tiene su propio
-- límite de 200 variables de Roblox (Luau) y el juego puede seguir creciendo.
(function()
	-- Estado general: "pasillo" o "tienda"; la transición blanca de la puerta y
	-- el final sin llave (se usan en varias partes, se arman más abajo)
	local gameMode = "pasillo"
	local transition = nil -- { kind = "entrar" | "salir", phase, t }
	local doorDoom = nil -- { t, phase, heard }
	-- Presión de los huecos salteados (se arma después de las entidades)
	local spawnWaitFactor, spawnChanceFactor, entitySpawnBlocked, updateNichePressure
	local pressure = { skipped = 0, seen = setmetatable({}, { __mode = "k" }) }
	-- Entidades nuevas (se arman más abajo)
	local nuevas = nil
	-- El menú principal (se arma antes del teclado)
	local menu = nil
	local reportedSteps = 0 -- últimos pasos mandados al servidor
	-- Las ventanas de compra cada 500 pasos y el boost de pasos (se arman más abajo)
	local ofertas = nil
	local boost = nil -- { mult, untilTime }
	local countThreats = nil -- cuántas entidades hay ahora (de la presión)

	-- ─────────────────────────────────────────────────────────────
	-- MONEDAS: una por cada entidad que echás con la luz o frenás con el escudo.
	-- Sirven para las compras de la ventana de error. Son de cada partida:
	-- al morir volvés a empezar con 0.
	-- ─────────────────────────────────────────────────────────────
	local coins = { count = 0 }
	do
		local box = frame(view, BLACK, 0.45)
		box.AnchorPoint = Vector2.new(1, 0)
		box.Position = UDim2.new(1, -20, 0, 52)
		box.Size = UDim2.fromOffset(88, 30)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = box
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(200, 160, 40)
		stroke.Transparency = 0.4
		stroke.Parent = box
		local icon = Instance.new("ImageLabel")
		icon.BackgroundTransparency = 1
		icon.Image = Config.MONEDAS.ICON
		icon.Size = UDim2.fromOffset(24, 24)
		icon.Position = UDim2.fromOffset(4, 3)
		icon.Parent = box
		local countLabel = label(box, "0", 18)
		countLabel.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		countLabel.TextColor3 = Color3.fromRGB(255, 214, 90)
		countLabel.AnchorPoint = Vector2.new(1, 0.5)
		countLabel.Position = UDim2.new(1, -10, 0.5, 0)
		local pops = {}

		function coins.add(n: number)
			coins.count += n
			local rem = ReplicatedStorage:FindFirstChild("Remotos")
			if rem and rem:FindFirstChild("Moneda") then
				rem.Moneda:FireServer() -- el servidor la guarda
			end
			countLabel.Text = tostring(coins.count)
			workspace:SetAttribute("Monedas", coins.count)
			playSound(Config.MONEDAS.SOUND, 0.7, 1)
			-- "+1" que sube y se apaga
			local pop = label(view, "+" .. n, 20)
			pop.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
			pop.TextColor3 = Color3.fromRGB(255, 220, 100)
			pop.AnchorPoint = Vector2.new(1, 0)
			table.insert(pops, { label = pop, at = now() })
			-- la caja late
			box.Size = UDim2.fromOffset(100, 34)
		end

		-- el saldo que viene del servidor (o que queda después de comprar)
		function coins.set(n: number)
			coins.count = n
			countLabel.Text = tostring(n)
			workspace:SetAttribute("Monedas", n)
		end

		function coins.visual(show: boolean)
			box.Visible = show
			local t = now()
			for i = #pops, 1, -1 do
				local p = pops[i]
				local k = (t - p.at) / 1.2
				if k >= 1 then
					p.label:Destroy()
					table.remove(pops, i)
				else
					p.label.Position = UDim2.new(1, -24, 0, 86 - k * 30)
					p.label.TextTransparency = k * k
				end
			end
			local s0 = box.Size
			if s0.X.Offset > 88 then
				box.Size = UDim2.fromOffset(math.max(88, s0.X.Offset - 1), math.max(30, s0.Y.Offset - 0.4))
			end
		end
	end

	-- ─────────────────────────────────────────────────────────────
	-- BOB (el ojo; STALKER de la web)
	-- Aparece en el pasillo DETRÁS tuyo, a 6 casillas, flotando a la altura de
	-- los ojos. Te avisa con un suspiro que llega desde atrás.
	--  - Si NO lo mirás, se va acercando de a poco (aunque camines, te sigue).
	--  - Si te das vuelta y lo mirás (S), se queda quieto.
	--  - Si lo mirás con la linterna prendida, se deshace en tiras y desaparece.
	--  - Si llega hasta vos, te atrapa.
	-- Sonido: retumbo grave, chillido que sube al acercarse, parpadeos húmedos y
	-- respiración; todo apagado ("de espaldas") cuando está detrás y nítido
	-- cuando lo mirás. Los sonidos son grabaciones de los sintetizados de la web.
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local BOB, SHEET, randomBetween, getTension, calmZone, bobFrameIndex
	local bobFrameOffset, lowpassGain, approach, destroyBobAudio, stopBobAudio, applyBobAudio
	local bob, nextBobAt, killPlayer, updateBob, updateBobVisual
	do
		BOB = Config.BOB
		SHEET = BOB.SHEET

		function randomBetween(range): number
			return range[1] + math.random() * (range[2] - range[1])
		end

		function getTension(): number
			return math.min(1, state.step / Config.STEPS_TO_MAX_TENSION)
		end

		function calmZone(): boolean
			-- cerca de la puerta de la tienda (y en la tienda) no aparecen entidades
			if gameMode == "tienda" or transition or workspace:GetAttribute("PruebaCalma") then
				return true -- (PruebaCalma: modo de prueba sin entidades)
			end
			if not Corridor.doorPassed and state.x > Config.DOOR_COL - Config.SHOP_CALM_COLUMNS then
				return true
			end
			-- también antes de una puerta de descanso
			for col in Corridor.restCols do
				if not Corridor.restPassed[col] and state.x > col - Config.SHOP_CALM_COLUMNS and state.x < col then
					return true
				end
			end
			return false
		end

		function bobFrameIndex(speed: number): number
			return math.floor(now() * 1000 * speed / SHEET.frameMs) % SHEET.frames
		end

		function bobFrameOffset(index: number): Vector2
			return Vector2.new((index % SHEET.columns) * SHEET.w, math.floor(index / SHEET.columns) * SHEET.h)
		end

		-- La imagen: una tarjeta que siempre mira a la cámara, partida en tiras
		-- (así se puede deshacer en tiras como en la web)
		local bobWidth = BOB.WIDTH * Config.WALL_HEIGHT
		local bobHeight = bobWidth * SHEET.h / SHEET.w
		local bobPart = Instance.new("Part")
		bobPart.Name = "Bob"
		bobPart.Anchored = true
		bobPart.CanCollide = false
		bobPart.CanQuery = false
		bobPart.CanTouch = false
		bobPart.CastShadow = false
		bobPart.Transparency = 1
		bobPart.Size = Vector3.new(bobWidth, bobHeight, 0.05)
		local bobGui = Instance.new("SurfaceGui")
		bobGui.Face = Enum.NormalId.Front
		bobGui.LightInfluence = 0
		bobGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		bobGui.CanvasSize = Vector2.new(SHEET.w * 4, SHEET.h * 4)
		bobGui.Parent = bobPart
		local bobStrips = {}
		local stripW = SHEET.w / BOB.STRIPS
		for i = 0, BOB.STRIPS - 1 do
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.BorderSizePixel = 0
			img.Image = BOB.IMAGE
			img.ImageRectSize = Vector2.new(stripW, SHEET.h)
			img.Size = UDim2.fromScale(1 / BOB.STRIPS, 1)
			img.Position = UDim2.fromScale(i / BOB.STRIPS, 0)
			img.Parent = bobGui
			bobStrips[i + 1] = img
		end

		-- Advertencia roja en los bordes cuando se acerca y no lo mirás
		local bobVignette = Instance.new("ImageLabel")
		bobVignette.BackgroundTransparency = 1
		bobVignette.Image = Config.IMAGES.Vineta
		bobVignette.ImageColor3 = Color3.fromRGB(40, 0, 0)
		bobVignette.Size = UDim2.fromScale(1, 1)
		bobVignette.ZIndex = 0
		bobVignette.Visible = false
		bobVignette.Parent = view

		-- ── Sonido de Bob ──
		-- El filtro "de espaldas" de la web (un pasabajos) se calcula como volumen:
		-- cuánto deja pasar un pasabajos de Q=1 a esa frecuencia.
		function lowpassGain(freq: number, cutoff: number): number
			local r = freq / cutoff
			return 1 / math.sqrt((1 - r * r) ^ 2 + r * r)
		end

		function approach(current: number, target: number, tau: number, dt: number): number
			return current + (target - current) * (1 - math.exp(-dt / tau))
		end

		local bobAudio = nil

		local function loopSound(id: string): Sound
			local s = Instance.new("Sound")
			s.SoundId = id
			s.Looped = true
			s.Volume = 0
			s.Parent = camera
			s:Play()
			return s
		end

		function destroyBobAudio()
			if not bobAudio then
				return
			end
			bobAudio.retumbo:Destroy()
			bobAudio.chillido:Destroy()
			bobAudio.respiracion:Destroy()
			bobAudio = nil
		end

		local function startBobAudio()
			destroyBobAudio()
			playSound(BOB.SOUNDS.Suspiro, 1, 1)
			bobAudio = {
				started = now(),
				stopping = false,
				stopAt = 0,
				master = 0,
				cutoff = 900,
				drone = 0,
				whineFreq = 1700,
				whine = 0,
				breath = 0,
				-- objetivos (setTargetAtTime de la web)
				cutoffT = 900,
				droneT = 0,
				whineFreqT = 1700,
				whineT = 0,
				breathT = 0,
				retumbo = loopSound(BOB.SOUNDS.Retumbo),
				chillido = loopSound(BOB.SOUNDS.Chillido),
				respiracion = loopSound(BOB.SOUNDS.Respiracion),
				nextBlink = now() + 2.5,
			}
		end

		function stopBobAudio()
			if bobAudio and not bobAudio.stopping then
				bobAudio.stopping = true
				bobAudio.stopAt = now()
			end
		end

		-- Cada cuadro: lleva los valores hacia su objetivo y los aplica a los sonidos
		function applyBobAudio(dt: number)
			local a = bobAudio
			if not a then
				return
			end
			local masterTarget = if a.stopping then 0 elseif now() >= a.started + 1.2 then 0.55 else 0
			a.master = approach(a.master, masterTarget, if a.stopping then 0.15 else 0.8, dt)
			a.cutoff = approach(a.cutoff, a.cutoffT, 0.1, dt)
			a.drone = approach(a.drone, a.droneT, 0.2, dt)
			a.whineFreq = approach(a.whineFreq, a.whineFreqT, 0.3, dt)
			a.whine = approach(a.whine, a.whineT, 0.2, dt)
			a.breath = approach(a.breath, a.breathT, 0.3, dt)
			a.retumbo.Volume = a.master * a.drone / 0.45 * lowpassGain(48, a.cutoff)
			a.chillido.Volume = a.master * a.whine / 0.5 * lowpassGain(a.whineFreq, a.cutoff)
			a.chillido.PlaybackSpeed = a.whineFreq / 1700
			a.respiracion.Volume = a.master * a.breath / 1.279 * lowpassGain(800, a.cutoff)
			if a.stopping and now() > a.stopAt + 1 then
				destroyBobAudio()
			end
		end

		bob = nil
		nextBobAt = now() + randomBetween(BOB.COOLDOWN)

		local function updateBobAudio(s)
			local a = bobAudio
			if not a or a.stopping then
				return
			end
			local c = if s.fading then 0 else s.closeness
			a.cutoffT = if s.watched then 7000 else 700 + c * 900
			a.droneT = 0.25 + c * 0.55
			a.whineFreqT = 1700 + c * 1700
			a.whineT = if s.watched then 0.015 else 0.02 + 0.07 * c * c
			a.breathT = if c > 0.5 then (c - 0.5) * 0.9 else 0
			local t = now()
			-- parpadeos húmedos, más seguidos cuanto más cerca
			if t >= a.nextBlink then
				playSound(BOB.SOUNDS.Parpadeo, a.master * (0.5 + c * 0.6) * lowpassGain(600, a.cutoff), 1)
				a.nextBlink = t + (3.5 - c * 2.7) * (0.7 + math.random() * 0.6)
			end
			-- latidos cuando ya está muy cerca y no lo mirás
			if not s.watched and c > 0.55 then
				if t - s.lastBeat > 1.1 - c * 0.6 then
					s.lastBeat = t
					playSound(BOB.SOUNDS.Latido, 0.3 + c * 0.6, 1)
				end
			end
		end

		local function isWatchingBob(): boolean
			-- mirando hacia atrás (S) y con el giro casi terminado
			return math.abs(state.lookOffset - math.pi) < 0.35
		end

		local function spawnBob(): boolean
			if state.x - BOB.START_DISTANCE < 1.5 then
				return false -- no hay pasillo atrás
			end
			bob = { dist = BOB.START_DISTANCE, alpha = 1, fading = false, closeness = 0, watched = false, lastBeat = 0 }
			startBobAudio()
			return true
		end

		local function removeBob()
			stopBobAudio()
			bob = nil
			nextBobAt = now() + randomBetween(BOB.COOLDOWN) * (1 - getTension() * 0.4) * spawnWaitFactor()
		end


		function updateBob(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaBob", true) -> aparece ya
			if workspace:GetAttribute("PruebaBob") then
				workspace:SetAttribute("PruebaBob", nil)
				if not bob then
					spawnBob()
				end
			end
			local t = now()
			if not bob then
				if state.step >= BOB.MIN_STEPS and t >= nextBobAt and not entitySpawnBlocked() then
					if not spawnBob() then
						nextBobAt = t + 2
					end
				end
				return
			end
			local s = bob
			if s.fading then
				s.alpha -= dt / BOB.FADE_OUT
				if s.alpha <= 0 then
					removeBob()
					return
				end
				updateBobAudio(s)
				return
			end
			s.watched = isWatchingBob()
			local lit = flashlight.on and flashlight.intensity > 0.5
			if s.watched and lit then
				s.fading = true
				coins.add(1)
				playSound(BOB.SOUNDS.Desaparecer, 1, 1)
				return
			end
			if not s.watched then
				s.dist -= (BOB.SPEED + getTension() * 0.12) * dt
			end
			s.closeness = math.clamp(1 - (s.dist - BOB.KILL_DISTANCE) / (BOB.START_DISTANCE - BOB.KILL_DISTANCE), 0, 1)
			if s.dist <= BOB.KILL_DISTANCE then
				killPlayer("ojo")
				return
			end
			updateBobAudio(s)
		end

		function updateBobVisual()
			local s = bob
			if not s then
				bobPart.Parent = nil
				bobVignette.Visible = false
				return
			end
			local camPos = camera.CFrame.Position
			local pos = Vector3.new((state.x - s.dist) * C, Config.EYE_HEIGHT + state.bob, state.y * C)
			bobPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
			bobPart.Parent = workspace
			-- brilla un poco en la oscuridad: la niebla lo oscurece menos que al resto
			local fogCells = Lighting.FogEnd / C
			local darkness = math.min(0.85, (s.dist / fogCells) * 0.6)
			local shade = Color3.new(1 - darkness, 1 - darkness, 1 - darkness)
			local base = bobFrameOffset(bobFrameIndex(1))
			for i, img in bobStrips do
				img.ImageRectOffset = base + Vector2.new((i - 1) * stripW, 0)
				img.ImageColor3 = shade
				img.Visible = not s.fading or math.random() <= s.alpha -- se deshace en tiras
			end
			-- viñeta roja que late cuando se acerca y no lo mirás
			if s.fading or s.watched or s.closeness < 0.35 then
				bobVignette.Visible = false
			else
				local d = (s.closeness - 0.35) / 0.65
				local beat = 0.6 + 0.4 * math.sin(now() * 1000 / 140)
				bobVignette.Visible = true
				bobVignette.ImageTransparency = 1 - 0.6 * d * beat
			end
		end
	end -- Bob

	-- ─────────────────────────────────────────────────────────────
	-- ENTIDADES DE LOS HUECOS (la Muñeca; después Boba)
	-- De vez en cuando aparece una entidad en un hueco unos pasos adelante.
	--  - Mirarla sin luz por mucho tiempo, o quedarse quieto al lado de su hueco,
	--    hace que te atrape.
	--  - Para evitarla: volver la vista al pasillo y seguir caminando.
	--  - Con la linterna prendida, mirarla la deshace en tiras.
	-- Cada tipo tiene su imagen, su sonido de tensión y su susto. Los sonidos
	-- salen del hueco (izquierda o derecha) como en la web.
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local ENT, entity, nextEntityAt, destroyEntityAudio, applyEntityAudio, updateEntities
	local updateEntityVisual
	do
		ENT = Config.ENTITY
		entity = nil
		nextEntityAt = now() + randomBetween(ENT.COOLDOWN)

		-- La tarjeta de la imagen, partida en tiras (para el "glitch" y el deshacerse)
		local entPart = Instance.new("Part")
		entPart.Name = "Entidad"
		entPart.Anchored = true
		entPart.CanCollide = false
		entPart.CanQuery = false
		entPart.CanTouch = false
		entPart.CastShadow = false
		entPart.Transparency = 1
		local entGui = Instance.new("SurfaceGui")
		entGui.Face = Enum.NormalId.Front
		entGui.LightInfluence = 0
		entGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		entGui.Parent = entPart
		local entStrips = {}
		for i = 0, ENT.STRIPS - 1 do
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.BorderSizePixel = 0
			img.Size = UDim2.fromScale(1 / ENT.STRIPS, 1)
			img.Position = UDim2.fromScale(i / ENT.STRIPS, 0)
			img.Parent = entGui
			entStrips[i + 1] = img
		end
		-- De dónde salen sus sonidos (un punto en el hueco)
		local entSoundPart = Instance.new("Part")
		entSoundPart.Name = "SonidoEntidad"
		entSoundPart.Anchored = true
		entSoundPart.CanCollide = false
		entSoundPart.CanQuery = false
		entSoundPart.CanTouch = false
		entSoundPart.Transparency = 1
		entSoundPart.Size = Vector3.new(0.2, 0.2, 0.2)
		entSoundPart.Parent = workspace

		-- Viñeta roja y estática cuando hay peligro
		local entVignette = Instance.new("ImageLabel")
		entVignette.BackgroundTransparency = 1
		entVignette.Image = Config.IMAGES.Vineta
		entVignette.ImageColor3 = Color3.fromRGB(120, 0, 0)
		entVignette.Size = UDim2.fromScale(1, 1)
		entVignette.ZIndex = 0
		entVignette.Visible = false
		entVignette.Parent = view
		local entStatic = {}
		for i = 1, 14 do
			local l = frame(view, Color3.new(1, 1, 1), 1)
			l.Size = UDim2.new(1, 0, 0, 1)
			l.ZIndex = 0
			l.Visible = false
			entStatic[i] = l
		end

		local function entityLook(e)
			return e.def.looks[e.def.look]
		end

		-- ── Sonido de la entidad ──
		-- Todo sale de entSoundPart; con un alcance enorme no baja con la distancia,
		-- solo se ubica a izquierda o derecha (como el panner de la web).
		local entAudio = nil

		local function entSound(id: string, looped: boolean): Sound
			local s = Instance.new("Sound")
			s.SoundId = id
			s.Looped = looped
			s.Volume = 0
			s.RollOffMode = Enum.RollOffMode.Inverse
			s.RollOffMinDistance = 10000
			s.RollOffMaxDistance = 10001
			s.Parent = entSoundPart
			return s
		end

		local function entOneShot(id: string, volume: number, speed: number)
			local s = entSound(id, false)
			s.Volume = volume
			s.PlaybackSpeed = speed
			s:Play()
			s.Ended:Once(function()
				s:Destroy()
			end)
			task.delay(6, function()
				if s.Parent then
					s:Destroy()
				end
			end)
		end

		function destroyEntityAudio()
			if not entAudio then
				return
			end
			for _, loop in entAudio.loops do
				loop:Destroy()
			end
			entAudio = nil
		end

		-- Cada capa en bucle: { vol, volT, rate, rateT, base }; el volumen final es
		-- master * vol (ya dividido por lo que se amplificó al grabarlo)
		local function startEntityAudio(e)
			destroyEntityAudio()
			local snd = e.def.sounds
			entAudio = {
				typeId = e.typeId,
				stopping = false,
				stopAt = 0,
				master = 0,
				masterT = 0,
				loops = {},
				layers = {},
			}
			local function layer(name: string, id: string, rate: number)
				local sound = entSound(id, true)
				sound:Play()
				entAudio.loops[name] = sound
				entAudio.layers[name] = { vol = 0, volT = 0, rate = rate, rateT = rate, base = rate }
			end
			if e.typeId == "muneca" then
				layer("chatter", snd.Castaneteo, 18)
				layer("ring", snd.Pitido, 1)
				entAudio.noteIndex = 0
				entAudio.nextNote = 0
				entAudio.nextGiggle = now() + 1.5 + math.random() * 2.5
			elseif e.typeId == "sombra" then
				layer("breath", snd.Respiracion, 1)
				layer("rumble", snd.Retumbo, 1)
				layer("rattle", snd.Estertor, 24)
				layer("cluster", snd.Acorde, 1)
				entAudio.layers.rumble.volT = 0.55 / 0.45
				entAudio.cycleStart = now()
			end
		end

		local function stopEntityAudio()
			if entAudio and not entAudio.stopping then
				entAudio.stopping = true
				entAudio.stopAt = now()
			end
		end

		local function midiToFreq(m: number): number
			return 440 * 2 ^ ((m - 69) / 12)
		end

		-- presenceMuneca.update de la web
		local function updateMunecaAudio(e, a, d: number, t: number)
			-- caja de música: cada vez más lenta y desafinada con el peligro
			if t >= a.nextNote then
				local melody = e.def.melody
				local midi = melody[a.noteIndex % #melody + 1]
				local detune = (math.random() - 0.5) * (0.4 + d * 1.6)
				local freq = midiToFreq(midi + detune) * (1 - d * 0.08)
				entOneShot(e.def.sounds.Nota, a.master * 0.5, freq / 440)
				a.noteIndex += 1
				a.nextNote = t + (0.34 + d * 0.42) * (0.9 + math.random() * 0.3)
			end
			-- risitas al azar, más seguidas y más agudas con el peligro
			if t >= a.nextGiggle then
				local list = e.def.sounds.Risitas
				entOneShot(list[math.random(1, #list)], a.master * 0.9 * (0.16 + d * 0.2) / 0.5, 1 + d * 0.25)
				a.nextGiggle = t + (2.2 + math.random() * 4) * (1 - d * 0.7)
			end
			a.layers.chatter.volT = if d > 0.25 then 0.25 * d else 0
			a.layers.chatter.rateT = 18 + d * 14
			a.layers.ring.volT = 0.03 * d * d / 0.45
		end

		-- presenceSombra.update de la web (Boba)
		local function updateSombraAudio(e, a, d: number, t: number)
			-- la respiración se acelera con el peligro
			local speed = 1 + d * 1.3
			local inhale = 1.6 / speed
			local exhale = 2.2 / speed
			local phase = t - a.cycleStart
			if phase > inhale + exhale then
				a.cycleStart = t
				phase = 0
			end
			local exhaling = phase >= inhale
			local level
			if not exhaling then
				level = math.sin(phase / inhale * math.pi) * 0.55
			else
				level = math.sin((phase - inhale) / exhale * math.pi) * 0.85
			end
			a.layers.breath.volT = level * (0.7 + d * 0.6) / 1.961
			-- estertor al exhalar (y siempre que el peligro es alto)
			local rattling = (exhaling and d > 0.1) or d > 0.6
			a.layers.rattle.volT = (if rattling then 0.12 + d * 0.35 else 0) / 1.758
			a.layers.rattle.rateT = 18 + math.random() * 14
			a.layers.cluster.volT = 0.25 * d / 0.292
		end

		-- updateEntityAudio de la web
		local function updateEntityAudio(e)
			local a = entAudio
			if not a or a.stopping then
				return
			end
			local near = math.max(0, 1 - math.abs(e.cellX + 0.5 - state.x) / 7)
			a.masterT = 0.34 * near * near * math.max(0, e.alpha)
			local d = e.danger
			local t = now()
			if a.typeId == "muneca" then
				updateMunecaAudio(e, a, d, t)
			elseif a.typeId == "sombra" then
				updateSombraAudio(e, a, d, t)
			end
			-- latidos (comunes a todas): se aceleran con el peligro
			if d > 0.12 and t - e.lastBeat > 1.0 - d * 0.6 then
				e.lastBeat = t
				playSound(BOB.SOUNDS.Latido, 0.4 + d * 0.6, 1)
			end
		end

		function applyEntityAudio(dt: number)
			local a = entAudio
			if not a then
				return
			end
			local target = if a.stopping then 0 else a.masterT
			a.master = approach(a.master, target, if a.stopping then 0.12 else 0.1, dt)
			for name, l in a.layers do
				l.vol = approach(l.vol, l.volT, 0.08, dt)
				l.rate = approach(l.rate, l.rateT, 0.05, dt)
				a.loops[name].Volume = a.master * l.vol
				a.loops[name].PlaybackSpeed = l.rate / l.base
			end
			if a.stopping and now() > a.stopAt + 0.8 then
				destroyEntityAudio()
			end
		end

		local function entitySideAngle(e): number
			return if e.row < CY then LOOK_KEYS[Enum.KeyCode.A].angle else LOOK_KEYS[Enum.KeyCode.D].angle
		end

		local function spawnEntity(forcedType: string?): boolean
			local px = math.floor(state.x)
			local candidates = {}
			for cx = px + 2, px + 7 do
				if Corridor.isNicheColumn(cx) then
					local taken = false
					for _, it in items do
						if not it.picked and it.cellX == cx then
							taken = true
						end
					end
					if not taken then
						for _, row in { CY - 1, CY + 1 } do
							if Corridor.tileAt(cx, row) ~= "#" then
								table.insert(candidates, { cx = cx, row = row })
							end
						end
					end
				end
			end
			if #candidates == 0 then
				return false
			end
			local spot = candidates[math.random(1, #candidates)]
			local typeId = forcedType or Config.ENTITY_POOL[math.random(1, #Config.ENTITY_POOL)]
			local def = Config.ENTITY_TYPES[typeId]
			entity = {
				typeId = typeId,
				def = def,
				cellX = spot.cx,
				row = spot.row,
				alpha = 1, -- solo baja al deshacerse (cuántas tiras quedan), nunca su opacidad
				fading = false,
				gaze = 0,
				linger = 0,
				danger = 0,
				lastBeat = 0,
			}
			local look = entityLook(entity)
			local sw, sh = def.sprite.w, def.sprite.h
			entGui.CanvasSize = Vector2.new(sw, sh)
			for _, img in entStrips do
				img.Image = look.image
				img.ImageRectSize = Vector2.new(sw / ENT.STRIPS, sh)
			end
			local h = def.height * Config.WALL_HEIGHT
			entPart.Size = Vector3.new(h * sw / sh, h, 0.05)
			entSoundPart.Position = Vector3.new((spot.cx + 0.5) * C, Config.EYE_HEIGHT, (spot.row + 0.5) * C)
			-- modo de prueba: dónde apareció (columna y lado)
			workspace:SetAttribute("PruebaEntidadEn", string.format("%d %s", spot.cx, if spot.row < CY then "A" else "D"))
			startEntityAudio(entity)
			playSfx("entidadCrujido")
			return true
		end

		local function removeEntity()
			stopEntityAudio()
			entity = nil
			nextEntityAt = now() + randomBetween(ENT.COOLDOWN) * (1 - getTension() * 0.5) * spawnWaitFactor()
		end

		function updateEntities(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaEntidad", "muneca") -> aparece ya
			-- workspace:SetAttribute("PruebaMuneca", "clara") -> cambia la foto de la Muñeca
			local munecaLook = workspace:GetAttribute("PruebaMuneca")
			if typeof(munecaLook) == "string" then
				workspace:SetAttribute("PruebaMuneca", nil)
				local def = Config.ENTITY_TYPES.muneca
				if def.looks[munecaLook] then
					def.look = munecaLook
				end
			end
			local forced = workspace:GetAttribute("PruebaEntidad")
			if typeof(forced) == "string" then
				workspace:SetAttribute("PruebaEntidad", nil)
				if Config.ENTITY_TYPES[forced] then
					if entity then
						destroyEntityAudio()
						entity = nil
					end
					spawnEntity(forced)
				end
			end
			local t = now()
			if not entity then
				if state.step >= ENT.MIN_STEPS and t >= nextEntityAt and not state.move and not entitySpawnBlocked() then
					if not spawnEntity() then
						nextEntityAt = t + 1.5 -- no había hueco libre: probar en un rato
					end
				end
				return
			end
			local e = entity
			local px = math.floor(state.x)
			if px > e.cellX + 2 then
				removeEntity() -- quedó atrás
				return
			end
			if e.fading then
				e.alpha -= dt / ENT.FADE_OUT
				e.danger = math.max(0, e.danger - dt * 2)
				if e.alpha <= 0 then
					removeEntity()
					return
				end
				updateEntityAudio(e)
				return
			end
			local adjacent = px == e.cellX and not state.move
			local side = entitySideAngle(e)
			local looking = adjacent and state.lookTarget == side and math.abs(state.lookOffset - side) < 0.35
			local lit = flashlight.on and flashlight.intensity > 0.5
			if looking and lit then
				-- la luz la deshace
				e.fading = true
				coins.add(1)
				e.gaze = 0
				e.linger = 0
				playSound(BOB.SOUNDS.Desaparecer, 1, 1)
				return
			end
			e.gaze = if looking then e.gaze + dt else math.max(0, e.gaze - dt * 1.5)
			e.linger = if adjacent then e.linger + dt else math.max(0, e.linger - dt * 2)
			local tension = getTension()
			local gazeLimit = ENT.GAZE_LIMIT - tension * 0.4
			local lingerLimit = ENT.LINGER_LIMIT - tension * 1.0
			e.danger = math.min(1, math.max(e.gaze / gazeLimit, e.linger / lingerLimit))
			if e.gaze >= gazeLimit or e.linger >= lingerLimit then
				killPlayer(e.typeId)
				return
			end
			updateEntityAudio(e)
		end

		function updateEntityVisual()
			local e = entity
			local d = if e then e.danger else 0
			-- viñeta roja que late y estática cuando hay peligro
			if e and d > 0.05 then
				local beat = 0.6 + 0.4 * math.sin(now() * 1000 / (120 - d * 60))
				entVignette.Visible = true
				entVignette.ImageTransparency = 1 - 0.55 * d * beat
				local lines = math.floor(d * 14)
				for i, l in entStatic do
					l.Visible = i <= lines
					if i <= lines then
						l.Position = UDim2.fromOffset(0, math.random() * viewH)
						l.Size = UDim2.new(1, 0, 0, 1 + math.random() * 2)
						l.BackgroundTransparency = 1 - math.random() * 0.08 * d
					end
				end
			else
				entVignette.Visible = false
				for _, l in entStatic do
					l.Visible = false
				end
			end
			if not e then
				entPart.Parent = nil
				return
			end
			local camPos = camera.CFrame.Position
			local h = e.def.height * Config.WALL_HEIGHT
			local bottom = e.def.elevation * Config.WALL_HEIGHT + state.bob
			local pos = Vector3.new((e.cellX + 0.5) * C, bottom + h / 2, (e.row + 0.5) * C)
			entPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
			-- oscurecida por la niebla según qué tan lejos está (hacia donde mirás)
			local yaw = state.angle + state.lookOffset
			local rel = Vector2.new(e.cellX + 0.5 - state.x, e.row + 0.5 - state.y)
			local forward = rel.X * math.cos(yaw) + rel.Y * math.sin(yaw)
			local darkness = math.max(0, forward) / (Lighting.FogEnd / C)
			if forward < 0.15 or darkness >= 1 then
				entPart.Parent = nil
				return
			end
			entPart.Parent = workspace
			local level = math.round(darkness * 40) / 40
			local shade = Color3.new(1 - level, 1 - level, 1 - level)
			-- con peligro la imagen "se rompe" (tiras corridas)
			local bandShift = if d > 0.2 and math.random() < d * 0.5 then (math.random() - 0.5) * d * 0.25 else 0
			for i, img in entStrips do
				local u = (i - 1) / ENT.STRIPS + bandShift
				if d > 0.4 and math.random() < d * 0.08 then
					u += (math.random() - 0.5) * 0.2
				end
				local visible = u >= 0 and u < 1 and (not e.fading or math.random() <= e.alpha)
				img.Visible = visible
				if visible then
					img.ImageRectOffset = Vector2.new(math.floor(u * e.def.sprite.w), 0)
					img.ImageColor3 = shade
				end
			end
		end
	end -- entidades

	-- ─────────────────────────────────────────────────────────────
	-- SONIDOS "PEGADOS" A UN LUGAR
	-- Un sonido dentro de una pieza invisible: se oye a izquierda o derecha según
	-- dónde esté, pero sin bajar con la distancia (como el panner de la web).
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local soundPoint, pointSound, pointOneShot, leftEar, viewBasis
	do
		function soundPoint(name: string): Part
			local part = Instance.new("Part")
			part.Name = name
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Transparency = 1
			part.Size = Vector3.new(0.2, 0.2, 0.2)
			part.Parent = workspace
			return part
		end

		function pointSound(parent: Instance, id: string, looped: boolean): Sound
			local snd = Instance.new("Sound")
			snd.SoundId = id
			snd.Looped = looped
			snd.Volume = 0
			snd.RollOffMode = Enum.RollOffMode.Inverse
			snd.RollOffMinDistance = 10000
			snd.RollOffMaxDistance = 10001
			snd.Parent = parent
			return snd
		end

		function pointOneShot(parent: Instance, id: string, volume: number)
			local snd = pointSound(parent, id, false)
			snd.Volume = volume
			snd:Play()
			snd.Ended:Once(function()
				snd:Destroy()
			end)
			task.delay(8, function()
				if snd.Parent then
					snd:Destroy()
				end
			end)
		end

		-- El "oído izquierdo": una pieza que sigue a la cámara, a la izquierda
		leftEar = soundPoint("OidoIzquierdo")

		-- Dirección de la vista y su derecha (en casillas: x = adelante, y = costado)
		function viewBasis()
			local yaw = state.angle + state.lookOffset
			return Vector2.new(math.cos(yaw), math.sin(yaw)), Vector2.new(-math.sin(yaw), math.cos(yaw))
		end
	end -- sonidos en un lugar

	-- ─────────────────────────────────────────────────────────────
	-- EL OBSERVADOR
	-- No mata: solo incomoda. Se asoma desde un hueco del lado IZQUIERDO, lejos
	-- (5 a 9 casillas adelante). Sale despacio de costado, te mira, susurra
	-- "I see you" y vuelve a meterse. Si te acercás demasiado, se esconde antes.
	-- La imagen es media cara: el lado cortado queda pegado a la esquina del
	-- hueco, como si la otra mitad estuviera escondida detrás de la pared.
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local OBS, watcher, nextWatcherAt, stopWatcherAudio, applyWatcherAudio, updateWatcher
	local updateWatcherVisual
	do
		OBS = Config.OBSERVADOR
		watcher = nil
		nextWatcherAt = now() + randomBetween(OBS.COOLDOWN)

		local obsPart = Instance.new("Part")
		obsPart.Name = "Observador"
		obsPart.Anchored = true
		obsPart.CanCollide = false
		obsPart.CanQuery = false
		obsPart.CanTouch = false
		obsPart.CastShadow = false
		obsPart.Transparency = 1
		local obsGui = Instance.new("SurfaceGui")
		obsGui.Face = Enum.NormalId.Front
		obsGui.LightInfluence = 0
		obsGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		obsGui.PixelsPerStud = 64
		obsGui.Parent = obsPart
		local obsClip = Instance.new("Frame") -- recorta lo que queda detrás de la esquina
		obsClip.BackgroundTransparency = 1
		obsClip.ClipsDescendants = true
		obsClip.Size = UDim2.fromScale(1, 1)
		obsClip.Parent = obsGui
		local obsImg = Instance.new("ImageLabel")
		obsImg.BackgroundTransparency = 1
		obsImg.Image = OBS.IMAGE
		obsImg.Parent = obsClip
		local obsSound = soundPoint("SonidoObservador")

		local watcherAudio = nil

		local function startWatcherAudio()
			if watcherAudio then
				watcherAudio.wind:Destroy()
				watcherAudio.ring:Destroy()
			end
			watcherAudio = {
				master = 0,
				stopping = false,
				stopAt = 0,
				wind = pointSound(obsSound, OBS.SOUNDS.Viento, true),
				ring = pointSound(obsSound, OBS.SOUNDS.Pitido, true),
			}
			watcherAudio.wind:Play()
			watcherAudio.ring:Play()
		end

		function stopWatcherAudio()
			if watcherAudio and not watcherAudio.stopping then
				watcherAudio.stopping = true
				watcherAudio.stopAt = now()
			end
		end

		function applyWatcherAudio(dt: number)
			local a = watcherAudio
			if not a then
				return
			end
			a.master = approach(a.master, if a.stopping then 0 else 0.22, if a.stopping then 0.25 else 0.6, dt)
			a.wind.Volume = a.master
			a.ring.Volume = a.master
			if a.stopping and now() > a.stopAt + 1.5 then
				a.wind:Destroy()
				a.ring:Destroy()
				watcherAudio = nil
			end
		end

		-- "I see you" susurrado: pegado al oído izquierdo, con un eco tenue desde él
		local function sayISeeYou()
			if not watcherAudio then
				return
			end
			pointOneShot(leftEar, OBS.SOUNDS.Susurro, 1)
			pointOneShot(obsSound, OBS.SOUNDS.Eco, watcherAudio.master)
		end

		local function spawnWatcher(): boolean
			local px = math.floor(state.x)
			local options = {}
			for cx = px + OBS.DISTANCE[1], px + OBS.DISTANCE[2] do
				if Corridor.isNicheColumn(cx) and Corridor.tileAt(cx, CY - 1) ~= "#" then
					local taken = entity ~= nil and entity.cellX == cx
					for _, it in items do
						if not it.picked and it.cellX == cx then
							taken = true
						end
					end
					if not taken then
						table.insert(options, cx)
					end
				end
			end
			if #options == 0 then
				return false
			end
			watcher = {
				cellX = options[math.random(1, #options)],
				phase = "asoma", -- asoma -> mira -> vuelve
				t = 0,
				stare = 2.6 + math.random() * 1.4,
				out = 0, -- 0 = escondido en el hueco, 1 = asomado al pasillo
				spoke = false,
			}
			workspace:SetAttribute("PruebaObservadorEn", watcher.cellX) -- modo de prueba
			startWatcherAudio()
			return true
		end

		function updateWatcher(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaObservador", true) -> aparece ya
			-- (con un número: aparece en el primer hueco izquierdo desde esa columna)
			local forced = workspace:GetAttribute("PruebaObservador")
			if forced then
				workspace:SetAttribute("PruebaObservador", nil)
				if watcher then
					stopWatcherAudio()
					watcher = nil
				end
				if typeof(forced) == "number" then
					for cx = math.floor(forced), math.floor(forced) + 200 do
						if Corridor.isNicheColumn(cx) and Corridor.tileAt(cx, CY - 1) ~= "#" then
							watcher = { cellX = cx, phase = "asoma", t = 0, stare = 3, out = 0, spoke = false }
							workspace:SetAttribute("PruebaObservadorEn", cx)
							startWatcherAudio()
							break
						end
					end
				else
					spawnWatcher()
				end
			end
			local t = now()
			if not watcher then
				if state.step >= OBS.MIN_STEPS and t >= nextWatcherAt and not state.move and not entitySpawnBlocked() then
					if not spawnWatcher() then
						nextWatcherAt = t + 2
					end
				end
				return
			end
			local w = watcher
			w.t += dt
			local distance = w.cellX + 0.5 - state.x
			-- si te acercás mucho (o lo pasaste), se mete enseguida
			if w.phase ~= "vuelve" and distance < OBS.HIDE_DISTANCE then
				w.phase = "vuelve"
				w.t = 0
				w.fast = true
			end
			if w.phase == "asoma" then
				local o = math.min(1, w.t / 1.6)
				w.out = o * o * (3 - 2 * o)
				if w.t >= 1.6 then
					w.phase = "mira"
					w.t = 0
				end
			elseif w.phase == "mira" then
				w.out = 1 + math.sin(w.t * 1.7) * 0.03 -- leve balanceo
				if not w.spoke and w.t > 0.5 then
					w.spoke = true
					sayISeeYou()
				end
				if w.t >= w.stare then
					w.phase = "vuelve"
					w.t = 0
				end
			else
				local dur = if w.fast then 0.35 else 1.1
				if w.startOut == nil then
					w.startOut = w.out
				end
				local p = math.min(1, w.t / dur)
				w.out = w.startOut * (1 - p * p)
				if p >= 1 then
					stopWatcherAudio()
					watcher = nil
					nextWatcherAt = t + randomBetween(OBS.COOLDOWN) * (1 - getTension() * 0.4) * spawnWaitFactor()
					return
				end
			end
			-- el sonido sale de donde está: desde adentro del hueco hacia el pasillo
			local insideY = CY - 0.55
			local outY = CY + 0.2
			obsSound.Position = Vector3.new((w.cellX + 0.55) * C, Config.EYE_HEIGHT, (insideY + (outY - insideY) * w.out) * C)
		end

		function updateWatcherVisual()
			local w = watcher
			if not w then
				obsPart.Parent = nil
				return
			end
			local dir, right = viewBasis()
			local pos = Vector2.new(state.x, state.y)
			local corner = Vector2.new(w.cellX, CY) - pos
			local anchor = Vector2.new(w.cellX + 0.25, CY - 0.05) - pos
			local fC, lC = corner:Dot(dir), corner:Dot(right)
			local fA = anchor:Dot(dir)
			if fC < 0.3 or fA < 0.3 then
				obsPart.Parent = nil
				return
			end
			-- todo se ubica en un plano frente a la cámara, a la distancia del ancla
			local h = OBS.HEIGHT * Config.WALL_HEIGHT
			local sw = h * OBS.SPRITE.w / OBS.SPRITE.h
			local hidden = (1 - math.min(1, w.out)) * sw * OBS.FACE_FRACTION -- lo que queda detrás de la esquina
			local visible = sw - hidden
			if visible <= 0.01 then
				obsPart.Parent = nil
				return
			end
			local cornerLat = lC * fA / fC * C -- la esquina vista a esa distancia (studs)
			local mid = cornerLat + visible / 2
			local camXZ = Vector3.new(state.x * C, 0, state.y * C)
			local dir3 = Vector3.new(dir.X, 0, dir.Y)
			local right3 = Vector3.new(right.X, 0, right.Y)
			local center = camXZ + dir3 * (fA * C) + right3 * mid + Vector3.new(0, h / 2 + state.bob, 0)
			obsPart.Size = Vector3.new(visible, h, 0.05)
			obsPart.CFrame = CFrame.lookAt(center, center - dir3)
			obsPart.Parent = workspace
			obsImg.Size = UDim2.fromScale(sw / visible, 1)
			obsImg.Position = UDim2.fromScale(-hidden / visible, 0)
			-- se ve de lejos: la niebla lo oscurece mucho menos que a lo demás
			local darkness = math.min(0.85, fA / (Lighting.FogEnd / C) * 0.55)
			local level = math.round(darkness * 40) / 40
			obsImg.ImageColor3 = Color3.new(1 - level, 1 - level, 1 - level)
		end
	end -- Observador

	-- ─────────────────────────────────────────────────────────────
	-- ESCONDERSE EN LOS HUECOS (para el Corredor)
	-- Parate al lado de un hueco, miralo (A / D) y apretá C. Se puede mientras el
	-- Corredor viene y, después del paso 1000, en cualquier momento. Si en ese
	-- hueco hay una entidad, te atrapa ella. Escondido, mirás hacia el pasillo;
	-- cuando se fue, C de nuevo para salir.
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local RUN, runner, nextRunnerAt, hideSideAvailable, isPlayerHidden, enterNiche
	local exitNiche, updateHide, hideLookTarget, RSHEET, runnerFrameIndex, runnerFrameOffset
	local stopRunnerAudio, applyRunnerAudio, updateRunner, updateRunnerVisual
	local startRunnerAudio, playRunnerStep, updateRunnerAudio
	do
		RUN = Config.CORREDOR
		runner = nil

		local function freeHideUnlocked(): boolean
			return state.step > Config.SHOP_DOOR_STEP
		end

		function hideSideAvailable()
			local runnerComing = runner ~= nil and not runner.passed
			local newOneComing = nuevas ~= nil and nuevas.hideAllowed()
			if not (runnerComing or newOneComing or freeHideUnlocked()) or state.move or state.hide then
				return nil
			end
			for _, key in { Enum.KeyCode.A, Enum.KeyCode.D } do
				local look = LOOK_KEYS[key]
				if
					state.lookTarget == look.angle
					and math.abs(state.lookOffset - look.angle) < 0.3
					and canLook(key)
					and Corridor.tileAt(math.floor(state.x), look.row) ~= "#"
				then
					return { key = key, row = look.row }
				end
			end
			return nil
		end

		function isPlayerHidden(): boolean
			local h = state.hide
			return h ~= nil and (h.phase == "dentro" or (h.phase == "entrando" and h.p > 0.5))
		end

		function enterNiche(): boolean
			local side = hideSideAvailable()
			if not side then
				return false
			end
			local cx = math.floor(state.x)
			-- si en ese hueco hay una entidad, te atrapa ella
			if entity and not entity.fading and entity.cellX == cx and entity.row == side.row then
				killPlayer(entity.typeId)
				return true
			end
			state.hide = {
				cellX = cx,
				row = side.row,
				-- adentro del hueco se mira hacia el pasillo (para verlo pasar)
				faceAngle = if side.row < CY then LOOK_KEYS[Enum.KeyCode.D].angle else LOOK_KEYS[Enum.KeyCode.A].angle,
				phase = "entrando",
				p = 0,
			}
			table.clear(heldLookKeys)
			playFootstep()
			return true
		end

		function exitNiche(): boolean
			if not state.hide or state.hide.phase ~= "dentro" or runner or (nuevas and nuevas.blockExit()) then
				return false
			end
			state.hide.phase = "saliendo"
			state.hide.p = 0
			playFootstep()
			return true
		end

		function updateHide(dt: number)
			local h = state.hide
			if not h then
				return
			end
			local nicheY = h.row + 0.5
			local corridorY = CY + 0.5
			if h.phase == "entrando" then
				h.p = math.min(1, h.p + dt / 0.4)
				local e = h.p * h.p * (3 - 2 * h.p)
				state.y = corridorY + (nicheY - corridorY) * e
				if h.p >= 1 then
					h.phase = "dentro"
				end
			elseif h.phase == "saliendo" then
				h.p = math.min(1, h.p + dt / 0.4)
				local e = h.p * h.p * (3 - 2 * h.p)
				state.y = nicheY + (corridorY - nicheY) * e
				if h.p >= 1 then
					state.y = corridorY
					state.hide = nil
				end
			end
		end

		-- Hacia dónde se mira mientras estás en el hueco (o saliendo)
		function hideLookTarget(): number?
			local h = state.hide
			if not h then
				return nil
			end
			if h.phase == "saliendo" then
				return 0
			end
			if h.phase == "entrando" and h.p < 0.5 then
				return state.lookTarget -- primero entra, después se da vuelta
			end
			return h.faceAngle
		end

		-- ─────────────────────────────────────────────────────────────
		-- EL CORREDOR
		-- ─────────────────────────────────────────────────────────────
		nextRunnerAt = now() + randomBetween(RUN.COOLDOWN)
		RSHEET = RUN.SHEET

		function runnerFrameIndex(): number
			return math.floor(now() * 1000 / RSHEET.frameMs) % RSHEET.frames
		end

		function runnerFrameOffset(index: number): Vector2
			return Vector2.new((index % RSHEET.columns) * RSHEET.w, math.floor(index / RSHEET.columns) * RSHEET.h)
		end

		local runHeight = RUN.HEIGHT * Config.WALL_HEIGHT
		local runPart = Instance.new("Part")
		runPart.Name = "Corredor"
		runPart.Anchored = true
		runPart.CanCollide = false
		runPart.CanQuery = false
		runPart.CanTouch = false
		runPart.CastShadow = false
		runPart.Transparency = 1
		runPart.Size = Vector3.new(runHeight * RSHEET.w / RSHEET.h, runHeight, 0.05)
		local runGui = Instance.new("SurfaceGui")
		runGui.Face = Enum.NormalId.Front
		runGui.LightInfluence = 0
		runGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		runGui.CanvasSize = Vector2.new(RSHEET.w * 2, RSHEET.h * 2)
		runGui.Parent = runPart
		local runImg = Instance.new("ImageLabel")
		runImg.BackgroundTransparency = 1
		runImg.Image = RUN.IMAGE
		runImg.ImageRectSize = Vector2.new(RSHEET.w, RSHEET.h)
		runImg.Size = UDim2.fromScale(1, 1)
		runImg.Parent = runGui

		local runnerAudio = nil

		local function runnerCloseness(dist: number): number
			return math.clamp(1 - dist / RUN.START_AHEAD, 0, 1)
		end

		function startRunnerAudio()
			if runnerAudio then
				runnerAudio.rumble:Destroy()
			end
			local rumble = Instance.new("Sound")
			rumble.SoundId = RUN.SOUNDS.Retumbo
			rumble.Looped = true
			rumble.Volume = 0
			rumble.Parent = camera
			rumble:Play()
			runnerAudio = {
				master = 0.6,
				stopping = false,
				stopAt = 0,
				cutoff = 500, -- lejos: apagado (pasabajos de la web)
				cutoffT = 500,
				rumbleVol = 0,
				rumbleVolT = 0,
				rumbleRate = 36,
				rumbleRateT = 36,
				rumble = rumble,
				nextVoice = now() + 1.5,
				nextCrack = now() + 2.5,
			}
		end

		function stopRunnerAudio()
			if runnerAudio and not runnerAudio.stopping then
				runnerAudio.stopping = true
				runnerAudio.stopAt = now()
			end
		end

		function applyRunnerAudio(dt: number)
			local a = runnerAudio
			if not a then
				return
			end
			if a.stopping then
				a.master = approach(a.master, 0, 0.3, dt)
			end
			a.cutoff = approach(a.cutoff, a.cutoffT, 0.15, dt)
			a.rumbleVol = approach(a.rumbleVol, a.rumbleVolT, 0.2, dt)
			a.rumbleRate = approach(a.rumbleRate, a.rumbleRateT, 0.3, dt)
			a.rumble.Volume = a.master * a.rumbleVol * lowpassGain(a.rumbleRate * 1.5, a.cutoff)
			a.rumble.PlaybackSpeed = a.rumbleRate / 36
			if a.stopping and now() > a.stopAt + 1.5 then
				a.rumble:Destroy()
				runnerAudio = nil
			end
		end

		function playRunnerStep(dist: number)
			local c = runnerCloseness(dist)
			local list = RUN.SOUNDS.Pasos
			playSound(list[math.random(1, #list)], math.min(1, 0.05 + 0.9 * c * c), 0.85 + math.random() * 0.2)
			local a = runnerAudio
			if not a or a.stopping then
				return
			end
			-- golpe grave del pisotón y jadeo en cada paso, apagados cuando está lejos
			playSound(RUN.SOUNDS.Pisoton, a.master * (0.25 + c * 0.5) * lowpassGain(70, a.cutoff), 1)
			local breath = a.master * 0.35 * c * lowpassGain(1300, a.cutoff)
			if breath > 0.005 then
				task.delay(0.04, function()
					playSound(RUN.SOUNDS.Jadeo, breath, 0.9 + math.random() * 0.25)
				end)
			end
		end

		function updateRunnerAudio(dist: number)
			local a = runnerAudio
			if not a or a.stopping then
				return
			end
			local c = runnerCloseness(dist)
			local t = now()
			a.cutoffT = 450 + c * c * 11000
			a.rumbleVolT = 0.05 + c * 0.4
			a.rumbleRateT = 36 + c * 26
			-- balbuceos: sílabas guturales sueltas, cada vez más seguidas
			if t >= a.nextVoice then
				local list = RUN.SOUNDS.Balbuceos
				playSound(list[math.random(1, #list)], a.master * (0.1 + c * 0.55) * lowpassGain(800, a.cutoff), 0.85 + math.random() * 0.3)
				a.nextVoice = t + (0.9 - c * 0.65) * (0.6 + math.random() * 0.8)
			end
			-- crujidos de huesos: ráfagas de chasquidos secos
			if t >= a.nextCrack then
				local list = RUN.SOUNDS.Huesos
				playSound(list[math.random(1, #list)], a.master * (0.3 + c) * lowpassGain(3000, a.cutoff), 0.9 + math.random() * 0.2)
				a.nextCrack = t + (2.2 - c * 1.6) * (0.5 + math.random())
			end
		end

		local function spawnRunner(): boolean
			if state.hide then
				return false
			end
			runner = { x = state.x + RUN.START_AHEAD, passed = false, nextStep = 0, stepIndex = 0 }
			startRunnerAudio()
			return true
		end

		local function endRunner()
			stopRunnerAudio()
			runner = nil
			nextRunnerAt = now() + randomBetween(RUN.COOLDOWN) * spawnWaitFactor()
		end

		function updateRunner(dt: number)
			if doorDoom then
				return -- en el final sin llave lo mueve la puerta
			end
			if corrMannequin and not runner then
				nextRunnerAt = math.max(nextRunnerAt, now() + 8) -- el maniquí bloquea el camino
				return
			end
			-- Modo de prueba: workspace:SetAttribute("PruebaCorredor", true) -> viene ya
			if workspace:GetAttribute("PruebaCorredor") then
				workspace:SetAttribute("PruebaCorredor", nil)
				if not runner then
					spawnRunner()
				end
			end
			local t = now()
			if not runner then
				if state.step >= RUN.MIN_STEPS and t >= nextRunnerAt and not state.move and not entitySpawnBlocked() then
					if not spawnRunner() then
						nextRunnerAt = t + 3
					end
				end
				return
			end
			local r = runner
			r.x -= RUN.START_AHEAD / RUN.WARNING * dt
			-- llegó a donde estás
			if not r.passed and r.x <= state.x + 0.4 then
				if isPlayerHidden() then
					r.passed = true
					playSound(RUN.SOUNDS.Pasa, 1, 1)
				else
					killPlayer("corredor")
					return
				end
			end
			-- pasos corriendo: suenan desde que aparece, más fuertes cuanto más cerca
			local dist = math.abs(r.x - state.x)
			if t >= r.nextStep then
				playRunnerStep(dist)
				r.stepIndex += 1
				r.nextStep = t + 0.26 + (r.stepIndex % 2) * 0.03
			end
			updateRunnerAudio(dist)
			if r.x < state.x - 8 then
				endRunner() -- ya se fue lejos por detrás
			end
		end

		function updateRunnerVisual()
			local r = runner
			if not r then
				runPart.Parent = nil
				return
			end
			local dir = viewBasis()
			local forward = (Vector2.new(r.x, CY + 0.5) - Vector2.new(state.x, state.y)):Dot(dir)
			if forward < 0.2 then
				runPart.Parent = nil
				return
			end
			local camPos = camera.CFrame.Position
			local bounce = math.abs(math.sin(now() * 1000 / 130)) * 0.05 * Config.WALL_HEIGHT -- trote
			local bottom = RUN.ELEVATION * Config.WALL_HEIGHT + state.bob - bounce
			local pos = Vector3.new(r.x * C, bottom + runHeight / 2, (CY + 0.5) * C)
			runPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
			runPart.Parent = workspace
			runImg.ImageRectOffset = runnerFrameOffset(runnerFrameIndex())
			-- se lo ve venir de lejos: la niebla lo oscurece menos que al resto
			local darkness = math.min(0.9, forward / (Lighting.FogEnd / C) * 0.5)
			local level = math.round(darkness * 40) / 40
			runImg.ImageColor3 = Color3.new(1 - level, 1 - level, 1 - level)
		end
	end -- esconderse y Corredor


	-- ─────────────────────────────────────────────────────────────
	-- Una tarjeta con imagen que siempre mira a la cámara (para el Niño, etc.)
	-- ─────────────────────────────────────────────────────────────
	local function billboardCard(name: string, canvas: Vector2)
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.LightInfluence = 0
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = canvas
		gui.Parent = part
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.Parent = gui
		return part, img, gui
	end

	local function shadeFor(level: number): Color3
		local l = math.round(level * 40) / 40
		return Color3.new(1 - l, 1 - l, 1 - l)
	end

	-- ─────────────────────────────────────────────────────────────
	-- EL NIÑO
	-- Muy de vez en cuando, cuando adelante hay dos huecos enfrentados, se lo ve
	-- A LO LEJOS cruzar el pasillo de un hueco al otro. A mitad de camino se
	-- detiene un momento, de frente, y después sigue. Si te acercás demasiado,
	-- termina de cruzar rápido y desaparece. No mata.
	-- ─────────────────────────────────────────────────────────────
	local NINO = Config.NINO
	local kid, nextKidAt, updateKid, updateKidVisual, stopKidAudio, kidRolledColumns
	do
		kid = nil
		nextKidAt = now() + randomBetween(NINO.COOLDOWN)
		kidRolledColumns = {} -- cruces ya sorteados (cada uno se sortea una sola vez)
		local KS = NINO.SHEET
		local kidHeight = NINO.HEIGHT * Config.WALL_HEIGHT
		local kidPart, kidImg = billboardCard("Nino", Vector2.new(KS.w, KS.h))
		kidPart.Size = Vector3.new(kidHeight * KS.w / KS.h, kidHeight, 0.05)
		kidImg.ImageRectSize = Vector2.new(KS.w, KS.h)
		local kidSound = soundPoint("SonidoNino")
		local kidAudio = nil

		local function kidFrame(): number
			return math.floor(now() * 1000 / KS.frameMs) % KS.frames
		end

		local function kidCloseness(): number
			if not kid then
				return 0
			end
			return math.max(0.15, 1 - math.abs(kid.cellX + 0.5 - state.x) / 14)
		end

		function stopKidAudio()
			kidAudio = nil -- los sonidos sueltos terminan solos
		end

		local function findKidCrossing(): number?
			local px = math.floor(state.x)
			for cx = px + NINO.DISTANCE[1], px + NINO.DISTANCE[2] do
				if
					Corridor.isNicheColumn(cx)
					and Corridor.tileAt(cx, CY - 1) ~= "#"
					and Corridor.tileAt(cx, CY + 1) ~= "#"
				then
					return cx
				end
			end
			return nil
		end

		local function spawnKid(cx: number)
			local leftToRight = math.random() < 0.5
			kid = {
				cellX = cx,
				y = if leftToRight then CY - 0.5 else CY + 1.5, -- empieza en el centro de un hueco
				dir = if leftToRight then 1 else -1, -- +1: de izquierda a derecha mirando adelante
				phase = "cruza", -- cruza -> quieto (en el medio) -> sigue
				pauseLeft = NINO.PAUSE,
				hurry = false,
				lastFrame = -1,
			}
			workspace:SetAttribute("PruebaNinoEn", cx) -- modo de prueba
			kidAudio = { nextHum = now() + 0.3, nextGiggle = now() + 1.4 }
		end

		local function kidSay(id: string)
			pointOneShot(kidSound, id, 0.9 * kidCloseness())
		end

		function updateKid(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaNino", 40) -> cruza en el primer
			-- cruce de huecos desde esa columna
			local forced = workspace:GetAttribute("PruebaNino")
			if typeof(forced) == "number" then
				workspace:SetAttribute("PruebaNino", nil)
				for cx = math.floor(forced), math.floor(forced) + 300 do
					if Corridor.isNicheColumn(cx) and Corridor.tileAt(cx, CY - 1) ~= "#" and Corridor.tileAt(cx, CY + 1) ~= "#" then
						spawnKid(cx)
						break
					end
				end
			end
			local t = now()
			if not kid then
				if state.step < NINO.MIN_STEPS or t < nextKidAt or entitySpawnBlocked() then
					return
				end
				local cx = findKidCrossing()
				if cx == nil or kidRolledColumns[cx] then
					return
				end
				kidRolledColumns[cx] = true
				if math.random() >= math.min(0.6, NINO.CHANCE * spawnChanceFactor()) then
					return
				end
				for _, it in items do
					if not it.picked and it.cellX == cx then
						return
					end
				end
				if entity and entity.cellX == cx then
					return
				end
				spawnKid(cx)
				return
			end
			local k = kid
			local distance = k.cellX + 0.5 - state.x
			if not k.hurry and distance < 2.5 then
				k.hurry = true -- te acercaste: se va rápido
				if k.phase == "quieto" then
					k.phase = "sigue"
				end
			end
			-- se arrastra: avanza a tirones, con cada brazada del GIF
			local pull = 0.25 + 1.5 * math.max(0, math.sin(kidFrame() / KS.frames * math.pi * 4)) ^ 2
			local speed = NINO.SPEED * pull * (if k.hurry then 3 else 1)
			local middle = CY + 0.5
			local target = if k.dir > 0 then CY + 1.5 else CY - 0.5
			if k.phase == "cruza" then
				k.y += k.dir * speed * dt
				if (k.dir > 0 and k.y >= middle) or (k.dir < 0 and k.y <= middle) then
					k.y = middle
					k.phase = if k.hurry then "sigue" else "quieto"
					if not k.hurry then
						task.delay(0.1, function()
							if kid == k then
								kidSay(NINO.SOUNDS.Carcajada)
							end
						end)
					end
				end
			elseif k.phase == "quieto" then
				k.pauseLeft -= dt
				if k.pauseLeft <= 0 then
					k.phase = "sigue"
				end
			else
				k.y += k.dir * speed * dt
				if (k.dir > 0 and k.y >= target) or (k.dir < 0 and k.y <= target) then
					stopKidAudio()
					kid = nil
					nextKidAt = t + randomBetween(NINO.COOLDOWN) * spawnWaitFactor()
					return
				end
			end
			kidSound.Position = Vector3.new((k.cellX + 0.5) * C, Config.EYE_HEIGHT, k.y * C)
			-- pasitos al ritmo del balanceo (no pisa mientras está quieto)
			local frameIndex = kidFrame()
			if frameIndex ~= k.lastFrame then
				k.lastFrame = frameIndex
				if k.phase ~= "quieto" and table.find(KS.stepFrames, frameIndex) then
					local c = kidCloseness()
					local list = RUN.SOUNDS.Pasos
					playSound(list[math.random(1, #list)], math.min(1, 0.08 + 0.4 * c * c), 1.35 + math.random() * 0.15)
				end
			end
			-- tarareo (mientras camina) y risitas que se frenan
			local a = kidAudio
			if a then
				if k.phase ~= "quieto" and t >= a.nextHum then
					local list = NINO.SOUNDS.Tarareos
					kidSay(list[math.random(1, #list)])
					a.nextHum = t + 2.6 + math.random() * 1.2
				end
				if t >= a.nextGiggle then
					local list = NINO.SOUNDS.Risitas
					kidSay(list[math.random(1, #list)])
					a.nextGiggle = t + 1.8 + math.random() * 2
				end
			end
		end

		function updateKidVisual()
			local k = kid
			if not k then
				kidPart.Parent = nil
				return
			end
			local dir = viewBasis()
			local forward = (Vector2.new(k.cellX + 0.5, k.y) - Vector2.new(state.x, state.y)):Dot(dir)
			if forward < 0.3 then
				kidPart.Parent = nil
				return
			end
			local camPos = camera.CFrame.Position
			local pos = Vector3.new((k.cellX + 0.5) * C, kidHeight / 2 + state.bob, k.y * C)
			kidPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
			kidPart.Parent = workspace
			local frameIndex = if k.phase == "quieto" then 0 else kidFrame() -- quieto: cuadro fijo, de frente
			local col = frameIndex % KS.columns
			if k.dir > 0 then
				-- la hoja espejada tiene cada cuadro dado vuelta dentro de su lugar
				kidImg.Image = NINO.IMAGE_MIRROR
			else
				kidImg.Image = NINO.IMAGE
			end
			kidImg.ImageRectOffset = Vector2.new(col * KS.w, math.floor(frameIndex / KS.columns) * KS.h)
			kidImg.ImageColor3 = shadeFor(math.min(0.85, forward / (Lighting.FogEnd / C) * 0.55))
		end
	end -- Niño

	-- ─────────────────────────────────────────────────────────────
	-- ALUCINACIONES
	-- Desde el paso 200, cada tanto una cara aparece al fondo del pasillo
	-- parpadeando en la oscuridad y de golpe se te tira encima con un susto corto
	-- y apagado. No matan: solo incomodan.
	-- ─────────────────────────────────────────────────────────────
	local ALU = Config.ALUCINACION
	local hallu, nextHalluAt, updateHallucination, updateHallucinationVisual, stopHallucination
	do
		hallu = nil
		nextHalluAt = now() + randomBetween(ALU.COOLDOWN)
		local haluHeight = ALU.SIZE * Config.WALL_HEIGHT
		local haluPart, haluImg = billboardCard("Alucinacion", Vector2.new(208, 288))
		haluPart.Size = Vector3.new(haluHeight * ALU.ASPECT, haluHeight, 0.05)
		haluImg.Image = ALU.IMAGE
		haluImg.ImageColor3 = shadeFor(0.2)

		-- el susto va en pantalla, por encima del juego
		local scareGui = screenGui("Alucinacion", 8)
		local scareView = frame(scareGui, BLACK, 1)
		scareView.ClipsDescendants = true
		local dim = frame(scareView, BLACK, 0.45)
		dim.Size = UDim2.fromScale(1, 1)
		local face = Instance.new("ImageLabel")
		face.BackgroundTransparency = 1
		face.Image = ALU.IMAGE
		face.ImageColor3 = shadeFor(0.12)
		face.AnchorPoint = Vector2.new(0.5, 0.5)
		face.Parent = scareView
		local redEdge = Instance.new("ImageLabel")
		redEdge.BackgroundTransparency = 1
		redEdge.Image = Config.IMAGES.Vineta
		redEdge.ImageColor3 = Color3.fromRGB(90, 0, 0)
		redEdge.ImageTransparency = 0.45
		redEdge.Size = UDim2.fromScale(1, 1)
		redEdge.Parent = scareView
		local lines = {}
		for i = 1, 46 do
			local l = frame(scareView, Color3.new(1, 1, 1), 1)
			l.Size = UDim2.new(1, 0, 0, 1)
			l.ZIndex = 2
			lines[i] = l
		end
		local omenSound = nil

		local function halluStatic(amount: number)
			for _, l in lines do
				l.Visible = amount > 0.01
				if l.Visible then
					local shade = if math.random() < 0.5 then 1 else 0
					l.BackgroundColor3 = Color3.new(shade, shade, shade)
					l.Position = UDim2.fromOffset(0, math.random() * viewH)
					l.Size = UDim2.new(1, 0, 0, 1 + math.random() * 3)
					l.BackgroundTransparency = 1 - amount * math.random()
				end
			end
		end

		function stopHallucination()
			if omenSound then
				omenSound:Stop()
				omenSound:Destroy()
				omenSound = nil
			end
			hallu = nil
		end

		local function spawnHallucination()
			hallu = { phase = "presagio", t = 0, omen = randomBetween(ALU.OMEN), x = state.x + ALU.DISTANCE }
			omenSound = Instance.new("Sound")
			omenSound.SoundId = ALU.SOUNDS.Presagio
			omenSound.Volume = 1
			omenSound.Parent = camera
			omenSound:Play()
		end

		function updateHallucination(dt: number)
			if workspace:GetAttribute("PruebaAlucinacion") then
				workspace:SetAttribute("PruebaAlucinacion", nil)
				stopHallucination()
				spawnHallucination()
			end
			local t = now()
			if not hallu then
				if state.step < ALU.MIN_STEPS or t < nextHalluAt or entitySpawnBlocked() or runner then
					return
				end
				nextHalluAt = t + randomBetween(ALU.COOLDOWN) * spawnWaitFactor()
				spawnHallucination()
				return
			end
			local h = hallu
			h.t += dt
			if h.phase == "presagio" then
				if runner then
					stopHallucination() -- el Corredor tiene prioridad
					return
				end
				h.x = math.max(h.x, state.x + 5) -- no se la puede alcanzar
				if h.t >= h.omen then
					if omenSound then
						omenSound:Stop()
					end
					h.phase = "ataque"
					h.t = 0
					playSound(ALU.SOUNDS.Ataque, 1, 1)
				end
			elseif h.phase == "ataque" then
				if h.t >= ALU.ATTACK then
					h.phase = "resaca"
					h.t = 0
				end
			elseif h.t >= ALU.AFTER then
				stopHallucination()
			end
		end

		function updateHallucinationVisual()
			local h = hallu
			scareGui.Enabled = h ~= nil and h.phase ~= "presagio"
			scareView.Position = view.Position
			scareView.Size = view.Size
			if not h then
				haluPart.Parent = nil
				return
			end
			if h.phase == "presagio" then
				-- al fondo, solo mirando adelante; aparece y desaparece de a cortes
				local flick = math.floor(h.t * 14)
				local dir = viewBasis()
				local forward = (Vector2.new(h.x, CY + 0.5) - Vector2.new(state.x, state.y)):Dot(dir)
				if state.lookTarget ~= 0 or Corridor.hash(flick, 77) < 0.28 or forward < 0.5 then
					haluPart.Parent = nil
					return
				end
				local jitter = (Corridor.hash(flick, 78) - 0.5) * Config.WALL_HEIGHT * 0.04
				local camPos = camera.CFrame.Position
				local pos = Vector3.new(h.x * C, Config.EYE_HEIGHT + state.bob - 0.06 * Config.WALL_HEIGHT, (CY + 0.5) * C + jitter)
				haluPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
				haluPart.Parent = workspace
				return
			end
			haluPart.Parent = nil
			if h.phase == "ataque" then
				-- la cara se te tira encima, tiembla y se corta de golpe
				local k = h.t / ALU.ATTACK
				local grow = math.min(1, h.t / 0.09)
				local scale = 0.35 + grow * 0.75 + k * 0.08
				local hgt = viewH * scale * 1.15
				local sx = (math.random() - 0.5) * 14 * (1 - k * 0.5) * (viewH / 450)
				local sy = (math.random() - 0.5) * 10 * (1 - k * 0.5) * (viewH / 450)
				dim.Visible = true
				redEdge.Visible = true
				face.Visible = math.random() > 0.18 -- en algunos cuadros no está
				face.Size = UDim2.fromOffset(hgt * ALU.ASPECT, hgt)
				face.Position = UDim2.fromOffset(viewW / 2 + sx, viewH * 0.52 + sy)
				halluStatic(0.22)
			else
				dim.Visible = false
				redEdge.Visible = false
				face.Visible = false
				halluStatic(0.18 * (1 - h.t / ALU.AFTER))
			end
		end
	end -- alucinaciones

	-- ─────────────────────────────────────────────────────────────
	-- EL ASALTADOR
	-- Se asoma de golpe desde un hueco de adelante con un pequeño screamer.
	-- Desde que aparece tenés 5 s para empezar a alumbrarlo (linterna prendida
	-- mirando al frente) y tenés que mantenerlo alumbrado 3 s seguidos. Si se
	-- pasan los 5 s sin alumbrarlo, te mata.
	-- ─────────────────────────────────────────────────────────────
	local ASA = Config.ASALTADOR
	local asalt, nextAsaltAt, updateAsaltador, updateAsaltadorVisual, stopAsaltador, asaltFrameOffset
	do
		asalt = nil
		nextAsaltAt = now() + randomBetween(ASA.COOLDOWN)
		local AS = ASA.SHEET
		local STRIPS = 24
		local asaHeight = ASA.HEIGHT * Config.WALL_HEIGHT
		local asaPart = Instance.new("Part")
		asaPart.Name = "Asaltador"
		asaPart.Anchored = true
		asaPart.CanCollide = false
		asaPart.CanQuery = false
		asaPart.CanTouch = false
		asaPart.CastShadow = false
		asaPart.Transparency = 1
		asaPart.Size = Vector3.new(asaHeight * AS.w / AS.h, asaHeight, 0.05)
		local asaGui = Instance.new("SurfaceGui")
		asaGui.Face = Enum.NormalId.Front
		asaGui.LightInfluence = 0
		asaGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		asaGui.CanvasSize = Vector2.new(AS.w * 4, AS.h * 4)
		asaGui.Parent = asaPart
		local strips = {}
		for i = 0, STRIPS - 1 do
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.BorderSizePixel = 0
			img.Image = ASA.IMAGE
			img.ImageRectSize = Vector2.new(AS.w / STRIPS, AS.h)
			img.Size = UDim2.fromScale(1 / STRIPS, 1)
			img.Position = UDim2.fromScale(i / STRIPS, 0)
			img.Parent = asaGui
			strips[i + 1] = img
		end

		-- screamer al aparecer y aviso mientras corre el tiempo (en pantalla)
		local overGui = screenGui("Asaltador", 9)
		local overView = frame(overGui, BLACK, 1)
		overView.ClipsDescendants = true
		local popImg = Instance.new("ImageLabel")
		popImg.BackgroundTransparency = 1
		popImg.Image = ASA.IMAGE
		popImg.ImageRectSize = Vector2.new(AS.w, AS.h)
		popImg.AnchorPoint = Vector2.new(0.5, 0.5)
		popImg.Parent = overView
		local warnEdge = Instance.new("ImageLabel")
		warnEdge.BackgroundTransparency = 1
		warnEdge.Image = Config.IMAGES.Vineta
		warnEdge.ImageColor3 = Color3.fromRGB(120, 0, 0)
		warnEdge.Size = UDim2.fromScale(1, 1)
		warnEdge.Parent = overView
		local warnText = label(overView, "", 20)
		warnText.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		warnText.AnchorPoint = Vector2.new(0.5, 0.8)
		warnText.TextStrokeTransparency = 1
		local waitSound = nil

		function asaltFrameOffset(index: number): Vector2
			return Vector2.new((index % AS.columns) * AS.w, math.floor(index / AS.columns) * AS.h)
		end

		local function asaltFrame(): number
			return math.floor(now() * 1000 / AS.frameMs) % AS.frames
		end

		function stopAsaltador()
			if waitSound then
				waitSound:Stop()
				waitSound:Destroy()
				waitSound = nil
			end
			asalt = nil
		end

		local function spawnAsaltador(): boolean
			if asalt or runner or state.hide then
				return false
			end
			local px = math.floor(state.x)
			local options = {}
			for cx = px + ASA.DISTANCE[1], px + ASA.DISTANCE[2] do
				if Corridor.isNicheColumn(cx) and not (entity and entity.cellX == cx) then
					for _, row in { CY - 1, CY + 1 } do
						if Corridor.tileAt(cx, row) ~= "#" then
							table.insert(options, { cx = cx, row = row })
						end
					end
				end
			end
			if #options == 0 then
				return false
			end
			local o = options[math.random(1, #options)]
			asalt = { cellX = o.cx, row = o.row, t = 0, lit = 0, phase = "acecha", leave = 0, caught = false }
			playSound(ASA.SOUNDS.Pop, 1, 1)
			waitSound = Instance.new("Sound")
			waitSound.SoundId = ASA.SOUNDS.Espera
			waitSound.Volume = 1
			waitSound.Parent = camera
			waitSound:Play()
			return true
		end

		local function asaltIsLit(): boolean
			if not asalt or not flashlight.on then
				return false
			end
			if state.lookTarget ~= 0 or math.abs(state.lookOffset) > 0.5 then
				return false -- hay que mirarlo de frente
			end
			return asalt.cellX + 0.5 > state.x
		end

		function updateAsaltador(dt: number)
			if workspace:GetAttribute("PruebaAsaltador") then
				workspace:SetAttribute("PruebaAsaltador", nil)
				stopAsaltador()
				spawnAsaltador()
			end
			local t = now()
			if not asalt then
				if state.step < ASA.MIN_STEPS or t < nextAsaltAt or entitySpawnBlocked() then
					return
				end
				if not spawnAsaltador() then
					nextAsaltAt = t + 1.5 -- no había hueco: probar en un rato
					return
				end
				nextAsaltAt = t + randomBetween(ASA.COOLDOWN) * spawnWaitFactor()
				return
			end
			local a = asalt
			a.t += dt
			if a.phase == "se_va" then
				a.leave += dt
				if a.leave >= 0.6 then
					stopAsaltador()
				end
				return
			end
			-- no se lo puede dejar atrás: se queda en un hueco de adelante
			if a.cellX + 0.5 < state.x + 1.2 then
				a.cellX = math.floor(state.x) + 2
			end
			if asaltIsLit() then
				a.caught = true -- lo alumbraste antes de los 5 s: ya no te puede matar
				a.lit += dt
				if a.lit >= ASA.LIGHT_NEEDED then
					coins.add(1)
					a.phase = "se_va"
					a.leave = 0
					if waitSound then
						waitSound:Stop()
					end
					playSound(BOB.SOUNDS.Desaparecer, 1, 1)
					return
				end
			elseif not a.caught and a.t >= ASA.DEADLINE then
				killPlayer("asaltador")
				return
			end
			if waitSound then
				waitSound.Volume = if a.caught then 0.5 else 1
			end
		end

		function updateAsaltadorVisual()
			local a = asalt
			overGui.Enabled = a ~= nil
			overView.Position = view.Position
			overView.Size = view.Size
			if not a then
				asaPart.Parent = nil
				return
			end
			local frameOffset = asaltFrameOffset(asaltFrame())
			-- asomado desde el borde del hueco, al costado del pasillo
			local edge = if a.row < CY then CY + 0.12 else CY + 0.88
			local dir = viewBasis()
			local forward = (Vector2.new(a.cellX + 0.5, edge) - Vector2.new(state.x, state.y)):Dot(dir)
			if forward < 0.3 then
				asaPart.Parent = nil
			else
				local shake = if a.phase == "acecha" then (math.random() - 0.5) * 0.015 * (1 + a.t) * Config.WALL_HEIGHT else 0
				local camPos = camera.CFrame.Position
				local pos = Vector3.new((a.cellX + 0.5) * C, Config.EYE_HEIGHT + state.bob - asaHeight * 0.05 + shake, edge * C + shake)
				asaPart.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
				asaPart.Parent = workspace
				local sink = if a.phase == "se_va" then math.min(1, a.leave / 0.6) else 0 -- se deshace de a tiras
				for i, img in strips do
					img.ImageRectOffset = frameOffset + Vector2.new((i - 1) * AS.w / STRIPS, 0)
					img.Visible = not (sink > 0 and Corridor.hash(i - 1, 61) < sink)
				end
			end
			-- screamer al aparecer
			if a.t < ASA.POP and a.phase == "acecha" then
				local k = a.t / ASA.POP
				local h = viewH * (0.9 + k * 0.25)
				popImg.Visible = true
				popImg.ImageRectOffset = frameOffset
				popImg.Size = UDim2.fromOffset(h * AS.w / AS.h, h)
				popImg.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * 18, viewH / 2 + (math.random() - 0.5) * 12)
				warnEdge.Visible = false
				warnText.Visible = false
				return
			end
			popImg.Visible = false
			if a.phase ~= "acecha" then
				warnEdge.Visible = false
				warnText.Visible = false
				return
			end
			-- bordes rojos que laten más rápido a medida que se acaba el tiempo
			local left = math.max(0, ASA.DEADLINE - a.t)
			local pulse = 0.5 + 0.5 * math.sin(a.t * (6 + (ASA.DEADLINE - left) * 3))
			warnEdge.Visible = true
			warnEdge.ImageTransparency = 1 - (if a.caught then 0.15 else 0.25 + pulse * 0.3)
			warnText.Visible = true
			warnText.Position = UDim2.fromOffset(viewW / 2, viewH - 60)
			if a.caught then
				warnText.Text = L("照らし続けろ… %d", math.ceil(ASA.LIGHT_NEEDED - a.lit))
				warnText.TextColor3 = Color3.fromRGB(240, 230, 200)
				warnText.TextTransparency = 0.1
			else
				warnText.Text = L("照らせ！")
				warnText.TextColor3 = Color3.fromRGB(200, 20, 20)
				warnText.TextTransparency = 1 - (0.6 + pulse * 0.4)
			end
		end
	end -- Asaltador


	-- ─────────────────────────────────────────────────────────────
	-- PRESIÓN DE LOS HUECOS SALTEADOS
	-- Cada hueco con una entidad que dejás atrás (la Muñeca, Boba, el Observador,
	-- el Niño, el Asaltador) sube de a poco la frecuencia de TODAS las entidades
	-- (menos el maniquí, que sigue igual). Para que siga siendo pasable: con varias
	-- a la vez el aumento se frena, y con 3 o más no aparece ninguna nueva.
	-- ─────────────────────────────────────────────────────────────
	do
		local STEP = 0.07 -- cuánto sube por cada hueco salteado
		local MAX = 1.2 -- tope: las esperas llegan a ser ~2,2 veces más cortas

		local function activeThreats(): number
			local n = 0
			for _, e in { entity, watcher, bob, runner, kid, asalt, hallu } do
				if e then
					n += 1
				end
			end
			if nuevas then
				n += nuevas.count()
			end
			return n
		end

		-- multiplicador de las esperas entre apariciones (1 = normal, menos = más seguido)
		countThreats = activeThreats

		-- cuánto más agresivo está el pasillo por la distancia caminada (Config.AGRESIVIDAD)
		local AG = Config.AGRESIVIDAD
		local function aggression(): number
			local walked = math.floor(state.x) - 1
			return math.clamp((walked - AG.DESDE) / 1000 * AG.POR_MIL, 0, AG.TOPE)
		end

		function spawnWaitFactor(): number
			local p = math.min(MAX, pressure.skipped * STEP) + aggression()
			if activeThreats() >= 2 then
				p *= 0.5 -- ya hay varias: el aumento se frena
			end
			return 1 / (1 + p)
		end

		function spawnChanceFactor(): number
			return 1 / spawnWaitFactor()
		end

		-- zona tranquila, o (con presión) 3 entidades o más a la vez
		function entitySpawnBlocked(): boolean
			if calmZone() or (ofertas and ofertas.blocksSpawns()) then
				return true
			end
			return (pressure.skipped > 0 or aggression() > 0) and activeThreats() >= 3
		end

		-- cuenta los huecos con entidad que quedaron atrás (cada entidad una sola vez)
		function updateNichePressure()
			if gameMode ~= "pasillo" then
				return -- (se llama solo mientras no hay pantalla de muerte)
			end
			local px = math.floor(state.x)
			for _, e in { entity, watcher, kid, asalt } do
				if e and type(e.cellX) == "number" and not pressure.seen[e] and px > e.cellX then
					pressure.seen[e] = true
					pressure.skipped += 1
				end
			end
			workspace:SetAttribute("PresionHuecos", pressure.skipped) -- para ver en Studio cuántos van
		end
	end -- presión

	-- ─────────────────────────────────────────────────────────────
	-- EL MANIQUÍ EN EL PASILLO (desde el paso 1500)
	-- Se asoma desde un hueco (cabeza y torso, sin pararse en el medio), con un
	-- travelling de cámara al aparecer. Mientras está no se puede avanzar y el
	-- Corredor no aparece. Te pregunta si necesitás ayuda: si decís que sí, te da
	-- un escudo; si ya tenés uno, se ríe. Es el mismo modelo de la web (esferas y
	-- cápsulas), armado con piezas 3D.
	-- ─────────────────────────────────────────────────────────────
	local MAN = Config.MANIQUI
	local TALK = Config.MANIQUI_TALK
	local corrMannequin, dialogue, updateCorrMannequin, updateCorrMannequinVisual, removeCorrMannequin
	local advanceDialogue, chooseDialogue, updateDialogue, updateDialogueVisual, nextCorrMannequinAt
	local newMannequinRig, creak, startTalk
	do
		corrMannequin = nil
		dialogue = nil
		nextCorrMannequinAt = now() + randomBetween(MAN.COOLDOWN)
		local met = false -- la primera aparición (paso 1500) ya pasó
		local lucky = nil -- resultado de la última tirada
		local U = Config.WALL_HEIGHT * MAN.SCALE -- studs por unidad del modelo

		local SKIN = Color3.fromRGB(176, 166, 148)
		local BASE = Color3.fromRGB(48, 48, 54)
		local APRON = Color3.fromRGB(104, 36, 30)
		local TAG = Color3.fromRGB(200, 193, 174)

		-- Un maniquí armado con piezas (esferas y cápsulas): el del pasillo y el
		-- vendedor de la tienda usan el mismo. place(m, marco, studs por unidad).
		local function lerp3(a, b, k: number)
			return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k }
		end

		-- posiciones de codo y mano según la pose (vendorArm de la web)
		local function arm(m, sx: number)
			local counter = { { 0.17 * sx, 0.05, 0.48 }, { 0.1 * sx, 0.19, 0.47 } }
			if sx == 1 and m.wave > 0 then
				local k = m.wave
				local osc = math.sin(now() * 9) * k
				return lerp3(counter[1], { 0.27, 0.03, 0.67 }, k), lerp3(counter[2], { 0.29 + osc * 0.06, 0.05, 0.85 }, k)
			end
			if m.pose == "brazoArriba" and sx == 1 then
				return { 0.26, 0.02, 0.68 }, { 0.27, 0.04, 0.87 }
			end
			if m.pose == "manos" then
				return { 0.17 * sx, 0.07, 0.5 }, { 0.022 * sx, 0.15, 0.585 }
			end
			if m.pose == "silencio" and sx == -1 then
				return { -0.16, 0.1, 0.53 }, { -0.012, 0.115, 0.745 }
			end
			return counter[1], counter[2]
		end

		function newMannequinRig(name: string)
			local model = Instance.new("Model")
			model.Name = name
			local pool = { e = {}, c = {}, b = {} }
			local used = { e = 0, c = 0, b = 0 }

			local function newPart(): Part
				local part = Instance.new("Part")
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Material = Enum.Material.SmoothPlastic
				part.TopSurface = Enum.SurfaceType.Smooth
				part.BottomSurface = Enum.SurfaceType.Smooth
				part.Parent = model
				return part
			end
			local function ellipsoidPart(): Part
				used.e += 1
				local part = pool.e[used.e]
				if not part then
					part = newPart()
					local mesh = Instance.new("SpecialMesh")
					mesh.MeshType = Enum.MeshType.Sphere
					mesh.Parent = part
					pool.e[used.e] = part
				end
				return part
			end
			local function cylinderPart(): Part
				used.c += 1
				local part = pool.c[used.c]
				if not part then
					part = newPart()
					part.Shape = Enum.PartType.Cylinder
					pool.c[used.c] = part
				end
				return part
			end
			local function ballPart(): Part
				used.b += 1
				local part = pool.b[used.b]
				if not part then
					part = newPart()
					part.Shape = Enum.PartType.Ball
					pool.b[used.b] = part
				end
				return part
			end
			-- la cara: una lámina finita delante de la cabeza con el dibujo
			local facePart = newPart()
			facePart.Transparency = 1
			local faceDecal = Instance.new("Decal")
			faceDecal.Texture = MAN.FACE
			faceDecal.Face = Enum.NormalId.Front
			faceDecal.Parent = facePart
			-- una luz suave delante, para que se note la forma (fibra de vidrio)
			local lampPart = newPart()
			lampPart.Transparency = 1
			lampPart.Size = Vector3.new(0.2, 0.2, 0.2)
			local lamp = Instance.new("PointLight")
			lamp.Brightness = 1.2
			lamp.Range = 9
			lamp.Color = Color3.fromRGB(255, 236, 210)
			lamp.Parent = lampPart

			local function place(m, f: CFrame, U: number)
				used.e, used.c, used.b = 0, 0, 0
				local function ell(c, r, color: Color3)
					local part = ellipsoidPart()
					part.Color = color
					part.Size = Vector3.new(2 * r[1] * U, 2 * r[3] * U, 2 * r[2] * U)
					part.CFrame = f * CFrame.new(c[1] * U, c[3] * U, -c[2] * U)
					part.Transparency = 0
				end
				local function cap(a, b, r: number, color: Color3)
					local pa = f:PointToWorldSpace(Vector3.new(a[1] * U, a[3] * U, -a[2] * U))
						local pb = f:PointToWorldSpace(Vector3.new(b[1] * U, b[3] * U, -b[2] * U))
					local axis = pb - pa
					local len = axis.Magnitude
					if len > 1e-4 then
						local dir = axis / len
						local perp = if math.abs(dir.Y) < 0.9 then dir:Cross(Vector3.yAxis).Unit else dir:Cross(Vector3.xAxis).Unit
						local part = cylinderPart()
						part.Color = color
						part.Size = Vector3.new(len, 2 * r * U, 2 * r * U)
						part.CFrame = CFrame.fromMatrix((pa + pb) / 2, dir, perp)
						part.Transparency = 0
					end
					for _, q in { pa, pb } do
						local ball = ballPart()
						ball.Color = color
						ball.Size = Vector3.new(2 * r * U, 2 * r * U, 2 * r * U)
						ball.CFrame = CFrame.new(q)
						ball.Transparency = 0
					end
				end
				-- pie y caño
				ell({ 0, 0, 0.012 }, { 0.13, 0.13, 0.012 }, BASE)
				cap({ 0, 0, 0.02 }, { 0, 0, 0.27 }, 0.017, BASE)
				-- cuerpo, con el delantal de tela gastado adelante
				ell({ 0, 0, 0.3 }, { 0.115, 0.075, 0.06 }, SKIN)
				ell({ 0, 0, 0.41 }, { 0.095, 0.066, 0.085 }, SKIN)
				ell({ 0, 0, 0.545 }, { 0.135, 0.08, 0.11 }, SKIN)
				ell({ 0, 0.024, 0.41 }, { 0.088, 0.048, 0.078 }, APRON)
				ell({ 0, 0.036, 0.53 }, { 0.122, 0.05, 0.07 }, APRON)
				ell({ -0.03, 0.084, 0.485 }, { 0.03, 0.004, 0.014 }, TAG) -- el nombre escrito a mano
				cap({ -0.14, 0, 0.622 }, { 0, 0, 0.655 }, 0.034, SKIN)
				cap({ 0.14, 0, 0.622 }, { 0, 0, 0.655 }, 0.034, SKIN)
				cap({ 0, 0, 0.64 }, { 0, 0.004, 0.71 }, 0.027, SKIN)
				-- cabeza (inclinación y giro hacia vos)
				local t, yaw = m.tilt, m.yaw
				local hc = { math.sin(t) * 0.085, 0.006, 0.7 + math.cos(t) * 0.085 }
				ell(hc, { 0.064, 0.072, 0.088 }, SKIN)
				local jy = 0.014
				ell(
					{ hc[1] - 0.04 * math.sin(t) - math.sin(yaw) * jy, hc[2] + math.cos(yaw) * jy, hc[3] - 0.04 * math.cos(t) },
					{ 0.047, 0.05, 0.05 },
					SKIN
				)
				-- brazos
				for _, sx in { -1, 1 } do
					local sh = { 0.15 * sx, 0, 0.62 }
					local el, hd = arm(m, sx)
					ell(sh, { 0.04, 0.04, 0.04 }, SKIN)
					cap(sh, el, 0.029, SKIN)
					cap(el, hd, 0.024, SKIN)
					ell(hd, { 0.024, 0.032, 0.02 }, SKIN)
				end
				-- la cara: mira hacia (-sin yaw, cos yaw) y se ladea con la cabeza
				local headCF = f
					* CFrame.new(hc[1] * U, hc[3] * U, -hc[2] * U)
					* CFrame.Angles(0, yaw, 0)
					* CFrame.Angles(0, 0, -t)
				facePart.Size = Vector3.new(0.128 * U, 0.176 * U, 0.01)
				-- el frente de la lámina (Front = -Z local) mira hacia adelante del modelo (-Z local = +y del modelo)
				facePart.CFrame = headCF * CFrame.new(0, 0, -0.07 * U)
				lampPart.CFrame = f * CFrame.new(0, 0.75 * U, -0.6 * U)
				-- esconder lo que sobra del pool
				for kind, list in pool do
					for i = used[kind] + 1, #list do
						list[i].Transparency = 1
					end
				end
				model.Parent = workspace
			end
			return { model = model, place = place }
		end
		local rig = newMannequinRig("Maniqui")
		local model = rig.model

		local function sideOf(m): number
			return m.side
		end

		-- de coordenadas del modelo (x, y adelante, z arriba) al mundo
		local function modelFrame(m): CFrame
			local inside = if m.side < 0 then CY - 0.4 else CY + 1.4
			local outY = if m.side < 0 then CY + 0.04 else CY + 0.96
			local y = inside + (outY - inside) * m.out
			local origin = Vector3.new((m.cellX + 0.14) * C, 0, y * C)
			-- se inclina hacia el pasillo al asomarse
			local lean = (if m.side < 0 then 1 else -1) * 0.3 * m.out
			-- mira hacia -X (hacia el que viene por el pasillo); +x del modelo = -Z
			return CFrame.new(origin) * CFrame.Angles(lean, 0, 0) * CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.yAxis)
		end

		-- ── Diálogo (caja abajo, letra por letra) ──
		local talkGui = screenGui("Dialogo", 12)
		local talkView = frame(talkGui, BLACK, 1)
		local box = frame(talkView, Color3.fromRGB(8, 6, 5), 0.12)
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(200, 180, 150)
		stroke.Transparency = 0.55
		stroke.Thickness = 2
		stroke.Parent = box
		local who = label(box, "店員", 15)
		who.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		who.TextColor3 = Color3.fromRGB(201, 167, 122)
		who.Position = UDim2.fromOffset(20, 14)
		local said = label(box, "", 22)
		said.TextColor3 = Color3.fromRGB(239, 230, 214)
		said.Position = UDim2.fromOffset(20, 48)
		-- tocar la caja = E (seguir); tocar una respuesta = 1 o 2
		tapKey(box, function()
			return Enum.KeyCode.E
		end).ZIndex = 2
		local choiceLabels = {}
		for i = 1, 2 do
			local c = label(box, "", 17)
			c.Position = UDim2.fromOffset(40, 84 + (i - 1) * 26)
			c.ZIndex = 3
			tapKey(c, function()
				return if i == 1 then Enum.KeyCode.One else Enum.KeyCode.Two
			end)
			choiceLabels[i] = c
		end
		local nextHint = label(box, "E ▸", 14)
		nextHint.AnchorPoint = Vector2.new(1, 1)
		nextHint.TextColor3 = Color3.fromRGB(239, 230, 214)
		nextHint.TextTransparency = 0.3
		-- barras de cine durante el travelling
		local barTop = frame(talkView, BLACK, 0)
		local barBottom = frame(talkView, BLACK, 0)

		local function lineAt(d)
			local l = TALK[d.node].lines[d.index]
			if typeof(l) == "string" then
				return { text = L(l) }
			end
			local copy = table.clone(l)
			copy.text = L(l.text)
			return copy
		end

		local function textLength(text: string): number
			return utf8.len(text) or #text
		end

		local function textPrefix(text: string, n: number): string
			if n <= 0 then
				return ""
			end
			local stop = utf8.offset(text, n + 1)
			return if stop then string.sub(text, 1, stop - 1) else text
		end

		function creak(volume: number)
			local list = MAN.SOUNDS.Crujidos
			playSound(list[math.random(1, #list)], volume, 1)
		end

		local function applyLine()
			local l = lineAt(dialogue)
			dialogue.shown = 0
			local m = corrMannequin
			if l.laugh then
				playSound(MAN.SOUNDS.Risa, 1, 1)
				if m then
					m.pose = "silencio" -- se tapa la boca
				end
			elseif m and m.pose == "silencio" then
				m.pose = "manos"
			end
			if l.jerk then
				dialogue.tilt = l.jerk -- la cabeza se ladea de golpe
				if m then
					m.tilt = l.jerk
				end
				creak(0.9)
			end
			if l.give and not has(l.give) then
				table.insert(inventory, l.give)
				playSound(Config.SOUNDS.Recoger, 1, 1)
				toast = { text = L("%sを手に入れた", L(Config.ITEMS[l.give].name)), untilTime = now() + 3 }
			end
		end

		local function atChoices(): boolean
			local node = TALK[dialogue.node]
			return node.choices ~= nil and dialogue.index == #node.lines and dialogue.shown >= textLength(lineAt(dialogue).text)
		end

		function advanceDialogue()
			if not dialogue then
				return
			end
			local node = TALK[dialogue.node]
			local l = lineAt(dialogue)
			if dialogue.shown < textLength(l.text) then
				dialogue.shown = textLength(l.text)
				return
			end
			if node.choices and dialogue.index == #node.lines then
				return -- hay que elegir
			end
			if dialogue.index < #node.lines then
				dialogue.index += 1
				applyLine()
			else
				dialogue = nil
			end
		end

		-- Empieza una charla en ese nodo de MANIQUI_TALK (el vendedor de la tienda)
		function startTalk(node: string)
			dialogue = { node = node, index = 1, shown = 0, tilt = 0 }
			applyLine()
		end

		function chooseDialogue(n: number)
			if not dialogue or not atChoices() then
				return
			end
			local c = TALK[dialogue.node].choices[n]
			if not c then
				return
			end
			dialogue = { node = c[2], index = 1, shown = 0, tilt = dialogue.tilt * 0.5 }
			applyLine()
		end

		function updateDialogue(dt: number)
			if not dialogue then
				return
			end
			state.bob *= 0.85
			local l = lineAt(dialogue)
			local total = textLength(l.text)
			if dialogue.shown < total then
				local before = math.floor(dialogue.shown)
				dialogue.shown = math.min(total, dialogue.shown + dt * 16)
				if math.floor(dialogue.shown) ~= before and before % 2 == 0 then
					local ch = textPrefix(l.text, before + 1):sub(-1)
					if ch ~= " " then
						playSound(MAN.SOUNDS.Voz, 1, (150 + math.random() * 40) / 170)
					end
				end
			end
		end

		function updateDialogueVisual()
			local m = corrMannequin
			local zooming = m ~= nil and m.phase == "zoom"
			talkGui.Enabled = dialogue ~= nil or zooming
			talkView.Position = view.Position
			talkView.Size = view.Size
			-- barras de cine
			local k = 0
			if zooming then
				local t = m.t
				k = if t < 0.4 then t / 0.4 elseif t > MAN.ZOOM_TIME - 0.4 then math.max(0, (MAN.ZOOM_TIME - t) / 0.4) else 1
			end
			local bar = viewH * 0.09 * k
			barTop.Size = UDim2.new(1, 0, 0, bar)
			barBottom.Size = UDim2.new(1, 0, 0, bar)
			barBottom.Position = UDim2.new(0, 0, 1, -bar)
			box.Visible = dialogue ~= nil
			if not dialogue then
				return
			end
			box.Position = UDim2.fromOffset(viewW * 0.1, viewH - 150 - 30)
			box.Size = UDim2.fromOffset(viewW * 0.8, 150)
			local l = lineAt(dialogue)
			said.Text = textPrefix(l.text, math.floor(dialogue.shown))
			local choosing = atChoices()
			local choices = TALK[dialogue.node].choices
			for i, c in choiceLabels do
				c.Visible = choosing and choices ~= nil and choices[i] ~= nil
				if c.Visible then
					c.Text = string.format("%d  %s", i, L(choices[i][1]))
					c.TextColor3 = if i == 1 then Color3.fromRGB(255, 233, 168) else Color3.fromRGB(239, 230, 214)
				end
			end
			nextHint.Visible = not choosing and dialogue.shown >= textLength(l.text) and math.floor(now() / 0.4) % 2 == 0
			nextHint.Position = UDim2.new(1, -18, 1, -12)
		end

		-- ── El maniquí ──
		local function free(cx: number): boolean
			if not Corridor.isNicheColumn(cx) then
				return false
			end
			for _, it in items do
				if not it.picked and it.cellX == cx then
					return false
				end
			end
			if (entity and entity.cellX == cx) or (watcher and watcher.cellX == cx) or (asalt and asalt.cellX == cx) then
				return false
			end
			return true
		end

		local function spawn(): boolean
			if corrMannequin or runner or state.hide then
				return false
			end
			local px = math.floor(state.x)
			for cx = px + MAN.DISTANCE[1], px + MAN.DISTANCE[2] do
				if free(cx) then
					local left = Corridor.tileAt(cx, CY - 1) ~= "#"
					local right = Corridor.tileAt(cx, CY + 1) ~= "#"
					if left or right then
						local useLeft = left and (not right or math.random() < 0.5)
						corrMannequin = {
							cellX = cx,
							side = if useLeft then -1 else 1,
							phase = "zoom",
							t = 0,
							out = 0,
							pose = "manos",
							wave = 0,
							tilt = 0,
							yaw = 0,
							cam = { x = state.x, y = state.y }, -- dónde vuelve la cámara
						}
						table.clear(heldLookKeys)
						creak(0.9)
						playSound(MAN.SOUNDS.Campana, 1, 1)
						return true
					end
				end
			end
			return false
		end

		function removeCorrMannequin()
			if corrMannequin and corrMannequin.phase == "zoom" then
				state.x = corrMannequin.cam.x
				state.y = corrMannequin.cam.y
			end
			corrMannequin = nil
			dialogue = nil
			model.Parent = nil
		end

		local function objWorld(m): Vector2
			local inside = if m.side < 0 then CY - 0.4 else CY + 1.4
			local outY = if m.side < 0 then CY + 0.04 else CY + 0.96
			return Vector2.new(m.cellX + 0.14, inside + (outY - inside) * m.out)
		end

		local function smooth(k: number): number
			return k * k * (3 - 2 * k)
		end

		function updateCorrMannequin(dt: number)
			if workspace:GetAttribute("PruebaManiqui") then
				workspace:SetAttribute("PruebaManiqui", nil)
				removeCorrMannequin()
				spawn()
			end
			local t = now()
			if not corrMannequin then
				if state.step < MAN.MIN_STEPS or state.move or calmZone() then
					return
				end
				if not met then
					-- la primera vez es segura: apenas llegás al paso 1500
					if spawn() then
						met = true
					end
					return
				end
				if t < nextCorrMannequinAt then
					return
				end
				if lucky == nil then
					lucky = math.random() < MAN.CHANCE
				end
				if not lucky then
					lucky = nil
					nextCorrMannequinAt = t + randomBetween(MAN.COOLDOWN)
					return
				end
				if spawn() then
					lucky = nil
				else
					nextCorrMannequinAt = t + 3 -- le tocó, pero falta un hueco cerca
				end
				return
			end
			local m = corrMannequin
			m.t += dt
			-- la cabeza te sigue
			local o = objWorld(m)
			local toCam = Vector3.new((state.x - o.X) * C, 0, (state.y - o.Y) * C)
			local dxm = toCam:Dot(Vector3.new(0, 0, -1)) -- +x del modelo
			local dym = toCam:Dot(Vector3.new(-1, 0, 0)) -- +y del modelo (adelante)
			local target = math.clamp(math.atan2(-dxm, dym), -1.35, 1.35)
			m.yaw += (target - m.yaw) * math.min(1, dt * 2)
			local tiltTarget = if dialogue then dialogue.tilt else m.side * 0.12
			m.tilt += (tiltTarget - m.tilt) * math.min(1, dt * 6)
			if m.phase == "zoom" then
				-- sale del hueco mientras la cámara se acerca, y después vuelve a su lugar
				local k0 = math.min(1, m.t / 1.0)
				m.out = smooth(k0)
				o = objWorld(m)
				local tt = m.t
				local zk = if tt < 0.6 then smooth(tt / 0.6) elseif tt < 1.3 then 1 else 1 - smooth(math.min(1, (tt - 1.3) / 0.6))
				local tx = math.max(m.cam.x, o.X - 0.85)
				local ty = CY + 0.5 + (if m.side < 0 then -0.2 else 0.2)
				state.x = m.cam.x + (tx - m.cam.x) * zk
				state.y = m.cam.y + (ty - m.cam.y) * zk
				state.bob = 0
				local dir = math.atan2(o.Y - state.y, o.X - state.x) - state.angle
				dir = math.atan2(math.sin(dir), math.cos(dir))
				state.lookOffset = dir * zk
				state.lookTarget = 0
				if m.t >= MAN.ZOOM_TIME then
					state.x = m.cam.x
					state.y = m.cam.y
					state.lookOffset = 0
					m.phase = "habla"
					m.t = 0
					dialogue = { node = if has("escudo") then "pasilloYa" else "pasillo", index = 1, shown = 0, tilt = 0 }
					applyLine()
				end
			elseif m.phase == "habla" then
				m.out = 1
				if not dialogue then
					-- se despide saludando y vuelve al hueco
					m.phase = "adios"
					m.t = 0
					m.pose = "manos"
				end
			elseif m.phase == "adios" then
				m.wave = if m.t < 1.6 then math.min(1, m.t / 0.4) else math.max(0, 1 - (m.t - 1.6) / 0.3)
				if m.t > 1.9 then
					local p = math.min(1, (m.t - 1.9) / 0.9)
					m.out = 1 - p * p
					if p >= 1 then
						removeCorrMannequin()
						nextCorrMannequinAt = t + randomBetween(MAN.COOLDOWN)
						creak(0.5)
						return
					end
				end
			end
		end

		function updateCorrMannequinVisual()
			if corrMannequin then
				rig.place(corrMannequin, modelFrame(corrMannequin), U)
			else
				model.Parent = nil
			end
		end
		local _ = sideOf
	end -- maniquí del pasillo

	-- ─────────────────────────────────────────────────────────────
	-- EL CARTEL (desde el paso 1700) — luz roja, luz verde
	-- De golpe cae un cartel viejo de madera colgado de sogas, rebota y se
	-- balancea. Se prende la luz roja: 「動くな」. Después cambia a verde 「進め」
	-- y se va. Si avanzás en rojo: 「見ていた」 y 15 segundos sin poder moverte,
	-- con una risa horrible.
	-- ─────────────────────────────────────────────────────────────
	local CAR = Config.CARTEL
	local sign, signFreeze, updateSign, updateSignVisual, signCaughtYou, stopSign, nextSignAt
	do
		sign = nil
		signFreeze = nil -- { at, untilTime, denied }
		nextSignAt = nil
		local humSound = nil

		local gui = screenGui("Cartel", 7)
		local sv = frame(gui, BLACK, 1)
		sv.ClipsDescendants = true
		local redTint = Instance.new("ImageLabel")
		redTint.BackgroundTransparency = 1
		redTint.Image = Config.IMAGES.Vineta
		redTint.ImageColor3 = Color3.fromRGB(140, 0, 0)
		redTint.Size = UDim2.fromScale(1, 1)
		redTint.Parent = sv
		local greenTint = frame(sv, Color3.fromRGB(0, 70, 25), 1)
		greenTint.Size = UDim2.fromScale(1, 1)
		local flash = frame(sv, Color3.fromRGB(255, 235, 210), 1)
		flash.Size = UDim2.fromScale(1, 1)
		-- el cartel cuelga de un punto arriba y se balancea alrededor de él
		local pivot = frame(sv, BLACK, 1)
		pivot.AnchorPoint = Vector2.new(0.5, 0.5)
		pivot.Size = UDim2.fromOffset(0, 0)
		local ropes = {}
		for i = 1, 2 do
			local r = frame(pivot, Color3.fromRGB(107, 86, 56), 0)
			r.AnchorPoint = Vector2.new(0.5, 0)
			ropes[i] = r
		end
		local function img(parent: Instance, image: string): ImageLabel
			local l = Instance.new("ImageLabel")
			l.BackgroundTransparency = 1
			l.Image = image
			l.AnchorPoint = Vector2.new(0.5, 0.5)
			l.Parent = parent
			return l
		end
		local plate = img(pivot, CAR.IMAGES.Tabla)
		plate.AnchorPoint = Vector2.new(0.5, 0)
		local redOff = img(pivot, CAR.IMAGES.LuzRojaApagada)
		local redOn = img(pivot, CAR.IMAGES.LuzRoja)
		local greenOff = img(pivot, CAR.IMAGES.LuzVerdeApagada)
		local greenOn = img(pivot, CAR.IMAGES.LuzVerde)
		local textImg = img(pivot, CAR.IMAGES["動くな"])
		local sparks = {}
		for i = 1, 40 do
			local f = frame(sv, Color3.fromRGB(130, 100, 60), 0)
			f.Size = UDim2.fromOffset(3, 2)
			f.Visible = false
			sparks[i] = f
		end
		-- la sanción
		local freezeGui = screenGui("Sancion", 13)
		local fv = frame(freezeGui, BLACK, 1)
		local freezeEdge = Instance.new("ImageLabel")
		freezeEdge.BackgroundTransparency = 1
		freezeEdge.Image = Config.IMAGES.Vineta
		freezeEdge.ImageColor3 = Color3.fromRGB(90, 0, 0)
		freezeEdge.Size = UDim2.fromScale(1, 1)
		freezeEdge.Parent = fv
		local freezeText = img(fv, CAR.IMAGES["動けない"])
		freezeText.AnchorPoint = Vector2.new(0.5, 0)
		local countdown = label(fv, "", 40)
		countdown.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		countdown.TextColor3 = Color3.fromRGB(235, 45, 35)
		countdown.TextStrokeTransparency = 0.2
		countdown.AnchorPoint = Vector2.new(0.5, 0)
		local gray = Instance.new("ColorCorrectionEffect")
		gray.Name = "SancionGris"
		gray.Parent = Lighting

		local function geometry()
			local s = sign
			local w = math.min(viewW * 0.32, viewH * 0.36)
			local h = w * 520 / 360
			local restTop = viewH * 0.1
			local top = restTop
			if s.phase == "cae" then
				local k = math.min(1, s.t / 0.42)
				if s.t < 0.42 then
					top = -h - 40 + (restTop + h + 40) * (k * k)
				else
					local b = s.t - 0.42
					top = restTop - math.abs(math.sin(b * 11)) * 46 * math.exp(-b * 6)
				end
			elseif s.phase == "sube" then
				local k = s.t / 0.6
				top = restTop - (restTop + h + 60) * k * k
			end
			return viewW / 2, top, w, h
		end

		local function addSparks(n: number)
			local cx, top, w, h = geometry()
			for _ = 1, n do
				local fromTop = math.random() < 0.5
				table.insert(sign.sparks, {
					x = cx + (math.random() - 0.5) * w,
					y = if fromTop then top + 4 else top + h * (0.3 + math.random() * 0.6),
					vx = (math.random() - 0.5) * 520,
					vy = -120 - math.random() * 360,
					life = 0.3 + math.random() * 0.6,
				})
			end
		end

		local function stopHum()
			if humSound then
				humSound:Stop()
				humSound:Destroy()
				humSound = nil
			end
		end

		function stopSign()
			stopHum()
			sign = nil
			signFreeze = nil
		end

		local function start(): boolean
			if sign or dialogue then
				return false
			end
			sign = { phase = "cae", t = 0, red = randomBetween(CAR.RED_TIME), sway = 0.18, swayV = 0, caught = false, sparks = {}, text = "動くな" }
			playSound(CAR.SOUNDS.Cae, 1, 1)
			return true
		end

		function signCaughtYou()
			local s = sign
			if not s or s.phase ~= "rojo" then
				return
			end
			if s.caught and s.t - s.caughtAt < 0.9 then
				return
			end
			s.caught = true
			s.caughtAt = s.t
			s.text = "見ていた"
			s.sway += (if math.random() < 0.5 then -1 else 1) * 0.12
			addSparks(14)
			-- sanción: 15 segundos sin moverte y una risa horrible
			signFreeze = { at = now(), untilTime = now() + CAR.FREEZE_SECONDS, denied = -10 }
			table.clear(heldLookKeys)
			playSound(CAR.SOUNDS.RisaFea, 1, 1)
		end

		function updateSign(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaCartel", true) -> cae ya
			if workspace:GetAttribute("PruebaCartel") then
				workspace:SetAttribute("PruebaCartel", nil)
				stopHum()
				sign = nil
				start()
			end
			local t = now()
			if signFreeze then
				table.clear(heldLookKeys)
				if t >= signFreeze.untilTime then
					signFreeze = nil
					playSound(CAR.SOUNDS.Risita, 1, 1) -- se ríe una vez más cuando te suelta
				end
			end
			if not sign then
				if state.step < CAR.MIN_STEPS then
					return
				end
				if nextSignAt == nil then
					nextSignAt = t + randomBetween(CAR.FIRST_DELAY)
				end
				if t < nextSignAt or dialogue or corrMannequin then
					return
				end
				if start() then
					nextSignAt = nil
				else
					nextSignAt = t + 3
				end
				return
			end
			local s = sign
			s.t += dt
			-- balanceo (péndulo que se va frenando)
			s.swayV += (-s.sway * 38 - s.swayV * 2.2) * dt
			s.sway += s.swayV * dt
			for i = #s.sparks, 1, -1 do
				local p = s.sparks[i]
				p.x += p.vx * dt
				p.y += p.vy * dt
				p.vy += 900 * dt
				p.life -= dt
				if p.life <= 0 then
					table.remove(s.sparks, i)
				end
			end
			if s.phase == "cae" then
				if not s.hit and s.t >= 0.42 then
					s.hit = true
					s.sway = (if math.random() < 0.5 then -1 else 1) * 0.22
					addSparks(26)
				end
				if s.t >= 1.0 then
					s.phase = "rojo"
					s.t = 0
					humSound = Instance.new("Sound")
					humSound.SoundId = CAR.SOUNDS.Rojo
					humSound.Volume = 1
					humSound.Parent = camera
					humSound:Play()
					playSound(CAR.SOUNDS.Tic, 1, 1)
				end
			elseif s.phase == "rojo" then
				if s.t >= s.red then
					s.phase = "verde"
					s.t = 0
					s.text = "進め"
					stopHum()
					playSound(CAR.SOUNDS.Verde, 1, 1)
				end
			elseif s.phase == "verde" then
				if s.t >= 1.6 then
					s.phase = "sube"
					s.t = 0
					playSound(CAR.SOUNDS.Sube, 1, 1)
				end
			elseif s.phase == "sube" then
				if s.t >= 0.6 then
					sign = nil
					nextSignAt = t + randomBetween(CAR.COOLDOWN)
				end
			end
		end

		function updateSignVisual()
			-- la sanción: el mundo pierde el color y se cierra en rojo
			local f = signFreeze
			freezeGui.Enabled = f ~= nil
			fv.Position = view.Position
			fv.Size = view.Size
			if f then
				local t = now() - f.at
				local left = math.max(0, f.untilTime - now())
				local k = math.min(1, t / 0.4) * math.min(1, left / 0.6)
				gray.Saturation = -0.85 * k
				freezeEdge.ImageTransparency = 1 - 0.6 * k
				local tried = math.max(0, 1 - (now() - f.denied) / 0.35) -- si intentás moverte, todo se sacude
				local jx = (math.random() - 0.5) * 14 * tried
				local jy = (math.random() - 0.5) * 8 * tried
				local tw = math.min(viewW * 0.46, 330)
				local th = tw * 0.5
				local blink = if math.random() < 0.05 then 0.4 else 1
				freezeText.Size = UDim2.fromOffset(tw, th)
				freezeText.Position = UDim2.fromOffset(viewW / 2 + jx, viewH * 0.6 + jy)
				freezeText.ImageTransparency = 1 - k * blink
				countdown.Text = tostring(math.ceil(left))
				countdown.TextSize = math.round(viewH * 0.09)
				countdown.Position = UDim2.fromOffset(viewW / 2 + jx, viewH * 0.6 + th + viewH * 0.02 + jy)
				countdown.TextTransparency = 1 - 0.95 * k * blink
			else
				gray.Saturation = 0
			end
			local s = sign
			gui.Enabled = s ~= nil
			sv.Position = view.Position
			sv.Size = view.Size
			if not s then
				return
			end
			local cx, top, w, h = geometry()
			local shakeK = if s.phase == "cae" and s.t > 0.42
				then math.exp(-(s.t - 0.42) * 7)
				elseif s.caught and s.t - s.caughtAt < 0.5 then 0.5
				else 0
			flash.BackgroundTransparency = 1 - 0.3 * shakeK
			local lit = if s.phase == "rojo" then "red" elseif s.phase == "verde" then "green" else nil
			local buzz = if lit and math.random() < 0.08 then 0.35 + math.random() * 0.3 else 1 -- la lamparita falla
			if lit == "red" then
				local pulse = 0.5 + 0.5 * math.sin(s.t * 4.5)
				redTint.ImageTransparency = 1 - (0.28 + 0.14 * pulse + (if s.caught then 0.2 else 0)) * buzz
			else
				redTint.ImageTransparency = 1
			end
			greenTint.BackgroundTransparency = if lit == "green" then 1 - 0.12 * buzz else 1
			local jx = (math.random() - 0.5) * 18 * shakeK
			local jy = (math.random() - 0.5) * 12 * shakeK
			pivot.Position = UDim2.fromOffset(cx + jx, jy)
			pivot.Rotation = math.deg(s.sway)
			local sc = w / 360
			for i, r in ropes do
				local x = (if i == 1 then -0.3 else 0.3) * w
				r.Position = UDim2.fromOffset(x, -40)
				r.Size = UDim2.fromOffset(4, top + 22 * sc + 40)
			end
			plate.Position = UDim2.fromOffset(0, top)
			plate.Size = UDim2.fromOffset(w, h)
			local lampSize = 320 * sc
			local function placeLamp(off: ImageLabel, on: ImageLabel, x: number, y: number, isOn: boolean)
				off.Position = UDim2.fromOffset(-w / 2 + x * sc, top + y * sc)
				off.Size = UDim2.fromOffset(lampSize, lampSize)
				on.Position = off.Position
				on.Size = off.Size
				on.Visible = isOn
				on.ImageTransparency = 1 - buzz
			end
			placeLamp(redOff, redOn, 180, 130, lit == "red" and not (s.caught and math.random() < 0.35))
			placeLamp(greenOff, greenOn, 182, 288, lit == "green")
			if lit then
				local visible = if s.phase == "rojo" and s.t < 0.5 then math.random() < 0.5 else true
				textImg.Visible = visible
				textImg.Image = CAR.IMAGES[s.text]
				local tw = 270 * sc
				local th = tw * 0.5
				local shake = if s.caught then (math.random() - 0.5) * 5 else 0
				textImg.Size = UDim2.fromOffset(tw, th)
				textImg.Position = UDim2.fromOffset(shake, top + 446 * sc - th * 0.42 + th / 2)
			else
				textImg.Visible = false
			end
			-- astillas de madera y polvo de la soga
			for i, f2 in sparks do
				local p = s.sparks[i]
				f2.Visible = p ~= nil
				if p then
					f2.Position = UDim2.fromOffset(p.x + jx, p.y + jy)
					f2.BackgroundTransparency = 1 - math.min(1, p.life * 2)
				end
			end
		end
	end -- cartel

	-- ─────────────────────────────────────────────────────────────
	-- EL ESCUDO: frena un ataque mortal una vez. La entidad grita herida y se va.
	-- ─────────────────────────────────────────────────────────────
	local shieldBlock, updateShieldVisual
	do
		shieldBlock = nil -- { at }
		local g = screenGui("Escudo", 15)
		local v = frame(g, BLACK, 1)
		v.ClipsDescendants = true
		local glare = frame(v, Color3.fromRGB(255, 250, 235), 1)
		glare.Size = UDim2.fromScale(1, 1)
		local edge = Instance.new("ImageLabel")
		edge.BackgroundTransparency = 1
		edge.Image = Config.IMAGES.Vineta
		edge.ImageColor3 = Color3.fromRGB(120, 0, 0)
		edge.Size = UDim2.fromScale(1, 1)
		edge.Parent = v
		local halves = {}
		for i = 1, 2 do
			local h = Instance.new("ImageLabel")
			h.BackgroundTransparency = 1
			h.Image = Config.IMAGES.Escudo
			-- las dos mitades del escudo (la miniatura del catálogo es de 420x420:
			-- se toma el centro, 70..350, y se parte al medio)
			h.ImageRectSize = Vector2.new(140, 280)
			h.ImageRectOffset = Vector2.new(70 + (i - 1) * 140, 70)
			h.Parent = v
			halves[i] = h
		end

		function updateShieldVisual()
			local b = shieldBlock
			g.Enabled = b ~= nil
			if not b then
				return
			end
			local t = now() - b.at
			if t > 1.6 then
				shieldBlock = nil
				g.Enabled = false
				return
			end
			v.Position = view.Position
			v.Size = view.Size
			local k = math.max(0, 1 - t / 1.6)
			glare.BackgroundTransparency = 1 - math.max(0, 0.75 - t * 2.2)
			edge.ImageTransparency = 1 - 0.55 * k
			-- el escudo se parte en dos mitades que se separan
			local size = math.min(viewW, viewH) * 0.42
			local spread = t * 160
			local shake = (math.random() - 0.5) * 14 * k
			halves[1].Position = UDim2.fromOffset(viewW / 2 - size / 2 - spread + shake, viewH / 2 - size / 2 + spread * 0.4)
			halves[2].Position = UDim2.fromOffset(viewW / 2 + spread + shake, viewH / 2 - size / 2 + spread * 0.6)
			for _, h in halves do
				h.Size = UDim2.fromOffset(size / 2, size)
				h.ImageTransparency = 1 - k
			end
		end
	end -- escudo

	-- ─────────────────────────────────────────────────────────────
	-- MUERTE: el susto de la entidad y la pantalla final (W para volver)
	-- ─────────────────────────────────────────────────────────────
	-- (lo que se usa fuera de este bloque)
	local gameOver, canRestart, updateGameOver
	do
		local deathGui = screenGui("Muerte", 20)
		deathGui.Enabled = false
		local deathView = frame(deathGui, BLACK, 0)
		deathView.ClipsDescendants = true
		local scareImg = Instance.new("ImageLabel")
		scareImg.BackgroundTransparency = 1
		scareImg.Image = BOB.SCARE_IMAGE
		scareImg.ImageRectSize = Vector2.new(SHEET.w, SHEET.h)
		scareImg.AnchorPoint = Vector2.new(0.5, 0.5)
		scareImg.ZIndex = 2
		scareImg.Parent = deathView
		local scareWhite = frame(deathView, Color3.new(1, 1, 1), 0) -- destello y negativo
		scareWhite.Size = UDim2.fromScale(1, 1)
		scareWhite.ZIndex = 1
		scareWhite.Visible = false
		local scareBlack = frame(deathView, BLACK, 1)
		scareBlack.Size = UDim2.fromScale(1, 1)
		scareBlack.ZIndex = 3
		local scareFlash = frame(deathView, Color3.new(1, 1, 1), 0.82) -- destellos de contraste
		scareFlash.Size = UDim2.fromScale(1, 1)
		scareFlash.ZIndex = 3
		scareFlash.Visible = false
		local staticLines = {}
		for i = 1, 14 do
			local l = frame(deathView, Color3.new(1, 1, 1), 1)
			l.Size = UDim2.new(1, 0, 0, 1)
			l.ZIndex = 4
			staticLines[i] = l
		end
		-- drawStatic de la web: "lines" rayas blancas al azar
		local function showStatic(lines: number, maxAlpha: number)
			for i, l in staticLines do
				l.Visible = i <= lines
				if i <= lines then
					l.Position = UDim2.fromOffset(0, math.random() * viewH)
					l.Size = UDim2.new(1, 0, 0, 1 + math.random() * 3)
					l.BackgroundTransparency = 1 - math.random() * maxAlpha
				end
			end
		end
		local function deathLabel(size: number, color: Color3, bold: boolean): TextLabel
			local l = label(deathView, "", size)
			l.TextColor3 = color
			l.TextStrokeTransparency = 1
			l.AnchorPoint = Vector2.new(0.5, 0.8) -- el renglón queda apoyado como fillText
			l.ZIndex = 5
			if bold then
				l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
			end
			return l
		end
		local deathTitle = deathLabel(36, Color3.fromRGB(170, 12, 12), true)
		local deathSub = deathLabel(18, Color3.fromRGB(225, 215, 200), false)
		local deathSteps = deathLabel(15, Color3.fromRGB(160, 150, 140), false)
		local deathRetry = deathLabel(14, Color3.new(1, 1, 1), false)
		deathRetry.Text = "W  でもう一度廊下へ"
		-- tocar la mitad izquierda = W (otra vez), la derecha = M (menú)
		tapKey(deathRetry, function()
			return Enum.KeyCode.W
		end).Size = UDim2.fromScale(0.5, 1)
		local retryMenu = tapKey(deathRetry, function()
			return Enum.KeyCode.M
		end)
		retryMenu.Position = UDim2.fromScale(0.5, 0)
		retryMenu.Size = UDim2.fromScale(0.5, 1)

		gameOver = nil -- { at, typeId, duration, look, steps, title, sub }

		-- El escudo: si lo tenés, se rompe y frena el ataque (shieldSaves de la web)
		local function shieldSaves(typeId: string): boolean
			local k = table.find(inventory, "escudo")
			if not k then
				return false
			end
			table.remove(inventory, k)
			shieldBlock = { at = now() }
			-- se van todas las amenazas (silenceDanger)
			stopBobAudio()
			bob = nil
			destroyEntityAudio()
			entity = nil
			stopWatcherAudio()
			watcher = nil
			stopRunnerAudio()
			runner = nil
			stopKidAudio()
			kid = nil
			stopHallucination()
			stopAsaltador()
			if nuevas then
				nuevas.stopAll()
			end
			table.clear(heldLookKeys)
			coins.add(1) -- frenaste a una entidad
			-- que tarden en volver
			local t = now()
			nextEntityAt = math.max(nextEntityAt, t + 15)
			nextWatcherAt = math.max(nextWatcherAt, t + 15)
			nextBobAt = math.max(nextBobAt, t + 20)
			nextRunnerAt = math.max(nextRunnerAt, t + 40)
			nextAsaltAt = math.max(nextAsaltAt, t + 30)
			toast = { text = "盾が 攻撃を 防いだ…… 盾は 壊れた", untilTime = t + 3.2 }
			playSound(Config.ESCUDO.SOUNDS.Golpe, 1, 1)
			local wounds = Config.ESCUDO.SOUNDS.Herida
			local id = wounds[typeId] or wounds.otra
			task.delay(0.12, function()
				playSound(id, 1, 1)
			end)
			return true
		end

		function killPlayer(typeId: string, unblockable: boolean?)
			if not unblockable and shieldSaves(typeId) then
				return -- el escudo se rompe y la entidad se va herida
			end
			signFreeze = nil
			stopSign()
			removeCorrMannequin()
			if nuevas then
				nuevas.stopAll()
			end
			local lines = Config.DEATH_LINES[typeId] or { "廊下に見つかった" }
			local def = Config.ENTITY_TYPES[typeId]
			local nueva = Config.NUEVAS[typeId]
			local duration = if def then def.scareDuration else BOB.SCARE_DURATION
			if typeId == "corredor" then
				duration = RUN.SCARE_DURATION
			elseif typeId == "asaltador" then
				duration = ASA.SCARE_DURATION
			elseif nueva then
				duration = nueva.SCARE_DURATION
			end
			gameOver = {
				at = now(),
				typeId = typeId,
				duration = duration,
				look = if def then def.looks[def.look] else nil,
				style = if def then def.scareStyle elseif typeId == "corredor" or typeId == "asaltador" then typeId elseif nueva then "nueva" else "ojo",
				steps = state.step,
				title = lines[math.random(1, #lines)],
				sub = Config.DEATH_SUBLINES[math.random(1, #Config.DEATH_SUBLINES)],
			}
			if menu then
				menu.reportSteps(state.step, true) -- para los rankings
			end
			stopBobAudio()
			bob = nil
			destroyEntityAudio()
			entity = nil
			stopRunnerAudio()
			runner = nil
			stopWatcherAudio()
			watcher = nil
			stopKidAudio()
			kid = nil
			stopHallucination()
			stopAsaltador()
			hum:Stop()
			table.clear(heldLookKeys)
			if def then
				playSound(def.scareSound, def.scareVolume, 1)
			elseif nueva then
				playSound(nueva.SCARE, 1, 1)
			elseif typeId == "asaltador" then
				playSound(ASA.SOUNDS.Grito, 1, 1)
			elseif typeId == "corredor" then
				if RUN.SCARE_SOUND ~= "" then
					playSound(RUN.SCARE_SOUND, RUN.SCARE_VOLUME, 1)
				end
			else
				playSound(BOB.SOUNDS.Susto, 1, 1)
			end
		end

		function canRestart(): boolean
			return gameOver ~= nil and now() - gameOver.at > gameOver.duration + 1.2
		end

		function updateGameOver()
			deathGui.Enabled = gameOver ~= nil
			hud.Enabled = gameOver == nil and workspace:GetAttribute("PruebaFoto") ~= true -- (modo foto: sin interfaz)
			darkGui.Enabled = gameOver == nil
			if not gameOver then
				return
			end
			deathView.Position = view.Position
			deathView.Size = view.Size
			local t = now() - gameOver.at
			local inScare = t < gameOver.duration
			scareImg.Rotation = 0 -- (algunos sustos nuevos la giran)
			scareWhite.BackgroundColor3 = Color3.new(1, 1, 1) -- (la Devoradora lo tiñe)
			deathTitle.Visible = not inScare
			deathSub.Visible = not inScare
			deathSteps.Visible = not inScare
			deathRetry.Visible = false
			scareFlash.Visible = false
			if inScare and gameOver.style == "sombra" then
				-- Susto de Boba: oscuridad, la figura parpadea chiquita a lo lejos... y de
				-- golpe el ojo llena la pantalla y se sigue acercando
				scareBlack.Visible = false
				scareWhite.Visible = false
				local def = Config.ENTITY_TYPES.sombra
				local aspect = def.sprite.w / def.sprite.h
				scareImg.Image = gameOver.look.scare
				scareImg.ImageRectSize = Vector2.zero
				scareImg.ImageRectOffset = Vector2.zero
				scareImg.ImageColor3 = Color3.new(1, 1, 1)
				local hitAt = def.scareHit or 0.8 -- coincide con la parte fuerte del grito
				if t < hitAt then
					showStatic(0, 0)
					local h = viewH * (0.25 + t * 0.25)
					scareImg.Visible = math.random() < 0.35
					scareImg.Size = UDim2.fromOffset(h * aspect, h)
					scareImg.Position = UDim2.fromOffset(viewW / 2, viewH / 2)
					return
				end
				local k = t - hitAt
				local h = viewH * (2.6 + k * 0.5)
				local w = h * aspect
				local eye = def.scareEye
				local shake = 14 * math.max(0.25, 1 - k) * (viewH / 450)
				-- la imagen se ubica por su centro: se corre para que el ojo quede en el medio
				scareImg.Visible = true
				scareImg.Size = UDim2.fromOffset(w, h)
				scareImg.Position = UDim2.fromOffset(
					viewW / 2 + w * (0.5 - eye[1]) + (math.random() - 0.5) * shake,
					viewH / 2 + h * (0.5 - eye[2]) + (math.random() - 0.5) * shake
				)
				scareFlash.Visible = math.random() < 0.3
				showStatic(10, 0.12)
				return
			end
			if inScare and gameOver.style == "nueva" then
				scareBlack.Visible = false
				nuevas.drawScare(gameOver, t, scareImg, scareWhite, scareBlack, scareFlash, showStatic)
				return
			end
			if inScare and gameOver.style == "asaltador" then
				-- la cara encima, temblando, con cortes rojos
				scareBlack.Visible = false
				scareWhite.Visible = false
				showStatic(0, 0)
				local AS = ASA.SHEET
				local h = viewH * (1.15 + t * 0.12)
				local w = h * AS.w / AS.h
				scareImg.Visible = true
				scareImg.Image = ASA.IMAGE
				scareImg.ImageRectSize = Vector2.new(AS.w, AS.h)
				scareImg.ImageRectOffset = asaltFrameOffset(math.floor(t * 12) % AS.frames)
				scareImg.ImageColor3 = if math.random() < 0.2 then Color3.fromRGB(190, 110, 110) else Color3.new(1, 1, 1)
				scareImg.Size = UDim2.fromOffset(w, h)
				scareImg.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * 30, viewH / 2 + (math.random() - 0.5) * 20)
				return
			end
			if inScare and gameOver.style == "corredor" then
				-- Susto del Corredor: negro, un destello y la cara clavada de frente,
				-- quieta, que se acerca muy despacio. Cortes secos a rojo y a negativo.
				scareBlack.Visible = false
				local hit = RUN.SCARE_HIT -- golpe del audio
				if t < hit then
					scareImg.Visible = false
					scareWhite.Visible = false
					showStatic(0, 0)
					return
				end
				local k = t - hit
				if k < 0.06 then
					scareImg.Visible = false
					scareWhite.Visible = true
					showStatic(0, 0)
					return
				end
				local h = viewH * (1.75 + k * 0.1) -- acercamiento lento
				local w = h * RSHEET.w / RSHEET.h
				-- centrada en los ojos; apenas un temblor de 1 px
				local x = viewW / 2 - w * 0.5 + (math.random() - 0.5) * 2
				local y = viewH * 0.42 - h * 0.3 + (math.random() - 0.5) * 2
				local cut = math.floor(k / 0.11) % 7 -- cortes secos, no titileo constante
				scareWhite.Visible = cut == 5
				scareImg.Visible = true
				scareImg.Image = if cut == 5 then RUN.NEGATIVE else RUN.IMAGE
				scareImg.ImageRectSize = Vector2.new(RSHEET.w, RSHEET.h)
				scareImg.ImageRectOffset = runnerFrameOffset(runnerFrameIndex())
				scareImg.ImageColor3 = if cut == 3 then Color3.fromRGB(255, 40, 40) else Color3.new(1, 1, 1)
				scareImg.Size = UDim2.fromOffset(w, h)
				scareImg.Position = UDim2.fromOffset(x + w / 2, y + h / 2)
				-- al final se apaga en negro
				scareBlack.Visible = k > 4.0
				scareBlack.BackgroundTransparency = 1 - math.min(1, (k - 4.0) / 0.5)
				showStatic(8, 0.1)
				return
			end
			if inScare and gameOver.style == "muneca" then
				-- Susto de la Muñeca: destello blanco, la cara se abalanza de golpe y
				-- queda temblando, con parpadeos en negativo
				scareBlack.Visible = false
				if t < 0.07 then
					scareWhite.Visible = true
					scareImg.Visible = false
					showStatic(0, 0)
					return
				end
				local lunge = math.min(1, (t - 0.07) / 0.3)
				local eased = lunge * lunge
				local scale = 0.35 + eased * 1.35 + math.max(0, t - 0.37) * 0.15
				local shake = (6 + 22 * (1 - math.min(1, t / 1.5))) * (viewH / 450)
				local h = viewH * scale
				local negative = t > 0.4 and math.random() < 0.25
				scareWhite.Visible = negative
				scareImg.Visible = true
				scareImg.Image = if negative then gameOver.look.negative else gameOver.look.scare
				scareImg.ImageRectSize = Vector2.zero
				scareImg.ImageRectOffset = Vector2.zero
				scareImg.ImageColor3 = Color3.new(1, 1, 1)
				scareImg.Size = UDim2.fromOffset(h, h)
				scareImg.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * shake, viewH / 2 + (math.random() - 0.5) * shake)
				showStatic(14, 0.15)
				return
			end
			scareWhite.Visible = false
			if inScare then
				scareImg.Image = BOB.SCARE_IMAGE
				scareImg.ImageRectSize = Vector2.new(SHEET.w, SHEET.h)
				local k = t - 0.3
				local showing = k >= 0 -- los primeros 0,3 s: negro
				scareImg.Visible = showing
				scareBlack.Visible = showing
				if not showing then
					showStatic(0, 0)
					return
				end
				-- el ojo pegado a la pantalla, parpadeando el triple de rápido,
				-- metiéndose en la pupila
				local scale = 1.3 + k * k * 1.6
				local h = viewH * scale
				local w = h * SHEET.w / SHEET.h
				local shake = 16 * math.max(0.2, 1 - k) * (viewH / 450)
				scareImg.Size = UDim2.fromOffset(w, h)
				scareImg.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * shake, viewH / 2 + (math.random() - 0.5) * shake)
				scareImg.ImageRectOffset = bobFrameOffset(bobFrameIndex(3))
				-- venas rojas que laten
				scareImg.ImageColor3 = if math.random() < 0.45 then Color3.fromRGB(255, 70, 70) else Color3.new(1, 1, 1)
				-- al final se apaga en negro
				scareBlack.BackgroundTransparency = if k > 1.2 then 1 - math.min(1, (k - 1.2) / 0.5) else 1
				showStatic(10, 0.12)
				return
			end
			scareImg.Visible = false
			scareBlack.Visible = false
			for _, l in staticLines do
				l.Visible = false
			end
			-- pantalla final: frase según quién te atrapó
			local finish = t - gameOver.duration
			local fade = math.min(1, finish / 1.6)
			local flicker = if math.random() < 0.06 then 0.4 else 1 -- parpadea como una lámpara mala
			deathTitle.Text = L(gameOver.title)
			deathTitle.TextSize = math.round(math.min(viewW, viewH) * 0.075)
			deathTitle.TextTransparency = 1 - fade * flicker
			deathTitle.Position = UDim2.fromOffset(viewW / 2, viewH / 2 - 14)
			deathSub.Text = L(gameOver.sub)
			deathSub.TextTransparency = 1 - 0.75 * fade
			deathSub.Position = UDim2.fromOffset(viewW / 2, viewH / 2 + 26)
			deathSteps.Text = L("%d 歩", gameOver.steps)
			deathSteps.TextTransparency = 1 - 0.6 * fade
			deathSteps.Position = UDim2.fromOffset(viewW / 2, viewH / 2 + 54)
			if finish > 1.2 then
				deathRetry.Visible = true
				deathRetry.Text = L("W  でもう一度廊下へ") .. "      " .. L("M  メニュー")
				deathRetry.TextSize = 14
				if Tactil.on() then
					-- (en el celu: más grande y sin las teclas; se toca cada mitad)
					deathRetry.TextSize = 20
					deathRetry.Text = "► " .. string.gsub(L("W  でもう一度廊下へ"), "^W%s+", "") .. "        ► " .. string.gsub(L("M  メニュー"), "^M%s+", "")
				end
				deathRetry.TextTransparency = 1 - (0.35 + 0.25 * math.sin(t * 3))
				deathRetry.Position = UDim2.fromOffset(viewW / 2, viewH / 2 + 96)
			end
		end
	end -- muerte

	-- ─────────────────────────────────────────────────────────────
	-- LA PUERTA DEL PASO 1000
	-- Parado frente a ella (mirando al frente), E la abre: con la llave se abre
	-- con un crujido, detrás hay luz blanca, todo se pone blanco y aparecés en la
	-- TIENDA. Sin la llave (o si te quedás 4 s parado sin ella): todo se pone
	-- tenso, mirás para atrás y el Corredor viene a buscarte. El escudo no salva.
	-- ─────────────────────────────────────────────────────────────
	local PUERTA = Config.PUERTA
	local TIENDA = Config.TIENDA
	local doorAhead, shopVisit
	local atShopDoor, openShopDoor, updateDoorDoom, updateTransition, updateDoorVisual, updateDoorOverlay, shop
	do
		-- el mapa actualizado marca estas amenazas
		minimapThreats.list = function()
			local list = {}
			if entity and not entity.fading then
				table.insert(list, { x = entity.cellX + 0.5, y = entity.row + 0.5 })
			end
			if watcher then
				table.insert(list, { x = watcher.cellX + 0.5, y = CY - 0.5 })
			end
			if bob and not bob.fading then
				table.insert(list, { x = state.x - bob.dist, y = CY + 0.5 })
			end
			if runner then
				table.insert(list, { x = runner.x, y = CY + 0.5 })
			end
			if nuevas then
				for _, p in nuevas.positions() do
					table.insert(list, p)
				end
			end
			return list
		end

		local H = Config.WALL_HEIGHT
		local R = PUERTA.HOJA_RECT
		local holeL, holeW = R.x * C, R.w * C -- desde el borde izquierdo de la cara (Z menor)
		local holeH = R.h * H
		local holeBottom = H - R.y * H - holeH
		local doorAnim = 0 -- 0 cerrada, 1 abierta del todo
		local doorWait = 0
		local leaf = nil -- la hoja de la columna construida

		-- La celda 'D': un marco fino con la textura de la puerta (con el agujero de
		-- la hoja), la hoja que gira sobre sus bisagras (lado derecho) y una caja de
		-- luz blanca detrás.
		doorHooks.build = function(model: Model, cx: number, cy: number)
			local x0 = cx * C
			local z0 = cy * C
			local T = 0.4 -- grosor del marco
			local function framePiece(zA: number, zB: number, yA: number, yB: number)
				local p = makePart(model, Vector3.new(T, yB - yA, zB - zA), Vector3.new(x0 + T / 2, (yA + yB) / 2, z0 + (zA + zB) / 2), Color3.new(1, 1, 1))
				local t = Instance.new("Texture")
				t.Texture = PUERTA.CARA
				t.Face = Enum.NormalId.Left
				t.StudsPerTileU = C
				t.StudsPerTileV = H
				t.OffsetStudsU = zA
				t.OffsetStudsV = H - yB
				t.Parent = p
			end
			framePiece(0, holeL, 0, H)
			framePiece(holeL + holeW, C, 0, H)
			framePiece(holeL, holeL + holeW, holeBottom + holeH, H)
			if holeBottom > 0.01 then
				framePiece(holeL, holeL + holeW, 0, holeBottom)
			end
			-- caja de luz detrás de la hoja
			local white = Color3.fromRGB(255, 255, 250)
			local zc = z0 + holeL + holeW / 2
			local depth = 3
			local wide = holeW + 2
			local function glow(size: Vector3, pos: Vector3)
				local p = makePart(model, size, pos, white)
				p.Material = Enum.Material.Neon
			end
			glow(Vector3.new(0.2, H, wide), Vector3.new(x0 + T + depth, H / 2, zc))
			glow(Vector3.new(depth, H, 0.2), Vector3.new(x0 + T + depth / 2, H / 2, zc - wide / 2))
			glow(Vector3.new(depth, H, 0.2), Vector3.new(x0 + T + depth / 2, H / 2, zc + wide / 2))
			glow(Vector3.new(depth, 0.2, wide), Vector3.new(x0 + T + depth / 2, -0.1, zc))
			glow(Vector3.new(depth, 0.2, wide), Vector3.new(x0 + T + depth / 2, H - 0.1, zc))
			-- el resto de la celda; del otro lado, la puerta cerrada (se ve al mirar atrás)
			local back = makePart(model, Vector3.new(C - T - depth - 0.4, H, C), Vector3.new(x0 + (C + T + depth + 0.4) / 2, H / 2, z0 + C / 2), Config.COLORS.Pared)
			local d = Instance.new("Decal")
			d.Texture = PUERTA.CERRADA
			d.Face = Enum.NormalId.Right
			d.Parent = back
			-- la hoja
			leaf = makePart(model, Vector3.new(0.12, holeH, holeW), Vector3.zero, Color3.new(1, 1, 1))
			local ld = Instance.new("Decal")
			ld.Texture = PUERTA.HOJA
			ld.Face = Enum.NormalId.Left
			ld.Parent = leaf
			local hl = Instance.new("Decal") -- la hoja vista de canto / de atrás
			hl.Texture = PUERTA.HOJA
			hl.Face = Enum.NormalId.Right
			hl.Color3 = Color3.fromRGB(120, 120, 120)
			hl.Parent = leaf
			leaf:SetAttribute("Hinge", Vector3.new(x0, holeBottom + holeH / 2, z0 + holeL + holeW))
		end

		function updateDoorVisual()
			if not leaf or not leaf.Parent then
				return
			end
			local hinge = leaf:GetAttribute("Hinge")
			local theta = math.min(1, doorAnim) * PUERTA.OPEN_ANGLE
			leaf.CFrame = CFrame.new(hinge) * CFrame.Angles(0, -theta, 0) * CFrame.new(0.06, 0, -holeW / 2)
		end

		-- la puerta cerrada que tenés justo adelante (la de la tienda o una de descanso)
		function doorAhead(): number?
			local c = math.floor(state.x) + 1
			if c == Config.DOOR_COL and not Corridor.doorPassed then
				return c
			end
			if Corridor.isRestDoor(c) and not Corridor.restPassed[c] then
				return c
			end
			return nil
		end

		function atShopDoor(): boolean
			return gameMode == "pasillo"
				and doorAhead() ~= nil
				and transition == nil
				and state.move == nil
				and state.hide == nil
				and math.abs(state.lookOffset) < 0.1
		end

		-- ── Final sin llave ──
		local doomSound = nil
		local function startDoorDoom()
			if doorDoom then
				return
			end
			doorDoom = { t = 0, phase = "tension", heard = false }
			table.clear(heldLookKeys)
			state.move = nil
			toast = { text = "開かない。鍵を持っていない。", untilTime = now() + 2.8 }
			doomSound = Instance.new("Sound")
			doomSound.SoundId = PUERTA.SOUNDS.Condena
			doomSound.Volume = 1
			doomSound.Parent = camera
			doomSound:Play()
		end

		local function stopDoomSound()
			if doomSound then
				doomSound:Destroy()
				doomSound = nil
			end
		end

		function updateDoorDoom(dt: number)
			local d = doorDoom
			if not d then
				-- si te quedás parado frente a la puerta sin llave, igual empieza
				if atShopDoor() and doorAhead() == Config.DOOR_COL and not has("llave") then
					doorWait += dt
					if doorWait > 4 then
						startDoorDoom()
					end
				else
					doorWait = 0
				end
				return
			end
			d.t += dt
			state.move = nil
			if d.phase == "tension" then
				table.clear(heldLookKeys)
				if not d.heard and d.t > 2.2 then
					d.heard = true
					playRunnerStep(14) -- algo atrás tuyo
				end
				if d.t >= 3.4 then
					d.phase = "mira"
					d.t = 0
					runner = { x = state.x - 16, passed = false, nextStep = 0, stepIndex = 0 }
					startRunnerAudio()
				end
				return
			end
			-- te das vuelta: el Corredor aparece al fondo y se acerca, cada vez más rápido
			table.clear(heldLookKeys)
			table.insert(heldLookKeys, Enum.KeyCode.S)
			local r = runner
			if not r then
				return
			end
			local speed = if d.t < 1.8 then 1.3 else 1.3 + (d.t - 1.8) * 7
			r.x += speed * dt
			local dist = math.abs(state.x - r.x)
			local t = now()
			if t >= r.nextStep then
				playRunnerStep(dist)
				r.stepIndex += 1
				r.nextStep = t + (if d.t < 1.8 then 0.42 else 0.24)
			end
			updateRunnerAudio(dist)
			if r.x >= state.x - 0.7 then
				stopDoomSound()
				doorDoom = nil
				table.clear(heldLookKeys)
				killPlayer("corredor", true) -- (el escudo no salva acá)
			end
		end

		function openShopDoor(): boolean
			if not atShopDoor() then
				return false
			end
			if doorDoom then
				return true
			end
			local col = doorAhead()
			if col ~= Config.DOOR_COL then
				-- descanso: ya la desbloqueaste, se abre sola
				shopVisit = { kind = "descanso", col = col }
				toast = { text = "休憩所に入る", untilTime = now() + 2.5 }
				playSound(PUERTA.SOUNDS.Cerradura, 1, 1)
				transition = { kind = "entrar", phase = "puerta", t = 0 }
				table.clear(heldLookKeys)
				playSound(PUERTA.SOUNDS.Luz, 1, 1)
				return true
			end
			shopVisit = { kind = "primera", col = Config.DOOR_COL }
			local k = table.find(inventory, "llave")
			if not k then
				startDoorDoom() -- sin llave
				return true
			end
			table.remove(inventory, k)
			keyState.used = true
			toast = { text = "鍵を使った", untilTime = now() + 2.5 }
			playSound(PUERTA.SOUNDS.Cerradura, 1, 1)
			transition = { kind = "entrar", phase = "puerta", t = 0 }
			table.clear(heldLookKeys)
			playSfx("entidadCrujido", nil, 1.4)
			playSound(PUERTA.SOUNDS.Luz, 1, 1)
			return true
		end

		-- ── Transición blanca ──
		-- entrar: puerta (1,3 s abriéndose) -> blanco (0,9 s) -> [tienda] -> aclarar (1,1 s)
		-- salir:  blanco (1,2 s) -> [pasillo] -> aclarar (1,1 s)
		function updateTransition(dt: number)
			local tr = transition
			if not tr then
				return
			end
			tr.t += dt
			if tr.phase == "puerta" then
				doorAnim = math.min(1, tr.t / 1.3)
				if tr.t >= 1.3 then
					tr.phase = "blanco"
					tr.t = 0
				end
			elseif tr.phase == "blanco" then
				local dur = if tr.kind == "entrar" then 0.9 else 1.2
				if tr.t >= dur then
					if tr.kind == "entrar" then
						shop.enter()
					else
						shop.leave()
						doorAnim = 0 -- la puerta queda cerrada detrás
					end
					tr.phase = "aclarar"
					tr.t = 0
				end
			elseif tr.phase == "aclarar" then
				if tr.t >= 1.1 then
					transition = nil
				end
			end
		end

		-- ── Pantalla: luz de la puerta, blanco y el final sin llave ──
		local g = screenGui("Puerta", 16)
		local v = frame(g, BLACK, 1)
		v.ClipsDescendants = true
		local doomDark = frame(v, BLACK, 1) -- la luz falla
		doomDark.Size = UDim2.fromScale(1, 1)
		local doomRed = Instance.new("ImageLabel")
		doomRed.BackgroundTransparency = 1
		doomRed.Image = Config.IMAGES.Vineta
		doomRed.ImageColor3 = Color3.fromRGB(110, 0, 0)
		doomRed.Size = UDim2.fromScale(1, 1)
		doomRed.Parent = v
		local doomLines = {}
		for i = 1, 8 do
			local l = frame(v, Color3.new(1, 1, 1), 1)
			l.Size = UDim2.new(1, 0, 0, 1)
			doomLines[i] = l
		end
		local doomText = label(v, "鍵なしで来るべきではなかった", 30)
		doomText.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		doomText.TextColor3 = Color3.fromRGB(190, 15, 15)
		doomText.TextStrokeTransparency = 1
		doomText.AnchorPoint = Vector2.new(0.5, 0.5)
		local glowImg = Instance.new("ImageLabel")
		glowImg.BackgroundTransparency = 1
		glowImg.Image = Config.IMAGES.Brillo
		glowImg.ImageColor3 = Color3.fromRGB(255, 255, 250)
		glowImg.AnchorPoint = Vector2.new(0.5, 0.5)
		glowImg.Position = UDim2.fromScale(0.5, 0.5)
		glowImg.Parent = v
		local whiteOut = frame(v, Color3.new(1, 1, 1), 1)
		whiteOut.Size = UDim2.fromScale(1, 1)

		local function whiteness(): number
			local tr = transition
			if not tr then
				return 0
			end
			if tr.phase == "puerta" then
				return math.max(0, (tr.t - 0.8) / 0.5) * 0.35
			end
			if tr.phase == "blanco" then
				return math.min(1, 0.35 + tr.t / (if tr.kind == "entrar" then 0.9 else 1.2))
			end
			return math.max(0, 1 - tr.t / 1.1)
		end

		local function updateOverlay()
			v.Position = view.Position
			v.Size = view.Size
			local d = doorDoom
			local tr = transition
			g.Enabled = d ~= nil or tr ~= nil
			if not g.Enabled then
				return
			end
			-- final sin llave
			doomDark.Visible = false
			doomRed.Visible = d ~= nil
			doomText.Visible = false
			for _, l in doomLines do
				l.Visible = false
			end
			if d then
				local k = if d.phase == "tension" then math.min(1, d.t / 3.4) else 1
				if math.random() < 0.08 + k * 0.12 then
					doomDark.Visible = true
					doomDark.BackgroundTransparency = 1 - (0.5 + math.random() * 0.4)
				end
				doomRed.ImageTransparency = 1 - (0.3 + k * 0.4)
				local amount = 0.08 + k * 0.12
				for _, l in doomLines do
					if math.random() < amount * 4 then
						l.Visible = true
						l.Position = UDim2.fromOffset(0, math.random() * viewH)
						l.Size = UDim2.new(1, 0, 0, 1 + math.random() * 2)
						l.BackgroundTransparency = 1 - math.random() * 0.5
					end
				end
				if d.phase == "tension" and d.t > 1.2 then
					doomText.Visible = true
					doomText.TextSize = math.round(viewH * 0.07)
					doomText.TextTransparency = 1 - (if math.random() < 0.15 then 0.3 else 0.9)
					doomText.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * 6, viewH * 0.3)
				end
			end
			-- luz que sale de la puerta mientras se abre
			local entering = tr ~= nil and (tr.phase == "puerta" or (tr.phase == "blanco" and tr.kind == "entrar"))
			glowImg.Visible = entering
			if entering then
				local r = math.max(viewW, viewH) * 1.2
				glowImg.Size = UDim2.fromOffset(r, r)
				glowImg.ImageTransparency = 1 - 0.5 * doorAnim
			end
			whiteOut.BackgroundTransparency = 1 - whiteness()
		end

		-- ─────────────────────────────────────────────────────────────
		-- LA TIENDA (un lugar de descanso)
		-- Se arma la primera vez que entrás, lejos del pasillo. Te movés libre con
		-- WASD (W/S avanzar y retroceder, A/D girar), no aparecen entidades y tenés
		-- 3 minutos. Hay artículos para agarrar con E sobre cajones de madera, un
		-- vendedor (un maniquí detrás del mostrador) que te habla, un reloj de LED
		-- y la puerta "EXIT" para salir antes. Al terminar el tiempo, una transición
		-- blanca te devuelve al pasillo, del otro lado de la puerta.
		-- ─────────────────────────────────────────────────────────────
		shop = (function()
			local ShopData = require(Shared:WaitForChild("ShopData"))
			local BACK = Config.TRASTIENDA
			local TEX = TIENDA.TEXTURES
			-- las dos habitaciones: la tienda y la de solo personal
			local ROOMS = {
				tienda = { map = TIENDA.MAP, origin = TIENDA.ORIGIN, blockers = {} },
				trastienda = { map = BACK.MAP, origin = BACK.ORIGIN, blockers = {} },
			}
			local roomName = "tienda"
			local MAP = TIENDA.MAP
			local O = TIENDA.ORIGIN
			local function setRoom(name: string)
				roomName = name
				MAP = ROOMS[name].map
				O = ROOMS[name].origin
			end
			local usedStaffKey = false
			local sawBackRoom = false
			local seenVisto = false
			local roomFade = nil -- { t, to }
			local inspecting = nil -- índice del objeto que se mira de cerca
			local props = {} -- [prop] = { obj, model }
			local folder = nil
			local displays = {} -- { stock, obj, model, owned, sprite, decal }
			local timeLeft = 0
			local intro = nil -- { shot, shotT, chimed, greeted }
			local walkTime, stepTimer = 0, 0
			local light = { level = 1, flickerUntil = 0 }
			local vendor = { pose = "apoyado", wave = 0, tilt = 0, yaw = 0, unseen = 0, lastJerk = 0 }
			local vendorRig = nil
			local talkedOnce = false
			local music = nil -- { nextChord, index }
			local POSES = { "apoyado", "ladeado", "brazoArriba", "manos", "silencio" }

			local function tileAt(cx: number, cy: number): string
				local row = MAP[cy + 1]
				if not row or cx < 0 or cx >= #row then
					return "#"
				end
				return string.sub(row, cx + 1, cx + 1)
			end

			local function textureFor(cx: number, cy: number): string
				local tile = tileAt(cx, cy)
				if roomName == "trastienda" then
					-- cemento pelado y caños
					if tile == "X" then
						return TEX.backDoor
					end
					return if Corridor.hash(cx * 5 + cy * 11, 41) < 0.6 then TEX.concrete else TEX.concreteConduit
				end
				if tile == "X" then
					return TEX.backDoor
				elseif tile == "E" then
					return TEX.exitDoor
				end
				local r = Corridor.hash(cx * 7 + cy * 13, 21)
				if r < 0.3 then
					return TEX.tiles
				elseif r < 0.48 then
					return TEX.tilesDamaged
				elseif r < 0.66 then
					return TEX.concrete
				elseif r < 0.82 then
					return TEX.concreteConduit
				end
				return TEX.concretePoster
			end

			-- ── Piezas de los objetos (ShopData: exportado de la web) ──
			local function objPart(parent: Instance, color, size: Vector3, cf: CFrame): Part
				local p = makePart(parent, Vector3.new(math.max(0.02, size.X), math.max(0.02, size.Y), math.max(0.02, size.Z)), Vector3.zero, Color3.fromRGB(color[1], color[2], color[3]))
				p.CFrame = cf
				return p
			end

			local function buildParts(parent: Instance, obj, parts)
				local k = H * (obj.scale or 1)
				local a = (obj.turn or 0) * math.pi / 2
				local co, si = math.round(math.cos(a)), math.round(math.sin(a))
				local function W(lx: number, ly: number, lz: number): Vector3
					return O + Vector3.new(obj.x * C + (lx * co - ly * si) * k, lz * k, obj.y * C + (lx * si + ly * co) * k)
				end
				for _, p in parts do
					if p.k == "b" then
						local pa, pb = W(p.lo[1], p.lo[2], p.lo[3]), W(p.hi[1], p.hi[2], p.hi[3])
						local lo = pa:Min(pb)
						local hi = pa:Max(pb)
						local size = hi - lo
						if p.open then
							-- cajón abierto arriba: fondo y cuatro paredes finitas
							local t = 0.08
							objPart(parent, p.col, Vector3.new(size.X, t, size.Z), CFrame.new(lo + Vector3.new(size.X / 2, t / 2, size.Z / 2)))
							objPart(parent, p.col, Vector3.new(t, size.Y, size.Z), CFrame.new(lo + Vector3.new(t / 2, size.Y / 2, size.Z / 2)))
							objPart(parent, p.col, Vector3.new(t, size.Y, size.Z), CFrame.new(lo + Vector3.new(size.X - t / 2, size.Y / 2, size.Z / 2)))
							objPart(parent, p.col, Vector3.new(size.X, size.Y, t), CFrame.new(lo + Vector3.new(size.X / 2, size.Y / 2, t / 2)))
							objPart(parent, p.col, Vector3.new(size.X, size.Y, t), CFrame.new(lo + Vector3.new(size.X / 2, size.Y / 2, size.Z - t / 2)))
						else
							local part = objPart(parent, p.col, size, CFrame.new((lo + hi) / 2))
							if p.m == "glass" then
								part.Transparency = 0.55
							end
							if p.decal and TIENDA.ETIQUETAS[p.decal] then
								-- la etiqueta va en las caras grandes (el eje más finito)
								local faces
								if size.X <= size.Y and size.X <= size.Z then
									faces = { Enum.NormalId.Left, Enum.NormalId.Right }
								elseif size.Z <= size.Y then
									faces = { Enum.NormalId.Front, Enum.NormalId.Back }
								else
									faces = { Enum.NormalId.Top, Enum.NormalId.Bottom }
								end
								for _, face in faces do
									local d = Instance.new("Decal")
									d.Texture = TIENDA.ETIQUETAS[p.decal]
									d.Face = face
									d.Parent = part
								end
							end
						end
					elseif p.k == "e" then
						local rx = math.abs(co * p.r[1]) + math.abs(si * p.r[2])
						local rz = math.abs(si * p.r[1]) + math.abs(co * p.r[2])
						local part = objPart(parent, p.col, Vector3.new(2 * rx * k, 2 * p.r[3] * k, 2 * rz * k), CFrame.new(W(p.c[1], p.c[2], p.c[3])))
						local mesh = Instance.new("SpecialMesh")
						mesh.MeshType = Enum.MeshType.Sphere
						mesh.Parent = part
					elseif p.k == "c" then
						local pa, pb = W(p.a[1], p.a[2], p.a[3]), W(p.b[1], p.b[2], p.b[3])
						local r = p.r * k
						local axis = pb - pa
						local len = axis.Magnitude
						if len > 1e-4 then
							local dir = axis / len
							local perp = if math.abs(dir.Y) < 0.9 then dir:Cross(Vector3.yAxis).Unit else dir:Cross(Vector3.xAxis).Unit
							local cyl = objPart(parent, p.col, Vector3.new(len, 2 * r, 2 * r), CFrame.fromMatrix((pa + pb) / 2, dir, perp))
							cyl.Shape = Enum.PartType.Cylinder
						end
						for _, q in { pa, pb } do
							local ball = objPart(parent, p.col, Vector3.new(2 * r, 2 * r, 2 * r), CFrame.new(q))
							ball.Shape = Enum.PartType.Ball
						end
					elseif p.k == "v" then
						local len = (p.z1 - p.z0) * k
						local cyl = objPart(parent, p.col, Vector3.new(len, 2 * p.r * k, 2 * p.r * k), CFrame.new(W(p.cx, p.cy, (p.z0 + p.z1) / 2)) * CFrame.Angles(0, 0, math.pi / 2))
						cyl.Shape = Enum.PartType.Cylinder
					end
				end
			end

			-- huellas en el piso (en casillas), para chocar
			local function addBoxes(obj, boxes)
				local k = 0.4 * (obj.scale or 1) -- casillas por unidad del modelo
				local a = (obj.turn or 0) * math.pi / 2
				local co, si = math.round(math.cos(a)), math.round(math.sin(a))
				for _, b in boxes do
					local x1 = obj.x + (b[1] * co - b[2] * si) * k
					local y1 = obj.y + (b[1] * si + b[2] * co) * k
					local x2 = obj.x + (b[3] * co - b[4] * si) * k
					local y2 = obj.y + (b[3] * si + b[4] * co) * k
					table.insert(ROOMS[roomName].blockers, { math.min(x1, x2), math.min(y1, y2), math.max(x1, x2), math.max(y1, y2) })
				end
			end

			local function rebuildDisplay(d)
				if d.model then
					d.model:Destroy()
				end
				d.owned = has(d.obj.type)
				d.model = Instance.new("Model")
				d.model.Name = "Cajon_" .. d.obj.type
				buildParts(d.model, d.obj, if d.owned then d.obj.partsOwned else d.obj.parts)
				d.model.Parent = folder
			end

			local function buildRoom(name: string): Model
				setRoom(name)
				local room = Instance.new("Model")
				room.Name = name
				room.Parent = folder
				local faces = {
					{ Enum.NormalId.Back, 0, 1 },
					{ Enum.NormalId.Front, 0, -1 },
					{ Enum.NormalId.Right, 1, 0 },
					{ Enum.NormalId.Left, -1, 0 },
				}
				for cy = 0, #MAP - 1 do
					for cx = 0, #MAP[1] - 1 do
						local center = O + Vector3.new((cx + 0.5) * C, 0, (cy + 0.5) * C)
						if tileAt(cx, cy) == "." then
							local floor = makePart(room, Vector3.new(C, 1, C), center + Vector3.new(0, -0.5, 0), Color3.new(1, 1, 1))
							local ft = Instance.new("Texture")
							ft.Texture = TEX.piso
							ft.Face = Enum.NormalId.Top
							ft.StudsPerTileU = C
							ft.StudsPerTileV = C
							ft.Parent = floor
							local ceil = makePart(room, Vector3.new(C, 1, C), center + Vector3.new(0, H + 0.5, 0), Color3.new(1, 1, 1))
							local cd = Instance.new("Decal")
							cd.Texture = TEX.techo
							cd.Face = Enum.NormalId.Bottom
							cd.Parent = ceil
						else
							local wall = nil
							for _, f in faces do
								if tileAt(cx + f[2], cy + f[3]) == "." then
									if not wall then
										wall = makePart(room, Vector3.new(C, H, C), center + Vector3.new(0, H / 2, 0), Color3.new(1, 1, 1))
									end
									local d = Instance.new("Decal")
									d.Texture = textureFor(cx, cy)
									d.Face = f[1]
									d.Parent = wall
								end
							end
						end
					end
				end
				return room
			end

			local function build()
				folder = Instance.new("Folder")
				folder.Name = "Tienda"
				-- la habitación de atrás (oscura) con sus objetos para mirar
				buildRoom("trastienda")
				for _, obj in ShopData.trastienda do
					addBoxes(obj, obj.boxes)
					local m = Instance.new("Model")
					m.Name = "Objeto" .. obj.prop
					buildParts(m, obj, obj.parts)
					m.Parent = folder
					props[obj.prop] = { obj = obj, model = m }
				end
				buildRoom("tienda")
				-- objetos: góndolas y cajones con artículos
				local objects = Instance.new("Model")
				objects.Name = "Objetos"
				objects.Parent = folder
				for _, obj in ShopData.tienda do
					addBoxes(obj, obj.boxes)
					if obj.type then
						local def = Config.ITEMS[obj.type]
						local w = 0.42 * H
						local h = w * def.aspect
						local sprite = Instance.new("Part")
						sprite.Anchored = true
						sprite.CanCollide = false
						sprite.CanQuery = false
						sprite.CanTouch = false
						sprite.CastShadow = false
						sprite.Transparency = 1
						sprite.Size = Vector3.new(w, h, 0.05)
						sprite.Position = O + Vector3.new(obj.x * C, 0.29 * H + h / 2, obj.y * C)
						sprite.Parent = folder
						local decal = Instance.new("Decal")
						decal.Texture = Config.IMAGES[def.image]
						decal.Face = Enum.NormalId.Front
						decal.Parent = sprite
						local d = { obj = obj, sprite = sprite, decal = decal }
						rebuildDisplay(d)
						table.insert(displays, d)
					else
						buildParts(objects, obj, obj.parts)
					end
				end
				-- el mostrador del vendedor y el vendedor
				local V = ShopData.vendedor
				addBoxes(V, V.boxes)
				buildParts(objects, V, V.mostrador)
				vendorRig = newMannequinRig("Vendedor")
				vendorRig.model.Parent = folder
			end

			-- Los cajones de los boosts (solo en los descansos): copian el cajón de la
			-- linterna y arriba tienen un cartel "x3", "x4", "x5".
			local boostDisplays = nil
			local function buildBoostDisplays()
				local base = nil
				for _, obj in ShopData.tienda do
					if obj.type == "linterna" then
						base = obj
					end
				end
				boostDisplays = {}
				setRoom("tienda")
				for _, st in TIENDA.BOOST_STOCK do
					local obj = table.clone(base)
					obj.type = st.type
					obj.x = st.x
					obj.y = st.y
					obj.boost = true
					local def = Config.ITEMS[st.type]
					local w = 0.3 * H
					local sprite = Instance.new("Part")
					sprite.Anchored = true
					sprite.CanCollide = false
					sprite.CanQuery = false
					sprite.CanTouch = false
					sprite.CastShadow = false
					sprite.Transparency = 1
					sprite.Size = Vector3.new(w, w, 0.05)
					sprite.Position = O + Vector3.new(obj.x * C, 0.29 * H + w / 2, obj.y * C)
					sprite.Parent = folder
					local gui = Instance.new("SurfaceGui")
					gui.Face = Enum.NormalId.Front
					gui.CanvasSize = Vector2.new(200, 200)
					gui.LightInfluence = 0
					gui.Parent = sprite
					local plate = Instance.new("Frame")
					plate.Size = UDim2.fromScale(0.9, 0.62)
					plate.Position = UDim2.fromScale(0.05, 0.19)
					plate.BackgroundColor3 = Color3.fromRGB(24, 20, 14)
					plate.BorderSizePixel = 0
					plate.Parent = gui
					local stroke = Instance.new("UIStroke")
					stroke.Color = Color3.fromRGB(255, 214, 90)
					stroke.Thickness = 6
					stroke.Parent = plate
					local t = Instance.new("TextLabel")
					t.BackgroundTransparency = 1
					t.Size = UDim2.fromScale(1, 1)
					t.Font = Enum.Font.SpecialElite
					t.Text = def.badge
					t.TextScaled = true
					t.TextColor3 = Color3.fromRGB(255, 214, 90)
					t.Parent = plate
					local d = { obj = obj, sprite = sprite, gui = gui }
					rebuildDisplay(d)
					table.insert(displays, d)
					table.insert(boostDisplays, d)
				end
			end

			-- los cajones de boosts se ven y chocan solo en los descansos
			local boostBlockers = {}
			local function showBoosts(on: boolean)
				if on and not boostDisplays then
					local before = #ROOMS.tienda.blockers
					buildBoostDisplays()
					for i = before + 1, #ROOMS.tienda.blockers do
						table.insert(boostBlockers, ROOMS.tienda.blockers[i])
					end
				end
				if not boostDisplays then
					return
				end
				for _, d in boostDisplays do
					d.hidden = not on
					d.model.Parent = if on then folder else nil
				end
				local list = ROOMS.tienda.blockers
				for _, b in boostBlockers do
					local i = table.find(list, b)
					if on and not i then
						table.insert(list, b)
					elseif not on and i then
						table.remove(list, i)
					end
				end
			end

			-- ── Luz de tubo: verdosa, titila a veces; viñeta suave ──
			local tint = Instance.new("ColorCorrectionEffect")
			tint.Name = "LuzTienda"
			tint.TintColor = Color3.fromRGB(232, 238, 214)
			tint.Enabled = false
			tint.Parent = Lighting
			local ag = screenGui("Tienda", 2)
			ag.Enabled = false
			local av = frame(ag, BLACK, 1)
			local dim = frame(av, BLACK, 1)
			dim.Size = UDim2.fromScale(1, 1)
			local vig = Instance.new("ImageLabel")
			vig.BackgroundTransparency = 1
			vig.Image = Config.IMAGES.Vineta
			vig.ImageColor3 = BLACK
			vig.ImageTransparency = 0.55
			vig.Size = UDim2.fromScale(1, 1)
			vig.Parent = av
			-- reloj de LED rojo (arriba al centro) con el tiempo de descanso
			local clockBox = frame(av, Color3.fromRGB(13, 11, 10), 0)
			clockBox.AnchorPoint = Vector2.new(0.5, 0)
			clockBox.Position = UDim2.new(0.5, 0, 0, 14)
			clockBox.Size = UDim2.fromOffset(148, 50)
			local cs = Instance.new("UIStroke")
			cs.Color = Color3.fromRGB(43, 38, 34)
			cs.Thickness = 3
			cs.Parent = clockBox
			local ledFont = Font.new("rbxasset://fonts/families/Inconsolata.json", Enum.FontWeight.Bold)
			local function led(text: string, color: Color3, transparency: number): TextLabel
				local l = Instance.new("TextLabel")
				l.BackgroundTransparency = 1
				l.Size = UDim2.fromScale(1, 1)
				l.FontFace = ledFont
				l.TextSize = 38
				l.Text = text
				l.TextColor3 = color
				l.TextTransparency = transparency
				l.Parent = clockBox
				return l
			end
			led("88:88", Color3.fromRGB(255, 40, 30), 0.82) -- segmentos apagados
			local ledGlow = led("", Color3.fromRGB(255, 40, 30), 0.6)
			ledGlow.TextStrokeColor3 = Color3.fromRGB(255, 40, 30)
			ledGlow.TextStrokeTransparency = 0.5
			local ledText = led("", Color3.fromRGB(255, 42, 30), 0)
			local rest = label(av, "休憩", 11)
			rest.AnchorPoint = Vector2.new(0.5, 0)
			rest.Position = UDim2.new(0.5, 0, 0, 70)
			rest.TextColor3 = Color3.fromRGB(230, 220, 200)
			rest.TextTransparency = 0.45
			rest.TextStrokeTransparency = 1
			-- barras de cine de la cinemática
			local barTop = frame(av, BLACK, 0)
			local barBottom = frame(av, BLACK, 0)
			local introDark = frame(av, BLACK, 1)
			introDark.Size = UDim2.fromScale(1, 1)
			local skip = label(av, "Space  スキップ", 14)
			skip.AnchorPoint = Vector2.new(1, 0.5)
			skip.TextColor3 = Color3.fromRGB(230, 220, 200)
			skip.TextTransparency = 0.45
			skip.TextStrokeTransparency = 1
			tapKey(skip, function()
				return Enum.KeyCode.Space
			end)
			-- fundido a negro al pasar de una habitación a la otra
			local fadeBlack = frame(av, BLACK, 1)
			fadeBlack.Size = UDim2.fromScale(1, 1)
			fadeBlack.ZIndex = 5
			-- mirar un objeto de cerca: el objeto en 3D girando despacio y su texto
			local insp = frame(av, Color3.fromRGB(4, 3, 2), 0.14)
			insp.Size = UDim2.fromScale(1, 1)
			insp.ZIndex = 6
			insp.Visible = false
			local vpf = Instance.new("ViewportFrame")
			vpf.BackgroundTransparency = 1
			vpf.AnchorPoint = Vector2.new(0.5, 0.5)
			vpf.Ambient = Color3.fromRGB(150, 140, 125)
			vpf.LightColor = Color3.fromRGB(255, 235, 210)
			vpf.LightDirection = Vector3.new(-0.3, -1, -0.5)
			vpf.ZIndex = 7
			vpf.Parent = insp
			local vcam = Instance.new("Camera")
			vcam.FieldOfView = 30
			vcam.Parent = vpf
			vpf.CurrentCamera = vcam
			local inspText = label(insp, "", 19)
			inspText.AutomaticSize = Enum.AutomaticSize.Y
			inspText.TextWrapped = true
			inspText.TextXAlignment = Enum.TextXAlignment.Left
			inspText.LineHeight = 1.6
			inspText.TextColor3 = Color3.fromRGB(233, 223, 204)
			inspText.AnchorPoint = Vector2.new(0, 0.5)
			inspText.ZIndex = 7
			local inspClose = label(insp, "E  閉じる", 14)
			inspClose.TextColor3 = Color3.fromRGB(233, 223, 204)
			inspClose.TextTransparency = 0.45
			inspClose.ZIndex = 7
			local inspShown = nil -- el objeto que está ahora en el ViewportFrame
			local inspCenter, inspRadius = Vector3.zero, 1

			-- ── Música tranquila: un acorde cada 4 segundos ──
			local function updateMusic()
				if not music or now() < music.nextChord then
					return
				end
				local list = TIENDA.ACORDES
				playSound(list[(music.index % #list) + 1], TIENDA.ACORDE_VOLUME * music.fade, 1)
				music.index += 1
				music.nextChord = now() + 4
				music.fade = 1
			end

			local function lookingAt(tx: number, ty: number, maxDist: number, maxAngle: number): boolean
				local dx, dy = tx - state.x, ty - state.y
				if math.sqrt(dx * dx + dy * dy) > maxDist then
					return false
				end
				local diff = math.atan2(dy, dx) - state.angle
				diff = math.atan2(math.sin(diff), math.cos(diff))
				return math.abs(diff) < maxAngle
			end

			local function busy(): boolean
				return transition ~= nil or intro ~= nil or dialogue ~= nil or roomFade ~= nil or inspecting ~= nil
			end

			local function exitInView(): boolean
				return not busy() and roomName == "tienda" and lookingAt(TIENDA.EXIT.x, TIENDA.EXIT.y, 1.4, 0.6)
			end

			local function vendorInView(): boolean
				return not busy() and roomName == "tienda" and lookingAt(TIENDA.VENDOR.x, TIENDA.VENDOR.y, 1.9, 0.5)
			end

			local function staffDoorInView(): boolean
				if busy() then
					return false
				end
				local d = if roomName == "tienda" then TIENDA.STAFF_DOOR else BACK.DOOR
				return lookingAt(d.x, d.y, 1.4, 0.6)
			end

			-- el objeto de la trastienda que estás mirando (se mira de cerca con E)
			local function propInView(): number?
				if busy() or roomName ~= "trastienda" then
					return nil
				end
				local best, bestDist = nil, math.huge
				for i, pr in props do
					local dist = math.sqrt((pr.obj.x - state.x) ^ 2 + (pr.obj.y - state.y) ^ 2)
					if dist <= 1.6 and dist < bestDist and lookingAt(pr.obj.x, pr.obj.y, 1.6, 0.45) then
						best, bestDist = i, dist
					end
				end
				return best
			end

			local function displayInView()
				if busy() or roomName ~= "tienda" then
					return nil
				end
				local best, bestDist = nil, math.huge
				for _, d in displays do
					local dist = math.sqrt((d.obj.x - state.x) ^ 2 + (d.obj.y - state.y) ^ 2)
					if not d.hidden and dist <= 1.5 and dist < bestDist and lookingAt(d.obj.x, d.obj.y, 1.5, 0.5) then
						best, bestDist = d, dist
					end
				end
				return best
			end

			local function blocked(x: number, y: number): boolean
				local r = TIENDA.PLAYER_RADIUS
				for _, c in { { -r, -r }, { r, -r }, { -r, r }, { r, r } } do
					if tileAt(math.floor(x + c[1]), math.floor(y + c[2])) ~= "." then
						return true
					end
				end
				for _, b in ROOMS[roomName].blockers do
					if x > b[1] - r and x < b[3] + r and y > b[2] - r and y < b[4] + r then
						return true
					end
				end
				return false
			end

			local function silenceDanger()
				stopBobAudio()
				bob = nil
				destroyEntityAudio()
				entity = nil
				stopWatcherAudio()
				watcher = nil
				stopRunnerAudio()
				runner = nil
				stopKidAudio()
				kid = nil
				stopHallucination()
				stopAsaltador()
				removeCorrMannequin()
				stopSign()
				signFreeze = nil
				state.hide = nil
			end

			local api = {}

			function api.enter()
				silenceDanger()
				if not folder then
					build()
				end
				for _, d in displays do
					if d.owned ~= has(d.obj.type) then
						rebuildDisplay(d)
					end
				end
				local rest = shopVisit ~= nil and shopVisit.kind == "descanso"
				showBoosts(rest)
				ofertas.pause()
				setRoom("tienda")
				roomFade = nil
				inspecting = nil
				folder.Parent = workspace
				world.Parent = nil -- el pasillo no se ve desde acá
				itemsFolder.Parent = nil
				gameMode = "tienda"
				dialogue = nil
				state.x = TIENDA.START.x
				state.y = TIENDA.START.y
				state.angle = TIENDA.START.angle
				state.lookOffset = 0
				state.lookTarget = 0
				state.move = nil
				state.bob = 0
				table.clear(heldLookKeys)
				mapVisible = false
				timeLeft = TIENDA.REST_SECONDS
				music = { nextChord = now() + 0.5, index = 0, fade = 0.5 }
				if rest then
					-- ya la conocés: sin la cinemática de entrada
					intro = nil
					toast = { text = L("また来ましたね :)"), untilTime = now() + 3 }
				else
					intro = { shot = 1, shotT = 0, chimed = false, greeted = false }
					toast = nil
				end
				vendor.pose = "apoyado"
			end

			function api.leave()
				music = nil
				setRoom("tienda")
				roomFade = nil
				inspecting = nil
				if vendorRig then
					vendorRig.model.Parent = nil
				end
				intro = nil
				dialogue = nil
				gameMode = "pasillo"
				if folder then
					folder.Parent = nil
				end
				world.Parent = workspace
				itemsFolder.Parent = workspace
				-- la puerta queda cerrada detrás y el pasillo sigue
				local col = if shopVisit then shopVisit.col else Config.DOOR_COL
				if col == Config.DOOR_COL then
					Corridor.doorPassed = true
				else
					Corridor.restPassed[col] = true
				end
				shopVisit = nil
				for cx, model in columns do
					model:Destroy()
					columns[cx] = nil
				end
				state.x = col + 1.5
				-- los boosts que agarraste arrancan ahora (x5, después x4, después x3)
				local gifts = {}
				for i = #inventory, 1, -1 do
					local def = Config.ITEMS[inventory[i]]
					if def and def.boost then
						table.insert(gifts, def.boost)
						table.remove(inventory, i)
					end
				end
				ofertas.resume(gifts)
				state.y = CY + 0.5
				state.angle = 0
				state.lookOffset = 0
				state.lookTarget = 0
				state.move = nil
				state.bob = 0
				table.clear(heldLookKeys)
				updateWorld()
				updateItemSpawns()
				-- que las amenazas tarden un poco en volver
				local t = now()
				nextEntityAt = math.max(nextEntityAt, t + 12)
				nextWatcherAt = math.max(nextWatcherAt, t + 20)
				nextBobAt = math.max(nextBobAt, t + 20)
				nextRunnerAt = math.max(nextRunnerAt, t + 40)
			end

			-- salir antes de que termine el descanso
			local function leaveEarly(): boolean
				if not exitInView() then
					return false
				end
				transition = { kind = "salir", phase = "blanco", t = 0 }
				playSfx("entidadCrujido", nil, 1.2)
				playSound(PUERTA.SOUNDS.Luz, 1, 1)
				return true
			end

			local function startVendorTalk()
				local TALK = Config.MANIQUI_TALK
				local node = "saludo"
				if has("llaveStaff") or usedStaffKey then
					if sawBackRoom and not seenVisto then
						node = "visto"
						seenVisto = true
					else
						local list = Config.VENDOR_SMALLTALK
						TALK.charla = { lines = { list[math.random(1, #list)] } }
						node = "charla"
					end
				elseif talkedOnce then
					node = "saludoOtra"
				end
				talkedOnce = true
				vendor.pose = "apoyado"
				startTalk(node)
			end

			-- la puerta "SOLO PERSONAL" (con la llave del personal) y volver
			local function useStaffDoor(): boolean
				if not staffDoorInView() then
					return false
				end
				if roomName == "trastienda" then
					roomFade = { t = 0, to = "tienda" }
					playSfx("entidadCrujido", nil, 1)
					return true
				end
				local k = table.find(inventory, "llaveStaff")
				if not k and not usedStaffKey then
					toast = { text = "鍵がかかっている。", untilTime = now() + 2 }
					playSound(PUERTA.SOUNDS.Cerradura, 0.8, 0.45) -- picaporte trabado
					return true
				end
				if k then
					table.remove(inventory, k)
					usedStaffKey = true
					toast = { text = "従業員の鍵を使った", untilTime = now() + 2 }
					playSound(PUERTA.SOUNDS.Cerradura, 1, 1)
				end
				roomFade = { t = 0, to = "trastienda" }
				playSfx("entidadCrujido", nil, 1.3)
				return true
			end

			local function updateRoomFade(dt: number)
				local f = roomFade
				if not f then
					return
				end
				local before = f.t
				f.t += dt
				if before < 0.6 and f.t >= 0.6 then
					-- a oscuras: cambiar de habitación
					setRoom(f.to)
					if f.to == "trastienda" then
						state.x = BACK.START.x
						state.y = BACK.START.y
						state.angle = BACK.START.angle
						sawBackRoom = true
					else
						state.x = TIENDA.STAFF_DOOR.x
						state.y = TIENDA.STAFF_DOOR.y + 0.7
						state.angle = math.pi / 2
					end
					state.bob = 0
				end
				if f.t >= 1.2 then
					roomFade = nil
				end
			end

			-- E (y Space / Escape para cerrar lo que se mira de cerca)
			function api.key(key: Enum.KeyCode)
				if transition then
					return
				end
				if intro then
					if key == Enum.KeyCode.Space then
						api.skipIntro()
					end
					return
				end
				if inspecting then
					if key == Enum.KeyCode.E or key == Enum.KeyCode.Space or key == Enum.KeyCode.Escape then
						inspecting = nil
					end
					return
				end
				if roomFade or dialogue or key ~= Enum.KeyCode.E then
					return
				end
				api.interact()
			end

			-- E en la tienda
			function api.interact()
				if busy() then
					return
				end
				if vendorInView() then
					startVendorTalk()
					return
				end
				if useStaffDoor() then
					return
				end
				local pi = propInView()
				if pi then
					inspecting = pi
					playSfx("mapaLevantar", nil, 0.6)
					return
				end
				if leaveEarly() then
					return
				end
				local d = displayInView()
				if not d then
					return
				end
				local def = Config.ITEMS[d.obj.type]
				if has(d.obj.type) then
					toast = { text = L("%sはもう持っている", L(def.name)), untilTime = now() + 2 }
					return
				end
				table.insert(inventory, d.obj.type)
				-- si ese objeto estaba esperando en el pasillo, deja de aparecer
				for _, it in items do
					if it.type == d.obj.type then
						it.picked = true
					end
				end
				playPickupSound(d.obj.type)
				local hint = if def.hint then L("（%s）", L(def.hint)) else ""
				toast = { text = L("%sを手に入れた", L(def.name)) .. hint, untilTime = now() + 3 }
				rebuildDisplay(d)
			end

			function api.skipIntro()
				if intro then
					intro = nil
					state.x = TIENDA.START.x
					state.y = TIENDA.START.y
					state.angle = TIENDA.START.angle
					state.bob = 0
					toast = nil
				end
			end

			local function smooth(k: number): number
				return k * k * (3 - 2 * k)
			end

			local function applyIntroCamera()
				local s = TIENDA.INTRO[intro.shot]
				local k = smooth(math.min(1, intro.shotT / s.dur))
				if s.orbit then
					local o = s.orbit
					local a = o.a0 + (o.a1 - o.a0) * k
					state.x = o.x + math.cos(a) * o.r
					state.y = o.y + math.sin(a) * o.r
					state.angle = math.atan2(o.y - state.y, o.x - state.x)
				else
					state.x = s.from[1] + (s.to[1] - s.from[1]) * k
					state.y = s.from[2] + (s.to[2] - s.from[2]) * k
					state.angle = if s.look
						then math.atan2(s.look[2] - state.y, s.look[1] - state.x)
						else s.from[3] + (s.to[3] - s.from[3]) * k
				end
				state.bob = 0
			end

			local function updateIntro(dt: number)
				intro.shotT += dt
				local last = intro.shot == #TIENDA.INTRO
				if last and not intro.chimed and intro.shotT > 0.3 then
					intro.chimed = true
					playSound(Config.MANIQUI.SOUNDS.Campana, 1, 1)
				end
				if last and not intro.greeted and intro.shotT > 1.1 then
					intro.greeted = true
					toast = { text = "いらっしゃいませ :)", untilTime = now() + 2.8 }
				end
				if intro.shotT >= TIENDA.INTRO[intro.shot].dur then
					if last then
						api.skipIntro()
						return
					end
					intro.shot += 1
					intro.shotT = 0
				end
				applyIntroCamera()
			end

			-- el vendedor te sigue con la cabeza; y cuando no lo mirás, cambia de pose
			local function vendorOnScreen(): boolean
				local p = O + Vector3.new(TIENDA.VENDOR.x * C, 2.4, TIENDA.VENDOR.y * C)
				local sp = camera:WorldToViewportPoint(p)
				local vp = camera.ViewportSize
				return sp.Z > 2 and sp.X > -vp.X * 0.1 and sp.X < vp.X * 1.1
			end

			local function updateVendor(dt: number)
				local vs = vendor
				vs.wave = 0
				local target = math.clamp(math.atan2(-(state.y - TIENDA.VENDOR.y), state.x - TIENDA.VENDOR.x), -1.35, 1.35)
				if roomName == "tienda" then
					vs.yaw += (target - vs.yaw) * math.min(1, dt * 1.6)
				end
				local tilt = if vs.pose == "ladeado" then 0.44 else 0
				if dialogue then
					tilt = dialogue.tilt
					if dialogue.tilt ~= vs.lastJerk then
						vs.lastJerk = dialogue.tilt
						vs.tilt = dialogue.tilt -- la cabeza se ladea de golpe
					end
				end
				if intro and intro.shot == #TIENDA.INTRO then
					local raise = math.clamp((intro.shotT - 0.6) / 0.5, 0, 1)
					vs.wave = raise
					tilt = raise * 0.18
				end
				vs.tilt += (tilt - vs.tilt) * math.min(1, dt * 6)
				if intro or dialogue then
					vs.unseen = 0
					return
				end
				if roomName == "tienda" and vendorOnScreen() then
					vs.unseen = 0
				else
					vs.unseen += dt
					if vs.unseen > 2.5 then
						vs.unseen = -4 - math.random() * 6 -- no cambia todo el tiempo
						if math.random() < 0.7 then
							local options = {}
							for _, p in POSES do
								if p ~= vs.pose then
									table.insert(options, p)
								end
							end
							vs.pose = options[math.random(1, #options)]
							vs.yaw = target -- cuando volvés a mirar, ya te está mirando
							if roomName == "tienda" then
								local dist = math.sqrt((state.x - TIENDA.VENDOR.x) ^ 2 + (state.y - TIENDA.VENDOR.y) ^ 2)
								creak(math.max(0.15, 1 - dist / 9))
							end
						end
					end
				end
			end

			function api.update(dt: number)
				-- tubos fluorescentes: a veces titilan
				local t = now()
				if t < light.flickerUntil then
					light.level = if math.random() < 0.5 then 0.55 + math.random() * 0.2 else 1
				else
					light.level = 1
					if math.random() < 1 - (1 - 0.004) ^ (dt * 60) then
						light.flickerUntil = t + (80 + math.random() * 300) / 1000
					end
				end
				-- Modo de prueba: workspace:SetAttribute("PruebaTiendaPos", Vector3.new(x, y, ángulo))
				local pos = workspace:GetAttribute("PruebaTiendaPos")
				if typeof(pos) == "Vector3" then
					workspace:SetAttribute("PruebaTiendaPos", nil)
					intro = nil
					state.x, state.y, state.angle = pos.X, pos.Y, pos.Z
				end
				updateMusic()
				updateVendor(dt)
				if intro then
					updateIntro(dt)
					return -- durante la cinemática no te movés ni corre el reloj
				end
				if not transition then
					timeLeft -= dt
					if timeLeft <= 0 then
						timeLeft = 0
						transition = { kind = "salir", phase = "blanco", t = 0 }
						playSound(PUERTA.SOUNDS.Luz, 1, 1)
					end
				end
				if transition then
					return
				end
				updateRoomFade(dt)
				if roomFade or inspecting then
					return
				end
				if dialogue then
					-- la cámara gira hacia el maniquí
					local target = math.atan2(TIENDA.VENDOR.y - state.y, TIENDA.VENDOR.x - state.x)
					local diff = target - state.angle
					diff = math.atan2(math.sin(diff), math.cos(diff))
					state.angle += diff * math.min(1, dt * 4)
					return
				end
				local turn = 0
				if keyDown(Enum.KeyCode.A) then
					turn -= 1
				end
				if keyDown(Enum.KeyCode.D) then
					turn += 1
				end
				state.angle += turn * TIENDA.TURN_SPEED * dt
				local move = 0
				if keyDown(Enum.KeyCode.W) then
					move += 1
				end
				if keyDown(Enum.KeyCode.S) then
					move -= 1
				end
				if move ~= 0 then
					local dx = math.cos(state.angle) * TIENDA.MOVE_SPEED * move * dt
					local dy = math.sin(state.angle) * TIENDA.MOVE_SPEED * move * dt
					-- deslizar contra las paredes: cada eje por separado
					if not blocked(state.x + dx, state.y) then
						state.x += dx
					end
					if not blocked(state.x, state.y + dy) then
						state.y += dy
					end
					walkTime += dt
					state.bob = math.sin(walkTime * 9) * Config.BOB_HEIGHT * 0.5
					stepTimer -= dt
					if stepTimer <= 0 then
						playFootstep()
						stepTimer = 0.42
					end
				else
					state.bob *= 0.85
					stepTimer = 0
				end
			end

			function api.camera()
				camera.CameraType = Enum.CameraType.Scriptable
				camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
				local pos = O + Vector3.new(state.x * C, Config.EYE_HEIGHT + state.bob, state.y * C)
				local yaw = state.angle
				camera.CFrame = CFrame.lookAt(pos, pos + Vector3.new(math.cos(yaw), 0, math.sin(yaw)))
			end

			function api.visual()
				local inShop = gameMode == "tienda"
				tint.Enabled = inShop
				ag.Enabled = inShop
				if not inShop then
					return
				end
				Lighting.FogEnd = 100000
				av.Position = view.Position
				av.Size = view.Size
				if roomName == "trastienda" then
					-- oscura, un solo foco amarillento que titila
					tint.TintColor = Color3.fromRGB(200, 160, 120)
					local flick = if math.random() < 0.05 then 0.25 else 0
					dim.BackgroundTransparency = 1 - (0.32 + flick)
					vig.ImageTransparency = 0.15
				else
					tint.TintColor = Color3.fromRGB(232, 238, 214)
					dim.BackgroundTransparency = 1 - (1 - light.level) * 0.7
					vig.ImageTransparency = 0.55
				end
				-- fundido entre habitaciones
				local fade = 0
				if roomFade then
					local t = roomFade.t
					fade = math.clamp(if t < 0.6 then t / 0.6 else 1 - (t - 0.6) / 0.6, 0, 1)
				end
				fadeBlack.BackgroundTransparency = 1 - fade
				-- mirar de cerca
				insp.Visible = inspecting ~= nil
				if inspecting then
					local pr = props[inspecting]
					if inspShown ~= inspecting then
						inspShown = inspecting
						for _, c in vpf:GetChildren() do
							if c:IsA("Model") then
								c:Destroy()
							end
						end
						local clone = pr.model:Clone()
						clone.Parent = vpf
						local cf, size = clone:GetBoundingBox()
						inspCenter = cf.Position
						inspRadius = size.Magnitude / 2
						local shown = {}
						for i, line in BACK.PROPS[inspecting] do
							shown[i] = L(line)
						end
						inspText.Text = table.concat(shown, string.char(10))
					end
					local side = math.min(viewW * 0.42, viewH * 0.7)
					vpf.Size = UDim2.fromOffset(side, side)
					vpf.Position = UDim2.fromOffset(viewW * 0.25, viewH * 0.5)
					-- de frente, un poco desde arriba, girando despacio a un lado y al otro
					local a = (pr.obj.turn or 0) * math.pi / 2
					local front = Vector3.new(-math.round(math.sin(a)), 0, math.round(math.cos(a)))
					local swing = math.sin(now() / 1.4) * 0.75
					local dir = (CFrame.Angles(0, swing, 0):VectorToWorldSpace(front) + Vector3.new(0, 0.36, 0)).Unit
					local dist = inspRadius / math.tan(math.rad(vcam.FieldOfView / 2)) * 1.05
					vcam.CFrame = CFrame.lookAt(inspCenter + dir * dist, inspCenter)
					inspText.Position = UDim2.fromOffset(viewW * 0.48, viewH * 0.5)
					inspText.Size = UDim2.fromOffset(viewW * 0.47, 0)
					inspClose.Position = UDim2.new(0, viewW * 0.48, 0.5, inspText.AbsoluteSize.Y / 2 + 16)
				end
				-- el vendedor
				if vendorRig then
					local origin = O + Vector3.new(TIENDA.VENDOR.x * C, 0, TIENDA.VENDOR.y * C)
					-- adelante del modelo (+y) = +X del mundo
					local f = CFrame.fromMatrix(origin, Vector3.new(0, 0, 1), Vector3.yAxis, Vector3.new(-1, 0, 0))
					vendorRig.place(vendor, f, H)
				end
				-- artículos arriba de los cajones (miran a la cámara)
				local camPos = camera.CFrame.Position
				for _, d in displays do
					local p = d.sprite.Position
					d.sprite.CFrame = CFrame.lookAt(p, Vector3.new(camPos.X, p.Y, camPos.Z))
					local gone = has(d.obj.type) or d.hidden
					if d.decal then
						d.decal.Transparency = if gone then 1 else 0
					else
						d.gui.Enabled = not gone
					end
				end
				-- reloj
				local m = math.floor(timeLeft / 60)
				local sec = math.floor(timeLeft % 60)
				local colon = if math.floor(now() / 0.5) % 2 == 0 then ":" else " "
				local text = string.format("%02d%s%02d", m, colon, sec)
				ledText.Text = text
				ledGlow.Text = text
				ledText.TextColor3 = if timeLeft <= 15 and math.floor(now() / 0.25) % 2 == 0
					then Color3.fromRGB(255, 122, 106)
					else Color3.fromRGB(255, 42, 30)
				clockBox.Visible = intro == nil
				rest.Visible = intro == nil
				-- cinemática: barras, fundidos entre tomas y aviso para saltear
				local bar = if intro then viewH * 0.11 else 0
				barTop.Size = UDim2.new(1, 0, 0, bar)
				barBottom.Position = UDim2.new(0, 0, 1, -bar)
				barBottom.Size = UDim2.new(1, 0, 0, bar)
				skip.Visible = intro ~= nil
				if intro then
					skip.Text = if Tactil.on() then "►  " .. string.gsub(L("Space  スキップ"), "^Space%s+", "") else L("Space  スキップ")
				end
				skip.Position = UDim2.new(1, -24, 1, -bar / 2)
				local dark = 0
				if intro then
					local s = TIENDA.INTRO[intro.shot]
					local fadeIn = if intro.shot == 1 then 1 else math.min(1, intro.shotT / TIENDA.INTRO_CUT)
					local fadeOut = math.min(1, (s.dur - intro.shotT) / TIENDA.INTRO_CUT)
					dark = 1 - math.min(fadeIn, fadeOut)
				end
				introDark.BackgroundTransparency = 1 - dark
			end

			-- avisos de acción
			function api.prompts()
				if exitInView() then
					queuePrompt("E", "店を出る")
					return
				end
				if vendorInView() then
					queuePrompt("E", "話す")
				end
				if staffDoorInView() then
					if roomName == "trastienda" then
						queuePrompt("E", "店に戻る")
					elseif has("llaveStaff") or usedStaffKey then
						queuePrompt("E", "従業員の鍵で 開ける")
					else
						queuePrompt("E", "関係者以外立入禁止")
					end
				end
				if propInView() then
					queuePrompt("E", "調べる")
				end
				local d = displayInView()
				if d then
					local def = Config.ITEMS[d.obj.type]
					if has(d.obj.type) then
						queuePrompt(nil, L("%sはもう持っている", L(def.name)))
					else
						queuePrompt("E", L("%sを取る", L(def.name)))
					end
				end
			end

			function api.inIntro(): boolean
				return intro ~= nil
			end

			function api.reset()
				music = nil
				setRoom("tienda")
				roomFade = nil
				inspecting = nil
				usedStaffKey = false
				sawBackRoom = false
				seenVisto = false
				if vendorRig then
					vendorRig.model.Parent = nil
				end
				intro = nil
				talkedOnce = false
				if folder then
					folder.Parent = nil
				end
				world.Parent = workspace
				itemsFolder.Parent = workspace
				gameMode = "pasillo"
			end

			return api
		end)()

		updateDoorOverlay = updateOverlay
		function shop.resetDoor()
			doorAnim = 0
			doorWait = 0
			stopDoomSound()
			doorDoom = nil
			transition = nil
			keyState.used = false
		end
	end -- puerta y tienda

	-- ─────────────────────────────────────────────────────────────
	-- PAREDES ESPECIALES Y EVENTOS
	--  - Ojos animados en bloques de pared (desde el paso 300, cada vez más).
	--  - Huecos con el círculo de ojos (desde el paso 250): zumbido y parpadeos.
	--  - Pared "help" (desde el paso 1100): una silueta golpea un vidrio empañado;
	--    rarísimo: el vidrio se raja golpe a golpe y estalla.
	--  - Pared del gatito bebé (casi nunca): maúlla sin parar.
	--  - Temblor (paso 1600 seguro, después de vez en cuando).
	--  - Tensión final (pasos 950 a 1000): frases en las paredes, mensajes que
	--    destellan, zumbido, latidos y susurros.
	--  - Aviso cuando hay 4 entidades o más a la vez.
	--  - Batería de la linterna (después de los 1000 pasos).
	--  - Sonido ambiente (todo el juego).
	-- Todo dibujado o sintetizado por código; nada con sangre.
	-- ─────────────────────────────────────────────────────────────
	local events = (function()
		local api = {}
		local H = Config.WALL_HEIGHT
		local OJ, CI, HE, GA = Config.OJOS, Config.CIRCULO, Config.HELP, Config.GATITO
		local TE, TN, AV, BA = Config.TEMBLOR, Config.TENSION, Config.AVISO, Config.BATERIA
		local hash = Corridor.hash
		local stepCol = Corridor.stepToColumn

		local function stepOfColumn(cx: number): number
			return if cx <= Config.DOOR_COL then cx - 1.5 else cx - 3.5
		end

		local function tile(cx: number, cy: number): string
			return Corridor.tileAt(cx, cy)
		end

		-- ── ¿Qué hay en cada bloque de pared? ──
		local helpStartCol = stepCol(HE.START_STEP)
		local helpFixed = nil
		local function helpGuaranteed()
			if helpFixed then
				return helpFixed
			end
			for cx = helpStartCol + 2, helpStartCol + 11 do
				for _, row in { CY - 1, CY + 1 } do
					if tile(cx, row) == "#" then
						helpFixed = { x = cx, y = row }
						return helpFixed
					end
				end
			end
			return nil
		end

		local circleStartCol = stepCol(CI.START_STEP)
		local function isCircleNiche(cx: number, row: number): boolean
			if cx < circleStartCol or tile(cx, row) == "#" then
				return false
			end
			return hash(cx * 31 + row * 7, 93) < CI.CHANCE
		end

		local function isCircleWall(cx: number, cy: number): boolean
			for _, row in { CY - 1, CY + 1 } do
				local back = row + (if row < CY then -1 else 1)
				if cy == back and isCircleNiche(cx, row) then
					return true
				end
				if cy == row and (isCircleNiche(cx - 1, row) or isCircleNiche(cx + 1, row)) then
					return true
				end
			end
			return false
		end

		local function isHelpWall(cx: number, cy: number): boolean
			if cx < helpStartCol then
				return false
			end
			local g = helpGuaranteed()
			if g and g.x == cx and g.y == cy then
				return true
			end
			return hash(cx * 17 + cy * 29, 51) < HE.CHANCE
		end

		local function isCatWall(cx: number, cy: number): boolean
			return hash(cx * 19 + cy * 23, 77) < GA.CHANCE
		end

		local function eyesChance(cx: number): number
			local step = stepOfColumn(cx)
			if step < OJ.START_STEP then
				return 0
			end
			local p = math.min(1, (step - OJ.START_STEP) / OJ.CHANCE_RAMP)
			return OJ.CHANCE_START + (OJ.CHANCE_MAX - OJ.CHANCE_START) * p
		end

		local function wallKind(cx: number, cy: number): string?
			if isHelpWall(cx, cy) then
				return "help"
			elseif isCircleWall(cx, cy) then
				return "circulo"
			elseif isCatWall(cx, cy) then
				return "gatito"
			elseif hash(cx * 13 + cy * 5, 7) < eyesChance(cx) then
				return "ojos"
			end
			return nil
		end

		-- ── Paredes animadas: una SurfaceGui por cara que da al pasillo ──
		local FACES = {
			{ Enum.NormalId.Back, 0, 1 },
			{ Enum.NormalId.Front, 0, -1 },
			{ Enum.NormalId.Right, 1, 0 },
			{ Enum.NormalId.Left, -1, 0 },
		}
		local animated = {} -- [part] = { kind, cx, cy, labels = { { img, cracks, dark } } }
		local helpBreak = nil -- { x, y, phase, t, knocks, clock, frame, breathed }

		local function faceGui(part: Part, face: Enum.NormalId, image: string)
			local g = Instance.new("SurfaceGui")
			g.Face = face
			g.LightInfluence = 1
			g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
			g.CanvasSize = Vector2.new(500, 200)
			g.Parent = part
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.BorderSizePixel = 0
			img.Size = UDim2.fromScale(1, 1)
			img.Image = image
			img.Parent = g
			return g, img
		end

		wallHooks.decorate = function(part: Part, cx: number, cy: number): boolean
			local kind = wallKind(cx, cy)
			if not kind then
				return false
			end
			local entry = { kind = kind, cx = cx, cy = cy, labels = {} }
			for _, f in FACES do
				if tile(cx + f[2], cy + f[3]) == "." then
					if kind == "gatito" then
						local d = Instance.new("Decal")
						d.Texture = GA.IMAGE
						d.Face = f[1]
						d.Parent = part
					else
						local image = if kind == "ojos" then OJ.IMAGE elseif kind == "circulo" then CI.IMAGES[1] else HE.IMAGE
						local g, img = faceGui(part, f[1], image)
						local l = { img = img }
						if kind == "help" then
							local cracks = Instance.new("ImageLabel")
							cracks.BackgroundTransparency = 1
							cracks.Size = UDim2.fromScale(1, 1)
							cracks.Image = HE.GRIETAS
							cracks.ImageRectSize = Vector2.new(HE.SHEET.w, HE.SHEET.h)
							cracks.Visible = false
							cracks.ZIndex = 2
							cracks.Parent = g
							local dark = Instance.new("Frame")
							dark.BackgroundColor3 = Color3.new(0, 0, 0)
							dark.BackgroundTransparency = 1
							dark.BorderSizePixel = 0
							dark.Size = UDim2.fromScale(1, 1)
							dark.ZIndex = 3
							dark.Parent = g
							l.cracks = cracks
							l.dark = dark
						end
						table.insert(entry.labels, l)
					end
				end
			end
			if kind ~= "gatito" then
				animated[part] = entry
			end
			return true
		end

		local lastFrames = {}
		local function updateAnimatedWalls()
			local t = now()
			local fo = math.floor(t * 1000 / OJ.SHEET.frameMs) % OJ.SHEET.frames
			local fc = math.floor(t * 1000 / CI.FRAME_MS) % CI.FRAMES
			local fh = math.floor(t * 1000 / HE.SHEET.frameMs) % HE.SHEET.frames
			local changed = fo ~= lastFrames.o or fc ~= lastFrames.c or fh ~= lastFrames.h
			lastFrames.o, lastFrames.c, lastFrames.h = fo, fc, fh
			for part, e in animated do
				if not part.Parent then
					animated[part] = nil
					continue
				end
				local isBreak = helpBreak ~= nil and e.kind == "help" and helpBreak.x == e.cx and helpBreak.y == e.cy
				if not changed and not isBreak then
					continue
				end
				for _, l in e.labels do
					if e.kind == "ojos" then
						l.img.ImageRectSize = Vector2.new(OJ.SHEET.w, OJ.SHEET.h)
						l.img.ImageRectOffset = Vector2.new((fo % OJ.SHEET.columns) * OJ.SHEET.w, math.floor(fo / OJ.SHEET.columns) * OJ.SHEET.h)
					elseif e.kind == "circulo" then
						local k = fc % 16
						l.img.Image = CI.IMAGES[if fc < 16 then 1 else 2]
						l.img.ImageRectSize = Vector2.new(256, 256)
						l.img.ImageRectOffset = Vector2.new((k % 4) * 256, math.floor(k / 4) * 256)
					elseif isBreak then
						local b = helpBreak
						if b.phase == "golpes" then
							l.img.Image = HE.IMAGE
							l.img.ImageRectSize = Vector2.new(HE.SHEET.w, HE.SHEET.h)
							l.img.ImageRectOffset = Vector2.new(math.max(0, b.frame) * HE.SHEET.w, 0)
							local stage = math.min(4, math.ceil(b.knocks / HE.BREAK_KNOCKS * 4))
							l.cracks.Visible = stage > 0
							l.cracks.ImageRectOffset = Vector2.new(math.max(0, stage - 1) * HE.SHEET.w, 0)
						else
							-- sin el vidrio: la figura quieta, cada vez más oscura
							l.img.Image = HE.ROTA
							l.img.ImageRectSize = Vector2.zero
							l.img.ImageRectOffset = Vector2.zero
							l.cracks.Visible = false
							l.dark.BackgroundTransparency = 1 - (0.15 + math.min(0.55, b.t * 0.05))
						end
					else
						l.img.ImageRectSize = Vector2.new(HE.SHEET.w, HE.SHEET.h)
						l.img.ImageRectOffset = Vector2.new(fh * HE.SHEET.w, 0)
					end
				end
			end
			return fh
		end

		-- ── Sonidos que salen de un lugar ──
		local helpPoint = soundPoint("GolpesHelp")
		local catPoint = soundPoint("Gatito")
		local rightEar = soundPoint("OidoDerecho")

		local function cellWorld(x: number, y: number): Vector3
			return Vector3.new(x * C, H / 2, y * C)
		end

		local function nearestWall(test, range: number)
			local px = math.floor(state.x)
			local best, bestD = nil, math.huge
			for cx = px - range, px + range do
				for cy = 0, Config.MAP_H - 1 do
					if tile(cx, cy) == "#" and test(cx, cy) then
						local d = math.sqrt((cx + 0.5 - state.x) ^ 2 + (cy + 0.5 - state.y) ^ 2)
						if d < bestD then
							best, bestD = { x = cx, y = cy }, d
						end
					end
				end
			end
			return best, bestD
		end

		-- ── El círculo de ojos: zumbido disonante y parpadeos húmedos ──
		local circleLoop = Instance.new("Sound")
		circleLoop.SoundId = CI.SOUNDS.Zumbido
		circleLoop.Looped = true
		circleLoop.Volume = 0
		circleLoop.Parent = camera
		local circle = { level = 0, nextBlink = 0 }

		local function updateCircleAudio(dt: number, active: boolean)
			local target = 0
			if active then
				local px = math.floor(state.x)
				local best = math.huge
				for cx = px - CI.HEAR, px + CI.HEAR do
					for _, row in { CY - 1, CY + 1 } do
						if isCircleNiche(cx, row) then
							best = math.min(best, math.abs(cx + 0.5 - state.x))
						end
					end
				end
				if best < CI.HEAR then
					target = (1 - best / CI.HEAR) ^ 1.5 * 0.8
					if state.lookTarget ~= 0 and best < 1.5 then
						target = math.min(1, target * 1.6) -- mirándolos de frente
					end
				end
			end
			circle.level = approach(circle.level, target, 0.35, dt)
			circleLoop.Volume = circle.level / CI.SOUNDS.ZUMBIDO_K
			if circle.level > 0.002 and not circleLoop.IsPlaying then
				circleLoop:Play()
			elseif circle.level <= 0.002 and circleLoop.IsPlaying then
				circleLoop:Stop()
			end
			local t = now()
			if target > 0.05 and t >= circle.nextBlink then
				local burst = math.random(1, 4)
				local at = 0.02
				for _ = 1, burst do
					local list = CI.SOUNDS.Parpadeos
					local id = list[math.random(1, #list)]
					local vol = circle.level / CI.SOUNDS.PARPADEO_K * (0.8 + math.random() * 0.4)
					task.delay(at, function()
						playSound(id, vol, 1)
					end)
					at += 0.05 + math.random() * 0.07
				end
				circle.nextBlink = t + 0.25 + math.random() * (1.6 - target)
			end
		end

		-- ── Pared "help": golpes al ritmo del puño, y (rarísimo) el vidrio que estalla ──
		local lastHelpFrame = -1
		local helpRolled = {}
		local helpCheckAt = 0
		local shards = {}
		local shardFolder = Instance.new("Folder")
		shardFolder.Name = "Vidrios"
		shardFolder.Parent = workspace

		local function knock(volume: number, pos: Vector3)
			if volume <= 0.01 then
				return
			end
			helpPoint.Position = pos
			local list = HE.SOUNDS.Golpes
			pointOneShot(helpPoint, list[math.random(1, #list)], volume * (0.75 + math.random() * 0.4))
		end

		local function spawnShards(b)
			local dir = if b.y < CY then 1 else -1 -- hacia el pasillo
			local face = if b.y < CY then b.y + 1 else b.y
			for i = 1, 40 do
				local big = i <= 8
				local size = (if big then 0.07 + math.random() * 0.07 else 0.015 + math.random() * 0.04) * H
				local p = makePart(shardFolder, Vector3.new(size, size * 0.8, 0.03), Vector3.zero, Color3.fromRGB(205, 225, 235))
				p.Transparency = 0.45
				p.Material = Enum.Material.Glass
				local pos = Vector3.new((b.x + 0.05 + math.random() * 0.9) * C, (0.08 + math.random() * 0.85) * H, (face + dir * 0.01) * C)
				table.insert(shards, {
					part = p,
					pos = pos,
					vel = Vector3.new(
						(math.random() - 0.5) * (if big then 0.2 else 0.9) * C,
						if big then 0 else math.random() * 0.9 * H,
						dir * (if big then 0.05 + math.random() * 0.25 else 0.5 + math.random() * 1.8) * C
					),
					rot = Vector3.new(math.random() * 6, math.random() * 6, math.random() * 6),
					spin = (math.random() - 0.5) * (if big then 4 else 16),
					landed = false,
				})
			end
		end

		local function updateShards(dt: number)
			for i = #shards, 1, -1 do
				local s = shards[i]
				if not s.part.Parent then
					table.remove(shards, i)
					continue
				end
				if s.pos.X < (state.x - 40) * C then
					s.part:Destroy()
					table.remove(shards, i)
					continue
				end
				if not s.landed then
					s.vel -= Vector3.new(0, 5.5 * H * dt, 0)
					local p = s.pos + s.vel * dt
					p = Vector3.new(p.X, p.Y, math.clamp(p.Z, (CY + 0.03) * C, (CY + 0.97) * C))
					s.rot += Vector3.new(s.spin * dt, s.spin * 0.7 * dt, 0)
					if p.Y <= 0.02 then
						p = Vector3.new(p.X, 0.02, p.Z)
						s.landed = true
						s.rot = Vector3.new(math.pi / 2, s.rot.Y, 0) -- queda apoyado en el piso
					end
					s.pos = p
					s.part.CFrame = CFrame.new(p) * CFrame.Angles(s.rot.X, s.rot.Y, s.rot.Z)
				end
			end
		end

		local function updateHelp(dt: number, frame: number, active: boolean)
			if not active then
				return
			end
			local t = now()
			-- golpes de las paredes "help" (los de la que se está rompiendo, aparte)
			if frame ~= lastHelpFrame then
				lastHelpFrame = frame
				if frame == HE.SHEET.hitFrame and state.step >= HE.START_STEP - 15 then
					local w, d = nearestWall(isHelpWall, HE.HEAR)
					if w and d < HE.HEAR and not (helpBreak and helpBreak.x == w.x and helpBreak.y == w.y) then
						local c = 1 - d / HE.HEAR
						knock(c * c, cellWorld(w.x + 0.5, w.y + 0.5))
					end
				end
			end
			if not helpBreak then
				if state.step < HE.START_STEP or t < helpCheckAt then
					return
				end
				helpCheckAt = t + 0.4
				local w, d = nearestWall(isHelpWall, 5)
				if not w or d > HE.BREAK_DISTANCE then
					return
				end
				local key = w.x * 10 + w.y
				if helpRolled[key] then
					return
				end
				local sp = camera:WorldToViewportPoint(cellWorld(w.x + 0.5, w.y + 0.5))
				local vp = camera.ViewportSize
				if sp.Z < 0.6 * C or sp.X < 0 or sp.X > vp.X then
					return -- que lo estés viendo
				end
				helpRolled[key] = true
				if math.random() < HE.BREAK_CHANCE then
					helpBreak = { x = w.x, y = w.y, phase = "golpes", t = 0, knocks = 0, clock = 0, frame = -1, breathed = false }
				end
				return
			end
			local b = helpBreak
			b.t += dt
			local pos = cellWorld(b.x + 0.5, b.y + 0.5)
			local dist = math.sqrt((b.x + 0.5 - state.x) ^ 2 + (b.y + 0.5 - state.y) ^ 2)
			local c = math.max(0, 1 - dist / HE.HEAR)
			if b.phase == "golpes" then
				-- golpea cada vez más rápido
				local frameMs = math.max(30, 175 - b.knocks * 11)
				b.clock += dt * 1000
				local f = math.floor(b.clock / frameMs) % HE.SHEET.frames
				if f ~= b.frame then
					b.frame = f
					if f == HE.SHEET.hitFrame then
						b.knocks += 1
						local k = b.knocks / HE.BREAK_KNOCKS
						knock(math.min(1, 0.35 + c * c + k * 0.4), pos)
						helpPoint.Position = pos
						local raja = HE.SOUNDS.Raja
						pointOneShot(helpPoint, raja[math.random(1, #raja)], math.max(0.15, c) * (0.4 + k * 0.6))
						if b.knocks >= HE.BREAK_KNOCKS then
							b.phase = "rota"
							b.t = 0
							pointOneShot(helpPoint, HE.SOUNDS.Estalla, math.max(0.25, c))
							spawnShards(b)
						end
					end
				end
			elseif not b.breathed and b.t > 2.2 then
				b.breathed = true
				helpPoint.Position = pos
				pointOneShot(helpPoint, HE.SOUNDS.Respiracion, math.max(0.12, c) / HE.SOUNDS.RESPIRACION_K)
			end
		end

		-- ── Parpadeo: si te quedás mirando una pared "help" 15 s, pestañeás ──
		local stare = { t = 0, blink = nil } -- blink = segundos desde que empezó
		local lidGui = screenGui("Parpados", 4)
		local lidView = frame(lidGui, BLACK, 1)
		lidView.ClipsDescendants = true
		local LID = Color3.fromRGB(5, 1, 1)
		local lidTop = frame(lidView, LID, 0)
		local lidTopCurve = frame(lidView, LID, 0)
		local lidBottom = frame(lidView, LID, 0)
		local lidBottomCurve = frame(lidView, LID, 0)
		for _, f in { lidTopCurve, lidBottomCurve } do
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(1, 0) -- el borde del párpado es curvo
			corner.Parent = f
		end
		local lidRed = frame(lidView, Color3.fromRGB(60, 4, 4), 1) -- la luz a través de la piel
		lidRed.Size = UDim2.fromScale(1, 1)
		lidGui.Enabled = false

		local function lookingAtHelpWall(): boolean
			if state.move then
				return false
			end
			local cx = math.floor(state.x)
			for _, key in { Enum.KeyCode.A, Enum.KeyCode.D } do
				local look = LOOK_KEYS[key]
				if state.lookTarget == look.angle and math.abs(state.lookOffset - look.angle) <= 0.2 then
					if tile(cx, look.row) == "#" and isHelpWall(cx, look.row) then
						return true
					end
				end
			end
			return false
		end

		local function updateBlink(dt: number, active: boolean)
			if stare.blink then
				stare.blink += dt
				if stare.blink > 0.42 then
					stare.blink = nil
				end
			end
			if not active or not lookingAtHelpWall() then
				stare.t = 0
			else
				stare.t += dt
				if stare.t >= HE.STARE_SECONDS then
					stare.t = 0
					stare.blink = 0
				end
			end
			-- párpados: bajan rápido y suben más lento
			local b = stare.blink
			lidGui.Enabled = b ~= nil
			if not b then
				return
			end
			lidView.Position = view.Position
			lidView.Size = view.Size
			local close = if b < 0.12 then b / 0.12 elseif b < 0.2 then 1 else math.max(0, 1 - (b - 0.2) / 0.22)
			local k = close * close * (3 - 2 * close)
			local half = viewH / 2
			local reach = half * 1.08 * k
			local curve = viewH * 0.12 * (1 - k * 0.6)
			local top = math.max(0, reach - curve)
			lidTop.Size = UDim2.fromOffset(viewW, top)
			lidTop.Position = UDim2.fromOffset(0, 0)
			lidTopCurve.Size = UDim2.fromOffset(viewW * 1.5, curve * 2)
			lidTopCurve.Position = UDim2.fromOffset(viewW / 2, top)
			lidTopCurve.Visible = k > 0
			lidBottom.Size = UDim2.fromOffset(viewW, top)
			lidBottom.Position = UDim2.fromOffset(0, viewH - top)
			lidBottomCurve.Size = lidTopCurve.Size
			lidBottomCurve.Position = UDim2.fromOffset(viewW / 2, viewH - top)
			lidBottomCurve.Visible = k > 0
			lidRed.BackgroundTransparency = if k > 0.85 then 1 - (k - 0.85) * 2 else 1
		end

		-- ── El gatito: maúlla sin parar mientras estés cerca ──
		local cat = { nearest = nil, dist = math.huge, checkAt = 0, nextMeowAt = 0, last = 0 }
		local function updateCat(active: boolean)
			if not active then
				return
			end
			local t = now()
			if t >= cat.checkAt then
				cat.checkAt = t + 0.5
				cat.nearest, cat.dist = nearestWall(isCatWall, GA.HEAR)
			end
			if not cat.nearest or cat.dist > GA.HEAR or t < cat.nextMeowAt then
				return
			end
			local c = 1 - cat.dist / GA.HEAR
			local pick = math.random(1, #GA.MAULLIDOS)
			if pick == cat.last then
				pick = pick % #GA.MAULLIDOS + 1
			end
			cat.last = pick
			local m = GA.MAULLIDOS[pick]
			catPoint.Position = cellWorld(cat.nearest.x + 0.5, cat.nearest.y + 0.5)
			pointOneShot(catPoint, m.id, math.min(1, 0.08 + 0.85 * c * c) / GA.MAULLIDO_K)
			cat.nextMeowAt = t + m.len + 0.25 + math.random() * 0.9
		end

		-- ── Temblor ──
		local quake = nil -- { t, dur }
		local quakeMet = false
		local nextQuakeAt = 0
		local function quakeLevel(): number
			if not quake then
				return 0
			end
			local t, d = quake.t, quake.dur
			local up = math.min(1, t / 0.7)
			local down = math.clamp((d - t) / 2.2, 0, 1)
			local surge = 0.75 + 0.25 * math.sin(t * 2.3) * math.sin(t * 5.1)
			return up * down * surge
		end

		local function updateQuake(dt: number, active: boolean)
			local t = now()
			if not quake then
				if not active or state.step < TE.STEP or doorDoom then
					return
				end
				if not quakeMet then
					quakeMet = true -- el del paso 1600: seguro
				elseif t < nextQuakeAt then
					return
				elseif math.random() >= TE.CHANCE then
					nextQuakeAt = t + randomBetween(TE.COOLDOWN)
					return
				end
				nextQuakeAt = t + randomBetween(TE.COOLDOWN)
				quake = { t = 0, dur = TE.DURATION }
				playSound(TE.SOUND, 1, 1)
				return
			end
			quake.t += dt
			if quake.t >= quake.dur then
				quake = nil
			end
		end

		-- ── Tensión final ──
		local function tensionLevel(): number
			if gameMode ~= "pasillo" or Corridor.doorPassed or gameOver or transition then
				return 0
			end
			if state.step < TN.START_STEP then
				return 0
			end
			return math.min(1, 0.25 + (state.step - TN.START_STEP) / (Config.SHOP_DOOR_STEP - TN.START_STEP) * 0.75)
		end

		local function loopSound(id: string): Sound
			local s = Instance.new("Sound")
			s.SoundId = id
			s.Looped = true
			s.Volume = 0
			s.Parent = camera
			return s
		end
		local tensionLow = loopSound(TN.SOUNDS.Baja)
		local tensionHigh = loopSound(TN.SOUNDS.Alta)
		local tension = { vol = 0, mixHigh = 0, nextBeat = 0, nextWhisper = 0, bucket = -1, subliminal = nil }

		-- frases en las paredes: carteles que se ponen en los bloques que tocan
		-- (se rehacen cada 160 ms; si la columna se borra, se van con ella)
		local scrawls = {}
		local MAX_SCRAWLS = 10
		local function addScrawl(part: Part, face: Enum.NormalId, idx: number)
			local g2 = Instance.new("SurfaceGui")
			g2.LightInfluence = 1
			g2.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
			g2.CanvasSize = Vector2.new(500, 200)
			g2.Face = face
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.Size = UDim2.fromScale(1, 1)
			img.ImageRectSize = Vector2.new(512, 512)
			local k = idx % 4
			img.Image = TN.FRASES[math.floor(idx / 4) + 1]
			img.ImageRectOffset = Vector2.new((k % 2) * 512, math.floor(k / 2) * 512)
			img.ZIndex = 5
			img.Parent = g2
			g2.Parent = part
			table.insert(scrawls, g2)
		end

		local function updateScrawls(lvl: number)
			local bucket = math.floor(now() * 1000 / 160)
			if bucket == tension.bucket then
				return
			end
			tension.bucket = bucket
			for _, s in scrawls do
				s:Destroy()
			end
			table.clear(scrawls)
			local used = 0
			if lvl > 0 then
				local px = math.floor(state.x)
				for cx = px - 2, px + 10 do
					for _, cy in { CY - 1, CY + 1, 0, Config.MAP_H - 1 } do
						local part = wallParts[cx * 10 + cy]
						if used < MAX_SCRAWLS and part and part.Parent and tile(cx, cy) == "#" then
							-- la cara que se ve desde el pasillo (o desde el hueco)
							local face = nil
							if cy == CY - 1 then
								face = Enum.NormalId.Back
							elseif cy == CY + 1 then
								face = Enum.NormalId.Front
							elseif cy == 0 and tile(cx, 1) == "." then
								face = Enum.NormalId.Back
							elseif cy == Config.MAP_H - 1 and tile(cx, Config.MAP_H - 2) == "." then
								face = Enum.NormalId.Front
							end
							if face and hash(cx * 31 + cy * 17 + bucket * 7, 11) < 0.03 + lvl * 0.12 then
								used += 1
								addScrawl(part, face, math.floor(hash(cx + bucket, 12) * #TN.TEXTS))
							end
						end
					end
				end
			end
		end

		local function updateTensionAudio(dt: number, lvl: number)
			local fast = transition ~= nil or gameMode == "tienda" or gameOver ~= nil
			local target = if lvl > 0 then 1 else 0
			tension.vol = approach(tension.vol, target, if target > 0 then 0.5 else (if fast then 0.02 else 0.3), dt)
			if lvl > 0 then
				tension.mixHigh = approach(tension.mixHigh, math.clamp((lvl - 0.25) / 0.75, 0, 1), 1, dt)
			end
			tensionLow.Volume = tension.vol * (1 - tension.mixHigh)
			tensionHigh.Volume = tension.vol * tension.mixHigh
			local playing = tension.vol > 0.003
			for _, s in { tensionLow, tensionHigh } do
				if playing and not s.IsPlaying then
					s:Play()
				elseif not playing and s.IsPlaying then
					s:Stop()
				end
			end
			if lvl <= 0 then
				return
			end
			local t = now()
			-- latidos que se aceleran
			if t >= tension.nextBeat then
				playSound(TN.SOUNDS.Latido, 0.35 + lvl * 0.5, 1)
				tension.nextBeat = t + 1.1 - lvl * 0.55
			end
			-- susurros de un lado o del otro
			if t >= tension.nextWhisper then
				local list = TN.SOUNDS.Susurros
				pointOneShot(if math.random() < 0.5 then leftEar else rightEar, list[math.random(1, #list)], 1 / TN.SOUNDS.SUSURRO_K)
				tension.nextWhisper = t + (2.6 - lvl * 1.7) * (0.5 + math.random())
			end
		end

		-- ── Pantalla: tensión, temblor, aviso, batería ──
		local g = screenGui("Eventos", 3)
		local v = frame(g, BLACK, 1)
		v.ClipsDescendants = true
		local quakeDust = frame(v, Color3.fromRGB(70, 60, 48), 1)
		quakeDust.Size = UDim2.fromScale(1, 1)
		local quakeBlack = frame(v, BLACK, 1)
		quakeBlack.Size = UDim2.fromScale(1, 1)
		local tensionRed = Instance.new("ImageLabel")
		tensionRed.BackgroundTransparency = 1
		tensionRed.Image = Config.IMAGES.Vineta
		tensionRed.ImageColor3 = Color3.fromRGB(25, 0, 0)
		tensionRed.Size = UDim2.fromScale(1, 1)
		tensionRed.Parent = v
		local staticLines = {}
		for i = 1, 26 do
			local l = frame(v, Color3.new(1, 1, 1), 1)
			l.Size = UDim2.new(1, 0, 0, 1)
			staticLines[i] = l
		end
		local subDark = frame(v, BLACK, 1)
		subDark.Size = UDim2.fromScale(1, 1)
		subDark.ZIndex = 4
		local subText = label(v, "", 40)
		subText.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		subText.TextStrokeTransparency = 1
		subText.AnchorPoint = Vector2.new(0.5, 0.5)
		subText.ZIndex = 5
		local subRows = {}
		for i = 1, 9 do
			local l = label(v, "", 20)
			l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
			l.TextColor3 = Color3.fromRGB(200, 20, 30)
			l.TextStrokeTransparency = 1
			l.AnchorPoint = Vector2.new(0, 0.5)
			l.ZIndex = 5
			subRows[i] = l
		end

		-- aviso de varias entidades (encima del HUD)
		local ag = screenGui("Aviso", 11)
		local av = frame(ag, BLACK, 1)
		local amber = frame(av, Color3.fromRGB(120, 70, 0), 1)
		amber.Size = UDim2.fromScale(1, 1)
		local warnImg = Instance.new("ImageLabel")
		warnImg.BackgroundTransparency = 1
		warnImg.Image = AV.IMAGE
		warnImg.AnchorPoint = Vector2.new(0.5, 0.5)
		warnImg.Parent = av
		local warnTitle = label(av, "警告", 30)
		warnTitle.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		warnTitle.TextColor3 = Color3.fromRGB(255, 180, 0)
		warnTitle.AnchorPoint = Vector2.new(0.5, 0.5)
		local warnSub = label(av, "", 16)
		warnSub.TextColor3 = Color3.fromRGB(240, 220, 190)
		warnSub.AnchorPoint = Vector2.new(0.5, 0.5)
		-- (en la web lo dice una voz grabada; acá se lee, bajito)
		local warnVoice = label(av, "", 15)
		warnVoice.TextColor3 = Color3.fromRGB(230, 225, 215)
		warnVoice.AnchorPoint = Vector2.new(0.5, 0.5)
		local warnCut = frame(av, Color3.fromRGB(200, 20, 20), 0.4)
		local crowd = { warn = nil, nextAt = 0, last = 0 }

		local function entityCount(): number
			local n = 0
			for _, e in { entity, watcher, bob, runner, kid, asalt, hallu } do
				if e then
					n += 1
				end
			end
			return n
		end

		local function updateCrowd(dt: number)
			if crowd.warn then
				crowd.warn.t += dt
				if crowd.warn.t > 4.2 then
					crowd.warn = nil
				end
			end
			if gameMode ~= "pasillo" or gameOver then
				crowd.last = 0
				return
			end
			local count = entityCount()
			if count >= AV.MIN and count > crowd.last and not crowd.warn and now() >= crowd.nextAt then
				crowd.warn = { t = 0, count = count }
				crowd.nextAt = now() + AV.COOLDOWN
				playSound(AV.SOUND, 1, 1)
			end
			crowd.last = count
		end

		local function drawCrowd()
			local w = crowd.warn
			ag.Enabled = w ~= nil
			if not w then
				return
			end
			av.Position = view.Position
			av.Size = view.Size
			local t = w.t
			local appear = math.min(1, t / 0.18)
			local fade = math.clamp((4.2 - t) / 0.6, 0, 1)
			local beat = math.max(0, math.sin(t * math.pi * 1.6)) ^ 6
			local glitch = math.random() < 0.08
			local alpha = appear * fade * (if glitch then 0.35 else 1)
			amber.BackgroundTransparency = 1 - 0.18 * beat * fade
			local size = math.min(viewW, viewH) * (0.2 + 0.12 * (1 - appear) + 0.02 * beat)
			local cx = viewW / 2 + (if glitch then (math.random() - 0.5) * 16 else 0)
			local cy = viewH * 0.32
			warnImg.Size = UDim2.fromOffset(size, size)
			warnImg.Position = UDim2.fromOffset(cx, cy)
			warnImg.ImageTransparency = 1 - alpha
			warnTitle.TextSize = math.round(size * 0.24)
			warnTitle.Position = UDim2.fromOffset(cx, cy + size * 0.62)
			warnTitle.TextTransparency = 1 - alpha
			warnSub.Text = L("近くに 何かが いる（%d）", w.count)
			warnSub.TextSize = math.round(size * 0.13)
			warnSub.Position = UDim2.fromOffset(cx, cy + size * 0.84)
			warnSub.TextTransparency = 1 - 0.95 * alpha
			local voice = if t > 0.35 and t < 1.7 then "危ない……" elseif t > 1.9 and t < 3.3 then "危険" else ""
			warnVoice.Text = L(voice)
			warnVoice.Position = UDim2.fromOffset(cx, cy + size * 1.02)
			warnVoice.TextTransparency = 1 - 0.7 * fade
			warnCut.Visible = glitch
			if glitch then
				warnCut.Size = UDim2.fromOffset(size * 1.2, 3)
				warnCut.Position = UDim2.fromOffset(cx - size * 0.6, cy - size * 0.05 + (math.random() - 0.5) * size * 0.6)
			end
		end

		-- ── Batería de la linterna ──
		local bat = { charge = BA.MAX, cooldown = 0, announced = false, denyUntil = 0, cardAt = nil }
		local function batteryActive(): boolean
			return gameMode == "pasillo" and (Corridor.doorPassed or state.step > Config.SHOP_DOOR_STEP)
		end
		battery.canTurnOn = function(): boolean
			if not batteryActive() then
				return true
			end
			return bat.cooldown <= 0 and bat.charge > 0.05
		end
		battery.deny = function()
			bat.denyUntil = now() + 0.7
			playSound(BA.SOUNDS.Vacia, 1, 1)
		end

		local function updateBattery(dt: number)
			if not batteryActive() then
				return
			end
			if not bat.announced then
				bat.announced = true
				bat.cardAt = now()
				playSound(BA.SOUNDS.Aviso, 1, 1)
			end
			if bat.cooldown > 0 then
				bat.cooldown -= dt
				if bat.cooldown <= 0 then
					bat.cooldown = 0
					bat.charge = BA.MAX
					playSound(BA.SOUNDS.Lista, 1, 1) -- lista otra vez
				end
				return
			end
			if flashlight.on then
				bat.charge -= dt
				-- con poca batería la luz titila más
				if bat.charge < 2 and math.random() < 0.04 then
					flashlight.flickerUntil = now() + (60 + math.random() * 120) / 1000
				end
				if bat.charge <= 0 then
					bat.charge = 0
					bat.cooldown = BA.COOLDOWN
					flashlight.on = false
					hum:Stop()
					playSfx("linternaChispa", nil, 1.6)
					playSfx("linternaApagar", 0.08)
				end
			elseif bat.charge < BA.MAX then
				bat.charge = math.min(BA.MAX, bat.charge + BA.REGEN * dt)
			end
		end

		-- indicador abajo a la derecha
		local batBox = frame(view, Color3.fromRGB(8, 2, 2), 0.28)
		batBox.Size = UDim2.fromOffset(178, 64)
		batBox.AnchorPoint = Vector2.new(1, 1)
		local batStroke = Instance.new("UIStroke")
		batStroke.Parent = batBox
		local batTitle = label(batBox, "", 12)
		batTitle.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		batTitle.Position = UDim2.fromOffset(12, 6)
		local batRegen = label(batBox, "▲", 12)
		batRegen.FontFace = batTitle.FontFace
		batRegen.TextColor3 = Color3.fromRGB(150, 230, 150)
		batRegen.Position = UDim2.fromOffset(112, 6)
		local batNum = label(batBox, "", 24)
		batNum.FontFace = batTitle.FontFace
		batNum.AnchorPoint = Vector2.new(1, 0)
		batNum.Position = UDim2.new(1, -12, 0, 8)
		local segs = {}
		local segW = (178 - 24 - 9 * 3) / 10
		for i = 1, 10 do
			local bg = frame(batBox, Color3.fromRGB(60, 50, 40), 0.45)
			bg.Position = UDim2.fromOffset(12 + (i - 1) * (segW + 3), 44)
			bg.Size = UDim2.fromOffset(segW, 10)
			local fill = frame(bg, Color3.fromRGB(240, 220, 160), 0.05)
			segs[i] = { bg = bg, fill = fill }
		end
		-- el cartel de la nueva regla (una vez)
		local card = frame(view, Color3.fromRGB(10, 3, 3), 0.1)
		card.AnchorPoint = Vector2.new(0.5, 0)
		local cardStroke = Instance.new("UIStroke")
		cardStroke.Color = Color3.fromRGB(170, 20, 20)
		cardStroke.Thickness = 2
		cardStroke.Transparency = 0.2
		cardStroke.Parent = card
		local cardTitle = label(card, "新しいルール", 22)
		cardTitle.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		cardTitle.TextColor3 = Color3.fromRGB(212, 35, 29)
		cardTitle.AnchorPoint = Vector2.new(0.5, 0)
		cardTitle.Position = UDim2.new(0.5, 0, 0, 14)
		local function cardLines(): string
			return table.concat({
				L("懐中電灯に電池ができた。"),
				L("点けていると %d 秒もつ。", BA.MAX),
				L("切れたら %d 秒間 光なし。", BA.COOLDOWN),
				L("消していると 自然に充電される。"),
			}, string.char(10))
		end
		local cardText = label(card, cardLines(), 16)
		Lang.onChange(function()
			cardText.Text = cardLines()
		end)
		cardText.LineHeight = 1.5
		cardText.AnchorPoint = Vector2.new(0.5, 0)
		cardText.Position = UDim2.new(0.5, 0, 0, 52)
		card.Visible = false

		local function drawBattery()
			local t = now()
			batBox.Visible = batteryActive() and has("linterna")
			if batBox.Visible then
				local shake = if t < bat.denyUntil then math.sin(t * 1000 / 18) * 5 else 0
				batBox.Position = UDim2.new(1, -22 + shake, 1, -22)
				batRegen.Visible = false
				if bat.cooldown > 0 then
					-- sin batería: cuenta regresiva en rojo que late
					local pulse = 0.6 + 0.4 * math.abs(math.sin(t * 1000 / 160))
					batStroke.Color = Color3.fromRGB(200, 20, 20)
					batStroke.Transparency = 0.25
					batTitle.Text = L("電池切れ")
					batTitle.TextColor3 = Color3.fromRGB(255, 60, 50)
					batNum.Text = string.format("%.1f", bat.cooldown)
					batNum.TextColor3 = Color3.fromRGB(255, 30 + 40 * pulse, 20 + 30 * pulse)
					local done = 1 - bat.cooldown / BA.COOLDOWN
					for i, s in segs do
						s.bg.BackgroundColor3 = if i / 10 <= done then Color3.fromRGB(160, 15, 15) else Color3.fromRGB(60, 8, 8)
						s.fill.Visible = false
					end
				else
					local regenerating = not flashlight.on and bat.charge < BA.MAX
					local low = bat.charge < 3
					batStroke.Color = Color3.fromRGB(120, 10, 10)
					batStroke.Transparency = 0.5
					batTitle.Text = L(if flashlight.on then "懐中電灯" elseif regenerating then "充電中" else "電池")
					batTitle.TextColor3 = Color3.fromRGB(233, 225, 212)
					batNum.Text = string.format("%.1fs", bat.charge)
					batNum.TextColor3 = if low then Color3.fromRGB(255, 154, 122) else Color3.fromRGB(241, 232, 214)
					batRegen.Visible = regenerating
					batRegen.TextTransparency = 1 - (0.5 + 0.4 * math.sin(t * 1000 / 200))
					for i, s in segs do
						local fillK = math.clamp(bat.charge - (i - 1), 0, 1)
						s.bg.BackgroundColor3 = Color3.fromRGB(60, 50, 40)
						s.fill.Visible = fillK > 0
						s.fill.Size = UDim2.fromScale(fillK, 1)
						s.fill.BackgroundColor3 = if low then Color3.fromRGB(230, 110, 70) else Color3.fromRGB(240, 220, 160)
					end
				end
			end
			-- cartel: entra cayendo desde arriba y se va subiendo
			local ct = if bat.cardAt then t - bat.cardAt else math.huge
			card.Visible = ct < BA.CARD_SECONDS and gameMode == "pasillo"
			if card.Visible then
				local enter = math.min(1, ct / 0.6)
				local leave = math.max(0, (ct - (BA.CARD_SECONDS - 0.6)) / 0.6)
				local function ease(k: number): number
					return 1 - (1 - k) ^ 3
				end
				local offset = (1 - ease(enter)) * -160 + ease(leave) * -160
				card.Size = UDim2.fromOffset(math.min(viewW - 40, 470), 168)
				card.Position = UDim2.new(0.5, 0, 0, viewH * 0.16 + offset)
			end
		end

		-- ── Sonido ambiente ──
		local amb = { started = false, tracks = {}, gust = 0, gustTarget = 0, nextGustAt = 0, dark = 0, darkUntil = 0, nextDarkAt = 0, mix = 1, t = 0 }
		for key, def in Config.AMBIENTE do
			local s = loopSound(def.id)
			amb.tracks[key] = s
		end
		local function updateAmbience(dt: number)
			local t = now()
			if not amb.started then
				amb.started = true
				amb.nextGustAt = t + 12 + math.random() * 15
				amb.nextDarkAt = t + 45 + math.random() * 60
				for _, s in amb.tracks do
					s:Play()
					task.delay(0.5, function()
						if s.TimeLength > 0 then
							s.TimePosition = math.random() * s.TimeLength * 0.8 -- cada capa en un punto distinto
						end
					end)
				end
			end
			amb.t += dt
			local mix = if gameOver then 0.15 elseif gameMode == "tienda" then 0.3 else 1
			amb.mix += (mix - amb.mix) * math.min(1, dt * 1.5)
			if t >= amb.nextGustAt then
				amb.gustTarget = if amb.gustTarget > 0 then 0 else 1
				amb.nextGustAt = t + (if amb.gustTarget > 0 then 4 + math.random() * 5 else 20 + math.random() * 25)
			end
			amb.gust += (amb.gustTarget - amb.gust) * math.min(1, dt * 0.5)
			if t >= amb.nextDarkAt then
				amb.darkUntil = t + 30 + math.random() * 40
				amb.nextDarkAt = amb.darkUntil + 60 + math.random() * 90
			end
			local darkTarget = if t < amb.darkUntil then 1 else 0
			amb.dark += (darkTarget - amb.dark) * math.min(1, dt * 0.12)
			local swell = 0.55 + 0.25 * math.sin(amb.t * 0.13) + 0.2 * math.sin(amb.t * 0.051 + 1.7)
			local A, T = Config.AMBIENTE, amb.tracks
			T.cueva.Volume = A.cueva.volume * amb.mix
			T.viento.Volume = A.viento.volume * swell * amb.mix
			T.silbido.Volume = A.silbido.volume * amb.gust * amb.mix
			T.fondo.Volume = A.fondo.volume * amb.dark * amb.mix
		end

		-- ── La cámara tiembla (temblor y tensión final) ──
		function api.shake(): CFrame
			local k = quakeLevel()
			local lvl = tensionLevel()
			local pitch, yaw, roll = 0, 0, 0
			local degPerPx = Config.HORIZONTAL_FOV / 600
			if k > 0 then
				local t = quake.t
				local amp = 11 * k
				yaw += ((math.random() - 0.5) * amp + math.sin(t * 31) * amp * 0.3) * degPerPx
				pitch += ((math.random() - 0.5) * amp * 0.8 + math.sin(t * 23) * amp * 0.35) * degPerPx
				roll += math.deg(math.sin(t * 17) * 0.012 * k + (math.random() - 0.5) * 0.008 * k)
			end
			if lvl > 0 then
				local amp = 0.6 + lvl * 2.4
				yaw += (math.random() - 0.5) * amp * degPerPx
				pitch += (math.random() - 0.5) * amp * degPerPx
			end
			return CFrame.Angles(math.rad(pitch), math.rad(yaw), math.rad(roll))
		end

		local function drawOverlay(lvl: number)
			v.Position = view.Position
			v.Size = view.Size
			local k = quakeLevel()
			g.Enabled = k > 0 or lvl > 0 or tension.subliminal ~= nil
			if not g.Enabled then
				return
			end
			-- temblor: velo de tierra y la luz que se corta un instante
			quakeDust.BackgroundTransparency = 1 - 0.1 * k
			quakeBlack.BackgroundTransparency = if k > 0.2 and math.random() < 0.07 * k then 1 - (0.35 + math.random() * 0.4) else 1
			-- tensión: tinte rojo que late, estática y mensajes que destellan
			local t = now()
			local pulse = 0.5 + 0.5 * math.sin(t * 1000 / (520 - lvl * 300))
			tensionRed.ImageTransparency = if lvl > 0 then 1 - (0.35 + 0.35 * lvl * pulse) else 1
			local lines = if lvl > 0 then math.floor(4 + lvl * 22) else 0
			for i, l in staticLines do
				l.Visible = i <= lines
				if l.Visible then
					l.Position = UDim2.fromOffset(0, math.random() * viewH)
					l.Size = UDim2.new(1, 0, 0, 1 + math.random() * 2)
					l.BackgroundTransparency = 1 - math.random() * 0.06 * lvl
				end
			end
			local s = tension.subliminal
			if s and t > s.untilTime then
				tension.subliminal = nil
				s = nil
			end
			subDark.BackgroundTransparency = 1
			subText.Visible = false
			for _, r in subRows do
				r.Visible = false
			end
			if not s then
				return
			end
			local m = math.min(viewW, viewH)
			if s.style == "centro" then
				subDark.BackgroundTransparency = 0.15
				subText.Visible = true
				subText.Text = L(s.text)
				subText.TextSize = math.round(m * 0.13)
				subText.TextColor3 = if math.random() < 0.5 then Color3.new(1, 1, 1) else Color3.fromRGB(208, 16, 32)
				subText.Position = UDim2.fromOffset(viewW / 2 + (math.random() - 0.5) * 10, viewH / 2 + (math.random() - 0.5) * 10)
			elseif s.style == "suelto" then
				subText.Visible = true
				subText.Text = L(s.text)
				subText.TextSize = math.round(m * 0.07 * s.size)
				subText.TextColor3 = Color3.fromRGB(232, 232, 232)
				subText.Position = UDim2.fromOffset(viewW * s.x, viewH * s.y)
			else
				local line = string.rep(L(s.text) .. "    ", 12)
				for i, r in subRows do
					r.Visible = true
					r.Text = line
					r.TextSize = math.round(m * 0.045)
					r.Position = UDim2.fromOffset(-((i - 1) % 2) * 80, (i - 0.5) / #subRows * viewH)
				end
			end
		end

		local STYLES = { "centro", "suelto", "repetido", "centro", "suelto" }
		local function updateFlashes(dt: number, lvl: number)
			if lvl <= 0 or tension.subliminal then
				return
			end
			if math.random() < 1 - (1 - (0.004 + lvl * 0.025)) ^ (dt * 60) then
				tension.subliminal = {
					text = TN.TEXTS[math.random(1, #TN.TEXTS)],
					untilTime = now() + (45 + math.random() * 110) / 1000, -- apenas un parpadeo
					style = STYLES[math.random(1, #STYLES)],
					x = 0.15 + math.random() * 0.7,
					y = 0.2 + math.random() * 0.6,
					size = 0.6 + math.random() * 0.8,
				}
				local list = TN.SOUNDS.Golpes
				playSound(list[math.random(1, #list)], (0.12 + lvl * 0.12) / 0.24, 1)
				if math.random() < 0.5 then
					playSfx("linternaChispa", nil, 2)
				end
			end
		end

		-- ── Cada cuadro ──
		function api.update(dt: number)
			rightEar.CFrame = camera.CFrame * CFrame.new(4, 0, 0)
			local inCorridor = gameMode == "pasillo" and not gameOver
			local active = inCorridor and not transition
			local frameHelp = updateAnimatedWalls()
			updateCircleAudio(dt, active)
			updateHelp(dt, frameHelp, active)
			updateBlink(dt, active)
			updateShards(dt)
			updateCat(active)
			updateQuake(dt, active)
			if not inCorridor then
				quake = nil
			end
			local lvl = tensionLevel()
			updateScrawls(lvl)
			updateFlashes(dt, lvl)
			updateTensionAudio(dt, lvl)
			updateCrowd(dt)
			updateBattery(dt)
			updateAmbience(dt)
			drawOverlay(lvl)
			drawCrowd()
			drawBattery()
		end

		-- Volver a empezar
		function api.reset()
			helpBreak = nil
			table.clear(helpRolled)
			for _, s in shards do
				s.part:Destroy()
			end
			table.clear(shards)
			quake = nil
			quakeMet = false
			tension.subliminal = nil
			crowd.warn = nil
			crowd.last = 0
			bat.charge = BA.MAX
			bat.cooldown = 0
			bat.announced = false
			bat.cardAt = nil
			cat.nextMeowAt = 0
			stare.t = 0
			stare.blink = nil
			for part in animated do
				animated[part] = nil
			end
		end

		-- Modos de prueba (solo desde la línea de comandos de Studio)
		function api.test()
			if workspace:GetAttribute("PruebaTemblor") then
				workspace:SetAttribute("PruebaTemblor", nil)
				quake = { t = 0, dur = TE.DURATION }
				playSound(TE.SOUND, 1, 1)
			end
			if workspace:GetAttribute("PruebaAviso") then
				workspace:SetAttribute("PruebaAviso", nil)
				crowd.warn = { t = 0, count = 4 }
				playSound(AV.SOUND, 1, 1)
			end
			if workspace:GetAttribute("PruebaVidrio") then
				workspace:SetAttribute("PruebaVidrio", nil)
				local w = nearestWall(isHelpWall, 12)
				if w then
					helpBreak = { x = w.x, y = w.y, phase = "golpes", t = 0, knocks = 0, clock = 0, frame = -1, breathed = false }
				end
				workspace:SetAttribute("PruebaVidrioEn", if w then string.format("%d,%d", w.x, w.y) else "ninguna cerca")
			end
		end

		return api
	end)()

	-- ─────────────────────────────────────────────────────────────
	-- ENTIDADES NUEVAS (solo en Roblox)
	--  - La Novia: camina hacia vos. Alumbrala 2 s y se deshace.
	--  - El Colgado: baja colgando adelante. Escondete en un hueco antes de que caiga.
	--  - El del Hueco: una sonrisa en un hueco de adelante. Alumbrala antes de pasar.
	--  - El Oyente: viene por detrás. Escondete con la linterna apagada hasta que pase.
	--  - La Devoradora: todo se apaga; alumbrá hacia donde suena su risa, 3 veces.
	-- Echar a una con la luz da una moneda.
	-- ─────────────────────────────────────────────────────────────
	nuevas = (function()
		local api = {}
		local N = Config.NUEVAS
		local H = Config.WALL_HEIGHT
		local active = nil -- { id, cfg, phase, t, ... } (una a la vez)
		local nextAt = {}
		local hinted = {}
		for id, cfg in N do
			nextAt[id] = now() + randomBetween(cfg.COOLDOWN)
		end

		local function lit(): boolean
			return flashlight.on and flashlight.intensity > 0.5
		end

		local function lookingAt(angle: number, tol: number): boolean
			return state.lookTarget == angle and math.abs(state.lookOffset - angle) < tol
		end

		-- ── Imagen (una tarjeta que mira a la cámara) ──
		local card, cardImg, cardGui = billboardCard("EntidadNueva", Vector2.new(400, 400))
		cardImg.ScaleType = Enum.ScaleType.Fit
		cardGui.Brightness = 2.5 -- brilla en la oscuridad: se la ve aparecer
		-- La Devoradora es una cara NEGRA (sobre transparente): en el pasillo apagado no se
		-- veía. Detrás lleva un disco tenue (como alumbrado) y un contorno violeta que late.
		cardImg.ZIndex = 3
		local cardDisc = Instance.new("Frame")
		cardDisc.AnchorPoint = Vector2.new(0.5, 0.5)
		cardDisc.Position = UDim2.fromScale(0.5, 0.5)
		cardDisc.Size = UDim2.fromScale(0.95, 0.95)
		cardDisc.BackgroundColor3 = Color3.fromRGB(120, 100, 135)
		cardDisc.BorderSizePixel = 0
		cardDisc.ZIndex = 1
		cardDisc.Parent = cardGui
		local discCorner = Instance.new("UICorner")
		discCorner.CornerRadius = UDim.new(0.5, 0)
		discCorner.Parent = cardDisc
		local discFade = Instance.new("UIGradient") -- más claro en el medio
		discFade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.85),
			NumberSequenceKeypoint.new(0.5, 0.25),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		discFade.Parent = cardDisc
		local cardGlow = {}
		for i = 0, 7 do
			local a = i * math.pi / 4
			local g = Instance.new("ImageLabel")
			g.BackgroundTransparency = 1
			g.AnchorPoint = Vector2.new(0.5, 0.5)
			g.Size = UDim2.fromScale(1, 1)
			g.Position = UDim2.new(0.5, math.cos(a) * 7, 0.5, math.sin(a) * 7)
			g.ScaleType = Enum.ScaleType.Fit
			g.ZIndex = 2
			g.Parent = cardGui
			table.insert(cardGlow, g)
		end
		local function setDevoradoraLook(on: boolean, img: string?, color: Color3?)
			cardDisc.Visible = on
			for _, g in cardGlow do
				g.Visible = on
				if on then
					g.Image = img
					g.ImageColor3 = color
					g.ImageTransparency = 0.35 + 0.3 * math.abs(math.sin(now() * 6))
				end
			end
		end
		setDevoradoraLook(false)

		-- ── Aviso de aparición: los bordes de la pantalla laten del lado de donde viene ──
		local warnGui = screenGui("AvisoEntidad", 9)
		local warnView = frame(warnGui, BLACK, 1)
		warnView.ClipsDescendants = true
		local warnFull = Instance.new("ImageLabel")
		warnFull.BackgroundTransparency = 1
		warnFull.Image = Config.IMAGES.Vineta
		warnFull.Size = UDim2.fromScale(1, 1)
		warnFull.Parent = warnView
		local edges = {}
		-- izquierda, derecha, arriba, abajo: un degradé que entra desde el borde
		for i, spec in { { 0, 0, 0.28, 1, 0 }, { 0.72, 0, 0.28, 1, 180 }, { 0, 0, 1, 0.3, 90 }, { 0, 0.7, 1, 0.3, 270 } } do
			local f = frame(warnView, Color3.new(1, 1, 1), 0)
			f.Position = UDim2.fromScale(spec[1], spec[2])
			f.Size = UDim2.fromScale(spec[3], spec[4])
			local g = Instance.new("UIGradient")
			g.Rotation = spec[5]
			g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
			g.Parent = f
			edges[i] = f
		end
		warnGui.Enabled = false
		local pulse = nil -- { t, dur, color, edge }
		local function warnPulse(color: Color3, edge: number?, dur: number?)
			pulse = { at = now(), t = 0, dur = dur or 1.6, color = color, edge = edge }
		end
		local point = soundPoint("EntidadNuevaSonido")
		local loop = nil

		local function startLoop(id: string)
			if loop then
				loop:Destroy()
			end
			loop = pointSound(point, id, true)
			loop:Play()
		end

		local function stopLoop()
			if loop then
				local l = loop
				loop = nil
				task.spawn(function()
					for i = 1, 10 do
						l.Volume *= 0.6
						task.wait(0.05)
					end
					l:Destroy()
				end)
			end
		end

		local function hint(id: string)
			if not hinted[id] then
				hinted[id] = true
				toast = { text = N[id].HINT, untilTime = now() + 3.5 }
			end
		end

		-- se fue (con la luz: moneda)
		local function finish(banished: boolean)
			if not active then
				return
			end
			if banished then
				coins.add(1)
				playSound(BOB.SOUNDS.Desaparecer, 1, 1)
			end
			stopLoop()
			lookAnywhere.on = false
			nextAt[active.id] = now() + randomBetween(active.cfg.COOLDOWN) * spawnWaitFactor()
			active = nil
			workspace:SetAttribute("NuevaActiva", nil)
		end

		function api.stopAll()
			workspace:SetAttribute("NuevaActiva", nil)
			if active then
				stopLoop()
				lookAnywhere.on = false
				nextAt[active.id] = now() + randomBetween(active.cfg.COOLDOWN)
				active = nil
			end
		end

		function api.count(): number
			return if active then 1 else 0
		end

		function api.positions()
			if not active then
				return {}
			end
			return { { x = active.x or state.x, y = active.y or CY + 0.5 } }
		end

		-- ¿se puede entrar a un hueco aunque no venga el Corredor?
		function api.hideAllowed(): boolean
			return active ~= nil and (active.id == "colgado" or active.id == "oyente")
		end

		-- ¿hay que quedarse adentro?
		function api.blockExit(): boolean
			return active ~= nil
				and ((active.id == "colgado" and active.phase == "baja") or (active.id == "oyente" and not active.passed))
		end

		function api.blockWalk(): boolean
			return active ~= nil and active.id == "devoradora"
		end

		-- ── Aparecer ──
		local function freeNiche(cx: number)
			if not Corridor.isNicheColumn(cx) then
				return nil
			end
			for _, it in items do
				if not it.picked and it.cellX == cx then
					return nil
				end
			end
			if (entity and entity.cellX == cx) or (watcher and watcher.cellX == cx) or (asalt and asalt.cellX == cx) then
				return nil
			end
			local left = Corridor.tileAt(cx, CY - 1) ~= "#"
			local right = Corridor.tileAt(cx, CY + 1) ~= "#"
			if not left and not right then
				return nil
			end
			local useLeft = left and (not right or math.random() < 0.5)
			return if useLeft then CY - 1 else CY + 1
		end

		local function spawn(id: string): boolean
			local cfg = N[id]
			local e = { id = id, cfg = cfg, phase = "inicio", t = 0, light = 0 }
			if id == "novia" then
				e.x = state.x + cfg.START
				e.y = CY + 0.5
				e.phase = "camina"
			elseif id == "colgado" then
				-- tiene que haber dónde esconderse antes de que toque el piso
				local px = math.floor(state.x)
				local found = false
				for cx = px, px + cfg.NICHE_RANGE do
					if freeNiche(cx) then
						found = true
						break
					end
				end
				if not found then
					return false
				end
				e.x = state.x + cfg.DISTANCE
				e.y = CY + 0.5
				e.phase = "baja"
			elseif id == "hueco" then
				local px = math.floor(state.x)
				for cx = px + cfg.DISTANCE[1], px + cfg.DISTANCE[2] do
					local row = freeNiche(cx)
					if row then
						e.cellX, e.row = cx, row
						break
					end
				end
				if not e.cellX then
					return false
				end
				e.x = e.cellX + 0.5
				e.y = e.row + 0.5
				e.phase = "espera"
				e.at = 0
				e.nextLaugh = now() + 1
			elseif id == "oyente" then
				if state.x - cfg.START_BEHIND < 1.5 then
					return false
				end
				e.x = state.x - cfg.START_BEHIND
				e.y = CY + 0.5
				e.phase = "viene"
				e.passed = false
			elseif id == "devoradora" then
				e.phase = "inicio"
				e.round = 0
				e.x = state.x
				e.y = CY + 0.5
				lookAnywhere.on = true
				table.clear(heldLookKeys)
				state.move = nil
			end
			active = e
			point.Position = Vector3.new(e.x * C, H / 2, e.y * C)
			if cfg.SOUNDS.Presencia then
				startLoop(cfg.SOUNDS.Presencia)
			end
			-- el sonido que anuncia que apareció (de donde está) y el borde que late
			pointOneShot(point, cfg.SOUNDS.Aparicion, 1)
			local edge = nil -- toda la pantalla
			if id == "colgado" then
				edge = 3 -- arriba
			elseif id == "oyente" then
				edge = 4 -- abajo: viene por detrás
			elseif id == "hueco" then
				edge = if e.row < CY then 1 else 2
			end
			warnPulse(cfg.COLOR, edge, if id == "oyente" then 2.4 else 1.6)
			hint(id)
			return true
		end

		local function needsLight(id: string): boolean
			return id == "novia" or id == "hueco" or id == "devoradora"
		end

		-- ── Cada cuadro ──
		function api.update(dt: number)
			-- Modo de prueba: workspace:SetAttribute("PruebaNueva", "novia") -> aparece ya
			local forced = workspace:GetAttribute("PruebaNueva")
			if typeof(forced) == "string" then
				workspace:SetAttribute("PruebaNueva", nil)
				api.stopAll()
				if N[forced] then
					spawn(forced)
					workspace:SetAttribute("PruebaNuevaEn", if active then string.format("%.1f", active.x) else "no pudo")
				end
			end
			local t = now()
			if not active then
				if gameMode ~= "pasillo" or state.move or state.hide or entitySpawnBlocked() or runner or corrMannequin or sign then
					return
				end
				for _, id in Config.NUEVAS_ORDER do
					local cfg = N[id]
					if state.step >= cfg.MIN_STEPS and t >= nextAt[id] and (not needsLight(id) or has("linterna")) then
						if not spawn(id) then
							nextAt[id] = t + 3
						end
						return
					end
				end
				return
			end
			local e = active
			local cfg = e.cfg
			e.t += dt
			workspace:SetAttribute("NuevaActiva", e.id .. " " .. e.phase) -- (para ver en Studio)
			local dist = math.abs(e.x - state.x)
			if loop and loop.Looped then
				local closeness = math.clamp(1 - dist / 14, 0, 1)
				loop.Volume = 0.15 + 0.85 * closeness * closeness
				point.Position = Vector3.new(e.x * C, H / 2, e.y * C)
			end

			if e.id == "novia" then
				if e.phase == "se_va" then
					if e.t > 0.8 then
						finish(true)
					end
					return
				end
				local beingLit = lit() and lookingAt(0, 0.25) and e.x > state.x and dist < cfg.LIGHT_RANGE
				if beingLit then
					e.light += dt
					if e.light >= cfg.LIGHT_NEEDED then
						e.phase = "se_va"
						e.t = 0
						return
					end
				else
					e.light = math.max(0, e.light - dt * 0.5)
					e.x -= (cfg.SPEED + getTension() * 0.3) * dt -- la luz la frena
				end
				if e.x - state.x <= cfg.KILL then
					killPlayer("novia")
				end
			elseif e.id == "colgado" then
				if e.phase == "se_va" then
					if e.t > 1.5 then
						finish(false)
					end
					return
				end
				-- siempre a lo lejos: avanza con vos, nunca lo alcanzás
				e.x = state.x + cfg.DISTANCE
				if e.t >= cfg.FALL then -- tocó el piso
					if isPlayerHidden() then
						-- cae, no te encuentra y se va riendo
						e.phase = "se_va"
						e.t = 0
						playSound(cfg.SOUNDS.Risa, 0.8, 0.9)
						stopLoop()
					else
						killPlayer("colgado")
					end
				end
			elseif e.id == "hueco" then
				if e.phase == "se_va" then
					if e.t > 0.6 then
						finish(true)
					end
					return
				end
				if t >= e.nextLaugh then
					local list = cfg.SOUNDS.Risas
					pointOneShot(point, list[math.random(1, #list)], math.clamp(1 - dist / 10, 0.15, 1))
					e.nextLaugh = t + 2 + math.random() * 2.5
				end
				local px = math.floor(state.x)
				if px > e.cellX then
					killPlayer("hueco") -- pasaste de largo
					return
				end
				if state.hide and state.hide.cellX == e.cellX and state.hide.row == e.row then
					killPlayer("hueco")
					return
				end
				if px == e.cellX and not state.move then
					e.at += dt
					local side = LOOK_KEYS[if e.row < CY then Enum.KeyCode.A else Enum.KeyCode.D].angle
					if lit() and lookingAt(side, 0.35) then
						e.light += dt
						if e.light >= cfg.LIGHT_NEEDED then
							e.phase = "se_va"
							e.t = 0
							return
						end
					end
					if e.at >= cfg.GRAB_TIME then
						killPlayer("hueco")
					end
				end
			elseif e.id == "oyente" then
				e.x += cfg.SPEED * dt
				if not e.passed and e.x >= state.x - 0.4 then
					if isPlayerHidden() and not flashlight.on then
						e.passed = true
						pointOneShot(point, cfg.SOUNDS.Pasa, 1)
					else
						killPlayer("oyente")
						return
					end
				end
				if e.passed and e.x > state.x + 10 then
					finish(false)
				end
			elseif e.id == "devoradora" then
				e.x = state.x
				if e.phase == "inicio" then
					if e.t >= 1.5 then
						e.phase = "pausa"
						e.t = 0
						e.wait = randomBetween(cfg.GAP)
					end
				elseif e.phase == "pausa" then
					if e.t >= e.wait then
						e.phase = "aparece"
						e.t = 0
						e.side = if math.random() < 0.5 then -1 else 1
						e.y = CY + 0.5 + e.side * 0.45
						point.Position = Vector3.new(state.x * C, H / 2, (CY + 0.5 + e.side) * C)
						pointOneShot(point, cfg.SOUNDS.Aparece, 1)
						warnPulse(cfg.COLOR, if e.side < 0 then 1 else 2, cfg.REACT)
					end
				elseif e.phase == "aparece" then
					local angle = LOOK_KEYS[if e.side < 0 then Enum.KeyCode.A else Enum.KeyCode.D].angle
					if lit() and lookingAt(angle, 0.35) then
						e.round += 1
						playSound(BOB.SOUNDS.Desaparecer, 0.7, 1.3)
						if e.round >= cfg.ROUNDS then
							finish(true)
							return
						end
						e.phase = "pausa"
						e.t = 0
						e.wait = randomBetween(cfg.GAP)
					elseif e.t >= cfg.REACT then
						killPlayer("devoradora")
					end
				end
			end
		end

		-- ── Pantalla y tarjeta ──
		local dg = screenGui("Devoradora", 2)
		local dv = frame(dg, BLACK, 0.45)
		dg.Enabled = false

		local function drawPulse()
			local p = pulse
			warnGui.Enabled = p ~= nil and not gameOver
			if not warnGui.Enabled then
				return
			end
			p.t = now() - p.at
			if p.t >= p.dur then
				pulse = nil
				warnGui.Enabled = false
				return
			end
			warnView.Position = view.Position
			warnView.Size = view.Size
			-- late rápido y se va apagando
			local beat = 0.55 + 0.45 * math.abs(math.sin(p.t * 9))
			local alpha = (1 - p.t / p.dur) * beat
			warnFull.Visible = false
			for i, f in edges do
				f.Visible = p.edge == nil or p.edge == i -- sin lado: los cuatro bordes
				f.BackgroundColor3 = p.color
				f.BackgroundTransparency = 1 - 0.8 * alpha
			end
		end

		function api.visual()
			drawPulse()
			local e = active
			dg.Enabled = e ~= nil and e.id == "devoradora" and not gameOver
			if dg.Enabled then
				dv.Position = view.Position
				dv.Size = view.Size
				dv.BackgroundTransparency = if e.phase == "inicio" then 1 - 0.55 * math.min(1, e.t / 1.5)
					elseif e.phase == "aparece" then 0.7 -- (que se la vea)
					else 0.45
			end
			if not e or gameOver then
				card.Parent = nil
				return
			end
			local cfg = e.cfg
			local hgt = cfg.HEIGHT * H
			local w = hgt * cfg.ASPECT
			local visible = true
			local y = hgt / 2
			local pos
			local shake = 0
			cardImg.Rotation = 0
			cardImg.ImageTransparency = 0
			if e.id == "novia" then
				y = hgt / 2 - 0.3 + math.sin(now() * 2) * 0.1
				if e.phase == "se_va" then
					cardImg.ImageTransparency = math.min(1, e.t / 0.8)
					shake = 0.3
				elseif e.light > 0 then
					shake = 0.15 * e.light
					cardImg.ImageTransparency = if math.random() < 0.25 then 0.5 else 0
				end
				pos = Vector3.new(e.x * C, y, (CY + 0.5) * C)
			elseif e.id == "colgado" then
				-- cabeza abajo, colgando y balanceándose; baja de a poco
				cardImg.Rotation = 180 + math.sin(now() * 1.7) * 8
				local k = if e.phase == "baja" then math.min(1, e.t / cfg.FALL) else 1
				-- asoma la cabeza del techo y baja (cada vez más rápido) hasta tocar el piso
				y = if e.phase == "se_va" then hgt / 2 - math.min(1, e.t / 0.25) * hgt * 0.5 else H * 0.92 * (1 - k ^ 1.4) + hgt / 2
				if e.phase == "se_va" then
					cardImg.ImageTransparency = math.clamp((e.t - 0.6) / 0.8, 0, 1)
				end
				pos = Vector3.new(e.x * C, y, (CY + 0.5) * C)
			elseif e.id == "hueco" then
				y = Config.EYE_HEIGHT * 0.7
				if e.phase == "se_va" then
					cardImg.ImageTransparency = math.min(1, e.t / 0.6)
					shake = 0.4
				elseif e.light > 0 then
					shake = 0.2
				end
				-- en la boca del hueco (no al fondo): se lo ve desde el pasillo
				pos = Vector3.new(e.x * C, y, (e.row + 0.5 + (CY - e.row) * 0.35) * C)
			elseif e.id == "oyente" then
				y = Config.EYE_HEIGHT + math.sin(now() * 1.3) * 0.15
				pos = Vector3.new(e.x * C, y, (CY + 0.5) * C)
			elseif e.id == "devoradora" then
				visible = e.phase == "aparece" and e.side ~= nil
				y = Config.EYE_HEIGHT
				pos = if visible then Vector3.new((state.x + 0.25) * C, y, (CY + 0.5 + e.side * 0.42) * C) else nil
				cardImg.ImageTransparency = if math.random() < 0.12 then 0.6 else 0
			end
			if not visible or not pos then
				card.Parent = nil
				return
			end
			setDevoradoraLook(e.id == "devoradora", cfg.IMAGE, Color3.fromRGB(200, 90, 255))
			if shake > 0 then
				pos += Vector3.new((math.random() - 0.5) * shake, (math.random() - 0.5) * shake, (math.random() - 0.5) * shake)
			end
			cardImg.Image = cfg.IMAGE
			card.Size = Vector3.new(w, hgt, 0.05)
			local camPos = camera.CFrame.Position
			card.CFrame = CFrame.lookAt(pos, Vector3.new(camPos.X, pos.Y, camPos.Z))
			-- la niebla la oscurece un poco (menos que al resto: se la ve venir)
			local fogCells = Lighting.FogEnd / C
			local d = math.abs(e.x - state.x)
			cardImg.ImageColor3 = if e.id == "novia" or e.id == "colgado" then Color3.new(1, 1, 1) else shadeFor(math.min(0.3, d / fogCells * 0.3))
			card.Parent = workspace
		end

		-- ── El susto de cada una (pantalla de muerte) ──
		function api.drawScare(go, t: number, img: ImageLabel, white: Frame, black: Frame, flash: Frame, showStatic)
			local cfg = N[go.typeId]
			img.Image = cfg.IMAGE
			img.ImageRectSize = Vector2.zero
			img.ImageRectOffset = Vector2.zero
			img.ImageColor3 = Color3.new(1, 1, 1)
			img.Rotation = 0
			img.Visible = true
			white.Visible = false
			black.Visible = false
			flash.Visible = false
			local m = math.min(viewW, viewH)
			local cx, cy = viewW / 2, viewH / 2
			local size, x, y = m, cx, cy
			if go.typeId == "novia" then
				-- viene desde el fondo, de golpe, entre destellos blancos
				local k = math.min(1, t / 0.35)
				size = m * (0.3 + 1.6 * k * k)
				white.Visible = t < 0.06 or math.random() < 0.12
				local s = 10 * (1 - math.min(1, t / 2))
				-- la cara está arriba en la imagen: se baja para que quede en el medio
				x, y = cx + (math.random() - 0.5) * s, cy + size * 0.3 + (math.random() - 0.5) * s
				showStatic(10, 0.12)
			elseif go.typeId == "colgado" then
				-- cae desde arriba cabeza abajo y se da vuelta frente a vos
				local k = math.min(1, t / 0.25)
				size = m * 1.5
				y = -size / 2 + (cy + size / 2) * k * k
				img.Rotation = if t < 0.45 then 180 else 180 * math.max(0, 1 - (t - 0.45) / 0.15)
				x = cx + (math.random() - 0.5) * 14
				flash.Visible = math.random() < 0.15
				showStatic(8, 0.1)
			elseif go.typeId == "hueco" then
				-- la sonrisa te agarra desde el costado
				local side = if (go.side or 1) < 0 then -1 else 1
				local k = math.min(1, t / 0.2)
				size = m * 1.7
				x = cx + side * (1 - k) * viewW * 0.8 + (math.random() - 0.5) * 18
				y = cy + (math.random() - 0.5) * 18
				img.Rotation = side * 12 * (1 - k) + (math.random() - 0.5) * 6
				showStatic(12, 0.15)
			elseif go.typeId == "oyente" then
				-- negro... y de golpe los ojos encima
				if t < 0.25 then
					img.Visible = false
					black.Visible = true
					black.BackgroundTransparency = 0
					showStatic(0, 0)
					return
				end
				size = m * (1.9 + (t - 0.25) * 0.2)
				x, y = cx + (math.random() - 0.5) * 6, cy + (math.random() - 0.5) * 6
				img.ImageColor3 = if math.random() < 0.3 then Color3.fromRGB(255, 120, 120) else Color3.new(1, 1, 1)
				showStatic(14, 0.15)
			elseif go.typeId == "devoradora" then
				-- la oscuridad late y la cara crece con destellos
				local k = math.min(1, t / 0.5)
				size = m * (0.6 + 1.4 * k)
				-- la cara es negra: atrás un violeta oscuro que late, así se recorta
				white.Visible = true
				white.BackgroundColor3 = Color3.fromRGB(70, 20, 100):Lerp(Color3.fromRGB(150, 60, 200), math.abs(math.sin(t * 9)))
				img.Visible = math.random() > 0.15
				flash.Visible = math.random() < 0.25
				x, y = cx + (math.random() - 0.5) * 12, cy + (math.random() - 0.5) * 12
				showStatic(10, 0.12)
			end
			local w = size * cfg.ASPECT
			img.Size = UDim2.fromOffset(w, size)
			img.Position = UDim2.fromOffset(x, y)
			-- al final se apaga en negro
			if t > cfg.SCARE_DURATION - 0.4 then
				black.Visible = true
				black.BackgroundTransparency = 1 - math.min(1, (t - (cfg.SCARE_DURATION - 0.4)) / 0.4)
			end
		end

		function api.reset()
			api.stopAll()
			pulse = nil
			for id, cfg in N do
				nextAt[id] = now() + randomBetween(cfg.COOLDOWN)
			end
			card.Parent = nil
		end

		return api
	end)()

	-- ─────────────────────────────────────────────────────────────
	-- OFERTAS CADA 500 PASOS (ventana de error para comprar con monedas)
	--   paso 500 (antes de la puerta): escudo y llave
	--   desde el paso 1500: escudo (si no lo tenés) y boost de pasos x2…x7 por 1 minuto
	-- Se cuentan los pasos caminados de verdad (casillas), no los del boost.
	-- La ventana espera a que no haya ninguna entidad cerca; mientras está
	-- abierta no se puede caminar ni aparece nada, y después hay unos segundos
	-- de gracia.
	-- ─────────────────────────────────────────────────────────────
	ofertas = (function()
		local api = {}
		local OF = Config.OFERTAS
		local win = Ventana.new(OF.SONIDO)
		local lastMark = 0 -- el último múltiplo de 500 que ya se ofreció
		local pending = nil -- un múltiplo de 500 esperando a que esté tranquilo
		local graceUntil = 0
		local current = nil -- las opciones de la ventana abierta
		local queue = {} -- boosts esperando su turno: { mult, secs }

		local boostLabel = label(view, "", 16)
		boostLabel.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
		boostLabel.TextColor3 = Color3.fromRGB(255, 214, 90)
		boostLabel.AnchorPoint = Vector2.new(1, 0)
		boostLabel.Position = UDim2.new(1, -24, 0, 90)
		boostLabel.Visible = false

		local function walked(): number
			return math.max(0, math.floor(state.x) - 1)
		end

		local function busy(): boolean
			return gameMode ~= "pasillo"
				or gameOver ~= nil
				or transition ~= nil
				or doorDoom ~= nil
				or dialogue ~= nil
				or corrMannequin ~= nil
				or sign ~= nil
				or state.hide ~= nil and state.hide ~= false
				or (countThreats ~= nil and countThreats() > 0)
		end

		local function options(mark: number)
			local list = {}
			local beforeDoor = mark < Config.SHOP_DOOR_STEP and not Corridor.doorPassed
			local function shield()
				table.insert(list, { kind = "escudo", price = OF.PRECIO.escudo, name = Config.ITEMS.escudo.name })
			end
			local function boostOf(m: number)
				table.insert(list, { kind = "boost", mult = m, price = OF.BOOST_PRICE[m] })
			end
			if beforeDoor then
				if not has("escudo") then
					shield()
				end
				if not has("llave") then
					table.insert(list, { kind = "llave", price = OF.PRECIO.llave, name = Config.ITEMS.llave.name })
				end
			else
				local m = math.clamp(math.floor(mark / OF.EVERY) - 1, 2, 7)
				if not has("escudo") then
					shield()
					boostOf(m)
				else
					-- ya tenés escudo: dos boosts para elegir
					boostOf(if m == 7 then 6 else m)
					boostOf(if m == 7 then 7 else m + 1)
				end
			end
			return list
		end

		local function optionText(o): string
			local what = if o.kind == "boost" then L("歩数 x%d・1分", o.mult) else L(o.name)
			return L("%s（%d 枚）", what, o.price)
		end

		local function lines(mark: number)
			return {
				L("エラー %d", mark),
				L("廊下があなたの硬貨を検出した。"),
				"",
				L("何か買いますか？　所持：%d 枚", coins.count),
			}
		end

		local function apply(o)
			if o.kind == "boost" then
				-- si ya había uno, queda el más fuerte y el minuto empieza de nuevo
				local m = if boost then math.max(boost.mult, o.mult) else o.mult
				boost = { mult = m, untilTime = now() + OF.BOOST_SECONDS }
				toast = { text = L("歩数 x%d！", m), untilTime = now() + 2.5 }
			else
				if not has(o.kind) then
					table.insert(inventory, o.kind)
				end
				toast = { text = L("%sを手に入れた", L(o.name)), untilTime = now() + 2.5 }
			end
			playSound(Config.MONEDAS.SOUND, 0.7, 0.8)
		end

		local function buy(i: number)
			local o = current and current.options[i]
			if not o then
				return
			end
			if coins.count < o.price then
				win.say({ L("エラー %d", current.mark), L("硬貨が足りない。"), "", L("何か買いますか？　所持：%d 枚", coins.count) })
				return
			end
			win.setBusy(true)
			task.spawn(function()
				local rem = ReplicatedStorage:FindFirstChild("Remotos")
				local fn = rem and rem:FindFirstChild("Comprar")
				local res
				if fn then
					local ok, r = pcall(function()
						return fn:InvokeServer(o.kind, o.mult)
					end)
					res = if ok and typeof(r) == "table" then r else { ok = false }
				else
					-- sin servidor (no debería pasar): se descuenta acá
					res = { ok = true, coins = coins.count - o.price }
				end
				win.setBusy(false)
				if typeof(res.coins) == "number" then
					coins.set(res.coins)
				end
				if res.ok then
					apply(o)
					win.close()
				else
					win.say({
						L("エラー %d", current and current.mark or 0),
						L(if res.reason == "pocas" then "硬貨が足りない。" else "購入できなかった。"),
					})
				end
			end)
		end

		local function openFor(mark: number)
			local list = options(mark)
			lastMark = mark
			pending = nil
			if #list == 0 then
				return
			end
			current = { mark = mark, options = list }
			local shown = {}
			for i, o in list do
				local def = o.kind ~= "boost" and Config.ITEMS[o.kind]
				shown[i] = {
					text = optionText(o),
					enabled = coins.count >= o.price,
					pic = if def then { image = Config.IMAGES[def.image] } else { badge = "x" .. o.mult },
				}
			end
			table.clear(heldLookKeys)
			win.open({ lines = lines(mark), options = shown, cancel = L("キャンセル") }, buy, function()
				current = nil
				graceUntil = now() + OF.GRACE
			end)
		end

		function api.update(dt: number)
			win.update(dt)
			if boost and not boost.paused and now() >= boost.untilTime then
				boost = nil
				local nextOne = table.remove(queue, 1)
				if nextOne then
					-- sigue el próximo de la tienda de descanso
					boost = { mult = nextOne.mult, untilTime = now() + nextOne.secs }
					toast = { text = L("歩数 x%d！", nextOne.mult), untilTime = now() + 2.5 }
				else
					toast = { text = L("ブースト終了"), untilTime = now() + 2 }
				end
			end
			-- Modo de prueba: workspace:SetAttribute("PruebaComprar", 1) -> aprieta ese botón (3 = cancelar)
			local press = workspace:GetAttribute("PruebaComprar")
			if typeof(press) == "number" then
				workspace:SetAttribute("PruebaComprar", nil)
				win.key(if press == 1 then Enum.KeyCode.One elseif press == 2 then Enum.KeyCode.Two else Enum.KeyCode.Escape)
			end
			if win.isOpen() then
				return
			end
			-- Modo de prueba: workspace:SetAttribute("PruebaMonedas", 10) -> tenés 10 monedas (solo Studio)
			local testCoins = workspace:GetAttribute("PruebaMonedas")
			if typeof(testCoins) == "number" then
				workspace:SetAttribute("PruebaMonedas", nil)
				coins.set(testCoins)
				local rem = ReplicatedStorage:FindFirstChild("Remotos")
				if rem and rem:FindFirstChild("Moneda") then
					rem.Moneda:FireServer(testCoins)
				end
			end
			-- Modo de prueba: workspace:SetAttribute("PruebaOferta", 500) -> abre la de ese paso
			local test = workspace:GetAttribute("PruebaOferta")
			if typeof(test) == "number" then
				workspace:SetAttribute("PruebaOferta", nil)
				openFor(test)
				return
			end
			local mark = math.floor(walked() / OF.EVERY) * OF.EVERY
			if mark > lastMark then
				if mark == Config.SHOP_DOOR_STEP or table.find(Config.DESCANSOS, mark) then
					lastMark = mark -- en el 1000 (y en los descansos) está la puerta: ahí no hay ventana
				else
					pending = mark
				end
			end
			if pending and not busy() then
				openFor(pending)
			end
		end

		function api.visual(show: boolean)
			boostLabel.Visible = show and boost ~= nil
			if boost then
				local secs = if boost.paused then boost.left else boost.untilTime - now()
				boostLabel.Text = string.format("x%d   %ds", boost.mult, math.max(0, math.ceil(secs)))
					.. (if #queue > 0 then string.format("   +%d", #queue) else "")
				-- late en el último cuarto
				local left = boost.untilTime - now()
				boostLabel.TextTransparency = if left < 15 and math.floor(now() * 4) % 2 == 0 then 0.5 else 0
			end
		end

		function api.isOpen(): boolean
			return win.isOpen()
		end

		function api.key(k: Enum.KeyCode): boolean
			return win.key(k)
		end

		-- no aparecen entidades con la ventana abierta ni unos segundos después
		function api.blocksSpawns(): boolean
			return win.isOpen() or now() < graceUntil
		end

		-- en la tienda el boost no corre (no se dan pasos ahí)
		function api.pause()
			if boost and not boost.paused then
				boost.paused = true
				boost.left = math.max(0, boost.untilTime - now())
			end
		end

		-- al salir de la tienda: sigue el boost que tenías y arrancan los regalados,
		-- del más fuerte al más débil, un minuto cada uno
		function api.resume(gifts: { number }?)
			if gifts and #gifts > 0 then
				local list = {}
				if boost then
					table.insert(list, { mult = boost.mult, secs = if boost.paused then boost.left else boost.untilTime - now() })
				end
				for _, q in queue do
					table.insert(list, q)
				end
				for _, m in gifts do
					table.insert(list, { mult = m, secs = OF.BOOST_SECONDS })
				end
				table.sort(list, function(a, b)
					return a.mult > b.mult
				end)
				local first = table.remove(list, 1)
				queue = list
				boost = { mult = first.mult, untilTime = now() + first.secs }
				toast = { text = L("歩数 x%d！", first.mult), untilTime = now() + 3 }
				playSound(Config.MONEDAS.SOUND, 0.7, 0.8)
				-- avisarle al servidor para que acepte los pasos de más
				task.spawn(function()
					local rem = ReplicatedStorage:FindFirstChild("Remotos")
					local fn = rem and rem:FindFirstChild("Comprar")
					if fn then
						for _, m in gifts do
							pcall(function()
								fn:InvokeServer("regalo", m)
							end)
						end
					end
				end)
			elseif boost and boost.paused then
				boost = { mult = boost.mult, untilTime = now() + boost.left }
			end
		end

		function api.reset()
			lastMark = 0
			pending = nil
			boost = nil
			queue = {}
			current = nil
			graceUntil = 0
			if win.isOpen() then
				win.close()
			end
		end

		return api
	end)()

	-- ─────────────────────────────────────────────────────────────
	-- MOVIMIENTO Y CÁMARA
	-- ─────────────────────────────────────────────────────────────
	local function startStep()
		if state.hide then
			return
		end
		if state.move or state.lookTarget ~= 0 or math.abs(state.lookOffset) > 0.01 then
			return
		end
		local nextX = math.floor(state.x) + 1
		if not Corridor.isOpen(nextX, CY) then
			return
		end
		state.move = { fromX = state.x, toX = state.x + 1, t = 0, sound = false }
		state.step += if boost then boost.mult else 1 -- el boost multiplica los pasos
	end

	local function updateLook(dt: number)
		local target = 0
		for i = #heldLookKeys, 1, -1 do
			local key = heldLookKeys[i]
			if canLook(key) then
				target = LOOK_KEYS[key].angle
				break
			end
		end
		-- Modo de prueba (solo desde la línea de comandos de Studio):
		--   workspace:SetAttribute("PruebaMirar", -math.pi/2)  -> fija hacia dónde mira
		local forced = workspace:GetAttribute("PruebaMirar")
		if typeof(forced) == "number" then
			target = forced
		end
		local hideTarget = hideLookTarget()
		if hideTarget then
			target = hideTarget
		end
		state.lookTarget = target
		local k = 1 - (1 - Config.LOOK_SMOOTH) ^ (dt * 60)
		state.lookOffset += (target - state.lookOffset) * k
		if math.abs(target - state.lookOffset) < 0.001 then
			state.lookOffset = target
		end
	end

	local function updateMove(dt: number)
		local m = state.move
		if not m then
			state.bob *= 0.82 ^ (dt * 60)
			return
		end
		m.t = math.min(1, m.t + dt / Config.STEP_TIME)
		if not m.sound and m.t >= 0.55 then
			m.sound = true
			playFootstep()
		end
		local e = m.t * m.t * (3 - 2 * m.t)
		state.x = m.fromX + (m.toX - m.fromX) * e
		state.bob = math.sin(m.t * math.pi) * Config.BOB_HEIGHT
		if m.t >= 1 then
			state.x = m.toX
			state.move = nil
		end
	end

	local function updateCamera()
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
		local yaw = state.angle + state.lookOffset
		local pos = Vector3.new(state.x * C, Config.EYE_HEIGHT + state.bob, state.y * C)
		camera.CFrame = CFrame.lookAt(pos, pos + Vector3.new(math.cos(yaw), 0, math.sin(yaw))) * events.shake()
		sky.Position = Vector3.new(pos.X, 60, pos.Z)
	end

	local function updateHud()
		stepsLabel.Text = L("%d 歩", state.step)
		local inShop = gameMode == "tienda"
		stepsLabel.Visible = not inShop
		local forward = not inShop and state.lookTarget == 0 and not state.move and not state.hide and not doorDoom
		-- (en el celu están los botones de flecha)
		leftHint.Visible = forward and canLook(Enum.KeyCode.A) and not Tactil.on()
		rightHint.Visible = forward and canLook(Enum.KeyCode.D) and not Tactil.on()
		if inShop then
			shop.prompts()
		else
			-- aviso frente a la puerta del paso 1000
			if atShopDoor() and not doorDoom then
				if doorAhead() ~= Config.DOOR_COL then
					queuePrompt("E", "休憩所に入る")
				elseif has("llave") then
					queuePrompt("E", "鍵を持っている：使って開ける")
				else
					queuePrompt("E", "扉を開ける（鍵がかかっている）")
				end
			end
			-- aviso para recoger
			local it = itemInView()
			if it then
				queuePrompt("E", L("%sを拾う", L(it.def.name)))
			end
			-- esconderse (drawRunnerHud de la web)
			if hideSideAvailable() then
				queuePrompt("C", "隠れる")
			elseif state.hide and state.hide.phase == "dentro" and not runner then
				queuePrompt("C", "隙間から出る")
			end
		end
		-- mensaje temporal (se apaga en el último medio segundo)
		-- en la tienda, debajo del reloj
		-- (debajo de los pasos, las monedas y el boost de arriba a la derecha)
		toastLabel.Position = UDim2.new(0.5, 0, 0, math.max(viewH * 0.16, if inShop then 104 else 118))
		if toast and now() < toast.untilTime then
			toastLabel.Visible = true
			toastLabel.Text = L(toast.text)
			toastLabel.TextTransparency = 1 - 0.85 * math.min(1, (toast.untilTime - now()) / 0.5)
		else
			toastLabel.Visible = false
		end
		-- (arriba del inventario, si la pantalla es angosta y tienen que subir)
		local bottomFree = viewH
		for _, sl in slots do
			if sl.frame.Visible then
				bottomFree = math.min(bottomFree, sl.frame.AbsolutePosition.Y - view.AbsolutePosition.Y - 8)
			end
		end
		flushPrompts(viewH, viewW, bottomFree)
	end

	-- ── Volver a empezar (la web recarga la página: todo de cero) ──
	local lastColumn = 1
	local function resetGame()
		gameOver = nil
		reportedSteps = 0
		ofertas.reset()
		coins.set(0) -- las monedas no se acumulan entre partidas
		shop.reset()
		shop.resetDoor()
		events.reset()
		nuevas.reset()
		pressure.skipped = 0
		Corridor.doorPassed = false
		table.clear(Corridor.restPassed)
		shopVisit = nil
		for cx, model in columns do
			model:Destroy()
			columns[cx] = nil
		end
		state.angle = 0
		state.x = 1.5
		state.lookOffset = 0
		state.lookTarget = 0
		state.step = 0
		state.move = nil
		state.bob = 0
		table.clear(inventory)
		for _, it in items do
			it.part:Destroy()
		end
		table.clear(items)
		table.clear(spawnedOnce)
		flashlight.on = false
		flashlight.intensity = 1
		flashlight.flickerUntil = 0
		hum:Stop()
		mapVisible = false
		inventoryUi.visible = true
		inventoryUi.progress = 1
		toast = nil
		destroyBobAudio()
		bob = nil
		destroyEntityAudio()
		entity = nil
		nextEntityAt = now() + randomBetween(ENT.COOLDOWN)
		state.hide = nil
		state.y = CY + 0.5
		stopRunnerAudio()
		runner = nil
		nextRunnerAt = now() + randomBetween(RUN.COOLDOWN)
		stopWatcherAudio()
		watcher = nil
		nextWatcherAt = now() + randomBetween(OBS.COOLDOWN)
		stopKidAudio()
		kid = nil
		nextKidAt = now() + randomBetween(NINO.COOLDOWN)
		table.clear(kidRolledColumns)
		stopHallucination()
		nextHalluAt = now() + randomBetween(ALU.COOLDOWN)
		stopAsaltador()
		nextAsaltAt = now() + randomBetween(ASA.COOLDOWN)
		removeCorrMannequin()
		nextCorrMannequinAt = now() + randomBetween(MAN.COOLDOWN)
		stopSign()
		nextSignAt = nil
		shieldBlock = nil
		nextBobAt = now() + randomBetween(BOB.COOLDOWN)
		updateWorld()
		updateItemSpawns()
		lastColumn = math.floor(state.x)
	end

	-- ── Menú principal (lo primero que se ve; JUGAR empieza de cero) ──
	menu = Menu.new({
		onPlay = function()
			resetGame()
		end,
		-- dónde está la vista del juego (en coordenadas de pantalla completa)
		gameView = function()
			return Vector2.new(view.Position.X.Offset, view.Position.Y.Offset), Vector2.new(viewW, viewH)
		end,
	})

	-- ── Teclado (y los botones del celular, que llaman a las mismas funciones) ──
	local function pressKey(key: Enum.KeyCode)
		if menu.isOpen() then
			return -- el menú se maneja con el mouse
		end
		if ofertas.isOpen() then
			ofertas.key(key) -- la ventana de compra se queda con el teclado
			return
		end
		if gameOver then
			if key == Enum.KeyCode.W and canRestart() then
				resetGame()
			elseif key == Enum.KeyCode.M and canRestart() then
				resetGame()
				menu.open()
			end
			return
		end
		if dialogue then
			if key == Enum.KeyCode.E or key == Enum.KeyCode.Space then
				advanceDialogue()
			elseif key == Enum.KeyCode.One or key == Enum.KeyCode.KeypadOne then
				chooseDialogue(1)
			elseif key == Enum.KeyCode.Two or key == Enum.KeyCode.KeypadTwo then
				chooseDialogue(2)
			end
			if
				key == Enum.KeyCode.E
				or key == Enum.KeyCode.Space
				or key == Enum.KeyCode.One
				or key == Enum.KeyCode.Two
				or key == Enum.KeyCode.KeypadOne
				or key == Enum.KeyCode.KeypadTwo
				or key == Enum.KeyCode.W
			then
				return
			end
		end
		if doorDoom or transition then
			return -- el final sin llave y la transición blanca no se interrumpen
		end
		if gameMode == "tienda" then
			if key == Enum.KeyCode.Tab then
				inventoryUi.visible = not inventoryUi.visible
			else
				shop.key(key)
			end
			return
		end
		if key == Enum.KeyCode.W and nuevas.blockWalk() then
			toast = { text = "動けない", untilTime = now() + 1.2 } -- la oscuridad no te deja caminar
			return
		end
		if key == Enum.KeyCode.W and corrMannequin then
			toast = { text = "道を ふさがれている", untilTime = now() + 1.5 } -- el maniquí bloquea el camino
			return
		end
		if signFreeze and (key == Enum.KeyCode.W or key == Enum.KeyCode.C or LOOK_KEYS[key]) then
			signFreeze.denied = now() -- sancionado: no te podés mover ni mirar
			return
		end
		if key == Enum.KeyCode.W and not state.hide and sign and sign.phase == "rojo" then
			signCaughtYou() -- avanzaste en rojo: no hay paso, hay sanción
			return
		end
		if key == Enum.KeyCode.C then
			if state.hide then
				exitNiche()
			else
				enterNiche()
			end
			return
		end
		if state.hide and (key == Enum.KeyCode.W or LOOK_KEYS[key]) then
			return -- escondido no se camina ni se mira a los costados
		end
		if key == Enum.KeyCode.W then
			startStep()
		elseif key == Enum.KeyCode.E then
			if not openShopDoor() then
				tryPickup()
			end
		elseif key == Enum.KeyCode.F then
			toggleFlashlight()
		elseif key == Enum.KeyCode.M then
			toggleMap()
		elseif key == Enum.KeyCode.Tab then
			inventoryUi.visible = not inventoryUi.visible
		elseif LOOK_KEYS[key] and not table.find(heldLookKeys, key) then
			table.insert(heldLookKeys, key)
		end
	end

	local function releaseKey(key: Enum.KeyCode)
		local i = table.find(heldLookKeys, key)
		if i then
			table.remove(heldLookKeys, i)
		end
	end
	virtualKeys.press = pressKey
	virtualKeys.release = releaseKey

	-- Modo de prueba: workspace:SetAttribute("PruebaHueco", 40) -> deja en "PruebaHuecoEn" el
	-- primer hueco desde esa columna y de qué lado está ("52 A")
	workspace:GetAttributeChangedSignal("PruebaHueco"):Connect(function()
		local from = workspace:GetAttribute("PruebaHueco")
		if typeof(from) ~= "number" then
			return
		end
		workspace:SetAttribute("PruebaHueco", nil)
		for cx = math.floor(from), math.floor(from) + 60 do
			for key, look in LOOK_KEYS do
				if look.row and Corridor.isOpen(cx, look.row) then
					workspace:SetAttribute("PruebaHuecoEn", string.format("%d %s", cx, key.Name))
					return
				end
			end
		end
		workspace:SetAttribute("PruebaHuecoEn", "ninguno")
	end)

	-- Modo de prueba (para grabar videos en Studio): workspace:SetAttribute("PruebaTecla", "W")
	-- toca esa tecla; "+A" la deja apretada y "-A" la suelta
	workspace:GetAttributeChangedSignal("PruebaTecla"):Connect(function()
		local v = workspace:GetAttribute("PruebaTecla")
		if typeof(v) ~= "string" or v == "" then
			return
		end
		workspace:SetAttribute("PruebaTecla", nil)
		local mode, name = string.match(v, "^([%+%-]?)(%w+)$")
		local ok, key = pcall(function()
			return (Enum.KeyCode :: any)[name]
		end)
		if not ok or not key then
			return
		end
		if mode == "+" then
			virtualKeys.held[key] = true
			pressKey(key)
		elseif mode == "-" then
			virtualKeys.held[key] = nil
			releaseKey(key)
		else
			pressKey(key)
			releaseKey(key)
		end
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode == Enum.KeyCode.Unknown then
			return
		end
		pressKey(input.KeyCode)
	end)

	UserInputService.InputEnded:Connect(function(input)
		releaseKey(input.KeyCode)
	end)

	-- ─────────────────────────────────────────────────────────────
	-- BOTONES DEL CELULAR
	-- Abajo a la izquierda: avanzar y mirar atrás. Abajo a la derecha: mirar a la
	-- izquierda y a la derecha (y arriba de esas, la linterna y el mapa si los
	-- tenés). Van sobre los costados con ojos, así no tapan el pasillo; si la
	-- pantalla no tiene costados anchos, van en las esquinas de abajo.
	-- E, C, 1/2, TAB, etc.: se toca el aviso, el diálogo o el objeto del inventario.
	-- ─────────────────────────────────────────────────────────────
	local updateTouch = (function()
		pcall(function()
			game:GetService("GuiService").TouchControlsEnabled = false -- sin el joystick de Roblox
		end)
		local gui = screenGui("Tactil", 15)
		gui.Enabled = false
		local function touchButton(text: string, key: Enum.KeyCode, image: string?)
			local b = Instance.new("TextButton")
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.AutoButtonColor = false
			b.BackgroundColor3 = Color3.fromRGB(14, 4, 4)
			b.BackgroundTransparency = 0.25
			b.Text = text
			b.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
			b.TextScaled = true
			b.TextColor3 = Color3.fromRGB(233, 225, 212)
			b.Parent = gui
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = b
			local stroke = Instance.new("UIStroke")
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Color = Color3.fromRGB(150, 18, 18)
			stroke.Thickness = 2
			stroke.Transparency = 0.2
			stroke.Parent = b
			local pad = Instance.new("UIPadding")
			for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
				(pad :: any)[side] = UDim.new(0.24, 0)
			end
			pad.Parent = b
			local icon = nil
			if image then
				b.Text = ""
				icon = Instance.new("ImageLabel")
				icon.BackgroundTransparency = 1
				icon.ScaleType = Enum.ScaleType.Fit
				icon.Size = UDim2.fromScale(1, 1)
				icon.Image = image
				Config.cropIcon(icon)
				icon.Parent = b
			end
			local down = false
			local function release()
				if down then
					down = false
					virtualKeys.held[key] = nil
					releaseKey(key)
					b.BackgroundColor3 = Color3.fromRGB(14, 4, 4)
				end
			end
			-- (el ícono de adentro también recibe el toque: se escucha en los dos)
			for _, target in { b, icon } do
				target.InputBegan:Connect(function(input)
					if (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) and not down then
						down = true
						virtualKeys.held[key] = true
						b.BackgroundColor3 = Color3.fromRGB(110, 10, 10)
						pressKey(key)
					end
				end)
				target.InputEnded:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
						release()
					end
				end)
			end
			return { button = b, release = release, icon = icon }
		end
		local forward = touchButton("▲", Enum.KeyCode.W)
		local back = touchButton("▼", Enum.KeyCode.S)
		local left = touchButton("◄", Enum.KeyCode.A)
		local right = touchButton("►", Enum.KeyCode.D)
		local lamp = touchButton("", Enum.KeyCode.F, Config.IMAGES[Config.ITEMS.linterna.image])
		local map = touchButton("", Enum.KeyCode.M, Config.IMAGES[Config.ITEMS.mapa.image])
		local all = { forward, back, left, right, lamp, map }

		local function place(t, x: number, y: number, size: number)
			t.button.Position = UDim2.fromOffset(x, y)
			t.button.Size = UDim2.fromOffset(size, size)
		end

		return function()
			local on = Tactil.on() and not menu.isOpen() and not gameOver and not ofertas.isOpen() and not transition
			gui.Enabled = on
			if not on then
				for _, t in all do
					t.release() -- que no quede ninguna "apretada"
				end
				return
			end
			local vp = screenLayout.size
			lamp.button.Visible = has("linterna") and gameMode == "pasillo"
			map.button.Visible = (has("mapa") or has("mapaPlus")) and gameMode == "pasillo"
			lamp.button.BackgroundColor3 = if flashlight.on then Color3.fromRGB(90, 70, 20) else Color3.fromRGB(14, 4, 4)
			map.button.BackgroundColor3 = if mapVisible then Color3.fromRGB(90, 70, 20) else Color3.fromRGB(14, 4, 4)
			if screenLayout.portrait then
				-- vertical: todo en la franja de abajo, en dos filas
				local size = screenLayout.button
				local gap = size * 0.18
				local margin = math.max(14, size * 0.3)
				local yLow = vp.Y - screenLayout.safeBottom - margin - size / 2
				local yHigh = yLow - size - gap
				place(forward, margin + size / 2, yHigh, size)
				place(back, margin + size / 2, yLow, size)
				place(left, vp.X - margin - size * 1.5 - gap, yLow, size)
				place(right, vp.X - margin - size / 2, yLow, size)
				local small = size * 0.8
				place(lamp, vp.X - margin - size * 1.5 - gap, yHigh, small)
				place(map, vp.X - margin - size / 2, yHigh, small)
				return
			end
			local side = (vp.X - viewW) / 2
			local wide = side >= 110 -- ¿hay costados (con ojos) para poner los botones?
			local size = if wide then math.clamp(math.min(side * 0.42, vp.Y * 0.2), 52, 96) else math.clamp(vp.Y * 0.12, 48, 80)
			local gap = size * 0.18
			local margin = math.max(14, size * 0.3)
			local yLow = vp.Y - margin - size / 2
			-- izquierda: avanzar arriba, mirar atrás abajo
			local lx = if wide then side / 2 else margin + size / 2
			place(forward, lx, yLow - size - gap, size)
			place(back, lx, yLow, size)
			-- derecha: ◄ ►, y arriba linterna y mapa
			local rc = if wide then vp.X - side / 2 else vp.X - margin - size - gap / 2
			place(left, rc - size / 2 - gap / 2, yLow, size)
			place(right, rc + size / 2 + gap / 2, yLow, size)
			local small = size * 0.8
			local yTop = yLow - size / 2 - gap - small / 2
			place(lamp, rc - size / 2 - gap / 2, yTop, small)
			place(map, rc + size / 2 + gap / 2, yTop, small)
			-- (en la tienda ▲▼ caminan y ◄ ► giran mientras se mantienen apretados)
		end
	end)()

	-- ── Bucle principal ──
	updateWorld()
	updateItemSpawns()
	lastColumn = math.floor(state.x)
	RunService.RenderStepped:Connect(function(dt)
		updateTouch()
		applyBobAudio(dt)
		applyEntityAudio(dt)
		applyWatcherAudio(dt)
		applyRunnerAudio(dt)
		leftEar.CFrame = camera.CFrame * CFrame.new(-4, 0, 0)
		-- Con el menú abierto el pasillo se ve quieto detrás
		menu.update(dt) -- (también cerrado: así el ambiente del menú se apaga despacio)
		if menu.isOpen() then
			-- se apagan las otras pantallas del juego (avisos, diálogos, HUD)
			for _, g in player.PlayerGui:GetChildren() do
				if (g:IsA("ScreenGui") or g:GetAttribute("CapaDePantalla")) and g.Name ~= "Menu" and g.Name ~= "Oscuridad" and g.Name ~= "Marco"
					and g ~= screenMeasure and g ~= safeProbe and g.Enabled then
					g.Enabled = false
					g:SetAttribute("ApagadaPorMenu", true)
				end
			end
			layoutScreen()
			updateCamera()
			updateLighting()
			return
		end
		for _, g in player.PlayerGui:GetChildren() do
			if g:GetAttribute("ApagadaPorMenu") then
				g:SetAttribute("ApagadaPorMenu", nil)
				g.Enabled = true
			end
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaReiniciar", true) -> vuelve a empezar
		if workspace:GetAttribute("PruebaReiniciar") then
			workspace:SetAttribute("PruebaReiniciar", nil)
			resetGame()
		end
		if gameOver then
			layoutScreen()
			updateBobVisual()
			updateEntityVisual()
			updateWatcherVisual()
			updateRunnerVisual()
			updateKidVisual()
			updateHallucinationVisual()
			updateAsaltadorVisual()
			updateCorrMannequinVisual()
			updateDialogueVisual()
			updateSignVisual()
			updateShieldVisual()
			updateDoorOverlay()
			shop.visual()
			events.update(dt)
			nuevas.visual()
			coins.visual(false)
			ofertas.visual(false)
			updateGameOver()
			return
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaIr", 40) -> salta a la columna 40
		local go = workspace:GetAttribute("PruebaIr")
		if typeof(go) == "number" then
			workspace:SetAttribute("PruebaIr", nil)
			state.move = nil
			state.x = math.floor(go) + 0.5
			state.step = math.floor(go) - 1
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaPuerta", true) -> el pasillo sigue
		-- después de la puerta del paso 1000 (hasta que la tienda esté en Roblox)
		if workspace:GetAttribute("PruebaPuerta") then
			workspace:SetAttribute("PruebaPuerta", nil)
			Corridor.doorPassed = true
			for cx, model in columns do
				model:Destroy()
				columns[cx] = nil
			end
			updateWorld()
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaLinterna", true/false) -> prende o apaga la linterna
		local lampTest = workspace:GetAttribute("PruebaLinterna")
		if typeof(lampTest) == "boolean" then
			workspace:SetAttribute("PruebaLinterna", nil)
			if lampTest ~= flashlight.on then
				toggleFlashlight()
			end
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaDar", "linterna") -> te da ese objeto
		local give = workspace:GetAttribute("PruebaDar")
		if typeof(give) == "string" then
			workspace:SetAttribute("PruebaDar", nil)
			if Config.ITEMS[give] and not has(give) then
				table.insert(inventory, give)
			end
		end
		-- Modo de prueba: workspace:SetAttribute("PruebaTienda", true) -> entrás a la tienda
		if workspace:GetAttribute("PruebaTienda") then
			workspace:SetAttribute("PruebaTienda", nil)
			if gameMode == "pasillo" and not transition then
				transition = { kind = "entrar", phase = "blanco", t = 0 }
			end
		end
		if gameMode == "tienda" then
			updateTransition(dt)
			shop.update(dt)
			updateDialogue(dt)
			layoutScreen()
			shop.camera()
			shop.visual()
			updateDialogueVisual()
			updateDoorOverlay()
			darkGui.Enabled = false
			updateHud()
			updateInventory(dt)
			mapPanel.Visible = false
			events.update(dt)
			coins.visual(true)
			ofertas.visual(gameMode == "pasillo")
			return
		end
		events.test()
		-- Modo de prueba: workspace:SetAttribute("PruebaSusto", "muneca") -> ese susto ya
		-- ("ojo" = Bob, "muneca", "sombra" = Boba, "corredor", "asaltador")
		local scareTest = workspace:GetAttribute("PruebaSusto")
		if typeof(scareTest) == "string" then
			workspace:SetAttribute("PruebaSusto", nil)
			killPlayer(scareTest, true)
		end
		updateDoorDoom(dt)
		updateTransition(dt)
		if gameMode == "tienda" then
			return -- se acaba de entrar a la tienda (se dibuja desde el próximo cuadro)
		end
		if gameOver then
			updateGameOver()
			return -- el Corredor te atrapó en el final sin llave
		end
		local cinematic = corrMannequin ~= nil and corrMannequin.phase == "zoom"
		if not cinematic then
			updateLook(dt)
			updateMove(dt)
		end
		updateHide(dt)
		updateDialogue(dt)
		updateFlashlight(dt)
		local col = math.floor(state.x)
		if col ~= lastColumn then
			lastColumn = col
			updateWorld()
			updateItemSpawns()
		end
		if state.step - reportedSteps >= 25 then
			reportedSteps = state.step
			menu.reportSteps(state.step) -- por si salís del juego a mitad de partida
		end
		layoutScreen()
		updateCamera()
		updateBob(dt)
		if not gameOver then
			updateEntities(dt)
		end
		if not gameOver then
			updateWatcher(dt)
			updateRunner(dt)
			updateKid(dt)
			updateHallucination(dt)
			updateCorrMannequin(dt)
			updateSign(dt)
		end
		if not gameOver then
			updateAsaltador(dt)
			nuevas.update(dt)
			ofertas.update(dt)
			updateNichePressure()
		end
		if gameOver then
			return -- te atrapó este mismo cuadro
		end
		updateItemVisuals()
		updateBobVisual()
		updateEntityVisual()
		updateWatcherVisual()
		updateRunnerVisual()
		updateKidVisual()
		updateHallucinationVisual()
		updateAsaltadorVisual()
		updateCorrMannequinVisual()
		updateDialogueVisual()
		updateSignVisual()
		updateShieldVisual()
		updateDoorVisual()
		updateDoorOverlay()
		shop.visual()
		nuevas.visual()
		updateLighting()
		updateHud()
		updateInventory(dt)
		updateMinimap()
		events.update(dt)
		coins.visual(true)
		ofertas.visual(gameMode == "pasillo")
		updateGameOver()
	end)
end)()
