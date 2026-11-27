local Spring = require("src.motor.spring")
local Assets = require("src.assets")
local BodyMesh = require("src.motor.body_mesh")
local Wetness = require("src.motor.wetness")

local Limb = {}
Limb.__index = Limb

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function softLimit(v, limit)
    if limit <= 0 then
        return 0
    end
    return v / (1 + math.abs(v) / limit)
end

local function closestPointOnSegment(px, py, x1, y1, x2, y2)
    local vx = x2 - x1
    local vy = y2 - y1
    local lenSq = vx * vx + vy * vy
    if lenSq <= 1e-6 then
        return x1, y1, 0
    end
    local t = clamp(((px - x1) * vx + (py - y1) * vy) / lenSq, 0, 1)
    return x1 + vx * t, y1 + vy * t, t
end

local function applySegmentOffset(ox, oy, refAngle, isLocal)
    local x = ox or 0
    local y = oy or 0
    if x == 0 and y == 0 then
        return 0, 0
    end
    if not isLocal then
        return x, y
    end
    local rot = refAngle - math.pi * 0.5
    local c = math.cos(rot)
    local s = math.sin(rot)
    return x * c - y * s, x * s + y * c
end

local END_KEY_ALIASES = {
    start = "start",
    base = "start",
    begin = "start",
    origin = "start",
    a = "start",
    [1] = "start",
    ["end"] = "end",
    tip = "end",
    pivot = "end",
    final = "end",
    b = "end",
    [2] = "end",
    both = "both",
    all = "both"
}

local function normalizeEndKey(endName)
    if type(endName) == "string" then
        return END_KEY_ALIASES[string.lower(endName)]
    end
    return END_KEY_ALIASES[endName]
end

local function makeEndHitboxConfig(raw, fallback)
    raw = raw or {}
    fallback = fallback or {}
    local baseR = raw.baseRadius
    if baseR == nil then
        baseR = fallback.baseRadius
    end
    return {
        localOffsetX = raw.localOffsetX or fallback.localOffsetX or 0,
        localOffsetY = raw.localOffsetY or fallback.localOffsetY or 0,
        worldOffsetX = raw.worldOffsetX or fallback.worldOffsetX or 0,
        worldOffsetY = raw.worldOffsetY or fallback.worldOffsetY or 0,
        radiusOffset = raw.radiusOffset or fallback.radiusOffset or 0,
        baseRadius = (baseR ~= nil and baseR ~= false) and math.max(0, baseR) or nil
    }
end

local function applyEndHitboxPatch(target, patch)
    if not target or type(patch) ~= "table" then
        return
    end
    if patch.localOffsetX ~= nil then
        target.localOffsetX = patch.localOffsetX
    end
    if patch.localOffsetY ~= nil then
        target.localOffsetY = patch.localOffsetY
    end
    if patch.worldOffsetX ~= nil then
        target.worldOffsetX = patch.worldOffsetX
    end
    if patch.worldOffsetY ~= nil then
        target.worldOffsetY = patch.worldOffsetY
    end
    if patch.radiusOffset ~= nil then
        target.radiusOffset = patch.radiusOffset
    end
    if patch.baseRadius ~= nil then
        target.baseRadius = (patch.baseRadius == false) and nil or math.max(0, patch.baseRadius)
    end
end

local function resolveSegmentBaseRadius(seg)
    local rA = seg.baseWidth * 0.5 * seg.sideAScale
    local rB = seg.baseWidth * 0.5 * seg.sideBScale
    return (rA + rB) * 0.5
end

local function resolveEndHitbox(limb, seg, segIdx, endKey)
    local key = normalizeEndKey(endKey)
    if key ~= "start" then
        key = "end"
    end
    local bx = (key == "start") and seg.x0 or seg.x1
    local by = (key == "start") and seg.y0 or seg.y1
    local cfg = seg.endHitboxes and seg.endHitboxes[key] or nil
    local lox = (cfg and cfg.localOffsetX) or 0
    local loy = (cfg and cfg.localOffsetY) or 0
    local wox = (cfg and cfg.worldOffsetX) or 0
    local woy = (cfg and cfg.worldOffsetY) or 0
    local rOff = (cfg and cfg.radiusOffset) or 0
    local rotX, rotY = applySegmentOffset(lox, loy, seg.worldAngle, true)
    local baseR = (cfg and cfg.baseRadius ~= nil) and math.max(0, cfg.baseRadius) or resolveSegmentBaseRadius(seg)
    local effR = math.max(0, baseR + rOff)

    return {
        id = limb.id .. "_" .. seg.id .. "_" .. key,
        segIdx = segIdx,
        segId = seg.id,
        endKey = key,
        baseX = bx,
        baseY = by,
        x = bx + rotX + wox,
        y = by + rotY + woy,
        baseRadius = baseR,
        radiusOffset = rOff,
        radius = effR,
        localOffsetX = lox,
        localOffsetY = loy,
        worldOffsetX = wox,
        worldOffsetY = woy,
        vx = (key == "start") and (seg.vx * 0.5) or seg.vx,
        vy = (key == "start") and (seg.vy * 0.5) or seg.vy
    }
end

