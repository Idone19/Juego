-- ─────────────────────────────────────────────────────────────
-- PANTALLA EN EL MUNDO
-- Las capturas de Roblox (fotos y videos para Momentos) no graban la interfaz
-- normal (ScreenGui) ni las SurfaceGui "siempre encima" (AlwaysOnTop). Por eso
-- TODA la interfaz del juego (oscuridad, linterna, HUD, menú, botones, sustos,
-- muerte, tienda...) se DIBUJA en una lámina invisible pegada delante de la
-- cámara: para el jugador se ve igual que una pantalla, pero Roblox la graba
-- como parte del mundo. Probado con capturas reales de CaptureService en Studio.
--
-- · La lámina cubre la pantalla entera (sus esquinas salen de la cámara misma),
--   en horizontal y en vertical, incluida la zona de la muesca.
-- · Va casi pegada a la cámara (apenas pasando el plano cercano, 0.1): así ninguna
--   pared ni objeto se mete entre la cámara y la interfaz al girar o mirar atrás.
-- · Los toques y clics NO van a la lámina (en el celular se pierden): cada botón
--   tiene un gemelo invisible en una ScreenGui normal, justo encima, que recibe el
--   toque como cualquier botón de Roblox. Ese gemelo no se ve ni sale en capturas.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local playerGui = player:WaitForChild("PlayerGui")

local Pantalla = {}

-- studs delante de la cámara: apenas pasando el plano cercano (0.1)
local DIST = 0.115

-- (se sigue usando para medir la zona segura del teléfono)
local measure = Instance.new("ScreenGui")
measure.Name = "MedidaPantalla"
measure.IgnoreGuiInset = true
measure.ScreenInsets = Enum.ScreenInsets.None
measure.ResetOnSpawn = false
measure.Parent = playerGui
Pantalla.measure = measure

-- los gemelos invisibles de los botones (para tocar y clickear)
local touchGui = Instance.new("ScreenGui")
touchGui.Name = "ToquesPantalla"
touchGui.IgnoreGuiInset = true
touchGui.ScreenInsets = Enum.ScreenInsets.None
touchGui.ZIndexBehavior = Enum.ZIndexBehavior.Global
touchGui.DisplayOrder = 100
touchGui.ResetOnSpawn = false
touchGui.Parent = playerGui
Pantalla.touchGui = touchGui

local sheet = Instance.new("Part")
sheet.Name = "PantallaMundo"
sheet.Anchored = true
sheet.CanCollide = false
sheet.CanTouch = false
sheet.CanQuery = false -- (nadie la clickea: los toques van a los gemelos)
sheet.CastShadow = false
sheet.Transparency = 1
sheet.Size = Vector3.new(1, 1, 0.001)
sheet.Parent = camera
Pantalla.sheet = sheet

local guis: { SurfaceGui } = {}

-- el tamaño de la interfaz = la pantalla entera (Roblox dibuja el mundo también
-- detrás de la muesca y la barra de inicio, aunque la "vista" de la cámara sea menor)
function Pantalla.size(): Vector2
	local s = measure.AbsoluteSize
	if s.X <= 0 or s.Y <= 0 then
		s = camera.ViewportSize
	end
	if s.X <= 0 or s.Y <= 0 then
		s = Vector2.new(800, 600)
	end
	return s
end

-- dónde empieza la pantalla, en coordenadas de ScreenGui (las de los toques)
function Pantalla.origin(): Vector2
	return measure.AbsolutePosition
end

