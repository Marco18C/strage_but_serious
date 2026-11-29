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

local POSE_VARIANTS = {
    single = true,
    front = true,
    angled = true,
    side = true
}

local POSE_VARIANT_ORDER = { "single", "front", "angled", "side" }

local function normalizePoseVariant(variant)
    if type(variant) ~= "string" then
        return nil
    end
    local lower = string.lower(variant)
    if POSE_VARIANTS[lower] then
        return lower
    end
    return nil
end

local function evalTransitionEase(t, easing)
    local u = clamp(t or 0, 0, 1)
    if easing == "linear" then
        return u
    elseif easing == "outCubic" then
        local inv = 1 - u
        return 1 - inv * inv * inv
    elseif easing == "inOutCubic" then
        if u < 0.5 then
            return 4 * u * u * u
        end
        local inv = -2 * u + 2
        return 1 - (inv * inv * inv) * 0.5
    end
    -- Default: smoothstep
    return u * u * (3 - 2 * u)
end

local function extractTextureKey(entry, fallback)
    if type(entry) == "string" then
        return entry
    elseif type(entry) == "table" then
        local key = entry.texture or entry.sprite or entry.key
        if type(key) == "string" then
            return key
        end
    end
    return fallback
end

local function extractVariantAngle(texEntry, varEntry, explicitMap, key)
    if type(explicitMap) == "table" and type(explicitMap[key]) == "number" then
        return explicitMap[key]
    end
    if type(varEntry) == "number" then
        return varEntry
    elseif type(varEntry) == "table" then
        local a = varEntry.angle or varEntry.rotation
        if type(a) == "number" then
            return a
        end
    end
    if type(texEntry) == "table" then
        local a = texEntry.angle or texEntry.rotation
        if type(a) == "number" then
            return a
        end
    end
    return nil
end

local function extractPivotPairFromTable(tbl)
    if type(tbl) ~= "table" then
        return nil, nil
    end
    local px = tbl.pivotOffsetX ~= nil and tbl.pivotOffsetX or tbl.offsetX
    local py = tbl.pivotOffsetY ~= nil and tbl.pivotOffsetY or tbl.offsetY
    if type(tbl.pivotOffset) == "table" then
        local sub = tbl.pivotOffset
        if px == nil then
            px = sub.pivotOffsetX ~= nil and sub.pivotOffsetX or (sub.offsetX ~= nil and sub.offsetX or (sub.x ~= nil and sub.x or sub[1]))
        end
        if py == nil then
            py = sub.pivotOffsetY ~= nil and sub.pivotOffsetY or (sub.offsetY ~= nil and sub.offsetY or (sub.y ~= nil and sub.y or sub[2]))
        end
    end
    if px == nil then
        px = tbl.x ~= nil and tbl.x or tbl[1]
    end
    if py == nil then
        py = tbl.y ~= nil and tbl.y or tbl[2]
    end
    return (type(px) == "number") and px or nil, (type(py) == "number") and py or nil
end

local function extractVariantPivot(texEntry, varEntry, explicitPivotMap, key, defaultX, defaultY)
    local px, py = nil, nil
    if type(explicitPivotMap) == "table" and type(explicitPivotMap[key]) == "table" then
        local epx, epy = extractPivotPairFromTable(explicitPivotMap[key])
        if epx ~= nil then px = epx end
        if epy ~= nil then py = epy end
    end
    if type(varEntry) == "table" then
        local vpx, vpy = extractPivotPairFromTable(varEntry)
        if px == nil and vpx ~= nil then px = vpx end
        if py == nil and vpy ~= nil then py = vpy end
    end
    if type(texEntry) == "table" then
        local tpx, tpy = extractPivotPairFromTable(texEntry)
        if px == nil and tpx ~= nil then px = tpx end
        if py == nil and tpy ~= nil then py = tpy end
    end
    return {
        x = px ~= nil and px or (defaultX or 0),
        y = py ~= nil and py or (defaultY or 0)
    }
end

local function clonePivotMap(map)
    local out = {}
    for _, vKey in ipairs(POSE_VARIANT_ORDER) do
        local p = map and map[vKey] or nil
        out[vKey] = {
            pivotOffsetX = (p and p.x) or 0,
            pivotOffsetY = (p and p.y) or 0
        }
    end
    return out
end

local function extractWorldPivotPairFromTable(tbl)
    if type(tbl) ~= "table" then
        return nil, nil
    end
    local wx = tbl.pivotOffX ~= nil and tbl.pivotOffX or tbl.worldPivotOffX
    local wy = tbl.pivotOffY ~= nil and tbl.pivotOffY or tbl.worldPivotOffY
    if type(tbl.pivotOff) == "table" then
        local sub = tbl.pivotOff
        if wx == nil then
            wx = sub.pivotOffX ~= nil and sub.pivotOffX or (sub.x ~= nil and sub.x or sub[1])
        end
        if wy == nil then
            wy = sub.pivotOffY ~= nil and sub.pivotOffY or (sub.y ~= nil and sub.y or sub[2])
        end
    end
    return (type(wx) == "number") and wx or nil, (type(wy) == "number") and wy or nil
end

local function extractVariantWorldPivot(texEntry, varEntry, explicitMap, key, defaultX, defaultY)
    local wx, wy = nil, nil
    if type(explicitMap) == "table" and type(explicitMap[key]) == "table" then
        local ex, ey = extractWorldPivotPairFromTable(explicitMap[key])
        if ex == nil and type(explicitMap[key].x) == "number" then ex = explicitMap[key].x end
        if ey == nil and type(explicitMap[key].y) == "number" then ey = explicitMap[key].y end
        if ex ~= nil then wx = ex end
        if ey ~= nil then wy = ey end
    end
    if type(varEntry) == "table" then
        local vx, vy = extractWorldPivotPairFromTable(varEntry)
        if wx == nil and vx ~= nil then wx = vx end
        if wy == nil and vy ~= nil then wy = vy end
    end
    if type(texEntry) == "table" then
        local tx, ty = extractWorldPivotPairFromTable(texEntry)
        if wx == nil and tx ~= nil then wx = tx end
        if wy == nil and ty ~= nil then wy = ty end
    end
    return {
        x = wx ~= nil and wx or (defaultX or 0),
        y = wy ~= nil and wy or (defaultY or 0)
    }
