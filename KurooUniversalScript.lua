--[[
    KurooHUB — Pemberitahuan Migrasi ke Versi Terbaru (V3)
    Script lama di repo ini sudah dipindahkan ke domain resmi: https://kuroohub.my.id
]]

local Players      = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local CoreGui      = game:GetService("CoreGui")
local GuiService   = game:GetService("GuiService")
local StarterGui   = game:GetService("StarterGui")
local HttpService  = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer

local NEW_LOADSTRING      = 'loadstring(game:HttpGet("https://kuroohub.my.id"))()'
local NEW_DOMAIN_URL      = "https://kuroohub.my.id"
local DISCORD_INVITE_CODE = "3b2H9RXbS"
local DISCORD_INVITE_URL  = "https://discord.gg/" .. DISCORD_INVITE_CODE
local GUI_NAME            = "KurooHUB_MigrationNotice"

local function getGuiParent()
    if typeof(gethui) == "function" then
        local ok, p = pcall(gethui)
        if ok and p then return p end
    end
    local okCore = pcall(function() return CoreGui.Name end)
    if okCore and CoreGui then
        return CoreGui
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function notifySystem(title, text, duration)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = tostring(title or "KurooHUB"),
            Text = tostring(text or ""),
            Duration = duration or 3.5,
        })
    end)
end

local function copyToClipboard(str)
    local fn = setclipboard or toclipboard or (Clipboard and Clipboard.set)
    if typeof(fn) == "function" then
        local ok = pcall(fn, str)
        if ok then return true end
    end
    return false
end

local function getHttpRequest()
    return (typeof(request) == "function" and request)
        or (typeof(http_request) == "function" and http_request)
        or (type(syn) == "table" and typeof(syn.request) == "function" and syn.request)
        or (type(fluxus) == "table" and typeof(fluxus.request) == "function" and fluxus.request)
        or (type(http) == "table" and typeof(http.request) == "function" and http.request)
        or nil
end

local function openDiscord()
    local opened = false
    local execOpen = (typeof(openbrowser) == "function" and openbrowser)
        or (typeof(open_browser) == "function" and open_browser)
        or (typeof(browse) == "function" and browse)

    if execOpen then
        local ok = pcall(execOpen, DISCORD_INVITE_URL)
        if ok then opened = true end
    end

    if not opened then
        local ok = pcall(function()
            GuiService:OpenBrowserWindow(DISCORD_INVITE_URL)
        end)
        if ok then opened = true end
    end

    local httpReq = getHttpRequest()
    if httpReq then
        task.spawn(function()
            pcall(function()
                httpReq({
                    Url = "http://127.0.0.1:6463/rpc?v=1",
                    Method = "POST",
                    Headers = {
                        ["Content-Type"] = "application/json",
                        ["Origin"] = "https://discord.com",
                    },
                    Body = HttpService:JSONEncode({
                        cmd = "INVITE_BROWSER",
                        nonce = HttpService:GenerateGUID(false),
                        args = { code = DISCORD_INVITE_CODE },
                    }),
                })
            end)
        end)
    end

    copyToClipboard(DISCORD_INVITE_URL)
    if opened then
        notifySystem("Discord KurooHUB", "Membuka Discord & menyalin link undangan!", 3)
    else
        notifySystem("Discord KurooHUB", "Link Discord disalin: " .. DISCORD_INVITE_URL, 4)
    end
end

-- Hapus popup lama jika dieksekusi ulang
local guiParent = getGuiParent()
local existing = guiParent:FindFirstChild(GUI_NAME)
if existing then
    pcall(function() existing:Destroy() end)
end

local sg = Instance.new("ScreenGui")
sg.Name = GUI_NAME
sg.IgnoreGuiInset = true
sg.ResetOnSpawn = false
sg.DisplayOrder = 999
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = guiParent

-- Backdrop gelap semi-transparan
local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(6, 3, 5)
backdrop.BackgroundTransparency = 1
backdrop.BorderSizePixel = 0
backdrop.Active = true
backdrop.Parent = sg

-- UIScale responsif untuk PC & Mobile
local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = backdrop

local function updateResponsiveScale()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    if vp.X <= 600 or vp.Y <= 440 then
        uiScale.Scale = math.clamp(math.min(vp.X / 500, vp.Y / 400), 0.72, 0.94)
    else
        uiScale.Scale = 1
    end
end
updateResponsiveScale()

