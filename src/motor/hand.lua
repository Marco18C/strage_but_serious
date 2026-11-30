local Spring = require("src.motor.spring")
local Assets = require("src.assets")

local Hand = {}
Hand.__index = Hand

local FINGER_ORDER = { "q", "w", "e", "r", "t" }
local FINGER_LABELS = { q = "Q", w = "W", e = "E", r = "R", t = "T" }
-- Pulgar (q) conserva su ángulo lateral (-0.66); los otros cuatro dedos apuntan hacia adelante (0.00)
local FINGER_ANGLES = {
    q = -0.66,
    w = 0.00,
    e = 0.00,
    r = 0.00,
    t = 0.00
}
local FINGER_LENGTHS = {
    q = 38,
    w = 48,
    e = 54,
    r = 49,
    t = 40
}
local FINGER_WIDTHS = {
    q = 18,
    w = 15,
    e = 16,
    r = 15,
    t = 13
}
local FINGER_BASE_OFFSETS = {
    q = { x = -22, y = 4 },
    w = { x = -15, y = -9 },
    e = { x = -5, y = -12 },
    r = { x = 6, y = -11 },
    t = { x = 16, y = -7 }
}
-- Offset configurable de la posición del círculo/punto de interacción cuando la mano está extendida
local EXTENDED_CONTACT_OFFSET = { x = 0, y = 35 }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function formatShortLabel(token)
    local s = tostring(token or "")
    local btn = s:match("^mouse(%d+)$")
    if btn then
        return "M" .. btn
    end
    if #s == 1 then
        return string.upper(s)
    end
    local map = {
        lshift = "LSH",
        rshift = "RSH",
        lctrl = "LCT",
        rctrl = "RCT",
        lalt = "LAL",
        ralt = "RAL",
        tab = "TAB",
        ["return"] = "ENT"
    }
    return map[s] or string.upper(string.sub(s, 1, 3))
end

local function normalizeList(list)
    local out = {}
    for _, v in ipairs(list) do
        out[v] = true
    end
    return out
end

local function angleToOctant(angle)
    local deg = math.deg(angle)
    if deg < 0 then
        deg = deg + 360
    end
    if deg >= 337.5 or deg < 22.5 then
        return "right", "right"
    elseif deg < 67.5 then
        return "down_right", (math.abs(math.cos(angle)) >= math.abs(math.sin(angle))) and "right" or "down"
    elseif deg < 112.5 then
        return "down", "down"
    elseif deg < 157.5 then
        return "down_left", (math.abs(math.cos(angle)) >= math.abs(math.sin(angle))) and "left" or "down"
    elseif deg < 202.5 then
        return "left", "left"
    elseif deg < 247.5 then
        return "up_left", (math.abs(math.cos(angle)) >= math.abs(math.sin(angle))) and "left" or "up"
    elseif deg < 292.5 then
        return "up", "up"
    else
        return "up_right", (math.abs(math.cos(angle)) >= math.abs(math.sin(angle))) and "right" or "up"
    end
end

