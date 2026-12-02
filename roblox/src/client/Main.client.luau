-- ─────────────────────────────────────────────────────────────
-- NIGHT RUNNER (Roblox)
--   Parte 1: el pasillo, caminar (W) y mirar (S / A / D)
--   Parte 2: la linterna (F), objetos de los huecos (E), inventario (TAB) y mapa (M)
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

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Corridor = require(Shared:WaitForChild("Corridor"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local C = Config.CELL
local CY = Config.CORRIDOR_Y
local UI_FONT = Font.fromName("RobotoMono")

-- Sin la interfaz de Roblox (lista de jugadores, chat, etc.)
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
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

local function canLook(key: Enum.KeyCode): boolean
	local look = LOOK_KEYS[key]
	if look.row == nil then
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
			makePart(model, Vector3.new(C, Config.WALL_HEIGHT, C), Vector3.new(x, Config.WALL_HEIGHT / 2, z), Config.COLORS.Puerta)
		else
			local touches = Corridor.tileAt(cx, cy - 1) == "."
				or Corridor.tileAt(cx, cy + 1) == "."
				or Corridor.tileAt(cx - 1, cy) == "."
				or Corridor.tileAt(cx + 1, cy) == "."
			if touches then
				local color = if cy == CY - 1 or cy == CY + 1 then Config.COLORS.ParedCostado else Config.COLORS.Pared
				local wall = makePart(model, Vector3.new(C, Config.WALL_HEIGHT, C), Vector3.new(x, Config.WALL_HEIGHT / 2, z), color)
				decorateWall(wall, cx, cy)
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

local function toggleFlashlight()
	if not has("linterna") then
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
		if not has(itemType) and not waiting then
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
	elseif itemType == "mapa" then
		playSfx("mapaLevantar")
		playSfx("mapaManipular", 0.1, 0.8)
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
	local hint = if it.def.hint then "（" .. it.def.hint .. "）" else ""
	toast = { text = it.def.name .. "を拾った" .. hint, untilTime = now() + 3 }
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
	return has("mapa")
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
local function screenGui(name: string, order: number): ScreenGui
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.IgnoreGuiInset = true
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
local beam = Instance.new("ImageLabel")
beam.BackgroundTransparency = 1
beam.Image = Config.IMAGES.Haz
beam.ImageColor3 = BLACK
beam.ImageTransparency = 1 - outsideDark
beam.AnchorPoint = Vector2.new(0.5, 0.5)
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
	l.Text = text
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.Parent = parent
	return l
end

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
toastLabel.AnchorPoint = Vector2.new(0.5, 0.5)
toastLabel.Position = UDim2.fromScale(0.5, 0.18)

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
	promptBoxes[i] = { box = box, keyBox = keyBox, keyText = keyText, text = text }
end
local function flushPrompts(viewH: number)
	local y = viewH * 0.93
	for i, b in promptBoxes do
		local p = promptQueue[i]
		if p then
			b.box.Visible = true
			b.box.Position = UDim2.new(0.5, 0, 0, y)
			b.keyBox.Visible = p.key ~= nil
			b.keyText.Text = p.key or ""
			b.text.Text = p.text
			y -= 36
		else
			b.box.Visible = false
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
	slots[i] = { frame = s, icon = icon, key = keyL, state = stateL }
	return slots[i]
end
local tabTab = frame(view, Color3.fromRGB(8, 2, 2), 0.25)
tabTab.Size = UDim2.fromOffset(40, 46)
do
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(120, 10, 10)
	stroke.Transparency = 0.4
	stroke.Parent = tabTab
	local l = label(tabTab, "TAB\n▸", 11)
	l.FontFace = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
	l.AutomaticSize = Enum.AutomaticSize.None
	l.Size = UDim2.fromScale(1, 1)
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
	for i, itemType in inventory do
		local s = getSlot(i)
		local loc = math.clamp(inventoryUi.progress * span - (i - 1) * stagger, 0, 1)
		s.frame.Visible = loc > 0
		local shown = if inventoryUi.visible then easeOutBack(loc) else easeInCubic(loc)
		s.frame.Position = UDim2.new(0, 24 - (1 - shown) * 200, 1, -70 - (i - 1) * 56)
		local def = Config.ITEMS[itemType]
		s.icon.Image = Config.IMAGES[def.image]
		s.key.Text = def.key or ""
		local on = (itemType == "linterna" and flashlight.on) or (itemType == "mapa" and mapVisible)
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
local MINIMAP_COLS = 24
local MINIMAP_BEHIND = 6
local minimapSize = 160
local mcell = minimapSize / MINIMAP_COLS
local mapPanel = frame(view, BLACK, 0.58)
mapPanel.Position = UDim2.fromOffset(20, 20)
mapPanel.Size = UDim2.fromOffset(minimapSize + 18, Config.MAP_H * mcell + 18)
local mapCells = {}
for y = 0, Config.MAP_H - 1 do
	for i = 0, MINIMAP_COLS - 1 do
		local f = frame(mapPanel, BLACK, 0)
		f.Position = UDim2.fromOffset(8 + i * mcell, 8 + y * mcell)
		f.Size = UDim2.fromOffset(mcell - 1, mcell - 1)
		mapCells[y * MINIMAP_COLS + i] = f
	end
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
local meDot = dot(Color3.fromRGB(255, 77, 77), 8)
local meLine = frame(mapPanel, Color3.fromRGB(255, 77, 77), 0)
meLine.AnchorPoint = Vector2.new(0.5, 0.5)
meLine.Size = UDim2.fromOffset(12, 1)
meLine.ZIndex = 3
local itemDots = {}

local function updateMinimap()
	mapPanel.Visible = mapVisible and hasAnyMap()
	if not mapPanel.Visible then
		return
	end
	local startCol = math.floor(state.x) - MINIMAP_BEHIND
	for y = 0, Config.MAP_H - 1 do
		for i = 0, MINIMAP_COLS - 1 do
			local tile = Corridor.tileAt(startCol + i, y)
			mapCells[y * MINIMAP_COLS + i].BackgroundColor3 = if tile == "#"
				then Color3.fromRGB(223, 228, 220)
				elseif tile == "D" then Color3.fromRGB(200, 135, 58)
				else Color3.fromRGB(17, 22, 18)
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
	-- vos y hacia dónde mirás
	local px = 8 + (state.x - startCol) * mcell
	local py = 8 + state.y * mcell
	meDot.Position = UDim2.fromOffset(px, py)
	local a = state.angle + state.lookOffset
	meLine.Position = UDim2.fromOffset(px + math.cos(a) * 6, py + math.sin(a) * 6)
	meLine.Rotation = math.deg(a)
end

-- ── Ubicar la zona 4:3, el campo de visión y la luz ──
local viewW, viewH = 800, 600
local function layoutScreen()
	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	local aspect = vp.X / vp.Y
	local tanH = math.tan(math.rad(Config.HORIZONTAL_FOV / 2))
	local tanV = tanH / Config.SCREEN_ASPECT
	local w, h
	if aspect >= Config.SCREEN_ASPECT then
		h = vp.Y
		w = h * Config.SCREEN_ASPECT
		camera.FieldOfView = math.deg(2 * math.atan(tanV))
		bars[1].Position = UDim2.fromOffset(0, 0)
		bars[1].Size = UDim2.fromOffset((vp.X - w) / 2, vp.Y)
		bars[2].Position = UDim2.fromOffset((vp.X + w) / 2, 0)
		bars[2].Size = UDim2.fromOffset((vp.X - w) / 2, vp.Y)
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
	local pos = UDim2.fromOffset((vp.X - w) / 2, (vp.Y - h) / 2)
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
	Lighting.FogEnd = (Config.FOG_CELLS + (if on then Config.FLASHLIGHT_FOG_BONUS * flashlight.intensity else 0)) * C
	if not on then
		return
	end
	local i = flashlight.intensity
	-- el haz se mueve un poco al caminar (como la web: 60% del balanceo)
	local cx = viewW / 2
	local cy = viewH / 2 + (state.bob / Config.BOB_HEIGHT) * 8 * (viewH / 450) * 0.6
	local r = math.min(viewW, viewH) * Config.FLASHLIGHT_RADIUS * (0.9 + 0.1 * i)
	beam.Position = UDim2.fromOffset(cx, cy)
	beam.Size = UDim2.fromOffset(r * 2, r * 2)
	warm.Position = beam.Position
	warm.Size = beam.Size
	warm.ImageTransparency = 1 - 0.12 * i
	flickerDark.BackgroundTransparency = 1 - (1 - i) * outsideDark
	-- afuera del círculo: arriba, abajo, izquierda y derecha
	-- (se superponen un píxel con el círculo para que no quede una rendija clara)
	local l, t, rr, b = cx - r + 1, cy - r + 1, cx + r - 1, cy + r - 1
	beamOut[1].Position = UDim2.fromOffset(0, 0)
	beamOut[1].Size = UDim2.fromOffset(viewW, math.max(0, t))
	beamOut[2].Position = UDim2.fromOffset(0, b)
	beamOut[2].Size = UDim2.fromOffset(viewW, math.max(0, viewH - b))
	beamOut[3].Position = UDim2.fromOffset(0, t)
	beamOut[3].Size = UDim2.fromOffset(math.max(0, l), r * 2)
	beamOut[4].Position = UDim2.fromOffset(rr, t)
	beamOut[4].Size = UDim2.fromOffset(math.max(0, viewW - rr), r * 2)
end

-- ─────────────────────────────────────────────────────────────
-- MOVIMIENTO Y CÁMARA
-- ─────────────────────────────────────────────────────────────
local function startStep()
	if state.move or state.lookTarget ~= 0 or math.abs(state.lookOffset) > 0.01 then
		return
	end
	local nextX = math.floor(state.x) + 1
	if not Corridor.isOpen(nextX, CY) then
		return
	end
	state.move = { fromX = state.x, toX = state.x + 1, t = 0, sound = false }
	state.step += 1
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
	camera.CFrame = CFrame.lookAt(pos, pos + Vector3.new(math.cos(yaw), 0, math.sin(yaw)))
	sky.Position = Vector3.new(pos.X, 60, pos.Z)
end

local function updateHud()
	stepsLabel.Text = string.format("%d 歩", state.step)
	local forward = state.lookTarget == 0 and not state.move
	leftHint.Visible = forward and canLook(Enum.KeyCode.A)
	rightHint.Visible = forward and canLook(Enum.KeyCode.D)
	-- aviso para recoger
	local it = itemInView()
	if it then
		queuePrompt("E", it.def.name .. "を拾う")
	end
	-- mensaje temporal (se apaga en el último medio segundo)
	if toast and now() < toast.untilTime then
		toastLabel.Visible = true
		toastLabel.Text = toast.text
		toastLabel.TextTransparency = 1 - 0.85 * math.min(1, (toast.untilTime - now()) / 0.5)
	else
		toastLabel.Visible = false
	end
	flushPrompts(viewH)
end

-- ── Teclado ──
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.W then
		startStep()
	elseif key == Enum.KeyCode.E then
		tryPickup()
	elseif key == Enum.KeyCode.F then
		toggleFlashlight()
	elseif key == Enum.KeyCode.M then
		toggleMap()
	elseif key == Enum.KeyCode.Tab then
		inventoryUi.visible = not inventoryUi.visible
	elseif LOOK_KEYS[key] and not table.find(heldLookKeys, key) then
		table.insert(heldLookKeys, key)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	local i = table.find(heldLookKeys, input.KeyCode)
	if i then
		table.remove(heldLookKeys, i)
	end
end)

-- ── Bucle principal ──
updateWorld()
updateItemSpawns()
local lastColumn = math.floor(state.x)
RunService.RenderStepped:Connect(function(dt)
	-- Modo de prueba: workspace:SetAttribute("PruebaIr", 40) -> salta a la columna 40
	local go = workspace:GetAttribute("PruebaIr")
	if typeof(go) == "number" then
		workspace:SetAttribute("PruebaIr", nil)
		state.move = nil
		state.x = math.floor(go) + 0.5
		state.step = math.floor(go) - 1
	end
	updateLook(dt)
	updateMove(dt)
	updateFlashlight(dt)
	local col = math.floor(state.x)
	if col ~= lastColumn then
		lastColumn = col
		updateWorld()
		updateItemSpawns()
	end
	layoutScreen()
	updateCamera()
	updateItemVisuals()
	updateLighting()
	updateHud()
	updateInventory(dt)
	updateMinimap()
end)
