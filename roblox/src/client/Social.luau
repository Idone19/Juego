-- ─────────────────────────────────────────────────────────────
-- TIENDA SOCIAL (cliente): ver Social.server.luau
-- En la tienda se ven los avatares de los que están en la misma tienda, y se
-- abre el chat (y la voz). Afuera, cada uno vuelve a su pasillo solo.
-- ─────────────────────────────────────────────────────────────
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Social = {}
local mates: { [number]: boolean } = {}
local inside = false
local ev, posEv

task.spawn(function()
	local rem = ReplicatedStorage:WaitForChild("Remotos", 30)
	ev = rem and rem:WaitForChild("TiendaSocial", 30)
	posEv = rem and rem:WaitForChild("TiendaPos", 30)
	if ev then
		ev.OnClientEvent:Connect(function(kind, ids, channel)
			if kind ~= "sala" then
				return
			end
			mates = {}
			for _, id in ids do
				mates[id] = true
			end
			local social = inside and #ids > 1
			pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, social)
			end)
			pcall(function()
				TextChatService.ChatWindowConfiguration.Enabled = social
				TextChatService.ChatInputBarConfiguration.Enabled = social
				if channel then
					TextChatService.ChatInputBarConfiguration.TargetTextChannel = channel
				end
			end)
		end)
	end
end)

function Social.enter(col: number)
	inside = true
	if ev then
		ev:FireServer("entrar", col)
	end
end

function Social.leave()
	if not inside then
		return
	end
	inside = false
	if ev then
		ev:FireServer("salir")
	end
end

-- solo se ven los avatares de tu sala (el tuyo no: la cámara está en tus ojos)
local function setVisible(char: Model, on: boolean)
	local v = if on then 0 else 1
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			d.LocalTransparencyModifier = v
		end
	end
end

local sendT = 0
RunService.RenderStepped:Connect(function(dt)
	for _, p in Players:GetPlayers() do
		if p.Character then
			setVisible(p.Character, inside and p ~= player and mates[p.UserId] == true)
		end
	end
	sendT += dt
	if inside and posEv and sendT > 0.1 then
		sendT = 0
		local cf = camera.CFrame
		local lv = cf.LookVector
		posEv:FireServer(cf.Position, math.atan2(lv.Z, lv.X))
	end
end)

return Social
