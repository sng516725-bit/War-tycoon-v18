-- War Tycoon Rage Mod Menu | Complete Single-File Build
-- Гарячі клавіші:
--   INSERT / RightShift : відкрити або закрити меню
--   ПКМ (утримувати)    : Aimbot
--   F                   : Fly (W/A/S/D + Space + LeftControl/C)
--   R                   : RPG Spam / Rapid Fire
--   END                 : повна вигрузка скрипта та очищення ресурсів

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local Config = {
    Unloaded = false,
    MenuOpen = true,
    MenuMinimized = false,
    Aimbot = {
        Enabled = true,
        TeamCheck = true,
        WallCheck = true,
        FOV = 180,
        ShowFOV = true,
        Smoothness = 1, -- 1 = миттєвий снап, >1 = плавна інтерполяція
        TargetPart = "Head"
    },
    ESP = {
        Enabled = true,
        TeamCheck = true,
        ShowBoxes = true,
        ShowTracers = true,
        ShowInfo = true,
        EnemyColor = Color3.fromRGB(255, 55, 55),
        TeamColor = Color3.fromRGB(60, 220, 125)
    },
    Fly = {
        Enabled = false,
        Speed = 95
    },
    RPGSpam = {
        Enabled = false,
        Delay = 0.045,
        Range = 450
    }
}

-- ==========================================
-- 1. ЖИТТЄВИЙ ЦИКЛ, РЕЄСТР ПІДКЛЮЧЕНЬ ТА ОЧИСТКА
-- ==========================================
local Connections = {}
local ESPRegistry = {}
local FlyRuntime = {
    Attachment = nil,
    LinearVelocity = nil,
    AlignOrientation = nil,
    Humanoid = nil,
    PrevPlatformStand = nil
}

local function RegisterConnection(conn)
    if conn then
        table.insert(Connections, conn)
    end
    return conn
end

local function ResolveGuiParent()
    if type(gethui) == "function" then
        local ok, customParent = pcall(gethui)
        if ok and customParent then
            return customParent
        end
    end

    local okCore, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and coreGui then
        return coreGui
    end

    return LocalPlayer:WaitForChild("PlayerGui")
end

local GuiParent = ResolveGuiParent()

local function PurgeLeftovers()
    local candidates = { GuiParent }
    local okCore, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and coreGui then
        table.insert(candidates, coreGui)
    end
    local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
    if playerGui then
        table.insert(candidates, playerGui)
    end

    for _, parentObj in ipairs(candidates) do
        local existingGui = parentObj:FindFirstChild("AvculWT_RageSuite")
        if existingGui then
            existingGui:Destroy()
        end
    end

    local existingFolder = Workspace:FindFirstChild("AvculWT_ESPAdornments")
    if existingFolder then
        existingFolder:Destroy()
    end
end

PurgeLeftovers()

local ESPAdornFolder = Instance.new("Folder")
ESPAdornFolder.Name = "AvculWT_ESPAdornments"
ESPAdornFolder.Parent = Workspace

local function ResetFlyPhysics(restoreHumanoid)
    if FlyRuntime.LinearVelocity then
        FlyRuntime.LinearVelocity:Destroy()
        FlyRuntime.LinearVelocity = nil
    end
    if FlyRuntime.AlignOrientation then
        FlyRuntime.AlignOrientation:Destroy()
        FlyRuntime.AlignOrientation = nil
    end
    if FlyRuntime.Attachment then
        FlyRuntime.Attachment:Destroy()
        FlyRuntime.Attachment = nil
    end

    if restoreHumanoid and FlyRuntime.Humanoid and FlyRuntime.Humanoid.Parent and FlyRuntime.PrevPlatformStand ~= nil then
        pcall(function()
            FlyRuntime.Humanoid.PlatformStand = FlyRuntime.PrevPlatformStand
        end)
    end

    FlyRuntime.Humanoid = nil
    FlyRuntime.PrevPlatformStand = nil
end

local function DestroyTracer(tracer)
    if not tracer then
        return
    end
    if tracer.Kind == "Drawing" and tracer.Line then
        tracer.Line.Visible = false
        pcall(function()
            tracer.Line:Remove()
        end)
    elseif tracer.Kind == "UI" and tracer.Frame then
        tracer.Frame:Destroy()
    end
end

local function DestroyPlayerESP(player)
    local entry = ESPRegistry[player]
    if not entry then
        return
    end

    if entry.Box then
        entry.Box.Adornee = nil
        entry.Box:Destroy()
    end
    if entry.Billboard then
        entry.Billboard.Adornee = nil
        entry.Billboard:Destroy()
    end
    DestroyTracer(entry.Tracer)

    ESPRegistry[player] = nil
end

