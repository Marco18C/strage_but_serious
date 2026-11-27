local Spring = require("src.motor.spring")
local Assets = require("src.assets")

local Entity = {}
Entity.__index = Entity

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Entity.new(opts)
    opts = opts or {}
    local bx = opts.x or opts.baseX or 640
    local by = opts.y or opts.baseY or 360

    local self = setmetatable({
        name = opts.name or "Entidad",
        baseX = bx,
        baseY = by,
        width = opts.width or 260,
        height = opts.height or 270,
        zIndex = opts.zIndex or 0,
        bodyColor = opts.bodyColor or { 0.15, 0.21, 0.31, 0.96 },
        borderColor = opts.borderColor or { 0.44, 0.72, 0.98, 0.92 },
        bodyMesh = opts.bodyMesh or nil,
        bodySpring = Spring.new({
            x = bx,
            y = by,
            targetX = bx,
            targetY = by,
            k = opts.k or 150,
            damping = opts.damping or 13,
            mass = opts.mass or 1.4,
            maxOffset = opts.maxOffset or 80
        }),
        breathAmpX = opts.breathAmpX or 0,
        breathAmpY = opts.breathAmpY or 4.5,
        breathSpeed = opts.breathSpeed or 1.8,
        breathTime = 0,

        -- Finite State Machine
        states = {},
        stateOrder = {},
        currentState = nil,
        previousState = nil,
        stateTime = 0,
        hooks = {
            onEnterState = {},
            onUpdateState = {},
            onExitState = {}
        },

        -- Meters & variables
        meters = {},
        vars = {},

        -- Attached parts
        parts = {},
        partsById = {},

        -- Image-based face system
        face = {
            offsetX = 0,
            offsetY = -92,
            width = 196,
            height = 124,
            scaleX = 1,
            scaleY = 1,
            zIndex = 20,
            anchorPartId = nil,
            spring = Spring.new({
                x = 0,
                y = 0,
                targetX = 0,
                targetY = 0,
                k = 220,
                damping = 15,
                mass = 0.8,
                maxOffset = 28
            }),
            expressions = {},
            baseExpr = nil,
            baseFrameIndex = 1,
            baseFrameTimer = 0,
            reactions = {},
            reactionSeq = 0,
            shakeTime = 0
        }
    }, Entity)

    return self
end

function Entity:getRestPosition()
    return self.baseX, self.baseY
end

function Entity:getWorldPosition()
    return self.bodySpring:getPosition()
end

function Entity:setBasePosition(bx, by)
    if bx ~= nil then self.baseX = bx end
    if by ~= nil then self.baseY = by end
    return self
end

function Entity:impulse(ix, iy)
    self.bodySpring:impulse(ix, iy)
    return self
end

