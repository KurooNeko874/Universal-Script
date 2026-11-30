return function(ctx)
    local Players           = ctx.Players
    local RunService        = ctx.RunService
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TextChatService   = game:GetService("TextChatService")
    local LocalPlayer       = ctx.LocalPlayer
    local notify            = ctx.notify
    local window            = ctx.window

    local HUTAN_PLACE_ID = 17577256698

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

    local function getPlayerWheelBarrow(plr)
        if not plr or not plr.Character then return nil, nil, nil end
        local wb = plr.Character:FindFirstChild("WheelBarrow")
        if not wb then return nil, nil, nil end
        local seat = wb:FindFirstChild("Seat") or wb:FindFirstChildWhichIsA("Seat", true)
        if not seat then return wb, nil, nil end
        local prompt = seat:FindFirstChildOfClass("ProximityPrompt") or wb:FindFirstChildWhichIsA("ProximityPrompt", true)
        return wb, seat, prompt
    end

    local function getGerobakPlayerOptions()
        local withCart = {}
        local others = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local wb, seat = getPlayerWheelBarrow(p)
                if wb and seat then
                    local tag = (seat.Occupant == nil) and "[GEROBAK] " or "[PENUH] "
                    table.insert(withCart, tag .. p.DisplayName .. " (@" .. p.Name .. ")")
                else
                    table.insert(others, p.DisplayName .. " (@" .. p.Name .. ")")
                end
            end
        end
        table.sort(withCart)
        table.sort(others)
        local merged = {}
        for _, v in ipairs(withCart) do table.insert(merged, v) end
        for _, v in ipairs(others) do table.insert(merged, v) end
        if #merged == 0 then table.insert(merged, "(Tidak ada player lain)") end
        return merged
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

    -- ========== 2. ZERO-LAG ANTI-FLING (CACHED PARTS — 0% FRAME DROP!) ==========
    local antiFlingEnabled = false
    local antiFlingConn    = nil
    local afHelperConns    = {}
    local cachedOtherParts = {} -- Flat array of collidable parts from other players (NO GetDescendants per frame!)

    local COLLIDE_NAMES = { "HumanoidRootPart", "UpperTorso", "LowerTorso", "Torso", "Head" }

    local function registerOtherCharParts(char)
        if not char then return end
        for _, nm in ipairs(COLLIDE_NAMES) do
            local p = char:FindFirstChild(nm)
            if p and p:IsA("BasePart") then
                table.insert(cachedOtherParts, p)
                pcall(function() p.CanCollide = false end)
            end
        end
    end

    local function rebuildAntiFlingCache()
        table.clear(cachedOtherParts)
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                registerOtherCharParts(plr.Character)
            end
        end
    end

    local function setAntiFling(state)
        antiFlingEnabled = state
        if antiFlingConn then pcall(function() antiFlingConn:Disconnect() end); antiFlingConn = nil end
        for _, c in ipairs(afHelperConns) do pcall(function() c:Disconnect() end) end
        table.clear(afHelperConns)

        if state then
            rebuildAntiFlingCache()
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer then
                    table.insert(afHelperConns, plr.CharacterAdded:Connect(function(ch)
                        task.wait(0.3)
                        if antiFlingEnabled then registerOtherCharParts(ch) end
                    end))
                end
            end
            table.insert(afHelperConns, Players.PlayerAdded:Connect(function(plr)
                if plr == LocalPlayer then return end
                table.insert(afHelperConns, plr.CharacterAdded:Connect(function(ch)
                    task.wait(0.3)
                    if antiFlingEnabled then registerOtherCharParts(ch) end
                end))
            end))

            antiFlingConn = RunService.Stepped:Connect(function()
                if not antiFlingEnabled then return end
                -- Hanya iterasi array cache ringan (0 GetDescendants!)
                for i = #cachedOtherParts, 1, -1 do
                    local p = cachedOtherParts[i]
                    if not p or not p.Parent then
                        table.remove(cachedOtherParts, i)
                    elseif p.CanCollide then
                        p.CanCollide = false
                    end
                end
                local myChar = LocalPlayer.Character
                local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
                if myRoot then
                    if myRoot.AssemblyAngularVelocity.Magnitude > 45 then
                        myRoot.AssemblyAngularVelocity = Vector3.zero
                    end
                    if myRoot.AssemblyLinearVelocity.Magnitude > 160 then
                        myRoot.AssemblyLinearVelocity = myRoot.AssemblyLinearVelocity.Unit * 60
                    end
                end
            end)
        else
            for _, p in ipairs(cachedOtherParts) do
                if p and p.Parent then
                    pcall(function() p.CanCollide = true end)
                end
            end
            table.clear(cachedOtherParts)
        end
    end

    -- ========== 3. AUTO GEROBAK & GEROBAK FLING (KHUSUS GAME HUTAN: 17577256698) ==========
    local gerobakTargetPlr = nil
    local isFlingingNow    = false

    local function isHutanGame()
        if game.PlaceId == HUTAN_PLACE_ID then return true end
        notify("Khusus Game Hutan", "Ini bukan game Hutan! Fitur ini hanya bisa dijalankan di game Hutan.", 3.5)
        return false
    end

    local function triggerPromptInstant(prompt)
        if not prompt or not prompt.Parent then return false end
        local origHold = prompt.HoldDuration
        local origLos  = prompt.RequiresLineOfSight
        pcall(function()
            prompt.HoldDuration = 0
            prompt.RequiresLineOfSight = false
        end)

        local fired = false
        if typeof(fireproximityprompt) == "function" then
            local ok = pcall(fireproximityprompt, prompt)
            if ok then fired = true end
        end
        if not fired then
            pcall(function()
                prompt:InputHoldBegin()
                task.wait(0.06)
                prompt:InputHoldEnd()
                fired = true
            end)
        end

        task.delay(0.35, function()
            if prompt and prompt.Parent then
                pcall(function()
                    prompt.HoldDuration = origHold
                    prompt.RequiresLineOfSight = origLos
                end)
            end
        end)
        return fired
    end

    local function boardWheelBarrow(ownerPlr, seat, prompt)
        local myChar = LocalPlayer.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        if not myRoot then
            notify("Auto Gerobak", "Karakter belum siap!", 2)
            return
        end
        if seat.Occupant ~= nil then
            notify("Auto Gerobak", "Gerobak milik " .. ownerPlr.DisplayName .. " sudah terisi!", 2.5)
            return
        end

        local targetPos = seat.Position
        if (myRoot.Position - targetPos).Magnitude > math.max(6, (prompt.MaxActivationDistance or 10) - 2) then
            pcall(function()
                myRoot.AssemblyLinearVelocity = Vector3.zero
                myRoot.CFrame = CFrame.new(targetPos + Vector3.new(0, 2.2, 0))
            end)
            task.wait(0.1)
        end
        triggerPromptInstant(prompt)
        notify("Auto Gerobak", "Berhasil naik gerobak milik " .. ownerPlr.DisplayName .. "!", 2.5)
    end

    local function isInsideOrHoldingGerobak()
        local myChar = LocalPlayer.Character
        local myHum  = myChar and myChar:FindFirstChildOfClass("Humanoid")
        if not myChar or not myHum then return false, nil end

        -- Kondisi 1: Sedang duduk di dalam gerobak orang lain (SeatPart di dalam WheelBarrow)
        local sp = myHum.SeatPart
        if sp then
            local curr = sp.Parent
            local depth = 0
            while curr and curr ~= workspace and depth < 5 do
                if curr.Name == "WheelBarrow" then
                    return true, "Seated"
                end
                curr = curr.Parent
                depth = depth + 1
            end
        end

        -- Kondisi 2: Sedang memegang / mengeluarkan gerobak sendiri
        local ownWB = myChar:FindFirstChild("WheelBarrow")
        if ownWB then
            return true, "Holding"
        end

        return false, nil
    end

    local function executeGerobakFling()
        if not isHutanGame() then return end
        if isFlingingNow then return end

        local ready, mode = isInsideOrHoldingGerobak()
        if not ready then
            notify("Gerobak Fling", "Kamu harus sedang duduk di gerobak atau memegang gerobak dulu!", 3)
            return
        end

        local myChar = LocalPlayer.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        local myHum  = myChar and myChar:FindFirstChildOfClass("Humanoid")
        if not myRoot or not myHum then return end

        isFlingingNow = true
        -- Simpan posisi aman sebelum lempar agar kamu TIDAK ikut terpental
        local safeCF = myRoot.CFrame * CFrame.new(0, 2.5, 0)
        local wasAntiFling = antiFlingEnabled
        if wasAntiFling then setAntiFling(false) end

        notify("Gerobak Fling", "Melempar ke atas (" .. mode .. ")!", 2)

        task.spawn(function()
            -- Matikan collision sementara agar bersih 0% tabrakan
            local disabledCols = {}
            for _, d in ipairs(myChar:GetDescendants()) do
                if d:IsA("BasePart") and d.CanCollide then
                    disabledCols[d] = true
                    pcall(function() d.CanCollide = false end)
                end
            end

            -- 1. Teleport langsung +1000 studs ke langit kosong (melewati semua barrier/atap/pohon, 0% CPU lag!)
            local skyCF = safeCF + Vector3.new(0, 1000, 0)
            pcall(function()
                myRoot.AssemblyLinearVelocity = Vector3.zero
                myRoot.AssemblyAngularVelocity = Vector3.zero
                myRoot.CFrame = skyCF
            end)
            task.wait(0.08) -- Beri 1-2 tick agar server mereplikasi posisi gerobak + penumpang ke langit

            -- 2. Melesat penuh ke depan-atas + putaran kencang di udara kosong (bebas tabrakan!)
            local launchDir = (safeCF.LookVector * 1600) + Vector3.new(0, 650, 0)
            local startT = os.clock()
            while (os.clock() - startT) < 0.2 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = launchDir
                    myRoot.AssemblyAngularVelocity = Vector3.new(0, 360, 0)
                end)
                RunService.Heartbeat:Wait()
            end

            -- 3. Lepas gerobak (Unequip) / lepas kursi tepat saat kecepatan puncak!
            pcall(function()
                if mode == "Holding" then
                    myHum:UnequipTools()
                else
                    myHum.Sit = false
                    myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
                end
            end)

            -- 4. Langsung balik ke posisi awal dengan velocity 0 (tidak membentur tanah & tidak lag!)
            local stabStart = os.clock()
            while (os.clock() - stabStart) < 0.25 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = safeCF
                end)
                RunService.Heartbeat:Wait()
            end

            for p in pairs(disabledCols) do
                if p and p.Parent then pcall(function() p.CanCollide = true end) end
            end

            if wasAntiFling then setAntiFling(true) end
            isFlingingNow = false
            notify("Gerobak Fling", "Berhasil dilempar dari ketinggian +1000 studs & kamu kembali aman!", 2)
        end)
    end

    -- ========== UI: TAB TROLL (PICKER TERPISAH UNTUK CHAT & GEROBAK!) ==========
    local tabTroll = window:AddTab({ Name = "Troll", Icon = "laugh" })

    -- Section 1: Protection (Zero-Lag Anti-Fling)
    local secProtect = tabTroll:AddSection({ Name = "Protection" })
    secProtect:AddToggle({
        Name = "Anti Fling (Zero-Lag)",
        Desc = "Cegah karaktermu terlempar/di-fling player lain tanpa bikin frame drop",
        Default = false,
        Callback = function(state)
            setAntiFling(state)
            notify("Anti Fling", state and "ON — Karaktermu terlindungi!" or "OFF", 2)
        end,
    })

    -- Section 2: Copy Chat Target (Punya Picker Sendiri!)
    local secChat = tabTroll:AddSection({ Name = "Copy Chat Target (Parrot)" })

    local chatDropdown = secChat:AddDropdown({
        Name = "Pilih Target Chat (Live)",
        Desc = "Pilih player khusus untuk Copy Chat (terpisah dari target Gerobak)",
        Options = getAllPlayerOptions(),
        Default = nil,
        Callback = function(val)
            local p = findPlayerByQuery(val)
            if p then
                chatTargetPlr = p
                if copyChatEnabled then bindCopyChat(p) end
                notify("Copy Chat", "Target Chat: " .. p.DisplayName, 2)
            end
        end,
    })

    local chatInput = secChat:AddInput({
        Name = "Atau Ketik Username Target Chat",
        Placeholder = "Ketik username lalu Enter...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                chatTargetPlr = p
                if copyChatEnabled then bindCopyChat(p) end
                notify("Copy Chat", "Target Chat: " .. p.DisplayName, 2)
            end
        end,
    })

    local isSyncingChatTog = false
    local togCopyChat
    togCopyChat = secChat:AddToggle({
        Name = "Copy Chat Target (Ikuti Chat)",
        Desc = "Otomatis mengetik ulang apapun yang diketik target dalam sepersekian detik",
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
                    notify("Copy Chat", "Pilih target chat terlebih dahulu!", 2.5)
                    return
                end
                copyChatEnabled = true
                bindCopyChat(chatTargetPlr)
                notify("Copy Chat", "Aktif pada " .. chatTargetPlr.DisplayName .. "!", 2)
            else
                copyChatEnabled = false
                stopCopyChatListeners()
                notify("Copy Chat", "Dimatikan.", 2)
            end
        end,
    })

    secChat:AddSlider({
        Name = "Delay Tiru Chat (ms)",
        Desc = "Jeda sebelum ikut mengetik (300ms = 0.3 detik)",
        Min = 100,
        Max = 1500,
        Default = 300,
        Callback = function(val) copyDelayMs = val end,
    })

    -- Section 3: Auto Gerobak & Gerobak Fling (Punya Picker Sendiri!)
    local secGerobak = tabTroll:AddSection({ Name = "Auto Gerobak & Fling (Khusus Game Hutan)" })

    local gerobakDropdown = secGerobak:AddDropdown({
        Name = "Pilih Target Gerobak (Live)",
        Desc = "Player bertanda [GEROBAK] sedang mengeluarkan WheelBarrow",
        Options = getGerobakPlayerOptions(),
        Default = nil,
        Callback = function(val)
            local p = findPlayerByQuery(val)
            if p then
                gerobakTargetPlr = p
                notify("Auto Gerobak", "Target Gerobak: " .. p.DisplayName, 2)
            end
        end,
    })

    local gerobakInput = secGerobak:AddInput({
        Name = "Atau Ketik Username Target Gerobak",
        Placeholder = "Ketik username target gerobak...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                gerobakTargetPlr = p
                notify("Auto Gerobak", "Target Gerobak: " .. p.DisplayName, 2)
            end
        end,
    })

    secGerobak:AddButton({
        Name = "Refresh Daftar Player & Gerobak",
        Callback = function()
            if chatDropdown and chatDropdown._raw and chatDropdown._raw.Refresh then
                pcall(function() chatDropdown._raw:Refresh(getAllPlayerOptions()) end)
            end
            if gerobakDropdown and gerobakDropdown._raw and gerobakDropdown._raw.Refresh then
                pcall(function() gerobakDropdown._raw:Refresh(getGerobakPlayerOptions()) end)
            end
            notify("Troll", "Daftar player & status gerobak diperbarui!", 2)
        end,
    })

    secGerobak:AddButton({
        Name = "Auto Naik Gerobak Terdekat",
        Desc = "Langsung naik ke WheelBarrow kosong terdekat tanpa hold E (Khusus Hutan)",
        Callback = function()
            if not isHutanGame() then return end
            local myChar = LocalPlayer.Character
            local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
            if not myRoot then notify("Auto Gerobak", "Karakter belum siap!", 2); return end

            local bestPlr, bestSeat, bestPrompt = nil, nil, nil
            local bestDist = math.huge
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer then
                    local _, seat, prompt = getPlayerWheelBarrow(plr)
                    if seat and prompt and prompt.Enabled and seat.Occupant == nil then
                        local d = (seat.Position - myRoot.Position).Magnitude
                        if d < bestDist then
                            bestDist = d
                            bestPlr, bestSeat, bestPrompt = plr, seat, prompt
                        end
                    end
                end
            end

            if not bestSeat then
                notify("Auto Gerobak", "Tidak ada gerobak kosong yang sedang dikeluarkan player lain!", 2.5)
                return
            end
            task.spawn(boardWheelBarrow, bestPlr, bestSeat, bestPrompt)
        end,
    })

    secGerobak:AddButton({
        Name = "Auto Naik Gerobak Target",
        Desc = "Langsung naik ke WheelBarrow milik Target Gerobak yang dipilih di atas",
        Callback = function()
            if not isHutanGame() then return end
            local plr = gerobakTargetPlr
            if not plr or not plr.Parent then
                plr = findPlayerByQuery(gerobakInput:Get())
            end
            if not plr or not plr.Parent then
                notify("Auto Gerobak", "Pilih target gerobak terlebih dahulu di dropdown/input Gerobak!", 2.5)
                return
            end
            local _, seat, prompt = getPlayerWheelBarrow(plr)
            if not seat or not prompt or not prompt.Enabled then
                notify("Auto Gerobak", plr.DisplayName .. " sedang tidak mengeluarkan gerobak!", 2.5)
                return
            end
            task.spawn(boardWheelBarrow, plr, seat, prompt)
        end,
    })

    secGerobak:AddButton({
        Name = "Fling Gerobak (Anti-Terpental)",
        Desc = "Lemparkan player saat kamu duduk di gerobak mereka atau memegang gerobak (kamu tetap aman di posisi asal!)",
        Callback = executeGerobakFling,
    })

    -- Auto-refresh kedua dropdown saat player join/leave
    local listConns = {}
    local function refreshDropdowns()
        if chatDropdown and chatDropdown._raw and chatDropdown._raw.Refresh then
            pcall(function() chatDropdown._raw:Refresh(getAllPlayerOptions()) end)
        end
        if gerobakDropdown and gerobakDropdown._raw and gerobakDropdown._raw.Refresh then
            pcall(function() gerobakDropdown._raw:Refresh(getGerobakPlayerOptions()) end)
        end
    end

    table.insert(listConns, Players.PlayerAdded:Connect(function()
        task.wait(0.4); refreshDropdowns()
    end))
    table.insert(listConns, Players.PlayerRemoving:Connect(function(p)
        if chatTargetPlr == p then
            chatTargetPlr = nil
            copyChatEnabled = false
            stopCopyChatListeners()
            isSyncingChatTog = true
            if togCopyChat and togCopyChat.Set then pcall(function() togCopyChat:Set(false) end) end
            isSyncingChatTog = false
        end
        if gerobakTargetPlr == p then gerobakTargetPlr = nil end
        task.wait(0.2); refreshDropdowns()
    end))

    window:OnUnload(function()
        copyChatEnabled = false
        stopCopyChatListeners()
        setAntiFling(false)
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
