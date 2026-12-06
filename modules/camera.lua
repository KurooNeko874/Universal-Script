return function(ctx)
    local Players          = ctx.Players or game:GetService("Players")
    local RunService       = ctx.RunService or game:GetService("RunService")
    local UserInputService = ctx.UserInputService or game:GetService("UserInputService")
    local LocalPlayer      = ctx.LocalPlayer or Players.LocalPlayer
    local isMobile         = ctx.isMobile
    local getCamera        = ctx.getCamera or function() return workspace.CurrentCamera end
    local notify           = ctx.notify or function() end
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
    local droneAngle        = 0    -- Radian orbit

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

            if activePreset == "Top-Down (Bird Eye)" then
                local topHeight = math.max(8, droneHeight + droneDistance * 0.85)
                camPos = pivot + Vector3.new(0, topHeight, 1.2)
            elseif activePreset == "Front Showcase (Selfie)" then
                local lookFlat = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
                if lookFlat.Magnitude < 0.01 then lookFlat = Vector3.new(0, 0, -1) else lookFlat = lookFlat.Unit end
                camPos = pivot + (lookFlat * math.clamp(droneDistance * 0.55, 4, 35)) + Vector3.new(0, math.clamp(droneHeight * 0.25, -4, 18), 0)
            elseif activePreset == "Side Follow (2.5D)" then
                local rightFlat = Vector3.new(hrp.CFrame.RightVector.X, 0, hrp.CFrame.RightVector.Z)
                if rightFlat.Magnitude < 0.01 then rightFlat = Vector3.new(1, 0, 0) else rightFlat = rightFlat.Unit end
                camPos = pivot + (rightFlat * droneDistance) + Vector3.new(0, math.clamp(droneHeight * 0.35, -6, 30), 0)
            elseif activePreset == "Low Angle (Hero Shot)" then
                local backFlat = Vector3.new(-hrp.CFrame.LookVector.X, 0, -hrp.CFrame.LookVector.Z)
                if backFlat.Magnitude < 0.01 then backFlat = Vector3.new(0, 0, 1) else backFlat = backFlat.Unit end
                camPos = pivot + (backFlat * math.clamp(droneDistance * 0.75, 5, 45)) + Vector3.new(0, math.clamp(-2.5 + (droneHeight * 0.15), -4, 15), 0)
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
            notify("Camera", state and "Focus On Head ON" or "Focus On Head OFF", 2)
        end,
    })

    local secDrone = tabCamera:AddSection({ Name = "Drone & Camera Preset" })

    secDrone:AddDropdown({
        Name = "Preset Kamera",
        Options = {
            "Drone Orbit",
            "Top-Down (Bird Eye)",
            "Front Showcase (Selfie)",
            "Side Follow (2.5D)",
            "Low Angle (Hero Shot)",
        },
        Default = "Drone Orbit",
        Callback = function(selected)
            activePreset = selected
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
            notify("Camera", state and (activePreset .. " ON") or "OFF", 2)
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

    window:OnUnload(function()
        focusHeadEnabled = false
        presetCamEnabled = false
        if charAddedConn then pcall(function() charAddedConn:Disconnect() end) charAddedConn = nil end
        destroyMobileHud()
        stopPresetLoop()
        restoreCameraBaseline()
    end)
end
