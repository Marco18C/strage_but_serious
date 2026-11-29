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
    local side = (opts and opts.sideTag) or "none"
    return string.format("%s|%dx%d|%s|%s|%s|%s", tostring(key), w, h, shape, mood, bg, side)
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

local function buildTaperedLimbPoly(w, h, sideA, sideB, shiftX)
    local cx = w * 0.5 + (shiftX or 0)
    local topY = 10
    local botY = math.max(topY + 16, h - 10)
    local span = botY - topY
    local baseHalf = math.min(w * 0.24, 24)
    local rTopA = baseHalf * sideA * 0.75
    local rMidA = baseHalf * sideA * 1.10
    local rBotA = baseHalf * sideA * 0.58
    local rTopB = baseHalf * sideB * 0.72
    local rMidB = baseHalf * sideB * 1.02
    local rBotB = baseHalf * sideB * 0.56

    local poly = {
        w * 0.5 - rTopB, topY + span * 0.08,
        w * 0.5, topY,
        w * 0.5 + rTopA, topY + span * 0.08,
        cx + rMidA, topY + span * 0.42,
        cx * 0.5 + w * 0.25 + rBotA, botY - span * 0.12,
        w * 0.5 + (shiftX or 0) * 0.55, botY,
        cx * 0.5 + w * 0.25 - rBotB, botY - span * 0.12,
        cx - rMidB, topY + span * 0.42
    }
    return poly, w * 0.5, topY, botY, span, rMidA, rMidB
end

