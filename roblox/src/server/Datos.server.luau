-- ─────────────────────────────────────────────────────────────
-- DATOS DEL JUGADOR, RANKINGS Y DONACIONES (servidor)
--   · Récord de pasos de cada jugador (y el de la semana)
--   · Top mundial y top semanal (los 100 con más pasos)
--   · Donaciones con Robux (productos de desarrollador) y top de donadores
--   · Idioma elegido
-- Todo esto usa DataStores, que solo funcionan con el juego publicado en
-- Roblox. Sin publicar, el menú muestra "funciona cuando el juego esté
-- publicado" y el juego se puede jugar igual.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local UserService = game:GetService("UserService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local DON = Config.DONACIONES

-- ── Remotos (el cliente habla con el servidor por acá) ──
local remotes = Instance.new("Folder")
remotes.Name = "Remotos"
local rankingFn = Instance.new("RemoteFunction")
rankingFn.Name = "Ranking"
rankingFn.Parent = remotes
local profileFn = Instance.new("RemoteFunction")
profileFn.Name = "Perfil"
profileFn.Parent = remotes
local stepsEv = Instance.new("RemoteEvent")
stepsEv.Name = "Pasos"
stepsEv.Parent = remotes
local langEv = Instance.new("RemoteEvent")
langEv.Name = "Idioma"
langEv.Parent = remotes
local coinEv = Instance.new("RemoteEvent")
coinEv.Name = "Moneda"
coinEv.Parent = remotes
local buyFn = Instance.new("RemoteFunction")
buyFn.Name = "Comprar"
buyFn.Parent = remotes
local thanksEv = Instance.new("RemoteEvent")
thanksEv.Name = "Gracias"
thanksEv.Parent = remotes
remotes.Parent = ReplicatedStorage

-- ── DataStores (si el juego no está publicado, fallan y quedan en nil) ──
local function weekIndex(): number
	-- semanas de lunes a domingo (hora UTC); el 1/1/1970 fue jueves
	return math.floor((os.time() - 4 * 86400) / (7 * 86400))
end

local stores = nil
do
	local ok, err = pcall(function()
		stores = {
			players = DataStoreService:GetDataStore("RUNSteps_Jugadores"),
			world = DataStoreService:GetOrderedDataStore("RUNSteps_TopPasos"),
			donors = DataStoreService:GetOrderedDataStore("RUNSteps_TopDonaciones"),
		}
		-- una lectura de prueba: en Studio sin publicar esto falla
		stores.players:GetAsync("prueba")
	end)
	if not ok then
		stores = nil
		warn("[Datos] Sin DataStores (¿el juego no está publicado?):", err)
	end
end

local function weekStore()
	return DataStoreService:GetOrderedDataStore("RUNSteps_Semana_" .. weekIndex())
end

-- ── Perfil de cada jugador (en memoria mientras juega) ──
-- { best, week, weekId, donated, lang, receipts = { [purchaseId] = true } }
local profiles = {}
local runs = {} -- [player] = { start, steps } (la partida en curso, para validar)

local function key(userId: number): string
	return "u_" .. userId
end

local function newProfile()
	return { best = 0, week = 0, weekId = weekIndex(), donated = 0, lang = nil, receipts = {}, coins = 0 }
end

local function loadProfile(player: Player)
	local p = newProfile()
	if stores then
		local ok, data = pcall(function()
			return stores.players:GetAsync(key(player.UserId))
		end)
		if ok and typeof(data) == "table" then
			p.best = tonumber(data.best) or 0
			p.week = tonumber(data.week) or 0
			p.weekId = tonumber(data.weekId) or weekIndex()
			p.donated = tonumber(data.donated) or 0
			p.lang = data.lang
			p.receipts = typeof(data.receipts) == "table" and data.receipts or {}
		end
	end
	if p.weekId ~= weekIndex() then
		p.week = 0
		p.weekId = weekIndex()
	end
	profiles[player] = p
	return p
end

-- Guarda los pasos (se queda siempre con el máximo, aunque haya dos servidores)
local function saveSteps(player: Player, steps: number)
	local p = profiles[player]
	if not p then
		return
	end
	local w = weekIndex()
	if p.weekId ~= w then
		p.week = 0
		p.weekId = w
	end
	local newBest = steps > p.best
	local newWeek = steps > p.week
	if not newBest and not newWeek then
		return
	end
	p.best = math.max(p.best, steps)
	p.week = math.max(p.week, steps)
	if not stores then
		return
	end
	local uid = player.UserId
	pcall(function()
		stores.players:UpdateAsync(key(uid), function(old)
			old = typeof(old) == "table" and old or {}
			old.best = math.max(tonumber(old.best) or 0, steps)
			if tonumber(old.weekId) ~= w then
				old.week = 0
				old.weekId = w
			end
			old.week = math.max(tonumber(old.week) or 0, steps)
			return old
		end)
	end)
	if newBest then
		pcall(function()
			stores.world:UpdateAsync(tostring(uid), function(old)
				return math.max(tonumber(old) or 0, steps)
			end)
		end)
	end
	if newWeek then
		pcall(function()
			weekStore():UpdateAsync(tostring(uid), function(old)
				return math.max(tonumber(old) or 0, steps)
			end)
		end)
	end
