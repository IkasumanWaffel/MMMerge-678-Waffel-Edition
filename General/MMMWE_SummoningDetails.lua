-- Phase 5.5. Read-only ability metadata and native spellbook-style details.
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local SCHOOL_TEXT = {
	Fire=Tx"Summon a Fire Elemental to fight for you.",
	Air=Tx"Summon an Air Elemental to fight for you.",
	Water=Tx"Summon a Water Elemental to fight for you.",
	Earth=Tx"Summon an Earth Elemental to fight for you.",
	Light=Tx"Summon a Light Elemental to fight for you.",
	Dark=Tx"Summon an undead servant to fight for you.",
}
local COMMAND_TEXT = {
	Recall=Tx"Return your servant to the party.",
	Reinforce=Tx"Restore a portion of your servant's maximum health, up to its missing HP.",
	Empower=Tx"Temporarily strengthen your servant's basic attacks and shorten their recovery.",
	Sacrifice=Tx"Consume your servant to damage each nearby hostile creature.",
	Dismiss=Tx"Remove your servant immediately.",
}
local COMMAND_TITLE = {Recall=Tx"Recall", Reinforce=Tx"Reinforce", Empower=Tx"Empower",
	Sacrifice=Tx"Sacrifice", Dismiss=Tx"Dismiss"}
local TIER = {Tx"Novice", Tx"Expert", Tx"Master", Tx"Grandmaster", Tx"Legendary"}
local DARK_NAME, ELEMENTAL_NAME = Tx"Summon Undead", Tx"Summon %s Elemental"
local SCHOOL_NAME = {Fire=Tx"Fire", Air=Tx"Air", Water=Tx"Water", Earth=Tx"Earth", Light=Tx"Light", Dark=Tx"Dark"}
local RES_NAME = {Mind=Tx"Mind", Body=Tx"Body", Phys=Tx"Physical"}
local DAMAGE = {[const.Damage.Phys]=Tx"Physical"}
for school, name in pairs(SCHOOL_NAME) do DAMAGE[const.Damage[school]]=name end

local function damageName(kind)
	return DAMAGE[kind] or Tx"Unknown"
end

function MF.GetSummoningAbilityName(key)
	if key=="Dark" then return DARK_NAME end
	if SCHOOL_NAME[key] then return string.format(ELEMENTAL_NAME,SCHOOL_NAME[key]) end
	return COMMAND_TITLE[key]
end

-- A virtual ability key and a localized snapshot, suitable for any UI.
function MF.GetSummoningAbilityInfo(player, key)
	local description = SCHOOL_TEXT[key]
	if description then
		local ready, reason = MF.GetSummonAvailability(player, key)
		local preview = MF.GetSummonStats(player,key)
		return {Key=key, Kind="Summon", Ready=ready, Reason=reason, Description=description,
			Title=MF.GetSummoningAbilityName(key),
			Progression=MF.GetSummonProgression(key), Preview=preview,
			NatureBond=preview and preview.NatureBond or MF.GetSummonNatureBond(player)}
	end
	description=COMMAND_TEXT[key]
	if description then
		local ready,reason,command=MF.GetSummonCommandAvailability(player,key)
		if key=="Empower" and Game.TurnBased then description=Tx"Temporarily strengthen your servant's basic attacks." end
		return {Key=key, Kind="Command", Ready=ready, Reason=reason, Description=description,
			Title=MF.GetSummoningAbilityName(key), Command=command, Active=MF.GetActiveSummonInfo(player)}
	end
end

