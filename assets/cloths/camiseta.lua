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

    -- Silueta 9x7: hombros + cuello en U + mangas cortas + tronco + dobladillo
    layout = {
        " C A . . . . A C ", -- Fila 1: hombros exteriores (C) + anclajes de cuello (A)
        " N N . . . . N N ",
        " N N . . . . N N ",
        " N N . . . . N N ", -- Fila 2: parte superior de mangas y base curva del escote
        " N N N N N N N N ", -- Fila 3: mangas completas y zona pectoral
        " C N N N N N N C ", -- Fila 4: axilas recortadas y laterales superiores del tronco
        " C N N N N N N C ", -- Fila 5: laterales medios (cintura)
        " C N N N N N N C ", -- Fila 6: laterales bajos
        " A N N N N N N A ", -- Fila 7: esquinas del dobladillo con mayor probabilidad de snag
        " S N N N N N N S ",
        " S N N N N N N S ",
    },

    -- Dimensiones base antes de ajustar al BodyMesh (ajustadas para mantener proporciones)
    width = 210,
    height = 158,

    -- Ajustes finos por nodo "(col,row)" en coordenadas base locales:
    -- Compacta ligeramente las columnas de las mangas (1, 2, 8, 9) y suaviza el escote.
    nodeOffsets = {
        ["1,2"] = { 46, 4 },   ["1,3"] = { 46, 6 },
        ["2,1"] = { 20, 2 },   ["2,2"] = { 20, 1 },  ["2,3"] = { 20, 2 },
        ["4,2"] = { 0, 3 },    ["5,2"] = { 0, 5 },   ["6,2"] = { 0, 3 },
        ["8,1"] = { -20, 2 },  ["8,2"] = { -20, 1 }, ["8,3"] = { -20, 2 },
        ["9,2"] = { -46, 4 },  ["9,3"] = { -46, 6 }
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

    -- Dinamica de tejido resistente (no rompible)
    damping = 0.95,
    stiffness = 0.88,
    elasticity = 0.42,
    iterations = 6,
    enableShear = true,
    breakable = false,
    maxStretchRatio = 1.72,
    snagEnabled = true,
    snagReleaseEffort = 1.15,
    snagSlipDistance = 24,

    -- Apariencia visual
    color = { 0.22, 0.46, 0.72, 0.92 },
    borderColor = { 0.56, 0.86, 1.0, 0.95 },
    accentColor = { 0.48, 0.94, 0.88, 0.92 }
}