end

Players.PlayerAdded:Connect(function(player)
	runs[player] = { start = os.clock(), steps = 0, bonus = 0 }
	loadProfile(player)
end)
for _, player in Players:GetPlayers() do
	runs[player] = { start = os.clock(), steps = 0, bonus = 0 }
	task.spawn(loadProfile, player)
end

-- Las monedas NO se guardan: son de la partida (al morir volvés a 0)
Players.PlayerRemoving:Connect(function(player)
	local run = runs[player]
	if run and run.steps > 0 then
		saveSteps(player, run.steps)
	end
	runs[player] = nil
	profiles[player] = nil
end)

game:BindToClose(function()
	for player, run in runs do
		if run.steps > 0 then
			saveSteps(player, run.steps)
		end
	end
end)

-- ── Pasos que manda el cliente ──
-- Se aceptan solo si son posibles: un paso dura 0.22 s, así que no se pueden
-- dar más de ~5 pasos por segundo desde que empezó la partida.
local MAX_RATE = 5
stepsEv.OnServerEvent:Connect(function(player, steps, finished)
	local run = runs[player]
	if not run or typeof(steps) ~= "number" or steps ~= steps then
		return
	end
	steps = math.floor(steps)
	if steps < 0 then
		return
	end
	local limit = (os.clock() - run.start) * MAX_RATE + 10 + run.bonus -- (+ lo que dan los boosts comprados)
	if steps > limit then
		warn(string.format("[Datos] %s mandó %d pasos (máximo posible %d): no se guardan", player.Name, steps, limit))
		steps = 0
	end
	run.steps = math.max(run.steps, steps)
	if finished then
		if run.steps > 0 then
			task.spawn(saveSteps, player, run.steps)
		end
		runs[player] = { start = os.clock(), steps = 0, bonus = 0 } -- empieza otra partida
		local p = profiles[player]
		if p then
			p.coins = 0 -- las monedas son de cada partida
		end
	end
end)

-- ── Idioma ──
langEv.OnServerEvent:Connect(function(player, code)
	if typeof(code) ~= "string" or #code > 4 then
		return
	end
	local p = profiles[player]
	if p then
		p.lang = code
	end
	if stores then
		local uid = player.UserId
		task.spawn(pcall, function()
			stores.players:UpdateAsync(key(uid), function(old)
				old = typeof(old) == "table" and old or {}
				old.lang = code
				return old
			end)
		end)
	end
end)

profileFn.OnServerInvoke = function(player)
	local p = profiles[player]
	local waited = 0
	while not p and waited < 10 do
		task.wait(0.2)
		waited += 0.2
		p = profiles[player]
	end
	if not p then
		return { ok = false, reason = "error" }
	end
	return {
		ok = stores ~= nil,
		reason = if stores then nil else "sin_datos",
		lang = p.lang,
		best = p.best,
		week = if p.weekId == weekIndex() then p.week else 0,
		donated = p.donated,
	}
end

-- ── Monedas que gana el cliente (una por entidad echada o frenada) ──
-- Como mucho una cada 1,5 s: las entidades no aparecen más seguido que eso.
local lastCoin = {}
coinEv.OnServerEvent:Connect(function(player, testAmount)
	local p = profiles[player]
	if not p then
		return
	end
	-- solo en Studio: PruebaMonedas fija el saldo para probar las compras
	if typeof(testAmount) == "number" then
		if game:GetService("RunService"):IsStudio() then
			p.coins = math.max(0, math.floor(testAmount))
		end
		return
	end
	local t = os.clock()
	if lastCoin[player] and t - lastCoin[player] < 1.5 then
		return
	end
	lastCoin[player] = t
	p.coins += 1
end)

