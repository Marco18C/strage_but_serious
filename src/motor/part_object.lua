local Spring = require("src.motor.spring")
local Assets = require("src.assets")
local Wetness = require("src.motor.wetness")

local PartObject = {}
PartObject.__index = PartObject

local FINGER_INDEX = { q = 1, w = 2, e = 3, r = 4, t = 5 }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function pointInRect(lx, ly, cx, cy, w, h)
    return math.abs(lx - cx) <= (w * 0.5) and math.abs(ly - cy) <= (h * 0.5)
end

local function pointInEllipse(lx, ly, cx, cy, rx, ry)
    if rx <= 0 or ry <= 0 then
        return false
    end
    local dx = (lx - cx) / rx
    local dy = (ly - cy) / ry
    return (dx * dx + dy * dy) <= 1.0
end

local function pointInRing(lx, ly, cx, cy, innerRx, innerRy, outerRx, outerRy)
    local inOuter = pointInEllipse(lx, ly, cx, cy, outerRx, outerRy)
    if not inOuter then
        return false
    end
    if innerRx <= 0 or innerRy <= 0 then
        return true
    end
    return not pointInEllipse(lx, ly, cx, cy, innerRx, innerRy)
end

function PartObject.new(opts)
    opts = opts or {}
    local bx = opts.baseX or opts.x or 0
    local by = opts.baseY or opts.y or 0
    local ox = opts.offsetX or 0
    local oy = opts.offsetY or 0
    local w = opts.width or 100
    local h = opts.height or 100

    local springOpts = opts.spring or {}
    local startX = bx + ox
    local startY = by + oy

    local self = setmetatable({
        id = opts.id or ("part_" .. tostring(math.random(1000, 9999))),
        label = opts.label or opts.id or "Pieza",
        baseX = bx,
        baseY = by,
        offsetX = ox,
        offsetY = oy,
        width = w,
        height = h,
        radius = opts.radius or (math.min(w, h) * 0.5),
        scaleX = opts.scaleX or 1,
        scaleY = opts.scaleY or 1,
        rotation = opts.rotation or 0,
        visible = (opts.visible ~= false),
        zIndex = opts.zIndex or 10,
        shape = opts.shape or "rounded",
        spriteKey = opts.backSpriteKey or opts.spriteKey or nil,
        spriteOpts = opts.backSpriteOpts or opts.spriteOpts or nil,
        frontSpriteKey = opts.frontSpriteKey or opts.overlaySpriteKey or nil,
        frontSpriteOpts = opts.frontSpriteOpts or opts.overlaySpriteOpts or nil,
        frontOffsetX = opts.frontOffsetX or 0,
        frontOffsetY = opts.frontOffsetY or 0,
        closedSpriteKey = opts.closedSpriteKey or opts.outsideSpriteKey or nil,
        closedSpriteOpts = opts.closedSpriteOpts or opts.outsideSpriteOpts or nil,
        closedOffsetX = opts.closedOffsetX or opts.outsideOffsetX or 0,
        closedOffsetY = opts.closedOffsetY or opts.outsideOffsetY or 0,
        overlayActive = false,
        color = opts.color or { 0.22, 0.30, 0.42, 0.94 },
        borderColor = opts.borderColor or { 0.48, 0.76, 0.98, 0.95 },
        accentColor = opts.accentColor or { 0.62, 0.88, 1.0, 0.90 },
        dragResponse = opts.dragResponse or 0.25,
        softness = math.max(0, opts.softness or opts.cushion or 0),
        wettable = (opts.wettable ~= false),
        wetnessGain = math.max(0, opts.wetnessGain or 1.0),
        dryRate = math.max(0, opts.dryRate or 0.0),
        maxWetMarks = math.max(8, opts.maxWetMarks or 96),
        wetMarks = {},
        pressureActiveThisFrame = false,
        attachMode = opts.attachMode or "free",
        parentPartId = opts.parentPartId or nil,
        followFactor = (opts.followFactor ~= nil) and opts.followFactor or 1.0,
        anchorRefX = opts.anchorRefX,
        anchorRefY = opts.anchorRefY,
        subRegions = {},
        deformSpring = Spring.new({
            x = 0,
            y = 0,
            targetX = 0,
            targetY = 0,
            k = 190,
            damping = 16,
            mass = 1.0,
            maxOffset = 26
        }),
        compressSpring = Spring.new1D({
            value = 0,
            target = 0,
            k = 200,
            damping = 16,
            mass = 1.0,
            minValue = 0,
            maxValue = 1.5
        }),
        spring = Spring.new({
            x = startX,
            y = startY,
            targetX = startX,
            targetY = startY,
            k = springOpts.k or opts.k or 180,
            damping = springOpts.damping or opts.damping or 15,
            mass = springOpts.mass or opts.mass or 1,
            maxOffset = springOpts.maxOffset or opts.maxOffset,
            maxSpeed = springOpts.maxSpeed or opts.maxSpeed or 4000
        })
    }, PartObject)

    if opts.subRegions then
        for _, sr in ipairs(opts.subRegions) do
            self:addSubRegion(sr)
        end
    end

    return self
end

function PartObject:setPosition(bx, by)
    if bx ~= nil then self.baseX = bx end
    if by ~= nil then self.baseY = by end
    return self
end

function PartObject:setOffset(ox, oy)
    if ox ~= nil then self.offsetX = ox end
    if oy ~= nil then self.offsetY = oy end
    return self
end

function PartObject:setSize(w, h)
    if w ~= nil then self.width = math.max(8, w) end
    if h ~= nil then self.height = math.max(8, h) end
    self.radius = math.min(self.width, self.height) * 0.5
    return self
end