end

local function cloneWorldPivotMap(map)
    local out = {}
    for _, vKey in ipairs(POSE_VARIANT_ORDER) do
        local p = map and map[vKey] or nil
        out[vKey] = {
            pivotOffX = (p and p.x) or 0,
            pivotOffY = (p and p.y) or 0
        }
    end
    return out
end

local function makeVariantHitboxOffset(raw)
    raw = type(raw) == "table" and raw or {}
    return {
        localOffsetX = type(raw.localOffsetX) == "number" and raw.localOffsetX or 0,
        localOffsetY = type(raw.localOffsetY) == "number" and raw.localOffsetY or 0,
        worldOffsetX = type(raw.worldOffsetX) == "number" and raw.worldOffsetX or 0,
        worldOffsetY = type(raw.worldOffsetY) == "number" and raw.worldOffsetY or 0,
        radiusOffset = type(raw.radiusOffset) == "number" and raw.radiusOffset or 0
    }
end

local function cloneVariantHitboxOffset(src)
    return {
        localOffsetX = (src and src.localOffsetX) or 0,
        localOffsetY = (src and src.localOffsetY) or 0,
        worldOffsetX = (src and src.worldOffsetX) or 0,
        worldOffsetY = (src and src.worldOffsetY) or 0,
        radiusOffset = (src and src.radiusOffset) or 0
    }
end

local function applyVariantHitboxPatch(target, patch)
    if not target or type(patch) ~= "table" then
        return
    end
    if type(patch.localOffsetX) == "number" then target.localOffsetX = patch.localOffsetX end
    if type(patch.localOffsetY) == "number" then target.localOffsetY = patch.localOffsetY end
    if type(patch.worldOffsetX) == "number" then target.worldOffsetX = patch.worldOffsetX end
    if type(patch.worldOffsetY) == "number" then target.worldOffsetY = patch.worldOffsetY end
    if type(patch.radiusOffset) == "number" then target.radiusOffset = patch.radiusOffset end
end

local function lerpVariantHitboxOffset(dst, a, b, t)
    local ax = (a and a.localOffsetX) or 0
    local ay = (a and a.localOffsetY) or 0
    local awx = (a and a.worldOffsetX) or 0
    local awy = (a and a.worldOffsetY) or 0
    local ar = (a and a.radiusOffset) or 0
    local bx = (b and b.localOffsetX) or 0
    local by = (b and b.localOffsetY) or 0
    local bwx = (b and b.worldOffsetX) or 0
    local bwy = (b and b.worldOffsetY) or 0
    local br = (b and b.radiusOffset) or 0
    dst.localOffsetX = ax + (bx - ax) * t
    dst.localOffsetY = ay + (by - ay) * t
    dst.worldOffsetX = awx + (bwx - awx) * t
    dst.worldOffsetY = awy + (bwy - awy) * t
    dst.radiusOffset = ar + (br - ar) * t
end

local function patchVariantEndHitboxesFromRaw(targetPair, rawContainer)
    if not targetPair or type(rawContainer) ~= "table" then
        return
    end
    local hbMap = rawContainer.endHitboxes or rawContainer.hitboxOffsets or rawContainer.endHitboxOffsets
    if type(hbMap) == "table" then
        local bothPatch = hbMap.both or hbMap.all
        if type(bothPatch) == "table" then
            applyVariantHitboxPatch(targetPair.start, bothPatch)
            applyVariantHitboxPatch(targetPair["end"], bothPatch)
        end
        local sPatch = hbMap.start or hbMap.base or hbMap.begin or hbMap.origin or hbMap.a or hbMap[1]
        if type(sPatch) == "table" then
            applyVariantHitboxPatch(targetPair.start, sPatch)
        end
        local ePatch = hbMap["end"] or hbMap.tip or hbMap.pivot or hbMap.final or hbMap.b or hbMap[2]
        if type(ePatch) == "table" then
            applyVariantHitboxPatch(targetPair["end"], ePatch)
        end
    end
    local sDirect = rawContainer.startHitbox or rawContainer.hitboxStart
    if type(sDirect) == "table" then
        applyVariantHitboxPatch(targetPair.start, sDirect)
    end
    local eDirect = rawContainer.endHitbox or rawContainer.hitboxEnd
    if type(eDirect) == "table" then
        applyVariantHitboxPatch(targetPair["end"], eDirect)
    end
end

local function extractVariantEndHitboxes(texEntry, varEntry, explicitMap, key)
    local pair = {
        start = makeVariantHitboxOffset(nil),
        ["end"] = makeVariantHitboxOffset(nil)
    }
    if type(texEntry) == "table" then
        patchVariantEndHitboxesFromRaw(pair, texEntry)
    end
    if type(varEntry) == "table" then
        patchVariantEndHitboxesFromRaw(pair, varEntry)
    end
    if type(explicitMap) == "table" and type(explicitMap[key]) == "table" then
        local entry = explicitMap[key]
        if entry.start or entry["end"] or entry.both or entry.all or entry.base or entry.tip then
            patchVariantEndHitboxesFromRaw(pair, { endHitboxes = entry })
        else
            patchVariantEndHitboxesFromRaw(pair, entry)
        end
    end
    return pair
end

local function cloneVariantEndHitboxesPair(pair)
    return {
        start = cloneVariantHitboxOffset(pair and pair.start),
        ["end"] = cloneVariantHitboxOffset(pair and pair["end"])
    }
