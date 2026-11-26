local Assets = {}

local basePath = "assets/sprites"
local imageCache = {}
local placeholderCache = {}

local function getFont(size)
    return love.graphics.newFont(size)
end

local cachedFont13 = nil
local cachedFont11 = nil

local function ensureFonts()
    if not cachedFont13 then
        cachedFont13 = getFont(13)
    end
    if not cachedFont11 then
        cachedFont11 = getFont(11)
    end
end

local function makePlaceholderKey(key, w, h, opts)
    local shape = (opts and opts.shape) or "rect"
    local mood = (opts and opts.mood) or "none"
    local bg = (opts and opts.bgTag) or "default"
    return string.format("%s|%dx%d|%s|%s|%s", tostring(key), w, h, shape, mood, bg)
end

local function drawFaceGlyph(w, h, mood, accent)
    local cx = w * 0.5
    local cy = h * 0.5
    local rx = math.min(w, h) * 0.34
    local ry = math.min(w, h) * 0.30

    -- Neutral geometric frame for face panel
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.22)
    love.graphics.ellipse("fill", cx, cy, rx, ry)
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.85)
    love.graphics.setLineWidth(2)
    love.graphics.ellipse("line", cx, cy, rx, ry)

    local eyeY = cy - ry * 0.22
    local eyeDX = rx * 0.40
    local mouthY = cy + ry * 0.34

    if mood == "calma" then
        love.graphics.setLineWidth(2.5)
        love.graphics.arc("line", "open", cx - eyeDX, eyeY, 8, 0.15 * math.pi, 0.85 * math.pi)
        love.graphics.arc("line", "open", cx + eyeDX, eyeY, 8, 0.15 * math.pi, 0.85 * math.pi)
        love.graphics.arc("line", "open", cx, mouthY - 4, 14, 0.15 * math.pi, 0.85 * math.pi)
    elseif mood == "sorpresa" then
        love.graphics.circle("fill", cx - eyeDX, eyeY, 5.5)
        love.graphics.circle("fill", cx + eyeDX, eyeY, 5.5)
        love.graphics.setLineWidth(2.5)
        love.graphics.ellipse("line", cx, mouthY, 8, 10)
    elseif mood == "esfuerzo" then
        love.graphics.setLineWidth(2.5)
        love.graphics.line(cx - eyeDX - 7, eyeY - 5, cx - eyeDX + 6, eyeY + 2)
        love.graphics.line(cx - eyeDX - 7, eyeY + 3, cx - eyeDX + 6, eyeY + 2)
        love.graphics.line(cx + eyeDX + 7, eyeY - 5, cx + eyeDX - 6, eyeY + 2)
        love.graphics.line(cx + eyeDX + 7, eyeY + 3, cx + eyeDX - 6, eyeY + 2)
        love.graphics.line(cx - 14, mouthY, cx - 5, mouthY - 4, cx + 5, mouthY + 4, cx + 14, mouthY)
    elseif mood == "alivio" then
        love.graphics.setLineWidth(2.5)
        love.graphics.arc("line", "open", cx - eyeDX, eyeY + 3, 8, 1.15 * math.pi, 1.85 * math.pi)
        love.graphics.arc("line", "open", cx + eyeDX, eyeY + 3, 8, 1.15 * math.pi, 1.85 * math.pi)
        love.graphics.arc("line", "open", cx, mouthY - 6, 16, 0.1 * math.pi, 0.9 * math.pi)
    else
        love.graphics.circle("fill", cx - eyeDX, eyeY, 4.5)
        love.graphics.circle("fill", cx + eyeDX, eyeY, 4.5)
        love.graphics.line(cx - 12, mouthY, cx + 12, mouthY)
    end
end