function PartObject:setScale(sx, sy)
    if sx ~= nil then self.scaleX = math.max(0.1, sx) end
    if sy ~= nil then
        self.scaleY = math.max(0.1, sy)
    elseif sx ~= nil then
        self.scaleY = self.scaleX
    end
    return self
end

function PartObject:setRotation(rad)
    self.rotation = rad or 0
    return self
end

function PartObject:setVisible(vis)
    self.visible = (vis == true)
    return self
end

function PartObject:setZIndex(z)
    self.zIndex = z or 0
    return self
end

function PartObject:setFrontSprite(key, opts, ox, oy)
    self.frontSpriteKey = key
    if opts ~= nil then
        self.frontSpriteOpts = opts
    end
    if ox ~= nil then
        self.frontOffsetX = ox
    end
    if oy ~= nil then
        self.frontOffsetY = oy
    end
    return self
end

function PartObject:setClosedSprite(key, opts, ox, oy)
    self.closedSpriteKey = key
    if opts ~= nil then
        self.closedSpriteOpts = opts
    end
    if ox ~= nil then
        self.closedOffsetX = ox
    end
    if oy ~= nil then
        self.closedOffsetY = oy
    end
    return self
end

function PartObject:findBorderSubRegion(subRegionId)
    if subRegionId then
        local sr = self:getSubRegion(subRegionId)
        if sr then
            return sr
        end
    end
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "border" then
            return sr
        end
    end
    return nil
end

function PartObject:setBorderClosedTextureEnabled(enabled, subRegionId)
    local sr = self:findBorderSubRegion(subRegionId)
    if sr and sr.setClosedTextureEnabled then
        sr:setClosedTextureEnabled(enabled)
    elseif sr then
        sr.closedTextureEnabled = (enabled == true)
    end
    return self
end

function PartObject:toggleBorderClosedTexture(subRegionId)
    local sr = self:findBorderSubRegion(subRegionId)
    if not sr then
        return false
    end
    if sr.toggleClosedTexture then
        return sr:toggleClosedTexture()
    end
    sr.closedTextureEnabled = not (sr.closedTextureEnabled == true)
    return sr.closedTextureEnabled
end

function PartObject:isBorderClosedTextureEnabled(subRegionId)
    local sr = self:findBorderSubRegion(subRegionId)
    if not sr then
        return false
    end
    if sr.isClosedTextureEnabled then
        return sr:isClosedTextureEnabled()
    end
    return sr.closedTextureEnabled == true
end

function PartObject:isClosedTextureActive()
    if not self.closedSpriteKey or self.overlayActive then
        return false
    end
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "border" and sr.closedTextureEnabled then
            return true
        end
    end
    return false
end

function PartObject:setOverlayActive(active)
    self.overlayActive = (active == true)
    return self
end

function PartObject:isOverlayActive()
    return self.overlayActive == true
end

function PartObject:setFollowFactor(factor)
    self.followFactor = clamp(factor or 0, 0, 2)
    return self
end

function PartObject:setPhysics(params)
    if not params then return self end
    self.spring:setParams(params.k, params.damping, params.mass)
    if params.maxOffset ~= nil or params.maxSpeed ~= nil then
        self.spring:setLimits(
            params.maxOffset ~= nil and params.maxOffset or self.spring.maxOffset,
            params.maxSpeed ~= nil and params.maxSpeed or self.spring.maxSpeed
        )
    end
    if params.dragResponse ~= nil then
        self.dragResponse = params.dragResponse
    end
    return self
end

function PartObject:impulse(ix, iy)
    self.spring:impulse(ix, iy)
    return self
end

function PartObject:getWorldPosition()
    return self.spring:getPosition()
end

function PartObject:setWetnessConfig(opts)
    if not opts then
        return self
    end
    if opts.wettable ~= nil then
        self.wettable = (opts.wettable == true)
    end
    if opts.wetnessGain ~= nil then
        self.wetnessGain = math.max(0, opts.wetnessGain)
    end
    if opts.dryRate ~= nil then
        self.dryRate = math.max(0, opts.dryRate)
    end
    if opts.maxWetMarks ~= nil then
        self.maxWetMarks = math.max(8, opts.maxWetMarks)
    end
    return self
end

function PartObject:intersectsCircle(wx, wy, radius)
    if not self.visible then
        return false
    end
    local lx, ly = self:worldToLocal(wx, wy)
    local scaleAvg = math.max(0.1, (math.abs(self.scaleX or 1) + math.abs(self.scaleY or 1)) * 0.5)
    local rLoc = math.max(0, (radius or 0) / scaleAvg)
    if self.shape == "circle" then
        return pointInEllipse(lx, ly, 0, 0, self.radius + rLoc, self.radius + rLoc)
    elseif self.shape == "ellipse" then
        return pointInEllipse(lx, ly, 0, 0, self.width * 0.5 + rLoc, self.height * 0.5 + rLoc)
    else
        return pointInRect(lx, ly, 0, 0, self.width + rLoc * 2, self.height + rLoc * 2)
    end
end