end

local function cloneVariantEndHitboxesMap(map)
    local out = {}
    for _, vKey in ipairs(POSE_VARIANT_ORDER) do
        out[vKey] = cloneVariantEndHitboxesPair(map and map[vKey])
    end
    return out
end

local function resolveSegment(limb, segRef)
    if not limb or not limb.segments then
        return nil, nil
    end
    if segRef == nil then
        return limb.segments[1], 1
    end
    if type(segRef) == "number" then
        return limb.segments[segRef], segRef
    end
    if type(segRef) == "string" then
        for idx, seg in ipairs(limb.segments) do
            if seg.id == segRef then
                return seg, idx
            end
        end
    end
    return nil, nil
end

local function ensureAngleBounds(seg, angle)
    if not seg or type(angle) ~= "number" then
        return
    end
    if angle < seg.minAngle then
        seg.minAngle = angle
        if seg.angleSpring then
            seg.angleSpring.minValue = angle
        end
    end
    if angle > seg.maxAngle then
        seg.maxAngle = angle
        if seg.angleSpring then
            seg.angleSpring.maxValue = angle
        end
    end
end

local function refreshSegmentVisualState(limb, seg)
    if not limb or not seg then
        return
    end
    local tr = seg.poseTransition
    if tr then
        if tr.useSmear and limb.multiTextureEnabled then
            seg.activeVariant = "smear"
            seg.activeTextureKey = seg.textures.smear
        else
            local v = limb.multiTextureEnabled and (seg.poseVariant or tr.fromVariant or "front") or "single"
            seg.activeVariant = v
            seg.activeTextureKey = seg.textures[v]
            seg.smearTimer = 0
            seg.shaderSmear = 0
        end
        return
    end
    local v = limb.multiTextureEnabled and (seg.poseVariant or "front") or "single"
    seg.activeVariant = v
    seg.activeTextureKey = seg.textures[v]
    seg.smearTimer = 0
    seg.shaderSmear = 0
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
    local animCfg = seg.activeVariantEndHitboxes and seg.activeVariantEndHitboxes[key] or nil
    local lox = ((cfg and cfg.localOffsetX) or 0) + ((animCfg and animCfg.localOffsetX) or 0)
    local loy = ((cfg and cfg.localOffsetY) or 0) + ((animCfg and animCfg.localOffsetY) or 0)
    local wox = ((cfg and cfg.worldOffsetX) or 0) + ((animCfg and animCfg.worldOffsetX) or 0)
    local woy = ((cfg and cfg.worldOffsetY) or 0) + ((animCfg and animCfg.worldOffsetY) or 0)
    local rOff = ((cfg and cfg.radiusOffset) or 0) + ((animCfg and animCfg.radiusOffset) or 0)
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
        defaultTransitionDuration = math.max(0, opts.transitionDuration or opts.smearDuration or 0.16),
        smearDuration = math.max(0, opts.transitionDuration or opts.smearDuration or 0.16),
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

        if rest < minA then minA = rest end
        if rest > maxA then maxA = rest end

        local tex = def.textures or {}
        local variantsDef = def.variants or {}
        local explicitAngles = def.variantAngles or def.poseAngles or def.variantRotations or {}
        local explicitPivots = def.variantPivotOffsets or def.posePivotOffsets or def.variantPivots or {}
        local explicitWorldPivots = def.variantWorldPivotOffsets or def.variantPivotOffs or {}
        local explicitVariantHitboxes = def.variantEndHitboxes or def.variantHitboxOffsets or {}
        local defOffX = def.offsetX or 0
        local defOffY = def.offsetY or 0
        local defWox = def.pivotOffX or 0
        local defWoy = def.pivotOffY or 0
        local prefix = self.id .. "_seg" .. tostring(idx)

        local segTextures = {
            single = extractTextureKey(tex.single or variantsDef.single, prefix .. "_single"),
            front  = extractTextureKey(tex.front  or variantsDef.front,  prefix .. "_front"),
            angled = extractTextureKey(tex.angled or variantsDef.angled, prefix .. "_angled"),
            side   = extractTextureKey(tex.side   or variantsDef.side,   prefix .. "_side"),
            smear  = extractTextureKey(tex.smear  or variantsDef.smear,  prefix .. "_smear")
        }

        local explicitSingle = extractVariantAngle(tex.single, variantsDef.single, explicitAngles, "single")
        local explicitFront  = extractVariantAngle(tex.front,  variantsDef.front,  explicitAngles, "front")
        local explicitAngled = extractVariantAngle(tex.angled, variantsDef.angled, explicitAngles, "angled")
        local explicitSide   = extractVariantAngle(tex.side,   variantsDef.side,   explicitAngles, "side")

        local variantAngles = {
            single = explicitSingle ~= nil and explicitSingle or rest,
            front  = explicitFront  ~= nil and explicitFront  or rest,
            angled = explicitAngled ~= nil and explicitAngled or clamp(rest + 0.38, minA, maxA),
            side   = explicitSide   ~= nil and explicitSide   or clamp(rest + 0.82, minA, maxA)
        }

        local variantPivotOffsets = {
            single = extractVariantPivot(tex.single, variantsDef.single, explicitPivots, "single", defOffX, defOffY),
            front  = extractVariantPivot(tex.front,  variantsDef.front,  explicitPivots, "front",  defOffX, defOffY),
            angled = extractVariantPivot(tex.angled, variantsDef.angled, explicitPivots, "angled", defOffX, defOffY),
            side   = extractVariantPivot(tex.side,   variantsDef.side,   explicitPivots, "side",   defOffX, defOffY)
        }

        local variantWorldPivotOffsets = {
            single = extractVariantWorldPivot(tex.single, variantsDef.single, explicitWorldPivots, "single", defWox, defWoy),
            front  = extractVariantWorldPivot(tex.front,  variantsDef.front,  explicitWorldPivots, "front",  defWox, defWoy),
            angled = extractVariantWorldPivot(tex.angled, variantsDef.angled, explicitWorldPivots, "angled", defWox, defWoy),
            side   = extractVariantWorldPivot(tex.side,   variantsDef.side,   explicitWorldPivots, "side",   defWox, defWoy)
        }

        local variantEndHitboxes = {
            single = extractVariantEndHitboxes(tex.single, variantsDef.single, explicitVariantHitboxes, "single"),
            front  = extractVariantEndHitboxes(tex.front,  variantsDef.front,  explicitVariantHitboxes, "front"),
            angled = extractVariantEndHitboxes(tex.angled, variantsDef.angled, explicitVariantHitboxes, "angled"),
            side   = extractVariantEndHitboxes(tex.side,   variantsDef.side,   explicitVariantHitboxes, "side")
        }

        for _, vKey in ipairs(POSE_VARIANT_ORDER) do
            local va = variantAngles[vKey]
            if va < minA then minA = va end
            if va > maxA then maxA = va end
        end

        local initVariant = normalizePoseVariant(def.initialVariant or def.poseVariant)
            or (self.multiTextureEnabled and "front" or "single")
        local initAngle = variantAngles[initVariant] or rest
        local initPivot = variantPivotOffsets[initVariant] or { x = defOffX, y = defOffY }
        local initWorldPivot = variantWorldPivotOffsets[initVariant] or { x = defWox, y = defWoy }
        local initVariantHb = variantEndHitboxes[initVariant] or cloneVariantEndHitboxesPair(nil)
        local initActiveVariant = self.multiTextureEnabled and initVariant or "single"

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
                value = initAngle,
                target = initAngle,
                k = def.k or 140,
                damping = def.damping or 10.5,
                mass = math.max(0.1, def.mass or 1.0),
                minValue = minA,
                maxValue = maxA
            }),
            worldAngle = initAngle,
            prevAngle = initAngle,
            angularVel = 0,
            prevAngularVel = 0,
            inertiaCoupling = def.inertiaCoupling or 0.42,
            offsetX = initPivot.x,
            offsetY = initPivot.y,
            worldPivotOffX = initWorldPivot.x,
            worldPivotOffY = initWorldPivot.y,
            pivotOffsetX = def.pivotOffsetX or 0,
            pivotOffsetY = def.pivotOffsetY or 0,
            localOffset = (def.localOffset ~= false),
            endHitboxes = {
                start = startHbCfg,
                ["end"] = endHbCfg
            },
            activeVariantEndHitboxes = cloneVariantEndHitboxesPair(initVariantHb),
            startHitbox = startHbCfg,
            endHitbox = endHbCfg,
            jointInX = self.baseX,
            jointInY = self.baseY,
            rotPivotX = self.baseX,
            rotPivotY = self.baseY,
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
            textures = segTextures,
            variantAngles = variantAngles,
            variantPivotOffsets = variantPivotOffsets,
            variantWorldPivotOffsets = variantWorldPivotOffsets,
            variantEndHitboxes = variantEndHitboxes,
            poseVariant = initVariant,
            poseTransition = nil,
            activeVariant = initActiveVariant,
            activeTextureKey = segTextures[initActiveVariant],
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
        seg.rotPivotX = px + (seg.worldPivotOffX or 0)
        seg.rotPivotY = py + (seg.worldPivotOffY or 0)

        local isLocal = (seg.localOffset ~= false)
        local offX, offY = applySegmentOffset(seg.offsetX, seg.offsetY, worldAngle, true)
        seg.x0 = seg.rotPivotX + offX
        seg.y0 = seg.rotPivotY + offY
        seg.x1 = seg.x0 + math.cos(worldAngle) * seg.length
        seg.y1 = seg.y0 + math.sin(worldAngle) * seg.length

        local pivX, pivY = applySegmentOffset(seg.pivotOffsetX, seg.pivotOffsetY, worldAngle, isLocal)
        seg.endPivotX = seg.x1 + pivX
        seg.endPivotY = seg.y1 + pivY

        if resetVelocityHistory then
            seg.prevMidX = (seg.x0 + seg.x1) * 0.5
            seg.prevMidY = (seg.y0 + seg.y1) * 0.5
        end

        refreshSegmentVisualState(self, seg)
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
    for _, seg in ipairs(self.segments) do
        refreshSegmentVisualState(self, seg)
    end
    return self