local function UnloadSuite()
    if Config.Unloaded then
        return
    end

    Config.Unloaded = true
    Config.Aimbot.Enabled = false
    Config.ESP.Enabled = false
    Config.Fly.Enabled = false
    Config.RPGSpam.Enabled = false

    for i = #Connections, 1, -1 do
        local conn = Connections[i]
        if conn and conn.Connected then
            conn:Disconnect()
        end
        Connections[i] = nil
    end

    ResetFlyPhysics(true)

    for player in pairs(ESPRegistry) do
        DestroyPlayerESP(player)
    end

    PurgeLeftovers()
end

-- ==========================================
-- 2. КООРДИНАТИ ТА КАМЕРА
-- ==========================================
-- ScreenGui має IgnoreGuiInset = true, тому (0, 0) відповідає лівому верхньому краю екрана.
-- GetMouseLocation() повертає координати курсора в тому ж екранному просторі, що й WorldToViewportPoint().
local function GetScreenMousePosition()
    local loc = UserInputService:GetMouseLocation()
    return Vector2.new(loc.X, loc.Y)
end

local function GetActiveCamera()
    if not Camera or not Camera.Parent then
        Camera = Workspace.CurrentCamera
    end
    return Camera
end

-- ==========================================
-- 3. GUI МЕНЮ ТА FOV КОЛО
-- ==========================================
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "AvculWT_RageSuite"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 999999
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = GuiParent

local FOVCircle = Instance.new("Frame")
FOVCircle.Name = "FOVCircle"
FOVCircle.AnchorPoint = Vector2.new(0.5, 0.5)
FOVCircle.BackgroundTransparency = 1
FOVCircle.Size = UDim2.new(0, Config.Aimbot.FOV * 2, 0, Config.Aimbot.FOV * 2)
FOVCircle.Visible = Config.Aimbot.Enabled and Config.Aimbot.ShowFOV
FOVCircle.Parent = ScreenGui

local FOVCorner = Instance.new("UICorner", FOVCircle)
FOVCorner.CornerRadius = UDim.new(1, 0)

local FOVStroke = Instance.new("UIStroke", FOVCircle)
FOVStroke.Color = Color3.fromRGB(255, 65, 65)
FOVStroke.Thickness = 1.6
FOVStroke.Transparency = 0.15

local ReopenButton = Instance.new("TextButton")
ReopenButton.Name = "ReopenMenuButton"
ReopenButton.Size = UDim2.new(0, 120, 0, 28)
ReopenButton.Position = UDim2.new(0.015, 0, 0.12, 0)
ReopenButton.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
ReopenButton.Text = "OPEN MENU [INS]"
ReopenButton.TextColor3 = Color3.fromRGB(255, 85, 85)
ReopenButton.Font = Enum.Font.GothamBold
ReopenButton.TextSize = 11
ReopenButton.Visible = false
ReopenButton.Parent = ScreenGui
Instance.new("UICorner", ReopenButton).CornerRadius = UDim.new(0, 5)

local MainWindow = Instance.new("Frame")
MainWindow.Name = "MainWindow"
MainWindow.Size = UDim2.new(0, 290, 0, 440)
MainWindow.Position = UDim2.new(0.03, 0, 0.18, 0)
MainWindow.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
MainWindow.BorderSizePixel = 0
MainWindow.Visible = Config.MenuOpen
MainWindow.Parent = ScreenGui
Instance.new("UICorner", MainWindow).CornerRadius = UDim.new(0, 7)

local WindowStroke = Instance.new("UIStroke", MainWindow)
WindowStroke.Color = Color3.fromRGB(54, 54, 66)
WindowStroke.Thickness = 1

local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 34)
TopBar.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
TopBar.BorderSizePixel = 0
TopBar.Parent = MainWindow
Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 7)

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -76, 1, 0)
TitleLabel.Position = UDim2.new(0, 10, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "WAR TYCOON RAGE MENU"
TitleLabel.TextColor3 = Color3.fromRGB(255, 75, 75)
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextSize = 13
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar

local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Name = "MinimizeBtn"
MinimizeBtn.Size = UDim2.new(0, 24, 0, 24)
MinimizeBtn.Position = UDim2.new(1, -56, 0.5, -12)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
MinimizeBtn.Text = "-"
MinimizeBtn.TextColor3 = Color3.fromRGB(240, 240, 240)
MinimizeBtn.Font = Enum.Font.GothamBold
MinimizeBtn.TextSize = 14
MinimizeBtn.Parent = TopBar
Instance.new("UICorner", MinimizeBtn).CornerRadius = UDim.new(0, 4)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Name = "CloseBtn"
CloseBtn.Size = UDim2.new(0, 24, 0, 24)
CloseBtn.Position = UDim2.new(1, -28, 0.5, -12)
CloseBtn.BackgroundColor3 = Color3.fromRGB(170, 40, 40)
CloseBtn.Text = "X"
CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 12
CloseBtn.Parent = TopBar
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 4)

local draggingMenu = false
local dragOriginMouse = Vector2.zero
local dragOriginPos = UDim2.zero

