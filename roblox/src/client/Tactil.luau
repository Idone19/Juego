-- ─────────────────────────────────────────────────────────────
-- CELULAR: ¿se está jugando con pantalla táctil?
-- Si el dispositivo tiene pantalla táctil y no tiene teclado, el juego se pone
-- solo en modo celular (botones en pantalla en vez de teclas).
-- Prueba en Studio: workspace:SetAttribute("PruebaCelular", true) lo fuerza
-- (false lo apaga; nil vuelve a detectarlo solo).
-- ─────────────────────────────────────────────────────────────
local UserInputService = game:GetService("UserInputService")

local Tactil = {}

function Tactil.on(): boolean
	local forced = workspace:GetAttribute("PruebaCelular")
	if forced ~= nil then
		return forced == true
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

return Tactil
