local Wetness = {}
Wetness.__index = Wetness

local cachedClothShader = nil
local cachedAlphaMaskShader = nil

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function randRange(a, b)
    return a + math.random() * (b - a)
end

local CLOTH_WET_GLSL = [[
extern number uWetDarkenFactor;
extern number uWetSaturationBoost;

vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc)
{
    vec4 texel = Texel(tex, tc);
    float wet = clamp(color.r, 0.0, 1.0);
    float luma = dot(texel.rgb, vec3(0.299, 0.587, 0.114));
    vec3 enriched = mix(vec3(luma), texel.rgb, 1.0 + wet * uWetSaturationBoost);
    float shade = clamp(1.0 - wet * uWetDarkenFactor, 0.12, 1.0);
    vec3 tinted = enriched * vec3(color.g, color.b, 1.0) * shade;
    return vec4(clamp(tinted, 0.0, 1.0), texel.a * color.a);
}
]]

local ALPHA_MASK_GLSL = [[
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc)
{
    vec4 texel = Texel(tex, tc);
    if (texel.a * color.a < 0.05) {
        discard;
    }
    return vec4(1.0, 1.0, 1.0, 1.0);
}
]]

function Wetness.getClothDarkenShader()
    if (not cachedClothShader) and love and love.graphics and love.graphics.newShader then
        local ok, shader = pcall(love.graphics.newShader, CLOTH_WET_GLSL)
        if ok and shader then
            cachedClothShader = shader
        end
    end
    return cachedClothShader
end

function Wetness.getAlphaMaskShader()
    if (not cachedAlphaMaskShader) and love and love.graphics and love.graphics.newShader then
        local ok, shader = pcall(love.graphics.newShader, ALPHA_MASK_GLSL)
        if ok and shader then
            cachedAlphaMaskShader = shader
        end
    end
    return cachedAlphaMaskShader
end

function Wetness.makeLocalMark(lx, ly, radius, color, amount)
    local r = math.max(2, radius or 8)
    local c = color or { 0.36, 0.88, 0.98, 0.72 }
    local alpha = clamp((c[4] or 0.72) * randRange(0.70, 0.95) * clamp(amount or 1.0, 0.3, 1.5), 0.18, 0.92)
    local lobes = {}
    for _ = 1, 3 do
        local ang = randRange(0, math.pi * 2)
        local dist = r * randRange(0.35, 0.92)
        lobes[#lobes + 1] = {
            dx = math.cos(ang) * dist,
            dy = math.sin(ang) * dist,
            r = r * randRange(0.28, 0.52)
        }
    end
    return {
        lx = lx or 0,
        ly = ly or 0,
        radius = r,
        color = { c[1] or 0.36, c[2] or 0.88, c[3] or 0.98 },
        alpha = alpha,
        wetness = 1.0,
        lobes = lobes
    }
end

function Wetness.drawClippedMarks(marks, maskFn)
    if (not marks) or #marks == 0 or (type(maskFn) ~= "function") then
        return
    end

    local prevShader = love.graphics.getShader()
    love.graphics.stencil(maskFn, "replace", 1, false)
    love.graphics.setShader(prevShader)
    love.graphics.setStencilTest("greater", 0)

    for _, m in ipairs(marks) do
        local wAlpha = (m.alpha or 0.7) * clamp(m.wetness or 1.0, 0, 1)
        if wAlpha > 0.01 then
            local col = m.color
            local r = m.radius
            love.graphics.setColor(col[1], col[2], col[3], wAlpha * 0.32)
            love.graphics.circle("fill", m.lx, m.ly, r * 1.28)

            love.graphics.setColor(col[1], col[2], col[3], wAlpha)
            love.graphics.circle("fill", m.lx, m.ly, r)

            if m.lobes then
                for _, l in ipairs(m.lobes) do
                    love.graphics.setColor(col[1], col[2], col[3], wAlpha * 0.80)
                    love.graphics.circle("fill", m.lx + l.dx, m.ly + l.dy, l.r)
                end
            end

            love.graphics.setColor(1, 1, 1, wAlpha * 0.34)
            love.graphics.circle("fill", m.lx - r * 0.24, m.ly - r * 0.24, math.max(1.2, r * 0.24))
        end
    end

    love.graphics.setStencilTest()
    love.graphics.setShader(prevShader)
end

function Wetness.new(opts)
    opts = opts or {}
    return setmetatable({
        enabled = (opts.enabled ~= false)
    }, Wetness)