RegisterConnection(TopBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingMenu = true
        dragOriginMouse = GetScreenMousePosition()
        dragOriginPos = MainWindow.Position
    end
end))

RegisterConnection(UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingMenu = false
    end
end))

RegisterConnection(UserInputService.InputChanged:Connect(function(input)
    if draggingMenu and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = GetScreenMousePosition() - dragOriginMouse
        MainWindow.Position = UDim2.new(
            dragOriginPos.X.Scale,
            dragOriginPos.X.Offset + delta.X,
            dragOriginPos.Y.Scale,
            dragOriginPos.Y.Offset + delta.Y
        )
    end
end))

local ScrollContainer = Instance.new("ScrollingFrame")
ScrollContainer.Name = "ScrollContainer"
ScrollContainer.Size = UDim2.new(1, -14, 1, -44)
ScrollContainer.Position = UDim2.new(0, 7, 0, 39)
ScrollContainer.BackgroundTransparency = 1
ScrollContainer.ScrollBarThickness = 3
ScrollContainer.BorderSizePixel = 0
ScrollContainer.CanvasSize = UDim2.new(0, 0, 0, 0)
ScrollContainer.Parent = MainWindow

local Layout = Instance.new("UIListLayout", ScrollContainer)
Layout.Padding = UDim.new(0, 6)
Layout.SortOrder = Enum.SortOrder.LayoutOrder

RegisterConnection(Layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    ScrollContainer.CanvasSize = UDim2.new(0, 0, 0, Layout.AbsoluteContentSize.Y + 10)
end))

local ToggleVisualSync = {}

local function SetMenuOpen(isOpen)
    Config.MenuOpen = isOpen
    MainWindow.Visible = isOpen
    ReopenButton.Visible = not isOpen
    if isOpen and Config.MenuMinimized then
        Config.MenuMinimized = false
        ScrollContainer.Visible = true
        MainWindow.Size = UDim2.new(0, 290, 0, 440)
        MinimizeBtn.Text = "-"
    end
end

RegisterConnection(CloseBtn.MouseButton1Click:Connect(function()
    SetMenuOpen(false)
end))

RegisterConnection(ReopenButton.MouseButton1Click:Connect(function()
    SetMenuOpen(true)
end))

RegisterConnection(MinimizeBtn.MouseButton1Click:Connect(function()
    Config.MenuMinimized = not Config.MenuMinimized
    ScrollContainer.Visible = not Config.MenuMinimized
    MainWindow.Size = Config.MenuMinimized and UDim2.new(0, 290, 0, 34) or UDim2.new(0, 290, 0, 440)
    MinimizeBtn.Text = Config.MenuMinimized and "+" or "-"
end))

local function AddSectionHeader(title)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -6, 0, 20)
    lbl.BackgroundTransparency = 1
    lbl.Text = string.upper(title)
    lbl.TextColor3 = Color3.fromRGB(155, 155, 175)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 10
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = ScrollContainer
end

local function AddToggleControl(syncKey, labelText, initialState, onToggle)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -6, 0, 28)
    btn.BackgroundColor3 = initialState and Color3.fromRGB(175, 42, 42) or Color3.fromRGB(30, 30, 38)
    btn.Text = string.format("%s: %s", labelText, initialState and "ON" or "OFF")
    btn.TextColor3 = Color3.fromRGB(245, 245, 245)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.Parent = ScrollContainer
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)

    local function ApplyState(state)
        btn.BackgroundColor3 = state and Color3.fromRGB(175, 42, 42) or Color3.fromRGB(30, 30, 38)
        btn.Text = string.format("%s: %s", labelText, state and "ON" or "OFF")
    end

    if syncKey then
        ToggleVisualSync[syncKey] = ApplyState
    end

    RegisterConnection(btn.MouseButton1Click:Connect(function()
        local newState = onToggle()
        ApplyState(newState)
    end))
end

