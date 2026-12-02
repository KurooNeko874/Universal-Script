return function(ctx)
    local HUTAN_PLACE_ID = 17577256698
    if game.PlaceId ~= HUTAN_PLACE_ID then
        return
    end

    local ReplicatedStorage   = game:GetService("ReplicatedStorage")
    local GuiService          = game:GetService("GuiService")
    local VirtualInputManager = game:GetService("VirtualInputManager")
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

    -- Temukan elemen ToolShop & BuyButton untuk item tertentu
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
                        if rawBuy and rawBuy:IsA("GuiButton") then
                            buyBtn = rawBuy
                        elseif rawBuy then
                            buyBtn = rawBuy:FindFirstChildWhichIsA("GuiButton", true)
                        end
                        if not buyBtn then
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

    -- Pastikan ShopFrame terbuka, item ter-scroll ke tengah, & tidak tertutup window UI lain
    local function focusShopItemOnScreen(nodes)
        if not nodes or not nodes.shopFrame or not nodes.buyBtn then return end
        local sf = nodes.shopFrame
        local lf = nodes.listFrame
        local tf = nodes.toolFrame
        local btn = nodes.buyBtn

        pcall(function()
            nodes.toolShop.Enabled = true
            nodes.toolShop.DisplayOrder = 2147483640
            sf.Visible = true
            -- Geser ShopFrame sementara ke area kanan-atas yang bersih agar tidak tertutup window KurooUI / PlayerList
            sf.AnchorPoint = Vector2.new(0.5, 0.5)
            sf.Position = UDim2.fromScale(0.62, 0.44)
        end)

        if lf and lf:IsA("ScrollingFrame") and tf then
            pcall(function()
                local relY = (tf.AbsolutePosition.Y - lf.AbsolutePosition.Y) + lf.CanvasPosition.Y
                local targetY = math.max(0, relY - (lf.AbsoluteSize.Y * 0.35))
                lf.CanvasPosition = Vector2.new(lf.CanvasPosition.X, targetY)
            end)
        end

        pcall(function()
            btn.Visible = true
            btn.Active = true
            btn.Selectable = true
        end)
    end

    local function triggerBuyByMode(mode, itemEntry, nodes)
        local btn = nodes and nodes.buyBtn
        local remote = nodes and nodes.remote

        if mode == "replicatesignal" then
            if typeof(replicatesignal) ~= "function" or not btn then return false end
            local ok = pcall(replicatesignal, btn.MouseButton1Click)
            return ok

        elseif mode == "vim_mouse" then
            if not VirtualInputManager or not btn then return false end
            local insetY = 0
            pcall(function()
                if nodes.toolShop and not nodes.toolShop.IgnoreGuiInset then
                    local inset = GuiService:GetGuiInset()
                    insetY = inset.Y
                end
            end)
            local absPos = btn.AbsolutePosition
            local absSize = btn.AbsoluteSize
            if absSize.X <= 1 or absSize.Y <= 1 then return false end
            local cx = math.floor(absPos.X + (absSize.X * 0.5) + 0.5)
            local cy = math.floor(absPos.Y + (absSize.Y * 0.5) + insetY + 0.5)
            pcall(function()
                VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
            end)
            task.wait(0.016)
            pcall(function()
                VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
            end)
            return true

        elseif mode == "vim_return" then
            if not VirtualInputManager or not btn then return false end
            pcall(function()
                GuiService.SelectedObject = btn
            end)
            task.wait(0.015)
            pcall(function()
                VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
            end)
            task.wait(0.015)
            pcall(function()
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
                GuiService.SelectedObject = nil
            end)
            return true

        elseif mode == "firesignal" then
            if not btn then return false end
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

        elseif mode == "remote_price_first" then
            if not remote then return false end
            pcall(function() remote:FireServer(itemEntry.price, itemEntry.name) end)
            return true

        elseif mode == "remote_inst_price" then
            if not remote then return false end
            pcall(function() remote:FireServer(itemEntry.tool, itemEntry.price) end)
            return true
        end

        return false
    end

    local function calibrateAndBuyFirst(itemEntry, nodes)
        focusShopItemOnScreen(nodes)
        task.wait(0.06)

        if cachedBuyMode then
            local before = getCurrentCoins()
            if triggerBuyByMode(cachedBuyMode, itemEntry, nodes) then
                local t0 = os.clock()
                while (os.clock() - t0) < 0.35 do
                    if getCurrentCoins() < before then
                        return true
                    end
                    task.wait(0.03)
                end
            end
            cachedBuyMode = nil
        end

        -- ToolShop.Script adalah Server Script di dalam PlayerGui yang mendengarkan BuyButton.MouseButton1Click di sisi Server!
        -- Karena itu replicatesignal / VirtualInputManager click adalah jalur utama yang menembus Server Script.
        local candidates = {
            "replicatesignal",
            "vim_mouse",
            "vim_return",
            "firesignal",
            "remote_price_first",
            "remote_inst_price",
        }

        for _, mode in ipairs(candidates) do
            focusShopItemOnScreen(nodes)
            task.wait(0.04)
            local before = getCurrentCoins()
            if triggerBuyByMode(mode, itemEntry, nodes) then
                local t0 = os.clock()
                while (os.clock() - t0) < 0.45 do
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
        Desc = "Minimal 100 • Kelipatan 100 (contoh: 100, 1000, 10000)",
        Placeholder = "Masukkan jumlah koin (contoh: 1000)...",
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
        return string.format(
            "Saldo Koin Saat Ini: %s Koin\nMengurangi koin dengan membeli item sekali pakai dari Shop lalu otomatis menghapusnya dari Inventory agar tidak menumpuk & bebas lag.",
            formatNumber(getCurrentCoins())
        )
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

    local reduceInput = secReduce:AddInput({
        Name = "Masukkan Jumlah yang Ingin Dikurangi",
        Desc = "Bisa angka bebas mulai 14 ke atas, atau 5 / 7 / 10 / 100 / 1000",
        Placeholder = "Contoh: 100 atau 1000...",
        Default = "100",
        Callback = function() end,
    })

    secReduce:AddButton({
        Name = "Kurangi Koin",
        Desc = "Jangan geser mouse saat berjalan • Klik lagi jika ingin batal",
        Callback = function()
            if isReducingNow then
                cancelReduce = true
                notify("Pengurang Koin", "Membatalkan proses pengurangan koin...", 2)
                return
            end

            task.spawn(function()
                task.wait(0.05)

                local rawText = reduceInput and reduceInput:Get() or ""
                local targetReduce = parseCoinInput(rawText)
                if not targetReduce or targetReduce <= 0 then
                    notify("Pengurang Koin", "Masukkan jumlah koin yang valid!", 3)
                    return
                end

                local startCoins = getCurrentCoins()
                if targetReduce > startCoins then
                    notify("Pengurang Koin", string.format("Saldo koin tidak cukup! (Saldo kamu: %s Koin)", formatNumber(startCoins)), 3)
                    return
                end

                local catalog = getShopCatalog()
                if #catalog == 0 then
                    notify("Pengurang Koin", "Daftar item Shop (ReplicatedStorage.Tools) tidak ditemukan!", 3)
                    return
                end

                local initialPlan, totalItems = buildPurchasePlan(targetReduce, catalog)
                if not initialPlan then
                    notify("Pengurang Koin", "Nominal " .. tostring(targetReduce) .. " tidak pas dengan harga item Shop (gunakan >= 14, atau 5 / 7 / 10 / 11 / 12).", 3.5)
                    return
                end

                -- Simpan posisi & status awal ShopFrame agar dikembalikan rapi setelah selesai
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

                local desiredEndCoins = startCoins - targetReduce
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

                notify("Pengurang Koin", string.format("Memproses -%s Koin (%dx item, auto-hapus)...", formatNumber(targetReduce), totalItems), 2.5)

                local calibratedOk = false
                -- Maksimal 3 pass (pass utama + koreksi jika ada klik cepat yang terlewat karena ping)
                for pass = 1, 3 do
                    if cancelReduce then break end
                    local neededNow = getCurrentCoins() - desiredEndCoins
                    if neededNow <= 0 then break end

                    local passPlan = (pass == 1) and initialPlan or buildPurchasePlan(neededNow, catalog)
                    if not passPlan then break end

                    for _, step in ipairs(passPlan) do
                        if cancelReduce then break end
                        local nodes = getToolShopNodes(step.item.name)
                        if not nodes or not nodes.buyBtn then
                            calibratedOk = false
                            break
                        end

                        focusShopItemOnScreen(nodes)
                        task.wait(0.05)

                        for i = 1, step.count do
                            if cancelReduce then break end
                            if getCurrentCoins() <= desiredEndCoins then break end

                            if not calibratedOk then
                                if not calibrateAndBuyFirst(step.item, nodes) then
                                    break
                                end
                                calibratedOk = true
                            else
                                focusShopItemOnScreen(nodes)
                                triggerBuyByMode(cachedBuyMode, step.item, nodes)
                                task.wait(pass == 1 and 0.025 or 0.05)
                            end
                        end

                        if not calibratedOk then break end
                    end

                    if not calibratedOk then break end
                    task.wait(0.25)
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
                    notify("Pengurang Koin", "Gagal mengklik tombol beli ToolShop!", 3.5)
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
end