local function place()
	local vp = Pantalla.size()
	local cf = camera.CFrame
	-- (coordenadas de ScreenGui -> de la vista de la cámara: se suma la barra de arriba)
	local o = measure.AbsolutePosition + GuiService:GetGuiInset()
	local function corner(px: number, py: number): Vector3?
		local dir = cf:VectorToObjectSpace(camera:ViewportPointToRay(px, py, 0).Direction)
		if dir.Z > -1e-4 then
			return nil
		end
		return dir * (DIST / -dir.Z)
	end
	local tl = corner(o.X, o.Y)
	local br = corner(o.X + vp.X, o.Y + vp.Y)
	if not tl or not br then
		return
	end
	local w, h = math.abs(br.X - tl.X), math.abs(br.Y - tl.Y)
	if w <= 0 or h <= 0 then
		return
	end
	sheet.Size = Vector3.new(w, h, 0.001)
	sheet.CFrame = cf * CFrame.new((tl.X + br.X) / 2, (tl.Y + br.Y) / 2, -DIST)
	for _, g in guis do
		if g.CanvasSize ~= vp then
			g.CanvasSize = vp
		end
	end
end
Pantalla.place = place
camera:GetPropertyChangedSignal("CFrame"):Connect(place)
camera:GetPropertyChangedSignal("FieldOfView"):Connect(place)
camera:GetPropertyChangedSignal("ViewportSize"):Connect(place)
measure:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
measure:GetPropertyChangedSignal("AbsolutePosition"):Connect(place)

-- una capa de pantalla (reemplaza a un ScreenGui; order es como DisplayOrder)
function Pantalla.gui(name: string, order: number): SurfaceGui
	local g = Instance.new("SurfaceGui")
	g.Name = name
	g.Adornee = sheet
	g.Face = Enum.NormalId.Back -- (la cara que mira a la cámara)
	g.AlwaysOnTop = false -- (con AlwaysOnTop las capturas de Roblox no la graban)
	g.LightInfluence = 0
	g.Brightness = 1.2 -- (en el mundo los colores salen un poco más apagados que en pantalla)
	g.MaxDistance = 0
	g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	g.CanvasSize = Pantalla.size()
	g.ZOffset = order
	g.ClipsDescendants = true
	g.ResetOnSpawn = false
	g.Active = false
	g:SetAttribute("CapaDePantalla", true)
	g.Parent = playerGui
	table.insert(guis, g)
	place()
	return g
end

-- ── Gemelos invisibles ──
type Twin = { button: GuiObject, proxy: GuiObject, fn: (() -> ())?, down: (() -> ())?, up: (() -> ())?, last: number, scroll: boolean? }
local twins: { Twin } = {}
local holding: { [InputObject]: Twin } = {}

local function isPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
end

local function twinFor(button: GuiObject, proxyClass: string?): Twin
	local proxy = Instance.new(proxyClass or "TextButton") :: any
	proxy.Name = button.Name
	proxy.BackgroundTransparency = 1
	proxy.BorderSizePixel = 0
	proxy.Visible = false
	if proxy:IsA("TextButton") then
		proxy.Text = ""
		proxy.AutoButtonColor = false
	end
	proxy.Parent = touchGui
	local t: Twin = { button = button, proxy = proxy, last = 0 }
	table.insert(twins, t)
	button.Destroying:Connect(function()
		local i = table.find(twins, t)
		if i then
			table.remove(twins, i)
		end
		for input, h in holding do
			if h == t then
				holding[input] = nil
				if t.up then
					t.up()
				end
			end
		end
		proxy:Destroy()
	end)
	return t
end

-- tocar o clickear un botón de la lámina
function Pantalla.onTap(button: GuiObject, fn: () -> ())
	local t = twinFor(button)
	t.fn = fn
	t.proxy.InputBegan:Connect(function(input)
		if isPress(input) and os.clock() - t.last > 0.25 then
			t.last = os.clock()
			fn()
		end
	end)
end

-- botón que se mantiene apretado (▲ ▼ ◄ ► ...): onDown al apoyar, onUp al soltar
function Pantalla.onHold(button: GuiObject, onDown: () -> (), onUp: () -> ())
	local t = twinFor(button)
	t.down, t.up = onDown, onUp
	t.proxy.InputBegan:Connect(function(input)
		if isPress(input) and not holding[input] then
			holding[input] = t
			onDown()
		end
	end)
	t.proxy.InputEnded:Connect(function(input)
		if isPress(input) then
			for i, h in holding do
				if h == t and (i == input or i.UserInputType == input.UserInputType) then
					holding[i] = nil
					onUp()
				end
			end
		end
	end)