local function AddSliderControl(labelText, minVal, maxVal, initialVal, step, onChange)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -6, 0, 42)
    card.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
    card.BorderSizePixel = 0
    card.Parent = ScrollContainer
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 5)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -12, 0, 18)
    lbl.Position = UDim2.new(0, 6, 0, 2)
    lbl.BackgroundTransparency = 1
    lbl.Text = string.format("%s: %s", labelText, tostring(initialVal))
    lbl.TextColor3 = Color3.fromRGB(215, 215, 225)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = card

    local bar = Instance.new("TextButton")
    bar.Size = UDim2.new(1, -12, 0, 8)
    bar.Position = UDim2.new(0, 6, 0, 26)
    bar.BackgroundColor3 = Color3.fromRGB(45, 45, 56)
    bar.Text = ""
    bar.BorderSizePixel = 0
    bar.Parent = card
    Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 4)

    local initRatio = math.clamp((initialVal - minVal) / math.max(maxVal - minVal, 1e-5), 0, 1)
    local fill = Instance.new("Frame")
    fill.Size = UDim2.new(initRatio, 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(255, 68, 68)
    fill.BorderSizePixel = 0
    fill.Parent = bar
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)

    local draggingSlider = false

    local function UpdateFromPointer()
        local barWidth = bar.AbsoluteSize.X
        if barWidth <= 0 then
            return
        end
        local pointerX = GetScreenMousePosition().X
        local ratio = math.clamp((pointerX - bar.AbsolutePosition.X) / barWidth, 0, 1)
        local rawValue = minVal + (maxVal - minVal) * ratio
        local value = (step and step > 0) and (math.floor((rawValue / step) + 0.5) * step) or rawValue
        value = math.clamp(value, minVal, maxVal)

        local finalRatio = (value - minVal) / math.max(maxVal - minVal, 1e-5)
        fill.Size = UDim2.new(finalRatio, 0, 1, 0)
        lbl.Text = string.format("%s: %s", labelText, tostring(value))
        onChange(value)
    end

    RegisterConnection(bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            draggingSlider = true
            UpdateFromPointer()
        end
    end))

    RegisterConnection(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            draggingSlider = false
        end
    end))

    RegisterConnection(UserInputService.InputChanged:Connect(function(input)
        if draggingSlider and input.UserInputType == Enum.UserInputType.MouseMovement then
            UpdateFromPointer()
        end
    end))
end

local function AddActionButton(labelText, onClick)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -6, 0, 28)
    btn.BackgroundColor3 = Color3.fromRGB(52, 34, 38)
    btn.Text = labelText
    btn.TextColor3 = Color3.fromRGB(255, 195, 195)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = ScrollContainer
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)

    RegisterConnection(btn.MouseButton1Click:Connect(onClick))
end

AddSectionHeader("Aimbot & FOV")
AddToggleControl("aimbot", "Aimbot (Hold RMB)", Config.Aimbot.Enabled, function()
    Config.Aimbot.Enabled = not Config.Aimbot.Enabled
    return Config.Aimbot.Enabled
end)
AddToggleControl("teamcheck", "Team Check", Config.Aimbot.TeamCheck, function()
    Config.Aimbot.TeamCheck = not Config.Aimbot.TeamCheck
    Config.ESP.TeamCheck = Config.Aimbot.TeamCheck
    return Config.Aimbot.TeamCheck
end)
AddToggleControl("wallcheck", "Wall Check (Raycast)", Config.Aimbot.WallCheck, function()
    Config.Aimbot.WallCheck = not Config.Aimbot.WallCheck
    return Config.Aimbot.WallCheck
end)
AddToggleControl("showfov", "Show FOV Circle", Config.Aimbot.ShowFOV, function()
    Config.Aimbot.ShowFOV = not Config.Aimbot.ShowFOV
    return Config.Aimbot.ShowFOV
end)
AddSliderControl("FOV Radius", 30, 650, Config.Aimbot.FOV, 5, function(val)
    Config.Aimbot.FOV = val
end)
AddSliderControl("Smoothness (1=Snap)", 1, 15, Config.Aimbot.Smoothness, 1, function(val)
    Config.Aimbot.Smoothness = val
end)

AddSectionHeader("ESP & Fly")
AddToggleControl("esp", "Player ESP", Config.ESP.Enabled, function()
    Config.ESP.Enabled = not Config.ESP.Enabled
    return Config.ESP.Enabled
end)
AddToggleControl("fly", "Fly [F]", Config.Fly.Enabled, function()
    Config.Fly.Enabled = not Config.Fly.Enabled
    if not Config.Fly.Enabled then
        ResetFlyPhysics(true)
    end
    return Config.Fly.Enabled
end)
AddSliderControl("Fly Speed", 25, 260, Config.Fly.Speed, 5, function(val)
    Config.Fly.Speed = val
end)

AddSectionHeader("RPG Spam")
AddToggleControl("rpg", "RPG Rapid Fire [R]", Config.RPGSpam.Enabled, function()
    Config.RPGSpam.Enabled = not Config.RPGSpam.Enabled
    return Config.RPGSpam.Enabled
end)
AddSliderControl("RPG Delay (ms)", 25, 300, math.floor(Config.RPGSpam.Delay * 1000), 5, function(val)
    Config.RPGSpam.Delay = val / 1000
end)

AddSectionHeader("System")
AddActionButton("Unload Script [END]", UnloadSuite)

RegisterConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if Config.Unloaded then
        return
    end

    if input.KeyCode == Enum.KeyCode.Insert or input.KeyCode == Enum.KeyCode.RightShift then
        SetMenuOpen(not Config.MenuOpen)
        return
    end

    if input.KeyCode == Enum.KeyCode.End then
        UnloadSuite()
        return
    end

    if gameProcessed then
        return
    end

    if input.KeyCode == Enum.KeyCode.F then
        Config.Fly.Enabled = not Config.Fly.Enabled
        if not Config.Fly.Enabled then
            ResetFlyPhysics(true)
        end
        if ToggleVisualSync.fly then
            ToggleVisualSync.fly(Config.Fly.Enabled)
        end
    elseif input.KeyCode == Enum.KeyCode.R then
        Config.RPGSpam.Enabled = not Config.RPGSpam.Enabled
        if ToggleVisualSync.rpg then
            ToggleVisualSync.rpg(Config.RPGSpam.Enabled)
        end
    end
