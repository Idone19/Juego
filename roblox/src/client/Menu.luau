-- ─────────────────────────────────────────────────────────────
-- MENÚ PRINCIPAL
--   jugar · opciones (idioma) · rankings (mundial, semanal, tus pasos)
--   · donaciones (de 1 a 1.000.000 Robux, y el top de donadores)
-- Estilo: como escrito a máquina sobre el pasillo, sin cajas ni botones
-- de plantilla. Texto suelto a la izquierda, el pasillo oscuro detrás.
-- Se maneja con el mouse o con el teclado (↑ ↓ / W S, Enter / E, Esc).
-- Los rankings y las donaciones los atiende el servidor
-- (ServerScriptService/Server/Datos).
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Lang = require(Shared:WaitForChild("Lang"))
local Tactil = require(script.Parent:WaitForChild("Tactil"))
local L = Lang.t

local Pantalla = require(script.Parent:WaitForChild("Pantalla"))
local player = Players.LocalPlayer

-- papel viejo, tinta gastada, una sola gota de rojo
local PAPER = Color3.fromRGB(222, 214, 196)
local DIM = Color3.fromRGB(122, 114, 102)
local FAINT = Color3.fromRGB(78, 72, 64)
local RED = Color3.fromRGB(150, 18, 18)
local TYPE = Font.fromEnum(Enum.Font.SpecialElite) -- máquina de escribir
local MONO = Font.fromName("RobotoMono")

local FILTERS = { 100, 50, 20, 10 }
local SCREEN_ASPECT = Config.SCREEN_ASPECT or 4 / 3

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

local function words(parent: Instance, key: string?, size: number, color: Color3?, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or TYPE
	l.TextSize = size
	l.TextColor3 = color or PAPER
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = if key then L(key) else ""
	if key and Lang.has(key) then
		l:SetAttribute("LangKey", key)
	end
	l.Size = UDim2.new(1, 0, 0, size + 6)
	l.Parent = parent
	return l
end

local function column(parent: Instance, padding: number)
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, padding)
	layout.Parent = parent
	return layout
end

