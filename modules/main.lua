return function(ctx)
    local KurooUI         = ctx.KurooUI
    local Players         = ctx.Players
    local RunService      = ctx.RunService
    local UserInputService= ctx.UserInputService
    local TeleportService = ctx.TeleportService
    local Lighting        = ctx.Lighting
    local ContentProvider = ctx.ContentProvider
    local StarterGui      = ctx.StarterGui
    local VirtualUser     = ctx.VirtualUser
    local HttpService     = ctx.HttpService
    local LocalPlayer     = ctx.LocalPlayer
    local isMobile        = ctx.isMobile
    local getCamera       = ctx.getCamera
    local notify          = ctx.notify
    local loadRemoteData  = ctx.loadRemoteData
    local KUROO_DATA_BASE = ctx.KUROO_DATA_BASE
    local window          = ctx.window
-- ========== FREECAM (KHUSUS PC, KEYBIND BISA DIUBAH) ==========
local freecam = { active = false, speed = 50, sensitivity = 0.2, angles = Vector2.new(0, 0), fov = 70 }
local isRightClicking = false

local function toggleFreecam()
    if isMobile then return end
    local cam = getCamera()
    if not cam then return end

    freecam.active = not freecam.active
    if freecam.active then
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
        freecam.fov = cam.FieldOfView
        local rx, ry = cam.CFrame:ToEulerAnglesYXZ()
        freecam.angles = Vector2.new(math.deg(ry), math.deg(rx))

        if LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") then
            LocalPlayer.Character.HumanoidRootPart.Anchored = true
        end
        cam.CameraType = Enum.CameraType.Scriptable
    else
        isRightClicking = false
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
        if LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") then
            LocalPlayer.Character.HumanoidRootPart.Anchored = false
        end
        cam.CameraType = Enum.CameraType.Custom
        cam.FieldOfView = 70
    end
end

if not isMobile then
    window:AddConnection(UserInputService.InputBegan:Connect(function(input, processed)
        if processed then return end
        if freecam.active and input.UserInputType == Enum.UserInputType.MouseButton2 then
            isRightClicking = true
            UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
        end
    end))

    window:AddConnection(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton2 then
            isRightClicking = false
            if freecam.active then
                UserInputService.MouseBehavior = Enum.MouseBehavior.Default
            end
        end
    end))

    window:AddConnection(UserInputService.InputChanged:Connect(function(input)
        if not freecam.active then return end
        if input.UserInputType == Enum.UserInputType.MouseWheel then
            local cam = getCamera()
            if cam then
                freecam.fov = math.clamp(freecam.fov - (input.Position.Z * 5), 10, 120)
                cam.FieldOfView = freecam.fov
            end
        end
    end))

    window:AddConnection(RunService.RenderStepped:Connect(function(dt)
        if not freecam.active then return end
        local cam = getCamera()
        if not cam then return end

        if isRightClicking then
            local delta = UserInputService:GetMouseDelta()
            freecam.angles = freecam.angles - (delta * freecam.sensitivity)
            freecam.angles = Vector2.new(freecam.angles.X, math.clamp(freecam.angles.Y, -80, 80))
        end

        local rot = CFrame.fromEulerAnglesYXZ(math.rad(freecam.angles.Y), math.rad(freecam.angles.X), 0)
        local move = Vector3.new()
        local vertical = 0
        local speed = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and freecam.speed * 2 or freecam.speed

        if not UserInputService:GetFocusedTextBox() then
            if UserInputService:IsKeyDown(Enum.KeyCode.W) then move = move + Vector3.new(0, 0, -1) end
            if UserInputService:IsKeyDown(Enum.KeyCode.S) then move = move + Vector3.new(0, 0, 1) end
            if UserInputService:IsKeyDown(Enum.KeyCode.A) then move = move + Vector3.new(-1, 0, 0) end
            if UserInputService:IsKeyDown(Enum.KeyCode.D) then move = move + Vector3.new(1, 0, 0) end
            if UserInputService:IsKeyDown(Enum.KeyCode.E) then vertical = vertical + 1 end
            if UserInputService:IsKeyDown(Enum.KeyCode.Q) then vertical = vertical - 1 end
        end

        local worldMove = rot:VectorToWorldSpace(move * speed * dt) + Vector3.new(0, vertical * speed * dt, 0)
        cam.CFrame = CFrame.new(cam.CFrame.Position + worldMove) * rot
    end))
end

-- ========== ANTI-AFK (RINGAN, BERBASIS EVENT IDLED) ==========
local antiAfkEnabled = false
local antiAfkConnection = nil

local function startAntiAfk()
    if antiAfkConnection then return end
    antiAfkConnection = LocalPlayer.Idled:Connect(function()
        if not antiAfkEnabled then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end)
end

local function stopAntiAfk()
    if antiAfkConnection then
        antiAfkConnection:Disconnect()
        antiAfkConnection = nil
    end
end

-- ========== ESP SYSTEM UNIVERSAL ==========
local espEnabled = false
local espColor = Color3.fromRGB(0, 150, 255)
local espData = { highlights = {}, nameTags = {}, charConns = {} }
local espConnection = nil
local playerAddedConnection = nil