end))

-- ==========================================
-- 4. КОМАНДИ, WALLCHECK ТА AIMBOT
-- ==========================================
local function IsTeammate(player)
    if not player or player == LocalPlayer then
        return true
    end
    if not Config.Aimbot.TeamCheck then
        return false
    end
    if LocalPlayer.Team ~= nil and player.Team ~= nil then
        return LocalPlayer.Team == player.Team
    end
    return false
end

local function ResolveAimPart(character)
    if not character then
        return nil
    end

    local head = character:FindFirstChild(Config.Aimbot.TargetPart)
    if head and head:IsA("BasePart") then
        return head
    end

    local root = character:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then
        return root
    end

    return character:FindFirstChildWhichIsA("BasePart")
end

local function IsTargetVisible(cam, targetPart, targetCharacter)
    if not Config.Aimbot.WallCheck then
        return true
    end

    local origin = cam.CFrame.Position
    local offset = targetPart.Position - origin
    if offset.Magnitude <= 0.05 then
        return true
    end

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.IgnoreWater = true
    rayParams.FilterDescendantsInstances = { LocalPlayer.Character, cam, ESPAdornFolder }

    local hit = Workspace:Raycast(origin, offset, rayParams)
    if not hit then
        return true
    end

    return hit.Instance:IsDescendantOf(targetCharacter)
end

local function AcquireBestAimTarget()
    local cam = GetActiveCamera()
    if not cam then
        return nil
    end

    local mousePos = GetScreenMousePosition()
    local bestPart = nil
    local bestDistance = Config.Aimbot.FOV

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and not IsTeammate(plr) then
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 then
                local part = ResolveAimPart(char)
                if part then
                    local screenPoint, onScreen = cam:WorldToViewportPoint(part.Position)
                    if onScreen and screenPoint.Z > 0 then
                        local dist2D = (Vector2.new(screenPoint.X, screenPoint.Y) - mousePos).Magnitude
                        if dist2D <= bestDistance and IsTargetVisible(cam, part, char) then
                            bestDistance = dist2D
                            bestPart = part
                        end
                    end
                end
            end
        end
    end

    return bestPart
end

local function ProcessAimbot()
    if not Config.Aimbot.Enabled then
        return
    end
    if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
        return
    end

    local cam = GetActiveCamera()
    local targetPart = AcquireBestAimTarget()
    if not cam or not targetPart then
        return
    end

    local goalCFrame = CFrame.lookAt(cam.CFrame.Position, targetPart.Position)
    if Config.Aimbot.Smoothness <= 1 then
        cam.CFrame = goalCFrame
    else
        local alpha = math.clamp(1 / Config.Aimbot.Smoothness, 0.05, 1)
        cam.CFrame = cam.CFrame:Lerp(goalCFrame, alpha)
    end
end

-- ==========================================
-- 5. ESP (BOXHANDLEADORNMENT + BILLBOARDGUI + ТРЕЙСЕРИ)
-- ==========================================
local function BuildTracer()
    if type(Drawing) == "table" and type(Drawing.new) == "function" then
        local ok, line = pcall(function()
            local created = Drawing.new("Line")
            created.Thickness = 1.4
            created.Transparency = 0.85
            created.Visible = false
            return created
        end)
        if ok and line then
            return { Kind = "Drawing", Line = line }
        end
    end

    local frame = Instance.new("Frame")
    frame.Name = "TracerBar"
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.BorderSizePixel = 0
    frame.Visible = false
    frame.Parent = ScreenGui
    return { Kind = "UI", Frame = frame }
end

local function RenderTracer(tracer, startPos, endPos, color, visible)
    if not tracer then
        return
    end

    if not visible then
        if tracer.Kind == "Drawing" and tracer.Line then
            tracer.Line.Visible = false
        elseif tracer.Kind == "UI" and tracer.Frame then
            tracer.Frame.Visible = false
        end
        return
    end

    if tracer.Kind == "Drawing" and tracer.Line then
        tracer.Line.From = startPos
        tracer.Line.To = endPos
        tracer.Line.Color = color
        tracer.Line.Visible = true
    elseif tracer.Kind == "UI" and tracer.Frame then
        local delta = endPos - startPos
        local length = delta.Magnitude
        if length <= 1 then
            tracer.Frame.Visible = false
            return
        end
        local mid = (startPos + endPos) * 0.5
        local angle = math.deg(math.atan2(delta.Y, delta.X))
        tracer.Frame.Size = UDim2.new(0, length, 0, 1.5)
        tracer.Frame.Position = UDim2.new(0, mid.X, 0, mid.Y)
        tracer.Frame.Rotation = angle
        tracer.Frame.BackgroundColor3 = color
        tracer.Frame.Visible = true
    end
