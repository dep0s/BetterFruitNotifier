-- Fruit notifier | cliente. V2.1 | Barra superior.
local Players = game:GetService("Players")
local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
local old = gui:FindFirstChild("FruitObserverLocal")
if old then old:Destroy() end
local token = Instance.new("ScreenGui")
token.Name = "FruitObserverLocal"
token.ResetOnSpawn = false
token.Parent = gui
local function notify(title, body)
    print(title, body)
    task.spawn(function()
        for i=1,5 do
            if not token.Parent then return end
            if pcall(function()
                game:GetService("StarterGui"):SetCore("SendNotification", {
                    Title=title, Text=body, Duration=8
                })
            end) then return end
            task.wait(0.5)
        end
    end)
end
local function field(obj,key)
    local v = obj:GetAttribute(key)
    if v ~= nil then return v end
    local child = obj:FindFirstChild(key)
    if child and child:IsA("ValueBase") then return child.Value end
end
local function location(f, pos)
    local sea = field(f,"Sea") or Players.LocalPlayer:GetAttribute("Sea") or workspace:GetAttribute("Sea")
    local island = field(f,"Island")
    local zones = workspace:FindFirstChild("IslandZones")
    if not island and zones then
        local area = math.huge
        for _,z in zones:GetChildren() do
            if z:IsA("BasePart") and (not sea or not field(z,"Sea") or tostring(field(z,"Sea")) == tostring(sea)) then
                local p,s = z.CFrame:PointToObjectSpace(pos),z.Size
                if math.abs(p.X)<=s.X/2 and math.abs(p.Z)<=s.Z/2 and s.X*s.Z<area then
                    island,area = z.Name,s.X*s.Z
                end
            end
        end
    end
    return tostring(island or "Isla desconocida").." · Mar "..tostring(sea or "?")
end
token.DisplayOrder = 100
local rgb = Color3.fromRGB
local dark = rgb(30,30,30)
local function box(x,w,color,text,button)
    local b = Instance.new(button and "TextButton" or "TextLabel")
    b.Position = UDim2.fromScale(x,0.01)
    b.Size = UDim2.fromScale(w,0.08)
    b.BackgroundColor3 = color
    b.BackgroundTransparency = button and 0 or 0.08
    b.TextColor3 = rgb(255,255,255)
    b.Font = Enum.Font.GothamBold
    b.AutoLocalize = false
    b.TextScaled = true
    b.TextWrapped = true
    b.Text = text
    local r = Instance.new("UICorner")
    r.CornerRadius = UDim.new(button and 0.5 or 0.2,0)
    r.Parent = b
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0.06,0)
    pad.PaddingRight = pad.PaddingLeft
    pad.PaddingTop = UDim.new(0.06,0)
    pad.PaddingBottom = pad.PaddingTop
    pad.Parent = b
    b.Parent = token
    return b
end
local close = box(.10,.10,rgb(255,100,100),"Cerrar",true)
local filter = box(.225,.10,dark,"Todas",true)
local panel = box(.35,.30,dark,"Buscando frutas…",false)
local alerts = box(.675,.10,rgb(85,134,240),"Avisos\nSí",true)
local esp = box(.80,.10,rgb(46,181,93),"ESP\nSí",true)
local modes = {"Todas","Naturales","Soltadas","Sin datos"}
local mode, sound, tags = 1,true,true
close.Activated:Connect(function() token:Destroy() end)
filter.Activated:Connect(function()
    mode = mode%#modes+1
    filter.Text = modes[mode]
end)
alerts.Activated:Connect(function()
    sound = not sound
    alerts.Text = sound and "Avisos\nSí" or "Avisos\nNo"
end)
esp.Activated:Connect(function()
    tags = not tags
    esp.Text = tags and "ESP\nSí" or "ESP\nNo"
    esp.BackgroundColor3 = tags and rgb(46,181,93) or dark
end)
local function marker()
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(185,44)
    bb.StudsOffsetWorldSpace = Vector3.new(0,3,0)
    bb.AlwaysOnTop = true
    local label = Instance.new("TextLabel")
    label.Name = "Title"
    label.AutoLocalize = false
    label.Size = UDim2.fromScale(1,1)
    label.BackgroundColor3 = dark
    label.BackgroundTransparency = 0.18
    label.TextColor3 = rgb(255,255,255)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 15
    label.Parent = bb
    Instance.new("UICorner").Parent = label
    bb.Parent = token
    return bb
end
local seen = {}
local function update()
    local char = Players.LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local active, count, total, best = {},0,0,nil
    local function inspect(f)
        if not (f:IsA("Tool") or f:IsA("Model") or f:IsA("BasePart")) then return end
        local name = field(f,"FruitName")
        local raw = f.Name:match("^%s*(.-)%s*$")
        local lower = raw:lower()
        if not (name or lower=="fruit" or lower:match(" fruit$") or lower:match("^fruta de ")) then return end
        local part = f:IsA("BasePart") and f or f:FindFirstChildWhichIsA("BasePart",true)
        if not part or not (name or f:IsA("Tool") or f:FindFirstChild("Handle")) then return end
        total = total+1
        active[f] = true
        local origin = tostring(field(f,"Origin") or field(f,"SpawnType")):lower()
        local kind = 4
        if origin=="natural" then kind=2
        elseif origin=="dropped" or origin=="playerdrop" then kind=3 end
        local visible = mode==1 or mode==kind
        local title = tostring(name or (lower~="fruit" and raw or "Fruta sin identificar"))
        local info = ({"","Natural","Soltada","Origen desconocido"})[kind].." · "..location(f,part.Position)
        local bb = seen[f]
        if not bb then
            bb = marker()
            seen[f] = bb
            if sound and visible then notify(title,info) end
        end
        bb.Adornee = part
        bb.Enabled = tags and visible
        if not visible then return end
        count = count+1
        local d = root and (root.Position-part.Position).Magnitude or math.huge
        local distance = root and (math.floor(d+0.5).." studs") or "Sin distancia"
        bb.Title.Text = title.."\n"..distance
        if not best or d<best.d then best={d=d,title=title,info=info,distance=distance} end
    end
    for _,f in workspace:GetChildren() do inspect(f) end
    local folder = workspace:FindFirstChild("Fruits")
    if folder then
        for _,f in folder:GetChildren() do inspect(f) end
    end
    for f,bb in pairs(seen) do
        if not active[f] then bb:Destroy() seen[f]=nil end
    end
    local counter = mode==1 and ("Total: "..total) or (count.." de "..total)
    if best then
        panel.Text = (root and "Más cercana: " or "")..best.title.."\n"..best.distance.."  |  "..counter.."\n"..best.info
    else
        panel.Text = (total==0 and "Sin frutas visibles" or "Sin coincidencias").."\n"..counter
    end
end
while token.Parent do
    local ok,err = pcall(update)
    if not ok then
        panel.Text = "Error de lectura · Ver F9"
        warn("[FruitClient] "..tostring(err))
    end
    task.wait(ok and 0.5 or 3)
end