function Hand.new(opts)
    opts = opts or {}
    local startX = opts.x or 640
    local startY = opts.y or 360

    local customAngles = opts.fingerAngles or {}
    local customTex = opts.fingerTextures or {}
    local fingers = {}
    for _, key in ipairs(FINGER_ORDER) do
        local fTex = customTex[key] or {}
        fingers[key] = {
            key = key,
            label = FINGER_LABELS[key],
            held = false,
            active = true,
            extension = 1,
            spring = Spring.new1D({
                value = 1,
                target = 1,
                k = opts.fingerK or 290,
                damping = opts.fingerDamping or 22,
                mass = 1,
                minValue = 0,
                maxValue = 1
            }),
            angle = (customAngles[key] ~= nil) and customAngles[key] or FINGER_ANGLES[key],
            length = FINGER_LENGTHS[key],
            width = FINGER_WIDTHS[key] or 15,
            baseOffset = FINGER_BASE_OFFSETS[key],
            textures = {
                extended = fTex.extended or ("hand_finger_" .. key .. "_extended"),
                contracted = fTex.contracted or ("hand_finger_" .. key .. "_contracted")
            },
            textureOpts = fTex.opts or nil
        }
    end

    local extOffCfg = type(opts.extendedContactOffset) == "table" and opts.extendedContactOffset or nil
    local extOffX = opts.extendedContactOffsetX
    if extOffX == nil and extOffCfg then
        extOffX = extOffCfg.x ~= nil and extOffCfg.x or extOffCfg[1]
    end
    local extOffY = opts.extendedContactOffsetY
    if extOffY == nil and extOffCfg then
        extOffY = extOffCfg.y ~= nil and extOffCfg.y or extOffCfg[2]
    end

    local self = setmetatable({
        x = startX,
        y = startY,
        rawX = startX,
        rawY = startY,
        prevX = startX,
        prevY = startY,
        vx = 0,
        vy = 0,
        speed = 0,
        dirX = 0,
        dirY = 0,
        angle = 0,
        direction = "none",
        cardinalDirection = "none",
        speedDeadzone = opts.speedDeadzone or 25,
        velSmoothing = opts.velSmoothing or 18,
        isConstrained = false,
        returningFromConstraint = false,
        returnSpeed = opts.returnSpeed or 24,
        constraintInfo = nil,
        spaceHeld = false,
        zSpring = Spring.new1D({
            value = 0,
            target = 0,
            k = opts.zK or 260,
            damping = opts.zDamping or 22,
            mass = 1,
            minValue = 0,
            maxValue = 1
        }),
        contactThreshold = opts.contactThreshold or 0.55,
        inContact = false,
        justPressedContact = false,
        justReleasedContact = false,
        contactTime = 0,
        fullHandMinClosed = opts.fullHandMinClosed or #FINGER_ORDER,
        fullHandGrabbing = false,
        justStartedFullHandGrab = false,
        justReleasedFullHandGrab = false,
        fingers = fingers,
        fingerOrder = FINGER_ORDER,
        fingerBindings = {},
        inputToFinger = {},
        mouseButtonHeld = false,
        palmSpriteKey = opts.palmSpriteKey or opts.handSpriteKey or "hand_palm",
        palmSpriteOpts = opts.palmSpriteOpts or opts.handSpriteOpts or nil,
        palmWidth = opts.palmWidth or 52,
        palmHeight = opts.palmHeight or 52,
        palmOffsetX = opts.palmOffsetX or 0,
        palmOffsetY = opts.palmOffsetY or 8,
        extendedContactOffsetX = (extOffX ~= nil) and extOffX or EXTENDED_CONTACT_OFFSET.x,
        extendedContactOffsetY = (extOffY ~= nil) and extOffY or EXTENDED_CONTACT_OFFSET.y
    }, Hand)
    self:setFingerBindings(opts.fingerBindings or FINGER_ORDER)
    return self
end

function Hand:setPalmTexture(spriteKey, spriteOpts, width, height)
    if spriteKey ~= nil then
        self.palmSpriteKey = spriteKey
    end
    if spriteOpts ~= nil then
        self.palmSpriteOpts = spriteOpts
    end
    if width ~= nil then
        self.palmWidth = math.max(8, width)
    end
    if height ~= nil then
        self.palmHeight = math.max(8, height)
    end
    return self
end

function Hand:setFingerTextures(key, extendedKey, contractedKey, opts)
    local f = self.fingers[key]
    if not f and self.inputToFinger[key] then
        f = self.fingers[self.inputToFinger[key]]
    end
    if not f then
        return self
    end
    if extendedKey ~= nil then
        f.textures.extended = extendedKey
    end
    if contractedKey ~= nil then
        f.textures.contracted = contractedKey
    end
    if opts ~= nil then
        f.textureOpts = opts
    end
    return self
end

function Hand:getFingerTextureKey(key)
    local f = self.fingers[key]
    if not f and self.inputToFinger[key] then
        f = self.fingers[self.inputToFinger[key]]
    end
    if not f then
        return nil
    end
    return f.active and f.textures.extended or f.textures.contracted
end

function Hand:setFingerAngle(key, angleRad)
    local f = self.fingers[key]
    if not f and self.inputToFinger[key] then
        f = self.fingers[self.inputToFinger[key]]
    end
    if f and angleRad ~= nil then
        f.angle = angleRad
    end
    return self
end

function Hand:setPosition(vx, vy)
    if vx ~= nil then
        self.rawX = vx
        if not self.isConstrained and not self.returningFromConstraint then
            self.x = vx
        end
    end
    if vy ~= nil then
        self.rawY = vy
        if not self.isConstrained and not self.returningFromConstraint then
            self.y = vy
        end
    end
    return self
end

function Hand:getPosition()
    return self.x, self.y
end