function Limb.new(opts)
    opts = opts or {}

    local startX = opts.x or opts.baseX or 540
    local startY = opts.y or opts.baseY or 410

    local self = setmetatable({
        id = opts.id or "limb_1",
        label = opts.label or "Extremidad",
        zIndex = opts.zIndex or 12,
        visible = (opts.visible ~= false),
        baseX = startX,
        baseY = startY,
        lastAnchorX = startX,
        lastAnchorY = startY,
        anchorOffsetX = opts.anchorOffsetX or 0,
        anchorOffsetY = opts.anchorOffsetY or 0,
        anchorNodeId = opts.anchorNodeId or nil,
        followFactor = (opts.followFactor ~= nil) and opts.followFactor or 1.0,
        multiTextureEnabled = (opts.multiTextureEnabled ~= false),
        shader = opts.shader or BodyMesh.getSoftDeformShader(),
        shaderEnabled = (opts.shaderEnabled ~= false),
        smearAngularThreshold = opts.smearAngularThreshold or 2.8,
        smearLinearThreshold = opts.smearLinearThreshold or 320,
        smearDuration = opts.smearDuration or 0.14,
        color = opts.color or { 0.22, 0.31, 0.44, 0.94 },
        borderColor = opts.borderColor or { 0.50, 0.80, 1.0, 0.96 },
        accentColor = opts.accentColor or { 0.40, 0.94, 0.82, 0.95 },
        wettable = (opts.wettable ~= false),
        wetnessGain = math.max(0, opts.wetnessGain or 1.0),
        dryRate = math.max(0, opts.dryRate or 0.0),
        maxWetMarks = math.max(8, opts.maxWetMarks or 64),
        time = 0,
        segments = {}
    }, Limb)

    local segDefs = opts.segments or {
        {
            id = "upper",
            length = 104,
            restAngle = math.pi * 0.60,
            minAngle = -1.25,
            maxAngle = 1.25,
            k = 130,
            damping = 10.5,
            baseWidth = 38,
            sideAScale = 1.45,
            sideBScale = 0.82,
            massK = 140,
            massDamping = 7.5,
            maxMassOffset = 22
        },
        {
            id = "lower",
            length = 92,
            restAngle = -0.32,
            minAngle = -1.45,
            maxAngle = 1.45,
            k = 150,
            damping = 11.0,
            baseWidth = 28,
            sideAScale = 1.15,
            sideBScale = 0.88,
            massK = 165,
            massDamping = 8.0,
            maxMassOffset = 18
        }
    }

    for idx, def in ipairs(segDefs) do
        local rest = def.restAngle or (idx == 1 and (math.pi * 0.5) or 0)
        local minA = (idx == 1) and (def.minAngle and (rest + def.minAngle) or (rest - 1.35))
            or (def.minAngle or -1.55)
        local maxA = (idx == 1) and (def.maxAngle and (rest + def.maxAngle) or (rest + 1.35))
            or (def.maxAngle or 1.55)

        local tex = def.textures or {}
        local prefix = self.id .. "_seg" .. tostring(idx)

        local limbHbDefaults = opts.endHitboxes or opts.endHitboxConfig or nil
        local limbSegDefaults = limbHbDefaults and (limbHbDefaults[idx] or limbHbDefaults[def.id]) or nil
        local flatSegFallback = {
            localOffsetX = def.hitboxLocalOffsetX or 0,
            localOffsetY = def.hitboxLocalOffsetY or 0,
            worldOffsetX = def.hitboxWorldOffsetX or 0,
            worldOffsetY = def.hitboxWorldOffsetY or 0,
            radiusOffset = def.hitboxRadiusOffset or 0,
            baseRadius = def.hitboxBaseRadius
        }
        local rawEndMap = def.endHitboxes or limbSegDefaults or {}
        local rawStartHb = def.startHitbox or def.baseHitbox
            or rawEndMap.start or rawEndMap.base or rawEndMap.begin or rawEndMap.origin or rawEndMap.a
            or (limbHbDefaults and (limbHbDefaults.start or limbHbDefaults.base))
        local rawEndHb = def.endHitbox or def.tipHitbox or def.pivotHitbox
            or rawEndMap["end"] or rawEndMap.tip or rawEndMap.pivot or rawEndMap.final or rawEndMap.b
            or (limbHbDefaults and (limbHbDefaults["end"] or limbHbDefaults.tip))
        local startHbCfg = makeEndHitboxConfig(rawStartHb, flatSegFallback)
        local endHbCfg = makeEndHitboxConfig(rawEndHb, flatSegFallback)

        self.segments[#self.segments + 1] = {
            id = def.id or ("seg_" .. tostring(idx)),
            length = math.max(16, def.length or 90),
            restAngle = rest,
            minAngle = minA,
            maxAngle = maxA,
            angleSpring = Spring.new1D({
                value = rest,
                target = rest,
                k = def.k or 140,
                damping = def.damping or 10.5,
                mass = math.max(0.1, def.mass or 1.0),
                minValue = minA,
                maxValue = maxA
            }),
            worldAngle = rest,
            prevAngle = rest,
            angularVel = 0,
            prevAngularVel = 0,
            inertiaCoupling = def.inertiaCoupling or 0.42,
            offsetX = def.offsetX or 0,
            offsetY = def.offsetY or 0,
            pivotOffsetX = def.pivotOffsetX or 0,
            pivotOffsetY = def.pivotOffsetY or 0,
            localOffset = (def.localOffset ~= false),
            endHitboxes = {
                start = startHbCfg,
                ["end"] = endHbCfg
            },
            startHitbox = startHbCfg,
            endHitbox = endHbCfg,
            jointInX = self.baseX,
            jointInY = self.baseY,
            x0 = self.baseX,
            y0 = self.baseY,
            x1 = self.baseX,
            y1 = self.baseY + (def.length or 90),
            endPivotX = self.baseX,
            endPivotY = self.baseY + (def.length or 90),
            prevMidX = nil,
            prevMidY = nil,
            vx = 0,
            vy = 0,
            baseWidth = def.baseWidth or 32,
            sideAScale = def.sideAScale or 1.35,
            sideBScale = def.sideBScale or 0.85,
            massSensitivity = def.massSensitivity or 0.14,
            sideASpring = Spring.new({
                x = 0,
                y = 0,
                targetX = 0,
                targetY = 0,
                k = def.massK or 145,
                damping = def.massDamping or 7.5,
                mass = def.massA or 1.0,
                maxOffset = def.maxMassOffset or 20
            }),
            sideBSpring = Spring.new({
                x = 0,
                y = 0,
                targetX = 0,
                targetY = 0,
                k = (def.massK or 145) * 1.08,
                damping = (def.massDamping or 7.5) * 1.05,
                mass = def.massB or 0.82,
                maxOffset = (def.maxMassOffset or 20) * 0.85
            }),
            textures = {
                single = tex.single or (prefix .. "_single"),
                front  = tex.front  or (prefix .. "_front"),
                angled = tex.angled or (prefix .. "_angled"),
                side   = tex.side   or (prefix .. "_side"),
                smear  = tex.smear  or (prefix .. "_smear")
            },
            activeVariant = self.multiTextureEnabled and "front" or "single",
            activeTextureKey = nil,
            smearTimer = 0,
            shaderAx = 0,
            shaderAy = 0,
            shaderBx = 0,
            shaderBy = 0,
            shaderSmear = 0,
            wetMarks = {}
        }
    end

    self:syncKinematicsOnly()
    return self