-- Card Utama (3D Glassmorphism Crimson ala KurooUI V3)
local card = Instance.new("Frame")
card.Name = "MigrationCard"
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.new(0.5, 0, 0.5, 22)
card.Size = UDim2.new(0, 440, 0, 0)
card.AutomaticSize = Enum.AutomaticSize.Y
card.BackgroundColor3 = Color3.fromHex("#1A080E")
card.BackgroundTransparency = 0.06
card.BorderSizePixel = 0
card.ClipsDescendants = true
card.Parent = backdrop

local cardCorner = Instance.new("UICorner")
cardCorner.CornerRadius = UDim.new(0, 14)
cardCorner.Parent = card

local cardGrad = Instance.new("UIGradient")
cardGrad.Rotation = 90
cardGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.0, Color3.fromHex("#360E1B")),
    ColorSequenceKeypoint.new(0.45, Color3.fromHex("#17070D")),
    ColorSequenceKeypoint.new(1.0, Color3.fromHex("#0D0407")),
})
cardGrad.Parent = card

local cardStroke = Instance.new("UIStroke")
cardStroke.Color = Color3.fromHex("#FB7185")
cardStroke.Thickness = 1.4
cardStroke.Transparency = 0.35
cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cardStroke.Parent = card

-- Garis cahaya tipis di atas card
local topGlow = Instance.new("Frame")
topGlow.Name = "TopGlow"
topGlow.Size = UDim2.new(1, 0, 0, 2)
topGlow.BackgroundColor3 = Color3.fromHex("#FB7185")
topGlow.BackgroundTransparency = 0.2
topGlow.BorderSizePixel = 0
topGlow.Parent = card

local topGlowGrad = Instance.new("UIGradient")
topGlowGrad.Transparency = NumberSequence.new({
    NumberSequenceKeypoint.new(0.0, 1),
    NumberSequenceKeypoint.new(0.5, 0),
    NumberSequenceKeypoint.new(1.0, 1),
})
topGlowGrad.Parent = topGlow

-- Body Padding & Vertical Layout
local body = Instance.new("Frame")
body.Name = "Body"
body.Size = UDim2.new(1, 0, 0, 0)
body.AutomaticSize = Enum.AutomaticSize.Y
body.BackgroundTransparency = 1
body.Parent = card

local bodyPad = Instance.new("UIPadding")
bodyPad.PaddingTop = UDim.new(0, 18)
bodyPad.PaddingBottom = UDim.new(0, 18)
bodyPad.PaddingLeft = UDim.new(0, 20)
bodyPad.PaddingRight = UDim.new(0, 20)
bodyPad.Parent = body

local bodyList = Instance.new("UIListLayout")
bodyList.FillDirection = Enum.FillDirection.Vertical
bodyList.SortOrder = Enum.SortOrder.LayoutOrder
bodyList.Padding = UDim.new(0, 12)
bodyList.Parent = body

-- 1. Header Row (Badge + Close Button)
local headerRow = Instance.new("Frame")
headerRow.Name = "HeaderRow"
headerRow.LayoutOrder = 1
headerRow.Size = UDim2.new(1, 0, 0, 26)
headerRow.BackgroundTransparency = 1
headerRow.Parent = body

local badge = Instance.new("TextLabel")
badge.Name = "Badge"
badge.AutomaticSize = Enum.AutomaticSize.X
badge.Size = UDim2.new(0, 0, 0, 22)
badge.Position = UDim2.new(0, 0, 0.5, 0)
badge.AnchorPoint = Vector2.new(0, 0.5)
badge.BackgroundColor3 = Color3.fromHex("#E11D48")
badge.BackgroundTransparency = 0.1
badge.Text = "KUROOHUB V3 • PINDAH DOMAIN"
badge.TextColor3 = Color3.fromRGB(255, 255, 255)
badge.Font = Enum.Font.SpecialElite
badge.TextSize = 11
badge.Parent = headerRow
Instance.new("UICorner", badge).CornerRadius = UDim.new(1, 0)
local badgePad = Instance.new("UIPadding", badge)
badgePad.PaddingLeft = UDim.new(0, 10)
badgePad.PaddingRight = UDim.new(0, 10)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, 0, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(26, 26)
closeBtn.BackgroundColor3 = Color3.fromHex("#3D101D")
closeBtn.BackgroundTransparency = 0.15
closeBtn.AutoButtonColor = false
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromHex("#FECDD3")
closeBtn.Font = Enum.Font.SpecialElite
closeBtn.TextSize = 13
closeBtn.Parent = headerRow
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)
local closeStroke = Instance.new("UIStroke", closeBtn)
closeStroke.Color = Color3.fromHex("#FB7185")
closeStroke.Thickness = 1
closeStroke.Transparency = 0.55

