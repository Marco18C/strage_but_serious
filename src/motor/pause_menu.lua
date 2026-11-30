local PauseMenu = {}
PauseMenu.__index = PauseMenu

local DEFAULT_FINGERS = { "q", "w", "e", "r", "t" }

local function pointInRect(px, py, r)
    return px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)
end

local function isHardwareTokenDown(token)
    if type(token) ~= "string" or token == "" then
        return false
    end
    local btnStr = string.match(token, "^mouse(%d+)$")
    if btnStr then
        local btn = tonumber(btnStr)
        if btn and love.mouse and love.mouse.isDown then
            return love.mouse.isDown(btn)
        end
        return false
    end
    if love.keyboard and love.keyboard.isDown then
        local ok, down = pcall(love.keyboard.isDown, token)
        if ok then
            return down == true
        end
    end
    return false
end

function PauseMenu.new(opts)
    opts = opts or {}
    local vw = opts.virtualW or 1280
    local vh = opts.virtualH or 720

    local self = setmetatable({
        virtualW = vw,
        virtualH = vh,
        paused = false,
        mouseX = vw * 0.5,
        mouseY = vh * 0.5,
        fingerBindings = {},
        heldTokens = {},
        onPause = opts.onPause,
        onResume = opts.onResume,
        pauseBtn = {
            x = 16,
            y = vh - 46,
            w = 88,
            h = 30
        },
        resumeBtn = {
            x = (vw - 280) * 0.5,
            y = vh * 0.5 + 34,
            w = 280,
            h = 58
        },
        fontTitle = love.graphics.newFont(64),
        fontButton = love.graphics.newFont(20),
        fontSmall = love.graphics.newFont(13),
        fontMini = love.graphics.newFont(12)
    }, PauseMenu)

    self:setFingerBindings(opts.fingerBindings or DEFAULT_FINGERS)
    return self
end

