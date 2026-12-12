return function(ctx)
    local Players          = ctx.Players or game:GetService("Players")
    local RunService       = ctx.RunService or game:GetService("RunService")
    local UserInputService = ctx.UserInputService or game:GetService("UserInputService")
    local HttpService      = ctx.HttpService or game:GetService("HttpService")
    local StarterGui       = ctx.StarterGui or game:GetService("StarterGui")
    local Workspace        = game:GetService("Workspace")
    local CoreGui          = game:GetService("CoreGui")
    local LocalPlayer      = ctx.LocalPlayer or Players.LocalPlayer
    local isMobile         = ctx.isMobile
    local getCamera        = ctx.getCamera or function() return workspace.CurrentCamera end
    local notify           = ctx.notify or function() end
    local loadRemoteData   = ctx.loadRemoteData
    local KUROO_DATA_BASE  = ctx.KUROO_DATA_BASE
    local window           = ctx.window

    -- ========== STATE ==========
    local focusHeadEnabled  = false
    local presetCamEnabled  = false
    local activePreset      = "Drone Orbit"
    local mobileHudEnabled  = isMobile and true or false

    local droneHeight       = 12   -- Stud (-10 .. 80)
    local droneSpeed        = 2    -- Kecepatan orbit (-10 .. 10)
    local droneDistance     = 18   -- Jarak zoom (4 .. 80)
    local droneTilt         = 0    -- Kemiringan / Roll (-60 .. 60)
    local droneAngle        = 0
    local cinematicTime     = 0    -- Radian orbit

    local savedCameraType   = nil
    local savedCameraSubj   = nil
    local renderConn        = nil
    local wheelConn         = nil
    local charAddedConn     = nil
    local mobileGui         = nil
    local mobileStroke      = nil

    local holdState = {
        tiltLeft  = false,
        tiltRight = false,
        zoomIn    = false,
        zoomOut   = false,
        up        = false,
        down      = false,
    }

    local togHeadRef, togPresetRef, togHudRef
    local sldHeightRef, sldDistRef, sldTiltRef
    local syncingUI = false

    -- ========== HELPERS ==========
    local function getCharParts()
        local char = LocalPlayer and LocalPlayer.Character
        if not char then return nil, nil, nil, nil end
        local head = char:FindFirstChild("Head")
        local hrp  = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso")
        local hum  = char:FindFirstChildOfClass("Humanoid")
        return char, head, hrp, hum
    end

    local function getAccentColor()
        if ctx.CurrentTheme == "DeathNote" then
            return Color3.fromHex("#4F7CAC")
        end
        return Color3.fromHex("#E60012")
    end

    local function saveCameraBaseline()
        local cam = getCamera()
        if not cam then return end
        if savedCameraType == nil then
            savedCameraType = cam.CameraType
            savedCameraSubj = cam.CameraSubject
        end
    end

    local function restoreCameraBaseline()
        local cam = getCamera()
        if cam then
            cam.CameraType = (savedCameraType and savedCameraType ~= Enum.CameraType.Scriptable)
                and savedCameraType or Enum.CameraType.Custom
            local _, head, _, hum = getCharParts()
            if focusHeadEnabled and head then
                cam.CameraSubject = head
            elseif hum then
                cam.CameraSubject = hum
            elseif savedCameraSubj and savedCameraSubj.Parent then
                cam.CameraSubject = savedCameraSubj
            end
        end
        if not presetCamEnabled then
            savedCameraType = nil
            savedCameraSubj = nil
        end
    end

    local function applyFocusHeadSubject()
        local cam = getCamera()
        if not cam then return end
        local _, head, _, hum = getCharParts()
        if focusHeadEnabled then
            if head then
                cam.CameraSubject = head
            end
        else
            if hum then
                cam.CameraSubject = hum
            end
        end
    end

    local function syncSliderSafe(sld, val)
        if not sld or not sld.Set then return end
        syncingUI = true
        pcall(function() sld:Set(val) end)
        syncingUI = false
    end

    -- ========== MOBILE FLOATING HUD ==========
    local function destroyMobileHud()
        for k in pairs(holdState) do holdState[k] = false end
        mobileStroke = nil
        if mobileGui and mobileGui.Parent then
            pcall(function() mobileGui:Destroy() end)
        end
        mobileGui = nil
    end

    local function buildMobileHud()
        destroyMobileHud()
        if not (presetCamEnabled and mobileHudEnabled) then return end

        local sg = Instance.new("ScreenGui")
        sg.Name = "KurooCameraMobileHUD"
        sg.ResetOnSpawn = false
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg.Parent = game:GetService("CoreGui") end)
        if not sg.Parent then
            sg.Parent = LocalPlayer:WaitForChild("PlayerGui")
        end
        mobileGui = sg

        local panel = Instance.new("Frame")
        panel.Name = "DronePad"
        panel.Size = UDim2.fromOffset(186, 134)
        panel.Position = UDim2.new(1, -200, 0.5, -67)
        panel.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
        panel.BackgroundTransparency = 0.12
        panel.BorderSizePixel = 0
        panel.Active = true
        panel.Parent = sg

        local pCorner = Instance.new("UICorner")
        pCorner.CornerRadius = UDim.new(0, 10)
        pCorner.Parent = panel

        local pStroke = Instance.new("UIStroke")
        pStroke.Color = getAccentColor()
        pStroke.Thickness = 1.4
        pStroke.Transparency = 0.25
        pStroke.Parent = panel
        mobileStroke = pStroke

        local header = Instance.new("TextLabel")
        header.Size = UDim2.new(1, 0, 0, 24)
        header.BackgroundColor3 = Color3.fromRGB(26, 26, 34)
        header.BackgroundTransparency = 0.1
        header.Text = "Camera Controls"
        header.TextColor3 = Color3.fromRGB(255, 255, 255)
        header.Font = Enum.Font.GothamBold
        header.TextSize = 11
        header.Parent = panel

        local hCorner = Instance.new("UICorner")
        hCorner.CornerRadius = UDim.new(0, 10)
        hCorner.Parent = header

        local dragging, dragStart, startPos = false, nil, nil
        header.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = inp.Position
                startPos = panel.Position
                inp.Changed:Connect(function()
                    if inp.UserInputState == Enum.UserInputState.End then
                        dragging = false
                    end
                end)
            end
        end)
        UserInputService.InputChanged:Connect(function(inp)
            if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
                local delta = inp.Position - dragStart
                panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
            end
        end)

        local function makeHoldBtn(text, x, y, w, h, holdKey, onTap)
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.fromOffset(w, h)
            btn.Position = UDim2.fromOffset(x, y)
            btn.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
            btn.Text = text
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 11
            btn.AutoButtonColor = true
            btn.Parent = panel

            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, 6)
            c.Parent = btn

            if holdKey then
                btn.InputBegan:Connect(function(inp)
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                        holdState[holdKey] = true
                        btn.BackgroundColor3 = getAccentColor()
                    end
                end)
                btn.InputEnded:Connect(function(inp)
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                        holdState[holdKey] = false
                        btn.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
                    end
                end)
            elseif onTap then
                btn.MouseButton1Click:Connect(onTap)
            end
            return btn
        end

        makeHoldBtn("Z (-)",  8,  32, 54, 28, "tiltLeft")
        makeHoldBtn("0°",     66, 32, 54, 28, nil, function()
            droneTilt = 0
            syncSliderSafe(sldTiltRef, 0)
        end)
        makeHoldBtn("X (+)", 124, 32, 54, 28, "tiltRight")

        makeHoldBtn("Zoom +",  8, 66, 83, 28, "zoomIn")
        makeHoldBtn("Zoom -", 95, 66, 83, 28, "zoomOut")

        makeHoldBtn("Tinggi ▲",  8, 100, 83, 28, "up")
        makeHoldBtn("Tinggi ▼", 95, 100, 83, 28, "down")
    end

    ctx._themeListeners = ctx._themeListeners or {}
    table.insert(ctx._themeListeners, function()
        if mobileStroke and mobileStroke.Parent then
            mobileStroke.Color = getAccentColor()
        end
    end)

    -- ========== CAMERA LOOP ==========
    local function stopPresetLoop()
        if renderConn then
            pcall(function() renderConn:Disconnect() end)
            renderConn = nil
        end
        if wheelConn then
            pcall(function() wheelConn:Disconnect() end)
            wheelConn = nil
        end
    end

    local function startPresetLoop()
        if renderConn then return end

        wheelConn = UserInputService.InputChanged:Connect(function(input, gameProcessed)
            if not presetCamEnabled or gameProcessed then return end
            if input.UserInputType == Enum.UserInputType.MouseWheel then
                local step = (input.Position.Z > 0) and -2.5 or 2.5
                droneDistance = math.clamp(droneDistance + step, 4, 80)
                syncSliderSafe(sldDistRef, math.floor(droneDistance + 0.5))
            end
        end)

        renderConn = RunService.RenderStepped:Connect(function(dt)
            if not presetCamEnabled then return end
            local cam = getCamera()
            local _, head, hrp = getCharParts()
            if not cam or not hrp then return end

            -- Input Keyboard Z / X untuk kemiringan
            local typing = UserInputService:GetFocusedTextBox() ~= nil
            local tiltDir = 0
            if not typing then
                if UserInputService:IsKeyDown(Enum.KeyCode.Z) then tiltDir = tiltDir - 1 end
                if UserInputService:IsKeyDown(Enum.KeyCode.X) then tiltDir = tiltDir + 1 end
            end
            if holdState.tiltLeft  then tiltDir = tiltDir - 1 end
            if holdState.tiltRight then tiltDir = tiltDir + 1 end

            if tiltDir ~= 0 then
                droneTilt = math.clamp(droneTilt + (tiltDir * 45 * dt), -60, 60)
                syncSliderSafe(sldTiltRef, math.floor(droneTilt + 0.5))
            end

            -- Mobile HUD Zoom & Height hold
            local zoomDir = (holdState.zoomOut and 1 or 0) - (holdState.zoomIn and 1 or 0)
            if zoomDir ~= 0 then
                droneDistance = math.clamp(droneDistance + (zoomDir * 22 * dt), 4, 80)
                syncSliderSafe(sldDistRef, math.floor(droneDistance + 0.5))
            end

            local hDir = (holdState.up and 1 or 0) - (holdState.down and 1 or 0)
            if hDir ~= 0 then
                droneHeight = math.clamp(droneHeight + (hDir * 18 * dt), -10, 80)
                syncSliderSafe(sldHeightRef, math.floor(droneHeight + 0.5))
            end

            local pivot = (focusHeadEnabled and head) and head.Position or (hrp.Position + Vector3.new(0, 1.5, 0))
            local camPos

            if activePreset == "Cinematic Top-to-Front" then
                local frontDir = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
                if frontDir.Magnitude < 0.01 then frontDir = Vector3.new(0, 0, -1) else frontDir = frontDir.Unit end
                local rightDir = Vector3.new(-frontDir.Z, 0, frontDir.X)

                local speedMult = math.clamp(math.abs(droneSpeed) / 2, 0.25, 3.0)
                local spinDir = (droneSpeed < 0) and -1 or 1
                local dropDur = 3.2 / speedMult
                local holdDur = 2.5
                local riseDur = 3.2 / speedMult
                local totalDur = dropDur + holdDur + riseDur

                cinematicTime = (cinematicTime + dt) % totalDur

                local topHeight = math.max(10, droneHeight + droneDistance * 0.65)
                local topRadius = math.max(3, droneDistance * 0.28)
                local frontRadius = math.clamp(droneDistance * 0.72, 5, 45)
                local frontHeight = math.clamp(droneHeight * 0.1, -2, 6)

                local theta, radius, height
                if cinematicTime < dropDur then
                    -- Fase 1: Dari atas turun sambil rotasi ke depan
                    local u = 0.5 - 0.5 * math.cos(math.pi * (cinematicTime / dropDur))
                    theta  = spinDir * math.pi * (1 - u)
                    radius = topRadius + (frontRadius - topRadius) * u
                    height = topHeight + (frontHeight - topHeight) * u
                elseif cinematicTime < (dropDur + holdDur) then
                    -- Fase 2: Tunggu 2.5 detik tepat di depan karakter
                    theta  = 0
                    radius = frontRadius
                    height = frontHeight
                else
                    -- Fase 3: Rotasi kembali ke atas (menyambung mulus ke fase 1)
                    local u = 0.5 - 0.5 * math.cos(math.pi * ((cinematicTime - dropDur - holdDur) / riseDur))
                    theta  = -spinDir * math.pi * u
                    radius = frontRadius + (topRadius - frontRadius) * u
                    height = frontHeight + (topHeight - frontHeight) * u
                end

                local horizDir = (frontDir * math.cos(theta)) + (rightDir * math.sin(theta))
                camPos = pivot + (horizDir * radius) + Vector3.new(0, height, 0)
            else
                -- Default: Drone Orbit (Memutari Badan)
                droneAngle = droneAngle + (droneSpeed * 0.65 * dt)
                camPos = pivot + Vector3.new(
                    math.cos(droneAngle) * droneDistance,
                    droneHeight,
                    math.sin(droneAngle) * droneDistance
                )
            end

            local targetCF = CFrame.lookAt(camPos, pivot) * CFrame.Angles(0, 0, math.rad(droneTilt))
            cam.CameraType = Enum.CameraType.Scriptable
            cam.CFrame = cam.CFrame:Lerp(targetCF, math.clamp(dt * 14, 0, 1))
        end)
    end

    local function setFocusHead(state)
        focusHeadEnabled = state
        applyFocusHeadSubject()
    end

    local function setPresetCam(state)
        presetCamEnabled = state
        if state then
            saveCameraBaseline()
            local cam = getCamera()
            local _, _, hrp = getCharParts()
            if cam and hrp then
                local diff = cam.CFrame.Position - hrp.Position
                droneAngle = math.atan2(diff.Z, diff.X)
            end
            cinematicTime = 0
            startPresetLoop()
            buildMobileHud()
        else
            destroyMobileHud()
            stopPresetLoop()
            restoreCameraBaseline()
        end
    end

    charAddedConn = LocalPlayer.CharacterAdded:Connect(function(char)
        if focusHeadEnabled then
            task.spawn(function()
                local head = char:WaitForChild("Head", 5)
                if head and focusHeadEnabled and not presetCamEnabled then
                    local cam = getCamera()
                    if cam then cam.CameraSubject = head end
                end
            end)
        end
    end)

    -- ========== UI: TAB CAMERA ==========
    local tabCamera = window:AddTab({ Name = "Camera", Icon = "camera" })

    local secCam = tabCamera:AddSection({ Name = "Camera" })

    togHeadRef = secCam:AddToggle({
        Name = "Camera Focus On Head",
        Default = false,
        Callback = function(state)
            if syncingUI then return end
            setFocusHead(state)
        end,
    })

    local secDrone = tabCamera:AddSection({ Name = "Drone & Camera Preset" })

    secDrone:AddDropdown({
        Name = "Preset Kamera",
        Options = {
            "Drone Orbit",
            "Cinematic Top-to-Front",
        },
        Default = "Drone Orbit",
        Callback = function(selected)
            activePreset = selected
            cinematicTime = 0
            if presetCamEnabled then
                notify("Camera Preset", selected, 2)
            end
        end,
    })

    togPresetRef = secDrone:AddToggle({
        Name = "Aktifkan Preset Kamera",
        Desc = "Z/X: kemiringan • Scroll: zoom",
        Default = false,
        Callback = function(state)
            if syncingUI then return end
            setPresetCam(state)
        end,
    })

    sldHeightRef = secDrone:AddSlider({
        Name = "Ketinggian",
        Min = -10,
        Max = 80,
        Default = droneHeight,
        Callback = function(val)
            if syncingUI then return end
            droneHeight = val
        end,
    })

    secDrone:AddSlider({
        Name = "Kecepatan Putar (Orbit)",
        Min = -10,
        Max = 10,
        Default = droneSpeed,
        Callback = function(val)
            droneSpeed = val
        end,
    })

    sldDistRef = secDrone:AddSlider({
        Name = "Jarak / Zoom",
        Min = 4,
        Max = 80,
        Default = droneDistance,
        Callback = function(val)
            if syncingUI then return end
            droneDistance = val
        end,
    })

    sldTiltRef = secDrone:AddSlider({
        Name = "Kemiringan (Z / X)",
        Min = -60,
        Max = 60,
        Default = droneTilt,
        Callback = function(val)
            if syncingUI then return end
            droneTilt = val
        end,
    })

    togHudRef = secDrone:AddToggle({
        Name = "Mobile Controls UI",
        Default = mobileHudEnabled,
        Callback = function(state)
            mobileHudEnabled = state
            if presetCamEnabled then
                if state then buildMobileHud() else destroyMobileHud() end
            end
        end,
    })

    secDrone:AddButton({
        Name = "Reset Pengaturan",
        Callback = function()
            droneHeight   = 12
            droneSpeed    = 2
            droneDistance = 18
            droneTilt     = 0
            syncSliderSafe(sldHeightRef, droneHeight)
            syncSliderSafe(sldDistRef, droneDistance)
            syncSliderSafe(sldTiltRef, droneTilt)
            notify("Camera", "Pengaturan di-reset.", 2)
        end,
    })

    -- =========================================================================
    -- PREMIUM FEATURE: 3D DRONE CAMERA (POSISI BEBAS + POV + LANDSCAPE/PORTRAIT + HIDE UI)
    -- =========================================================================
    local premDroneEnabled    = false
    local premViewingDrone    = false
    local premOrientation     = "Landscape" -- "Landscape" | "Portrait"
    local premHideUiEnabled   = false
    local premDroneFov        = 70
    local premDroneTilt       = 0           -- -90 .. 90
    local premDroneSpeed      = 24          -- 5 .. 80

    local premDronePos        = Vector3.new(0, 10, 0)
    local premDroneYaw        = 0           -- radian
    local premDronePitch      = -0.12       -- radian (-1.35 .. 1.35)
    local premMoveDirWorld    = Vector3.zero

    local droneModel          = nil
    local droneParts          = {}          -- { { part = BasePart, offset = CFrame, kind = "body"|"rotor"|"gimbal"|"led", sign = 1|-1 } }
    local droneLedPart        = nil
    local rotorSpinAngle      = 0
    local premRenderConn      = nil
    local premWheelConn       = nil
    local premDragBeganConn   = nil
    local premDragEndedConn   = nil
    local premRightDragging   = false
    local premTouchDragId     = nil
    local premTouchLastPos    = nil
    local savedPremFov        = nil
    local savedPremCamType    = nil
    local savedPremCamSubj    = nil
    local savedCharAnchored   = nil

    local premHudGui          = nil
    local premHudSwitchBtn    = nil
    local premHudOrientBtn    = nil
    local premHudHideBtn      = nil
    local premHudStroke       = nil
    local portraitFrameGui    = nil
    local portraitLeftBar     = nil
    local portraitRightBar    = nil

    local premHold = {
        fwd = false, back = false, left = false, right = false,
        up = false, down = false, yawL = false, yawR = false,
        tiltL = false, tiltR = false, zoomIn = false, zoomOut = false,
    }

    local savedCoreGuiStates  = nil
    local savedPlayerGuis     = {}
    local playerGuiAddedConn  = nil

    local togPremDroneRef, togPremSwitchRef, togPremHideUiRef
    local drpPremOrientRef, sldPremFovRef, sldPremTiltRef
    local premSyncingUI = false

    local function syncPremToggle(ref, val)
        if not ref or not ref.Set then return end
        premSyncingUI = true
        pcall(function() ref:Set(val) end)
        premSyncingUI = false
    end

    local function syncPremSlider(ref, val)
        if not ref or not ref.Set then return end
        premSyncingUI = true
        pcall(function() ref:Set(val) end)
        premSyncingUI = false
    end

    -- ========== 100% PROCEDURAL REALISTIC 3D DRONE MODEL ==========
    local function destroyDroneModel()
        table.clear(droneParts)
        droneLedPart = nil
        if droneModel and droneModel.Parent then
            pcall(function() droneModel:Destroy() end)
        end
        droneModel = nil
    end

    local function buildDrone3DModel()
        destroyDroneModel()

        local model = Instance.new("Model")
        model.Name = "KurooDroneCamera3D"

        local COL_CARBON   = Color3.fromRGB(28, 30, 36)
        local COL_GUNMETAL = Color3.fromRGB(52, 56, 66)
        local COL_DARK_ALU = Color3.fromRGB(38, 41, 48)
        local COL_TRIM     = Color3.fromRGB(186, 30, 42)
        local COL_ROTOR    = Color3.fromRGB(22, 24, 28)
        local COL_LENS     = Color3.fromRGB(10, 14, 22)

        local function addPiece(className, size, cfOffset, color, material, kind, sign)
            local p = Instance.new(className)
            p.Size = size
            p.Color = color
            p.Material = material or Enum.Material.Slate
            p.Anchored = true
            p.CanCollide = false
            p.CanTouch = false
            p.CanQuery = false
            p.Massless = true
            p.CastShadow = false
            p.Parent = model
            table.insert(droneParts, { part = p, offset = cfOffset, kind = kind or "body", sign = sign or 1 })
            return p
        end

        -- Fuselage utama (faceted matte carbon chassis)
        addPiece("Part", Vector3.new(1.15, 0.34, 1.85), CFrame.new(0, 0, 0), COL_CARBON, Enum.Material.Slate)
        -- Top battery deck & bevel slopes
        addPiece("Part", Vector3.new(0.86, 0.20, 1.25), CFrame.new(0, 0.24, 0.08), COL_GUNMETAL, Enum.Material.SmoothPlastic)
        addPiece("WedgePart", Vector3.new(0.86, 0.22, 0.42), CFrame.new(0, 0.22, -0.75), COL_DARK_ALU, Enum.Material.Slate)
        addPiece("WedgePart", Vector3.new(0.86, 0.22, 0.36), CFrame.new(0, 0.22, 0.88) * CFrame.Angles(0, math.pi, 0), COL_DARK_ALU, Enum.Material.Slate)
        -- Belly aerodynamic tuck (WedgeParts)
        addPiece("WedgePart", Vector3.new(0.95, 0.16, 0.55), CFrame.new(0, -0.22, -0.65) * CFrame.Angles(math.pi, 0, 0), COL_DARK_ALU, Enum.Material.Slate)
        addPiece("WedgePart", Vector3.new(0.95, 0.16, 0.55), CFrame.new(0, -0.22, 0.65) * CFrame.Angles(math.pi, math.pi, 0), COL_DARK_ALU, Enum.Material.Slate)
        -- Dorsal tactical stripe & GPS fin
        addPiece("Part", Vector3.new(0.18, 0.05, 1.15), CFrame.new(0, 0.35, 0.1), COL_TRIM, Enum.Material.SmoothPlastic)
        addPiece("WedgePart", Vector3.new(0.10, 0.24, 0.30), CFrame.new(0, 0.46, 0.52), COL_CARBON, Enum.Material.Slate)

        -- Twin landing skids
        for _, side in ipairs({ -1, 1 }) do
            local sx = side * 0.58
            addPiece("Part", Vector3.new(0.08, 0.08, 1.55), CFrame.new(sx, -0.58, 0.02), COL_DARK_ALU, Enum.Material.Slate)
            addPiece("Part", Vector3.new(0.07, 0.46, 0.08), CFrame.new(sx * 0.85, -0.34, -0.45) * CFrame.Angles(0, 0, math.rad(-side * 16)), COL_GUNMETAL, Enum.Material.Slate)
            addPiece("Part", Vector3.new(0.07, 0.46, 0.08), CFrame.new(sx * 0.85, -0.34, 0.48) * CFrame.Angles(0, 0, math.rad(-side * 16)), COL_GUNMETAL, Enum.Material.Slate)
        end

        -- 4 Arm diagonal + Motor housings + Spinning Propellers
        local armSpecs = {
            { x =  1.25, z = -1.15, ang = math.rad(-42), spin =  1 },
            { x = -1.25, z = -1.15, ang = math.rad( 42), spin = -1 },
            { x =  1.25, z =  1.15, ang = math.rad( 42), spin = -1 },
            { x = -1.25, z =  1.15, ang = math.rad(-42), spin =  1 },
        }
        for _, arm in ipairs(armSpecs) do
            -- Diagonal carbon arm
            addPiece(
                "Part",
                Vector3.new(0.16, 0.11, 1.75),
                CFrame.new(arm.x * 0.52, 0.04, arm.z * 0.52) * CFrame.Angles(0, arm.ang, 0),
                COL_CARBON,
                Enum.Material.Slate
            )
            -- Cylindrical brushless motor pod
            local motor = addPiece("Part", Vector3.new(0.36, 0.24, 0.36), CFrame.new(arm.x, 0.14, arm.z), COL_GUNMETAL, Enum.Material.Metal)
            local mMesh = Instance.new("CylinderMesh")
            mMesh.Parent = motor
            -- Rotor hub cap
            local hub = addPiece("Part", Vector3.new(0.14, 0.10, 0.14), CFrame.new(arm.x, 0.29, arm.z), COL_TRIM, Enum.Material.SmoothPlastic)
            local hMesh = Instance.new("CylinderMesh")
            hMesh.Parent = hub
            -- 2-blade propeller (berputar di RenderStepped)
            addPiece("Part", Vector3.new(1.55, 0.025, 0.14), CFrame.new(arm.x, 0.30, arm.z), COL_ROTOR, Enum.Material.SmoothPlastic, "rotor", arm.spin)
            addPiece("Part", Vector3.new(0.14, 0.025, 1.55), CFrame.new(arm.x, 0.30, arm.z), COL_ROTOR, Enum.Material.SmoothPlastic, "rotor", arm.spin)
        end

        -- 2-Axis Camera Gimbal & Lens Assembly di bawah hidung (-Z)
        addPiece("Part", Vector3.new(0.30, 0.22, 0.26), CFrame.new(0, -0.24, -0.78), COL_GUNMETAL, Enum.Material.Metal, "gimbal")
        addPiece("Part", Vector3.new(0.46, 0.38, 0.46), CFrame.new(0, -0.38, -0.90), COL_CARBON, Enum.Material.Slate, "gimbal")
        local barrel = addPiece("Part", Vector3.new(0.34, 0.34, 0.28), CFrame.new(0, -0.38, -1.16), COL_DARK_ALU, Enum.Material.Metal, "gimbal")
        barrel.Shape = Enum.PartType.Cylinder
        -- Cylinder rotated along Z
        droneParts[#droneParts].offset = CFrame.new(0, -0.38, -1.16) * CFrame.Angles(0, math.rad(90), 0)

        local lens = addPiece("Part", Vector3.new(0.24, 0.24, 0.06), CFrame.new(0, -0.38, -1.29), COL_LENS, Enum.Material.Glass, "gimbal")
        lens.Reflectance = 0.25

        -- Status LED (Hijau standby / Merah saat LIVE Drone Cam)
        droneLedPart = addPiece("Part", Vector3.new(0.12, 0.06, 0.08), CFrame.new(0, -0.18, -1.04), Color3.fromRGB(60, 210, 110), Enum.Material.Neon, "gimbal")

        model.Parent = Workspace
        droneModel = model
    end

    local function setDroneLocalHidden(hidden)
        local mod = hidden and 1 or 0
        for _, item in ipairs(droneParts) do
            if item.part and item.part.Parent then
                item.part.LocalTransparencyModifier = mod
            end
        end
    end

    local function updateDroneModelTransform(dt)
        if not droneModel or not droneModel.Parent then return end
        rotorSpinAngle = (rotorSpinAngle + dt * 28) % (math.pi * 2)
        local hoverY = math.sin(os.clock() * 3.2) * 0.14
        local baseCF = CFrame.new(premDronePos + Vector3.new(0, hoverY, 0)) * CFrame.Angles(0, premDroneYaw, 0)
        local pitchCF = CFrame.Angles(premDronePitch, 0, 0)

        if droneLedPart and droneLedPart.Parent then
            droneLedPart.Color = premViewingDrone and Color3.fromRGB(235, 40, 50) or Color3.fromRGB(60, 210, 110)
        end

        for _, item in ipairs(droneParts) do
            if item.part and item.part.Parent then
                if item.kind == "rotor" then
                    item.part.CFrame = baseCF * item.offset * CFrame.Angles(0, rotorSpinAngle * item.sign, 0)
                elseif item.kind == "gimbal" then
                    local pivotCF = baseCF * CFrame.new(0, -0.24, -0.82) * pitchCF * CFrame.new(0, 0.24, 0.82)
                    item.part.CFrame = pivotCF * item.offset
                else
                    item.part.CFrame = baseCF * item.offset
                end
            end
        end
    end

    -- ========== PORTRAIT (9:16) / LANDSCAPE (16:9) FRAMING ==========
    local function updatePortraitBars()
        if not portraitLeftBar or not portraitRightBar then return end
        if premOrientation ~= "Portrait" or not premViewingDrone then
            if portraitFrameGui then portraitFrameGui.Enabled = false end
            return
        end
        local cam = getCamera()
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local targetW = math.floor(vp.Y * (9 / 16))
        local barW = math.max(0, math.floor((vp.X - targetW) / 2))
        portraitLeftBar.Size = UDim2.new(0, barW, 1, 0)
        portraitRightBar.Size = UDim2.new(0, barW, 1, 0)
        portraitRightBar.Position = UDim2.new(1, -barW, 0, 0)
        if portraitFrameGui then portraitFrameGui.Enabled = (barW > 0) end
    end

    local function ensurePortraitOverlay()
        if portraitFrameGui and portraitFrameGui.Parent then
            updatePortraitBars()
            return
        end
        local sg = Instance.new("ScreenGui")
        sg.Name = "KurooDronePortraitFrame"
        sg.IgnoreGuiInset = true
        sg.ResetOnSpawn = false
        sg.DisplayOrder = 5
        pcall(function() sg.Parent = CoreGui end)
        if not sg.Parent then sg.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        portraitFrameGui = sg

        local function makeBar(name)
            local f = Instance.new("Frame")
            f.Name = name
            f.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
            f.BorderSizePixel = 0
            f.Position = UDim2.new(0, 0, 0, 0)
            f.Parent = sg
            return f
        end
        portraitLeftBar = makeBar("LeftBar")
        portraitRightBar = makeBar("RightBar")
        updatePortraitBars()
    end

    local function destroyPortraitOverlay()
        if portraitFrameGui and portraitFrameGui.Parent then
            pcall(function() portraitFrameGui:Destroy() end)
        end
        portraitFrameGui = nil
        portraitLeftBar = nil
        portraitRightBar = nil
    end

    -- ========== HIDE UI (ROBLOX COREGUI + MAP PLAYERGUI) ==========
    local function setHideGameUi(state)
        premHideUiEnabled = state
        local pgui = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if state then
            if savedCoreGuiStates == nil then
                savedCoreGuiStates = {}
                for _, cgType in ipairs(Enum.CoreGuiType:GetEnumItems()) do
                    if cgType ~= Enum.CoreGuiType.All then
                        local ok, cur = pcall(function() return StarterGui:GetCoreGuiEnabled(cgType) end)
                        savedCoreGuiStates[cgType] = ok and cur or true
                    end
                end
            end
            pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false) end)

            if pgui then
                for _, gui in ipairs(pgui:GetChildren()) do
                    if gui:IsA("ScreenGui") and not string.find(gui.Name, "Kuroo", 1, true) then
                        if savedPlayerGuis[gui] == nil then
                            savedPlayerGuis[gui] = gui.Enabled
                        end
                        pcall(function() gui.Enabled = false end)
                    end
                end
                if not playerGuiAddedConn then
                    playerGuiAddedConn = pgui.ChildAdded:Connect(function(ch)
                        if premHideUiEnabled and ch:IsA("ScreenGui") and not string.find(ch.Name, "Kuroo", 1, true) then
                            savedPlayerGuis[ch] = ch.Enabled
                            pcall(function() ch.Enabled = false end)
                        end
                    end)
                end
            end
        else
            if playerGuiAddedConn then
                pcall(function() playerGuiAddedConn:Disconnect() end)
                playerGuiAddedConn = nil
            end
            if savedCoreGuiStates then
                for cgType, wasOn in pairs(savedCoreGuiStates) do
                    pcall(function() StarterGui:SetCoreGuiEnabled(cgType, wasOn) end)
                end
                savedCoreGuiStates = nil
            else
                pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true) end)
            end
            for gui, wasOn in pairs(savedPlayerGuis) do
                if gui and gui.Parent then
                    pcall(function() gui.Enabled = wasOn end)
                end
            end
            table.clear(savedPlayerGuis)
        end

        if premHudHideBtn and premHudHideBtn.Parent then
            premHudHideBtn.Text = premHideUiEnabled and "Show UI" or "Hide UI"
            premHudHideBtn.BackgroundColor3 = premHideUiEnabled and getAccentColor() or Color3.fromRGB(32, 32, 42)
        end
    end

    -- ========== SWITCH CAMERA KE DRONE POV / KEMBALI KE PLAYER ==========
    local function setPremViewingDrone(state)
        premViewingDrone = state
        local cam = getCamera()
        local _, _, hrp, hum = getCharParts()

        if state then
            if presetCamEnabled then setPresetCam(false) end
            if cam and savedPremCamType == nil then
                savedPremCamType = cam.CameraType
                savedPremCamSubj = cam.CameraSubject
                savedPremFov     = cam.FieldOfView
            end
            if hrp and savedCharAnchored == nil then
                savedCharAnchored = hrp.Anchored
                hrp.Anchored = true
            end
            setDroneLocalHidden(true)
            ensurePortraitOverlay()
        else
            premRightDragging = false
            premTouchDragId   = nil
            UserInputService.MouseBehavior = Enum.MouseBehavior.Default
            if hrp and savedCharAnchored ~= nil then
                hrp.Anchored = savedCharAnchored
                savedCharAnchored = nil
            end
            setDroneLocalHidden(false)
            updatePortraitBars()
            if cam then
                cam.CameraType = (savedPremCamType and savedPremCamType ~= Enum.CameraType.Scriptable)
                    and savedPremCamType or Enum.CameraType.Custom
                if focusHeadEnabled then
                    applyFocusHeadSubject()
                elseif hum then
                    cam.CameraSubject = hum
                elseif savedPremCamSubj and savedPremCamSubj.Parent then
                    cam.CameraSubject = savedPremCamSubj
                end
                if savedPremFov then
                    cam.FieldOfView = savedPremFov
                end
            end
            savedPremCamType = nil
            savedPremCamSubj = nil
            savedPremFov     = nil
        end

        if premHudSwitchBtn and premHudSwitchBtn.Parent then
            premHudSwitchBtn.Text = premViewingDrone and "Kembali ke Player" or "Switch ke Drone Cam"
            premHudSwitchBtn.BackgroundColor3 = premViewingDrone and Color3.fromRGB(36, 155, 86) or getAccentColor()
        end
        syncPremToggle(togPremSwitchRef, premViewingDrone)
    end

    -- ========== FLOATING CONTROLLER HUD (PC & MOBILE) ==========
    local function destroyPremHud()
        for k in pairs(premHold) do premHold[k] = false end
        premHudSwitchBtn = nil
        premHudOrientBtn = nil
        premHudHideBtn   = nil
        premHudStroke    = nil
        if premHudGui and premHudGui.Parent then
            pcall(function() premHudGui:Destroy() end)
        end
        premHudGui = nil
    end

    local function buildPremHud()
        destroyPremHud()
        if not premDroneEnabled then return end

        local sg = Instance.new("ScreenGui")
        sg.Name = "KurooPremDroneHUD"
        sg.ResetOnSpawn = false
        sg.DisplayOrder = 20
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg.Parent = CoreGui end)
        if not sg.Parent then sg.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        premHudGui = sg

        local panel = Instance.new("Frame")
        panel.Name = "PremDronePad"
        panel.Size = UDim2.fromOffset(224, 214)
        panel.Position = UDim2.new(1, -238, 0.5, -107)
        panel.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
        panel.BackgroundTransparency = 0.1
        panel.BorderSizePixel = 0
        panel.Active = true
        panel.Parent = sg

        local pCorner = Instance.new("UICorner")
        pCorner.CornerRadius = UDim.new(0, 10)
        pCorner.Parent = panel

        local pStroke = Instance.new("UIStroke")
        pStroke.Color = getAccentColor()
        pStroke.Thickness = 1.4
        pStroke.Transparency = 0.25
        pStroke.Parent = panel
        premHudStroke = pStroke

        local header = Instance.new("TextLabel")
        header.Size = UDim2.new(1, 0, 0, 24)
        header.BackgroundColor3 = Color3.fromRGB(26, 26, 34)
        header.BackgroundTransparency = 0.1
        header.Text = "Drone Camera 3D"
        header.TextColor3 = Color3.fromRGB(255, 255, 255)
        header.Font = Enum.Font.GothamBold
        header.TextSize = 11
        header.Parent = panel

        local hCorner = Instance.new("UICorner")
        hCorner.CornerRadius = UDim.new(0, 10)
        hCorner.Parent = header

        local dragging, dragStart, startPos = false, nil, nil
        header.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = inp.Position
                startPos = panel.Position
                inp.Changed:Connect(function()
                    if inp.UserInputState == Enum.UserInputState.End then dragging = false end
                end)
            end
        end)
        UserInputService.InputChanged:Connect(function(inp)
            if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
                local delta = inp.Position - dragStart
                panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
            end
        end)

        local function makeBtn(text, x, y, w, h, holdKey, onTap, bgOverride)
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.fromOffset(w, h)
            btn.Position = UDim2.fromOffset(x, y)
            btn.BackgroundColor3 = bgOverride or Color3.fromRGB(32, 32, 42)
            btn.Text = text
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 11
            btn.AutoButtonColor = true
            btn.Parent = panel
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, 6)
            c.Parent = btn

            if holdKey then
                btn.InputBegan:Connect(function(inp)
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                        premHold[holdKey] = true
                        btn.BackgroundColor3 = getAccentColor()
                    end
                end)
                btn.InputEnded:Connect(function(inp)
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                        premHold[holdKey] = false
                        btn.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
                    end
                end)
            elseif onTap then
                btn.MouseButton1Click:Connect(onTap)
            end
            return btn
        end

        -- Baris 1: Switch POV Button (Full Width)
        premHudSwitchBtn = makeBtn(
            premViewingDrone and "Kembali ke Player" or "Switch ke Drone Cam",
            8, 30, 208, 28, nil,
            function()
                setPremViewingDrone(not premViewingDrone)
            end,
            premViewingDrone and Color3.fromRGB(36, 155, 86) or getAccentColor()
        )

        -- Baris 2: Landscape/Portrait + Hide UI + Summon
        premHudOrientBtn = makeBtn(premOrientation, 8, 63, 72, 26, nil, function()
            premOrientation = (premOrientation == "Landscape") and "Portrait" or "Landscape"
            premHudOrientBtn.Text = premOrientation
            if drpPremOrientRef and drpPremOrientRef.Set then
                premSyncingUI = true
                pcall(function() drpPremOrientRef:Set(premOrientation) end)
                premSyncingUI = false
            end
            updatePortraitBars()
        end)

        premHudHideBtn = makeBtn(
            premHideUiEnabled and "Show UI" or "Hide UI",
            84, 63, 64, 26, nil,
            function()
                setHideGameUi(not premHideUiEnabled)
                syncPremToggle(togPremHideUiRef, premHideUiEnabled)
            end,
            premHideUiEnabled and getAccentColor() or Color3.fromRGB(32, 32, 42)
        )

        makeBtn("Summon", 152, 63, 64, 26, nil, function()
            local _, _, hrp = getCharParts()
            if hrp then
                premDronePos = (hrp.CFrame * CFrame.new(0, 3.5, -5)).Position
                local _, yaw = hrp.CFrame:ToEulerAnglesYXZ()
                premDroneYaw = yaw
            end
        end)

        -- Baris 3: Posisi (Maju / Mundur / Naik / Turun)
        makeBtn("Maju ▲",  8,   94, 50, 26, "fwd")
        makeBtn("Mundur",  61,  94, 50, 26, "back")
        makeBtn("Naik ▲",  114, 94, 50, 26, "up")
        makeBtn("Turun ▼", 167, 94, 49, 26, "down")

        -- Baris 4: Kiri / Kanan / Putar Yaw
        makeBtn("◀ Geser", 8,   124, 50, 26, "left")
        makeBtn("Geser ▶", 61,  124, 50, 26, "right")
        makeBtn("Putar ◀", 114, 124, 50, 26, "yawL")
        makeBtn("Putar ▶", 167, 124, 49, 26, "yawR")

        -- Baris 5: Tilt (Kemiringan)
        makeBtn("Tilt -",  8,   154, 66, 26, "tiltL")
        makeBtn("0°",      78,  154, 68, 26, nil, function()
            premDroneTilt = 0
            syncPremSlider(sldPremTiltRef, 0)
        end)
        makeBtn("Tilt +",  150, 154, 66, 26, "tiltR")

        -- Baris 6: Zoom POV (FOV)
        makeBtn("Zoom + (FOV)", 8,   184, 102, 24, "zoomIn")
        makeBtn("Zoom - (FOV)", 114, 184, 102, 24, "zoomOut")
    end

    -- ========== DRONE CAMERA RENDER LOOP ==========
    local function stopPremDroneLoop()
        if premRenderConn then pcall(function() premRenderConn:Disconnect() end) premRenderConn = nil end
        if premWheelConn then pcall(function() premWheelConn:Disconnect() end) premWheelConn = nil end
        if premDragBeganConn then pcall(function() premDragBeganConn:Disconnect() end) premDragBeganConn = nil end
        if premDragEndedConn then pcall(function() premDragEndedConn:Disconnect() end) premDragEndedConn = nil end
        premRightDragging = false
        premTouchDragId   = nil
    end

    local function startPremDroneLoop()
        if premRenderConn then return end

        premDragBeganConn = UserInputService.InputBegan:Connect(function(inp, gp)
            if not premViewingDrone or gp then return end
            if inp.UserInputType == Enum.UserInputType.MouseButton2 then
                premRightDragging = true
                UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
            elseif inp.UserInputType == Enum.UserInputType.Touch and premTouchDragId == nil then
                premTouchDragId = inp
                premTouchLastPos = inp.Position
            end
        end)

        premDragEndedConn = UserInputService.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton2 then
                premRightDragging = false
                if premViewingDrone then
                    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
                end
            elseif inp == premTouchDragId then
                premTouchDragId = nil
                premTouchLastPos = nil
            end
        end)

        premWheelConn = UserInputService.InputChanged:Connect(function(inp, gp)
            if not premViewingDrone then return end
            if not gp and inp.UserInputType == Enum.UserInputType.MouseWheel then
                premDroneFov = math.clamp(premDroneFov - (inp.Position.Z * 4), 15, 110)
                syncPremSlider(sldPremFovRef, math.floor(premDroneFov + 0.5))
            elseif inp == premTouchDragId and inp.UserInputType == Enum.UserInputType.Touch and premTouchLastPos then
                local d = inp.Position - premTouchLastPos
                premTouchLastPos = inp.Position
                premDroneYaw   = premDroneYaw - (d.X * 0.0045)
                premDronePitch = math.clamp(premDronePitch - (d.Y * 0.0045), -1.35, 1.35)
            end
        end)

        premRenderConn = RunService.RenderStepped:Connect(function(dt)
            if not premDroneEnabled then return end

            -- Rotasi mouse kanan saat di dalam Drone POV
            if premViewingDrone and premRightDragging then
                local delta = UserInputService:GetMouseDelta()
                premDroneYaw   = premDroneYaw - (delta.X * 0.004)
                premDronePitch = math.clamp(premDronePitch - (delta.Y * 0.004), -1.35, 1.35)
            end

            -- Yaw dari tombol HUD
            local yawDir = (premHold.yawL and 1 or 0) - (premHold.yawR and 1 or 0)
            if yawDir ~= 0 then
                premDroneYaw = premDroneYaw + (yawDir * 1.8 * dt)
            end

            -- Kemiringan (Tilt Z/X atau tombol HUD)
            local typing = UserInputService:GetFocusedTextBox() ~= nil
            local tiltDir = (premHold.tiltR and 1 or 0) - (premHold.tiltL and 1 or 0)
            if premViewingDrone and not typing then
                if UserInputService:IsKeyDown(Enum.KeyCode.Z) then tiltDir = tiltDir - 1 end
                if UserInputService:IsKeyDown(Enum.KeyCode.X) then tiltDir = tiltDir + 1 end
            end
            if tiltDir ~= 0 then
                premDroneTilt = math.clamp(premDroneTilt + (tiltDir * 55 * dt), -90, 90)
                syncPremSlider(sldPremTiltRef, math.floor(premDroneTilt + 0.5))
            end

            -- Zoom FOV dari tombol HUD
            local zDir = (premHold.zoomOut and 1 or 0) - (premHold.zoomIn and 1 or 0)
            if zDir ~= 0 then
                premDroneFov = math.clamp(premDroneFov + (zDir * 35 * dt), 15, 110)
                syncPremSlider(sldPremFovRef, math.floor(premDroneFov + 0.5))
            end

            -- Gerak posisi drone (HUD + Keyboard WASD/EQ saat viewing)
            local moveLocal = Vector3.new(
                (premHold.right and 1 or 0) - (premHold.left and 1 or 0),
                0,
                (premHold.back and 1 or 0) - (premHold.fwd and 1 or 0)
            )
            local vert = (premHold.up and 1 or 0) - (premHold.down and 1 or 0)
            local mult = 1

            if premViewingDrone and not typing then
                if UserInputService:IsKeyDown(Enum.KeyCode.W) then moveLocal = moveLocal + Vector3.new(0, 0, -1) end
                if UserInputService:IsKeyDown(Enum.KeyCode.S) then moveLocal = moveLocal + Vector3.new(0, 0,  1) end
                if UserInputService:IsKeyDown(Enum.KeyCode.A) then moveLocal = moveLocal + Vector3.new(-1, 0, 0) end
                if UserInputService:IsKeyDown(Enum.KeyCode.D) then moveLocal = moveLocal + Vector3.new( 1, 0, 0) end
                if UserInputService:IsKeyDown(Enum.KeyCode.E) or UserInputService:IsKeyDown(Enum.KeyCode.Space) then vert = vert + 1 end
                if UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then vert = vert - 1 end
                if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then mult = 2 end
            end

            local rotCF = CFrame.fromEulerAnglesYXZ(premDronePitch, premDroneYaw, 0)
            local stepMove = rotCF:VectorToWorldSpace(moveLocal * premDroneSpeed * mult * dt)
                + Vector3.new(0, vert * premDroneSpeed * mult * dt, 0)
            premDronePos = premDronePos + stepMove

            updateDroneModelTransform(dt)

            if premViewingDrone then
                local cam = getCamera()
                if cam then
                    local lensOffset = (CFrame.new(premDronePos) * CFrame.Angles(0, premDroneYaw, 0) * CFrame.Angles(premDronePitch, 0, 0))
                        * CFrame.new(0, -0.38, -1.25)
                    cam.CameraType = Enum.CameraType.Scriptable
                    cam.CFrame = lensOffset * CFrame.Angles(0, 0, math.rad(premDroneTilt))
                    cam.FieldOfView = premDroneFov
                    updatePortraitBars()
                end
            end
        end)
    end

    local function setPremDroneEnabled(state)
        premDroneEnabled = state
        if state then
            local _, _, hrp = getCharParts()
            if hrp then
                premDronePos = (hrp.CFrame * CFrame.new(0, 3.5, -5)).Position
                local _, yaw = hrp.CFrame:ToEulerAnglesYXZ()
                premDroneYaw = yaw
            end
            premDronePitch = -0.1
            buildDrone3DModel()
            buildPremHud()
            startPremDroneLoop()
        else
            if premViewingDrone then setPremViewingDrone(false) end
            if premHideUiEnabled then
                setHideGameUi(false)
                syncPremToggle(togPremHideUiRef, false)
            end
            destroyPortraitOverlay()
            destroyPremHud()
            stopPremDroneLoop()
            destroyDroneModel()
        end
    end

    table.insert(ctx._themeListeners, function()
        if premHudStroke and premHudStroke.Parent then
            premHudStroke.Color = getAccentColor()
        end
        if premHudSwitchBtn and premHudSwitchBtn.Parent and not premViewingDrone then
            premHudSwitchBtn.BackgroundColor3 = getAccentColor()
        end
        if premHudHideBtn and premHudHideBtn.Parent and premHideUiEnabled then
            premHudHideBtn.BackgroundColor3 = getAccentColor()
        end
    end)

    local secPremDrone = tabCamera:AddSection({ Name = "Drone Camera 3D" })

    togPremDroneRef = secPremDrone:AddToggle({
        Name = "Drone Camera (3D)",
        Desc = "Spawn 3D drone & controller",
        Default = false,
        Callback = function(state)
            if premSyncingUI then return end
            setPremDroneEnabled(state)
        end,
    })

    togPremSwitchRef = secPremDrone:AddToggle({
        Name = "Switch ke Drone Cam",
        Default = false,
        Callback = function(state)
            if premSyncingUI then return end
            if state then
                if not premDroneEnabled then
                    setPremDroneEnabled(true)
                    syncPremToggle(togPremDroneRef, true)
                end
                setPremViewingDrone(true)
            else
                setPremViewingDrone(false)
            end
        end,
    })

    drpPremOrientRef = secPremDrone:AddDropdown({
        Name = "Orientasi",
        Options = { "Landscape", "Portrait" },
        Default = "Landscape",
        Callback = function(selected)
            if premSyncingUI then return end
            premOrientation = selected
            if premHudOrientBtn and premHudOrientBtn.Parent then
                premHudOrientBtn.Text = selected
            end
            updatePortraitBars()
        end,
    })

    togPremHideUiRef = secPremDrone:AddToggle({
        Name = "Hide UI (Roblox & Map)",
        Default = false,
        Callback = function(state)
            if premSyncingUI then return end
            setHideGameUi(state)
        end,
    })

    sldPremFovRef = secPremDrone:AddSlider({
        Name = "Zoom POV (FOV)",
        Min = 15,
        Max = 110,
        Default = premDroneFov,
        Callback = function(val)
            if premSyncingUI then return end
            premDroneFov = val
        end,
    })

    sldPremTiltRef = secPremDrone:AddSlider({
        Name = "Kemiringan (Tilt)",
        Min = -90,
        Max = 90,
        Default = premDroneTilt,
        Callback = function(val)
            if premSyncingUI then return end
            premDroneTilt = val
        end,
    })

    secPremDrone:AddSlider({
        Name = "Kecepatan Drone",
        Min = 5,
        Max = 80,
        Default = premDroneSpeed,
        Callback = function(val)
            premDroneSpeed = val
        end,
    })

    secPremDrone:AddButton({
        Name = "Panggil Drone ke Sini",
        Callback = function()
            if not premDroneEnabled then return end
            local _, _, hrp = getCharParts()
            if hrp then
                premDronePos = (hrp.CFrame * CFrame.new(0, 3.5, -5)).Position
                local _, yaw = hrp.CFrame:ToEulerAnglesYXZ()
                premDroneYaw = yaw
            end
        end,
    })

    window:OnUnload(function()
        focusHeadEnabled = false
        presetCamEnabled = false
        premDroneEnabled = false
        if premViewingDrone then setPremViewingDrone(false) end
        if premHideUiEnabled then setHideGameUi(false) end
        if charAddedConn then pcall(function() charAddedConn:Disconnect() end) charAddedConn = nil end
        destroyMobileHud()
        stopPresetLoop()
        restoreCameraBaseline()
        destroyPortraitOverlay()
        destroyPremHud()
        stopPremDroneLoop()
        destroyDroneModel()
    end)
end