end

function Limb:isMultiTextureEnabled()
    return self.multiTextureEnabled == true
end

function Limb:setSegmentVariantConfig(segRef, variant, configOrAngle)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return self
    end

    if type(variant) == "table" and configOrAngle == nil then
        for k, v in pairs(variant) do
            self:setSegmentVariantConfig(segRef, k, v)
        end
        return self
    end

    local key = type(variant) == "string" and string.lower(variant) or nil
    if not key or (not POSE_VARIANTS[key] and key ~= "smear") then
        return self
    end

    if type(configOrAngle) == "number" then
        if POSE_VARIANTS[key] then
            seg.variantAngles[key] = configOrAngle
            ensureAngleBounds(seg, configOrAngle)
            if seg.poseVariant == key and not seg.poseTransition then
                seg.angleSpring:setTarget(configOrAngle)
            end
        end
    elseif type(configOrAngle) == "string" then
        seg.textures[key] = configOrAngle
        refreshSegmentVisualState(self, seg)
    elseif type(configOrAngle) == "table" then
        local texKey = extractTextureKey(configOrAngle, nil)
        if texKey then
            seg.textures[key] = texKey
        end
        if POSE_VARIANTS[key] then
            local ang = configOrAngle.angle
            if ang == nil then
                ang = configOrAngle.rotation
            end
            local needSync = false
            if type(ang) == "number" then
                seg.variantAngles[key] = ang
                ensureAngleBounds(seg, ang)
                if seg.poseVariant == key and not seg.poseTransition then
                    if configOrAngle.applyAngle == true then
                        seg.angleSpring.value = ang
                        seg.angleSpring.target = ang
                        seg.angleSpring.velocity = 0
                        needSync = true
                    else
                        seg.angleSpring:setTarget(ang)
                    end
                end
            end
            local pvx, pvy = extractPivotPairFromTable(configOrAngle)
            if pvx ~= nil or pvy ~= nil then
                local slot = seg.variantPivotOffsets[key]
                if pvx ~= nil then slot.x = pvx end
                if pvy ~= nil then slot.y = pvy end
                if seg.poseVariant == key and not seg.poseTransition then
                    seg.offsetX = slot.x
                    seg.offsetY = slot.y
                    needSync = true
                end
            end
            local wx, wy = extractWorldPivotPairFromTable(configOrAngle)
            if wx ~= nil or wy ~= nil then
                local wSlot = seg.variantWorldPivotOffsets[key]
                if wx ~= nil then wSlot.x = wx end
                if wy ~= nil then wSlot.y = wy end
                if seg.poseVariant == key and not seg.poseTransition then
                    seg.worldPivotOffX = wSlot.x
                    seg.worldPivotOffY = wSlot.y
                    needSync = true
                end
            end
            if configOrAngle.endHitboxes or configOrAngle.hitboxOffsets or configOrAngle.endHitboxOffsets
                or configOrAngle.startHitbox or configOrAngle.endHitbox
                or configOrAngle.hitboxStart or configOrAngle.hitboxEnd then
                patchVariantEndHitboxesFromRaw(seg.variantEndHitboxes[key], configOrAngle)
                if seg.poseVariant == key and not seg.poseTransition then
                    seg.activeVariantEndHitboxes = cloneVariantEndHitboxesPair(seg.variantEndHitboxes[key])
                end
            end
            if needSync then
                self:syncKinematicsOnly(true)
            end
        end
        refreshSegmentVisualState(self, seg)
    end

    return self
