-- Atlas | Visor de frecuencias. Solo lectura, sin claves ni envíos.
-- Fuente opcional: StringValue AtlasResultados en ReplicatedStorage.
-- JSON con una lista completa de registros, no incrementos:
-- {kind='fruit_roll',id=string,fruit=string}
-- {kind='sea_trip_closed',id=string,duration=seconds,events={{name=string,seconds=number}}}
local function valid(s) return type(s)=='string' and #s<=120 and s:find('%S')~=nil end
local function aggregate(rows)
 local seen,fruit,sea={},{},{}
 local rolls,trips=0,0
 for _,r in ipairs(rows) do
  if type(r)=='table' and valid(r.id) and not seen[r.id] then
   if r.kind=='fruit_roll' and valid(r.fruit) then
    local f=fruit[r.fruit] or {n=0}
    f.n=f.n+1
    fruit[r.fruit]=f
    rolls=rolls+1
    seen[r.id]=true
   elseif r.kind=='sea_trip_closed' and type(r.duration)=='number' and r.duration>0 and type(r.events)=='table' then
    local first,ok={},true
    for i,e in pairs(r.events) do
     if type(i)~='number' or type(e)~='table' or not valid(e.name) or type(e.seconds)~='number' or e.seconds<0 or e.seconds>r.duration then ok=false break end
     first[e.name]=math.min(first[e.name] or math.huge,e.seconds)
    end
    if ok then
     seen[r.id]=true
     trips=trips+1
     for name,t in pairs(first) do
      local s=sea[name] or {n=0,total=0}
      s.n=s.n+1
      s.total=s.total+t
      sea[name]=s
     end
    end
   end
  end
 end
 return {{fruit,rolls},{sea,trips}}
end
local pg=game:GetService('Players').LocalPlayer:WaitForChild('PlayerGui')
local store=game:GetService('ReplicatedStorage')
local json=game:GetService('HttpService')
local old=pg:FindFirstChild('AtlasFrecuencias')
if old then old:Destroy() end
local function make(class,parent,props)
 local obj=Instance.new(class)
 for k,v in pairs(props) do obj[k]=v end
 obj.Parent=parent
 return obj
end
local rgb,u=Color3.fromRGB,UDim2.new
local mint,ice,navy=rgb(94,234,199),rgb(226,241,255),rgb(12,25,42)
local gui=make('ScreenGui',pg,{Name='AtlasFrecuencias',ResetOnSpawn=false,DisplayOrder=45})
local box=make('Frame',gui,{Size=u(.94,0,.68,0),AnchorPoint=Vector2.new(1,0),Position=u(.98,0,.08,0),BackgroundColor3=navy,BorderSizePixel=0})
make('UISizeConstraint',box,{MaxSize=Vector2.new(450,470)})
make('UICorner',box,{CornerRadius=UDim.new(0,12)})
local function text(parent,str,pos,size,color,button)
 return make(button and 'TextButton' or 'TextLabel',parent,{Text=str,Position=pos,Size=size,TextColor3=color,TextSize=13,Font=Enum.Font.GothamMedium,TextTruncate=Enum.TextTruncate.AtEnd,BorderSizePixel=0,BackgroundColor3=rgb(25,51,73),BackgroundTransparency=button and 0 or 1})
end
local title=text(box,'ATLAS   /   FRECUENCIAS     −',u(0,8,0,7),u(1,-53,0,30),mint,true)
text(box,'×',u(1,-39,0,7),u(0,31,0,30),ice,true).Activated:Connect(function() gui:Destroy() end)
local status=text(box,'',u(0,5,0,40),u(1,-10,0,24),ice)
local list=make('ScrollingFrame',box,{Size=u(1,-16,1,-76),Position=u(0,8,0,66),ScrollBarThickness=4,CanvasSize=u(),BackgroundTransparency=1,BorderSizePixel=0})
title.Activated:Connect(function()
 list.Visible=not list.Visible
 status.Visible=list.Visible
 box.Size=list.Visible and u(.94,0,.68,0) or u(.94,0,0,44)
 title.Text=list.Visible and 'ATLAS   /   FRECUENCIAS     −' or 'ATLAS   /   FRECUENCIAS     +'
end)
local opened={true,true}
local data=aggregate({})
local function draw()
 list:ClearAllChildren()
 local y=0
 local function line(values,color)
  local x=0
  for i,w in ipairs({.39,.17,.23,.21}) do
   text(list,values[i],u(x,0,0,y),u(w,-4,0,26),color)
   x=x+w
  end
  y=y+27
 end
 for i,group in ipairs(data) do
  local items,n=group[1],group[2]
  local name=i==1 and 'Frutas' or 'Eventos marinos'
  local label=(opened[i] and '−   ' or '+   ')..name..'   ·   '..n..(i==1 and ' giros' or ' salidas')
  local index=i
  text(list,label,u(0,0,0,y),u(1,-6,0,32),mint,true).Activated:Connect(function() opened[index]=not opened[index] draw() end)
  y=y+35
  if opened[i] then
   local names={}
   for k in pairs(items) do table.insert(names,k) end
   table.sort(names,function(a,b) if items[a].n==items[b].n then return a<b end return items[a].n>items[b].n end)
   line({i==1 and 'Fruta' or 'Evento','Casos','Frec. %',i==1 and '' or '1.º medio'},mint)
   if #names==0 then line({n==0 and 'Sin muestras' or 'Sin encuentros','—','—',''},ice) end
   for _,k in ipairs(names) do
    local s=items[k]
    local t=s.total and math.floor(s.total/s.n+.5)
    local p=100*s.n/n
    line({k,tostring(s.n),p<.005 and '<0.005%' or string.format('%.2f%%',p),t and string.format('%d:%02d',math.floor(t/60),t%60) or ''},ice)
   end
   y=y+8
  end
 end
 list.CanvasSize=u(0,0,0,y)
end
local last
local function update(raw)
 local ok,rows=pcall(function() return json:JSONDecode(raw) end)
 if not ok or type(rows)~='table' or not raw:match('^%s*%[') then
  status.Text='Datos inválidos · Se conserva la última lectura'
  return
 end
 data=aggregate(rows)
 status.Text='Frecuencias observadas · '..os.date('%H:%M:%S')
 draw()
end
status.Text='Sin fuente de resultados · Solo lectura'
draw()
while gui.Parent do
 local source=store:FindFirstChild('AtlasResultados')
 local raw=source and source:IsA('StringValue') and source.Value or nil
 if raw~=last then
  last=raw
  if raw then update(raw) else status.Text='Fuente desconectada · Última lectura' end
 end
 task.wait(2)
end