end

local function EnsurePlayerESP(player)
    if ESPRegistry[player] then
        return ESPRegistry[player]
    end

    local box = Instance.new("BoxHandleAdornment")
    box.Name = "ESPBox_" .. player.Name
    box.AlwaysOnTop = true
    box.ZIndex = 5
    box.Transparency = 0.65
    box.Size = Vector3.new(4, 5.5, 2)
    box.Visible = false
    box.Parent = ESPAdornFolder

    local bill = Instance.new("BillboardGui")
    bill.Name = "ESPInfo_" .. player.Name
    bill.Size = UDim2.new(0, 190, 0, 34)
    bill.StudsOffset = Vector3.new(0, 3.6, 0)
    bill.AlwaysOnTop = true
    bill.Enabled = false

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.TextStrokeTransparency = 0.15
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 12
    lbl.TextWrapped = true
    lbl.Parent = bill

    local tracer = BuildTracer()

    local entry = {
        Box = box,
        Billboard = bill,
        Label = lbl,
        Tracer = tracer
    }
    ESPRegistry[player] = entry
    return entry
end

RegisterConnection(Players.PlayerRemoving:Connect(function(player)
    DestroyPlayerESP(player)
end))

local function ProcessESP()
    local cam = GetActiveCamera()
    local localRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    local bottomCenter = cam and Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y) or Vector2.zero

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LocalPlayer then
            continue
        end

        local entry = EnsurePlayerESP(plr)
        local char = plr.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")

        local teammate = IsTeammate(plr)
        local isValid = Config.ESP.Enabled
            and char ~= nil
            and root ~= nil
            and root:IsA("BasePart")
            and hum ~= nil
            and hum.Health > 0
            and (not teammate or not Config.ESP.TeamCheck)

        if not isValid then
            entry.Box.Adornee = nil
            entry.Box.Visible = false
            entry.Billboard.Adornee = nil
            entry.Billboard.Enabled = false
            RenderTracer(entry.Tracer, Vector2.zero, Vector2.zero, Color3.new(1, 1, 1), false)
            continue
        end

        local color = teammate and Config.ESP.TeamColor or Config.ESP.EnemyColor

        entry.Box.Adornee = root
        entry.Box.Color3 = color
        entry.Box.Visible = Config.ESP.ShowBoxes

        if entry.Billboard.Parent ~= root then
            entry.Billboard.Parent = root
        end
        entry.Billboard.Adornee = root
        entry.Billboard.Enabled = Config.ESP.ShowInfo
        entry.Label.TextColor3 = color

        local distanceStuds = localRoot and math.floor((root.Position - localRoot.Position).Magnitude) or 0
        entry.Label.Text = string.format("%s | %d HP | %d st", plr.Name, math.floor(hum.Health), distanceStuds)

        if Config.ESP.ShowTracers and cam then
            local screenPos, onScreen = cam:WorldToViewportPoint(root.Position)
            if onScreen and screenPos.Z > 0 then
                RenderTracer(entry.Tracer, bottomCenter, Vector2.new(screenPos.X, screenPos.Y), color, true)
            else
                RenderTracer(entry.Tracer, Vector2.zero, Vector2.zero, color, false)
            end
        else
            RenderTracer(entry.Tracer, Vector2.zero, Vector2.zero, color, false)
        end
    end
end

-- ==========================================
-- 6. FLY (ATTACHMENT + LINEARVELOCITY + ALIGNORIENTATION + РЕСПАВН)
-- ==========================================
local function EnsureFlyRig(root)
    if FlyRuntime.Attachment and FlyRuntime.Attachment.Parent == root
        and FlyRuntime.LinearVelocity and FlyRuntime.LinearVelocity.Parent == root
        and FlyRuntime.AlignOrientation and FlyRuntime.AlignOrientation.Parent == root then
        return true
    end

    ResetFlyPhysics(false)

    local att = Instance.new("Attachment")
    att.Name = "AvculFlyAttachment"
    att.Parent = root

    local lv = Instance.new("LinearVelocity")
    lv.Name = "AvculFlyLinearVelocity"
    lv.Attachment0 = att
    lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
    lv.MaxForce = 1e7
    lv.VectorVelocity = Vector3.zero
    lv.Parent = root

    local ao = Instance.new("AlignOrientation")
    ao.Name = "AvculFlyAlignOrientation"
    ao.Attachment0 = att
    ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
    ao.RigidityEnabled = false
    ao.Responsiveness = 40
    ao.MaxTorque = 1e6
    ao.CFrame = root.CFrame
    ao.Parent = root

    FlyRuntime.Attachment = att
    FlyRuntime.LinearVelocity = lv
    FlyRuntime.AlignOrientation = ao
    return true
end

