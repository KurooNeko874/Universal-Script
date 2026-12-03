return function(ctx)
    local Players           = ctx.Players
    local RunService        = ctx.RunService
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
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
