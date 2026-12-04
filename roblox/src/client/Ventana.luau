-- ─────────────────────────────────────────────────────────────
-- LA VENTANA DE ERROR (para comprar con monedas cada 500 pasos)
-- Una ventanita gris de computadora vieja: barra de título azul, una cruz
-- roja, el mensaje y los botones. Aparece en cascada (dos copias detrás,
-- como cuando un programa se cuelga) con un zumbido.
-- Mouse, o teclado: 1 / 2 para comprar, ← → para moverse, Enter, Esc cancela.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer

local GRAY = Color3.fromRGB(192, 192, 192)
local LIGHT = Color3.fromRGB(255, 255, 255)
local SHADOW = Color3.fromRGB(128, 128, 128)
local DARK = Color3.fromRGB(10, 10, 10)
local SYS = Font.fromEnum(Enum.Font.Arial)
local SYS_BOLD = Font.new(SYS.Family, Enum.FontWeight.Bold)

local W, H = 480, 224

local Ventana = {}

local function rect(parent: Instance, color: Color3): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

-- el borde en relieve de las ventanas viejas (claro arriba/izquierda, oscuro abajo/derecha)
local function bevel(f: GuiObject, sunken: boolean?)
	local hi = if sunken then DARK else LIGHT
	local lo = if sunken then LIGHT else DARK
	local mid = if sunken then LIGHT else SHADOW
	local function line(color, pos, size)
		local l = rect(f, color)
		l.Position = pos
		l.Size = size
		l.ZIndex = f.ZIndex + 1
	end
	line(hi, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 1))
	line(hi, UDim2.fromOffset(0, 0), UDim2.new(0, 1, 1, 0))
	line(lo, UDim2.new(0, 0, 1, -1), UDim2.new(1, 0, 0, 1))
	line(lo, UDim2.new(1, -1, 0, 0), UDim2.new(0, 1, 1, 0))
	line(mid, UDim2.new(0, 1, 1, -2), UDim2.new(1, -2, 0, 1))
	line(mid, UDim2.new(1, -2, 0, 1), UDim2.new(0, 1, 1, -2))
end

