return function(ctx)
    local Players           = ctx.Players
    local RunService        = ctx.RunService
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TextChatService   = game:GetService("TextChatService")
    local LocalPlayer       = ctx.LocalPlayer
    local notify            = ctx.notify
    local window            = ctx.window

    local HUTAN_PLACE_ID = 17577256698

    -- ========== HELPER KIRIM CHAT (SUPPORT TEXTCHATSERVICE MODERN & LEGACY CHAT) ==========
    local function sendChatMessage(msg)
        if type(msg) ~= "string" then return end
        local clean = msg:gsub("^%s+", ""):gsub("%s+$", "")
        if clean == "" then return end

        -- 1. Modern TextChatService (Roblox 2023+)
        local sent = false
        if TextChatService and TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
            local channels = TextChatService:FindFirstChild("TextChannels")
            local general = channels and (channels:FindFirstChild("RBXGeneral") or channels:FindFirstChildWhichIsA("TextChannel"))
            if general then
                local ok = pcall(function()
                    general:SendAsync(clean)
                end)
                if ok then sent = true end
            end
        end

        -- 2. Fallback Legacy Chat (DefaultChatSystemChatEvents)
        if not sent then
            pcall(function()
                local events = ReplicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
                local sayReq = events and events:FindFirstChild("SayMessageRequest")
                if sayReq then
                    sayReq:FireServer(clean, "All")
                    sent = true
                end
            end)
        end
    end

    local function findPlayerByQuery(query)
        local q = string.lower(tostring(query or "")):gsub("^%s+", ""):gsub("%s+$", "")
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

    -- ========== COPY CHAT TARGET (PARROT / MIMIC) ENGINE ==========
    local copyChatEnabled = false
    local copyDelayMs     = 300
    local targetPlayer    = nil
    local chattedConn     = nil
    local tcsConn         = nil
    local lastCopiedMsg   = ""
    local lastCopiedTime  = 0

    local function stopCopyChatListeners()
        if chattedConn then pcall(function() chattedConn:Disconnect() end); chattedConn = nil end
        if tcsConn then pcall(function() tcsConn:Disconnect() end); tcsConn = nil end
    end

    local function handleIncomingMessage(senderUid, text)
        if not copyChatEnabled or not targetPlayer then return end
        if senderUid ~= targetPlayer.UserId then return end
        if senderUid == LocalPlayer.UserId then return end
        if type(text) ~= "string" then return end

        local clean = text:gsub("^%s+", ""):gsub("%s+$", "")
        if clean == "" then return end

        -- Dedup agar tidak kirim 2x jika Chatted & TextChatService sama-sama terpanggil
        local now = os.clock()
        if clean == lastCopiedMsg and (now - lastCopiedTime) < 0.8 then
            return
        end
        lastCopiedMsg = clean
        lastCopiedTime = now

        local delaySec = math.clamp((copyDelayMs or 300) / 1000, 0.05, 3)
        task.delay(delaySec, function()
            if copyChatEnabled and targetPlayer and targetPlayer.UserId == senderUid then
                sendChatMessage(clean)
            end
        end)
    end

    local function bindCopyChat(plr)
        stopCopyChatListeners()
        if not copyChatEnabled or not plr or not plr.Parent then return end

        -- Listener 1: Player.Chatted (bekerja di banyak map & legacy chat)
        chattedConn = plr.Chatted:Connect(function(msg)
            handleIncomingMessage(plr.UserId, msg)
        end)

        -- Listener 2: TextChatService.MessageReceived (wajib untuk map TextChatService modern!)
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

    -- ========== UI: TAB TROLL ==========
    local tabTroll = window:AddTab({ Name = "Troll", Icon = "laugh" })
    local secChat  = tabTroll:AddSection({ Name = "Copy Chat Target (Parrot)" })

    local targetInput = secChat:AddInput({
        Name = "Cari / Pilih Username Target",
        Placeholder = "Ketik username atau pilih dari Live Player di bawah...",
        Callback = function(txt)
            local p = findPlayerByQuery(txt)
            if p then
                targetPlayer = p
                if copyChatEnabled then bindCopyChat(p) end
                notify("Troll", "Target dipilih: " .. p.DisplayName, 2)
            end
        end,
    })

    local isSyncingToggle = false
    local togCopyChat
    togCopyChat = secChat:AddToggle({
        Name = "Copy Chat Target (Ikuti Chat)",
        Desc = "Otomatis mengetik ulang apapun yang diketik target dalam sepersekian detik",
        Default = false,
        Callback = function(state)
            if isSyncingToggle then return end
            if state then
                if not targetPlayer or not targetPlayer.Parent then
                    local p = findPlayerByQuery(targetInput:Get())
                    if p then targetPlayer = p end
                end
                if not targetPlayer or not targetPlayer.Parent then
                    isSyncingToggle = true
                    if togCopyChat and togCopyChat.Set then pcall(function() togCopyChat:Set(false) end) end
                    isSyncingToggle = false
                    notify("Troll", "Pilih target player terlebih dahulu di daftar bawah!", 2.5)
                    return
                end
                copyChatEnabled = true
                bindCopyChat(targetPlayer)
                notify("Troll", "Copy Chat aktif pada " .. targetPlayer.DisplayName .. "!", 2)
            else
                copyChatEnabled = false
                stopCopyChatListeners()
                notify("Troll", "Copy Chat dimatikan.", 2)
            end
        end,
    })

    secChat:AddSlider({
        Name = "Delay Tiru Chat (ms)",
        Desc = "Jeda sebelum ikut mengetik (300ms = 0.3 detik)",
        Min = 100,
        Max = 1500,
        Default = 300,
        Callback = function(val)
            copyDelayMs = val
        end,
    })

    -- ========== ANTI-FLING (BERFUNGSI DI SEMUA GAME) ==========
    local antiFlingEnabled = false
    local antiFlingConn    = nil
    local touchedOtherParts = {}

    local function setAntiFling(state)
        antiFlingEnabled = state
        if antiFlingConn then pcall(function() antiFlingConn:Disconnect() end); antiFlingConn = nil end

        if state then
            antiFlingConn = RunService.Stepped:Connect(function()
                if not antiFlingEnabled then return end
                -- Matikan collision karakter player lain agar tidak bisa menabrak/ngefling kita
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and plr.Character then
                        for _, p in ipairs(plr.Character:GetDescendants()) do
                            if p:IsA("BasePart") and p.CanCollide then
                                touchedOtherParts[p] = true
                                p.CanCollide = false
                            end
                        end
                    end
                end
                -- Redam angular velocity ekstrem jika ada objek map yang mencoba ngefling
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
            for p in pairs(touchedOtherParts) do
                if p and p.Parent then
                    local nm = p.Name
                    if nm == "HumanoidRootPart" or nm == "UpperTorso" or nm == "LowerTorso" or nm == "Torso" or nm == "Head" then
                        pcall(function() p.CanCollide = true end)
                    end
                end
            end
            table.clear(touchedOtherParts)
        end
    end

    local secProtect = tabTroll:AddSection({ Name = "Protection" })
    secProtect:AddToggle({
        Name = "Anti Fling",
        Desc = "Cegah karaktermu terlempar/di-fling oleh player lain",
        Default = false,
        Callback = function(state)
            setAntiFling(state)
            notify("Anti Fling", state and "ON — Karaktermu terlindungi dari fling!" or "OFF", 2)
        end,
    })

    -- ========== AUTO GEROBAK (KHUSUS GAME HUTAN: 17577256698) ==========
    local function isHutanGame()
        if game.PlaceId == HUTAN_PLACE_ID then
            return true
        end
        notify("Auto Gerobak", "Ini bukan game Hutan! Fitur Auto Gerobak hanya bisa dijalankan di game Hutan.", 3.5)
        return false
    end

    local function getPromptWorldPos(prompt)
        local p = prompt.Parent
        if not p then return nil end
        if p:IsA("Attachment") then return p.WorldPosition end
        if p:IsA("BasePart") then return p.Position end
        if p:IsA("Model") then
            local ok, cf = pcall(function() return p:GetPivot() end)
            if ok and cf then return cf.Position end
        end
        return nil
    end

    local function isLikelyGerobakPrompt(prompt)
        if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return false end
        local myChar = LocalPlayer.Character
        if myChar and prompt:IsDescendantOf(myChar) then return false end

        -- Gabungkan teks prompt & nama parent/ancestor untuk deteksi gerobak
        local text = string.lower(
            tostring(prompt.ActionText or "") .. " " ..
            tostring(prompt.ObjectText or "") .. " " ..
            tostring(prompt.Name or "")
        )
        local curr = prompt.Parent
        local depth = 0
        while curr and curr ~= workspace and depth < 5 do
            text = text .. " " .. string.lower(curr.Name)
            if curr:IsA("Seat") or curr:IsA("VehicleSeat") then
                text = text .. " seat"
            end
            curr = curr.Parent
            depth = depth + 1
        end

        for _, kw in ipairs({ "gerobak", "cart", "wagon", "naik", "duduk", "sit", "ride", "seat", "masuk", "angkut", "troli" }) do
            if text:find(kw, 1, true) then
                return true
            end
        end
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

        task.delay(0.3, function()
            if prompt and prompt.Parent then
                pcall(function()
                    prompt.HoldDuration = origHold
                    prompt.RequiresLineOfSight = origLos
                end)
            end
        end)
        return fired
    end

    local function boardGerobakNearPosition(refPos, maxRadius, labelName)
        local myChar = LocalPlayer.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
        if not myRoot then
            notify("Auto Gerobak", "Karakter belum siap!", 2)
            return
        end

        local bestPrompt = nil
        local bestDist = maxRadius or math.huge
        local fallbackPrompt = nil
        local fallbackDist = maxRadius or math.huge

        for _, desc in ipairs(workspace:GetDescendants()) do
            if desc:IsA("ProximityPrompt") and desc.Enabled then
                if not (myChar and desc:IsDescendantOf(myChar)) then
                    local pos = getPromptWorldPos(desc)
                    if pos then
                        local d = (pos - refPos).Magnitude
                        if isLikelyGerobakPrompt(desc) and d < bestDist then
                            bestDist = d
                            bestPrompt = desc
                        elseif maxRadius and d < fallbackDist then
                            fallbackDist = d
                            fallbackPrompt = desc
                        end
                    end
                end
            end
        end

        local chosen = bestPrompt or fallbackPrompt
        if not chosen then
            notify("Auto Gerobak", "Tidak ditemukan gerobak di sekitar " .. tostring(labelName) .. "!", 2.5)
            return
        end

        local targetPos = getPromptWorldPos(chosen)
        if targetPos then
            -- Teleport dekat ke gerobak jika di luar jangkauan aktivasi, lalu langsung naik tanpa hold E!
            if (myRoot.Position - targetPos).Magnitude > math.max(6, (chosen.MaxActivationDistance or 10) - 2) then
                pcall(function()
                    myRoot.AssemblyLinearVelocity = Vector3.zero
                    myRoot.CFrame = CFrame.new(targetPos + Vector3.new(0, 2.2, 0))
                end)
                task.wait(0.1)
            end
            triggerPromptInstant(chosen)
            notify("Auto Gerobak", "Berhasil naik gerobak (" .. tostring(labelName) .. ") tanpa hold E!", 2.5)
        end
    end

    local secGerobak = tabTroll:AddSection({ Name = "Auto Gerobak (Khusus Game Hutan)" })

    secGerobak:AddButton({
        Name = "Auto Naik Gerobak Terdekat",
        Desc = "Langsung naik ke gerobak terdekat tanpa perlu tahan tombol E (Khusus Hutan)",
        Callback = function()
            if not isHutanGame() then return end
            local myChar = LocalPlayer.Character
            local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
            if not myRoot then notify("Auto Gerobak", "Karakter belum siap!", 2); return end
            task.spawn(boardGerobakNearPosition, myRoot.Position, 500, "Terdekat")
        end,
    })

    secGerobak:AddButton({
        Name = "Auto Naik Gerobak Target (Username)",
        Desc = "Langsung teleport & naik ke gerobak milik target yang dipilih di bawah (Khusus Hutan)",
        Callback = function()
            if not isHutanGame() then return end
            local plr = targetPlayer
            if not plr or not plr.Parent then
                plr = findPlayerByQuery(targetInput:Get())
            end
            if not plr or not plr.Parent then
                notify("Auto Gerobak", "Pilih target player dulu lewat kotak username / Live Player di bawah!", 2.5)
                return
            end
            local tChar = plr.Character
            local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart")
            if not tRoot then
                notify("Auto Gerobak", "Karakter " .. plr.DisplayName .. " belum siap!", 2)
                return
            end
            task.spawn(boardGerobakNearPosition, tRoot.Position, 28, plr.DisplayName)
        end,
    })

    -- ========== LIVE REAL-TIME PLAYER LIST (GAYA SPECTATE & SYNC) ==========
    local listConns = {}
    do
        local parentContainer = tabTroll and tabTroll._raw and tabTroll._raw.UIElements and tabTroll._raw.UIElements.ContainerFrame
        if parentContainer then
            local listHolder = Instance.new("Frame")
            listHolder.Name = "KurooTrollPlayerList"
            listHolder.Size = UDim2.new(1, 0, 0, 0)
            listHolder.AutomaticSize = Enum.AutomaticSize.Y
            listHolder.BackgroundTransparency = 1
            listHolder.LayoutOrder = 999
            listHolder.Parent = parentContainer

            local holderLayout = Instance.new("UIListLayout")
            holderLayout.Padding = UDim.new(0, 6)
            holderLayout.SortOrder = Enum.SortOrder.LayoutOrder
            holderLayout.Parent = listHolder

            local countLabel = Instance.new("TextLabel")
            countLabel.Name = "PlayerCountHeader"
            countLabel.Size = UDim2.new(1, 0, 0, 22)
            countLabel.BackgroundTransparency = 1
            countLabel.Text = "Live Player di Server (0) — Klik untuk Pilih Target"
            countLabel.TextColor3 = Color3.fromHex("#E60012")
            countLabel.TextSize = 13
            countLabel.Font = Enum.Font.GothamBold
            countLabel.TextXAlignment = Enum.TextXAlignment.Left
            countLabel.LayoutOrder = 0
            countLabel.Parent = listHolder

            local emptyLabel = Instance.new("TextLabel")
            emptyLabel.Name = "EmptyNotice"
            emptyLabel.Size = UDim2.new(1, 0, 0, 30)
            emptyLabel.BackgroundTransparency = 1
            emptyLabel.Text = "Tidak ada player lain yang cocok."
            emptyLabel.TextColor3 = Color3.fromHex("#A8A8B3")
            emptyLabel.TextSize = 12
            emptyLabel.Font = Enum.Font.GothamMedium
            emptyLabel.Visible = false
            emptyLabel.LayoutOrder = 1
            emptyLabel.Parent = listHolder

            local currentQuery = ""
            local cardRefs = {}

            local function updateHighlights()
                for uid, info in pairs(cardRefs) do
                    local isSel = (targetPlayer and targetPlayer.UserId == uid)
                    if info.Stroke then
                        info.Stroke.Thickness = isSel and 2 or 1
                        info.Stroke.Transparency = isSel and 0 or 0.65
                    end
                    if info.Badge then
                        info.Badge.BackgroundColor3 = isSel and Color3.fromHex("#E60012") or Color3.fromHex("#24242E")
                        info.Badge.Text = isSel and "Target" or "Pilih"
                    end
                end
            end

            local function rebuildCards(filterText)
                currentQuery = string.lower(tostring(filterText or "")):gsub("^%s+", ""):gsub("%s+$", "")

                for _, child in ipairs(listHolder:GetChildren()) do
                    if child:IsA("TextButton") and child.Name:sub(1, 8) == "PlrCard_" then
                        child:Destroy()
                    end
                end
                table.clear(cardRefs)

                local matches = {}
                local seenIds = {}
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and not seenIds[plr.UserId] then
                        seenIds[plr.UserId] = true
                        local uLow = string.lower(plr.Name)
                        local dLow = string.lower(plr.DisplayName or "")
                        if currentQuery == "" then
                            table.insert(matches, { plr = plr, rank = 1 })
                        elseif uLow:sub(1, #currentQuery) == currentQuery or dLow:sub(1, #currentQuery) == currentQuery then
                            table.insert(matches, { plr = plr, rank = 0 })
                        elseif uLow:find(currentQuery, 1, true) or dLow:find(currentQuery, 1, true) then
                            table.insert(matches, { plr = plr, rank = 1 })
                        end
                    end
                end

                table.sort(matches, function(a, b)
                    if a.rank ~= b.rank then return a.rank < b.rank end
                    return string.lower(a.plr.Name) < string.lower(b.plr.Name)
                end)

                countLabel.Text = "Live Player di Server (" .. tostring(#matches) .. ") — Klik untuk Pilih Target"
                emptyLabel.Visible = (#matches == 0)

                for idx, entry in ipairs(matches) do
                    local plr = entry.plr
                    local card = Instance.new("TextButton")
                    card.Name = "PlrCard_" .. plr.Name
                    card.Size = UDim2.new(1, 0, 0, 52)
                    card.BackgroundColor3 = Color3.fromHex("#16161B")
                    card.BackgroundTransparency = 0.08
                    card.Text = ""
                    card.AutoButtonColor = false
                    card.LayoutOrder = idx + 1
                    card.Parent = listHolder

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(0, 8)
                    corner.Parent = card

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = Color3.fromHex("#E60012")
                    stroke.Thickness = 1
                    stroke.Transparency = 0.65
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Parent = card

                    local avatar = Instance.new("ImageLabel")
                    avatar.Size = UDim2.fromOffset(36, 36)
                    avatar.Position = UDim2.new(0, 8, 0.5, -18)
                    avatar.BackgroundColor3 = Color3.fromHex("#22222A")
                    avatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=100&h=100"
                    avatar.ScaleType = Enum.ScaleType.Crop
                    avatar.Parent = card
                    local avC = Instance.new("UICorner"); avC.CornerRadius = UDim.new(1, 0); avC.Parent = avatar

                    local dispLbl = Instance.new("TextLabel")
                    dispLbl.Size = UDim2.new(1, -124, 0, 18)
                    dispLbl.Position = UDim2.new(0, 52, 0, 8)
                    dispLbl.BackgroundTransparency = 1
                    dispLbl.Text = plr.DisplayName
                    dispLbl.TextColor3 = Color3.fromHex("#FFFFFF")
                    dispLbl.Font = Enum.Font.GothamBold
                    dispLbl.TextSize = 13
                    dispLbl.TextXAlignment = Enum.TextXAlignment.Left
                    dispLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    dispLbl.Parent = card

                    local uLbl = Instance.new("TextLabel")
                    uLbl.Size = UDim2.new(1, -124, 0, 14)
                    uLbl.Position = UDim2.new(0, 52, 0, 27)
                    uLbl.BackgroundTransparency = 1
                    uLbl.Text = "@" .. plr.Name
                    uLbl.TextColor3 = Color3.fromHex("#A8A8B3")
                    uLbl.Font = Enum.Font.Gotham
                    uLbl.TextSize = 11
                    uLbl.TextXAlignment = Enum.TextXAlignment.Left
                    uLbl.TextTruncate = Enum.TextTruncate.AtEnd
                    uLbl.Parent = card

                    local badge = Instance.new("TextLabel")
                    badge.Size = UDim2.fromOffset(58, 24)
                    badge.Position = UDim2.new(1, -66, 0.5, -12)
                    badge.BackgroundColor3 = Color3.fromHex("#24242E")
                    badge.Text = "Pilih"
                    badge.TextColor3 = Color3.fromHex("#FFFFFF")
                    badge.Font = Enum.Font.GothamBold
                    badge.TextSize = 11
                    badge.Parent = card
                    local bC = Instance.new("UICorner"); bC.CornerRadius = UDim.new(0, 6); bC.Parent = badge

                    cardRefs[plr.UserId] = { Stroke = stroke, Badge = badge }

                    card.MouseButton1Click:Connect(function()
                        targetPlayer = plr
                        targetInput:Set(plr.Name, true)
                        updateHighlights()
                        if copyChatEnabled then
                            bindCopyChat(plr)
                        end
                        notify("Troll", "Target dipilih: " .. plr.DisplayName, 2)
                    end)
                end
                updateHighlights()
            end

            task.defer(function()
                local tb = targetInput and targetInput.GetTextBox and targetInput.GetTextBox()
                if tb then
                    table.insert(listConns, tb:GetPropertyChangedSignal("Text"):Connect(function()
                        rebuildCards(tb.Text)
                    end))
                end
            end)

            table.insert(listConns, Players.PlayerAdded:Connect(function()
                task.wait(0.3); rebuildCards(currentQuery)
            end))
            table.insert(listConns, Players.PlayerRemoving:Connect(function(p)
                if targetPlayer == p then
                    targetPlayer = nil
                    copyChatEnabled = false
                    stopCopyChatListeners()
                    isSyncingToggle = true
                    if togCopyChat and togCopyChat.Set then pcall(function() togCopyChat:Set(false) end) end
                    isSyncingToggle = false
                end
                task.wait(0.1); rebuildCards(currentQuery)
            end))

            rebuildCards("")
        end
    end

    window:OnUnload(function()
        copyChatEnabled = false
        stopCopyChatListeners()
        setAntiFling(false)
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
