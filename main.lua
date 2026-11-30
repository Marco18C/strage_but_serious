local SceneValeria = require("src.scene_valeria")
local SceneDemo = require("src.scene_demo")
local KeybindSetup = require("src.motor.keybind_setup")
local PauseMenu = require("src.motor.pause_menu")

local VIRTUAL_W = 1280
local VIRTUAL_H = 720

local viewport = {
    scale = 1,
    offsetX = 0,
    offsetY = 0,
    w = VIRTUAL_W,
    h = VIRTUAL_H
}

local scene = nil
local activeSceneMode = "valeria"
local keybindSetup = nil
local pauseMenu = nil

local function updateViewport(winW, winH)
    local sx = winW / VIRTUAL_W
    local sy = winH / VIRTUAL_H
    local scale = math.min(sx, sy)
    if scale <= 0 then
        scale = 1
    end
    viewport.scale = scale
    viewport.w = VIRTUAL_W * scale
    viewport.h = VIRTUAL_H * scale
    viewport.offsetX = (winW - viewport.w) * 0.5
    viewport.offsetY = (winH - viewport.h) * 0.5
end

local function screenToVirtual(sx, sy)
    local vx = (sx - viewport.offsetX) / viewport.scale
    local vy = (sy - viewport.offsetY) / viewport.scale
    if vx < 0 then vx = 0 elseif vx > VIRTUAL_W then vx = VIRTUAL_W end
    if vy < 0 then vy = 0 elseif vy > VIRTUAL_H then vy = VIRTUAL_H end
    return vx, vy
end

local function createScene(mode)
    if mode == "demo" then
        activeSceneMode = "demo"
        scene = SceneDemo.new({
            virtualW = VIRTUAL_W,
            virtualH = VIRTUAL_H
        })
    else
        activeSceneMode = "valeria"
        scene = SceneValeria.new({
            virtualW = VIRTUAL_W,
            virtualH = VIRTUAL_H,
            startClothed = true
        })
    end
    if keybindSetup and keybindSetup:isCompleted() and keybindSetup:getBindings() and scene.applyKeybindings then
        scene:applyKeybindings(keybindSetup:getBindings())
    end
end

function love.load(args)
    math.randomseed(os.time())
    love.graphics.setDefaultFilter("linear", "linear")
    local w, h = love.graphics.getDimensions()
    updateViewport(w, h)

    local startMode = "valeria"
    if type(args) == "table" then
        for _, a in ipairs(args) do
            if a == "--demo" then
                startMode = "demo"
                break
            end
        end
    end

    createScene(startMode)

    keybindSetup = KeybindSetup.new({
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        saveFile = "keybinds.cfg",
        autoLoad = true,
        autoSave = true,
        startActive = true,
        onComplete = function(bindings)
            if scene and scene.applyKeybindings then
                scene:applyKeybindings(bindings)
            end
            if pauseMenu then
                pauseMenu:setFingerBindings(bindings)
            end
        end
    })
    pauseMenu = PauseMenu.new({
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        onResume = function()
            if not (scene and scene.hand) then
                return
            end
            local hand = scene.hand
            if love.mouse and love.mouse.getPosition then
                local mx, my = love.mouse.getPosition()
                local vx, vy = screenToVirtual(mx, my)
                hand:setPosition(vx, vy)
            end
            hand.prevX = hand.x
            hand.prevY = hand.y
            hand.vx = 0
            hand.vy = 0
            hand.speed = 0
            hand.justPressedContact = false
            hand.justReleasedContact = false
            hand.justStartedFullHandGrab = false
            hand.justReleasedFullHandGrab = false
            hand.mouseButtonHeld = (love.mouse and love.mouse.isDown and love.mouse.isDown(1)) or false

            local spaceDown = love.keyboard and love.keyboard.isDown and love.keyboard.isDown("space") or false
            hand.spaceHeld = spaceDown
            hand.zSpring:setTarget(spaceDown and 1 or 0)

            for _, canonicalId in ipairs(hand.fingerOrder or {}) do
                local f = hand.fingers[canonicalId]
                local token = (hand.fingerBindings and hand.fingerBindings[canonicalId]) or canonicalId
                if f then
                    local down = pauseMenu:isTokenDown(token)
                    f.held = down
                    f.spring:setTarget(down and 0 or 1)
                end
            end

            if scene.subtitles and scene.subtitles.releaseChoiceGrab then
                scene.subtitles:releaseChoiceGrab()
            end
        end
    })
    if keybindSetup:isCompleted() and keybindSetup:getBindings() then
        if scene and scene.applyKeybindings then
            scene:applyKeybindings(keybindSetup:getBindings())
        end
        pauseMenu:setFingerBindings(keybindSetup:getBindings())
    end
