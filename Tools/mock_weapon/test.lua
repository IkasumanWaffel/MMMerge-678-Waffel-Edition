local SCRIPT_MULT, SCRIPT_FLAT = arg[1], arg[2]
local function load(script)
	arg = {script}
	package.loaded = {}
	return dofile("/tmp/mock/run.lua")
end
local function avg(t) return (t.Mod1DiceCount * (t.Mod1DiceSides + 1)) / 2 + t.Mod2 end
-- the four characters (current stats from the screenshots; base stats for the requirements)
local PARTY = {
	{name = "Russel (Mace)",        M = 115, A = 55, I = 61, P = 60, MightBase = 25, AccuracyBase = 15, IntellectBase = 21, PersonalityBase = 15,
	 main = 66, skill = {6, 5 + 128}},
	{name = "Murdoc (Staff)",       M = 115, A = 55, I = 55, P = 52, MightBase = 25, AccuracyBase = 15, IntellectBase = 15, PersonalityBase = 7,
	 main = 863, skill = {0, 5 + 64}},
	{name = "2-D (Longsword+Dagger)", M = 105, A = 65, I = 57, P = 60, MightBase = 15, AccuracyBase = 25, IntellectBase = 17, PersonalityBase = 15,
	 main = 1, extra = 817, skill = {1, 5 + 128, 2, 5 + 64}},
}
local results = {}
for _, which in ipairs({"mult", "flat"}) do
	local E = load(which == "mult" and SCRIPT_MULT or SCRIPT_FLAT)
	results[which] = {}
	for pi, c in ipairs(PARTY) do
		local p = E.newPlayer(pi, c)
		for k = 1, #c.skill, 2 do p.Skills[c.skill[k]] = c.skill[k + 1] end
		E.equip(p, "Main", c.main, 0)
		if c.extra then E.equip(p, "Extra", c.extra, 0) end
		-- consistency: the screen's range against the hook on the lowest and highest rolls
		local function hand(n, h)
			local t = E.ITEMS[n]
			local lo, hi = t.Mod1DiceCount, t.Mod1DiceCount * t.Mod1DiceSides
			local gLo, gHi = E.hooked(pi, h, lo, t.Mod2), E.hooked(pi, h, hi, t.Mod2)
			return lo + t.Mod2, hi + t.Mod2, gLo, gHi, E.hooked(pi, h, math.floor(avg(t) - t.Mod2 + 0.5), t.Mod2)
		end
		local lo, hi, gLo, gHi, gAvg = hand(c.main, "Main")
		local r = {name = c.name, raw = string.format("%d-%d", lo, hi), hit = string.format("%d-%d", gLo, gHi), avg = gAvg}
		if c.extra then
			local lo2, hi2, gLo2, gHi2, gAvg2 = hand(c.extra, "Extra")
			r.raw = r.raw .. string.format(" + %d-%d", lo2, hi2); r.hit = r.hit .. string.format(" + %d-%d", gLo2, gHi2); r.avg = r.avg + gAvg2
		end
		local smin, smax = E.MF.WeaponScaleRange(p, (lo + (c.extra and E.ITEMS[c.extra].Mod1DiceCount + E.ITEMS[c.extra].Mod2 or 0)),
			(hi + (c.extra and E.ITEMS[c.extra].Mod1DiceCount * E.ITEMS[c.extra].Mod1DiceSides + E.ITEMS[c.extra].Mod2 or 0)))
		r.screen = string.format("%d-%d", smin, smax)
		r.vanilla = avg(E.ITEMS[c.main]) + (c.extra and avg(E.ITEMS[c.extra]) or 0) + E.effect(c.M)
		r.meets = tostring(E.MF.WeaponMeetsReq(p, c.main, 0))
		results[which][pi] = r
	end
end
print(string.format("%-24s %-14s | %-18s %-12s %6s | %-18s %-12s %6s | %7s", "character", "weapon roll",
	"MULT hook min-max", "screen", "avg", "FLAT hook min-max", "screen", "avg", "vanilla"))
for pi, c in ipairs(PARTY) do
	local m, f = results.mult[pi], results.flat[pi]
	print(string.format("%-24s %-14s | %-18s %-12s %6.1f | %-18s %-12s %6.1f | %7.1f  meets %s", c.name, m.raw, m.hit, m.screen, m.avg,
		f.hit, f.screen, f.avg, m.vanilla, m.meets))
end

-- the general picture: a mace (Might B, Accuracy E), its roll's average, Accuracy 60 throughout
print("\nMace 2d4+7 (avg 12), Accuracy 60, requirements met: average hit")
print(string.format("%-8s %-6s %8s %8s %8s", "Might", "level", "vanilla", "flat", "mult"))
local rows = {}
for k, script in ipairs({SCRIPT_MULT, SCRIPT_FLAT}) do
	local E = load(script)
	for _, M in ipairs({25, 60, 115, 200}) do
		for _, L in ipairs({0, 4, 8}) do
			local key = M * 100 + L
			rows[key] = rows[key] or {M = M, L = L, vanilla = 12 + E.effect(M)}
			local p = E.newPlayer(9, {M = M, A = 60, I = 10, P = 10, MightBase = 100, AccuracyBase = 100, IntellectBase = 10, PersonalityBase = 10})
			p.Skills[6] = 20 + 128
			E.equip(p, "Main", 68, L)
			rows[key][k] = E.hooked(9, "Main", 5, 7)
		end
	end
end
for _, M in ipairs({25, 60, 115, 200}) do
	for _, L in ipairs({0, 4, 8}) do
		local r = rows[M * 100 + L]
		print(string.format("%-8d %-6d %8d %8d %8d", M, L, r.vanilla, r[2], r[1]))
	end
end
