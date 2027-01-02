local _, ns = ...

-- The health of a character, for the shading behind the timers rows.
--
-- Out of combat the client hands the numbers out as plain values, so the bar is
-- simply current / max. In a fight health comes back as a **secret value**: it
-- cannot be read, compared or calculated with. The engine can still do the work
-- for us - UnitHealthPercent takes a curve (C_CurveUtil) that maps the secret
-- health percent to whatever we need, and the answer is a secret number that
-- goes straight into a widget setter (SetAlpha, SetWidth).
--
-- Percent is the 0..1 scale (the default of the curve domain): a linear curve
-- from 0 to the bar width gives the width, step curves give one alpha per band
-- (red under 30 %, yellow 30-60 %, green above).
local Health = {}
ns.Health = Health

Health.ALPHA = 0.30 -- how strong the health bar is behind the row text
Health.RED, Health.YELLOW, Health.GREEN = 1, 2, 3

local function plainNumber(value)
	if value == nil or ns.IsHidden(value) then
		return nil
	end
	return tonumber(value)
end

-- health / max as a fraction (0..1), or nil when the client hides it
function Health.Percent(unit)
	local hpFn = rawget(_G, "UnitHealth")
	local maxFn = rawget(_G, "UnitHealthMax")
	if not unit or not hpFn or not maxFn then
		return nil
	end
	local okHp, hp = pcall(hpFn, unit)
	local okMax, max = pcall(maxFn, unit)
	if not okHp or not okMax then
		return nil
	end
	hp, max = plainNumber(hp), plainNumber(max)
	if not hp or not max or max <= 0 then
		return nil
	end
	if hp <= 0 then
		return 0
	end
	if hp >= max then
		return 1
	end
	return hp / max
end

-- The colour band of a fraction: red, yellow or green.
function Health.Band(pct)
	if not pct then
		return nil
	elseif pct < 0.3 then
		return Health.RED
	elseif pct < 0.6 then
		return Health.YELLOW
	end
	return Health.GREEN
end

-- curves --------------------------------------------------------------------

local function makeCurve(kind, points)
	local curves = rawget(_G, "C_CurveUtil")
	local E = rawget(_G, "Enum")
	if not (curves and curves.CreateCurve and E and E.LuaCurveType) then
		return nil
	end
	local ok, curve = pcall(function()
		local c = curves.CreateCurve()
		c:SetType(E.LuaCurveType[kind] or E.LuaCurveType.Step)
		for i = 1, #points, 2 do
			c:AddPoint(points[i], points[i + 1])
		end
		return c
	end)
	return ok and curve or nil
end

local variant -- 1 or 2: which UnitHealthPercent argument order answers here

-- A secret number, or nil when the client will not answer through a curve.
local function isAnswer(value)
	return ns.IsHidden(value) or type(value) == "number"
end

local function curveAnswer(unit, curve)
	local fn = rawget(_G, "UnitHealthPercent")
	if not unit or not curve or not fn then
		return nil
	end
	if variant ~= 2 then
		local ok, value = pcall(fn, unit, false, curve) -- (unit, usePredicted, curve)
		if ok and isAnswer(value) then
			variant = 1
			return value
		end
	end
	if variant ~= 1 then
		local ok, value = pcall(fn, unit, curve) -- (unit, curve)
		if ok and isAnswer(value) then
			variant = 2
			return value
		end
	end
	return nil
end

local widthCurves = {} -- [maxWidth] = curve or false
local bandCurves = {} -- [band] = curve or false

local function widthCurve(maxWidth)
	local curve = widthCurves[maxWidth]
	if curve == nil then
		curve = makeCurve("Linear", { 0, 0, 1, maxWidth }) or false
		widthCurves[maxWidth] = curve
	end
	return curve or nil
end

local function bandCurve(band)
	local curve = bandCurves[band]
	if curve == nil then
		local a = Health.ALPHA
		local points
		if band == Health.GREEN then
			points = { 0, 0, 0.6, a }
		elseif band == Health.YELLOW then
			points = { 0, 0, 0.3, a, 0.6, 0 }
		else
			points = { 0, a, 0.3, 0 }
		end
		curve = makeCurve("Step", points) or false
		bandCurves[band] = curve
	end
	return curve or nil
end

-- Everything a row needs to draw: the bar width in pixels and one alpha per
-- colour band. With a plain fraction those are plain numbers; with hidden
-- health they are the engine's secret answers (never compare or check them in
-- Lua - the booleans say which entries are there).
function Health.Bar(unit, pct, maxWidth)
	if pct then
		local band = Health.Band(pct)
		local alpha, hasAlpha = {}, {}
		for b = Health.RED, Health.GREEN do
			alpha[b] = (b == band) and Health.ALPHA or 0
			hasAlpha[b] = b == band
		end
		return {
			plain = true,
			width = math.floor(pct * maxWidth + 0.5),
			hasWidth = true,
			alpha = alpha,
			hasAlpha = hasAlpha,
		}
	end
	if not unit then
		return nil
	end
	local wCurve = widthCurve(maxWidth)
	local width = wCurve and curveAnswer(unit, wCurve) or nil
	local hasWidth = width ~= nil and isAnswer(width)
	local alpha, hasAlpha = {}, {}
	local any = false
	for b = Health.RED, Health.GREEN do
		local curve = bandCurve(b)
		local value = curve and curveAnswer(unit, curve) or nil
		if value ~= nil and isAnswer(value) then
			alpha[b] = value
			hasAlpha[b] = true
			any = true
		else
			hasAlpha[b] = false
		end
	end
	if not hasWidth and not any then
		return nil
	end
	return { plain = false, width = width, hasWidth = hasWidth, alpha = alpha, hasAlpha = hasAlpha }
end

-- For /sph diag: what this client answers for one unit.
function Health.Describe(unit, maxWidth)
	local pct = Health.Percent(unit)
	local bar = Health.Bar(unit, pct, maxWidth or 284)
	return ("%s pct=%s bar=%s"):format(tostring(unit),
		pct and ("%.2f"):format(pct) or "hidden",
		bar and (bar.plain and "plain" or "curves") or "none")
end
