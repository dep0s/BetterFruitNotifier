-- Fruit Atlas 4.5 • Menú lateral, tienda y valores de Blox Fruits Values.
-- En Studio usa un LocalScript en StarterPlayerScripts y una copia como Script
-- en ServerScriptService con HTTP habilitado para compartir la consulta web.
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
function prices.read(get)
    local result,seen={},{}
    local expected=0
    local function add(name,amount)
        if not name or not amount or #name>48 or name:find("[%c<>]") or seen[name] then return end
        local num,unit=amount:match("^(%d+%.?%d*)([KMB]?)$")
        if not num or #amount>14 then return end
        seen[name]=true
        table.insert(result,{name=name,value=amount,weight=tonumber(num)*(({K=1e3,M=1e6,B=1e9})[unit] or 1)})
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
    readCards(fetch("value-list/fruits"))
    if expected>#result then readCards(fetch("value-list/fruits?page=2")) end
    -- La lista paginada a veces se entrega vacía. Las fichas públicas incluyen
    -- los valores de las frutas vecinas. Solo se consultan las que hagan falta.
    for _,key in ipairs({"diamond","ice","rocket"}) do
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
    local t=workspace:GetServerTimeNow()
    if #result>0 then
        prices.data,prices.total,prices.fetched=result,expected,t
        prices.dirty=true
    end
    prices.retryAt=t+((expected>0 and #result>=expected) and 7200 or 600)
    prices.busy=false
end
if not Players.LocalPlayer and game:GetService("RunService"):IsServer() then
    local http=game:GetService("HttpService")
    if RS:FindFirstChild(market.key) then return end
    local feed=Instance.new("StringValue")
    feed.Name=market.key
    feed.Parent=RS
    task.spawn(function()
        local values=Instance.new("StringValue")
        values.Name=prices.key
        values.Parent=RS
        while values.Parent==RS do
            prices.read(function(url) return http:GetAsync(url,true) end)
            values.Value=http:JSONEncode({data=prices.data,total=prices.total,fetched=prices.fetched,retryAt=prices.retryAt})
            task.wait(math.max(1,prices.retryAt-workspace:GetServerTimeNow()))
        end
    end)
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
local function cleanup()
    if not alive then return end
    alive=false
    clear(links) clear(fruitLinks) clear(eventLinks) clear(zoneLinks)
end
listen(screen.Destroying,cleanup)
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
local page,open=0,false
local inferredSea
local function sea()
    if seaOverride>0 then return seaOverride end
    return tonumber(field(player,"Sea") or field(schedule(),"Sea") or field(workspace,"Sea") or field(RS,"Sea")) or inferredSea
end
local keys={Fruit="NextFruitSpawnTime",Moon="NextFullMoonTime",Factory="NextFactoryRaidTime",
    Pirate="NextPirateRaidTime",Shop="NextRestockTime"}
local names={Fruit="Fruta natural",Moon="Luna llena",Factory="Fábrica",Pirate="Asalto pirata",Shop="Tienda"}
local function raid()
    local n=sea()
    return n==2 and "Factory" or n==3 and "Pirate" or nil
end
local estimates,active,firstSeen={},{},{}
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
    return tonumber(value)
end
local function clock(k,t)
    local stamp=published(k)
    if valid(stamp) and stamp>t then
        estimates[k]=nil
        return duration(stamp-t),"Servidor",stamp
    end
    if k=="Factory" and active.Factory then return "En curso","Observado" end
    local ref=estimates[k]
    if ref and ref.at>t then return duration(ref.at-t),ref.source,ref.at end
    if valid(stamp) or ref then return "Sin actualizar","Vencido" end
    if stamp and stamp~=0 then return "Revisar fecha","Inválido" end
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
local function classify(obj,quiet)
    if not (obj:IsA("BasePart") or obj:IsA("Tool") or obj:IsA("Model")) then return end
    if tracked(obj) then
        if not fruits[obj] and not quiet and open and page==2 and alerts then
            message("Detectada · "..tostring(field(obj,"FruitName") or obj.Name))
        end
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
    else classify(obj,false) end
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
local stack,addQueue,first,last={}, {},1,0
local worker,watcher=nil,nil
local function indexOne(o)
    if not o.Parent or not (o:IsA("BasePart") or o:IsA("Model")) then return end
    local name=o.Name:lower()
    if not (name:find("gift",1,true) or name:find("present",1,true) or name:find("regalo",1,true)) then return end
    if labels[name:gsub("[%s_%-%.]",""):gsub("%d+$","")] then candidates[o]=true end
end
local function workBatch()
    local start=os.clock()
    local budget=eco and .00035 or .00075
    local max=eco and 48 or 110
    for i=1,max do
        local item=nil
        if first<=last then
            item=addQueue[first]
            addQueue[first]=nil
            first=first+1
            if first>last then first,last=1,0 end
        elseif #stack>0 then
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
    watcher=workspace.DescendantAdded:Connect(function(o)
        if not alive then return end
        last=last+1
        addQueue[last]=o
        scheduleBatch()
    end)
    local top=workspace:GetChildren()
    if #top>0 then stack[1]=top end
    scheduleBatch()
end
local function endIndex()
    if worker then worker:Disconnect() worker=nil end
    if watcher then watcher:Disconnect() watcher=nil end
    stack,addQueue,candidates={}, {},{}
    first,last,indexStarted,scanning=1,0,false,false
end
listen(screen.Destroying,endIndex)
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
    if key=="pirateraid" or key=="asaltopirata" or key=="asaltodepiratas" then return "Pirate" end
end
local function readEvents(initial)
    local set,seen={},{}
    local t=now()
    if events then
        for _,e in ipairs(events:GetChildren()) do
            if field(e,"Active")~=false and not (e:IsA("BoolValue") and not e.Value) then
                seen[e]=firstSeen[e] or t
                local k=eventKey(e.Name)
                if k then set[k]=true end
            end
        end
        if not initial then
            if active.Factory and not set.Factory then estimate("Factory",t,"Estimado") end
            if not active.Pirate and set.Pirate then estimate("Pirate",t,"Estimado") end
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
local tabNames={"Inicio","Frutas","Luna","Eventos","Tienda","Regalos","Precios"}
local tabs,more={},{}
local dock={folded=false}
local bar=frame(screen,0,0,138,290,bg,12)
bar.BackgroundTransparency=1
bar.AnchorPoint=Vector2.new(1,0)
local fold=button(screen,0,0,94,30,"Atlas  ›",bg)
fold.AnchorPoint=Vector2.new(1,0)
fold.TextSize=13
outline(fold)
local barScale=new("UIScale",bar)
for pos,i in ipairs({1,2,4,6,5,3,7}) do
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
    local stack=size.X<480 and size.Y>520
    local factor=math.clamp(math.min((size.Y-52)/290,stack and .88 or (size.X-24)/520),.3,1)
    barScale.Scale=factor
    fold.Position=UDim2.new(1,-8,0,5)
    bar.Position=UDim2.new(1,-8,0,40)
    local top=stack and math.ceil(290*factor)+48 or 40
    local rightMargin=stack and 8 or math.ceil(138*factor)+16
    scale.Scale=math.max(.1,math.min(1,(size.X-rightMargin-8)/382,(size.Y-top-8)/264))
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
local function row(title,sub,value,color)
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
    tint(r.title,ink) put(r.title,title) put(r.sub,sub) put(r.value,value or "") tint(r.value,color or mint)
end
local function hero(a,b,c,d,color)
    put(headline,a) put(detail,b) put(timer,c) put(origin,d)
    tint(timer,color or mint) rail.BackgroundColor3=color or mint
end
local function colorOf(source)
    return source=="Servidor" and mint or (source=="Manual" or source=="Estimado" or source=="Preliminar") and gold or dim
end
local function actions(a,b)
    actionA.Visible=a~=nil actionB.Visible=b~=nil
    if a then put(actionA,a) end
    if b then put(actionB,b) end
end
local yellow=hex("FFDF26")
local pinPool,shown={},0
local function pin(part,title,color,priority,place)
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
        b={gui=guiPin,dot=dot,label=label,tag=tag,caption=caption}
        pinPool[shown]=b
    end
    b.gui.Adornee=part b.gui.Enabled=true b.dot.BackgroundColor3=color
    b.priority=priority==true
    b.slot=0
    b.gui.SizeOffset=Vector2.new(0,0)
    b.tag.BackgroundColor3=b.priority and yellow or bg
    tint(b.label,b.priority and bg or ink)
    tint(b.caption,b.priority and bg or dim)
    local showPlace=place and place~="Sin isla"
    b.tag.Size=px(176,showPlace and 38 or 24)
    b.caption.Visible=not not showPlace
    put(b.caption,showPlace and place or "")
    put(b.label,title)
end
-- El orden de creación no garantiza prioridad entre dos BillboardGui.
-- Mantener el marcador natural en su sitio y desplazar los que se le cruzan.
local priorityLink
local function avoidOverlap()
    local camera=workspace.CurrentCamera
    if not camera then return end
    local placed={}
    for pass=1,2 do
        for i=1,shown do
            local b=pinPool[i]
            local obj=b.gui.Adornee
            if obj and obj.Parent and b.priority==(pass==1) then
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
listen(screen.Destroying,function()
    if priorityLink then priorityLink:Disconnect() priorityLink=nil end
end)
local function clearPins()
    updatePriority()
    for i=shown+1,#pinPool do
        local b=pinPool[i].gui
        if b.Enabled then b.Enabled=false b.Adornee=nil end
    end
end
-- Solo texto visible de los rótulos de llegada. Las referencias se quedan en esta sesión.
local visits={}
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


-- Anuncios públicos de la interfaz, sin chat ni nombres de jugadores.
local announcements={}
local function publicAnnouncement(title)
    local low=title:lower()
    if low:find("gacha",1,true) or low:find("zioles",1,true) then
        local minutes=tonumber(low:match("vuelve en (%d+) minuto") or low:match("come back in (%d+) minute") or
            low:match("disponible en (%d+) minuto") or low:match("available in (%d+) minute"))
        if minutes and minutes>0 and minutes<=1440 then
            local t=now()
            if not announcements.gachaNoticeAt or announcements.gachaNoticeAt<=t or announcements.gachaMinutes~=minutes then
                announcements.gachaNoticeAt,announcements.gachaMinutes=t+60*minutes,minutes
            end
        end
    end
    local n=tonumber(low:match("el evento de regalos comenzara en (%d+) minuto") or
        low:match("el evento de regalos comenzará en (%d+) minuto") or
        low:match("the gift event will start in (%d+) minute") or
        low:match("the present event will start in (%d+) minute"))
    if not n or n<1 or n>180 then return end
    local t=now()
    if not announcements.giftNoticeAt or announcements.giftNoticeAt<=t or announcements.noticeMinutes~=n then
        announcements.giftNoticeAt=t+n*60
        announcements.noticeMinutes=n
    end
end

local function visibleBanner(o)
    if not o:IsA("TextLabel") or o.TextTransparency>=.95 or o:IsDescendantOf(screen) then return end
    local v=o
    local named=false
    while v and v~=gui do
        if v:IsA("GuiObject") and not v.Visible then return end
        if v:IsA("ScreenGui") and not v.Enabled then return end
        local key=v.Name:lower():gsub("[%s_]","")
        if key:find("chat",1,true) or key:find("quest",1,true) then return end
        if titleNames[key] then named=true end
        v=v.Parent
    end
    local title=cleanPlace(o.ContentText)
    local raw=cleanPlace(o.Text)
    if title=="" then title=raw end
    if #title<=110 and title:find("%d") then publicAnnouncement(title) end
    if #title<2 or #title>64 or title:find("[%d:]") then return end
    local bracket=tostring(o.ContentText or ""):match("^%s*<[^<>]+>%s*$")
    if title:lower()=="sea" or title:lower()=="mar" or title:lower()=="the sea" or title:lower()=="zona segura" then return end
    if bracket or named or known[title:lower()] or known[raw:lower()] then return title,known[title:lower()] or known[raw:lower()] end
end
local function recordVisit(name,p,n)
    if not name or name=="" then return end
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
-- Lectura limitada a la banda superior, sin recorrer etiquetas o el mapa entero.
local elapsed=0
local longFrames,maxDt=0,0
listen(game:GetService("RunService").Heartbeat,function(dt)
    if layers[6] or page==6 then
        if dt>=.120 then longFrames=longFrames+1 end
        maxDt=math.max(maxDt,dt)
    end
    elapsed=elapsed+dt
    if elapsed<.6 then return end
    elapsed=0
    if not screen.Parent then cleanup() return end
    sampleBanner(now())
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
                        table.insert(result,{obj=obj,part=part,d=d,p=p,kind=kind})
                    end
                end
            end
        end
    end
    table.sort(result,function(a,b)
        if not isGift and (a.kind==2)~=(b.kind==2) then return a.kind==2 end
        return a.d<b.d
    end)
    return result,total,root
end

local phases={"Nueva","Creciente","Cuarto creciente","Gibosa creciente","Llena","Gibosa menguante","Cuarto menguante","Menguante"}
local sampleT,sampleH,speed,lastGood,stalled,preliminary
local pinned=false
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
    local inferred=not phase and skyObj and skyObj.MoonTextureId:match("(%d+)$")=="9709149431"
    if full==true or (inferred and night and full~=false) then phase=5 end
    local label=inferred and full==nil and "Llena probable" or phases[phase] or "Desconocida"
    local time,src,stamp=clock("Moon",t)
    local status=night and "Noche" or "Día"
    if full==true then status="Luna llena activa"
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
    local found,total,root=scan(gift)
    local index=gift and 6 or 2
    local enabled=layers[index]
    local toggle=enabled and "Puntos · Sí" or "Puntos · No"
    put(tabs[index],tabNames[index]..(enabled and (" · "..#found) or ""))
    if details and gift then
        actions(toggle,picking and "Cancelar" or "Marcar caja")
        hero("Regalos cercanos","Radio horizontal · "..cfg.radius.." studs",tostring(total),scanning and "Indexando…" or "Puntos cargados",purple)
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
            local title=tostring(field(obj,"FruitName") or obj.Name):match("^%s*(.-)%s*$")
            if title:lower()=="fruit" then title="Sin identificar" end
            local label=({"","Natural","Soltada","Sin origen"})[r.kind]
            local color=r.kind==2 and yellow or r.kind==3 and purple or sky
            if details then row(title.." · "..label,pos,dist,color) tint(rows[used].title,r.kind==2 and yellow or ink) end
            if enabled and i<=cfg.maxPins then pin(r.part,title.." · "..dist,color,r.kind==2,place) end
        end
    end
    if not details then return end
    if not root then return "Esperando al personaje para medir distancias." end
    if #found==0 then row(gift and "Sin regalos a la vista" or "Sin coincidencias",gift and "Pulsa Marcar caja y haz clic sobre ella." or "Prueba otro filtro o revisa los datos disponibles.","",dim) end
    if gift then return picking and "Haz clic en la caja visible. Repite para quitar tu marca." or string.format("Posibles por nombre · Fotogramas ≥120 ms: %d · Máx. %.0f ms",longFrames,maxDt*1000) end
    return "Amarillo = natural  ·  ≈ zona cercana  ·  "..(lastPlace and ("Última zona: "..lastPlace) or "Sin llegadas registradas")
end
local function announcementRow(t)
    if announcements.giftNoticeAt and announcements.giftNoticeAt>t then
        row("Evento de regalos","≈ Desde el aviso de la pantalla",duration(announcements.giftNoticeAt-t),gold)
    end
end
function dock.eventsPage(t)
    announcementRow(t)
    local k=raid()
    actions(syncText(k,t),alerts and "Avisos · Sí" or "Avisos · No")
    if k then
        local value,src=clock(k,t)
        hero(names[k]..(active[k] and " · activo" or ""),k=="Factory" and "Reino de la Rosa · próximo aviso" or "Castillo del Mar · próximo asalto",value,src,colorOf(src))
    else
        hero("Eventos",sea()==1 and "Sin asalto regional en el mar 1" or "Elige tu mar en la barra superior","—","Sin selección",dim)
    end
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
    if #ordered==0 and not (announcements.giftNoticeAt and announcements.giftNoticeAt>t) then row(events and "Sin eventos activos" or "Actividad sin publicar","El horario y la actividad se leen por separado.","",dim) end
    if k then row("Referencia del ciclo",k=="Factory" and "Desde el final de la fábrica" or "Desde el inicio del asalto",cfg.intervals[k]/60 .." min",gold) end
    return "El botón de sincronización requiere dos clics. Los avisos solo aparecen al abrir."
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
    local gacha=tonumber(field(player,"NextGachaTime") or field(schedule(),"NextGachaTime"))
    if valid(gacha) and gacha>t then
        row("Gacha · próximo giro","Hora publicada para esta sesión",duration(gacha-t),mint)
    elseif announcements.gachaNoticeAt and announcements.gachaNoticeAt>t then
        row("Gacha · próximo giro","≈ Desde el aviso de la pantalla",duration(announcements.gachaNoticeAt-t),gold)
    else
        row("Gacha · próximo giro","Sin aviso ni fecha disponible","Sin horario",dim)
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
    return "Servidor = fecha publicada  ·  Estimado = ciclo calculado  ·  Manual = tu referencia"
end

prices.search=round(new("TextBox",window,{Position=px(10,45),Size=px(242,40),
    BackgroundColor3=card,BorderSizePixel=0,TextColor3=ink,PlaceholderColor3=dim,
    PlaceholderText="Buscar fruta…",Text="",Font=normal,TextSize=14,ClearTextOnFocus=false,
    TextXAlignment=Enum.TextXAlignment.Left,Visible=false}),9)
new("UIPadding",prices.search,{PaddingLeft=UDim.new(0,10),PaddingRight=UDim.new(0,8)})
prices.sort=button(window,258,45,114,40,"Valor ↓",raised)
prices.sort.Visible=false
prices.sort.TextSize=13
function prices.poll(t)
    local feed=RS:FindFirstChild(prices.key)
    if feed and feed:IsA("StringValue") then
        if feed.Value~=prices.last then
            prices.last=feed.Value
            local ok,v=pcall(function() return game:GetService("HttpService"):JSONDecode(feed.Value) end)
            if ok and type(v)=="table" and type(v.data)=="table" then
                prices.data,prices.total,prices.fetched=v.data,v.total,v.fetched
                prices.retryAt=v.retryAt or 0
                prices.dirty=true
            end
        end
        return
    end
    if prices.busy or t<prices.retryAt then return end
    prices.busy=true
    task.spawn(function()
        if not alive or page~=7 then prices.busy=false return end
        prices.read(function(url)
            if not alive then error("closed") end
            return game:HttpGet(url,true)
        end)
    end)
end
function prices.view(t)
    actions(nil,nil)
    prices.poll(t)
    put(prices.sort,prices.alpha and "Nombre A–Z" or "Valor ↓")
    if prices.dirty then
        table.sort(prices.data,function(a,b)
            if prices.alpha or a.weight==b.weight then return a.name<b.name end
            return a.weight>b.weight
        end)
        prices.dirty=false
    end
    local query=prices.search.Text:lower():match("^%s*(.-)%s*$")
    local n=0
    for _,item in ipairs(prices.data) do
        if item.name:lower():find(query,1,true) then
            n=n+1
            row(item.name,"Valor de intercambio · Física",item.value,item.weight>=100000000 and gold or mint)
        end
    end
    if #prices.data==0 then
        local pending=prices.busy or t>=prices.retryAt
        row(pending and "Consultando precios…" or "Sin datos de precios",
            pending and "Cargando la lista de Blox Fruits Values." or "Reintento automático",pending and "" or duration(prices.retryAt-t),dim)
    elseif n==0 then
        row("Sin resultados","Busca por el nombre en inglés.","",dim)
    end
    local partial=prices.total==0 or #prices.data<prices.total
    local age=prices.fetched and (" · hace "..math.max(0,math.floor((t-prices.fetched)/60)).." min") or ""
    return "Blox Fruits Values · "..n.." frutas"..(partial and " · parcial" or "")..age
end
dock.screens={dock.home,function(t) return mapPage(false,t,true) end,dock.moonPage,dock.eventsPage,dock.shopPage,function(t) return mapPage(true,t,true) end,prices.view}
dock.lastWarn={}
local function paint()
    local t=now()
    if indexStarted and not layers[6] and page~=6 then endIndex() end
    shown,used=0,0
    for i,b in ipairs(tabs) do
        local isLayer=layers[i]~=nil
        local lit=layers[i] or (not isLayer and page==i)
        b.BackgroundColor3=lit and (i==2 and mint or purple) or card
        b.TextColor3=lit and bg or dim
        if isLayer then
            put(more[i],page==i and "−" or "+")
            more[i].BackgroundColor3=page==i and hex("52448B") or raised
            if not layers[i] then put(b,tabNames[i]) end
        end
    end
    if layers[2] and page~=2 then mapPage(false,t,false) end
    if layers[6] and page~=6 then mapPage(true,t,false) end
    lunarBadge.Visible=pinned and (not open or dock.folded)
    if lunarBadge.Visible then
        local value,src=lunar(t)
        put(lunarBadge,"Luna llena · "..value.." · "..src)
        tint(lunarBadge,colorOf(src))
    end
    if not open then clearPins() return end
    block.Visible=page~=7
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
    list.Position=px(10,page==7 and 91 or 102)
    list.Size=px(362,page==7 and 137 or controls and 94 or 124)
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
function dock.activeUI() return alive and (open or pinned or layers[2] or layers[6]) end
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
local function choose(n)
    picking=false
    page=page==n and 0 or n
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
    if hidden and page==7 and prices.search:IsFocused() then prices.search:ReleaseFocus() end
    dock.folded=hidden
    bar.Visible=not hidden
    window.Visible=open and not hidden
    put(fold,hidden and "‹  Atlas" or "Atlas  ›")
    fold.BackgroundColor3=hidden and (layers[2] or layers[6] or pinned) and hex("275453") or bg
    update()
end
listen(fold.Activated,function() dock.foldMenu(not dock.folded) end)
listen(prices.search:GetPropertyChangedSignal("Text"),function()
    if page==7 then list.CanvasPosition=Vector2.new(0,0) refresh() end
end)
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
    elseif page==4 then sync(raid())
    elseif page==6 then layers[6]=not layers[6] end
    update()
end)
listen(actionB.Activated,function()
    if page==6 then picking=not picking noticeUntil=0
    elseif page==3 then setNight()
    elseif page==2 then layers[2]=not layers[2]
    else alerts=not alerts if not alerts then noticeUntil=0 end end
    update()
end)
update()



-- Selección explícita de una pieza visible. No se envía al servidor.
local input=game:GetService("UserInputService")
listen(input.InputBegan,function(key,processed)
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
    picking=false
    update()
end)
