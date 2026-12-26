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
    -- TAB: GODZILLA (Hutan) — PUBLIC (WARNA KUNING EMAS)
    -- Kota Hancur (4.465 part + 73 Asap 3D + 4 Asset ID 100% Replika) +
    -- Godzilla Minus One (15x) + Visual Musim Hujan + Soundtrack Suite II +
    -- Auman Godzilla tiap 30 detik!
    -- ========================================================================
    do
        local HttpService      = ctx.HttpService or game:GetService("HttpService")
        local Lighting         = ctx.Lighting or game:GetService("Lighting")
        local SoundService     = game:GetService("SoundService")
        local UserInputService = ctx.UserInputService or game:GetService("UserInputService")
        local CoreGui          = game:GetService("CoreGui")
        local isMobile         = (ctx.isMobile ~= nil) and ctx.isMobile or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
        local KUROO_DATA_BASE  = ctx.KUROO_DATA_BASE or "https://raw.githubusercontent.com/KurooNeko874/Universal-Script/main/data"
        local KUROO_REPO_RAW   = KUROO_DATA_BASE:gsub("/data$", "")

        local GODZILLA_ASSET_ID        = 116939583685008
        local DISASTER_GODZILLA_HEIGHT = 55 -- Tinggi Godzilla Disaster Mode (~55 stud)

        -- Default Posisi, Rotasi & Skala Final Godzilla Minus One (Map Hutan)
        local DEFAULT_POS   = Vector3.new(592.07, 465.00, -1526.32)
        local DEFAULT_YAW   = 110.0
        local DEFAULT_PITCH = 0.0
        local DEFAULT_SCALE = 15

        -- Audio Settings
        local BGM_TARGET_VOLUME  = 0.26 -- Lagu Godzilla Suite II (agak dikecilkan sesuai request)
        local ROAR_VOLUME        = 0.85 -- Auman Godzilla jelas & menggelegar tiap 30 detik
        local ROAR_INTERVAL_SEC  = 30
        local RAIN_AMBIENT_VOL   = 0.22 -- Suara hujan lembut di latar belakang
        local RAIN_AMBIENT_IDS   = {
            "rbxassetid://137061816250912",
            "rbxassetid://88831001122997",
            "rbxassetid://16850883198",
        }

        local gzEnabled          = false
        local gzToken            = 0
        local cachedTemplate     = nil
        local cachedCityData     = nil
        local importedAssetCache = {}
        local activeModel        = nil
        local activeCityFolder   = nil
        local removedProps       = {} -- { { obj = Instance, parent = Instance }, ... }
        local removedLookup      = {}
        local propsCleared       = false
        local terrainColorSnap   = {}
        local origDecoration     = nil

        -- State Visual Musim Hujan & Audio Godzilla
        local lightingSnap       = nil
        local stashedLightingFx  = {}
        local createdLightingFx  = {}
        local stashedClouds      = nil
        local rainEmitterPart    = nil
        local rainSplashPart     = nil
        local rainFollowConn     = nil
        local rainAmbientSound   = nil
        local bgmSound           = nil
        local activeRoarSound    = nil
        local roarShakeBound     = false

        local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"
        local FIRE_TEX  = "rbxasset://textures/particles/fire_main.dds"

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
                or low:find("pohon", 1, true)
                or low:find("grass", 1, true)
                or low:find("rumput", 1, true)
                or low:find("bush", 1, true)
                or low:find("semak", 1, true)
                or low:find("shrub", 1, true)
                or low:find("fern", 1, true)
                or low:find("foliage", 1, true)
                or low:find("flower", 1, true)
                or low:find("bunga", 1, true)
                or low:find("plant", 1, true)
                or low:find("weed", 1, true) then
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

        -- Ubah tanah map Hutan jadi tandus basah (efek hujan + tanpa rumput 3D Terrain, 100% reversibel!)
        local function setBarrenTerrain(enable)
            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if not terrain then return end

            if enable then
                if gethiddenproperty and origDecoration == nil then
                    local ok, val = pcall(gethiddenproperty, terrain, "Decoration")
                    if ok then origDecoration = val end
                end
                if sethiddenproperty then
                    pcall(sethiddenproperty, terrain, "Decoration", false)
                end
                pcall(function() terrain.Decoration = false end)

                -- Palet tanah tandus basah gelap cocok dengan hujan deras & kota hancur
                local barrenCols = {
                    [Enum.Material.Grass]      = Color3.fromRGB(82, 74, 66),
                    [Enum.Material.LeafyGrass] = Color3.fromRGB(74, 66, 58),
                    [Enum.Material.Ground]     = Color3.fromRGB(72, 64, 56),
                    [Enum.Material.Mud]        = Color3.fromRGB(58, 52, 46),
                    [Enum.Material.Sand]       = Color3.fromRGB(94, 86, 76),
                    [Enum.Material.Rock]       = Color3.fromRGB(62, 62, 66),
                    [Enum.Material.Slate]      = Color3.fromRGB(54, 56, 60),
                }
                for mat, col in pairs(barrenCols) do
                    if terrainColorSnap[mat] == nil then
                        local ok, orig = pcall(function() return terrain:GetMaterialColor(mat) end)
                        if ok and orig then terrainColorSnap[mat] = orig end
                    end
                    pcall(function() terrain:SetMaterialColor(mat, col) end)
                end
            else
                local restoreVal = (origDecoration ~= nil) and origDecoration or true
                if sethiddenproperty then
                    pcall(sethiddenproperty, terrain, "Decoration", restoreVal)
                end
                pcall(function() terrain.Decoration = restoreVal end)
                origDecoration = nil

                for mat, origCol in pairs(terrainColorSnap) do
                    pcall(function() terrain:SetMaterialColor(mat, origCol) end)
                end
                table.clear(terrainColorSnap)
            end
        end

        -- ====================================================================
        -- VISUAL MUSIM HUJAN (LANGIT MENDUNG + HUJAN 3D DERAS + CIPRATAN TANAH)
        -- ====================================================================
        local function stopRainVisuals()
            if rainFollowConn then
                pcall(function() rainFollowConn:Disconnect() end)
                rainFollowConn = nil
            end
            if rainEmitterPart then pcall(function() rainEmitterPart:Destroy() end); rainEmitterPart = nil end
            if rainSplashPart then pcall(function() rainSplashPart:Destroy() end); rainSplashPart = nil end
            local oldR = workspace:FindFirstChild("KurooGz_RainEmitter")
            if oldR then pcall(function() oldR:Destroy() end) end
            local oldS = workspace:FindFirstChild("KurooGz_RainSplash")
            if oldS then pcall(function() oldS:Destroy() end) end

            if rainAmbientSound then
                pcall(function() rainAmbientSound:Stop(); rainAmbientSound:Destroy() end)
                rainAmbientSound = nil
            end

            for _, fx in ipairs(createdLightingFx) do
                pcall(function() fx:Destroy() end)
            end
            table.clear(createdLightingFx)

            for _, rec in ipairs(stashedLightingFx) do
                if rec.obj and rec.parent then
                    pcall(function() rec.obj.Parent = rec.parent end)
                end
            end
            table.clear(stashedLightingFx)

            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if terrain then
                local gzClouds = terrain:FindFirstChild("KurooGz_StormClouds")
                if gzClouds then pcall(function() gzClouds:Destroy() end) end
                if stashedClouds then
                    pcall(function() stashedClouds.Parent = terrain end)
                    stashedClouds = nil
                end
            end

            if lightingSnap then
                pcall(function()
                    Lighting.ClockTime            = lightingSnap.ClockTime
                    Lighting.Brightness           = lightingSnap.Brightness
                    Lighting.Ambient              = lightingSnap.Ambient
                    Lighting.OutdoorAmbient       = lightingSnap.OutdoorAmbient
                    Lighting.ExposureCompensation = lightingSnap.ExposureCompensation
                end)
                lightingSnap = nil
            end
        end

        local function startRainVisuals()
            stopRainVisuals()

            -- Snapshot Lighting asli agar 100% bisa kembali normal
            lightingSnap = {
                ClockTime            = Lighting.ClockTime,
                Brightness           = Lighting.Brightness,
                Ambient              = Lighting.Ambient,
                OutdoorAmbient       = Lighting.OutdoorAmbient,
                ExposureCompensation = Lighting.ExposureCompensation,
            }

            for _, ch in ipairs(Lighting:GetChildren()) do
                if ch:IsA("Atmosphere") or ch:IsA("BloomEffect") or ch:IsA("ColorCorrectionEffect") or ch:IsA("SunRaysEffect") then
                    table.insert(stashedLightingFx, { obj = ch, parent = Lighting })
                    pcall(function() ch.Parent = nil end)
                end
            end

            pcall(function()
                Lighting.ClockTime            = 15.0
                Lighting.Brightness           = 1.05
                Lighting.Ambient              = Color3.fromRGB(78, 88, 104)
                Lighting.OutdoorAmbient       = Color3.fromRGB(98, 108, 124)
                Lighting.ExposureCompensation = -0.30
            end)

            local atmo = Instance.new("Atmosphere")
            atmo.Name    = "KurooGz_RainAtmo"
            atmo.Density = 0.45
            atmo.Offset  = 0.1
            atmo.Color   = Color3.fromRGB(148, 158, 174)
            atmo.Decay   = Color3.fromRGB(96, 108, 124)
            atmo.Glare   = 0
            atmo.Haze    = 2.4
            atmo.Parent  = Lighting
            table.insert(createdLightingFx, atmo)

            local bloom = Instance.new("BloomEffect")
            bloom.Name      = "KurooGz_RainBloom"
            bloom.Intensity = 0.30
            bloom.Size      = 22
            bloom.Threshold = 1.0
            bloom.Parent    = Lighting
            table.insert(createdLightingFx, bloom)

            local cc = Instance.new("ColorCorrectionEffect")
            cc.Name       = "KurooGz_RainCC"
            cc.Brightness = -0.02
            cc.Contrast   = 0.12
            cc.Saturation = -0.28
            cc.TintColor  = Color3.fromRGB(190, 204, 222)
            cc.Parent     = Lighting
            table.insert(createdLightingFx, cc)

            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if terrain then
                local existingClouds = terrain:FindFirstChildOfClass("Clouds")
                if existingClouds then
                    stashedClouds = existingClouds
                    pcall(function() existingClouds.Parent = nil end)
                end
                pcall(function()
                    local clouds = Instance.new("Clouds")
                    clouds.Name    = "KurooGz_StormClouds"
                    clouds.Cover   = 0.95
                    clouds.Density = 0.92
                    clouds.Color   = Color3.fromRGB(115, 124, 138)
                    clouds.Parent  = terrain
                end)
            end

            -- Partikel Hujan 3D Deras mengikuti player/kamera (standar Musim Hujan KurooHUB)
            local part = Instance.new("Part")
            part.Name = "KurooGz_RainEmitter"
            part.Anchored = true
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            part.Transparency = 1
            part.Size = Vector3.new(105, 1, 105)
            part.Parent = workspace
            rainEmitterPart = part

            local emitterCount = isMobile and 2 or 5
            local rainRate = isMobile and 180 or 460
            for idx = 1, emitterCount do
                local em = Instance.new("ParticleEmitter")
                em.Name = "KurooGzRain_" .. tostring(idx)
                em.EmissionDirection = Enum.NormalId.Bottom
                em.Color = ColorSequence.new(Color3.fromRGB(205, 220, 238))
                em.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0, 1),
                    NumberSequenceKeypoint.new(0.08, 0.22),
                    NumberSequenceKeypoint.new(0.88, 0.25),
                    NumberSequenceKeypoint.new(1, 1),
                })
                em.Size = NumberSequence.new(0.56)
                em.Squash = NumberSequence.new(3.6)
                em.Rotation = NumberRange.new(-5, 5)
                em.Speed = NumberRange.new(78, 102)
                em.Acceleration = Vector3.new(0, -48, 0)
                em.Lifetime = NumberRange.new(0.45, 0.62)
                em.Rate = rainRate
                em.SpreadAngle = Vector2.new(3.5, 3.5)
                em.LightInfluence = 0.55
                em.LightEmission = 0.16
                em.Parent = part
            end

            -- Cipratan air hujan di permukaan tanah sekitar pemain
            local sp = Instance.new("Part")
            sp.Name = "KurooGz_RainSplash"
            sp.Anchored = true
            sp.CanCollide = false
            sp.CanTouch = false
            sp.CanQuery = false
            sp.Transparency = 1
            sp.Size = Vector3.new(65, 0.5, 65)
            sp.Parent = workspace
            rainSplashPart = sp

            local spe = Instance.new("ParticleEmitter")
            spe.Name = "KurooGzSplash"
            spe.EmissionDirection = Enum.NormalId.Top
            spe.Color = ColorSequence.new(Color3.fromRGB(200, 218, 235))
            spe.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.35),
                NumberSequenceKeypoint.new(0.7, 0.65),
                NumberSequenceKeypoint.new(1, 1),
            })
            spe.Size = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.14),
                NumberSequenceKeypoint.new(0.5, 0.28),
                NumberSequenceKeypoint.new(1, 0.08),
            })
            spe.Speed = NumberRange.new(3.5, 7.5)
            spe.Acceleration = Vector3.new(0, -24, 0)
            spe.Lifetime = NumberRange.new(0.22, 0.38)
            spe.SpreadAngle = Vector2.new(45, 45)
            spe.Rate = isMobile and 45 or 130
            spe.Parent = sp

            rainFollowConn = RunService.RenderStepped:Connect(function()
                local cam = workspace.CurrentCamera
                local char = LocalPlayer and LocalPlayer.Character
                local root = char and char:FindFirstChild("HumanoidRootPart")
                local center = (root and root.Position) or (cam and cam.CFrame.Position)
                if not center then return end
                if rainEmitterPart and rainEmitterPart.Parent then
                    rainEmitterPart.CFrame = CFrame.new(center.X, center.Y + 46, center.Z)
                end
                if rainSplashPart and rainSplashPart.Parent then
                    rainSplashPart.CFrame = CFrame.new(center.X, center.Y - 2.6, center.Z)
                end
            end)

            -- Suara hujan latar lembut
            task.spawn(function()
                for _, rid in ipairs(RAIN_AMBIENT_IDS) do
                    if not gzEnabled then return end
                    local s = Instance.new("Sound")
                    s.Name = "KurooGz_RainAmbient"
                    s.SoundId = rid
                    s.Looped = true
                    s.Volume = RAIN_AMBIENT_VOL
                    s.Parent = SoundService
                    local okP = pcall(function() s:Play() end)
                    if okP then
                        task.wait(0.8)
                        if not gzEnabled then
                            pcall(function() s:Stop(); s:Destroy() end)
                            return
                        end
                        if s.TimeLength > 0 or s.IsPlaying then
                            rainAmbientSound = s
                            return
                        end
                    end
                    pcall(function() s:Destroy() end)
                end
            end)
        end

        -- ====================================================================
        -- AUDIO CUSTOM: LAGU GODZILLA SUITE II (VOLUME PELAN) & AUMAN TIAP 30 DETIK
        -- ====================================================================
        local function resolveCustomAudio(fileName)
            local getAsset = getcustomasset or getsynasset
            if not getAsset then return nil end

            local localCandidates = {
                "KurooHUB/assets/" .. fileName,
                fileName,
            }
            if isfile then
                for _, path in ipairs(localCandidates) do
                    local okEx, ex = pcall(isfile, path)
                    if okEx and ex then
                        local okA, uri = pcall(getAsset, path)
                        if okA and type(uri) == "string" and #uri > 0 then
                            return uri
                        end
                    end
                end
            end

            if writefile then
                if makefolder then
                    pcall(function()
                        if not (isfolder and isfolder("KurooHUB")) then makefolder("KurooHUB") end
                        if not (isfolder and isfolder("KurooHUB/assets")) then makefolder("KurooHUB/assets") end
                    end)
                end
                local okDl, raw = pcall(function()
                    return game:HttpGet(KUROO_REPO_RAW .. "/assets/" .. fileName)
                end)
                if okDl and type(raw) == "string" and #raw > 8000 and not raw:find("404: Not Found", 1, true) then
                    local savePath = "KurooHUB/assets/" .. fileName
                    if pcall(writefile, savePath, raw) then
                        local okA, uri = pcall(getAsset, savePath)
                        if okA and type(uri) == "string" and #uri > 0 then
                            return uri
                        end
                    end
                end
            end
            return nil
        end

        local function stopRoarCameraShake()
            if roarShakeBound then
                roarShakeBound = false
                pcall(function() RunService:UnbindFromRenderStep("KurooGzRoarShake") end)
            end
        end

        local function triggerRoarCameraShake(durSec)
            stopRoarCameraShake()
            local t0 = os.clock()
            local dur = durSec or 2.8
            roarShakeBound = true
            pcall(function()
                RunService:BindToRenderStep("KurooGzRoarShake", Enum.RenderPriority.Camera.Value + 2, function()
                    local dt = os.clock() - t0
                    if dt >= dur or not gzEnabled then
                        stopRoarCameraShake()
                        return
                    end
                    local cam = workspace.CurrentCamera
                    if not cam then return end
                    local env = (1 - (dt / dur)) ^ 1.5
                    local amp = 0.42 * env
                    local ox = math.sin(dt * 44) * amp
                    local oy = math.cos(dt * 37) * amp * 0.85
                    cam.CFrame = cam.CFrame * CFrame.new(ox, oy, 0)
                end)
            end)
        end

        local gzBgmEnabled  = true
        local gzRoarEnabled = true
        local gzBgmToken    = 0
        local gzRoarToken   = 0

        local function stopGodzillaBgm()
            gzBgmToken = gzBgmToken + 1
            if bgmSound then
                pcall(function() bgmSound:Stop(); bgmSound:Destroy() end)
                bgmSound = nil
            end
            for _, ch in ipairs(SoundService:GetChildren()) do
                if ch:IsA("Sound") and ch.Name == "KurooGz_Soundtrack" then
                    pcall(function() ch:Stop(); ch:Destroy() end)
                end
            end
        end

        local function stopGodzillaRoar()
            gzRoarToken = gzRoarToken + 1
            stopRoarCameraShake()
            if activeRoarSound then
                pcall(function() activeRoarSound:Stop(); activeRoarSound:Destroy() end)
                activeRoarSound = nil
            end
            for _, ch in ipairs(SoundService:GetChildren()) do
                if ch:IsA("Sound") and ch.Name == "KurooGz_Roar" then
                    pcall(function() ch:Stop(); ch:Destroy() end)
                end
            end
        end

        local function stopGodzillaAudio()
            stopGodzillaBgm()
            stopGodzillaRoar()
        end

        local function startGodzillaBgm(myTok)
            stopGodzillaBgm()
            if not gzBgmEnabled or not gzEnabled or gzToken ~= myTok then return end
            local myBgmTok = gzBgmToken

            -- 1. Soundtrack Godzilla Minus One Suite II (Loop lembut dengan volume lebih kecil)
            task.spawn(function()
                local uri = resolveCustomAudio("godzilla_suite.mp3")
                if gzToken ~= myTok or gzBgmToken ~= myBgmTok or not gzEnabled or not gzBgmEnabled or not uri then return end
                local snd = Instance.new("Sound")
                snd.Name = "KurooGz_Soundtrack"
                snd.SoundId = uri
                snd.Looped = true
                snd.Volume = 0
                snd.Parent = SoundService
                bgmSound = snd
                pcall(function() snd:Play() end)
                -- Fade-in halus ke volume lembut (BGM_TARGET_VOLUME)
                for step = 1, 20 do
                    if gzToken ~= myTok or gzBgmToken ~= myBgmTok or not gzEnabled or not gzBgmEnabled or bgmSound ~= snd then return end
                    pcall(function() snd.Volume = BGM_TARGET_VOLUME * (step / 20) end)
                    task.wait(0.08)
                end
            end)
        end

        local function startGodzillaRoarLoop(myTok)
            stopGodzillaRoar()
            if not gzRoarEnabled or not gzEnabled or gzToken ~= myTok then return end
            local myRoarTok = gzRoarToken

            -- 2. Auman Godzilla tiap 30 detik sekali (+ getaran kamera sinematik!)
            task.spawn(function()
                local roarUri = resolveCustomAudio("godzilla_roar.mp3")
                if gzToken ~= myTok or gzRoarToken ~= myRoarTok or not gzEnabled or not gzRoarEnabled or not roarUri then return end

                local function playRoarOnce()
                    if gzToken ~= myTok or gzRoarToken ~= myRoarTok or not gzEnabled or not gzRoarEnabled then return end
                    if activeRoarSound then
                        pcall(function() activeRoarSound:Stop(); activeRoarSound:Destroy() end)
                        activeRoarSound = nil
                    end
                    local rs = Instance.new("Sound")
                    rs.Name = "KurooGz_Roar"
                    rs.SoundId = roarUri
                    rs.Looped = false
                    rs.Volume = ROAR_VOLUME
                    rs.Parent = SoundService
                    activeRoarSound = rs
                    pcall(function() rs:Play() end)
                    triggerRoarCameraShake(3.0)
                end

                -- Auman pembuka 2.5 detik setelah aktif agar langsung terasa
                task.wait(2.5)
                if gzToken ~= myTok or gzRoarToken ~= myRoarTok or not gzEnabled or not gzRoarEnabled then return end
                playRoarOnce()

                while gzToken == myTok and gzRoarToken == myRoarTok and gzEnabled and gzRoarEnabled do
                    local waited = 0
                    while waited < ROAR_INTERVAL_SEC do
                        if gzToken ~= myTok or gzRoarToken ~= myRoarTok or not gzEnabled or not gzRoarEnabled then return end
                        task.wait(0.5)
                        waited = waited + 0.5
                    end
                    if gzToken ~= myTok or gzRoarToken ~= myRoarTok or not gzEnabled or not gzRoarEnabled then return end
                    playRoarOnce()
                end
            end)
        end

        local function startGodzillaAudioLoops(myTok)
            stopGodzillaAudio()
            if gzBgmEnabled then
                startGodzillaBgm(myTok)
            end
            if gzRoarEnabled then
                startGodzillaRoarLoop(myTok)
            end
        end

        -- ====================================================================
        -- 3D VOLUMETRIC SMOKE ENGINE & KOTA HANCUR SPAWNER (100% REPLIKA ASSET ID!)
        -- ====================================================================
        local function attach3DSmokeVFX(part, vfxKind)
            if not part or not part:IsA("BasePart") then return end
            local rateMult = isMobile and 0.55 or 1.0

            if vfxKind == "HouseSmoke" then
                local main = Instance.new("ParticleEmitter")
                main.Name = "KurooVFX_SmokeMain"
                main.Texture = SMOKE_TEX
                main.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(46, 42, 40)),
                    ColorSequenceKeypoint.new(0.35, Color3.fromRGB(78, 76, 80)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(132, 132, 138)),
                })
                main.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 2.2),
                    NumberSequenceKeypoint.new(0.25, 5.6),
                    NumberSequenceKeypoint.new(0.65, 10.5),
                    NumberSequenceKeypoint.new(1.0, 15.2),
                })
                main.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.0),
                    NumberSequenceKeypoint.new(0.14, 0.34),
                    NumberSequenceKeypoint.new(0.58, 0.56),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                main.Lifetime = NumberRange.new(4.2, 6.4)
                main.Rate = math.max(3, math.floor(11 * rateMult))
                main.Speed = NumberRange.new(3.5, 6.0)
                main.SpreadAngle = Vector2.new(26, 26)
                main.Drag = 1.65
                main.Acceleration = Vector3.new(2.8, 2.2, -1.6)
                main.Rotation = NumberRange.new(0, 360)
                main.RotSpeed = NumberRange.new(-32, 32)
                main.LightInfluence = 0.85
                main.LightEmission = 0.04
                main.EmissionDirection = Enum.NormalId.Top
                main.ZOffset = 0.15
                main.Parent = part

                local depth = Instance.new("ParticleEmitter")
                depth.Name = "KurooVFX_SmokeDepth"
                depth.Texture = SMOKE_TEX
                depth.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(28, 26, 26)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(64, 60, 58)),
                })
                depth.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.7),
                    NumberSequenceKeypoint.new(0.35, 4.5),
                    NumberSequenceKeypoint.new(1.0, 8.8),
                })
                depth.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.0),
                    NumberSequenceKeypoint.new(0.18, 0.42),
                    NumberSequenceKeypoint.new(0.7, 0.72),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                depth.Lifetime = NumberRange.new(2.8, 4.4)
                depth.Rate = math.max(2, math.floor(8 * rateMult))
                depth.Speed = NumberRange.new(2.2, 4.0)
                depth.SpreadAngle = Vector2.new(38, 38)
                depth.Drag = 1.9
                depth.Acceleration = Vector3.new(2.4, 1.8, -1.3)
                depth.Rotation = NumberRange.new(0, 360)
                depth.RotSpeed = NumberRange.new(-52, 52)
                depth.LightInfluence = 0.9
                depth.EmissionDirection = Enum.NormalId.Top
                depth.ZOffset = -0.35
                depth.Parent = part

            elseif vfxKind == "FireSmoke" then
                local main = Instance.new("ParticleEmitter")
                main.Name = "KurooVFX_FireSmokeMain"
                main.Texture = SMOKE_TEX
                main.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(82, 44, 24)),
                    ColorSequenceKeypoint.new(0.18, Color3.fromRGB(26, 24, 25)),
                    ColorSequenceKeypoint.new(0.60, Color3.fromRGB(58, 56, 60)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(108, 106, 112)),
                })
                main.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 2.6),
                    NumberSequenceKeypoint.new(0.22, 6.8),
                    NumberSequenceKeypoint.new(0.62, 12.6),
                    NumberSequenceKeypoint.new(1.0, 18.2),
                })
                main.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.0),
                    NumberSequenceKeypoint.new(0.12, 0.24),
                    NumberSequenceKeypoint.new(0.55, 0.48),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                main.Lifetime = NumberRange.new(4.8, 7.2)
                main.Rate = math.max(4, math.floor(14 * rateMult))
                main.Speed = NumberRange.new(4.8, 8.0)
                main.SpreadAngle = Vector2.new(24, 24)
                main.Drag = 1.55
                main.Acceleration = Vector3.new(3.4, 2.8, -1.9)
                main.Rotation = NumberRange.new(0, 360)
                main.RotSpeed = NumberRange.new(-38, 38)
                main.LightInfluence = 0.85
                main.LightEmission = 0.05
                main.EmissionDirection = Enum.NormalId.Top
                main.ZOffset = 0.15
                main.Parent = part

                local fire = Instance.new("ParticleEmitter")
                fire.Name = "KurooVFX_FireCore"
                fire.Texture = FIRE_TEX
                fire.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 226, 124)),
                    ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 114, 22)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(172, 28, 10)),
                })
                fire.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.5),
                    NumberSequenceKeypoint.new(0.32, 2.8),
                    NumberSequenceKeypoint.new(0.75, 1.9),
                    NumberSequenceKeypoint.new(1.0, 0.4),
                })
                fire.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.65),
                    NumberSequenceKeypoint.new(0.2, 0.12),
                    NumberSequenceKeypoint.new(0.75, 0.48),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                fire.Lifetime = NumberRange.new(0.65, 1.35)
                fire.Rate = math.max(5, math.floor(18 * rateMult))
                fire.Speed = NumberRange.new(3.0, 5.8)
                fire.SpreadAngle = Vector2.new(22, 22)
                fire.Drag = 1.25
                fire.Acceleration = Vector3.new(0.8, 3.6, -0.5)
                fire.Rotation = NumberRange.new(0, 360)
                fire.RotSpeed = NumberRange.new(-60, 60)
                fire.LightEmission = 1
                fire.LightInfluence = 0
                fire.EmissionDirection = Enum.NormalId.Top
                fire.ZOffset = 0.45
                fire.Parent = part

                local emb = Instance.new("ParticleEmitter")
                emb.Name = "KurooVFX_Embers"
                emb.Texture = SMOKE_TEX
                emb.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 224, 128)),
                    ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 104, 22)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(185, 36, 12)),
                })
                emb.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.18),
                    NumberSequenceKeypoint.new(0.6, 0.12),
                    NumberSequenceKeypoint.new(1.0, 0.03),
                })
                emb.Squash = NumberSequence.new(1.7)
                emb.Orientation = Enum.ParticleOrientation.VelocityParallel
                emb.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.15),
                    NumberSequenceKeypoint.new(0.75, 0.35),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                emb.Lifetime = NumberRange.new(1.8, 3.6)
                emb.Rate = math.max(4, math.floor(14 * rateMult))
                emb.Speed = NumberRange.new(6.5, 12.5)
                emb.SpreadAngle = Vector2.new(38, 38)
                emb.Drag = 0.85
                emb.Acceleration = Vector3.new(4.2, 4.4, -2.4)
                emb.LightEmission = 1
                emb.LightInfluence = 0
                emb.EmissionDirection = Enum.NormalId.Top
                emb.Parent = part

                if not part:FindFirstChildOfClass("PointLight") then
                    local pl = Instance.new("PointLight")
                    pl.Name = "KurooVFX_FireLight"
                    pl.Color = Color3.fromRGB(255, 126, 40)
                    pl.Brightness = 2.6
                    pl.Range = 30
                    pl.Shadows = false
                    pl.Parent = part
                end

            elseif vfxKind == "TowerSmoke" then
                local main = Instance.new("ParticleEmitter")
                main.Name = "KurooVFX_TowerMain"
                main.Texture = SMOKE_TEX
                main.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(88, 46, 24)),
                    ColorSequenceKeypoint.new(0.14, Color3.fromRGB(24, 23, 25)),
                    ColorSequenceKeypoint.new(0.55, Color3.fromRGB(54, 54, 58)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(98, 100, 106)),
                })
                main.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 5.5),
                    NumberSequenceKeypoint.new(0.20, 13.5),
                    NumberSequenceKeypoint.new(0.55, 24.5),
                    NumberSequenceKeypoint.new(1.0, 36.5),
                })
                main.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.0),
                    NumberSequenceKeypoint.new(0.10, 0.20),
                    NumberSequenceKeypoint.new(0.52, 0.42),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                main.Lifetime = NumberRange.new(6.5, 9.8)
                main.Rate = math.max(5, math.floor(15 * rateMult))
                main.Speed = NumberRange.new(8.0, 14.0)
                main.SpreadAngle = Vector2.new(28, 28)
                main.Drag = 1.45
                main.Acceleration = Vector3.new(6.5, 4.6, -3.5)
                main.Rotation = NumberRange.new(0, 360)
                main.RotSpeed = NumberRange.new(-24, 24)
                main.LightInfluence = 0.85
                main.LightEmission = 0.04
                main.EmissionDirection = Enum.NormalId.Top
                main.ZOffset = 0.2
                main.Parent = part

                local depth = Instance.new("ParticleEmitter")
                depth.Name = "KurooVFX_TowerDepth"
                depth.Texture = SMOKE_TEX
                depth.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(18, 17, 19)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(48, 46, 50)),
                })
                depth.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 4.0),
                    NumberSequenceKeypoint.new(0.35, 10.5),
                    NumberSequenceKeypoint.new(1.0, 20.0),
                })
                depth.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 1.0),
                    NumberSequenceKeypoint.new(0.15, 0.34),
                    NumberSequenceKeypoint.new(0.68, 0.65),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                depth.Lifetime = NumberRange.new(4.2, 6.8)
                depth.Rate = math.max(3, math.floor(10 * rateMult))
                depth.Speed = NumberRange.new(5.0, 9.5)
                depth.SpreadAngle = Vector2.new(42, 42)
                depth.Drag = 1.8
                depth.Acceleration = Vector3.new(5.2, 3.2, -2.8)
                depth.Rotation = NumberRange.new(0, 360)
                depth.RotSpeed = NumberRange.new(-42, 42)
                depth.LightInfluence = 0.9
                depth.EmissionDirection = Enum.NormalId.Top
                depth.ZOffset = -0.5
                depth.Parent = part

                local fire = Instance.new("ParticleEmitter")
                fire.Name = "KurooVFX_TowerFire"
                fire.Texture = FIRE_TEX
                fire.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 218, 114)),
                    ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 98, 18)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(165, 24, 8)),
                })
                fire.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 2.8),
                    NumberSequenceKeypoint.new(0.35, 5.4),
                    NumberSequenceKeypoint.new(1.0, 1.2),
                })
                fire.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.70),
                    NumberSequenceKeypoint.new(0.20, 0.16),
                    NumberSequenceKeypoint.new(0.78, 0.55),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                fire.Lifetime = NumberRange.new(0.9, 1.8)
                fire.Rate = math.max(4, math.floor(14 * rateMult))
                fire.Speed = NumberRange.new(5.0, 9.0)
                fire.SpreadAngle = Vector2.new(26, 26)
                fire.Drag = 1.3
                fire.Acceleration = Vector3.new(1.4, 4.2, -0.8)
                fire.Rotation = NumberRange.new(0, 360)
                fire.RotSpeed = NumberRange.new(-48, 48)
                fire.LightEmission = 1
                fire.LightInfluence = 0
                fire.EmissionDirection = Enum.NormalId.Top
                fire.ZOffset = 0.5
                fire.Parent = part

                local emb = Instance.new("ParticleEmitter")
                emb.Name = "KurooVFX_TowerSparks"
                emb.Texture = SMOKE_TEX
                emb.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 206, 98)),
                    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 86, 18)),
                })
                emb.Size = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.28),
                    NumberSequenceKeypoint.new(0.55, 0.18),
                    NumberSequenceKeypoint.new(1.0, 0.04),
                })
                emb.Squash = NumberSequence.new(1.8)
                emb.Orientation = Enum.ParticleOrientation.VelocityParallel
                emb.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0.0, 0.15),
                    NumberSequenceKeypoint.new(0.75, 0.40),
                    NumberSequenceKeypoint.new(1.0, 1.0),
                })
                emb.Lifetime = NumberRange.new(3.0, 5.5)
                emb.Rate = math.max(4, math.floor(12 * rateMult))
                emb.Speed = NumberRange.new(9.0, 18.0)
                emb.SpreadAngle = Vector2.new(42, 42)
                emb.Drag = 0.7
                emb.Acceleration = Vector3.new(7.0, 5.0, -3.8)
                emb.LightEmission = 1
                emb.LightInfluence = 0
                emb.EmissionDirection = Enum.NormalId.Top
                emb.Parent = part

                if not part:FindFirstChildOfClass("PointLight") then
                    local pl = Instance.new("PointLight")
                    pl.Name = "KurooVFX_TowerLight"
                    pl.Color = Color3.fromRGB(255, 112, 34)
                    pl.Brightness = 3.2
                    pl.Range = 46
                    pl.Shadows = false
                    pl.Parent = part
                end
            end
        end

        local function destroyGodzillaCity()
            if activeCityFolder then
                pcall(function() activeCityFolder:Destroy() end)
                activeCityFolder = nil
            end
            local old = workspace:FindFirstChild("KurooGodzillaHutan_City")
            if old then pcall(function() old:Destroy() end) end
        end

        local function fetchGodzillaCityData()
            if cachedCityData then return cachedCityData end
            -- 1. Utamakan ambil dari GitHub data/godzilla_hutan.json agar selalu terbaru
            local okHttp, raw = pcall(function()
                return game:HttpGet(KUROO_DATA_BASE .. "/godzilla_hutan.json")
            end)
            if okHttp and type(raw) == "string" and #raw > 100 and not raw:find("404: Not Found", 1, true) then
                local okDec, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
                if okDec and type(decoded) == "table" and type(decoded.P) == "table" then
                    cachedCityData = decoded
                    return decoded
                end
            end
            -- 2. Fallback lokal dari workspace executor jika offline
            if isfile and readfile then
                local localPath = "KurooHUB/data/godzilla_hutan.json"
                local okEx, ex = pcall(isfile, localPath)
                if okEx and ex then
                    local okR, lraw = pcall(readfile, localPath)
                    if okR and type(lraw) == "string" then
                        local okDec, decoded = pcall(function() return HttpService:JSONDecode(lraw) end)
                        if okDec and type(decoded) == "table" and type(decoded.P) == "table" then
                            cachedCityData = decoded
                            return decoded
                        end
                    end
                end
            end
            return nil
        end

        -- Muat Asset ID Roblox sebagai 100% REPLIKA ASLI (semua mesh, union, tekstur, decal & efek tetap utuh!)
        local function spawnExactImportedAsset(parentFolder, assetId, name, cf, scaleVal)
            if not game.GetObjects then return false end
            local idKey = tostring(assetId)
            local proto = importedAssetCache[idKey]
            local wrap

            if proto then
                wrap = proto:Clone()
            else
                local ok, objs = pcall(function()
                    return game:GetObjects("rbxassetid://" .. idKey)
                end)
                if not ok or type(objs) ~= "table" or #objs == 0 then
                    return false
                end

                wrap = Instance.new("Model")
                wrap.Name = name or ("Asset_" .. idKey)

                -- HANYA hapus BaseScript demi keamanan client & kunci Anchored;
                -- JANGAN sentuh MeshPart, UnionOperation, SurfaceAppearance, Decal, Texture,
                -- ParticleEmitter, Fire, Smoke, Sparkles, Beam, Trail, Light, Highlight, Sound, dll!
                for _, obj in ipairs(objs) do
                    for _, d in ipairs(obj:GetDescendants()) do
                        if d:IsA("BaseScript") then pcall(function() d:Destroy() end) end
                    end
                    if obj:IsA("BaseScript") then
                        pcall(function() obj:Destroy() end)
                    else
                        obj.Parent = wrap
                    end
                end

                local firstPart = nil
                for _, p in ipairs(wrap:GetDescendants()) do
                    if p:IsA("BasePart") then
                        p.Anchored = true
                        if not firstPart then firstPart = p end
                    end
                end
                if not firstPart then
                    wrap:Destroy()
                    return false
                end
                wrap.PrimaryPart = firstPart
                importedAssetCache[idKey] = wrap:Clone()
            end

            wrap.Name = name or ("Asset_" .. idKey)
            wrap.Parent = parentFolder
            if scaleVal and math.abs(scaleVal - 1) > 0.0005 then
                pcall(function() wrap:ScaleTo(scaleVal) end)
            end
            wrap:PivotTo(cf)
            return true
        end

        local function spawnGodzillaCity(myTok)
            destroyGodzillaCity()
            local data = fetchGodzillaCityData()
            if not data or gzToken ~= myTok or not gzEnabled then
                return 0, 0
            end

            local folder = Instance.new("Folder")
            folder.Name = "KurooGodzillaHutan_City"
            folder.Parent = workspace
            activeCityFolder = folder

            local CL  = data.CL or {}
            local M   = data.M or {}
            local C   = data.C or {}
            local SH  = data.SH or {}
            local VFX = data.VFX or {}
            local TX  = data.TX or {}

            local matCache, colCache, shCache = {}, {}, {}
            for i, mn in ipairs(M) do matCache[i] = Enum.Material[mn] or Enum.Material.Concrete end
            for i, c in ipairs(C) do colCache[i] = Color3.fromRGB(c[1], c[2], c[3]) end
            for i, sn in ipairs(SH) do shCache[i] = Enum.PartType[sn] end

            local SAFE_CLS = { Part = "Part", WedgePart = "WedgePart", CornerWedgePart = "CornerWedgePart", TrussPart = "TrussPart", Seat = "Seat" }
            local partsArr = data.P or {}
            local spawnedParts = 0

            for i, row in ipairs(partsArr) do
                if gzToken ~= myTok or not gzEnabled or not folder.Parent then
                    destroyGodzillaCity()
                    return 0, 0
                end

                local cls = SAFE_CLS[CL[row[1]]] or "Part"
                local p = Instance.new(cls)
                p.Anchored = true
                p.TopSurface = Enum.SurfaceType.Smooth
                p.BottomSurface = Enum.SurfaceType.Smooth
                p.Size = Vector3.new(row[8], row[9], row[10])
                p.Color = colCache[row[11]] or Color3.fromRGB(120, 120, 120)
                p.Material = matCache[row[12]] or Enum.Material.Concrete
                p.CFrame = CFrame.new(row[2], row[3], row[4]) * CFrame.Angles(math.rad(row[5]), math.rad(row[6]), math.rad(row[7]))

                local ex = row[13]
                if ex then
                    if ex.t then p.Transparency = ex.t end
                    if ex.c == 0 then p.CanCollide = false end
                    if ex.s and p:IsA("Part") and shCache[ex.s] then p.Shape = shCache[ex.s] end
                    if ex.m == 1 then Instance.new("CylinderMesh", p) end
                    if ex.sm then
                        local sm = Instance.new("SpecialMesh", p)
                        pcall(function() sm.MeshType = Enum.MeshType[ex.sm[1]] end)
                        if ex.sm[2] and #ex.sm[2] > 0 then pcall(function() sm.MeshId = ex.sm[2] end) end
                        if ex.sm[3] and #ex.sm[3] > 0 then pcall(function() sm.TextureId = ex.sm[3] end) end
                        sm.Scale = Vector3.new(ex.sm[4] or 1, ex.sm[5] or 1, ex.sm[6] or 1)
                    end
                    if ex.v and VFX[ex.v] then
                        if p.Transparency >= 0.99 then
                            pcall(function() p.CanQuery = false; p.CanTouch = false end)
                        end
                        attach3DSmokeVFX(p, VFX[ex.v])
                    end
                    if ex.l and not p:FindFirstChildOfClass("PointLight") then
                        local pl = Instance.new("PointLight")
                        pl.Brightness = ex.l[1]
                        pl.Range = ex.l[2]
                        pl.Color = Color3.fromRGB(ex.l[3], ex.l[4], ex.l[5])
                        pl.Shadows = false
                        pl.Parent = p
                    end
                    if ex.x and TX[ex.x] then
                        local sg = Instance.new("SurfaceGui")
                        sg.Name = "KurooSignGui"
                        sg.Face = Enum.NormalId.Front
                        sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
                        sg.PixelsPerStud = 36
                        sg.Parent = p
                        local lbl = Instance.new("TextLabel")
                        lbl.Size = UDim2.fromScale(1, 1)
                        lbl.BackgroundTransparency = 1
                        lbl.Font = Enum.Font.GothamBlack
                        lbl.TextScaled = true
                        lbl.TextColor3 = Color3.fromRGB(255, 220, 88)
                        lbl.TextStrokeTransparency = 0.25
                        lbl.Text = TX[ex.x]
                        lbl.Parent = sg
                    end
                end

                p.Parent = folder
                spawnedParts = spawnedParts + 1
                if i % 160 == 0 then task.wait() end
            end

            -- Spawn semua Imported Roblox Assets (100% Replika Asli lengkap seluruh mesh & efek!)
            local spawnedAssets = 0
            for _, a in ipairs(data.A or {}) do
                if gzToken ~= myTok or not gzEnabled or not folder.Parent then
                    destroyGodzillaCity()
                    return 0, 0
                end
                local cf = CFrame.new(a[3], a[4], a[5]) * CFrame.Angles(math.rad(a[6]), math.rad(a[7]), math.rad(a[8]))
                if spawnExactImportedAsset(folder, a[1], a[2], cf, tonumber(a[9]) or 1) then
                    spawnedAssets = spawnedAssets + 1
                end
                task.wait()
            end

            return spawnedParts, spawnedAssets
        end

        local function destroyGodzillaModel()
            if activeModel then
                pcall(function() activeModel:Destroy() end)
                activeModel = nil
            end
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
        end

        local function enableGodzillaMode()
            gzToken = gzToken + 1
            local myTok = gzToken

            task.spawn(function()
                notify("GODZILLA (Hutan)", "Mengaktifkan Musim Hujan, Kota Hancur & Godzilla...", 3)
                setBarrenTerrain(true)
                startRainVisuals()
                local cleared = clearHutanMapProps()
                if gzToken ~= myTok or not gzEnabled then return end

                -- Mulai Soundtrack Godzilla Suite II (pelan) & siklus Auman tiap 30 detik
                startGodzillaAudioLoops(myTok)

                -- Spawn Godzilla Minus One raksasa di posisi default final
                destroyGodzillaModel()
                local mdl, err = loadGodzillaTemplate()
                if gzToken ~= myTok or not gzEnabled then
                    if mdl then pcall(function() mdl:Destroy() end) end
                    return
                end
                if mdl then
                    mdl.Name = "KurooGodzillaHutan_Colossal"
                    mdl.Parent = workspace
                    scaleGodzillaModel(mdl, DEFAULT_SCALE)
                    local defaultCF = CFrame.new(DEFAULT_POS)
                        * CFrame.Angles(0, math.rad(DEFAULT_YAW), 0)
                        * CFrame.Angles(math.rad(DEFAULT_PITCH), 0, 0)
                    mdl:PivotTo(defaultCF)
                    activeModel = mdl
                else
                    notify("GODZILLA (Hutan)", tostring(err or "Gagal load model Godzilla!"), 4)
                end

                -- Spawn Kota Hancur + 73 Asap 3D + 4 Asset ID 100% Replika
                local cityParts, cityAssets = spawnGodzillaCity(myTok)
                if gzToken ~= myTok or not gzEnabled then return end

                notify("GODZILLA (Hutan)", string.format("Aktif! Kota Hancur (%d part + %d asset 100%% replika), Hujan, & Godzilla siap (%d dibersihkan).", cityParts, cityAssets, cleared), 4)
            end)
        end

        local function disableGodzillaMode(instant)
            gzEnabled = false
            gzToken = gzToken + 1
            stopGodzillaAudio()
            stopRainVisuals()
            destroyGodzillaCity()
            destroyGodzillaModel()
            setBarrenTerrain(false)
            restoreHutanMapProps(instant == true)
        end

        -- ========== UI: TAB GODZILLA (Hutan) — WARNA KUNING EMAS ==========
        local tabGodzilla = window:AddTab({ Name = "GODZILLA (Hutan)", Icon = "flame" })

        local function styleYellowGodzillaTab()
            pcall(function()
                local rawTab = tabGodzilla and tabGodzilla._raw
                local uiElems = rawTab and rawTab.UIElements
                local btn = uiElems and (uiElems.Main or uiElems.Button or uiElems.TabButton or uiElems.Frame)

                if not (btn and btn:IsA("GuiObject")) then
                    local okH, hGui = pcall(function() return gethui and gethui() end)
                    local rootGui = (okH and hGui) or CoreGui
                    if rootGui then
                        for _, d in ipairs(rootGui:GetDescendants()) do
                            if d:IsA("TextLabel") and d.Text == "GODZILLA (Hutan)" then
                                local p = d.Parent
                                if p and p:IsA("GuiObject") then btn = p; break end
                            end
                        end
                    end
                end

                if btn and btn:IsA("GuiObject") then
                    btn.BackgroundColor3 = Color3.fromRGB(202, 152, 18)
                    btn.BackgroundTransparency = 0.34

                    local stroke = btn:FindFirstChildOfClass("UIStroke")
                    if not stroke then
                        stroke = Instance.new("UIStroke")
                        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                        stroke.Parent = btn
                    end
                    stroke.Color = Color3.fromRGB(255, 224, 72)
                    stroke.Thickness = 1.5
                    stroke.Transparency = 0.15

                    local oldGrad = btn:FindFirstChild("KurooGodzillaTabGrad")
                    if oldGrad then oldGrad:Destroy() end
                    local grad = Instance.new("UIGradient")
                    grad.Name = "KurooGodzillaTabGrad"
                    grad.Color = ColorSequence.new({
                        ColorSequenceKeypoint.new(0, Color3.fromRGB(250, 204, 21)),
                        ColorSequenceKeypoint.new(1, Color3.fromRGB(161, 98, 7)),
                    })
                    grad.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.24),
                        NumberSequenceKeypoint.new(1, 0.42),
                    })
                    grad.Rotation = 20
                    grad.Parent = btn

                    for _, d in ipairs(btn:GetDescendants()) do
                        if d:IsA("TextLabel") then
                            d.TextColor3 = Color3.fromRGB(255, 248, 204)
                        elseif d:IsA("ImageLabel") then
                            d.ImageColor3 = Color3.fromRGB(255, 224, 72)
                        end
                    end
                end
            end)
        end
        task.defer(styleYellowGodzillaTab)
        task.delay(0.35, styleYellowGodzillaTab)

        local secGz = tabGodzilla:AddSection({ Name = "GODZILLA (Hutan)" })

        secGz:AddToggle({
            Name = "Aktifkan Godzilla (Hutan)",
            Default = false,
            Callback = function(state)
                gzEnabled = state
                if state then
                    enableGodzillaMode()
                else
                    disableGodzillaMode(false)
                    notify("GODZILLA (Hutan)", "Godzilla dimatikan & map Hutan dikembalikan normal.", 2.5)
                end
            end,
        })

        secGz:AddToggle({
            Name = "BGM Godzilla",
            Default = true,
            Callback = function(state)
                gzBgmEnabled = state
                if state then
                    if gzEnabled then
                        startGodzillaBgm(gzToken)
                    end
                else
                    stopGodzillaBgm()
                end
            end,
        })

        secGz:AddToggle({
            Name = "Suara Godzilla",
            Default = true,
            Callback = function(state)
                gzRoarEnabled = state
                if state then
                    if gzEnabled then
                        startGodzillaRoarLoop(gzToken)
                    end
                else
                    stopGodzillaRoar()
                end
            end,
        })

        window:OnUnload(function()
            disableGodzillaMode(true)
            if cachedTemplate then
                pcall(function() cachedTemplate:Destroy() end)
                cachedTemplate = nil
            end
            for k, proto in pairs(importedAssetCache) do
                pcall(function() proto:Destroy() end)
                importedAssetCache[k] = nil
            end
        end)
    end

    -- ========================================================================
    -- TAB: DECAL SIGN (FE — TERLIHAT SEMUA PLAYER DI MAP HUTAN!)
    -- 4 Kontrol Ringkas: Kunci Decal, Template Decal, ID Decal Custom, Reset Decal
    -- ========================================================================
    do
        local lockEnabled      = true
        local lockedUrl        = nil
        local boundTool        = nil
        local boundConns       = {}
        local watchConns       = {}
        local lastReapplyAt    = 0
        local isApplyingLocal  = false
        local resolveCache     = {}

        local function clearBoundConns()
            for _, c in ipairs(boundConns) do
                pcall(function() c:Disconnect() end)
            end
            table.clear(boundConns)
            boundTool = nil
        end

        local function setDefaultSignScripts(tool, enabled)
            if not tool then return end
            for _, sName in ipairs({ "InOrder", "InOrderUpdated" }) do
                local ls = tool:FindFirstChild(sName)
                if ls and ls:IsA("LocalScript") then
                    pcall(function() ls.Disabled = not enabled end)
                end
            end
        end

        local function findDecalSignTool()
            local char = LocalPlayer and LocalPlayer.Character
            if char then
                for _, ch in ipairs(char:GetChildren()) do
                    if ch:IsA("Tool") and (ch.Name == "DecalSign" or ch:FindFirstChild("UpdateSignImage")) then
                        return ch, "Tangan"
                    end
                end
            end
            local bp = LocalPlayer and LocalPlayer:FindFirstChild("Backpack")
            if bp then
                for _, ch in ipairs(bp:GetChildren()) do
                    if ch:IsA("Tool") and (ch.Name == "DecalSign" or ch:FindFirstChild("UpdateSignImage")) then
                        return ch, "Backpack"
                    end
                end
            end
            return nil, nil
        end

        local function getSignElements(tool)
            if not tool then return nil, nil end
            local remote = tool:FindFirstChild("UpdateSignImage")
            local part = tool:FindFirstChild("SignDecalPart")
            local sg = part and part:FindFirstChildOfClass("SurfaceGui")
            local img = sg and (sg:FindFirstChild("ProfilePic") or sg:FindFirstChildWhichIsA("ImageLabel", true))
            return remote, img
        end

        -- Auto-resolve Decal ID -> Texture HD asli (via game:GetObjects) dengan fallback rbxthumb anti-blank
        local function resolveDecalUrl(rawInput)
            local s = tostring(rawInput or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if s == "" then
                return nil, "Masukkan ID Decal terlebih dahulu!"
            end
            if s:sub(1, 11) == "rbxthumb://" or s:sub(1, 7) == "http://" or s:sub(1, 8) == "https://" then
                return s
            end

            local id = s:match("%d+")
            if not id then
                return nil, "ID tidak valid! Masukkan angka Decal / Asset ID Roblox."
            end

            if resolveCache[id] then
                return resolveCache[id]
            end

            if game.GetObjects then
                local ok, objs = pcall(function()
                    return game:GetObjects("rbxassetid://" .. id)
                end)
                if ok and type(objs) == "table" and #objs > 0 then
                    local foundTex = nil
                    for _, obj in ipairs(objs) do
                        if obj:IsA("Decal") or obj:IsA("Texture") then
                            if type(obj.Texture) == "string" and #obj.Texture > 0 then
                                foundTex = obj.Texture
                            end
                        elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
                            if type(obj.Image) == "string" and #obj.Image > 0 then
                                foundTex = obj.Image
                            end
                        else
                            local dec = obj:FindFirstChildWhichIsA("Decal", true) or obj:FindFirstChildWhichIsA("Texture", true)
                            if dec and type(dec.Texture) == "string" and #dec.Texture > 0 then
                                foundTex = dec.Texture
                            end
                        end
                        pcall(function() obj:Destroy() end)
                        if foundTex then break end
                    end
                    if foundTex then
                        resolveCache[id] = foundTex
                        return foundTex
                    end
                end
            end

            local thumbUrl = "rbxthumb://type=Asset&id=" .. id .. "&w=420&h=420"
            resolveCache[id] = thumbUrl
            return thumbUrl
        end

        local function fireSignImageFE(tool, url)
            if not tool or not url then return false end
            local remote, img = getSignElements(tool)
            if not remote or not remote:IsA("RemoteEvent") then
                return false
            end
            isApplyingLocal = true
            pcall(function()
                if img then img.Image = url end
                remote:FireServer(1, url)
            end)
            isApplyingLocal = false
            return true
        end

        local function bindSignLock(tool)
            if not tool or boundTool == tool then return end
            clearBoundConns()
            boundTool = tool

            if lockEnabled and lockedUrl then
                setDefaultSignScripts(tool, false)
            end

            local _, img = getSignElements(tool)
            table.insert(boundConns, tool.Equipped:Connect(function()
                if lockEnabled and lockedUrl then
                    setDefaultSignScripts(tool, false)
                    task.delay(0.12, function()
                        if lockEnabled and lockedUrl and tool.Parent then
                            fireSignImageFE(tool, lockedUrl)
                        end
                    end)
                end
            end))

            if img then
                table.insert(boundConns, img:GetPropertyChangedSignal("Image"):Connect(function()
                    if isApplyingLocal or not lockEnabled or not lockedUrl then return end
                    if img.Image ~= lockedUrl and (os.clock() - lastReapplyAt) > 0.35 then
                        lastReapplyAt = os.clock()
                        task.defer(function()
                            if lockEnabled and lockedUrl and tool.Parent then
                                fireSignImageFE(tool, lockedUrl)
                            end
                        end)
                    end
                end))
            end
        end

        local function applyDecalUrl(url, label)
            local tool, loc = findDecalSignTool()
            if not tool then
                notify("Decal Sign", "Item DecalSign tidak ditemukan di Tangan/Backpack!", 3)
                return false
            end

            lockedUrl = url
            if lockEnabled then
                setDefaultSignScripts(tool, false)
            end
            bindSignLock(tool)

            if loc == "Backpack" then
                local char = LocalPlayer and LocalPlayer.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if hum then
                    pcall(function() hum:EquipTool(tool) end)
                    task.wait(0.12)
                end
            end

            local ok = fireSignImageFE(tool, url)
            if ok then
                task.delay(0.25, function()
                    if lockedUrl == url and tool.Parent then
                        fireSignImageFE(tool, url)
                    end
                end)
                notify("Decal Sign", "Terpasang (FE): " .. tostring(label or "Custom"), 2.5)
                return true
            else
                notify("Decal Sign", "Remote UpdateSignImage tidak ditemukan!", 3)
                return false
            end
        end

        local function watchContainerForSign(container)
            if not container then return end
            table.insert(watchConns, container.ChildAdded:Connect(function(ch)
                if ch:IsA("Tool") and (ch.Name == "DecalSign" or ch:FindFirstChild("UpdateSignImage")) then
                    task.defer(function()
                        bindSignLock(ch)
                        if lockEnabled and lockedUrl then
                            task.delay(0.2, function()
                                if lockEnabled and lockedUrl and ch.Parent then
                                    fireSignImageFE(ch, lockedUrl)
                                end
                            end)
                        end
                    end)
                end
            end))
        end

        if LocalPlayer then
            if LocalPlayer.Character then watchContainerForSign(LocalPlayer.Character) end
            local bp = LocalPlayer:FindFirstChild("Backpack")
            if bp then watchContainerForSign(bp) end
            table.insert(watchConns, LocalPlayer.CharacterAdded:Connect(function(char)
                task.wait(0.5)
                watchContainerForSign(char)
                local newBp = LocalPlayer:FindFirstChild("Backpack")
                if newBp then watchContainerForSign(newBp) end
                local t = findDecalSignTool()
                if t then
                    bindSignLock(t)
                    if lockEnabled and lockedUrl then
                        fireSignImageFE(t, lockedUrl)
                    end
                end
            end))
        end

        -- Kumpulan Template Decal Custom (11 Preset)
        local templateOptions = {}
        local templateMap = {}
        local function addTpl(name, value)
            if not templateMap[name] then
                templateMap[name] = value
                table.insert(templateOptions, name)
            end
        end

        addTpl("Shocked Guy meme",                           "11818627075")
        addTpl("sus dog meme",                               "11648237431")
        addTpl("Eyebrow Raise Meme",                         "11648246819")
        addTpl("Ghost Staring Meme",                         "11648258601")
        addTpl("wowo",                                       "102610239355572")
        addTpl("Nekopoi",                                    "99604762291605")
        addTpl("AFK",                                        "4603940978")
        addTpl("Breaking Bad Walter White halal/haram meme", "10209912674")
        addTpl("Fredbear's family diner",                    "426813275")
        addTpl("monday cat",                                 "13979677695")
        addTpl("Klee🍓",                                     "6240764036")
        addTpl("Monster Energy",                             "6044930381")
        addTpl("Fudz",                                       "732391130")
        addTpl("Fight Loop",                                 "5608368298")
        addTpl("Cihuy",                                      "18297459835")
        addTpl("Memeg",                                      "118095776839177")
        addTpl("Soviet",                                     "118994358057394")
        addTpl("Red Velvet",                                 "316064067")
        addTpl("New jeans!",                                 "11239908282")
        addTpl("illit!",                                     "77733172227986")

        -- ========== UI: TAB DECAL SIGN (4 KONTROL RINGKAS) ==========
        local tabDecal = window:AddTab({ Name = "Decal Sign", Icon = "image" })
        local secDecal = tabDecal:AddSection({ Name = "Decal Sign" })

        local uiReady = false

        -- 1. Kunci Decal
        secDecal:AddToggle({
            Name = "Kunci Decal",
            Default = true,
            Callback = function(state)
                lockEnabled = state
                local tool = findDecalSignTool()
                if tool then
                    setDefaultSignScripts(tool, not (lockEnabled and lockedUrl ~= nil))
                    if lockEnabled and lockedUrl then
                        bindSignLock(tool)
                        fireSignImageFE(tool, lockedUrl)
                    end
                end
            end,
        })

        -- 2. Dropdown Template Decal
        secDecal:AddDropdown({
            Name = "Template Decal",
            Options = templateOptions,
            AllowNone = true,
            Callback = function(selected)
                if not uiReady or not selected or selected == "" then return end
                local rawVal = templateMap[tostring(selected)]
                if not rawVal then return end
                task.spawn(function()
                    local url, err = resolveDecalUrl(rawVal)
                    if not url then
                        notify("Decal Sign", tostring(err or "Template gagal dimuat!"), 3)
                        return
                    end
                    applyDecalUrl(url, tostring(selected))
                end)
            end,
        })

        -- 3. Input ID Decal Custom (Enter / klik luar langsung terpasang FE!)
        secDecal:AddInput({
            Name = "ID Decal Custom",
            Placeholder = "Contoh: 4603940978",
            Default = "",
            Callback = function(txt)
                if not uiReady then return end
                local cleaned = tostring(txt or ""):gsub("^%s+", ""):gsub("%s+$", "")
                if cleaned == "" then return end
                task.spawn(function()
                    local url, err = resolveDecalUrl(cleaned)
                    if not url then
                        notify("Decal Sign", tostring(err or "ID tidak valid!"), 3)
                        return
                    end
                    applyDecalUrl(url, "ID " .. (cleaned:match("%d+") or cleaned))
                end)
            end,
        })

        -- 4. Reset Decal
        secDecal:AddButton({
            Name = "Reset Decal",
            Callback = function()
                lockedUrl = nil
                local tool = findDecalSignTool()
                if tool then
                    setDefaultSignScripts(tool, true)
                end
                clearBoundConns()
                notify("Decal Sign", "Decal direset ke default game.", 2.5)
            end,
        })

        task.defer(function()
            uiReady = true
            local t = findDecalSignTool()
            if t then bindSignLock(t) end
        end)

        window:OnUnload(function()
            local t = findDecalSignTool()
            if t then setDefaultSignScripts(t, true) end
            clearBoundConns()
            for _, c in ipairs(watchConns) do
                pcall(function() c:Disconnect() end)
            end
            table.clear(watchConns)
            lockedUrl = nil
        end)
    end
end