end

function Limb:syncKinematicsOnly(resetVelocityHistory)
    local px = (self.lastAnchorX or self.baseX) + self.anchorOffsetX
    local py = (self.lastAnchorY or self.baseY) + self.anchorOffsetY
    local parentAngle = 0
    for idx, seg in ipairs(self.segments) do
        local jAngle = seg.angleSpring:getValue()
        local worldAngle = (idx == 1) and jAngle or (parentAngle + jAngle)
        seg.worldAngle = worldAngle
        seg.jointInX = px
        seg.jointInY = py

        local refAngle = (idx == 1) and worldAngle or parentAngle
        local isLocal = (seg.localOffset ~= false)
        local offX, offY = applySegmentOffset(seg.offsetX, seg.offsetY, refAngle, isLocal)
        seg.x0 = px + offX
        seg.y0 = py + offY
        seg.x1 = seg.x0 + math.cos(worldAngle) * seg.length
        seg.y1 = seg.y0 + math.sin(worldAngle) * seg.length

        local pivX, pivY = applySegmentOffset(seg.pivotOffsetX, seg.pivotOffsetY, worldAngle, isLocal)
        seg.endPivotX = seg.x1 + pivX
        seg.endPivotY = seg.y1 + pivY

        if resetVelocityHistory then
            seg.prevMidX = (seg.x0 + seg.x1) * 0.5
            seg.prevMidY = (seg.y0 + seg.y1) * 0.5
        end

        seg.activeTextureKey = self.multiTextureEnabled and seg.textures[seg.activeVariant] or seg.textures.single
        px, py = seg.endPivotX, seg.endPivotY
        parentAngle = worldAngle
    end
    return self
end

function Limb:setSegmentOffset(segIdx, ox, oy, localOffset)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    if ox ~= nil then
        seg.offsetX = ox
    end
    if oy ~= nil then
        seg.offsetY = oy
    end
    if localOffset ~= nil then
        seg.localOffset = (localOffset == true)
    end
    self:syncKinematicsOnly(true)
    return self
end

function Limb:setSegmentPivotOffset(segIdx, pox, poy, localOffset)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    if pox ~= nil then
        seg.pivotOffsetX = pox
    end
    if poy ~= nil then
        seg.pivotOffsetY = poy
    end
    if localOffset ~= nil then
        seg.localOffset = (localOffset == true)
    end
    self:syncKinematicsOnly(true)
    return self
end

function Limb:setSegmentLocalOffset(segIdx, isLocal)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    seg.localOffset = (isLocal == true)
    self:syncKinematicsOnly(true)
    return self
end

function Limb:getSegmentOffset(segIdx)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return 0, 0, true, 0, 0
    end
    return seg.offsetX or 0, seg.offsetY or 0, (seg.localOffset ~= false), seg.pivotOffsetX or 0, seg.pivotOffsetY or 0
end