local function add(rows, format, ...)
	rows[#rows+1]={Text=select("#",...)>0 and string.format(format,...) or format}
end

local function labeled(rows,label,text,tone,gap)
	rows[#rows+1]={Label=label,Text=text,Tone=tone,Gap=gap}
end

local function percent(value)
	return math.floor(value*100+.5)
end

local function passiveRows(rows, p)
	if not p then return end
	labeled(rows,p.Name,p.Description,"accent",true)
	add(rows,Tx"Applies to %s",p.Eligibility)
	if p.Enabled==false then add(rows,Tx"Passive currently inactive") end
	if p.PhysicalResistanceBonus then
		add(rows,Tx"+%d Physical resistance (cap %d)",p.PhysicalResistanceBonus,p.PhysicalResistanceCap)
	end
	if p.HealFraction then add(rows,Tx"Heals for %d%% of HP removed",percent(p.HealFraction)) end
	if p.DamageMultiplier then add(rows,Tx"+%d%% damage against Undead",percent(p.DamageMultiplier-1)) end
	if p.ProcChance then
		if p.DurationMinutes then
			add(rows,Tx"%d%% chance to Slow for %.1f game minutes",p.ProcChance,p.DurationMinutes)
		elseif p.SplashFraction then
			add(rows,Tx"%d%% chance to splash %d%% damage within %d units (up to %d foes)",
				p.ProcChance,percent(p.SplashFraction),p.Radius,p.MaxTargets)
		end
	end
end

local function spellRow(rows,s,gap)
	if not s or not s.Eligible then return end
	labeled(rows,s.Name,string.format(Tx"%s, rank %d %s, %d%% selection",damageName(s.DamageType),
		s.Rank,TIER[s.Mastery],s.SelectionChance),"accent",gap)
end

local function summonRows(rows,a)
	local p=a.Preview
	for _, tier in ipairs(a.Progression or {}) do
		labeled(rows,TIER[tier.Tier],string.format(Tx"%s (%d SP)",tier.CreatureName,tier.Cost),
			p and p.SummonTier==tier.Tier and "current" or "mastery",tier.Tier==1)
	end
	local bond=a.NatureBond
	if bond then
		local text=bond.BonusPercent>0 and string.format(Tx"+%d%% servant max HP and lifetime",bond.BonusPercent)
			or Tx"Druid promotions increase servant max HP and lifetime."
		labeled(rows,Tx"Nature's Bond",text,"accent",true)
	end
	if not p then return end
	labeled(rows,Tx"Summon preview",p.Name,"accent",true)
	add(rows,Tx"%d max HP, %d Armor Class, Combat Level %d",p.HP,p.AC,p.CombatLevel)
	add(rows,Tx"%s basic attack - %dd%d+%d %s",p.PrimaryMissile>0 and Tx"Ranged" or Tx"Melee",
		p.Dice,p.Sides,p.Add,damageName(p.DamageType))
	add(rows,Tx"Move speed %d. Lasts %.1f game minutes.",p.Speed,p.Duration/const.Minute)
	local r=p.Resistances
	if r then
		local immunities,exceptions={damageName(p.DamageType)},{}
		for _,key in ipairs({"Mind","Body","Light","Phys"}) do
			local name=SCHOOL_NAME[key] or RES_NAME[key]
			if key~=p.School then
				if r[key]==const.MonsterImmune then
					immunities[#immunities+1]=name
				elseif r[key]~=p.Resistance then
					exceptions[#exceptions+1]=string.format(Tx"%s %d",name,r[key])
				end
			end
		end
		add(rows,Tx"Immunity - %s. Base resistance %d.",table.concat(immunities,", "),p.Resistance)
		if #exceptions>0 then add(rows,Tx"Other resistances - %s",table.concat(exceptions,", ")) end
	end
	passiveRows(rows,p.Passive)
	local recoveryText={Air=Tx"Basic attack recovery is reduced by 20%.",
		Earth=Tx"Basic attack recovery is increased by 25%.",
		Light=Tx"Basic attack recovery is reduced by 5%."}
	if p.SummonTier==5 and p.School=="Air" then
		add(rows,Tx"Basic attack recovery is reduced by 30%.")
	elseif recoveryText[p.School] then
		add(rows,recoveryText[p.School])
	end
	if recoveryText[p.School] then
		add(rows,Tx"Applies to basic melee and ranged attacks. It combines multiplicatively with Empower. Native spell recovery is unchanged.")
		if MF.IsSummonTurnRecoveryAvailable and MF.IsSummonTurnRecoveryAvailable() then
			add(rows,Tx"Applies in real time and turn-based combat.")
		else
			add(rows,Tx"Applies in real time. Turn-based basic attack recovery modifier is unavailable.")
		end
	end
	spellRow(rows,p.NativeSpell,true)
	spellRow(rows,p.NativeSpell2,not (p.NativeSpell and p.NativeSpell.Eligible))
	if p.NativeSpell and p.NativeSpell.Eligible or p.NativeSpell2 and p.NativeSpell2.Eligible then
		add(rows,Tx"Selection rolls apply when the servant can cast.")
		if p.NativeSpell and p.NativeSpell.AlwaysHitsOnContact or p.NativeSpell2 and p.NativeSpell2.AlwaysHitsOnContact then
			add(rows,Tx"Spells hit on valid contact. Resistance and immunity still apply.")
		end
		if p.NativeSpell2 and p.NativeSpell2.Eligible then
			add(rows,Tx"Spell 2 rolls only when Spell 1 is ineligible or its selection roll fails.")
		end
	end
	local s=p.SecondaryAttack
	if s and s.Eligible then
		labeled(rows,Tx"Secondary ranged attack",string.format(Tx"%s (%s), %d%% selection",
			s.Name,damageName(s.DamageType),s.SelectionChance),"accent",true)
	end
end

local function commandRows(rows,a)
	local c,m=a.Command,a.Active
	if not c then return end
	local recovery=c.Recovery==0 and Tx"No recovery" or string.format(Tx"Recovery %d ticks",c.Recovery)
	local requirement=c.Stage==1 and Tx"First promotion" or c.Stage==2 and Tx"Second promotion"
	local combatRequirement
	if c.TurnBasedTrial then
		combatRequirement=requirement and string.format(Tx"Active servant, %s. Ready turn in turn-based combat.",requirement)
			or Tx"Active servant. Ready turn in turn-based combat."
	else
		combatRequirement=requirement and string.format(Tx"Active servant, %s, real-time combat",requirement)
			or Tx"Active servant, real-time combat"
	end
	labeled(rows,Tx"Requires",combatRequirement,"accent",true)
	add(rows,recovery)
	if m then labeled(rows,Tx"Active servant",string.format(Tx"%s (%d/%d HP)",m.CreatureName,m.HP,m.FullHP),"accent",true) end
	if a.Key=="Reinforce" then
		add(rows,Tx"Heals up to %d%% of maximum HP.",percent(c.HealShare))
		if c.Heal then add(rows,Tx"%d HP available to restore.",c.Heal) end
	elseif a.Key=="Empower" then
		add(rows,Tx"Lasts %.1f game minutes. Basic attack recovery is reduced by 20%% in real time.",c.Duration/const.Minute)
		if MF.IsSummonTurnRecoveryAvailable and MF.IsSummonTurnRecoveryAvailable() then
			add(rows,Tx"Basic attack recovery is reduced by 20%% in turn-based combat. School and Empower modifiers combine multiplicatively. Native spell recovery is unchanged.")
		else
			add(rows,Tx"Turn-based basic attack recovery modifier is unavailable.")
		end
		local b,e=c.BaseAttack,c.EmpoweredAttack
		if b and e then
			add(rows,Tx"Base attack %dd%d+%d. Empowered %dd%d+%d.",b.Dice,b.Sides,b.Add,e.Dice,e.Sides,e.Add)
		elseif m then
			add(rows,Tx"Live attack %dd%d+%d. Original attack statistics unavailable.",
				m.DamageDiceCount,m.DamageDiceSides,m.DamageAdd)
		end
		if c.Remaining then add(rows,Tx"Empower remaining %.1f game minutes.",c.Remaining/const.Minute) end
	elseif a.Key=="Sacrifice" then
		add(rows,Tx"Requires learned Grandmaster or Legendary in the servant's magic school.")
		add(rows,Tx"Radius %d map units, plus the bodies of the servant and target.",c.Radius)
		add(rows,Tx"Damage uses current servant HP and current caster proficiency. Resistance reduces it. Immune targets take no damage.")
		if c.Damage then
			add(rows,Tx"%d raw %s damage per target. Hostiles in range: %d.",c.Damage,damageName(c.DamageType),c.Targets)
		end
	end
end

local function detailRows(ability)
	local rows={{Text=ability.Description}}
	if not ability.Ready and ability.Reason then labeled(rows,Tx"Unavailable",ability.Reason,"unavailable",true) end
	if ability.Kind=="Summon" then summonRows(rows,ability) else commandRows(rows,ability) end
	local cost=ability.Preview and ability.Preview.Cost or ability.Command and ability.Command.Cost
	return rows, cost and string.format(Tx"Spell Points: %d",cost)
end

function MF.GetSummoningDetailText(ability)
	local rows,footer=detailRows(ability)
	local text={}
	for i,row in ipairs(rows) do
		text[i]=row.Label and string.format(Tx"%s: %s",row.Label,row.Text) or row.Text
	end
	if footer then text[#text+1]=footer end
	return text
end

local MARGIN, PAD, GAP, COLUMN_GAP = 8, 12, 6, 8
local function fitLines(font, text, width, lines)
	-- The native wrap buffer is 2048 bytes. Feed it individual bounded rows.
	text=text:gsub("\f%d%d%d%d%d",""):gsub("\r\n","\n"):gsub("\r","\n")
	for paragraph in (text.."\n"):gmatch("([^\n]*)\n") do
		repeat
			local chunk=paragraph:sub(1,768)
			if #paragraph>768 then chunk=chunk:match("^(.*%s)") or chunk end
			paragraph=paragraph:sub(#chunk+1)
			local wrapped=chunk~="" and font:WordWrap(chunk,{0,0,width,480},0,true) or ""
			for line in (wrapped.."\n"):gmatch("([^\n]*)\n") do
				while font:GetLineWidth(line)>width and #line>1 do
					local first,last=1,#line-1
					while first<last do
						local mid=math.floor((first+last+1)/2)
						if font:GetLineWidth(line:sub(1,mid))<=width then first=mid else last=mid-1 end
					end
					lines[#lines+1]=line:sub(1,first)
					line=line:sub(first+1)
				end
				lines[#lines+1]=line
			end
		until paragraph==""
	end
end

local function wrapRows(rows,font,width)
	local labelColumn=0
	for _,row in ipairs(rows) do
		if row.Label then
			row.Label=string.format(Tx"%s:",row.Label)
			row.LabelWidth=font:GetLineWidth(row.Label)
			if row.Tone=="mastery" or row.Tone=="current" then
				labelColumn=math.max(labelColumn,row.LabelWidth+COLUMN_GAP)
			end
		end
	end
	local lines={}
	for _,row in ipairs(rows) do
		local indent=0
		if row.Label then
			indent=(row.Tone=="mastery" or row.Tone=="current") and labelColumn or row.LabelWidth+COLUMN_GAP
		end
		local gap=row.Gap and GAP or 0
		if indent>width*.45 then
			local labels={}
			fitLines(font,row.Label,width,labels)
			for i,s in ipairs(labels) do
				lines[#lines+1]={Label=s,Tone=row.Tone,Before=i==1 and gap or 0}
			end
			row.Label,indent,gap=nil,COLUMN_GAP,0
		end
		local wrapped={}
		fitLines(font,row.Text,width-indent,wrapped)
		for i,s in ipairs(wrapped) do
			lines[#lines+1]={Label=i==1 and row.Label or nil,Tone=row.Tone,Text=s,X=indent,Before=i==1 and gap or 0}
		end
	end
	return lines
end

local function bodyRange(lines, first, step, space)
	local height=0
	for i=first,#lines do
		local h=step+(i==first and 0 or lines[i].Before)
		if height+h>space then return i-1,height end
		height=height+h
	end
	return #lines,height
end

local function layout(ability, mx, my, sw, sh, titleFont, bodyFont, costFont)
	local rows,points=detailRows(ability)
	local widest=math.max(titleFont:GetLineWidth(ability.Title),points and costFont:GetLineWidth(points) or 0)
	for _,row in ipairs(rows) do
		local w=bodyFont:GetLineWidth(row.Text:sub(1,768))
		if row.Label then w=w+bodyFont:GetLineWidth(row.Label)+COLUMN_GAP end
		widest=math.max(widest,w)
	end
	local width=math.min(sw-2*MARGIN,math.max(270,math.min(460,widest+2*PAD)))
	local inner=width-2*PAD
	local header,footer={},{}
	fitLines(titleFont,ability.Title,inner,header)
	local lines=wrapRows(rows,bodyFont,inner)
	if points then fitLines(costFont,points,inner,footer) end
	local titleStep,bodyStep=titleFont.Height+1,math.max(1,bodyFont.Height-2)
	local headerHeight=#header*titleStep+GAP
	-- Extremely long translated titles share the scrollable body.
	if headerHeight>sh/3 then
		local title={}
		fitLines(bodyFont,ability.Title,inner,title)
		for i=#title,1,-1 do table.insert(lines,1,{Text=title[i],X=0,Before=0}) end
		header,headerHeight={},0
	end
	local costStep=costFont.Height+1
	local footerHeight=#footer>0 and GAP+#footer*costStep or 0
	if footerHeight>sh/3 then
		-- Wrap an unusually long cost translation in the body as well.
		local wrapped={}
		fitLines(bodyFont,points,inner,wrapped)
		for i,s in ipairs(wrapped) do lines[#lines+1]={Text=s,X=0,Before=i==1 and GAP or 0} end
		footer,footerHeight={},0
	end
	local tail=bodyFont.Height-bodyStep
	local budget=sh-2*MARGIN-2*PAD-headerHeight-footerHeight-tail
	local finish,bodyHeight=bodyRange(lines,1,bodyStep,budget)
	local scroll=finish<#lines
	local lastStart=1
	if scroll then
		budget=budget-bodyFont.Height-GAP
		bodyHeight=budget
		local used=bodyStep
		lastStart=#lines
		while lastStart>1 and used+bodyStep+lines[lastStart].Before<=budget do
			used=used+bodyStep+lines[lastStart].Before
			lastStart=lastStart-1
		end
	end
	local height=math.max(64,2*PAD+headerHeight+bodyHeight+footerHeight+tail+(scroll and bodyFont.Height+GAP or 0))
	local x=mx<sw/2 and mx+18 or mx-width-18
	local y=my+15
	return {X=math.max(MARGIN,math.min(sw-width-MARGIN,x)),Y=math.max(MARGIN,math.min(sh-height-MARGIN,y)),
		Width=width,Height=height,Header=header,Lines=lines,LastStart=lastStart,Scroll=scroll,
		TitleStep=titleStep,BodyStep=bodyStep,BodyHeight=bodyHeight,HeaderHeight=headerHeight,
		Footer=footer,FooterHeight=footerHeight,CostStep=costStep}
end

function MF.DrawSummoningDetails(popup, player, sw, sh)
	local title, body=Game.FontArrus,Game.FontSmallnum
	local cost=Game.FontComic or body
	if not popup.Layout then
		local ability=MF.GetSummoningAbilityInfo(player,popup.Key)
		if not ability then return end
		popup.Layout=layout(ability,popup.X,popup.Y,sw,sh,title,body,cost)
	end
	local l=popup.Layout
	Game.Screen:DrawMessageBoxBorder(l.X,l.Y,l.Width,l.Height)
	local rect={l.X+PAD,l.Y+PAD,l.Width-2*PAD,l.Height-2*PAD}
	local bottom=l.Y+l.Height-PAD
	for i,line in ipairs(l.Header) do
		title:Draw(line,rect,math.max(0,math.floor((rect[3]-title:GetLineWidth(line))/2)),
			(i-1)*l.TitleStep,RGB(255,255,155),0,bottom,false)
	end
	local tones={accent=RGB(230,216,165),mastery=RGB(230,216,165),
		current=RGB(255,255,155),unavailable=RGB(255,176,160)}
	local y=l.HeaderHeight
	local first=popup.FirstLine or 1
	local finish=bodyRange(l.Lines,first,l.BodyStep,l.BodyHeight)
	for i=first,finish do
		local line=l.Lines[i]
		if i>first then y=y+line.Before end
		if line.Label then body:Draw(line.Label,rect,0,y,tones[line.Tone] or 0,0,bottom,false) end
		if line.Text then body:Draw(line.Text,rect,line.X,y,0,0,bottom,false) end
		y=y+l.BodyStep
	end
	local footerY=rect[4]-l.FooterHeight
	for i,line in ipairs(l.Footer) do
		cost:Draw(line,rect,0,footerY+GAP+(i-1)*l.CostStep,0,0,bottom,false)
	end
	if l.Scroll then
		body:DrawLimited(Tx"Scroll while holding RMB",rect,rect[3],0,footerY-body.Height-GAP,RGB(255,255,155),false)
	end
end

function MF.ScrollSummoningDetails(popup,delta)
	local l=popup.Layout
	if l and l.Scroll then
		popup.FirstLine=math.max(1,math.min(l.LastStart,(popup.FirstLine or 1)+delta))
	end
end
