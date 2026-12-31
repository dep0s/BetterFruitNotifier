-- Fruit Atlas 5.8 • Búsqueda de Dungeon y diagnóstico de movimiento.
-- En Studio usa un LocalScript en StarterPlayerScripts y una copia como Script
-- en ServerScriptService con HTTP habilitado para compartir la consulta web.
local function startAtlas(previous)
local cfg = {radius=1500, maxPins=12, normal=0.5, eco=1.5,
    intervals={Fruit=3600,Factory=5400,Pirate=4500}, weekendFruit=2700,
    warnBefore=300, maxRows=120}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
-- Solo se leen los dos paneles vigentes. Descarta historial, anuncios y scripts.
local market={url="https://bloxfruitsvalues.com/stock",key="AtlasDealerStock45",
    shops={"blox-fruit-dealer","mirage-dealer"},period={14400,7200},
    cache={},retryAt=0,failures=0,busy=false}
function market.parse(html,i,t)
    if type(html)~="string" or #html>2500000 then return end
    local start=html:find('data-shop="'..market.shops[i]..'"',1,true)
    if not start then return end
    local stop=html:find("</section>",start,true)
    if not stop or stop-start>250000 then return end
    local panel=html:sub(start,stop-1)
    if not panel:match('^[^>]*data%-status="live"') then return end
    local stamp=panel:match('<time[^>]-[dD]ate[Tt]ime="([^"]+)"')
    local date=stamp and DateTime.fromIsoDate(stamp)
    local due=date and date.UnixTimestamp
    if not due or due<=t or due>t+market.period[i] then return end
    local items,seen={},{}
    for tag,body in panel:gmatch("(<li%s[^>]*>)(.-)</li>") do
        if tag:find('data-slot="dealer-tile"',1,true) then
            local name=body:match('<a [^>]-href="[^"]-/items/[^"]+"[^>]*>([^<]+)</a>')
            if not name or #name>48 or name:find("[%c<>]") then return end
            local price=body:match('<dd [^>]-data%-slot="dealer%-price"[^>]*>([^<]+)</dd>') or ""
            if not seen[name] then
                seen[name]=true
                table.insert(items,{name=name,beli=price:match("([%d,]+)%s+Beli"),
                    robux=price:match("([%d,]+)%s+Robux")})
            end
        end
    end
    if #items>0 then return {items=items,due=due} end
end
function market.read(get)
    local success,html=pcall(get,market.url)
    local t=workspace:GetServerTimeNow()
    local nextTime=t+14400
    local failed=false
    for i=1,2 do
        local ok,data=pcall(market.parse,success and html or nil,i,t)
        if ok and data then market.cache[tostring(i)]=data end
        local entry=market.cache[tostring(i)]
        if entry and entry.due>t then
            nextTime=math.min(nextTime,entry.due)
        else
            market.cache[tostring(i)]=nil
            failed=true
        end
    end
    market.failures=failed and math.min(5,market.failures+1) or 0
    if failed then nextTime=math.min(nextTime,t+math.min(600,30*2^market.failures)) end
    market.retryAt=nextTime
    market.busy=false
end
-- Valores físicos de intercambio, independientes del inventario y del precio en Beli.
local prices={key="AtlasFruitValues45",data={},total=0,retryAt=0,busy=false,alpha=false}
prices.slug="fruits"
prices.neighbors={"diamond","ice","rocket"}
prices.catalogs={prices,
    {key="AtlasPasses47",slug="gamepasses",data={},total=0,retryAt=0,neighbors={}},
    {key="AtlasSkins47",slug="skins",data={},total=0,retryAt=0,
        neighbors={"vibes-frame-break","parrot-eagle","azura-bomb","frustration-pain","glacier-eagle"}}}