end

function love.resize(w, h)
    updateViewport(w, h)
end

function love.update(dt)
    local clampedDt = math.min(dt or 0, 0.05)
    local setupActive = (keybindSetup and keybindSetup:isActive()) == true
    if keybindSetup then
        keybindSetup:update(clampedDt)
    end
    if pauseMenu and not setupActive then
        pauseMenu:update(clampedDt)
    end
    if scene and (not setupActive) and (not pauseMenu or not pauseMenu:isPaused()) then
        scene:update(clampedDt)
    end
end

function love.draw()
    local winW, winH = love.graphics.getDimensions()
    love.graphics.clear(0.03, 0.04, 0.06, 1)

    love.graphics.push()
    love.graphics.translate(viewport.offsetX, viewport.offsetY)
    love.graphics.scale(viewport.scale, viewport.scale)
    love.graphics.setScissor(viewport.offsetX, viewport.offsetY, viewport.w, viewport.h)

    if scene then
        scene:draw()
    end

    love.graphics.setShader()
    love.graphics.setStencilTest()
    local setupActive = (keybindSetup and keybindSetup:isActive()) == true
    if pauseMenu then
        pauseMenu:draw(setupActive)
    end
    if keybindSetup then
        keybindSetup:draw()
    end

    love.graphics.setScissor()
    love.graphics.pop()

    -- Letterbox frame border when aspect ratio differs from 16:9
    if math.abs(winW - viewport.w) > 1 or math.abs(winH - viewport.h) > 1 then
        love.graphics.setColor(0.22, 0.30, 0.42, 0.5)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", viewport.offsetX, viewport.offsetY, viewport.w, viewport.h)
    end
end

function love.keypressed(key)
    if key == "f11" then
        love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
        return
    elseif key == "f2" then
        if keybindSetup then
            keybindSetup:open()
        end
        return
    elseif key == "f3" then
        if (not keybindSetup or not keybindSetup:isActive()) and (not pauseMenu or not pauseMenu:isPaused()) then
            createScene((activeSceneMode == "demo") and "valeria" or "demo")
        end
        return
    end
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:keypressed(key)
        return
    end
    if pauseMenu and pauseMenu:keypressed(key) then
        return
    end
    if scene then
        scene:keypressed(key)
    end
end

function love.keyreleased(key)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:keyreleased(key)
        return
    end
    if pauseMenu and pauseMenu:keyreleased(key) then
        return
    end
    if scene then
        scene:keyreleased(key)
    end
end

function love.mousemoved(x, y, dx, dy)
    local setupActive = (keybindSetup and keybindSetup:isActive()) == true
    if setupActive then
        return
    end
    local vx, vy = screenToVirtual(x, y)
    if pauseMenu then
        pauseMenu:mousemoved(vx, vy)
        if pauseMenu:isPaused() then
            return
        end
    end
    if scene then
        local vdx = (dx or 0) / viewport.scale
        local vdy = (dy or 0) / viewport.scale
        scene:mousemoved(vx, vy, vdx, vdy)
    end
end

function love.mousepressed(x, y, button)
    local vx, vy = screenToVirtual(x, y)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:mousepressed(vx, vy, button)
        return
    end
    if pauseMenu and pauseMenu:mousepressed(vx, vy, button) then
        return
    end
    if scene then
        scene:mousepressed(vx, vy, button)
    end
end

function love.mousereleased(x, y, button)
    local vx, vy = screenToVirtual(x, y)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:mousereleased(vx, vy, button)
        return
    end
    if pauseMenu and pauseMenu:mousereleased(vx, vy, button) then
        return
    end
    if scene then
        scene:mousereleased(vx, vy, button)
    end
end