local function applyEspColor(newColor)
    if typeof(newColor) ~= "Color3" then return end
    espColor = newColor
    for _, highlight in pairs(espData.highlights) do
        if highlight and highlight.Parent then
            pcall(function()
                highlight.OutlineColor = espColor
                highlight.FillColor = espColor
            end)
        end
    end
    for _, nameTag in pairs(espData.nameTags) do
        if nameTag then
            pcall(function() nameTag.Color = espColor end)
        end
    end
end

local function addESP(player)
    if player == LocalPlayer then return end
    if espData.highlights[player] then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "UniversalESP"
    highlight.FillTransparency = 0.7
    highlight.OutlineTransparency = 0.2
    highlight.OutlineColor = espColor
    highlight.FillColor = espColor

    local nameTag = nil
    if typeof(Drawing) == "table" or typeof(Drawing) == "userdata" then
        local ok, tag = pcall(function()
            local t = Drawing.new("Text")
            t.Size = 14
            t.Center = true
            t.Outline = true
            t.OutlineColor = Color3.fromRGB(0, 0, 0)
            t.Color = espColor
            t.Font = 2
            return t
        end)
        if ok then nameTag = tag end
    end

    espData.highlights[player] = highlight
    espData.nameTags[player] = nameTag

    if player.Character then highlight.Parent = player.Character end
    espData.charConns[player] = player.CharacterAdded:Connect(function(character)
        if espEnabled then highlight.Parent = character end
    end)
end

local function updateESP()
    if not espEnabled then return end
    local cam = getCamera()
    if not cam then return end
    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

    for player, highlight in pairs(espData.highlights) do
        local nameTag = espData.nameTags[player]
        local character = player.Character

        if character and character:FindFirstChild("Head") then
            local head = character.Head
            local headPos, onScreen = cam:WorldToViewportPoint(head.Position)
            local distanceText = ""
            if myRoot and character:FindFirstChild("HumanoidRootPart") then
                local distance = (myRoot.Position - character.HumanoidRootPart.Position).Magnitude
                distanceText = string.format(" [%.0fm]", distance)
            end

            if nameTag then
                if onScreen then
                    nameTag.Visible = true
                    nameTag.Position = Vector2.new(headPos.X, headPos.Y - 35)
                    nameTag.Text = player.Name .. distanceText
                else
                    nameTag.Visible = false
                end
            end
            highlight.Enabled = true
        else
            if nameTag then nameTag.Visible = false end
            highlight.Enabled = false
        end
    end
end

local function clearESP()
    for _, highlight in pairs(espData.highlights) do
        pcall(function() highlight:Destroy() end)
    end
    for _, nameTag in pairs(espData.nameTags) do
        pcall(function() nameTag:Remove() end)
    end
    for _, c in pairs(espData.charConns) do
        pcall(function() c:Disconnect() end)
    end
    espData.highlights = {}
    espData.nameTags = {}
    espData.charConns = {}
end

-- ========== Tab 1: Main ==========
local tab1 = window:AddTab({ Name = "Main" })
local section1 = tab1:AddSection({ Name = "Main Section" })

section1:AddToggle({
    Name = "ESP",
    Default = false,
    Callback = function(state)
        espEnabled = state
        if state then
            for _, player in ipairs(Players:GetPlayers()) do
                addESP(player)
            end
            playerAddedConnection = Players.PlayerAdded:Connect(function(player)
                if espEnabled then addESP(player) end
            end)
            espConnection = RunService.RenderStepped:Connect(updateESP)
        else
            if espConnection then espConnection:Disconnect(); espConnection = nil end
            if playerAddedConnection then playerAddedConnection:Disconnect(); playerAddedConnection = nil end
            clearESP()
        end
    end,
})

section1:AddColorPicker({
    Name = "Warna ESP",
    Default = espColor,
    Callback = function(col)
        applyEspColor(col)
    end,
})

section1:AddToggle({
    Name = "Anti AFK",
    Default = false,
    Callback = function(state)
        antiAfkEnabled = state
        if state then
            startAntiAfk()
        else
            stopAntiAfk()
        end
    end,
})

-- Khusus PC: Freecam (tidak ditampilkan di Mobile; Teleport Ctrl+Klik dipindah ke Tab Teleport)
if not isMobile then
    section1:AddButton({
        Name = "Toggle Freecam",
        Callback = function()
            toggleFreecam()
        end,
    })

    section1:AddKeybind({
        Name = "Freecam Keybind",
        Default = Enum.KeyCode.B,
        Callback = function()
            toggleFreecam()
        end,
    })
end

    ctx.mainTab = tab1

