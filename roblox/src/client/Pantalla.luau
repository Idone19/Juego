-- ─────────────────────────────────────────────────────────────
-- PANTALLA EN EL MUNDO
-- Las capturas de Roblox (fotos y videos para Momentos) no graban la interfaz
-- normal (ScreenGui) ni las SurfaceGui "siempre encima" (AlwaysOnTop). Por eso
-- TODA la interfaz del juego (oscuridad, linterna, HUD, menú, botones, sustos,
-- muerte, tienda...) se dibuja en una lámina invisible pegada delante de la
-- cámara: para el jugador se ve igual que una pantalla, pero Roblox la graba
-- como parte del mundo. Los toques y clics funcionan igual (SurfaceGui en
-- PlayerGui con Adornee). Probado con capturas reales de CaptureService en Studio.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Pantalla = {}

-- studs delante de la cámara. Cerca para que nada del pasillo quede en el medio,
-- pero no pegada al plano cercano (0.1): los clics y toques salen desde ahí y no
-- detectan algo que está casi encima
local DIST = 0.5

-- mide el tamaño real de la pantalla entera (lo que ocupa un ScreenGui sin márgenes)
local measure = Instance.new("ScreenGui")
measure.Name = "MedidaPantalla"
measure.IgnoreGuiInset = true
measure.ScreenInsets = Enum.ScreenInsets.None
measure.ResetOnSpawn = false
measure.Parent = player:WaitForChild("PlayerGui")
Pantalla.measure = measure

local sheet = Instance.new("Part")
sheet.Name = "PantallaMundo"
sheet.Anchored = true
sheet.CanCollide = false
sheet.CanTouch = false
sheet.CastShadow = false
sheet.Transparency = 1
sheet.Size = Vector3.new(1, 1, 0.001)
sheet.Parent = camera
Pantalla.sheet = sheet

local guis: { SurfaceGui } = {}

function Pantalla.size(): Vector2
	local vp = measure.AbsoluteSize
	if vp.X <= 0 or vp.Y <= 0 then
		vp = camera.ViewportSize
	end
	return vp
end

-- pone la lámina justo delante de la cámara, cubriendo exactamente la pantalla.
-- Las esquinas se proyectan con la cámara misma (no con la cuenta del FOV), y las
-- posiciones de la interfaz se pasan a coordenadas de la vista 3D sumándoles el
-- margen de la barra de arriba de Roblox: así calza píxel por píxel.
local function place()
	local vp = Pantalla.size()
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	local origin = measure.AbsolutePosition + GuiService:GetGuiInset()
	local cf = camera.CFrame
	local function corner(px: number, py: number): Vector3?
		local dir = cf:VectorToObjectSpace(camera:ViewportPointToRay(px, py, 0).Direction)
		if dir.Z > -1e-4 then
			return nil
		end
		return dir * (DIST / -dir.Z)
	end
	local tl = corner(origin.X, origin.Y)
	local br = corner(origin.X + vp.X, origin.Y + vp.Y)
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
	g:SetAttribute("CapaDePantalla", true)
	g.Parent = player:WaitForChild("PlayerGui")
	table.insert(guis, g)
	place()
	return g
end

-- Tocar o clickear un botón de la lámina. En el celular el toque NO llega bien a
-- los botones de una SurfaceGui, así que los toques los detecta el juego: con cada
-- dedo que toca la pantalla se busca qué botón de la lámina quedó debajo (el de
-- la capa de más arriba) y se activa. El mouse sigue usando el clic normal.
local taps: { any } = {}
local holding: { [InputObject]: any } = {}

local function fire(t)
	if os.clock() - t.last > 0.25 then
		t.last = os.clock()
		t.fn()
	end
end

local function register(t)
	table.insert(taps, t)
	t.button.Destroying:Connect(function()
		local i = table.find(taps, t)
		if i then
			table.remove(taps, i)
		end
	end)
end

function Pantalla.onTap(button: GuiObject, fn: () -> ())
	local t = { button = button, fn = fn, last = 0 }
	register(t)
	button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			fire(t)
		end
	end)
end

-- botón que se mantiene apretado (▲ ▼ ◄ ► ...): onDown al apoyar el dedo, onUp al soltarlo
function Pantalla.onHold(button: GuiObject, onDown: () -> (), onUp: () -> ())
	local t = { button = button, down = onDown, up = onUp, last = 0 }
	register(t)
	button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not holding[input] then
			holding[input] = t
			onDown()
		end
	end)
end

-- ¿se ve de verdad? (él, todos sus padres y su capa)
local function shown(obj: Instance): (boolean, number)
	local z = 0
	local o: Instance? = obj
	while o do
		if o:IsA("GuiObject") and not o.Visible then
			return false, 0
		elseif o:IsA("SurfaceGui") then
			return o.Enabled, o.ZOffset
		end
		o = o.Parent
	end
	return false, z
end

game:GetService("UserInputService").InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	-- la posición del toque en píxeles de la lámina
	local p = Vector2.new(input.Position.X, input.Position.Y) - measure.AbsolutePosition
	local best, bestZ, bestI = nil, -math.huge, -math.huge
	for _, t in taps do
		local b = t.button
		local a, sz = b.AbsolutePosition, b.AbsoluteSize
		if p.X >= a.X and p.Y >= a.Y and p.X <= a.X + sz.X and p.Y <= a.Y + sz.Y then
			local ok, layer = shown(b)
			if ok and (layer > bestZ or (layer == bestZ and b.ZIndex > bestI)) then
				best, bestZ, bestI = t, layer, b.ZIndex
			end
		end
	end
	if best then
		if best.down then
			holding[input] = best
			best.down()
		else
			fire(best)
		end
	end
end)

-- al levantar el dedo (o soltar el clic) se suelta el botón que tenía apretado
local function lift(input: InputObject)
	local t = holding[input]
	if t then
		holding[input] = nil
		t.up()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		for i, h in holding do
			if i.UserInputType == Enum.UserInputType.MouseButton1 then
				holding[i] = nil
				h.up()
			end
		end
	end
end
game:GetService("UserInputService").InputEnded:Connect(lift)
game:GetService("UserInputService").TouchEnded:Connect(function(input)
	lift(input)
end)

return Pantalla