end

-- el mouse encima de un botón (para marcar la opción en los menús)
function Pantalla.onHover(button: GuiObject, fn: () -> ())
	for _, t in twins do
		if t.button == button then
			t.proxy.MouseEnter:Connect(fn)
			return
		end
	end
	local t = twinFor(button)
	t.proxy.MouseEnter:Connect(fn)
end

-- una lista que se desliza (la rueda o el dedo mueven al gemelo; la lámina lo copia)
function Pantalla.onScroll(scroll: ScrollingFrame)
	local t = twinFor(scroll, "ScrollingFrame")
	local proxy = t.proxy :: ScrollingFrame
	proxy.ScrollBarImageTransparency = 1
	proxy.ScrollBarThickness = 0
	proxy.ScrollingDirection = scroll.ScrollingDirection
	t.scroll = true
end

-- al levantar el dedo (o soltar el clic) se suelta el botón que tenía apretado
local function lift(input: InputObject)
	local t = holding[input]
	if t then
		holding[input] = nil
		if t.up then
			t.up()
		end
	end
	-- (por si el aviso de "soltó" llega con otro objeto: se sueltan los toques ya terminados)
	for i, h in holding do
		if i.UserInputState == Enum.UserInputState.End or i.UserInputState == Enum.UserInputState.Cancel then
			holding[i] = nil
			if h.up then
				h.up()
			end
		end
	end
end
UserInputService.InputEnded:Connect(lift)
UserInputService.TouchEnded:Connect(function(input)
	lift(input)
end)

-- ¿se ve de verdad? (él, todos sus padres y su capa)
local function shown(obj: Instance): (boolean, number)
	local o: Instance? = obj
	while o do
		if o:IsA("GuiObject") and not o.Visible then
			return false, 0
		elseif o:IsA("SurfaceGui") then
			return o.Enabled, o.ZOffset
		end
		o = o.Parent
	end
	return false, 0
end

-- cada cuadro, cada gemelo se pone justo encima de su botón (y se apaga si no se ve)
local lastSize, lastPos = Vector2.zero, Vector2.zero
RunService.RenderStepped:Connect(function()
	-- al girar el celular (o cambiar la ventana) la medida de la pantalla llega un
	-- instante después: se revisa cada cuadro para que la lámina nunca quede vieja
	local size, pos = Pantalla.size(), measure.AbsolutePosition
	if size ~= lastSize or pos ~= lastPos then
		lastSize, lastPos = size, pos
		place()
	end
	for i, h in holding do
		if i.UserInputState == Enum.UserInputState.End or i.UserInputState == Enum.UserInputState.Cancel then
			holding[i] = nil
			if h.up then
				h.up()
			end
		end
	end
	local offset = Pantalla.origin() - touchGui.AbsolutePosition
	for _, t in twins do
		local b, proxy = t.button, t.proxy :: any
		local ok, layer = shown(b)
		if ok then
			local a, s = b.AbsolutePosition, b.AbsoluteSize
			proxy.Position = UDim2.fromOffset(a.X + offset.X, a.Y + offset.Y)
			proxy.Size = UDim2.fromOffset(s.X, s.Y)
			proxy.ZIndex = layer * 50 + math.clamp(b.ZIndex, 0, 49)
			if t.scroll then
				local sf = b :: ScrollingFrame
				local canvas = sf.AbsoluteCanvasSize
				proxy.CanvasSize = UDim2.fromOffset(canvas.X, canvas.Y)
				sf.CanvasPosition = proxy.CanvasPosition
				proxy.ZIndex = layer * 50 -- (debajo de los botones de su capa)
			end
		elseif t.scroll then
			proxy.CanvasPosition = (b :: ScrollingFrame).CanvasPosition
		end
		if proxy.Visible ~= ok then
			proxy.Visible = ok
			if not ok then
				for input, h in holding do
					if h == t then
						holding[input] = nil
						if t.up then
							t.up()
						end
					end
				end
			end
		end
	end
end)

return Pantalla