-- ── Compras con monedas (las ventanas de error cada 500 pasos) ──
local OF = Config.OFERTAS
buyFn.OnServerInvoke = function(player, kind, mult)
	local p = profiles[player]
	if not p then
		return { ok = false }
	end
	-- los boosts gratis de la tienda de descanso (x3, x4, x5 en los pasos 3000 y 5000)
	if kind == "regalo" then
		local run = runs[player]
		if not run or typeof(mult) ~= "number" or not table.find({ 3, 4, 5 }, mult) then
			return { ok = false, coins = p.coins }
		end
		run.gifts = run.gifts or {}
		local n = run.gifts[mult] or 0
		local reached = 0
		for _, step in Config.DESCANSOS do
			if run.steps >= step - 50 then
				reached += 1
			end
		end
		if n >= reached then
			return { ok = false, coins = p.coins }
		end
		run.gifts[mult] = n + 1
		run.bonus += OF.BOOST_SECONDS * MAX_RATE * (mult - 1)
		return { ok = true, coins = p.coins }
	end
	local price = nil
	if kind == "escudo" or kind == "llave" then
		price = OF.PRECIO[kind]
	elseif kind == "boost" and typeof(mult) == "number" then
		price = OF.BOOST_PRICE[mult]
	end
	if not price then
		return { ok = false, coins = p.coins }
	end
	if p.coins < price then
		return { ok = false, reason = "pocas", coins = p.coins }
	end
	p.coins -= price
	local run = runs[player]
	if kind == "boost" and run then
		-- el boost deja dar más pasos por segundo durante ese minuto
		run.bonus += OF.BOOST_SECONDS * MAX_RATE * (mult - 1)
	end
	return { ok = true, coins = p.coins }
end

-- ── Rankings (top 100; se piden a Roblox como mucho una vez por minuto) ──
local names = {}
local function fillNames(ids: { number })
	local missing = {}
	for _, id in ids do
		if not names[id] then
			table.insert(missing, id)
		end
	end
	if #missing > 0 then
		local ok, infos = pcall(function()
			return UserService:GetUserInfosByUserIdsAsync(missing)
		end)
		if ok then
			for _, info in infos do
				names[info.Id] = info.DisplayName
			end
		end
		for _, id in missing do
			if not names[id] then
				local ok2, n = pcall(function()
					return Players:GetNameFromUserIdAsync(id)
				end)
				names[id] = if ok2 then n else ("#" .. id)
			end
		end
	end
end

local cache = {}
local CACHE_SECONDS = 60
local function topOf(kind: string)
	local c = cache[kind]
	if c and os.clock() - c.at < CACHE_SECONDS then
		return c.rows
	end
	local store = if kind == "mundial" then stores.world elseif kind == "semanal" then weekStore() else stores.donors
	local ok, rows = pcall(function()
		local page = store:GetSortedAsync(false, 100):GetCurrentPage()
		local out = {}
		local ids = {}
		for _, entry in page do
			local id = tonumber(entry.key)
			if id then
				table.insert(out, { id = id, value = entry.value })
				table.insert(ids, id)
			end
		end
		fillNames(ids)
		for _, r in out do
			r.name = names[r.id]
		end
		return out
	end)
	if not ok then
		warn("[Datos] No se pudo leer el ranking", kind, rows)
		return nil
	end
	cache[kind] = { at = os.clock(), rows = rows }
	return rows
end

rankingFn.OnServerInvoke = function(player, kind)
	if kind ~= "mundial" and kind ~= "semanal" and kind ~= "donadores" then
		return { ok = false, reason = "error" }
	end
	if not stores then
		return { ok = false, reason = "sin_datos" }
	end
	local rows = topOf(kind)
	if not rows then
		return { ok = false, reason = "error" }
	end
	return { ok = true, rows = rows, me = player.UserId }
end

-- ── Donaciones ──
-- Cada monto es un "producto de desarrollador" (crearlos es gratis). Sus
-- números van en Config.DONACIONES cuando el juego esté publicado.
local amountOf = {}
for _, d in DON do
	if d.product and d.product > 0 then
		amountOf[d.product] = d.robux
	end
end

MarketplaceService.ProcessReceipt = function(info)
	local amount = amountOf[info.ProductId]
	if not amount then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not stores then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local uid = info.PlayerId
	local total = nil
	-- se anota el recibo junto con el total, así una compra nunca se cuenta dos veces
	local ok = pcall(function()
		stores.players:UpdateAsync(key(uid), function(old)
			old = typeof(old) == "table" and old or {}
			old.receipts = typeof(old.receipts) == "table" and old.receipts or {}
			if old.receipts[info.PurchaseId] then
				total = tonumber(old.donated) or 0
				return nil -- ya estaba contada
			end
			old.receipts[info.PurchaseId] = os.time()
			-- se guardan solo los últimos 50 recibos
			local list = {}
			for id, at in old.receipts do
				table.insert(list, { id = id, at = at })
			end
			if #list > 50 then
				table.sort(list, function(a, b)
					return a.at > b.at
				end)
				for i = 51, #list do
					old.receipts[list[i].id] = nil
				end
			end
			old.donated = (tonumber(old.donated) or 0) + amount
			total = old.donated
			return old
		end)
	end)
	if not ok or not total then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	pcall(function()
		stores.donors:SetAsync(tostring(uid), total)
	end)
	cache.donadores = nil
	local player = Players:GetPlayerByUserId(uid)
	if player then
		local p = profiles[player]
		if p then
			p.donated = total
		end
		thanksEv:FireClient(player, amount, total)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end
