return function(ctx)
    local Players           = ctx.Players
    local RunService        = ctx.RunService
    local UserInputService  = ctx.UserInputService or game:GetService("UserInputService")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TextChatService   = game:GetService("TextChatService")
    local LocalPlayer       = ctx.LocalPlayer
    local isMobile          = ctx.isMobile
    local getCamera         = ctx.getCamera or function() return workspace.CurrentCamera end
    local notify            = ctx.notify
    local window            = ctx.window

    local HUTAN_PLACE_ID = 17577256698
    local isCartDrivingActive = false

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

    -- ========== 2. TRUE ZERO-CPU ANTI-FLING (PROXIMITY + VELOCITY GUARD — 0 BROADPHASE THRASH!) ==========
    local isFlingingNow    = false
    local antiFlingEnabled = false
    local antiFlingConn    = nil
    local afGlobalConns    = {}
    local afPlayerConns    = {} -- [Player] = RBXScriptConnection (dibersihkan saat leave!)
    local afOtherEntries   = {} -- [Player] = { root = BasePart, parts = { BasePart, ... } }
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

            -- PENTING: TIDAK lagi membolak-balik CanCollide pada player normal tiap frame
            -- (itulah penyebab utama lonjakan CPU broadphase fisika!). Hanya netralkan player
            -- yang dekat (< 28 studs) DAN berkecepatan ekstrem, serta jaga karakter sendiri.
            antiFlingConn = RunService.Stepped:Connect(function()
                if not antiFlingEnabled or isFlingingNow or isCartDrivingActive then return end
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

    -- ========== 3. AUTO GEROBAK & GEROBAK FLING (KHUSUS GAME HUTAN: 17577256698) ==========
    local gerobakTargetPlr = nil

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

    local function releaseWheelBarrow(myChar, myHum, mode)
        if mode == "Holding" then
            pcall(function() myHum:UnequipTools() end)
            local wbStill = myChar and myChar:FindFirstChild("WheelBarrow")
            if wbStill then
                if wbStill:IsA("Tool") then
                    local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
                    if bp then pcall(function() wbStill.Parent = bp end) end
                else
                    -- Fallback jika WheelBarrow adalah custom Model yang di-toggle tombol slot 2
                    pcall(function()
                        local vim = game:GetService("VirtualInputManager")
                        if vim then
                            vim:SendKeyEvent(true, Enum.KeyCode.Two, false, game)
                            task.wait(0.02)
                            vim:SendKeyEvent(false, Enum.KeyCode.Two, false, game)
                        end
                    end)
                end
            end
        else
            pcall(function()
                myHum.Sit = false
                myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end)
        end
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
        local safeCF = myRoot.CFrame * CFrame.new(0, 2.2, 0)
        local flatLook = Vector3.new(safeCF.LookVector.X, 0, safeCF.LookVector.Z)
        local horizDir = (flatLook.Magnitude > 0.01) and flatLook.Unit or Vector3.new(0, 0, -1)

        local wasAntiFling = antiFlingEnabled
        if wasAntiFling then setAntiFling(false) end

        -- Kunci kamera tetap tenang di posisi awal (0% lag render hutan / LOD terrain & layar tetap mulus!)
        local cam = workspace.CurrentCamera
        local origCamType = cam and cam.CameraType or Enum.CameraType.Custom
        local origCamCF   = cam and cam.CFrame or safeCF
        if cam then
            pcall(function()
                cam.CameraType = Enum.CameraType.Scriptable
                cam.CFrame = origCamCF
            end)
        end

        notify("Gerobak Fling", "Teleport +1500 studs & melesatkan target sejauh mungkin!", 2)

        task.spawn(function()
            -- Matikan collision sementara agar bersih 0% tabrakan
            local disabledCols = {}
            for _, d in ipairs(myChar:GetDescendants()) do
                if d:IsA("BasePart") and d.CanCollide then
                    disabledCols[d] = true
                    pcall(function() d.CanCollide = false end)
                end
            end

            -- Matikan pengereman otomatis Humanoid C++ saat membawa gerobak agar kecepatan 100% tembus!
            if mode == "Holding" then
                pcall(function() myHum.PlatformStand = true end)
            end

            -- TAHAP 1: Teleport vertikal +1500 studs melewati semua barrier/tembok/pohon
            local skyOrigin = safeCF.Position + Vector3.new(0, 1500, 0)
            local skyStartCF = CFrame.new(skyOrigin) * safeCF.Rotation
            local holdSkyStart = os.clock()
            while (os.clock() - holdSkyStart) < 0.10 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = skyStartCF
                    if cam then cam.CFrame = origCamCF end
                end)
                RunService.Stepped:Wait()
            end

            -- TAHAP 2: Catapult kecepatan ekstrem di langit (+1500 -> +4100 Y & 5800 studs ke depan + miring tumble 75°!)
            -- Membawa penumpang menembus batas chunk & memberi momentum ~21.000 studs/s agar mental sampai Game Loading!
            local launchVel = (horizDir * 19500) + Vector3.new(0, 8000, 0)
            local spinVel   = Vector3.new(38, 115, 38)
            local lastSkyPos = skyOrigin
            local launchStart = os.clock()
            local launchDur   = 0.30

            while (os.clock() - launchStart) < launchDur do
                if not myRoot or not myRoot.Parent then break end
                local prog = math.clamp((os.clock() - launchStart) / launchDur, 0, 1)
                local accel = prog * prog
                local curPos = skyOrigin + (horizDir * (5800 * accel)) + Vector3.new(0, 2600 * prog, 0)
                lastSkyPos = curPos
                local tilt = math.rad(75 * prog)
                local yaw  = prog * math.pi * 6
                pcall(function()
                    myRoot.CFrame = CFrame.new(curPos) * CFrame.Angles(tilt, yaw, tilt * 0.5)
                    myRoot.AssemblyLinearVelocity = launchVel
                    myRoot.AssemblyAngularVelocity = spinVel
                    if cam then cam.CFrame = origCamCF end
                end)
                RunService.Stepped:Wait()
            end

            -- TAHAP 3: Lepas gerobak / kursi DI LANGIT saat kecepatan puncak, lalu tahan 0.08s di udara
            -- supaya server memutus SeatWeld di kejauhan (penumpang TIDAK ikut tertarik balik ke tanah!)
            releaseWheelBarrow(myChar, myHum, mode)

            local detachHoldPos = lastSkyPos - (horizDir * 45)
            local detachStart = os.clock()
            while (os.clock() - detachStart) < 0.08 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = CFrame.new(detachHoldPos)
                    if cam then cam.CFrame = origCamCF end
                end)
                RunService.Stepped:Wait()
            end

            -- TAHAP 4: Kembalikan karakter ke posisi asal dengan aman (velocity 0, 0% lag benturan tanah!)
            pcall(function()
                myHum.PlatformStand = false
                myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end)

            local stabStart = os.clock()
            while (os.clock() - stabStart) < 0.22 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = safeCF
                    if cam then cam.CFrame = origCamCF end
                end)
                RunService.Stepped:Wait()
            end

            -- Pulihkan collision HANYA untuk part yang masih menempel di karakter kita
            for p in pairs(disabledCols) do
                if p and p.Parent and myChar and p:IsDescendantOf(myChar) then
                    pcall(function() p.CanCollide = true end)
                end
            end

            -- Pulihkan kamera ke normal
            if cam then
                pcall(function()
                    if myHum and myHum.Parent then
                        cam.CameraSubject = myHum
                    end
                    cam.CameraType = (origCamType == Enum.CameraType.Scriptable) and Enum.CameraType.Custom or origCamType
                    cam.CFrame = origCamCF
                end)
            end

            if wasAntiFling then setAntiFling(true) end
            isFlingingNow = false
            notify("Gerobak Fling", "Target dilesatkan jauh ke luar map & kamu kembali aman!", 2.5)
        end)
    end

    -- ========== 4. TARIK PEMEGANG GEROBAK KE POSISI KITA (KHUSUS GAME HUTAN) ==========
    local isPullingNow = false

    local function findCartOwnerTarget(myRoot, queryText)
        -- Prioritaskan target pilihan jika dia sedang mengeluarkan gerobak kosong
        local preferred = gerobakTargetPlr
        if not preferred or not preferred.Parent then
            preferred = findPlayerByQuery(queryText or "")
        end
        if preferred and preferred ~= LocalPlayer and preferred.Parent then
            local _, s, pr = getPlayerWheelBarrow(preferred)
            if s and pr and pr.Enabled and s.Occupant == nil then
                return preferred, s, pr
            end
        end

        -- Jika target tidak punya gerobak kosong (atau belum pilih target), cari gerobak kosong terdekat di map
        local bestPlr, bestSeat, bestPrompt = nil, nil, nil
        local bestDist = math.huge
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local _, s, pr = getPlayerWheelBarrow(p)
                if s and pr and pr.Enabled and s.Occupant == nil then
                    local d = (s.Position - myRoot.Position).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestPlr, bestSeat, bestPrompt = p, s, pr
                    end
                end
            end
        end
        return bestPlr, bestSeat, bestPrompt
    end

    local function executePullCartOwner(queryText)
        if not isHutanGame() then return end
        if isPullingNow or isFlingingNow then return end

        local myChar = LocalPlayer.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        local myHum  = myChar and myChar:FindFirstChildOfClass("Humanoid")
        if not myRoot or not myHum or myHum.Health <= 0 then
            notify("Tarik Gerobak", "Karakter belum siap!", 2)
            return
        end

        local inCart, cartMode = isInsideOrHoldingGerobak()
        if inCart then
            if cartMode == "Holding" then
                notify("Tarik Gerobak", "Simpan dulu gerobak kamu sendiri sebelum menarik gerobak orang lain!", 3)
            else
                notify("Tarik Gerobak", "Turun dulu dari gerobak lalu klik dari posisi tujuan kamu!", 3)
            end
            return
        end

        local ownerPlr, seat, prompt = findCartOwnerTarget(myRoot, queryText)
        if not ownerPlr or not seat or not prompt then
            notify("Tarik Gerobak", "Tidak ada player lain yang sedang mengeluarkan gerobak kosong!", 3)
            return
        end

        isPullingNow = true
        -- Simpan posisi berdiri terakhir kita + titik pendaratan gerobak tepat di depan kita
        local anchorCF = myRoot.CFrame
        local safeMyCF = anchorCF * CFrame.new(0, 1.8, 0)
        local dropCF   = anchorCF * CFrame.new(0, 2.2, -5.5)

        local wasAntiFling = antiFlingEnabled
        if wasAntiFling then setAntiFling(false) end

        -- Kunci kamera di posisi awal agar layar tetap tenang (0% lompat render!)
        local cam = workspace.CurrentCamera
        local origCamType = cam and cam.CameraType or Enum.CameraType.Custom
        local origCamCF   = cam and cam.CFrame or anchorCF
        if cam then
            pcall(function()
                cam.CameraType = Enum.CameraType.Scriptable
                cam.CFrame = origCamCF
            end)
        end

        notify("Tarik Gerobak", "Mengambil alih gerobak " .. ownerPlr.DisplayName .. " & menarik ke posisi kamu...", 2.5)

        task.spawn(function()
            -- Matikan collision karakter kita & karakter pemilik secara lokal agar 0% nyangkut pohon/tanah
            local disabledCols = {}
            for _, d in ipairs(myChar:GetDescendants()) do
                if d:IsA("BasePart") and d.CanCollide then
                    disabledCols[d] = true
                    pcall(function() d.CanCollide = false end)
                end
            end
            local ownerChar = ownerPlr.Character
            if ownerChar then
                for _, d in ipairs(ownerChar:GetDescendants()) do
                    if d:IsA("BasePart") and d.CanCollide then
                        disabledCols[d] = true
                        pcall(function() d.CanCollide = false end)
                    end
                end
            end

            -- TAHAP 1: Teleport ke gerobak target & trigger ProximityPrompt sampai duduk
            local seated = false
            for attempt = 1, 2 do
                if not myRoot or not myRoot.Parent or not myHum or not myHum.Parent then break end
                if not seat or not seat.Parent or seat.Occupant ~= nil then break end

                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = CFrame.new(seat.Position + Vector3.new(0, 2.2, 0))
                    if cam then cam.CFrame = origCamCF end
                end)
                task.wait(0.08)
                triggerPromptInstant(prompt)

                local sitWait = os.clock()
                while (os.clock() - sitWait) < 0.32 do
                    if not myHum or not myHum.Parent then break end
                    if myHum.SeatPart == seat then
                        seated = true
                        break
                    end
                    if cam then pcall(function() cam.CFrame = origCamCF end) end
                    RunService.Stepped:Wait()
                end
                if seated then break end
            end

            if seated and myRoot and myRoot.Parent then
                -- TAHAP 2 (KUNCI UTAMA): Diam dulu di kursi gerobak (~0.55s) tanpa memaksa CFrame
                -- agar Server menyelesaikan transfer Network Ownership rakitan ke kita (sama seperti sebelum Fling!)
                local hasNetCheck = (typeof(isnetworkowner) == "function")
                local settleStart = os.clock()
                while (os.clock() - settleStart) < 0.80 do
                    if not myHum or not myHum.Parent or myHum.SeatPart ~= seat then break end
                    if cam then pcall(function() cam.CFrame = origCamCF end) end
                    local elapsed = os.clock() - settleStart
                    if elapsed >= 0.48 then
                        if not hasNetCheck then break end
                        local ok, owned = pcall(isnetworkowner, seat)
                        if not ok or owned then break end
                    end
                    RunService.Stepped:Wait()
                end

                -- TAHAP 3A: Angkat +250 studs ke udara melewati pohon/bukit (membangunkan physics replicator!)
                local startPos = myRoot.Position
                local skyStart = startPos + Vector3.new(0, 250, 0)
                local skyEnd   = dropCF.Position + Vector3.new(0, 250, 0)

                local liftStart = os.clock()
                local liftDur   = 0.12
                while (os.clock() - liftStart) < liftDur do
                    if not myRoot or not myRoot.Parent then break end
                    local prog = math.clamp((os.clock() - liftStart) / liftDur, 0, 1)
                    local curPos = startPos:Lerp(skyStart, prog)
                    pcall(function()
                        myRoot.CFrame = CFrame.new(curPos) * dropCF.Rotation
                        myRoot.AssemblyLinearVelocity = Vector3.new(0, 2000, 0)
                        myRoot.AssemblyAngularVelocity = Vector3.zero
                        if cam then cam.CFrame = origCamCF end
                    end)
                    RunService.Stepped:Wait()
                end

                -- TAHAP 3B: Bawa melintasi langit menuju titik di atas posisi kita (velocity aktif agar 100% ter-replikasi ke target!)
                local glideDur = 0.28
                local glideVel = (skyEnd - skyStart) / glideDur
                local glideStart = os.clock()
                while (os.clock() - glideStart) < glideDur do
                    if not myRoot or not myRoot.Parent then break end
                    local prog = math.clamp((os.clock() - glideStart) / glideDur, 0, 1)
                    local curPos = skyStart:Lerp(skyEnd, prog)
                    pcall(function()
                        myRoot.CFrame = CFrame.new(curPos) * dropCF.Rotation
                        myRoot.AssemblyLinearVelocity = glideVel
                        myRoot.AssemblyAngularVelocity = Vector3.zero
                        if cam then cam.CFrame = origCamCF end
                    end)
                    RunService.Stepped:Wait()
                end

                -- TAHAP 3C: Turun mulus ke titik pendaratan (dropCF) dengan perlambatan halus
                local descDur = 0.18
                local descStart = os.clock()
                while (os.clock() - descStart) < descDur do
                    if not myRoot or not myRoot.Parent then break end
                    local prog = math.clamp((os.clock() - descStart) / descDur, 0, 1)
                    local ease = 1 - ((1 - prog) * (1 - prog))
                    local curPos = skyEnd:Lerp(dropCF.Position, ease)
                    pcall(function()
                        myRoot.CFrame = CFrame.new(curPos) * dropCF.Rotation
                        myRoot.AssemblyLinearVelocity = Vector3.new(0, -750 * (1 - prog), 0)
                        myRoot.AssemblyAngularVelocity = Vector3.zero
                        if cam then cam.CFrame = origCamCF end
                    end)
                    RunService.Stepped:Wait()
                end

                -- TAHAP 3D: Rem penuh di dropCF SEBELUM lepas kursi agar pemegang gerobak mendarat diam (tidak mental!)
                local brakeStart = os.clock()
                while (os.clock() - brakeStart) < 0.40 do
                    if not myRoot or not myRoot.Parent then break end
                    local elapsed = os.clock() - brakeStart
                    -- Beri sedikit velocity aktif di awal rem supaya paket posisi akhir tidak di-skip oleh network sleep
                    local settleVel = (elapsed < 0.22) and Vector3.new(0, -2, 0) or Vector3.zero
                    pcall(function()
                        myRoot.CFrame = dropCF
                        myRoot.AssemblyLinearVelocity = settleVel
                        myRoot.AssemblyAngularVelocity = Vector3.zero
                        if cam then cam.CFrame = origCamCF end
                    end)
                    RunService.Stepped:Wait()
                end

                -- TAHAP 4: Lepas duduk dari gerobak tepat di dropCF lalu kembali berdiri di anchorCF
                releaseWheelBarrow(myChar, myHum, "Seated")
            end

            pcall(function()
                myHum.PlatformStand = false
                myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end)

            local stabStart = os.clock()
            while (os.clock() - stabStart) < 0.24 do
                if not myRoot or not myRoot.Parent then break end
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.AssemblyAngularVelocity = Vector3.zero
                    myRoot.CFrame = safeMyCF
                    if cam then cam.CFrame = origCamCF end
                end)
                RunService.Stepped:Wait()
            end

            -- Pulihkan collision
            for p in pairs(disabledCols) do
                if p and p.Parent then
                    pcall(function() p.CanCollide = true end)
                end
            end

            -- Pulihkan kamera
            if cam then
                pcall(function()
                    if myHum and myHum.Parent then
                        cam.CameraSubject = myHum
                    end
                    cam.CameraType = (origCamType == Enum.CameraType.Scriptable) and Enum.CameraType.Custom or origCamType
                    cam.CFrame = origCamCF
                end)
            end

            if wasAntiFling then setAntiFling(true) end
            isPullingNow = false

            if seated then
                notify("Tarik Gerobak", ownerPlr.DisplayName .. " berhasil ditarik ke depan posisi kamu!", 3)
            else
                notify("Tarik Gerobak", "Gagal naik ke gerobak " .. ownerPlr.DisplayName .. "!", 2.5)
            end
        end)
    end

    -- ========== 5. KENDALI GEROBAK: JALAN & BAWA TERBANG (KHUSUS GAME HUTAN) ==========
    local cartControlEnabled  = false
    local cartControlSpeed    = 55
    local cartControlConn     = nil
    local cartDriveBV         = nil
    local cartDriveBG         = nil
    local cartCurrentRotCF    = nil
    local cartActiveSeat      = nil
    local cartSeatedSince     = 0
    local cartOwnershipReady  = false
    local isCartFlying        = false

    local function destroyCartMovers()
        isCartDrivingActive = false
        if cartDriveBV then pcall(function() cartDriveBV:Destroy() end); cartDriveBV = nil end
        if cartDriveBG then pcall(function() cartDriveBG:Destroy() end); cartDriveBG = nil end
        cartCurrentRotCF = nil
    end

    local function getCartDriveState(myChar, myHum)
        if not myChar or not myHum then return false, nil, nil, nil end
        local sp = myHum.SeatPart
        if sp then
            local curr = sp.Parent
            local depth = 0
            while curr and curr ~= workspace and depth < 5 do
                if curr.Name == "WheelBarrow" then
                    return true, "Seated", sp, curr.Parent
                end
                curr = curr.Parent
                depth = depth + 1
            end
        end
        local ownWB = myChar:FindFirstChild("WheelBarrow")
        if ownWB then
            return true, "Holding", nil, nil
        end
        return false, nil, nil, nil
    end

    local function ensureCartMovers(myRoot)
        if not cartDriveBV or cartDriveBV.Parent ~= myRoot then
            if cartDriveBV then pcall(function() cartDriveBV:Destroy() end) end
            local bv = Instance.new("BodyVelocity")
            bv.Name = "KurooCartDriveBV"
            bv.MaxForce = Vector3.new(1e9, 0, 1e9)
            bv.P = 28000
            bv.Velocity = Vector3.zero
            bv.Parent = myRoot
            cartDriveBV = bv
        end
        if not cartDriveBG or cartDriveBG.Parent ~= myRoot then
            if cartDriveBG then pcall(function() cartDriveBG:Destroy() end) end
            local bg = Instance.new("BodyGyro")
            bg.Name = "KurooCartDriveBG"
            bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
            bg.P = 32000
            bg.D = 850
            bg.CFrame = myRoot.CFrame
            bg.Parent = myRoot
            cartDriveBG = bg
            cartCurrentRotCF = myRoot.CFrame.Rotation
        end
    end

    local cartGroundRayParams = RaycastParams.new()
    cartGroundRayParams.FilterType = Enum.RaycastFilterType.Exclude
    cartGroundRayParams.IgnoreWater = true

    local function setCartControl(state)
        cartControlEnabled = state
        if cartControlConn then pcall(function() cartControlConn:Disconnect() end); cartControlConn = nil end
        destroyCartMovers()
        cartActiveSeat = nil
        cartSeatedSince = 0
        cartOwnershipReady = false
        isCartFlying = false

        if not state then return end

        local hasNetCheck = (typeof(isnetworkowner) == "function")

        cartControlConn = RunService.RenderStepped:Connect(function(dt)
            if not cartControlEnabled then return end
            if isPullingNow or isFlingingNow then
                destroyCartMovers()
                return
            end

            local myChar = LocalPlayer.Character
            local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
            local myHum  = myChar and myChar:FindFirstChildOfClass("Humanoid")
            local cam    = getCamera()
            if not myRoot or not myHum or myHum.Health <= 0 or not cam then
                destroyCartMovers()
                cartActiveSeat = nil
                return
            end

            local inCart, mode, seatPart, ownerChar = getCartDriveState(myChar, myHum)
            if not inCart then
                destroyCartMovers()
                if cartActiveSeat ~= nil then
                    cartActiveSeat = nil
                    cartOwnershipReady = false
                    isCartFlying = false
                end
                return
            end

            -- Jika baru duduk di gerobak orang lain, tunggu ~0.48s agar Network Ownership resmi berpindah ke kita dulu
            if mode == "Seated" then
                if cartActiveSeat ~= seatPart then
                    destroyCartMovers()
                    cartActiveSeat = seatPart
                    cartSeatedSince = os.clock()
                    cartOwnershipReady = false
                    isCartFlying = false
                end
                if not cartOwnershipReady then
                    local elapsed = os.clock() - cartSeatedSince
                    if elapsed < 0.48 then return end
                    if hasNetCheck and elapsed < 0.85 then
                        local ok, owned = pcall(isnetworkowner, seatPart)
                        if ok and not owned then return end
                    end
                    cartOwnershipReady = true
                    notify("Kendali Gerobak", "Kendali aktif! WASD/Joystick = Jalan, Dongak/E = Terbang, Q = Turun.", 2.5)
                end
            else
                cartActiveSeat = nil
                cartOwnershipReady = true
            end

            isCartDrivingActive = true
            ensureCartMovers(myRoot)

            local camCF = cam.CFrame
            local lookVec = camCF.LookVector
            local rightVec = camCF.RightVector
            local lookFlat = Vector3.new(lookVec.X, 0, lookVec.Z)
            local horizInput = Vector3.zero
            local vertInput  = 0
            local pressUp    = false
            local pressDown  = false

            if not UserInputService:GetFocusedTextBox() then
                if isMobile then
                    local md = myHum.MoveDirection
                    if md.Magnitude > 0.05 then
                        local camFlatLook = (lookFlat.Magnitude > 0.01) and lookFlat.Unit or Vector3.new(0, 0, -1)
                        local camFlatRight = Vector3.new(rightVec.X, 0, rightVec.Z)
                        camFlatRight = (camFlatRight.Magnitude > 0.01) and camFlatRight.Unit or Vector3.new(1, 0, 0)
                        local fwdAmt = md:Dot(camFlatLook)
                        local rightAmt = md:Dot(camFlatRight)
                        horizInput = (lookVec * fwdAmt) + (rightVec * rightAmt)
                    end
                else
                    if UserInputService:IsKeyDown(Enum.KeyCode.W) then horizInput = horizInput + lookVec end
                    if UserInputService:IsKeyDown(Enum.KeyCode.S) then horizInput = horizInput - lookVec end
                    if UserInputService:IsKeyDown(Enum.KeyCode.D) then horizInput = horizInput + rightVec end
                    if UserInputService:IsKeyDown(Enum.KeyCode.A) then horizInput = horizInput - rightVec end
                    if UserInputService:IsKeyDown(Enum.KeyCode.E) then
                        vertInput = vertInput + 1
                        pressUp = true
                    end
                    if UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
                        vertInput = vertInput - 1
                        pressDown = true
                    end
                end
            end

            -- Cek jarak ke tanah agar otomatis mulus berpindah antara Jalan di Tanah <-> Terbang 3D
            if ownerChar then
                cartGroundRayParams.FilterDescendantsInstances = { myChar, ownerChar }
            else
                cartGroundRayParams.FilterDescendantsInstances = { myChar }
            end
            local groundHit = workspace:Raycast(myRoot.Position, Vector3.new(0, -7.0, 0), cartGroundRayParams)
            local groundDist = groundHit and (myRoot.Position.Y - groundHit.Position.Y) or math.huge

            if pressUp or (horizInput.Magnitude > 0.05 and lookVec.Y >= 0.24 and horizInput.Y > 0.12) or groundDist > 6.5 then
                isCartFlying = true
            elseif isCartFlying and groundDist < 3.8 and (pressDown or horizInput.Y < -0.15) and not pressUp then
                isCartFlying = false
            end

            local mult = (not isMobile and UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)) and 1.8 or 1.0
            local spd  = (cartControlSpeed or 55) * mult

            if isCartFlying then
                cartDriveBV.MaxForce = Vector3.new(1e9, 1e9, 1e9)
                local move3D = horizInput + Vector3.new(0, vertInput, 0)
                if move3D.Magnitude > 0.01 then
                    cartDriveBV.Velocity = move3D.Unit * spd
                else
                    -- Micro-velocity saat hover di udara agar network physics tidak sleep di layar pemegang gerobak
                    cartDriveBV.Velocity = Vector3.new(0, math.sin(os.clock() * 8) * 0.18, 0)
                end
            else
                cartDriveBV.MaxForce = Vector3.new(1e9, 0, 1e9)
                local flatMove = Vector3.new(horizInput.X, 0, horizInput.Z)
                if flatMove.Magnitude > 0.01 then
                    cartDriveBV.Velocity = flatMove.Unit * spd
                else
                    cartDriveBV.Velocity = Vector3.zero
                end
            end

            local targetRot
            if lookFlat.Magnitude > 0.01 then
                local yawCF = CFrame.lookAt(Vector3.zero, lookFlat.Unit)
                if isCartFlying and (horizInput.Magnitude > 0.05 or math.abs(vertInput) > 0.05) then
                    local pitch = math.clamp(math.asin(math.clamp(lookVec.Y, -1, 1)), math.rad(-30), math.rad(30))
                    targetRot = yawCF * CFrame.Angles(pitch, 0, 0)
                else
                    targetRot = yawCF
                end
            else
                targetRot = cartCurrentRotCF or myRoot.CFrame.Rotation
            end

            local alpha = math.clamp(dt * 14, 0, 1)
            local baseRot = cartCurrentRotCF or myRoot.CFrame.Rotation
            cartCurrentRotCF = baseRot:Lerp(targetRot, alpha)
            cartDriveBG.CFrame = CFrame.new(myRoot.Position) * cartCurrentRotCF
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

    -- Section 3: Gerobak (Game Hutan)
    local secGerobak = tabTroll:AddSection({ Name = "Gerobak (Game Hutan)" })

    local gerobakDropdown = secGerobak:AddDropdown({
        Name = "Target Gerobak",
        Options = getGerobakPlayerOptions(),
        Default = nil,
        Callback = function(val)
            local p = findPlayerByQuery(val)
            if p then
                gerobakTargetPlr = p
                notify("Gerobak", "Target: " .. p.DisplayName, 2)
            end
        end,
    })

    local gerobakInput = secGerobak:AddInput({
        Name = "Username Target",
        Placeholder = "Ketik username...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                gerobakTargetPlr = p
                notify("Gerobak", "Target: " .. p.DisplayName, 2)
            end
        end,
    })

    local lastChatKey    = ""
    local lastGerobakKey = ""

    local function refreshDropdowns(showNotif)
        local chatOpts = getAllPlayerOptions()
        local chatKey  = table.concat(chatOpts, "\n")
        if chatKey ~= lastChatKey and chatDropdown and chatDropdown._raw and chatDropdown._raw.Refresh then
            lastChatKey = chatKey
            pcall(function() chatDropdown._raw:Refresh(chatOpts) end)
        end

        local gerOpts = getGerobakPlayerOptions()
        local gerKey  = table.concat(gerOpts, "\n")
        if gerKey ~= lastGerobakKey and gerobakDropdown and gerobakDropdown._raw and gerobakDropdown._raw.Refresh then
            lastGerobakKey = gerKey
            pcall(function() gerobakDropdown._raw:Refresh(gerOpts) end)
        end

        if showNotif then
            notify("Troll", "Daftar player diperbarui.", 2)
        end
    end

    secGerobak:AddButton({
        Name = "Refresh Daftar Player",
        Callback = function()
            refreshDropdowns(true)
        end,
    })

    secGerobak:AddButton({
        Name = "Auto Gerobak Terdekat",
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
                notify("Auto Gerobak", "Tidak ada gerobak kosong.", 2.5)
                return
            end
            task.spawn(boardWheelBarrow, bestPlr, bestSeat, bestPrompt)
        end,
    })

    secGerobak:AddButton({
        Name = "Auto Gerobak Target",
        Callback = function()
            if not isHutanGame() then return end
            local plr = gerobakTargetPlr
            if not plr or not plr.Parent then
                plr = findPlayerByQuery(gerobakInput:Get())
            end
            if not plr or not plr.Parent then
                notify("Auto Gerobak", "Pilih target dulu.", 2)
                return
            end
            local _, seat, prompt = getPlayerWheelBarrow(plr)
            if not seat or not prompt or not prompt.Enabled then
                notify("Auto Gerobak", plr.DisplayName .. " tidak mengeluarkan gerobak.", 2.5)
                return
            end
            task.spawn(boardWheelBarrow, plr, seat, prompt)
        end,
    })

    secGerobak:AddButton({
        Name = "Fling Gerobak",
        Callback = executeGerobakFling,
    })

    secGerobak:AddButton({
        Name = "Tarik Pemegang Gerobak",
        Desc = "gunakan avatar berat",
        Callback = function()
            executePullCartOwner(gerobakInput:Get())
        end,
    })

    local isSyncingCartCtrlTog = false
    local togCartCtrl
    togCartCtrl = secGerobak:AddToggle({
        Name = "Kendali Gerobak (Jalan / Terbang)",
        Desc = "gunakan avatar berat • WASD/Joystick jalan, dongak/E terbang, Q turun",
        Default = false,
        Callback = function(state)
            if isSyncingCartCtrlTog then return end
            if state then
                if not isHutanGame() then
                    isSyncingCartCtrlTog = true
                    if togCartCtrl and togCartCtrl.Set then pcall(function() togCartCtrl:Set(false) end) end
                    isSyncingCartCtrlTog = false
                    return
                end
                setCartControl(true)
                notify("Kendali Gerobak", "ON! Naik ke gerobak untuk jalan / bawa terbang.", 2.5)
            else
                setCartControl(false)
                notify("Kendali Gerobak", "OFF", 2)
            end
        end,
    })

    secGerobak:AddSlider({
        Name = "Kecepatan Kendali Gerobak",
        Min = 20,
        Max = 200,
        Default = 55,
        Callback = function(val)
            cartControlSpeed = val
        end,
    })

    -- Bersihkan target jika player target keluar dari server (TANPA auto-refresh dropdown tiap ada yg join/leave agar 0% leak CPU!)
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
        if gerobakTargetPlr == p then gerobakTargetPlr = nil end
    end))

    window:OnUnload(function()
        copyChatEnabled = false
        stopCopyChatListeners()
        setAntiFling(false)
        setCartControl(false)
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