function Limb:setEndHitboxConfig(segIdx, endName, cfg)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    if type(endName) == "table" and cfg == nil then
        for k, subCfg in pairs(endName) do
            local key = normalizeEndKey(k)
            if key == "start" or key == "end" then
                applyEndHitboxPatch(seg.endHitboxes[key], subCfg)
            elseif key == "both" then
                applyEndHitboxPatch(seg.endHitboxes.start, subCfg)
                applyEndHitboxPatch(seg.endHitboxes["end"], subCfg)
            end
        end
        return self
    end

    local key = normalizeEndKey(endName or "both")
    if key == "both" then
        applyEndHitboxPatch(seg.endHitboxes.start, cfg)
        applyEndHitboxPatch(seg.endHitboxes["end"], cfg)
    elseif key == "start" or key == "end" then
        applyEndHitboxPatch(seg.endHitboxes[key], cfg)
    end
    return self
end

function Limb:getEndHitboxConfig(segIdx, endName)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return nil
    end
    if endName == nil then
        return seg.endHitboxes
    end
    local key = normalizeEndKey(endName)
    if key == "start" or key == "end" then
        return seg.endHitboxes[key]
    end
    return nil
end

function Limb:getEndHitbox(segIdx, endName)
    local idx = segIdx or 1
    local seg = self.segments[idx]
    if not seg then
        return nil
    end
    return resolveEndHitbox(self, seg, idx, endName or "start")
end