-- 2. Title & Message
local titleLbl = Instance.new("TextLabel")
titleLbl.Name = "Title"
titleLbl.LayoutOrder = 2
titleLbl.Size = UDim2.new(1, 0, 0, 0)
titleLbl.AutomaticSize = Enum.AutomaticSize.Y
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "Script KurooHUB Sudah Pindah!"
titleLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLbl.Font = Enum.Font.SpecialElite
titleLbl.TextSize = 20
titleLbl.TextWrapped = true
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = body

local msgLbl = Instance.new("TextLabel")
msgLbl.Name = "Message"
msgLbl.LayoutOrder = 3
msgLbl.Size = UDim2.new(1, 0, 0, 0)
msgLbl.AutomaticSize = Enum.AutomaticSize.Y
msgLbl.BackgroundTransparency = 1
msgLbl.Text = "Script versi lama ini sudah tidak digunakan lagi. Seluruh fitur terbaru KurooHUB V3 (UI baru, lebih cepat, dan selalu update) kini pindah ke domain resmi kuroohub.my.id.\n\nSalin loadstring terbaru di bawah ini atau gabung ke Discord resmi kami:"
msgLbl.TextColor3 = Color3.fromHex("#D6C4CA")
msgLbl.Font = Enum.Font.SpecialElite
msgLbl.TextSize = 13
msgLbl.TextWrapped = true
msgLbl.TextXAlignment = Enum.TextXAlignment.Left
msgLbl.Parent = body

-- 3. Loadstring Code Box
local codeCard = Instance.new("Frame")
codeCard.Name = "LoadstringBox"
codeCard.LayoutOrder = 4
codeCard.Size = UDim2.new(1, 0, 0, 62)
codeCard.BackgroundColor3 = Color3.fromHex("#0D0508")
codeCard.BackgroundTransparency = 0.1
codeCard.BorderSizePixel = 0
codeCard.Parent = body
Instance.new("UICorner", codeCard).CornerRadius = UDim.new(0, 10)
local codeStroke = Instance.new("UIStroke", codeCard)
codeStroke.Color = Color3.fromHex("#FB7185")
codeStroke.Thickness = 1.1
codeStroke.Transparency = 0.55

local codeCap = Instance.new("TextLabel")
codeCap.Size = UDim2.new(1, -20, 0, 16)
codeCap.Position = UDim2.new(0, 10, 0, 7)
codeCap.BackgroundTransparency = 1
codeCap.Text = "LOADSTRING TERBARU"
codeCap.TextColor3 = Color3.fromHex("#FB7185")
codeCap.Font = Enum.Font.SpecialElite
codeCap.TextSize = 10
codeCap.TextXAlignment = Enum.TextXAlignment.Left
codeCap.Parent = codeCard

local codeBox = Instance.new("TextBox")
codeBox.Name = "CodeText"
codeBox.Size = UDim2.new(1, -20, 0, 28)
codeBox.Position = UDim2.new(0, 10, 0, 26)
codeBox.BackgroundTransparency = 1
codeBox.Text = NEW_LOADSTRING
codeBox.TextColor3 = Color3.fromHex("#FEF2F2")
codeBox.Font = Enum.Font.Code
codeBox.TextSize = 13
codeBox.TextXAlignment = Enum.TextXAlignment.Left
codeBox.TextEditable = false
codeBox.ClearTextOnFocus = false
codeBox.TextTruncate = Enum.TextTruncate.AtEnd
codeBox.Parent = codeCard

-- 4. Action Buttons Row (Salin Script + Gabung ke Discord)
local btnRow = Instance.new("Frame")
btnRow.Name = "ButtonRow"
btnRow.LayoutOrder = 5
btnRow.Size = UDim2.new(1, 0, 0, 42)
btnRow.BackgroundTransparency = 1
btnRow.Parent = body

