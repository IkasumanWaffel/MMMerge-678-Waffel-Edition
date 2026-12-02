arg = {"/home/claude/mmmerge-678-waffel-edition/General/MMMWE_WeaponReinforce.lua"}
local E = dofile("/tmp/mock/run.lua")
local p = E.newPlayer(1, {Name = "Russel", M = 115, A = 55, I = 61, P = 60, MightBase = 100, AccuracyBase = 15, IntellectBase = 21, PersonalityBase = 15})
p.Skills[6] = 20 + 128
Party[0] = p
for _, ch in ipairs({0, 9004, 9008, 9104}) do
	print(("--- Temple Mace, Charges %d"):format(ch), E.MF.WeaponCardLines(68, ch))
	E.equip(p, "Main", 68, 0); p.Items[#p.Items].Charges = ch
	local t = E.ITEMS[68]
	print("hook lo/hi:", E.hooked(1, "Main", t.Mod1DiceCount, t.Mod2), E.hooked(1, "Main", t.Mod1DiceCount * t.Mod1DiceSides, t.Mod2))
end
p.MightBase = 10
print("--- unmet", E.MF.WeaponCardLines(68, 0))