local function ProcessFly()
    if not Config.Fly.Enabled then
        if FlyRuntime.Attachment or FlyRuntime.LinearVelocity or FlyRuntime.AlignOrientation then
            ResetFlyPhysics(true)
        end
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")

    if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
        ResetFlyPhysics(false)
        return
    end

    if FlyRuntime.Humanoid ~= hum then
        if FlyRuntime.Humanoid and FlyRuntime.Humanoid.Parent and FlyRuntime.PrevPlatformStand ~= nil then
            pcall(function()
                FlyRuntime.Humanoid.PlatformStand = FlyRuntime.PrevPlatformStand
            end)
        end
        FlyRuntime.Humanoid = hum
        FlyRuntime.PrevPlatformStand = hum.PlatformStand
    end

    if not hum.PlatformStand then
        hum.PlatformStand = true
    end

    if not EnsureFlyRig(root) then
        return
    end

    local cam = GetActiveCamera()
    local camCF = cam and cam.CFrame or root.CFrame
    local moveVec = Vector3.zero

    if UserInputService:IsKeyDown(Enum.KeyCode.W) then
        moveVec += camCF.LookVector
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then
        moveVec -= camCF.LookVector
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then
        moveVec += camCF.RightVector
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then
        moveVec -= camCF.RightVector
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
        moveVec += Vector3.new(0, 1, 0)
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.C) then
        moveVec -= Vector3.new(0, 1, 0)
    end

    local velocity = moveVec.Magnitude > 0 and (moveVec.Unit * Config.Fly.Speed) or Vector3.zero
    FlyRuntime.LinearVelocity.VectorVelocity = velocity

    local flatLook = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
    if flatLook.Magnitude > 1e-4 then
        FlyRuntime.AlignOrientation.CFrame = CFrame.lookAt(root.Position, root.Position + flatLook.Unit)
    end
end

RegisterConnection(LocalPlayer.CharacterRemoving:Connect(function()
    ResetFlyPhysics(false)
end))

RegisterConnection(LocalPlayer.CharacterAdded:Connect(function()
    ResetFlyPhysics(false)
end))

-- ==========================================
-- 7. RPG SPAM / RAPID FIRE
-- ==========================================
local HookedRemote = nil
local HookedMethod = nil
local HookedArgs = nil
local InvokeActive = false
local LastRPGTick = 0

local function GetEquippedTool()
    local char = LocalPlayer.Character
    if not char then
        return nil
    end
    return char:FindFirstChildOfClass("Tool")
end

local function IsRemoteInstance(obj)
    if typeof(obj) ~= "Instance" or not obj:IsDescendantOf(game) then
        return false
    end
    return obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction")
end

local function IsWeaponRemote(remote, tool)
    if not IsRemoteInstance(remote) then
        return false
    end
    if tool and remote:IsDescendantOf(tool) then
        return true
    end

    local lower = string.lower(remote.Name)
    local terms = { "fire", "shoot", "rocket", "rpg", "missile", "launcher", "projectile", "weapon", "gun", "ammo" }
    for _, term in ipairs(terms) do
        if string.find(lower, term, 1, true) then
            return true
        end
    end
    return false
end

local function IsValidNumber(n)
    return type(n) == "number" and n == n and math.abs(n) ~= math.huge
end

local function IsValidVector3(v)
    return typeof(v) == "Vector3" and IsValidNumber(v.X) and IsValidNumber(v.Y) and IsValidNumber(v.Z)
end

local function IsValidCFrame(cf)
    return typeof(cf) == "CFrame" and IsValidVector3(cf.Position)
end

local function SanitizeRemoteArguments(rawArgs, origin, aimPoint, direction, tool)
    if type(rawArgs) ~= "table" or #rawArgs == 0 then
        return { aimPoint, direction, origin }
    end

    local cleaned = {}
    for idx = 1, #rawArgs do
        local arg = rawArgs[idx]
        local argType = typeof(arg)

        if argType == "Vector3" then
            if not IsValidVector3(arg) then
                return nil
            end
            if (arg - origin).Magnitude > 25 then
                cleaned[idx] = aimPoint
            else
                cleaned[idx] = direction
            end
        elseif argType == "CFrame" then
            if not IsValidCFrame(arg) then
                return nil
            end
            cleaned[idx] = CFrame.lookAt(origin, aimPoint)
        elseif argType == "Instance" then
            if not arg:IsDescendantOf(game) then
                return nil
            end
            if arg:IsA("Tool") and tool then
                cleaned[idx] = tool
            else
                cleaned[idx] = arg
            end
        elseif argType == "number" then
            if not IsValidNumber(arg) then
                return nil
            end
            cleaned[idx] = arg
        elseif argType == "string" then
            if #arg > 200 then
                return nil
            end
            cleaned[idx] = arg
        elseif argType == "boolean" then
            cleaned[idx] = arg
        else
            return nil
        end
    end

    return cleaned
end

