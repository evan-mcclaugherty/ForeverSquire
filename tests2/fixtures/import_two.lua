-- Written by import_old.py from the old addon's saved files. Data only; regenerate, do not edit.
-- Game/Import.lua seeds the store from it once (docs/history/FACTS.md, "Carried over from the old addon").
-- Several accounts: the one holding the character logged in is seeded (import_old.PICK).
local _, NS = ...
local accounts = {}
accounts[1] = {name = "ACC1", chars = {["Corwin Coinpurse-Normal"]=true,["Corwin Idlewood-Normal"]=true,["Corwin Bumblewit-Normal"]=true}, build = function()
local D = {counts={bags=2,bank=1,basis=1,["disenchants seen"]=1,equipped=1,farm=1,favorCost=1,identity=3,item=7,["ledger items"]=1,place=3,prices=1,["recipe book"]=3,recipes=1,["recipes learned"]=2,["roll names"]=1,sells=4,settings=5,skills=1,trainRecord=2,trainer=1,transit=1,vendor=2,vendorsIn=2},from={core="0.14.137",craft="0.5.224",install="Player-1-00000001-1-1",ledger="saved file"},generated=1762300000,schema=1}
D.facts, D.logs, D.refs = {}, {}, {}
D.facts["bags"] = (function() return {["Corwin Idlewood-Normal"]={at=1762299990,v={[0]={family=0,items={[1]={count=25,item="2589",link="|cffffffff|Hitem:2589::::::::13:1:::::::::|h[Linen Cloth]|h|r"},[2]={bound=true,count=1,item="6948"}},size=16},[1]={bag="5762",family=0,items={},size=8}}},["Corwin Bumblewit-Normal"]={at=1762295000,v={[0]={family=0,items={[1]={count=10,item="5140"}},size=16}}}} end)()
D.facts["bank"] = (function() return {["Corwin Idlewood-Normal"]={at=1762213600,v={[-1]={family=0,items={[1]={count=8,item="2770"}},size=28},slots={nextCost=1000,owned=0}}}} end)()
D.facts["equipped"] = (function() return {["Corwin Idlewood-Normal"]={at=1762299980,v={[16]={item="6256",link="|cffffffff|Hitem:6256::::::::13:1:::::::::|h[Fishing Pole]|h|r"}}}} end)()
D.facts["favorCost"] = (function() return {[256734]={at=1762294000,v={["252786"]={favor=30,recipe=true},["262765"]={favor=200}}}} end)()
D.facts["identity"] = (function() return {["Corwin Coinpurse-Normal"]={at=1762291000,v={class="ROGUE",faction="Alliance",level=1,market="US:Normal:Alliance",money=0,name="Corwin Coinpurse",race="Human",realm="Normal"}},["Corwin Idlewood-Normal"]={at=1762299990,v={class="DRUID",faction="Alliance",level=13,market="US:Normal:Alliance",money=5000,name="Corwin Idlewood",race="NightElf",realm="Normal"}},["Corwin Bumblewit-Normal"]={at=1762295000,v={class="ROGUE",faction="Alliance",level=23,market="US:Normal:Alliance",money=90000,name="Corwin Bumblewit",race="Human",realm="Normal"}}} end)()
D.facts["item"] = (function() return {["248684"]={at=1762299900,v={bundles={{name="Cured Light Hide",qty=2}},crate={lvl=10,q=2}}},["2589"]={at=1762300000,v={commodity=true}},["279981"]={at=1762300000,v={camp=true,campProf="Cooking",campSkill=1}},["5762"]={at=1762300000,v={bagSlots=8}},["6256"]={at=1762300000,v={gearLevel=5}},["6357"]={at=1762300000,v={open=true}},["6947"]={at=1762299900,v={refuse=true}}} end)()
D.facts["place"] = (function() return {auctioneer={at=1762297000,v={{at=1762297000,name="Auctioneer Fitch",npc=8719,sub="Trade District",zone="Stormwind City"}}},flight={at=1762296000,v={{at=1762296000,continent=0,map=1453,name="Dungar Longdrink",npc=352,wx=-8835,wy=490,x=0.66,y=0.62}}},mailbox={at=1762297000,v={{at=1762297000,continent=0,map=1429,sub="Goldshire",wx=-9460,wy=12,x=0.4,y=0.6,zone="Elwynn Forest"}}}} end)()
D.facts["recipes"] = (function() return {["Corwin Idlewood-Normal"]={at=1762298000,v={Cooking={[818]={diff="grey",header="Camping",item="279981",learned=true,name="Basic Campfire",qty=1,reagents={},skillUps=0,tools={4471}},[2538]={bands={greenMin=50,yellowMin=30},diff="yellow",item="2679",learned=true,name="Charred Wolf Meat",qty=1,reagents={{count=1,item="2672"}},skillUps=1,station="Campfire"},_at=1762298000,_learnedOnly=true}}}} end)()
D.facts["sells"] = (function() return {["1179"]={at=1762300000,v={190}},["159"]={at=1762300000,v={190}},["252786"]={at=1762300000,v={256734}},["262765"]={at=1762300000,v={256734}}} end)()
D.facts["settings"] = (function() return {["Corwin Coinpurse-Normal"]={at=1762300000,v={resting=true}},["Corwin Warchest-Normal"]={at=1762300000,v={resting=true}},["Corwin Bumblewit-Normal"]={at=1762300000,v={spec="Combat"}},["Lenna Coinpurse-Normal"]={at=1762300000,v={resting=true}},account={at=1762300000,v={cook="Corwin Idlewood-Normal",levelers={Herbalism="Corwin Idlewood-Normal",Leatherworking="Corwin Bumblewit-Normal"},minUpgrade=40}}} end)()
D.facts["skills"] = (function() return {["Corwin Idlewood-Normal"]={at=1762298000,v={Cooking={max=75,rank=40}}}} end)()
D.facts["trainRecord"] = (function() return {["Corwin Idlewood-Normal"]={at=1762293000,v={class={at=1762293000,level=12,services={{category="available",cost=300,level=10,name="Rejuvenation"},{category="unavailable",cost=900,level=14,name="Wrath"}}}}},["Corwin Bumblewit-Normal"]={at=1762292000,v={class={at=1762292000,level=23,services={{category="used",cost=900,level=12,name="Backstab"}}}}}} end)()
D.facts["trainer"] = (function() return {[3602]={at=1762293000,src="shared",v={name="Kal",place={continent=1,map=1438,wx=9800.5,wy=900.2,x=0.5,y=0.5,zone="Teldrassil"},services={{category="unavailable",cost=300,index=1,level=10,name="Rejuvenation"}}}}} end)()
D.facts["transit"] = (function() return {["Corwin Idlewood-Normal"]={at=1762299950,v={{at=1762299950,how="mail",money=500}}}} end)()
D.facts["vendor"] = (function() return {[190]={at=1762295000,v={items={["1179"]={limited=true,lot=1,lotPrice=125,price=125},["159"]={lot=5,lotPrice=25,price=5}},name="Innkeeper Farley",place={continent=0,map=1429,sub="Goldshire",wx=-9462.1,wy=10.2,x=0.43,y=0.65,zone="Elwynn Forest"}}},[256734]={at=1762294000,v={items={["252786"]={favor=true,lot=1,lotPrice=0,price=0},["262765"]={favor=true,lot=1,lotPrice=0,price=0}},name="Daniel Stitchsong",place={map=1433,sub="Three Corners",x=0.1,y=0.71,zone="Redridge Mountains"}}}} end)()
D.facts["vendorsIn"] = (function() return {["Elwynn Forest"]={at=1762300000,v={190}},["Redridge Mountains"]={at=1762300000,v={256734}}} end)()
D.logs["farm"] = (function() return {{at=1762299940,char="Corwin Idlewood-Normal",items={{count=1,item="1274"}},kind="mob",level=15,money=7,npc=114,place={map=1436,x=0.448,y=0.37}}} end)()
D.refs["basis"] = (function() return {["Corwin Idlewood-Normal"]={["2589"]={c=13,q=25}}} end)()
D.refs["deSeen"] = (function() return {["armor:15"]={mats={["10938"]=4},n=15}} end)()
D.refs["ledger"] = (function() return {["2589"]={expired=1,first=1762292800,last=1762296400,sales=1,sold=20,soldCopper=380}} end)()
D.refs["prices"] = (function() return {["US:Normal:Alliance"]={["7411:12750"]={at=1762299400,c=1,cls=4,ilvl=31,last=2500,listings=1,lvl=26,q=2,qty=1,ref=2500,sellers=0,src="import"}}} end)()
D.refs["recipeBook"] = (function() return {Cooking={[818]={header="Camping",item="279981",name="Basic Campfire",qty=1,reagents={},tools={4471}},[2538]={bands={greenMin=50,yellowMin=30},item="2679",name="Charred Wolf Meat",qty=1,reagents={{count=1,item="2672"}},station="Campfire"},[6412]={item="5472",name="Kaldorei Spider Kabob",qty=1,reagents={{count=1,item="5465"}}}}} end)()
D.refs["rollNames"] = (function() return {["12723"]="of the Gorilla"} end)()
return D
end}
accounts[2] = {name = "ACC2", chars = {["Mabel Wallet-Normal"]=true,["Mabel Idlewood-Normal"]=true,["Mabel Bumblewit-Normal"]=true}, build = function()
local D = {counts={bags=2,bank=1,basis=1,["disenchants seen"]=1,equipped=1,farm=1,favorCost=1,identity=3,item=7,["ledger items"]=1,place=3,prices=1,["recipe book"]=0,["roll names"]=1,sells=4,settings=5,trainRecord=2,trainer=1,transit=1,vendor=2,vendorsIn=2},from={core="0.14.137",craft="0.5.224",install="Player-1-00000002-1-1",ledger="saved file"},generated=1762300001,schema=1}
D.facts, D.logs, D.refs = {}, {}, {}
D.facts["bags"] = (function() return {["Mabel Idlewood-Normal"]={at=1762299990,v={[0]={family=0,items={[1]={count=25,item="2589",link="|cffffffff|Hitem:2589::::::::13:1:::::::::|h[Linen Cloth]|h|r"},[2]={bound=true,count=1,item="6948"}},size=16},[1]={bag="5762",family=0,items={},size=8}}},["Mabel Bumblewit-Normal"]={at=1762295000,v={[0]={family=0,items={[1]={count=10,item="5140"}},size=16}}}} end)()
D.facts["bank"] = (function() return {["Mabel Idlewood-Normal"]={at=1762213600,v={[-1]={family=0,items={[1]={count=8,item="2770"}},size=28},slots={nextCost=1000,owned=0}}}} end)()
D.facts["equipped"] = (function() return {["Mabel Idlewood-Normal"]={at=1762299980,v={[16]={item="6256",link="|cffffffff|Hitem:6256::::::::13:1:::::::::|h[Fishing Pole]|h|r"}}}} end)()
D.facts["favorCost"] = (function() return {[256734]={at=1762294000,v={["252786"]={favor=30,recipe=true},["262765"]={favor=200}}}} end)()
D.facts["identity"] = (function() return {["Mabel Wallet-Normal"]={at=1762291000,v={class="ROGUE",faction="Alliance",level=1,market="US:Normal:Alliance",money=0,name="Mabel Wallet",race="Human",realm="Normal"}},["Mabel Idlewood-Normal"]={at=1762299990,v={class="DRUID",faction="Alliance",level=13,market="US:Normal:Alliance",money=5000,name="Mabel Idlewood",race="NightElf",realm="Normal"}},["Mabel Bumblewit-Normal"]={at=1762295000,v={class="ROGUE",faction="Alliance",level=23,market="US:Normal:Alliance",money=90000,name="Mabel Bumblewit",race="Human",realm="Normal"}}} end)()
D.facts["item"] = (function() return {["248684"]={at=1762299900,v={bundles={{name="Cured Light Hide",qty=2}},crate={lvl=10,q=2}}},["2589"]={at=1762300001,v={commodity=true}},["279981"]={at=1762300001,v={camp=true,campProf="Cooking",campSkill=1}},["5762"]={at=1762300001,v={bagSlots=8}},["6256"]={at=1762300001,v={gearLevel=5}},["6357"]={at=1762300001,v={open=true}},["6947"]={at=1762299900,v={refuse=true}}} end)()
D.facts["place"] = (function() return {auctioneer={at=1762297000,v={{at=1762297000,name="Auctioneer Fitch",npc=8719,sub="Trade District",zone="Stormwind City"}}},flight={at=1762296000,v={{at=1762296000,continent=0,map=1453,name="Dungar Longdrink",npc=352,wx=-8835,wy=490,x=0.66,y=0.62}}},mailbox={at=1762297000,v={{at=1762297000,continent=0,map=1429,sub="Goldshire",wx=-9460,wy=12,x=0.4,y=0.6,zone="Elwynn Forest"}}}} end)()
D.facts["sells"] = (function() return {["1179"]={at=1762300001,v={190}},["159"]={at=1762300001,v={190}},["252786"]={at=1762300001,v={256734}},["262765"]={at=1762300001,v={256734}}} end)()
D.facts["settings"] = (function() return {["Mabel Wallet-Normal"]={at=1762300001,v={resting=true}},["Mabel Warchest-Normal"]={at=1762300001,v={resting=true}},["Mabel Bumblewit-Normal"]={at=1762300001,v={spec="Combat"}},["Mavis Wallet-Normal"]={at=1762300001,v={resting=true}},account={at=1762300001,v={afkAlarm=false,minUpgrade=40}}} end)()
D.facts["trainRecord"] = (function() return {["Mabel Idlewood-Normal"]={at=1762293000,v={class={at=1762293000,level=12,services={{category="available",cost=300,level=10,name="Rejuvenation"},{category="unavailable",cost=900,level=14,name="Wrath"}}}}},["Mabel Bumblewit-Normal"]={at=1762292000,v={class={at=1762292000,level=23,services={{category="used",cost=900,level=12,name="Backstab"}}}}}} end)()
D.facts["trainer"] = (function() return {[3602]={at=1762293000,src="shared",v={name="Kal",place={continent=1,map=1438,wx=9800.5,wy=900.2,x=0.5,y=0.5,zone="Teldrassil"},services={{category="unavailable",cost=300,index=1,level=10,name="Rejuvenation"}}}}} end)()
D.facts["transit"] = (function() return {["Mabel Idlewood-Normal"]={at=1762299950,v={{at=1762299950,how="mail",money=500}}}} end)()
D.facts["vendor"] = (function() return {[190]={at=1762295000,v={items={["1179"]={limited=true,lot=1,lotPrice=125,price=125},["159"]={lot=5,lotPrice=25,price=5}},name="Innkeeper Farley",place={continent=0,map=1429,sub="Goldshire",wx=-9462.1,wy=10.2,x=0.43,y=0.65,zone="Elwynn Forest"}}},[256734]={at=1762294000,v={items={["252786"]={favor=true,lot=1,lotPrice=0,price=0},["262765"]={favor=true,lot=1,lotPrice=0,price=0}},name="Daniel Stitchsong",place={map=1433,sub="Three Corners",x=0.1,y=0.71,zone="Redridge Mountains"}}}} end)()
D.facts["vendorsIn"] = (function() return {["Elwynn Forest"]={at=1762300001,v={190}},["Redridge Mountains"]={at=1762300001,v={256734}}} end)()
D.logs["farm"] = (function() return {{at=1762299940,char="Mabel Idlewood-Normal",items={{count=1,item="1274"}},kind="mob",level=15,money=7,npc=114,place={map=1436,x=0.448,y=0.37}}} end)()
D.refs["basis"] = (function() return {["Mabel Idlewood-Normal"]={["2589"]={c=13,q=25}}} end)()
D.refs["deSeen"] = (function() return {["armor:15"]={mats={["10938"]=4},n=15}} end)()
D.refs["ledger"] = (function() return {["2589"]={expired=1,first=1762292800,last=1762296400,sales=1,sold=20,soldCopper=380}} end)()
D.refs["prices"] = (function() return {["US:Normal:Alliance"]={["7411:12750"]={at=1762299400,c=1,cls=4,ilvl=31,last=2500,listings=1,lvl=26,q=2,qty=1,ref=2500,sellers=0,src="import"}}} end)()
D.refs["recipeBook"] = (function() return {} end)()
D.refs["rollNames"] = (function() return {["12723"]="of the Gorilla"} end)()
return D
end}
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, 1, function()       -- first: before Game/Import.lua reads NS.ImportData, whatever the toc's order
    local list = accounts
    accounts = nil
    local G = NS.Game
    if not (list and G) then return end
    local key, realm = G.charKey and G.charKey(), G.realm and G.realm()
    local first = G.call and G.call('UnitName', 'player')
    local pick, loose, n = nil, nil, 0
    for _, a in ipairs(list) do
        if key and a.chars[key] then pick = a; break end
        -- Q-UNSURE-15: the last name may read differently; the first name and the realm alone, if one account has it
        for k in pairs(a.chars) do
            local name, r = tostring(k):match('^([^%-]+)%-(.+)$')
            if first and name and r == realm and (name == first or name:sub(1, #first + 1) == first .. ' ') then
                loose, n = a, n + 1; break
            end
        end
    end
    if not pick and n == 1 then pick = loose end
    if pick then
        local D = pick.build()
        D.account = pick.name
        NS.ImportData = D
    end
end)