end

function Limb:setSegmentVariantAngles(segRef, angleMap)
    if type(angleMap) ~= "table" then
        return self
    end
    for k, ang in pairs(angleMap) do
        if type(ang) == "number" then
            self:setSegmentVariantConfig(segRef, k, ang)
        end
    end
    return self
end

function Limb:setSegmentVariantPivotOffset(segRef, variant, pox, poy)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return self
    end
    if type(variant) == "table" and pox == nil and poy == nil then
        for k, v in pairs(variant) do
            self:setSegmentVariantPivotOffset(segRef, k, v)
        end
        return self
    end
    local norm = normalizePoseVariant(variant)
    if not norm then
        return self
    end
    local slot = seg.variantPivotOffsets[norm]
    if type(pox) == "table" and poy == nil then
        local px, py = extractPivotPairFromTable(pox)
        if px ~= nil then slot.x = px end
        if py ~= nil then slot.y = py end
    else
        if type(pox) == "number" then slot.x = pox end
        if type(poy) == "number" then slot.y = poy end
    end
    if seg.poseVariant == norm and not seg.poseTransition then
        seg.offsetX = slot.x
        seg.offsetY = slot.y
        self:syncKinematicsOnly(true)
    end
    return self
end

function Limb:setSegmentVariantPivotOffsets(segRef, pivotMap)
    if type(pivotMap) ~= "table" then
        return self
    end
    for k, v in pairs(pivotMap) do
        if type(v) == "table" then
            self:setSegmentVariantPivotOffset(segRef, k, v)
        end
    end
    return self
end

function Limb:getSegmentVariantPivotOffset(segRef, variant)
    local seg = resolveSegment(self, segRef)
    local norm = normalizePoseVariant(variant)
    if not seg or not norm then
        return nil, nil
    end
    local slot = seg.variantPivotOffsets[norm]
    return (slot and slot.x) or 0, (slot and slot.y) or 0
end

function Limb:setSegmentVariantWorldPivotOffset(segRef, variant, wx, wy)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return self
    end
    if type(variant) == "table" and wx == nil and wy == nil then
        for k, v in pairs(variant) do
            self:setSegmentVariantWorldPivotOffset(segRef, k, v)
        end
        return self
    end
    local norm = normalizePoseVariant(variant)
    if not norm then
        return self
    end
    local slot = seg.variantWorldPivotOffsets[norm]
    if type(wx) == "table" and wy == nil then
        local px, py = extractWorldPivotPairFromTable(wx)
        if px == nil and type(wx.x) == "number" then px = wx.x end
        if py == nil and type(wx.y) == "number" then py = wx.y end
        if px ~= nil then slot.x = px end
        if py ~= nil then slot.y = py end
    else
        if type(wx) == "number" then slot.x = wx end
        if type(wy) == "number" then slot.y = wy end
    end
    if seg.poseVariant == norm and not seg.poseTransition then
        seg.worldPivotOffX = slot.x
        seg.worldPivotOffY = slot.y
        self:syncKinematicsOnly(true)
    end
    return self
end

function Limb:getSegmentVariantWorldPivotOffset(segRef, variant)
    local seg = resolveSegment(self, segRef)
    local norm = normalizePoseVariant(variant)
    if not seg or not norm then
        return nil, nil
    end
    local slot = seg.variantWorldPivotOffsets[norm]
    return (slot and slot.x) or 0, (slot and slot.y) or 0
end

function Limb:setSegmentVariantEndHitboxConfig(segRef, variant, endName, cfg)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return self
    end
    local norm = normalizePoseVariant(variant)
    if not norm then
        return self
    end
    local pair = seg.variantEndHitboxes[norm]
    if type(endName) == "table" and cfg == nil then
        patchVariantEndHitboxesFromRaw(pair, { endHitboxes = endName })
    else
        local key = normalizeEndKey(endName or "both")
        if key == "both" then
            applyVariantHitboxPatch(pair.start, cfg)
            applyVariantHitboxPatch(pair["end"], cfg)
        elseif key == "start" or key == "end" then
            applyVariantHitboxPatch(pair[key], cfg)
        end
    end
    if seg.poseVariant == norm and not seg.poseTransition then
        seg.activeVariantEndHitboxes = cloneVariantEndHitboxesPair(pair)
    end
    return self
