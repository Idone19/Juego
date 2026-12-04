-- ─────────────────────────────────────────────────────────────
-- PASILLO INFINITO (la misma generación que la versión web)
-- No se guarda ningún mapa: cada casilla se calcula con un hash a partir de
-- su número, así que volver a mirar atrás muestra lo mismo que ya pasaste.
--   fila 0: pared exterior   fila 1: huecos de un lado   fila 2: pasillo
--   fila 3: huecos del otro lado   fila 4: pared exterior
-- ─────────────────────────────────────────────────────────────
local Config = require(script.Parent.Config)

local Corridor = {}

Corridor.seed = math.random(0, 0x7fffffff) -- pasillo distinto en cada partida
Corridor.doorPassed = false
-- Las puertas de descanso (la tienda otra vez, pasos 3000 y 5000): columna -> pasada
Corridor.restCols = {}
for _, step in Config.DESCANSOS do
	Corridor.restCols[step + 2] = true
end
Corridor.restPassed = {}

function Corridor.isRestDoor(cx: number): boolean
	return Corridor.restCols[cx] == true
end

-- Multiplicación de 32 bits (como Math.imul de JavaScript)
local function imul(a, b)
	a = bit32.band(a, 0xFFFFFFFF)
	b = bit32.band(b, 0xFFFFFFFF)
	local ah, al = bit32.rshift(a, 16), bit32.band(a, 0xFFFF)
	local bh, bl = bit32.rshift(b, 16), bit32.band(b, 0xFFFF)
	local mid = bit32.band(ah * bl + al * bh, 0xFFFF)
	return bit32.band(al * bl + bit32.lshift(mid, 16), 0xFFFFFFFF)
end

-- Hash entero -> número en [0, 1)  (idéntico al de la web)
function Corridor.hash(n: number, salt: number): number
	local h = bit32.band((n * 374761393 + salt * 668265263 + Corridor.seed) % 4294967296, 0xFFFFFFFF)
	h = imul(bit32.bxor(h, bit32.rshift(h, 13)), 1274126177)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h / 4294967296
end

function Corridor.isNicheColumn(cx: number): boolean
	if cx < 3 then
		return false -- el inicio queda limpio
	end
	-- sin huecos pegados: la columna anterior no puede ser hueco también
	return Corridor.hash(cx, 1) < Config.NICHE_CHANCE and Corridor.hash(cx - 1, 1) >= Config.NICHE_CHANCE
end

-- '#' pared, '.' piso, 'D' la puerta de la tienda
function Corridor.tileAt(cx: number, cy: number): string
	if cy <= 0 or cy >= Config.MAP_H - 1 then
		return "#"
	end
	if cx <= 0 then
		return "#" -- pared detrás del punto de inicio
	end
	if cx == Config.DOOR_COL then
		return if cy == Config.CORRIDOR_Y then "D" else "#"
	end
	if cx > Config.DOOR_COL and not Corridor.doorPassed then
		return "#"
	end
	if Corridor.restCols[cx] then
		return if cy == Config.CORRIDOR_Y then "D" else "#"
	end
	for col in Corridor.restCols do
		if cx > col and not Corridor.restPassed[col] then
			return "#"
		end
	end
	if cy == Config.CORRIDOR_Y then
		return "."
	end
	if not Corridor.isNicheColumn(cx) then
		return "#"
	end
	local side = Corridor.hash(cx, 2)
	local top = side < 0.45 or side >= 0.9 -- 45% de un lado, 45% del otro, 10% ambos
	local bottom = side >= 0.45
	local open = if cy == 1 then top else bottom
	return if open then "." else "#"
end

function Corridor.isOpen(cx: number, cy: number): boolean
	return Corridor.tileAt(cx, cy) == "."
end

-- Columna del pasillo que corresponde a un número de pasos
function Corridor.stepToColumn(step: number): number
	if step <= Config.SHOP_DOOR_STEP then
		return math.floor(1.5 + step)
	end
	return math.floor(step + 3.5)
end

return Corridor