-- ========== MOVEMENT (ADMIN FLY, NOCLIP, INFINITE JUMP) & FPS BOOSTER ==========
local ExtraMain = {}
do
    local IDLE_ANIM_ID      = "rbxassetid://85564489381760"
    local MOVE_ANIM_ID      = "rbxassetid://96750937484869"
    local BOOST_MULT        = 1.8
    local ROTATE_SMOOTHNESS = 12

    local flyEnabled = false
    local flySpeed = 60
    local flyConn = nil
    local flyBV = nil
    local flyBG = nil
    local flyDisabledAnimate = nil
    local idleAnimObj = nil
    local moveAnimObj = nil
    local idleTrack = nil
    local moveTrack = nil
    local isMovingState = nil
    local currentRotCFrame = nil

    local function cleanupFlyAnimations()
        if idleTrack then
            pcall(function() idleTrack:Stop(0.15); idleTrack:Destroy() end)
            idleTrack = nil
        end
        if moveTrack then
            pcall(function() moveTrack:Stop(0.15); moveTrack:Destroy() end)
            moveTrack = nil
        end
        if idleAnimObj then pcall(function() idleAnimObj:Destroy() end); idleAnimObj = nil end
        if moveAnimObj then pcall(function() moveAnimObj:Destroy() end); moveAnimObj = nil end
        isMovingState = nil
    end

    local function setupFlyAnimations(hum)
        cleanupFlyAnimations()
        local animator = hum:FindFirstChildOfClass("Animator")
        if not animator then
            animator = Instance.new("Animator")
            animator.Parent = hum
        end
        for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
            pcall(function() tr:Stop(0.1) end)
        end

        local idleA = Instance.new("Animation")
        idleA.Name = "KurooFlyIdleAnim"
        idleA.AnimationId = IDLE_ANIM_ID
        idleAnimObj = idleA

        local moveA = Instance.new("Animation")
        moveA.Name = "KurooFlyMoveAnim"
        moveA.AnimationId = MOVE_ANIM_ID
        moveAnimObj = moveA

        local okIdle, trIdle = pcall(function() return animator:LoadAnimation(idleA) end)
        if okIdle and trIdle then
            trIdle.Looped = true
            trIdle.Priority = Enum.AnimationPriority.Action
            idleTrack = trIdle
        end

        local okMove, trMove = pcall(function() return animator:LoadAnimation(moveA) end)
        if okMove and trMove then
            trMove.Looped = true
            trMove.Priority = Enum.AnimationPriority.Action
            moveTrack = trMove
        end

        isMovingState = false
        if idleTrack then
            pcall(function() idleTrack:Play(0.2) end)
        end
    end

    local function setFlyAnimState(moving)
        if isMovingState == moving then return end
        isMovingState = moving
        if moving then
            if idleTrack and idleTrack.IsPlaying then pcall(function() idleTrack:Stop(0.2) end) end
            if moveTrack and not moveTrack.IsPlaying then pcall(function() moveTrack:Play(0.2) end) end
        else
            if moveTrack and moveTrack.IsPlaying then pcall(function() moveTrack:Stop(0.2) end) end
            if idleTrack and not idleTrack.IsPlaying then pcall(function() idleTrack:Play(0.2) end) end
        end
    end

    local function stopFly()
        flyEnabled = false
        if flyConn then flyConn:Disconnect(); flyConn = nil end
        if flyBV then pcall(function() flyBV:Destroy() end); flyBV = nil end
        if flyBG then pcall(function() flyBG:Destroy() end); flyBG = nil end
        currentRotCFrame = nil
        cleanupFlyAnimations()
        if flyDisabledAnimate and flyDisabledAnimate.Parent then
            pcall(function() flyDisabledAnimate.Disabled = false end)
        end
        flyDisabledAnimate = nil
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then
            pcall(function() hum.PlatformStand = false end)
        end
    end

    local function startFly()
        stopFly()
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not root or not hum or hum.Health <= 0 then
            notify("Fly", "Karakter belum siap!", 2)
            return false
        end

        flyEnabled = true
        pcall(function() hum.PlatformStand = true end)
        local animScript = char:FindFirstChild("Animate")
        if animScript and animScript:IsA("LocalScript") and not animScript.Disabled then
            pcall(function() animScript.Disabled = true end)
            flyDisabledAnimate = animScript
        end

        setupFlyAnimations(hum)

        local bv = Instance.new("BodyVelocity")
        bv.Name = "KurooFlyBV"
        bv.MaxForce = Vector3.new(9e9, 9e9, 9e9)
        bv.Velocity = Vector3.zero
        bv.Parent = root
        flyBV = bv

        local bg = Instance.new("BodyGyro")
        bg.Name = "KurooFlyBG"
        bg.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
        bg.P = 9e4
        bg.D = 1200
        bg.CFrame = root.CFrame
        bg.Parent = root
        flyBG = bg

        currentRotCFrame = root.CFrame.Rotation

        flyConn = RunService.RenderStepped:Connect(function(dt)
            if not flyEnabled then return end
            local c = LocalPlayer.Character
            local r = c and c:FindFirstChild("HumanoidRootPart")
            local h = c and c:FindFirstChildOfClass("Humanoid")
            local cam = getCamera()
            if not r or not h or h.Health <= 0 or not cam or not flyBV or not flyBV.Parent or not flyBG or not flyBG.Parent then
                stopFly()
                return
            end

            if not h.PlatformStand then
                pcall(function() h.PlatformStand = true end)
            end

            local lookFlat = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
            local horizMoveVec = Vector3.zero
            local vertMoveVec = Vector3.zero

            if not UserInputService:GetFocusedTextBox() then
                if isMobile then
                    -- Mobile: joystick MoveDirection diproyeksikan ke arah kamera 3D
                    local md = h.MoveDirection
                    if md.Magnitude > 0.05 then
                        local camFlatLook = lookFlat.Magnitude > 0.01 and lookFlat.Unit or Vector3.new(0, 0, -1)
                        local camFlatRight = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
                        camFlatRight = camFlatRight.Magnitude > 0.01 and camFlatRight.Unit or Vector3.new(1, 0, 0)
                        local fwdAmt = md:Dot(camFlatLook)
                        local rightAmt = md:Dot(camFlatRight)
                        horizMoveVec = (cam.CFrame.LookVector * fwdAmt) + (cam.CFrame.RightVector * rightAmt)
                    end
                else
                    if UserInputService:IsKeyDown(Enum.KeyCode.W) then horizMoveVec = horizMoveVec + cam.CFrame.LookVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.S) then horizMoveVec = horizMoveVec - cam.CFrame.LookVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.D) then horizMoveVec = horizMoveVec + cam.CFrame.RightVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.A) then horizMoveVec = horizMoveVec - cam.CFrame.RightVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then
                        vertMoveVec = vertMoveVec + Vector3.new(0, 1, 0)
                    end
                    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then
                        vertMoveVec = vertMoveVec - Vector3.new(0, 1, 0)
                    end
                end
            end

            local moveVec = horizMoveVec + vertMoveVec
            local isMovingHoriz = horizMoveVec.Magnitude > 0.01
            local isMovingAny = moveVec.Magnitude > 0.01

            -- Naik/turun saja (Q/E/Space/Ctrl) tetap animasi IDLE & tegak; WASD/joystick baru animasi terbang bergerak!
            setFlyAnimState(isMovingHoriz)

            local targetRot
            if isMovingHoriz then
                targetRot = cam.CFrame.Rotation
            else
                if lookFlat.Magnitude > 0.01 then
                    targetRot = CFrame.lookAt(Vector3.zero, lookFlat.Unit)
                else
                    targetRot = currentRotCFrame or r.CFrame.Rotation
                end
            end

            if isMovingAny then
                local mult = (not isMobile and UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)) and BOOST_MULT or 1.0
                flyBV.Velocity = moveVec.Unit * (flySpeed * mult)
            else
                flyBV.Velocity = Vector3.zero
            end

            local alpha = math.clamp(dt * ROTATE_SMOOTHNESS, 0, 1)
            local baseRot = currentRotCFrame or r.CFrame.Rotation
            currentRotCFrame = baseRot:Lerp(targetRot, alpha)
            flyBG.CFrame = CFrame.new(r.Position) * currentRotCFrame
        end)
        return true
    end

    -- Noclip (Cached BaseParts â€” 0% GetDescendants per frame!)
    local noclipEnabled = false
    local noclipConn = nil
    local noclipCharConn = nil
    local noclipDescConn = nil
    local noclipParts = {}

    local function rebuildNoclipCache(char)
        table.clear(noclipParts)
        if noclipDescConn then pcall(function() noclipDescConn:Disconnect() end); noclipDescConn = nil end
        if not char then return end
        for _, p in ipairs(char:GetDescendants()) do
            if p:IsA("BasePart") then
                table.insert(noclipParts, p)
            end
        end
        noclipDescConn = char.DescendantAdded:Connect(function(inst)
            if noclipEnabled and inst:IsA("BasePart") then
                table.insert(noclipParts, inst)
            end
        end)
    end

    local function setNoclip(state)
        noclipEnabled = state
        if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
        if noclipCharConn then noclipCharConn:Disconnect(); noclipCharConn = nil end
        if noclipDescConn then noclipDescConn:Disconnect(); noclipDescConn = nil end
        table.clear(noclipParts)

        if state then
            rebuildNoclipCache(LocalPlayer.Character)
            noclipCharConn = LocalPlayer.CharacterAdded:Connect(function(ch)
                task.wait(0.2)
                if noclipEnabled then rebuildNoclipCache(ch) end
            end)
            noclipConn = RunService.Stepped:Connect(function()
                if not noclipEnabled then return end
                for i = #noclipParts, 1, -1 do
                    local p = noclipParts[i]
                    if not p or not p.Parent then
                        table.remove(noclipParts, i)
                    elseif p.CanCollide then
                        p.CanCollide = false
                    end
                end
            end)
        else
            local c = LocalPlayer.Character
            if c then
                for _, name in ipairs({ "HumanoidRootPart", "Torso", "UpperTorso", "LowerTorso", "Head" }) do
                    local p = c:FindFirstChild(name)
                    if p and p:IsA("BasePart") then
                        pcall(function() p.CanCollide = true end)
                    end
                end
            end
        end
    end

    -- Infinite Jump & JumpPower
    local infJumpEnabled = false
    local customJumpPower = nil
    local defaultJumpPower = 50
    do
        local c = LocalPlayer.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if h and h.JumpPower > 0 then defaultJumpPower = math.floor(h.JumpPower + 0.5) end
    end

    local infJumpConn = UserInputService.JumpRequest:Connect(function()
        if not infJumpEnabled then return end
        local c = LocalPlayer.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if h then
            pcall(function() h:ChangeState(Enum.HumanoidStateType.Jumping) end)
        end
    end)

    local function applyJumpPower(val)
        customJumpPower = val
        local c = LocalPlayer.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if h then
            pcall(function()
                h.UseJumpPower = true
                h.JumpPower = val
            end)
        end
    end

    local charJumpConn = LocalPlayer.CharacterAdded:Connect(function(newChar)
        stopFly()
        if customJumpPower then
            local h = newChar:WaitForChild("Humanoid", 5)
            if h then
                task.wait(0.2)
                pcall(function()
                    h.UseJumpPower = true
                    h.JumpPower = customJumpPower
                end)
            end
        end
    end)

    -- ========== FPS BOOSTER PRO (3 PRESET: LIGHT / MEDIUM / EXTREME — 100% REVERSIBLE) ==========
    local fpsBoostEnabled   = false
    local fpsBoostLevel     = "Medium"
    local fpsHideOthersOn   = false
    local fpsAutoBoostOn    = false
    local fpsRenderPaused   = false
    local fpsScanToken      = 0
    local fpsCurLv          = nil
    local fpsDescConns      = {}
    local fpsSavedProps     = {}
    local fpsSavedHidden    = {}
    local fpsHidParts       = setmetatable({}, { __mode = "k" })
    local fpsHidDisplay     = setmetatable({}, { __mode = "k" })
    local fpsCurrentValue   = 60

    local FPS_LEVELS = {
        Light = {
            quality = 5, shadows = true, effects = true, env = true,
        },
        Medium = {
            quality = 2, shadows = true, effects = true, env = true,
            particles = true, clouds = true, water = true, deco = true,
            partShadows = true, reflect = true, fidelity = true, mesh = "Level03",
        },
        Extreme = {
            quality = 1, shadows = true, effects = true, env = true,
            particles = true, clouds = true, water = true, deco = true,
            partShadows = true, reflect = true, fidelity = true, mesh = "Level04",
            lights = true, materials = true, decals = true, tech = true, texture = true,
        },
    }

    local FPS_PARTICLE = { ParticleEmitter = true, Trail = true, Beam = true, Fire = true, Smoke = true, Sparkles = true }
    local FPS_LIGHT    = { PointLight = true, SpotLight = true, SurfaceLight = true }
    local FPS_EFFECT   = { BloomEffect = true, BlurEffect = true, SunRaysEffect = true, DepthOfFieldEffect = true }
    local FPS_KEEP_MAT = {
        [Enum.Material.Neon] = true,
        [Enum.Material.Glass] = true,
        [Enum.Material.ForceField] = true,
        [Enum.Material.SmoothPlastic] = true,
    }

    local function fpsRemember(inst, prop, value)
        local map = fpsSavedProps[prop]
        if not map then
            map = setmetatable({}, { __mode = "k" })
            fpsSavedProps[prop] = map
        end
        local cur = inst[prop]
        if map[inst] == nil then
            map[inst] = cur
        end
        inst[prop] = value
    end

    local function fpsRememberHidden(inst, prop, value)
        if typeof(gethiddenproperty) ~= "function" or typeof(sethiddenproperty) ~= "function" then return end
        local ok, cur = pcall(gethiddenproperty, inst, prop)
        if not ok then return end
        if not fpsSavedHidden[prop] then
            fpsSavedHidden[prop] = { inst = inst, prop = prop, orig = cur }
        end
        pcall(sethiddenproperty, inst, prop, value)
    end

    local function fpsSetProp(inst, prop, value)
        inst[prop] = value
    end

    local function fpsDisconnectDesc()
        for _, c in ipairs(fpsDescConns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(fpsDescConns)
    end

    local function fpsRestoreAll()
        fpsScanToken = fpsScanToken + 1
        for prop, map in pairs(fpsSavedProps) do
            for inst, value in pairs(map) do
                pcall(fpsSetProp, inst, prop, value)
            end
        end
        table.clear(fpsSavedProps)
        for _, h in pairs(fpsSavedHidden) do
            if typeof(sethiddenproperty) == "function" then
                pcall(sethiddenproperty, h.inst, h.prop, h.orig)
            end
        end
        table.clear(fpsSavedHidden)
    end

    local function fpsApplyTo(inst, lv)
        local cls = inst.ClassName
        if string.find(inst.Name, "Kuroo", 1, true) then return end
        if FPS_PARTICLE[cls] then
            if lv.particles then fpsRemember(inst, "Enabled", false) end
        elseif FPS_LIGHT[cls] then
            if lv.lights then fpsRemember(inst, "Enabled", false) end
        elseif FPS_EFFECT[cls] then
            if lv.effects then fpsRemember(inst, "Enabled", false) end
        elseif cls == "Decal" or cls == "Texture" then
            if lv.decals then fpsRemember(inst, "Transparency", 1) end
        elseif cls == "Clouds" then
            if lv.clouds then fpsRemember(inst, "Enabled", false) end
        elseif cls == "Terrain" then
            return
        elseif inst:IsA("BasePart") then
            local char = LocalPlayer.Character
            if char and inst:IsDescendantOf(char) then return end
            if lv.partShadows and inst.CastShadow then
                fpsRemember(inst, "CastShadow", false)
            end
            if lv.reflect and inst.Reflectance > 0 then
                fpsRemember(inst, "Reflectance", 0)
            end
            if lv.materials and not FPS_KEEP_MAT[inst.Material] then
                fpsRemember(inst, "Material", Enum.Material.SmoothPlastic)
            end
            if lv.fidelity and inst:IsA("MeshPart") and inst.RenderFidelity ~= Enum.RenderFidelity.Performance then
                fpsRemember(inst, "RenderFidelity", Enum.RenderFidelity.Performance)
            end
        end
    end

    local function fpsApplyGlobals(lv)
        local okRs, rs = pcall(function() return settings().Rendering end)
        if okRs and rs then
            pcall(function() fpsRemember(rs, "QualityLevel", Enum.QualityLevel:FromValue(lv.quality)) end)
            if lv.mesh then
                pcall(function() fpsRemember(rs, "MeshPartDetailLevel", Enum.MeshPartDetailLevel[lv.mesh]) end)
            end
            if lv.texture then
                pcall(function() fpsRemember(rs, "TextureQuality", Enum.TextureQuality.Low) end)
            end
        end
        if lv.shadows then
            pcall(fpsRemember, Lighting, "GlobalShadows", false)
        end
        if lv.env then
            pcall(fpsRemember, Lighting, "EnvironmentDiffuseScale", 0)
            pcall(fpsRemember, Lighting, "EnvironmentSpecularScale", 0)
        end
        if lv.tech then
            pcall(function() fpsRememberHidden(Lighting, "Technology", Enum.Technology.Compatibility) end)
        end
        local terrain = workspace:FindFirstChildOfClass("Terrain")
        if terrain then
            if lv.water then
                pcall(fpsRemember, terrain, "WaterWaveSize", 0)
                pcall(fpsRemember, terrain, "WaterWaveSpeed", 0)
                pcall(fpsRemember, terrain, "WaterReflectance", 0)
            end
            if lv.deco then
                fpsRememberHidden(terrain, "Decoration", false)
            end
        end
    end

    local function setFpsBooster(state)
        fpsBoostEnabled = state == true
        fpsDisconnectDesc()
        fpsRestoreAll()
        if not fpsBoostEnabled then
            fpsCurLv = nil
            return
        end

        local lv = FPS_LEVELS[fpsBoostLevel] or FPS_LEVELS.Medium
        fpsCurLv = lv
        fpsApplyGlobals(lv)

        fpsScanToken = fpsScanToken + 1
        local myToken = fpsScanToken
        task.spawn(function()
            local n = 0
            for _, root in ipairs({ workspace, Lighting }) do
                local ok, list = pcall(root.GetDescendants, root)
                if ok and list then
                    for i = 1, #list do
                        if fpsScanToken ~= myToken or not fpsBoostEnabled then return end
                        pcall(fpsApplyTo, list[i], lv)
                        n = n + 1
                        if n % 400 == 0 then task.wait() end
                    end
                end
            end
        end)

        local function onAdded(inst)
            if fpsBoostEnabled and fpsCurLv then
                pcall(fpsApplyTo, inst, fpsCurLv)
            end
        end
        fpsDescConns[1] = workspace.DescendantAdded:Connect(onAdded)
        fpsDescConns[2] = Lighting.DescendantAdded:Connect(onAdded)
    end

    local function fpsHideStep()
        for _, plr in ipairs(Players:GetPlayers()) do
            local ch = (plr ~= LocalPlayer) and plr.Character or nil
            if ch then
                for _, d in ipairs(ch:GetDescendants()) do
                    if fpsHidParts[d] == nil and d:IsA("BasePart") then
                        fpsHidParts[d] = true
                        pcall(fpsSetProp, d, "LocalTransparencyModifier", 1)
                    end
                end
                local hum = ch:FindFirstChildOfClass("Humanoid")
                if hum and fpsHidDisplay[hum] == nil then
                    fpsHidDisplay[hum] = hum.DisplayDistanceType
                    pcall(fpsSetProp, hum, "DisplayDistanceType", Enum.HumanoidDisplayDistanceType.None)
                end
            end
        end
    end

    local function fpsUnhideAll()
        for part in pairs(fpsHidParts) do
            pcall(fpsSetProp, part, "LocalTransparencyModifier", 0)
        end
        table.clear(fpsHidParts)
        for hum, v in pairs(fpsHidDisplay) do
            pcall(fpsSetProp, hum, "DisplayDistanceType", v)
        end
        table.clear(fpsHidDisplay)
    end

    local function setFpsHideOthers(on)
        fpsHideOthersOn = on == true
        if fpsHideOthersOn then
            pcall(fpsHideStep)
        else
            fpsUnhideAll()
        end
    end

    local function setFpsPause3D(off)
        local ok = pcall(function() RunService:Set3dRenderingEnabled(not off) end)
        if ok then
            fpsRenderPaused = off == true
            if fpsRenderPaused then
                notify("Pause 3D", "Layar dimatikan (AFK Saver). Matikan toggle untuk menampilkan lagi.", 3)
            end
        else
            fpsRenderPaused = false
            notify("Pause 3D", "Executor ini tidak mendukung Pause 3D.", 2.5)
        end
    end

    local fpsTogRef = nil
    local fpsAcc, fpsFrames, fpsLowSec = 0, 0, 0
    local fpsLoopConn = RunService.Heartbeat:Connect(function(dt)
        fpsFrames = fpsFrames + 1
        fpsAcc = fpsAcc + dt
        if fpsAcc < 1 then return end
        fpsCurrentValue = math.floor((fpsFrames / fpsAcc) + 0.5)
        fpsFrames = 0
        fpsAcc = 0

        if fpsHideOthersOn then
            pcall(fpsHideStep)
        end

        if fpsAutoBoostOn and not fpsBoostEnabled and not fpsRenderPaused then
            if fpsCurrentValue < 22 then
                fpsLowSec = fpsLowSec + 1
            else
                fpsLowSec = 0
            end
            if fpsLowSec >= 6 then
                fpsLowSec = 0
                setFpsBooster(true)
                if fpsTogRef and fpsTogRef.Set then pcall(function() fpsTogRef:Set(true) end) end
                notify("Auto FPS Boost", "FPS rendah terdeteksi, mode " .. fpsBoostLevel .. " diaktifkan!", 2.5)
            end
        else
            fpsLowSec = 0
        end
    end)

    -- UI Sections di Tab Main
    local sectionMove = tab1:AddSection({ Name = "Movement" })
    local flyToggle
    flyToggle = sectionMove:AddToggle({
        Name = "Fly",
        Default = false,
        Callback = function(state)
            if state then
                if startFly() then
                end
            else
                stopFly()
            end
        end,
    })

    sectionMove:AddSlider({
        Name = "Fly Speed",
        Min = 20,
        Max = 250,
        Default = 60,
        Callback = function(val)
            flySpeed = val
        end,
    })

    sectionMove:AddToggle({
        Name = "Noclip",
        Default = false,
        Callback = function(state)
            setNoclip(state)
        end,
    })

    -- Jalan di Atas Air (Non-destruktif, aman di semua map Terrain Water)
    local waterWalkEnabled = false
    local waterWalkConn = nil
    local waterWalkFloor = nil

    local function setWaterWalk(state)
        waterWalkEnabled = state
        if waterWalkConn then pcall(function() waterWalkConn:Disconnect() end); waterWalkConn = nil end
        if waterWalkFloor then pcall(function() waterWalkFloor:Destroy() end); waterWalkFloor = nil end

        if not state then return end

        local terrain = workspace:FindFirstChildOfClass("Terrain")
        local floor = Instance.new("Part")
        floor.Name = "KurooWaterWalkFloor"
        floor.Anchored = true
        floor.CanCollide = true
        floor.CanTouch = false
        floor.CanQuery = false
        floor.CastShadow = false
        floor.Transparency = 1
        floor.Size = Vector3.new(22, 0.5, 22)
        floor.CFrame = CFrame.new(0, -10000, 0)
        floor.Parent = workspace
        waterWalkFloor = floor

        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Include
        rp.FilterDescendantsInstances = terrain and { terrain } or {}
        rp.IgnoreWater = false

        waterWalkConn = RunService.Heartbeat:Connect(function()
            if not waterWalkEnabled or not waterWalkFloor or not waterWalkFloor.Parent then return end
            local char = LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            if not root or not hum then return end

            local hit = workspace:Raycast(root.Position + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), rp)
            if hit and hit.Material == Enum.Material.Water then
                waterWalkFloor.CFrame = CFrame.new(root.Position.X, hit.Position.Y - 0.25, root.Position.Z)
                if hum:GetState() == Enum.HumanoidStateType.Swimming or root.Position.Y < hit.Position.Y + 1.5 then
                    pcall(function()
                        root.CFrame = CFrame.new(root.Position.X, hit.Position.Y + 3.2, root.Position.Z) * (root.CFrame - root.CFrame.Position)
                        hum:ChangeState(Enum.HumanoidStateType.Running)
                    end)
                end
            else
                waterWalkFloor.CFrame = CFrame.new(0, -10000, 0)
            end
        end)
    end

    sectionMove:AddToggle({
        Name = "Infinite Jump",
        Default = false,
        Callback = function(state)
            infJumpEnabled = state
        end,
    })

    sectionMove:AddToggle({
        Name = "Jalan di Atas Air",
        Default = false,
        Callback = function(state)
            setWaterWalk(state)
        end,
    })

    local jpSlider = sectionMove:AddSlider({
        Name = "JumpPower",
        Min = 50,
        Max = 250,
        Default = math.clamp(defaultJumpPower, 50, 250),
        Callback = function(val)
            applyJumpPower(val)
        end,
    })

    sectionMove:AddButton({
        Name = "Reset JumpPower",
        Callback = function()
            applyJumpPower(defaultJumpPower)
            customJumpPower = nil
            if jpSlider then pcall(function() jpSlider:Set(math.clamp(defaultJumpPower, 50, 250)) end) end
            notify("JumpPower", "Dikembalikan ke default (" .. tostring(defaultJumpPower) .. ")", 2)
        end,
    })

    local sectionPerf = tab1:AddSection({ Name = "Performance (FPS Boost)" })

    sectionPerf:AddDropdown({
        Name    = "Preset FPS Boost",
        Desc    = "Light • Medium • Extreme",
        Options = { "Light", "Medium", "Extreme" },
        Default = "Medium",
        Callback = function(val)
            if FPS_LEVELS[val] then
                fpsBoostLevel = val
                if fpsBoostEnabled then
                    setFpsBooster(true)
                    notify("FPS Boost", "Preset diganti ke " .. val, 2)
                end
            end
        end,
    })

    fpsTogRef = sectionPerf:AddToggle({
        Name    = "FPS Booster",
        Desc    = "Turunkan grafis sesuai preset (otomatis kembali normal saat OFF)",
        Default = false,
        Callback = function(state)
            setFpsBooster(state)
            notify("FPS Boost", state and (fpsBoostLevel .. " mode aktif!") or "Grafis dikembalikan normal.", 2)
        end,
    })

    sectionPerf:AddToggle({
        Name    = "Hide Other Players",
        Desc    = "Sembunyikan player lain untuk FPS maksimal di server ramai",
        Default = false,
        Callback = function(state)
            setFpsHideOthers(state)
        end,
    })

    sectionPerf:AddToggle({
        Name    = "Auto Boost (FPS Rendah)",
        Desc    = "Otomatis aktif jika FPS di bawah 22",
        Default = false,
        Callback = function(state)
            fpsAutoBoostOn = state == true
        end,
    })

    sectionPerf:AddToggle({
        Name    = "Pause 3D (AFK Saver)",
        Desc    = "Matikan render 3D untuk hemat baterai/panas saat AFK",
        Default = false,
        Callback = function(state)
            setFpsPause3D(state)
        end,
    })

    -- ========== ALL EMOTE & ANIMASI (DEFAULT OFF, PERSISTENT SAAT DI-ON KAN) ==========
    local KUROO_EMOTE_URL = "https://raw.githubusercontent.com/KurooNeko874/Universal-Script/refs/heads/main/KurooEmote.lua"
    local EMOTE_CFG_FILE  = "KurooUniversal_AllEmote.json"
    local emoteReqId      = 0

    local function loadEmotePref()
        if typeof(isfile) ~= "function" or typeof(readfile) ~= "function" then return false end
        local val = false
        pcall(function()
            if not isfile(EMOTE_CFG_FILE) then return end
            local dec = HttpService:JSONDecode(readfile(EMOTE_CFG_FILE))
            if type(dec) == "table" and type(dec.enabled) == "boolean" then
                val = dec.enabled
            end
        end)
        return val
    end

    local function saveEmotePref(state)
        if typeof(writefile) ~= "function" then return end
        pcall(function()
            writefile(EMOTE_CFG_FILE, HttpService:JSONEncode({ enabled = state == true }))
        end)
    end

    local function stopKurooEmote()
        emoteReqId = emoteReqId + 1
        local env = (typeof(getgenv) == "function" and getgenv()) or _G
        if type(env.KurooEmoteCleanup) == "function" then
            pcall(env.KurooEmoteCleanup)
        end
    end

    local function startKurooEmote()
        emoteReqId = emoteReqId + 1
        local myId = emoteReqId
        task.spawn(function()
            local ok, src = pcall(function() return game:HttpGet(KUROO_EMOTE_URL) end)
            if not ok or type(src) ~= "string" or emoteReqId ~= myId then return end
            local fn = loadstring(src)
            if type(fn) == "function" and emoteReqId == myId then
                pcall(fn)
            end
        end)
    end

    local savedEmoteOn = loadEmotePref()
    local sectionEmote = tab1:AddSection({ Name = "Emote & Animasi" })
    sectionEmote:AddToggle({
        Name = "All Emote & Animasi",
        Default = savedEmoteOn,
        Callback = function(state)
            saveEmotePref(state)
            if state then
                startKurooEmote()
                notify("All Emote & Animasi", "Memuat KurooEmote...", 2)
            else
                stopKurooEmote()
            end
        end,
    })

    if savedEmoteOn then
        task.delay(0.5, startKurooEmote)
    end

    ExtraMain.Cleanup = function()
        stopFly()
        setNoclip(false)
        setWaterWalk(false)
        infJumpEnabled = false
        stopKurooEmote()
        if infJumpConn then pcall(function() infJumpConn:Disconnect() end) end
        if charJumpConn then pcall(function() charJumpConn:Disconnect() end) end
        if fpsLoopConn then pcall(function() fpsLoopConn:Disconnect() end) end
        if fpsBoostEnabled then setFpsBooster(false) end
        if fpsHideOthersOn then setFpsHideOthers(false) end
        if fpsRenderPaused then setFpsPause3D(false) end
        if customJumpPower then applyJumpPower(defaultJumpPower) end
    end
end

    window:OnUnload(function()
        pcall(function()
            if ExtraMain and ExtraMain.Cleanup then ExtraMain.Cleanup() end
        end)
        pcall(function()
            espEnabled = false
            if espConnection then espConnection:Disconnect(); espConnection = nil end
            if playerAddedConnection then playerAddedConnection:Disconnect(); playerAddedConnection = nil end
            if clearESP then clearESP() end
        end)
        pcall(function()
            antiAfkEnabled = false
            if stopAntiAfk then stopAntiAfk() end
        end)
        pcall(function()
            if freecam and freecam.active and toggleFreecam then toggleFreecam() end
        end)
    end)
end