end

function Limb:getSegmentVariantEndHitboxConfig(segRef, variant, endName)
    local seg = resolveSegment(self, segRef)
    local norm = normalizePoseVariant(variant)
    if not seg or not norm then
        return nil
    end
    local pair = seg.variantEndHitboxes[norm]
    if endName == nil then
        return cloneVariantEndHitboxesPair(pair)
    end
    local key = normalizeEndKey(endName)
    if key == "start" or key == "end" then
        return cloneVariantHitboxOffset(pair[key])
    end
    return nil
end

function Limb:getSegmentVariantAngle(segRef, variant)
    local seg = resolveSegment(self, segRef)
    local norm = normalizePoseVariant(variant)
    if not seg or not norm then
        return nil
    end
    return seg.variantAngles[norm]
end

function Limb:getSegmentVariantConfig(segRef, variant)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return nil
    end
    if variant == nil then
        local out = {
            smear = { variant = "smear", texture = seg.textures.smear }
        }
        for _, vKey in ipairs(POSE_VARIANT_ORDER) do
            local pv = seg.variantPivotOffsets[vKey]
            local wpv = seg.variantWorldPivotOffsets[vKey]
            local ang = seg.variantAngles[vKey]
            out[vKey] = {
                variant = vKey,
                texture = seg.textures[vKey],
                angle = ang,
                rotation = ang,
                pivotOffsetX = (pv and pv.x) or 0,
                pivotOffsetY = (pv and pv.y) or 0,
                pivotOffX = (wpv and wpv.x) or 0,
                pivotOffY = (wpv and wpv.y) or 0,
                endHitboxes = cloneVariantEndHitboxesPair(seg.variantEndHitboxes[vKey])
            }
        end
        return out
    end
    local key = type(variant) == "string" and string.lower(variant) or nil
    if key == "smear" then
        return { variant = "smear", texture = seg.textures.smear }
    end
    local norm = normalizePoseVariant(key)
    if not norm then
        return nil
    end
    local pv = seg.variantPivotOffsets[norm]
    local wpv = seg.variantWorldPivotOffsets[norm]
    local ang = seg.variantAngles[norm]
    return {
        variant = norm,
        texture = seg.textures[norm],
        angle = ang,
        rotation = ang,
        pivotOffsetX = (pv and pv.x) or 0,
        pivotOffsetY = (pv and pv.y) or 0,
        pivotOffX = (wpv and wpv.x) or 0,
        pivotOffY = (wpv and wpv.y) or 0,
        endHitboxes = cloneVariantEndHitboxesPair(seg.variantEndHitboxes[norm])
    }
end

function Limb:setSegmentPoseVariant(segRef, variant, transitionConfig)
    local seg = resolveSegment(self, segRef)
    if not seg then
        return false, "invalid_segment"
    end
    local norm = normalizePoseVariant(variant)
    if not norm then
        -- "smear" is strictly transition-only and cannot be selected directly as a static pose variant
        return false, "invalid_variant"
    end

    local overrideAngle = nil
    local overridePox, overridePoy = nil, nil
    local overrideWox, overrideWoy = nil, nil
    local duration = self.defaultTransitionDuration or self.smearDuration or 0.16
    local easing = "smoothstep"
    local useSmear = true

    if type(transitionConfig) == "number" then
        duration = math.max(0, transitionConfig)
    elseif type(transitionConfig) == "table" then
        if transitionConfig.duration ~= nil then
            duration = math.max(0, transitionConfig.duration)
        end
        if type(transitionConfig.easing) == "string" then
            easing = transitionConfig.easing
        end
        if transitionConfig.useSmear ~= nil then
            useSmear = (transitionConfig.useSmear == true)
        end
        overrideAngle = transitionConfig.angle
        if overrideAngle == nil then
            overrideAngle = transitionConfig.rotation
        end
        overridePox = transitionConfig.pivotOffsetX ~= nil and transitionConfig.pivotOffsetX or transitionConfig.offsetX
        overridePoy = transitionConfig.pivotOffsetY ~= nil and transitionConfig.pivotOffsetY or transitionConfig.offsetY
        if type(transitionConfig.pivotOffset) == "table" then
            local sub = transitionConfig.pivotOffset
            if overridePox == nil then
                overridePox = sub.pivotOffsetX ~= nil and sub.pivotOffsetX or (sub.offsetX ~= nil and sub.offsetX or (sub.x ~= nil and sub.x or sub[1]))
            end
            if overridePoy == nil then
                overridePoy = sub.pivotOffsetY ~= nil and sub.pivotOffsetY or (sub.offsetY ~= nil and sub.offsetY or (sub.y ~= nil and sub.y or sub[2]))
            end
        end
        overrideWox, overrideWoy = extractWorldPivotPairFromTable(transitionConfig)
    end

    local targetAngle = (type(overrideAngle) == "number") and overrideAngle
        or seg.variantAngles[norm]
        or seg.restAngle
    ensureAngleBounds(seg, targetAngle)

    local variantPv = seg.variantPivotOffsets and seg.variantPivotOffsets[norm] or nil
    local targetPivotX = (type(overridePox) == "number") and overridePox or ((variantPv and variantPv.x) or 0)
    local targetPivotY = (type(overridePoy) == "number") and overridePoy or ((variantPv and variantPv.y) or 0)

    local variantWpv = seg.variantWorldPivotOffsets and seg.variantWorldPivotOffsets[norm] or nil
    local targetWorldPivotX = (type(overrideWox) == "number") and overrideWox or ((variantWpv and variantWpv.x) or 0)
    local targetWorldPivotY = (type(overrideWoy) == "number") and overrideWoy or ((variantWpv and variantWpv.y) or 0)

    local targetEndHitboxes = cloneVariantEndHitboxesPair(seg.variantEndHitboxes and seg.variantEndHitboxes[norm])
    if type(transitionConfig) == "table" then
        patchVariantEndHitboxesFromRaw(targetEndHitboxes, transitionConfig)
    end

    if duration <= 0 then
        seg.poseTransition = nil
        seg.poseVariant = norm
        seg.smearTimer = 0
        seg.shaderSmear = 0
        seg.angleSpring.value = targetAngle
        seg.angleSpring.target = targetAngle
        seg.angleSpring.velocity = 0
        seg.offsetX = targetPivotX
        seg.offsetY = targetPivotY
        seg.worldPivotOffX = targetWorldPivotX
        seg.worldPivotOffY = targetWorldPivotY
        seg.activeVariantEndHitboxes = targetEndHitboxes
        refreshSegmentVisualState(self, seg)
        self:syncKinematicsOnly(false)
        return true, seg.activeVariant, targetAngle, targetPivotX, targetPivotY, targetWorldPivotX, targetWorldPivotY
    end

    local startAngle = seg.angleSpring:getValue()
    local smearEnabled = (useSmear and self.multiTextureEnabled == true)
    seg.poseTransition = {
        fromAngle = startAngle,
        toAngle = targetAngle,
        fromPivotX = seg.offsetX or 0,
        fromPivotY = seg.offsetY or 0,
        toPivotX = targetPivotX,
        toPivotY = targetPivotY,
        fromWorldPivotX = seg.worldPivotOffX or 0,
        fromWorldPivotY = seg.worldPivotOffY or 0,
        toWorldPivotX = targetWorldPivotX,
        toWorldPivotY = targetWorldPivotY,
        fromEndHitboxes = cloneVariantEndHitboxesPair(seg.activeVariantEndHitboxes),
        toEndHitboxes = targetEndHitboxes,
        fromVariant = seg.poseVariant or "front",
        toVariant = norm,
        elapsed = 0,
        duration = duration,
        easing = easing,
        useSmear = smearEnabled
    }
    seg.angleSpring:setTarget(targetAngle)
    seg.angleSpring.velocity = 0
    if smearEnabled then
        seg.smearTimer = duration
        seg.activeVariant = "smear"
        seg.activeTextureKey = seg.textures.smear
        seg.shaderSmear = 0.25
    else
        seg.smearTimer = 0
        seg.shaderSmear = 0
        refreshSegmentVisualState(self, seg)
    end
    return true, seg.activeVariant, targetAngle, targetPivotX, targetPivotY
