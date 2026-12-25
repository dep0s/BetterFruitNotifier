-- Fruit notifier | cliente. Ejecutar otra vez para detener.
local Players = game:GetService("Players")
local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
local old = gui:FindFirstChild("FruitObserverLocal")
if old then old:Destroy() return end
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
local seen = {}
local function scan(container)
    for _,f in container:GetChildren() do
        if not seen[f] and (f:IsA("Tool") or f:IsA("Model") or f:IsA("BasePart")) then
            local name = field(f,"FruitName")
            local raw = f.Name:match("^%s*(.-)%s*$")
            local lower = raw:lower()
            if name or lower=="fruit" or lower:match(" fruit$") then
                local part = f:IsA("BasePart") and f or f:FindFirstChildWhichIsA("BasePart",true)
                if part and (name or f:IsA("Tool") or f:FindFirstChild("Handle")) then
                    seen[f]=true
                    local origin = tostring(field(f,"Origin") or field(f,"SpawnType")):lower()
                    local kind = "Origen desconocido"
                    if origin=="natural" then kind="Natural"
                    elseif origin=="dropped" or origin=="playerdrop" then kind="Soltada por jugador" end
                    local title = name or (lower~="fruit" and raw or "Fruta sin identificar")
                    notify(tostring(title),kind.."\n"..location(f,part.Position))
                end
            end
        end
    end
end
notify("Avisos de frutas","Activo · Vuelve a ejecutar para apagar")
while token.Parent do
    for f in pairs(seen) do
        if not f.Parent or (f.Parent~=workspace and f.Parent~=workspace:FindFirstChild("Fruits")) then seen[f]=nil end
    end
    scan(workspace)
    local folder = workspace:FindFirstChild("Fruits")
    if folder then scan(folder) end
    task.wait(1)
end
