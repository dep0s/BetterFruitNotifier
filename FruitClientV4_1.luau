-- Fruit Atlas 4.1 • LocalScript de StarterPlayerScripts. Sin bibliotecas externas.
local cfg = {radius=500, maxPins=12, normal=0.5, eco=1.5,
    intervals={Fruit=3600,Factory=5400,Pirate=4500}, weekendFruit=2700,
    warnBefore=300, maxRows=120}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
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
local seaOverride,filter,eco,alerts,pins=0,1,false,true,true
local page,open=0,false
local function sea()
    if seaOverride>0 then return seaOverride end
    return tonumber(field(player,"Sea") or field(schedule(),"Sea") or field(workspace,"Sea") or field(RS,"Sea"))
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
listen(Tags:GetInstanceAddedSignal("Regalo"),function(o) gifts[o]=true end)
listen(Tags:GetInstanceRemovedSignal("Regalo"),function(o) gifts[o]=nil end)
for _,obj in ipairs(Tags:GetTagged("Regalo")) do gifts[obj]=true end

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
local launch=button(screen,0,0,146,36,"  Atlas   /   Menú",bg)
launch.AnchorPoint=Vector2.new(.5,0)
launch.Position=UDim2.new(.5,0,0,7)
outline(launch)
frame(launch,12,14,8,8,mint,4)
local window=frame(screen,0,0,600,462,bg,18)
window.AnchorPoint=Vector2.new(.5,.5)
window.Position=at(.5,.5)
window.Visible=false
outline(window)
local scale=new("UIScale",window)
local function resize()
    local size=screen.AbsoluteSize
    scale.Scale=math.min(1.10,math.max(.1,(size.X-16)/600),math.max(.1,(size.Y-20)/462))
end
listen(screen:GetPropertyChangedSignal("AbsoluteSize"),resize) resize()
local logo=frame(window,18,15,36,36,hex("34305C"),12)
frame(logo,9,13,18,16,purple,8)
frame(logo,18,7,10,5,mint,3).Rotation=-28
text(window,64,13,190,23,"Fruit Atlas",20,ink,bold)
text(window,65,36,180,15,"NOTIFICADOR    /    4.1",11,dim,bold)
local seaBtn=button(window,264,16,122,34,"Mar · Auto")
local ecoBtn=button(window,394,16,104,34,"Normal")
local close=button(window,542,16,38,34,"×")
close.TextSize=22
local tabNames={"Inicio","Frutas","Luna","Eventos","Tienda","Regalos"}
local tabs={}
for i,s in ipairs(tabNames) do tabs[i]=button(window,18+(i-1)*95,65,89,34,s,card) end
local heading=text(window,20,110,300,30,"",19,ink,bold)
local actionA=button(window,316,110,130,30,"")
local actionB=button(window,452,110,130,30,"")
actionA.TextSize=13 actionB.TextSize=13
local block=frame(window,18,150,564,82,card,13)
local rail=frame(block,0,14,4,54,mint,2)
local headline=text(block,16,10,295,28,"",18,ink,bold)
local detail=text(block,16,41,310,29,"",13,dim)
local timer=right(text(block,332,8,215,36,"",24,mint,bold))
local origin=right(text(block,324,46,223,22,"",13,dim))
local list=new("ScrollingFrame",window,{Position=px(18,242),Size=px(564,170),BackgroundTransparency=1,
    BorderSizePixel=0,CanvasSize=px(0,0),ScrollBarThickness=4,ScrollBarImageColor3=purple,
    ScrollingDirection=Enum.ScrollingDirection.Y})
frame(window,18,421,564,1,raised,0)
local footer=text(window,20,427,555,27,"",13,dim)
local rows,used={},0
local function row(title,sub,value,color)
    if used>=cfg.maxRows then return end
    used=used+1
    local r=rows[used]
    if not r then
        local box=frame(list,0,(used-1)*58,555,53,card,10)
        r={box=box,title=text(box,13,4,342,23,"",15,ink,bold),
            sub=text(box,13,27,390,21,"",13,dim),
            value=right(text(box,354,6,187,26,"",14,mint,bold))}
        rows[used]=r
    end
    r.box.Visible=true
    put(r.title,title) put(r.sub,sub) put(r.value,value or "") tint(r.value,color or mint)
