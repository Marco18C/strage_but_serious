local MenuSetup = require("src.menu_setup")
local Hand = require("src.motor.hand")
local KeybindSetup = require("src.motor.keybind_setup")
local PauseMenu = require("src.motor.pause_menu")
local MainMenu = require("src.motor.main_menu")
local SceneSelector = require("src.motor.scene_selector")
local SceneNavigator = require("src.motor.scene_navigator")
local Cinematic = require("src.motor.cinematic")
local SceneDemo = require("src.scene_demo")

local VIRTUAL_W = MenuSetup.virtualW or 1280
local VIRTUAL_H = MenuSetup.virtualH or 720

local viewport = {
    scale = 1,
    offsetX = 0,
    offsetY = 0,
    w = VIRTUAL_W,
    h = VIRTUAL_H
}

local appState = "main_menu" -- "main_menu" | "scene_selector" | "scene"
local debugMode = false
local scene = nil
local menuHand = nil
local mainMenu = nil
local sceneSelector = nil
local keybindSetup = nil
local pauseMenu = nil
local currentBindings = nil
local loadingFadeImage = nil
local activeCinematic = nil

local transition = {
    phase = "idle", -- "idle" | "fade_out" | "hold" | "fade_in"
    alpha = 0,
    elapsed = 0,
    fadeOutDuration = 1.0,
    fadeInDuration = 1.0,
    holdDuration = 0.06,
    useLoadingImage = false,
    targetEntry = nil,
    onMidpoint = nil,
    errorMessage = nil
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function smoothstep(t)
    local x = clamp(t, 0, 1)
    return x * x * (3 - 2 * x)
end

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

local function syncHandFromHardware(hand)
    if not hand then
        return
    end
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
        if f and pauseMenu then
            local down = pauseMenu:isTokenDown(token)
            f.held = down
            f.spring:setTarget(down and 0 or 1)
        elseif f then
            f.held = false
            f.spring:setTarget(1)
        end
    end
end

local function applyBindingsToTargets(bindings)
    currentBindings = bindings
    if menuHand then
        menuHand:setFingerBindings(bindings)
        menuHand.spaceHeld = false
        menuHand.zSpring:setTarget(0)
    end
    if scene and scene.applyKeybindings then
        scene:applyKeybindings(bindings)
    end
    if pauseMenu then
        pauseMenu:setFingerBindings(bindings)
    end
end

local function stopActiveCinematic()
    if activeCinematic then
        activeCinematic:stop()
        activeCinematic = nil
    end
    if scene then
        scene.cinematicActive = false
    end
end

local function playGlobalCinematic(nameOrDef, opts)
    stopActiveCinematic()
    opts = opts or {}
    local userOnComplete = opts.onComplete
    local wrappedOpts = {}
    for k, v in pairs(opts) do
        wrappedOpts[k] = v
    end
    wrappedOpts.virtualW = wrappedOpts.virtualW or VIRTUAL_W
    wrappedOpts.virtualH = wrappedOpts.virtualH or VIRTUAL_H
    wrappedOpts.onComplete = function(reason, cinInst)
        if activeCinematic == cinInst then
            activeCinematic = nil
        end
        if scene then
            scene.cinematicActive = false
            if scene.hand then
                syncHandFromHardware(scene.hand)
            end
        end
        if type(userOnComplete) == "function" then
            userOnComplete(reason, cinInst)
        end
    end

    local cin, err
    if type(nameOrDef) == "string" then
        cin, err = Cinematic.load(nameOrDef, wrappedOpts)
    elseif type(nameOrDef) == "table" then
        cin = Cinematic.new(nameOrDef, wrappedOpts)
    else
        err = "Definición de cinemática inválida"
    end

    if not cin then
        print("[Cinematic] " .. tostring(err))
        if type(userOnComplete) == "function" then
            userOnComplete("error", nil)
        end
        return nil, err
    end

    activeCinematic = cin
    if scene and cin.hideHand ~= false then
        scene.cinematicActive = true
    end
    cin:play()
    return cin, nil
end

local function openMainMenu()
    stopActiveCinematic()
    appState = "main_menu"
    scene = nil
    if mainMenu then
        mainMenu:reset()
    end
    syncHandFromHardware(menuHand)
end

local function openSceneSelector()
    stopActiveCinematic()
    appState = "scene_selector"
    scene = nil
    if sceneSelector then
        sceneSelector:rebuild()
    end
    syncHandFromHardware(menuHand)
end

local returnToSceneSelectorWithFade

local function loadSceneEntry(entry)
    stopActiveCinematic()
    if not (entry and entry.path) then
        return false, "Entrada de escena inválida"
    end
    local chunk, loadErr = love.filesystem.load(entry.path)
    if not chunk then
        return false, "Error al cargar archivo: " .. tostring(loadErr)
    end
    local okRun, sceneModule = pcall(chunk)
    if not okRun then
        return false, "Error al ejecutar módulo: " .. tostring(sceneModule)
    end

    local instance = nil
    local sceneOpts = {
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        startClothed = true,
        returnToSceneSelector = returnToSceneSelectorWithFade
    }
    if type(sceneModule) == "table" and type(sceneModule.new) == "function" then
        local okNew, created = pcall(sceneModule.new, sceneOpts)
        if not okNew then
            return false, "Error al instanciar escena: " .. tostring(created)
        end
        instance = created
    elseif type(sceneModule) == "function" then
        local okNew, created = pcall(sceneModule, sceneOpts)
        if not okNew then
            return false, "Error al crear escena: " .. tostring(created)
        end
        instance = created
    else
        return false, "El módulo de escena no expone .new(opts)"
    end

    scene = instance
    if currentBindings and scene.applyKeybindings then
        scene:applyKeybindings(currentBindings)
    end
    if scene.hand then
        syncHandFromHardware(scene.hand)
    end
    appState = "scene"
    return true, nil
end

local function loadTransitionImage()
    local tCfg = MenuSetup.transition or {}
    local paths = tCfg.loadingImagePaths or { "assets/menu/loading_fade.png" }
    for _, path in ipairs(paths) do
        if type(path) == "string" and love.filesystem.getInfo(path, "file") ~= nil then
            local ok, img = pcall(love.graphics.newImage, path)
            if ok and img then
                return img
            end
        end
    end
    return nil
end

local function beginFadeTransition(opts)
    if transition.phase ~= "idle" then
        return false
    end
    opts = opts or {}
    local tCfg = MenuSetup.transition or {}
    if opts.useLoadingImage and (not loadingFadeImage) then
        loadingFadeImage = loadTransitionImage()
    end
    transition.phase = "fade_out"
    transition.elapsed = 0
    transition.alpha = 0
    transition.fadeOutDuration = math.max(0.05, opts.fadeOutDuration or tCfg.fadeOutDuration or 1.0)
    transition.fadeInDuration = math.max(0.05, opts.fadeInDuration or tCfg.fadeInDuration or 1.0)
    transition.holdDuration = math.max(0, (opts.holdDuration ~= nil) and opts.holdDuration or (tCfg.holdBlackDuration or 0.06))
    transition.useLoadingImage = (opts.useLoadingImage == true)
    transition.targetEntry = opts.targetEntry
    transition.onMidpoint = opts.onMidpoint
    transition.errorMessage = nil
    return true
end

local function beginMenuToSelectorTransition()
    local tCfg = MenuSetup.transition or {}
    return beginFadeTransition({
        fadeOutDuration = tCfg.menuToSelectorFadeOut or 0.75,
        fadeInDuration = tCfg.menuToSelectorFadeIn or 0.75,
        holdDuration = tCfg.holdBlackDuration or 0.06,
        useLoadingImage = false,
        onMidpoint = function()
            openSceneSelector()
        end
    })
end

local function beginSceneTransition(entry)
    local tCfg = MenuSetup.transition or {}
    return beginFadeTransition({
        fadeOutDuration = tCfg.fadeOutDuration or 3.0,
        fadeInDuration = tCfg.fadeInDuration or 1.5,
        holdDuration = tCfg.holdBlackDuration or 0.06,
        useLoadingImage = true,
        targetEntry = entry,
        onMidpoint = function()
            local ok, err = loadSceneEntry(entry)
            if not ok then
                transition.errorMessage = err
                print("[Transition] " .. tostring(err))
                openSceneSelector()
            end
        end
    })
end

returnToSceneSelectorWithFade = function(opts)
    opts = opts or {}
    local tCfg = MenuSetup.transition or {}
    if pauseMenu and pauseMenu.isPaused and pauseMenu:isPaused() then
        pauseMenu.paused = false
    end
    return beginFadeTransition({
        fadeOutDuration = opts.fadeOutDuration or tCfg.returnToSelectorFadeOut or 1.4,
        fadeInDuration = opts.fadeInDuration or tCfg.returnToSelectorFadeIn or 0.9,
        holdDuration = (opts.holdDuration ~= nil) and opts.holdDuration or (tCfg.holdBlackDuration or 0.06),
        useLoadingImage = false,
        onMidpoint = function()
            openSceneSelector()
        end
    })
end

local function updateTransition(dt)
    if transition.phase == "idle" then
        return
    end

    if transition.phase == "fade_out" then
        transition.elapsed = transition.elapsed + dt
        transition.alpha = smoothstep(clamp(transition.elapsed / transition.fadeOutDuration, 0, 1))
        if transition.elapsed >= transition.fadeOutDuration then
            transition.alpha = 1
            if transition.holdDuration > 0 then
                transition.phase = "hold"
                transition.elapsed = 0
            else
                if type(transition.onMidpoint) == "function" then
                    transition.onMidpoint()
                end
                transition.phase = "fade_in"
                transition.elapsed = 0
            end
        end
    elseif transition.phase == "hold" then
        transition.elapsed = transition.elapsed + dt
        transition.alpha = 1
        if transition.elapsed >= transition.holdDuration then
            if type(transition.onMidpoint) == "function" then
                transition.onMidpoint()
            end
            transition.phase = "fade_in"
            transition.elapsed = 0
        end
    elseif transition.phase == "fade_in" then
        transition.elapsed = transition.elapsed + dt
        transition.alpha = 1.0 - smoothstep(clamp(transition.elapsed / transition.fadeInDuration, 0, 1))
        if transition.elapsed >= transition.fadeInDuration then
            transition.phase = "idle"
            transition.alpha = 0
            transition.elapsed = 0
            transition.targetEntry = nil
            transition.onMidpoint = nil
            transition.useLoadingImage = false
        end
    end
end

function love.load(args)
    math.randomseed(os.time())
    love.graphics.setDefaultFilter("linear", "linear")
    if love.mouse and love.mouse.setVisible then
        love.mouse.setVisible(false)
    end
    local w, h = love.graphics.getDimensions()
    updateViewport(w, h)

    loadingFadeImage = loadTransitionImage()
    menuHand = Hand.new({ x = VIRTUAL_W * 0.5, y = VIRTUAL_H * 0.5 })

    SceneNavigator.registerReturnToSelector(returnToSceneSelectorWithFade)
    SceneNavigator.registerIsTransitioning(function()
        return transition.phase ~= "idle"
    end)
    Cinematic.registerGlobalRunner(playGlobalCinematic, function()
        return activeCinematic ~= nil and activeCinematic:isActive()
    end)

    mainMenu = MainMenu.new({
        setup = MenuSetup,
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        onPlayTriggered = function()
            beginMenuToSelectorTransition()
        end
    })

    sceneSelector = SceneSelector.new({
        setup = MenuSetup,
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        onSelectScene = function(entry)
            beginSceneTransition(entry)
        end,
        onBackToMenu = function()
            openMainMenu()
        end
    })

    keybindSetup = KeybindSetup.new({
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        saveFile = "keybinds.cfg",
        autoLoad = true,
        autoSave = true,
        startActive = true,
        onComplete = function(bindings)
            applyBindingsToTargets(bindings)
            if appState == "main_menu" or appState == "scene_selector" then
                syncHandFromHardware(menuHand)
            elseif scene and scene.hand then
                syncHandFromHardware(scene.hand)
            end
        end
    })

    pauseMenu = PauseMenu.new({
        virtualW = VIRTUAL_W,
        virtualH = VIRTUAL_H,
        onResume = function()
            if scene and scene.hand then
                syncHandFromHardware(scene.hand)
            end
            if scene and scene.subtitles and scene.subtitles.releaseChoiceGrab then
                scene.subtitles:releaseChoiceGrab()
            end
        end
    })

    local startDemoDirect = false
    if type(args) == "table" then
        for _, a in ipairs(args) do
            if a == "--demo" then
                startDemoDirect = true
                break
            end
        end
    end

    if startDemoDirect then
        appState = "scene"
        scene = SceneDemo.new({
            virtualW = VIRTUAL_W,
            virtualH = VIRTUAL_H,
            returnToSceneSelector = returnToSceneSelectorWithFade
        })
    else
        appState = "main_menu"
    end

    if keybindSetup:isCompleted() and keybindSetup:getBindings() then
        applyBindingsToTargets(keybindSetup:getBindings())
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
    if setupActive then
        return
    end

    updateTransition(clampedDt)
    local transBlocked = (transition.phase == "hold" or transition.phase == "fade_out")

    if appState == "main_menu" then
        if menuHand then
            menuHand:update(clampedDt)
        end
        if mainMenu then
            mainMenu:update(clampedDt, menuHand)
        end
    elseif appState == "scene_selector" then
        if menuHand then
            menuHand:update(clampedDt)
        end
        if sceneSelector then
            sceneSelector:update(clampedDt, menuHand, transBlocked)
        end
    elseif appState == "scene" then
        local cineActive = (activeCinematic ~= nil and activeCinematic:isActive())
        if cineActive then
            if transition.phase == "idle" then
                activeCinematic:update(clampedDt)
            end
        else
            if pauseMenu and transition.phase == "idle" then
                pauseMenu:update(clampedDt)
            end
            if scene and (not pauseMenu or not pauseMenu:isPaused()) then
                scene:update(clampedDt)
            end
        end
    end
end

function love.draw()
    local winW, winH = love.graphics.getDimensions()
    love.graphics.clear(0.03, 0.04, 0.06, 1)

    love.graphics.push()
    love.graphics.translate(viewport.offsetX, viewport.offsetY)
    love.graphics.scale(viewport.scale, viewport.scale)
    love.graphics.setScissor(viewport.offsetX, viewport.offsetY, viewport.w, viewport.h)

    if appState == "main_menu" then
        if mainMenu then
            mainMenu:draw(menuHand, debugMode)
        end
    elseif appState == "scene_selector" then
        if sceneSelector then
            sceneSelector:draw(menuHand, debugMode)
        end
    elseif appState == "scene" and scene then
        local cineActive = (activeCinematic ~= nil and activeCinematic:isActive())
        if (not cineActive) or (activeCinematic.drawUnderlayScene ~= false) then
            scene:draw()
        end
        if cineActive then
            activeCinematic:draw(VIRTUAL_W, VIRTUAL_H, debugMode)
        end
    end

    love.graphics.setShader()
    love.graphics.setStencilTest()

    local setupActive = (keybindSetup and keybindSetup:isActive()) == true
    local cineBlockingPause = (activeCinematic ~= nil and activeCinematic:isActive())
    if appState == "scene" and pauseMenu and transition.phase == "idle" and (not cineBlockingPause) then
        pauseMenu:draw(setupActive)
    end

    if transition.alpha > 0.002 then
        local a = clamp(transition.alpha, 0, 1)
        if transition.useLoadingImage and loadingFadeImage then
            local iw, ih = loadingFadeImage:getDimensions()
            love.graphics.setColor(1, 1, 1, a)
            love.graphics.draw(loadingFadeImage, 0, 0, 0, VIRTUAL_W / math.max(1, iw), VIRTUAL_H / math.max(1, ih))
        else
            local tCfg = MenuSetup.transition or {}
            local col = tCfg.color or { 0, 0, 0 }
            love.graphics.setColor(col[1], col[2], col[3], a)
            love.graphics.rectangle("fill", 0, 0, VIRTUAL_W, VIRTUAL_H)
        end
    end

    if keybindSetup then
        keybindSetup:draw()
    end

    love.graphics.setScissor()
    love.graphics.pop()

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
    end

    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:keypressed(key)
        return
    end

    if transition.phase == "fade_out" or transition.phase == "hold" then
        return
    end

    if appState == "main_menu" then
        if key == "f1" then
            debugMode = not debugMode
            return
        end
        if menuHand then
            menuHand:keypressed(key)
        end
        return
    elseif appState == "scene_selector" then
        if key == "f1" then
            debugMode = not debugMode
            return
        end
        if sceneSelector and sceneSelector:keypressed(key) then
            return
        end
        if menuHand then
            menuHand:keypressed(key)
        end
        return
    elseif appState == "scene" then
        if activeCinematic and activeCinematic:isActive() then
            if key == "f1" then
                debugMode = not debugMode
                if scene then
                    scene.debugMode = debugMode
                end
                return
            elseif key == "f3" and transition.phase == "idle" then
                stopActiveCinematic()
                returnToSceneSelectorWithFade()
                return
            end
            activeCinematic:keypressed(key)
            return
        end
        if key == "f3" and (not pauseMenu or not pauseMenu:isPaused()) and transition.phase == "idle" then
            returnToSceneSelectorWithFade()
            return
        end
        if pauseMenu and pauseMenu:keypressed(key) then
            return
        end
        if scene then
            scene:keypressed(key)
        end
    end
end

function love.keyreleased(key)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:keyreleased(key)
        return
    end

    if appState == "main_menu" or appState == "scene_selector" then
        if menuHand then
            menuHand:keyreleased(key)
        end
        return
    elseif appState == "scene" then
        if activeCinematic and activeCinematic:isActive() then
            return
        end
        if pauseMenu and pauseMenu:keyreleased(key) then
            return
        end
        if scene then
            scene:keyreleased(key)
        end
    end
end

function love.mousemoved(x, y, dx, dy)
    local setupActive = (keybindSetup and keybindSetup:isActive()) == true
    if setupActive then
        return
    end
    local vx, vy = screenToVirtual(x, y)

    if appState == "main_menu" or appState == "scene_selector" then
        if menuHand then
            menuHand:setPosition(vx, vy)
        end
        return
    elseif appState == "scene" then
        if activeCinematic and activeCinematic:isActive() then
            return
        end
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
end

function love.mousepressed(x, y, button)
    local vx, vy = screenToVirtual(x, y)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:mousepressed(vx, vy, button)
        return
    end
    if transition.phase == "fade_out" or transition.phase == "hold" then
        return
    end

    if appState == "main_menu" then
        if menuHand and menuHand:mousepressed(vx, vy, button) then
            return
        end
        if mainMenu then
            mainMenu:mousepressed(vx, vy, button)
        end
        return
    elseif appState == "scene_selector" then
        if menuHand and menuHand:mousepressed(vx, vy, button) then
            return
        end
        if sceneSelector then
            sceneSelector:mousepressed(vx, vy, button)
        end
        return
    elseif appState == "scene" then
        if activeCinematic and activeCinematic:isActive() then
            return
        end
        if pauseMenu and pauseMenu:mousepressed(vx, vy, button) then
            return
        end
        if scene then
            scene:mousepressed(vx, vy, button)
        end
    end
end

function love.mousereleased(x, y, button)
    local vx, vy = screenToVirtual(x, y)
    if keybindSetup and keybindSetup:isActive() then
        keybindSetup:mousereleased(vx, vy, button)
        return
    end

    if appState == "main_menu" or appState == "scene_selector" then
        if menuHand then
            menuHand:mousereleased(vx, vy, button)
        end
        return
    elseif appState == "scene" then
        if activeCinematic and activeCinematic:isActive() then
            return
        end
        if pauseMenu and pauseMenu:mousereleased(vx, vy, button) then
            return
        end
        if scene then
            scene:mousereleased(vx, vy, button)
        end
    end
end

function love.quit()
    if mainMenu and mainMenu.releaseResources then
        mainMenu:releaseResources()
    end
    return false
end