local function text(parent: Instance, s: string, size: number, color: Color3?, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or SYS
	l.TextSize = size
	l.TextColor3 = color or DARK
	l.Text = s
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextWrapped = true
	l.Parent = parent
	return l
end

function Ventana.new(soundId: string)
	local api = {}
	local open = false
	local onPick, onClose = nil, nil
	local focus = 1
	local buttons = {} -- { button, label, enabled }
	local openedAt = 0
	local busy = false

	local gui = Instance.new("ScreenGui")
	gui.ScreenInsets = Enum.ScreenInsets.None -- (toda la pantalla, como el juego)
	gui.Name = "Oferta"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 30
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromOffset(W + 40, H + 40)
	holder.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = holder

	-- la ventana
	local win = rect(holder, GRAY)
	win.Size = UDim2.fromOffset(W, H)
	win.ZIndex = 10
	bevel(win)
	local bar = rect(win, Color3.fromRGB(0, 0, 128))
	bar.Position = UDim2.fromOffset(3, 3)
	bar.Size = UDim2.new(1, -6, 0, 20)
	bar.ZIndex = 11
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(0, 0, 128), Color3.fromRGB(16, 132, 208))
	grad.Parent = bar
	local title = text(bar, "RUNSteps.exe", 13, LIGHT, SYS_BOLD)
	title.Position = UDim2.fromOffset(6, 3)
	title.Size = UDim2.new(1, -30, 1, -3)
	title.ZIndex = 12
	local closeBox = Instance.new("TextButton")
	closeBox.AutoButtonColor = false
	closeBox.BackgroundColor3 = GRAY
	closeBox.BorderSizePixel = 0
	closeBox.FontFace = SYS_BOLD
	closeBox.TextSize = 13
	closeBox.TextColor3 = DARK
	closeBox.Text = "×"
	closeBox.AnchorPoint = Vector2.new(1, 0.5)
	closeBox.Position = UDim2.new(1, -3, 0.5, 0)
	closeBox.Size = UDim2.fromOffset(16, 14)
	closeBox.ZIndex = 12
	closeBox.Parent = bar
	bevel(closeBox)

	-- la cruz roja de error
	local icon = rect(win, Color3.fromRGB(200, 0, 0))
	icon.Position = UDim2.fromOffset(18, 40)
	icon.Size = UDim2.fromOffset(34, 34)
	icon.ZIndex = 11
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = icon
	local iconStroke = Instance.new("UIStroke")
	iconStroke.Color = Color3.fromRGB(90, 0, 0)
	iconStroke.Parent = icon
	local cross = text(icon, "×", 30, LIGHT, SYS_BOLD)
	cross.TextXAlignment = Enum.TextXAlignment.Center
	cross.TextYAlignment = Enum.TextYAlignment.Center
	cross.Size = UDim2.fromScale(1, 1)
	cross.Position = UDim2.fromOffset(0, -2)
	cross.ZIndex = 12

	local msg = text(win, "", 14)
	msg.Position = UDim2.fromOffset(66, 38)
	msg.Size = UDim2.fromOffset(W - 84, 84)
	msg.ZIndex = 11
	msg.LineHeight = 1.15

	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, -12)
	row.Size = UDim2.new(1, -20, 0, 50)
	row.ZIndex = 11
	row.Parent = win
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row

	-- las copias de atrás (la cascada); se arman al abrir
	local ghosts = {}

	local buzz = Instance.new("Sound")
	buzz.SoundId = soundId
	buzz.Volume = 0.55
	buzz.Parent = SoundService

	local function clearButtons()
		for _, b in buttons do
			b.button:Destroy()
		end
		table.clear(buttons)
	end

	local function pick(i: number)
		if not open or busy then
			return
		end
		local b = buttons[i]
		if not b then
			return
		end
		if b.cancel then
			api.close()
			return
		end
		if onPick then
			onPick(b.index)
		end
	end

	-- pic = { image = "rbxassetid://…" } o { badge = "x3" } (el dibujo del objeto a la izquierda)
	local function makeButton(label: string, enabled: boolean, order: number, width: number, pic)
		local b = Instance.new("TextButton")
		b.AutoButtonColor = false
		b.BackgroundColor3 = GRAY
		b.BorderSizePixel = 0
		b.Text = ""
		b.Size = UDim2.fromOffset(width, 50)
		b.LayoutOrder = order
		b.ZIndex = 12
		b.Parent = row
		bevel(b)
		-- texto "grabado" cuando no alcanza (gris con sombra blanca)
		local shadow = text(b, label, 13, LIGHT)
		shadow.TextXAlignment = Enum.TextXAlignment.Center
		shadow.TextYAlignment = Enum.TextYAlignment.Center
		shadow.Size = UDim2.new(1, -8, 1, 0)
		shadow.Position = UDim2.fromOffset(5, 1)
		shadow.ZIndex = 13
		shadow.Visible = not enabled
		local l = text(b, label, 13, if enabled then DARK else SHADOW)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextYAlignment = Enum.TextYAlignment.Center
		l.Size = UDim2.new(1, -8, 1, 0)
		l.Position = UDim2.fromOffset(4, 0)
		if pic then
			-- el objeto en un recuadro hundido, a la izquierda del texto
			local well = rect(b, Color3.fromRGB(28, 28, 32))
			well.Position = UDim2.fromOffset(6, 6)
			well.Size = UDim2.fromOffset(38, 38)
			well.ZIndex = 13
			bevel(well, true)
			if pic.image then
				local im = Instance.new("ImageLabel")
				im.BackgroundTransparency = 1
				im.Image = pic.image
				if string.find(pic.image, "^rbxthumb") then
					-- (las miniaturas del catálogo: se recorta el borde vacío)
					im.ImageRectOffset = Vector2.new(70, 70)
					im.ImageRectSize = Vector2.new(280, 280)
				end
				im.ScaleType = Enum.ScaleType.Fit
				im.Size = UDim2.new(1, -6, 1, -6)
				im.Position = UDim2.fromOffset(3, 3)
				im.ZIndex = 15
				im.ImageTransparency = if enabled then 0 else 0.55
				im.Parent = well
			else
				local bt = text(well, pic.badge or "?", 17, Color3.fromRGB(255, 214, 90), SYS_BOLD)
				bt.TextXAlignment = Enum.TextXAlignment.Center
				bt.TextYAlignment = Enum.TextYAlignment.Center
				bt.Size = UDim2.fromScale(1, 1)
				bt.ZIndex = 15
				bt.TextTransparency = if enabled then 0 else 0.55
			end
			l.Position = UDim2.fromOffset(48, 0)
			l.Size = UDim2.new(1, -52, 1, 0)
			shadow.Position = UDim2.fromOffset(49, 1)
			shadow.Size = UDim2.new(1, -52, 1, 0)
		end
		l.ZIndex = 14
		-- el recuadro punteado del botón elegido
		local dot = Instance.new("UIStroke")
		dot.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		dot.Color = DARK
		dot.Thickness = 1
		dot.Transparency = 1
		local inner = rect(b, GRAY)
		inner.BackgroundTransparency = 1
		inner.Position = UDim2.fromOffset(4, 4)
		inner.Size = UDim2.new(1, -8, 1, -8)
		inner.ZIndex = 13
		dot.Parent = inner
		local entry = { button = b, label = l, enabled = enabled, dot = dot }
		table.insert(buttons, entry)
		local i = #buttons
		b.MouseEnter:Connect(function()
			focus = i
		end)
		b.MouseButton1Click:Connect(function()
			focus = i
			pick(i)
		end)
		return entry
	end

	closeBox.MouseButton1Click:Connect(function()
		if open and not busy then
			api.close()
		end
	end)

	-- opts = { lines = {..}, options = { { text, enabled } }, cancel = "Cancelar" }
	function api.open(opts, pickFn, closeFn)
		onPick, onClose = pickFn, closeFn
		busy = false
		msg.Text = table.concat(opts.lines, string.char(10))
		clearButtons()
		local n = #opts.options + 1
		-- el botón de cancelar es más angosto; las opciones se reparten el resto
		local cancelW = 86
		local width = math.floor((W - 30 - cancelW - (n - 1) * 8) / math.max(1, n - 1))
		for i, o in opts.options do
			local e = makeButton(o.text, o.enabled, i, width, o.pic)
			e.index = i
		end
		local c = makeButton(opts.cancel, true, 99, cancelW)
		c.cancel = true
		focus = 1
		for _, g in ghosts do
			g:Destroy()
		end
		table.clear(ghosts)
		-- dos copias detrás, corridas, sin botones que funcionen
		for k = 2, 1, -1 do
			local g = win:Clone()
			g.Position = UDim2.fromOffset(k * 16, k * 16)
			g.ZIndex = 10 - k
			for _, d in g:GetDescendants() do
				if d:IsA("GuiObject") then
					d.ZIndex -= k * 5
				end
				if d:IsA("GuiButton") then
					d.Active = false
				end
			end
			g.Visible = false
			g.Parent = holder
			table.insert(ghosts, g)
		end
		win.Visible = false
		open = true
		openedAt = os.clock()
		gui.Enabled = true
		buzz.TimePosition = 0
		buzz:Play()
	end

	function api.close()
		if not open then
			return
		end
		open = false
		gui.Enabled = false
		if onClose then
			onClose()
		end
	end

	function api.isOpen(): boolean
		return open
	end

	-- mientras se espera al servidor (comprando)
	function api.setBusy(on: boolean)
		busy = on
	end

	-- un mensaje en la ventana (por ejemplo: "no te alcanzan las monedas")
	function api.say(lines)
		msg.Text = table.concat(lines, string.char(10))
		buzz.TimePosition = 0
		buzz:Play()
		openedAt = os.clock() - 0.35 -- un temblorcito
	end

	-- el teclado: devuelve true si la tecla la usó la ventana
	function api.key(k: Enum.KeyCode): boolean
		if not open then
			return false
		end
		if k == Enum.KeyCode.One or k == Enum.KeyCode.KeypadOne then
			pick(1)
		elseif k == Enum.KeyCode.Two or k == Enum.KeyCode.KeypadTwo then
			if buttons[2] then
				pick(2)
			end
		elseif k == Enum.KeyCode.Escape or k == Enum.KeyCode.Backspace then
			if not busy then
				api.close()
			end
		elseif k == Enum.KeyCode.Left or k == Enum.KeyCode.A then
			focus = (focus - 2) % #buttons + 1
		elseif k == Enum.KeyCode.Right or k == Enum.KeyCode.D or k == Enum.KeyCode.Tab then
			focus = focus % #buttons + 1
		elseif k == Enum.KeyCode.Return or k == Enum.KeyCode.KeypadEnter or k == Enum.KeyCode.E or k == Enum.KeyCode.Space then
			pick(focus)
		end
		return true
	end

	function api.update(_dt: number)
		if not open then
			return
		end
		-- (en un celular vertical manda el ancho: que no se salga de la pantalla)
		local vp = workspace.CurrentCamera.ViewportSize
		scale.Scale = math.clamp(math.min(vp.Y / 640, (vp.X - 16) / (W + 40)), 0.5, 1.8)
		-- aparecen de a una (cascada) y la última tiembla un poco
		local t = os.clock() - openedAt
		for i, g in ghosts do
			g.Visible = t > (i - 1) * 0.07
		end
		win.Visible = t > #ghosts * 0.07
		local shake = math.max(0, 0.45 - t) * 10
		win.Position = UDim2.fromOffset(math.random(-1, 1) * shake, math.random(-1, 1) * shake * 0.5)
		for i, b in buttons do
			b.dot.Transparency = if i == focus then 0.1 else 1
		end
	end

	return api
end

return Ventana
