local KeybindSetup = {}
KeybindSetup.__index = KeybindSetup

local RESERVED_KEYS = {
    space = true,
    escape = true,
    f1 = true,
    f2 = true,
    f11 = true,
    backspace = true,
    delete = true
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function isValidBindingList(list, slotCount, baseInput)
    if type(list) ~= "table" or #list ~= slotCount then
        return false
    end
    local seen = {}
    for i = 1, slotCount do
        local tok = list[i]
        if type(tok) ~= "string" then
            return false
        end
        tok = trim(tok)
        if tok == "" or tok == baseInput or RESERVED_KEYS[tok] or seen[tok] then
            return false
        end
        seen[tok] = true
    end
    return true
end

local function serializeBindings(bindings, baseInput)
    local lines = {
        "version=1",
        "base=" .. tostring(baseInput or "space")
    }
    for i, tok in ipairs(bindings) do
        lines[#lines + 1] = string.format("slot%d=%s", i, tostring(tok))
    end
    return table.concat(lines, "\n") .. "\n"
end

local function parseBindings(content, slotCount, baseInput)
    if type(content) ~= "string" or content == "" then
        return nil
    end
    local slots = {}
    for line in content:gmatch("[^\r\n]+") do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        if k then
            local idx = k:match("^slot(%d+)$")
            if idx then
                slots[tonumber(idx)] = trim(v)
            end
        end
    end
    local ordered = {}
    for i = 1, slotCount do
        ordered[i] = slots[i]
    end
    if not isValidBindingList(ordered, slotCount, baseInput) then
        return nil
    end
    return ordered
end

function KeybindSetup.formatInput(token, short)
    if not token then
        return "---"
    end
    local s = tostring(token)
    if s == "space" then
        return "ESPACIO"
    end
    local btn = s:match("^mouse(%d+)$")
    if btn then
        if short then
            return "M" .. btn
        end
        if btn == "1" then return "CLIC IZQ (M1)"
        elseif btn == "2" then return "CLIC DER (M2)"
        elseif btn == "3" then return "CLIC MED (M3)"
        else return "BOTÓN M" .. btn
        end
    end
    if #s == 1 then
        return string.upper(s)
    end
    local map = {
        lshift = short and "LSHF" or "SHIFT IZQ",
        rshift = short and "RSHF" or "SHIFT DER",
        lctrl = short and "LCT" or "CTRL IZQ",
        rctrl = short and "RCT" or "CTRL DER",
        lalt = short and "LALT" or "ALT IZQ",
        ralt = short and "RALT" or "ALT DER",
        tab = "TAB",
        ["return"] = "ENTER",
        kpenter = "KP ENTER"
    }
    return map[s] or string.upper(s)
end

function KeybindSetup.new(opts)
    opts = opts or {}
    local vw = opts.virtualW or 1280
    local vh = opts.virtualH or 720

    local modalW = 880
    local modalH = 468
    local mx = (vw - modalW) * 0.5
    local my = (vh - modalH) * 0.5

    local self = setmetatable({
        virtualW = vw,
        virtualH = vh,
        active = (opts.startActive ~= false),
        completed = false,
        phase = "assign", -- "assign" | "verify"
        assignIndex = 1,
        baseInput = "space",
        slotCount = 5,
        slots = { nil, nil, nil, nil, nil },
        bindings = nil,
        heldInputs = {},
        activeCount = 0,
        statusType = "info",
        statusMessage = "Paso 1/2: Pulsa la tecla o botón del ratón que quieras usar para el Dedo 1.",
        onComplete = opts.onComplete,

        toastText = "configuración realizada",
        toastTimer = 0,
        toastDuration = opts.toastDuration or 2.8,
        toastAlpha = 0,

        saveFile = opts.saveFile or "keybinds.cfg",
        savePath = opts.savePath or nil,
        autoSave = (opts.autoSave ~= false) and (opts.saveFile ~= nil or opts.savePath ~= nil or opts.autoSave == true),
        autoLoad = (opts.autoLoad == true),
        loadedFromSave = false,

        modalRect = { x = mx, y = my, w = modalW, h = modalH },
        resetBtnRect = { x = mx + modalW - 228, y = my + modalH - 54, w = 200, h = 34 },

        fontTitle = love.graphics.newFont(22),
        fontBody = love.graphics.newFont(15),
        fontSlot = love.graphics.newFont(18),
        fontSmall = love.graphics.newFont(13),
        fontToast = love.graphics.newFont(19)
    }, KeybindSetup)

    if self.autoLoad then
        local loaded = self:loadFromFile()
        if loaded then
            self.slots = { loaded[1], loaded[2], loaded[3], loaded[4], loaded[5] }
            self.bindings = { loaded[1], loaded[2], loaded[3], loaded[4], loaded[5] }
            self.completed = true
            self.active = false
            self.loadedFromSave = true
            self.statusType = "ok"
            self.statusMessage = "Controles cargados desde archivo guardado."
        end
    end

    return self
end

function KeybindSetup:saveToFile(filename)
    if not isValidBindingList(self.bindings, self.slotCount, self.baseInput) then
        return false, "invalid_bindings"
    end
    local payload = serializeBindings(self.bindings, self.baseInput)
    if self.savePath and (not filename) then
        local f, err = io.open(self.savePath, "wb")
        if not f then
            return false, err
        end
        f:write(payload)
        f:close()
        return true
    end
    if (not love) or (not love.filesystem) then
        return false, "no_filesystem"
    end
    local path = filename or self.saveFile
    return love.filesystem.write(path, payload)
end

function KeybindSetup:loadFromFile(filename)
    if self.savePath and (not filename) then
        local f = io.open(self.savePath, "rb")
        if not f then
            return nil
        end
        local content = f:read("*a")
        f:close()
        return parseBindings(content, self.slotCount, self.baseInput)
    end
    if (not love) or (not love.filesystem) then
        return nil
    end
    local path = filename or self.saveFile
    if not love.filesystem.getInfo(path, "file") then
        return nil
    end
    local content = love.filesystem.read(path)
    return parseBindings(content, self.slotCount, self.baseInput)
end

function KeybindSetup:deleteSaveFile(filename)
    if self.savePath and (not filename) then
        os.remove(self.savePath)
        return true
    end
    if (not love) or (not love.filesystem) then
        return false
    end
    local path = filename or self.saveFile
    if love.filesystem.getInfo(path, "file") then
        return love.filesystem.remove(path)
    end
    return true
end

function KeybindSetup:hasSavedBindings(filename)
    return self:loadFromFile(filename) ~= nil
end

function KeybindSetup:isLoadedFromSave()
    return self.loadedFromSave == true
end

function KeybindSetup:getSaveFilePath()
    if self.savePath then
        return self.savePath
    end
    if love and love.filesystem and love.filesystem.getSaveDirectory then
        return love.filesystem.getSaveDirectory() .. "/" .. tostring(self.saveFile)
    end
    return tostring(self.saveFile)
end

function KeybindSetup:isActive()
    return self.active == true
end

function KeybindSetup:isCompleted()
    return self.completed == true
end

function KeybindSetup:getPhase()
    return self.phase
end

function KeybindSetup:getAssignIndex()
    return self.assignIndex
end

function KeybindSetup:getBindings()
    if not self.bindings then
        return nil
    end
    return {
        self.bindings[1],
        self.bindings[2],
        self.bindings[3],
        self.bindings[4],
        self.bindings[5]
    }
end

function KeybindSetup:getToastState()
    return self.toastText, self.toastAlpha, self.toastTimer
end

function KeybindSetup:open()
    self.active = true
    self.heldInputs = {}
    self.activeCount = 0
    self.phase = "assign"
    self.assignIndex = 1
    self.slots = { nil, nil, nil, nil, nil }
    self.statusType = "info"
    self.statusMessage = "Paso 1/2: Pulsa la tecla o botón del ratón que quieras usar para el Dedo 1."
    return self
end

function KeybindSetup:resetSlots()
    self.slots = { nil, nil, nil, nil, nil }
    self.phase = "assign"
    self.assignIndex = 1
    self.activeCount = 0
    self.statusType = "info"
    self.statusMessage = "Slots limpiados. Paso 1/2: Pulsa la tecla o botón del ratón para el Dedo 1."
    return self
end

function KeybindSetup:findSlotByToken(token)
    for i = 1, self.slotCount do
        if self.slots[i] == token then
            return i
        end
    end
    return nil
end

function KeybindSetup:allHeldInOrder()
    if not self.heldInputs[self.baseInput] then
        return false
    end
    if self.activeCount < self.slotCount then
        return false
    end
    for i = 1, self.slotCount do
        local tok = self.slots[i]
        if not tok or not self.heldInputs[tok] then
            return false
        end
    end
    return true
end

function KeybindSetup:handleAssignPress(token)
    if token == "delete" then
        self:resetSlots()
        return true
    end

    if token == "backspace" then
        if self.assignIndex > 1 then
            self.assignIndex = self.assignIndex - 1
            self.slots[self.assignIndex] = nil
            self.statusType = "info"
            self.statusMessage = string.format("Paso 1/2: Pulsa la nueva tecla o botón del ratón para el Dedo %d.", self.assignIndex)
        else
            self:resetSlots()
        end
        return true
    end

    if token == self.baseInput then
        self.statusType = "warn"
        self.statusMessage = "ESPACIO es fijo para el contacto base (Eje Z). Elige otra tecla o botón del ratón para el Dedo " .. self.assignIndex .. "."
        return true
    end

    if RESERVED_KEYS[token] then
        self.statusType = "warn"
        self.statusMessage = string.format("La tecla %s está reservada para el sistema. Elige otra tecla o botón del ratón.",
            KeybindSetup.formatInput(token))
        return true
    end

    local existingIdx = self:findSlotByToken(token)
    if existingIdx ~= nil then
        self.statusType = "warn"
        self.statusMessage = string.format("%s ya fue asignado al Dedo %d. Elige una entrada distinta para el Dedo %d.",
            KeybindSetup.formatInput(token), existingIdx, self.assignIndex)
        return true
    end

    self.slots[self.assignIndex] = token
    local assignedSlot = self.assignIndex
    self.assignIndex = self.assignIndex + 1

    if self.assignIndex <= self.slotCount then
        self.statusType = "ok"
        self.statusMessage = string.format("Dedo %d asignado a %s. Ahora pulsa la entrada para el Dedo %d.",
            assignedSlot, KeybindSetup.formatInput(token), self.assignIndex)
    else
        self.phase = "verify"
        self.activeCount = 0
        self.statusType = "ok"
        self.statusMessage = string.format(
            "Paso 2/2 (Anti-Ghosting): Mantén ESPACIO y pulsa 1 → 5 en orden (%s) sin soltar ninguno.",
            KeybindSetup.formatInput(self.slots[1], true)
        )
    end

    return true
end

function KeybindSetup:handleVerifyPress(token)
    if token == "backspace" or token == "delete" then
        self:resetSlots()
        return true
    end

    if RESERVED_KEYS[token] and token ~= self.baseInput then
        self.statusType = "warn"
        self.statusMessage = string.format("La tecla %s está reservada. Usa ESPACIO y tus 5 entradas elegidas.",
            KeybindSetup.formatInput(token))
        return true
    end

    if token == self.baseInput then
        self.activeCount = 0
        self.statusType = "info"
        self.statusMessage = string.format(
            "ESPACIO activo. Sin soltarlo, pulsa el Dedo 1 (%s) y sigue en orden 1 → 5.",
            KeybindSetup.formatInput(self.slots[1])
        )
        return true
    end

    if not self.heldInputs[self.baseInput] then
        self.statusType = "warn"
        self.statusMessage = "Primero mantén presionado ESPACIO antes de probar tus 5 entradas en orden."
        return true
    end

    local nextIdx = self.activeCount + 1
    local expectedTok = self.slots[nextIdx]
    local existingIdx = self:findSlotByToken(token)

    if token == expectedTok then
        self.activeCount = nextIdx
        if self.activeCount < self.slotCount then
            self.statusType = "ok"
            self.statusMessage = string.format(
                "Dedo %d (%s) activo. Mantén todo y pulsa Dedo %d (%s).",
                nextIdx, KeybindSetup.formatInput(token), nextIdx + 1, KeybindSetup.formatInput(self.slots[nextIdx + 1])
            )
        end
    else
        self.activeCount = 0
        self.statusType = "warn"
        if existingIdx ~= nil then
            self.statusMessage = string.format(
                "Orden incorrecto: pulsaste Dedo %d (%s) pero tocaba Dedo %d (%s). Mantén ESPACIO y repite 1 → 5.",
                existingIdx, KeybindSetup.formatInput(token), nextIdx, KeybindSetup.formatInput(expectedTok)
            )
        else
            self.statusMessage = string.format(
                "Entrada no asignada (%s): tocaba Dedo %d (%s). Mantén ESPACIO y pulsa 1 → 5 (o Backspace para reasignar).",
                KeybindSetup.formatInput(token), nextIdx, KeybindSetup.formatInput(expectedTok)
            )
        end
        return true
    end

    if self:allHeldInOrder() then
        self.bindings = {
            self.slots[1],
            self.slots[2],
            self.slots[3],
            self.slots[4],
            self.slots[5]
        }
        self.completed = true
        self.active = false
        self.statusType = "ok"
        self.statusMessage = self.toastText
        self.toastTimer = self.toastDuration
        self.toastAlpha = 1.0
        if self.autoSave then
            self:saveToFile()
        end
        if self.onComplete then
            self.onComplete(self:getBindings())
        end
    end

    return true
end

function KeybindSetup:handleInputPress(token)
    if not self.active or not token then
        return false
    end

    -- Ignore OS key-repeat for an already held input
    if self.heldInputs[token] then
        return true
    end
    self.heldInputs[token] = true

    if self.phase == "assign" then
        return self:handleAssignPress(token)
    end
    return self:handleVerifyPress(token)
end

function KeybindSetup:handleInputRelease(token)
    if not token then
        return false
    end
    self.heldInputs[token] = nil
    if not self.active or self.phase ~= "verify" then
        return false
    end

    if token == self.baseInput then
        if self.activeCount > 0 then
            self.statusType = "warn"
            self.statusMessage = "Soltaste ESPACIO antes de completar los 5 dedos. Mantén ESPACIO y repite 1 → 5."
        else
            self.statusType = "info"
            self.statusMessage = "Mantén ESPACIO presionado para iniciar la prueba 1 → 5."
        end
        self.activeCount = 0
        return true
    end

    local idx = self:findSlotByToken(token)
    if idx and idx <= self.activeCount then
        self.activeCount = 0
        self.statusType = "warn"
        self.statusMessage = string.format(
            "Soltaste el Dedo %d (%s) antes de tener los 5 a la vez. Mantén ESPACIO y reintenta 1 → 5 (o Backspace para cambiar teclas).",
            idx, KeybindSetup.formatInput(token)
        )
        return true
    end

    return true
end

function KeybindSetup:keypressed(key)
    return self:handleInputPress(key)
end

function KeybindSetup:keyreleased(key)
    return self:handleInputRelease(key)
end

local function pointInRect(px, py, r)
    return px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)
end

function KeybindSetup:mousepressed(vx, vy, button)
    if not self.active then
        return false
    end
    if button == 1 and vx and vy and pointInRect(vx, vy, self.resetBtnRect) then
        self:resetSlots()
        return true
    end
    return self:handleInputPress("mouse" .. tostring(button))
end

function KeybindSetup:mousereleased(vx, vy, button)
    return self:handleInputRelease("mouse" .. tostring(button))
end

function KeybindSetup:update(dt)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end

    if self.toastTimer > 0 then
        self.toastTimer = math.max(0, self.toastTimer - clamped)
        local fadeTime = 0.85
        if self.toastTimer < fadeTime then
            self.toastAlpha = clamp(self.toastTimer / fadeTime, 0, 1)
        else
            self.toastAlpha = 1.0
        end
    else
        self.toastAlpha = 0
    end
end

function KeybindSetup:drawToast()
    if self.toastAlpha <= 0.01 then
        return
    end

    local a = self.toastAlpha
    local bw = 360
    local bh = 52
    local bx = (self.virtualW - bw) * 0.5
    local by = 28

    love.graphics.setColor(0.06, 0.14, 0.14, 0.92 * a)
    love.graphics.rectangle("fill", bx, by, bw, bh, 12, 12)
    love.graphics.setColor(0.36, 0.95, 0.78, 0.95 * a)
    love.graphics.setLineWidth(2.2)
    love.graphics.rectangle("line", bx, by, bw, bh, 12, 12)

    love.graphics.setFont(self.fontToast)
    love.graphics.setColor(0.86, 1.0, 0.94, a)
    love.graphics.printf(self.toastText, bx + 12, by + 14, bw - 24, "center")
end

function KeybindSetup:draw()
    if self.active then
        local m = self.modalRect

        -- Backdrop veil
        love.graphics.setColor(0.03, 0.05, 0.08, 0.84)
        love.graphics.rectangle("fill", 0, 0, self.virtualW, self.virtualH)

        -- Main panel
        love.graphics.setColor(0.08, 0.11, 0.17, 0.97)
        love.graphics.rectangle("fill", m.x, m.y, m.w, m.h, 16, 16)
        love.graphics.setColor(0.42, 0.74, 0.98, 0.88)
        love.graphics.setLineWidth(2.4)
        love.graphics.rectangle("line", m.x, m.y, m.w, m.h, 16, 16)

        love.graphics.setFont(self.fontTitle)
        love.graphics.setColor(0.62, 0.88, 1.0, 0.98)
        love.graphics.printf("Configuración de Entradas y Prueba Anti-Ghosting", m.x + 28, m.y + 20, m.w - 56, "center")

        -- 2-step indicator pills
        local step1Active = (self.phase == "assign")
        local step2Active = (self.phase == "verify")
        local pillW = 340
        local pillH = 28
        local p1x = m.x + m.w * 0.5 - pillW - 10
        local p2x = m.x + m.w * 0.5 + 10
        local py = m.y + 56

        love.graphics.setColor(step1Active and { 0.16, 0.30, 0.48, 0.96 } or { 0.12, 0.24, 0.22, 0.90 })
        love.graphics.rectangle("fill", p1x, py, pillW, pillH, 7, 7)
        love.graphics.setColor(step1Active and { 0.50, 0.84, 1.0, 0.98 } or { 0.36, 0.92, 0.76, 0.85 })
        love.graphics.setLineWidth(1.6)
        love.graphics.rectangle("line", p1x, py, pillW, pillH, 7, 7)
        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(0.94, 0.98, 1.0, 0.96)
        love.graphics.printf(step1Active and "1. Elegir 5 entradas (detectando tecla...)" or "1. 5 entradas elegidas [OK]",
            p1x + 8, py + 7, pillW - 16, "center")

        love.graphics.setColor(step2Active and { 0.16, 0.30, 0.48, 0.96 } or { 0.11, 0.14, 0.20, 0.85 })
        love.graphics.rectangle("fill", p2x, py, pillW, pillH, 7, 7)
        love.graphics.setColor(step2Active and { 0.50, 0.84, 1.0, 0.98 } or { 0.32, 0.42, 0.58, 0.65 })
        love.graphics.rectangle("line", p2x, py, pillW, pillH, 7, 7)
        love.graphics.setColor(step2Active and { 0.94, 0.98, 1.0, 0.96 } or { 0.64, 0.72, 0.84, 0.80 })
        love.graphics.printf("2. Validar ESPACIO + 5 a la vez en orden", p2x + 8, py + 7, pillW - 16, "center")

        love.graphics.setFont(self.fontBody)
        love.graphics.setColor(0.84, 0.90, 0.97, 0.94)
        local subtitleMsg = step1Active
            and "Pulsa una tecla o botón del ratón para cada dedo (1 → 5). Puedes usar Backspace para corregir."
            or "Ahora mantén ESPACIO y pulsa tus 5 entradas en orden (1 → 5) sin soltarlas para evitar ghosting."
        love.graphics.printf(subtitleMsg, m.x + 36, m.y + 96, m.w - 72, "center")

        -- Fixed base input card (ESPACIO)
        local spaceHeld = self.heldInputs[self.baseInput] == true
        local baseW = 250
        local baseH = 54
        local baseX = (self.virtualW - baseW) * 0.5
        local baseY = m.y + 132

        love.graphics.setColor(spaceHeld and { 0.14, 0.36, 0.34, 0.96 } or { 0.13, 0.17, 0.25, 0.95 })
        love.graphics.rectangle("fill", baseX, baseY, baseW, baseH, 10, 10)
        love.graphics.setColor(spaceHeld and { 0.36, 0.95, 0.78, 0.98 } or { 0.50, 0.74, 0.96, 0.80 })
        love.graphics.setLineWidth(spaceHeld and 2.5 or 1.8)
        love.graphics.rectangle("line", baseX, baseY, baseW, baseH, 10, 10)

        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(0.75, 0.86, 0.98, 0.90)
        love.graphics.printf("ENTRADA BASE FIJA (EJE Z)", baseX, baseY + 7, baseW, "center")
        love.graphics.setFont(self.fontSlot)
        love.graphics.setColor(spaceHeld and { 0.65, 1.0, 0.88, 1.0 } or { 0.95, 0.98, 1.0, 0.95 })
        love.graphics.printf(spaceHeld and "ESPACIO [ACTIVO]" or (step2Active and "MANTENER ESPACIO" or "ESPACIO (Fija)"),
            baseX, baseY + 25, baseW, "center")

        -- 5 custom slots
        local slotW = 148
        local slotH = 114
        local gap = 16
        local totalW = slotW * 5 + gap * 4
        local startX = m.x + (m.w - totalW) * 0.5
        local slotY = m.y + 206

        for i = 1, self.slotCount do
            local sx = startX + (i - 1) * (slotW + gap)
            local tok = self.slots[i]
            local isAssignTarget = (self.phase == "assign") and (i == self.assignIndex)
            local isActiveSlot = (self.phase == "verify") and (i <= self.activeCount) and tok and (self.heldInputs[tok] == true)
            local isNextVerify = (self.phase == "verify") and (i == self.activeCount + 1) and spaceHeld
            local isAssignedInAssign = (self.phase == "assign") and (tok ~= nil)

            if isActiveSlot or isAssignedInAssign then
                love.graphics.setColor(0.14, 0.36, 0.34, 0.96)
            elseif isAssignTarget or isNextVerify then
                love.graphics.setColor(0.16, 0.25, 0.40, 0.98)
            else
                love.graphics.setColor(0.11, 0.14, 0.21, 0.94)
            end
            love.graphics.rectangle("fill", sx, slotY, slotW, slotH, 10, 10)

            if isActiveSlot then
                love.graphics.setColor(0.36, 0.96, 0.78, 0.98)
                love.graphics.setLineWidth(2.6)
            elseif isAssignTarget or isNextVerify then
                love.graphics.setColor(0.48, 0.84, 1.0, 0.98)
                love.graphics.setLineWidth(2.4)
            elseif isAssignedInAssign then
                love.graphics.setColor(0.36, 0.88, 0.74, 0.88)
                love.graphics.setLineWidth(1.8)
            else
                love.graphics.setColor(0.32, 0.44, 0.62, 0.72)
                love.graphics.setLineWidth(1.6)
            end
            love.graphics.rectangle("line", sx, slotY, slotW, slotH, 10, 10)

            love.graphics.setFont(self.fontSmall)
            love.graphics.setColor(0.74, 0.84, 0.96, 0.90)
            love.graphics.printf(string.format("DEDO %d (Slot %d)", i, i), sx + 6, slotY + 10, slotW - 12, "center")

            love.graphics.setFont(self.fontSlot)
            love.graphics.setColor((isActiveSlot or isAssignedInAssign) and { 0.72, 1.0, 0.90, 1 } or { 0.94, 0.97, 1.0, 0.96 })
            local displayTok = isAssignTarget and "..." or KeybindSetup.formatInput(tok, true)
            love.graphics.printf(displayTok, sx + 6, slotY + 42, slotW - 12, "center")

            love.graphics.setFont(self.fontSmall)
            local stateLabel = "PENDIENTE"
            local stateCol = { 0.64, 0.72, 0.84, 0.82 }
            if self.phase == "assign" then
                if isAssignTarget then
                    stateLabel = "ESPERANDO TECLA"
                    stateCol = { 0.56, 0.86, 1.0, 0.98 }
                elseif tok then
                    stateLabel = "ELEGIDA"
                    stateCol = { 0.42, 0.96, 0.78, 0.96 }
                end
            else
                if isActiveSlot then
                    stateLabel = "ACTIVO"
                    stateCol = { 0.42, 0.98, 0.80, 0.98 }
                elseif isNextVerify then
                    stateLabel = "PULSAR AHORA"
                    stateCol = { 0.56, 0.86, 1.0, 0.98 }
                elseif tok then
                    stateLabel = "LISTO"
                    stateCol = { 0.72, 0.82, 0.94, 0.88 }
                end
            end
            love.graphics.setColor(stateCol)
            love.graphics.printf(stateLabel, sx + 6, slotY + 82, slotW - 12, "center")
        end

        -- Status banner
        local bannerX = m.x + 32
        local bannerY = m.y + 340
        local bannerW = m.w - 64
        local bannerH = 50
        local stCol = { 0.44, 0.78, 1.0 }
        if self.statusType == "warn" then
            stCol = { 1.0, 0.66, 0.34 }
        elseif self.statusType == "ok" then
            stCol = { 0.36, 0.95, 0.78 }
        end

        love.graphics.setColor(0.05, 0.07, 0.11, 0.90)
        love.graphics.rectangle("fill", bannerX, bannerY, bannerW, bannerH, 8, 8)
        love.graphics.setColor(stCol[1], stCol[2], stCol[3], 0.75)
        love.graphics.setLineWidth(1.6)
        love.graphics.rectangle("line", bannerX, bannerY, bannerW, bannerH, 8, 8)

        love.graphics.setFont(self.fontBody)
        love.graphics.setColor(stCol[1], stCol[2], stCol[3], 0.98)
        love.graphics.printf(self.statusMessage, bannerX + 14, bannerY + 15, bannerW - 28, "center")

        -- Footer + Reset button
        love.graphics.setFont(self.fontSmall)
        love.graphics.setColor(0.72, 0.80, 0.90, 0.86)
        love.graphics.print("Puedes mezclar teclas y botones del ratón (M1, M2, M3) para evitar ghosting.", m.x + 32, m.y + m.h - 42)

        local rb = self.resetBtnRect
        love.graphics.setColor(0.18, 0.22, 0.32, 0.95)
        love.graphics.rectangle("fill", rb.x, rb.y, rb.w, rb.h, 8, 8)
        love.graphics.setColor(0.54, 0.74, 0.96, 0.85)
        love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", rb.x, rb.y, rb.w, rb.h, 8, 8)
        love.graphics.setColor(0.92, 0.96, 1.0, 0.96)
        love.graphics.printf(self.phase == "assign" and "Reiniciar (Delete)" or "Cambiar teclas (Backspace)",
            rb.x + 6, rb.y + 9, rb.w - 12, "center")
    end

    self:drawToast()
end

return KeybindSetup