function PartObject:addWetMark(wx, wy, radius, color, amount)
    if not self.visible or self.wettable == false then
        return nil
    end
    local lx, ly = self:worldToLocal(wx, wy)
    local scaleAvg = math.max(0.1, (math.abs(self.scaleX or 1) + math.abs(self.scaleY or 1)) * 0.5)
    local localRadius = math.max(2, (radius or 8) / scaleAvg)
    local mark = Wetness.makeLocalMark(lx, ly, localRadius, color, (amount or 1.0) * (self.wetnessGain or 1.0))
    if #self.wetMarks >= self.maxWetMarks then
        table.remove(self.wetMarks, 1)
    end
    self.wetMarks[#self.wetMarks + 1] = mark
    return mark
end

function PartObject:updateWetness(dt)
    local dry = self.dryRate or 0
    if dry <= 0 or (dt or 0) <= 0 or #self.wetMarks == 0 then
        return
    end
    local dec = dry * dt
    for i = #self.wetMarks, 1, -1 do
        local m = self.wetMarks[i]
        m.wetness = (m.wetness or 1.0) - dec
        if m.wetness <= 0.01 then
            table.remove(self.wetMarks, i)
        end
    end
end

function PartObject:clearWetMarks()
    self.wetMarks = {}
    return self
end

function PartObject:getWetMarkCount()
    return #self.wetMarks
end

function PartObject:getRestPosition()
    return self.spring.targetX, self.spring.targetY
end

function PartObject:attachToEntity(followFactor, entity, keepWorldPos)
    self.attachMode = "entity"
    self.parentPartId = nil
    if followFactor ~= nil then
        self.followFactor = followFactor
    end
    if entity then
        local ax, ay = entity:getWorldPosition()
        if keepWorldPos then
            local cx, cy = self:getWorldPosition()
            self.baseX = cx - self.offsetX
            self.baseY = cy - self.offsetY
            self.anchorRefX = ax
            self.anchorRefY = ay
        else
            local rx, ry = entity:getRestPosition()
            self.anchorRefX = rx
            self.anchorRefY = ry
        end
    else
        self.anchorRefX = nil
        self.anchorRefY = nil
    end
    return self
end

function PartObject:attachToPart(partOrId, followFactor, keepWorldPos, entity)
    local targetPart = nil
    local targetId = nil

    if type(partOrId) == "table" then
        targetPart = partOrId
        targetId = partOrId.id
    else
        targetId = partOrId
        if entity then
            targetPart = entity:getPart(targetId)
        end
    end

    if targetId == self.id then
        return self
    end

    self.attachMode = "part"
    self.parentPartId = targetId
    if followFactor ~= nil then
        self.followFactor = followFactor
    end

    if targetPart then
        local px, py = targetPart:getWorldPosition()
        if keepWorldPos then
            local cx, cy = self:getWorldPosition()
            self.baseX = cx - self.offsetX
            self.baseY = cy - self.offsetY
            self.anchorRefX = px
            self.anchorRefY = py
        else
            local prx, pry = targetPart:getRestPosition()
            self.baseX = prx
            self.baseY = pry
            self.anchorRefX = prx
            self.anchorRefY = pry
        end
    else
        self.anchorRefX = nil
        self.anchorRefY = nil
    end

    return self
end

function PartObject:detach()
    local cx, cy = self:getWorldPosition()
    self.baseX = cx - self.offsetX
    self.baseY = cy - self.offsetY
    self.attachMode = "free"
    self.parentPartId = nil
    self.anchorRefX = nil
    self.anchorRefY = nil
    return self
end

function PartObject:addSubRegion(def)
    local rx = def.rx or (def.width and def.width * 0.5) or def.radius or 30
    local ry = def.ry or (def.height and def.height * 0.5) or def.radius or 30
    local sr = {
        id = def.id or ("sub_" .. tostring(#self.subRegions + 1)),
        label = def.label or def.id or "Subzona",
        role = def.role or "surface", -- "surface" | "border" | "cavity"
        shape = def.shape or "ellipse", -- "rect" | "circle" | "ellipse" | "ring"
        offsetX = def.offsetX or 0,
        offsetY = def.offsetY or 0,
        width = def.width or 60,
        height = def.height or 60,
        rx = rx,
        ry = ry,
        innerRx = def.innerRx or def.innerRadius or 0,
        innerRy = def.innerRy or def.innerRadius or 0,
        outerRx = def.outerRx or def.outerRadius or def.rx or def.radius or 45,
        outerRy = def.outerRy or def.outerRadius or def.ry or def.radius or 45,
        depthAxis = def.depthAxis or nil,
        entryAxis = def.entryAxis or def.depthAxis or { x = 0, y = -1 },
        maxDepth = clamp(def.maxDepth or 0.70, 0.12, 1.0),
        wallHalfWidth = def.wallHalfWidth or (rx * 0.76),
        exitMargin = def.exitMargin or 10,
        enterMargin = (def.role == "cavity") and def.enterMargin or nil,
        minLockFingers = def.minLockFingers or 1,
        maxLockFingers = def.maxLockFingers,
        fingerEntryModes = def.fingerEntryModes or def.fingerModes or def.entryFingers or def.allowedFingers or nil,
        blockLateralExit = (def.blockLateralExit ~= false),
        constrainEntry = (def.constrainEntry ~= false),
        softness = (def.softness ~= nil) and math.max(0, def.softness)
            or ((def.cushion ~= nil) and math.max(0, def.cushion) or nil),
        color = def.color or nil,
        borderColor = def.borderColor or nil
    }
    if sr.role == "border" then
        sr.closedTextureEnabled = (def.closedTextureEnabled == true) or (def.useClosedTexture == true)
        sr.setClosedTextureEnabled = function(arg1, arg2)
            local val = (arg1 == sr) and arg2 or arg1
            sr.closedTextureEnabled = (val == true)
            return sr
        end
        sr.toggleClosedTexture = function()
            sr.closedTextureEnabled = not sr.closedTextureEnabled
            return sr.closedTextureEnabled
        end
        sr.isClosedTextureEnabled = function()
            return sr.closedTextureEnabled == true
        end
    end
    self.subRegions[#self.subRegions + 1] = sr
    return self
end

function PartObject:findCavitySubRegion(subRegionId)
    if subRegionId then
        local sr = self:getSubRegion(subRegionId)
        if sr then
            return sr
        end
    end
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "cavity" then
            return sr
        end
    end
    return nil
end

function PartObject:setCavityLimits(subRegionId, opts)
    if type(subRegionId) == "table" and opts == nil then
        opts = subRegionId
        subRegionId = nil
    end
    local sr = self:findCavitySubRegion(subRegionId)
    if not sr or not opts then
        return self
    end
    if opts.maxDepth ~= nil then
        sr.maxDepth = clamp(opts.maxDepth, 0.12, 1.0)
    end
    if opts.wallHalfWidth ~= nil then
        sr.wallHalfWidth = math.max(4, opts.wallHalfWidth)
    end
    if opts.exitMargin ~= nil then
        sr.exitMargin = math.max(0, opts.exitMargin)
    end
    if opts.enterMargin ~= nil then
        sr.enterMargin = (opts.enterMargin == false) and nil or opts.enterMargin
    end
    if opts.entryAxis ~= nil then
        sr.entryAxis = opts.entryAxis
    end
    if opts.minLockFingers ~= nil then
        sr.minLockFingers = math.max(0, opts.minLockFingers)
    end
    if opts.maxLockFingers ~= nil then
        sr.maxLockFingers = (opts.maxLockFingers == false) and nil or math.max(0, opts.maxLockFingers)
    end
    local fModes = opts.fingerEntryModes or opts.fingerModes or opts.entryFingers or opts.allowedFingers
    if fModes ~= nil then
        sr.fingerEntryModes = (fModes == false) and nil or fModes
    end
    if opts.blockLateralExit ~= nil then
        sr.blockLateralExit = (opts.blockLateralExit == true)
    end
    if opts.constrainEntry ~= nil then
        sr.constrainEntry = (opts.constrainEntry == true)
    end
    return self
end

function PartObject:setEnterMargin(margin, subRegionId)
    local sr = self:findCavitySubRegion(subRegionId)
    if sr then
        sr.enterMargin = (margin == false) and nil or margin
    end
    return self
end

function PartObject:getCavityEnterMargin(subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    elseif subRegion == nil then
        sr = self:findCavitySubRegion(nil)
    end
    if sr and sr.enterMargin ~= nil then
        return sr.enterMargin
    end
    return nil
end

function PartObject:getCavityLimits(subRegionId)
    local sr = self:findCavitySubRegion(subRegionId)
    if not sr then
        return nil
    end
    return {
        maxDepth = sr.maxDepth,
        wallHalfWidth = sr.wallHalfWidth,
        exitMargin = sr.exitMargin,
        enterMargin = self:getCavityEnterMargin(sr),
        entryAxis = sr.entryAxis,
        minLockFingers = sr.minLockFingers,
        maxLockFingers = sr.maxLockFingers,
        fingerEntryModes = sr.fingerEntryModes,
        blockLateralExit = sr.blockLateralExit,
        constrainEntry = sr.constrainEntry
    }
end

function PartObject:canFingersEnterCavity(hand, subRegion)
    if not hand then
        return false, "no_hand"
    end
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    elseif subRegion == nil then
        sr = self:findCavitySubRegion(nil)
    end
    if not sr then
        return false, "no_cavity"
    end

    local activeFingers = hand:getActiveFingers()
    local count = #activeFingers
    local minReq = sr.minLockFingers or 1
    if count < minReq then
        return false, "min_fingers"
    end
    if sr.maxLockFingers ~= nil and count > sr.maxLockFingers then
        return false, "max_fingers"
    end

    local modes = sr.fingerEntryModes
    if type(modes) == "table" then
        for _, key in ipairs(activeFingers) do
            local rawMode = modes[key]
            if rawMode == nil then
                local idx = FINGER_INDEX[key]
                if idx then
                    rawMode = modes[idx]
                end
            end
            local mode = rawMode and string.lower(tostring(rawMode)) or "within"
            if mode == "none" then
                return false, "finger_none:" .. tostring(key)
            elseif mode == "alone" and count > 1 then
                return false, "finger_alone:" .. tostring(key)
            end
        end
    end

    return true, nil
end

function PartObject:getSubRegion(id)
    for _, sr in ipairs(self.subRegions) do
        if sr.id == id then
            return sr
        end
    end
    return nil
end

function PartObject:getSubRegions()
    return self.subRegions
end

function PartObject:worldToLocal(wx, wy)
    local px, py = self:getWorldPosition()
    local dx = wx - px
    local dy = wy - py
    local c = math.cos(-self.rotation)
    local s = math.sin(-self.rotation)
    local rx = dx * c - dy * s
    local ry = dx * s + dy * c
    return rx / self.scaleX, ry / self.scaleY
end

function PartObject:localToWorld(lx, ly)
    local sx = lx * self.scaleX
    local sy = ly * self.scaleY
    local c = math.cos(self.rotation)
    local s = math.sin(self.rotation)
    local px, py = self:getWorldPosition()
    return px + sx * c - sy * s, py + sx * s + sy * c
end

local function testSubRegionLocal(lx, ly, sr)
    if sr.shape == "rect" then
        return pointInRect(lx, ly, sr.offsetX, sr.offsetY, sr.width, sr.height)
    elseif sr.shape == "circle" then
        local r = sr.rx
        return pointInEllipse(lx, ly, sr.offsetX, sr.offsetY, r, r)
    elseif sr.shape == "ring" then
        return pointInRing(lx, ly, sr.offsetX, sr.offsetY, sr.innerRx, sr.innerRy, sr.outerRx, sr.outerRy)
    else
        return pointInEllipse(lx, ly, sr.offsetX, sr.offsetY, sr.rx, sr.ry)
    end
end

function PartObject:hitTest(wx, wy)
    if not self.visible then
        return false, nil, nil
    end

    local lx, ly = self:worldToLocal(wx, wy)

    -- Prioritize cavity sub-regions first, then border/surface sub-regions
    for _, sr in ipairs(self.subRegions) do
        if sr.role == "cavity" and testSubRegionLocal(lx, ly, sr) then
            return true, sr.id, sr
        end
    end

    for _, sr in ipairs(self.subRegions) do
        if sr.role ~= "cavity" and testSubRegionLocal(lx, ly, sr) then
            return true, sr.id, sr
        end
    end

    -- Fallback to main part shape
    local hitMain = false
    if self.shape == "circle" then
        hitMain = pointInEllipse(lx, ly, 0, 0, self.radius, self.radius)
    elseif self.shape == "ellipse" then
        hitMain = pointInEllipse(lx, ly, 0, 0, self.width * 0.5, self.height * 0.5)
    else
        hitMain = pointInRect(lx, ly, 0, 0, self.width, self.height)
    end

    if hitMain then
        return true, nil, nil
    end
    return false, nil, nil
end

local function getCavityFrame(sr)
    local axis = sr.entryAxis or sr.depthAxis or { x = 0, y = -1 }
    local ax = axis.x or 0
    local ay = axis.y or -1
    local len = math.sqrt(ax * ax + ay * ay)
    if len <= 1e-5 then
        ax, ay = 0, -1
    else
        ax, ay = ax / len, ay / len
    end
    local vx, vy = -ay, ax
    local rx = sr.rx or (sr.width * 0.5)
    local ry = (sr.shape == "circle") and rx or (sr.ry or (sr.height * 0.5))
    local halfLen = math.max(8, math.abs(ax) * rx + math.abs(ay) * ry)
    local maxProj = -halfLen + 2 * halfLen * clamp(sr.maxDepth or 0.70, 0.12, 1.0)
    local maxLat = math.max(4, sr.wallHalfWidth or (rx * 0.76))
    return ax, ay, vx, vy, halfLen, maxProj, maxLat
end

function PartObject:getCavityLocalCoords(wx, wy, subRegion)
    local sr = self:findCavitySubRegion(type(subRegion) == "string" and subRegion or (subRegion and subRegion.id))
    if not sr then
        return 0, 0, 0, 0, 0
    end
    local ax, ay, vx, vy, halfLen, maxProj, maxLat = getCavityFrame(sr)
    local lx, ly = self:worldToLocal(wx, wy)
    local dx = lx - sr.offsetX
    local dy = ly - sr.offsetY
    local proj = dx * ax + dy * ay
    local lat = dx * vx + dy * vy
    return proj, lat, halfLen, maxProj, maxLat
end

function PartObject:getCavityDepth(wx, wy, subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    end
    if not sr then
        return 0
    end

    local ax, ay, _, _, halfLen = getCavityFrame(sr)
    local lx, ly = self:worldToLocal(wx, wy)
    local rel = (lx - sr.offsetX) * ax + (ly - sr.offsetY) * ay
    return clamp((rel + halfLen) / (2 * halfLen), 0, 1)
end

function PartObject:setSoftness(value, subRegionId)
    local s = math.max(0, value or 0)
    if subRegionId then
        local sr = self:getSubRegion(subRegionId)
        if sr then
            sr.softness = s
        end
    else
        self.softness = s
    end
    return self
end

function PartObject:getSoftness(subRegionId)
    if subRegionId then
        local sr = self:getSubRegion(subRegionId)
        if sr and sr.softness ~= nil then
            return sr.softness
        end
    end
    return self.softness or 0
end

function PartObject:applySoftPressure(dirX, dirY, intensity, subRegionId)
    local s = self:getSoftness(subRegionId)
    if s <= 0.001 then
        self.compressSpring:setTarget(0)
        self.deformSpring:setTarget(0, 0)
        return 0
    end

    local inten = math.max(0, intensity or 0)
    local effK = clamp(240 - s * 75, 70, 240)
    local effDamp = clamp(18 - s * 4, 8, 20)
    self.compressSpring:setParams(effK, effDamp, 1.0)
    self.deformSpring:setParams(effK, effDamp, 1.0)

    local targetComp = clamp(inten * s * 0.45, 0, 1.0)
    local shiftMag = clamp(inten * s * 16, 0, 24)
    self.compressSpring:setTarget(targetComp)
    self.deformSpring:setTarget((dirX or 0) * shiftMag, (dirY or 0) * shiftMag)
    self.pressureActiveThisFrame = true
    return s
end

function PartObject:getCompression()
    local dx, dy = self.deformSpring:getPosition()
    return self.compressSpring:getValue(), dx, dy
end

function PartObject:constrainPointInCavity(wx, wy, subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    end
    if not sr then
        return false, wx, wy, false, 0, 0, 0, 0
    end

    local ax, ay, vx, vy, halfLen, maxProj, maxLat = getCavityFrame(sr)
    local lx, ly = self:worldToLocal(wx, wy)
    local dx = lx - sr.offsetX
    local dy = ly - sr.offsetY
    local proj = dx * ax + dy * ay
    local lat = dx * vx + dy * vy

    if proj < (-halfLen - (sr.exitMargin or 10)) then
        return false, wx, wy, false, 0, 0, 0, 0
    end

    local softness = self:getSoftness(sr.id)
    local maxGive = (softness > 0.001) and (16 * clamp(softness, 0, 1.5)) or 0
    local cushionYield = 0

    local hitDepthStop = false
    local depthExcess = 0
    if proj > maxProj then
        depthExcess = proj - maxProj
        if maxGive > 0 then
            local give = maxGive * (1 - math.exp(-depthExcess / math.max(6, maxGive)))
            proj = maxProj + give
            cushionYield = cushionYield + give
        else
            proj = maxProj
        end
        hitDepthStop = true
    end

    local hitSideWall = 0
    local latExcess = 0
    if sr.blockLateralExit then
        if lat < -maxLat then
            latExcess = lat + maxLat
            if maxGive > 0 then
                local give = maxGive * 0.65 * (1 - math.exp(-math.abs(latExcess) / math.max(5, maxGive)))
                lat = -maxLat - give
                cushionYield = cushionYield + give
            else
                lat = -maxLat
            end
            hitSideWall = -1
        elseif lat > maxLat then
            latExcess = lat - maxLat
            if maxGive > 0 then
                local give = maxGive * 0.65 * (1 - math.exp(-math.abs(latExcess) / math.max(5, maxGive)))
                lat = maxLat + give
                cushionYield = cushionYield + give
            else
                lat = maxLat
            end
            hitSideWall = 1
        end
    end

    local clampedLx = sr.offsetX + ax * proj + vx * lat
    local clampedLy = sr.offsetY + ay * proj + vy * lat
    local clampedWx, clampedWy = self:localToWorld(clampedLx, clampedLy)
    return true, clampedWx, clampedWy, hitDepthStop, hitSideWall, depthExcess, latExcess, cushionYield
end

function PartObject:isWithinCavityEnterMargin(wx, wy, subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    elseif subRegion == nil then
        sr = self:findCavitySubRegion(nil)
    end
    if not sr then
        return false
    end

    local proj, lat, halfLen, maxProj, maxLat = self:getCavityLocalCoords(wx, wy, sr)
    local em = self:getCavityEnterMargin(sr)
    local maxStartProj = (em ~= nil) and (-halfLen + em) or (maxProj + 10)
    return proj <= maxStartProj and math.abs(lat) <= (maxLat + 14)
end

function PartObject:segmentCrossesCavityEntry(x1, y1, x2, y2, subRegion)
    local sr = subRegion
    if type(subRegion) == "string" then
        sr = self:getSubRegion(subRegion)
    end
    if not sr then
        return false
    end

    local ax, ay, vx, vy, halfLen, maxProj, maxLat = getCavityFrame(sr)
    local lx1, ly1 = self:worldToLocal(x1, y1)
    local lx2, ly2 = self:worldToLocal(x2, y2)

    local p1 = (lx1 - sr.offsetX) * ax + (ly1 - sr.offsetY) * ay
    local l1 = (lx1 - sr.offsetX) * vx + (ly1 - sr.offsetY) * vy
    local p2 = (lx2 - sr.offsetX) * ax + (ly2 - sr.offsetY) * ay
    local l2 = (lx2 - sr.offsetX) * vx + (ly2 - sr.offsetY) * vy

    local em = self:getCavityEnterMargin(sr)
    local maxStartProj = (em ~= nil) and (-halfLen + em) or (maxProj + 10)

    -- Must advance inward across the entry opening without starting past enterMargin / behind the back wall
    if p2 <= p1 or p1 > maxStartProj or p2 < -halfLen then
        return false
    end

    local t = clamp((-halfLen - p1) / math.max(1e-5, p2 - p1), 0, 1)
    local lEntry = l1 + (l2 - l1) * t
    return math.abs(lEntry) <= (maxLat + 14)
end

function PartObject:resolveTarget(entity)
    local tx = self.baseX + self.offsetX
    local ty = self.baseY + self.offsetY

    if self.attachMode == "entity" and entity then
        local ax, ay = entity:getWorldPosition()
        if self.anchorRefX == nil or self.anchorRefY == nil then
            local rx, ry = entity:getRestPosition()
            self.anchorRefX = rx
            self.anchorRefY = ry
        end
        tx = tx + (ax - self.anchorRefX) * self.followFactor
        ty = ty + (ay - self.anchorRefY) * self.followFactor
    elseif self.attachMode == "part" and self.parentPartId and entity then
        local parent = entity:getPart(self.parentPartId)
        if parent then
            local px, py = parent:getWorldPosition()
            if self.anchorRefX == nil or self.anchorRefY == nil then
                local prx, pry = parent:getRestPosition()
                self.anchorRefX = prx
                self.anchorRefY = pry
            end
            tx = tx + (px - self.anchorRefX) * self.followFactor
            ty = ty + (py - self.anchorRefY) * self.followFactor
        end
    end

    return tx, ty
end

function PartObject:update(dt, entity)
    local tx, ty = self:resolveTarget(entity)
    self.spring:setTarget(tx, ty)
    self.spring:update(dt)

    if not self.pressureActiveThisFrame then
        self.compressSpring:setTarget(0)
        self.deformSpring:setTarget(0, 0)
    end
    self.pressureActiveThisFrame = false
    self.compressSpring:update(dt)
    self.deformSpring:update(dt)
end

local function drawSubRegion(sr)
    local col = sr.color
    local bcol = sr.borderColor

    if sr.role == "cavity" then
        col = col or { 0.05, 0.08, 0.13, 0.96 }
        bcol = bcol or { 0.32, 0.78, 0.96, 0.90 }
    elseif sr.role == "border" then
        col = col or { 0.24, 0.34, 0.48, 0.72 }
        bcol = bcol or { 0.56, 0.82, 1.0, 0.85 }
    else
        col = col or { 0.28, 0.38, 0.52, 0.55 }
        bcol = bcol or { 0.58, 0.80, 0.96, 0.75 }
    end

    if sr.shape == "rect" then
        local x = sr.offsetX - sr.width * 0.5
        local y = sr.offsetY - sr.height * 0.5
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.9)
        love.graphics.rectangle("fill", x, y, sr.width, sr.height, 8, 8)
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.9)
        love.graphics.setLineWidth(sr.role == "cavity" and 2.5 or 1.8)
        love.graphics.rectangle("line", x, y, sr.width, sr.height, 8, 8)
    elseif sr.shape == "ring" then
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.7)
        love.graphics.ellipse("fill", sr.offsetX, sr.offsetY, sr.outerRx, sr.outerRy)
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.85)
        love.graphics.setLineWidth(2.2)
        love.graphics.ellipse("line", sr.offsetX, sr.offsetY, sr.outerRx, sr.outerRy)
    else
        local rx = sr.rx
        local ry = (sr.shape == "circle") and sr.rx or sr.ry
        love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.9)
        love.graphics.ellipse("fill", sr.offsetX, sr.offsetY, rx, ry)
        if sr.role == "cavity" then
            love.graphics.setColor(0.02, 0.03, 0.06, 0.65)
            love.graphics.ellipse("fill", sr.offsetX, sr.offsetY + ry * 0.14, rx * 0.72, ry * 0.66)
        end
        love.graphics.setColor(bcol[1], bcol[2], bcol[3], bcol[4] or 0.9)
        love.graphics.setLineWidth(sr.role == "cavity" and 2.5 or 1.8)
        love.graphics.ellipse("line", sr.offsetX, sr.offsetY, rx, ry)
    end
end

local function drawFrontTexture(self)
    if not self.frontSpriteKey then
        return
    end
    local drawable = Assets.get(self.frontSpriteKey, self.width, self.height, self.frontSpriteOpts or {
        shape = "cavity_front",
        bgColor = self.color,
        borderColor = self.borderColor,
        accentColor = self.accentColor
    })
    local dw, dh = drawable:getDimensions()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(
        drawable,
        -self.width * 0.5 + self.frontOffsetX,
        -self.height * 0.5 + self.frontOffsetY,
        0,
        self.width / dw,
        self.height / dh
    )
end

local function drawClosedTexture(self)
    if not self.closedSpriteKey then
        return
    end
    local drawable = Assets.get(self.closedSpriteKey, self.width, self.height, self.closedSpriteOpts or {
        shape = "cavity_closed",
        bgColor = self.color,
        borderColor = self.borderColor,
        accentColor = self.accentColor
    })
    local dw, dh = drawable:getDimensions()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(
        drawable,
        -self.width * 0.5 + self.closedOffsetX,
        -self.height * 0.5 + self.closedOffsetY,
        0,
        self.width / dw,
        self.height / dh
    )
end

local function drawCavityDebugGuides(sr)
    local ax, ay, vx, vy, halfLen, maxProj, maxLat = getCavityFrame(sr)
    local cx, cy = sr.offsetX, sr.offsetY

    -- Depth stop bar (coral/amber)
    local sx = cx + ax * maxProj
    local sy = cy + ay * maxProj
    love.graphics.setColor(1.0, 0.45, 0.34, 0.92)
    love.graphics.setLineWidth(2.4)
    love.graphics.line(sx - vx * maxLat, sy - vy * maxLat, sx + vx * maxLat, sy + vy * maxLat)

    -- Lateral wall bars
    local mx = cx - ax * halfLen
    local my = cy - ay * halfLen
    love.graphics.setColor(1.0, 0.72, 0.30, 0.85)
    love.graphics.setLineWidth(2.0)
    love.graphics.line(mx - vx * maxLat, my - vy * maxLat, sx - vx * maxLat, sy - vy * maxLat)
    love.graphics.line(mx + vx * maxLat, my + vy * maxLat, sx + vx * maxLat, sy + vy * maxLat)

    -- Entry opening indicator (green)
    love.graphics.setColor(0.32, 0.95, 0.74, 0.85)
    love.graphics.setLineWidth(1.8)
    love.graphics.line(mx - vx * maxLat, my - vy * maxLat, mx + vx * maxLat, my + vy * maxLat)

    -- Enter margin line in Y along entry axis (yellow)
    local em = sr.enterMargin
    if em ~= nil then
        local ex = mx + ax * em
        local ey = my + ay * em
        love.graphics.setColor(1.0, 0.94, 0.18, 0.96)
        love.graphics.setLineWidth(2.0)
        love.graphics.line(ex - vx * maxLat, ey - vy * maxLat, ex + vx * maxLat, ey + vy * maxLat)
    end
end

function PartObject:draw(debugMode, entity)
    if not self.visible then
        return
    end

    local px, py = self:getWorldPosition()

    if debugMode then
        if self.attachMode == "entity" and entity then
            local ex, ey = entity:getWorldPosition()
            love.graphics.setColor(0.45, 0.75, 1.0, 0.35)
            love.graphics.setLineWidth(1.5)
            love.graphics.line(ex, ey, px, py)
        elseif self.attachMode == "part" and self.parentPartId and entity then
            local parent = entity:getPart(self.parentPartId)
            if parent then
                local ax, ay = parent:getWorldPosition()
                love.graphics.setColor(0.96, 0.74, 0.32, 0.50)
                love.graphics.setLineWidth(1.5)
                love.graphics.line(ax, ay, px, py)
            end
        end
    end

    local comp, deformX, deformY = self:getCompression()
    local drawScaleX = self.scaleX * (1 + comp * 0.11)
    local drawScaleY = self.scaleY * (1 - comp * 0.08)

    love.graphics.push()
    love.graphics.translate(px + deformX, py + deformY)
    love.graphics.rotate(self.rotation)
    love.graphics.scale(drawScaleX, drawScaleY)

    local useClosed = self:isClosedTextureActive()

    -- Draw sprite (closed variation when fingers are outside and border enables it, else normal/back)
    if useClosed then
        drawClosedTexture(self)
    elseif self.spriteKey then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
            shape = self.shape,
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local dw, dh = drawable:getDimensions()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(drawable, -self.width * 0.5, -self.height * 0.5, 0, self.width / dw, self.height / dh)
    else
        local c = self.color
        local bc = self.borderColor
        if self.shape == "circle" then
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.circle("fill", 0, 0, self.radius)
            love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.16)
            love.graphics.circle("fill", 0, -self.radius * 0.16, self.radius * 0.68)
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.circle("line", 0, 0, self.radius)
        elseif self.shape == "ellipse" then
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.ellipse("fill", 0, 0, self.width * 0.5, self.height * 0.5)
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.ellipse("line", 0, 0, self.width * 0.5, self.height * 0.5)
        else
            local rad = (self.shape == "rounded") and math.min(16, math.min(self.width, self.height) * 0.2) or 0
            love.graphics.setColor(c[1], c[2], c[3], c[4] or 0.95)
            love.graphics.rectangle("fill", -self.width * 0.5, -self.height * 0.5, self.width, self.height, rad, rad)
            love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.14)
            love.graphics.rectangle("fill", -self.width * 0.5 + 6, -self.height * 0.5 + 6, self.width - 12, self.height * 0.28, math.max(0, rad - 4), math.max(0, rad - 4))
            love.graphics.setColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.rectangle("line", -self.width * 0.5, -self.height * 0.5, self.width, self.height, rad, rad)
        end
    end

    -- Draw procedural sub-regions when no spriteKey replaces them
    if (not useClosed) and (not self.spriteKey) then
        for _, sr in ipairs(self.subRegions) do
            if sr.role == "border" then
                drawSubRegion(sr)
            end
        end
        for _, sr in ipairs(self.subRegions) do
            if sr.role ~= "border" and sr.role ~= "cavity" then
                drawSubRegion(sr)
            end
        end
        for _, sr in ipairs(self.subRegions) do
            if sr.role == "cavity" then
                drawSubRegion(sr)
            end
        end
    end

    -- If dual-textured and hand is NOT inserted (and closed texture isn't active), render front texture in normal layer
    if (not useClosed) and self.frontSpriteKey and not self.overlayActive then
        drawFrontTexture(self)
    end

    -- Draw liquid marks strictly clipped inside this part's local silhouette
    if #self.wetMarks > 0 then
        local maskShader = Wetness.getAlphaMaskShader()
        local function drawMask()
            if maskShader then
                love.graphics.setShader(maskShader)
            end
            love.graphics.setColor(1, 1, 1, 1)
            if useClosed then
                drawClosedTexture(self)
            elseif self.spriteKey then
                local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
                    shape = self.shape,
                    bgColor = self.color,
                    borderColor = self.borderColor,
                    accentColor = self.accentColor
                })
                local dw, dh = drawable:getDimensions()
                love.graphics.draw(drawable, -self.width * 0.5, -self.height * 0.5, 0, self.width / dw, self.height / dh)
                if self.frontSpriteKey and not self.overlayActive then
                    drawFrontTexture(self)
                end
            else
                if maskShader then
                    love.graphics.setShader()
                end
                if self.shape == "circle" then
                    love.graphics.circle("fill", 0, 0, self.radius)
                elseif self.shape == "ellipse" then
                    love.graphics.ellipse("fill", 0, 0, self.width * 0.5, self.height * 0.5)
                else
                    local rad = (self.shape == "rounded") and math.min(16, math.min(self.width, self.height) * 0.2) or 0
                    love.graphics.rectangle("fill", -self.width * 0.5, -self.height * 0.5, self.width, self.height, rad, rad)
                end
            end
            if maskShader then
                love.graphics.setShader()
            end
        end
        Wetness.drawClippedMarks(self.wetMarks, drawMask)
    end

    if debugMode then
        for _, sr in ipairs(self.subRegions) do
            if sr.role == "cavity" then
                drawCavityDebugGuides(sr)
            end
        end
    end

    love.graphics.pop()

    if debugMode then
        local tx, ty = self:getRestPosition()
        love.graphics.setColor(1, 0.9, 0.35, 0.65)
        love.graphics.circle("line", tx, ty, 4)
        love.graphics.line(tx, ty, px, py)

        local tag = string.format("%s [f=%.2f m=%s]", self.id, self.followFactor, self.attachMode)
        love.graphics.setColor(0.05, 0.08, 0.12, 0.80)
        love.graphics.rectangle("fill", px - 72, py + self.height * 0.5 * self.scaleY + 4, 144, 16, 4, 4)
        love.graphics.setColor(0.88, 0.95, 1.0, 0.95)
        love.graphics.printf(tag, px - 72, py + self.height * 0.5 * self.scaleY + 5, 144, "center")
    end