function Limb:getEndHitboxes()
    local list = {}
    for idx, seg in ipairs(self.segments) do
        list[#list + 1] = resolveEndHitbox(self, seg, idx, "start")
        list[#list + 1] = resolveEndHitbox(self, seg, idx, "end")
    end
    return list
end

function Limb:setMultiTextureEnabled(enabled)
    self.multiTextureEnabled = (enabled == true)
    return self
end

function Limb:isMultiTextureEnabled()
    return self.multiTextureEnabled == true
end

function Limb:setSegmentAsymmetry(segIdx, sideAScale, sideBScale)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    if sideAScale ~= nil then
        seg.sideAScale = math.max(0.25, sideAScale)
    end
    if sideBScale ~= nil then
        seg.sideBScale = math.max(0.25, sideBScale)
    end
    return self
end

function Limb:setTargetAngle(segIdx, angle)
    local seg = self.segments[segIdx or 1]
    if seg and angle ~= nil then
        seg.angleSpring:setTarget(clamp(angle, seg.minAngle, seg.maxAngle))
    end
    return self
end

function Limb:impulse(segIdx, angularImpulse, massImpulseX, massImpulseY)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return self
    end
    if angularImpulse and angularImpulse ~= 0 then
        seg.angleSpring:impulse(angularImpulse)
    end
    local mx = massImpulseX or 0
    local my = massImpulseY or 0
    if mx ~= 0 or my ~= 0 then
        seg.sideASpring:impulse(mx * seg.sideAScale, my * seg.sideAScale)
        seg.sideBSpring:impulse(mx * seg.sideBScale, my * seg.sideBScale)
    end
    return self
end

function Limb:triggerSmear(duration)
    local dur = duration or self.smearDuration
    for _, seg in ipairs(self.segments) do
        seg.smearTimer = math.max(seg.smearTimer, dur)
    end
    return self
end

function Limb:isSmearActive()
    for _, seg in ipairs(self.segments) do
        if seg.smearTimer > 0 then
            return true
        end
    end
    return false
end

function Limb:swingBurst(angImp1, angImp2, smearDur)
    if self.segments[1] then
        self:impulse(1, angImp1 or -5.5, (angImp1 or -5.5) * 14, -45)
    end
    if self.segments[2] then
        self:impulse(2, angImp2 or 4.5, (angImp2 or 4.5) * 12, -35)
    end
    if smearDur ~= 0 then
        self:triggerSmear(smearDur or self.smearDuration)
    end
    return self
end

function Limb:getSegmentState(segIdx)
    local seg = self.segments[segIdx or 1]
    if not seg then
        return nil
    end
    local ax, ay = seg.sideASpring:getPosition()
    local bx, by = seg.sideBSpring:getPosition()
    return {
        id = seg.id,
        jointInX = seg.jointInX,
        jointInY = seg.jointInY,
        x0 = seg.x0,
        y0 = seg.y0,
        x1 = seg.x1,
        y1 = seg.y1,
        endPivotX = seg.endPivotX,
        endPivotY = seg.endPivotY,
        offsetX = seg.offsetX or 0,
        offsetY = seg.offsetY or 0,
        pivotOffsetX = seg.pivotOffsetX or 0,
        pivotOffsetY = seg.pivotOffsetY or 0,
        localOffset = (seg.localOffset ~= false),
        length = seg.length,
        worldAngle = seg.worldAngle,
        angularVel = seg.angularVel,
        sideAOffsetX = ax,
        sideAOffsetY = ay,
        sideBOffsetX = bx,
        sideBOffsetY = by,
        sideAScale = seg.sideAScale,
        sideBScale = seg.sideBScale,
        activeVariant = seg.activeVariant,
        activeTextureKey = seg.activeTextureKey,
        smearActive = (seg.smearTimer > 0),
        shaderAx = seg.shaderAx,
        shaderAy = seg.shaderAy,
        shaderBx = seg.shaderBx,
        shaderBy = seg.shaderBy,
        shaderSmear = seg.shaderSmear,
        startHitbox = resolveEndHitbox(self, seg, segIdx or 1, "start"),
        endHitbox = resolveEndHitbox(self, seg, segIdx or 1, "end")
    }
end

function Limb:getCollisionCapsules()
    local list = {}
    for idx, seg in ipairs(self.segments) do
        local rA = seg.baseWidth * 0.5 * seg.sideAScale
        local rB = seg.baseWidth * 0.5 * seg.sideBScale
        local startHb = resolveEndHitbox(self, seg, idx, "start")
        local endHb = resolveEndHitbox(self, seg, idx, "end")
        list[#list + 1] = {
            id = self.id .. "_" .. seg.id,
            x1 = startHb.x,
            y1 = startHb.y,
            x2 = endHb.x,
            y2 = endHb.y,
            radius1 = startHb.radius,
            radius2 = endHb.radius,
            radiusA = rA,
            radiusB = rB,
            radius = (startHb.radius + endHb.radius) * 0.5,
            baseRadius = resolveSegmentBaseRadius(seg),
            startHitbox = startHb,
            endHitbox = endHb,
            vx = seg.vx,
            vy = seg.vy
        }
    end
    return list
end

function Limb:getCollisionNodes()
    local nodes = {}
    for idx, seg in ipairs(self.segments) do
        local startHb = resolveEndHitbox(self, seg, idx, "start")
        local endHb = resolveEndHitbox(self, seg, idx, "end")
        local midR = (startHb.radius + endHb.radius) * 0.5
        nodes[#nodes + 1] = {
            id = self.id .. "_pivot_" .. tostring(idx),
            x = startHb.x,
            y = startHb.y,
            vx = startHb.vx,
            vy = startHb.vy,
            radius = startHb.radius,
            snagFriction = 0.65,
            pinCloth = false,
            source = "limb_pivot"
        }
        nodes[#nodes + 1] = {
            id = self.id .. "_mid_" .. tostring(idx),
            x = (startHb.x + endHb.x) * 0.5,
            y = (startHb.y + endHb.y) * 0.5,
            vx = seg.vx,
            vy = seg.vy,
            radius = midR,
            snagFriction = 0.45,
            pinCloth = false,
            source = "limb_segment"
        }
        if idx < #self.segments then
            nodes[#nodes + 1] = {
                id = self.id .. "_end_" .. tostring(idx),
                x = endHb.x,
                y = endHb.y,
                vx = endHb.vx,
                vy = endHb.vy,
                radius = endHb.radius,
                snagFriction = 0.55,
                pinCloth = false,
                source = "limb_end"
            }
        end
    end
    local last = self.segments[#self.segments]
    if last then
        local tipHb = resolveEndHitbox(self, last, #self.segments, "end")
        nodes[#nodes + 1] = {
            id = self.id .. "_tip",
            x = tipHb.x,
            y = tipHb.y,
            vx = tipHb.vx,
            vy = tipHb.vy,
            radius = tipHb.radius,
            snagFriction = 0.55,
            pinCloth = false,
            source = "limb_tip"
        }
    end
    return nodes
end

function Limb:resolveClothPoint(px, py, pointRadius)
    local rx, ry = px, py
    local pr = pointRadius or 4
    local collided = false
    local hitId = nil

    for _, cap in ipairs(self:getCollisionCapsules()) do
        local cx, cy, t = closestPointOnSegment(rx, ry, cap.x1, cap.y1, cap.x2, cap.y2)
        local r1 = cap.radius1 or cap.radius or 0
        local r2 = cap.radius2 or cap.radius or 0
        local capR = r1 + (r2 - r1) * t
        if capR > 1e-4 then
            local minDist = capR + pr
            local dx = rx - cx
            local dy = ry - cy
            local distSq = dx * dx + dy * dy
            if distSq < minDist * minDist then
                local dist = math.sqrt(distSq)
                local nx, ny = 0, -1
                if dist > 1e-5 then
                    nx, ny = dx / dist, dy / dist
                end
                rx = cx + nx * minDist
                ry = cy + ny * minDist
                collided = true
                hitId = cap.id
            end
        end
    end

    return rx, ry, collided, hitId
end

local function worldToSegmentLocal(seg, wx, wy)
    local dx = wx - seg.x0
    local dy = wy - seg.y0
    local rot = seg.worldAngle - math.pi * 0.5
    local c = math.cos(-rot)
    local s = math.sin(-rot)
    return dx * c - dy * s, dx * s + dy * c
end

function Limb:hitTestSegment(wx, wy, pad)
    if not self.visible then
        return false, nil
    end
    local extra = pad or 0
    local bestDist = math.huge
    local bestSegIdx = nil
    for idx, cap in ipairs(self:getCollisionCapsules()) do
        local cx, cy, t = closestPointOnSegment(wx, wy, cap.x1, cap.y1, cap.x2, cap.y2)
        local r1 = cap.radius1 or cap.radius or 0
        local r2 = cap.radius2 or cap.radius or 0
        local capR = r1 + (r2 - r1) * t
        local effR = capR + extra
        if effR > 0 then
            local dx = wx - cx
            local dy = wy - cy
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist <= effR and dist < bestDist then
                bestDist = dist
                bestSegIdx = idx
            end
        end
    end
    return (bestSegIdx ~= nil), bestSegIdx, bestDist
end

function Limb:addWetMark(segIdx, wx, wy, radius, color, amount)
    if not self.visible or self.wettable == false then
        return nil
    end
    local seg = self.segments[segIdx or 1]
    if not seg then
        return nil
    end
    local lx, ly = worldToSegmentLocal(seg, wx, wy)
    local mark = Wetness.makeLocalMark(lx, ly, radius or 8, color, (amount or 1.0) * (self.wetnessGain or 1.0))
    if #seg.wetMarks >= (self.maxWetMarks or 64) then
        table.remove(seg.wetMarks, 1)
    end
    seg.wetMarks[#seg.wetMarks + 1] = mark
    return mark
end

function Limb:applyWetness(wx, wy, radius, color, amount)
    local hit, segIdx = self:hitTestSegment(wx, wy, (radius or 8) * 0.65)
    if hit and segIdx then
        return self:addWetMark(segIdx, wx, wy, radius, color, amount) ~= nil, segIdx
    end
    return false, nil
end

function Limb:updateWetness(dt)
    local dry = self.dryRate or 0
    if dry <= 0 or (dt or 0) <= 0 then
        return
    end
    local dec = dry * dt
    for _, seg in ipairs(self.segments) do
        for i = #seg.wetMarks, 1, -1 do
            local m = seg.wetMarks[i]
            m.wetness = (m.wetness or 1.0) - dec
            if m.wetness <= 0.01 then
                table.remove(seg.wetMarks, i)
            end
        end
    end
end

function Limb:clearWetMarks()
    for _, seg in ipairs(self.segments) do
        seg.wetMarks = {}
    end
    return self
end

function Limb:getWetMarkCount()
    local total = 0
    for _, seg in ipairs(self.segments) do
        total = total + #seg.wetMarks
    end
    return total
end

function Limb:update(dt, entity, bodyMesh)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end
    self.time = self.time + clamped

    local anchorX, anchorY = self.baseX, self.baseY
    if bodyMesh and self.anchorNodeId and bodyMesh.getNodeWorldPosition then
        local nx, ny = bodyMesh:getNodeWorldPosition(self.anchorNodeId)
        anchorX = self.baseX + (nx - self.baseX) * self.followFactor
        anchorY = self.baseY + (ny - self.baseY) * self.followFactor
        if self.followFactor >= 0.99 then
            anchorX, anchorY = nx, ny
        end
    elseif entity then
        local ex, ey = entity:getWorldPosition()
        local rx, ry = entity:getRestPosition()
        anchorX = self.baseX + (ex - rx) * self.followFactor
        anchorY = self.baseY + (ey - ry) * self.followFactor
    end

    self.lastAnchorX = anchorX
    self.lastAnchorY = anchorY

    local px = anchorX + self.anchorOffsetX
    local py = anchorY + self.anchorOffsetY
    local parentAngle = 0
    local parentAngAccel = 0

    for idx, seg in ipairs(self.segments) do
        if idx > 1 then
            local safeParentAccel = clamp(parentAngAccel, -55, 55)
            seg.angleSpring:impulse(-safeParentAccel * seg.inertiaCoupling * clamped)
        end

        local jAngle = seg.angleSpring:update(clamped)
        local worldAngle = (idx == 1) and jAngle or (parentAngle + jAngle)
        local prevAngularVel = seg.angularVel
        seg.angularVel = (worldAngle - seg.prevAngle) / clamped
        seg.prevAngle = worldAngle
        local angAccel = clamp((seg.angularVel - prevAngularVel) / clamped, -55, 55)

        seg.worldAngle = worldAngle
        seg.jointInX = px
        seg.jointInY = py

        local refAngle = (idx == 1) and worldAngle or parentAngle
        local isLocal = (seg.localOffset ~= false)
        local offX, offY = applySegmentOffset(seg.offsetX, seg.offsetY, refAngle, isLocal)
        seg.x0 = px + offX
        seg.y0 = py + offY
        seg.x1 = seg.x0 + math.cos(worldAngle) * seg.length
        seg.y1 = seg.y0 + math.sin(worldAngle) * seg.length

        local pivX, pivY = applySegmentOffset(seg.pivotOffsetX, seg.pivotOffsetY, worldAngle, isLocal)
        seg.endPivotX = seg.x1 + pivX
        seg.endPivotY = seg.y1 + pivY

        local midX = (seg.x0 + seg.x1) * 0.5
        local midY = (seg.y0 + seg.y1) * 0.5
        local prevVx, prevVy = seg.vx, seg.vy
        if seg.prevMidX ~= nil then
            seg.vx = (midX - seg.prevMidX) / clamped
            seg.vy = (midY - seg.prevMidY) / clamped
        end
        seg.prevMidX = midX
        seg.prevMidY = midY

        local ax = clamp((seg.vx - prevVx) / clamped, -2200, 2200)
        local ay = clamp((seg.vy - prevVy) / clamped, -2200, 2200)

        -- Bone tangent (tx, ty) and right-hand normal (nx, ny)
        local tx = math.cos(worldAngle)
        local ty = math.sin(worldAngle)
        local nx = -ty
        local ny = tx

        local accelLat = ax * nx + ay * ny
        local accelAx = ax * tx + ay * ty

        -- Inertial soft-mass displacement around rigid bone
        local sens = seg.massSensitivity
        seg.sideASpring:addForce(-accelLat * sens * seg.sideAScale, -accelAx * sens * seg.sideAScale)
        seg.sideBSpring:addForce(-accelLat * sens * seg.sideBScale, -accelAx * sens * seg.sideBScale)
        local curAx, curAy = seg.sideASpring:update(clamped)
        local curBx, curBy = seg.sideBSpring:update(clamped)

        local smoothAlpha = clamp(clamped * 24, 0, 1)
        seg.shaderAx = seg.shaderAx + (curAx - seg.shaderAx) * smoothAlpha
        seg.shaderAy = seg.shaderAy + (curAy - seg.shaderAy) * smoothAlpha
        seg.shaderBx = seg.shaderBx + (curBx - seg.shaderBx) * smoothAlpha
        seg.shaderBy = seg.shaderBy + (curBy - seg.shaderBy) * smoothAlpha

        local tipSpeed = math.sqrt(seg.vx * seg.vx + seg.vy * seg.vy)
        if math.abs(seg.angularVel) >= self.smearAngularThreshold or tipSpeed >= self.smearLinearThreshold then
            seg.smearTimer = self.smearDuration
        else
            seg.smearTimer = math.max(0, seg.smearTimer - clamped)
        end

        local targetSmear = (self.multiTextureEnabled and self.smearDuration > 0)
            and clamp(seg.smearTimer / self.smearDuration, 0, 1) or 0
        seg.shaderSmear = seg.shaderSmear + (targetSmear - seg.shaderSmear) * smoothAlpha

        if not self.multiTextureEnabled then
            seg.activeVariant = "single"
            seg.activeTextureKey = seg.textures.single
        elseif seg.smearTimer > 0 then
            seg.activeVariant = "smear"
            seg.activeTextureKey = seg.textures.smear
        else
            local relAngle = math.abs(jAngle - seg.restAngle)
            if relAngle < 0.22 then
                seg.activeVariant = "front"
                seg.activeTextureKey = seg.textures.front
            elseif relAngle < 0.62 then
                seg.activeVariant = "angled"
                seg.activeTextureKey = seg.textures.angled
            else
                seg.activeVariant = "side"
                seg.activeTextureKey = seg.textures.side
            end
        end

        px = seg.endPivotX
        py = seg.endPivotY
        parentAngle = worldAngle
        parentAngAccel = angAccel
    end
end

function Limb:draw(debugMode)
    if not self.visible then
        return
    end

    for idx, seg in ipairs(self.segments) do
        local segW = math.floor(seg.baseWidth * (seg.sideAScale + seg.sideBScale) + 28 + 0.5)
        local segH = math.floor(seg.length + 20 + 0.5)
        local isSmear = (seg.activeVariant == "smear")

        local drawable = Assets.get(seg.activeTextureKey, segW, segH, {
            shape = isSmear and "limb_smear" or "limb_segment",
            sideAScale = seg.sideAScale,
            sideBScale = seg.sideBScale,
            sideTag = string.format("%.2f_%.2f_%s", seg.sideAScale, seg.sideBScale, seg.activeVariant),
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local dw, dh = drawable:getDimensions()

        local usedShader = false
        if self.shader and self.shaderEnabled then
            local maxUv = 0.14
            local uxA = softLimit(seg.shaderAx / math.max(1, segW), maxUv)
            local uyA = softLimit(seg.shaderAy / math.max(1, segH), maxUv)
            local uxB = softLimit(seg.shaderBx / math.max(1, segW), maxUv)
            local uyB = softLimit(seg.shaderBy / math.max(1, segH), maxUv)
            local bulge = softLimit((seg.shaderAx - seg.shaderBx) / 56, 0.35)
            local asym = clamp((seg.sideAScale - seg.sideBScale) * 0.25, -0.4, 0.4)

            self.shader:send("uSideAOffset", { uxA, uyA })
            self.shader:send("uSideBOffset", { uxB, uyB })
            self.shader:send("uBulge", bulge)
            self.shader:send("uAsymmetry", asym)
            self.shader:send("uTime", self.time)
            self.shader:send("uSmear", clamp(seg.shaderSmear, 0, 1))
            love.graphics.setShader(self.shader)
            usedShader = true
        end

        local sx = segW / dw
        local sy = segH / dh
        local pivotOy = 10 * (dh / segH)
        local drawRot = seg.worldAngle - math.pi * 0.5

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(drawable, seg.x0, seg.y0, drawRot, sx, sy, dw * 0.5, pivotOy)

        if usedShader then
            love.graphics.setShader()
        end

        if #seg.wetMarks > 0 then
            local maskShader = Wetness.getAlphaMaskShader()
            love.graphics.push()
            love.graphics.translate(seg.x0, seg.y0)
            love.graphics.rotate(drawRot)
            Wetness.drawClippedMarks(seg.wetMarks, function()
                if maskShader then
                    love.graphics.setShader(maskShader)
                end
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(drawable, 0, 0, 0, sx, sy, dw * 0.5, pivotOy)
                if maskShader then
                    love.graphics.setShader()
                end
            end)
            love.graphics.pop()
        end

        -- Joint pivot dot
        love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.85)
        love.graphics.circle("fill", seg.x0, seg.y0, idx == 1 and 6 or 5)
        love.graphics.setColor(0.08, 0.12, 0.18, 0.95)
        love.graphics.setLineWidth(1.5)
        love.graphics.circle("line", seg.x0, seg.y0, idx == 1 and 6 or 5)
    end

    if debugMode then
        for _, cap in ipairs(self:getCollisionCapsules()) do
            local r1 = cap.radius1 or cap.radius or 0
            local r2 = cap.radius2 or cap.radius or 0

            love.graphics.setColor(0.95, 0.80, 0.34, 0.62)
            love.graphics.setLineWidth(1.4)
            if r1 > 0 then
                love.graphics.circle("line", cap.x1, cap.y1, r1)
            else
                love.graphics.line(cap.x1 - 4, cap.y1 - 4, cap.x1 + 4, cap.y1 + 4)
                love.graphics.line(cap.x1 - 4, cap.y1 + 4, cap.x1 + 4, cap.y1 - 4)
            end
            if r2 > 0 then
                love.graphics.circle("line", cap.x2, cap.y2, r2)
            else
                love.graphics.line(cap.x2 - 4, cap.y2 - 4, cap.x2 + 4, cap.y2 + 4)
                love.graphics.line(cap.x2 - 4, cap.y2 + 4, cap.x2 + 4, cap.y2 - 4)
            end

            -- Visual capsule edges connecting endpoint radii
            local cdx, cdy = cap.x2 - cap.x1, cap.y2 - cap.y1
            local clen = math.sqrt(cdx * cdx + cdy * cdy)
            if clen > 1e-4 and (r1 > 0 or r2 > 0) then
                local cnx, cny = -cdy / clen, cdx / clen
                love.graphics.setColor(0.95, 0.80, 0.34, 0.28)
                love.graphics.setLineWidth(1.1)
                love.graphics.line(cap.x1 + cnx * r1, cap.y1 + cny * r1, cap.x2 + cnx * r2, cap.y2 + cny * r2)
                love.graphics.line(cap.x1 - cnx * r1, cap.y1 - cny * r1, cap.x2 - cnx * r2, cap.y2 - cny * r2)
            end

            -- Endpoint hitbox offset indicators from segment base/tip
            local sh = cap.startHitbox
            if sh and ((sh.x - sh.baseX) ^ 2 + (sh.y - sh.baseY) ^ 2 > 0.25) then
                love.graphics.setColor(0.36, 0.94, 0.96, 0.85)
                love.graphics.setLineWidth(1.3)
                love.graphics.line(sh.baseX, sh.baseY, sh.x, sh.y)
                love.graphics.circle("fill", sh.x, sh.y, 2.8)
            end
            local eh = cap.endHitbox
            if eh and ((eh.x - eh.baseX) ^ 2 + (eh.y - eh.baseY) ^ 2 > 0.25) then
                love.graphics.setColor(0.98, 0.68, 0.32, 0.85)
                love.graphics.setLineWidth(1.3)
                love.graphics.line(eh.baseX, eh.baseY, eh.x, eh.y)
                love.graphics.circle("fill", eh.x, eh.y, 2.8)
            end
        end

        for idx, seg in ipairs(self.segments) do
            -- Offset connectors (jointIn -> base, tip -> endPivot) when non-zero
            if (seg.x0 - seg.jointInX) ^ 2 + (seg.y0 - seg.jointInY) ^ 2 > 0.25 then
                love.graphics.setColor(0.95, 0.55, 0.98, 0.85)
                love.graphics.setLineWidth(1.4)
                love.graphics.line(seg.jointInX, seg.jointInY, seg.x0, seg.y0)
                love.graphics.circle("line", seg.jointInX, seg.jointInY, 3)
            end
            if (seg.endPivotX - seg.x1) ^ 2 + (seg.endPivotY - seg.y1) ^ 2 > 0.25 then
                love.graphics.setColor(0.55, 0.85, 1.0, 0.85)
                love.graphics.setLineWidth(1.4)
                love.graphics.line(seg.x1, seg.y1, seg.endPivotX, seg.endPivotY)
                love.graphics.circle("line", seg.endPivotX, seg.endPivotY, 3)
            end

            -- Rigid bone axis
            love.graphics.setColor(1.0, 0.96, 0.45, 0.92)
            love.graphics.setLineWidth(2.2)
            love.graphics.line(seg.x0, seg.y0, seg.x1, seg.y1)

            local midX = (seg.x0 + seg.x1) * 0.5
            local midY = (seg.y0 + seg.y1) * 0.5
            local tx = math.cos(seg.worldAngle)
            local ty = math.sin(seg.worldAngle)
            local nx = -ty
            local ny = tx
            local ax, ay = seg.sideASpring:getPosition()
            local bx, by = seg.sideBSpring:getPosition()

            local massAx = midX + nx * (14 * seg.sideAScale + ax) + tx * ay
            local massAy = midY + ny * (14 * seg.sideAScale + ax) + ty * ay
            local massBx = midX - nx * (14 * seg.sideBScale - bx) + tx * by
            local massBy = midY - ny * (14 * seg.sideBScale - bx) + ty * by

            love.graphics.setColor(0.36, 0.95, 0.78, 0.90)
            love.graphics.line(midX, midY, massAx, massAy)
            love.graphics.circle("fill", massAx, massAy, 4)

            love.graphics.setColor(0.98, 0.52, 0.42, 0.90)
            love.graphics.line(midX, midY, massBx, massBy)
            love.graphics.circle("fill", massBx, massBy, 4)

            love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
            love.graphics.print(string.format("S%d:%s", idx, seg.activeVariant), midX + 10, midY - 8)
        end
    end
end

return Limb
