arg = {"/home/claude/mmmerge-678-waffel-edition/General/MMMWE_WeaponReinforce.lua"}
local E = dofile("/tmp/mock/run.lua")
E.MF.OreItems = {[686] = 1, [687] = 2, [688] = 3, [689] = 4, [690] = 5, [691] = 6, [1488] = 1}
local ore = {[686] = 5, [687] = 50, [688] = 100, [689] = 500, [690] = 1000, [691] = 2000, [1488] = 5}
for n, v in pairs(ore) do E.ITEMS[n] = {Value = v, Name = "ore"} end
for _, ch in ipairs({0, 9001, 9004, 9006, 9010, 9100, 9104, 9504}) do
	local w = E.MF.WeaponWorkValue({Number = 68, Charges = ch})
	print(("Temple Mace (400), Charges %d: work %d, value %d, sells for ~%d more"):format(ch, w, 400 + w, w // 2))
end
