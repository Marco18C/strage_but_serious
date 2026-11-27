local Stains = {}
Stains.__index = Stains

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function randRange(a, b)
    return a + math.random() * (b - a)
end

function Stains.new(width, height, opts)
    opts = opts or {}
    local w = width or 1280
    local h = height or 720
    local canvas = love.graphics.newCanvas(w, h)

    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.pop()

    return setmetatable({
        width = w,
        height = h,
        canvas = canvas,
        particles = {},
        totalMarks = 0,
        wetness = opts.wetness or nil
    }, Stains)
end

function Stains:setWetness(wetness)
    self.wetness = wetness
    return self
end

function Stains:getWetness()
    return self.wetness
end

function Stains:clear()
    self.particles = {}
    self.totalMarks = 0

    love.graphics.push("all")
    love.graphics.setCanvas(self.canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.pop()
    return self
end

function Stains:addMark(x, y, radius, color)
    if not x or not y then
        return self
    end

    local r = math.max(2, radius or 10)
    local col = color or { 0.35, 0.85, 0.98, 0.55 }
    local alpha = col[4] or 0.55

    love.graphics.push("all")
    love.graphics.setCanvas(self.canvas)
    love.graphics.origin()
    love.graphics.setScissor()

    -- Soft outer halo
    love.graphics.setColor(col[1], col[2], col[3], alpha * 0.32)
    love.graphics.circle("fill", x, y, r * 1.35)

    -- Main mark
    love.graphics.setColor(col[1], col[2], col[3], alpha)
    love.graphics.circle("fill", x, y, r)

    -- Small organic satellite lobes
    local lobeCount = 3
    for i = 1, lobeCount do
        local ang = randRange(0, math.pi * 2)
        local dist = r * randRange(0.45, 1.05)
        local lr = r * randRange(0.24, 0.48)
        love.graphics.setColor(col[1], col[2], col[3], alpha * 0.78)
        love.graphics.circle("fill", x + math.cos(ang) * dist, y + math.sin(ang) * dist, lr)
    end

    -- Specular highlight dot
    love.graphics.setColor(1, 1, 1, alpha * 0.35)
    love.graphics.circle("fill", x - r * 0.25, y - r * 0.25, math.max(1.5, r * 0.25))

    love.graphics.pop()

    self.totalMarks = self.totalMarks + 1
    return self
end

function Stains:emitBurst(opts)
    opts = opts or {}
    local count = opts.count or 18
    local ox = opts.x or (self.width * 0.5)
    local oy = opts.y or (self.height * 0.5)
    local angleCenter = opts.angle or (-math.pi * 0.5)
    local spread = opts.spread or (math.pi * 0.9)
    local speedMin = opts.speedMin or 140
    local speedMax = opts.speedMax or 420
    local gravity = opts.gravity or 640
    local radiusMin = opts.radiusMin or 3
    local radiusMax = opts.radiusMax or 7
    local color = opts.color or { 0.36, 0.86, 0.98, 0.72 }
    local landingOffsetMin = opts.landingOffsetMin or 40
    local landingOffsetMax = opts.landingOffsetMax or 240
    local maxFlightMin = opts.maxFlightMin or 0.35
    local maxFlightMax = opts.maxFlightMax or 0.95
    local leaveMark = (opts.leaveMark ~= false)

    for _ = 1, count do
        local ang = angleCenter + randRange(-spread * 0.5, spread * 0.5)
        local spd = randRange(speedMin, speedMax)
        local pr = randRange(radiusMin, radiusMax)
        local landingY = clamp(
            opts.landingY or (oy + randRange(landingOffsetMin, landingOffsetMax)),
            40,
            self.height - 24
        )
        local stainAlpha = clamp((color[4] or 0.7) * randRange(0.55, 0.85), 0.15, 0.9)

        self.particles[#self.particles + 1] = {
            x = ox + randRange(-8, 8),
            y = oy + randRange(-8, 8),
            prevX = ox,
            prevY = oy,
            vx = math.cos(ang) * spd,
            vy = math.sin(ang) * spd,
            gravity = gravity,
            radius = pr,
            color = { color[1], color[2], color[3], color[4] or 0.85 },
            stainRadius = pr * randRange(1.2, 2.2),
            stainAlpha = stainAlpha,
            landingY = landingY,
            life = 0,
            maxFlightTime = randRange(maxFlightMin, maxFlightMax),
            leaveMark = leaveMark,
            wetAmount = opts.wetAmount or 1.0
        }
    end

    return self
end

function Stains:update(dt, targets)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    local wetSystem = self.wetness or (targets and targets.wetness)

    for i = #self.particles, 1, -1 do
        local p = self.particles[i]
        p.prevX = p.x
        p.prevY = p.y
        p.life = p.life + clamped
        p.vy = p.vy + p.gravity * clamped
        p.x = p.x + p.vx * clamped
        p.y = p.y + p.vy * clamped

        local hitFloor = (p.vy > 0 and p.y >= p.landingY)
        local expired = (p.life >= p.maxFlightTime)
        local outOfBounds = (p.x < -30 or p.x > self.width + 30 or p.y > self.height + 30)

        if hitFloor or expired or outOfBounds then
            if p.leaveMark and not outOfBounds then
                local markX = clamp(p.x, 12, self.width - 12)
                local markY = clamp(hitFloor and p.landingY or p.y, 12, self.height - 12)
                local markColor = {
                    p.color[1],
                    p.color[2],
                    p.color[3],
                    p.stainAlpha
                }
                local absorbed = false
                if wetSystem and targets then
                    local _, _, didAbsorb = wetSystem:applyImpact(
                        markX,
                        markY,
                        p.stainRadius,
                        markColor,
                        targets,
                        p.wetAmount or 1.0
                    )
                    absorbed = (didAbsorb == true)
                end
                if not absorbed then
                    self:addMark(markX, markY, p.stainRadius, markColor)
                end
            end
            table.remove(self.particles, i)
        end
    end
end

function Stains:drawMarks()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.canvas, 0, 0)
end

function Stains:drawParticles()
    for _, p in ipairs(self.particles) do
        local c = p.color
        love.graphics.setColor(c[1], c[2], c[3], c[4] * 0.45)
        love.graphics.setLineWidth(math.max(1.5, p.radius * 0.8))
        love.graphics.line(p.prevX, p.prevY, p.x, p.y)

        love.graphics.setColor(c[1], c[2], c[3], c[4])
        love.graphics.circle("fill", p.x, p.y, p.radius)

        love.graphics.setColor(1, 1, 1, 0.65)
        love.graphics.circle("fill", p.x - p.radius * 0.25, p.y - p.radius * 0.25, math.max(1, p.radius * 0.3))
    end
end

function Stains:draw()
    self:drawMarks()
    self:drawParticles()
end

function Stains:getStats()
    return #self.particles, self.totalMarks
end

return Stains
