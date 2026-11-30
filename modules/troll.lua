return function(ctx)
    local Players           = ctx.Players
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TextChatService   = game:GetService("TextChatService")
    local LocalPlayer       = ctx.LocalPlayer
    local notify            = ctx.notify
    local window            = ctx.window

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
        for _, c in ipairs(listConns) do pcall(function() c:Disconnect() end) end
        table.clear(listConns)
    end)
end