if type(hookmetamethod) == "function" and type(newcclosure) == "function" and type(getnamecallmethod) == "function" then
    local okHook, originalNamecall = pcall(function()
        return hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            local method = getnamecallmethod()
            if not Config.Unloaded and not checkcaller() and (method == "FireServer" or method == "InvokeServer") then
                local tool = GetEquippedTool()
                if tool and IsWeaponRemote(self, tool) then
                    HookedRemote = self
                    HookedMethod = method
                    HookedArgs = { ... }
                end
            end
            return originalNamecall(self, ...)
        end))
    end)
    if not okHook then
        HookedRemote = nil
    end
end

local function ClearLocalToolCooldowns(tool)
    if not tool then
        return
    end
    for _, desc in ipairs(tool:GetDescendants()) do
        if desc:IsA("NumberValue") or desc:IsA("IntValue") then
            local nameLower = string.lower(desc.Name)
            if string.find(nameLower, "cooldown", 1, true)
                or string.find(nameLower, "reload", 1, true)
                or string.find(nameLower, "debounce", 1, true)
                or string.find(nameLower, "delay", 1, true)
                or string.find(nameLower, "firerate", 1, true) then
                desc.Value = 0
            elseif string.find(nameLower, "ammo", 1, true)
                or string.find(nameLower, "mag", 1, true)
                or string.find(nameLower, "clip", 1, true) then
                desc.Value = math.max(desc.Value, 99)
            end
        elseif desc:IsA("BoolValue") then
            local nameLower = string.lower(desc.Name)
            if string.find(nameLower, "reload", 1, true)
                or string.find(nameLower, "cooldown", 1, true)
                or string.find(nameLower, "debounce", 1, true) then
                desc.Value = false
            end
        end
    end
end

local function GetAimWorldPoint()
    local lockedPart = AcquireBestAimTarget()
    if lockedPart then
        return lockedPart.Position
    end

    local cam = GetActiveCamera()
    local mousePos = GetScreenMousePosition()
    if cam then
        local ray = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
        return ray.Origin + ray.Direction * Config.RPGSpam.Range
    end

    local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    return hrp and (hrp.Position + hrp.CFrame.LookVector * 120) or Vector3.new(0, 10, 0)
end

local function ProcessRPGSpam()
    if not Config.RPGSpam.Enabled then
        return
    end

    local now = os.clock()
    if (now - LastRPGTick) < Config.RPGSpam.Delay then
        return
    end

    local tool = GetEquippedTool()
    if not tool or not tool:IsA("Tool") then
        return
    end

    LastRPGTick = now
    ClearLocalToolCooldowns(tool)

    local cam = GetActiveCamera()
    local handle = tool:FindFirstChild("Handle")
    local origin = (handle and handle:IsA("BasePart") and handle.Position)
        or (cam and cam.CFrame.Position)
        or Vector3.zero
    local aimPoint = GetAimWorldPoint()
    local delta = aimPoint - origin
    if delta.Magnitude <= 0.01 then
        return
    end
    local direction = delta.Unit

    pcall(function()
        tool:Activate()
    end)

    if IsRemoteInstance(HookedRemote) then
        local args = SanitizeRemoteArguments(HookedArgs, origin, aimPoint, direction, tool)
        if args then
            if HookedMethod == "FireServer" and HookedRemote:IsA("RemoteEvent") then
                pcall(function()
                    HookedRemote:FireServer(unpack(args))
                end)
            elseif HookedMethod == "InvokeServer" and HookedRemote:IsA("RemoteFunction") and not InvokeActive then
                InvokeActive = true
                task.spawn(function()
                    pcall(function()
                        HookedRemote:InvokeServer(unpack(args))
                    end)
                    InvokeActive = false
                end)
            end
        else
            HookedArgs = nil
        end
        return
    end

    for _, obj in ipairs(tool:GetDescendants()) do
        if obj:IsA("RemoteEvent") then
            pcall(function()
                obj:FireServer(aimPoint, direction, origin, tool)
            end)
        end
    end

    for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
        if obj:IsA("RemoteEvent") and IsWeaponRemote(obj, tool) then
            pcall(function()
                obj:FireServer(aimPoint, direction, origin, tool)
            end)
        end
    end
end

-- ==========================================
-- 8. ГОЛОВНИЙ ЦИКЛ КАДРУ
-- ==========================================
RegisterConnection(RunService.RenderStepped:Connect(function()
    if Config.Unloaded then
        return
    end

    local mousePos = GetScreenMousePosition()
    FOVCircle.Position = UDim2.new(0, mousePos.X, 0, mousePos.Y)
    FOVCircle.Size = UDim2.new(0, Config.Aimbot.FOV * 2, 0, Config.Aimbot.FOV * 2)
    FOVCircle.Visible = Config.Aimbot.Enabled and Config.Aimbot.ShowFOV

    ProcessAimbot()
    ProcessESP()
    ProcessFly()
    ProcessRPGSpam()
end))