function prices.read(get,book)
    book=book or prices
    local result,seen={},{}
    local expected=0
    local function add(name,amount)
        if not name or not amount or #name>48 or name:find("[%c<>]") or seen[name] then return end
        local num,unit=amount:match("^(%d+%.?%d*)([KMB]?)$")
        if not num or #amount>14 then return end
        seen[name]=true
        table.insert(result,{name=name,value=amount,weight=math.round(tonumber(num)*(({K=1e3,M=1e6,B=1e9})[unit] or 1))})
    end
    local function fetch(path)
        local ok,body=pcall(get,"https://bloxfruitsvalues.com/"..path)
        if ok and type(body)=="string" and #body<3000000 then return body end
        return ""
    end
    local function readCards(html)
        expected=tonumber(html:match('data%-testid="result%-count"[^>]*>(%d+)')) or expected
        local pos=1
        while true do
            local a,b,name=html:find('data%-name="([^"]+)"',pos)
            if not a then break end
            local nextCard=html:find('data-name="',b+1,true)
            local tile=html:sub(b,math.min(b+26000,(nextCard or #html)-1))
            if tile:find('aria-label="Open ',1,true) then
                add(name,tile:match('data%-testid="list%-reading" data%-value="([^"]+)"'))
            end
            pos=nextCard or #html
        end
    end
    local path="value-list/"..book.slug
    readCards(fetch(path))
    -- Mostrar la primera página mientras llegan las fichas restantes.
    if #book.data==0 and #result>0 and expected>#result then
        book.data,book.total,book.dirty=table.clone(result),expected,true
    end
    for i=2,math.min(5,math.ceil(expected/24)) do
        if expected<=#result then break end
        local before=#result
        readCards(fetch(path.."?page="..i))
        if before==#result then break end
    end
    -- La lista paginada a veces se entrega vacía. Las fichas públicas incluyen
    -- los valores de las frutas vecinas. Solo se consultan las que hagan falta.
    for _,key in ipairs(book.neighbors) do
        if expected>0 and #result>=expected then break end
        local html=fetch("items/"..key)
        local pos=1
        while true do
            local a,b=html:find('data-slot="trail-row"',pos,true)
            if not a then break end
            local stop=html:find("</a>",b,true)
            if not stop then break end
            local body=html:sub(b,stop-1)
            if body:find("<img",1,true) then
                local name,amount=body:match('>([^<>]+)</span><span [^>]+>([%d%.]+[KMB])</span>$')
                add(name,amount)
            end
            pos=stop+4
        end
    end
    -- Estas fichas pueden carecer de cotización. Un valor publicado tiene prioridad.
    if book.slug=="skins" and #result>0 and expected>#result then
        for _,name in ipairs({"Eclipse Dragon","Dragon Token","Permanent Dragon Token"}) do
            if not seen[name] and #result<expected then
                table.insert(result,{name=name,value="Sin precio",weight=-1})
            end
        end
    end
    local t=workspace:GetServerTimeNow()
    if #result>0 then
        book.data,book.total,book.fetched=result,expected,t
        book.dirty=true
    end
    book.retryAt=t+((expected>0 and #result>=expected) and 7200 or 600)
    book.busy=false
end
if not Players.LocalPlayer and game:GetService("RunService"):IsServer() then
    local http=game:GetService("HttpService")
    if RS:FindFirstChild(market.key) then return end
    local feed=Instance.new("StringValue")
    feed.Name=market.key
    feed.Parent=RS
    for _,book in ipairs(prices.catalogs) do
      task.spawn(function()
        local values=Instance.new("StringValue")
        values.Name=book.key
        values.Parent=RS
        while values.Parent==RS do
            prices.read(function(url) return http:GetAsync(url,true) end,book)
            values.Value=http:JSONEncode({data=book.data,total=book.total,fetched=book.fetched,retryAt=book.retryAt})
            task.wait(math.max(1,book.retryAt-workspace:GetServerTimeNow()))
        end
      end)
    end
    while feed.Parent==RS do
        market.read(function(url) return http:GetAsync(url,true) end)
        feed.Value=http:JSONEncode({stock=market.cache,retryAt=market.retryAt})
        task.wait(math.max(1,market.retryAt-workspace:GetServerTimeNow()))
    end
    return
end
local Light = game:GetService("Lighting")
local Tags = game:GetService("CollectionService")
local player = Players.LocalPlayer
local gui = player:WaitForChild("PlayerGui")
local old = gui:FindFirstChild("FruitObserverLocal")
if old then old:Destroy() end
local function new(class,parent,props)
    local v = Instance.new(class)
    for k,value in pairs(props or {}) do v[k]=value end
    v.Parent=parent
    return v
end
local screen = new("ScreenGui",gui,{Name="FruitObserverLocal",ResetOnSpawn=false,DisplayOrder=95})
local links, alive = {},true
local function listen(signal,callback,group)
    local con=signal:Connect(callback)
    table.insert(group or links,con)
end
local function clear(group)
    for i=#group,1,-1 do group[i]:Disconnect() group[i]=nil end
end
local fruitLinks,eventLinks,zoneLinks={},{},{}
local memory={label="Solo sesión",data={},seq=0,dirty=false}
local function cleanup()
    if not alive then return end
    alive=false
    clear(links) clear(fruitLinks) clear(eventLinks) clear(zoneLinks)
    if memory.flush then pcall(memory.flush) end
end
listen(screen.Destroying,cleanup)
-- En modo de señales diferidas, Destroying puede llegar después de desconectar la interfaz.
listen(gui.ChildRemoved,function(child) if child==screen then cleanup() end end)
local function now() return workspace:GetServerTimeNow() end
local function field(obj,key)
    if obj then
        local attr=obj:GetAttribute(key)
        if attr~=nil then return attr end
        local child=obj:FindFirstChild(key)
        if child and child:IsA("ValueBase") then return child.Value end
    end
    return nil
end
local function schedule() return RS:FindFirstChild("FruitSchedule") end
local function duration(s)
    s=math.max(0,math.ceil(s))
    return string.format("%02d:%02d:%02d",math.floor(s/3600),math.floor(s/60)%60,s%60)
end
local function valid(n)
    return type(n)=="number" and n>=1000000000 and n<100000000000
end
local seaOverride,filter,eco,alerts=0,1,false,true
if previous then
    seaOverride,filter,eco,alerts=previous.sea,previous.filter,previous.eco,previous.alerts
end
local page,open=0,false
local inferredSea
local regional={
    ids={[2753915549]=1,[4442272183]=2,[79091703265657]=2,[7449423635]=3,[100117331123089]=3},
    Factory={sea=2,lead=30,history="LastFactoryRaidEndedAt",anchorPhase="finish"},
    Pirate={sea=3,lead=20,history="LastPirateRaidStartedAt",anchorPhase="start"}, pinned=false
}
local function sea()
    if seaOverride>0 then return seaOverride end
    return tonumber(field(player,"Sea") or field(schedule(),"Sea") or field(workspace,"Sea") or field(RS,"Sea"))
        or regional.ids[game.PlaceId] or inferredSea
end
local keys={Fruit="NextFruitSpawnTime",Moon="NextFullMoonTime",Factory="NextFactoryRaidTime",
    Pirate="NextPirateRaidTime",Shop="NextRestockTime",Gift="NextGiftEventTime"}
local names={Fruit="Fruta natural",Moon="Luna llena",Factory="Fábrica",Pirate="Asalto pirata",Shop="Tienda"}
local function raid()
    local n=sea()
    return n==2 and "Factory" or n==3 and "Pirate" or nil
end
local estimates,active,firstSeen={},{},{}
-- Dos copias locales alternas. Solo texto con fechas, sin código ni diálogos.
-- El entorno puede carecer de archivos. En ese caso sigue funcionando PlayerGui.
do
    local limits={Normal=7200,Festivo=3600,Fruit=3600,Gift=14400,Moon=14400,
        Factory=cfg.intervals.Factory,Pirate=cfg.intervals.Pirate}
    local uid,universe=player.UserId,game.GameId
    local account=type(uid)=="number" and uid>0 and type(universe)=="number" and universe>0
        and string.format("%.0f_%.0f",universe,uid)
    local job=game.JobId
    local world=type(job)=="string" and #job>0 and #job<=80 and job:match("^[%w_%-]+$")
        and tostring(game.PlaceId).."_"..job or nil
    local function key(k)
        if k=="Normal" or k=="Festivo" or k=="Pin" then return k end
        return world and k.."@"..world
    end
    local function accept(id,stamp,t)
        if id=="Pin" then return stamp==1 end
        local personal=id=="Normal" or id=="Festivo"
        local k=personal and id or id:match("^(%a+)@%d+_[%w_%-]+$")
        if not k or not limits[k] or #id>120 or not valid(stamp) then return false end
        if not personal and (k=="Normal" or k=="Festivo" or stamp<=t) then return false end
        return stamp<=t+limits[k]+6
    end
    local function path(slot)
        return "AtlasTimers_"..account.."_"..slot..".txt"
    end
    local function read(slot)
        local body=readfile(path(slot))
        if type(body)~="string" or #body>16384 then return end
        body=body:gsub("\r","")
        local owner,seq,rows,tail=body:match("^AtlasTimers1 (%d+_%d+) (%d+)\n(.*)END (%d+)\n?$")
        if owner~=account or seq~=tail or #seq>12 then return end
        local data,t={},now()
        for line in rows:gmatch("([^\n]+)\n") do
            local id,v=line:match("^([%w@_%-]+) (%d+)$")
            if not id then return end
            local stamp=tonumber(v)
            if accept(id,stamp,t) then data[id]=stamp end
        end
        return tonumber(seq),data
    end
    function memory.get(k)
        local id=key(k)
        local v=id and memory.data[id]
        if v and accept(id,v,now()) then return v end
    end
    function memory.flush()
        if not memory.enabled or not memory.dirty or memory.busy then return end
        memory.busy=true
        memory.dirty=false
        local seq,t=memory.seq+1,now()
        local rows,rest={},{}
        for id,v in pairs(memory.data) do
            if not accept(id,v,t) then memory.data[id]=nil
            elseif id=="Normal" or id=="Festivo" or id=="Pin" then table.insert(rows,id.." "..v)
            else table.insert(rest,id) end
        end
        table.sort(rest,function(a,b) return memory.data[a]>memory.data[b] end)
        for i,id in ipairs(rest) do
            if i<=64 then table.insert(rows,id.." "..memory.data[id]) else memory.data[id]=nil end
        end
        table.insert(rows,1,"AtlasTimers1 "..account.." "..seq)
        table.insert(rows,"END "..seq)
        local body=table.concat(rows,"\n")
        local ok=pcall(function()
            local file=path(seq%2)
            writefile(file,body)
            assert(readfile(file):gsub("\r","")==body)
        end)
        memory.busy=false
        if ok then
            memory.seq=seq
            memory.label="Guardado local"
            memory.retry=nil
        else
            memory.label="Error al guardar · Solo sesión"
            memory.retry=t+60
            memory.dirty=true
        end
    end
    function memory.put(k,stamp)
        if not memory.enabled then return end
        local id=key(k)
        if not id then return end
        if stamp~=nil then
            if k~="Pin" and not valid(stamp) then return end
            stamp=math.ceil(stamp)
            if not accept(id,stamp,now()) then return end
        end
        local old=memory.data[id]
        if old==stamp or old and stamp and math.abs(old-stamp)<3 then return end
        memory.data[id]=stamp
        memory.dirty=true
        if memory.queued or memory.retry then return end
        if task.defer then
            memory.queued=true
            task.defer(function()
                memory.queued=false
                if alive then memory.flush() end
            end)
        else memory.flush() end
    end
    if account and type(readfile)=="function" and type(writefile)=="function" then
        memory.enabled=true
        memory.label="Memoria local · Sin registros"
        for slot=0,1 do
            local ok,seq,data=pcall(read,slot)
            if ok and seq and seq>memory.seq then
                memory.data,memory.seq=data,seq
                memory.label="Memoria local"
            end
        end
    end
end
local function estimate(k,t,source)
    local interval=cfg.intervals[k]
    if k=="Fruit" and cfg.weekendFruit then
        local day=os.date("!*t",math.floor(t)).wday
        if day==1 or day==7 then interval=cfg.weekendFruit end
    end
    estimates[k]={at=t+interval,source=source}
end
local function published(k)
    local key=keys[k]
    local value=field(schedule(),key)
    if value==nil and k=="Shop" then value=field(RS:FindFirstChild("ShopStock"),key) end
    if value==nil then value=field(workspace,key) or field(RS,key) or field(Light,key) end
    local n=tonumber(value)
    if n and n>=1e12 and n<1e13 then n=n/1000 end
    return n
end
-- Memoria local del PlayerGui. Solo conserva horas de la instancia actual.
function regional.remember(k,stamp,source)
    local r=regional[k]
    r.anchor,r.anchorSource=stamp,source
    if stamp then estimate(k,stamp,"Estimado") else estimates[k]=nil end
    memory.put(k,stamp and stamp+cfg.intervals[k])
    if game.JobId and game.JobId~="" then
        gui:SetAttribute("Atlas47"..k.."Job",game.JobId)
        gui:SetAttribute("Atlas47"..k.."Time",stamp)
    end
end
function regional.recover(k,t)
    local r=regional[k]
    if not r then return end
    local stamp=tonumber(field(schedule(),r.history))
    if stamp and stamp>=1e12 and stamp<1e13 then stamp=stamp/1000 end
    local source="Registro del servidor"
    if not valid(stamp) or stamp>t or t-stamp>=cfg.intervals[k] then
        if r.checked then return end
        r.checked=true
        if not game.JobId or game.JobId=="" then return end
        if gui:GetAttribute("Atlas47"..k.."Job")==game.JobId then
            stamp=gui:GetAttribute("Atlas47"..k.."Time")
        else
            local due=memory.get(k)
            stamp=due and due-cfg.intervals[k]
        end
        source="Memoria de la partida"
    end
    if not valid(stamp) or stamp>t or t-stamp>=cfg.intervals[k] then return end
    if r.at and r.phase~=r.anchorPhase and stamp<r.at then return end
    if r.anchor and (stamp==r.anchor or stamp<r.anchor-60 or source=="Memoria de la partida") then return end
    regional.remember(k,stamp,source)
    r.phase,r.at,r.source,r.opens=r.anchorPhase,stamp,source,nil
end
-- Los avisos no son fechas de servidor. Una estimación vencida no inicia otro ciclo.
function regional.signal(k,phase,t,source)
    local r=regional[k]
    if r.phase==phase and math.abs(t-r.at)<1200 then
        if phase==r.anchorPhase and t<r.at and r.at-t<=60 and
            (source=="Inicio publicado" or source=="Hora del aviso" and r.source=="Pantalla") then
            r.at,r.source=t,source
            regional.remember(k,t,source)
        end
        return
    end
    if r.at and t<r.at then return end
    if r.phase=="start" and phase=="warning" and t-r.at<600 then return end
    if r.phase=="finish" and phase~="finish" and t-r.at<60 then return end
    r.phase,r.at,r.source=phase,t,source
    if not inferredSea then inferredSea=r.sea end
    if phase=="warning" then
        regional.remember(k,nil,nil)
        r.opens=t+r.lead
    else
        r.opens=nil
        if phase==r.anchorPhase then
            regional.remember(k,t,source)
        elseif k=="Factory" then
            regional.remember(k,nil,nil)
        end
    end
end
function regional.current(k,t)
    local r=regional[k]
    if not r then return false end
    if active[k] then return true end
    return k=="Factory" and r.phase=="start" and t<r.at+300
end
local function clock(k,t)
    regional.recover(k,t)
    local stamp=published(k)
    if valid(stamp) and stamp>t then
        estimates[k]=nil
        return duration(stamp-t),"Servidor",stamp
    end
    local r=regional[k]
    if r and r.opens and r.opens>t then return duration(r.opens-t),"Aviso ≈",r.opens end
    if k=="Factory" and regional.current(k,t) then return "En curso","Observado" end
    local ref=estimates[k]
    if ref and ref.at>t then return duration(ref.at-t),ref.source,ref.at end
    if valid(stamp) or ref then return "Sin actualizar","Vencido" end
    if stamp and stamp~=0 then return "Revisar fecha","Inválido" end
    if r then return "Esperando","Automático" end
    return "Sin horario","Sin datos"
end

-- Índices por señales. Nunca se recorre todo Workspace en un temporizador.
local fruits,gifts,zones={},{},{}
local folder,events,zoneFolder
local function tracked(obj)
    local p=obj.Parent
    if not p then return false end
    if p==folder then return true end
    if p~=workspace then
        if not Tags:HasTag(obj,"AtlasFruit") or not obj:IsDescendantOf(workspace) then return false end
        local model=obj:FindFirstAncestorOfClass("Model")
        return not (model and Players:GetPlayerFromCharacter(model))
    end
    if Tags:HasTag(obj,"AtlasFruit") then return true end
    local raw=obj.Name:lower():match("^%s*(.-)%s*$")
    return raw=="fruit" or raw:match(" fruit$") or raw:match("^fruta de ") or field(obj,"FruitName")~=nil
end
local notice,noticeUntil="",0
local function message(text)
    notice,noticeUntil=text,now()+5
end
-- Una fruta que acaba de cargarse puede llevar minutos en el mapa.
-- Solo se usa como referencia si incluye origen y fecha de aparición.
function regional.natural(obj)
    if tostring(field(obj,"Origin") or field(obj,"SpawnType")):lower()~="natural" then return end
    local stamp=tonumber(field(obj,"SpawnedAt") or field(obj,"SpawnTime"))
    if stamp and stamp>=1e12 then stamp=stamp/1000 end
    local t=now()
    if not valid(stamp) or stamp>t or t-stamp>=cfg.intervals.Fruit or stamp<=(regional.lastFruit or 0) then return end
    regional.lastFruit=stamp
    local prev=estimates.Fruit
    if prev and prev.at>t and prev.source=="Aviso ≈" then return end
    estimate("Fruit",stamp,"Estimado")
    if estimates.Fruit.at<=t then estimates.Fruit=prev else memory.put("Fruit",estimates.Fruit.at) end
end
local function classify(obj,quiet)
    if not (obj:IsA("BasePart") or obj:IsA("Tool") or obj:IsA("Model")) then return end
    if tracked(obj) then
        if not fruits[obj] and not quiet and open and page==2 and alerts then
            message("Detectada · "..tostring(field(obj,"FruitName") or obj.Name))
        end
        regional.natural(obj)
        fruits[obj]=true
    else fruits[obj]=nil end
end
local function bindFolder()
    clear(fruitLinks)
    folder=workspace:FindFirstChild("Fruits")
    for obj in pairs(fruits) do classify(obj,true) end
    if folder then
        listen(folder.ChildAdded,function(o) classify(o,false) end,fruitLinks)
        listen(folder.ChildRemoved,function(o) classify(o,true) end,fruitLinks)
        for _,obj in ipairs(folder:GetChildren()) do classify(obj,true) end
    end
end
local function bindZones()
    clear(zoneLinks)
    zoneFolder=workspace:FindFirstChild("IslandZones")
    zones={}
    if not zoneFolder then return end
    local function add(z) if z:IsA("BasePart") then zones[z]=true end end
    listen(zoneFolder.ChildAdded,add,zoneLinks)
    listen(zoneFolder.ChildRemoved,function(z) zones[z]=nil end,zoneLinks)
    for _,z in ipairs(zoneFolder:GetChildren()) do add(z) end
end
local function worldChange(obj)
    if obj.Name=="Fruits" then bindFolder()
    elseif obj.Name=="IslandZones" then bindZones()
    elseif obj.Parent==workspace or fruits[obj] then classify(obj,false) end
end
listen(workspace.ChildAdded,worldChange)
listen(workspace.ChildRemoved,worldChange)
bindFolder() bindZones()
for _,obj in ipairs(workspace:GetChildren()) do classify(obj,true) end
listen(Tags:GetInstanceAddedSignal("AtlasFruit"),function(o) classify(o,false) end)
listen(Tags:GetInstanceRemovedSignal("AtlasFruit"),function(o) classify(o,true) end)
for _,obj in ipairs(Tags:GetTagged("AtlasFruit")) do classify(obj,true) end
-- Regalos publicados por el proyecto y candidatos locales por nombre.
local giftTags={"Regalo","Gift","Present","ChristmasPresent","ChristmasGift"}
local labels={gift=true,present=true,regalo=true,giftbox=true,presentbox=true,
    christmasgift=true,christmaspresent=true,christmasgiftbox=true,christmaspresentbox=true,
    xmasgift=true,xmaspresent=true,holidaygift=true,holidaypresent=true,
    bluegift=true,bluepresent=true,regalonavideno=true}
local candidates,marks={},{}

local picking=false
local function tagChange(obj)
    gifts[obj]=nil
    for _,tag in ipairs(giftTags) do
        if Tags:HasTag(obj,tag) then gifts[obj]=true break end
    end
end
for _,tag in ipairs(giftTags) do
    listen(Tags:GetInstanceAddedSignal(tag),tagChange)
    listen(Tags:GetInstanceRemovedSignal(tag),tagChange)
    for _,obj in ipairs(Tags:GetTagged(tag)) do gifts[obj]=true end
end
local function giftRoot(part)
    local best,tagged=nil,nil
    local obj=part
    for _=1,7 do
        if not obj or obj==workspace then break end
        if obj==player.Character or obj:IsA("Tool") then return nil end
        if obj:IsA("Model") and Players:GetPlayerFromCharacter(obj) then return nil end
        if gifts[obj] then tagged=obj end
        if obj:IsA("Model") or obj:IsA("BasePart") then
            local key=obj.Name:lower():gsub("[%s_%-%.]",""):gsub("%d+$","")
            if labels[key] then best=obj end
        end
        obj=obj.Parent
    end
    return tagged or best
end
-- Un índice local construido por lotes. El filtro por distancia se aplica en scan().
-- No consultamos un cubo completo cada tres segundos.
local indexStarted,scanning=false,false
local stack={}
local worker,watcher=nil,nil
local function indexOne(o)
    local name=o.Name:lower()
    if not (name:find("gift",1,true) or name:find("present",1,true) or name:find("regalo",1,true)) then return end
    if not o.Parent or not (o:IsA("BasePart") or o:IsA("Model")) then return end
    if labels[name:gsub("[%s_%-%.]",""):gsub("%d+$","")] then candidates[o]=true end
end
local function workBatch()
    local start=os.clock()
    local budget=eco and .00035 or .00075
    local max=eco and 48 or 110
    for i=1,max do
        local item=nil
        if #stack>0 then
            local batch=stack[#stack]
            item=batch[#batch]
            batch[#batch]=nil
            if #batch==0 then stack[#stack]=nil end
            if item.Parent then
                local children=item:GetChildren()
                if #children>0 then stack[#stack+1]=children end
            end
        else
            scanning=false
            if worker then worker:Disconnect() worker=nil end
            return
        end
        indexOne(item)
        if i%4==0 and os.clock()-start>=budget then break end
    end
end
local function scheduleBatch()
    if not worker and alive then
        worker=game:GetService("RunService").Heartbeat:Connect(workBatch)
    end
end
local function beginIndex()
    if indexStarted then return end
    indexStarted,scanning=true,true
    -- Las partículas y piezas de ataques no deben crear una cola de trabajo.
    watcher=workspace.DescendantAdded:Connect(function(o)
        if not alive or not indexStarted then return end
        indexOne(o)
    end)
    local top=workspace:GetChildren()
    if #top>0 then stack[1]=top end
    scheduleBatch()
end
local function endIndex()
    if worker then worker:Disconnect() worker=nil end
    if watcher then watcher:Disconnect() watcher=nil end
    stack,candidates={},{}
    indexStarted,scanning=false,false
end
table.insert(links,{Disconnect=endIndex})
-- Consolidar el mismo objeto antes de calcular el total y crear etiquetas.

local function uniqueGifts(found)
    local entries={}
    for obj,part in pairs(found) do
        local owner=giftRoot(part) or obj
        local tagged=gifts[obj] or gifts[owner]
        local key=(gifts[obj] and not gifts[owner]) and obj or owner
        local score=(tagged and 8 or (marks[obj] and 4 or 0))+(obj==key and 2 or 0)+(obj:IsA("Model") and 1 or 0)
        local prev=entries[key]
        if not prev or prev.score<score then
            entries[key]={obj=key,part=part,score=score,tagged=tagged,id=field(key,"GiftId")}
        end
    end
    local items={}
    for _,entry in pairs(entries) do table.insert(items,entry) end
    table.sort(items,function(a,b) return a.score>b.score end)
    local result,buckets,byId={},{},{}
    for _,entry in ipairs(items) do
        local p=entry.part.Position
        local x,y,z=math.floor(p.X/2),math.floor(p.Y/3),math.floor(p.Z/2)
        local id=entry.id
        if id=="" then id=nil end
        local duplicate=id and byId[id]
        for dx=-1,1 do
            local col=buckets[x+dx]
            if col and not duplicate then
                for dz=-1,1 do
                    local pile=col[z+dz]
                    if pile and not duplicate then
                        for dy=-1,1 do
                            local cell=pile[y+dy]
                            if cell then
                                for _,old in ipairs(cell) do
                                    local q=old.part.Position
                                    local horizontal=(p.X-q.X)^2+(p.Z-q.Z)^2
                                    local vertical=math.abs(p.Y-q.Y)
                                    local samePiece=old.part==entry.part
                                    local bothKnown=(entry.tagged and old.tagged) or (id and old.id)
                                    local sameParent=entry.obj.Parent==old.obj.Parent
                                    local related=sameParent and entry.obj.Parent~=workspace and entry.obj.Parent:IsA("Model")
                                    if samePiece or (not bothKnown and
                                       ((horizontal<=0.25 and vertical<=1.5) or
                                        (related and horizontal<=2.25 and vertical<=2.5))) then
                                        duplicate=true
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if not duplicate then
            result[entry.obj]=entry.part
            if id then byId[id]=true end
            buckets[x]=buckets[x] or {}
            local col=buckets[x]
            col[z]=col[z] or {}
            local pile=col[z]
            pile[y]=pile[y] or {}
            table.insert(pile[y],entry)
        end
    end
    return result
end
local function nearby(root,t)
    if not root then return {} end
    beginIndex()
    local found={}
    for obj in pairs(candidates) do
        if not obj:IsDescendantOf(workspace) then
            candidates[obj]=nil
        else
            local part=obj:IsA("BasePart") and obj or (obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart",true))
            if part and (not obj:IsA("BasePart") or part.Transparency<1) then
                local owner=giftRoot(part)
                if owner and not gifts[owner] then
                    local anchor=owner:IsA("BasePart") and owner or owner.PrimaryPart or owner:FindFirstChildWhichIsA("BasePart",true)
                    found[owner]=anchor or part
                end
            end
        end
    end
    for obj,part in pairs(marks) do
        if part:IsDescendantOf(workspace) then found[obj]=part else marks[obj]=nil end
    end
    for obj in pairs(gifts) do
        local part=obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart",true)
        if not part and obj:IsA("Attachment") and obj.Parent and obj.Parent:IsA("BasePart") then part=obj.Parent end
        if part then found[obj]=part end
    end
    return uniqueGifts(found)
end
local function eventKey(name)
    local key=name:lower():gsub("[%s_%-]","")
    if key=="factory" or key=="factoryraid" or key=="fabrica" or key=="fábrica" then return "Factory" end
    if key=="pirate" or key=="pirateraid" or key=="asaltopirata" or key=="asaltodepiratas" then return "Pirate" end
end
local function readEvents(initial)
    local set,seen={},{}
    local t=now()
    if events then
        for _,e in ipairs(events:GetChildren()) do
            if field(e,"Active")~=false and not (e:IsA("BoolValue") and not e.Value) then
                seen[e]=firstSeen[e] or t
                local k=eventKey(e.Name)
                if k then
                    set[k]=true
                    local start=tonumber(field(e,"StartedAt"))
                    if valid(start) and start<=t and t-start<cfg.intervals[k] then
                        regional.signal(k,"start",start,"Inicio publicado")
                    elseif not initial and not active[k] then
                        regional.signal(k,"start",t,"Actividad publicada")
                    end
                end
            end
        end
        if not initial then
            for _,k in ipairs({"Factory","Pirate"}) do
                if active[k] and not set[k] then regional.signal(k,"finish",t,"Actividad publicada") end
            end
        end
    end
    active,firstSeen=set,seen
end
local function bindEvents(initial)
    clear(eventLinks)
    events=RS:FindFirstChild("ActiveEvents")
    if events then
        local function refresh() readEvents(false) end
        local function rebuild() bindEvents(false) end
        listen(events.ChildAdded,rebuild,eventLinks)
        listen(events.ChildRemoved,rebuild,eventLinks)
        for _,e in ipairs(events:GetChildren()) do
            listen(e:GetAttributeChangedSignal("Active"),refresh,eventLinks)
            listen(e:GetAttributeChangedSignal("StartedAt"),refresh,eventLinks)
            if e:IsA("BoolValue") then listen(e.Changed,refresh,eventLinks) end
            local function changed(o) if o.Name=="Active" then rebuild() end end
            listen(e.ChildAdded,changed,eventLinks) listen(e.ChildRemoved,changed,eventLinks)
            local flag=e:FindFirstChild("Active")
            if flag and flag:IsA("BoolValue") then listen(flag.Changed,refresh,eventLinks) end
        end
    end
    readEvents(initial)
end
local function rsChanged(o) if o.Name=="ActiveEvents" then bindEvents(true) end end
listen(RS.ChildAdded,rsChanged) listen(RS.ChildRemoved,rsChanged)
bindEvents(true)

-- Interfaz. Una sola ventana con filas reutilizables.
local px,at,hex=UDim2.fromOffset,UDim2.fromScale,Color3.fromHex
local bg,card,raised,dim,ink=hex("101523"),hex("1A2133"),hex("252E45"),hex("B1BBD4"),hex("F4F6FF")
local mint,purple,gold,sky=hex("60E3BC"),hex("B79AFF"),hex("FFCE80"),hex("8BCCFF")
local bold,normal=Enum.Font.GothamBold,Enum.Font.GothamMedium
local function round(o,n) new("UICorner",o,{CornerRadius=UDim.new(0,n)}) return o end
local function frame(parent,x,y,w,h,color,r)
    return round(new("Frame",parent,{Position=px(x,y),Size=px(w,h),BackgroundColor3=color,BorderSizePixel=0}),r or 10)
end
local function text(parent,x,y,w,h,s,size,color,font)
    return new("TextLabel",parent,{Position=px(x,y),Size=px(w,h),Text=s,Font=font or normal,
        TextSize=size,TextColor3=color or ink,BackgroundTransparency=1,AutoLocalize=false,
        TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd})
end
local function button(parent,x,y,w,h,s,back)
    return round(new("TextButton",parent,{Position=px(x,y),Size=px(w,h),Text=s,Font=bold,
        TextSize=14,TextColor3=ink,BackgroundColor3=back or raised,BorderSizePixel=0,AutoLocalize=false}),9)
end
local function put(o,s) if o.Text~=s then o.Text=s end end
local function tint(o,c) if o.TextColor3~=c then o.TextColor3=c end end
local function right(o) o.TextXAlignment=Enum.TextXAlignment.Right return o end
local function outline(o) new("UIStroke",o,{Color=hex("37415E"),Thickness=1,ApplyStrokeMode=Enum.ApplyStrokeMode.Border}) end
-- Barra de acceso directo. Los dos botones + solo controlan las listas.
local layers={[2]=false,[6]=false}
if previous then layers[2],layers[6]=previous.fruits,previous.gifts end
local tabNames={"Inicio","Frutas","Luna","Eventos","Tienda","Regalos","Precios","Zioles","Navegar"}
local tabs,more={},{}
local dock={folded=false,nav={labels={}}}
local bar=frame(screen,0,0,138,374,bg,12)
bar.BackgroundTransparency=1
bar.AnchorPoint=Vector2.new(1,0)
local fold=button(screen,0,0,94,30,"Atlas  ›",bg)
fold.AnchorPoint=Vector2.new(1,0)
fold.TextSize=13
outline(fold)
local barScale=new("UIScale",bar)
dock.off=button(screen,0,0,112,30,"Apagar Atlas",hex("832E43"))
dock.off.AnchorPoint=Vector2.new(1,0)
dock.off.Position=UDim2.new(1,-108,0,5)
dock.off.TextSize=12
dock.pause=button(screen,0,0,98,30,"Pausar",raised)
dock.pause.AnchorPoint=Vector2.new(1,0)
dock.pause.Position=UDim2.new(1,-226,0,5)
dock.pause.TextSize=12
listen(dock.off.Activated,function()
    if not alive then return end
    screen.Enabled=false
    cleanup()
    screen:Destroy()
end)
for pos,i in ipairs({1,2,4,6,5,3,7,8,9}) do
    local wide=layers[i]~=nil
    local y=(pos-1)*42
    local width=wide and 100 or 84
    local tile=frame(bar,wide and 0 or 46,y,wide and 138 or 92,38,bg,11)
    tabs[i]=button(tile,wide and 34 or 4,3,width,32,tabNames[i],card)
    tabs[i].TextSize=13
    if wide then
        more[i]=button(tile,3,3,28,32,"+",raised)
        more[i].TextSize=18
    end
end
local window=frame(screen,0,0,382,264,bg,14)
window.Visible=false
outline(window)
local scale=new("UIScale",window)
local lunarBadge
local function resize()
    local size=screen.AbsoluteSize
    local stack=size.X<480 and size.Y>(page==7 and 620 or 520)
    local factor=math.clamp(math.min((size.Y-52)/374,stack and .88 or (size.X-24)/520),.3,1)
    barScale.Scale=factor
    fold.Position=UDim2.new(1,-8,0,5)
    bar.Position=UDim2.new(1,-8,0,40)
    local top=stack and math.ceil(374*factor)+48 or 40
    local rightMargin=stack and 8 or math.ceil(138*factor)+16
    local height=page==7 and 410 or 264
    window.Size=px(382,height)
    scale.Scale=math.max(.1,math.min(1,(size.X-rightMargin-8)/382,(size.Y-top-8)/height))
    window.Position=px(math.max(4,math.floor(size.X-rightMargin-382*scale.Scale)),top)
    if lunarBadge then lunarBadge.Position=UDim2.new(.5,0,0,40) end
end
listen(screen:GetPropertyChangedSignal("AbsoluteSize"),resize) resize()
local heading=text(window,12,8,103,26,"",16,ink,bold)
local seaBtn=button(window,116,8,116,26,"Mar · Auto")
local ecoBtn=button(window,237,8,94,26,"Normal")
local close=button(window,338,8,34,26,"×")
close.TextSize=20
seaBtn.TextSize=12 ecoBtn.TextSize=12
local actionA=button(window,10,202,178,26,"")
local actionB=button(window,194,202,178,26,"")
actionA.TextSize=12 actionB.TextSize=12
local block=frame(window,10,41,362,55,card,9)
local rail=frame(block,0,9,3,37,mint,2)
local headline=text(block,10,3,208,25,"",14,ink,bold)
local detail=text(block,10,28,208,22,"",12,dim)
local timer=right(text(block,220,3,132,25,"",16,mint,bold))
local origin=right(text(block,218,28,134,22,"",12,dim))
local list=new("ScrollingFrame",window,{Position=px(10,102),Size=px(362,94),BackgroundTransparency=1,
    BorderSizePixel=0,CanvasSize=px(0,0),ScrollBarThickness=4,ScrollBarImageColor3=purple,
    ScrollingDirection=Enum.ScrollingDirection.Y})
local footer=text(window,12,230,358,32,"",11,dim)
footer.TextWrapped=true
local rows,used={},0
local function row(title,sub,value,color,quote)
    if used>=cfg.maxRows then return end
    used=used+1
    local r=rows[used]
    if not r then
        local box=frame(list,0,(used-1)*48,355,44,card,8)
        r={box=box,title=text(box,9,1,213,22,"",13,ink,bold),
            sub=text(box,9,22,337,19,"",12,dim),
            value=right(text(box,222,1,124,22,"",12,mint,bold))}
        rows[used]=r
    end
    r.box.Visible=true
    if r.hit and (page~=7 or not quote) then r.hit.Visible=false r.item=nil end
    -- Se reutilizan las filas al cambiar de pestaña. Restablecer el aspecto
    -- normal también cuando la nueva fila es un regalo o un evento.
    local style=quote and quote.style
    local premium=style and style.edge>0
    local muted=style and style.muted or 0
    r.box.BackgroundColor3=premium and style.fill or card
    r.box.BackgroundTransparency=muted
    r.title.TextTransparency=muted*.7
    r.value.TextTransparency=muted*.7
    r.sub.TextTransparency=muted*.4
    r.title.Size=px(quote and 188 or 213,22)
    r.value.Position=px(quote and 197 or 222,1)
    r.value.Size=px(quote and 149 or 124,22)
    tint(r.title,ink) put(r.title,title) put(r.sub,sub) put(r.value,value or "") tint(r.value,color or mint)
end
local function hero(a,b,c,d,color)
    put(headline,a) put(detail,b) put(timer,c) put(origin,d)
    tint(timer,color or mint) rail.BackgroundColor3=color or mint
end
local function colorOf(source)
    return source=="Servidor" and mint or (source=="Manual" or source=="Estimado" or source=="Preliminar" or source=="Aviso ≈" or source=="Calendario ≈" or source=="Memoria ≈") and gold or dim
end
local function actions(a,b)
    if page~=9 then actionA.BackgroundColor3=raised tint(actionA,ink) end
    actionA.Visible=a~=nil actionB.Visible=b~=nil
    if a then put(actionA,a) end
    if b then put(actionB,b) end
end
local yellow=hex("FFDF26")
-- Color de origen en el punto. El borde y el precio reflejan el valor físico.
prices.tiers={
    {min=1e9,accent=hex("FFB6E9"),fill=hex("391E40"),edge=2.5,fade=0,muted=0,dot=14},
    {min=1e8,accent=hex("FFD076"),fill=hex("332414"),edge=2,fade=0,muted=0,dot=13},
    {min=1e7,accent=mint,fill=hex("122E2A"),edge=1.5,fade=.04,muted=0,dot=12},
    {min=1e6,accent=sky,fill=bg,edge=0,fade=.14,muted=.07,dot=10},
    {min=0,accent=dim,fill=bg,edge=0,fade=.40,muted=.22,dot=8}
}
prices.aliases={
    cohete="rocket",giro="spin",cuchilla="blade",espada="blade",resorte="spring",muelle="spring",
    bomba="bomb",humo="smoke",pincho="spike",pico="spike",llama="flame",fuego="flame",
    halcon="eagle",aguila="eagle",hielo="ice",arena="sand",oscuridad="dark",diamante="diamond",
    luz="light",goma="rubber",caucho="rubber",fantasma="ghost",terremoto="quake",temblor="quake",
    buda="buddha",amor="love",creacion="creation",arana="spider",sonido="sound",fenix="phoenix",
    rayo="lightning",dolor="pain",ventisca="blizzard",gravedad="gravity",mamut="mammoth",
    masa="dough",sombra="shadow",veneno="venom",espiritu="spirit",tigre="tiger",iman="magnet",
    dragonoeste="dragonwest",dragoneste="dragoneast",westdragon="dragonwest",eastdragon="dragoneast",
    dragondeloeste="dragonwest",dragondeleste="dragoneast"
}
function prices.norm(name)
    local key=name:lower():gsub("Á","a"):gsub("É","e"):gsub("Í","i"):gsub("Ó","o"):gsub("Ú","u"):gsub("Ñ","n")
        :gsub("á","a"):gsub("é","e"):gsub("í","i"):gsub("ó","o"):gsub("ú","u"):gsub("ñ","n")
        :gsub("^%s*fruta%s+de%s+",""):gsub("^%s*fruta%s+",""):gsub("%s+fruit%s*$",""):gsub("[%s%p]","")
    return prices.aliases[key] or key
end
function prices.index()
    if prices.indexed==prices.data then return end
    prices.byName={}
    for _,item in ipairs(prices.data) do
        if type(item.name)=="string" and type(item.weight)=="number" and type(item.value)=="string" then
            for _,tier in ipairs(prices.tiers) do
                if item.weight>=tier.min then
                    prices.byName[prices.norm(item.name)]={item=item,style=tier}
                    break
                end
            end
        end
    end
    prices.indexed=prices.data
end
function prices.lookup(name)
    return prices.byName[prices.norm(name)]
end
local pinPool,shown={},0
local function pin(part,title,color,priority,place,quote,distance)
    if shown>=cfg.maxPins*2 then return end
    shown=shown+1
    local b=pinPool[shown]
    if not b then
        local guiPin=new("BillboardGui",screen,{Size=px(178,52),StudsOffsetWorldSpace=Vector3.new(0,3.5,0),
            AlwaysOnTop=true,Enabled=false})
        local dot=frame(guiPin,84,1,10,10,color,5)
        local tag=frame(guiPin,1,14,176,24,bg,8)
        local label=text(tag,4,0,168,24,"",12,ink,bold)
        label.TextXAlignment=Enum.TextXAlignment.Center
        local caption=text(tag,4,20,168,16,"",11,dim)
        caption.TextXAlignment=Enum.TextXAlignment.Center
        local price=right(text(tag,113,0,56,23,"",13,mint,bold))
        local edge=new("UIStroke",tag,{Enabled=false,Thickness=1,ApplyStrokeMode=Enum.ApplyStrokeMode.Border})
        b={gui=guiPin,dot=dot,label=label,tag=tag,caption=caption,price=price,edge=edge}
        pinPool[shown]=b
    end
    b.gui.Adornee=part b.gui.Enabled=true b.dot.BackgroundColor3=color
    b.priority=priority==true
    b.slot=0
    b.gui.SizeOffset=Vector2.new(0,0)
    local style=quote and quote.style
    local fade=style and style.fade or 0
    local muted=style and style.muted or 0
    local size=style and style.dot or 10
    b.dot.Size=px(size,size)
    b.dot.Position=px(89-size/2,0)
    b.dot.BackgroundTransparency=b.priority and 0 or muted
    b.tag.BackgroundColor3=b.priority and yellow or (style and style.fill or bg)
    b.tag.BackgroundTransparency=b.priority and fade*.45 or fade
    b.label.TextTransparency=b.priority and 0 or muted
    b.caption.TextTransparency=b.priority and 0 or muted
    b.price.TextTransparency=b.priority and 0 or muted
    b.price.Visible=quote~=nil
    b.edge.Enabled=style~=nil and style.edge>0
    b.rank=b.priority and 1 or b.edge.Enabled and 2 or 3
    if b.edge.Enabled then
        b.edge.Color=b.priority and bg or style.accent
        b.edge.Thickness=style.edge
    end
    b.label.TextXAlignment=quote and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
    b.label.Size=px(quote and 105 or 168,24)
    b.label.Position=px(quote and 8 or 4,0)
    b.caption.TextXAlignment=quote and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
    b.caption.Position=px(quote and 8 or 4,20)
    tint(b.label,b.priority and bg or ink)
    tint(b.caption,b.priority and bg or dim)
    tint(b.price,b.priority and bg or (style and style.accent or mint))
    put(b.price,quote and quote.item.value or "")
    local showPlace=place and place~="Sin isla"
    local caption=showPlace and place or ""
    if quote then caption=distance..(showPlace and " · "..place or "") end
    b.tag.Size=px(176,caption~="" and 38 or 24)
    b.caption.Visible=caption~=""
    put(b.caption,caption)
    put(b.label,title)
end
-- El orden de creación no garantiza prioridad entre dos BillboardGui.
-- Mantener el marcador natural en su sitio y desplazar los que se le cruzan.
local priorityLink
local function avoidOverlap()
    local camera=workspace.CurrentCamera
    if not camera then return end
    local placed={}
    for pass=1,3 do
        for i=1,shown do
            local b=pinPool[i]
            local obj=b.gui.Adornee
            if obj and obj.Parent and b.rank==pass then
                local pos,onScreen=camera:WorldToViewportPoint(obj.Position+b.gui.StudsOffsetWorldSpace)
                local offset=0
                if onScreen then
                    local accepted=false
                    for j=0,6 do
                        local slot=math.ceil(j/2)*(j%2==0 and -1 or 1)
                        local y=pos.Y-slot*56
                        local free=(j==0 or (y>28 and y<camera.ViewportSize.Y-28))
                        if free then
                            for _,q in ipairs(placed) do
                                if math.abs(q.x-pos.X)<180 and math.abs(q.y-y)<55 then free=false break end
                            end
                        end
                        if free then
                            offset=slot
                            table.insert(placed,{x=pos.X,y=y})
                            accepted=true
                            break
                        end
                    end
                    if b.gui.Enabled~=accepted then b.gui.Enabled=accepted end
                else
                    b.gui.Enabled=true
                end
                if b.slot~=offset then
                    b.slot=offset
                    b.gui.SizeOffset=Vector2.new(0,offset*56/52)
                end
            end
        end
    end
end
local function updatePriority()
    local need=shown>1
    if need then
        if not priorityLink then
            local waitTime=0
            priorityLink=game:GetService("RunService").PreRender:Connect(function(dt)
                waitTime=waitTime+dt
                if waitTime>=(eco and .16 or .075) then waitTime=0 avoidOverlap() end
            end)
        end
        avoidOverlap()
    elseif priorityLink then
        priorityLink:Disconnect() priorityLink=nil
    end
end
table.insert(links,{Disconnect=function()
    if priorityLink then priorityLink:Disconnect() priorityLink=nil end
end})
local function clearPins()
    updatePriority()
    for i=shown+1,#pinPool do
        local b=pinPool[i].gui
        if b.Enabled then b.Enabled=false b.Adornee=nil end
    end
end
-- Solo texto visible de los rótulos de llegada. Las referencias se quedan en esta sesión.
local visits=previous and previous.visits or {}
local lastBanner,lastCheck,lastPlace=nil,-math.huge,nil
local function cleanPlace(s)
    return (tostring(s or ""):gsub("[<>%[%]]",""):gsub("%s+"," "):match("^%s*(.-)%s*$"))
end
-- Nombres de referencia: https://blox-fruits.fandom.com/wiki/Category:Locations
-- El texto mostrado prevalece sobre los alias. 0 identifica nombres compartidos.
local known={}
do
local catalog={
 [1]={
    "Pirate Starter|Pirate Starter Island|Isla inicial pirata|Isla de inicio pirata",
    "Marine Starter|Marine Starter Island|Isla inicial marina|Isla de inicio de la marina",
    "Middle Town|Pueblo central|Ciudad central|Pueblo medio","Jungle|Jungla|Selva",
    "Pirate Village|Aldea pirata|Pueblo pirata","Desert|Desierto",
    "Frozen Village|Aldea congelada|Pueblo congelado","Marine Fortress|Fortaleza marina|Fortaleza de la marina",
    "Skylands|Islas del cielo|Tierras del cielo","Prison|Prisión","Magma Village|Aldea de magma|Pueblo de magma",
    "Underwater City|Ciudad submarina","Upper Skylands|Islas del cielo superiores",
    "Fountain City|Ciudad fuente|Ciudad de la fuente","Jean-Luc Island|Isla Jean-Luc",
 },
 [2]={
    "Kingdom of Rose|Reino de la Rosa|Reino de Rosa","Green Zone|Zona verde",
    "Graveyard Island|Graveyard|Cementerio|Isla del cementerio","Dark Arena|Arena oscura",
    "Snow Mountain|Montaña nevada","Hot and Cold|Frío y calor|Caliente y frío",
    "Cursed Ship|Barco maldito","Ice Castle|Castillo de hielo","Forgotten Island|Isla olvidada",
    "Remote Island|Isla remota","Cave Island|Isla de la cueva","Indra Island|Isla de Indra",
    "Café|Cafe","Factory|Fábrica","Swan's Room|Habitación de Swan",
 },
 [3]={
    "Port Town|Ciudad portuaria|Pueblo portuario","Hydra Island|Isla Hydra|Isla Hidra",
    "Great Tree|Gran árbol|Gran Árbol","Floating Turtle|Tortuga flotante",
    "Haunted Castle|Castillo embrujado|Castillo encantado","Castle on the Sea|Castillo en el mar|Castillo del mar",
    "Sea of Treats|Mar de dulces|Mar de golosinas","Tiki Outpost|Puesto Tiki|Puesto de avanzada Tiki",
    "Submerged Island|Isla sumergida","Kitsune Island|Isla Kitsune","Prehistoric Island|Isla prehistórica",
    "Mirage Island|Isla espejismo|Isla del espejismo","Frozen Dimension|Dimensión congelada",
    "Temple of Time|Templo del tiempo","Dragon Dojo|Dojo del dragón","Draco Temple|Templo Draco",
    "Dojo Vault","Beautiful Pirate Domain","Haunted Shipwreck","Freezing Hydra Island",
    "Peanut Land|Peanut Island","Ice Cream Land|Ice Cream Island","Cake Land|Cake Island",
    "Chocolate Land|Chocolate Island","Candy Cane Land|Candy Cane Island",
 },
 [0]={
    "Mansion|Mansión","Colosseum|Coliseo","North Pole|Polo norte","Treasure Island|Isla del tesoro",
    "Laboratory|Laboratorio","Secret Laboratory|Laboratorio secreto","Bridge|Puente","Whirlpool|Remolino",
    "Secret Temple|Templo secreto","Friendly Arena","Grand Colosseum","Celestial Domain","Oni Realm",
    "Heavenly Dimension","Hell Dimension","Pocket Dimension","Dimensional Rift","Sealed Cavern",
    "Red Hideout","Red Legion Hideout","Rip Family Hideout","Observatory|Observatorio","Ancient Clock",
    "Campfire","Crypt","Dimensional Shift","King Toad's House","Party Realm","L'Église de Prophétie",
    "Liberation of Tiki Outpost","Battle of the Gods","Rip Family x Red Legion Arena","Pakistan Dimension",
    "Starter Island|Isla inicial",
 }
}
for number,group in pairs(catalog) do
    for _,entry in ipairs(group) do
        for alias in entry:gmatch("[^|]+") do known[alias:lower()]=number end
    end
end
end
local titleNames={islandname=true,islandtitle=true,locationname=true,locationtitle=true,areaname=true,areatitle=true}


-- Solo avisos de interfaz y mensajes del sistema sin autor jugador.
function regional.announce(text,source,sent)
    if type(text)~="string" or #text>640 then return end
    local s=text:gsub("<[^>]+>",""):lower():gsub("á","a"):gsub("Á","a")
    -- Normalización UTF-8 de acentos y signos de exclamación.
    s=s:gsub("é","e"):gsub("É","e"):gsub("í","i"):gsub("ó","o"):gsub("ú","u")
        :gsub("Í","i"):gsub("Ó","o"):gsub("Ú","u")
        :gsub("¡",""):gsub("[%p%s]+"," "):match("^%s*(.-)%s*$")
    s=s:gsub("^system ",""):gsub("^sistema ","")
    local k,phase
    if s=="we are breaching the factory in 30 seconds"
        or (s:find("fabrica",1,true) and s:find("en 30 segundos",1,true)) then
        k,phase="Factory","warning"
    elseif s:find("the factory has been breached",1,true)
        or (s:find("fabrica",1,true) and s:find("5 minutos",1,true) and s:find("veneno",1,true)) then
        k,phase="Factory","start"
    elseif s:match("101 factory malf+unction") or s:find("factory poison control activated",1,true)
        or (s:find("fabrica",1,true) and (s:find("destruida",1,true)
        or s:find("101",1,true) and s:find("fin",1,true)
        or s:find("veneno",1,true) and s:find("activado",1,true))) then
        k,phase="Factory","finish"
    elseif s:find("pirates have been spotted approaching the castle",1,true)
        or s:find("piratas",1,true) and s:find("acerca",1,true) and s:find("castillo",1,true) then
        k,phase="Pirate","warning"
    elseif s:find("pirates are raiding castle on the sea",1,true)
        or s:find("piratas",1,true) and s:find("castillo",1,true)
        and (s:find("asaltando",1,true) or s:find("atacando",1,true) or s:find("saqueando",1,true)) then
        k,phase="Pirate","start"
    elseif s:find("pirates have stopped raiding",1,true)
        or s:find("defeated at least 1 pirate",1,true) and s:find("fragments",1,true)
        or s:find("piratas han dejado de",1,true)
        or s:find("al menos 1 pirata",1,true) and s:find("fragmentos",1,true) then
        k,phase="Pirate","finish"
    end
    if not k then return end
    local time=now()
    if valid(sent) and sent<=time then
        if time-sent>60 then return end
        time,source=sent,"Hora del aviso"
    end
    regional.signal(k,phase,time,source)
    return true
end
local announcements={}
-- Conserva las lecturas de este servidor al volver a abrir Atlas.
function regional.cacheClock(k,stamp)
    memory.put(k,stamp)
    if not game.JobId or game.JobId=="" then return end
    gui:SetAttribute("Atlas410"..k.."Job",game.JobId)
    gui:SetAttribute("Atlas410"..k.."At",stamp)
end
function regional.restoreClocks(t)
    if not game.JobId or game.JobId=="" then return end
    for _,k in ipairs({"Fruit","Gift","Moon"}) do
        local stamp=gui:GetAttribute("Atlas410"..k.."At")
        if gui:GetAttribute("Atlas410"..k.."Job")~=game.JobId or not valid(stamp) or stamp<=t then stamp=memory.get(k) end
        if valid(stamp) and stamp>t and stamp-t<=(k=="Fruit" and 3600 or 14400) then
            if k=="Gift" then announcements.giftNoticeAt=stamp
            elseif not estimates[k] then estimates[k]={at=stamp,source="Aviso ≈"} end
            memory.put(k,stamp)
        end
    end
end
regional.restoreClocks(now())
-- Solo usa el tiempo personal publicado o el texto visible. El saludo de
-- Zioles indica la frecuencia, pero no demuestra que se haya hecho un giro.
dock.roll={cycle=7200,id="Normal",key="NextGachaTime"}
dock.winter={cycle=3600,id="Festivo",key="NextFestiveGachaTime"}
dock.clocks={selected=dock.roll,pinned=memory.get("Pin")==1}
if previous then dock.clocks.pinned=previous.clocks end
-- La selección del jugador solamente aporta contexto. Nunca inicia una cuenta.
dock.reward={}
function dock.reward.action(line)
    if line=="comprar" or line=="buy" or line=="confirmar" or line=="confirm" or line=="purchase"
        or line=="girar" or line=="roll" or line=="spin" or line=="tirar" or line=="250"
        or line:match("^250%s*cand") or line:match("^250%s*dulce") then return "buy" end
    if line=="cancelar" or line=="cancel" or line=="nevermind" or line=="olvidalo" or line=="salir" then return "cancel" end
end
function dock.reward.failed(line)
    return line:find("insuficiente") or line:find("not enough") or line:find("insufficient")
        or line:find("no tienes suficiente") or line:find("no tienes bastante") or line:find("cannot afford")
        or line:find("compra fallida") or line:find("purchase failed") or line:find("cancelad")
        or line:find("canceled") or line:find("cancelled") or line:find("inventario lleno") or line:find("inventory full")
end
do
    local starts={"obtuviste","has obtenido","recibiste","has recibido","conseguiste","ganaste","has ganado",
        "te ha tocado","te toco","articulo obtenido","objeto obtenido","item obtained","you got",
        "you received","you obtained","you have received","you have obtained","you rolled","you won",
        "you have rolled","fruit obtained","fruta obtenida"}
    function dock.reward.prefix(line)
        for _,prefix in ipairs(starts) do
            if line:sub(1,#prefix)==prefix then return #prefix end
        end
    end
    local names={}
    for _,id in pairs(prices.aliases) do names[id]=true end
    for id in ("magma portal trex gas yeti dragon"):gmatch("%S+") do names[id]=true end
    function dock.reward.isFruit(line)
        local stop=dock.reward.prefix(line)
        if not stop then return false end
        for _,word in ipairs({"intercambio","trade","gift","regalo","suelo","ground","recogid","picked up",
            "raid","incursion","asalto","fabrica","factory","fragment","shard","skin","aspecto","permane","titulo","title",
            "almacenamiento","storage","caramelo","candy","dulces","reliquia","relic","notifier"}) do
            if line:find(word,1,true) then return false end
        end
        if line:find("%f[%a]fruit%f[%A]") or line:find("%f[%a]fruta%f[%A]") then return true end
        local item=line:sub(stop+1):gsub("^[%s:%-]+",""):gsub("^una? ",""):gsub("^an? ","")
        return names[prices.norm(item)]==true
    end
end
function dock.reward.confirm(g,t)
    local r=dock.reward
    if r.pending and r.pending.g==g then r.pending=nil end
    if g.rewardAt and t-g.rewardAt<60 or t<(g.lastSeen or 0)-2 then return end
    if g.at and g.at>t+60 then return end
    g.rewardAt=t
    g.lastSeconds,g.lastSeen=nil,t
    dock.roll.save(g,t+g.cycle,"Estimado")
    if dock.clocks.notify then dock.clocks.notify("Zioles · "..g.id.." · "..duration(g.cycle),5) end
end
function dock.reward.notice(line,context,sent)
    local r,t=dock.reward,sent or now()
    local attempt=r.pending
    if attempt and now()-attempt.t>20 then r.pending=nil attempt=nil end
    if r.failed(line) then
        if attempt and t>=attempt.t-1 and (not context or attempt.g==context) then r.pending=nil end
        return
    end
    if not r.isFruit(line) then return end
    local g
    if line:find("festive gacha") or line:find("festive winter gacha") or line:find("gacha festivo") or line:find("gacha de invierno") then
        g=dock.winter
    elseif line:find("zioles") or line:find("blox fruit gacha") then
        g=dock.roll
    elseif context==dock.winter or context==dock.roll then
        g=context
    elseif attempt and t>=attempt.t-1 then
        g=attempt.g
    end
    if not g or attempt and attempt.g~=g then return end
    r.confirm(g,t)
    return true
end
function dock.roll.clean(text)
    -- El juego también usa ángulos para delimitar el nombre del objeto obtenido.
    return (text:gsub("<[bB][rR]%s*/?>"," "):gsub("<([^<>]+)>",function(tag)
        if not tag:find("[=/]") and #tag>2 and not ({font=true,stroke=true,uppercase=true,smallcaps=true})[tag:lower()] then return tag end
        return ""
    end):gsub(" "," "):gsub(" "," "):gsub("​","")
        :gsub("：",":"):gsub("Á","a"):gsub("É","e"):gsub("Í","i"):gsub("Ó","o"):gsub("Ú","u")
        :lower():gsub("á","a"):gsub("é","e"):gsub("í","i")
        :gsub("ó","o"):gsub("ú","u"):gsub("¡",""):gsub("%s+"," "):gsub("%s*:%s*",":")
        :gsub("^[%s%[]+",""):gsub("[%s%].!]+$",""))
end
function dock.roll.parse(text,g,context)
    g=g or dock.roll
    local s=dock.roll.clean(text)
    if #s>360 or s:find("spooky") or s:find("magnet gacha") or s:find("cada ") or s:find("every ") then return end
    local winter=s:find("festiv") or s:find("navid") or s:find("winter gacha") or s:find("gacha de invierno")
    local normal=s:find("fruta aleatori") or s:find("random fruit") or s:find("comprar otra fruta")
        or s:find("buy another fruit") or s:find("buy a new fruit") or s:find("comprar una fruta")
        or s:find("comprar una nueva fruta") or s:find("comprar otra blox fruit")
        or s:find("comprar una fruta nueva") or s:find("buy another blox fruit")
        or s:find("comprar otra fruta de blox") or s:find("roll another fruit")
        or s:find("fruta al azar") or s:find("girar otra fruta") or s:find("another random blox fruit")
        or s:find("buy a random blox fruit") or s:find("buy a fruit") or s:find("comprar una blox fruit")
    local kind
    if winter then kind=dock.winter
    elseif normal or s:find("gacha normal") then kind=dock.roll
    elseif s:find("comprar otra tirada") or s:find("buy another roll") or s:find("comprar otro giro")
        or s:find("comprar otra rodada") or s:find("buy another spin") then kind=dock.winter
    elseif context then kind=context
    elseif s:find("zioles") or s:find("gacha disponible en") or s:find("gacha available in") then kind=dock.roll end
    if kind~=g then return end
    local part
    for _,phrase in ipairs({"vuelve en ","regresa en ","vuelve dentro de ","disponible en ","espera ","esperar ",
        "faltan ","te queda ","te quedan ","regresa dentro de ","intentalo de nuevo en ","puedes volver en ",
        "come back in ","available in ","wait ","try again in ","return in ","cooldown:","tiempo restante:",
        "esperar:","espera:","espera de ","wait:","wait for ","waiting time:","tiempo de espera:",
        "next roll in ","proximo giro en ","otra fruta en ","another fruit in ","puedes girar en ",
        "podras comprar en ","vuelva en ","esperar durante ","try in ","time left:","restante:",
        "remaining:","espera restante:","next spin in ","puedes comprar en ","vuelva dentro de "}) do
        local pos=s:find(phrase,1,true)
        if pos then part=s:sub(pos+#phrase) break end
    end
    if not part and context and s:match("^%d%d?:%d%d") then part=s end
    if not part then return end
    part=part:gsub("^for ",""):gsub("^durante ",""):gsub("^otros? ",""):gsub("^another ","")
        :gsub("^aproximadamente ",""):gsub("^about ",""):gsub("^%[","")
    local h,m,sec=part:match("^(%d%d?):(%d%d):(%d%d)%f[%D]")
    if h then
        if tonumber(m)>=60 or tonumber(sec)>=60 or part:find(":%d%d:%d%d:") then return end
    elseif part:find(":",1,true) then
        h,m=part:match("^(%d%d?):(%d%d)%f[%D]")
        if not h or tonumber(m)>=60 or part:find(":%d+:") then return end
    else
        if not part:find("^%d") then return end
        h=part:match("(%d+)%s*ho") or part:match("(%d+)%s*h%f[%A]")
        m=part:match("(%d+)%s*min") or part:match("(%d+)%s*m%f[%A]")
        sec=part:match("(%d+)%s*se[gc]") or part:match("(%d+)%s*s%f[%A]")
        if h and tonumber(m or 0)>=60 or (h or m) and tonumber(sec or 0)>=60 then return end
    end
    local seconds=(tonumber(h) or 0)*3600+(tonumber(m) or 0)*60+(tonumber(sec) or 0)
    if h and m and seconds==0 and part:match("^0?0:00%f[%D]") then return 0 end
    if seconds>0 and seconds<=g.cycle then return seconds end
end
function dock.roll.server(g)
    local t=tonumber(field(player,g.key))
    if t and t>=1e12 then t=t/1000 end
    if valid(t) and t<=now()+g.cycle+5 then return t end
end
function dock.roll.save(g,stamp,source)
    g.at,g.source=stamp,source
    g.armed=stamp and stamp>now() or false
    gui:SetAttribute("Atlas"..g.id.."RollAt",stamp)
    gui:SetAttribute("Atlas"..g.id.."RollSource",source)
    memory.put(g.id,stamp)
end
for _,g in ipairs({dock.roll,dock.winter}) do
    local stamp=gui:GetAttribute("Atlas"..g.id.."RollAt")
    local source=gui:GetAttribute("Atlas"..g.id.."RollSource")
    if source~="Manual" and valid(stamp) and stamp<=now()+g.cycle+5 then
        dock.roll.save(g,stamp,source=="Servidor" and "Estimado" or source or "Estimado")
    else
        stamp=memory.get(g.id)
        if stamp then dock.roll.save(g,stamp,"Memoria ≈") end
    end
end
function dock.roll.status(g,t)
    local stamp=dock.roll.server(g)
    if stamp and stamp>t then
        if g.at~=stamp or g.source~="Servidor" then dock.roll.save(g,stamp,"Servidor") end
    elseif stamp and (not g.at or g.at<=stamp) then
        if g.at~=stamp then dock.roll.save(g,stamp,"Servidor") end
        return "Disponible","Servidor",mint
    elseif not stamp and g.source=="Servidor" then
        g.source="Estimado"
    end
    if not g.at then return "Sin horario","Sin datos",dim end
    if g.at<=t then return "Verificar",g.source,gold end
    return duration(g.at-t),g.source,colorOf(g.source)
end
function dock.roll.observe(title,context,sent)
    local g=dock.roll
    local seconds=dock.roll.parse(title,g,context)
    if not seconds then g=dock.winter seconds=dock.roll.parse(title,g,context) end
    if not seconds then return end
    local t=sent or now()
    local pending=dock.reward.pending
    if pending and pending.g==g and t>=pending.t-1 then dock.reward.pending=nil end
    if t<(g.lastSeen or 0) then return end
    if g.lastSeconds==seconds and t-(g.lastSeen or 0)<60 then g.lastSeen=t return true end
    if seconds==0 then
        -- Cuando el juego redondea a minutos, 00:00 no garantiza que permita girar.
        g.lastSeconds,g.lastSeen=0,t
        dock.roll.save(g,t,"Aviso ≈")
        return true
    end
    if t+seconds<=now() then return end
    g.lastSeconds,g.lastSeen=seconds,t
    if g==dock.roll then announcements.gachaMinutes=seconds/60 end
    if g.at and math.abs(g.at-t-seconds)<4 then return true end
    dock.roll.save(g,t+seconds,"Aviso ≈")
    return true
end
function dock.clocks.world(title,sent)
    local raw=dock.roll.clean(title):gsub("^%[?system%]?:?%s*",""):gsub("^%[?sistema%]?:?%s*","")
    if raw:find("termino") or raw:find("ended") or raw:find("hace %d") or raw:find(" ago") then return end
    local s=raw:gsub("[%p%s]+"," "):match("^%s*(.-)%s*$")
    local t=sent or now()
    local k
    if raw:find("proxima luna llena") or raw:find("luna llena en ") or raw:find("full moon in ") or raw:find("next full moon") then k="Moon"
    elseif raw:find("proxima fruta natural") or raw:find("next fruit spawn") or raw:find("fruit spawns in ")
        or raw:find("fruit will spawn in ") or raw:find("fruta aparecera en ") or raw:find("aparecera una fruta en ") then k="Fruit"
    elseif raw:find("presents in[%s:]") or raw:find("regalos en[%s:]") or raw:find("gifts in[%s:]")
        or raw:find("presents will spawn") or raw:find("presents will drop") or raw:find("regalos apareceran")
        or raw:find("apareceran regalos") or raw:find("regalos llegaran") or raw:find("regalos caeran") or
        ((raw:find("evento de regalos") or raw:find("evento de los regalos") or raw:find("presents? event") or raw:find("gifts? event")) and
        (raw:find("comenzara") or raw:find("empezara") or raw:find("empieza") or raw:find("inicia") or raw:find("start") or raw:find(":%d%d"))) then k="Gift" end
    if k and raw:find("%d") then
        local h,m,sec=raw:match("%f[%d](%d%d?):(%d%d):(%d%d)%f[%D]")
        if not h and not raw:find("%d:") then
            h=raw:match("(%d+)%s*ho") or raw:match("(%d+)%s*h%f[%A]") or "0"
            m=raw:match("(%d+)%s*min") or raw:match("(%d+)%s*m%f[%A]") or "0"
            sec=raw:match("(%d+)%s*se[gc]") or raw:match("(%d+)%s*s%f[%A]") or "0"
        end
        if h and tonumber(sec)<60 and ((h=="0" and not raw:find("%d:")) or tonumber(m)<60) then
            local seconds=tonumber(h)*3600+tonumber(m)*60+tonumber(sec)
            if seconds>0 and seconds<=14400 and t+seconds>now() then
                local last=announcements[k]
                if last and t<last.seen then return end
                if not last or last.seconds~=seconds or t-last.seen>20 then
                    announcements[k]={seconds=seconds,seen=t}
                    if k=="Gift" then
                        announcements.giftNoticeAt=t+seconds
                        announcements.noticeMinutes=seconds/60
                    else estimates[k]={at=t+seconds,source="Aviso ≈"} end
                    regional.cacheClock(k,t+seconds)
                else last.seen=t end
                return
            end
        end
    end
    if s=="the light of a full moon peaks through the clouds" or s=="the light of a full moon peeks through the clouds"
        or s:find("la luz de la luna llena",1,true) and s:find("nubes",1,true) then
        if not announcements.moonAt or t-announcements.moonAt>300 then
            announcements.moonAt=t
            estimates.Moon=nil
            regional.cacheClock("Moon",nil)
        end
    elseif s=="a blox fruit has spawned in the game" or s=="a fruit has spawned in the game"
        or s=="a fruit has spawned" or s=="ha aparecido una fruta en el juego" or s=="una fruta ha aparecido en el juego"
        or s=="a blox fruit has spawned" or s=="ha aparecido una fruta blox en el juego"
        or s=="una fruta blox ha aparecido en el juego" or s=="ha aparecido una fruta" then
        if not announcements.fruitAt or t-announcements.fruitAt>120 then
            announcements.fruitAt=t
            estimate("Fruit",t,"Aviso ≈")
            regional.cacheClock("Fruit",estimates.Fruit.at)
        end
    end
end
-- Horario público del árbol, distinto de las cajas y de las entregas de Santa.
-- https://allthings.how/blox-fruits-christmas-event-2026/ (UTC, limitado al evento).
function dock.clocks.gift(t)
    local stamp=published("Gift")
    if valid(stamp) and stamp>t then return duration(stamp-t),"Servidor" end
    if announcements.giftNoticeAt and announcements.giftNoticeAt>t then
        return duration(announcements.giftNoticeAt-t),"Aviso ≈"
    end
    local phase,finish=1798606800,1799038800
    if regional.ids[game.PlaceId] and t>=phase-3*86400 and t<finish then
        local step=t<phase and 7200 or 14400
        local nextAt=t+step-(t-phase)%step
        if nextAt<finish then return duration(nextAt-t),"Calendario ≈" end
    end
    return "Sin horario","Sin datos"
end
local function publicAnnouncement(title,sent)
    if type(title)~="string" or #title>600 then return end
    local line=dock.roll.clean(title):gsub("^system%]?:?%s*",""):gsub("^sistema%]?:?%s*","")
    if dock.reward.notice(line,nil,sent) then return end
    if title:find("%d") then dock.roll.observe(title,nil,sent) end
    dock.clocks.world(title,sent)
end
do
    local chat=game:GetService("TextChatService")
    if chat and chat.MessageReceived then
        listen(chat.MessageReceived,function(msg)
            if msg.TextSource~=nil or type(msg.Text)~="string" or #msg.Text>600 then return end
            local sent=msg.Timestamp and msg.Timestamp.UnixTimestampMillis/1000
            local t=now()
            if sent and (not valid(sent) or sent>t+3 or t-sent>60) then return end
            if not regional.announce(msg.Text,"Sistema",sent) then
                publicAnnouncement(msg.Text,sent and math.min(t,sent))
            end
        end)
    end
end

local function visibleBanner(o,dialog)
    if not (o:IsA("TextLabel") or dialog and o:IsA("TextButton")) or o.TextTransparency>=.95 or o:IsDescendantOf(screen) then return end
    local v=o
    local named=false
    while v and v~=gui do
        if v:IsA("GuiObject") and not v.Visible then return end
        if v:IsA("ScreenGui") and not v.Enabled then return end
        if v:IsA("CanvasGroup") and v.GroupTransparency>=.95 then return end
        local key=v.Name:lower():gsub("[%s_]","")
        if key:find("chat",1,true) or key:find("quest",1,true) then return end
        if not dialog and (key:find("shop",1,true) or key:find("inventory",1,true)
            or key:find("menu",1,true) or key:find("store",1,true)) then return end
        if titleNames[key] then named=true end
        v=v.Parent
    end
    if v~=gui then return end
    if dialog then
        if o.MaxVisibleGraphemes==0 then return end
        local pos,size=o.AbsolutePosition,o.AbsoluteSize
        if pos and size and (size.X<=0 or size.Y<=0 or pos.X+size.X<=0 or pos.Y+size.Y<=0
            or pos.X>=screen.AbsoluteSize.X or pos.Y>=screen.AbsoluteSize.Y) then return end
        local line=o.ContentText
        if not line or line=="" then line=o.Text end
        if line and #line<=360 and (#line>=3 or dialog=="sea" and #line>0) then return dock.roll.clean(line) end
        return
    end
    local title=cleanPlace(o.ContentText)
    local raw=cleanPlace(o.Text)
    if title=="" then title=raw end
    if #title>=14 and #title<=230 and regional.announce(title,"Pantalla") then return end
    -- Los avisos ya se leen por señales. Evita reiniciar un reloj por un texto fijo.
    if #title<2 or #title>64 or title:find("[%d:]") then return end
    local bracket=tostring(o.ContentText or ""):match("^%s*<[^<>]+>%s*$")
    if title:lower()=="sea" or title:lower()=="mar" or title:lower()=="the sea" or title:lower()=="zona segura" then return end
    if bracket or named or known[title:lower()] or known[raw:lower()] then return title,known[title:lower()] or known[raw:lower()] end
end
-- Una sola lectura inicial. Después, solo los cambios de texto y los avisos
-- candidatos. No se consulta el mapa ni se hace una petición al servidor.
do
    local watched,candidates={},{}
    local queued=false
    local function changedSoon()
        dock.clocks.dirty=true
        if queued or not task.defer then return end
        queued=true
        task.defer(function()
            queued=false
            if alive and dock.clocks.dirty then
                dock.clocks.dirty=false
                dock.clocks.sample()
            end
        end)
    end
    local function remove(o)
        if watched[o] then clear(watched[o]) watched[o]=nil end
        dock.nav.labels[o]=nil
        candidates[o]=nil
    end
    local function updateCandidate(o)
        local raw=o.ContentText
        if not raw or raw=="" then raw=o.Text end
        if watched[o].lastText==raw then return end
        watched[o].lastText=raw
        if dock.nav.index then dock.nav.index(o,raw) end
        if not raw or #raw>600 or #raw<3 or raw~="250" and raw:match("^[%d%.,%s%$/%%]+$") then candidates[o]=nil return end
        local s=dock.roll.clean(raw)
        if s:find("zioles",1,true) or s:find("gacha",1,true) or s:find("fruta aleatori",1,true)
            or s:find("random fruit",1,true) or dock.reward.action(s) or dock.reward.prefix(s) or dock.reward.failed(s)
            or s:find("present") or s:find("regalos") or s:find("gift") or s:find("luna llena") or s:find("full moon")
            or s:find("fruit") and s:find("spawn") or s:find("fruta") and (s:find("aparec") or s:find("natural"))
            or s:find("complet") or s:find("realizad") or s:find("exitosa") or s:find("successful")
            or s:find("cancel") or s:find("insuficiente") or s:find("not enough")
            or s:find("%d") and (s:find("esper") or s:find("wait") or s:find("regresa") or s:find("vuelve")
            or s:find("disponible") or s:find("come back") or s:find("return in") or s:find("try again")
            or s:find("available in") or s:find("another fruit") or s:find("otra fruta") or s:find("te queda")
            or s:find("faltan") or s:find("minuto") or s:find("time left") or s:find("restante")
            or s:find("minute") or s:find("%d:%d%d")) then
            if not candidates[o] then
                candidates[o]={}
                if not watched[o].visibility then
                    watched[o].visibility=true
                    local function shown()
                        if alive and candidates[o] and o.Visible and o.TextTransparency<.95 then changedSoon() end
                    end
                    listen(o:GetPropertyChangedSignal("Visible"),shown,watched[o])
                    listen(o:GetPropertyChangedSignal("TextTransparency"),function()
                        local state=candidates[o]
                        if state and not state.line then shown() end
                    end,watched[o])
                end
            end
            changedSoon()
        else candidates[o]=nil end
    end
    local function watch(o)
        if watched[o] or not (o:IsA("TextLabel") or o:IsA("TextButton")) then return end
        local v=o
        while v and v~=gui do
            local name=v.Name:lower()
            if v==screen or name:find("chat",1,true) or name:find("quest",1,true)
                or name=="skills" or name=="hotbar" or name=="damagecounter" or name=="damagenumbers"
                or name=="skillcooldown" or name=="abilitybar" then return end
            v=v.Parent
        end
        if v~=gui then return end
        local signals={}
        watched[o]=signals
        local function changed()
            if alive and watched[o] then updateCandidate(o) end
        end
        listen(o:GetPropertyChangedSignal("ContentText"),changed,signals)
        listen(o:GetPropertyChangedSignal("Text"),changed,signals)
        updateCandidate(o)
    end
    local function scope(o)
        local p=o.Parent
        if not p or p==gui or p:IsA("ScreenGui") then return end
        return p
    end
    local function marker(line,o)
        line=line:gsub(":$","")
        if line=="zioles" or line=="blox fruit gacha" or line=="fruta blox gacha" or line=="gacha de frutas blox" then return dock.roll end
        if o:IsA("TextLabel") and (line=="festive gacha" or line=="gacha festivo") then return dock.winter end
        if line=="festive winter gacha" or line=="gacha festivo de invierno" or line=="gacha de invierno" then return dock.winter end
    end
    local function worldHeader(line)
        line=line:gsub(":$","")
        if line=="presents in" or line=="regalos en" or line=="gifts in" or line=="evento de regalos"
            or line=="proxima fruta natural" or line=="next fruit spawn" or line=="proxima luna llena"
            or line=="next full moon" then return line end
    end
    local function register(headers,parent,kind)
        if headers[parent]~=nil and headers[parent]~=kind then headers[parent]=false
        else headers[parent]=kind end
    end
    local function matchContext(o,headers)
        local p=scope(o)
        for _=1,3 do
            if not p then break end
            if headers[p]~=nil then return headers[p] or nil,p end
            p=scope(p)
        end
    end
    local offers=setmetatable({},{__mode="k"})
    local function trackAction(o,state,line,context,dialog)
        state.choice=nil
        local action=dock.reward.action(line)
        if not action or (context~=dock.roll and context~=dock.winter) then return end
        local button=o
        while button and button~=gui and not button:IsA("TextButton") and not button:IsA("ImageButton") do
            button=button.Parent
        end
        if not button or button==gui then return end
        state.choice={action=action,context=context,dialog=dialog}
        local signals=watched[o]
        if signals.action then return end
        signals.action=true
        listen(button.Activated,function()
            local entry=candidates[o]
            local choice=entry and entry.choice
            if not choice or not alive then return end
            if choice.action=="cancel" then
                offers[choice.dialog]=nil
                dock.reward.pending=nil
            else
                dock.reward.pending={g=choice.context,t=now()}
            end
        end,signals)
    end
    local function success(line,context,dialog)
        if type(context)~="table" or not dialog then return end
        if line:find("cancel") or line:find("insuficiente") or line:find("not enough") then
            offers[dialog]=nil
            return
        end
        if context==dock.roll then
            -- Una confirmación genérica solo vale tras ver el precio en el mismo diálogo de Zioles.
            if (line:find("fruta aleatori") or line:find("random fruit")) and line:find("%d")
                and (line:find("%$") or line:find("beli") or line:find("money"))
                and not (line:find("cada ") or line:find("every ") or line:find("wait") or line:find("esper")) then
                offers[dialog]=now()
                return
            end
            local explicit=line=="has comprado una fruta aleatoria" or line=="compraste una fruta aleatoria"
                or line=="you bought a random fruit" or line=="you purchased a random fruit"
                or line=="fruta aleatoria comprada" or line=="random fruit purchased"
            local confirmed=line=="trade completed" or line=="intercambio completado" or line=="trato completado"
                or line=="compra realizada" or line=="compra exitosa" or line=="transaccion completada"
                or line=="purchase successful" or line=="purchase completed"
            if explicit or confirmed and offers[dialog] and now()-offers[dialog]<=40 then
                offers[dialog]=nil
                return true
            end
            return
        end
        return line=="giro completado" or line=="roll complete" or line=="roll completed"
            or line=="tirada completada" or line=="spin completed" or line=="giro realizado"
    end
    function dock.clocks.sample()
        if not next(candidates) then return end
        local headers={}
        for o,state in pairs(candidates) do
            local line=visibleBanner(o,true)
            state.line=line
            if not line then state.read=nil state.context=nil state.choice=nil
            else
                local kind=marker(line,o) or worldHeader(line)
                if kind then
                    local parent=scope(o)
                    if parent then
                        register(headers,parent,kind)
                        local outer=scope(parent)
                        if outer and (outer.Name:lower():find("dialog") or outer.Name:lower():find("gacha")
                            or outer.Name:lower():find("timer") or outer.Name:lower():find("present")
                            or outer.Name:lower():find("zioles")) then register(headers,outer,kind) end
                    end
                end
            end
        end
        for o,state in pairs(candidates) do
            local line=state.line
            if line then
                local context,dialog=matchContext(o,headers)
                if state.read~=line or state.context~=context then
                    local fresh=state.read~=line
                    state.read,state.context=line,context
                    trackAction(o,state,line,context,dialog)
                    if type(context)=="string" and line:match("^%d") then
                        dock.clocks.world(context.." "..line)
                    elseif fresh and o:IsA("TextLabel") and dock.reward.notice(line,context) then
                        -- El aviso puede estar fuera del diálogo o llegar cuando ya se cerró.
                    elseif o:IsA("TextLabel") and success(line,context,dialog) then
                        dock.reward.confirm(context,now())
                    elseif type(context)=="string" or not line:find("%d") or not dock.roll.observe(line,context) then
                        dock.clocks.world(line)
                    end
                end
            end
        end
    end
    function dock.clocks.connect()
        listen(gui.DescendantAdded,watch)
        listen(gui.DescendantRemoving,remove)
        table.insert(links,{Disconnect=function()
            for o in pairs(watched) do remove(o) end
        end})
        for _,o in ipairs(gui:GetDescendants()) do watch(o) end
        dock.clocks.sample()
    end
end
local function recordVisit(name,p,n)
    if not name or name=="" then return end
    if dock.nav.arrival then dock.nav.arrival(name) end
    lastPlace=name
    for i=#visits,1,-1 do
        local ref=visits[i]
        if ref.name==name and ref.sea==n and (p.X-ref.x)^2+(p.Z-ref.z)^2<80^2 then return end
    end
    if #visits>=128 then table.remove(visits,1) end
    table.insert(visits,{name=name,sea=n,x=p.X,z=p.Z})
end
local function sampleBanner(t)
    if t-lastCheck<.45 then return end
    lastCheck=t
    local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local w,h=screen.AbsoluteSize.X,screen.AbsoluteSize.Y
    local title,number
    for y=8,math.min(158,math.floor(h*.25)),14 do
        for _,o in ipairs(gui:GetGuiObjectsAtPosition(math.floor(w*.5),y)) do
            title,number=visibleBanner(o)
            if title then break end
        end
        if title then break end
    end
    if title and title~=lastBanner then
        if number and number~=0 then inferredSea=number end
        local n=sea()
        local place=title
        if title:lower()=="mansión" or title:lower()=="mansion" then
            if n==2 then place="Mansión · Reino de la Rosa"
            elseif n==3 then place="Mansión · Tortuga flotante" end
        end
        recordVisit(place,root.Position,n)
    end
    lastBanner=title
end
local function approximateIsland(p,n)
    local best,dist,other=nil,math.huge,math.huge
    for _,ref in ipairs(visits) do
        if ref.sea==n then
            local d=math.sqrt((p.X-ref.x)^2+(p.Z-ref.z)^2)
            if d<dist then
                if ref.name~=best then other=dist end
                best,dist=ref.name,d
            elseif ref.name~=best then other=math.min(other,d) end
        end
    end
    if best and dist<=350 and other-dist>65 then return "≈ "..best end
end
-- Lectura por zonas, sin recorrer todas las etiquetas ni el mapa.
local elapsed=0
local longFrames,maxDt=0,0
dock.perf={dt=0,frames=0,worst=0,line="Midiendo rendimiento…"}
function dock.perf.tick(dt)
    local p=dock.perf
    p.dt+=dt
    p.frames+=1
    p.worst=math.max(p.worst,dt)
    if p.dt<1 then return end
    local ok,latency=pcall(function() return player:GetNetworkPing() end)
    local net=ok and type(latency)=="number" and latency>0 and math.floor(latency*1000+.5).." ms" or "s/d"
    p.line=string.format("%d FPS  ·  Ping %s  ·  Máx. %d ms/cuadro",math.floor(p.frames/p.dt+.5),net,math.floor(p.worst*1000+.5))
    p.dt,p.frames,p.worst=0,0,0
end
listen(game:GetService("RunService").Heartbeat,function(dt)
    if not alive then return end
    if page==1 and open and not dock.folded then dock.perf.tick(dt) end
    if layers[6] or page==6 and not dock.folded then
        if dt>=.120 then longFrames=longFrames+1 end
        maxDt=math.max(maxDt,dt)
    end
    elapsed=elapsed+dt
    if elapsed>=.6 or (dock.clocks.dirty and now()>=(dock.clocks.nextRead or 0)) then
        dock.clocks.dirty=false
        dock.clocks.nextRead=now()+.10
        dock.clocks.sample()
    end
    if elapsed<.6 then return end
    elapsed=0
    if not screen.Parent then cleanup() return end
    sampleBanner(now())
    if dock.clocks.tick then dock.clocks.tick(now()) end
end)
local function locate(obj,p)
    local island=field(obj,"Island")
    if island then return tostring(island) end
    local n=tonumber(field(obj,"Sea")) or sea()
    local size=math.huge
    for z in pairs(zones) do
        local m=tonumber(field(z,"Sea"))
        if not m or m==n then
            local q,s=z.CFrame:PointToObjectSpace(p),z.Size
            if math.abs(q.X)<=s.X/2 and math.abs(q.Z)<=s.Z/2 and s.X*s.Z<size then
                island,size=z.Name,s.X*s.Z
            end
        end
    end
    return island or approximateIsland(p,n) or "Sin isla"
end
local filters={"Todas","Naturales","Soltadas","Sin origen"}
local function scan(isGift)
    if not isGift then prices.index() end
    local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    local result,total={},0
    local source=isGift and nearby(root,now()) or fruits
    for obj in pairs(source) do
        if obj:IsDescendantOf(workspace) and (isGift or tracked(obj)) then
            local part=isGift and source[obj] or (obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart",true))
            if part then
                local p=part.Position
                local d=math.huge
                if root then
                    local v=p-root.Position
                    d=isGift and math.sqrt(v.X*v.X+v.Z*v.Z) or v.Magnitude
                end
                if not isGift or d<=cfg.radius then
                    total=total+1
                    local k=tostring(field(obj,"Origin") or field(obj,"SpawnType")):lower()
                    local kind=k=="natural" and 2 or (k=="dropped" or k=="playerdrop") and 3 or 4
                    if isGift or filter==1 or kind==filter then
                        local record={obj=obj,part=part,d=d,p=p,kind=kind}
                        if not isGift then
                            local title=tostring(field(obj,"FruitName") or obj.Name):match("^%s*(.-)%s*$")
                            record.title=title:lower()=="fruit" and "Sin identificar" or title
                            record.quote=prices.lookup(title)
                            record.weight=record.quote and record.quote.item.weight or 0
                        end
                        table.insert(result,record)
                    end
                end
            end
        end
    end
    table.sort(result,function(a,b)
        if not isGift and a.weight~=b.weight then return a.weight>b.weight end
        if not isGift and a.weight==0 and (a.kind==2)~=(b.kind==2) then return a.kind==2 end
        return a.d<b.d
    end)
    return result,total,root
end

local phases={"Nueva","Creciente","Cuarto creciente","Gibosa creciente","Llena","Gibosa menguante","Cuarto menguante","Menguante"}
local sampleT,sampleH,speed,lastGood,stalled,preliminary
local pinned=previous and previous.moon or false
if previous then regional.pinned=previous.regional end
lunarBadge=button(screen,0,0,298,32,"",bg)
lunarBadge.AnchorPoint=Vector2.new(.5,0)
lunarBadge.Visible=false
outline(lunarBadge) resize()
local savedMoon,manualNights,manualDue=nil,0,nil

local function measure(t)
    local hour=Light.ClockTime
    if not sampleT or t-sampleT>45 then
        sampleT,sampleH,stalled=t,hour,false
    end
    local dt=t-sampleT
    if dt<3 then return end
    local v=((hour-sampleH)%24)/dt
    if dt>=12 then
        if v>0 and v<.2 then
            speed,lastGood,stalled,preliminary=v,t,false,false
        else
            speed,savedMoon,stalled,preliminary=nil,nil,true,false
        end
        sampleT,sampleH=t,hour
    elseif (not lastGood or t-lastGood>45 or not speed) and v>0 and v<.2 then
        speed,lastGood,stalled,preliminary=v,t,false,true
    end
end
local function lunar(t)
    measure(t)
    local hour=Light.ClockTime
    local phase=tonumber(field(schedule(),"MoonPhase") or field(Light,"MoonPhase"))
    if not phases[phase] then phase=nil end
    local full=field(schedule(),"FullMoonActive")
    if full==nil then full=field(Light,"FullMoonActive") end
    local night=hour>=18 or hour<6
    local skyObj=Light:FindFirstChildOfClass("Sky")
    local announced=announcements.moonAt and night and t-announcements.moonAt<1200 and full~=false
    if not night and announcements.moonAt and t-announcements.moonAt>10 then announcements.moonAt=nil end
    local inferred=not phase and skyObj and skyObj.MoonTextureId:match("(%d+)$")=="9709149431"
    if full==true or (inferred and night and full~=false) then phase=5 end
    if announced and not phase then phase=5 end
    local label=inferred and full==nil and "Llena probable" or phases[phase] or "Desconocida"
    local time,src,stamp=clock("Moon",t)
    local status=night and "Noche" or "Día"
    if full==true or (announced and phase==5) then status="Luna llena activa"
    elseif full==nil and night and phase==5 then status="Posible luna llena" end
    if stamp then
        savedMoon,manualDue,manualNights=nil,nil,0
    elseif phase then
        manualDue,manualNights=nil,0
        if speed and lastGood and t-lastGood<=45 then
            local cycles=(5-phase)%8
            if night then cycles=(cycles+7)%8 end
            local hours=(18-hour)%24+24*cycles
            if not savedMoon or savedMoon.phase~=phase or savedMoon.speed~=speed or savedMoon.at<=t then
                savedMoon={at=t+hours/speed,phase=phase,speed=speed}
            end
        end
        if savedMoon and savedMoon.phase==phase and savedMoon.at>t then
            time,src=duration(savedMoon.at-t),preliminary and "Preliminar" or "Estimado"
        else
            local wait=math.ceil(((t-sampleT)<3 and 3 or 12)-(t-sampleT))
            time,src=stalled and "Sin avance" or ("Midiendo "..wait.." s"),"Reloj del juego"
        end
    elseif manualDue and manualDue>t then
        time,src=duration(manualDue-t),"Manual"
    else
        savedMoon,manualDue,manualNights=nil,nil,0
        time,src="Sin fase","Falta referencia"
    end
    return time,src,label,status,string.format("%02d:%02d",math.floor(hour),math.floor(hour*60)%60)
end
local function setNight()
    local t=now()
    if not speed or not lastGood or t-lastGood>45 then
        message("Espera a que se mida la duración del día antes de elegir la noche.")
        return
    end
    manualNights=(manualNights+1)%9
    if manualNights==0 then manualDue=nil return end
    manualDue=t+((18-Light.ClockTime)%24+24*(manualNights-1))/speed
    message("Estimación manual · 1 = próximo anochecer. Después de 8 se borra.")
end
local function count(map)
    local n=0
    for _ in pairs(map) do n=n+1 end
    return n
end
function market.serverStock()
    local shop=RS:FindFirstChild("ShopStock")
    if not shop then return nil end
    local items={}
    for _,item in ipairs(shop:GetChildren()) do
        if item.Name~="NextRestockTime" then
            local qty=tonumber(field(item,"Quantity"))
            if item:IsA("NumberValue") or item:IsA("IntValue") then qty=item.Value end
            if (not qty or qty>0) and field(item,"Available")~=false and not (item:IsA("BoolValue") and not item.Value) then
                table.insert(items,{name=item.Name,qty=qty,price=field(item,"Price")})
            end
        end
    end
    table.sort(items,function(a,b) return a.name<b.name end)
    return items
end
local pending,untilTime=nil,0
local function syncText(key,t)
    if not key or (key=="Factory" and active.Factory) then return nil end
    local v=published(key)
    if valid(v) and v>t then return nil end
    if pending==key and untilTime>t then return "Confirmar" end
    return key=="Fruit" and "Apareció ahora" or key=="Factory" and "Terminó ahora" or "Empezó ahora"
end
local function sync(key)
    local t=now()
    if not syncText(key,t) then return end
    if pending==key and untilTime>t then
        estimate(key,t,"Manual")
        pending=nil
        message("Estimación manual guardada · "..names[key])
    else
        pending,untilTime=key,t+5
        message("Confirma solo si acaba de ocurrir. Se usará el intervalo configurado.")
    end
end



local function mapPage(gift,t,details)
    if not gift and next(fruits) then prices.poll(t) end
    local found,total,root=scan(gift)
    local index=gift and 6 or 2
    local enabled=layers[index]
    -- Reservar un punto natural sin alterar el orden por precio del panel.
    local extraNatural
    if not gift and enabled and #found>cfg.maxPins then
        for i,entry in ipairs(found) do
            if entry.kind==2 then
                if i>cfg.maxPins then extraNatural=entry end
                break
            end
        end
    end
    local toggle=enabled and "Puntos · Sí" or "Puntos · No"
    put(tabs[index],tabNames[index]..(enabled and (" · "..#found) or ""))
    if details and gift then
        actions(toggle,picking and "Cancelar" or "Marcar caja")
        local waitTime,source=dock.clocks.gift(t)
        hero("Regalos cerca · "..total,"Reloj del árbol · Polo Norte",waitTime,scanning and "Indexando…" or source,purple)
    elseif details then
        actions(filters[filter],toggle)
        local value,source=clock("Fruit",t)
        hero(#found.." de "..total.." frutas","Próxima aparición natural",value,source,colorOf(source))
    end
    for i,r in ipairs(found) do
        if i>(details and cfg.maxRows or cfg.maxPins) then break end
        local obj,p=r.obj,r.p
        local dist=root and string.format("%.0f studs",r.d) or "Sin distancia"
        local place=(details or not gift) and locate(obj,p)
        local pos=details and string.format("%s  ·  %.0f, %.0f, %.0f",place,p.X,p.Y,p.Z)
        if gift then
            local atTime=tonumber(field(obj,"ReapareceEn") or field(obj,"RespawnAt"))
            local available=field(obj,"Disponible")
            if available==nil then available=field(obj,"Available") end
            local state=available==true and "Disponible" or available==false and "No disponible" or (gifts[obj] and "Regalo" or marks[obj] and "Manual" or "Posible regalo")
            if available~=true and valid(atTime) and atTime>t then state="Vuelve en "..duration(atTime-t) end
            if details then row("Regalo · "..state,pos,dist,purple) end
            if enabled and i<=cfg.maxPins then pin(r.part,state.." · "..dist,purple) end
        else
            local title,quote=r.title,r.quote
            local label=({"","Natural","Soltada","Sin origen"})[r.kind]
            local color=r.kind==2 and yellow or r.kind==3 and purple or sky
            if details then
                local accent=quote and quote.style.accent or color
                row(title.." · "..label,pos,quote and quote.item.value.." · "..dist or dist,accent,quote)
                tint(rows[used].title,r.kind==2 and yellow or (quote and quote.style.edge>0 and accent or ink))
            end
            if enabled and i<=cfg.maxPins and not (extraNatural and i==cfg.maxPins) then
                pin(r.part,quote and quote.item.name or title.." · "..dist,color,r.kind==2,place,quote,dist)
            end
        end
    end
    if extraNatural then
        local r=extraNatural
        local dist=root and string.format("%.0f studs",r.d) or "Sin distancia"
        pin(r.part,r.quote and r.quote.item.name or r.title.." · "..dist,yellow,true,locate(r.obj,r.p),r.quote,dist)
    end
    if not details then return end
    if not root then return "Esperando al personaje para medir distancias." end
    if #found==0 then row(gift and "Sin regalos a la vista" or "Sin coincidencias",gift and "Pulsa Marcar caja y haz clic sobre ella." or "Prueba otro filtro o revisa los datos disponibles.","",dim) end
    if gift then return picking and "Haz clic en la caja visible. Repite para quitar tu marca." or string.format("Posibles por nombre · Fotogramas ≥120 ms: %d · Máx. %.0f ms",longFrames,maxDt*1000) end
    if prices.busy then return "Consultando valores de intercambio…" end
    if #prices.data==0 then return "Sin cotizaciones · Amarillo indica una fruta natural." end
    return "Amarillo = natural · Borde desde 10M · Valores de intercambio"
end
local function announcementRow(t)
    local v,src=dock.clocks.gift(t)
    if page==1 or src~="Sin datos" then
        row("Evento de regalos",src.." · Independiente de las cajas del mapa",v,colorOf(src))
    end
end
function dock.eventsPage(t)
    local k=raid()
    actions((k or regional.pinned) and (regional.pinned and "Quitar reloj" or "Fijar reloj") or nil,alerts and "Avisos · Sí" or "Avisos · No")
    if k then
        local value,src=clock(k,t)
        local r=regional[k]
        local place=k=="Factory" and "Reino de la Rosa" or "Castillo del Mar"
        local sub=src=="Aviso ≈" and "Inicio tras el aviso" or src=="Estimado" and
            (k=="Factory" and "Hasta el próximo aviso" or "Hasta el próximo asalto") or place
        hero(names[k]..(regional.current(k,t) and " · activo" or ""),sub,value,src,colorOf(src))
        if r.anchor and src=="Estimado" then
            local label=k=="Factory" and "Último cierre" or "Último inicio"
            row(label,r.anchorSource.." · hace "..duration(t-r.anchor),os.date("!%H:%M:%S UTC",math.floor(r.anchor)),sky)
        elseif r.at then
            local label=({warning="Aviso previo",start="Inicio detectado",finish="Fin detectado"})[r.phase]
            row(label,r.source.." · hace "..duration(t-r.at),place,sky)
        elseif src~="Servidor" then
            row("Escuchando avisos","Se sincroniza al recibir una señal del evento.","Auto",sky)
        end
    else
        hero("Eventos",sea()==1 and "Sin asalto regional en el mar 1" or "Esperando una zona o aviso","—","Automático",dim)
    end
    announcementRow(t)
    local ordered={}
    for obj in pairs(firstSeen) do table.insert(ordered,obj) end
    table.sort(ordered,function(a,b) return a.Name<b.Name end)
    for _,obj in ipairs(ordered) do
        local start=tonumber(field(obj,"StartedAt"))
        local ends=tonumber(field(obj,"EndsAt"))
        local known=valid(start) and start<=t
        local label=known and "Duración publicada" or "Tiempo observado"
        local value=duration(t-(known and start or firstSeen[obj]))
        if valid(ends) and ends>t then label="Tiempo restante · servidor" value=duration(ends-t) end
        row(names[eventKey(obj.Name)] or obj.Name,label,value,mint)
    end
    if k then row("Ciclo estimado",k=="Factory" and "Desde el final de la fábrica" or "Desde el inicio del asalto",cfg.intervals[k]/60 .." min",gold) end
    return "Automático · Servidor indica una fecha publicada. Los avisos y ciclos son aproximados."
end
function dock.moonPage(t)
    local v,s,label,status,hour=lunar(t)
    local allowManual=s=="Manual" or s=="Falta referencia"
    actions(pinned and "Quitar reloj" or "Fijar reloj",allowManual and (manualNights>0 and ("Noche "..manualNights.." / 8") or "Elegir noche") or nil)
    hero("Próxima luna llena",status,v,s,colorOf(s))
    row("Fase lunar","Ciclo de ocho fases",label,purple)
    row("Hora del juego","Reloj de iluminación",hour,sky)
    row("Duración de un día","Medición local del ciclo completo",speed and ("≈ "..duration(24/speed)) or "Midiendo…",gold)
    if allowManual then return "Solo si conoces la fase, indica la noche. 1 = próximo anochecer." end
    if s=="Preliminar" then return "Lectura rápida. La estimación se ajusta tras 12 s si el reloj avanza." end
    if s=="Servidor" then return "Hora del servidor · tiempo restante en horas, minutos y segundos." end
    return "Estimación · una fase por noche y velocidad constante. No es una fecha oficial."
end
market.buttons={}
for i,label in ipairs({"Normal","Mirage","Servidor"}) do
    local b=button(window,10,202,116,26,label)
    b.TextSize=12
    b.Visible=false
    market.buttons[i]=b
end
function market.poll(t)
    local feed=RS:FindFirstChild(market.key)
    if feed and feed:IsA("StringValue") then
        if feed.Value~=market.last then
            market.last=feed.Value
            local ok,result=pcall(function() return game:GetService("HttpService"):JSONDecode(feed.Value) end)
            if ok and type(result)=="table" and type(result.stock)=="table" then
                market.cache=result.stock
                market.retryAt=tonumber(result.retryAt) or 0
            end
        end
        return
    end
    if market.busy or t<market.retryAt then return end
    market.busy=true
    task.spawn(function()
        if not alive or page~=5 then market.busy=false return end
        -- Lectura opcional para entornos con HTTP directo. Nunca ejecutar el HTML.
        market.read(function(url) return game:HttpGet(url,true) end)
    end)
end
function dock.shopPage(t)
    actions(nil,nil)
    local hasLocal=RS:FindFirstChild("ShopStock")~=nil
    if not market.selected then market.selected=hasLocal and 3 or 1 end
    if not hasLocal and market.selected==3 then market.selected=1 end
    local i=market.selected
    local width=hasLocal and 116 or 178
    for j,b in ipairs(market.buttons) do
        b.Visible=j<3 or hasLocal
        b.Size=px(width,26)
        b.Position=px(10+(j-1)*(width+(hasLocal and 7 or 6)),202)
        b.BackgroundColor3=j==i and (j==2 and purple or mint) or raised
        b.TextColor3=j==i and bg or ink
    end
    if i<=2 then
        market.poll(t)
        local title=i==1 and "Tienda normal" or "Isla Mirage"
        local color=i==1 and mint or purple
        local entry=market.cache[tostring(i)]
        if entry and entry.due>t then
            hero(title,#entry.items.." frutas disponibles",duration(entry.due-t),"Renovación",color)
            for _,fruit in ipairs(entry.items) do
                row(fruit.name,fruit.robux and (fruit.robux.." Robux") or "Stock publicado",
                    fruit.beli and (fruit.beli.." Beli") or "Disponible",color)
            end
            return "Blox Fruits Values · Stock público, puede variar en servidores privados."
        end
        local waiting=market.busy or t>=market.retryAt
        hero(title,"Blox Fruits Values",waiting and "Consultando…" or duration(market.retryAt-t),
            waiting and "Stock público" or "Reintento",dim)
        row(waiting and "Buscando frutas…" or "Sin stock confirmado",
            waiting and "Esperando el listado vigente." or "La página no respondió o el listado ya venció.","",dim)
        return "bloxfruitsvalues.com/stock · Solo se muestran listas vigentes."
    end
    local items=market.serverStock()
    local v,s=clock("Shop",t)
    hero("Renovación",items and (#items.." artículos disponibles") or "Inventario no publicado",v,s,colorOf(s))
    for _,item in ipairs(items or {}) do
        row(item.name,item.price and ("Precio · "..tostring(item.price)) or "Stock anunciado",item.qty and ("× "..item.qty) or "Disponible",mint)
    end
    if not items or #items==0 then row(items and "Sin existencias" or "Sin datos de tienda","Esperando una actualización del servidor.","",dim) end
    return "La tienda solo muestra información. No realiza compras."
end
-- Solo campos explícitos del calendario del proyecto y datos del jugador local.
local function publicRows(t)
    announcementRow(t)
    local v,src,c=dock.roll.status(dock.roll,t)
    row("Zioles · Normal",src.." · Espera de 2 h",v=="Verificar" and "Listo ≈" or v,c)
    if page==1 then
        v,src,c=dock.roll.status(dock.winter,t)
        row("Zioles · Festivo",src.." · Espera de 1 h",v=="Verificar" and "Listo ≈" or v,c)
    end
    local function odds(folder,label)
        local seen=0
        if folder then
            for _,reward in ipairs(folder:GetChildren()) do
                local pct=tonumber(field(reward,"ChancePercent"))
                if pct and pct>=0 and pct<=100 then
                    row(reward.Name,label.." · porcentaje anunciado",tostring(pct).." %",sky)
                    seen=seen+1
                end
            end
        end
        if seen==0 then row(label.." · probabilidades","Sin porcentajes publicados para Atlas","Sin datos",dim) end
    end
    odds(RS:FindFirstChild("GachaOdds"),"Gacha")
    odds(RS:FindFirstChild("EventRewardOdds"),"Eventos")
    local natural,dropped,unknown=0,0,0
    for fruit in pairs(fruits) do
        local origin=tostring(field(fruit,"Origin") or field(fruit,"SpawnType")):lower()
        if origin=="natural" then natural=natural+1
        elseif origin=="dropped" or origin=="playerdrop" then dropped=dropped+1
        else unknown=unknown+1 end
    end
    row("Frutas · origen indicado","Soltadas: "..dropped.." · Sin origen: "..unknown,natural.." naturales",yellow)
    row("Regalos · actividad","Avisos de evento y cajas son independientes",layers[6] and "Activo" or "Apagado",purple)
end
function dock.home(t)
    actions(syncText("Fruit",t),alerts and "Avisos · Sí" or "Avisos · No")
    local k=raid()
    local nextKey,left,verified=nil,math.huge,0
    for _,key in ipairs({"Fruit","Moon",k or "Sea","Shop"}) do
        if key=="Sea" then row("Eventos",sea()==1 and "Sin asalto regional" or "Selecciona el mar arriba","—",dim)
        else
            local v,s,stamp=clock(key,t)
            if s=="Servidor" then
                verified=verified+1
                if stamp<left then nextKey,left=key,stamp end
            end
            local sub=s
            if key=="Fruit" then sub=s.." · "..count(fruits).." detectadas"
            elseif key=="Moon" then
                local phase
                v,s,phase=lunar(t)
                sub=s.." · "..phase
            elseif active[key] then sub=s.." · activo" end
            row(names[key],sub,v,colorOf(s))
        end
    end
    publicRows(t)
    if lastPlace then
        row("Última llegada","Referencia de esta sesión",lastPlace,sky)
        local listed={}
        for i=#visits,1,-1 do
            local r=visits[i]
            if not listed[r.name] then
                row(r.name,string.format("Referencia X %.0f   Z %.0f",r.x,r.z),"Mar "..tostring(r.sea or "?"),dim)
                listed[r.name]=true
            end
        end
    end
    hero(nextKey and names[nextKey] or "Agenda del servidor",nextKey and "Próximo horario publicado" or "Aún no hay fechas confirmadas",
        nextKey and duration(left-t) or "—",verified.." horarios vigentes",nextKey and mint or dim)
    return dock.perf.line.."\nServidor = dato publicado · Estimado = ciclo calculado"
end

prices.category=1
prices.offer=previous and previous.offer or {}
prices.limitMessage="Oferta completa · Pulsa un objeto para quitarlo."
prices.tabs={}
prices.slots={}
prices.panel=frame(window,0,0,382,410,bg,1)
prices.panel.BackgroundTransparency=1
prices.panel.Visible=false
for i,title in ipairs({"Frutas","Pases y objetos","Aspectos"}) do
    local tab=button(prices.panel,10+(i-1)*122,41,118,28,title,card)
    tab.TextSize=12
    prices.tabs[i]=tab
end
prices.search=round(new("TextBox",window,{Position=px(10,75),Size=px(242,31),
    BackgroundColor3=card,BorderSizePixel=0,TextColor3=ink,PlaceholderColor3=dim,
    PlaceholderText="Buscar fruta…",Text="",Font=normal,TextSize=14,ClearTextOnFocus=false,
    TextXAlignment=Enum.TextXAlignment.Left,Visible=false}),9)
new("UIPadding",prices.search,{PaddingLeft=UDim.new(0,10),PaddingRight=UDim.new(0,8)})
prices.sort=button(window,258,75,114,31,"Valor ↓",raised)
prices.sort.Visible=false
prices.sort.TextSize=13
prices.count=text(prices.panel,12,258,95,30,"",13,ink,bold)
prices.sum=right(text(prices.panel,108,258,176,30,"",16,mint,bold))
prices.clear=button(prices.panel,293,260,79,26,"Vaciar",raised)
prices.clear.TextSize=12
for i=1,4 do
    local slot=button(prices.panel,10+(i-1)%2*184,292+math.floor((i-1)/2)*42,178,38,"",card)
    local name=text(slot,8,1,146,18,"",12,ink,bold)
    local amount=text(slot,8,19,146,17,"",11,mint)
    local remove=right(text(slot,153,4,17,30,"×",17,dim,bold))
    prices.slots[i]={button=slot,name=name,amount=amount,remove=remove}
    listen(slot.Activated,function()
        if prices.offer[i] then table.remove(prices.offer,i) prices.tray() end
    end)
end
function prices.tray()
    if notice==prices.limitMessage then
        notice=""
        noticeUntil=0
        put(footer,"")
    end
    local total=0
    for i,slot in ipairs(prices.slots) do
        local item=prices.offer[i]
        put(slot.name,item and item.name or "Espacio "..i)
        tint(slot.name,item and ink or dim)
        put(slot.amount,item and item.value or "Libre")
        tint(slot.amount,item and mint or dim)
        slot.remove.Visible=item~=nil
        slot.button.AutoButtonColor=item~=nil
        if item then total=total+item.weight end
    end
    prices.totalOffer=total
    put(prices.count,"Oferta  "..#prices.offer.."/4")
    local digits=string.format("%.0f",total):reverse():gsub("(%d%d%d)","%1."):reverse():gsub("^%.","")
    put(prices.sum,digits)
    prices.clear.AutoButtonColor=#prices.offer>0
    tint(prices.clear,#prices.offer>0 and ink or dim)
end
listen(prices.clear.Activated,function() table.clear(prices.offer) prices.tray() end)
prices.tray()
function prices.attach(r,item)
    if not r.hit then
        r.hit=new("TextButton",r.box,{Position=px(0,0),Size=px(355,44),Text="",BackgroundTransparency=1,BorderSizePixel=0})
        listen(r.hit.Activated,function()
            if page~=7 or not r.item or r.item.weight<=0 then return end
            if #prices.offer>=4 then
                message(prices.limitMessage)
                put(footer,notice)
                return
            end
            table.insert(prices.offer,r.item)
            prices.tray()
        end)
    end
    r.item=item
    r.hit.Visible=item.weight>0
end
function prices.poll(t,book)
    book=book or prices
    local feed=RS:FindFirstChild(book.key)
    if feed and feed:IsA("StringValue") then
        if feed.Value~=book.last then
            book.last=feed.Value
            local ok,v=pcall(function() return game:GetService("HttpService"):JSONDecode(feed.Value) end)
            if ok and type(v)=="table" and type(v.data)=="table" then
                book.data,book.total,book.fetched=v.data,v.total,v.fetched
                book.retryAt=v.retryAt or 0
                book.dirty=true
            end
        end
        return
    end
    if book.busy or t<book.retryAt then return end
    book.busy=true
    task.spawn(function()
        if not alive or not ((page==7 and prices.catalogs[prices.category]==book)
            or (book==prices and (page==2 or layers[2]))) then book.busy=false return end
        prices.read(function(url)
            if not alive then error("closed") end
            return game:HttpGet(url,true)
        end,book)
    end)
end
function prices.view(t)
    actions(nil,nil)
    local book=prices.catalogs[prices.category]
    prices.poll(t,book)
    prices.index()
    for i,tab in ipairs(prices.tabs) do
        tab.BackgroundColor3=i==prices.category and mint or card
        tint(tab,i==prices.category and bg or dim)
    end
    put(prices.sort,prices.alpha and "Nombre A–Z" or "Valor ↓")
    if book.dirty or book.lastAlpha~=prices.alpha then
        table.sort(book.data,function(a,b)
            if prices.alpha or a.weight==b.weight then return a.name<b.name end
            return a.weight>b.weight
        end)
        book.dirty=false
        book.lastAlpha=prices.alpha
    end
    local query=prices.search.Text:lower():match("^%s*(.-)%s*$")
    local n=0
    for _,item in ipairs(book.data) do
        local kind="Fruta física"
        if book.slug=="gamepasses" then
            kind=item.name=="Dark Blade" and "Arma" or item.name:find("Scrolls",1,true) and "Misceláneo" or "Pase"
        elseif book.slug=="skins" then kind="Aspecto especial" end
        if used<cfg.maxRows and (item.name:lower():find(query,1,true) or kind:lower():find(query,1,true)) then
            n=n+1
            local quote=book==prices and prices.lookup(item.name) or nil
            if not quote then
                for _,tier in ipairs(prices.tiers) do
                    if item.weight>=tier.min then quote={style=tier} break end
                end
            end
            row(item.name,kind..(item.weight>0 and "   ·   + Añadir a la oferta" or "   ·   Sin valor numérico"),
                item.value,quote and quote.style.accent or dim,quote)
            if quote and quote.style.edge>0 then tint(rows[used].title,quote.style.accent) end
            prices.attach(rows[used],item)
        end
    end
    if #book.data==0 then
        local pending=book.busy or t>=book.retryAt
        row(pending and "Consultando precios…" or "Sin datos de precios",
            pending and "Cargando la lista de Blox Fruits Values." or "Reintento automático",pending and "" or duration(book.retryAt-t),dim)
    elseif n==0 then
        row("Sin resultados","Busca por el nombre en inglés.","",dim)
    end
    if book.busy then return "Blox Fruits Values · Cargando…  "..#book.data.." de "..(book.total>0 and book.total or "…") end
    local partial=book.total==0 or #book.data<book.total
    local age=book.fetched and (" · hace "..math.max(0,math.floor((t-book.fetched)/60)).." min") or ""
    return "Blox Fruits Values · "..n.." resultados"..(partial and " · parcial" or "")..age
end
-- El panel solo registra tiempos. No se ejecutan transacciones.
do
    local panel=dock.clocks
    panel.controls=frame(window,10,103,362,93,bg,0)
    panel.controls.Visible=false
    panel.groups={dock.roll,dock.winter}
    for i,g in ipairs(panel.groups) do
        g.tab=button(panel.controls,(i-1)*184,0,178,32,g.id)
        g.tab.TextSize=12
    end
    local state=frame(panel.controls,0,39,362,51,card,9)
    panel.caption=text(state,10,3,342,20,"",13,mint,bold)
    panel.hint=text(state,10,24,342,23,"",11,dim)
    panel.board=button(screen,0,0,254,123,"",bg)
    panel.board.AnchorPoint=Vector2.new(.5,0)
    panel.board.Visible=false
    outline(panel.board)
    panel.values={}
    for i,name in ipairs({"Zioles · Normal","Zioles · Festivo","Fruta natural","Luna llena","Evento regalos"}) do
        text(panel.board,11,5+(i-1)*23,117,21,name,12,ink,bold)
        panel.values[i]=right(text(panel.board,128,5+(i-1)*23,115,21,"",12,dim,bold))
    end
    panel.toast=button(screen,0,0,280,32,"",bg)
    panel.toast.AnchorPoint=Vector2.new(.5,0)
    panel.toast.TextSize=12
    panel.toast.Visible=false
    outline(panel.toast)
    function panel.notify(label,seconds)
        if not alerts then return end
        panel.untilAt=now()+seconds
        put(panel.toast,label)
        tint(panel.toast,mint)
        panel.toast.Position=UDim2.new(.5,0,0,5)
        panel.toast.Visible=true
    end
    function panel.tick(t)
        if memory.dirty and not memory.queued and t>=(memory.retry or 0) then memory.flush() end
        for _,g in ipairs(panel.groups) do
            dock.roll.status(g,t)
            if g.armed and g.at and g.at<=t then
                g.armed=false
                panel.notify("Zioles · "..g.id.." · Listo ≈",9)
            end
        end
        if panel.toast.Visible and (not alerts or t>=(panel.untilAt or 0)) then panel.toast.Visible=false end
    end
    function panel.paint(t)
        panel.controls.Visible=page==8
        panel.board.Visible=panel.pinned and (not open or dock.folded)
        if not panel.board.Visible then return end
        -- Deja libre el centro donde aparecen las recompensas del juego.
        local wide=screen.AbsoluteSize.X>=1050
        panel.board.Position=UDim2.new(wide and 1 or .5,wide and -285 or 0,0,regional.badge.Visible and 76 or 40)
        local function set(i,v,src)
            local approx=src=="Manual" or src=="Estimado" or src=="Aviso ≈" or src=="Preliminar" or src=="Calendario ≈" or src=="Memoria ≈"
            if v=="Verificar" then v="Listo ≈" end
            if v=="Sin horario" then
                v=i<3 and "Ver en Zioles" or i==3 and "Sin aviso" or "Sin anuncio"
            end
            put(panel.values[i],(approx and v:find(":") and "≈ " or "")..v)
            tint(panel.values[i],colorOf(src))
        end
        set(1,dock.roll.status(dock.roll,t))
        set(2,dock.roll.status(dock.winter,t))
        set(3,clock("Fruit",t))
        local v,src,_,status=lunar(t)
        if status=="Luna llena activa" then v,src="Activa","Observado" end
        set(4,v,src)
        set(5,panel.gift(t))
    end
    function panel.view(t)
        local selected=panel.selected
        for _,g in ipairs(panel.groups) do
            local value=dock.roll.status(g,t)
            put(g.tab,g.id.." · "..(value=="Verificar" and "Listo ≈" or value))
            g.tab.BackgroundColor3=g==selected and mint or card
            tint(g.tab,g==selected and bg or dim)
        end
        local value,src,color=dock.roll.status(selected,t)
        hero("Giro "..selected.id:lower(),selected==dock.winter and "1 h · 250 dulces" or "2 h · Fruta aleatoria",value=="Verificar" and "Listo ≈" or value,src,color)
        actions(nil,panel.pinned and "Quitar 5 relojes" or "Fijar 5 relojes")
        local a,b
        if src=="Servidor" then
            a,b="Hora personal del servidor","Sincronización automática del giro "..selected.id:lower().."."
        elseif not selected.at then
            a="Aún falta el aviso de Zioles"
            b=selected==dock.winter and "Se registra al aparecer el aviso del giro festivo." or "Consulta Fruta aleatoria. El saludo no incluye tu tiempo."
        elseif value=="Verificar" then
            a,b="Espera cumplida según el último aviso","El siguiente giro confirmado reiniciará este reloj."
        elseif src=="Memoria ≈" then
            a,b="Tiempo recuperado en este equipo","El reloj descontó el tiempo que estuviste fuera."
        elseif src=="Aviso ≈" then
            a,b="Tiempo leído en pantalla","Si el aviso solo indica minutos, el final es aproximado."
        else
            a,b="Giro detectado · estimación","El próximo aviso ajustará la cuenta regresiva."
        end
        put(panel.caption,a) put(panel.hint,b)
        tint(panel.caption,src=="Sin datos" and sky or color)
        return "Atlas 5.8 · "..memory.label.." · ≈ indica una estimación."
    end
end
dock.screens={dock.home,function(t) return mapPage(false,t,true) end,dock.moonPage,dock.eventsPage,dock.shopPage,function(t) return mapPage(true,t,true) end,prices.view,dock.clocks.view}
dock.lastWarn={}
regional.badge=button(screen,0,0,298,32,"",bg)
regional.badge.AnchorPoint=Vector2.new(.5,0)
regional.badge.TextSize=12
regional.badge.Visible=false
outline(regional.badge)
local function paint()
    local t=now()
    if indexStarted and not layers[6] and (page~=6 or dock.folded) then endIndex() end
    shown,used=0,0
    for i,b in ipairs(tabs) do
        local isLayer=layers[i]~=nil
        local lit=layers[i] or (not isLayer and page==i) or i==9 and dock.nav.running
        b.BackgroundColor3=lit and (i==2 and mint or purple) or card
        b.TextColor3=lit and bg or dim
        if isLayer then
            put(more[i],page==i and "−" or "+")
            more[i].BackgroundColor3=page==i and hex("52448B") or raised
            if not layers[i] then put(b,tabNames[i]) end
        end
    end
    if layers[2] and (page~=2 or dock.folded) then mapPage(false,t,false) end
    if layers[6] and (page~=6 or dock.folded) then mapPage(true,t,false) end
    lunarBadge.Visible=pinned and not dock.clocks.pinned and (not open or dock.folded)
    if lunarBadge.Visible then
        local value,src=lunar(t)
        put(lunarBadge,"Luna llena · "..value.." · "..src)
        tint(lunarBadge,colorOf(src))
    end
    local key=raid()
    regional.badge.Visible=regional.pinned and key~=nil and (not open or dock.folded)
    if regional.badge.Visible then
        local v,src=clock(key,t)
        regional.badge.Position=UDim2.new(.5,0,0,lunarBadge.Visible and 76 or 40)
        put(regional.badge,names[key].." · "..v.." · "..src)
        tint(regional.badge,colorOf(src))
    end
    dock.clocks.paint(t)
    if dock.nav.controls then dock.nav.controls.Visible=page==9 end
    if not open or dock.folded then clearPins() return end
    list.Visible=page~=8 and page~=9
    block.Visible=page~=7
    prices.panel.Visible=page==7
    footer.Position=px(12,page==7 and 375 or 230)
    prices.search.Visible=page==7
    prices.sort.Visible=page==7
    measure(t)
    put(heading,page==1 and "Resumen" or tabNames[page])
    put(ecoBtn,eco and "Ahorro" or "Normal")
    put(seaBtn,(seaOverride==0 and "Auto · " or "").."Mar "..tostring(sea() or "?"))
    if page~=5 then
        for _,b in ipairs(market.buttons) do b.Visible=false end
    end
    local hint=dock.screens[page](t)
    clearPins()
    local controls=page==5 or actionA.Visible or actionB.Visible
    list.Position=px(10,page==7 and 112 or 102)
    list.Size=px(362,page==7 and 140 or controls and 94 or 124)
    if actionA.Visible then actionA.Size=px(actionB.Visible and 178 or 362,26) end
    if actionB.Visible then
        actionB.Position=px(actionA.Visible and 194 or 10,202)
        actionB.Size=px(actionA.Visible and 178 or 362,26)
    end
    for i=used+1,#rows do rows[i].box.Visible=false end
    local height=math.max(0,used*48-4)
    if list.CanvasSize.Y.Offset~=height then list.CanvasSize=px(0,height) end
    local k=raid()
    if k and alerts and (page==1 or page==4) then
        local v,src,stamp=clock(k,t)
        if stamp and stamp-t<=cfg.warnBefore and dock.lastWarn[k]~=stamp then
            message(names[k].." · "..src.." · "..v)
            dock.lastWarn[k]=stamp
        end
    end
    put(footer,noticeUntil>t and notice or hint)
    tint(footer,noticeUntil>t and mint or dim)
end
dock.running=false
function dock.activeUI() return alive and (open and not dock.folded or pinned or regional.pinned or dock.clocks.pinned or layers[2] or layers[6]) end
local function refresh()
    if not alive then return end
    local ok,err=pcall(paint)
    if not ok then
        put(footer,"No se pudo actualizar esta vista. Consulta la consola.")
        warn("Fruit Atlas: "..tostring(err))
    end
end
local function update()
    refresh()
    if dock.running or not dock.activeUI() then return end
    dock.running=true
    task.spawn(function()
        while dock.activeUI() do
            local maps=layers[2] or layers[6] or page==2 or page==6
            task.wait(eco and cfg.eco or (maps and cfg.normal or 1))
            if not screen.Parent then cleanup() break end
            if dock.activeUI() then refresh() end
        end
        dock.running=false
    end)
end
function dock.setPicking(value)
    picking=value
    if dock.pickLink then dock.pickLink:Disconnect() dock.pickLink=nil end
    if value then
        dock.pickLink=game:GetService("UserInputService").InputBegan:Connect(dock.pickGift)
    end
end
table.insert(links,{Disconnect=function() dock.setPicking(false) end})
local function choose(n)
    dock.setPicking(false)
    if page==7 and prices.search:IsFocused() then prices.search:ReleaseFocus() end
    page=page==n and 0 or n
    resize()
    open=page~=0
    window.Visible=open and not dock.folded
    for _,b in ipairs(market.buttons) do b.Visible=false end
    pending,noticeUntil=nil,0
    list.CanvasPosition=Vector2.new(0,0)
    update()
end
function dock.switchLayer(i)

    if i==6 and not layers[i] then longFrames,maxDt=0,0 end
    layers[i]=not layers[i]
    update()
end
function dock.foldMenu(hidden)
    if hidden then dock.setPicking(false) end
    if hidden and page==7 and prices.search:IsFocused() then prices.search:ReleaseFocus() end
    dock.folded=hidden
    bar.Visible=not hidden
    dock.off.Visible=not hidden
    dock.pause.Visible=not hidden
    window.Visible=open and not hidden
    put(fold,hidden and "‹  Atlas" or "Atlas  ›")
    fold.BackgroundColor3=hidden and (layers[2] or layers[6] or pinned or regional.pinned or dock.clocks.pinned or dock.nav.running) and hex("275453") or bg
    update()
end
listen(fold.Activated,function() dock.foldMenu(not dock.folded) end)
do
    local p=dock.clocks
    local function showClocks()
        p.toast.Visible=false
        if dock.folded then dock.foldMenu(false) end
        if page~=8 then choose(8) end
    end
    listen(p.board.Activated,showClocks)
    listen(p.toast.Activated,showClocks)
    for _,g in ipairs(p.groups) do
        listen(g.tab.Activated,function()
            p.selected=g
            noticeUntil=0
            refresh()
        end)
    end
end
listen(regional.badge.Activated,function()
    if dock.folded then dock.foldMenu(false) end
    if page~=4 then choose(4) end
end)
listen(prices.search:GetPropertyChangedSignal("Text"),function()
    if page==7 then list.CanvasPosition=Vector2.new(0,0) refresh() end
end)
for i,tab in ipairs(prices.tabs) do
    listen(tab.Activated,function()
        if prices.category==i then return end
        prices.category=i
        prices.search.PlaceholderText=({"Buscar fruta…","Buscar pase, arma u objeto…","Buscar aspecto…"})[i]
        prices.search.Text=""
        list.CanvasPosition=Vector2.new(0,0)
        refresh()
    end)
end
listen(prices.sort.Activated,function()
    prices.alpha=not prices.alpha
    prices.dirty=true
    list.CanvasPosition=Vector2.new(0,0)
    refresh()
end)
listen(lunarBadge.Activated,function()
    if dock.folded then dock.foldMenu(false) end
    if page~=3 then choose(3) end
end)
listen(close.Activated,function() choose(0) end)
for i,b in ipairs(tabs) do
    if layers[i]~=nil then
        listen(b.Activated,function() dock.switchLayer(i) end)
        listen(more[i].Activated,function() choose(i) end)
    else
        listen(b.Activated,function() choose(i) end)
    end
end
listen(ecoBtn.Activated,function() eco=not eco update() end)
for i,b in ipairs(market.buttons) do
    listen(b.Activated,function()
        if page~=5 then return end
        market.selected=i
        list.CanvasPosition=Vector2.new(0,0)
        noticeUntil=0
        update()
    end)
end
listen(seaBtn.Activated,function()
    seaOverride=(seaOverride+1)%4
    pending=nil
    update()
end)
listen(actionA.Activated,function()
    if page==1 then sync("Fruit")
    elseif page==2 then filter=filter%#filters+1 list.CanvasPosition=Vector2.new(0,0)
    elseif page==3 then pinned=not pinned
    elseif page==4 then regional.pinned=not regional.pinned
    elseif page==9 then
        -- Un botón de parada desactualizado nunca debe arrancar de nuevo el barco.
        if dock.nav.running or not actionA.Text:find("Detener",1,true) then dock.nav.toggle() end
    elseif page==6 then layers[6]=not layers[6] end
    update()
end)
listen(actionB.Activated,function()
    if page==6 then dock.setPicking(not picking) noticeUntil=0
    elseif page==3 then setNight()
    elseif page==2 then layers[2]=not layers[2]
    elseif page==8 then
        dock.clocks.pinned=not dock.clocks.pinned
        memory.put("Pin",dock.clocks.pinned and 1 or nil)
    elseif page==9 then
        if dock.nav.running then dock.nav.stop() else dock.nav.mark() end
    else alerts=not alerts if not alerts then noticeUntil=0 end end
    update()
end)
-- Piloto por asiento o controles locales de movimiento. Sin programa auxiliar.
function dock.nav.install()
    local n=dock.nav
    local run=game:GetService("RunService")
    local keys=game:GetService("UserInputService")
    local red=hex("FF817D")
    local modes={"Patrulla","Círculo","Recto","Explorar","Regreso","Buscar"}
    local targets={"Dungeon","Isla Kitsune","Prehistórica"}
    local selected=previous and previous.selected or {true,false,false}
    n.selected=selected
    local choices={}
    local ranges={600,1200,2400,4800}
    local levelNames={"Peligro 2","Peligro 3","Peligro 4","Peligro 5","Peligro 6"}
    local eventsByName={
        ["dungeon"]=1,["sea dungeon"]=1,["mazmorra"]=1,["mazmorra marina"]=1,
        ["kitsune island"]=2,["isla kitsune"]=2,["isla de kitsune"]=2,
        ["prehistoric island"]=3,["isla prehistorica"]=3,
    }
    local entrances={}
    for _,kind in ipairs({"skyward","demonic","crystal","burning"}) do
        -- Demonic Entrance observado en pantalla. Las otras variantes son alias.
        eventsByName[kind.." entrance"]=1
        entrances[kind.." entrance"]=kind:sub(1,1):upper()..kind:sub(2).." Entrance"
        eventsByName[kind.." dungeon"]=1
        eventsByName[kind.." lair"]=1
    end
    local function identify(line)
        local name=line:gsub("%s*%[lv.*$",""):gsub("%s*%[nv.*$","")
        return eventsByName[name],entrances[name]
    end
    n.mode,n.range,n.level=6,2,5
    if previous then
        n.mode,n.range,n.level=previous.searchVersion and previous.mode or 6,previous.range,previous.level
        n.base,n.manual,n.useKeys=previous.base,previous.manual,previous.useKeys
    end
    n.reason="Se detiene al detectar cualquier objetivo marcado."
    n.controls=frame(window,10,102,362,94,bg,0)
    n.controls.Visible=false
    local modeBtn=button(n.controls,0,0,178,29,"")
    local targetBtn=button(n.controls,184,0,178,29,"")
    local rangeBtn=button(n.controls,0,34,115,27,"")
    local levelBtn=button(n.controls,120,34,117,27,"")
    local driverBtn=button(n.controls,242,34,120,27,"")
    driverBtn.Name="Motor"
    for _,b in ipairs({modeBtn,targetBtn,rangeBtn,levelBtn,driverBtn}) do b.TextSize=12 end
    targetBtn.Name="AllTargets"
    for i,name in ipairs(targets) do
        local b=button(n.controls,(i-1)*122,66,118,27,name)
        b.Name="Target"..i
        b.TextSize=12
        choices[i]=b
    end
    n.halt=button(screen,0,0,224,31,"",hex("8B3045"))
    n.halt.AnchorPoint=Vector2.new(.5,0)
    n.halt.TextSize=12
    n.halt.Visible=false
    n.halt.ZIndex=20
    outline(n.halt)
    n.halt.AutoButtonColor=false
    local held={}
    local function supportsKeys()
        return type(keypress)=="function" and type(keyrelease)=="function" and keys.WindowFocusReleased~=nil
    end
    local function canDrive()
        local focus=isrbxactive or iswindowactive or isgameactive
        if type(focus)=="function" and not focus() then return false end
        return not keys:GetFocusedTextBox()
    end
    local function changeKey(k,down)
        if (held[k]==true)==down then return true end
        if down then held[k]=true end
        local ok,value=pcall(down and keypress or keyrelease,k)
        if not ok or value==false then return false end
        if not down then held[k]=nil end
        return true
    end
    local function release()
        for _,key in ipairs({87,65,68}) do
            if held[key] and not changeKey(key,false) then changeKey(key,false) end
        end
        return next(held)==nil
    end
    local function drive(dir)
        if not n.running or not canDrive() then return false end
        if n.releaseUntil then
            if now()<n.releaseUntil then return release() end
            n.releaseUntil=nil
        end
        return (dir==1 or changeKey(65,false)) and (dir==3 or changeKey(68,false))
            and changeKey(87,true) and n.running
            and (dir~=1 or changeKey(65,true)) and (dir~=3 or changeKey(68,true))
    end
    local function dash()
        n.halt.Position=UDim2.new(.5,0,0,screen.AbsoluteSize.X<500 and 39 or 5)
        if n.running then put(n.halt,(n.manual and "FIN GUÍA" or "PARAR").."  ·  "..(n.hint or modes[n.mode])) end
    end
    listen(screen:GetPropertyChangedSignal("AbsoluteSize"),dash)
    local function station(allowGuide)
        local char=player.Character
        local h=char and char:FindFirstChildOfClass("Humanoid")
        if not h or h.Health<=0 then return end
        local seat=h.SeatPart
        if seat and seat.Parent and seat:IsDescendantOf(workspace)
            and (seat:IsA("VehicleSeat") or seat:IsA("Seat")) and seat.Occupant==h then
            return seat,h
        end
        if allowGuide then
            -- Guía a pie o en barcos con timón propio: solo se muestra el rumbo.
            local root=char:FindFirstChild("HumanoidRootPart")
            if root then return root,h end
        end
    end
    -- Solo se leen rótulos visibles. No se recorren objetos de Workspace.
    function n.index(o,raw)
        n.labels[o]=nil
        if not raw or #raw>180 or not o:IsA("TextLabel") then return end
        local s=raw:lower()
        if s:find("barco",1,true) or s:find("boat",1,true) or s:find("ship ",1,true) or s:find("peligro",1,true)
            or s:find("danger",1,true) or s=="????" or s:match("^[0-6]$") or s:find("%d%s*/%s*%d") then
            n.labels[o]=true
        elseif s:find("island") or s:find("isla") or s:find("dungeon") or s:find("mazmorra") or s:find("lair") or s:find("entrance",1,true) then
            n.labels[o]=true
            if n.running and n.readTarget and not n.pending then
                n.pending,n.pendingTitle=n.readTarget(o,visibleBanner(o,"sea"))
            end
        end
    end
    local function related(o,pattern)
        for i=1,4 do
            if not o or o==gui then return false end
            if o.Name:lower():find(pattern,1,true) then return true end
            o=o.Parent
        end
        return false
    end
    local function hit(k)
        return k and selected[k]
    end
    function n.readTarget(o,line)
        if not line then return end
        local k,title=identify(line)
        if not hit(k) then return end
        local parent=o
        while parent and parent~=gui do
            local key=parent.Name:lower()
            if key:find("shop",1,true) or key:find("inventory",1,true)
                or key:find("menu",1,true) or key:find("store",1,true) then return end
            parent=parent.Parent
        end
        return k,title
    end
    local function arrived(k,title)
        n.stop("Objetivo · "..targets[k]..(title and " · "..title or ""))
    end
    local function sense(seat)
        local hull=seat and seat.Name~="HumanoidRootPart" and seat:FindFirstAncestorOfClass("Model") or nil
        local zone=tonumber(field(seat,"SeaDangerLevel") or field(player,"SeaDangerLevel"))
        local hp=tonumber(field(hull,"BoatHealth") or field(hull,"Health") or field(seat,"BoatHealth"))
        local max=tonumber(field(hull,"MaxBoatHealth") or field(hull,"MaxHealth") or field(seat,"MaxBoatHealth"))
        local ratio=hp and max and max>0 and hp/max or nil
        local found,detail
        for o in pairs(n.labels) do
            local line=visibleBanner(o,"sea")
            if line then
                if not zone then
                    zone=tonumber(line:match("peligro[^%d]*([0-6])%f[%D]") or line:match("danger[^%d]*([0-6])%f[%D]"))
                    if not zone and (related(o,"danger") or related(o,"compass")) then
                        zone=line=="????" and 6 or tonumber(line:match("^([0-6])$"))
                    end
                end
                if not ratio then
                    local prefix,a,b=line:gsub(",",""):match("^(.-)%s*(%d+)%s*/%s*(%d+)$")
                    if prefix and tonumber(b)>0 then
                        prefix=prefix:gsub(":$","")
                        -- El daño de un barco enemigo no corresponde a nuestro casco.
                        if prefix=="barco" or prefix=="boat" or prefix=="ship"
                            or prefix=="" and (related(o,"boathealth") or related(o,"shiphealth") or related(o,"boathud")) then
                            ratio=tonumber(a)/tonumber(b)
                        end
                    end
                end
                local k,title=n.readTarget(o,line)
                if k and (not found or title) then found,detail=k,title end
            end
        end
        n.zone,n.hp=zone,ratio
        return found,detail
    end
    local function preview()
        local seat,h=station(false)
        sense(seat)
        -- La barra de vida da contexto, nunca permiso para controlar un vehículo.
        if not seat and (n.hp or n.manual) then seat,h=station(true) end
        return seat,h
    end
    local function distance(a,b)
        return math.sqrt((a.X-b.X)^2+(a.Z-b.Z)^2)
    end
    local function vec(angle,len)
        return Vector3.new(math.sin(angle)*len,0,-math.cos(angle)*len)
    end
    local function bearing(v) return math.atan2(v.X,-v.Z) end
    local function wrap(a) return (a+math.pi)%(2*math.pi)-math.pi end
    -- Confirmar el cambio de zona en varias lecturas antes de invertir el rumbo.
    local function deeper(p,t)
        local z=n.zone
        if not z or z<0 or z>6 then n.candidate=nil return end
        if n.candidate~=z then n.candidate,n.since=z,t return end
        if t-n.since<.65 then return end
        if not n.bestZone or z>=n.bestZone then
            n.bestZone,n.deepPoint,n.returning=z,p,false
        elseif not n.returning and n.deepPoint and distance(p,n.deepPoint)>45 then
            n.returning=true
            n.course=bearing(n.deepPoint-p)
            n.anchor,n.leg,n.scanCourse=p,0,nil
            n.prefer=1
        end
    end
    local function checkMotion(p,t)
        if distance(p,n.lastPos)>5 then
            n.lastPos,n.moved,n.retries=p,t,0
            n.retryAt=t+1.25
        end
        if not n.keysMode then
            if t-n.moved>=4 then return "Sin avance · Prueba Teclas" end
            return
        end
        if keys.IsKeyDown and held[87] and keys:IsKeyDown(Enum.KeyCode.W) then
            n.sawW=true
        end
        if t-n.moved>=6 then
            if not n.sawW then return "Sin avance · W sin confirmar en Roblox" end
            return "Sin avance · W recibida, barco inmóvil"
        end
        -- Si se perdió el inicio, soltar antes de repetir. No insistir contra un bloqueo.
        if t>=n.retryAt and n.retries<2 and not n.bypass and not n.sawW and not n.progress then
            n.retries+=1
            n.retryAt=t+1.6
            n.releaseUntil=t+.12
        end
    end
    local function neutral()
        local seat=n.seat
        if not seat or n.guide then return end
        pcall(function()
            if seat.Parent and (not seat.Occupant or seat.Occupant==n.human) then
                seat.ThrottleFloat=0
                seat.SteerFloat=0
            end
        end)
    end
    function n.stop(why,silent)
        if n.conn then n.conn:Disconnect() n.conn=nil end
        if n.inputs then clear(n.inputs) end
        neutral()
        n.running=false
        if not release() then why="Suelta W, A y D manualmente" end
        n.power,n.turn=0,0
        n.seat,n.human,n.params=nil,nil,nil
        n.reason=why or "Control manual"
        n.stopPos=n.reason:find("Sin avance",1,true) and n.lastPos or nil
        n.halt.Visible=false
        if silent and alive and page==9 then
            put(actionA,n.manual and "Iniciar guía" or "Iniciar autónomo")
            put(actionB,"Fijar base")
        end
        if not silent and alive then
            message(n.reason)
            if not open or dock.folded or page~=9 then dock.clocks.notify(n.reason,5) end
            refresh()
        end
    end
    table.insert(links,{Disconnect=function() n.stop(nil,true) end})
    function n.arrival(name)
        if not n.running then return end
        local k,title=identify(dock.roll.clean(name))
        if hit(k) then arrived(k,title) end
    end
    function n.mark()
        if n.running then return end
        local seat=preview()
        if not seat then message("Siéntate en el timón para fijar el punto de regreso.") return end
        n.base=seat.Position
        message("Punto de regreso guardado en esta partida.")
    end
    -- Los recorridos conservan el rumbo inicial y trabajan en el plano del mar.
    local function route(p)
        local len=ranges[n.range]
        local d=distance(p,n.start)
        if n.mode==5 then
            local home=distance(p,n.base)
            if home<=math.max(30,n.speed*.55) then return nil,"Llegaste a la base" end
            return bearing(n.base-p),home
        end
        if n.mode==6 then
            -- Mantener el rumbo de salida. La distancia solo mide tramos.
            local leg=distance(p,n.anchor)
            if leg>=len then
                n.anchor=p
                n.leg+=1
                leg=0
                if not n.bypass then n.scanCourse=nil end
            end
            return n.scanCourse or n.course,len-leg
        end
        if d>len+math.max(240,len*.35) then return nil,"Límite de recorrido" end
        if n.mode==4 then
            local desired=n.level+1
            if not n.center then
                if n.zone==desired then
                    n.radius=math.min(180,len*.18)
                    n.center=p+vec(n.course+math.pi/2,n.radius)
                    n.start=p
                elseif n.zone and n.zone>desired then
                    return nil,"Estás por encima del peligro "..desired
                elseif d>=len-15 then return nil,"Fin de exploración" end
            end
            if n.center and n.zone and n.zone~=desired then
                if not n.returnAt then n.returnAt=now() end
                if now()-n.returnAt>18 then return nil,"No se recuperó la zona" end
                return bearing(n.start-p),d
            elseif n.zone==desired then
                n.returnAt=nil
            end
        end
        if n.center then
            local delta=p-n.center
            local r=distance(p,n.center)
            local tangent=bearing(delta)+math.pi/2
            return tangent+math.atan2(r-n.radius,math.max(32,n.radius*.35)),r
        end
        if n.mode==1 then
            local goal=n.back and n.start or n.finish
            if distance(p,goal)<math.max(45,n.speed*.8) then
                n.back=not n.back
                n.prefer=n.back and 1 or -1
                goal=n.back and n.start or n.finish
            end
            return bearing(goal-p),distance(p,goal)
        end
        if d>=len-15 then return nil,"Fin de recorrido" end
        return bearing(n.finish-p),distance(p,n.finish)
    end
    -- Tres sondas en mar abierto. Examinar pasos laterales solo ante obstáculos.
    -- Una pared extensa en P6 puede ser un límite. Confirmar el plano en tres
    -- puntos separados y volver a medirlo por el costado durante la maniobra.
    local function coast(p,head,t)
        if n.zone~=6 then n.wall=nil return end
        if t<n.wallCheck then return end
        n.wallCheck=t+.32
        local speed=math.min(n.speed,340)
        local margin=math.max(180,speed*1.35)
        local reach=margin+math.max(240,speed*1.85)
        local function plane(angle)
            local line=vec(angle,reach)
            local hit=workspace:Raycast(p,line,n.params)
            if not hit or not hit.Normal or math.abs(hit.Normal.Y)>.12 then return end
            local inward=bearing(hit.Normal)
            local gap=-math.cos(angle-inward)*hit.Distance
            if gap<20 then return end
            local across=vec(inward+math.pi/2,160)
            for _,from in ipairs({p-across,p+across}) do
                local test=workspace:Raycast(from,vec(inward+math.pi,reach),n.params)
                if not test or not test.Normal or math.abs(test.Normal.Y)>.12
                    or math.abs(wrap(bearing(test.Normal)-inward))>.06
                    or math.abs(test.Distance-gap)>8 then return end
            end
            return inward,gap
        end
        local normal,gap=plane(head)
        if not normal and n.wall then normal,gap=plane(n.wall.normal+math.pi) end
        if not normal and not n.wall then
            normal,gap=plane(head+n.sideCheck*math.pi/2)
            n.sideCheck=-n.sideCheck
            if gap and gap>margin*1.4 then return end
        end
        if not normal then
            if n.wall and t-n.wall.at>1.2 then
                n.course=n.wall.along
                n.wall=nil
            end
            return
        end
        local along=normal+math.pi/2
        if n.wall and math.abs(wrap(n.wall.normal-normal))<.12 then
            along=n.wall.along
        elseif n.wall and math.abs(math.cos(n.wall.normal-normal))<.25 then
            if math.cos(along-n.wall.normal)<0 then along=along+math.pi end
        elseif math.cos(head-along)<0 then along=along+math.pi end
        n.wall={normal=normal,along=wrap(along),at=t,gap=gap}
        local offset=math.clamp((gap-margin)/margin,-.65,.32)
        n.course=wrap(along+(math.sin(along-normal)>0 and offset or -offset))
    end
    local function avoid(p,head,t)
        local search=n.mode==6
        -- Un salto de posición no debe convertir todo el horizonte en zona de frenado.
        local speed=math.min(n.speed,search and 340 or 220)
        local limit=math.clamp(50+speed*(search and 2.6 or 1.6),70,search and 850 or 260)
        local side=vec(head+math.pi/2,9)
        local function probe(from,angle)
            local skip=n.avatarGuide and 24 or 0
            local start=from+vec(angle,skip)
            local line=vec(angle,limit-skip)
            local ray=workspace:Raycast(start,line,n.params)
            -- Confirmar las superficies casi horizontales a una segunda altura.
            -- Un obstáculo muy próximo conserva prioridad aunque sea bajo.
            if search and ray and ray.Normal and ray.Normal.Y>.97
                and ray.Distance+skip>math.max(34,speed*.33) then
                ray=workspace:Raycast(start+Vector3.new(0,2,0),line,n.params)
            end
            return ray and ray.Distance+skip or math.huge,ray and ray.Instance
        end
        local a,la=probe(p-side,head)
        local b,lb=probe(p,head)
        local c,lc=probe(p+side,head)
        local closest=math.min(a,b,c)
        local brake=math.max(n.avatarGuide and 34 or 15,speed*.33)
        local function blocked(reason)
            local part=closest==b and lb or closest==a and la or lc
            local detail=part and (" · "..tostring(math.floor(closest)).." st · "..part.Name:sub(1,28)) or ""
            return 0,reason..detail
        end
        if b<brake or a<brake and c<brake or not search and closest<brake then
            return blocked("Obstáculo cercano")
        end
        if closest<=limit then
            local left,right=probe(p,head-.82),probe(p,head+.82)
            local safe=math.max(n.avatarGuide and 38 or 0,limit*.40)
            if search then
                -- Buscar primero un desvío suave con espacio para ambos bordes del casco.
                local function lane(angle)
                    local edge=vec(angle+math.pi/2,9)
                    return math.min(probe(p-edge,angle),probe(p,angle),(probe(p+edge,angle)))
                end
                for _,angle in ipairs({.12,.26,.48,.82}) do
                    left,right=lane(head-angle),lane(head+angle)
                    if a<brake then left=0 end
                    if c<brake then right=0 end
                    if math.max(left,right)>=limit then break end
                end
                if n.wall and closest>brake and math.abs(closest*math.cos(head-n.wall.normal)+n.wall.gap)<12 then
                    local toward=wrap(n.course-head)
                    if math.abs(toward)>.1 and (toward>0 and right or left)>=safe then
                        n.bypass,n.scanCourse,n.evade=nil,nil,nil
                        return
                    end
                end
            end
            if math.max(left,right)<safe then return blocked("Paso bloqueado") end
            if not n.evade or t>=n.avoidUntil or (n.evade==1 and right or left)<safe then
                n.evade=(right>left or right==left and a<c) and 1 or -1
                n.avoidUntil=t+1.25
            end
            if search then
                if not n.bypass then n.bypass=head n.bypassAt=t end
                if t-n.bypassAt>5 or math.abs(wrap(head-n.bypass))>2.4 then
                    return blocked("Sin salida segura")
                end
                n.clearAt=nil
            end
            return n.evade
        end
        if search and n.bypass then
            n.clearAt=n.clearAt or t
            if t-n.clearAt>=.6 then
                n.bypass,n.clearAt,n.bypassAt=nil,nil,nil
                n.scanCourse=nil
            end
        end
        n.evade=nil
    end
    local function step()
        -- El rótulo puede desaparecer entre dos lecturas del casco.
        if n.pending and hit(n.pending) then arrived(n.pending,n.pendingTitle) return end
        local seat,h=station(n.guide)
        if not alive or not screen.Parent or seat~=n.seat or h~=n.human then n.stop("Sin timón") return end
        local t=now()
        if t>=n.nextPlan then
            n.nextPlan=t+(eco and .2 or .12)
            local p=seat.Position
            local heading=bearing(seat.CFrame.LookVector)
            local speed=seat.AssemblyLinearVelocity
            n.speed=math.sqrt(speed.X^2+speed.Z^2)
            if n.keysMode then
                -- En timones personalizados el personaje puede mirar hacia otro lado.
                -- Medir el desplazamiento horizontal y usarlo como rumbo real.
                local delta=p-n.samplePos
                local travel=distance(p,n.samplePos)
                if travel>=2 then
                    n.bearing=bearing(delta)
                    n.speed=travel/math.max(.05,t-n.sampleAt)
                    n.samplePos,n.sampleAt=p,t
                    if not n.progress and distance(p,n.start)>5 then
                        n.progress=true
                        if n.avatarGuide and n.mode~=5 then
                            n.course=n.bearing
                            n.finish=n.start+vec(n.course,ranges[n.range])
                            if n.mode==2 then n.center=n.start+vec(n.course+math.pi/2,n.radius) end
                        end
                    end
                end
                heading=n.bearing or heading
                if n.mode~=6 and t-n.departure>=600 then n.stop("Fin de los 10 minutos") return end
            end
            if t>=n.nextSense then
                n.nextSense=t+.35
                local found,title=sense(seat)
                if found then arrived(found,title) return end
                if n.hp and n.hp<=.30 then n.stop("Casco al 30 % o menos") return end
                if n.keysMode and not n.hp then n.stop("Se perdió la barra del barco") return end
                if not n.guide or n.keysMode then
                    local fault=checkMotion(p,t)
                    if fault then n.stop(fault) return end
                    if n.mode==6 and (not n.keysMode or n.progress) then deeper(p,t) end
                end
            end
            if n.mode==6 and (not n.keysMode or n.progress) then coast(p,heading,t) end
            local aim,dist
            if n.keysMode and not n.progress and n.mode~=5 and not (n.mode==4 and n.zone and n.zone>n.level+1) then
                aim,dist=heading,ranges[n.range]
            else
                aim,dist=route(p)
            end
            if not aim then n.stop(dist) return end
            local err=wrap(aim-heading)
            -- Mantener el lado de giro al invertir la ruta aunque el rumbo cruce ±180°.
            if math.abs(err)>2.55 then
                n.turnSide=n.turnSide or n.prefer or (err>0 and 1 or -1)
                err=math.abs(err)*n.turnSide
            else
                n.turnSide,n.prefer=nil,nil
            end
            local detour,why
            -- Sin referencia del casco, la propia cubierta puede bloquear las sondas.
            if not n.avatarGuide or n.keysMode and n.progress and n.mode==6 then
                detour,why=avoid(p,heading,t)
                if detour and not why and n.mode==6 then
                    -- Tras librar el obstáculo, mantener el rumbo brevemente.
                    n.scanCourse=heading
                end
                if n.clearAt and n.bypass and not detour then err=0 end
            end
            if why then n.stop(why) return end
            if detour then err=detour*1.1 end
            if (not n.guide or n.keysMode and n.progress) and math.abs(err)>.85 then
                if not n.turnStart or math.abs(wrap(heading-n.oldHeading))>.14 then
                    n.turnStart,n.oldHeading=t,heading
                elseif t-n.turnStart>=3 then n.stop("Timón sin respuesta") return end
            else n.turnStart=nil end
            n.turn=math.clamp(err*1.75,-1,1)
            n.power=detour and .32 or math.abs(err)>1 and .42 or math.abs(err)>.4 and .64 or .90
            if n.mode==5 and dist<120 then n.power=math.min(n.power,.30) end
            local steer=math.abs(err)<.10 and "Recto" or err>0 and "Derecha" or "Izquierda"
            n.lamp=steer=="Recto" and 2 or err>0 and 3 or 1
            n.hint=detour and ("Evitar · "..steer) or (steer.." · "..math.floor(dist).." st")
            n.state=detour and "Esquivando" or n.returnAt and "Volviendo a la zona" or n.center and "En círculo" or modes[n.mode]
            if n.mode==6 and not detour then
                n.state=n.returning and "Recuperando zona" or n.zone==6 and "Explorando · P6" or "Rumbo a P6"
                if n.wall then n.state="Posible borde · "..math.floor(n.wall.gap).." st" end
            end
            if n.keysMode and not n.progress then
                n.state="Midiendo avance"
                n.hint=n.sawW and "W recibida" or "Intento "..(n.retries+1).."/3"
            end
            dash()
        end
        if n.keysMode then
            if not drive(n.lamp) then n.stop("Control interrumpido · Revisa el foco o el chat") end
        elseif not n.guide then
            seat.ThrottleFloat=n.power
            seat.SteerFloat=n.turn
        end
    end
    function n.toggle()
        if n.running then n.stop("Control manual") return end
        local seat,h=preview()
        if not seat then message("Siéntate en el timón antes de iniciar.") return end
        if n.mode==6 and not (selected[1] or selected[2] or selected[3]) then message("Marca un objetivo para buscar.") return end
        if n.mode==5 and not n.base then message("Primero fija el punto de regreso.") return end
        if not run.PreSimulation then message("Navegación no disponible en este cliente.") return end
        local params=RaycastParams.new()
        params.FilterType=Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances=seat.Name=="HumanoidRootPart" and {player.Character}
            or {player.Character,seat:FindFirstAncestorOfClass("Model") or seat}
        params.IgnoreWater=true
        params.RespectCanCollide=true
        n.params=params
        n.keysMode=not n.manual and (n.useKeys==true or not seat:IsA("VehicleSeat"))
        if n.keysMode and not supportsKeys() then message("Teclas no disponibles · Selecciona Guía") return end
        if n.keysMode and not n.hp then message("Falta la barra de vida del barco") return end
        if n.keysMode then
            local ok,ready=pcall(canDrive)
            if not ok or not ready then message("Activa Roblox y cierra el chat") return end
            if n.hp<=.30 then message("Casco al 30 % o menos") return end
        end
        n.guide=n.manual or n.keysMode
        n.avatarGuide=seat.Name=="HumanoidRootPart"
        n.start=seat.Position
        n.anchor,n.leg,n.scanCourse=n.start,0,nil
        n.bypass,n.clearAt,n.bypassAt=nil,nil,nil
        n.reason,n.stopPos="",nil
        n.progress,n.bearing,n.lamp=false,nil,nil
        n.departure=now()
        n.retryAt,n.retries,n.sawW,n.releaseUntil=n.departure+1.25,0,false,nil
        n.bestZone,n.deepPoint,n.returning,n.candidate=nil,nil,false,nil
        n.wall,n.wallCheck,n.sideCheck=nil,0,1
        n.samplePos,n.sampleAt=n.start,now()
        n.base=n.base or n.start
        n.course=bearing(seat.CFrame.LookVector)
        n.finish=n.start+vec(n.course,ranges[n.range])
        n.back,n.evade,n.prefer,n.turnStart,n.turnSide=false,nil,nil,nil,nil
        n.center,n.returnAt=nil,nil
        if n.mode==2 then
            n.radius=ranges[n.range]*.4
            n.center=n.start+vec(n.course+math.pi/2,n.radius)
        end
        n.seat,n.human=seat,h
        n.power,n.turn,n.nextPlan,n.nextSense=0,0,0,0
        n.pending,n.pendingTitle=nil,nil
        n.moved,n.lastPos=now(),n.start
        n.running=true
        n.bindInputs()
        n.state,n.hint=modes[n.mode],"Comprobando"
        n.halt.Visible=true
        noticeUntil=0
        dash()
        n.conn=run.PreSimulation:Connect(function()
            local ok,err=pcall(step)
            if not ok then
                n.stop("Control interrumpido")
                warn("Atlas · Navegación: "..tostring(err))
            end
        end)
    end
    local function adjust(b,k,count)
        listen(b.Activated,function()
            if n.running then message("Detén el recorrido para cambiarlo.") refresh() return end
            n[k]=n[k]%count+1
            if k=="level" then n.mode=4 end
            noticeUntil=0
            refresh()
        end)
    end
    adjust(modeBtn,"mode",#modes)
    local function targetCount()
        local count=0
        for _,on in ipairs(selected) do if on then count+=1 end end
        return count
    end
    local function selectTarget(index)
        if n.running then message("Detén el recorrido para cambiar objetivos.") refresh() return end
        if index then
            selected[index]=not selected[index]
        else
            local enable=targetCount()<#targets
            for i in ipairs(targets) do selected[i]=enable end
        end
        n.reason=targetCount()==0 and "Sin objetivos. Solo paradas de ruta y seguridad."
            or "Se detiene al detectar cualquier objetivo marcado."
        noticeUntil=0
        refresh()
    end
    listen(targetBtn.Activated,function() selectTarget(nil) end)
    for i,b in ipairs(choices) do listen(b.Activated,function() selectTarget(i) end) end
    adjust(rangeBtn,"range",#ranges)
    adjust(levelBtn,"level",#levelNames)
    listen(driverBtn.Activated,function()
        if n.running then n.stop("Control manual") return end
        local seat=station(false)
        if seat and seat:IsA("VehicleSeat") and not n.manual and not n.useKeys then
            n.useKeys=true
        elseif not n.manual then
            n.manual=true
            n.useKeys=false
        else
            n.manual,n.useKeys=false,false
        end
        noticeUntil=0
        refresh()
    end)
    listen(n.halt.Activated,function() if n.running then n.stop("Control manual") end end)
    local directions={W=true,A=true,S=true,D=true,Up=true,Down=true,Left=true,Right=true}
    local function onKey(input)
        if not n.running then return end
        local code=input.KeyCode and input.KeyCode.Name
        if n.keysMode and code=="W" then n.sawW=true end
        if code=="X" or code=="Z" or code=="C" or code=="V" or code=="F" or code=="Escape" or code=="Space" or (not n.guide and directions[code])
            or n.keysMode and (code=="LeftAlt" or code=="RightAlt" or code=="S" or code=="Return" or code=="Slash" or code=="Tab") then
            -- Soltar el timón ya. La interfaz se actualizará en su ciclo normal.
            n.stop("Control manual",true)
        end
    end
    n.inputs={}
    function n.bindInputs()
        listen(keys.InputBegan,onKey,n.inputs)
        if not n.guide and keys.InputChanged then
            listen(keys.InputChanged,function(input)
                if n.running and input.KeyCode==Enum.KeyCode.Thumbstick1 and input.Position.Magnitude>.25 then
                    n.stop("Control manual",true)
                end
            end,n.inputs)
        end
        if n.keysMode and keys.TextBoxFocused then
            listen(keys.TextBoxFocused,function() if n.running then n.stop("Chat abierto",true) end end,n.inputs)
        end
        if n.guide and keys.WindowFocusReleased then
            listen(keys.WindowFocusReleased,function() if n.running then n.stop("Ventana en pausa",true) end end,n.inputs)
        end
    end
    dock.screens[9]=function()
        local seat=n.running and n.seat or preview()
        if not n.running and n.stopPos and seat and distance(seat.Position,n.stopPos)>25 then
            n.reason,n.stopPos="Movimiento manual · Piloto detenido",nil
        end
        local limited=seat and not seat:IsA("VehicleSeat")
        local external=n.running and n.keysMode or not n.running and not n.manual and (limited or n.useKeys)
        local hp=n.hp and math.floor(100*n.hp).." %" or "s/d"
        local zone=n.zone and tostring(n.zone) or "s/d"
        local unavailable=external and not supportsKeys()
        local state=n.running and n.state or not seat and "Sin timón" or n.manual and "Guía manual" or unavailable and "Sin control de teclas" or external and "Autónomo · Teclas" or "Autónomo · Asiento"
        local base=n.base and seat and math.floor(distance(n.base,seat.Position)).." st" or "Sin fijar"
        hero(state,"Peligro "..zone.."   ·   Casco "..hp,n.running and n.hint or base,n.running and (external and "Teclas" or n.manual and "Guía" or "Piloto") or "Base",n.hp and n.hp<=.30 and red or sky)
        actions(n.running and "Detener  ·  X" or unavailable and "Probar controles" or n.manual and "Iniciar guía" or "Iniciar autónomo",n.running and "Control manual" or "Fijar base")
        actionA.BackgroundColor3=n.running and red or n.manual and raised or mint
        tint(actionA,n.running and bg or n.manual and ink or bg)
        put(modeBtn,"Ruta · "..modes[n.mode])
        local count=targetCount()
        put(targetBtn,"Objetivos "..count.."/3 · "..(count==3 and "Quitar todos" or "Marcar todos"))
        for i,b in ipairs(choices) do
            put(b,(selected[i] and "✓ " or "")..targets[i])
            b.BackgroundColor3=selected[i] and mint or raised
            tint(b,selected[i] and bg or dim)
        end
        put(rangeBtn,tostring(ranges[n.range]).." studs")
        put(levelBtn,n.mode==4 and levelNames[n.level] or "Elegir zona")
        put(driverBtn,n.manual and "Guía" or external and "Teclas" or "Piloto")
        tint(driverBtn,n.manual and gold or mint)
        tint(levelBtn,n.mode==4 and sky or dim)
        local caption=n.mode==6 and "Rumbo a P6 y más allá · X para detener." or n.mode==4 and (n.zone and "Al llegar al peligro elegido, gira en círculo." or "Sin nivel visible · avance limitado al tramo elegido.")
            or n.mode==2 and "Radio "..math.floor(ranges[n.range]*.4).." st · Centro a estribor."
            or n.mode==5 and "Regresa al punto fijado para esta partida."
            or n.mode==1 and "Ida y vuelta desde tu posición y rumbo iniciales."
            or "Avanza hasta el límite elegido y suelta el timón."
        if n.running then
            if external then
                if not n.progress then return "Comprobando el avance · X para detener.\nMantén Roblox al frente y el chat cerrado." end
                return "X para parar · Corte al 30 % del casco.\n"..(n.avatarGuide and "Vigila la ruta. Mantén Roblox al frente." or caption)
            end
            if n.avatarGuide then return "Tú conduces. Rumbo según tu personaje.\nSin detección de obstáculos. X para salir." end
            if n.guide then return "Guía visual · Tú conduces. Pulsa X para terminar." end
            return (n.hp and "Corte al 30 % del casco." or "Casco sin lectura.").." X para parar.\n"..caption
        end
        if external then
            if unavailable then return "Faltan controles en este cliente.\nPulsa Teclas para cambiar a Guía." end
            return (n.reason~="" and n.reason or "Atlas 5.8 · Mantén Roblox al frente.").."\n"..caption
        end
        return n.reason.."\n"..caption
    end
end
dock.nav.install()
dock.clocks.connect()
update()



-- Selección explícita de una pieza visible. No se envía al servidor.
function dock.pickGift(key,processed)
    if not picking or processed or page~=6 or dock.folded then return end
    if key.UserInputType~=Enum.UserInputType.MouseButton1 then return end
    local part=player:GetMouse().Target
    if not part or not part:IsA("BasePart") or part:IsA("Terrain") then
        message("No se detectó una pieza. Apunta al cuerpo de la caja.")
        return
    end
    local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root or part:IsDescendantOf(player.Character) then return end
    local offset=part.Position-root.Position
    if offset.X^2+offset.Z^2>cfg.radius^2 then message("La caja está fuera del radio.") return end
    local obj=giftRoot(part) or part
    if marks[obj] then
        marks[obj]=nil
        message("Marca manual retirada.")
    else
        if not gifts[obj] then marks[obj]=part end
        message(gifts[obj] and "Este objeto ya tiene etiqueta." or "Marca manual. Disponibilidad sin confirmar.")
        layers[6]=true
    end
    dock.setPicking(false)
    update()
end
listen(dock.pause.Activated,function()
    if not alive then return end
    local n=dock.nav
    local options={sea=seaOverride,filter=filter,eco=eco,alerts=alerts,fruits=layers[2],gifts=layers[6],
        visits=visits,offer=prices.offer,moon=pinned,regional=regional.pinned,clocks=dock.clocks.pinned,
        searchVersion=true,selected=n.selected,mode=n.mode,range=n.range,level=n.level,base=n.base,manual=n.manual,useKeys=n.useKeys}
    screen.Enabled=false
    cleanup()
    screen:Destroy()
    local paused=new("ScreenGui",gui,{Name="FruitObserverLocal",ResetOnSpawn=false,DisplayOrder=95})
    local resume=button(paused,0,0,146,30,"Reanudar Atlas",bg)
    resume.AnchorPoint=Vector2.new(1,0)
    resume.Position=UDim2.new(1,-8,0,5)
    resume.TextSize=12
    resume.Activated:Connect(function()
        if not paused.Parent then return end
        paused:Destroy()
        startAtlas(options)
    end)
end)
end
startAtlas()





