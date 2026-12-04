return function(ctx)
    local Players           = ctx.Players
    local RunService        = ctx.RunService
    local Workspace         = game:GetService("Workspace")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TextChatService   = game:GetService("TextChatService")
    local LocalPlayer       = ctx.LocalPlayer
    local notify            = ctx.notify
    local window            = ctx.window

    -- ========== HELPER UMUM ==========
    local function sendChatMessage(msg)
        if type(msg) ~= "string" then return end
        local clean = msg:gsub("^%s+", ""):gsub("%s+$", "")
        if clean == "" then return end

        local sent = false
        if TextChatService and TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
            local channels = TextChatService:FindFirstChild("TextChannels")
            local general = channels and (channels:FindFirstChild("RBXGeneral") or channels:FindFirstChildWhichIsA("TextChannel"))
            if general then
                local ok = pcall(function() general:SendAsync(clean) end)
                if ok then sent = true end
            end
        end

        if not sent then
            pcall(function()
                local events = ReplicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
                local sayReq = events and events:FindFirstChild("SayMessageRequest")
                if sayReq then
                    sayReq:FireServer(clean, "All")
                end
            end)
        end
    end

    local function findPlayerByQuery(query)
        local raw = tostring(query or "")
        local extracted = raw:match("@([^%)]+)") or raw
        local q = string.lower(extracted):gsub("^%s+", ""):gsub("%s+$", "")
        if q == "" then return nil end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                if string.lower(p.Name) == q or string.lower(p.DisplayName or "") == q then
                    return p
                end
            end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local u = string.lower(p.Name)
                local d = string.lower(p.DisplayName or "")
                if u:sub(1, #q) == q or d:sub(1, #q) == q then
                    return p
                end
            end
        end
        return nil
    end

    local function getAllPlayerOptions()
        local list = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                table.insert(list, p.DisplayName .. " (@" .. p.Name .. ")")
            end
        end
        table.sort(list)
        if #list == 0 then table.insert(list, "(Tidak ada player lain)") end
        return list
    end

    -- ========== 1. COPY CHAT TARGET (PARROT) ==========
    local copyChatEnabled = false
    local copyDelayMs     = 300
    local chatTargetPlr   = nil
    local chattedConn     = nil
    local tcsConn         = nil
    local lastCopiedMsg   = ""
    local lastCopiedTime  = 0

    local function stopCopyChatListeners()
        if chattedConn then pcall(function() chattedConn:Disconnect() end); chattedConn = nil end
        if tcsConn then pcall(function() tcsConn:Disconnect() end); tcsConn = nil end
    end

    local function handleIncomingMessage(senderUid, text)
        if not copyChatEnabled or not chatTargetPlr then return end
        if senderUid ~= chatTargetPlr.UserId then return end
        if senderUid == LocalPlayer.UserId then return end
        if type(text) ~= "string" then return end

        local clean = text:gsub("^%s+", ""):gsub("%s+$", "")
        if clean == "" then return end

        local now = os.clock()
        if clean == lastCopiedMsg and (now - lastCopiedTime) < 0.8 then return end
        lastCopiedMsg = clean
        lastCopiedTime = now

        local delaySec = math.clamp((copyDelayMs or 300) / 1000, 0.05, 3)
        task.delay(delaySec, function()
            if copyChatEnabled and chatTargetPlr and chatTargetPlr.UserId == senderUid then
                sendChatMessage(clean)
            end
        end)
    end

    local function bindCopyChat(plr)
        stopCopyChatListeners()
        if not copyChatEnabled or not plr or not plr.Parent then return end

        chattedConn = plr.Chatted:Connect(function(msg)
            handleIncomingMessage(plr.UserId, msg)
        end)

        if TextChatService then
            pcall(function()
                tcsConn = TextChatService.MessageReceived:Connect(function(textChatMessage)
                    if not textChatMessage then return end
                    local src = textChatMessage.TextSource
                    if src and src.UserId then
                        handleIncomingMessage(src.UserId, textChatMessage.Text)
                    end
                end)
            end)
        end
    end

    -- ========== 2. TRUE ZERO-CPU ANTI-FLING (PROXIMITY + VELOCITY GUARD) ==========
    local antiFlingPaused  = false
    local antiFlingEnabled = false
    local antiFlingConn    = nil
    local afGlobalConns    = {}
    local afPlayerConns    = {}
    local afOtherEntries   = {}
    local lastSafeMyCF     = nil

    local COLLIDE_NAMES = { "HumanoidRootPart", "UpperTorso", "LowerTorso", "Torso", "Head" }

    local function buildCharEntry(plr, char)
        if not plr or plr == LocalPlayer or not char then
            if plr then afOtherEntries[plr] = nil end
            return
        end
        local root = char:FindFirstChild("HumanoidRootPart")
        if not root or not root:IsA("BasePart") then
            afOtherEntries[plr] = nil
            return
        end
        local parts = {}
        for _, nm in ipairs(COLLIDE_NAMES) do
            local p = char:FindFirstChild(nm)
            if p and p:IsA("BasePart") then
                table.insert(parts, p)
            end
        end
        afOtherEntries[plr] = { root = root, parts = parts }
    end

    local function bindOtherPlayer(plr)
        if not plr or plr == LocalPlayer then return end
        if afPlayerConns[plr] then
            pcall(function() afPlayerConns[plr]:Disconnect() end)
            afPlayerConns[plr] = nil
        end
        if plr.Character then
            buildCharEntry(plr, plr.Character)
        end
        afPlayerConns[plr] = plr.CharacterAdded:Connect(function(ch)
            task.wait(0.35)
            if antiFlingEnabled and plr.Parent then
                buildCharEntry(plr, ch)
            end
        end)
    end

    local function unbindOtherPlayer(plr)
        if afPlayerConns[plr] then
            pcall(function() afPlayerConns[plr]:Disconnect() end)
            afPlayerConns[plr] = nil
        end
        afOtherEntries[plr] = nil
    end

    local function setAntiFling(state)
        antiFlingEnabled = state
        if antiFlingConn then pcall(function() antiFlingConn:Disconnect() end); antiFlingConn = nil end
        for _, c in ipairs(afGlobalConns) do pcall(function() c:Disconnect() end) end
        table.clear(afGlobalConns)
        for plr, c in pairs(afPlayerConns) do
            pcall(function() c:Disconnect() end)
            afPlayerConns[plr] = nil
        end
        table.clear(afOtherEntries)
        lastSafeMyCF = nil

        if state then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer then
                    bindOtherPlayer(plr)
                end
            end
            table.insert(afGlobalConns, Players.PlayerAdded:Connect(function(plr)
                if antiFlingEnabled and plr ~= LocalPlayer then
                    bindOtherPlayer(plr)
                end
            end))
            table.insert(afGlobalConns, Players.PlayerRemoving:Connect(function(plr)
                unbindOtherPlayer(plr)
            end))

            antiFlingConn = RunService.Stepped:Connect(function()
                if not antiFlingEnabled or antiFlingPaused then return end
                local myChar = LocalPlayer.Character
                local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
                if not myRoot then return end

                local myPos = myRoot.Position
                local myLin = myRoot.AssemblyLinearVelocity.Magnitude
                local myAng = myRoot.AssemblyAngularVelocity.Magnitude

                if myAng < 38 and myLin < 115 then
                    lastSafeMyCF = myRoot.CFrame
                elseif myAng > 45 or myLin > 165 then
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    if lastSafeMyCF and (myPos - lastSafeMyCF.Position).Magnitude > 14 then
                        myRoot.CFrame = lastSafeMyCF
                    end
                end

                for plr, entry in pairs(afOtherEntries) do
                    local r = entry.root
                    if not plr.Parent or not r or not r.Parent then
                        if not plr.Parent then
                            unbindOtherPlayer(plr)
                        elseif plr.Character then
                            buildCharEntry(plr, plr.Character)
                        end
                    else
                        local dist = (r.Position - myPos).Magnitude
                        if dist < 28 then
                            local oLin = r.AssemblyLinearVelocity.Magnitude
                            local oAng = r.AssemblyAngularVelocity.Magnitude
                            if oLin > 58 or oAng > 36 then
                                r.AssemblyLinearVelocity = Vector3.zero
                                r.AssemblyAngularVelocity = Vector3.zero
                                for _, bp in ipairs(entry.parts) do
                                    if bp and bp.Parent and bp.CanCollide then
                                        bp.CanCollide = false
                                    end
                                end
                            end
                        end
                    end
                end
            end)
        end
    end

    -- Expose API kecil agar fitur Gerobak di Tab PREMIUM bisa menjeda Anti Fling saat terbang/fling
    ctx.AntiFlingAPI = {
        IsEnabled = function() return antiFlingEnabled end,
        SetEnabled = function(st) setAntiFling(st) end,
        SetPaused = function(paused) antiFlingPaused = (paused == true) end,
    }

    -- ========== 3. MAGNET PART (NON-ANCHORED) ==========
    local magnetEnabled  = false
    local magnetMode     = "Tarik ke Tubuh"
    local magnetRadius   = 80
    local magnetStrength = 8
    local magnetConn     = nil
    local magnetTracked  = {}
    local magnetLastScan = 0
    local magnetOrbitClk = 0

    local function magnetBoostSimRadius()
        pcall(function()
            if typeof(sethiddenproperty) == "function" then
                sethiddenproperty(LocalPlayer, "SimulationRadius", math.huge)
                sethiddenproperty(LocalPlayer, "MaxSimulationRadius", math.huge)
            end
        end)
    end

    local function magnetIsCharPart(part)
        local cur = part.Parent
        while cur and cur ~= Workspace do
            if cur:IsA("Model") and cur:FindFirstChildOfClass("Humanoid") then
                return true
            end
            cur = cur.Parent
        end
        return false
    end

    local function magnetApplyStrength(align)
        if not align or not align.Parent then return end
        align.MaxForce = math.huge
        if magnetStrength >= 8 then
            align.RigidityEnabled = true
            align.MaxVelocity = math.huge
            align.Responsiveness = 200
        else
            align.RigidityEnabled = false
            align.MaxVelocity = 120 + (magnetStrength * 120)
            align.Responsiveness = math.clamp(60 + (magnetStrength * 20), 60, 200)
        end
    end

    local function magnetReleasePart(part)
        local data = magnetTracked[part]
        if not data then return end
        if data.align and data.align.Parent then pcall(function() data.align:Destroy() end) end
        if data.att and data.att.Parent then pcall(function() data.att:Destroy() end) end
        if part and part.Parent then
            pcall(function()
                if data.origCollide ~= nil then part.CanCollide = data.origCollide end
                if data.origMassless ~= nil then part.Massless = data.origMassless end
            end)
        end
        magnetTracked[part] = nil
    end

    local function magnetReleaseAll()
        for part in pairs(magnetTracked) do
            magnetReleasePart(part)
        end
    end

    local function magnetAttachPart(part)
        if magnetTracked[part] then return end
        if not part or not part.Parent then return end
        if part.Anchored or part:IsA("Terrain") then return end
        if magnetIsCharPart(part) then return end

        local oldAlign = part:FindFirstChild("_KurooMagnetAlign")
        if oldAlign then pcall(function() oldAlign:Destroy() end) end
        local oldAtt = part:FindFirstChild("_KurooMagnetAtt")
        if oldAtt then pcall(function() oldAtt:Destroy() end) end

        local origCollide = part.CanCollide
        local origMassless = part.Massless
        pcall(function()
            part.CanCollide = false
            part.Massless = true
        end)

        local att = Instance.new("Attachment")
        att.Name = "_KurooMagnetAtt"
        att.Parent = part

        local align = Instance.new("AlignPosition")
        align.Name = "_KurooMagnetAlign"
        align.Mode = Enum.PositionAlignmentMode.OneAttachment
        align.Attachment0 = att
        magnetApplyStrength(align)
        align.Parent = part

        magnetTracked[part] = {
            att = att,
            align = align,
            origCollide = origCollide,
            origMassless = origMassless,
            angle = math.random() * math.pi * 2,
        }
    end

    local function setMagnetEnabled(state)
        magnetEnabled = (state == true)
        if magnetConn then
            pcall(function() magnetConn:Disconnect() end)
            magnetConn = nil
        end

        if not magnetEnabled then
            magnetReleaseAll()
            return
        end

        magnetBoostSimRadius()
        magnetLastScan = 0

        magnetConn = RunService.Heartbeat:Connect(function(dt)
            if not magnetEnabled then return end
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if not hrp then return end

            magnetOrbitClk = magnetOrbitClk + dt * (1.2 + magnetStrength * 0.25)

            local now = os.clock()
            if now - magnetLastScan >= 0.25 then
                magnetLastScan = now
                magnetBoostSimRadius()

                local params = OverlapParams.new()
                params.FilterType = Enum.RaycastFilterType.Exclude
                params.FilterDescendantsInstances = { char }

                local nearby = Workspace:GetPartBoundsInRadius(hrp.Position, magnetRadius, params)
                local inRadiusMap = {}

                for _, part in ipairs(nearby) do
                    if part:IsA("BasePart") and not part.Anchored and not part:IsA("Terrain") then
                        inRadiusMap[part] = true
                        magnetAttachPart(part)
                    end
                end

                for part in pairs(magnetTracked) do
                    if (not part or not part.Parent) or part.Anchored or not inRadiusMap[part] then
                        magnetReleasePart(part)
                    end
                end
            end

            local targetBase = hrp.Position
            local isOrbit = (magnetMode == "Rotasi (Orbit)")
            for part, data in pairs(magnetTracked) do
                if part and part.Parent and not part.Anchored and data.align and data.align.Parent then
                    if isOrbit then
                        local a = data.angle + magnetOrbitClk
                        local offset = Vector3.new(math.cos(a) * 6, math.sin(a * 1.5) * 1.5, math.sin(a) * 6)
                        data.align.Position = targetBase + offset
                    else
                        data.align.Position = targetBase
                        if magnetStrength >= 8 then
                            pcall(function()
                                part.AssemblyAngularVelocity = Vector3.zero
                                if (part.Position - targetBase).Magnitude < 6 then
                                    part.AssemblyLinearVelocity = hrp.AssemblyLinearVelocity
                                end
                            end)
                        end
                    end
                else
                    magnetReleasePart(part)
                end
            end
        end)
    end

    -- ========== UI: TAB TROLL ==========
    local tabTroll = window:AddTab({ Name = "Troll", Icon = "laugh" })

    -- Section 1: Protection
    local secProtect = tabTroll:AddSection({ Name = "Protection" })
    secProtect:AddToggle({
        Name = "Anti Fling",
        Default = false,
        Callback = function(state)
            setAntiFling(state)
            notify("Anti Fling", state and "ON" or "OFF", 2)
        end,
    })

    -- Section 2: Copy Chat
    local secChat = tabTroll:AddSection({ Name = "Copy Chat" })

    local chatDropdown = secChat:AddDropdown({
        Name = "Target Chat",
        Options = getAllPlayerOptions(),
        Default = nil,
        Callback = function(val)
            local p = findPlayerByQuery(val)
            if p then
                chatTargetPlr = p
                if copyChatEnabled then bindCopyChat(p) end
                notify("Copy Chat", "Target: " .. p.DisplayName, 2)
            end
        end,
    })

    local chatInput = secChat:AddInput({
        Name = "Username Target",
        Placeholder = "Ketik username...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                chatTargetPlr = p
                if copyChatEnabled then bindCopyChat(p) end
                notify("Copy Chat", "Target: " .. p.DisplayName, 2)
            end
        end,
    })

    local lastChatKey = ""
    secChat:AddButton({
        Name = "Refresh Daftar Player",
        Callback = function()
            local chatOpts = getAllPlayerOptions()
            local chatKey  = table.concat(chatOpts, "\n")
            if chatKey ~= lastChatKey and chatDropdown and chatDropdown._raw and chatDropdown._raw.Refresh then
                lastChatKey = chatKey
                pcall(function() chatDropdown._raw:Refresh(chatOpts) end)
            end
            notify("Troll", "Daftar player diperbarui.", 2)
        end,
    })

    local isSyncingChatTog = false
    local togCopyChat
    togCopyChat = secChat:AddToggle({
        Name = "Copy Chat Target",
        Default = false,
        Callback = function(state)
            if isSyncingChatTog then return end
            if state then
                if not chatTargetPlr or not chatTargetPlr.Parent then
                    chatTargetPlr = findPlayerByQuery(chatInput:Get())
                end
                if not chatTargetPlr or not chatTargetPlr.Parent then
                    isSyncingChatTog = true
                    if togCopyChat and togCopyChat.Set then pcall(function() togCopyChat:Set(false) end) end
                    isSyncingChatTog = false
                    notify("Copy Chat", "Pilih target dulu.", 2)
                    return
                end
                copyChatEnabled = true
                bindCopyChat(chatTargetPlr)
                notify("Copy Chat", "Aktif pada " .. chatTargetPlr.DisplayName, 2)
            else
                copyChatEnabled = false
                stopCopyChatListeners()
                notify("Copy Chat", "OFF", 2)
            end
        end,
    })

    secChat:AddSlider({
        Name = "Delay Chat (ms)",
        Min = 100,
        Max = 1500,
        Default = 300,
        Callback = function(val) copyDelayMs = val end,
    })

    -- Section 3: Magnet Part
    local secMagnet = tabTroll:AddSection({ Name = "Magnet Part" })

    secMagnet:AddToggle({
        Name = "Magnet Part",
        Default = false,
        Callback = function(state)
            setMagnetEnabled(state)
            notify("Magnet Part", state and ("ON (" .. magnetMode .. ")") or "OFF", 2)
        end,
    })

    secMagnet:AddDropdown({
        Name = "Mode Magnet",
        Options = { "Tarik ke Tubuh", "Rotasi (Orbit)" },
        Default = "Tarik ke Tubuh",
        Callback = function(val)
            if val == "Rotasi (Orbit)" or val == "Tarik ke Tubuh" then
                magnetMode = val
                notify("Magnet Part", "Mode: " .. magnetMode, 2)
            end
        end,
    })

    secMagnet:AddSlider({
        Name = "Jarak Magnet (Stud)",
        Min = 10,
        Max = 300,
        Default = 80,
        Callback = function(val)
            magnetRadius = val
        end,
    })

    secMagnet:AddSlider({
        Name = "Kekuatan Tarikan",
        Min = 1,
        Max = 10,
        Default = 8,
        Callback = function(val)
            magnetStrength = val
            for _, data in pairs(magnetTracked) do
                magnetApplyStrength(data.align)
            end
        end,
    })

    local listConns = {}
    table.insert(listConns, Players.PlayerRemoving:Connect(function(p)
        if chatTargetPlr == p then
            chatTargetPlr = nil
            copyChatEnabled = false
            stopCopyChatListeners()
            isSyncingChatTog = true
            if togCopyChat and togCopyChat.Set then pcall(function() togCopyChat:Set(false) end) end
            isSyncingChatTog = false
        end
    end))

    window:OnUnload(function()
        copyChatEnabled = false
        stopCopyChatListeners()
        setAntiFling(false)
        setMagnetEnabled(false)
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
