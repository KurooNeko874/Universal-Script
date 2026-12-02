return function(ctx)
    local HUTAN_PLACE_ID = 17577256698
    if game.PlaceId ~= HUTAN_PLACE_ID then
        return
    end

    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local LocalPlayer       = ctx.LocalPlayer
    local notify            = ctx.notify
    local window            = ctx.window

    local COIN_STEP     = 100
    local MIN_ADD_COINS = 100
    local isAddingNow   = false
    local isReducingNow = false
    local cancelReduce  = false
    local cachedBuyMode = nil -- Auto-kalibrasi metode beli ToolShop yang paling responsif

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

    -- Ambil daftar item dari ReplicatedStorage.Tools (prioritaskan item one-time-use yang punya .eat)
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

        -- Utamakan item yang punya remote .eat (Broken Rod=11, Bread=7, Apple=5) agar bersih di Server & Client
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

        -- Untuk angka besar (> 220), potong dulu menggunakan item termahal supaya DP selalu instan (< 220 elemen)
        if rem > 220 and maxPrice >= 5 then
            local bulk = math.floor((rem - 110) / maxPrice)
            if bulk > 0 then
                planCounts[maxPrice] = bulk
                rem = rem - (bulk * maxPrice)
            end
        end

        -- Exact Dynamic Programming untuk sisa nominal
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

    local function findToolShopRemoteAndButton(toolName)
        local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local toolShop = pgui and pgui:FindFirstChild("ToolShop")
        if not toolShop then return nil, nil end

        local ls = toolShop:FindFirstChild("LocalScript")
        local remote = ls and ls:FindFirstChildOfClass("RemoteEvent") or nil

        local buyBtn = nil
        local shopFrame = toolShop:FindFirstChild("ShopFrame")
        local listFrame = shopFrame and shopFrame:FindFirstChild("Frame")
        if listFrame then
            for _, tf in ipairs(listFrame:GetChildren()) do
                if tf.Name == "ToolFrame" and tf:FindFirstChild(toolName) then
                    buyBtn = tf:FindFirstChild("BuyButton")
                    if buyBtn then break end
                end
            end
        end

        return remote, buyBtn
    end

    local function fireGuiBuyButton(buyBtn)
        if not buyBtn then return false end
        local fired = false
        if typeof(firesignal) == "function" then
            pcall(function()
                firesignal(buyBtn.MouseButton1Click)
                fired = true
            end)
            if not fired then
                pcall(function()
                    firesignal(buyBtn.Activated)
                    fired = true
                end)
            end
        end
        if not fired and typeof(getconnections) == "function" then
            pcall(function()
                for _, conn in ipairs(getconnections(buyBtn.MouseButton1Click)) do
                    if conn.Fire then conn:Fire(); fired = true end
                end
            end)
        end
        return fired
    end

    local function executeSingleBuy(itemEntry)
        local remote, buyBtn = findToolShopRemoteAndButton(itemEntry.name)

        local function tryMode(mode)
            if mode == "remote_name" and remote then
                pcall(function() remote:FireServer(itemEntry.name) end)
                return true
            elseif mode == "remote_inst" and remote then
                pcall(function() remote:FireServer(itemEntry.tool) end)
                return true
            elseif mode == "remote_name_price" and remote then
                pcall(function() remote:FireServer(itemEntry.name, itemEntry.price) end)
                return true
            elseif mode == "gui_button" and buyBtn then
                return fireGuiBuyButton(buyBtn)
            end
            return false
        end

        if cachedBuyMode then
            return tryMode(cachedBuyMode)
        end

        -- Auto-kalibrasi pada pembelian pertama: cari metode yang benar-benar memotong saldo Coins
        local candidates = { "remote_name", "remote_inst", "gui_button", "remote_name_price" }
        for _, mode in ipairs(candidates) do
            local before = getCurrentCoins()
            if tryMode(mode) then
                local t0 = os.clock()
                while (os.clock() - t0) < 0.35 do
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

    -- Live update saldo koin di deskripsi saat nilai Coins berubah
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
        Desc = "Klik lagi saat berjalan jika ingin membatalkan proses",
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

                local plan, totalItems = buildPurchasePlan(targetReduce, catalog)
                if not plan then
                    notify("Pengurang Koin", "Nominal " .. tostring(targetReduce) .. " tidak pas dengan harga item Shop (gunakan >= 14, atau 5 / 7 / 10 / 11 / 12).", 3.5)
                    return
                end

                isReducingNow = true
                cancelReduce = false

                -- Pantau Backpack.ChildAdded khusus untuk item yang kita beli agar langsung dihapus (Server .eat + Client Destroy)
                local targetToolNames = {}
                for _, step in ipairs(plan) do
                    targetToolNames[step.item.name] = true
                end

                local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
                local cleanConn = nil
                local function destroyBoughtTool(tool)
                    if not tool or not tool:IsA("Tool") then return end
                    if not targetToolNames[tool.Name] then return end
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

                if backpack then
                    cleanConn = backpack.ChildAdded:Connect(destroyBoughtTool)
                end

                notify("Pengurang Koin", string.format("Memproses -%s Koin (%dx item, auto-hapus)...", formatNumber(targetReduce), totalItems), 2.5)

                local okFirst = true
                local boughtCount = 0
                for _, step in ipairs(plan) do
                    for i = 1, step.count do
                        if cancelReduce then break end
                        local okBuy = executeSingleBuy(step.item)
                        if not okBuy then
                            okFirst = false
                            break
                        end
                        boughtCount = boughtCount + 1
                        if (boughtCount % 8) == 0 then
                            task.wait(0.03)
                        end
                    end
                    if cancelReduce or not okFirst then break end
                end

                -- Tunggu sebentar agar item terakhir yang masuk ke Backpack ikut terhapus bersih
                task.wait(0.25)
                if cleanConn then
                    pcall(function() cleanConn:Disconnect() end)
                    cleanConn = nil
                end

                -- Sapu bersih sisa item belanjaan jika masih ada yang tertinggal di Backpack
                if backpack then
                    for _, ch in ipairs(backpack:GetChildren()) do
                        if ch:IsA("Tool") and targetToolNames[ch.Name] then
                            destroyBoughtTool(ch)
                        end
                    end
                end

                local endCoins = getCurrentCoins()
                local actualReduced = math.max(0, startCoins - endCoins)
                isReducingNow = false

                if not okFirst and actualReduced == 0 then
                    notify("Pengurang Koin", "Gagal membeli item dari ToolShop! Coba buka menu Shop sekali lalu ulangi.", 3.5)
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
        if coinsChangedConn then
            pcall(function() coinsChangedConn:Disconnect() end)
            coinsChangedConn = nil
        end
    end)
end
