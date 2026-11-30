-- ============================================================================
-- Plantilla de forma de tela: Camiseta (assets/cloths/camiseta.lua)
-- ============================================================================
-- Formato de rejilla ASCII (cada fila es un string; los espacios son opcionales):
--   .  = celda inactiva (recorte de escote, axilas y contorno exterior)
--   #  = nodo activo (hereda defaultNodeCollision y defaultNodeSnaggable)
--   C  = nodo activo con colision activada y candidato normal a atoro (snag)
--   N  = nodo activo sin colision (zona interior suave sobre el cuerpo)
--   S  = nodo activo con colision + probabilidad duplicada de snag (dobladillo)
--   X  = nodo activo con colision pero sin atoro (desliza sin engancharse)
--   A  = nodo activo marcado como anclaje inicial (drapeAnchor)
--   P  = nodo activo fijado de forma permanente en el mundo (pinned)
--
-- Nota: Cualquier parametro definido aqui puede sobrescribirse desde Cloth.new().
-- ============================================================================

return {
    name = "underwear",
    label = "underwear",

    -- Silueta 8x11 simétrica: tirantes/hombros + escote + tronco + dobladillo
    layout = {
        " . C N N N C . ",
        " . X N N N X . ",
        " . . N N N . . ",
        " . . N N N . . ",
        " . . N N N . . ",
        " . . X A X . . ",
    },

    -- Dimensiones base antes de ajustar al BodyMesh (ajustadas para mantener proporciones)
    width = 204,
    height = 110,

    -- Ajustes finos por nodo "(col,row)" en coordenadas base locales:
    -- Mitad izquierda (col 1) en espejo exacto respecto a la mitad derecha (col 8).
    nodeOffsets = {
        ["2,1"] = { 6, 19 }, ["3,1"] = { 0, 26 }, ["4,1"] = { 0, 30 }, ["5,1"] = { 0, 26 }, ["6,1"] = { -6, 19 },
        ["2,2"] = { 5, 0 },  ["3,2"] = { 0, 15 }, ["4,2"] = { 0, 20 }, ["5,2"] = { 0, 15 }, ["6,2"] = { -5, 0 },
        ["2,3"] = { 30, -3 },                     ["4,3"] = { 0, 10 },                      ["6,3"] = { -30, -3 },
                             ["3,4"] = { 15, -3 },                     ["5,4"] = { -15, -3 },
        --[[              ]] ["3,5"] = { 20, -3 },                     ["5,5"] = { -20, -3 },
        --[[              ]] ["3,6"] = { 20, -5 },                     ["5,6"] = { -20, -5 },
    },

    -- Anclajes iniciales sobre el BodyMesh:
    -- Coloca col 3 y col 7 en shoulder_l / shoulder_r con margen lateral para que las
    -- columnas colisionables (1..3 y 7..9) nazcan fuera del poligono del torso y piezas laterales.
    -- drapeAnchors = {
    --     { col = 3, row = 1, bodyNodeId = "shoulder_l", offsetX = 50, offsetY = 60, effortMultiplier = 1.0, nx = -0.8, ny = -0.6 },
    --     { col = 7, row = 1, bodyNodeId = "shoulder_r", offsetX = 50, offsetY = 60, effortMultiplier = 1.0, nx = 0.8,  ny = -0.6 }
    -- },

    -- Colisiones por defecto (solo colisionan los bordes/lados marcados con C/S)
    defaultNodeCollision = false,
    defaultNodeSnaggable = true,
    defaultSegmentCollision = false,
    segmentCollisionMap = function(a, b, kind)
        -- Los segmentos estructurales y diagonales de borde que unen nodos colisionables
        -- tambien bloquean contra cuerpo, piezas y extremidades.
        return (kind == "struct" or kind == "border") and a.collidable and b.collidable
    end,

    -- Dinamica de tejido elastico con resistencia muy alta
    damping = 70.95,
    stiffness = .0,
    elasticity = 10000.82,
    iterations = 6,
    enableShear = true,
    breakable = true,
    tearThreshold = 1.75,
    resistance = 1600,
    resistanceWearRate = 45,
    resistanceRecoveryRate = 6,
    maxStretchRatio = 200000.72,
    snagEnabled = true,
    snagReleaseEffort = 1.15,
    snagSlipDistance = 24,

    -- Apariencia visual
    color = { 0.22, 0.46, 0.72, 1 },
    borderColor = { 0.09, 0.1, .1, 1 },
    accentColor = { 0.92, 0.94, 0.88, 1 }
}
