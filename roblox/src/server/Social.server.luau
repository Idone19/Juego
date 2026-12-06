-- ─────────────────────────────────────────────────────────────
-- TIENDA SOCIAL
-- El juego es individual, salvo en las tiendas: los que están en la MISMA tienda
-- (la del paso 1000 es la misma para todos; las de descanso, si coinciden en el
-- mismo paso) se ven, chatean y se hablan por voz. Dura hasta que cada uno sale
-- o hasta 3 minutos. Fuera de la sala no hay avatar, chat ni voz.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local MAX_TIME = 180

local remotes = ReplicatedStorage:WaitForChild("Remotos")
local ev = Instance.new("RemoteEvent") -- ("entrar", col) / ("salir") ; al cliente: ("sala", {userIds}, canal)
ev.Name = "TiendaSocial"
ev.Parent = remotes
local posEv = Instance.new("UnreliableRemoteEvent") -- (posición de los ojos, yaw)
posEv.Name = "TiendaPos"
posEv.Parent = remotes

local rooms = {} -- clave -> { [player] = entradoEn }
local roomOf = {} -- player -> clave

local function channelFor(key: string): TextChannel?
	local folder = TextChatService:FindFirstChild("TextChannels")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "TextChannels"
		folder.Parent = TextChatService
	end
	local name = "Tienda_" .. key
	local ch = folder:FindFirstChild(name)
	if not ch then
		ch = Instance.new("TextChannel")
		ch.Name = name
		ch.Parent = folder
	end
	return ch
end

-- la voz: cada uno solo se escucha con los de su sala (Audio API)
local function setVoice(player: Player, allowed: { number })
	local input = player:FindFirstChildWhichIsA("AudioDeviceInput", true)
	if input then
		pcall(function()
			input.AccessType = Enum.AccessModifierType.Allow
			input:SetUserIdAccessList(allowed)
		end)
	end
end

local function refresh(key: string)
	local room = rooms[key]
	if not room then
		return
	end
	local ids = {}
	for p in room do
		table.insert(ids, p.UserId)
	end
	local ch = channelFor(key)
	for p in room do
		setVoice(p, ids)
		ev:FireClient(p, "sala", ids, ch)
	end
end

local function leave(player: Player)
	local key = roomOf[player]
	if not key then
		return
	end
	roomOf[player] = nil
	rooms[key][player] = nil
	setVoice(player, {})
	local ch = channelFor(key)
	if ch then
		local src = ch:FindFirstChild(player.Name)
		if src then
			src:Destroy()
		end
	end
	if player.Character then
		player.Character:Destroy()
		player.Character = nil
	end
	ev:FireClient(player, "sala", {}, nil)
	if next(rooms[key]) == nil then
		rooms[key] = nil
	else
		refresh(key)
	end
end

ev.OnServerEvent:Connect(function(player, action, col)
	if action == "entrar" and typeof(col) == "number" then
		leave(player)
		local key = tostring(math.floor(col))
		rooms[key] = rooms[key] or {}
		rooms[key][player] = os.clock()
		roomOf[player] = key
		local ch = channelFor(key)
		pcall(function()
			ch:AddUserAsync(player.UserId)
		end)
		pcall(function()
			player:LoadCharacter()
		end)
		local char = player.Character
		if char then
			for _, d in char:GetDescendants() do
				if d:IsA("BasePart") then
					d.CanCollide = false
					d.CanQuery = false
				end
			end
			local root = char:FindFirstChild("HumanoidRootPart")
			if root then
				root.Anchored = true -- (la tienda la arma cada cliente: el servidor no tiene piso)
				root.CFrame = CFrame.new(Config.TIENDA.ORIGIN + Vector3.new(0, -500, 0))
			end
		end
		refresh(key)
	elseif action == "salir" then
		leave(player)
	end
end)

posEv.OnServerEvent:Connect(function(player, eye, yaw)
	if not roomOf[player] or typeof(eye) ~= "Vector3" or typeof(yaw) ~= "number" then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return
	end
	local feet = eye.Y - Config.EYE_HEIGHT
	local y = feet + hum.HipHeight + root.Size.Y / 2
	root.CFrame = CFrame.new(eye.X, y, eye.Z) * CFrame.Angles(0, -yaw - math.pi / 2, 0)
end)

Players.PlayerRemoving:Connect(leave)

-- a los 3 minutos se termina el momento social (la tienda sigue, pero solo)
task.spawn(function()
	while true do
		task.wait(2)
		for key, room in rooms do
			for p, t in room do
				if os.clock() - t > MAX_TIME then
					leave(p)
				end
			end
		end
	end
end)
