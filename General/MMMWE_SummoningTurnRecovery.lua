-- Production turn-based recovery. Loading only defines the calculator and controls.
local MF=Merge.Functions
local Recovery={}
MF.SummonTurnRecovery=Recovery

local MAX_SIGNED=2147483647
local schoolPercent={Fire=100,Air=80,Water=100,Earth=125,Light=95,Dark=100}

function Recovery.Calculate(native,school,tier,empowered)
 local percent=schoolPercent[school]
 if not percent or type(tier)~="number" or tier%1~=0 or tier<1 or tier>5
  or type(native)~="number" or native%1~=0 or native<1 or native>MAX_SIGNED then return end
 if school=="Air" and tier==5 then percent=70 end
 local combined=percent*(empowered and 80 or 100)
 local final=math.max(1,math.floor((native*combined+5000)/10000))
 if final>MAX_SIGNED then return end
 return final,combined/10000
end

function Recovery.Enable()
 local owner=MF.SummonActionTrace
 if not owner or not owner.EnableProduction then return false,"native recovery hook owner unavailable" end
 return owner.EnableProduction()
end

function Recovery.Disable()
 local owner=MF.SummonActionTrace
 if owner and owner.DisableProduction then return owner.DisableProduction() end
end