end

function Limb:isTransitioning(segRef)
    if segRef ~= nil then
        local seg = resolveSegment(self, segRef)
        return (seg ~= nil and seg.poseTransition ~= nil)
    end
    for _, seg in ipairs(self.segments) do
        if seg.poseTransition ~= nil then
            return true
        end
    end
    return false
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

function Limb:triggerSmear(_duration)
    -- Smear is strictly reserved for active pose variant transitions.
    return self
end

function Limb:isSmearActive(segRef)
    if not self.multiTextureEnabled then
        return false
    end
    if segRef ~= nil then
        local seg = resolveSegment(self, segRef)
        return (seg ~= nil and seg.poseTransition ~= nil and seg.poseTransition.useSmear == true and seg.activeVariant == "smear")
    end
    for _, seg in ipairs(self.segments) do
        if seg.poseTransition ~= nil and seg.poseTransition.useSmear == true and seg.activeVariant == "smear" then
            return true
        end
    end
    return false
end

function Limb:swingBurst(angImp1, angImp2, _unused)
    if self.segments[1] then
        self:impulse(1, angImp1 or -5.5, (angImp1 or -5.5) * 14, -45)
    end
    if self.segments[2] then
        self:impulse(2, angImp2 or 4.5, (angImp2 or 4.5) * 12, -35)
    end
    return self
end