end
local function hero(a,b,c,d,color)
    put(headline,a) put(detail,b) put(timer,c) put(origin,d)
    tint(timer,color or mint) rail.BackgroundColor3=color or mint
end
local function colorOf(source)
    return source=="Servidor" and mint or (source=="Manual" or source=="Estimado") and gold or dim
end
local function actions(a,b)
    actionA.Visible=a~=nil actionB.Visible=b~=nil
    if a then put(actionA,a) end
    if b then put(actionB,b) end
end
local pinPool,shown={},0
local function pin(part,title,color)
    if not pins or shown>=cfg.maxPins then return end
    shown=shown+1
    local b=pinPool[shown]
    if not b then
        local guiPin=new("BillboardGui",screen,{Size=px(190,49),StudsOffsetWorldSpace=Vector3.new(0,3.5,0),
            AlwaysOnTop=true,Enabled=false})
        local dot=frame(guiPin,89,1,12,12,color,6)
        local tag=frame(guiPin,1,18,188,28,bg,9)
        local label=text(tag,4,0,180,28,"",13,ink,bold)
        label.TextXAlignment=Enum.TextXAlignment.Center
        b={gui=guiPin,dot=dot,label=label}
        pinPool[shown]=b
    end
    b.gui.Adornee=part b.gui.Enabled=true b.dot.BackgroundColor3=color
    put(b.label,title)
end
local function clearPins()
    for i=shown+1,#pinPool do
        local b=pinPool[i].gui
        if b.Enabled then b.Enabled=false b.Adornee=nil end
    end
end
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
    return island or "Sin isla"
end
local filters={"Todas","Naturales","Soltadas","Sin origen"}
local function scan(isGift)
    local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    local result,total={},0
    local source=isGift and gifts or fruits
    for obj in pairs(source) do
        if obj:IsDescendantOf(workspace) and (isGift or tracked(obj)) then
            local part=obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart",true)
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
    table.sort(result,function(a,b) return a.d<b.d end)
    return result,total,root
end