function Menu.new(opts)
	local api = {}
	local open = true
	local page = "inicio"
	local back = {} -- de qué página se vino (para volver)
	local remotes = nil
	local bestSteps = nil
	task.spawn(function()
		remotes = ReplicatedStorage:WaitForChild("Remotos", 15)
	end)

	-- ── Pantalla ──
	-- (en la lámina delante de la cámara, para que las capturas de Roblox lo graben)
	local gui = Pantalla.gui("Menu", 50)

	-- la zona 4:3 del juego (el menú vive adentro, como el HUD)
	local view = Instance.new("Frame")
	view.BackgroundTransparency = 1
	view.ClipsDescendants = true
	view.Parent = gui

	-- sombra que tapa el lado izquierdo del pasillo, para leer
	local shade = Instance.new("Frame")
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BorderSizePixel = 0
	shade.Size = UDim2.fromScale(1, 1)
	shade.Parent = view
	local grad = Instance.new("UIGradient")
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.45, 0.35),
		NumberSequenceKeypoint.new(1, 0.75),
	})
	grad.Parent = shade

	-- todo se escala con la altura de la zona (diseñado para 600 px)
	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromOffset(800, 600)
	root.Parent = view
	local scale = Instance.new("UIScale")
	scale.Parent = root

	-- título: a máquina, con un fantasma rojo corrido que a veces tiembla
	local titleGhost = words(root, nil, 64, RED)
	titleGhost.Text = Config.TITULO
	titleGhost.TextTransparency = 0.55
	titleGhost.Position = UDim2.fromOffset(62, 70)
	titleGhost.Size = UDim2.fromOffset(600, 70)
	local title = words(root, nil, 64, PAPER)
	title.Text = Config.TITULO
	title.Position = UDim2.fromOffset(60, 68)
	title.Size = UDim2.fromOffset(600, 70)
	local subtitle = words(root, "廊下は まだ 続いている", 17, DIM)
	subtitle.Position = UDim2.fromOffset(64, 140)
	subtitle.Size = UDim2.fromOffset(600, 22)

	local body = Instance.new("Frame")
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(64, 200)
	body.Size = UDim2.fromOffset(680, 360)
	body.Parent = root

	-- abajo: cómo se usa y tu récord
	local help = words(root, "W S  選ぶ    Enter  決定", 13, FAINT, MONO)
	help.Position = UDim2.fromOffset(64, 560)
	help.Size = UDim2.fromOffset(400, 18)
	local best = words(root, nil, 13, FAINT, MONO)
	best.TextXAlignment = Enum.TextXAlignment.Right
	best.Position = UDim2.fromOffset(400, 560)
	best.Size = UDim2.fromOffset(340, 18)

	-- ── Páginas y opciones elegibles ──
	local pages = {} -- [name] = { frame, items = { {button, label, mark, run, x} }, focus }
	-- ── Sonido: ambiente incómodo de fondo y teclas de máquina de escribir ──
	local SND = Config.MENU_SONIDOS
	local SoundService = game:GetService("SoundService")
	local function sound(def, looped: boolean): Sound
		local s = Instance.new("Sound")
		s.SoundId = def.id
		s.Volume = if looped then 0 else def.volume
		s.Looped = looped
		s.Parent = SoundService
		return s
	end
	local beds = { { s = sound(SND.Tono, true), def = SND.Tono }, { s = sound(SND.Retumbe, true), def = SND.Retumbe } }
	local far = sound(SND.Lejos, false)
	local sfx = { Pasar = sound(SND.Pasar, false), Elegir = sound(SND.Elegir, false), Jugar = sound(SND.Jugar, false) }
	local nextFar = os.clock() + SND.Lejos.every[1]
	local function click(name: string)
		local s = sfx[name]
		s.PlaybackSpeed = 0.92 + math.random() * 0.16 -- cada tecla suena un poco distinta
		s.TimePosition = 0
		s:Play()
	end

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local function newPage(name: string): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundTransparency = 1
		f.Size = UDim2.fromScale(1, 1)
		f.Visible = false
		f.Parent = body
		pages[name] = { frame = f, items = {}, focus = 1 }
		return f
	end

	-- una opción: texto suelto; al elegirla aparece una rayita roja y se corre un poco
	local function item(pageName: string, parent: Instance, key: string, size: number, run, width: number?)
		local p = pages[pageName]
		local b = Instance.new("TextButton")
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.Text = ""
		b.Size = UDim2.fromOffset(width or 420, size + 12)
		b.LayoutOrder = nextOrder()
		b.Parent = parent
		local mark = words(b, nil, size, RED)
		mark.Text = "—"
		mark.Size = UDim2.fromOffset(size, size + 12)
		mark.TextTransparency = 1
		local label = words(b, key, size, DIM)
		label.Size = UDim2.new(1, -(size + 8), 1, 0)
		label.Position = UDim2.fromOffset(0, 0)
		local isPlay = key == "プレイ"
		local function fire()
			click(if isPlay then "Jugar" else "Elegir")
			run()
		end
		local entry = { button = b, label = label, mark = mark, run = fire, x = 0, shift = math.round(size * 1.05) + 8 }
		table.insert(p.items, entry)
		local index = #p.items
		Pantalla.onTap(b, function()
			p.focus = index
			fire()
		end)
		Pantalla.onHover(b, function()
			p.focus = index
		end)
		return entry
	end

	local function show(name: string, from: string?)
		if from then
			back[name] = from
		end
		page = name
		for n, p in pages do
			p.frame.Visible = n == name
		end
		pages[name].focus = 1
		pages[name].lastFocus = 1 -- cambiar de página ya suena con el click
		if api.onShow[name] then
			api.onShow[name]()
		end
	end
	api.onShow = {}

	local function goBack()
		if page ~= "inicio" then
			show(back[page] or "inicio")
		end
	end

	local function heading(parent: Instance, key: string): TextLabel
		local h = words(parent, key, 24, PAPER)
		h.LayoutOrder = nextOrder()
		return h
	end

	local function gap(parent: Instance, h: number)
		local f = Instance.new("Frame")
		f.BackgroundTransparency = 1
		f.Size = UDim2.fromOffset(10, h)
		f.LayoutOrder = nextOrder()
		f.Parent = parent
	end

	-- ── Inicio ──
	do
		local p = newPage("inicio")
		column(p, 2)
		item("inicio", p, "プレイ", 30, function()
			api.close()
			if opts.onPlay then
				opts.onPlay()
			end
		end)
		item("inicio", p, "オプション", 22, function()
			show("opciones", "inicio")
		end)
		item("inicio", p, "ランキング", 22, function()
			show("rankings", "inicio")
		end)
		item("inicio", p, "寄付", 22, function()
			show("donaciones", "inicio")
		end)
	end

	-- ── Opciones: idioma ──
	do
		local p = newPage("opciones")
		column(p, 2)
		heading(p, "言語")
		gap(p, 6)
		local langItems = {}
		for _, code in Lang.ORDER do
			local e = item("opciones", p, Lang.NAMES[code], 20, function()
				Lang.set(code)
				if remotes then
					remotes:WaitForChild("Idioma"):FireServer(code)
				end
			end)
			langItems[code] = e
		end
		gap(p, 14)
		item("opciones", p, "戻る", 18, goBack)
		-- el idioma elegido lleva un puntito
		local function mark()
			for code, e in langItems do
				e.label.Text = (if code == Lang.current then "● " else "   ") .. Lang.NAMES[code]
			end
		end
		mark()
		Lang.onChange(mark)
	end

	-- ── Rankings ──
	do
		local p = newPage("rankings")
		column(p, 2)
		item("rankings", p, "世界トップ", 22, function()
			api.showList("mundial", "rankings")
		end)
		item("rankings", p, "週間トップ", 22, function()
			api.showList("semanal", "rankings")
		end)
		item("rankings", p, "あなたの歩数", 22, function()
			show("mios", "rankings")
		end)
		gap(p, 14)
		item("rankings", p, "戻る", 18, goBack)
	end

	-- ── Pedir un top al servidor ──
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

	-- ── Lista de un top (mundial, semanal o donadores) ──
	do
		local p = newPage("lista")
		column(p, 4)
		local head = heading(p, "世界トップ")
		local note = words(p, nil, 14, DIM, MONO)
		note.LayoutOrder = nextOrder()
		-- filtros: top 100 · 50 · 20 · 10 (en una línea)
		local chips = Instance.new("Frame")
		chips.BackgroundTransparency = 1
		chips.Size = UDim2.fromOffset(660, 30)
		chips.LayoutOrder = nextOrder()
		chips.Parent = p
		local row = Instance.new("UIListLayout")
		row.FillDirection = Enum.FillDirection.Horizontal
		row.Padding = UDim.new(0, 4)
		row.SortOrder = Enum.SortOrder.LayoutOrder
		row.Parent = chips
		local state = { kind = "mundial", limit = 100, res = nil }
		local chipItems = {}

		local scroll = Instance.new("ScrollingFrame")
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.Size = UDim2.fromOffset(560, 210)
		scroll.ScrollBarThickness = 3
		scroll.ScrollBarImageColor3 = DIM
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.CanvasSize = UDim2.new()
		scroll.LayoutOrder = nextOrder()
		scroll.Parent = p
		Pantalla.onScroll(scroll)
		column(scroll, 0)
		local status = words(scroll, nil, 16, DIM)

		local function render()
			for _, c in scroll:GetChildren() do
				if c:GetAttribute("Fila") then
					c:Destroy()
				end
			end
			for i, lim in FILTERS do
				local e = chipItems[i]
				e.label.Text = L("トップ %d", lim)
				e.label:SetAttribute("Fijo", lim == state.limit)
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
				local color = if mine then PAPER elseif i <= 3 then Color3.fromRGB(200, 190, 170) else DIM
				local f = Instance.new("Frame")
				f:SetAttribute("Fila", true)
				f.BackgroundTransparency = 1
				f.Size = UDim2.new(1, -10, 0, 24)
				f.LayoutOrder = i
				f.Parent = scroll
				local rank = words(f, nil, 16, if i == 1 then RED else color, MONO)
				rank.Text = string.format("%3d", i)
				rank.Size = UDim2.new(0, 44, 1, 0)
				local name = words(f, nil, 17, color)
				name.Text = (if mine then "› " else "") .. tostring(r.name or "?")
				name.TextTruncate = Enum.TextTruncate.AtEnd
				name.Position = UDim2.fromOffset(56, 0)
				name.Size = UDim2.new(1, -250, 1, 0)
				local value = words(f, nil, 16, color, MONO)
				value.Text = if state.kind == "donadores" then "R$ " .. thousands(r.value) else L("%d 歩", r.value)
				value.TextXAlignment = Enum.TextXAlignment.Right
				value.AnchorPoint = Vector2.new(1, 0)
				value.Position = UDim2.new(1, 0, 0, 0)
				value.Size = UDim2.new(0, 190, 1, 0)
			end
		end

		for i, lim in FILTERS do
			local e = item("lista", chips, "トップ %d", 17, function()
				state.limit = lim
				scroll.CanvasPosition = Vector2.zero
				render()
			end, 130)
			e.button.LayoutOrder = i
			e.label:SetAttribute("LangKey", nil)
			chipItems[i] = e
		end
		gap(p, 6)
		item("lista", p, "戻る", 18, goBack)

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
		column(p, 4)
		heading(p, "あなたの歩数")
		gap(p, 4)
		local big = words(p, nil, 52, PAPER)
		big.Size = UDim2.new(1, 0, 0, 58)
		big.LayoutOrder = nextOrder()
		local cap = words(p, "最高記録", 15, DIM, MONO)
		cap.LayoutOrder = nextOrder()
		gap(p, 10)
		local week = words(p, nil, 18, DIM)
		week.LayoutOrder = nextOrder()
		local rank = words(p, nil, 18, DIM)
		rank.LayoutOrder = nextOrder()
		local status = words(p, nil, 15, DIM, MONO)
		status.LayoutOrder = nextOrder()
		gap(p, 10)
		item("mios", p, "戻る", 18, goBack)

		local data = nil
		local function render()
			if not data then
				big.Text = "…"
				week.Text = ""
				rank.Text = ""
				status.Text = L("読み込み中……")
				return
			end
			big.Text = thousands(data.best or 0)
			week.Text = L("今週の最高") .. "   " .. thousands(data.week or 0)
			rank.Text = if data.rank then L("世界順位") .. "   #" .. data.rank else ""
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
		column(p, 2)
		local sub = words(p, "ゲームを応援する", 18, PAPER)
		sub.LayoutOrder = nextOrder()
		local note = words(p, "寄付は任意です。ゲームはずっと無料です", 14, DIM, MONO)
		note.LayoutOrder = nextOrder()
		gap(p, 8)
		-- los montos en dos columnas, como una lista escrita a mano
		local grid = Instance.new("Frame")
		grid.BackgroundTransparency = 1
		grid.Size = UDim2.fromOffset(460, 140)
		grid.LayoutOrder = nextOrder()
		grid.Parent = p
		local g = Instance.new("UIGridLayout")
		g.CellSize = UDim2.fromOffset(220, 33)
		g.CellPadding = UDim2.fromOffset(10, 2)
		g.FillDirection = Enum.FillDirection.Vertical
		g.FillDirectionMaxCells = 4
		g.SortOrder = Enum.SortOrder.LayoutOrder
		g.Parent = grid
		local status = words(p, nil, 15, PAPER, MONO)
		status.LayoutOrder = 10000
		for i, d in Config.DONACIONES do
			local e = item("donaciones", grid, "R$ " .. thousands(d.robux), 20, function()
				if not d.product or d.product == 0 then
					status.Text = L("ゲームが公開されると使えます")
					return
				end
				status.Text = ""
				MarketplaceService:PromptProductPurchase(player, d.product)
			end, 220)
			e.button.LayoutOrder = i
		end
		gap(p, 8)
		item("donaciones", p, "寄付トップ", 20, function()
			api.showList("donadores", "donaciones")
		end)
		item("donaciones", p, "戻る", 18, goBack)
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

	-- ── Lo que se guardó del jugador: idioma y récord ──
	local function refreshBest()
		best.Text = if bestSteps and bestSteps > 0 then L("最高  %d 歩", bestSteps) else ""
	end
	Lang.onChange(refreshBest)
	task.spawn(function()
		local rem = ReplicatedStorage:WaitForChild("Remotos", 15)
		if not rem then
			return
		end
		local ok, r = pcall(function()
			return rem:WaitForChild("Perfil"):InvokeServer()
		end)
		if ok and typeof(r) == "table" then
			if typeof(r.lang) == "string" then
				Lang.set(r.lang)
			end
			bestSteps = tonumber(r.best)
			refreshBest()
		end
	end)

	-- ── Teclado: ↑ ↓ (o W S) para elegir, Enter / E / Espacio para aceptar, Esc para volver ──
	UserInputService.InputBegan:Connect(function(input, processed)
		if not open or processed then
			return
		end
		local k = input.KeyCode
		local p = pages[page]
		local n = #p.items
		if k == Enum.KeyCode.Down or k == Enum.KeyCode.S or k == Enum.KeyCode.Right or k == Enum.KeyCode.D then
			p.focus = p.focus % n + 1
		elseif k == Enum.KeyCode.Up or k == Enum.KeyCode.W or k == Enum.KeyCode.Left or k == Enum.KeyCode.A then
			p.focus = (p.focus - 2) % n + 1
		elseif k == Enum.KeyCode.Return or k == Enum.KeyCode.KeypadEnter or k == Enum.KeyCode.E or k == Enum.KeyCode.Space then
			local e = p.items[p.focus]
			if e then
				e.run()
			end
		elseif k == Enum.KeyCode.Escape or k == Enum.KeyCode.Backspace then
			goBack()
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
		if finished and steps > (bestSteps or 0) then
			bestSteps = steps
			refreshBest()
		end
	end

	local t0 = os.clock()
	local glitchUntil = 0
	function api.update(dt: number)
		help.Visible = not Tactil.on() -- en el celu se toca la opción directamente
		-- Modo de prueba: workspace:SetAttribute("PruebaMenu", "opciones")
		--   páginas: inicio, opciones, rankings, mios, donaciones,
		--   lista:mundial / lista:semanal / lista:donadores, filtro:20, idioma:es, foco:2, jugar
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
			elseif a == "foco" then
				pages[page].focus = tonumber(b) or 1
			elseif test == "jugar" then
				api.close()
				if opts.onPlay then
					opts.onPlay()
				end
			elseif pages[test] then
				show(test, "inicio")
			end
		end

		-- la misma zona 4:3 que el juego
		-- (el tamaño real de la pantalla: en un iPhone la cámara deja afuera la muesca)
		local vp = gui.AbsoluteSize
		if vp.X <= 0 then
			vp = workspace.CurrentCamera.ViewportSize
		end
		local w, h = vp.X, vp.Y
		if w / h >= SCREEN_ASPECT then
			w = h * SCREEN_ASPECT
		else
			h = w / SCREEN_ASPECT
		end
		local x, y = (vp.X - w) / 2, (vp.Y - h) / 2
		local s = h / 600
		root.Position = UDim2.fromOffset(0, 0)
		-- celular en vertical: el menú ocupa toda la vista del juego, con la letra
		-- lo más grande que entre a lo ancho, y centrado de arriba a abajo
		if vp.Y > vp.X then
			local gp, gs = Vector2.zero, vp
			if opts.gameView then
				gp, gs = opts.gameView()
			end
			x, y, w, h = gp.X, gp.Y, gs.X, gs.Y
			s = math.min(w / 520, h / 600)
			root.Position = UDim2.fromOffset(0, math.floor(math.max(0, (h - 600 * s) / 2)))
		end
		view.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
		view.Size = UDim2.fromOffset(w, h)
		scale.Scale = s

		-- el título casi quieto; cada tanto el fantasma rojo se corre (como una cinta gastada)
		local t = os.clock() - t0
		if t > glitchUntil and math.random() < dt * 0.35 then
			glitchUntil = t + 0.08 + math.random() * 0.12
		end
		local glitch = t < glitchUntil
		titleGhost.Position = if glitch
			then UDim2.fromOffset(60 + math.random(-6, 6), 68 + math.random(-2, 2))
			else UDim2.fromOffset(62, 70)
		titleGhost.TextTransparency = if glitch then 0.2 else 0.62
		title.TextTransparency = if glitch and math.random() < 0.5 then 0.35 else 0
		subtitle.TextTransparency = 0.15 + 0.1 * math.sin(t * 0.9)

		-- el ambiente sube despacio con el menú abierto y se apaga al jugar
		for _, b in beds do
			local target = if open then b.def.volume else 0
			b.s.Volume += (target - b.s.Volume) * math.min(1, dt * (if open then 0.8 else 2.5))
			if open and not b.s.IsPlaying then
				b.s:Play()
			elseif not open and b.s.IsPlaying and b.s.Volume < 0.005 then
				b.s:Stop()
			end
		end
		if open and os.clock() > nextFar then
			nextFar = os.clock() + SND.Lejos.every[1] + math.random() * (SND.Lejos.every[2] - SND.Lejos.every[1])
			far.PlaybackSpeed = 0.8 + math.random() * 0.15
			far:Play()
		end

		-- la opción elegida: más clara, con la rayita roja, corrida a la derecha
		local p = pages[page]
		if p.lastFocus ~= p.focus then
			if p.lastFocus ~= nil and open then
				click("Pasar")
			end
			p.lastFocus = p.focus
		end
		for i, e in p.items do
			local on = i == p.focus
			e.x += ((if on then e.shift else 0) - e.x) * math.min(1, dt * 14)
			e.label.Position = UDim2.fromOffset(math.round(e.x), 0)
			e.mark.TextTransparency = 1 - math.clamp(e.x / e.shift, 0, 1)
			-- "Fijo": el filtro del top que está puesto queda claro aunque no esté elegido
			e.label.TextColor3 = if on or e.label:GetAttribute("Fijo") then PAPER else DIM
		end
	end

	show("inicio")
	return api
end

return Menu
