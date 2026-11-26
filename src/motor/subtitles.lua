local Subtitles = {}
Subtitles.__index = Subtitles

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Subtitles.new(opts)
    opts = opts or {}
    local self = setmetatable({
        queue = {},
        current = nil,
        fadeDuration = opts.fadeDuration or 0.28,
        fontSpeaker = love.graphics.newFont(15),
        fontText = love.graphics.newFont(17),
        fontHintTitle = love.graphics.newFont(13),
        fontHintItem = love.graphics.newFont(13),
        mouseTravel = 0,
        hints = {
            {
                id = "mouse",
                keyLabel = "Ratón",
                desc = "Mover el puntero de la mano",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            },
            {
                id = "space",
                keyLabel = "Espacio",
                desc = "Bajar al plano de contacto (Eje Z)",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            },
            {
                id = "fingers",
                keyLabel = "Q W E R T",
                desc = "Mantener para contraer cada dedo",
                used = false,
                alpha = 1.0,
                holdTimer = 0.75
            }
        }
    }, Subtitles)
    return self
end

function Subtitles:push(speaker, text, duration, opts)
    if not text or text == "" then
        return self
    end
    opts = opts or {}
    local item = {
        speaker = speaker or "Sistema",
        text = text,
        duration = math.max(0.8, duration or 3.5),
        elapsed = 0,
        accentColor = opts.accentColor or { 0.42, 0.80, 1.0 }
    }
    if not self.current then
        self.current = item
    else
        self.queue[#self.queue + 1] = item
    end
    return self
end

function Subtitles:sayNow(speaker, text, duration, opts)
    if not text or text == "" then
        return self
    end
    opts = opts or {}
    self.queue = {}
    self.current = {
        speaker = speaker or "Sistema",
        text = text,
        duration = math.max(0.8, duration or 3.5),
        elapsed = 0,
        accentColor = opts.accentColor or { 0.42, 0.80, 1.0 }
    }
    return self
end

function Subtitles:clear()
    self.queue = {}
    self.current = nil
    return self
end

function Subtitles:setFingerHintLabel(label)
    for _, hint in ipairs(self.hints) do
        if hint.id == "fingers" then
            hint.keyLabel = label or "Q W E R T"
            break
        end
    end
    return self
end

function Subtitles:notifyControlUsed(id)
    for _, hint in ipairs(self.hints) do
        if hint.id == id and not hint.used then
            hint.used = true
            break
        end
    end
    return self
end

function Subtitles:notifyMouseMoved(distance)
    self.mouseTravel = self.mouseTravel + (distance or 0)
    if self.mouseTravel >= 45 then
        self:notifyControlUsed("mouse")
    end
    return self
end

function Subtitles:getCurrent()
    return self.current
end

function Subtitles:getQueueLength()
    return #self.queue + (self.current and 1 or 0)
end

function Subtitles:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    if self.current then
        self.current.elapsed = self.current.elapsed + clamped
        if self.current.elapsed >= self.current.duration then
            if #self.queue > 0 then
                self.current = table.remove(self.queue, 1)
            else
                self.current = nil
            end
        end
    end

    for _, hint in ipairs(self.hints) do
        if hint.used and hint.alpha > 0 then
            if hint.holdTimer > 0 then
                hint.holdTimer = hint.holdTimer - clamped
            else
                hint.alpha = math.max(0, hint.alpha - clamped * 1.45)
            end
        end
    end
end

function Subtitles:drawHints(x, y)
    local visibleCount = 0
    local maxAlpha = 0
    for _, hint in ipairs(self.hints) do
        if hint.alpha > 0.01 then
            visibleCount = visibleCount + 1
            if hint.alpha > maxAlpha then
                maxAlpha = hint.alpha
            end
        end
    end
    if visibleCount == 0 then
        return
    end

    local bx = x or 24
    local by = y or 22
    local boxW = 344
    local rowH = 26
    local headerH = 28
    local boxH = headerH + visibleCount * rowH + 10

    love.graphics.setColor(0.06, 0.08, 0.12, 0.78 * maxAlpha)
    love.graphics.rectangle("fill", bx, by, boxW, boxH, 10, 10)
    love.graphics.setColor(0.36, 0.56, 0.78, 0.55 * maxAlpha)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", bx, by, boxW, boxH, 10, 10)

    love.graphics.setFont(self.fontHintTitle)
    love.graphics.setColor(0.75, 0.88, 1.0, 0.92 * maxAlpha)
    love.graphics.print("Controles iniciales (se ocultan al usar)", bx + 12, by + 8)

    local cy = by + headerH + 2
    love.graphics.setFont(self.fontHintItem)
    for _, hint in ipairs(self.hints) do
        if hint.alpha > 0.01 then
            local a = hint.alpha
            local badgeColor = hint.used and { 0.25, 0.78, 0.52 } or { 0.30, 0.56, 0.88 }
            love.graphics.setColor(badgeColor[1], badgeColor[2], badgeColor[3], 0.28 * a)
            love.graphics.rectangle("fill", bx + 12, cy, 86, 20, 5, 5)
            love.graphics.setColor(badgeColor[1], badgeColor[2], badgeColor[3], 0.85 * a)
            love.graphics.rectangle("line", bx + 12, cy, 86, 20, 5, 5)

            love.graphics.setColor(0.95, 0.98, 1.0, a)
            love.graphics.printf(hint.keyLabel, bx + 12, cy + 3, 86, "center")

            local textColor = hint.used and { 0.55, 0.95, 0.72 } or { 0.86, 0.90, 0.96 }
            love.graphics.setColor(textColor[1], textColor[2], textColor[3], a)
            love.graphics.print(hint.used and (hint.desc .. " [OK]") or hint.desc, bx + 108, cy + 3)

            cy = cy + rowH
        end
    end
end

function Subtitles:drawSubtitleBox(virtualW, virtualH)
    if not self.current then
        return
    end

    local vw = virtualW or 1280
    local vh = virtualH or 720
    local sub = self.current
    local fade = self.fadeDuration
    local alpha = 1.0

    if sub.elapsed < fade then
        alpha = clamp(sub.elapsed / fade, 0, 1)
    elseif sub.duration - sub.elapsed < fade then
        alpha = clamp((sub.duration - sub.elapsed) / fade, 0, 1)
    end

    local boxW = 780
    local boxH = 74
    local bx = (vw - boxW) * 0.5
    local by = vh - boxH - 54
    local accent = sub.accentColor

    love.graphics.setColor(0.05, 0.07, 0.11, 0.86 * alpha)
    love.graphics.rectangle("fill", bx, by, boxW, boxH, 12, 12)

    love.graphics.setColor(accent[1], accent[2], accent[3], 0.72 * alpha)
    love.graphics.setLineWidth(1.8)
    love.graphics.rectangle("line", bx, by, boxW, boxH, 12, 12)

    -- Left accent bar
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.9 * alpha)
    love.graphics.rectangle("fill", bx + 10, by + 12, 4, boxH - 24, 2, 2)

    love.graphics.setFont(self.fontSpeaker)
    love.graphics.setColor(accent[1], accent[2], accent[3], 0.98 * alpha)
    love.graphics.print(sub.speaker, bx + 24, by + 11)

    love.graphics.setFont(self.fontText)
    love.graphics.setColor(0.95, 0.97, 1.0, 0.96 * alpha)
    love.graphics.printf(sub.text, bx + 24, by + 35, boxW - 44, "left")
end

function Subtitles:draw(virtualW, virtualH)
    self:drawHints(24, 22)
    self:drawSubtitleBox(virtualW, virtualH)
end

return Subtitles