local phases={"Nueva","Creciente","Cuarto creciente","Gibosa creciente","Llena","Gibosa menguante","Cuarto menguante","Menguante"}
local sampleT,sampleH,speed,lastGood,stalled
local pinned=false
local lunarBadge=button(screen,0,0,298,32,"",bg)
lunarBadge.AnchorPoint=Vector2.new(.5,0)
lunarBadge.Position=UDim2.new(.5,0,0,49)
lunarBadge.Visible=false
outline(lunarBadge)
local savedMoon,manualNights,manualDue=nil,0,nil
local function measure(t)
    local hour=Light.ClockTime
    if not sampleT or t-sampleT>45 then sampleT,sampleH=t,hour end
    if t-sampleT>=12 then
        local v=((hour-sampleH)%24)/(t-sampleT)
        if v>0 and v<.2 then
            speed,lastGood,stalled=v,t,false
        else
            speed,savedMoon,stalled=nil,nil,true
        end
        sampleT,sampleH=t,hour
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
            time,src=duration(savedMoon.at-t),"Estimado"
        else
            local wait=math.ceil(12-(t-sampleT))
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
local function stock()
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
local function mapPage(gift,t)
    local found,total,root=scan(gift)
    local toggle=pins and "Puntos · Sí" or "Puntos · No"
    if gift then
        actions(toggle,nil)
        hero("Regalos cercanos","Radio horizontal · "..cfg.radius.." studs",tostring(total),"Puntos cargados",purple)
    else
        actions(filters[filter],toggle)
        local value,source=clock("Fruit",t)
        hero(#found.." de "..total.." frutas","Próxima aparición natural",value,source,colorOf(source))
    end
    for i,r in ipairs(found) do
        if i>cfg.maxRows then break end
        local obj,p=r.obj,r.p
        local dist=root and string.format("%.0f studs",r.d) or "Sin distancia"
        local pos=string.format("%s  ·  %.0f, %.0f, %.0f",locate(obj,p),p.X,p.Y,p.Z)
        if gift then
            local atTime=tonumber(field(obj,"ReapareceEn"))
            local available=field(obj,"Disponible")
            local state=available==true and "Disponible" or available==false and "No disponible" or "Sin confirmar"
            if available~=true and valid(atTime) and atTime>t then state="Vuelve en "..duration(atTime-t) end
            row("Regalo · "..state,pos,dist,purple)
            pin(r.part,state.." · "..dist,purple)
        else
            local title=tostring(field(obj,"FruitName") or obj.Name):match("^%s*(.-)%s*$")
            if title:lower()=="fruit" then title="Sin identificar" end
            local label=({"","Natural","Soltada","Sin origen"})[r.kind]
            local color=r.kind==2 and mint or r.kind==3 and gold or sky
            row(title.." · "..label,pos,dist,color)
            pin(r.part,title.." · "..dist,color)
        end
    end
    if not root then return "Esperando al personaje para medir distancias." end
    if #found==0 then row(gift and "Sin regalos a la vista" or "Sin coincidencias",gift and "Se necesita la etiqueta Regalo." or "Prueba otro filtro o revisa los datos disponibles.","",dim) end
    return #found>cfg.maxRows and "Solo se muestran los 120 puntos más cercanos." or "Solo objetos cargados  ·  Coordenadas X, Y, Z  ·  Hasta "..cfg.maxPins.." puntos"
end
local function eventsPage(t)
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
    if #ordered==0 then row(events and "Sin eventos activos" or "Actividad sin publicar","El horario y la actividad se leen por separado.","",dim) end
    if k then row("Referencia del ciclo",k=="Factory" and "Desde el final de la fábrica" or "Desde el inicio del asalto",cfg.intervals[k]/60 .." min",gold) end
    return "El botón de sincronización requiere dos clics. Los avisos solo aparecen al abrir."
end
local function moonPage(t)
    local v,s,label,status,hour=lunar(t)
    local allowManual=s=="Manual" or s=="Falta referencia"
    actions(pinned and "Quitar reloj" or "Fijar reloj",allowManual and (manualNights>0 and ("Noche "..manualNights.." / 8") or "Elegir noche") or nil)
    hero("Próxima luna llena",status,v,s,colorOf(s))
    row("Fase lunar","Ciclo de ocho fases",label,purple)
    row("Hora del juego","Reloj de iluminación",hour,sky)
    row("Duración de un día","Medición local del ciclo completo",speed and ("≈ "..duration(24/speed)) or "Midiendo…",gold)
    if allowManual then return "Solo si conoces la fase, indica la noche. 1 = próximo anochecer." end
    if s=="Servidor" then return "Hora del servidor · tiempo restante en horas, minutos y segundos." end
    return "Estimación · una fase por noche y velocidad constante. No es una fecha oficial."
end
local function shopPage(t)
    actions(nil,nil)
    local items=stock()
    local v,s=clock("Shop",t)
    hero("Renovación",items and (#items.." artículos disponibles") or "Inventario no publicado",v,s,colorOf(s))
    for _,item in ipairs(items or {}) do
        row(item.name,item.price and ("Precio · "..tostring(item.price)) or "Stock anunciado",item.qty and ("× "..item.qty) or "Disponible",mint)
    end
    if not items or #items==0 then row(items and "Sin existencias" or "Sin datos de tienda","Esperando una actualización del servidor.","",dim) end
    return "La tienda solo muestra información. No realiza compras."
end
local function home(t)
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
    hero(nextKey and names[nextKey] or "Agenda del servidor",nextKey and "Próximo horario publicado" or "Aún no hay fechas confirmadas",
        nextKey and duration(left-t) or "—",verified.." horarios vigentes",nextKey and mint or dim)
    return "Servidor = fecha publicada  ·  Estimado = ciclo calculado  ·  Manual = tu referencia"
end

local screens={home,function(t) return mapPage(false,t) end,moonPage,eventsPage,shopPage,function(t) return mapPage(true,t) end}
local lastWarn={}
local function paint()
    local t=now()
    measure(t)
    used,shown=0,0
    put(heading,page==1 and "Resumen" or tabNames[page])
    put(ecoBtn,eco and "Ahorro" or "Normal")
    put(seaBtn,(seaOverride==0 and "Auto · " or "").."Mar "..tostring(sea() or "?"))
    local hint=screens[page](t)
    clearPins()
    for i=used+1,#rows do rows[i].box.Visible=false end
    local height=math.max(0,used*58-5)
    if list.CanvasSize.Y.Offset~=height then list.CanvasSize=px(0,height) end
    local k=raid()
    if k and alerts and (page==1 or page==4) then
        local v,src,stamp=clock(k,t)
        if stamp and stamp-t<=cfg.warnBefore and lastWarn[k]~=stamp then
            message(names[k].." · "..src.." · "..v)
            lastWarn[k]=stamp
        end
    end
    put(footer,noticeUntil>t and notice or hint)
    tint(footer,noticeUntil>t and mint or dim)
end
local function refresh()
    if not open or not alive then return end
    local ok,err=pcall(paint)
    if not ok then
        put(footer,"No se pudo actualizar esta vista. Consulta la consola.")
        warn("Fruit Atlas: "..tostring(err))
    end
end
local runId=0
local function choose(n)
    page=n
    pending,noticeUntil=nil,0
    list.CanvasPosition=Vector2.new(0,0)
    for i,b in ipairs(tabs) do
        b.BackgroundColor3=i==page and purple or card
        b.TextColor3=i==page and bg or dim
    end
    refresh()
end
local function toggle(on)
    open=on
    runId=runId+1
    local id=runId
    window.Visible=on
    launch.Visible=not on
    if pinned and not on then
        local value,src=lunar(now())
        put(lunarBadge,"Luna llena · "..value.." · "..src)
        tint(lunarBadge,colorOf(src))
    end
    lunarBadge.Visible=pinned and not on
    if not on then
        shown=0 clearPins()
        -- Se conserva la última referencia, sin sondeo mientras el reloj no esté fijado.
        return
    end
    choose(1)
    task.spawn(function()
        while alive and open and runId==id do
            local maps=page==2 or page==6
            task.wait(eco and cfg.eco or (maps and cfg.normal or 1))
            if not screen.Parent then cleanup() return end
            if alive and open and runId==id then refresh() end
        end
    end)
end
local generation=0
local function showWatch()
    generation=generation+1
    local id=generation
    lunarBadge.Visible=pinned and not open
    if not pinned then return end
    task.spawn(function()
        while alive and pinned and id==generation and screen.Parent do
            if not open then
                local value,src=lunar(now())
                put(lunarBadge,"Luna llena · "..value.." · "..src)
                tint(lunarBadge,colorOf(src))
            end
            task.wait(1)
        end
    end)
end
listen(lunarBadge.Activated,function() toggle(true) choose(3) end)
listen(launch.Activated,function() toggle(true) end)
listen(close.Activated,function() toggle(false) end)
for i,b in ipairs(tabs) do
    listen(b.Activated,function()
        if page==i and i==1 then toggle(false)
        else choose(page==i and 1 or i) end
    end)
end
listen(ecoBtn.Activated,function() eco=not eco refresh() end)
listen(seaBtn.Activated,function()
    seaOverride=(seaOverride+1)%4
    pending=nil
    refresh()
end)
listen(actionA.Activated,function()
    if page==1 then sync("Fruit")
    elseif page==2 then filter=filter%#filters+1 list.CanvasPosition=Vector2.new(0,0)
    elseif page==3 then pinned=not pinned showWatch()
    elseif page==4 then sync(raid())
    elseif page==6 then pins=not pins end
    refresh()
end)
listen(actionB.Activated,function()
    if page==3 then setNight()
    elseif page==2 then pins=not pins
    else alerts=not alerts if not alerts then noticeUntil=0 end end
    refresh()
end)



