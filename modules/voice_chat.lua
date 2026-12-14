return function(ctx)
    local Players     = ctx.Players or game:GetService("Players")
    local LocalPlayer = ctx.LocalPlayer or Players.LocalPlayer
    local notify      = ctx.notify or function() end
    local window      = ctx.window

    -- =========================================================================
    -- CONFIG (VBF4 Voice Boost Engine)
    -- =========================================================================
    local CFG = {
        Boost           = 5.0,
        Min             = 1.0,
        Max             = 10.0,
        MicGain         = 1.0,
        NoiseFloor      = 0.05,
        SinglePresenter = false,
    }

    -- =========================================================================
    -- STATE
    -- =========================================================================
    local isUnloaded = false
    local enabled    = false -- Toggle utama, default OFF
    local boost      = CFG.Boost
    local orig       = {}    -- [Sound] = volume asli
    local skipped    = {}    -- [Sound] = true
    local watching   = {}    -- [root]  = true
    local adiCache   = {}    -- [AudioDeviceInput] = true

    -- =========================================================================
    -- UTIL
    -- =========================================================================
    local function safeGet(fn)
        local ok, v = pcall(fn)
        return ok and v or nil
    end

    -- =========================================================================
    -- CLASSIFIER
    -- =========================================================================
    local SKIP_KW = {
        "music", "bgm", "background", "ambient", "theme", "soundtrack",
        "loop", "atmos", "wind", "rain", "bird", "nature", "forest",
        "effect", "sfx", "footstep", "step", "click", "button", "ui",
        "menu", "explosion", "gun", "hit", "impact", "collect", "coin",
        "jump", "land", "swim", "fire", "water", "wave", "crowd", "cheer",
    }
    local VOICE_KW = {
        "voice", "vc", "voicechat", "proximity", "chat",
        "mic", "microphone", "speak", "talk",
    }

    local function classify(s)
        if not s:IsA("Sound") then return "skip" end
        if not s.Parent then return "skip" end
        if s.Volume < CFG.NoiseFloor then return "skip" end

        local name = s.Name:lower()
        for _, k in ipairs(VOICE_KW) do
            if name:find(k, 1, true) then return "voice" end
        end
        for _, k in ipairs(SKIP_KW) do
            if name:find(k, 1, true) then return "skip" end
        end

        local sg = s.SoundGroup
        if sg then
            local sn = sg.Name:lower()
            if sn:find("music") or sn:find("bgm") or sn:find("ambient")
                or sn:find("sfx") or sn:find("effect") then
                return "skip"
            end
        end

        if s.Looped then
            local p, d = s.Parent, 0
            while p and d < 5 do
                if p:IsA("Model") and p:FindFirstChildOfClass("Humanoid") then
                    break
                end
                if p == workspace then return "skip" end
                p = p.Parent
                d = d + 1
            end
        end

        local p, d = s.Parent, 0
        while p and d < 6 do
            if p:IsA("Model") and p:FindFirstChildOfClass("Humanoid") then
                return "voice"
            end
            if p == workspace then return "skip" end
            p = p.Parent
            d = d + 1
        end

        return "skip"
    end

    -- =========================================================================
    -- MIC GAIN — AudioDeviceInput (Volume range 0–3)
    -- =========================================================================
    local function applyMicGain(adi)
        local want = enabled and math.clamp(CFG.MicGain * 3, 0, 3) or 1
        safeGet(function() adi.Volume = want end)

        local parent = safeGet(function() return adi.Parent end)
        if not parent then return end

        for _, c in ipairs(safeGet(function() return parent:GetDescendants() end) or {}) do
            if c.ClassName == "AudioCompressor" then
                safeGet(function()
                    c.Threshold = -60
                    c.Ratio     = 20
                    c.Attack    = 0.001
                    c.Release   = 0.1
                end)
            end
            if c.ClassName == "AudioEqualizer" then
                safeGet(function()
                    c.LowGain  = -6
                    c.MidGain  = 6
                    c.HighGain = -3
                end)
            end
        end
    end

    local function scanAllADI()
        local function scanRoot(root)
            safeGet(function()
                for _, o in ipairs(root:GetDescendants()) do
                    if o.ClassName == "AudioDeviceInput" and not adiCache[o] then
                        adiCache[o] = true
                        applyMicGain(o)
                    end
                end
            end)
        end

        scanRoot(game)
        safeGet(function() scanRoot(game:GetService("SoundService")) end)
        safeGet(function() scanRoot(workspace) end)

        if not watching["__adi_global"] then
            watching["__adi_global"] = true
            safeGet(function()
                local conn = game.DescendantAdded:Connect(function(o)
                    if isUnloaded then return end
                    if o.ClassName == "AudioDeviceInput" and not adiCache[o] then
                        task.wait(0.05)
                        adiCache[o] = true
                        applyMicGain(o)
                    end
                end)
                window:AddConnection(conn)
            end)
        end
    end

    -- =========================================================================
    -- LEGACY VoiceChatService
    -- =========================================================================
    local VCS = safeGet(function() return game:GetService("VoiceChatService") end)

    local function applyVCS()
        if not VCS then return end
        safeGet(function()
            VCS.EnableDefaultVoice = true
            VCS.VoiceChatVolume    = enabled and math.clamp(boost * 2, 0, 10) or 2
        end)
    end

    -- =========================================================================
    -- BOOST ENGINE
    -- =========================================================================
    local function boostSound(s)
        if skipped[s] then return end
        local cls = classify(s)
        if cls == "skip" then
            skipped[s] = true
            return
        end
        if not orig[s] then
            orig[s] = s.Volume > 0.001 and s.Volume or 0.5
        end
        local want = enabled and math.clamp(orig[s] * boost, 0, 10) or orig[s]
        if math.abs(s.Volume - want) > 0.01 then
            s.Volume = want
        end
    end

    local function getPresenterPlayer()
        local best, bestVol = nil, -1
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local char = safeGet(function() return p.Character end)
                if char then
                    local total, cnt = 0, 0
                    for _, s in ipairs(safeGet(function() return char:GetDescendants() end) or {}) do
                        if s:IsA("Sound") and classify(s) == "voice" then
                            total = total + s.Volume
                            cnt = cnt + 1
                        end
                    end
                    if cnt > 0 then
                        local avg = total / cnt
                        if avg > bestVol then
                            bestVol = avg
                            best = p
                        end
                    end
                end
            end
        end
        return best
    end

    local function boostAll()
        applyVCS()
        scanAllADI()

        if CFG.SinglePresenter then
            local presenter = getPresenterPlayer()
            for _, p in ipairs(Players:GetPlayers()) do
                local char = safeGet(function() return p.Character end)
                if char then
                    local isPresenter = (p == presenter)
                    for _, s in ipairs(safeGet(function() return char:GetDescendants() end) or {}) do
                        if s:IsA("Sound") and not skipped[s] then
                            local cls = classify(s)
                            if cls == "skip" then
                                skipped[s] = true
                            else
                                if not orig[s] then
                                    orig[s] = s.Volume > 0.001 and s.Volume or 0.5
                                end
                                if enabled then
                                    s.Volume = isPresenter
                                        and math.clamp(orig[s] * boost, 0, 10)
                                        or math.clamp(orig[s] * 0.15, 0, 10)
                                else
                                    s.Volume = orig[s]
                                end
                            end
                        end
                    end
                end
            end
        else
            for _, p in ipairs(Players:GetPlayers()) do
                local char = safeGet(function() return p.Character end)
                if char then
                    for _, s in ipairs(safeGet(function() return char:GetDescendants() end) or {}) do
                        boostSound(s)
                    end
                end
            end
        end
    end

    local function revertAll()
        safeGet(function() if VCS then VCS.VoiceChatVolume = 2 end end)
        for obj, v in pairs(orig) do
            safeGet(function()
                if obj and obj.Parent then obj.Volume = v end
            end)
        end
        for adi in pairs(adiCache) do
            safeGet(function()
                if adi and adi.Parent then adi.Volume = 1 end
            end)
        end
    end

    -- =========================================================================
    -- WATCHER
    -- =========================================================================
    local function watchRoot(root)
        if watching[root] then return end
        watching[root] = true
        safeGet(function()
            local conn = root.DescendantAdded:Connect(function(o)
                if isUnloaded then return end
                task.wait(0.1)
                if enabled and not isUnloaded then boostSound(o) end
            end)
            window:AddConnection(conn)
        end)
    end

    local function onChar(char)
        task.wait(0.8)
        if isUnloaded or not char or not char.Parent then return end
        watchRoot(char)
        if enabled then boostAll() end
    end

    if LocalPlayer and LocalPlayer.Character then
        task.spawn(function() onChar(LocalPlayer.Character) end)
    end
    if LocalPlayer then
        window:AddConnection(LocalPlayer.CharacterAdded:Connect(onChar))
    end

    window:AddConnection(Players.PlayerAdded:Connect(function(p)
        window:AddConnection(p.CharacterAdded:Connect(onChar))
        if p.Character then task.spawn(function() onChar(p.Character) end) end
    end))

    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then task.spawn(function() onChar(p.Character) end) end
        window:AddConnection(p.CharacterAdded:Connect(onChar))
    end

    -- =========================================================================
    -- TIMER LOOP
    -- =========================================================================
    task.spawn(function()
        task.wait(1)
        if not isUnloaded and enabled then boostAll() end
        task.wait(1)
        if not isUnloaded and enabled then boostAll() end

        local t10, t30 = 0, 0
        while not isUnloaded do
            task.wait(2)
            if isUnloaded then break end

            t10 = t10 + 2
            t30 = t30 + 2

            if enabled then boostAll() end

            if t10 >= 10 then
                t10 = 0
                for obj in pairs(skipped) do
                    if not obj or not obj.Parent then skipped[obj] = nil end
                end
            end

            if t30 >= 30 then
                t30 = 0
                for obj in pairs(orig) do
                    if not obj or not obj.Parent then orig[obj] = nil end
                end
                for adi in pairs(adiCache) do
                    if not adi or not adi.Parent then adiCache[adi] = nil end
                end
                if enabled then
                    for _, p in ipairs(Players:GetPlayers()) do
                        local char = safeGet(function() return p.Character end)
                        if char then
                            watchRoot(char)
                            for _, s in ipairs(safeGet(function() return char:GetDescendants() end) or {}) do
                                if s:IsA("Sound") then
                                    skipped[s] = nil
                                    boostSound(s)
                                end
                            end
                        end
                    end
                    scanAllADI()
                end
            end
        end
    end)

    -- =========================================================================
    -- UI: TAB VOICE CHAT
    -- =========================================================================
    local tabVoice = window:AddTab({
        Name = "Voice Chat",
        Icon = "mic",
    })

    local secMaster = tabVoice:AddSection({ Name = "Master Control" })

    secMaster:AddToggle({
        Name    = "Voice Boost Engine",
        Desc    = "Boost voice + mic gain + noise suppress",
        Default = false,
        Callback = function(state)
            enabled = state
            if enabled then
                boostAll()
                notify("Voice Chat", "Voice Boost Engine aktif!", 2)
            else
                revertAll()
                notify("Voice Chat", "Voice Boost Engine dimatikan.", 2)
            end
        end,
    })

    local secBoost = tabVoice:AddSection({ Name = "Boost Settings" })

    secBoost:AddSlider({
        Name    = "Boost Multiplier",
        Desc    = "Output voice player lain (1.0x – 10.0x)",
        Min     = 1.0,
        Max     = 10.0,
        Step    = 0.5,
        Default = 5.0,
        Callback = function(val)
            boost = math.clamp(val, CFG.Min, CFG.Max)
            CFG.Boost = boost
            if enabled then boostAll() end
        end,
    })

    secBoost:AddSlider({
        Name    = "Mic Gain",
        Desc    = "Gain mikrofon lokal (0.0 – 1.0)",
        Min     = 0.0,
        Max     = 1.0,
        Step    = 0.05,
        Default = 1.0,
        Callback = function(val)
            CFG.MicGain = math.clamp(val, 0.0, 1.0)
            for adi in pairs(adiCache) do
                applyMicGain(adi)
            end
        end,
    })

    local secPres = tabVoice:AddSection({ Name = "Presenter Mode" })

    secPres:AddToggle({
        Name    = "Single Presenter",
        Desc    = "Hanya 1 player dengan volume tertinggi yang di-boost penuh",
        Default = false,
        Callback = function(state)
            CFG.SinglePresenter = state
            if enabled then boostAll() end
        end,
    })

    local secStatus = tabVoice:AddSection({ Name = "Status" })

    local statusPara = secStatus:AddParagraph({
        Title = "Voice Boost Status",
        Desc  = "Engine: OFF | Voice: 0 | Skip: 0 | ADI: 0",
    })

    task.spawn(function()
        while not isUnloaded do
            task.wait(2)
            if isUnloaded then break end
            local nv, ns, na = 0, 0, 0
            for obj in pairs(orig)     do if obj and obj.Parent then nv = nv + 1 else orig[obj] = nil end end
            for obj in pairs(skipped)  do if obj and obj.Parent then ns = ns + 1 else skipped[obj] = nil end end
            for adi in pairs(adiCache) do if adi and adi.Parent then na = na + 1 else adiCache[adi] = nil end end
            local stateStr = enabled and "ON" or "OFF"
            statusPara:SetDesc(string.format("Engine: %s | Voice: %d | Skip: %d | ADI: %d", stateStr, nv, ns, na))
        end
    end)

    -- =========================================================================
    -- CLEANUP
    -- =========================================================================
    window:OnUnload(function()
        isUnloaded = true
        enabled = false
        revertAll()
        orig     = {}
        skipped  = {}
        adiCache = {}
    end)
end