local function createPlaceholderCanvas(key, w, h, opts)
    ensureFonts()
    opts = opts or {}

    local canvas = love.graphics.newCanvas(w, h)
    local prevCanvas = love.graphics.getCanvas()
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.clear(0, 0, 0, 0)

    local bg = opts.bgColor or { 0.16, 0.20, 0.27, 0.95 }
    local border = opts.borderColor or { 0.45, 0.72, 0.96, 0.95 }
    local accent = opts.accentColor or { 0.58, 0.84, 1.0, 1.0 }
    local shape = opts.shape or "rounded"
    local pad = 3

    if shape == "circle" then
        local r = math.min(w, h) * 0.5 - pad
        local cx, cy = w * 0.5, h * 0.5
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.95)
        love.graphics.circle("fill", cx, cy, r)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.16)
        love.graphics.circle("fill", cx, cy - r * 0.15, r * 0.72)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2)
        love.graphics.circle("line", cx, cy, r)
    elseif shape == "face" then
        local radius = math.min(18, math.min(w, h) * 0.18)
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.96)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.5)
        love.graphics.rectangle("line", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
        drawFaceGlyph(w, h, opts.mood or "calma", accent)
    elseif shape == "cavity_back" then
        local radius = math.min(20, math.min(w, h) * 0.20)
        local cx, cy = w * 0.5, h * 0.5 + 2
        local cavRx = w * 0.27
        local cavRy = h * 0.28

        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.96)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.12)
        love.graphics.rectangle("fill", pad + 5, pad + 5, w - (pad + 5) * 2, (h - pad * 2) * 0.34, math.max(0, radius - 4), math.max(0, radius - 4))
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.2)
        love.graphics.rectangle("line", pad, pad, w - pad * 2, h - pad * 2, radius, radius)

        -- Recessed interior chamber
        love.graphics.setColor(0.04, 0.06, 0.10, 0.98)
        love.graphics.ellipse("fill", cx, cy, cavRx, cavRy)
        love.graphics.setColor(0.02, 0.03, 0.06, 0.92)
        love.graphics.ellipse("fill", cx, cy - cavRy * 0.12, cavRx * 0.78, cavRy * 0.68)

        -- Bottom entry opening guide notch
        love.graphics.setColor(0.08, 0.13, 0.20, 0.95)
        love.graphics.polygon("fill",
            cx - cavRx * 0.48, cy + cavRy * 0.62,
            cx + cavRx * 0.48, cy + cavRy * 0.62,
            cx + cavRx * 0.65, h - pad - 4,
            cx - cavRx * 0.65, h - pad - 4
        )
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.65)
        love.graphics.setLineWidth(2)
        love.graphics.ellipse("line", cx, cy, cavRx, cavRy)
        love.graphics.line(cx - cavRx * 0.42, h - pad - 10, cx, h - pad - 18, cx + cavRx * 0.42, h - pad - 10)
    elseif shape == "cavity_front" then
        local radius = math.min(20, math.min(w, h) * 0.20)
        local cx, cy = w * 0.5, h * 0.5 + 2
        local coverH = h * 0.56
        local archRx = w * 0.27
        local archY = cy + h * 0.04
        local archRy = h * 0.20

        -- Upper overlapping cover with arched cutout over the entry mouth
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.90)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, coverH, radius, radius)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.16)
        love.graphics.rectangle("fill", pad + 6, pad + 6, w - (pad + 6) * 2, coverH * 0.42, math.max(0, radius - 4), math.max(0, radius - 4))

        -- Clear arched cutout at the lower lip so palm/lower fingers stay visible
        love.graphics.setBlendMode("replace")
        love.graphics.setColor(0, 0, 0, 0)
        love.graphics.ellipse("fill", cx, archY + archRy * 0.72, archRx * 0.92, archRy)
        love.graphics.setBlendMode("alpha")

        -- Outer upper border and crisp glowing entry lip arc
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.4)
        love.graphics.line(pad, pad + coverH, pad, pad + radius)
        love.graphics.arc("line", "open", pad + radius, pad + radius, radius, math.pi, math.pi * 1.5)
        love.graphics.line(pad + radius, pad, w - pad - radius, pad)
        love.graphics.arc("line", "open", w - pad - radius, pad + radius, radius, -math.pi * 0.5, 0)
        love.graphics.line(w - pad, pad + radius, w - pad, pad + coverH)

        love.graphics.setColor(accent[1], accent[2], accent[3], 0.95)
        love.graphics.setLineWidth(2.6)
        love.graphics.line(pad, pad + coverH, cx - archRx * 0.92, pad + coverH)
        love.graphics.line(cx + archRx * 0.92, pad + coverH, w - pad, pad + coverH)
        love.graphics.arc("line", "open", cx, archY + archRy * 0.72, archRx * 0.92, math.pi, math.pi * 2)
    else
        local radius = (shape == "rounded") and math.min(14, math.min(w, h) * 0.18) or 0
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.95)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.14)
        love.graphics.rectangle("fill", pad + 4, pad + 4, w - (pad + 4) * 2, math.max(8, (h - pad * 2) * 0.3), math.max(0, radius - 3), math.max(0, radius - 3))
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
    end

    -- Draw sprite key label cleanly at bottom, top, or center
    love.graphics.setFont(w >= 110 and cachedFont13 or cachedFont11)
    local labelY = h * 0.5 - 7
    if shape == "face" or shape == "cavity_back" then
        labelY = h - 20
    elseif shape == "cavity_front" then
        labelY = 8
    end
    love.graphics.setColor(0.05, 0.07, 0.10, 0.72)
    love.graphics.rectangle("fill", 8, labelY - 2, w - 16, 17, 4, 4)
    love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
    love.graphics.printf(tostring(key), 10, labelY, w - 20, "center")

    love.graphics.pop()
    love.graphics.setCanvas(prevCanvas)

    return canvas
end

function Assets.setBasePath(path)
    if type(path) == "string" and path ~= "" then
        basePath = path:gsub("/+$", "")
        Assets.clearCache()
    end
end

function Assets.getBasePath()
    return basePath
end

function Assets.getSpritePath(key)
    return basePath .. "/" .. tostring(key) .. ".png"
end

function Assets.hasTexture(key)
    local path = Assets.getSpritePath(key)
    return love.filesystem.getInfo(path, "file") ~= nil
end

function Assets.get(key, width, height, opts)
    local strKey = tostring(key)
    local path = Assets.getSpritePath(strKey)

    if imageCache[strKey] then
        return imageCache[strKey], false
    end

    if love.filesystem.getInfo(path, "file") ~= nil then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            imageCache[strKey] = img
            return img, false
        end
    end

    local w = math.max(16, math.floor((width or 128) + 0.5))
    local h = math.max(16, math.floor((height or 128) + 0.5))
    local cacheKey = makePlaceholderKey(strKey, w, h, opts)

    if not placeholderCache[cacheKey] then
        placeholderCache[cacheKey] = createPlaceholderCanvas(strKey, w, h, opts)
    end

    return placeholderCache[cacheKey], true
end

function Assets.preload(list)
    if type(list) ~= "table" then
        return
    end
    for _, item in ipairs(list) do
        if type(item) == "string" then
            Assets.get(item)
        elseif type(item) == "table" and item.key then
            Assets.get(item.key, item.width, item.height, item.opts)
        end
    end
end

function Assets.clearCache()
    imageCache = {}
    placeholderCache = {}
end

return Assets