function Limb:getSegmentState(segIdx)
    local seg, resolvedIdx = resolveSegment(self, segIdx or 1)
    if not seg then
        return nil
    end
    local ax, ay = seg.sideASpring:getPosition()
    local bx, by = seg.sideBSpring:getPosition()
    local tr = seg.poseTransition
    local trProgress = tr and clamp(tr.elapsed / math.max(1e-6, tr.duration), 0, 1) or 0
    return {
        id = seg.id,
        jointInX = seg.jointInX,
        jointInY = seg.jointInY,
        rotPivotX = seg.rotPivotX,
        rotPivotY = seg.rotPivotY,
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
        poseVariant = seg.poseVariant,
        targetAngle = seg.angleSpring and seg.angleSpring.target or seg.restAngle,
        variantAngles = {
            single = seg.variantAngles.single,
            front = seg.variantAngles.front,
            angled = seg.variantAngles.angled,
            side = seg.variantAngles.side
        },
        variantPivotOffsets = clonePivotMap(seg.variantPivotOffsets),
        pivotOffX = seg.worldPivotOffX or 0,
        pivotOffY = seg.worldPivotOffY or 0,
        variantWorldPivotOffsets = cloneWorldPivotMap(seg.variantWorldPivotOffsets),
        activeVariantEndHitboxes = cloneVariantEndHitboxesPair(seg.activeVariantEndHitboxes),
        variantEndHitboxes = cloneVariantEndHitboxesMap(seg.variantEndHitboxes),
        transitioning = (tr ~= nil),
        transitionProgress = trProgress,
        activeVariant = seg.activeVariant,
        activeTextureKey = seg.activeTextureKey,
        smearActive = (seg.activeVariant == "smear"),
        shaderAx = seg.shaderAx,
        shaderAy = seg.shaderAy,
        shaderBx = seg.shaderBx,
        shaderBy = seg.shaderBy,
        shaderSmear = seg.shaderSmear,
        startHitbox = resolveEndHitbox(self, seg, resolvedIdx, "start"),
        endHitbox = resolveEndHitbox(self, seg, resolvedIdx, "end")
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
        local jAngle
        local tr = seg.poseTransition
        if tr then
            tr.elapsed = tr.elapsed + clamped
            local rawT = clamp(tr.elapsed / math.max(1e-6, tr.duration), 0, 1)
            local easedT = evalTransitionEase(rawT, tr.easing)
            jAngle = tr.fromAngle + (tr.toAngle - tr.fromAngle) * easedT
            seg.angleSpring.value = jAngle
            seg.angleSpring.target = tr.toAngle
            seg.angleSpring.velocity = 0
            seg.offsetX = tr.fromPivotX + (tr.toPivotX - tr.fromPivotX) * easedT
            seg.offsetY = tr.fromPivotY + (tr.toPivotY - tr.fromPivotY) * easedT
            seg.worldPivotOffX = (tr.fromWorldPivotX or 0) + ((tr.toWorldPivotX or 0) - (tr.fromWorldPivotX or 0)) * easedT
            seg.worldPivotOffY = (tr.fromWorldPivotY or 0) + ((tr.toWorldPivotY or 0) - (tr.fromWorldPivotY or 0)) * easedT
            if tr.fromEndHitboxes and tr.toEndHitboxes and seg.activeVariantEndHitboxes then
                lerpVariantHitboxOffset(seg.activeVariantEndHitboxes.start, tr.fromEndHitboxes.start, tr.toEndHitboxes.start, easedT)
                lerpVariantHitboxOffset(seg.activeVariantEndHitboxes["end"], tr.fromEndHitboxes["end"], tr.toEndHitboxes["end"], easedT)
            end

            if tr.elapsed + 1e-6 >= tr.duration then
                jAngle = tr.toAngle
                seg.angleSpring.value = tr.toAngle
                seg.angleSpring.target = tr.toAngle
                seg.offsetX = tr.toPivotX
                seg.offsetY = tr.toPivotY
                seg.worldPivotOffX = tr.toWorldPivotX or 0
                seg.worldPivotOffY = tr.toWorldPivotY or 0
                if tr.toEndHitboxes then
                    seg.activeVariantEndHitboxes = cloneVariantEndHitboxesPair(tr.toEndHitboxes)
                end
                seg.poseVariant = tr.toVariant
                seg.poseTransition = nil
                seg.smearTimer = 0
                seg.shaderSmear = 0
                refreshSegmentVisualState(self, seg)
            elseif tr.useSmear and self.multiTextureEnabled then
                seg.smearTimer = math.max(0, tr.duration - tr.elapsed)
                seg.activeVariant = "smear"
                seg.activeTextureKey = seg.textures.smear
                seg.shaderSmear = math.sin(math.pi * rawT)
            else
                seg.smearTimer = 0
                seg.shaderSmear = 0
                refreshSegmentVisualState(self, seg)
            end
        else
            if idx > 1 then
                local safeParentAccel = clamp(parentAngAccel, -55, 55)
                seg.angleSpring:impulse(-safeParentAccel * seg.inertiaCoupling * clamped)
            end
            jAngle = seg.angleSpring:update(clamped)
            seg.smearTimer = 0
            seg.shaderSmear = 0
            refreshSegmentVisualState(self, seg)
        end

        local worldAngle = (idx == 1) and jAngle or (parentAngle + jAngle)
        local prevAngularVel = seg.angularVel
        seg.angularVel = (worldAngle - seg.prevAngle) / clamped
        seg.prevAngle = worldAngle
        local angAccel = clamp((seg.angularVel - prevAngularVel) / clamped, -55, 55)

        seg.worldAngle = worldAngle
        seg.jointInX = px
        seg.jointInY = py
        seg.rotPivotX = px + (seg.worldPivotOffX or 0)
        seg.rotPivotY = py + (seg.worldPivotOffY or 0)

        local isLocal = (seg.localOffset ~= false)
        local offX, offY = applySegmentOffset(seg.offsetX, seg.offsetY, worldAngle, true)
        seg.x0 = seg.rotPivotX + offX
        seg.y0 = seg.rotPivotY + offY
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
            -- Offset connectors: jointIn -> rotPivot (global pivotOff) and rotPivot -> base (rotated pivotOffset)
            local rpx = seg.rotPivotX or seg.jointInX
            local rpy = seg.rotPivotY or seg.jointInY
            if (rpx - seg.jointInX) ^ 2 + (rpy - seg.jointInY) ^ 2 > 0.25 then
                love.graphics.setColor(0.95, 0.55, 0.98, 0.85)
                love.graphics.setLineWidth(1.4)
                love.graphics.line(seg.jointInX, seg.jointInY, rpx, rpy)
                love.graphics.circle("line", seg.jointInX, seg.jointInY, 3)
            end
            if (seg.x0 - rpx) ^ 2 + (seg.y0 - rpy) ^ 2 > 0.25 then
                love.graphics.setColor(0.36, 0.96, 0.82, 0.85)
                love.graphics.setLineWidth(1.4)
                love.graphics.line(rpx, rpy, seg.x0, seg.y0)
                love.graphics.circle("line", rpx, rpy, 3.5)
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

            -- Joint rotation pivot dot (debug only)
            love.graphics.setColor(self.accentColor[1], self.accentColor[2], self.accentColor[3], 0.85)
            love.graphics.circle("fill", rpx, rpy, idx == 1 and 6 or 5)
            love.graphics.setColor(0.08, 0.12, 0.18, 0.95)
            love.graphics.setLineWidth(1.5)
            love.graphics.circle("line", rpx, rpy, idx == 1 and 6 or 5)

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
