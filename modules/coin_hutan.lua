return function(ctx)
    local HUTAN_PLACE_ID = 17577256698
    if game.PlaceId ~= HUTAN_PLACE_ID then
        return
    end

    local ReplicatedStorage   = game:GetService("ReplicatedStorage")
    local GuiService          = game:GetService("GuiService")
    local VirtualInputManager = game:GetService("VirtualInputManager")
    local RunService          = ctx.RunService or game:GetService("RunService")
    local LocalPlayer         = ctx.LocalPlayer
    local notify              = ctx.notify
    local window              = ctx.window

    local COIN_STEP     = 100
    local MIN_ADD_COINS = 100
    local isAddingNow   = false
    local isReducingNow = false
    local cancelReduce  = false
    local cachedBuyMode = nil

    local function formatNumber(n)
        local s = tostring(math.floor(tonumber(n) or 0))
        while true do
            local k
            s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1.%2")
            if k == 0 then break end
        end
        return s
    end

    local function parseCoinInput(raw)
        if raw == nil then return nil end
        local cleaned = tostring(raw):gsub("[%s%.,_]", "")
        if cleaned == "" or cleaned:match("%D") then
            return nil
        end
        return tonumber(cleaned)
    end

    local function getCoinsValueObj()
        local ls = LocalPlayer and LocalPlayer:FindFirstChild("leaderstats")
        return ls and ls:FindFirstChild("Coins") or nil
    end

    local function getCurrentCoins()
        local cObj = getCoinsValueObj()
        return cObj and math.floor(tonumber(cObj.Value) or 0) or 0
    end

    local function waitFrames(count)
        for _ = 1, (count or 1) do
            RunService.RenderStepped:Wait()
        end
    end

    -- Ambil katalog item dari ReplicatedStorage.Tools (utamakan item sekali pakai yang punya .eat)
    local function getShopCatalog()
        local toolsFolder = ReplicatedStorage:FindFirstChild("Tools")
        if not toolsFolder then return {} end

        local eatItems = {}
        local otherItems = {}
        for _, inst in ipairs(toolsFolder:GetChildren()) do
            if inst:IsA("Tool") then
                local priceObj = inst:FindFirstChild("Price")
                local price = priceObj and tonumber(priceObj.Value) or nil
                if price and price > 0 then
                    local entry = {
                        name = inst.Name,
                        tool = inst,
                        price = math.floor(price),
                        hasEat = (inst:FindFirstChild("eat") ~= nil),
                    }
                    if entry.hasEat then
                        table.insert(eatItems, entry)
                    else
                        table.insert(otherItems, entry)
                    end
                end
            end
        end

        table.sort(eatItems, function(a, b) return a.price > b.price end)
        table.sort(otherItems, function(a, b) return a.price > b.price end)

        if #eatItems >= 2 then
            return eatItems
        end
        for _, it in ipairs(otherItems) do
            table.insert(eatItems, it)
        end
        return eatItems
    end

    -- Hitung kombinasi pembelian item paling sedikit agar pas mengurangi sejumlah targetReduce koin
    local function buildPurchasePlan(targetReduce, catalog)
        if not catalog or #catalog == 0 or targetReduce <= 0 then return nil end

        local byPrice = {}
        local prices = {}
        for _, item in ipairs(catalog) do
            if not byPrice[item.price] then
                byPrice[item.price] = item
                table.insert(prices, item.price)
            end
        end
        table.sort(prices, function(a, b) return a > b end)
        local maxPrice = prices[1]

        local planCounts = {}
        local rem = targetReduce

        if rem > 220 and maxPrice >= 5 then
            local bulk = math.floor((rem - 110) / maxPrice)
            if bulk > 0 then
                planCounts[maxPrice] = bulk
                rem = rem - (bulk * maxPrice)
            end
        end

        local dp = { [0] = 0 }
        local choice = {}
        for amt = 1, rem do
            local bestCnt = math.huge
            local bestP = nil
            for _, p in ipairs(prices) do
                if amt >= p and dp[amt - p] ~= nil and (dp[amt - p] + 1) < bestCnt then
                    bestCnt = dp[amt - p] + 1
                    bestP = p
                end
            end
            if bestP then
                dp[amt] = bestCnt
                choice[amt] = bestP
            end
        end

        if dp[rem] == nil then
            return nil
        end

        local cur = rem
        while cur > 0 do
            local p = choice[cur]
            planCounts[p] = (planCounts[p] or 0) + 1
            cur = cur - p
        end

        local order = {}
        local totalItems = 0
        for _, p in ipairs(prices) do
            local cnt = planCounts[p]
            if cnt and cnt > 0 then
                table.insert(order, { item = byPrice[p], count = cnt })
                totalItems = totalItems + cnt
            end
        end
        return order, totalItems
    end

    -- Temukan elemen ToolShop & BuyButton (mendukung GuiButton maupun Frame/ImageLabel)
    local function getToolShopNodes(toolName)
        local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local toolShop = pgui and pgui:FindFirstChild("ToolShop")
        if not toolShop then return nil end

        local ls = toolShop:FindFirstChild("LocalScript")
        local remote = ls and ls:FindFirstChildOfClass("RemoteEvent") or nil
        local shopFrame = toolShop:FindFirstChild("ShopFrame")
        local listFrame = shopFrame and shopFrame:FindFirstChild("Frame")

        local targetTF = nil
        local buyBtn = nil
        if listFrame then
            for _, tf in ipairs(listFrame:GetChildren()) do
                if tf.Name == "ToolFrame" then
                    local matched = (tf:FindFirstChild(toolName) ~= nil)
                    if not matched then
                        for _, sub in ipairs(tf:GetChildren()) do
                            if sub:IsA("TextLabel") and sub.Text == toolName then
                                matched = true
                                break
                            end
                        end
                    end
                    if matched then
                        targetTF = tf
                        local rawBuy = tf:FindFirstChild("BuyButton")
                        if rawBuy then
                            if rawBuy:IsA("GuiButton") then
                                buyBtn = rawBuy
                            else
                                buyBtn = rawBuy:FindFirstChildWhichIsA("GuiButton", true) or rawBuy
                            end
                        else
                            buyBtn = tf:FindFirstChildWhichIsA("GuiButton", true)
                        end
                        if buyBtn then break end
                    end
                end
            end
        end

        return {
            toolShop  = toolShop,
            shopFrame = shopFrame,
            listFrame = listFrame,
            toolFrame = targetTF,
            buyBtn    = buyBtn,
            remote    = remote,
        }
    end

    -- Buka ShopFrame di area kanan-tengah yang bersih, tunggu layout engine update, lalu scroll tepat ke item
    local function focusShopItemOnScreen(nodes)
        if not nodes or not nodes.shopFrame or not nodes.buyBtn then return end
        local sf  = nodes.shopFrame
        local lf  = nodes.listFrame
        local tf  = nodes.toolFrame
        local btn = nodes.buyBtn

        pcall(function()
            nodes.toolShop.Enabled = true
            nodes.toolShop.DisplayOrder = 2147483640
            sf.Visible = true
            sf.AnchorPoint = Vector2.new(0.5, 0.5)
            sf.Position = UDim2.fromScale(0.64, 0.42)
            if lf and lf:IsA("ScrollingFrame") then
                lf.CanvasPosition = Vector2.zero
            end
        end)

        -- PENTING: Tunggu 2 RenderStepped agar UIGridLayout menghitung AbsolutePosition asli setelah Visible=true!
        waitFrames(2)

        if lf and lf:IsA("ScrollingFrame") and tf then
            pcall(function()
                local relY = tf.AbsolutePosition.Y - lf.AbsolutePosition.Y
                local targetY = math.max(0, relY - (lf.AbsoluteSize.Y * 0.30))
                lf.CanvasPosition = Vector2.new(0, targetY)
            end)
            waitFrames(2)
        end

        pcall(function()
            btn.Visible = true
            btn.Active = true
            if btn:IsA("GuiButton") then
                btn.Selectable = true
            end
        end)
    end

    local function sendRealClickAt(cx, cy, fastMode)
        if not VirtualInputManager then return false end
        pcall(function()
            VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
        end)
        RunService.RenderStepped:Wait()
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
        end)
        if fastMode then
            RunService.RenderStepped:Wait()
        else
            task.wait(0.03)
        end
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
        end)
        return true
    end

    local function triggerBuyByMode(mode, itemEntry, nodes, fastMode)
        local btn = nodes and nodes.buyBtn
        local remote = nodes and nodes.remote

        if mode == "replicatesignal" then
            if typeof(replicatesignal) ~= "function" or not btn or not btn:IsA("GuiButton") then return false end
            local ok = pcall(replicatesignal, btn.MouseButton1Click)
            return ok

        elseif mode == "vim_mouse_inset" or mode == "vim_mouse_raw" or mode == "vim_mouse_36" then
            if not VirtualInputManager or not btn then return false end
            local absPos  = btn.AbsolutePosition
            local absSize = btn.AbsoluteSize
            if absSize.X <= 1 or absSize.Y <= 1 then return false end

            local yOffset = 0
            if mode == "vim_mouse_inset" then
                pcall(function()
                    yOffset = GuiService:GetGuiInset().Y
                end)
            elseif mode == "vim_mouse_36" then
                yOffset = 36
            end

            local cx = math.floor(absPos.X + (absSize.X * 0.5) + 0.5)
            local cy = math.floor(absPos.Y + (absSize.Y * 0.5) + yOffset + 0.5)
            return sendRealClickAt(cx, cy, fastMode)

        elseif mode == "vim_return" then
            if not VirtualInputManager or not btn or not btn:IsA("GuiButton") then return false end
            pcall(function()
                GuiService.SelectedObject = btn
            end)
            RunService.RenderStepped:Wait()
            pcall(function()
                VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
            end)
            RunService.RenderStepped:Wait()
            pcall(function()
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
                GuiService.SelectedObject = nil
            end)
            return true

        elseif mode == "firesignal" then
            if not btn or not btn:IsA("GuiButton") then return false end
            local fired = false
            if typeof(firesignal) == "function" then
                pcall(function() firesignal(btn.MouseButton1Click); fired = true end)
                if not fired then pcall(function() firesignal(btn.Activated); fired = true end) end
            end
            if not fired and typeof(getconnections) == "function" then
                pcall(function()
                    for _, conn in ipairs(getconnections(btn.MouseButton1Click)) do
                        if conn.Fire then conn:Fire(); fired = true end
                    end
                end)
            end
            return fired

        elseif mode == "remote_name" then
            if not remote then return false end
            pcall(function() remote:FireServer(itemEntry.name) end)
            return true

        elseif mode == "remote_inst" then
            if not remote then return false end
            pcall(function() remote:FireServer(itemEntry.tool) end)
            return true
        end

        return false
    end

    local function calibrateAndBuyFirst(itemEntry, nodes)
        focusShopItemOnScreen(nodes)

        if cachedBuyMode then
            local before = getCurrentCoins()
            if triggerBuyByMode(cachedBuyMode, itemEntry, nodes, false) then
                local t0 = os.clock()
                while (os.clock() - t0) < 0.45 do
                    if getCurrentCoins() < before then
                        return true
                    end
                    task.wait(0.03)
                end
            end
            cachedBuyMode = nil
        end

        local candidates = {
            "replicatesignal",
            "vim_mouse_inset",
            "vim_mouse_raw",
            "vim_mouse_36",
            "vim_return",
            "firesignal",
            "remote_name",
            "remote_inst",
        }

        for _, mode in ipairs(candidates) do
            local before = getCurrentCoins()
            if triggerBuyByMode(mode, itemEntry, nodes, false) then
                local t0 = os.clock()
                while (os.clock() - t0) < 0.50 do
                    if getCurrentCoins() < before then
                        cachedBuyMode = mode
                        return true
                    end
                    task.wait(0.03)
                end
            end
        end

        return false
    end

    -- ========== UI: TAB COIN FOR HUTAN ==========
    local tabCoin = window:AddTab({ Name = "Coin For Hutan", Icon = "coins" })

    -- Section 1: Penambah Koin
    local secCoin = tabCoin:AddSection({ Name = "Penambah Koin" })

    secCoin:AddParagraph({
        Title = "!!WARNING!! HARAP DI BACA",
        Desc = "Penambahan coin bisa terdeteksi oleh sistem hutan jadi sehabis menambah koin pasti langsung di kick otomatis tapi gak di ban permanent, kalau di ban gw ga tanggung jawab ajg😂",
    })

    local coinInput = secCoin:AddInput({
        Name = "Masukkan Jumlah Koin",
        Desc = "Kelipatan 100",
        Placeholder = "Contoh: 1000...",
        Default = "1000",
        Callback = function() end,
    })

    secCoin:AddButton({
        Name = "Tambah Koin",
        Callback = function()
            if isAddingNow then
                notify("Coin For Hutan", "Sedang memproses penambahan koin, mohon tunggu...", 2)
                return
            end

            task.spawn(function()
                task.wait(0.05)

                local rawText = coinInput and coinInput:Get() or ""
                local targetCoins = parseCoinInput(rawText)

                if not targetCoins then
                    notify("Coin For Hutan", "Masukkan angka jumlah koin yang valid! (Contoh: 1000)", 3)
                    return
                end

                if targetCoins < MIN_ADD_COINS then
                    notify("Coin For Hutan", "Minimal penambahan koin adalah 100!", 3)
                    return
                end

                if (targetCoins % COIN_STEP) ~= 0 then
                    notify("Coin For Hutan", "Jumlah koin harus kelipatan 100! (Contoh: 100, 500, 1000)", 3)
                    return
                end

                local giveEvent = ReplicatedStorage:FindFirstChild("GiveCoinsEvent")
                    or ReplicatedStorage:WaitForChild("GiveCoinsEvent", 5)

                if not giveEvent then
                    notify("Coin For Hutan", "GiveCoinsEvent tidak ditemukan di server!", 3)
                    return
                end

                local loops = math.floor(targetCoins / COIN_STEP)
                isAddingNow = true

                if loops > 100 then
                    notify("Coin For Hutan", string.format("Memproses +%s Koin (%dx)...", formatNumber(targetCoins), loops), 2)
                end

                for i = 1, loops do
                    giveEvent:FireServer(COIN_STEP)
                    if (i % 50) == 0 then
                        task.wait()
                    end
                end

                isAddingNow = false
                notify(
                    "Coin For Hutan",
                    string.format("Berhasil menambahkan +%s Koin!", formatNumber(loops * COIN_STEP)),
                    3
                )
            end)
        end,
    })

    -- Section 2: Pengurang Koin (Beli Item Shop + Auto Hapus dari Inventory)
    local secReduce = tabCoin:AddSection({ Name = "Pengurang Koin" })

    local function buildReduceInfoText()
        return string.format("Saldo Koin: %s Koin", formatNumber(getCurrentCoins()))
    end

    local reduceInfoPara = secReduce:AddParagraph({
        Title = "Info Pengurang Koin",
        Desc = buildReduceInfoText(),
    })

    local coinsValObj = getCoinsValueObj()
    local coinsChangedConn = nil
    if coinsValObj then
        coinsChangedConn = coinsValObj.Changed:Connect(function()
            if reduceInfoPara and reduceInfoPara.SetDesc then
                reduceInfoPara:SetDesc(buildReduceInfoText())
            end
        end)
    end

    secReduce:AddButton({
        Name = "Habiskan Koin ke 0",
        Desc = "Klik lagi untuk batal",
        Callback = function()
            if isReducingNow then
                cancelReduce = true
                notify("Pengurang Koin", "Membatalkan proses pengurangan koin...", 2)
                return
            end

            task.spawn(function()
                task.wait(0.05)

                local startCoins = getCurrentCoins()
                if startCoins <= 0 then
                    notify("Pengurang Koin", "Koin kamu sudah 0!", 3)
                    return
                end

                local catalog = getShopCatalog()
                if #catalog == 0 then
                    notify("Pengurang Koin", "Daftar item Shop (ReplicatedStorage.Tools) tidak ditemukan!", 3)
                    return
                end

                local minPrice = math.huge
                for _, it in ipairs(catalog) do
                    if it.price < minPrice then
                        minPrice = it.price
                    end
                end
                if startCoins < minPrice then
                    notify("Pengurang Koin", string.format("Saldo koin (%s) lebih kecil dari harga item termurah (%s)!", formatNumber(startCoins), formatNumber(minPrice)), 3)
                    return
                end

                local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
                local toolShopGui = pgui and pgui:FindFirstChild("ToolShop")
                local shopFrame = toolShopGui and toolShopGui:FindFirstChild("ShopFrame")
                local listFrame = shopFrame and shopFrame:FindFirstChild("Frame")
                if not shopFrame then
                    notify("Pengurang Koin", "UI ToolShop tidak ditemukan!", 3)
                    return
                end

                local savedShopVisible = shopFrame.Visible
                local savedShopPos     = shopFrame.Position
                local savedShopAnchor  = shopFrame.AnchorPoint
                local savedOrder       = toolShopGui.DisplayOrder
                local savedCanvas      = (listFrame and listFrame:IsA("ScrollingFrame")) and listFrame.CanvasPosition or nil

                isReducingNow = true
                cancelReduce = false

                local watchedToolNames = {}
                for _, it in ipairs(catalog) do
                    watchedToolNames[it.name] = true
                end

                local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
                local function destroyBoughtTool(tool)
                    if not tool or not tool:IsA("Tool") then return end
                    if not watchedToolNames[tool.Name] then return end
                    task.spawn(function()
                        local eatEv = tool:FindFirstChild("eat")
                        if eatEv and eatEv:IsA("RemoteEvent") then
                            pcall(function() eatEv:FireServer() end)
                        end
                        task.wait(0.04)
                        if tool and tool.Parent then
                            pcall(function() tool:Destroy() end)
                        end
                    end)
                end

                local cleanConn = backpack and backpack.ChildAdded:Connect(destroyBoughtTool) or nil

                notify("Pengurang Koin", string.format("Menghabiskan %s Koin ke 0 (tembak remote langsung, auto-hapus)...", formatNumber(startCoins)), 2.5)

                local calibratedOk = false
                local diagMsg = ""
                local directRemote = toolShopGui:FindFirstChild("LocalScript") and toolShopGui.LocalScript:FindFirstChildOfClass("RemoteEvent") or nil
                local directRemoteMode = nil

                -- Coba tembak RemoteEvent langsung tanpa buka/scroll UI ToolShop
                if directRemote then
                    local testItem = nil
                    for _, it in ipairs(catalog) do
                        if it.price <= getCurrentCoins() then
                            testItem = it
                            break
                        end
                    end
                    if testItem then
                        for _, mode in ipairs({ "name", "tool" }) do
                            local before = getCurrentCoins()
                            pcall(function()
                                if mode == "name" then
                                    directRemote:FireServer(testItem.name)
                                else
                                    directRemote:FireServer(testItem.tool)
                                end
                            end)
                            local deadline = os.clock() + 0.45
                            while os.clock() < deadline do
                                if getCurrentCoins() < before then
                                    directRemoteMode = mode
                                    calibratedOk = true
                                    break
                                end
                                task.wait(0.03)
                            end
                            if directRemoteMode then break end
                        end
                    end
                end

                if directRemoteMode then
                    -- Mode super cepat: fokus tembak 2 item termahal (misal pancing + lentera = -23 per siklus)
                    local top1 = catalog[1]
                    local top2 = catalog[2]
                    while not cancelReduce do
                        local curCoins = getCurrentCoins()
                        if curCoins <= 0 or curCoins < minPrice then
                            break
                        end

                        local firedAny = false
                        if top1 and top1.price <= curCoins then
                            pcall(function()
                                if directRemoteMode == "name" then
                                    directRemote:FireServer(top1.name)
                                else
                                    directRemote:FireServer(top1.tool)
                                end
                            end)
                            firedAny = true
                        end
                        if top2 and top2.price <= curCoins then
                            pcall(function()
                                if directRemoteMode == "name" then
                                    directRemote:FireServer(top2.name)
                                else
                                    directRemote:FireServer(top2.tool)
                                end
                            end)
                            firedAny = true
                        end

                        -- Jika koin sudah di bawah harga top2, habiskan sisa dengan item lebih murah
                        if not firedAny then
                            for i = 3, #catalog do
                                local it = catalog[i]
                                if it.price <= curCoins then
                                    pcall(function()
                                        if directRemoteMode == "name" then
                                            directRemote:FireServer(it.name)
                                        else
                                            directRemote:FireServer(it.tool)
                                        end
                                    end)
                                    firedAny = true
                                    break
                                end
                            end
                        end

                        if not firedAny then break end
                        task.wait(0.02)
                    end
                else
                    -- Fallback ke klik UI: fokus 2 item termahal (pancing & lentera) secara beruntun
                    local top1 = catalog[1]
                    local top2 = catalog[2]
                    local nodes1 = top1 and getToolShopNodes(top1.name) or nil
                    local nodes2 = top2 and getToolShopNodes(top2.name) or nil

                    while not cancelReduce do
                        local coinsBeforePass = getCurrentCoins()
                        if coinsBeforePass <= 0 or coinsBeforePass < minPrice then
                            break
                        end

                        local boughtAnyInPass = false
                        local targetList = {}
                        if top1 and top1.price <= coinsBeforePass and nodes1 and nodes1.buyBtn then
                            table.insert(targetList, { item = top1, nodes = nodes1 })
                        end
                        if top2 and top2.price <= coinsBeforePass and nodes2 and nodes2.buyBtn then
                            table.insert(targetList, { item = top2, nodes = nodes2 })
                        end

                        if #targetList == 0 then
                            for i = 3, #catalog do
                                local it = catalog[i]
                                if it.price <= coinsBeforePass then
                                    local nd = getToolShopNodes(it.name)
                                    if nd and nd.buyBtn then
                                        table.insert(targetList, { item = it, nodes = nd })
                                        break
                                    end
                                end
                            end
                        end

                        if #targetList == 0 then break end

                        for _, entry in ipairs(targetList) do
                            if cancelReduce then break end
                            if entry.item.price <= getCurrentCoins() then
                                focusShopItemOnScreen(entry.nodes)
                                if not calibratedOk then
                                    if not calibrateAndBuyFirst(entry.item, entry.nodes) then
                                        local b = entry.nodes.buyBtn
                                        diagMsg = string.format("btn=%s size=%dx%d", b.ClassName, math.floor(b.AbsoluteSize.X), math.floor(b.AbsoluteSize.Y))
                                        break
                                    end
                                    calibratedOk = true
                                    boughtAnyInPass = true
                                else
                                    triggerBuyByMode(cachedBuyMode, entry.item, entry.nodes, true)
                                    boughtAnyInPass = true
                                end
                            end
                        end

                        if not calibratedOk or not boughtAnyInPass then
                            break
                        end
                    end
                end

                -- Pulihkan tampilan ShopFrame ke kondisi semula
                pcall(function()
                    GuiService.SelectedObject = nil
                    shopFrame.AnchorPoint = savedShopAnchor
                    shopFrame.Position = savedShopPos
                    shopFrame.Visible = savedShopVisible
                    toolShopGui.DisplayOrder = savedOrder
                    if savedCanvas and listFrame and listFrame:IsA("ScrollingFrame") then
                        listFrame.CanvasPosition = savedCanvas
                    end
                end)

                task.wait(0.2)
                if cleanConn then
                    pcall(function() cleanConn:Disconnect() end)
                    cleanConn = nil
                end

                if backpack then
                    for _, ch in ipairs(backpack:GetChildren()) do
                        if ch:IsA("Tool") and watchedToolNames[ch.Name] then
                            destroyBoughtTool(ch)
                        end
                    end
                end

                local endCoins = getCurrentCoins()
                local actualReduced = math.max(0, startCoins - endCoins)
                isReducingNow = false

                if not calibratedOk and actualReduced == 0 then
                    notify("Pengurang Koin", "Gagal beli dari ToolShop (" .. (diagMsg ~= "" and diagMsg or "no response") .. ")", 4)
                elseif cancelReduce then
                    notify("Pengurang Koin", string.format("Dibatalkan! Berkurang -%s Koin (Sisa: %s Koin).", formatNumber(actualReduced), formatNumber(endCoins)), 3)
                else
                    notify("Pengurang Koin", string.format("Selesai! Berkurang -%s Koin (Sisa: %s Koin).", formatNumber(actualReduced), formatNumber(endCoins)), 3.5)
                end
            end)
        end,
    })

    window:OnUnload(function()
        cancelReduce = true
        pcall(function() GuiService.SelectedObject = nil end)
        if coinsChangedConn then
            pcall(function() coinsChangedConn:Disconnect() end)
            coinsChangedConn = nil
        end
    end)

    -- ========================================================================
    -- TAB BARU: GODZILLA (Hutan) — KHUSUS OWNER (TESTING)
    -- Menghapus pohon map Hutan (workspace.Forest) + Spawn Godzilla Minus One
    -- AssetId 116939583685008 ukuran raksasa 20x Godzilla Disaster Mode!
    -- ========================================================================
    local OWNER_USERNAMES = {
        ["kurooneko874"]  = true,
        ["kurooneko1140"] = true,
    }
    local function isOwnerPlayer()
        return LocalPlayer and OWNER_USERNAMES[string.lower(tostring(LocalPlayer.Name or ""))] == true
    end

    if isOwnerPlayer() then
        local SoundService = game:GetService("SoundService")
        local HttpService  = ctx.HttpService or game:GetService("HttpService")
        local GODZILLA_ASSET_ID = 116939583685008
        local DISASTER_GODZILLA_HEIGHT = 55 -- Tinggi Godzilla Disaster Mode (~55 stud)
        local POS_SAVE_FILE = "KurooHUB/godzilla_hutan_pos.json"

        -- Default Posisi, Rotasi & Skala Final Godzilla Minus One (Map Hutan)
        local DEFAULT_POS   = Vector3.new(592.07, 465.00, -1526.32)
        local DEFAULT_YAW   = 110.0
        local DEFAULT_PITCH = 0.0
        local DEFAULT_SCALE = 15

        local gzEnabled      = false
        local gzRemoveProps  = true
        local gzScaleMult    = DEFAULT_SCALE
        local gzSpawnDist    = 420
        local gzMoveStep     = 25
        local gzPos          = DEFAULT_POS
        local gzYawDeg       = DEFAULT_YAW
        local gzPitchDeg     = DEFAULT_PITCH
        local gzToken        = 0

        local cachedTemplate = nil
        local activeModel    = nil
        local activeBaseCF   = nil
        local activeAnimConn = nil
        local camShakeAmt    = 0
        local removedProps   = {} -- { { obj = Instance, parent = Instance }, ... }
        local removedLookup  = {}
        local propsCleared   = false

        local posInfoPara    = nil
        local yawSliderUI    = nil
        local pitchSliderUI  = nil
        local isSyncingGzUI  = false

        local function isCharacterModel(inst)
            return inst and inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") ~= nil
        end

        local function isProtectedKuroo(inst)
            local low = string.lower(tostring(inst.Name or ""))
            return low:find("kuroo", 1, true) ~= nil
        end

        local function shouldRemoveHutanObject(inst)
            if not inst or isProtectedKuroo(inst) or isCharacterModel(inst) then return false end
            local low = string.lower(tostring(inst.Name or ""))
            -- Semua target dari foto Explorer user:
            -- Forest trees, Canopy Ride/Teleport, TreeH Plat, Rope, RopeBridge, Slide, SwingLake, Tire Swing, TreeSwing, Picnic Table
            if low == "rope" or low == "ropebridge" or low == "slide"
                or low == "swinglake" or low == "tire swing" or low == "treeswing"
                or low == "treeh plat" or low == "picnic table" or low == "ziplinestructure"
                or low == "teleport body" then
                return true
            end
            if low:find("canopy", 1, true)
                or low:find("zipline", 1, true)
                or low:find("treeh", 1, true)
                or low:find("ropebridge", 1, true)
                or low:find("swinglake", 1, true)
                or low:find("treeswing", 1, true)
                or low:find("tire swing", 1, true)
                or low:find("picnic table", 1, true)
                or low:find("beechwood", 1, true)
                or low:find("pohon", 1, true) then
                return true
            end
            if inst:IsA("Model") and low:find("tree", 1, true) then
                return true
            end
            return false
        end

        local function stashObject(obj)
            if not obj or not obj.Parent or removedLookup[obj] then return false end
            if isProtectedKuroo(obj) or isCharacterModel(obj) then return false end
            removedLookup[obj] = true
            table.insert(removedProps, { obj = obj, parent = obj.Parent })
            pcall(function() obj.Parent = nil end)
            return true
        end

        local function clearHutanMapProps()
            if propsCleared then return #removedProps end
            propsCleared = true
            local count = 0

            -- 1. Hapus seluruh isi folder Forest (kecuali Butterfly), Canopy Ride, Canopy Teleport, ZiplineStructure, & Teleport Body
            local fullClearFolders = {
                { name = "Forest",           keep = { butterfly = true } },
                { name = "Canopy Ride",      keep = {} },
                { name = "Canopy Teleport",  keep = {} },
                { name = "ZiplineStructure", keep = {} },
                { name = "Teleport Body",    keep = {} },
            }
            for _, fDef in ipairs(fullClearFolders) do
                local folder = workspace:FindFirstChild(fDef.name)
                if folder then
                    local children = folder:GetChildren()
                    for i, ch in ipairs(children) do
                        local low = string.lower(ch.Name)
                        if not fDef.keep[low] then
                            if stashObject(ch) then count = count + 1 end
                            if i % 150 == 0 then task.wait() end
                        end
                    end
                end
            end

            -- 2. Sapu objek target (TreeH Plat, Rope, RopeBridge, Slide, SwingLake, Tire Swing, TreeSwing, Picnic Table, dll.)
            --    di root workspace maupun di dalam folder-folder tingkat 1 & 2 (misal Deco, Display, dll.)
            local checked = 0
            local function scanContainer(container, depth)
                if not container or isProtectedKuroo(container) or isCharacterModel(container) then return end
                for _, ch in ipairs(container:GetChildren()) do
                    if not removedLookup[ch] and not isProtectedKuroo(ch) and not isCharacterModel(ch) then
                        checked = checked + 1
                        if shouldRemoveHutanObject(ch) then
                            if stashObject(ch) then count = count + 1 end
                        elseif depth < 2 and (ch:IsA("Folder") or ch:IsA("Model")) then
                            scanContainer(ch, depth + 1)
                        end
                        if checked % 250 == 0 then task.wait() end
                    end
                end
            end
            scanContainer(workspace, 0)

            return count
        end

        local function restoreHutanMapProps(instant)
            if not propsCleared and #removedProps == 0 then return end
            propsCleared = false
            for i = #removedProps, 1, -1 do
                local rec = removedProps[i]
                if rec and rec.obj and rec.parent and rec.parent.Parent then
                    pcall(function() rec.obj.Parent = rec.parent end)
                end
                if not instant and i % 150 == 0 then
                    task.wait()
                end
            end
            table.clear(removedProps)
            table.clear(removedLookup)
        end

        local function updatePosDisplay()
            if not posInfoPara then return end
            if not gzPos then
                posInfoPara:SetDesc("Belum spawn — aktifkan Godzilla dulu lalu atur posisi di bawah.")
                return
            end
            posInfoPara:SetDesc(string.format(
                "Pos: (%.1f, %.1f, %.1f) | Yaw: %.0f° | Pitch: %.0f° | Skala: %dx",
                gzPos.X, gzPos.Y, gzPos.Z, gzYawDeg, gzPitchDeg, gzScaleMult
            ))
        end

        local function applyGodzillaTransform()
            if not gzPos then return end
            gzYawDeg = gzYawDeg % 360
            activeBaseCF = CFrame.new(gzPos)
                * CFrame.Angles(0, math.rad(gzYawDeg), 0)
                * CFrame.Angles(math.rad(gzPitchDeg), 0, 0)
            if activeModel and activeModel.Parent then
                pcall(function() activeModel:PivotTo(activeBaseCF) end)
            end
            updatePosDisplay()
        end

        local function saveLocalGodzillaPos()
            if not gzPos or not writefile then return end
            pcall(function()
                if makefolder and isfolder then
                    if not isfolder("KurooHUB") then makefolder("KurooHUB") end
                elseif makefolder then
                    makefolder("KurooHUB")
                end
                writefile(POS_SAVE_FILE, HttpService:JSONEncode({
                    x = math.floor(gzPos.X * 10 + 0.5) / 10,
                    y = math.floor(gzPos.Y * 10 + 0.5) / 10,
                    z = math.floor(gzPos.Z * 10 + 0.5) / 10,
                    yaw = math.floor(gzYawDeg + 0.5),
                    pitch = math.floor(gzPitchDeg + 0.5),
                    scale = gzScaleMult,
                }))
            end)
        end

        local function loadLocalGodzillaPos()
            if not (isfile and readfile) then return nil end
            local ok, dec = pcall(function()
                if not isfile(POS_SAVE_FILE) then return nil end
                return HttpService:JSONDecode(readfile(POS_SAVE_FILE))
            end)
            if ok and type(dec) == "table" and tonumber(dec.x) and tonumber(dec.y) and tonumber(dec.z) then
                return dec
            end
            return nil
        end

        local function playGodzillaRoar()
            camShakeAmt = math.max(camShakeAmt, 1.35)
            task.spawn(function()
                local roarIds = {
                    "rbxassetid://9114222045",
                    "rbxassetid://138087017",
                    "rbxassetid://12222084",
                }
                for _, sid in ipairs(roarIds) do
                    local snd = Instance.new("Sound")
                    snd.Name = "KurooGodzillaHutanRoar"
                    snd.SoundId = sid
                    snd.Volume = 1.15
                    snd.PlaybackSpeed = 0.42
                    local dist = Instance.new("DistortionSoundEffect")
                    dist.Level = 0.55
                    dist.Parent = snd
                    local pitch = Instance.new("PitchShiftSoundEffect")
                    pitch.Octave = 0.55
                    pitch.Parent = snd
                    local echo = Instance.new("EchoSoundEffect")
                    echo.Delay = 0.35
                    echo.Feedback = 0.35
                    echo.WetLevel = -4
                    echo.Parent = snd
                    snd.Parent = SoundService
                    pcall(function() snd:Play() end)
                    local t0 = os.clock()
                    while not snd.IsLoaded and (os.clock() - t0) < 1.2 do
                        task.wait(0.05)
                    end
                    if snd.IsLoaded then
                        task.delay(6.0, function()
                            if snd and snd.Parent then pcall(function() snd:Stop(); snd:Destroy() end) end
                        end)
                        return
                    else
                        pcall(function() snd:Stop(); snd:Destroy() end)
                    end
                end
            end)
        end

        local function destroyGodzillaModel()
            if activeAnimConn then
                pcall(function() activeAnimConn:Disconnect() end)
                activeAnimConn = nil
            end
            if activeModel then
                pcall(function() activeModel:Destroy() end)
                activeModel = nil
            end
            activeBaseCF = nil
            local old = workspace:FindFirstChild("KurooGodzillaHutan_Colossal")
            if old then pcall(function() old:Destroy() end) end
        end

        local function loadGodzillaTemplate()
            if cachedTemplate then
                return cachedTemplate:Clone()
            end
            if not game.GetObjects then
                return nil, "Executor tidak support game:GetObjects!"
            end
            local ok, objs = pcall(function()
                return game:GetObjects("rbxassetid://" .. tostring(GODZILLA_ASSET_ID))
            end)
            if not ok or type(objs) ~= "table" or #objs == 0 then
                return nil, "Gagal load model Godzilla (" .. tostring(GODZILLA_ASSET_ID) .. ")"
            end

            local wrap = Instance.new("Model")
            wrap.Name = "KurooGodzillaHutan_Template"
            for _, obj in ipairs(objs) do
                obj.Parent = wrap
            end

            local partCount = 0
            local firstPart = nil
            for _, d in ipairs(wrap:GetDescendants()) do
                if d:IsA("BaseScript") or d:IsA("Humanoid") or d:IsA("TouchTransmitter")
                    or d:IsA("ForceField") or d:IsA("BodyMover") or d:IsA("Sound")
                    or d:IsA("BillboardGui") or d:IsA("Animator") then
                    pcall(function() d:Destroy() end)
                elseif d:IsA("BasePart") then
                    d.Anchored = true
                    d.CanCollide = false
                    d.CanTouch = false
                    d.CanQuery = false
                    d.CastShadow = true
                    pcall(function() d.Massless = true end)
                    partCount = partCount + 1
                    if not firstPart then firstPart = d end
                end
            end

            if partCount == 0 then
                wrap:Destroy()
                return nil, "Model tidak memiliki BasePart!"
            end

            wrap.PrimaryPart = wrap:FindFirstChild("HumanoidRootPart", true) or firstPart
            cachedTemplate = wrap
            return wrap:Clone()
        end

        local function getGroundYAt(x, z, fallbackY)
            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if terrain then
                local trc = RaycastParams.new()
                trc.FilterType = Enum.RaycastFilterType.Include
                trc.FilterDescendantsInstances = { terrain }
                trc.IgnoreWater = false
                local hit = workspace:Raycast(Vector3.new(x, (fallbackY or 60) + 450, z), Vector3.new(0, -1000, 0), trc)
                if hit then
                    return hit.Position.Y
                end
            end
            return fallbackY or 30
        end

        local function getBottomOffset(mdl)
            local bbCF, bbSize = mdl:GetBoundingBox()
            local piv = mdl:GetPivot()
            return piv.Position.Y - (bbCF.Position.Y - bbSize.Y * 0.5)
        end

        local function scaleGodzillaModel(mdl, mult)
            local targetH = DISASTER_GODZILLA_HEIGHT * mult
            local _, origSize = mdl:GetBoundingBox()
            local origH = math.max(origSize.Y, 1)
            local reqFactor = targetH / origH

            local maxPartAxis = 0.01
            local allParts = {}
            for _, d in ipairs(mdl:GetDescendants()) do
                if d:IsA("BasePart") then
                    allParts[#allParts + 1] = d
                    local s = d.Size
                    local m = math.max(s.X, s.Y, s.Z)
                    if m > maxPartAxis then maxPartAxis = m end
                end
            end

            local safeFactor = math.min(reqFactor, 2040 / maxPartAxis)
            local okScale = pcall(function()
                mdl:ScaleTo(mdl:GetScale() * safeFactor)
            end)

            if not okScale then
                local pivot = mdl:GetPivot()
                local pivPos = pivot.Position
                for _, p in ipairs(allParts) do
                    local rel = p.Position - pivPos
                    local rot = p.CFrame - p.CFrame.Position
                    p.Size = p.Size * safeFactor
                    p.CFrame = CFrame.new(pivPos + rel * safeFactor) * rot
                    local sm = p:FindFirstChildOfClass("SpecialMesh")
                    if sm then sm.Scale = sm.Scale * safeFactor end
                end
            end

            if reqFactor > safeFactor * 1.02 then
                local extra = reqFactor / safeFactor
                for _, p in ipairs(allParts) do
                    local sm = p:FindFirstChildOfClass("SpecialMesh")
                    if sm then sm.Scale = sm.Scale * extra end
                end
            end

            local _, finalSize = mdl:GetBoundingBox()
            return finalSize
        end

        local function computeSpawnAheadPosYaw(mdl)
            local cam = workspace.CurrentCamera
            local char = LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")

            local origin = (root and root.Position) or (cam and cam.CFrame.Position) or Vector3.new(0, 35, 0)
            local look = (cam and cam.CFrame.LookVector) or (root and root.CFrame.LookVector) or Vector3.new(0, 0, -1)
            local flatLook = Vector3.new(look.X, 0, look.Z)
            if flatLook.Magnitude < 0.05 then flatLook = Vector3.new(0, 0, -1) else flatLook = flatLook.Unit end

            local targetXZ = origin + flatLook * gzSpawnDist
            local groundY = getGroundYAt(targetXZ.X, targetXZ.Z, origin.Y)
            local bottomOffset = getBottomOffset(mdl)
            local toPlayer = Vector3.new(origin.X - targetXZ.X, 0, origin.Z - targetXZ.Z)
            local faceYawDeg = math.deg(math.atan2(-toPlayer.X, -toPlayer.Z)) % 360

            return Vector3.new(targetXZ.X, groundY - 2.0 + bottomOffset, targetXZ.Z), faceYawDeg
        end

        local function syncRotSliders()
            isSyncingGzUI = true
            if yawSliderUI then pcall(function() yawSliderUI:Set(math.floor(gzYawDeg + 0.5) % 360) end) end
            if pitchSliderUI then pcall(function() pitchSliderUI:Set(math.floor(gzPitchDeg + 0.5)) end) end
            isSyncingGzUI = false
        end

        local function startGodzillaAliveLoop()
            if activeAnimConn then
                pcall(function() activeAnimConn:Disconnect() end)
                activeAnimConn = nil
            end
            local tStart = os.clock()
            activeAnimConn = RunService.Heartbeat:Connect(function(dt)
                if not activeModel or not activeModel.Parent or not activeBaseCF then return end
                local elapsed = os.clock() - tStart
                local breathY = math.sin(elapsed * 0.95) * 1.4
                local swayRoll = math.sin(elapsed * 0.45) * math.rad(0.45)
                pcall(function()
                    activeModel:PivotTo(activeBaseCF * CFrame.new(0, breathY, 0) * CFrame.Angles(0, 0, swayRoll))
                end)

                if camShakeAmt > 0.01 then
                    local cam = workspace.CurrentCamera
                    if cam then
                        local amp = camShakeAmt * 0.55
                        cam.CFrame = cam.CFrame * CFrame.new((math.random() - 0.5) * 2 * amp, (math.random() - 0.5) * 2 * amp, 0)
                    end
                    camShakeAmt = math.max(0, camShakeAmt - dt * 1.6)
                end
            end)
        end

        local function spawnColossalGodzilla(reposition, useSaved)
            gzToken = gzToken + 1
            local myTok = gzToken

            task.spawn(function()
                if gzRemoveProps then
                    clearHutanMapProps()
                end
                if gzToken ~= myTok or not gzEnabled then return end

                local hadPos = gzPos
                destroyGodzillaModel()

                notify("GODZILLA (Hutan)", "Memuat Godzilla Minus One (" .. tostring(gzScaleMult) .. "x)...", 2.5)
                local mdl, err = loadGodzillaTemplate()
                if gzToken ~= myTok or not gzEnabled then
                    if mdl then pcall(function() mdl:Destroy() end) end
                    return
                end
                if not mdl then
                    notify("GODZILLA (Hutan)", tostring(err or "Gagal load model Godzilla!"), 4)
                    return
                end

                mdl.Name = "KurooGodzillaHutan_Colossal"
                mdl.Parent = workspace

                local finalSize = scaleGodzillaModel(mdl, gzScaleMult)

                if reposition then
                    -- Gunakan posisi & rotasi DEFAULT final yang sudah dikunci!
                    gzPos = DEFAULT_POS
                    gzYawDeg = DEFAULT_YAW
                    gzPitchDeg = DEFAULT_PITCH
                elseif hadPos then
                    -- Pertahankan posisi & rotasi aktif saat ganti slider skala
                    gzPos = hadPos
                else
                    gzPos = DEFAULT_POS
                    gzYawDeg = DEFAULT_YAW
                    gzPitchDeg = DEFAULT_PITCH
                end

                activeModel = mdl
                applyGodzillaTransform()
                syncRotSliders()
                startGodzillaAliveLoop()
                playGodzillaRoar()

                notify(
                    "GODZILLA (Hutan)",
                    string.format("Aktif! Tinggi: %.0f stud | Objek dihapus: %d", finalSize.Y, #removedProps),
                    3.5
                )
            end)
        end

        local function disableGodzillaMode(instant)
            gzEnabled = false
            gzToken = gzToken + 1
            destroyGodzillaModel()
            restoreHutanMapProps(instant == true)
        end

        local function nudgeGodzilla(dx, dy, dz)
            if not gzEnabled or not activeModel or not activeModel.Parent or not gzPos then
                notify("GODZILLA (Hutan)", "Aktifkan Godzilla dulu!", 2)
                return
            end
            gzPos = gzPos + Vector3.new(dx, dy, dz)
            applyGodzillaTransform()
            saveLocalGodzillaPos()
        end

        local tabGodzilla = window:AddTab({ Name = "GODZILLA (Hutan)", Icon = "flame" })
        local secGz = tabGodzilla:AddSection({ Name = "GODZILLA (Hutan) — Owner Only" })

        secGz:AddToggle({
            Name = "Aktifkan Godzilla (Hutan)",
            Default = false,
            Callback = function(state)
                gzEnabled = state
                if state then
                    spawnColossalGodzilla(true, true)
                else
                    disableGodzillaMode(false)
                    notify("GODZILLA (Hutan)", "Godzilla dimatikan & semua objek map dikembalikan.", 2.5)
                end
            end,
        })

        secGz:AddToggle({
            Name = "Hapus Pohon, Canopy & Props",
            Default = true,
            Callback = function(state)
                gzRemoveProps = state
                if not gzEnabled then return end
                if state then
                    local n = clearHutanMapProps()
                    notify("GODZILLA (Hutan)", "Objek map dibersihkan (" .. tostring(n) .. " objek).", 2)
                else
                    restoreHutanMapProps(false)
                    notify("GODZILLA (Hutan)", "Semua objek map dikembalikan.", 2)
                end
            end,
        })

        local scaleDebounceTok = 0
        secGz:AddSlider({
            Name = "Ukuran Godzilla (x Disaster)",
            Min = 1,
            Max = 30,
            Default = DEFAULT_SCALE,
            Callback = function(val)
                gzScaleMult = val
                if gzEnabled and activeModel and activeModel.Parent then
                    scaleDebounceTok = scaleDebounceTok + 1
                    local myDeb = scaleDebounceTok
                    task.delay(0.25, function()
                        if scaleDebounceTok == myDeb and gzEnabled then
                            spawnColossalGodzilla(false, false)
                        end
                    end)
                end
            end,
        })

        secGz:AddButton({
            Name = "Auman Godzilla (Roar)",
            Callback = function()
                playGodzillaRoar()
            end,
        })

        -- ===== SECTION TOOLS ATUR POSISI & ROTASI DEFAULT =====
        local secPos = tabGodzilla:AddSection({ Name = "Atur Posisi & Rotasi" })

        posInfoPara = secPos:AddParagraph({
            Title = "Koordinat Aktif",
            Desc  = "Belum spawn — aktifkan Godzilla dulu lalu atur posisi di bawah.",
        })

        secPos:AddSlider({
            Name = "Step Geser (Stud)",
            Min = 1,
            Max = 150,
            Default = 25,
            Callback = function(val)
                gzMoveStep = val
            end,
        })

        secPos:AddButton({
            Name = "Geser X (+ Timur)",
            Callback = function() nudgeGodzilla(gzMoveStep, 0, 0) end,
        })
        secPos:AddButton({
            Name = "Geser X (- Barat)",
            Callback = function() nudgeGodzilla(-gzMoveStep, 0, 0) end,
        })
        secPos:AddButton({
            Name = "Geser Z (+ Selatan)",
            Callback = function() nudgeGodzilla(0, 0, gzMoveStep) end,
        })
        secPos:AddButton({
            Name = "Geser Z (- Utara)",
            Callback = function() nudgeGodzilla(0, 0, -gzMoveStep) end,
        })
        secPos:AddButton({
            Name = "Naik Y (+ Atas)",
            Callback = function() nudgeGodzilla(0, gzMoveStep, 0) end,
        })
        secPos:AddButton({
            Name = "Turun Y (- Bawah)",
            Callback = function() nudgeGodzilla(0, -gzMoveStep, 0) end,
        })

        secPos:AddButton({
            Name = "Napak Tanah Otomatis (Drop)",
            Callback = function()
                if not gzEnabled or not activeModel or not activeModel.Parent or not gzPos then
                    notify("GODZILLA (Hutan)", "Aktifkan Godzilla dulu!", 2)
                    return
                end
                local gy = getGroundYAt(gzPos.X, gzPos.Z, gzPos.Y)
                local bottomOffset = getBottomOffset(activeModel)
                gzPos = Vector3.new(gzPos.X, gy - 2.0 + bottomOffset, gzPos.Z)
                applyGodzillaTransform()
                saveLocalGodzillaPos()
                notify("GODZILLA (Hutan)", "Kaki Godzilla menapak Terrain.", 2)
            end,
        })

        yawSliderUI = secPos:AddSlider({
            Name = "Rotasi Yaw (°)",
            Min = 0,
            Max = 360,
            Default = DEFAULT_YAW,
            Callback = function(val)
                if isSyncingGzUI then return end
                gzYawDeg = val % 360
                if gzEnabled and gzPos then
                    applyGodzillaTransform()
                    saveLocalGodzillaPos()
                end
            end,
        })

        secPos:AddButton({
            Name = "Putar +15°",
            Callback = function()
                if not gzEnabled or not gzPos then return end
                gzYawDeg = (gzYawDeg + 15) % 360
                applyGodzillaTransform()
                syncRotSliders()
                saveLocalGodzillaPos()
            end,
        })
        secPos:AddButton({
            Name = "Putar -15°",
            Callback = function()
                if not gzEnabled or not gzPos then return end
                gzYawDeg = (gzYawDeg - 15) % 360
                applyGodzillaTransform()
                syncRotSliders()
                saveLocalGodzillaPos()
            end,
        })

        pitchSliderUI = secPos:AddSlider({
            Name = "Kemiringan Pitch (°)",
            Min = -30,
            Max = 30,
            Default = 0,
            Callback = function(val)
                if isSyncingGzUI then return end
                gzPitchDeg = val
                if gzEnabled and gzPos then
                    applyGodzillaTransform()
                    saveLocalGodzillaPos()
                end
            end,
        })

        secPos:AddSlider({
            Name = "Jarak Spawn Depan (Stud)",
            Min = 80,
            Max = 1200,
            Default = 420,
            Callback = function(val)
                gzSpawnDist = val
            end,
        })

        secPos:AddButton({
            Name = "Pindahkan ke Depan Kamera",
            Callback = function()
                if not gzEnabled or not activeModel or not activeModel.Parent then
                    notify("GODZILLA (Hutan)", "Aktifkan Godzilla dulu!", 2)
                    return
                end
                gzPos, gzYawDeg = computeSpawnAheadPosYaw(activeModel)
                gzPitchDeg = 0
                applyGodzillaTransform()
                syncRotSliders()
                saveLocalGodzillaPos()
                notify("GODZILLA (Hutan)", "Dipindahkan ke depan kamera!", 2)
            end,
        })

        secPos:AddButton({
            Name = "Copy Posisi & Rotasi Default",
            Callback = function()
                if not gzPos then
                    notify("GODZILLA (Hutan)", "Spawn Godzilla dulu!", 2)
                    return
                end
                saveLocalGodzillaPos()
                local txt = string.format(
                    "DEFAULT_POS = Vector3.new(%.2f, %.2f, %.2f), DEFAULT_YAW = %.1f, DEFAULT_PITCH = %.1f, DEFAULT_SCALE = %d",
                    gzPos.X, gzPos.Y, gzPos.Z, gzYawDeg, gzPitchDeg, gzScaleMult
                )
                if setclipboard then
                    pcall(setclipboard, txt)
                    notify("GODZILLA (Hutan)", "Koordinat dicopy ke clipboard! Tinggal paste ke chat.", 3.5)
                else
                    print("[GODZILLA DEFAULT]", txt)
                    notify("GODZILLA (Hutan)", "Cek F9 Console (setclipboard tidak tersedia).", 3.5)
                end
            end,
        })

        window:OnUnload(function()
            disableGodzillaMode(true)
            if cachedTemplate then
                pcall(function() cachedTemplate:Destroy() end)
                cachedTemplate = nil
            end
        end)
    end
end
