-- ─────────────────────────────────────────────────────────────
-- MENÚ PRINCIPAL
--   JUGAR · OPCIONES (idioma) · TOP RANKINGS (mundial, semanal, tus pasos)
--   · DONACIONES (de 1 a 1.000.000 Robux, y el top de donadores)
-- Se dibuja encima del pasillo (que se ve oscuro detrás) y se maneja con
-- el mouse. Los rankings y las donaciones los atiende el servidor
-- (ServerScriptService/Server/Datos).
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Lang = require(Shared:WaitForChild("Lang"))
local L = Lang.t

local player = Players.LocalPlayer

local RED = Color3.fromRGB(170, 12, 12)
local BRIGHT_RED = Color3.fromRGB(230, 40, 40)
local TEXT = Color3.fromRGB(233, 225, 212)
local DIM = Color3.fromRGB(150, 140, 130)
local GOLD = Color3.fromRGB(255, 214, 90)
local UI_FONT = Font.fromName("RobotoMono")
local UI_BOLD = Font.new(UI_FONT.Family, Enum.FontWeight.Bold)
local TITLE_FONT = Font.fromEnum(Enum.Font.Creepster)

local FILTERS = { 100, 50, 20, 10 }

local Menu = {}

-- 1234567 -> "1,234,567"
local function thousands(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return out
end

local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency
	s.Parent = parent
	return s
end

local function text(parent: Instance, key: string?, size: number, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = UI_FONT
	l.TextSize = size
	l.TextColor3 = color or TEXT
	l.Text = if key then L(key) else ""
	if key and Lang.has(key) then
		l:SetAttribute("LangKey", key)
	end
	l.Size = UDim2.new(1, 0, 0, size + 8)
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function list(parent: Instance, padding: number)
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, padding)
	layout.Parent = parent
	return layout
end

function Menu.new(opts)
	local api = {}
	local open = true
	local page = "inicio"
	local back = {} -- de qué página se vino (para VOLVER)
	local remotes = nil
	task.spawn(function()
		remotes = ReplicatedStorage:WaitForChild("Remotos", 15)
	end)

	-- ── Pantalla ──
	local gui = Instance.new("ScreenGui")
	gui.Name = "Menu"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")

	local shade = Instance.new("Frame")
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BackgroundTransparency = 0.3
	shade.BorderSizePixel = 0
	shade.Size = UDim2.fromScale(1, 1)
	shade.Parent = gui
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	grad.Parent = shade

	-- todo se escala con la altura de la pantalla (diseñado para 720 px)
	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(560, 720)
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.FontFace = TITLE_FONT
	title.Text = Config.TITULO
	title.TextSize = 104
	title.TextColor3 = RED
	title.TextStrokeColor3 = Color3.new(0, 0, 0)
	title.TextStrokeTransparency = 0.2
	title.Size = UDim2.new(1, 0, 0, 120)
	title.Position = UDim2.fromOffset(0, 20)
	title.Parent = root

	local body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, 160)
	body.Size = UDim2.new(1, 0, 1, -170)
	body.Parent = root

	local pages = {}
	local function newPage(name: string): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundTransparency = 1
		f.Size = UDim2.fromScale(1, 1)
		f.Visible = false
		f.Parent = body
		pages[name] = f
		return f
	end

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local function button(parent: Instance, key: string, w: number, h: number, size: number?): TextButton
		local b = Instance.new("TextButton")
		b.AutoButtonColor = false
		b.BackgroundColor3 = Color3.fromRGB(12, 8, 8)
		b.BackgroundTransparency = 0.15
		b.FontFace = UI_BOLD
		b.TextSize = size or 24
		b.TextColor3 = TEXT
		b.Text = L(key)
		if Lang.has(key) then
			b:SetAttribute("LangKey", key)
		end
		b.Size = UDim2.fromOffset(w, h)
		b.LayoutOrder = nextOrder()
		corner(b, 6)
		local s = stroke(b, RED, 2, 0.55)
		b.MouseEnter:Connect(function()
			if b:GetAttribute("Selected") then
				return
			end
			s.Transparency = 0
			s.Color = BRIGHT_RED
			b.TextColor3 = Color3.new(1, 1, 1)
		end)
		b.MouseLeave:Connect(function()
			if b:GetAttribute("Selected") then
				return
			end
			s.Transparency = 0.55
			s.Color = RED
			b.TextColor3 = TEXT
		end)
		b.Parent = parent
		return b
	end

	local function setSelected(b: TextButton, on: boolean)
		b:SetAttribute("Selected", on)
		local s = b:FindFirstChildOfClass("UIStroke")
		if s then
			s.Color = if on then GOLD else RED
			s.Transparency = if on then 0 else 0.55
		end
		b.TextColor3 = if on then GOLD else TEXT
	end

	local function header(parent: Instance, key: string): TextLabel
		local h = text(parent, key, 30, BRIGHT_RED)
		h.FontFace = UI_BOLD
		h.LayoutOrder = nextOrder()
		return h
	end

	local function show(name: string, from: string?)
		if from then
			back[name] = from
		end
		page = name
		for n, f in pages do
			f.Visible = n == name
		end
		if api.onShow[name] then
			api.onShow[name]()
		end
	end
	api.onShow = {}

	local function backButton(parent: Instance, name: string)
		local b = button(parent, "戻る", 220, 46, 20)
		b.MouseButton1Click:Connect(function()
			show(back[name] or "inicio")
		end)
		return b
	end

	-- ── Inicio ──
	do
		local p = newPage("inicio")
		list(p, 14)
		local play = button(p, "プレイ", 320, 62, 30)
		play.MouseButton1Click:Connect(function()
			api.close()
			if opts.onPlay then
				opts.onPlay()
			end
		end)
		button(p, "オプション", 320, 54).MouseButton1Click:Connect(function()
			show("opciones", "inicio")
		end)
		button(p, "ランキング", 320, 54).MouseButton1Click:Connect(function()
			show("rankings", "inicio")
		end)
		button(p, "寄付", 320, 54).MouseButton1Click:Connect(function()
			show("donaciones", "inicio")
		end)
	end

	-- ── Opciones: idioma ──
	do
		local p = newPage("opciones")
		list(p, 12)
		header(p, "オプション")
		local sub = text(p, "言語", 20, DIM)
		sub.LayoutOrder = nextOrder()
		local langButtons = {}
		for _, code in Lang.ORDER do
			local b = button(p, Lang.NAMES[code], 300, 48, 22)
			langButtons[code] = b
			b.MouseButton1Click:Connect(function()
				Lang.set(code)
				if remotes then
					remotes:WaitForChild("Idioma"):FireServer(code)
				end
			end)
		end
		local function mark()
			for code, b in langButtons do
				setSelected(b, code == Lang.current)
			end
		end
		mark()
		Lang.onChange(mark)
		backButton(p, "opciones")
	end

	-- ── Rankings ──
	do
		local p = newPage("rankings")
		list(p, 14)
		header(p, "ランキング")
		button(p, "世界トップ", 320, 54).MouseButton1Click:Connect(function()
			api.showList("mundial", "rankings")
		end)
		button(p, "週間トップ", 320, 54).MouseButton1Click:Connect(function()
			api.showList("semanal", "rankings")
		end)
		button(p, "あなたの歩数", 320, 54).MouseButton1Click:Connect(function()
			show("mios", "rankings")
		end)
		backButton(p, "rankings")
	end

	-- ── Lista de un top (mundial, semanal o donadores) ──
	local cache = {} -- [kind] = { at, res }
	local function fetch(kind: string, done)
		local c = cache[kind]
		if c and os.clock() - c.at < 30 then
			done(c.res)
			return
		end
		task.spawn(function()
			local rem = remotes or ReplicatedStorage:WaitForChild("Remotos", 10)
			local res = { ok = false, reason = "error" }
			if rem then
				local ok, r = pcall(function()
					return rem:WaitForChild("Ranking"):InvokeServer(kind)
				end)
				if ok and typeof(r) == "table" then
					res = r
				end
			end
			if res.ok then
				cache[kind] = { at = os.clock(), res = res }
			end
			done(res)
		end)
	end

	local function reasonText(res): string
		return if res.reason == "sin_datos" then L("ゲームが公開されると使えます") else L("接続できなかった。後で試して")
	end

	do
		local p = newPage("lista")
		list(p, 10)
		local head = header(p, "世界トップ")
		local note = text(p, nil, 15, DIM)
		note.LayoutOrder = nextOrder()
		-- filtros: top 100 / 50 / 20 / 10
		local chips = Instance.new("Frame")
		chips.BackgroundTransparency = 1
		chips.Size = UDim2.fromOffset(500, 36)
		chips.LayoutOrder = nextOrder()
		chips.Parent = p
		local row = Instance.new("UIListLayout")
		row.FillDirection = Enum.FillDirection.Horizontal
		row.HorizontalAlignment = Enum.HorizontalAlignment.Center
		row.Padding = UDim.new(0, 8)
		row.SortOrder = Enum.SortOrder.LayoutOrder
		row.Parent = chips
		local chipButtons = {}
		local state = { kind = "mundial", limit = 100, res = nil }
		local scroll = Instance.new("ScrollingFrame")
		scroll.BackgroundColor3 = Color3.fromRGB(8, 5, 5)
		scroll.BackgroundTransparency = 0.25
		scroll.BorderSizePixel = 0
		scroll.Size = UDim2.fromOffset(520, 300)
		scroll.ScrollBarThickness = 6
		scroll.ScrollBarImageColor3 = RED
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.CanvasSize = UDim2.new()
		scroll.LayoutOrder = nextOrder()
		scroll.Parent = p
		corner(scroll, 6)
		stroke(scroll, RED, 1, 0.6)
		local rowsLayout = list(scroll, 2)
		rowsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		local status = text(scroll, nil, 18, DIM)
		status.Size = UDim2.new(1, 0, 0, 60)

		local function clearRows()
			for _, c in scroll:GetChildren() do
				if c:GetAttribute("Fila") then
					c:Destroy()
				end
			end
		end

		local function render()
			clearRows()
			for i, lim in FILTERS do
				setSelected(chipButtons[i], lim == state.limit)
				chipButtons[i].Text = L("トップ %d", lim)
			end
			head.Text = L(if state.kind == "mundial" then "世界トップ" elseif state.kind == "semanal" then "週間トップ" else "寄付トップ")
			note.Text = if state.kind == "semanal" then L("毎週月曜日にリセット") else ""
			local res = state.res
			if not res then
				status.Visible = true
				status.Text = L("読み込み中……")
				return
			end
			if not res.ok then
				status.Visible = true
				status.Text = reasonText(res)
				return
			end
			status.Visible = #res.rows == 0
			status.Text = L("まだ記録がない")
			for i, r in res.rows do
				if i > state.limit then
					break
				end
				local mine = r.id == res.me
				local f = Instance.new("Frame")
				f:SetAttribute("Fila", true)
				f.BackgroundColor3 = if mine then Color3.fromRGB(60, 40, 0) elseif i % 2 == 0 then Color3.fromRGB(20, 12, 12) else Color3.fromRGB(12, 8, 8)
				f.BackgroundTransparency = 0.2
				f.BorderSizePixel = 0
				f.Size = UDim2.new(1, -8, 0, 30)
				f.LayoutOrder = i
				f.Parent = scroll
				local color = if i == 1 then GOLD elseif i <= 3 then Color3.fromRGB(220, 200, 170) elseif mine then GOLD else TEXT
				local rank = text(f, nil, 17, color)
				rank.Text = "#" .. i
				rank.TextXAlignment = Enum.TextXAlignment.Left
				rank.Position = UDim2.fromOffset(10, 0)
				rank.Size = UDim2.new(0, 60, 1, 0)
				local name = text(f, nil, 17, color)
				name.Text = tostring(r.name or "?")
				name.TextXAlignment = Enum.TextXAlignment.Left
				name.TextTruncate = Enum.TextTruncate.AtEnd
				name.TextWrapped = false
				name.Position = UDim2.fromOffset(70, 0)
				name.Size = UDim2.new(1, -250, 1, 0)
				local value = text(f, nil, 17, color)
				value.Text = if state.kind == "donadores" then "R$ " .. thousands(r.value) else L("%d 歩", r.value)
				value.TextXAlignment = Enum.TextXAlignment.Right
				value.AnchorPoint = Vector2.new(1, 0)
				value.Position = UDim2.new(1, -10, 0, 0)
				value.Size = UDim2.new(0, 170, 1, 0)
			end
		end

		for i, lim in FILTERS do
			local b = button(chips, "トップ %d", 110, 34, 16)
			b:SetAttribute("LangKey", nil)
			b.LayoutOrder = i
			chipButtons[i] = b
			b.MouseButton1Click:Connect(function()
				state.limit = lim
				scroll.CanvasPosition = Vector2.zero
				render()
			end)
		end

		backButton(p, "lista")

		function api.filter(lim: number?)
			if lim then
				state.limit = lim
				render()
			end
		end

		function api.showList(kind: string, from: string)
			state.kind = kind
			state.limit = 100
			state.res = nil
			scroll.CanvasPosition = Vector2.zero
			show("lista", from)
			render()
			fetch(kind, function(res)
				if state.kind == kind and page == "lista" then
					state.res = res
					render()
				end
			end)
		end
		Lang.onChange(function()
			if page == "lista" then
				render()
			end
		end)
	end

	-- ── Tus pasos ──
	do
		local p = newPage("mios")
		list(p, 12)
		header(p, "あなたの歩数")
		local best = text(p, nil, 46, GOLD)
		best.FontFace = UI_BOLD
		best.Size = UDim2.new(1, 0, 0, 60)
		best.LayoutOrder = nextOrder()
		local bestCap = text(p, "最高記録", 18, DIM)
		bestCap.LayoutOrder = nextOrder()
		local week = text(p, nil, 22, TEXT)
		week.LayoutOrder = nextOrder()
		local rank = text(p, nil, 22, TEXT)
		rank.LayoutOrder = nextOrder()
		local status = text(p, nil, 17, DIM)
		status.LayoutOrder = nextOrder()
		backButton(p, "mios")

		local data = nil
		local function render()
			if not data then
				best.Text = "…"
				week.Text = ""
				rank.Text = ""
				status.Text = L("読み込み中……")
				return
			end
			best.Text = L("%d 歩", data.best or 0)
			week.Text = L("今週の最高") .. ":  " .. L("%d 歩", data.week or 0)
			rank.Text = if data.rank then L("世界順位") .. ":  #" .. data.rank else ""
			status.Text = if data.ok then "" else reasonText(data)
		end
		api.onShow.mios = function()
			data = nil
			render()
			task.spawn(function()
				local rem = remotes or ReplicatedStorage:WaitForChild("Remotos", 10)
				local res = { ok = false, reason = "error", best = 0, week = 0 }
				if rem then
					local ok, r = pcall(function()
						return rem:WaitForChild("Perfil"):InvokeServer()
					end)
					if ok and typeof(r) == "table" then
						res = r
					end
				end
				-- el puesto mundial, si estás en el top 100
				if res.ok and (res.best or 0) > 0 then
					fetch("mundial", function(top)
						if top.ok then
							for i, r in top.rows do
								if r.id == player.UserId then
									res.rank = i
								end
							end
						end
						data = res
						render()
					end)
					return
				end
				data = res
				render()
			end)
		end
		Lang.onChange(function()
			if page == "mios" then
				render()
			end
		end)
	end

	-- ── Donaciones ──
	do
		local p = newPage("donaciones")
		list(p, 10)
		header(p, "寄付")
		local sub = text(p, "ゲームを応援する", 20, TEXT)
		sub.LayoutOrder = nextOrder()
		local note = text(p, "寄付は任意です。ゲームはずっと無料です", 15, DIM)
		note.LayoutOrder = nextOrder()
		local grid = Instance.new("Frame")
		grid.BackgroundTransparency = 1
		grid.Size = UDim2.fromOffset(520, 130)
		grid.LayoutOrder = nextOrder()
		grid.Parent = p
		local g = Instance.new("UIGridLayout")
		g.CellSize = UDim2.fromOffset(122, 58)
		g.CellPadding = UDim2.fromOffset(8, 10)
		g.HorizontalAlignment = Enum.HorizontalAlignment.Center
		g.SortOrder = Enum.SortOrder.LayoutOrder
		g.Parent = grid
		local status = text(p, nil, 17, GOLD)
		status.LayoutOrder = nextOrder()
		for i, d in Config.DONACIONES do
			local b = button(grid, "R$ " .. thousands(d.robux), 122, 58, if d.robux >= 100000 then 17 else 20)
			b.LayoutOrder = i
			b.TextColor3 = GOLD
			b.MouseLeave:Connect(function()
				b.TextColor3 = GOLD
			end)
			b.MouseButton1Click:Connect(function()
				if not d.product or d.product == 0 then
					status.Text = L("ゲームが公開されると使えます")
					return
				end
				status.Text = ""
				MarketplaceService:PromptProductPurchase(player, d.product)
			end)
		end
		button(p, "寄付トップ", 320, 50, 22).MouseButton1Click:Connect(function()
			api.showList("donadores", "donaciones")
		end)
		backButton(p, "donaciones")
		api.onShow.donaciones = function()
			status.Text = ""
		end
		task.spawn(function()
			local rem = ReplicatedStorage:WaitForChild("Remotos", 15)
			if not rem then
				return
			end
			rem:WaitForChild("Gracias").OnClientEvent:Connect(function(amount)
				status.Text = L("ありがとう！") .. "  R$ " .. thousands(amount)
				cache.donadores = nil
			end)
		end)
	end

	-- ── Idioma guardado (si el juego está publicado) ──
	task.spawn(function()
		local rem = ReplicatedStorage:WaitForChild("Remotos", 15)
		if not rem then
			return
		end
		local ok, r = pcall(function()
			return rem:WaitForChild("Perfil"):InvokeServer()
		end)
		if ok and typeof(r) == "table" and typeof(r.lang) == "string" then
			Lang.set(r.lang)
		end
	end)

	-- ── Lo que usa el juego ──
	function api.isOpen(): boolean
		return open
	end

	function api.open()
		open = true
		gui.Enabled = true
		show("inicio")
	end

	function api.close()
		open = false
		gui.Enabled = false
	end

	-- pasos de la partida: se mandan cada tanto y al morir (finished = true)
	function api.reportSteps(steps: number, finished: boolean?)
		local rem = remotes
		if rem then
			local ev = rem:FindFirstChild("Pasos")
			if ev then
				ev:FireServer(steps, finished == true)
			end
		end
	end

	-- el título parpadea como una lámpara mala
	local t0 = os.clock()
	function api.update(_dt: number)
		-- Modo de prueba: workspace:SetAttribute("PruebaMenu", "opciones")
		--   páginas: inicio, opciones, rankings, mios, donaciones,
		--   lista:mundial / lista:semanal / lista:donadores, idioma:es, jugar
		local test = workspace:GetAttribute("PruebaMenu")
		if typeof(test) == "string" then
			workspace:SetAttribute("PruebaMenu", nil)
			local a, b = test:match("^(%w+):(%w+)$")
			if a == "lista" then
				api.showList(b, "rankings")
			elseif a == "idioma" then
				Lang.set(b)
			elseif a == "filtro" then
				api.filter(tonumber(b))
			elseif test == "jugar" then
				api.close()
				if opts.onPlay then
					opts.onPlay()
				end
			elseif pages[test] then
				show(test, "inicio")
			end
		end
		local vp = workspace.CurrentCamera.ViewportSize
		scale.Scale = math.clamp(vp.Y / 760, 0.5, 1.6)
		local t = os.clock() - t0
		local flick = if math.random() < 0.04 then 0.6 else 0
		title.TextTransparency = flick
		title.Rotation = math.sin(t * 0.7) * 0.6
		title.TextColor3 = RED:Lerp(BRIGHT_RED, 0.5 + 0.5 * math.sin(t * 2.1))
	end

	show("inicio")
	return api
end

return Menu
