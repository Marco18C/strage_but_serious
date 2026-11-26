local Spring = {}
Spring.__index = Spring

local Spring1D = {}
Spring1D.__index = Spring1D

local MAX_STEP = 1 / 120

local function clampDt(dt)
    if not dt or dt <= 0 then
        return 0
    end
    return math.min(dt, 0.05)
end

function Spring.new(opts)
    opts = opts or {}
    local tx = opts.targetX or opts.x or 0
    local ty = opts.targetY or opts.y or 0
    local self = setmetatable({
        x = opts.x or tx,
        y = opts.y or ty,
        targetX = tx,
        targetY = ty,
        vx = opts.vx or 0,
        vy = opts.vy or 0,
        k = opts.k or 180,
        damping = opts.damping or 16,
        mass = math.max(0.05, opts.mass or 1),
        maxOffset = opts.maxOffset or nil,
        maxSpeed = opts.maxSpeed or 4000,
        forceX = 0,
        forceY = 0
    }, Spring)
    return self
end

function Spring:setTarget(tx, ty)
    self.targetX = tx or self.targetX
    self.targetY = ty or self.targetY
    return self
end

function Spring:setRest(tx, ty)
    return self:setTarget(tx, ty)
end

function Spring:setPosition(x, y, resetVelocity)
    self.x = x or self.x
    self.y = y or self.y
    if resetVelocity then
        self.vx = 0
        self.vy = 0
    end
    return self
end

function Spring:setParams(k, damping, mass)
    if k ~= nil then
        self.k = math.max(0, k)
    end
    if damping ~= nil then
        self.damping = math.max(0, damping)
    end
    if mass ~= nil then
        self.mass = math.max(0.05, mass)
    end
    return self
end

function Spring:setLimits(maxOffset, maxSpeed)
    self.maxOffset = maxOffset
    if maxSpeed ~= nil then
        self.maxSpeed = math.max(1, maxSpeed)
    end
    return self
end

function Spring:impulse(ix, iy)
    local invMass = 1 / self.mass
    self.vx = self.vx + (ix or 0) * invMass
    self.vy = self.vy + (iy or 0) * invMass
    return self
end

function Spring:addForce(fx, fy)
    self.forceX = self.forceX + (fx or 0)
    self.forceY = self.forceY + (fy or 0)
    return self
end

function Spring:update(dt)
    local clamped = clampDt(dt)
    if clamped == 0 then
        self.forceX = 0
        self.forceY = 0
        return self.x, self.y
    end

    local remaining = clamped
    local invMass = 1 / self.mass

    while remaining > 0 do
        local step = math.min(remaining, MAX_STEP)
        remaining = remaining - step

        local dx = self.x - self.targetX
        local dy = self.y - self.targetY

        local ax = (-self.k * dx - self.damping * self.vx + self.forceX) * invMass
        local ay = (-self.k * dy - self.damping * self.vy + self.forceY) * invMass

        self.vx = self.vx + ax * step
        self.vy = self.vy + ay * step

        if self.maxSpeed then
            local speedSq = self.vx * self.vx + self.vy * self.vy
            local maxSq = self.maxSpeed * self.maxSpeed
            if speedSq > maxSq then
                local scale = self.maxSpeed / math.sqrt(speedSq)
                self.vx = self.vx * scale
                self.vy = self.vy * scale
            end
        end

        self.x = self.x + self.vx * step
        self.y = self.y + self.vy * step

        if self.maxOffset and self.maxOffset > 0 then
            local ox = self.x - self.targetX
            local oy = self.y - self.targetY
            local distSq = ox * ox + oy * oy
            local maxOffSq = self.maxOffset * self.maxOffset
            if distSq > maxOffSq then
                local dist = math.sqrt(distSq)
                local nx = ox / dist
                local ny = oy / dist
                self.x = self.targetX + nx * self.maxOffset
                self.y = self.targetY + ny * self.maxOffset
                local radialVel = self.vx * nx + self.vy * ny
                if radialVel > 0 then
                    self.vx = self.vx - radialVel * nx
                    self.vy = self.vy - radialVel * ny
                end
            end
        end
    end

    self.forceX = 0
    self.forceY = 0
    return self.x, self.y
end

function Spring:getPosition()
    return self.x, self.y
end

function Spring:getOffset()
    return self.x - self.targetX, self.y - self.targetY
end

function Spring:getVelocity()
    return self.vx, self.vy
end

function Spring:isSettled(posEps, velEps)
    local pEps = posEps or 0.5
    local vEps = velEps or 2.0
    local ox = self.x - self.targetX
    local oy = self.y - self.targetY
    return (ox * ox + oy * oy) <= (pEps * pEps)
        and (self.vx * self.vx + self.vy * self.vy) <= (vEps * vEps)
end

-- 1D Damped Spring
function Spring.new1D(opts)
    opts = opts or {}
    local t = opts.target or opts.value or 0
    return setmetatable({
        value = opts.value or t,
        target = t,
        velocity = opts.velocity or 0,
        k = opts.k or 220,
        damping = opts.damping or 20,
        mass = math.max(0.05, opts.mass or 1),
        minValue = opts.minValue or nil,
        maxValue = opts.maxValue or nil
    }, Spring1D)
end

function Spring1D:setTarget(t)
    self.target = t or self.target
    return self
end

function Spring1D:setValue(v, resetVelocity)
    self.value = v or self.value
    if resetVelocity then
        self.velocity = 0
    end
    return self
end

function Spring1D:setParams(k, damping, mass)
    if k ~= nil then
        self.k = math.max(0, k)
    end
    if damping ~= nil then
        self.damping = math.max(0, damping)
    end
    if mass ~= nil then
        self.mass = math.max(0.05, mass)
    end
    return self
end

function Spring1D:impulse(iv)
    self.velocity = self.velocity + (iv or 0) / self.mass
    return self
end

function Spring1D:update(dt)
    local clamped = clampDt(dt)
    if clamped == 0 then
        return self.value
    end

    local remaining = clamped
    local invMass = 1 / self.mass

    while remaining > 0 do
        local step = math.min(remaining, MAX_STEP)
        remaining = remaining - step
        local acc = (-self.k * (self.value - self.target) - self.damping * self.velocity) * invMass
        self.velocity = self.velocity + acc * step
        self.value = self.value + self.velocity * step

        if self.minValue ~= nil and self.value < self.minValue then
            self.value = self.minValue
            if self.velocity < 0 then
                self.velocity = 0
            end
        end
        if self.maxValue ~= nil and self.value > self.maxValue then
            self.value = self.maxValue
            if self.velocity > 0 then
                self.velocity = 0
            end
        end
    end

    return self.value
end

function Spring1D:getValue()
    return self.value
end

return Spring