function Hand:getRawPosition()
    return self.rawX, self.rawY
end

function Hand:getContactOffset()
    local cx, cy = self:getContactPoint()
    return cx - self.x, cy - self.y
end

function Hand:getRawContactPoint()
    local offX, offY = self:getContactOffset()
    return self.rawX + offX, self.rawY + offY
end

function Hand:setExtendedContactOffset(ox, oy)
    if type(ox) == "table" and oy == nil then
        local tx = ox.x ~= nil and ox.x or ox[1]
        local ty = ox.y ~= nil and ox.y or ox[2]
        if tx ~= nil then
            self.extendedContactOffsetX = tx
        end
        if ty ~= nil then
            self.extendedContactOffsetY = ty
        end
        return self
    end
    if ox ~= nil then
        self.extendedContactOffsetX = ox
    end
    if oy ~= nil then
        self.extendedContactOffsetY = oy
    end
    return self
end

function Hand:getExtendedContactOffset()
    return self.extendedContactOffsetX or 0, self.extendedContactOffsetY or 0
end

function Hand:applyConstraintPosition(palmX, palmY, info)
    self.x = palmX
    self.y = palmY
    self.isConstrained = true
    self.returningFromConstraint = false
    self.constraintInfo = info
    return self
end

function Hand:clearConstraint()
    if self.isConstrained then
        self.isConstrained = false
        self.constraintInfo = nil
        self.returningFromConstraint = true
    end
    return self
end

function Hand:isPositionConstrained()
    return self.isConstrained, self.constraintInfo
end

function Hand:getVelocity()
    return self.vx, self.vy, self.speed
end

function Hand:setFingerBindings(list)
    local bindings = list or FINGER_ORDER
    self.fingerBindings = {}
    self.inputToFinger = {}

    for idx, canonicalId in ipairs(self.fingerOrder) do
        local token = bindings[idx] or canonicalId
        self.fingerBindings[canonicalId] = token
        self.inputToFinger[token] = canonicalId
        local f = self.fingers[canonicalId]
        if f then
            f.label = formatShortLabel(token)
            f.held = false
            f.active = true
            f.extension = 1
            f.spring:setTarget(1)
        end
    end
    return self
end