end

local function sortedByZDesc(list)
    local out = {}
    if not list then
        return out
    end
    for i, item in ipairs(list) do
        out[i] = item
    end
    table.sort(out, function(a, b)
        return (a.zIndex or 0) > (b.zIndex or 0)
    end)
    return out
end

function Wetness:applyImpact(wx, wy, radius, color, targets, amount)
    if (not self.enabled) or (not targets) then
        return "background", nil, false
    end

    local r = math.max(2, radius or 8)
    local amt = amount or 1.0

    -- 1. Cloths darken cleanly on impacted vertices/quads without opaque overlay marks
    local cloths = sortedByZDesc(targets.cloths)
    for _, cloth in ipairs(cloths) do
        if cloth and cloth.visible and cloth.hitTestPoint and cloth.applyWetness then
            if cloth:hitTestPoint(wx, wy, r * 0.65) then
                cloth:applyWetness(wx, wy, r * 1.35, amt)
                return "cloth", cloth, true
            end
        end
    end

    -- 2. Parts store local marks clipped to part silhouette
    local parts = sortedByZDesc(targets.parts)
    for _, part in ipairs(parts) do
        if part and part.visible and part.wettable ~= false and part.addWetMark then
            local exactHit = part.hitTest and part:hitTest(wx, wy)
            local overlapHit = exactHit or (part.intersectsCircle and part:intersectsCircle(wx, wy, r * 0.85))
            if overlapHit then
                part:addWetMark(wx, wy, r, color, amt)
                return "part", part, (exactHit == true)
            end
        end
    end

    -- 3. Limbs store local marks per segment clipped to segment sprite
    local limbs = sortedByZDesc(targets.limbs)
    for _, limb in ipairs(limbs) do
        if limb and limb.visible and limb.wettable ~= false and limb.hitTestSegment and limb.addWetMark then
            local hit, segIdx = limb:hitTestSegment(wx, wy, r * 0.65)
            if hit and segIdx then
                limb:addWetMark(segIdx, wx, wy, r, color, amt)
                return "limb", limb, true
            end
        end
    end

    return "background", nil, false
end

function Wetness:update(dt, targets)
    if (not targets) or (dt or 0) <= 0 then
        return
    end
    if targets.cloths then
        for _, cloth in ipairs(targets.cloths) do
            if cloth and cloth.updateWetness then
                cloth:updateWetness(dt)
            end
        end
    end
    if targets.parts then
        for _, part in ipairs(targets.parts) do
            if part and part.updateWetness then
                part:updateWetness(dt)
            end
        end
    end
    if targets.limbs then
        for _, limb in ipairs(targets.limbs) do
            if limb and limb.updateWetness then
                limb:updateWetness(dt)
            end
        end
    end
end

function Wetness:clearAll(targets)
    if not targets then
        return self
    end
    if targets.cloths then
        for _, cloth in ipairs(targets.cloths) do
            if cloth and cloth.clearWetness then
                cloth:clearWetness()
            end
        end
    end
    if targets.parts then
        for _, part in ipairs(targets.parts) do
            if part and part.clearWetMarks then
                part:clearWetMarks()
            end
        end
    end
    if targets.limbs then
        for _, limb in ipairs(targets.limbs) do
            if limb and limb.clearWetMarks then
                limb:clearWetMarks()
            end
        end
    end
    return self
end

function Wetness:getStats(targets)
    local wetCloths, maxClothWet, partMarks, limbMarks = 0, 0, 0, 0
    if targets then
        if targets.cloths then
            for _, c in ipairs(targets.cloths) do
                if c and c.getMaxWetness then
                    local mw = c:getMaxWetness()
                    if mw > 0.01 then
                        wetCloths = wetCloths + 1
                    end
                    if mw > maxClothWet then
                        maxClothWet = mw
                    end
                end
            end
        end
        if targets.parts then
            for _, p in ipairs(targets.parts) do
                if p and p.getWetMarkCount then
                    partMarks = partMarks + p:getWetMarkCount()
                end
            end
        end
        if targets.limbs then
            for _, l in ipairs(targets.limbs) do
                if l and l.getWetMarkCount then
                    limbMarks = limbMarks + l:getWetMarkCount()
                end
            end
        end
    end
    return {
        wetClothCount = wetCloths,
        maxClothWetness = maxClothWet,
        partMarks = partMarks,
        limbMarks = limbMarks
    }
end

return Wetness
