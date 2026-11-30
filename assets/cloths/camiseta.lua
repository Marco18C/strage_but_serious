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
    name = "camiseta",
    label = "Camiseta",

    -- Silueta 8x11 simétrica: tirantes/hombros + escote + tronco + dobladillo
    layout = {
        " C A . . . . A C ", -- Fila 1: hombros exteriores (C) + anclajes de cuello (A)
        " N N . . . . N N ",
        " N N . . . . N N ",
        " N N N . . N N N ", -- Fila 2: parte superior de mangas y base curva del escote
        " S N N N N N N S ", -- Fila 3: mangas completas y zona pectoral
        " X N N N N N N X ", -- Fila 5: laterales bajos
        " . N N N N N N . ", -- Fila 6: esquinas del dobladillo con mayor probabilidad de snag
        " . . . . . . . . ",
        " . . . . . . . . ",
    },

    -- Dimensiones base antes de ajustar al BodyMesh (ajustadas para mantener proporciones)
    width = 160,
    height = 165,

    -- Ajustes finos por nodo "(col,row)" en coordenadas base locales:
    -- Mitad izquierda (col 1) en espejo exacto respecto a la mitad derecha (col 8).
    nodeOffsets = {
        ["1,1"] = { 20, 2 },   ["1,2"] = { 20, 1 },  ["1,3"] = { 20, 2 },   ["1,4"] = { 10, 2 },  ["2,9"] = {20, 3},-- ["2,10"] = {20, 3},
        ["8,1"] = { -20, 2 },  ["8,2"] = { -20, 1 }, ["8,3"] = { -20, 2 },  ["8,4"] = { -10, 2 }, ["7,9"] = {-10, 3},-- ["7,10"] = {-20, 3},
        ["3,4"] = { -10, -3 }, ["6,4"] = { 10, -3 },
    },

    -- Anclajes iniciales sobre el BodyMesh:
    -- Coloca col 3 y col 7 en shoulder_l / shoulder_r con margen lateral para que las
    -- columnas colisionables (1..3 y 7..9) nazcan fuera del poligono del torso y piezas laterales.
    -- drapeAnchors = {
    --     { col = 3, row = 1, bodyNodeId = "shoulder_l", offsetX = -36, offsetY = 40, effortMultiplier = 1.0, nx = -0.8, ny = -0.6 },
    --     { col = 7, row = 1, bodyNodeId = "shoulder_r", offsetX = -36,  offsetY = 40, effortMultiplier = 1.0, nx = 0.8,  ny = -0.6 }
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

    -- Dinamica de tejido resistente con desgaste progresivo
    damping = 70.95,
    stiffness = 10.88,
    elasticity = 0.82,
    iterations = 6,
    enableShear = true,
    breakable = true,
    tearThreshold = 1.65,
    resistance = 1600,
    resistanceWearRate = 55,
    resistanceRecoveryRate = 4,
    maxStretchRatio = 20.72,
    snagEnabled = true,
    snagReleaseEffort = 1.15,
    snagSlipDistance = 24,

    -- Apariencia visual
    color = { 0.22, 0.46, 0.72, 0.92 },
    borderColor = { 00, 00, 0, 1 }, -- { 0.56, 0.86, 1.0, 0.95 },
    accentColor = { 0.48, 0.94, 0.88, 0.92 }
}