function PauseMenu:setFingerBindings(bindings)
    local src = (type(bindings) == "table" and #bindings > 0) and bindings or DEFAULT_FINGERS
    self.fingerBindings = {}
    for i = 1, 5 do
        self.fingerBindings[i] = src[i] or DEFAULT_FINGERS[i]
    end
    return self
end

function PauseMenu:getFingerBindings()
    local copy = {}
    for i, tok in ipairs(self.fingerBindings) do
        copy[i] = tok
    end
    return copy
end

function PauseMenu:getPauseButtonRect()
    return self.pauseBtn
end

function PauseMenu:getResumeButtonRect()
    return self.resumeBtn
end

function PauseMenu:isPaused()
    return self.paused == true
end

function PauseMenu:isTokenDown(token)
    if self.heldTokens[token] then
        return true
    end
    return isHardwareTokenDown(token)
end

function PauseMenu:isSpaceDown()
    return self:isTokenDown("space")
end

function PauseMenu:getPressedFingerCount()
    local count = 0
    for _, tok in ipairs(self.fingerBindings) do
        if self:isTokenDown(tok) then
            count = count + 1
        end
    end
    return count
end

function PauseMenu:areAllFingersPressed()
    if #self.fingerBindings == 0 then
        return false
    end
    for _, tok in ipairs(self.fingerBindings) do
        if not self:isTokenDown(tok) then
            return false
        end
    end
    return true
end

function PauseMenu:canUnpauseByFingers()
    if not self.paused then
        return false
    end
    if not pointInRect(self.mouseX, self.mouseY, self.resumeBtn) then
        return false
    end
    if self:isSpaceDown() then
        return false
    end
    return self:areAllFingersPressed()
end

function PauseMenu:pause()
    if self.paused then
        return self
    end
    self.paused = true
    if self.onPause then
        self.onPause(self)
    end
    return self
end

function PauseMenu:resume()
    if not self.paused then
        return self
    end
    self.paused = false
    if self.onResume then
        self.onResume(self)
    end
    return self
end

function PauseMenu:toggle()
    if self.paused then
        return self:resume()
    else
        return self:pause()
    end
end

function PauseMenu:update(_dt)
    if self.paused and self:canUnpauseByFingers() then
        self:resume()
    end
end

function PauseMenu:mousemoved(vx, vy)
    if vx ~= nil then
        self.mouseX = vx
    end
    if vy ~= nil then
        self.mouseY = vy
    end
    if self.paused and self:canUnpauseByFingers() then
        self:resume()
    end
    return self.paused
end

function PauseMenu:keypressed(key)
    if key ~= nil then
        self.heldTokens[key] = true
    end
    if key == "escape" then
        self:toggle()
        return true
    end
    if self.paused then
        if self:canUnpauseByFingers() then
            self:resume()
        end
        return true
    end
    return false
end

function PauseMenu:keyreleased(key)
    if key ~= nil then
        self.heldTokens[key] = nil
    end
    if self.paused then
        if self:canUnpauseByFingers() then
            self:resume()
        end
        return true
    end
    return false
end

function PauseMenu:mousepressed(vx, vy, button)
    if vx ~= nil then
        self.mouseX = vx
    end
    if vy ~= nil then
        self.mouseY = vy
    end
    if button ~= nil then
        self.heldTokens["mouse" .. tostring(button)] = true
    end

    if not self.paused then
        if button == 1 and pointInRect(self.mouseX, self.mouseY, self.pauseBtn) then
            self:pause()
            return true
        end
        return false
    end

    if self:canUnpauseByFingers() then
        self:resume()
    end
    return true
end

function PauseMenu:mousereleased(vx, vy, button)
    if vx ~= nil then
        self.mouseX = vx
    end
    if vy ~= nil then
        self.mouseY = vy
    end
    if button ~= nil then
        self.heldTokens["mouse" .. tostring(button)] = nil
    end
    return self.paused
end

function PauseMenu:draw(hideOverlay)
    if hideOverlay then
        return
    end

    love.graphics.push("all")

    if not self.paused then
        local b = self.pauseBtn
        local hovered = pointInRect(self.mouseX, self.mouseY, b)
        love.graphics.setColor(0.06, 0.09, 0.14, hovered and 0.68 or 0.42)
        love.graphics.rectangle("fill", b.x, b.y, b.w, b.h, 7, 7)
        love.graphics.setColor(0.65, 0.80, 0.96, hovered and 0.72 or 0.36)
        love.graphics.setLineWidth(1.2)
        love.graphics.rectangle("line", b.x, b.y, b.w, b.h, 7, 7)

        -- Compact pause icon (||) + label
        love.graphics.setColor(0.92, 0.96, 1.0, hovered and 0.92 or 0.65)
        love.graphics.rectangle("fill", b.x + 12, b.y + 9, 3, 12, 1, 1)
        love.graphics.rectangle("fill", b.x + 18, b.y + 9, 3, 12, 1, 1)
        love.graphics.setFont(self.fontSmall)
        love.graphics.print("Pausa", b.x + 28, b.y + 7)
        love.graphics.pop()
        return
    end

    -- Fullscreen dark overlay
    love.graphics.setColor(0.02, 0.03, 0.06, 0.72)
    love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)

    -- Large centered "PAUSA" title
    love.graphics.setFont(self.fontTitle)
    love.graphics.setColor(0.95, 0.97, 1.0, 0.96)
    love.graphics.printf("PAUSA", 0, self.virtualH * 0.5 - 64, self.virtualW, "center")

    -- Semi-transparent resume button right below the title
    local rb = self.resumeBtn
    local hovered = pointInRect(self.mouseX, self.mouseY, rb)
    local pressedCount = self:getPressedFingerCount()
    local totalFingers = #self.fingerBindings
    local spaceDown = self:isSpaceDown()

    love.graphics.setColor(0.10, 0.16, 0.26, hovered and 0.62 or 0.44)
    love.graphics.rectangle("fill", rb.x, rb.y, rb.w, rb.h, 10, 10)
    if hovered and spaceDown then
        love.graphics.setColor(0.98, 0.52, 0.44, 0.78)
    elseif hovered then
        love.graphics.setColor(0.45, 0.92, 0.78, 0.85)
    else
        love.graphics.setColor(0.60, 0.78, 0.98, 0.45)
    end
    love.graphics.setLineWidth(1.6)
    love.graphics.rectangle("line", rb.x, rb.y, rb.w, rb.h, 10, 10)

    love.graphics.setFont(self.fontButton)
    love.graphics.setColor(0.95, 0.98, 1.0, hovered and 0.96 or 0.82)
    love.graphics.printf("Continuar", rb.x, rb.y + 8, rb.w, "center")

    -- 5 compact finger-press progress dots + hint
    local dotSpacing = 14
    local dotsW = (totalFingers - 1) * dotSpacing
    local dotStartX = rb.x + rb.w * 0.5 - dotsW * 0.5
    local dotY = rb.y + 42
    for i, tok in ipairs(self.fingerBindings) do
        local down = self:isTokenDown(tok)
        local dx = dotStartX + (i - 1) * dotSpacing
        if down then
            love.graphics.setColor(0.42, 0.94, 0.78, 0.95)
            love.graphics.circle("fill", dx, dotY, 4)
        else
            love.graphics.setColor(0.65, 0.78, 0.94, 0.45)
            love.graphics.circle("line", dx, dotY, 4)
        end
    end

    love.graphics.setFont(self.fontMini)
    if hovered and spaceDown then
        love.graphics.setColor(1.0, 0.62, 0.52, 0.92)
        love.graphics.printf("Suelta Space para continuar", 0, rb.y + rb.h + 10, self.virtualW, "center")
    else
        love.graphics.setColor(0.78, 0.86, 0.96, 0.72)
        love.graphics.printf(
            string.format("Mantén los %d dedos sobre el botón sin Space (%d/%d)", totalFingers, pressedCount, totalFingers),
            0, rb.y + rb.h + 10, self.virtualW, "center"
        )
    end

    love.graphics.pop()
end

return PauseMenu
