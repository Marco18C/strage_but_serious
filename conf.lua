function love.conf(t)
    t.identity = "motor_2d_modular"
    t.appendidentity = false
    t.version = "11.5"
    t.console = false

    t.window.title = "Motor 2D Modular - Escena Demo (1280x720)"
    t.window.icon = nil
    t.window.width = 1280
    t.window.height = 720
    t.window.borderless = false
    t.window.resizable = true
    t.window.minwidth = 640
    t.window.minheight = 360
    t.window.fullscreen = false
    t.window.fullscreentype = "desktop"
    t.window.vsync = 1
    t.window.msaa = 4
    t.window.stencil = true
    t.window.highdpi = false
    t.window.usedpiscale = false
end