local function makeActionButton(name, text, pos, size, topHex, botHex, rimHex)
    local b = Instance.new("TextButton")
    b.Name = name
    b.Position = pos
    b.Size = size
    b.BackgroundColor3 = Color3.fromHex(topHex)
    b.BackgroundTransparency = 0.05
    b.AutoButtonColor = false
    b.Text = text
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.Font = Enum.Font.SpecialElite
    b.TextSize = 13
    b.ClipsDescendants = true
    b.Parent = btnRow

    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 10)
    local g = Instance.new("UIGradient", b)
    g.Rotation = 90
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromHex(topHex)),
        ColorSequenceKeypoint.new(1, Color3.fromHex(botHex)),
    })
    local st = Instance.new("UIStroke", b)
    st.Color = Color3.fromHex(rimHex)
    st.Thickness = 1.2
    st.Transparency = 0.35
    st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

    return b, g, st
end

local copyBtn, copyGrad, copyStroke = makeActionButton(
    "CopyScriptBtn",
    "Salin Script",
    UDim2.new(0, 0, 0, 0),
    UDim2.new(0.5, -5, 1, 0),
    "#E11D48",
    "#881337",
    "#FDA4AF"
)

local discordBtn = makeActionButton(
    "JoinDiscordBtn",
    "Gabung ke Discord",
    UDim2.new(0.5, 5, 0, 0),
    UDim2.new(0.5, -5, 1, 0),
    "#6C78FF",
    "#3742A8",
    "#C7CEFF"
)

-- 5. Footer Info
local footerLbl = Instance.new("TextLabel")
footerLbl.Name = "Footer"
footerLbl.LayoutOrder = 6
footerLbl.Size = UDim2.new(1, 0, 0, 16)
footerLbl.BackgroundTransparency = 1
footerLbl.Text = "Website Resmi: " .. NEW_DOMAIN_URL .. "  •  Discord: discord.gg/" .. DISCORD_INVITE_CODE
footerLbl.TextColor3 = Color3.fromHex("#9E8890")
footerLbl.Font = Enum.Font.SpecialElite
footerLbl.TextSize = 11
footerLbl.TextXAlignment = Enum.TextXAlignment.Center
footerLbl.TextTruncate = Enum.TextTruncate.AtEnd
footerLbl.Parent = body

-- Interaksi Tombol Salin Script
local copyResetToken = 0
copyBtn.MouseButton1Click:Connect(function()
    local copied = copyToClipboard(NEW_LOADSTRING)
    copyResetToken = copyResetToken + 1
    local myToken = copyResetToken

    if copied then
        copyBtn.Text = "Script Disalin!"
        copyGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromHex("#059669")),
            ColorSequenceKeypoint.new(1, Color3.fromHex("#064E3B")),
        })
        copyStroke.Color = Color3.fromHex("#6EE7B7")
        notifySystem("KurooHUB V3", "Loadstring baru berhasil disalin! Paste di executor kamu.", 4)
    else
        copyBtn.Text = "Pilih & Salin Manual"
        pcall(function() codeBox:CaptureFocus() end)
        notifySystem("KurooHUB V3", "Clipboard tidak tersedia. Salin loadstring dari kotak kode.", 4)
    end

    task.delay(2.4, function()
        if copyResetToken == myToken and copyBtn and copyBtn.Parent then
            copyBtn.Text = "Salin Script"
            copyGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromHex("#E11D48")),
                ColorSequenceKeypoint.new(1, Color3.fromHex("#881337")),
            })
            copyStroke.Color = Color3.fromHex("#FDA4AF")
        end
    end)
end)

-- Interaksi Tombol Gabung Discord
discordBtn.MouseButton1Click:Connect(function()
    openDiscord()
end)

-- Animasi Tutup
local closing = false
local function closePopup()
    if closing then return end
    closing = true
    TweenService:Create(backdrop, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
        BackgroundTransparency = 1,
    }):Play()
    local tw = TweenService:Create(card, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
        Position = UDim2.new(0.5, 0, 0.5, 24),
        BackgroundTransparency = 1,
    })
    tw:Play()
    tw.Completed:Connect(function()
        if sg and sg.Parent then
            sg:Destroy()
        end
    end)
end

closeBtn.MouseButton1Click:Connect(closePopup)

-- Animasi Masuk
TweenService:Create(backdrop, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
    BackgroundTransparency = 0.42,
}):Play()
TweenService:Create(card, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
    Position = UDim2.new(0.5, 0, 0.5, 0),
}):Play()

notifySystem("KurooHUB Sudah Pindah!", "Gunakan loadstring baru: " .. NEW_DOMAIN_URL, 5)