local function createPlaceholderCanvas(key, w, h, opts)
    ensureFonts()
    opts = opts or {}

    local canvas = love.graphics.newCanvas(w, h)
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
    elseif shape == "cavity_closed" then
        local radius = math.min(20, math.min(w, h) * 0.20)
        local cx, cy = w * 0.5, h * 0.5 + 2
        local r = math.min(w * 0.34, h * 0.26)
        local seamRx = math.max(2.5, r * 0.14)
        local seamRy = r * 0.78

        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.96)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.12)
        love.graphics.rectangle("fill", pad + 5, pad + 5, w - (pad + 5) * 2, (h - pad * 2) * 0.34, math.max(0, radius - 4), math.max(0, radius - 4))
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.2)
        love.graphics.rectangle("line", pad, pad, w - pad * 2, h - pad * 2, radius, radius)

        -- Closed circular housing (matching cavity proportions, sealed with no bottom notch)
        love.graphics.setColor(0.09, 0.14, 0.21, 0.96)
        love.graphics.circle("fill", cx, cy, r)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.14)
        love.graphics.circle("fill", cx, cy - r * 0.10, r * 0.78)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.75)
        love.graphics.setLineWidth(2.0)
        love.graphics.circle("line", cx, cy, r)

        -- Vertically closed ellipse seam
        love.graphics.setColor(0.03, 0.05, 0.09, 0.98)
        love.graphics.ellipse("fill", cx, cy, seamRx, seamRy)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.85)
        love.graphics.setLineWidth(1.8)
        love.graphics.ellipse("line", cx, cy, seamRx, seamRy)
        love.graphics.line(cx, cy - seamRy, cx, cy + seamRy)
    elseif shape == "limb_segment" then
        local sideA = opts.sideAScale or 1.3
        local sideB = opts.sideBScale or 0.9
        local poly, cx, topY, botY, span, rMidA, rMidB = buildTaperedLimbPoly(w, h, sideA, sideB, 0)

        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.94)
        love.graphics.polygon("fill", poly)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.18)
        love.graphics.ellipse("fill", cx + (rMidA - rMidB) * 0.25, topY + span * 0.42, (rMidA + rMidB) * 0.34, span * 0.28)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.2)
        love.graphics.polygon("line", poly)

        -- Subtle bone centerline & pivot caps
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.45)
        love.graphics.setLineWidth(1.6)
        love.graphics.line(cx, topY + 6, cx, botY - 6)
        love.graphics.circle("line", cx, topY + 4, 5)
        love.graphics.circle("line", cx, botY - 4, 4.5)
    elseif shape == "limb_smear" then
        local sideA = opts.sideAScale or 1.3
        local sideB = opts.sideBScale or 0.9
        local trailSpan = math.min(w * 0.14, 14)

        -- Ghosted motion trails anchored at the same top pivot so silhouette stays intact
        local ghostL = buildTaperedLimbPoly(w, h, sideA * 0.92, sideB * 0.92, -trailSpan)
        local ghostR = buildTaperedLimbPoly(w, h, sideA * 0.92, sideB * 0.92, trailSpan)
        love.graphics.setColor(bg[1], bg[2], bg[3], 0.28)
        love.graphics.polygon("fill", ghostL)
        love.graphics.polygon("fill", ghostR)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.36)
        love.graphics.setLineWidth(1.5)
        love.graphics.polygon("line", ghostL)
        love.graphics.polygon("line", ghostR)

        -- Primary stretched limb volume
        local poly, cx, topY, botY, span, rMidA, rMidB = buildTaperedLimbPoly(w, h, sideA, sideB, 0)
        love.graphics.setColor(bg[1], bg[2], bg[3], (bg[4] or 0.94) * 0.88)
        love.graphics.polygon("fill", poly)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.22)
        love.graphics.ellipse("fill", cx + (rMidA - rMidB) * 0.25, topY + span * 0.42, (rMidA + rMidB) * 0.38, span * 0.30)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.92)
        love.graphics.setLineWidth(2.4)
        love.graphics.polygon("line", poly)

        -- Curved motion streaks hugging the limb volume
        love.graphics.setColor(1, 1, 1, 0.55)
        love.graphics.setLineWidth(1.6)
        love.graphics.arc("line", "open", cx, topY + 4, span * 0.62, math.pi * 0.38, math.pi * 0.62)
        love.graphics.arc("line", "open", cx, topY + 4, span * 0.82, math.pi * 0.40, math.pi * 0.60)
    elseif shape == "body_mesh" then
        local cx = w * 0.5
        local poly = {
            cx - w * 0.18, h * 0.08,
            cx + w * 0.18, h * 0.08,
            cx + w * 0.40, h * 0.24,
            cx + w * 0.33, h * 0.52,
            cx + w * 0.43, h * 0.76,
            cx + w * 0.22, h * 0.92,
            cx - w * 0.22, h * 0.92,
            cx - w * 0.43, h * 0.76,
            cx - w * 0.33, h * 0.52,
            cx - w * 0.40, h * 0.24
        }
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.92)
        love.graphics.polygon("fill", poly)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.15)
        love.graphics.ellipse("fill", cx, h * 0.38, w * 0.24, h * 0.20)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.90)
        love.graphics.setLineWidth(2.2)
        love.graphics.polygon("line", poly)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.45)
        love.graphics.setLineWidth(1.5)
        love.graphics.line(cx, h * 0.14, cx, h * 0.86)
        love.graphics.line(cx - w * 0.24, h * 0.52, cx + w * 0.24, h * 0.52)
    elseif shape == "cloth_fabric" then
        local radius = 8
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.92)
        love.graphics.rectangle("fill", pad, pad, w - pad * 2, h - pad * 2, radius, radius)

        -- Subtle woven grid & diagonal thread pattern
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.18)
        love.graphics.setLineWidth(1)
        for gx = pad + 10, w - pad - 10, 14 do
            love.graphics.line(gx, pad + 4, gx, h - pad - 4)
        end
        for gy = pad + 10, h - pad - 10, 14 do
            love.graphics.line(pad + 4, gy, w - pad - 4, gy)
        end

        -- Top trim & stitched hem border
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.34)
        love.graphics.rectangle("fill", pad + 2, pad + 2, w - (pad + 2) * 2, 12, 4, 4)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.94)
        love.graphics.setLineWidth(2.2)
        love.graphics.rectangle("line", pad, pad, w - pad * 2, h - pad * 2, radius, radius)
    elseif shape == "hand_palm" then
        local cx, cy = w * 0.5, h * 0.5
        local r = math.min(w, h) * 0.5 - pad
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or 0.94)
        love.graphics.circle("fill", cx, cy, r)
        love.graphics.setColor(accent[1], accent[2], accent[3], 0.16)
        love.graphics.circle("fill", cx, cy - r * 0.14, r * 0.68)
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(2.2)
        love.graphics.circle("line", cx, cy, r)
    elseif shape == "hand_finger" then
        local isExt = (opts.state ~= "contracted")
        local fw = w - pad * 2
        local fh = h - pad * 2
        local rad = math.min(fw * 0.48, fh * 0.35)
        love.graphics.setColor(bg[1], bg[2], bg[3], bg[4] or (isExt and 0.95 or 0.88))
        love.graphics.rectangle("fill", pad, pad, fw, fh, rad, rad)
        if isExt then
            love.graphics.setColor(accent[1], accent[2], accent[3], 0.24)
            love.graphics.ellipse("fill", w * 0.5, pad + rad * 0.85, fw * 0.30, rad * 0.48)
            love.graphics.setColor(accent[1], accent[2], accent[3], 0.35)
            love.graphics.setLineWidth(1.4)
            love.graphics.line(pad + 4, h * 0.55, w - pad - 4, h * 0.55)
        else
            love.graphics.setColor(0.05, 0.08, 0.12, 0.38)
            love.graphics.rectangle("fill", pad + 2, pad + fh * 0.48, fw - 4, fh * 0.34, 4, 4)
            love.graphics.setColor(border[1], border[2], border[3], 0.55)
            love.graphics.setLineWidth(1.5)
            love.graphics.line(pad + 3, h * 0.46, w - pad - 3, h * 0.46)
        end
        love.graphics.setColor(border[1], border[2], border[3], border[4] or 0.95)
        love.graphics.setLineWidth(1.8)
        love.graphics.rectangle("line", pad, pad, fw, fh, rad, rad)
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

    -- Draw sprite key label cleanly at bottom, top, or center (skip for compact hand parts)
    if shape ~= "hand_palm" and shape ~= "hand_finger" then
        love.graphics.setFont(w >= 110 and cachedFont13 or cachedFont11)
        local labelY = h * 0.5 - 7
        if shape == "face" or shape == "cavity_back" or shape == "body_mesh" or shape == "cloth_fabric" then
            labelY = h - 22
        elseif shape == "cavity_front" then
            labelY = 8
        end
        love.graphics.setColor(0.05, 0.07, 0.10, 0.72)
        love.graphics.rectangle("fill", 8, labelY - 2, w - 16, 17, 4, 4)
        love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
        love.graphics.printf(tostring(key), 10, labelY, w - 20, "center")
    end

    love.graphics.pop()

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