function Hand:getFingerBindings()
    local out = {}
    for _, canonicalId in ipairs(self.fingerOrder) do
        out[#out + 1] = self.fingerBindings[canonicalId] or canonicalId
    end
    return out
end

function Hand:getFingerDisplayLabels()
    local out = {}
    for _, canonicalId in ipairs(self.fingerOrder) do
        local f = self.fingers[canonicalId]
        out[#out + 1] = f and f.label or string.upper(canonicalId)
    end
    return out
end

function Hand:getActiveBoundInputs()
    local out = {}
    for _, canonicalId in ipairs(self.fingerOrder) do
        local f = self.fingers[canonicalId]
        if f and f.active then
            out[#out + 1] = f.label
        end
    end
    return out
end

function Hand:keypressed(key)
    if key == "space" then
        self.spaceHeld = true
        self.zSpring:setTarget(1)
        return true
    end
    local fingerId = self.inputToFinger[key] or (self.fingers[key] and not self.fingerBindings[key] and key) or nil
    local f = fingerId and self.fingers[fingerId] or nil
    if f then
        f.held = true
        f.spring:setTarget(0)
        return true
    end
    return false
end

function Hand:keyreleased(key)
    if key == "space" then
        self.spaceHeld = false
        self.zSpring:setTarget(0)
        return true
    end
    local fingerId = self.inputToFinger[key] or (self.fingers[key] and not self.fingerBindings[key] and key) or nil
    local f = fingerId and self.fingers[fingerId] or nil
    if f then
        f.held = false
        f.spring:setTarget(1)
        return true
    end
    return false
end

function Hand:mousepressed(vx, vy, button)
    if vx and vy then
        self:setPosition(vx, vy)
    end
    if button == 1 then
        self.mouseButtonHeld = true
    end
    local token = "mouse" .. tostring(button)
    local fingerId = self.inputToFinger[token]
    local f = fingerId and self.fingers[fingerId] or nil
    if f then
        f.held = true
        f.spring:setTarget(0)
        return true
    end
    return false
end

function Hand:mousereleased(vx, vy, button)
    if vx and vy then
        self:setPosition(vx, vy)
    end
    if button == 1 then
        self.mouseButtonHeld = false
    end
    local token = "mouse" .. tostring(button)
    local fingerId = self.inputToFinger[token]
    local f = fingerId and self.fingers[fingerId] or nil
    if f then
        f.held = false
        f.spring:setTarget(1)
        return true
    end
    return false
end

function Hand:updateControls(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        self.justPressedContact = false
        self.justReleasedContact = false
        self.justStartedFullHandGrab = false
        self.justReleasedFullHandGrab = false
        return
    end

    local prevContact = self.inContact
    local prevFullHandGrab = self.fullHandGrabbing
    local z = self.zSpring:update(clamped)
    self.inContact = (z >= self.contactThreshold)
    self.justPressedContact = (not prevContact) and self.inContact
    self.justReleasedContact = prevContact and (not self.inContact)

    if self.inContact then
        self.contactTime = self.contactTime + clamped
    else
        self.contactTime = 0
    end

    for _, key in ipairs(self.fingerOrder) do
        local f = self.fingers[key]
        f.extension = f.spring:update(clamped)
        f.active = (not f.held) and (f.extension >= 0.48)
    end

    local nowFullHandGrab = self:isFullHandGrabbing(self.fullHandMinClosed)
    self.fullHandGrabbing = nowFullHandGrab
    self.justStartedFullHandGrab = (not prevFullHandGrab) and nowFullHandGrab
    self.justReleasedFullHandGrab = prevFullHandGrab and (not nowFullHandGrab)
end

function Hand:updateKinematics(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    if not self.isConstrained then
        if self.returningFromConstraint then
            local dx = self.rawX - self.x
            local dy = self.rawY - self.y
            if (dx * dx + dy * dy) <= 2.25 then
                self.x = self.rawX
                self.y = self.rawY
                self.returningFromConstraint = false
            else
                local alpha = clamp(clamped * self.returnSpeed, 0, 1)
                self.x = self.x + dx * alpha
                self.y = self.y + dy * alpha
            end
        else
            self.x = self.rawX
            self.y = self.rawY
        end
    end

    local rawVx = (self.x - self.prevX) / clamped
    local rawVy = (self.y - self.prevY) / clamped
    self.prevX = self.x
    self.prevY = self.y

    local blend = clamp(clamped * self.velSmoothing, 0, 1)
    self.vx = self.vx + (rawVx - self.vx) * blend
    self.vy = self.vy + (rawVy - self.vy) * blend
    self.speed = math.sqrt(self.vx * self.vx + self.vy * self.vy)

    if self.speed >= self.speedDeadzone then
        self.dirX = self.vx / self.speed
        self.dirY = self.vy / self.speed
        self.angle = math.atan2(self.dirY, self.dirX)
        self.direction, self.cardinalDirection = angleToOctant(self.angle)
    else
        self.dirX = 0
        self.dirY = 0
        self.direction = "none"
        self.cardinalDirection = "none"
    end
end

function Hand:update(dt)
    self:updateControls(dt)
    self:updateKinematics(dt)
end

function Hand:isInContact()
    return self.inContact
end

function Hand:getDepth()
    return self.zSpring:getValue()
end

function Hand:isFingerActive(key)
    local f = self.fingers[key]
    if not f and self.inputToFinger[key] then
        f = self.fingers[self.inputToFinger[key]]
    end
    return f ~= nil and f.active
end

function Hand:isFingerExtended(key)
    return self:isFingerActive(key)
end

function Hand:isFingerContracted(key)
    local f = self.fingers[key]
    if not f and self.inputToFinger[key] then
        f = self.fingers[self.inputToFinger[key]]
    end
    return f ~= nil and (not f.active)
end

function Hand:getExtendedCount()
    local count = 0
    for _, key in ipairs(self.fingerOrder) do
        if self.fingers[key].active then
            count = count + 1
        end
    end
    return count
end

function Hand:getClosedCount()
    return #self.fingerOrder - self:getExtendedCount()
end

function Hand:isFullHandClosed(minClosedFingers)
    local req = minClosedFingers or self.fullHandMinClosed or #self.fingerOrder
    return self:getClosedCount() >= req
end

function Hand:isFullHandGrabbing(minClosedFingers)
    if (not self.inContact) or self.isConstrained then
        return false
    end
    return self:isFullHandClosed(minClosedFingers)
end

function Hand:isMouseButtonHeld()
    return self.mouseButtonHeld == true
end

function Hand:getPalmRadius()
    return math.max(self.palmWidth or 52, self.palmHeight or 52) * 0.5
end

function Hand:getGrabPoint()
    if self:getClosedCount() >= 3 then
        return self.x, self.y
    end
    return self:getContactPoint()
end

function Hand:getActiveFingers()
    local list = {}
    for _, key in ipairs(self.fingerOrder) do
        if self.fingers[key].active then
            list[#list + 1] = key
        end
    end
    return list
end

function Hand:getActiveFingerSet()
    local set = {}
    for _, key in ipairs(self.fingerOrder) do
        if self.fingers[key].active then
            set[key] = true
        end
    end
    return set
end

function Hand:getDirection()
    return self.direction, self.cardinalDirection, self.dirX, self.dirY, self.angle
end

function Hand:matchesDirection(filter)
    if filter == nil or filter == "any" then
        return true
    end
    if self.direction == "none" then
        return false
    end

    local fType = type(filter)
    if fType == "string" then
        if filter == "horizontal" then
            return self.cardinalDirection == "left" or self.cardinalDirection == "right"
        elseif filter == "vertical" then
            return self.cardinalDirection == "up" or self.cardinalDirection == "down"
        end
        return self.direction == filter or self.cardinalDirection == filter
    elseif fType == "table" then
        if filter.x ~= nil and filter.y ~= nil then
            local len = math.sqrt(filter.x * filter.x + filter.y * filter.y)
            if len <= 1e-5 then
                return true
            end
            local nx, ny = filter.x / len, filter.y / len
            local dot = self.dirX * nx + self.dirY * ny
            return dot >= (filter.minDot or 0.5)
        end
        local allowed = normalizeList(filter)
        if allowed["horizontal"] and (self.cardinalDirection == "left" or self.cardinalDirection == "right") then
            return true
        end
        if allowed["vertical"] and (self.cardinalDirection == "up" or self.cardinalDirection == "down") then
            return true
        end
        return allowed[self.direction] == true or allowed[self.cardinalDirection] == true
    end

    return false
end

function Hand:getFingerTip(key)
    local f = self.fingers[key]
    if not f then
        return self.x, self.y
    end
    local reach = 14 + f.length * f.extension
    local bx = self.x + f.baseOffset.x
    local by = self.y + f.baseOffset.y
    local tx = bx + math.sin(f.angle) * reach
    local ty = by - math.cos(f.angle) * reach
    return tx, ty, bx, by
end

function Hand:getContactPoint()
    local sumX, sumY, count = 0, 0, 0
    for _, key in ipairs(self.fingerOrder) do
        local f = self.fingers[key]
        if f.active then
            local tx, ty = self:getFingerTip(key)
            sumX = sumX + tx
            sumY = sumY + ty
            count = count + 1
        end
    end
    if count > 0 then
        return (sumX / count) + (self.extendedContactOffsetX or 0),
            (sumY / count) + (self.extendedContactOffsetY or 0)
    end
    return self.x, self.y
end

function Hand:draw(debugMode)
    local z = self:getDepth()
    local liftScale = 1.0 - z * 0.12
    local shadowOffset = (1.0 - z) * 18 + 3
    local shadowAlpha = 0.22 + z * 0.24
    local cx, cy = self:getContactPoint()

    -- Drop shadow indicating Z elevation
    love.graphics.setColor(0.02, 0.03, 0.06, shadowAlpha)
    love.graphics.ellipse("fill", self.x + shadowOffset * 0.5, self.y + shadowOffset, 28 * liftScale, 20 * liftScale)

    -- Active contact ring at effective contact point (debug only)
    if debugMode then
        if self.inContact then
            if self:isFullHandClosed() then
                love.graphics.setColor(0.98, 0.78, 0.34, 0.24)
                love.graphics.circle("fill", self.x, self.y, self:getPalmRadius())
                love.graphics.setColor(1.0, 0.84, 0.42, 0.92)
                love.graphics.setLineWidth(2)
                love.graphics.circle("line", self.x, self.y, self:getPalmRadius())
            else
                love.graphics.setColor(0.32, 0.92, 0.72, 0.26)
                love.graphics.circle("fill", cx, cy, 18)
                love.graphics.setColor(0.32, 0.95, 0.75, 0.92)
                love.graphics.setLineWidth(2)
                love.graphics.circle("line", cx, cy, 18)
            end
        else
            love.graphics.setColor(0.55, 0.75, 0.95, 0.30)
            love.graphics.setLineWidth(1.5)
            love.graphics.circle("line", cx, cy, 12)
        end
    end

    -- Draw 5 spring-articulated fingers using per-finger extended/contracted loadable textures
    for _, key in ipairs(self.fingerOrder) do
        local f = self.fingers[key]
        local tx, ty, bx, by = self:getFingerTip(key)
        local isExt = f.active
        local reach = 14 + f.length * f.extension
        local targetW = (f.width or 15) * liftScale
        local targetH = math.max(16, (reach + 6) * liftScale)
        local texKey = isExt and f.textures.extended or f.textures.contracted
        local baseW = math.max(12, math.floor((f.width or 15) + 0.5))
        local baseH = math.max(18, math.floor((isExt and (f.length + 18) or 26) + 0.5))

        local drawable = Assets.get(texKey, baseW, baseH, f.textureOpts or {
            shape = "hand_finger",
            state = isExt and "extended" or "contracted",
            bgTag = isExt and "ext" or "con",
            bgColor = isExt and { 0.42, 0.78, 0.98, 0.96 } or { 0.34, 0.42, 0.54, 0.90 },
            borderColor = isExt and { 0.74, 0.92, 1.0, 0.96 } or { 0.50, 0.60, 0.74, 0.92 },
            accentColor = { 0.72, 0.96, 1.0, 0.95 }
        })
        local dw, dh = drawable:getDimensions()

        if isExt and self.inContact then
            love.graphics.setColor(0.76, 1.0, 0.92, 1)
        elseif isExt then
            love.graphics.setColor(1, 1, 1, 1)
        else
            love.graphics.setColor(0.88, 0.92, 0.98, 0.94)
        end
        love.graphics.draw(
            drawable,
            bx,
            by,
            f.angle,
            targetW / dw,
            targetH / dh,
            dw * 0.5,
            dh
        )

        -- Key badge near tip
        love.graphics.setColor(0.95, 0.98, 1.0, isExt and 1.0 or 0.6)
        love.graphics.print(f.label, tx - 4, ty - 20)
    end

    -- Palm body using loadable hand texture
    love.graphics.push()
    love.graphics.translate(self.x, self.y)
    love.graphics.scale(liftScale, liftScale)

    local palmDrawable = Assets.get(self.palmSpriteKey, self.palmWidth, self.palmHeight, self.palmSpriteOpts or {
        shape = "hand_palm",
        bgColor = { 0.20, 0.27, 0.38, 0.92 },
        borderColor = { 0.56, 0.76, 0.98, 0.94 },
        accentColor = { 0.45, 0.84, 1.0, 0.92 }
    })
    local pdw, pdh = palmDrawable:getDimensions()
    if self.inContact then
        love.graphics.setColor(0.78, 1.0, 0.94, 1)
    else
        love.graphics.setColor(1, 1, 1, 1)
    end
    love.graphics.draw(
        palmDrawable,
        self.palmOffsetX,
        self.palmOffsetY,
        0,
        self.palmWidth / pdw,
        self.palmHeight / pdh,
        pdw * 0.5,
        pdh * 0.5
    )

    -- Z depth indicator bar inside palm
    love.graphics.setColor(0.08, 0.11, 0.16, 0.85)
    love.graphics.rectangle("fill", -12, 4, 24, 7, 3, 3)
    love.graphics.setColor(self.inContact and { 0.35, 0.95, 0.74, 0.95 } or { 0.45, 0.76, 1.0, 0.85 })
    love.graphics.rectangle("fill", -11, 5, 22 * z, 5, 2, 2)
    love.graphics.pop()

    if debugMode then
        if self.isConstrained then
            love.graphics.setColor(0.98, 0.56, 0.34, 0.65)
            love.graphics.setLineWidth(1.5)
            love.graphics.line(self.x, self.y, self.rawX, self.rawY)
            love.graphics.circle("line", self.rawX, self.rawY, 10)
        end
        if self.speed > 5 then
            local vxScaled = clamp(self.vx * 0.12, -90, 90)
            local vyScaled = clamp(self.vy * 0.12, -90, 90)
            love.graphics.setColor(1.0, 0.78, 0.30, 0.9)
            love.graphics.setLineWidth(2)
            love.graphics.line(cx, cy, cx + vxScaled, cy + vyScaled)
            love.graphics.circle("fill", cx + vxScaled, cy + vyScaled, 3.5)
        end
    end
end

return Hand