end

function PartObject:drawOverlay(debugMode)
    if not self.visible or not self.frontSpriteKey or not self.overlayActive then
        return
    end

    local px, py = self:getWorldPosition()
    local comp, deformX, deformY = self:getCompression()
    local drawScaleX = self.scaleX * (1 + comp * 0.11)
    local drawScaleY = self.scaleY * (1 - comp * 0.08)

    love.graphics.push()
    love.graphics.translate(px + deformX, py + deformY)
    love.graphics.rotate(self.rotation)
    love.graphics.scale(drawScaleX, drawScaleY)

    drawFrontTexture(self)

    if #self.wetMarks > 0 then
        local maskShader = Wetness.getAlphaMaskShader()
        Wetness.drawClippedMarks(self.wetMarks, function()
            if maskShader then
                love.graphics.setShader(maskShader)
            end
            drawFrontTexture(self)
            if maskShader then
                love.graphics.setShader()
            end
        end)
    end

    if debugMode then
        for _, sr in ipairs(self.subRegions) do
            if sr.role == "cavity" then
                drawCavityDebugGuides(sr)
            end
        end
        love.graphics.setColor(0.06, 0.12, 0.14, 0.85)
        love.graphics.rectangle("fill", -64, -self.height * 0.5 - 20, 128, 16, 4, 4)
        love.graphics.setColor(0.36, 0.96, 0.80, 0.98)
        love.graphics.printf("OVERLAY ON TOP", -64, -self.height * 0.5 - 19, 128, "center")
    end

    love.graphics.pop()
end

return PartObject