-- State Machine API
function Entity:addState(name, config)
    config = config or {}
    if not self.states[name] then
        self.stateOrder[#self.stateOrder + 1] = name
    end
    self.states[name] = {
        name = name,
        face = config.face,
        onEnter = config.onEnter,
        onUpdate = config.onUpdate,
        onExit = config.onExit,
        transitions = config.transitions or {}
    }
    if not self.currentState and config.initial then
        self:setState(name)
    end
    return self
end

function Entity:onEnterState(fn)
    if type(fn) == "function" then
        self.hooks.onEnterState[#self.hooks.onEnterState + 1] = fn
    end
    return self
end

function Entity:onUpdateState(fn)
    if type(fn) == "function" then
        self.hooks.onUpdateState[#self.hooks.onUpdateState + 1] = fn
    end
    return self
end

function Entity:onExitState(fn)
    if type(fn) == "function" then
        self.hooks.onExitState[#self.hooks.onExitState + 1] = fn
    end
    return self
end

function Entity:setState(name, data)
    local nextDef = self.states[name]
    if not nextDef then
        return false
    end
    if self.currentState == name then
        return false
    end

    local prevName = self.currentState
    if prevName and self.states[prevName] then
        local prevDef = self.states[prevName]
        if prevDef.onExit then
            prevDef.onExit(self, name, data)
        end
        for _, fn in ipairs(self.hooks.onExitState) do
            fn(self, prevName, name, data)
        end
    end

    self.previousState = prevName
    self.currentState = name
    self.stateTime = 0

    if nextDef.face then
        self:setFace(nextDef.face)
    end

    if nextDef.onEnter then
        nextDef.onEnter(self, prevName, data)
    end
    for _, fn in ipairs(self.hooks.onEnterState) do
        fn(self, name, prevName, data)
    end

    return true
end

function Entity:getState()
    return self.currentState, self.stateTime
end

function Entity:getPreviousState()
    return self.previousState
end

-- Meters & Generic Variables
function Entity:defineMeter(name, initial, minVal, maxVal, decayRate)
    local lo = minVal or 0
    local hi = maxVal or 100
    self.meters[name] = {
        value = clamp(initial or lo, lo, hi),
        min = lo,
        max = hi,
        decay = decayRate or 0
    }
    return self
end

function Entity:getMeter(name)
    local m = self.meters[name]
    return m and m.value or 0
end

function Entity:getMeterNormalized(name)
    local m = self.meters[name]
    if not m or m.max <= m.min then
        return 0
    end
    return (m.value - m.min) / (m.max - m.min)
end

function Entity:setMeter(name, value)
    local m = self.meters[name]
    if not m then
        self:defineMeter(name, value, 0, 100, 0)
        return self
    end
    m.value = clamp(value, m.min, m.max)
    return self
end

function Entity:addMeter(name, delta)
    local m = self.meters[name]
    if not m then
        self:defineMeter(name, delta, 0, 100, 0)
        return 0
    end
    m.value = clamp(m.value + (delta or 0), m.min, m.max)
    return m.value
end

function Entity:getMeters()
    local out = {}
    for k, m in pairs(self.meters) do
        out[k] = m.value
    end
    return out
end

function Entity:setVar(key, val)
    self.vars[key] = val
    return self
end

function Entity:getVar(key, default)
    local val = self.vars[key]
    if val == nil then
        return default
    end
    return val
end

-- Parts Registry
function Entity:addPart(part)
    if not part or not part.id then
        return nil
    end
    if self.partsById[part.id] then
        self:removePart(part.id)
    end
    self.parts[#self.parts + 1] = part
    self.partsById[part.id] = part
    return part
end

function Entity:removePart(id)
    local target = self.partsById[id]
    if not target then
        return false
    end
    self.partsById[id] = nil
    for i = #self.parts, 1, -1 do
        if self.parts[i] == target then
            table.remove(self.parts, i)
            break
        end
    end
    return true
end

function Entity:getPart(id)
    return self.partsById[id]
end

function Entity:getAllParts()
    return self.parts
end

-- Image-Based Face System
function Entity:configureFace(opts)
    opts = opts or {}
    local f = self.face
    if opts.offsetX ~= nil then f.offsetX = opts.offsetX end
    if opts.offsetY ~= nil then f.offsetY = opts.offsetY end
    if opts.width ~= nil then f.width = opts.width end
    if opts.height ~= nil then f.height = opts.height end
    if opts.scaleX ~= nil then f.scaleX = opts.scaleX end
    if opts.scaleY ~= nil then f.scaleY = opts.scaleY end
    if opts.zIndex ~= nil then f.zIndex = opts.zIndex end
    if opts.anchorPartId ~= nil then f.anchorPartId = opts.anchorPartId end
    if opts.k ~= nil or opts.damping ~= nil or opts.mass ~= nil then
        f.spring:setParams(opts.k, opts.damping, opts.mass)
    end
    return self
end

function Entity:registerExpression(exprKey, def)
    def = def or {}
    local frames = def.frames
    if type(frames) == "string" then
        frames = { frames }
    elseif type(frames) ~= "table" or #frames == 0 then
        frames = { "face_" .. tostring(exprKey) }
    end

    self.face.expressions[exprKey] = {
        frames = frames,
        frameDuration = def.frameDuration or 0.32,
        loop = (def.loop ~= false),
        shake = def.shake or 0,
        placeholderOpts = def.placeholderOpts or {
            shape = "face",
            mood = def.mood or exprKey
        }
    }

    if not self.face.baseExpr then
        self:setFace(exprKey)
    end
    return self
end

function Entity:setFace(exprKey, duration, priority)
    local f = self.face
    if not f.expressions[exprKey] then
        return false
    end

    if duration and duration > 0 then
        local prio = priority or 1
        f.reactionSeq = f.reactionSeq + 1
        -- Update existing reaction of same key or add a new entry
        for _, r in ipairs(f.reactions) do
            if r.key == exprKey then
                r.remaining = duration
                r.priority = prio
                r.order = f.reactionSeq
                r.frameIndex = 1
                r.frameTimer = 0
                return true
            end
        end
        f.reactions[#f.reactions + 1] = {
            key = exprKey,
            remaining = duration,
            priority = prio,
            order = f.reactionSeq,
            frameIndex = 1,
            frameTimer = 0
        }
        return true
    end

    if f.baseExpr ~= exprKey then
        f.baseExpr = exprKey
        f.baseFrameIndex = 1
        f.baseFrameTimer = 0
    end
    return true
end

function Entity:impulseFace(ix, iy)
    self.face.spring:impulse(ix, iy)
    return self
end

local function pickActiveReaction(reactions)
    local best = nil
    for _, r in ipairs(reactions) do
        if not best or r.priority > best.priority or (r.priority == best.priority and r.order > best.order) then
            best = r
        end
    end
    return best
end

local function advanceAnimation(expr, frameIndex, frameTimer, dt)
    if #expr.frames <= 1 then
        return 1, 0
    end
    frameTimer = frameTimer + dt
    while frameTimer >= expr.frameDuration do
        frameTimer = frameTimer - expr.frameDuration
        if frameIndex < #expr.frames then
            frameIndex = frameIndex + 1
        elseif expr.loop then
            frameIndex = 1
        end
    end
    return frameIndex, frameTimer
end

function Entity:getCurrentFace()
    local f = self.face
    local activeReaction = pickActiveReaction(f.reactions)
    if activeReaction and f.expressions[activeReaction.key] then
        local expr = f.expressions[activeReaction.key]
        local spriteKey = expr.frames[activeReaction.frameIndex] or expr.frames[1]
        return activeReaction.key, spriteKey, true, activeReaction.remaining
    end
    local baseKey = f.baseExpr
    local expr = baseKey and f.expressions[baseKey] or nil
    if expr then
        local spriteKey = expr.frames[f.baseFrameIndex] or expr.frames[1]
        return baseKey, spriteKey, false, 0
    end
    return nil, nil, false, 0
end

function Entity:updateFace(dt)
    local f = self.face
    f.spring:update(dt)
    f.shakeTime = f.shakeTime + dt

    for i = #f.reactions, 1, -1 do
        local r = f.reactions[i]
        r.remaining = r.remaining - dt
        if r.remaining <= 0 then
            table.remove(f.reactions, i)
        else
            local expr = f.expressions[r.key]
            if expr then
                r.frameIndex, r.frameTimer = advanceAnimation(expr, r.frameIndex, r.frameTimer, dt)
            end
        end
    end

    if f.baseExpr and f.expressions[f.baseExpr] then
        f.baseFrameIndex, f.baseFrameTimer = advanceAnimation(
            f.expressions[f.baseExpr],
            f.baseFrameIndex,
            f.baseFrameTimer,
            dt
        )
    end
end

function Entity:updatePartsOrdered(dt)
    local updated = {}
    local visiting = {}

    local function updateOne(part)
        if updated[part] then
            return
        end
        if visiting[part] then
            -- Cycle guard
            part:update(dt, self)
            updated[part] = true
            return
        end
        visiting[part] = true
        if part.attachMode == "part" and part.parentPartId then
            local parent = self.partsById[part.parentPartId]
            if parent and not updated[parent] then
                updateOne(parent)
            end
        end
        part:update(dt, self)
        visiting[part] = nil
        updated[part] = true
    end

    for _, part in ipairs(self.parts) do
        updateOne(part)
    end
end

function Entity:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    -- Body breathing target + spring
    self.breathTime = self.breathTime + clamped * self.breathSpeed
    local bx = self.baseX + math.sin(self.breathTime * 0.7) * self.breathAmpX
    local by = self.baseY + math.sin(self.breathTime) * self.breathAmpY
    self.bodySpring:setTarget(bx, by)
    self.bodySpring:update(clamped)

    -- Meters decay
    for _, m in pairs(self.meters) do
        if m.decay > 0 and m.value > m.min then
            m.value = math.max(m.min, m.value - m.decay * clamped)
        end
    end

    -- FSM update and transitions
    if self.currentState and self.states[self.currentState] then
        self.stateTime = self.stateTime + clamped
        local st = self.states[self.currentState]
        if st.onUpdate then
            st.onUpdate(self, clamped, self.stateTime)
        end
        for _, fn in ipairs(self.hooks.onUpdateState) do
            fn(self, self.currentState, clamped, self.stateTime)
        end

        if st.transitions and #st.transitions > 0 then
            local bestTransition = nil
            for _, tr in ipairs(st.transitions) do
                if tr.target and tr.target ~= self.currentState and self.states[tr.target] then
                    if tr.condition and tr.condition(self, self.stateTime) then
                        local prio = tr.priority or 0
                        if not bestTransition or prio > (bestTransition.priority or 0) then
                            bestTransition = tr
                        end
                    end
                end
            end
            if bestTransition then
                self:setState(bestTransition.target)
            end
        end
    end

    self:updateFace(clamped)
    self:updatePartsOrdered(clamped)
end

local function drawConcaveFill(poly)
    if #poly < 6 then
        return
    end
    local ok, tris = pcall(love.math.triangulate, poly)
    if ok and tris then
        for _, tri in ipairs(tris) do
            love.graphics.polygon("fill", tri)
        end
    else
        love.graphics.polygon("fill", poly)
    end
end

function Entity:setBodyMesh(bodyMesh)
    self.bodyMesh = bodyMesh
    return self
end

function Entity:getBodyMesh()
    return self.bodyMesh
end

function Entity:drawBody()
    local wx, wy = self:getWorldPosition()
    local w, h = self.width, self.height
    local c = self.bodyColor
    local bc = self.borderColor
    local energyNorm = self:getMeterNormalized("energia")
    local resNorm = self:getMeterNormalized("resonancia")
    local pulse = 0.5 + 0.5 * math.sin(self.breathTime * 2.2)

    local poly = nil
    if self.bodyMesh and self.bodyMesh.getContourPolygon then
        local p = self.bodyMesh:getContourPolygon()
        if p and #p >= 6 then
            poly = p
        end
    end

    if poly then
        local count = #poly / 2
        local cx, cy = 0, 0
        for i = 1, #poly, 2 do
            cx = cx + poly[i]
            cy = cy + poly[i + 1]
        end
        cx = cx / count
        cy = cy / count

        local shadowPoly = {}
        local insetPoly = {}
        for i = 1, #poly, 2 do
            local px, py = poly[i], poly[i + 1]
            shadowPoly[i] = px + 4
            shadowPoly[i + 1] = py + 10
            insetPoly[i] = cx + (px - cx) * 0.86
            insetPoly[i + 1] = cy + (py - cy) * 0.86
        end

        -- Chassis shadow matching body hitbox polygon
        love.graphics.setColor(0.02, 0.03, 0.06, 0.45)
        drawConcaveFill(shadowPoly)

        -- Main blue body hitbox polygon fill
        love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.96)
        drawConcaveFill(poly)

        -- Subtle inner polygon panel
        love.graphics.setColor(0.24, 0.34, 0.48, 0.22)
        drawConcaveFill(insetPoly)

        -- Core indicator ring
        love.graphics.setColor(0.25 + resNorm * 0.55, 0.65 + energyNorm * 0.25, 0.95, 0.18 + 0.22 * pulse)
        love.graphics.circle("fill", cx, cy + 16, 46 + pulse * 6)
        love.graphics.setColor(0.45, 0.80, 1.0, 0.55)
        love.graphics.setLineWidth(2)
        love.graphics.circle("line", cx, cy + 16, 46)

        -- Exact hitbox polygon contour border
        local prevJoin = love.graphics.getLineJoin()
        love.graphics.setLineJoin("bevel")
        love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.92)
        love.graphics.setLineWidth(2.6)
        love.graphics.polygon("line", poly)
        love.graphics.setLineJoin(prevJoin)
        return
    end

    love.graphics.push()
    love.graphics.translate(wx, wy)

    -- Chassis shadow
    love.graphics.setColor(0.02, 0.03, 0.06, 0.45)
    love.graphics.rectangle("fill", -w * 0.5 + 4, -h * 0.5 + 10, w, h, 38, 38)

    -- Main geometric entity housing
    love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.96)
    love.graphics.rectangle("fill", -w * 0.5, -h * 0.5, w, h, 38, 38)

    -- Subtle inner panel
    love.graphics.setColor(0.24, 0.34, 0.48, 0.22)
    love.graphics.rectangle("fill", -w * 0.5 + 14, -h * 0.5 + 14, w - 28, h - 28, 28, 28)

    -- Core indicator ring
    love.graphics.setColor(0.25 + resNorm * 0.55, 0.65 + energyNorm * 0.25, 0.95, 0.18 + 0.22 * pulse)
    love.graphics.circle("fill", 0, 26, 46 + pulse * 6)
    love.graphics.setColor(0.45, 0.80, 1.0, 0.55)
    love.graphics.setLineWidth(2)
    love.graphics.circle("line", 0, 26, 46)

    -- Border
    love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.92)
    love.graphics.setLineWidth(2.6)
    love.graphics.rectangle("line", -w * 0.5, -h * 0.5, w, h, 38, 38)

    love.graphics.pop()
end

function Entity:drawFace(debugMode)
    local exprKey, spriteKey, isTemp, remaining = self:getCurrentFace()
    if not exprKey or not spriteKey then
        return
    end

    local f = self.face
    local expr = f.expressions[exprKey]
    local ax, ay = self:getWorldPosition()

    if f.anchorPartId then
        local part = self:getPart(f.anchorPartId)
        if part then
            ax, ay = part:getWorldPosition()
        end
    end

    local sx, sy = f.spring:getPosition()
    local shakeX, shakeY = 0, 0
    if expr.shake and expr.shake > 0 then
        shakeX = math.sin(f.shakeTime * 42) * expr.shake
        shakeY = math.cos(f.shakeTime * 37) * expr.shake * 0.7
    end

    local fx = ax + f.offsetX + sx + shakeX
    local fy = ay + f.offsetY + sy + shakeY

    local drawable, isPlaceholder = Assets.get(spriteKey, f.width, f.height, expr.placeholderOpts)
    local dw, dh = drawable:getDimensions()

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(
        drawable,
        fx,
        fy,
        0,
        (f.width / dw) * f.scaleX,
        (f.height / dh) * f.scaleY,
        dw * 0.5,
        dh * 0.5
    )

    if debugMode then
        local tag = string.format("face:%s (%s)%s", exprKey, isPlaceholder and "canvas" or "png",
            isTemp and string.format(" %.1fs", remaining) or "")
        love.graphics.setColor(0.05, 0.08, 0.12, 0.82)
        love.graphics.rectangle("fill", fx - 84, fy - f.height * 0.5 - 20, 168, 16, 4, 4)
        love.graphics.setColor(0.55, 0.92, 1.0, 0.96)
        love.graphics.printf(tag, fx - 84, fy - f.height * 0.5 - 19, 168, "center")
    end
end

function Entity:draw(debugMode, extraLayers)
    local layers = {}

    layers[#layers + 1] = {
        zIndex = self.zIndex,
        order = 1,
        drawFn = function()
            self:drawBody()
        end
    }

    layers[#layers + 1] = {
        zIndex = self.face.zIndex,
        order = 2,
        drawFn = function()
            self:drawFace(debugMode)
        end
    }

    for idx, part in ipairs(self.parts) do
        if part.visible then
            layers[#layers + 1] = {
                zIndex = part.zIndex,
                order = 2 + idx,
                drawFn = function()
                    part:draw(debugMode, self)
                end
            }
        end
    end

    if extraLayers then
        local baseOrder = 1000
        for idx, extra in ipairs(extraLayers) do
            if extra and extra.drawFn then
                layers[#layers + 1] = {
                    zIndex = extra.zIndex or 0,
                    order = baseOrder + idx,
                    drawFn = extra.drawFn
                }
            end
        end
    end

    table.sort(layers, function(a, b)
        if a.zIndex == b.zIndex then
            return a.order < b.order
        end
        return a.zIndex < b.zIndex
    end)

    for _, item in ipairs(layers) do
        item.drawFn()
    end
end

function Entity:drawForeground(debugMode)
    local overlays = {}
    for idx, part in ipairs(self.parts) do
        if part.visible and part.frontSpriteKey and part.overlayActive then
            overlays[#overlays + 1] = {
                zIndex = part.zIndex or 0,
                order = idx,
                part = part
            }
        end
    end

    table.sort(overlays, function(a, b)
        if a.zIndex == b.zIndex then
            return a.order < b.order
        end
        return a.zIndex < b.zIndex
    end)

    for _, item in ipairs(overlays) do
        item.part:drawOverlay(debugMode, self)
    end
end

return Entity
