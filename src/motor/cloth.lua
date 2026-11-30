local Assets = require("src.assets")
local Wetness = require("src.motor.wetness")

local Cloth = {}
Cloth.__index = Cloth

local SURFACE_EPS = 0.08
local shapesBasePath = "assets/cloths"
local shapeCache = {}

local VERTEX_FORMAT = {
    { "VertexPosition", "float", 2 },
    { "VertexTexCoord", "float", 2 },
    { "VertexColor",    "float", 4 }
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function shallowCopyTable(src)
    if type(src) ~= "table" then
        return src
    end
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local function resolveShapePath(spec)
    local path = tostring(spec):gsub("\\", "/"):gsub("^%s+", ""):gsub("%s+$", "")
    if path == "" then
        return nil
    end
    if not path:match("%.lua$") then
        path = path .. ".lua"
    end
    local base = shapesBasePath:gsub("/+$", "")
    if (not path:find("/", 1, true)) and base ~= "" then
        path = base .. "/" .. path
    end
    return path
end

local function parseLayoutGrid(layout)
    if type(layout) ~= "table" then
        return nil, "layout must be a table of row strings"
    end

    local cleanRows = {}
    local maxCols = 0
    for _, rawLine in ipairs(layout) do
        if type(rawLine) == "string" then
            local compact = rawLine:gsub("%s+", "")
            if #compact > 0 then
                cleanRows[#cleanRows + 1] = compact
                if #compact > maxCols then
                    maxCols = #compact
                end
            end
        end
    end

    local rows = #cleanRows
    if rows < 2 or maxCols < 2 then
        return nil, "layout must have at least 2 rows and 2 columns"
    end

    local cellMap = {}
    local layoutAnchors = {}
    local activeCount = 0

    for r = 1, rows do
        cellMap[r] = {}
        local line = cleanRows[r]
        for c = 1, maxCols do
            local ch = (c <= #line) and line:sub(c, c) or "."
            local cell = {
                col = c,
                row = r,
                symbol = ch,
                active = true,
                collidable = nil,
                snaggable = nil,
                snagChanceMultiplier = 1.0,
                isLayoutAnchor = false,
                pinned = false
            }

            if ch == "." or ch == "_" then
                cell.active = false
            elseif ch == "C" or ch == "c" then
                cell.collidable = true
                cell.snaggable = true
            elseif ch == "N" or ch == "n" then
                cell.collidable = false
                cell.snaggable = false
            elseif ch == "S" or ch == "s" then
                cell.collidable = true
                cell.snaggable = true
                cell.snagChanceMultiplier = 2.0
            elseif ch == "X" or ch == "x" then
                cell.collidable = true
                cell.snaggable = false
            elseif ch == "A" or ch == "a" then
                cell.collidable = true
                cell.snaggable = true
                cell.isLayoutAnchor = true
                layoutAnchors[#layoutAnchors + 1] = { col = c, row = r }
            elseif ch == "P" or ch == "p" then
                cell.collidable = true
                cell.snaggable = false
                cell.pinned = true
            end

            if cell.active then
                activeCount = activeCount + 1
            end
            cellMap[r][c] = cell
        end
    end

    if activeCount < 2 then
        return nil, "layout must define at least 2 active nodes"
    end

    return {
        cols = maxCols,
        rows = rows,
        cellMap = cellMap,
        activeCount = activeCount,
        layoutAnchors = layoutAnchors
    }, nil
end

local function normalizeShapeDefinition(def, sourceLabel)
    if type(def) ~= "table" then
        return nil, "cloth shape must return a table"
    end

    local parsedLayout = nil
    if def.layout ~= nil then
        local err
        parsedLayout, err = parseLayoutGrid(def.layout)
        if not parsedLayout then
            return nil, err
        end
    else
        local cols = math.floor(tonumber(def.cols) or 0)
        local rows = math.floor(tonumber(def.rows) or 0)
        if cols < 2 or rows < 2 then
            return nil, "cloth shape must provide either layout or cols/rows >= 2"
        end
    end

    local out = shallowCopyTable(def)
    out._parsedLayout = parsedLayout
    out._source = sourceLabel or def.name or "inline_shape"
    return out, nil
end

function Cloth.setShapesBasePath(path)
    if type(path) == "string" and path ~= "" then
        shapesBasePath = path:gsub("\\", "/"):gsub("/+$", "")
        shapeCache = {}
    end
end

function Cloth.getShapesBasePath()
    return shapesBasePath
end

function Cloth.clearShapeCache()
    shapeCache = {}
end

function Cloth.loadShape(shapeSpec)
    if type(shapeSpec) == "table" then
        return normalizeShapeDefinition(shapeSpec, shapeSpec.name or "inline_table")
    end
    if type(shapeSpec) ~= "string" then
        return nil, "invalid shape specification"
    end

    local path = resolveShapePath(shapeSpec)
    if not path then
        return nil, "empty cloth shape path"
    end

    if shapeCache[path] then
        return shallowCopyTable(shapeCache[path]), nil
    end

    local chunk, loadErr = nil, nil
    if love and love.filesystem and love.filesystem.getInfo and love.filesystem.load then
        if love.filesystem.getInfo(path, "file") ~= nil then
            chunk, loadErr = love.filesystem.load(path)
        end
    end
    if not chunk and loadfile then
        chunk, loadErr = loadfile(path)
    end
    if not chunk then
        return nil, loadErr or ("cloth shape file not found: " .. path)
    end

    local sandbox = {
        math = math,
        ipairs = ipairs,
        pairs = pairs,
        tonumber = tonumber,
        tostring = tostring,
        string = string,
        table = table,
        type = type,
        unpack = unpack
    }
    if setfenv then
        setfenv(chunk, sandbox)
    end

    local ok, rawDef = pcall(chunk)
    if not ok then
        return nil, "error executing cloth shape '" .. path .. "': " .. tostring(rawDef)
    end

    local norm, normErr = normalizeShapeDefinition(rawDef, path)
    if not norm then
        return nil, "invalid cloth shape '" .. path .. "': " .. tostring(normErr)
    end

    shapeCache[path] = norm
    return shallowCopyTable(norm), nil
end

local function closestPointOnSegment(px, py, x1, y1, x2, y2)
    local vx = x2 - x1
    local vy = y2 - y1
    local lenSq = vx * vx + vy * vy
    if lenSq <= 1e-6 then
        return x1, y1, 0
    end
    local t = clamp(((px - x1) * vx + (py - y1) * vy) / lenSq, 0, 1)
    return x1 + vx * t, y1 + vy * t, t
end

local function closestPointsBetweenSegments(x1, y1, x2, y2, x3, y3, x4, y4)
    local d1x = x2 - x1
    local d1y = y2 - y1
    local d2x = x4 - x3
    local d2y = y4 - y3
    local rx = x1 - x3
    local ry = y1 - y3
    local a = d1x * d1x + d1y * d1y
    local e = d2x * d2x + d2y * d2y
    local f = d2x * rx + d2y * ry
    local s, t

    if a <= 1e-6 and e <= 1e-6 then
        return x1, y1, 0, x3, y3, 0
    end
    if a <= 1e-6 then
        s = 0
        t = clamp(f / e, 0, 1)
    else
        local c = d1x * rx + d1y * ry
        if e <= 1e-6 then
            t = 0
            s = clamp(-c / a, 0, 1)
        else
            local b = d1x * d2x + d1y * d2y
            local denom = a * e - b * b
            if denom > 1e-6 then
                s = clamp((b * f - c * e) / denom, 0, 1)
            else
                s = 0
            end
            t = (b * s + f) / e
            if t < 0 then
                t = 0
                s = clamp(-c / a, 0, 1)
            elseif t > 1 then
                t = 1
                s = clamp((b - c) / a, 0, 1)
            end
        end
    end

    return x1 + d1x * s, y1 + d1y * s, s, x3 + d2x * t, y3 + d2y * t, t
end

local function sweepSegmentAgainstCircle(x0, y0, x1, y1, cx, cy, R)
    local dx = x1 - x0
    local dy = y1 - y0
    local fx = x0 - cx
    local fy = y0 - cy
    local c = fx * fx + fy * fy - R * R

    if c <= 0 then
        local dist = math.sqrt(fx * fx + fy * fy)
        local nx = (dist > 1e-6) and (fx / dist) or 0
        local ny = (dist > 1e-6) and (fy / dist) or -1
        return true, 0, nx, ny
    end

    local a = dx * dx + dy * dy
    if a <= 1e-9 then
        return false
    end

    local b = fx * dx + fy * dy
    if b >= 0 then
        return false
    end

    local disc = b * b - a * c
    if disc < 0 then
        return false
    end

    local t = (-b - math.sqrt(disc)) / a
    if t < 0 or t > 1 then
        return false
    end

    local hx = x0 + dx * t - cx
    local hy = y0 + dy * t - cy
    local len = math.sqrt(hx * hx + hy * hy)
    local nx = (len > 1e-6) and (hx / len) or 0
    local ny = (len > 1e-6) and (hy / len) or -1
    return true, t, nx, ny
end

local function sweepSegmentAgainstAABB(x0, y0, x1, y1, hw, hh)
    if math.abs(x0) <= hw and math.abs(y0) <= hh then
        local ox = hw - math.abs(x0)
        local oy = hh - math.abs(y0)
        if ox < oy then
            return true, 0, (x0 >= 0) and 1 or -1, 0, 0
        else
            return true, 0, 0, (y0 >= 0) and 1 or -1, 0
        end
    end

    local dx = x1 - x0
    local dy = y1 - y0
    local tMin = 0
    local tMax = 1
    local hitNx, hitNy = 0, -1

    if math.abs(dx) < 1e-9 then
        if x0 < -hw or x0 > hw then
            return false
        end
    else
        local inv = 1 / dx
        local t1 = (-hw - x0) * inv
        local t2 = (hw - x0) * inv
        local nx1 = -1
        if t1 > t2 then
            t1, t2 = t2, t1
            nx1 = 1
        end
        if t1 > tMin then
            tMin = t1
            hitNx, hitNy = nx1, 0
        end
        if t2 < tMax then
            tMax = t2
        end
        if tMin > tMax then
            return false
        end
    end

    if math.abs(dy) < 1e-9 then
        if y0 < -hh or y0 > hh then
            return false
        end
    else
        local inv = 1 / dy
        local t1 = (-hh - y0) * inv
        local t2 = (hh - y0) * inv
        local ny1 = -1
        if t1 > t2 then
            t1, t2 = t2, t1
            ny1 = 1
        end
        if t1 > tMin then
            tMin = t1
            hitNx, hitNy = 0, ny1
        end
        if t2 < tMax then
            tMax = t2
        end
        if tMin > tMax then
            return false
        end
    end

    if tMin < 0 or tMin > 1 then
        return false
    end
    return true, tMin, hitNx, hitNy, tMax
end

local function intersectLocalSegmentSide(lx0, ly0, du, dv, ax, ay, bx, by, nx, ny)
    local dABx = bx - ax
    local dABy = by - ay
    local denom = du * dABy - dv * dABx
    if math.abs(denom) <= 1e-8 then
        return false
    end
    local rx = ax - lx0
    local ry = ay - ly0
    local t = (rx * dABy - ry * dABx) / denom
    local s = (rx * dv - ry * du) / denom
    if t >= 0 and t <= 1 and s >= 0 and s <= 1 and (du * nx + dv * ny) <= 0 then
        return true, t
    end
    return false
end

local function sweepSegmentAgainstCapsule(x0, y0, x1, y1, x1c, y1c, x2c, y2c, R1, R2)
    R1 = R1 or 0
    R2 = R2 or R1
    if R1 <= 1e-4 and R2 <= 1e-4 then
        return false
    end
    local vx = x2c - x1c
    local vy = y2c - y1c
    local segLen = math.sqrt(vx * vx + vy * vy)
    if segLen <= 1e-5 then
        local rMax = math.max(R1, R2)
        return (rMax > 1e-4) and sweepSegmentAgainstCircle(x0, y0, x1, y1, x1c, y1c, rMax) or false
    end

    local ux = vx / segLen
    local uy = vy / segLen
    local pxAxis = -uy
    local pyAxis = ux
    local mx = (x1c + x2c) * 0.5
    local my = (y1c + y2c) * 0.5

    local lx0 = (x0 - mx) * ux + (y0 - my) * uy
    local ly0 = (x0 - mx) * pxAxis + (y0 - my) * pyAxis
    local lx1 = (x1 - mx) * ux + (y1 - my) * uy
    local ly1 = (x1 - mx) * pxAxis + (y1 - my) * pyAxis

    local bestT = 2
    local bestNx, bestNy = 0, -1
    local anyHit = false

    if math.abs(R1 - R2) <= 1e-4 then
        local hRect, tRect, rNx, rNy = sweepSegmentAgainstAABB(lx0, ly0, lx1, ly1, segLen * 0.5, R1)
        if hRect and tRect < bestT then
            bestT = tRect
            bestNx = rNx * ux + rNy * pxAxis
            bestNy = rNx * uy + rNy * pyAxis
            anyHit = true
        end
    else
        local halfLen = segLen * 0.5
        local slopeX = segLen
        local slopeY = R2 - R1
        local nLen = math.sqrt(slopeX * slopeX + slopeY * slopeY)
        local nTopU, nTopV = -slopeY / nLen, slopeX / nLen
        local nBotU, nBotV = -slopeY / nLen, -slopeX / nLen

        if math.abs(lx0) <= halfLen then
            local alpha = (lx0 + halfLen) / segLen
            local rAt0 = R1 + (R2 - R1) * alpha
            if math.abs(ly0) <= rAt0 then
                bestT = 0
                local lnx = (ly0 >= 0) and nTopU or nBotU
                local lny = (ly0 >= 0) and nTopV or nBotV
                bestNx = lnx * ux + lny * pxAxis
                bestNy = lnx * uy + lny * pyAxis
                anyHit = true
            end
        end

        local du, dv = lx1 - lx0, ly1 - ly0
        local hTop, tTop = intersectLocalSegmentSide(lx0, ly0, du, dv, -halfLen, R1, halfLen, R2, nTopU, nTopV)
        if hTop and tTop < bestT then
            bestT = tTop
            bestNx = nTopU * ux + nTopV * pxAxis
            bestNy = nTopU * uy + nTopV * pyAxis
            anyHit = true
        end
        local hBot, tBot = intersectLocalSegmentSide(lx0, ly0, du, dv, -halfLen, -R1, halfLen, -R2, nBotU, nBotV)
        if hBot and tBot < bestT then
            bestT = tBot
            bestNx = nBotU * ux + nBotV * pxAxis
            bestNy = nBotU * uy + nBotV * pyAxis
            anyHit = true
        end
    end

    if R1 > 1e-4 then
        local h1, t1, c1Nx, c1Ny = sweepSegmentAgainstCircle(x0, y0, x1, y1, x1c, y1c, R1)
        if h1 and t1 < bestT then
            bestT = t1
            bestNx, bestNy = c1Nx, c1Ny
            anyHit = true
        end
    end

    if R2 > 1e-4 then
        local h2, t2, c2Nx, c2Ny = sweepSegmentAgainstCircle(x0, y0, x1, y1, x2c, y2c, R2)
        if h2 and t2 < bestT then
            bestT = t2
            bestNx, bestNy = c2Nx, c2Ny
            anyHit = true
        end
    end

    if not anyHit then
        return false
    end
    return true, bestT, bestNx, bestNy
end

local function isPointInPolygon(px, py, edges)
    local inside = false
    for _, e in ipairs(edges) do
        local y1, y2 = e.y1, e.y2
        if (y1 > py) ~= (y2 > py) then
            local xIntersect = (e.x2 - e.x1) * (py - y1) / (y2 - y1) + e.x1
            if px < xIntersect then
                inside = not inside
            end
        end
    end
    return inside
end

local function projectPointOutOfPolygon(px, py, radius, poly)
    local edges = poly and poly.edges
    if (not edges) or #edges < 3 then
        return false, px, py, 0, 0, 0, nil
    end
    if px < (poly.minX - radius) or px > (poly.maxX + radius)
        or py < (poly.minY - radius) or py > (poly.maxY + radius) then
        return false, px, py, 0, 0, 0, nil
    end

    local inside = isPointInPolygon(px, py, edges)
    local bestDistSq = math.huge
    local bestCx, bestCy = px, py
    local bestEdge = nil

    for _, e in ipairs(edges) do
        local cx, cy = closestPointOnSegment(px, py, e.x1, e.y1, e.x2, e.y2)
        local dx = px - cx
        local dy = py - cy
        local dSq = dx * dx + dy * dy
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestCx, bestCy = cx, cy
            bestEdge = e
        end
    end

    if not bestEdge then
        return false, px, py, 0, 0, 0, nil
    end

    if (not inside) and bestDistSq >= radius * radius then
        return false, px, py, 0, 0, 0, nil
    end

    local dist = math.sqrt(bestDistSq)
    local nx, ny
    if inside then
        if dist > 1e-5 then
            nx = (bestCx - px) / dist
            ny = (bestCy - py) / dist
        else
            nx, ny = bestEdge.nx, bestEdge.ny
        end
    else
        if dist > 1e-5 then
            nx = (px - bestCx) / dist
            ny = (py - bestCy) / dist
        else
            nx, ny = bestEdge.nx, bestEdge.ny
        end
    end

    local outX = bestCx + nx * (radius + SURFACE_EPS)
    local outY = bestCy + ny * (radius + SURFACE_EPS)
    local pen = inside and (dist + radius + SURFACE_EPS) or ((radius - dist) + SURFACE_EPS)
    return true, outX, outY, pen, nx, ny, bestEdge
end

local function sweepPointAgainstPolygon(x0, y0, x1, y1, radius, poly)
    local edges = poly and poly.edges
    if (not edges) or #edges < 3 then
        return false
    end

    local segMinX = math.min(x0, x1) - radius
    local segMaxX = math.max(x0, x1) + radius
    local segMinY = math.min(y0, y1) - radius
    local segMaxY = math.max(y0, y1) + radius
    if segMaxX < poly.minX or segMinX > poly.maxX or segMaxY < poly.minY or segMinY > poly.maxY then
        return false
    end

    local hitStart, _, _, _, snx, sny, sEdge = projectPointOutOfPolygon(x0, y0, radius, poly)
    if hitStart then
        return true, 0, snx, sny, sEdge
    end

    local bestT = 2
    local bestNx, bestNy = 0, -1
    local bestEdge = nil
    for _, e in ipairs(edges) do
        local hit, tHit, nx, ny = sweepSegmentAgainstCapsule(x0, y0, x1, y1, e.x1, e.y1, e.x2, e.y2, radius)
        if hit and tHit < bestT then
            bestT = tHit
            bestNx, bestNy = nx, ny
            bestEdge = e
        end
    end

    if not bestEdge then
        return false
    end
    return true, bestT, bestNx, bestNy, bestEdge
end

local function buildColliders(bodyMesh, parts, limbs)
    local cols = {}

    if bodyMesh then
        if bodyMesh.getNodes and (bodyMesh.useCircleColliders ~= false) then
            for _, bNode in ipairs(bodyMesh:getNodes()) do
                cols[#cols + 1] = {
                    kind = "circle",
                    sourceType = "body",
                    id = bNode.id,
                    x = bNode.x,
                    y = bNode.y,
                    r = bNode.radius,
                    vx = bNode.vx or 0,
                    vy = bNode.vy or 0,
                    snagFriction = bNode.snagFriction or 0.3,
                    pinCloth = (bNode.pinCloth == true),
                    ref = bNode
                }
            end
        end
        if bodyMesh.usePolygonNodeColliders == true and bodyMesh.getPolygonCollider then
            local poly = bodyMesh:getPolygonCollider()
            if poly and poly.edges and #poly.edges >= 3 then
                cols[#cols + 1] = {
                    kind = "polygon",
                    sourceType = "body_poly",
                    id = (bodyMesh.id or "body") .. "_poly",
                    poly = poly,
                    vx = bodyMesh.prevEntityVx or 0,
                    vy = bodyMesh.prevEntityVy or 0,
                    ref = bodyMesh
                }
            end
        end
    end

    if parts then
        for _, part in ipairs(parts) do
            if part.visible and part.id ~= "capsula_cavidad" then
                local px, py = part:getWorldPosition()
                local sx = math.max(0.1, part.scaleX or 1)
                local sy = math.max(0.1, part.scaleY or 1)
                if part.shape == "circle" then
                    cols[#cols + 1] = {
                        kind = "circle",
                        sourceType = "part",
                        id = part.id,
                        x = px,
                        y = py,
                        r = part.radius * math.max(sx, sy),
                        vx = 0,
                        vy = 0,
                        ref = part
                    }
                else
                    local rot = part.rotation or 0
                    cols[#cols + 1] = {
                        kind = "box",
                        sourceType = "part",
                        id = part.id,
                        x = px,
                        y = py,
                        hw = part.width * 0.5 * sx,
                        hh = part.height * 0.5 * sy,
                        cosR = math.cos(rot),
                        sinR = math.sin(rot),
                        vx = 0,
                        vy = 0,
                        ref = part
                    }
                end
            end
        end
    end

    if limbs then
        for _, limb in ipairs(limbs) do
            if limb and limb.visible and limb.getCollisionCapsules then
                for segIdx, cap in ipairs(limb:getCollisionCapsules()) do
                    local r1 = (cap.radius1 ~= nil) and cap.radius1 or (cap.radius or 0)
                    local r2 = (cap.radius2 ~= nil) and cap.radius2 or (cap.radius or 0)
                    if math.max(r1, r2) > 1e-4 then
                        cols[#cols + 1] = {
                            kind = "capsule",
                            sourceType = "limb",
                            id = limb.id .. "_pivot_" .. tostring(segIdx),
                            segIdx = segIdx,
                            x1 = cap.x1,
                            y1 = cap.y1,
                            x2 = cap.x2,
                            y2 = cap.y2,
                            r = (r1 + r2) * 0.5,
                            r1 = r1,
                            r2 = r2,
                            vx = cap.vx or 0,
                            vy = cap.vy or 0,
                            ref = limb
                        }
                    end
                end
            end
        end
    end

    return cols
end

local function projectPointOutOfCollider(px, py, radius, col)
    if col.kind == "circle" then
        local minDist = col.r + radius
        local dx = px - col.x
        local dy = py - col.y
        local dSq = dx * dx + dy * dy
        if dSq < minDist * minDist then
            local dist = math.sqrt(dSq)
            local nx = (dist > 1e-5) and (dx / dist) or 0
            local ny = (dist > 1e-5) and (dy / dist) or -1
            local pen = (minDist - dist) + SURFACE_EPS
            return true, px + nx * pen, py + ny * pen, pen, nx, ny
        end
    elseif col.kind == "capsule" then
        local cx, cy, tCap = closestPointOnSegment(px, py, col.x1, col.y1, col.x2, col.y2)
        local r1 = (col.r1 ~= nil) and col.r1 or col.r
        local r2 = (col.r2 ~= nil) and col.r2 or col.r
        local capR = r1 + (r2 - r1) * tCap
        if capR > 1e-4 then
            local minDist = capR + radius
            local dx = px - cx
            local dy = py - cy
            local dSq = dx * dx + dy * dy
            if dSq < minDist * minDist then
                local dist = math.sqrt(dSq)
                local nx = (dist > 1e-5) and (dx / dist) or 0
                local ny = (dist > 1e-5) and (dy / dist) or -1
                local pen = (minDist - dist) + SURFACE_EPS
                return true, px + nx * pen, py + ny * pen, pen, nx, ny
            end
        end
    elseif col.kind == "box" then
        local rx = px - col.x
        local ry = py - col.y
        local lx = rx * col.cosR + ry * col.sinR
        local ly = -rx * col.sinR + ry * col.cosR
        local hw = col.hw + radius
        local hh = col.hh + radius
        if math.abs(lx) < hw and math.abs(ly) < hh then
            local ox = hw - math.abs(lx)
            local oy = hh - math.abs(ly)
            local nlx, nly = lx, ly
            local lnx, lny, pen
            if ox < oy then
                lnx = (lx >= 0) and 1 or -1
                lny = 0
                pen = ox + SURFACE_EPS
                nlx = lnx * (hw + SURFACE_EPS)
            else
                lnx = 0
                lny = (ly >= 0) and 1 or -1
                pen = oy + SURFACE_EPS
                nly = lny * (hh + SURFACE_EPS)
            end
            local wx = col.x + nlx * col.cosR - nly * col.sinR
            local wy = col.y + nlx * col.sinR + nly * col.cosR
            local wnx = lnx * col.cosR - lny * col.sinR
            local wny = lnx * col.sinR + lny * col.cosR
            return true, wx, wy, pen, wnx, wny, nil
        end
    elseif col.kind == "polygon" then
        return projectPointOutOfPolygon(px, py, radius, col.poly)
    end
    return false, px, py, 0, 0, 0, nil
end

local function sweepPointAgainstCollider(x0, y0, x1, y1, radius, col)
    if col.kind == "circle" then
        return sweepSegmentAgainstCircle(x0, y0, x1, y1, col.x, col.y, col.r + radius)
    elseif col.kind == "capsule" then
        local r1 = (col.r1 ~= nil) and col.r1 or col.r
        local r2 = (col.r2 ~= nil) and col.r2 or col.r
        if r1 <= 1e-4 and r2 <= 1e-4 then
            return false
        end
        return sweepSegmentAgainstCapsule(x0, y0, x1, y1, col.x1, col.y1, col.x2, col.y2,
            (r1 > 1e-4) and (r1 + radius) or 0,
            (r2 > 1e-4) and (r2 + radius) or 0)
    elseif col.kind == "box" then
        local rx0, ry0 = x0 - col.x, y0 - col.y
        local rx1, ry1 = x1 - col.x, y1 - col.y
        local lx0 = rx0 * col.cosR + ry0 * col.sinR
        local ly0 = -rx0 * col.sinR + ry0 * col.cosR
        local lx1 = rx1 * col.cosR + ry1 * col.sinR
        local ly1 = -rx1 * col.sinR + ry1 * col.cosR
        local hit, tHit, lnx, lny = sweepSegmentAgainstAABB(lx0, ly0, lx1, ly1, col.hw + radius, col.hh + radius)
        if not hit then
            return false
        end
        local wnx = lnx * col.cosR - lny * col.sinR
        local wny = lnx * col.sinR + lny * col.cosR
        return true, tHit, wnx, wny, nil
    elseif col.kind == "polygon" then
        return sweepPointAgainstPolygon(x0, y0, x1, y1, radius, col.poly)
    end
    return false
end

local function sweepNodeMove(startX, startY, targetX, targetY, radius, colliders)
    if not colliders or #colliders == 0 then
        return targetX, targetY, false, 0, 0, nil, 0, nil
    end

    local curX, curY = startX, startY
    local destX, destY = targetX, targetY
    local anyBlocked = false
    local lastNx, lastNy = 0, 0
    local lastCol = nil
    local lastEdge = nil
    local totalPen = 0
    local maxSlide = math.max(8, radius * 2.4)

    for _ = 1, 3 do
        local bestT = 2
        local bestNx, bestNy = 0, -1
        local bestCol = nil
        local bestEdge = nil

        for _, col in ipairs(colliders) do
            local hit, tHit, nx, ny, hitEdge = sweepPointAgainstCollider(curX, curY, destX, destY, radius, col)
            if hit and tHit < bestT then
                bestT = tHit
                bestNx, bestNy = nx, ny
                bestCol = col
                bestEdge = hitEdge
            end
        end

        if not bestCol then
            curX, curY = destX, destY
            break
        end

        anyBlocked = true
        lastNx, lastNy = bestNx, bestNy
        lastCol = bestCol
        lastEdge = bestEdge or lastEdge

        if bestT <= 0 then
            local pushed, px, py, pen, pnx, pny, pEdge = projectPointOutOfCollider(curX, curY, radius, bestCol)
            if pushed then
                curX, curY = px, py
                bestNx, bestNy = pnx, pny
                lastNx, lastNy = pnx, pny
                lastEdge = pEdge or lastEdge
                totalPen = totalPen + pen
            else
                -- Boundary-graze guard when sweep reports t==0 at exact surface threshold
                curX = curX + bestNx * SURFACE_EPS
                curY = curY + bestNy * SURFACE_EPS
            end
        else
            curX = curX + (destX - curX) * bestT + bestNx * SURFACE_EPS
            curY = curY + (destY - curY) * bestT + bestNy * SURFACE_EPS
        end

        local remX = destX - curX
        local remY = destY - curY
        local vn = remX * bestNx + remY * bestNy
        if vn < 0 then
            remX = remX - vn * bestNx
            remY = remY - vn * bestNy
        end

        local tx, ty = -bestNy, bestNx
        local vt = clamp(remX * tx + remY * ty, -maxSlide, maxSlide)
        destX = curX + tx * vt
        destY = curY + ty * vt

        if (destX - curX) ^ 2 + (destY - curY) ^ 2 < 1e-4 then
            break
        end
    end

    for _ = 1, 2 do
        local moved = false
        for _, col in ipairs(colliders) do
            local pushed, px, py, pen, pnx, pny, pEdge = projectPointOutOfCollider(curX, curY, radius, col)
            if pushed then
                curX, curY = px, py
                anyBlocked = true
                lastNx, lastNy = pnx, pny
                lastCol = col
                lastEdge = pEdge or lastEdge
                totalPen = totalPen + pen
                moved = true
            end
        end
        if not moved then
            break
        end
    end

    return curX, curY, anyBlocked, lastNx, lastNy, lastCol, totalPen, lastEdge
end

local function pushSegmentEndpoints(a, b, t, nx, ny, pen)
    local aLocked = a.pinned or (a.snag ~= nil)
    local bLocked = b.pinned or (b.snag ~= nil)
    if a.blocked and (nx * a.blockNx + ny * a.blockNy) < -0.45 and (not bLocked) and (not b.blocked) then
        aLocked = true
    elseif b.blocked and (nx * b.blockNx + ny * b.blockNy) < -0.45 and (not aLocked) and (not a.blocked) then
        bLocked = true
    end

    local wA = aLocked and 0 or (1 - t)
    local wB = bLocked and 0 or t
    local wSum = wA + wB
    if wSum <= 1e-5 then
        wA = (a.pinned or a.snag) and 0 or (1 - t)
        wB = (b.pinned or b.snag) and 0 or t
        wSum = wA + wB
    end
    if wSum > 1e-5 then
        local sA = (wA / wSum) * pen
        local sB = (wB / wSum) * pen
        a.x = a.x + nx * sA
        a.y = a.y + ny * sA
        b.x = b.x + nx * sB
        b.y = b.y + ny * sB
        return true
    end
    return false
end

local function projectSegmentOutOfCollider(a, b, prevAx, prevAy, prevBx, prevBy, sr, col)
    if col.kind == "circle" then
        local cx, cy, t = closestPointOnSegment(col.x, col.y, a.x, a.y, b.x, b.y)
        local minDist = col.r + sr
        local dx = cx - col.x
        local dy = cy - col.y
        local dSq = dx * dx + dy * dy

        if prevAx then
            local pcx, pcy = closestPointOnSegment(col.x, col.y, prevAx, prevAy, prevBx, prevBy)
            local v0x = pcx - col.x
            local v0y = pcy - col.y
            local v0LenSq = v0x * v0x + v0y * v0y
            if v0LenSq > 1e-6 and (v0x * dx + v0y * dy) < 0 then
                local sweptHit = sweepSegmentAgainstCircle(pcx, pcy, cx, cy, col.x, col.y, minDist)
                if sweptHit or dSq < minDist * minDist then
                    local v0Len = math.sqrt(v0LenSq)
                    local nx, ny = v0x / v0Len, v0y / v0Len
                    local behind = -(dx * nx + dy * ny)
                    local pen = minDist + math.max(0, behind) + SURFACE_EPS
                    if pushSegmentEndpoints(a, b, t, nx, ny, pen) then
                        return true, nx, ny, pen, cx, cy
                    end
                end
            end
        end

        if dSq < minDist * minDist then
            local dist = math.sqrt(dSq)
            local nx = (dist > 1e-5) and (dx / dist) or 0
            local ny = (dist > 1e-5) and (dy / dist) or -1
            local pen = (minDist - dist) + SURFACE_EPS
            if pushSegmentEndpoints(a, b, t, nx, ny, pen) then
                return true, nx, ny, pen, cx, cy
            end
        end
    elseif col.kind == "capsule" then
        local c1x, c1y, tSeg, c2x, c2y, tCap = closestPointsBetweenSegments(a.x, a.y, b.x, b.y, col.x1, col.y1, col.x2, col.y2)
        local r1 = (col.r1 ~= nil) and col.r1 or col.r
        local r2 = (col.r2 ~= nil) and col.r2 or col.r
        local capR = r1 + (r2 - r1) * (tCap or 0.5)
        if capR <= 1e-4 then
            return false
        end
        local minDist = capR + sr
        local dx = c1x - c2x
        local dy = c1y - c2y
        local dSq = dx * dx + dy * dy

        if prevAx then
            local pc1x, pc1y, _, pc2x, pc2y = closestPointsBetweenSegments(prevAx, prevAy, prevBx, prevBy, col.x1, col.y1, col.x2, col.y2)
            local v0x = pc1x - pc2x
            local v0y = pc1y - pc2y
            local v0LenSq = v0x * v0x + v0y * v0y
            if v0LenSq > 1e-6 and (v0x * dx + v0y * dy) < 0 then
                local sweptHit = sweepSegmentAgainstCapsule(pc1x, pc1y, c1x, c1y, col.x1, col.y1, col.x2, col.y2,
                    (r1 > 1e-4) and (r1 + sr) or 0,
                    (r2 > 1e-4) and (r2 + sr) or 0)
                if sweptHit or dSq < minDist * minDist then
                    local v0Len = math.sqrt(v0LenSq)
                    local nx, ny = v0x / v0Len, v0y / v0Len
                    local behind = -(dx * nx + dy * ny)
                    local pen = minDist + math.max(0, behind) + SURFACE_EPS
                    if pushSegmentEndpoints(a, b, tSeg, nx, ny, pen) then
                        return true, nx, ny, pen, c1x, c1y
                    end
                end
            end
        end

        if dSq < minDist * minDist then
            local dist = math.sqrt(dSq)
            local nx = (dist > 1e-5) and (dx / dist) or 0
            local ny = (dist > 1e-5) and (dy / dist) or -1
            local pen = (minDist - dist) + SURFACE_EPS
            if pushSegmentEndpoints(a, b, tSeg, nx, ny, pen) then
                return true, nx, ny, pen, c1x, c1y
            end
        end
    elseif col.kind == "box" then
        local rax, ray = a.x - col.x, a.y - col.y
        local rbx, rby = b.x - col.x, b.y - col.y
        local ax = rax * col.cosR + ray * col.sinR
        local ay = -rax * col.sinR + ray * col.cosR
        local bx = rbx * col.cosR + rby * col.sinR
        local by = -rbx * col.sinR + rby * col.cosR
        local hw = col.hw + sr
        local hh = col.hh + sr

        local hit, tEnter, _, _, tExit = sweepSegmentAgainstAABB(ax, ay, bx, by, hw, hh)
        if hit then
            local tMid = clamp((tEnter + (tExit or tEnter)) * 0.5, 0, 1)
            local lx = ax + (bx - ax) * tMid
            local ly = ay + (by - ay) * tMid
            local ox = hw - math.abs(lx)
            local oy = hh - math.abs(ly)
            local lnx, lny, pen
            if ox < oy then
                lnx = (lx >= 0) and 1 or -1
                lny = 0
                pen = ox + SURFACE_EPS
            else
                lnx = 0
                lny = (ly >= 0) and 1 or -1
                pen = oy + SURFACE_EPS
            end
            local wnx = lnx * col.cosR - lny * col.sinR
            local wny = lnx * col.sinR + lny * col.cosR
            if pushSegmentEndpoints(a, b, tMid, wnx, wny, pen) then
                return true, wnx, wny, pen, (a.x + b.x) * 0.5, (a.y + b.y) * 0.5, nil
            end
        end
    elseif col.kind == "polygon" then
        local poly = col.poly
        local edges = poly and poly.edges
        if (not edges) or #edges < 3 then
            return false, 0, 0, 0, 0, 0, nil
        end

        local sMinX = math.min(a.x, b.x) - sr
        local sMaxX = math.max(a.x, b.x) + sr
        local sMinY = math.min(a.y, b.y) - sr
        local sMaxY = math.max(a.y, b.y) + sr
        if sMaxX < poly.minX or sMinX > poly.maxX or sMaxY < poly.minY or sMinY > poly.maxY then
            return false, 0, 0, 0, 0, 0, nil
        end

        local bestPen = 0
        local bestNx, bestNy, bestT = 0, -1, 0.5
        local bestHitX, bestHitY = (a.x + b.x) * 0.5, (a.y + b.y) * 0.5
        local bestEdge = nil

        -- Check if segment midpoint lies strictly inside the closed trunk polygon
        local mx = (a.x + b.x) * 0.5
        local my = (a.y + b.y) * 0.5
        if isPointInPolygon(mx, my, edges) then
            local pushedM, omx, omy, penM, nmx, nmy, edgeM = projectPointOutOfPolygon(mx, my, sr, poly)
            if pushedM and penM > bestPen then
                bestPen = penM
                bestNx, bestNy, bestT = nmx, nmy, 0.5
                bestHitX, bestHitY = omx, omy
                bestEdge = edgeM
            end
        end

        for _, e in ipairs(edges) do
            local c1x, c1y, tSeg, c2x, c2y = closestPointsBetweenSegments(a.x, a.y, b.x, b.y, e.x1, e.y1, e.x2, e.y2)
            local dx = c1x - c2x
            local dy = c1y - c2y
            local dSq = dx * dx + dy * dy
            local pushedThis = false

            if prevAx then
                local pc1x, pc1y, _, pc2x, pc2y = closestPointsBetweenSegments(prevAx, prevAy, prevBx, prevBy, e.x1, e.y1, e.x2, e.y2)
                local v0x = pc1x - pc2x
                local v0y = pc1y - pc2y
                local v0LenSq = v0x * v0x + v0y * v0y
                if v0LenSq > 1e-6 and (v0x * dx + v0y * dy) < 0 then
                    local sweptHit = sweepSegmentAgainstCapsule(pc1x, pc1y, c1x, c1y, e.x1, e.y1, e.x2, e.y2, sr)
                    if sweptHit or dSq < sr * sr then
                        local v0Len = math.sqrt(v0LenSq)
                        local nx, ny = v0x / v0Len, v0y / v0Len
                        local behind = -(dx * nx + dy * ny)
                        local pen = sr + math.max(0, behind) + SURFACE_EPS
                        if pen > bestPen then
                            bestPen = pen
                            bestNx, bestNy, bestT = nx, ny, tSeg
                            bestHitX, bestHitY = c1x, c1y
                            bestEdge = e
                        end
                        pushedThis = true
                    end
                end
            end

            if (not pushedThis) and dSq < sr * sr then
                local dist = math.sqrt(dSq)
                local nx = (dist > 1e-5) and (dx / dist) or e.nx
                local ny = (dist > 1e-5) and (dy / dist) or e.ny
                local pen = (sr - dist) + SURFACE_EPS
                if pen > bestPen then
                    bestPen = pen
                    bestNx, bestNy, bestT = nx, ny, tSeg
                    bestHitX, bestHitY = c1x, c1y
                    bestEdge = e
                end
            end
        end

        if bestEdge and bestPen > 0 then
            if pushSegmentEndpoints(a, b, bestT, bestNx, bestNy, bestPen) then
                return true, bestNx, bestNy, bestPen, bestHitX, bestHitY, bestEdge
            end
        end
    end

    return false, 0, 0, 0, 0, 0, nil
end

function Cloth.new(opts)
    local rawOpts = opts or {}
    local shapeSpec = rawOpts.shapeDef or rawOpts.shape
    local shapeDef = nil
    local shapeErr = nil
    local shapeFallbackUsed = false

    if shapeSpec ~= nil then
        shapeDef, shapeErr = Cloth.loadShape(shapeSpec)
        if not shapeDef then
            shapeFallbackUsed = true
            print(string.format("[Cloth] Aviso: fallback rectangular para '%s' (%s)", tostring(shapeSpec), tostring(shapeErr)))
        end
    elseif rawOpts.layout ~= nil then
        shapeDef, shapeErr = normalizeShapeDefinition({ layout = rawOpts.layout }, "inline_layout")
        if not shapeDef then
            shapeFallbackUsed = true
            print(string.format("[Cloth] Aviso: fallback rectangular para layout inline (%s)", tostring(shapeErr)))
        end
    end

    local merged = {}
    if shapeDef then
        for k, v in pairs(shapeDef) do
            if k ~= "_parsedLayout" and k ~= "_source" then
                merged[k] = v
            end
        end
    end
    for k, v in pairs(rawOpts) do
        merged[k] = v
    end

    local parsedLayout = shapeDef and shapeDef._parsedLayout or nil
    local cols = math.max(2, (parsedLayout and parsedLayout.cols) or merged.cols or 7)
    local rows = math.max(2, (parsedLayout and parsedLayout.rows) or merged.rows or 6)
    local width = math.max(24, merged.width or 170)
    local height = math.max(24, merged.height or 120)
    local startX = merged.x or 640
    local startY = merged.y or 300

    local resolvedAnchors = nil
    if rawOpts.drapeAnchors == false then
        resolvedAnchors = nil
    elseif rawOpts.drapeAnchors ~= nil then
        resolvedAnchors = rawOpts.drapeAnchors
    elseif shapeDef and shapeDef.drapeAnchors ~= nil then
        resolvedAnchors = shapeDef.drapeAnchors
    elseif parsedLayout and #parsedLayout.layoutAnchors > 0 then
        resolvedAnchors = {}
        for _, a in ipairs(parsedLayout.layoutAnchors) do
            resolvedAnchors[#resolvedAnchors + 1] = {
                col = a.col,
                row = a.row,
                bodyNodeId = nil,
                offsetX = 0,
                offsetY = 0,
                effortMultiplier = 1.0,
                nx = 0,
                ny = -1
            }
        end
    end

    local breakable = (merged.breakable == true) or (merged.allowTear == true)
    local stopThr = math.max(0, (merged.stopThreshold ~= nil) and merged.stopThreshold
        or ((merged.minVelocity ~= nil) and merged.minVelocity or 8.0))

    local self = setmetatable({
        id = merged.id or ("cloth_" .. tostring(math.random(1000, 9999))),
        label = rawOpts.label or merged.label or merged.name or merged.id or "Prenda",
        shapeName = (shapeDef and (shapeDef.name or tostring(shapeSpec))) or nil,
        shapeSource = shapeDef and shapeDef._source or nil,
        shapeCellMap = parsedLayout and parsedLayout.cellMap or nil,
        shapeFallbackUsed = shapeFallbackUsed,
        shapeLoadError = shapeErr,
        rowWidths = merged.rowWidths or nil,
        nodeOffsets = merged.nodeOffsets or nil,
        customLinks = merged.customLinks or nil,
        disabledLinks = merged.disabledLinks or nil,
        linkFilter = merged.linkFilter or nil,
        zIndex = merged.zIndex or 13,
        visible = (merged.visible ~= false),

        cols = cols,
        rows = rows,
        width = width,
        height = height,
        spawnX = startX,
        spawnY = startY,

        damping = clamp(merged.damping or 0.95, 0.80, 0.999),
        airDrag = math.max(0, (merged.airDrag ~= nil) and merged.airDrag or 2.2),
        surfaceFriction = math.max(0, (merged.surfaceFriction ~= nil) and merged.surfaceFriction or 8.5),
        angularDrag = (merged.angularDrag ~= nil) and math.max(0, merged.angularDrag) or nil,
        angularSurfaceFriction = (merged.angularSurfaceFriction ~= nil) and math.max(0, merged.angularSurfaceFriction) or nil,
        angularStopThreshold = (merged.angularStopThreshold ~= nil) and math.max(0, merged.angularStopThreshold) or nil,
        stopThreshold = stopThr,
        minVelocity = stopThr,
        _lastStopThreshold = stopThr,
        _lastMinVelocity = stopThr,
        stiffness = clamp(merged.stiffness or 0.88, 0.10, 1.0),
        elasticity = clamp(merged.elasticity or 0.35, 0.0, 1.0),
        iterations = math.max(1, merged.iterations or 6),
        nodeRadius = math.max(2, merged.nodeRadius or 5),
        segmentRadius = math.max(1, merged.segmentRadius or merged.nodeRadius or 4),
        enableShear = (merged.enableShear ~= false),

        defaultNodeCollision = (merged.defaultNodeCollision ~= false),
        nodeCollisionMap = rawOpts.nodeCollisionMap or merged.nodeCollisionMap or nil,
        defaultNodeSnaggable = (merged.defaultNodeSnaggable ~= false),
        nodeSnagMap = rawOpts.nodeSnagMap or merged.nodeSnagMap or nil,
        defaultSegmentCollision = (merged.defaultSegmentCollision == true),
        segmentCollisionMap = rawOpts.segmentCollisionMap or merged.segmentCollisionMap or nil,

        breakable = breakable,
        allowTear = breakable,
        tearThreshold = math.max(1.25, merged.tearThreshold or 1.85),
        maxStretchRatio = math.max(1.20, merged.maxStretchFactor or merged.maxStretchRatio or 1.75),
        maxStretchFactor = math.max(1.20, merged.maxStretchFactor or merged.maxStretchRatio or 1.75),
        resistance = math.max(0, (merged.resistance ~= nil) and merged.resistance or 100),
        resistanceWearRate = math.max(0.01, (merged.resistanceWearRate ~= nil) and merged.resistanceWearRate or 55.0),
        resistanceExcessScale = math.max(0, (merged.resistanceExcessScale ~= nil) and merged.resistanceExcessScale or 2.2),
        resistanceRecoveryRate = math.max(0, (merged.resistanceRecoveryRate ~= nil) and merged.resistanceRecoveryRate or 0.0),

        snagEnabled = (merged.snagEnabled ~= false),
        snagFrictionThreshold = clamp(merged.snagFrictionThreshold or 0.55, 0.05, 1.0),
        snagReleaseEffort = math.max(0.25, merged.snagReleaseEffort or 1.25),
        snagSnapForce = math.max(30, merged.snagSnapForce or 125),
        snagSlipDistance = math.max(8, merged.snagSlipDistance or 26),
        snagCooldown = merged.snagCooldown or 0.45,
        drapeAnchors = resolvedAnchors,
        needsDrapeSync = (resolvedAnchors ~= nil and #resolvedAnchors > 0),

        grabRadius = merged.grabRadius or 40,
        grabMinFingers = math.max(0, merged.grabMinExtendedFingers or merged.grabMinFingers or 1),
        grabMinExtendedFingers = math.max(0, merged.grabMinExtendedFingers or merged.grabMinFingers or 1),
        grabMinContractedFingers = math.max(0, merged.grabMinContractedFingers or merged.grabMinClosedFingers or 1),
        grabRequireContracted = (merged.grabRequireContracted == true),
        grabStrength = clamp(merged.grabStrength or 0.78, 0.1, 1.0),
        reactionForce = merged.reactionForce or 0.42,

        stretchThreshold = merged.stretchThreshold or 1.14,
        slideSpeedThreshold = merged.slideSpeedThreshold or 45,

        spriteKey = merged.spriteKey or nil,
        spriteOpts = merged.spriteOpts or nil,
        useTexture = (merged.useTexture ~= false),
        color = merged.color or { 0.24, 0.44, 0.68, 0.92 },
        borderColor = merged.borderColor or { 0.56, 0.84, 1.0, 0.95 },
        accentColor = merged.accentColor or { 0.45, 0.92, 0.84, 0.92 },

        wetDarkenFactor = clamp((merged.wetDarkenFactor ~= nil) and merged.wetDarkenFactor or 0.48, 0.0, 0.85),
        wetnessGain = math.max(0, (merged.wetnessGain ~= nil) and merged.wetnessGain or 0.55),
        dryRate = math.max(0, (merged.dryRate ~= nil) and merged.dryRate or 0.0),
        wetSpread = math.max(0.5, (merged.wetSpread ~= nil) and merged.wetSpread or 1.35),
        wetShaderEnabled = (merged.wetShaderEnabled ~= false),
        wetSaturationBoost = clamp((merged.wetSaturationBoost ~= nil) and merged.wetSaturationBoost or 0.18, 0.0, 0.6),

        callbacks = {
            onStretch = merged.onStretch,
            onSlide = merged.onSlide,
            onSnag = merged.onSnag,
            onUnsnag = merged.onUnsnag,
            onWear = merged.onWear,
            onTear = merged.onTear,
            onClearBody = merged.onClearBody
        },

        gridNodes = {},
        nodes = {},
        links = {},
        quadLinks = {},
        triLinks = {},
        snagCooldowns = {},
        grabbedNode = nil,
        grabCluster = {},
        mesh = nil,
        maxStrain = 1.0,
        brokenCount = 0,
        tearCount = 0,
        snagCount = 0,
        contactCount = 0,
        hasTouchedBody = false,
        clearedBody = false,
        elapsedTime = 0,
        lastStretchTime = -10,
        lastSlideTime = -10,
        lastWearTime = -10,
        globalSnagCooldown = 0,
        drapeSettleTime = 0,
        lastSnagInfo = nil,
        maxNodeSpeed = 0,
        angularVelocity = 0,
        atRest = true,
        hasMovingSnag = false
    }, Cloth)

    self:buildGrid()
    return self
end

function Cloth:setCallback(name, fn)
    if self.callbacks[name] ~= nil or type(fn) == "function" then
        self.callbacks[name] = fn
    end
    return self
end

function Cloth:nodeIndex(col, row)
    return (row - 1) * self.cols + col
end

function Cloth:getNode(col, row)
    if col < 1 or col > self.cols or row < 1 or row > self.rows then
        return nil
    end
    return self.gridNodes[self:nodeIndex(col, row)]
end

function Cloth:isCellActive(col, row)
    return self:getNode(col, row) ~= nil
end

function Cloth:getShapeInfo()
    return {
        shapeName = self.shapeName,
        shapeSource = self.shapeSource,
        fallbackUsed = self.shapeFallbackUsed,
        loadError = self.shapeLoadError,
        cols = self.cols,
        rows = self.rows,
        activeNodes = #self.nodes,
        totalCells = self.cols * self.rows,
        quadCount = #self.quadLinks,
        triCount = #self.triLinks
    }
end

function Cloth:resolveNodeCollision(col, row, idx, cell)
    local map = self.nodeCollisionMap
    if type(map) == "function" then
        local res = map(col, row, idx, self.cols, self.rows, cell)
        if res ~= nil then
            return res == true
        end
    elseif type(map) == "table" then
        if map[idx] ~= nil then
            return map[idx] == true
        end
        local key = tostring(col) .. "," .. tostring(row)
        if map[key] ~= nil then
            return map[key] == true
        end
        if type(map[row]) == "table" and map[row][col] ~= nil then
            return map[row][col] == true
        end
        if type(map.rows) == "table" and map.rows[row] ~= nil then
            return map.rows[row] == true
        end
        if type(map.cols) == "table" and map.cols[col] ~= nil then
            return map.cols[col] == true
        end
    end
    if cell and cell.collidable ~= nil then
        return cell.collidable == true
    end
    return self.defaultNodeCollision == true
end

function Cloth:resolveNodeSnaggable(col, row, idx, cell)
    local map = self.nodeSnagMap
    if type(map) == "function" then
        local res = map(col, row, idx, self.cols, self.rows, cell)
        if res ~= nil then
            return res == true
        end
    elseif type(map) == "table" then
        if map[idx] ~= nil then
            return map[idx] == true
        end
        local key = tostring(col) .. "," .. tostring(row)
        if map[key] ~= nil then
            return map[key] == true
        end
        if type(map[row]) == "table" and map[row][col] ~= nil then
            return map[row][col] == true
        end
        if type(map.rows) == "table" and map.rows[row] ~= nil then
            return map.rows[row] == true
        end
        if type(map.cols) == "table" and map.cols[col] ~= nil then
            return map.cols[col] == true
        end
    end
    if cell and cell.snaggable ~= nil then
        return cell.snaggable == true
    end
    return self.defaultNodeSnaggable == true
end

function Cloth:resolveSegmentCollision(a, b, kind, orientation, linkIdx, isBorder)
    local map = self.segmentCollisionMap
    if type(map) == "function" then
        local res = map(a, b, kind, orientation, linkIdx, self.cols, self.rows, isBorder)
        if res ~= nil then
            return res == true
        end
    elseif type(map) == "table" then
        if map[linkIdx] ~= nil then
            return map[linkIdx] == true
        end
        local key1 = string.format("%d,%d-%d,%d", a.col, a.row, b.col, b.row)
        local key2 = string.format("%d,%d-%d,%d", b.col, b.row, a.col, a.row)
        if map[key1] ~= nil then return map[key1] == true end
        if map[key2] ~= nil then return map[key2] == true end
        if map.borderOnly ~= nil then
            return (isBorder == true) and (map.borderOnly == true)
        end
        if map.border ~= nil and isBorder == true then
            return map.border == true
        end
        if type(map.kind) == "table" and map.kind[kind] ~= nil then
            return map.kind[kind] == true
        end
        if type(map.orientation) == "table" and map.orientation[orientation] ~= nil then
            return map.orientation[orientation] == true
        end
        if type(map.rows) == "table" and a.row == b.row and map.rows[a.row] ~= nil then
            return map.rows[a.row] == true
        end
        if type(map.cols) == "table" and a.col == b.col and map.cols[a.col] ~= nil then
            return map.cols[a.col] == true
        end
    end
    return self.defaultSegmentCollision == true
end

function Cloth:setNodeCollision(col, row, enabled)
    if enabled == nil then
        local node = self.gridNodes[col] or self.nodes[col]
        if node then
            node.collidable = (row == true)
        end
        return self
    end
    local node = self:getNode(col, row)
    if node then
        node.collidable = (enabled == true)
    end
    return self
end

function Cloth:isNodeCollidable(col, row)
    local node = (row == nil) and (self.gridNodes[col] or self.nodes[col]) or self:getNode(col, row)
    return node ~= nil and node.collidable == true
end

function Cloth:setNodeSnaggable(col, row, enabled)
    if enabled == nil then
        local node = self.gridNodes[col] or self.nodes[col]
        if node then
            node.snaggable = (row == true)
        end
        return self
    end
    local node = self:getNode(col, row)
    if node then
        node.snaggable = (enabled == true)
    end
    return self
end

function Cloth:isNodeSnaggable(col, row)
    local node = (row == nil) and (self.gridNodes[col] or self.nodes[col]) or self:getNode(col, row)
    return node ~= nil and node.snaggable ~= false
end

function Cloth:setNodePinned(col, row, pinned)
    if pinned == nil then
        local node = self.gridNodes[col] or self.nodes[col]
        if node then
            node.pinned = (row == true)
        end
        return self
    end
    local node = self:getNode(col, row)
    if node then
        node.pinned = (pinned == true)
    end
    return self
end

function Cloth:isNodePinned(col, row)
    local node = (row == nil) and (self.gridNodes[col] or self.nodes[col]) or self:getNode(col, row)
    return node ~= nil and node.pinned == true
end

function Cloth:setSegmentCollision(linkIdx, enabled)
    local link = self.links[linkIdx]
    if link then
        link.collidable = (enabled == true)
    end
    return self
end

function Cloth:isSegmentCollidable(linkIdx)
    local link = self.links[linkIdx]
    return link ~= nil and link.collidable == true
end

function Cloth:getNodeCollisionCount()
    local total, active = #self.nodes, 0
    for _, n in ipairs(self.nodes) do
        if n.collidable then
            active = active + 1
        end
    end
    return active, total
end

function Cloth:getSegmentCollisionCount()
    local total, active = #self.links, 0
    for _, l in ipairs(self.links) do
        if l.collidable then
            active = active + 1
        end
    end
    return active, total
end

function Cloth:isLinkDisabled(a, b, kind, orientation)
    if type(self.linkFilter) == "function" then
        if self.linkFilter(a, b, kind, orientation, self.cols, self.rows) == false then
            return true
        end
    end
    local dl = self.disabledLinks
    if type(dl) == "table" then
        local k1 = string.format("%d,%d-%d,%d", a.col, a.row, b.col, b.row)
        local k2 = string.format("%d,%d-%d,%d", b.col, b.row, a.col, a.row)
        if dl[k1] or dl[k2] then
            return true
        end
    end
    return false
end

function Cloth:buildGrid()
    self.gridNodes = {}
    self.nodes = {}
    self.links = {}
    self.quadLinks = {}
    self.triLinks = {}
    self.snagCooldowns = {}
    self.grabbedNode = nil
    self.grabCluster = {}
    self.brokenCount = 0
    self.tearCount = 0
    self.snagCount = 0
    self.contactCount = 0
    self.maxStrain = 1.0
    self.hasTouchedBody = (self.drapeAnchors ~= nil and #self.drapeAnchors > 0)
    self.clearedBody = false
    self.globalSnagCooldown = 0
    self.needsDrapeSync = (self.drapeAnchors ~= nil and #self.drapeAnchors > 0)

    local uDenom = math.max(1, self.cols - 1)
    local vDenom = math.max(1, self.rows - 1)

    for r = 1, self.rows do
        local rowFactor = (type(self.rowWidths) == "table" and tonumber(self.rowWidths[r])) or 1.0
        local rowW = self.width * rowFactor
        local v = (r - 1) / vDenom
        for c = 1, self.cols do
            local idx = self:nodeIndex(c, r)
            local cell = (self.shapeCellMap and self.shapeCellMap[r]) and self.shapeCellMap[r][c] or nil
            if (not self.shapeCellMap) or (cell and cell.active) then
                local u = (c - 1) / uDenom
                local x = self.spawnX + (u - 0.5) * rowW
                local y = self.spawnY + (v - 0.5) * self.height

                if type(self.nodeOffsets) == "function" then
                    local ox, oy = self.nodeOffsets(c, r, u, v, x, y, self.width, self.height)
                    x = x + (ox or 0)
                    y = y + (oy or 0)
                elseif type(self.nodeOffsets) == "table" then
                    local key = tostring(c) .. "," .. tostring(r)
                    local off = self.nodeOffsets[idx]
                        or self.nodeOffsets[key]
                        or (type(self.nodeOffsets[r]) == "table" and self.nodeOffsets[r][c] or nil)
                    if type(off) == "table" then
                        x = x + (off.dx or off.x or off[1] or 0)
                        y = y + (off.dy or off.y or off[2] or 0)
                    end
                end

                local node = {
                    id = #self.nodes + 1,
                    gridIndex = idx,
                    col = c,
                    row = r,
                    symbol = cell and cell.symbol or "#",
                    x = x,
                    y = y,
                    oldX = x,
                    oldY = y,
                    safeX = x,
                    safeY = y,
                    iterX = x,
                    iterY = y,
                    baseLocalX = x - self.spawnX,
                    baseLocalY = y - self.spawnY,
                    vx = 0,
                    vy = 0,
                    wetness = 0,
                    resistance = self.resistance,
                    maxResistance = self.resistance,
                    _strainedThisFrame = false,
                    _peakExcessStrain = 0,
                    inContact = false,
                    isStopped = true,
                    _frameStartX = x,
                    _frameStartY = y,
                    _externalPush = false,
                    _contactThisFrame = false,
                    _activeCollisionPush = false,
                    _wasInContactBeforeStep = false,
                    blocked = false,
                    blockNx = 0,
                    blockNy = 0,
                    u = u,
                    v = v,
                    invMass = 1.0,
                    pinned = (cell and cell.pinned == true) or false,
                    collidable = self:resolveNodeCollision(c, r, idx, cell),
                    snaggable = self:resolveNodeSnaggable(c, r, idx, cell),
                    snagChanceMultiplier = (cell and cell.snagChanceMultiplier) or 1.0,
                    isBorder = false,
                    snag = nil,
                    neighbors = {}
                }
                self.gridNodes[idx] = node
                self.nodes[#self.nodes + 1] = node
            else
                self.gridNodes[idx] = nil
            end
        end
    end

    local pairLinks = {}
    local function pairKey(a, b)
        if a.id <= b.id then
            return tostring(a.id) .. ":" .. tostring(b.id)
        else
            return tostring(b.id) .. ":" .. tostring(a.id)
        end
    end

    local function addLink(a, b, kind, orientation, forceCollidable, restLengthScale)
        if not a or not b or a == b then
            return nil
        end
        local pk = pairKey(a, b)
        if pairLinks[pk] then
            return pairLinks[pk]
        end
        local d = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        local linkIdx = #self.links + 1
        local link = {
            id = linkIdx,
            a = a,
            b = b,
            restLength = math.max(1, d * (restLengthScale or 1.0)),
            kind = kind,
            orientation = orientation,
            collidable = (forceCollidable ~= nil) and (forceCollidable == true)
                or self:resolveSegmentCollision(a, b, kind, orientation, linkIdx, false),
            _explicitCollidable = (forceCollidable ~= nil),
            _faceCount = 0,
            isBorder = false,
            lastContact = false,
            broken = false,
            strain = 1.0
        }
        self.links[linkIdx] = link
        pairLinks[pk] = link
        if kind == "struct" or kind == "border" then
            a.neighbors[#a.neighbors + 1] = b
            b.neighbors[#b.neighbors + 1] = a
        end
        return link
    end

    local function ensureBorderDiagLink(a, b)
        if not a or not b then
            return nil
        end
        local existing = pairLinks[pairKey(a, b)]
        if existing then
            if existing.kind == "shear" then
                existing.kind = "border"
                a.neighbors[#a.neighbors + 1] = b
                b.neighbors[#b.neighbors + 1] = a
            end
            return existing
        end
        if self:isLinkDisabled(a, b, "border", "d") then
            return nil
        end
        return addLink(a, b, "border", "d")
    end

    local hLinks = {}
    local vLinks = {}

    for r = 1, self.rows do
        for c = 1, self.cols do
            local n = self:getNode(c, r)
            if n then
                if c < self.cols then
                    local rightN = self:getNode(c + 1, r)
                    if rightN and (not self:isLinkDisabled(n, rightN, "struct", "h")) then
                        hLinks[self:nodeIndex(c, r)] = addLink(n, rightN, "struct", "h")
                    end
                end
                if r < self.rows then
                    local downN = self:getNode(c, r + 1)
                    if downN and (not self:isLinkDisabled(n, downN, "struct", "v")) then
                        vLinks[self:nodeIndex(c, r)] = addLink(n, downN, "struct", "v")
                    end
                end
                if self.enableShear then
                    if c < self.cols and r < self.rows then
                        local brN = self:getNode(c + 1, r + 1)
                        if brN and (not self:isLinkDisabled(n, brN, "shear", "d")) then
                            addLink(n, brN, "shear", "d")
                        end
                    end
                    if c > 1 and r < self.rows then
                        local blN = self:getNode(c - 1, r + 1)
                        if blN and (not self:isLinkDisabled(n, blN, "shear", "d")) then
                            addLink(n, blN, "shear", "d")
                        end
                    end
                end
            end
        end
    end

    for r = 1, self.rows - 1 do
        for c = 1, self.cols - 1 do
            local tl = self:getNode(c, r)
            local tr = self:getNode(c + 1, r)
            local bl = self:getNode(c, r + 1)
            local br = self:getNode(c + 1, r + 1)

            local topL = hLinks[self:nodeIndex(c, r)]
            local botL = hLinks[self:nodeIndex(c, r + 1)]
            local leftL = vLinks[self:nodeIndex(c, r)]
            local rightL = vLinks[self:nodeIndex(c + 1, r)]

            if tl and tr and bl and br and topL and botL and leftL and rightL then
                self.quadLinks[#self.quadLinks + 1] = {
                    tl = tl,
                    tr = tr,
                    bl = bl,
                    br = br,
                    topLink = topL,
                    botLink = botL,
                    leftLink = leftL,
                    rightLink = rightL
                }
                topL._faceCount = topL._faceCount + 1
                botL._faceCount = botL._faceCount + 1
                leftL._faceCount = leftL._faceCount + 1
                rightL._faceCount = rightL._faceCount + 1
            else
                local a, b, pC, e1, e2, e3
                if (not tl) and tr and bl and br then
                    a, b, pC = tr, br, bl
                    e1, e2, e3 = rightL, botL, ensureBorderDiagLink(bl, tr)
                elseif tl and (not tr) and bl and br then
                    a, b, pC = tl, br, bl
                    e1, e2, e3 = ensureBorderDiagLink(tl, br), botL, leftL
                elseif tl and tr and (not bl) and br then
                    a, b, pC = tl, tr, br
                    e1, e2, e3 = topL, rightL, ensureBorderDiagLink(br, tl)
                elseif tl and tr and bl and (not br) then
                    a, b, pC = tl, tr, bl
                    e1, e2, e3 = topL, ensureBorderDiagLink(tr, bl), leftL
                end

                if a and b and pC and e1 and e2 and e3 then
                    self.triLinks[#self.triLinks + 1] = {
                        a = a,
                        b = b,
                        c = pC,
                        e1 = e1,
                        e2 = e2,
                        e3 = e3
                    }
                    e1._faceCount = e1._faceCount + 1
                    e2._faceCount = e2._faceCount + 1
                    e3._faceCount = e3._faceCount + 1
                end
            end
        end
    end

    if type(self.customLinks) == "table" then
        for _, cl in ipairs(self.customLinks) do
            if type(cl) == "table" then
                local a = self:getNode(cl.col1 or (cl.a and cl.a[1]), cl.row1 or (cl.a and cl.a[2]))
                local b = self:getNode(cl.col2 or (cl.b and cl.b[1]), cl.row2 or (cl.b and cl.b[2]))
                if a and b then
                    addLink(a, b, cl.kind or "struct", cl.orientation or "custom", cl.collidable, cl.restLengthScale)
                end
            end
        end
    end

    for _, link in ipairs(self.links) do
        local isBorder = (link.kind == "struct" or link.kind == "border") and (link._faceCount <= 1)
        link.isBorder = isBorder
        if not link._explicitCollidable then
            link.collidable = self:resolveSegmentCollision(link.a, link.b, link.kind, link.orientation, link.id, isBorder)
        end
        if isBorder then
            link.a.isBorder = true
            link.b.isBorder = true
        end
    end
end

function Cloth:applyDrapeAnchors(bodyMesh)
    self.needsDrapeSync = false
    if not self.drapeAnchors or #self.drapeAnchors == 0 then
        return
    end

    local resolved = {}
    for _, anc in ipairs(self.drapeAnchors) do
        local node = self:getNode(anc.col, anc.row)
        if node then
            local ax, ay = node.x, node.y
            local cid = anc.bodyNodeId or ("world_anchor_" .. tostring(anc.col) .. "_" .. tostring(anc.row))
            if bodyMesh and anc.bodyNodeId and bodyMesh.getNodeWorldPosition then
                ax, ay = bodyMesh:getNodeWorldPosition(anc.bodyNodeId)
            end
            ax = ax + (anc.offsetX or 0)
            ay = ay + (anc.offsetY or 0)
            resolved[#resolved + 1] = {
                anc = anc,
                node = node,
                cid = cid,
                ctype = (anc.bodyNodeId and "body") or "world",
                ax = ax,
                ay = ay
            }
        end
    end

    if #resolved >= 2 then
        table.sort(resolved, function(p, q)
            return p.anc.col < q.anc.col
        end)
        local leftA = resolved[1]
        local rightA = resolved[#resolved]
        local spanX = rightA.ax - leftA.ax
        local spanY = rightA.ay - leftA.ay
        local actualSpan = math.sqrt(spanX * spanX + spanY * spanY)
        local origSpanX = rightA.node.baseLocalX - leftA.node.baseLocalX
        if actualSpan > 12 and math.abs(origSpanX) > 12 then
            for _, n in ipairs(self.nodes) do
                local t = (n.baseLocalX - leftA.node.baseLocalX) / origSpanX
                local dyLocal = n.baseLocalY - leftA.node.baseLocalY
                local gx = leftA.ax + spanX * t
                local gy = leftA.ay + spanY * t + dyLocal
                n.x = gx
                n.y = gy
                n.oldX = gx
                n.oldY = gy
                n.safeX = gx
                n.safeY = gy
                n.iterX = gx
                n.iterY = gy
            end
            for _, link in ipairs(self.links) do
                local dx = link.b.x - link.a.x
                local dy = link.b.y - link.a.y
                link.restLength = math.max(4, math.sqrt(dx * dx + dy * dy))
            end
        end
    end

    self.drapeSettleTime = 0.20

    for _, item in ipairs(resolved) do
        local node = item.node
        local anc = item.anc
        node.x = item.ax
        node.y = item.ay
        node.oldX = item.ax
        node.oldY = item.ay
        node.safeX = item.ax
        node.safeY = item.ay
        node.iterX = item.ax
        node.iterY = item.ay
        node.vx = 0
        node.vy = 0
        node.isStopped = true
        local effort = self.snagReleaseEffort * (anc.effortMultiplier or 1.0)
        if self:addSnag(node, item.cid, item.ctype, item.ax, item.ay, effort, anc.nx or 0, anc.ny or -1, true) then
            node.snag.offsetX = anc.offsetX or 0
            node.snag.offsetY = anc.offsetY or 0
        end
    end
    self.maxNodeSpeed = 0
    self.atRest = true
end

function Cloth:reset(bodyMesh)
    self:buildGrid()
    if bodyMesh then
        self:applyDrapeAnchors(bodyMesh)
    end
    self.maxNodeSpeed = 0
    self.atRest = true
    return self
end

local function pointInTriangle(px, py, ax, ay, bx, by, cx, cy)
    local v0x, v0y = cx - ax, cy - ay
    local v1x, v1y = bx - ax, by - ay
    local v2x, v2y = px - ax, py - ay
    local dot00 = v0x * v0x + v0y * v0y
    local dot01 = v0x * v1x + v0y * v1y
    local dot02 = v0x * v2x + v0y * v2y
    local dot11 = v1x * v1x + v1y * v1y
    local dot12 = v1x * v2x + v1y * v2y
    local denom = dot00 * dot11 - dot01 * dot01
    if math.abs(denom) <= 1e-8 then
        return false
    end
    local inv = 1 / denom
    local u = (dot11 * dot02 - dot01 * dot12) * inv
    local v = (dot00 * dot12 - dot01 * dot02) * inv
    return (u >= -0.02) and (v >= -0.02) and (u + v <= 1.02)
end

local function isNodeActive(node)
    return node ~= nil and node.active ~= false
end

local function isQuadIntact(q)
    return isNodeActive(q.tl)
        and isNodeActive(q.tr)
        and isNodeActive(q.bl)
        and isNodeActive(q.br)
        and (not q.topLink.broken)
        and (not q.botLink.broken)
        and (not q.leftLink.broken)
        and (not q.rightLink.broken)
end

local function isTriIntact(tri)
    return isNodeActive(tri.a)
        and isNodeActive(tri.b)
        and isNodeActive(tri.c)
        and (not tri.e1.broken)
        and (not tri.e2.broken)
        and (not tri.e3.broken)
end

local function hasIntactLinkBetween(cloth, a, b)
    for _, link in ipairs(cloth.links) do
        if (not link.broken) and ((link.a == a and link.b == b) or (link.a == b and link.b == a)) then
            return true
        end
    end
    return false
end

local function collectIntactNeighbors(cloth, centerNode)
    local out = {}
    if not isNodeActive(centerNode) then
        return out
    end
    local seen = { [centerNode] = true }
    for _, link in ipairs(cloth.links) do
        if not link.broken then
            local other = nil
            if link.a == centerNode then
                other = link.b
            elseif link.b == centerNode then
                other = link.a
            end
            if isNodeActive(other) and not seen[other] then
                seen[other] = true
                out[#out + 1] = other
            end
        end
    end
    return out
end

local function scanIntactGeometry(cloth, x, y, radius, collectAll)
    if (not cloth.visible) or (#cloth.nodes == 0) then
        return nil, nil
    end

    local r = math.max(0, radius or 0)
    local rSq = r * r

    -- Fast global AABB early-OUT rejection ONLY (never used as positive hit)
    local minX, maxX = math.huge, -math.huge
    local minY, maxY = math.huge, -math.huge
    for _, n in ipairs(cloth.nodes) do
        if isNodeActive(n) then
            if n.x < minX then minX = n.x end
            if n.x > maxX then maxX = n.x end
            if n.y < minY then minY = n.y end
            if n.y > maxY then maxY = n.y end
        end
    end
    if minX == math.huge or x < (minX - r) or x > (maxX + r) or y < (minY - r) or y > (maxY + r) then
        return nil, nil
    end

    local candidates = collectAll and {} or nil
    local seenNodes = collectAll and {} or nil
    local function addCandidate(n)
        if isNodeActive(n) and not seenNodes[n] then
            seenNodes[n] = true
            candidates[#candidates + 1] = n
        end
    end

    -- 1. Check intact quads and triangles
    local hitCell = nil
    local cellKind = nil
    local cellBestNode = nil
    local cellBestDistSq = math.huge

    for _, q in ipairs(cloth.quadLinks) do
        if isQuadIntact(q) then
            local tl, tr, br, bl = q.tl, q.tr, q.br, q.bl
            local qMinX = math.min(tl.x, tr.x, br.x, bl.x)
            local qMaxX = math.max(tl.x, tr.x, br.x, bl.x)
            local qMinY = math.min(tl.y, tr.y, br.y, bl.y)
            local qMaxY = math.max(tl.y, tr.y, br.y, bl.y)
            if x >= qMinX and x <= qMaxX and y >= qMinY and y <= qMaxY then
                if pointInTriangle(x, y, tl.x, tl.y, tr.x, tr.y, br.x, br.y)
                    or pointInTriangle(x, y, tl.x, tl.y, br.x, br.y, bl.x, bl.y) then
                    hitCell = q
                    cellKind = "quad"
                    local corners = { tl, tr, br, bl }
                    for _, cn in ipairs(corners) do
                        local dSq = (cn.x - x) ^ 2 + (cn.y - y) ^ 2
                        if dSq < cellBestDistSq then
                            cellBestDistSq = dSq
                            cellBestNode = cn
                        end
                        if collectAll then
                            addCandidate(cn)
                        end
                    end
                    break
                end
            end
        end
    end

    if not hitCell then
        for _, tri in ipairs(cloth.triLinks) do
            if isTriIntact(tri) then
                local a, b, c = tri.a, tri.b, tri.c
                local tMinX = math.min(a.x, b.x, c.x)
                local tMaxX = math.max(a.x, b.x, c.x)
                local tMinY = math.min(a.y, b.y, c.y)
                local tMaxY = math.max(a.y, b.y, c.y)
                if x >= tMinX and x <= tMaxX and y >= tMinY and y <= tMaxY then
                    if pointInTriangle(x, y, a.x, a.y, b.x, b.y, c.x, c.y) then
                        hitCell = tri
                        cellKind = "tri"
                        local corners = { a, b, c }
                        for _, cn in ipairs(corners) do
                            local dSq = (cn.x - x) ^ 2 + (cn.y - y) ^ 2
                            if dSq < cellBestDistSq then
                                cellBestDistSq = dSq
                                cellBestNode = cn
                            end
                            if collectAll then
                                addCandidate(cn)
                            end
                        end
                        break
                    end
                end
            end
        end
    end

    if hitCell and not collectAll then
        return {
            kind = "cell",
            cellKind = cellKind,
            cell = hitCell,
            node = cellBestNode,
            distSq = cellBestDistSq,
            dist = math.sqrt(cellBestDistSq)
        }, nil
    end

    -- 2. Check active non-broken links within radius
    local bestLink = nil
    local bestLinkDistSq = math.huge
    local bestLinkNode = nil

    if r > 0 then
        for _, link in ipairs(cloth.links) do
            if not link.broken then
                local a, b = link.a, link.b
                if isNodeActive(a) and isNodeActive(b) then
                    local lMinX = math.min(a.x, b.x) - r
                    local lMaxX = math.max(a.x, b.x) + r
                    local lMinY = math.min(a.y, b.y) - r
                    local lMaxY = math.max(a.y, b.y) + r
                    if x >= lMinX and x <= lMaxX and y >= lMinY and y <= lMaxY then
                        local cx, cy = closestPointOnSegment(x, y, a.x, a.y, b.x, b.y)
                        local dSq = (cx - x) ^ 2 + (cy - y) ^ 2
                        if dSq <= rSq then
                            if collectAll then
                                addCandidate(a)
                                addCandidate(b)
                            end
                            if dSq < bestLinkDistSq then
                                bestLinkDistSq = dSq
                                bestLink = link
                                local dASq = (a.x - x) ^ 2 + (a.y - y) ^ 2
                                local dBSq = (b.x - x) ^ 2 + (b.y - y) ^ 2
                                bestLinkNode = (dASq <= dBSq) and a or b
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. Check individual active nodes within radius
    local bestNode = nil
    local bestNodeDistSq = math.huge
    if r > 0 then
        for _, n in ipairs(cloth.nodes) do
            if isNodeActive(n) then
                local dSq = (n.x - x) ^ 2 + (n.y - y) ^ 2
                if dSq <= rSq then
                    if collectAll then
                        addCandidate(n)
                    end
                    if dSq < bestNodeDistSq then
                        bestNodeDistSq = dSq
                        bestNode = n
                    end
                end
            end
        end
    end

    local hitInfo = nil
    if hitCell then
        hitInfo = {
            kind = "cell",
            cellKind = cellKind,
            cell = hitCell,
            node = cellBestNode,
            distSq = cellBestDistSq,
            dist = math.sqrt(cellBestDistSq)
        }
    elseif bestNode and bestNodeDistSq <= bestLinkDistSq then
        hitInfo = {
            kind = "node",
            node = bestNode,
            distSq = bestNodeDistSq,
            dist = math.sqrt(bestNodeDistSq)
        }
    elseif bestLink then
        hitInfo = {
            kind = "link",
            link = bestLink,
            node = bestLinkNode,
            distSq = bestLinkDistSq,
            dist = math.sqrt(bestLinkDistSq)
        }
    end

    if not hitInfo then
        return nil, nil
    end

    if collectAll then
        if #candidates > 1 then
            table.sort(candidates, function(a, b)
                local dA = (a.x - x) ^ 2 + (a.y - y) ^ 2
                local dB = (b.x - x) ^ 2 + (b.y - y) ^ 2
                if math.abs(dA - dB) > 1e-6 then
                    return dA < dB
                end
                return (a.id or 0) < (b.id or 0)
            end)
        end
        return hitInfo, candidates
    end

    return hitInfo, nil
end

function Cloth:setWetnessConfig(opts)
    if not opts then
        return self
    end
    if opts.wetDarkenFactor ~= nil then
        self.wetDarkenFactor = clamp(opts.wetDarkenFactor, 0.0, 0.85)
    end
    if opts.wetnessGain ~= nil then
        self.wetnessGain = math.max(0, opts.wetnessGain)
    end
    if opts.dryRate ~= nil then
        self.dryRate = math.max(0, opts.dryRate)
    end
    if opts.wetSpread ~= nil then
        self.wetSpread = math.max(0.5, opts.wetSpread)
    end
    if opts.wetShaderEnabled ~= nil then
        self.wetShaderEnabled = (opts.wetShaderEnabled == true)
    end
    if opts.wetSaturationBoost ~= nil then
        self.wetSaturationBoost = clamp(opts.wetSaturationBoost, 0.0, 0.6)
    end
    return self
end

function Cloth:getWetnessConfig()
    return {
        wetDarkenFactor = self.wetDarkenFactor,
        wetnessGain = self.wetnessGain,
        dryRate = self.dryRate,
        wetSpread = self.wetSpread,
        wetShaderEnabled = self.wetShaderEnabled,
        wetSaturationBoost = self.wetSaturationBoost
    }
end

function Cloth:hitTest(x, y, radius)
    local hitInfo = scanIntactGeometry(self, x, y, radius, false)
    return (hitInfo ~= nil), hitInfo
end

function Cloth:findGrabbableNodes(x, y, radius)
    local hitInfo, candidates = scanIntactGeometry(self, x, y, radius, true)
    if (not hitInfo) or (not candidates) or #candidates == 0 then
        return nil, nil
    end
    return candidates, hitInfo
end

function Cloth:hitTestPoint(wx, wy, pad)
    local hit = self:hitTest(wx, wy, (pad or 0) + self.nodeRadius)
    return hit == true
end

function Cloth:applyWetness(wx, wy, radius, amount)
    local gain = math.max(0, self.wetnessGain or 0.55) * (amount or 1.0)
    if gain <= 0 then
        return 0, 0
    end
    local effR = math.max(radius or 14, 14) * (self.wetSpread or 1.35)
    local effRSq = effR * effR
    local affected = 0
    local maxAdded = 0

    for _, n in ipairs(self.nodes) do
        local dx = n.x - wx
        local dy = n.y - wy
        local dSq = dx * dx + dy * dy
        if dSq <= effRSq then
            local dist = math.sqrt(dSq)
            local falloff = (1 - dist / effR) ^ 0.85
            local add = gain * falloff
            local prev = n.wetness or 0
            local nextW = clamp(prev + add, 0, 1)
            if nextW > prev then
                n.wetness = nextW
                affected = affected + 1
                if (nextW - prev) > maxAdded then
                    maxAdded = nextW - prev
                end
            end
        end
    end

    -- Fallback: if impact lands inside a large quad/triangle without reaching its corners, wet cell corners slightly
    if affected == 0 then
        local cellNodes = nil
        for _, q in ipairs(self.quadLinks) do
            if isQuadIntact(q) then
                local tl, tr, br, bl = q.tl, q.tr, q.br, q.bl
                if pointInTriangle(wx, wy, tl.x, tl.y, tr.x, tr.y, br.x, br.y)
                    or pointInTriangle(wx, wy, tl.x, tl.y, br.x, br.y, bl.x, bl.y) then
                    cellNodes = { tl, tr, br, bl }
                    break
                end
            end
        end
        if not cellNodes then
            for _, tri in ipairs(self.triLinks) do
                if isTriIntact(tri) and pointInTriangle(wx, wy, tri.a.x, tri.a.y, tri.b.x, tri.b.y, tri.c.x, tri.c.y) then
                    cellNodes = { tri.a, tri.b, tri.c }
                    break
                end
            end
        end
        if cellNodes then
            local fallbackAdd = gain * 0.45
            for _, n in ipairs(cellNodes) do
                local prev = n.wetness or 0
                local nextW = clamp(prev + fallbackAdd, 0, 1)
                if nextW > prev then
                    n.wetness = nextW
                    affected = affected + 1
                    if (nextW - prev) > maxAdded then
                        maxAdded = nextW - prev
                    end
                end
            end
        end
    end

    return affected, maxAdded
end

function Cloth:updateWetness(dt)
    local dry = self.dryRate or 0
    if dry <= 0 or (dt or 0) <= 0 then
        return
    end
    local dec = dry * dt
    for _, n in ipairs(self.nodes) do
        if (n.wetness or 0) > 0 then
            n.wetness = math.max(0, n.wetness - dec)
        end
    end
end

function Cloth:clearWetness()
    for _, n in ipairs(self.nodes) do
        n.wetness = 0
    end
    return self
end

function Cloth:getAverageWetness()
    if #self.nodes == 0 then
        return 0
    end
    local sum = 0
    for _, n in ipairs(self.nodes) do
        sum = sum + (n.wetness or 0)
    end
    return sum / #self.nodes
end

function Cloth:getMaxWetness()
    local mx = 0
    for _, n in ipairs(self.nodes) do
        if (n.wetness or 0) > mx then
            mx = n.wetness
        end
    end
    return mx
end

function Cloth:fireCallback(name, payload)
    local fn = self.callbacks[name]
    if fn then
        payload.cloth = self
        payload.clothId = self.id
        fn(payload)
    end
end

function Cloth:addSnag(node, colliderId, colliderType, ax, ay, releaseEffort, nx, ny, silent)
    if not node or node.snag or node.pinned then
        return false
    end
    if (not silent) and ((not node.collidable) or (node.snaggable == false)) then
        return false
    end
    local cd = self.snagCooldowns[colliderId]
    if cd and cd > 0 then
        return false
    end
    if (not silent) and self.globalSnagCooldown > 0 then
        return false
    end

    node.snag = {
        colliderId = colliderId,
        colliderType = colliderType,
        anchorX = ax or node.x,
        anchorY = ay or node.y,
        offsetX = 0,
        offsetY = 0,
        surfNx = nx or 0,
        surfNy = ny or -1,
        effort = 0,
        releaseEffort = releaseEffort or self.snagReleaseEffort,
        slideDist = 0,
        time = 0
    }
    self.snagCount = self.snagCount + 1
    self.lastSnagInfo = {
        nodeId = node.id,
        colliderId = colliderId,
        colliderType = colliderType
    }

    if not silent then
        self:fireCallback("onSnag", {
            node = node,
            colliderId = colliderId,
            colliderType = colliderType,
            x = node.x,
            y = node.y
        })
    end
    return true
end

function Cloth:unsnagNode(node, reason, popX, popY)
    if not node or not node.snag then
        return false
    end
    local s = node.snag
    self.snagCooldowns[s.colliderId] = self.snagCooldown
    self.globalSnagCooldown = 0.42
    node.snag = nil
    self.snagCount = math.max(0, self.snagCount - 1)

    if popX or popY then
        node.oldX = node.x - (popX or 0)
        node.oldY = node.y - (popY or 0)
    end

    self:fireCallback("onUnsnag", {
        node = node,
        colliderId = s.colliderId,
        colliderType = s.colliderType,
        reason = reason or "effort",
        effort = s.effort,
        slideDist = s.slideDist,
        x = node.x,
        y = node.y
    })
    return true
end

function Cloth:releaseAllSnags(reason)
    for _, node in ipairs(self.nodes) do
        if node.snag then
            self:unsnagNode(node, reason or "manual", 0, 0)
        end
    end
    return self
end

function Cloth:pullNode(nodeOrIdx, tx, ty, strength)
    local node = (type(nodeOrIdx) == "table") and nodeOrIdx or self.nodes[nodeOrIdx]
    if not node then
        return self
    end
    local s = clamp(strength or 0.85, 0.05, 1.0)
    if node.snag then
        local dx = tx - node.x
        local dy = ty - node.y
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist > 1 then
            node.snag.effort = node.snag.effort + (dist / math.max(1, self.snagSnapForce)) * 0.45
            local txAxis = -node.snag.surfNy
            local tyAxis = node.snag.surfNx
            local tang = math.abs(dx * txAxis + dy * tyAxis)
            if tang > dist * 0.45 then
                node.snag.slideDist = node.snag.slideDist + tang * 0.35
            end
        end
        return self
    end
    node.x = node.x + (tx - node.x) * s
    node.y = node.y + (ty - node.y) * s
    return self
end

function Cloth:getCentroid()
    local sx, sy, count = 0, 0, #self.nodes
    if count == 0 then
        return self.spawnX, self.spawnY
    end
    for _, n in ipairs(self.nodes) do
        sx = sx + n.x
        sy = sy + n.y
    end
    return sx / count, sy / count
end

function Cloth:containsPoint(px, py, pad)
    local hit = self:hitTest(px, py, pad or self.grabRadius or 24)
    return hit == true
end

function Cloth:isGrabbed()
    return self.grabbedNode ~= nil
end

function Cloth:isBroken()
    return self.brokenCount > 0
end

function Cloth:resolveStopThreshold()
    local st = self.stopThreshold
    local mv = self.minVelocity
    local val = self._lastStopThreshold or 8.0
    if st ~= nil and st ~= self._lastStopThreshold then
        val = math.max(0, st)
    elseif mv ~= nil and mv ~= self._lastMinVelocity then
        val = math.max(0, mv)
    elseif st ~= nil then
        val = math.max(0, st)
    elseif mv ~= nil then
        val = math.max(0, mv)
    end
    self.stopThreshold = val
    self.minVelocity = val
    self._lastStopThreshold = val
    self._lastMinVelocity = val
    return val
end

function Cloth:setMotionConfig(opts)
    if not opts then
        return self
    end
    if opts.airDrag ~= nil then
        self.airDrag = math.max(0, opts.airDrag)
    end
    if opts.surfaceFriction ~= nil then
        self.surfaceFriction = math.max(0, opts.surfaceFriction)
    end
    if opts.angularDrag ~= nil then
        self.angularDrag = (opts.angularDrag == false) and nil or math.max(0, opts.angularDrag)
    end
    if opts.angularSurfaceFriction ~= nil then
        self.angularSurfaceFriction = (opts.angularSurfaceFriction == false) and nil or math.max(0, opts.angularSurfaceFriction)
    end
    if opts.angularStopThreshold ~= nil then
        self.angularStopThreshold = (opts.angularStopThreshold == false) and nil or math.max(0, opts.angularStopThreshold)
    end
    local thr = (opts.stopThreshold ~= nil) and opts.stopThreshold or opts.minVelocity
    if thr ~= nil then
        local v = math.max(0, thr)
        self.stopThreshold = v
        self.minVelocity = v
        self._lastStopThreshold = v
        self._lastMinVelocity = v
    end
    if opts.damping ~= nil then
        self.damping = clamp(opts.damping, 0.80, 0.999)
    end
    return self
end

function Cloth:getMotionConfig()
    local thr = self:resolveStopThreshold()
    return {
        airDrag = self.airDrag,
        surfaceFriction = self.surfaceFriction,
        angularDrag = self.angularDrag,
        angularSurfaceFriction = self.angularSurfaceFriction,
        angularStopThreshold = self.angularStopThreshold,
        stopThreshold = thr,
        minVelocity = thr,
        damping = self.damping
    }
end

function Cloth:getMaxNodeSpeed()
    return self.maxNodeSpeed or 0
end

function Cloth:getAngularVelocity()
    return self.angularVelocity or 0
end

function Cloth:isAtRest()
    return self.atRest == true
end

function Cloth:applyAngularImpulse(omega, dtRef)
    local stepDt = math.max(1e-4, dtRef or (1 / 60))
    local w = omega or 0
    local cx, cy = self:getCentroid()
    local maxSpd = self.maxNodeSpeed or 0
    for _, node in ipairs(self.nodes) do
        if (not node.pinned) and (not node.snag) then
            local rx = node.x - cx
            local ry = node.y - cy
            local dvx = -w * ry
            local dvy = w * rx
            node.oldX = node.oldX - dvx * stepDt
            node.oldY = node.oldY - dvy * stepDt
            node.vx = (node.vx or 0) + dvx
            node.vy = (node.vy or 0) + dvy
            if dvx ~= 0 or dvy ~= 0 then
                node.isStopped = false
                local spd = math.sqrt(node.vx * node.vx + node.vy * node.vy)
                if spd > maxSpd then
                    maxSpd = spd
                end
            end
        end
    end
    if w ~= 0 then
        self.atRest = false
        self.angularVelocity = (self.angularVelocity or 0) + w
        self.maxNodeSpeed = maxSpd
    end
    return self
end

function Cloth:applyImpulse(vx, vy, dtRef)
    local stepDt = math.max(1e-4, dtRef or (1 / 60))
    local dvx = vx or 0
    local dvy = vy or 0
    for _, node in ipairs(self.nodes) do
        if (not node.pinned) and (not node.snag) then
            node.oldX = node.x - dvx * stepDt
            node.oldY = node.y - dvy * stepDt
            node.vx = dvx
            node.vy = dvy
            node.isStopped = (dvx == 0 and dvy == 0)
        end
    end
    if dvx ~= 0 or dvy ~= 0 then
        self.atRest = false
        self.maxNodeSpeed = math.max(self.maxNodeSpeed or 0, math.sqrt(dvx * dvx + dvy * dvy))
    end
    return self
end

function Cloth:setResistance(value, resetNodes)
    local res = math.max(0, tonumber(value) or 0)
    self.resistance = res
    if resetNodes ~= false then
        for _, node in ipairs(self.nodes) do
            node.maxResistance = res
            node.resistance = res
        end
    else
        for _, node in ipairs(self.nodes) do
            node.maxResistance = res
            if (node.resistance or 0) > res then
                node.resistance = res
            end
        end
    end
    return self
end

function Cloth:getResistance()
    return self.resistance or 0
end

function Cloth:setResistanceParams(opts)
    if type(opts) ~= "table" then
        return self
    end
    if opts.resistance ~= nil then
        self:setResistance(opts.resistance, opts.resetNodes)
    end
    if opts.resistanceWearRate ~= nil then
        self.resistanceWearRate = math.max(0.01, opts.resistanceWearRate)
    end
    if opts.resistanceExcessScale ~= nil then
        self.resistanceExcessScale = math.max(0, opts.resistanceExcessScale)
    end
    if opts.resistanceRecoveryRate ~= nil then
        self.resistanceRecoveryRate = math.max(0, opts.resistanceRecoveryRate)
    end
    return self
end

function Cloth:resetResistance()
    for _, node in ipairs(self.nodes) do
        local maxR = node.maxResistance or self.resistance or 0
        node.resistance = maxR
        node._strainedThisFrame = false
        node._peakExcessStrain = 0
    end
    return self
end

function Cloth:getMinNodeResistance()
    local minRes = self.resistance or 0
    local minRatio = 1.0
    local worstNode = nil
    local damagedCount = 0
    for _, node in ipairs(self.nodes) do
        local maxR = node.maxResistance or self.resistance or 0
        local curR = node.resistance
        if curR == nil then
            curR = maxR
        end
        local ratio = (maxR > 1e-5) and clamp(curR / maxR, 0, 1) or ((curR > 0) and 1 or 0)
        if curR < maxR - 1e-4 then
            damagedCount = damagedCount + 1
        end
        if (not worstNode) or curR < minRes then
            minRes = curR
            minRatio = ratio
            worstNode = node
        end
    end
    return minRes, minRatio, worstNode, damagedCount
end

function Cloth:getAverageResistanceRatio()
    if #self.nodes == 0 then
        return 1.0
    end
    local sum = 0
    for _, node in ipairs(self.nodes) do
        local maxR = node.maxResistance or self.resistance or 0
        local curR = (node.resistance ~= nil) and node.resistance or maxR
        if maxR > 1e-5 then
            sum = sum + clamp(curR / maxR, 0, 1)
        else
            sum = sum + ((curR > 0) and 1 or 0)
        end
    end
    return sum / #self.nodes
end

function Cloth:getStats()
    local minRes, minRatio, _, damagedCount = self:getMinNodeResistance()
    return {
        snagCount = self.snagCount,
        brokenCount = self.brokenCount,
        tearCount = self.tearCount,
        maxStrain = self.maxStrain,
        contactCount = self.contactCount,
        clearedBody = self.clearedBody,
        grabbed = (self.grabbedNode ~= nil),
        maxSpeed = self.maxNodeSpeed or 0,
        angularVelocity = self.angularVelocity or 0,
        atRest = (self.atRest == true),
        airDrag = self.airDrag,
        surfaceFriction = self.surfaceFriction,
        stopThreshold = self:resolveStopThreshold(),
        avgWetness = self:getAverageWetness(),
        maxWetness = self:getMaxWetness(),
        resistance = self.resistance or 0,
        minResistance = minRes,
        minResistanceRatio = minRatio,
        avgResistanceRatio = self:getAverageResistanceRatio(),
        damagedNodeCount = damagedCount
    }
end

local function updateColliderAnchorForSnag(snag, bodyMesh, parts, limbs)
    if snag.colliderType == "body" and bodyMesh and bodyMesh.getNodeWorldPosition then
        local bNode = bodyMesh:getNode(snag.colliderId)
        if bNode then
            snag.anchorX = bNode.x + snag.offsetX
            snag.anchorY = bNode.y + snag.offsetY
            return true
        end
    elseif snag.colliderType == "part" and parts then
        for _, p in ipairs(parts) do
            if p.id == snag.colliderId and p.visible then
                local px, py = p:getWorldPosition()
                snag.anchorX = px + snag.offsetX
                snag.anchorY = py + snag.offsetY
                return true
            end
        end
    elseif snag.colliderType == "limb" and limbs then
        for _, limb in ipairs(limbs) do
            if limb and limb.getCollisionNodes then
                for _, ln in ipairs(limb:getCollisionNodes()) do
                    if ln.id == snag.colliderId then
                        snag.anchorX = ln.x + snag.offsetX
                        snag.anchorY = ln.y + snag.offsetY
                        return true
                    end
                end
            end
        end
    end
    return true
end

function Cloth:updateSnags(dt, hand, bodyMesh, parts, limbs)
    local activeSnags = 0
    local anyMovingSnag = false
    local cx, cy = nil, nil
    if hand and hand:isInContact() then
        cx, cy = hand:getContactPoint()
    end

    for _, node in ipairs(self.nodes) do
        local s = node.snag
        if s then
            s.time = s.time + dt
            local prevAx, prevAy = s.anchorX, s.anchorY
            updateColliderAnchorForSnag(s, bodyMesh, parts, limbs)
            if ((s.anchorX - prevAx) ^ 2 + (s.anchorY - prevAy) ^ 2) > 1e-4 then
                anyMovingSnag = true
            end
            node.x = s.anchorX
            node.y = s.anchorY
            node.oldX = s.anchorX
            node.oldY = s.anchorY

            local sumDx, sumDy, nCount = 0, 0, 0
            for _, nb in ipairs(node.neighbors) do
                sumDx = sumDx + (nb.x - node.x)
                sumDy = sumDy + (nb.y - node.y)
                nCount = nCount + 1
            end

            local pullDx, pullDy = 0, 0
            if nCount > 0 then
                pullDx = sumDx / nCount
                pullDy = sumDy / nCount
            end

            if self.grabbedNode == node and cx and cy then
                pullDx = pullDx + (cx - node.x) * 0.85
                pullDy = pullDy + (cy - node.y) * 0.85
            elseif self.grabbedNode and cx and cy then
                local hdx = cx - node.x
                local hdy = cy - node.y
                local hdist = math.sqrt(hdx * hdx + hdy * hdy)
                if hdist > 1e-4 then
                    local weight = clamp((hdist - 25) / 95, 0, 1.5)
                    pullDx = pullDx + (hdx / hdist) * weight * 105
                    pullDy = pullDy + (hdy / hdist) * weight * 105
                end
            end

            local pullLen = math.sqrt(pullDx * pullDx + pullDy * pullDy)
            if pullLen > 4 then
                local txAxis = -s.surfNy
                local tyAxis = s.surfNx
                local tangComp = math.abs(pullDx * txAxis + pullDy * tyAxis)
                local normRatio = tangComp / pullLen

                if normRatio >= 0.45 and pullLen >= 10 then
                    s.slideDist = s.slideDist + tangComp * dt * 2.2
                else
                    s.slideDist = math.max(0, s.slideDist - 10 * dt)
                end

                if pullLen >= 16 then
                    local factor = (pullLen / self.snagSnapForce) * (2.6 + self.elasticity)
                    s.effort = s.effort + factor * dt * 2.2
                else
                    s.effort = math.max(0, s.effort - 0.18 * dt)
                end

                if s.slideDist >= self.snagSlipDistance then
                    self:unsnagNode(node, "guided_slide", (pullDx / pullLen) * 3.5, (pullDy / pullLen) * 3.5)
                elseif s.effort >= s.releaseEffort then
                    self:unsnagNode(node, "effort", (pullDx / pullLen) * 5.5, (pullDy / pullLen) * 5.5)
                else
                    activeSnags = activeSnags + 1
                end
            else
                s.effort = math.max(0, s.effort - 0.12 * dt)
                activeSnags = activeSnags + 1
            end
        end
    end

    self.snagCount = activeSnags
    self.hasMovingSnag = anyMovingSnag
end

function Cloth:setGrabConfig(opts)
    if not opts then
        return self
    end
    if opts.grabRequireContracted ~= nil then
        self.grabRequireContracted = (opts.grabRequireContracted == true)
    elseif opts.requireContracted ~= nil then
        self.grabRequireContracted = (opts.requireContracted == true)
    end
    local minExt = opts.grabMinExtendedFingers or opts.minExtended or opts.grabMinFingers
    if minExt ~= nil then
        local v = math.max(0, minExt)
        self.grabMinExtendedFingers = v
        self.grabMinFingers = v
    end
    local minCont = opts.grabMinContractedFingers or opts.minContracted or opts.grabMinClosedFingers
    if minCont ~= nil then
        self.grabMinContractedFingers = math.max(0, minCont)
    end
    if opts.grabRadius ~= nil then
        self.grabRadius = math.max(4, opts.grabRadius)
    end
    if opts.grabStrength ~= nil then
        self.grabStrength = clamp(opts.grabStrength, 0.1, 1.0)
    end
    return self
end

function Cloth:canHandGrab(hand)
    if (not hand) or (not hand:isInContact()) or hand:isPositionConstrained() then
        return false, 0
    end
    if self.grabRequireContracted == true then
        local closedCount = hand:getClosedCount()
        local minReq = self.grabMinContractedFingers or 1
        return (closedCount >= minReq), closedCount
    else
        local extCount = hand:getExtendedCount()
        local minReq = self.grabMinExtendedFingers or self.grabMinFingers or 1
        return (extCount >= minReq), extCount
    end
end

function Cloth:acquireHandGrab(hand, canGrab)
    if not canGrab then
        self.grabbedNode = nil
        self.grabCluster = {}
        return false, nil, nil, 0
    end

    local okGrab, fingerCount = self:canHandGrab(hand)
    if not okGrab then
        self.grabbedNode = nil
        self.grabCluster = {}
        return false, nil, nil, 0
    end

    local cx, cy = hand:getContactPoint()

    if not self.grabbedNode then
        local candidates = self:findGrabbableNodes(cx, cy, self.grabRadius)
        local bestNode = candidates and candidates[1] or nil
        if bestNode then
            self.grabbedNode = bestNode
            self.grabCluster = collectIntactNeighbors(self, bestNode)
        end
    else
        -- Prune detached nodes if a link broke mid-drag
        for i = #self.grabCluster, 1, -1 do
            if not hasIntactLinkBetween(self, self.grabbedNode, self.grabCluster[i]) then
                table.remove(self.grabCluster, i)
            end
        end
    end

    if self.grabbedNode then
        local grip = clamp(self.grabStrength * (0.65 + fingerCount * 0.08), 0.25, 0.98)
        return true, cx, cy, grip
    end

    return false, nil, nil, 0
end

local function recordNodeHit(nodeHits, node, col, nx, ny, pen, edge)
    local rec = nodeHits[node]
    if not rec then
        nodeHits[node] = {
            col = col,
            nx = nx,
            ny = ny,
            pen = pen,
            edge = edge
        }
    else
        rec.col = col
        rec.nx = nx
        rec.ny = ny
        rec.pen = rec.pen + pen
        if edge then
            rec.edge = edge
        end
    end
end

local function recordSegmentHit(segHits, link, col, nx, ny, pen, hitX, hitY, edge)
    local rec = segHits[link]
    if not rec then
        segHits[link] = {
            col = col,
            nx = nx,
            ny = ny,
            pen = pen,
            hitX = hitX,
            hitY = hitY,
            edge = edge
        }
    else
        rec.col = col
        rec.nx = nx
        rec.ny = ny
        rec.pen = rec.pen + pen
        rec.hitX = hitX
        rec.hitY = hitY
        if edge then
            rec.edge = edge
        end
    end
end

function Cloth:applyHandGrabStep(cx, cy, mainGrip, clusterGrip, colliders, nodeHits)
    local n = self.grabbedNode
    if not n then
        return
    end

    if (not n.snag) and (not n.pinned) then
        local sx, sy = n.x, n.y
        local tx = n.x + (cx - n.x) * mainGrip
        local ty = n.y + (cy - n.y) * mainGrip
        if n.collidable and colliders and #colliders > 0 then
            local nxPos, nyPos, blocked, bnx, bny, hitCol, pen, hitEdge = sweepNodeMove(sx, sy, tx, ty, self.nodeRadius, colliders)
            n.x, n.y = nxPos, nyPos
            n.blocked = blocked
            n.blockNx, n.blockNy = bnx, bny
            if blocked and hitCol and nodeHits then
                recordNodeHit(nodeHits, n, hitCol, bnx, bny, math.max(1, pen), hitEdge)
            end
        else
            n.x, n.y = tx, ty
        end
    end

    for _, nb in ipairs(self.grabCluster) do
        if (not nb.snag) and (not nb.pinned) then
            local sx, sy = nb.x, nb.y
            local tx = nb.x + (cx - nb.x) * clusterGrip
            local ty = nb.y + (cy - nb.y) * clusterGrip
            if nb.collidable and colliders and #colliders > 0 then
                local nxPos, nyPos, blocked, bnx, bny, hitCol, pen, hitEdge = sweepNodeMove(sx, sy, tx, ty, self.nodeRadius, colliders)
                nb.x, nb.y = nxPos, nyPos
                nb.blocked = blocked
                nb.blockNx, nb.blockNy = bnx, bny
                if blocked and hitCol and nodeHits then
                    recordNodeHit(nodeHits, nb, hitCol, bnx, bny, math.max(1, pen), hitEdge)
                end
            else
                nb.x, nb.y = tx, ty
            end
        end
    end
end

function Cloth:updateHandGrab(hand, canGrab, colliders)
    local active, cx, cy, grip = self:acquireHandGrab(hand, canGrab)
    if active then
        self:applyHandGrabStep(cx, cy, grip, grip * 0.28, colliders, nil)
        return true
    end
    return false
end

function Cloth:tearLink(link, strain)
    if link.broken then
        return
    end
    local a = link.a
    local b = link.b
    link.broken = true
    self.brokenCount = self.brokenCount + 1
    self.tearCount = self.tearCount + 1
    if a.snag then
        self:unsnagNode(a, "tear", 0, 0)
    end
    if b.snag then
        self:unsnagNode(b, "tear", 0, 0)
    end
    self:fireCallback("onTear", {
        link = link,
        strain = strain,
        x = (a.x + b.x) * 0.5,
        y = (a.y + b.y) * 0.5
    })
end

function Cloth:markLinkStrain(link, strain)
    if (not link) or link.broken then
        return
    end
    local excess = math.max(0, (strain or 1.0) - self.tearThreshold)
    local a = link.a
    local b = link.b
    a._strainedThisFrame = true
    b._strainedThisFrame = true
    if excess > (a._peakExcessStrain or 0) then
        a._peakExcessStrain = excess
    end
    if excess > (b._peakExcessStrain or 0) then
        b._peakExcessStrain = excess
    end
end

function Cloth:processProgressiveTearing(dt)
    local stepDt = math.max(0, dt or 0)
    if (not self.breakable) or (self.drapeSettleTime > 0) or stepDt <= 0 then
        return
    end

    local wearRate = self.resistanceWearRate or 55.0
    local excessScale = self.resistanceExcessScale or 2.2
    local recRate = self.resistanceRecoveryRate or 0.0

    local wornNode = nil
    local lowestRatio = 1.0

    for _, node in ipairs(self.nodes) do
        local maxR = node.maxResistance or self.resistance or 0
        local curR = (node.resistance ~= nil) and node.resistance or maxR
        if node._strainedThisFrame then
            local excess = node._peakExcessStrain or 0
            local wear = wearRate * (1.0 + excess * excessScale) * stepDt
            curR = math.max(0, curR - wear)
            node.resistance = curR
            local ratio = (maxR > 1e-5) and clamp(curR / maxR, 0, 1) or 0
            if (not wornNode) or ratio < lowestRatio then
                wornNode = node
                lowestRatio = ratio
            end
        elseif recRate > 0 and curR < maxR then
            node.resistance = math.min(maxR, curR + recRate * stepDt)
        end
    end

    if wornNode and (self.elapsedTime - (self.lastWearTime or -10)) >= 0.12 then
        self.lastWearTime = self.elapsedTime
        local maxR = wornNode.maxResistance or self.resistance or 0
        self:fireCallback("onWear", {
            node = wornNode,
            resistance = wornNode.resistance or 0,
            maxResistance = maxR,
            ratio = lowestRatio,
            strain = self.tearThreshold + (wornNode._peakExcessStrain or 0),
            x = wornNode.x,
            y = wornNode.y
        })
    end

    for _, link in ipairs(self.links) do
        if not link.broken then
            local a = link.a
            local b = link.b
            local dx = b.x - a.x
            local dy = b.y - a.y
            local dist = math.sqrt(dx * dx + dy * dy)
            local strain = (link.restLength > 1e-5) and (dist / link.restLength) or 1.0
            link.strain = strain
            if strain >= self.tearThreshold then
                local resA = (a.resistance ~= nil) and a.resistance or (self.resistance or 0)
                local resB = (b.resistance ~= nil) and b.resistance or (self.resistance or 0)
                if resA <= 0 or resB <= 0 then
                    self:tearLink(link, strain)
                end
            end
        end
    end
end

function Cloth:solveConstraintPass(allowTear, hardMaxOnly)
    local stiff = self.stiffness
    local maxStretch = self.maxStretchFactor or self.maxStretchRatio
    for _, link in ipairs(self.links) do
        if not link.broken then
            local a = link.a
            local b = link.b
            local dx = b.x - a.x
            local dy = b.y - a.y
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist > 1e-5 then
                local strain = dist / link.restLength
                link.strain = strain

                local overTearThreshold = allowTear and self.breakable and (self.drapeSettleTime <= 0) and strain >= self.tearThreshold
                if overTearThreshold then
                    self:markLinkStrain(link, strain)
                end

                local resA = (a.resistance ~= nil) and a.resistance or (self.resistance or 0)
                local resB = (b.resistance ~= nil) and b.resistance or (self.resistance or 0)

                if overTearThreshold and (resA <= 0 or resB <= 0) then
                    self:tearLink(link, strain)
                elseif (not hardMaxOnly) or ((not self.breakable) and strain > maxStretch) then
                    local diff
                    if (not self.breakable) and strain > maxStretch then
                        local excessDist = dist - link.restLength * maxStretch
                        diff = excessDist / dist
                        if not hardMaxOnly then
                            diff = math.max(((dist - link.restLength) / dist) * stiff, diff)
                        end
                    else
                        diff = ((dist - link.restLength) / dist) * stiff
                    end

                    local aFixed = a.pinned or (a.snag ~= nil)
                    local bFixed = b.pinned or (b.snag ~= nil)
                    local wA = aFixed and 0 or a.invMass
                    local wB = bFixed and 0 or b.invMass

                    local cx = dx * diff
                    local cy = dy * diff
                    if wA > 0 and a.blocked and (not bFixed) and (not b.blocked) then
                        if (cx * a.blockNx + cy * a.blockNy) < -1e-4 then
                            wA = 0
                        end
                    elseif wB > 0 and b.blocked and (not aFixed) and (not a.blocked) then
                        if ((-cx) * b.blockNx + (-cy) * b.blockNy) < -1e-4 then
                            wB = 0
                        end
                    end

                    local wSum = wA + wB
                    if wSum > 0 then
                        a.x = a.x + cx * (wA / wSum)
                        a.y = a.y + cy * (wA / wSum)
                        b.x = b.x - cx * (wB / wSum)
                        b.y = b.y - cy * (wB / wSum)
                    end
                end
            end
        end
    end
end

function Cloth:resolveHardNodeCollisions(colliders, useIterSweep, nodeHits)
    if not colliders or #colliders == 0 then
        return
    end
    local nr = self.nodeRadius
    for _, node in ipairs(self.nodes) do
        if node.collidable and (not node.pinned) and (not node.snag) then
            if useIterSweep then
                local nxPos, nyPos, blocked, bnx, bny, hitCol, pen, hitEdge = sweepNodeMove(
                    node.iterX, node.iterY, node.x, node.y, nr, colliders
                )
                node.x, node.y = nxPos, nyPos
                node.blocked = blocked
                node.blockNx, node.blockNy = bnx, bny
                if blocked and hitCol and nodeHits then
                    recordNodeHit(nodeHits, node, hitCol, bnx, bny, math.max(0.5, pen), hitEdge)
                end
            else
                for _, col in ipairs(colliders) do
                    local pushed, px, py, pen, pnx, pny, hitEdge = projectPointOutOfCollider(node.x, node.y, nr, col)
                    if pushed then
                        node.x, node.y = px, py
                        node.blocked = true
                        node.blockNx, node.blockNy = pnx, pny
                        if nodeHits then
                            recordNodeHit(nodeHits, node, col, pnx, pny, pen, hitEdge)
                        end
                    end
                end
            end
        end
    end
end

function Cloth:resolveHardSegmentCollisions(colliders, useIterPrev, segHits, nodeHits)
    if not colliders or #colliders == 0 then
        return
    end
    local sr = self.segmentRadius
    local nr = self.nodeRadius
    for _, link in ipairs(self.links) do
        if (not link.broken) and link.collidable then
            local a = link.a
            local b = link.b
            local prevAx = useIterPrev and a.iterX or nil
            local prevAy = useIterPrev and a.iterY or nil
            local prevBx = useIterPrev and b.iterX or nil
            local prevBy = useIterPrev and b.iterY or nil

            for _, col in ipairs(colliders) do
                local pushed, nx, ny, pen, hitX, hitY, hitEdge = projectSegmentOutOfCollider(
                    a, b, prevAx, prevAy, prevBx, prevBy, sr, col
                )
                if pushed then
                    if segHits then
                        recordSegmentHit(segHits, link, col, nx, ny, pen, hitX, hitY, hitEdge)
                    end
                    if a.collidable and (not a.pinned) and (not a.snag) then
                        for _, c2 in ipairs(colliders) do
                            local pA, pxA, pyA, penA, pnxA, pnyA, pEdgeA = projectPointOutOfCollider(a.x, a.y, nr, c2)
                            if pA then
                                a.x, a.y = pxA, pyA
                                a.blocked = true
                                a.blockNx, a.blockNy = pnxA, pnyA
                                if nodeHits then
                                    recordNodeHit(nodeHits, a, c2, pnxA, pnyA, penA, pEdgeA)
                                end
                            end
                        end
                    end
                    if b.collidable and (not b.pinned) and (not b.snag) then
                        for _, c2 in ipairs(colliders) do
                            local pB, pxB, pyB, penB, pnxB, pnyB, pEdgeB = projectPointOutOfCollider(b.x, b.y, nr, c2)
                            if pB then
                                b.x, b.y = pxB, pyB
                                b.blocked = true
                                b.blockNx, b.blockNy = pnxB, pnyB
                                if nodeHits then
                                    recordNodeHit(nodeHits, b, c2, pnxB, pnyB, penB, pEdgeB)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

function Cloth:solveConstraints(dt, colliders)
    for _, node in ipairs(self.nodes) do
        node._strainedThisFrame = false
        node._peakExcessStrain = 0
    end
    for iter = 1, self.iterations do
        self:solveConstraintPass(iter == 1, false)
        if colliders and #colliders > 0 then
            self:resolveHardNodeCollisions(colliders, false, nil)
            self:resolveHardSegmentCollisions(colliders, false, nil, nil)
        end
    end
    if self.breakable and (self.drapeSettleTime <= 0) then
        for _, link in ipairs(self.links) do
            if not link.broken then
                local dx = link.b.x - link.a.x
                local dy = link.b.y - link.a.y
                local strain = math.sqrt(dx * dx + dy * dy) / link.restLength
                link.strain = strain
                if strain >= self.tearThreshold then
                    self:markLinkStrain(link, strain)
                end
            end
        end
        self:processProgressiveTearing(dt or (1 / 60))
    end
    local maxStrain = 1.0
    for _, link in ipairs(self.links) do
        if not link.broken then
            local dx = link.b.x - link.a.x
            local dy = link.b.y - link.a.y
            local strain = math.sqrt(dx * dx + dy * dy) / link.restLength
            link.strain = strain
            if strain > maxStrain then
                maxStrain = strain
            end
        end
    end
    self.maxStrain = maxStrain
end

local function applyBilateralImpulse(col, nx, ny, pen, react, nodeScale, limbScale, edge)
    if col.sourceType == "body" then
        if col.ref and col.ref.spring then
            col.ref.spring:impulse(-nx * pen * react * nodeScale, -ny * pen * react * nodeScale)
        end
    elseif col.sourceType == "body_poly" then
        if col.ref and col.ref.applyEdgeImpulse and edge then
            col.ref:applyEdgeImpulse(edge, -nx * pen * react * nodeScale, -ny * pen * react * nodeScale)
        end
    elseif col.sourceType == "part" then
        if col.ref then
            col.ref:impulse(-nx * pen * react * 10, -ny * pen * react * 10)
            if col.ref.applySoftPressure then
                col.ref:applySoftPressure(-nx, -ny, clamp(pen / 14, 0.2, 1.0))
            end
        end
    elseif col.sourceType == "limb" then
        if col.ref then
            col.ref:impulse(col.segIdx or 1, (-nx * pen * react) * limbScale, -nx * pen * react * 5, -ny * pen * react * 5)
        end
    end
end

local SURFACE_CONTACT_SKIN = 0.75

local function applyNodeSurfaceFriction(node, col, edge, surfFric, dt, surfaceBraked)
    if surfaceBraked[node] or node._externalPush or node.pinned or node.snag or surfFric <= 0 then
        return false
    end
    local colVx, colVy = col.vx or 0, col.vy or 0
    local surfRough = (col.snagFriction or (edge and edge.snagFriction) or 0)
    local surfFactor = math.exp(-surfFric * (1 + surfRough * 0.35) * dt)
    local colDx = colVx * dt
    local colDy = colVy * dt
    local curDx = node.x - node.oldX
    local curDy = node.y - node.oldY
    node.oldX = node.x - (colDx + (curDx - colDx) * surfFactor)
    node.oldY = node.y - (colDy + (curDy - colDy) * surfFactor)
    surfaceBraked[node] = true
    return true
end

function Cloth:finalizeContactsAndReactions(dt, bodyMesh, nodeHits, segHits, colliders, grabActive)
    local contacts = 0
    local maxSlideSpeed = 0
    local slideX, slideY = 0, 0
    local react = self.reactionForce
    local isHeld = (grabActive == true) or (self.grabbedNode ~= nil)
    local surfFric = math.max(0, self.surfaceFriction or 0)
    local stopVel = self:resolveStopThreshold()
    local surfaceBraked = {}

    for node, rec in pairs(nodeHits) do
        contacts = contacts + 1
        node._contactThisFrame = true
        local vx = (node.x - node.oldX) / dt
        local vy = (node.y - node.oldY) / dt
        local col = rec.col
        local nx, ny = rec.nx, rec.ny
        local pen = math.min(rec.pen, 28)

        -- Strip remaining inward normal velocity & project previous position outside collider
        local colVx, colVy = col.vx or 0, col.vy or 0
        local colSpeed = math.sqrt(colVx * colVx + colVy * colVy)
        if colSpeed > stopVel * 0.5 or rec.pen > 1.0 then
            node._activeCollisionPush = true
        end

        local rvx = vx - colVx
        local rvy = vy - colVy
        local vn = rvx * nx + rvy * ny
        if vn < 0 then
            local corrX = -vn * nx * dt
            local corrY = -vn * ny * dt
            node.oldX = node.oldX - corrX
            node.oldY = node.oldY - corrY
        end

        if colliders then
            for _, cPrev in ipairs(colliders) do
                if cPrev.kind == "polygon" then
                    local pushedPrev, pxOld, pyOld = projectPointOutOfPolygon(node.oldX, node.oldY, self.nodeRadius, cPrev.poly)
                    if pushedPrev then
                        node.oldX, node.oldY = pxOld, pyOld
                    end
                end
            end
        end

        local tx, ty = -ny, nx
        local tangSpeed = math.abs(rvx * tx + rvy * ty)
        if tangSpeed > maxSlideSpeed then
            maxSlideSpeed = tangSpeed
            slideX, slideY = node.x, node.y
        end

        -- Apply configurable surfaceFriction relative to collider motion when not held/externally dragged
        if not isHeld then
            applyNodeSurfaceFriction(node, col, rec.edge, surfFric, dt, surfaceBraked)
        end

        applyBilateralImpulse(col, nx, ny, pen, react, 8, 0.08, rec.edge)

        if self.snagEnabled and (node.snaggable ~= false) and (not node.pinned) and (not self.grabbedNode) and (not node.snag) then
            local snagMult = node.snagChanceMultiplier or 1.0
            if col.sourceType == "body" then
                if (col.pinCloth or (col.snagFriction or 0) >= self.snagFrictionThreshold) and tangSpeed >= 38 and math.random() < (0.08 * snagMult) then
                    local minDist = col.r + self.nodeRadius
                    if self:addSnag(node, col.id, "body", col.x + nx * minDist, col.y + ny * minDist,
                            self.snagReleaseEffort, nx, ny) then
                        node.snag.offsetX = nx * minDist
                        node.snag.offsetY = ny * minDist
                    end
                end
            elseif col.sourceType == "body_poly" and rec.edge then
                local edge = rec.edge
                if (edge.pinCloth or (edge.snagFriction or 0) >= self.snagFrictionThreshold) and tangSpeed >= 38 and math.random() < (0.08 * snagMult) then
                    local bTarget = ((node.x - edge.a.x) ^ 2 + (node.y - edge.a.y) ^ 2 <= (node.x - edge.b.x) ^ 2 + (node.y - edge.b.y) ^ 2)
                        and edge.a or edge.b
                    if self:addSnag(node, bTarget.id, "body", node.x, node.y, self.snagReleaseEffort, nx, ny) then
                        node.snag.offsetX = node.x - bTarget.x
                        node.snag.offsetY = node.y - bTarget.y
                    end
                end
            elseif col.sourceType == "part" then
                local spd = math.sqrt(vx * vx + vy * vy)
                if spd >= 45 and math.random() < (0.06 * snagMult) then
                    local px, py = col.ref:getWorldPosition()
                    if self:addSnag(node, col.id, "part", node.x, node.y, self.snagReleaseEffort * 0.9, nx, ny) then
                        node.snag.offsetX = node.x - px
                        node.snag.offsetY = node.y - py
                    end
                end
            elseif col.sourceType == "limb" then
                if tangSpeed >= 42 and math.random() < (0.07 * snagMult) then
                    if self:addSnag(node, col.id, "limb", node.x, node.y, self.snagReleaseEffort * 0.85, nx, ny) then
                        node.snag.offsetX = node.x - col.x1
                        node.snag.offsetY = node.y - col.y1
                    end
                end
            end
        end
    end

    for _, link in ipairs(self.links) do
        link.lastContact = false
    end

    for link, rec in pairs(segHits) do
        if not link.broken then
            link.lastContact = true
            link.a._contactThisFrame = true
            link.b._contactThisFrame = true
            contacts = contacts + 1
            local col = rec.col
            local pen = math.min(rec.pen, 28)
            local colVx, colVy = col.vx or 0, col.vy or 0
            local colSpeed = math.sqrt(colVx * colVx + colVy * colVy)
            if colSpeed > stopVel * 0.5 or rec.pen > 1.0 then
                link.a._activeCollisionPush = true
                link.b._activeCollisionPush = true
            end
            if not isHeld then
                applyNodeSurfaceFriction(link.a, col, rec.edge, surfFric, dt, surfaceBraked)
                applyNodeSurfaceFriction(link.b, col, rec.edge, surfFric, dt, surfaceBraked)
            end
            local segVx = ((link.a.x - link.a.oldX) + (link.b.x - link.b.oldX)) * 0.5 / dt
            local segVy = ((link.a.y - link.a.oldY) + (link.b.y - link.b.oldY)) * 0.5 / dt
            local rvx = segVx - colVx
            local rvy = segVy - colVy
            local tangSpeed = math.abs(rvx * (-rec.ny) + rvy * rec.nx)
            if tangSpeed > maxSlideSpeed then
                maxSlideSpeed = tangSpeed
                slideX, slideY = rec.hitX, rec.hitY
            end
            applyBilateralImpulse(col, rec.nx, rec.ny, pen, react, 6, 0.05, rec.edge)
        end
    end

    -- Detect nodes resting flush / supported on any surface within SURFACE_CONTACT_SKIN without penetrating
    if colliders and #colliders > 0 then
        local skinRadius = self.nodeRadius + SURFACE_CONTACT_SKIN
        for _, node in ipairs(self.nodes) do
            if node.collidable and (not node._contactThisFrame) and (not node.pinned) and (not node.snag) then
                for _, col in ipairs(colliders) do
                    local nearSurface, _, _, _, _, _, hitEdge = projectPointOutOfCollider(node.x, node.y, skinRadius, col)
                    if nearSurface then
                        node._contactThisFrame = true
                        contacts = contacts + 1
                        local colVx, colVy = col.vx or 0, col.vy or 0
                        if math.sqrt(colVx * colVx + colVy * colVy) > stopVel * 0.5 then
                            node._activeCollisionPush = true
                        end
                        if not isHeld then
                            applyNodeSurfaceFriction(node, col, hitEdge, surfFric, dt, surfaceBraked)
                        end
                        break
                    end
                end
            end
        end
    end

    self.contactCount = contacts
    if contacts > 0 or self.snagCount > 0 then
        self.hasTouchedBody = true
        self.clearedBody = false
    elseif self.hasTouchedBody and (not self.clearedBody) then
        local cx, cy = self:getCentroid()
        local stillNearBody = false
        if bodyMesh and bodyMesh.baseX and bodyMesh.baseY then
            local bdx = math.abs(cx - bodyMesh.baseX)
            local bdy = math.abs(cy - bodyMesh.baseY)
            if bdx < (bodyMesh.width * 0.50) and bdy < (bodyMesh.height * 0.50) then
                stillNearBody = true
            end
        end
        if not stillNearBody then
            self.clearedBody = true
            self:fireCallback("onClearBody", { x = cx, y = cy })
        end
    end

    if contacts > 0 and maxSlideSpeed >= self.slideSpeedThreshold and (self.elapsedTime - self.lastSlideTime) >= 0.22 then
        self.lastSlideTime = self.elapsedTime
        self:fireCallback("onSlide", {
            speed = maxSlideSpeed,
            x = slideX,
            y = slideY,
            contacts = contacts
        })
    end
end

function Cloth:collideWithColliders(dt, bodyMesh, parts, limbs)
    local colliders = buildColliders(bodyMesh, parts, limbs)
    local nodeHits = {}
    local segHits = {}
    self:resolveHardNodeCollisions(colliders, false, nodeHits)
    self:resolveHardSegmentCollisions(colliders, false, segHits, nodeHits)
    self:finalizeContactsAndReactions(dt, bodyMesh, nodeHits, segHits, colliders)
end

function Cloth:update(dt, ctx)
    local clamped = math.min(dt or 0, 0.05)
    if clamped <= 0 then
        return
    end
    ctx = ctx or {}
    self.elapsedTime = self.elapsedTime + clamped

    if self.needsDrapeSync then
        self:applyDrapeAnchors(ctx.bodyMesh)
    end

    if self.globalSnagCooldown > 0 then
        self.globalSnagCooldown = math.max(0, self.globalSnagCooldown - clamped)
    end
    if self.drapeSettleTime > 0 then
        self.drapeSettleTime = math.max(0, self.drapeSettleTime - clamped)
    end

    for k, cd in pairs(self.snagCooldowns) do
        local rem = cd - clamped
        if rem <= 0 then
            self.snagCooldowns[k] = nil
        else
            self.snagCooldowns[k] = rem
        end
    end

    local colliders = buildColliders(ctx.bodyMesh, ctx.parts, ctx.limbs)
    local nodeHits = {}
    local segHits = {}

    local hand = ctx.hand
    local canGrab = (ctx.canGrab ~= false)
    local grabActive, grabX, grabY, grabGrip = self:acquireHandGrab(hand, canGrab)
    local stopVel = self:resolveStopThreshold()
    local airDrag = math.max(0, self.airDrag or 0)
    local airFactor = ((not grabActive) and airDrag > 0) and math.exp(-airDrag * clamped) or 1.0

    for _, node in ipairs(self.nodes) do
        node._frameStartX = node.x
        node._frameStartY = node.y
        node._wasInContactBeforeStep = (node.inContact == true)
        node._externalPush = false
        node._contactThisFrame = false
        node._activeCollisionPush = false
        node._strainedThisFrame = false
        node._peakExcessStrain = 0
        node.blocked = false
        node.blockNx = 0
        node.blockNy = 0
        -- Sweep external displacement (e.g. pullNode) against colliders before Verlet step
        if (node.x - node.safeX) ^ 2 + (node.y - node.safeY) ^ 2 > 1e-4 then
            node._externalPush = true
            if node.collidable and (not node.pinned) and (not node.snag) then
                local nxPos, nyPos, blocked, bnx, bny, hitCol, pen, hitEdge = sweepNodeMove(
                    node.safeX, node.safeY, node.x, node.y, self.nodeRadius, colliders
                )
                node.x, node.y = nxPos, nyPos
                node.blocked = blocked
                node.blockNx, node.blockNy = bnx, bny
                if blocked and hitCol then
                    recordNodeHit(nodeHits, node, hitCol, bnx, bny, math.max(0.5, pen), hitEdge)
                end
            end
        end
    end

    -- Verlet integration (sin gravedad: la tela conserva su posición al soltarse)
    local damp = self.damping
    local maxStep = 28
    for _, node in ipairs(self.nodes) do
        if (not node.pinned) and (not node.snag) then
            -- Apply airDrag in Verlet step only for free-air nodes not held or externally pulled
            local stepDamp = ((not grabActive) and (not node._wasInContactBeforeStep) and (not node._externalPush))
                and (damp * airFactor) or damp
            local vx = clamp((node.x - node.oldX) * stepDamp, -maxStep, maxStep)
            local vy = clamp((node.y - node.oldY) * stepDamp, -maxStep, maxStep)
            local prevX, prevY = node.x, node.y
            local nextX, nextY = prevX + vx, prevY + vy
            node.oldX = prevX
            node.oldY = prevY
            if node.collidable and #colliders > 0 then
                local nxPos, nyPos, blocked, bnx, bny, hitCol, pen, hitEdge = sweepNodeMove(
                    prevX, prevY, nextX, nextY, self.nodeRadius, colliders
                )
                node.x, node.y = nxPos, nyPos
                node.blocked = blocked
                node.blockNx, node.blockNy = bnx, bny
                if blocked and hitCol then
                    recordNodeHit(nodeHits, node, hitCol, bnx, bny, math.max(0.5, pen), hitEdge)
                end
            else
                node.x, node.y = nextX, nextY
            end
        end
    end

    local subSteps = 1
    if grabActive and self.grabbedNode and (not self.grabbedNode.snag) and grabX and grabY then
        local gdx = grabX - self.grabbedNode.x
        local gdy = grabY - self.grabbedNode.y
        local pullDist = math.sqrt(gdx * gdx + gdy * gdy)
        subSteps = clamp(math.ceil(pullDist / 18), 1, 8)
    end

    local stepMainGrip = grabActive and (1 - (1 - grabGrip) ^ (1 / subSteps)) or 0
    local stepClusterGrip = grabActive and (1 - (1 - grabGrip * 0.28) ^ (1 / subSteps)) or 0
    local subDt = clamped / subSteps

    for s = 1, subSteps do
        if grabActive then
            self:applyHandGrabStep(grabX, grabY, stepMainGrip, stepClusterGrip, colliders, nodeHits)
        end

        self:updateSnags(subDt, hand, ctx.bodyMesh, ctx.parts, ctx.limbs)

        local stepIters = (s == subSteps) and self.iterations or math.max(3, math.ceil(self.iterations / subSteps))
        for iter = 1, stepIters do
            for _, node in ipairs(self.nodes) do
                if node.snag then
                    node.x = node.snag.anchorX
                    node.y = node.snag.anchorY
                end
                node.iterX = node.x
                node.iterY = node.y
            end

            self:solveConstraintPass(iter == 1, false)
            self:resolveHardNodeCollisions(colliders, true, nodeHits)
            self:resolveHardSegmentCollisions(colliders, true, segHits, nodeHits)
        end
    end

    -- Post-substep finalization: progressive resistance wear & tear when node.resistance <= 0, OR cap unbreakable stretch
    if self.breakable and (self.drapeSettleTime <= 0) then
        for _, link in ipairs(self.links) do
            if not link.broken then
                local dx = link.b.x - link.a.x
                local dy = link.b.y - link.a.y
                local strain = math.sqrt(dx * dx + dy * dy) / link.restLength
                link.strain = strain
                if strain >= self.tearThreshold then
                    self:markLinkStrain(link, strain)
                end
            end
        end
        self:processProgressiveTearing(clamped)
    elseif not self.breakable then
        for _ = 1, 4 do
            for _, node in ipairs(self.nodes) do
                if node.snag then
                    node.x = node.snag.anchorX
                    node.y = node.snag.anchorY
                end
                node.iterX = node.x
                node.iterY = node.y
            end
            self:solveConstraintPass(false, true)
            self:resolveHardNodeCollisions(colliders, true, nodeHits)
            self:resolveHardSegmentCollisions(colliders, true, segHits, nodeHits)
        end
    end

    -- Final pure hard collision lock (zero constraint displacement afterward -> zero penetration guaranteed)
    for _ = 1, 2 do
        self:resolveHardNodeCollisions(colliders, false, nodeHits)
        self:resolveHardSegmentCollisions(colliders, false, segHits, nodeHits)
    end

    local maxStrain = 1.0
    for _, link in ipairs(self.links) do
        if not link.broken then
            local dx = link.b.x - link.a.x
            local dy = link.b.y - link.a.y
            local strain = math.sqrt(dx * dx + dy * dy) / link.restLength
            link.strain = strain
            if strain > maxStrain then
                maxStrain = strain
            end
        end
    end
    self.maxStrain = maxStrain

    if maxStrain >= self.stretchThreshold and (self.elapsedTime - self.lastStretchTime) >= 0.25 then
        self.lastStretchTime = self.elapsedTime
        local cx, cy = self:getCentroid()
        self:fireCallback("onStretch", {
            strain = maxStrain,
            x = cx,
            y = cy
        })
    end

    self:finalizeContactsAndReactions(clamped, ctx.bodyMesh, nodeHits, segHits, colliders, grabActive)

    local clothHeldOrDragged = grabActive or self.hasMovingSnag

    -- Project old positions out of polygons and handle surface->air transition before angular & linear cutoff
    local cx, cy, vCx, vCy = 0, 0, 0, 0
    local freeCount = 0
    local anyActivePush = false
    local anySurfaceContact = (self.contactCount > 0)

    for _, node in ipairs(self.nodes) do
        if node.collidable and (not node.pinned) and (not node.snag) then
            for _, col in ipairs(colliders) do
                if col.kind == "polygon" then
                    local pushedPrev, pxOld, pyOld = projectPointOutOfPolygon(node.oldX, node.oldY, self.nodeRadius, col.poly)
                    if pushedPrev then
                        node.oldX, node.oldY = pxOld, pyOld
                    end
                end
            end
        end

        node.inContact = (node._contactThisFrame == true)
        if node.inContact then
            anySurfaceContact = true
        end
        if node._externalPush or node._activeCollisionPush then
            anyActivePush = true
        end

        if (not node.pinned) and (not node.snag) then
            -- Apply airDrag if node transitioned from surface contact to free air this frame
            if (not clothHeldOrDragged) and (not node._externalPush) and (not node._contactThisFrame) and node._wasInContactBeforeStep and airFactor < 1.0 then
                node.oldX = node.x - (node.x - node.oldX) * airFactor
                node.oldY = node.y - (node.y - node.oldY) * airFactor
            end
            cx = cx + node.x
            cy = cy + node.y
            vCx = vCx + (node.x - node.oldX) / clamped
            vCy = vCy + (node.y - node.oldY) / clamped
            freeCount = freeCount + 1
        end
    end

    -- Rotational deceleration (airDrag / surfaceFriction) & exact angular zero-cutoff around free centroid
    local omega = 0
    if freeCount >= 2 then
        cx = cx / freeCount
        cy = cy / freeCount
        vCx = vCx / freeCount
        vCy = vCy / freeCount

        local inertia = 0
        local angMom = 0
        local maxRSq = 0
        for _, node in ipairs(self.nodes) do
            if (not node.pinned) and (not node.snag) then
                local rx = node.x - cx
                local ry = node.y - cy
                local rSq = rx * rx + ry * ry
                local rvx = (node.x - node.oldX) / clamped - vCx
                local rvy = (node.y - node.oldY) / clamped - vCy
                inertia = inertia + rSq
                angMom = angMom + (rx * rvy - ry * rvx)
                if rSq > maxRSq then
                    maxRSq = rSq
                end
            end
        end

        if inertia > 1e-4 then
            omega = angMom / inertia
            local maxR = math.sqrt(maxRSq)
            if (not clothHeldOrDragged) and (not anyActivePush) and math.abs(omega) > 1e-6 then
                local effAngDrag
                if anySurfaceContact then
                    effAngDrag = (self.angularSurfaceFriction ~= nil) and self.angularSurfaceFriction or math.max(0, self.surfaceFriction or 0)
                else
                    effAngDrag = (self.angularDrag ~= nil) and self.angularDrag or math.max(0, self.airDrag or 0)
                end
                local rotFactor = (effAngDrag > 0) and math.exp(-effAngDrag * clamped) or 1.0
                local nextOmega = omega * rotFactor
                local angStop = (self.angularStopThreshold ~= nil) and self.angularStopThreshold
                    or ((stopVel > 0) and (stopVel / math.max(12, maxR)) or 0)

                if angStop > 0 and (math.abs(nextOmega) <= angStop or (math.abs(nextOmega) * maxR) <= stopVel) then
                    nextOmega = 0
                end

                local dOmega = nextOmega - omega
                if math.abs(dOmega) > 1e-8 then
                    for _, node in ipairs(self.nodes) do
                        if (not node.pinned) and (not node.snag) and (not node._externalPush) and (not node._activeCollisionPush) then
                            local rx = node.x - cx
                            local ry = node.y - cy
                            local dvx = -dOmega * ry
                            local dvy = dOmega * rx
                            node.oldX = node.oldX - dvx * clamped
                            node.oldY = node.oldY - dvy * clamped
                        end
                    end
                    omega = nextOmega
                end
            end
        end
    end

    local maxSpeed = 0
    local allStopped = true

    for _, node in ipairs(self.nodes) do
        if node.pinned or node.snag then
            node.vx = 0
            node.vy = 0
            node.isStopped = (not self.hasMovingSnag)
            if self.hasMovingSnag and node.snag then
                allStopped = false
            end
        else
            local vx = (node.x - node.oldX) / clamped
            local vy = (node.y - node.oldY) / clamped
            local speed = math.sqrt(vx * vx + vy * vy)
            local moveSpeed = math.sqrt((node.x - node._frameStartX) ^ 2 + (node.y - node._frameStartY) ^ 2) / clamped

            if (not clothHeldOrDragged) and (not node._externalPush) and (not node._activeCollisionPush)
                and stopVel > 0 and speed <= stopVel and moveSpeed <= stopVel then
                if not node._contactThisFrame then
                    node.x = node._frameStartX
                    node.y = node._frameStartY
                end
                node.oldX = node.x
                node.oldY = node.y
                node.vx = 0
                node.vy = 0
                node.isStopped = true
            else
                node.vx = vx
                node.vy = vy
                node.isStopped = (speed == 0)
                if speed > maxSpeed then
                    maxSpeed = speed
                end
                if speed > 0 then
                    allStopped = false
                end
            end
        end

        node.safeX = node.x
        node.safeY = node.y
    end

    self.maxNodeSpeed = maxSpeed
    self.angularVelocity = allStopped and 0 or omega
    self.atRest = (not clothHeldOrDragged) and allStopped
end

function Cloth.updateAll(cloths, dt, ctx)
    if not cloths or #cloths == 0 then
        return
    end
    ctx = ctx or {}
    local hand = ctx.hand
    local chosenCloth = nil

    for _, c in ipairs(cloths) do
        if c:isGrabbed() and c:canHandGrab(hand) then
            chosenCloth = c
            break
        end
    end

    if (not chosenCloth) and hand then
        if ctx.interactions and ctx.interactions.pickClothTarget then
            chosenCloth = ctx.interactions:pickClothTarget(hand, cloths)
        else
            local sorted = {}
            for i, c in ipairs(cloths) do
                sorted[i] = c
            end
            table.sort(sorted, function(a, b)
                return (a.zIndex or 0) > (b.zIndex or 0)
            end)
            local cx, cy = hand:getContactPoint()
            for _, c in ipairs(sorted) do
                if c.visible and c:canHandGrab(hand) and c:hitTest(cx, cy, c.grabRadius) then
                    chosenCloth = c
                    break
                end
            end
        end
    end

    for _, c in ipairs(cloths) do
        c:update(dt, {
            hand = hand,
            entity = ctx.entity,
            bodyMesh = ctx.bodyMesh,
            parts = ctx.parts,
            limbs = ctx.limbs,
            canGrab = (c == chosenCloth)
        })
    end
end

function Cloth:ensureMesh(drawable, useWetShader)
    local verts = {}
    local col = self.color
    local a = col[4] or 0.92
    local darkFactor = self.wetDarkenFactor or 0.48

    local function pushVert(n)
        local w = clamp(n.wetness or 0, 0, 1)
        if useWetShader then
            verts[#verts + 1] = { n.x, n.y, n.u, n.v, w, 1, 1, a }
        else
            local shade = clamp(1.0 - w * darkFactor, 0.12, 1.0)
            verts[#verts + 1] = { n.x, n.y, n.u, n.v, shade, shade, shade, a }
        end
    end

    for _, q in ipairs(self.quadLinks) do
        local intact = (not q.topLink.broken)
            and (not q.botLink.broken)
            and (not q.leftLink.broken)
            and (not q.rightLink.broken)
        if intact then
            local tl, tr, bl, br = q.tl, q.tr, q.bl, q.br
            pushVert(tl)
            pushVert(tr)
            pushVert(br)
            pushVert(tl)
            pushVert(br)
            pushVert(bl)
        end
    end

    for _, tri in ipairs(self.triLinks) do
        local intact = (not tri.e1.broken)
            and (not tri.e2.broken)
            and (not tri.e3.broken)
        if intact then
            pushVert(tri.a)
            pushVert(tri.b)
            pushVert(tri.c)
        end
    end

    if #verts < 3 then
        return nil, 0
    end

    if (not self.mesh) or (self.mesh:getVertexCount() ~= #verts) then
        self.mesh = love.graphics.newMesh(VERTEX_FORMAT, verts, "triangles", "stream")
    else
        self.mesh:setVertices(verts)
    end
    self.mesh:setTexture(drawable)
    return self.mesh, #verts
end

function Cloth:draw(debugMode)
    if not self.visible then
        return
    end

    local wetShader = (self.wetShaderEnabled ~= false) and Wetness.getClothDarkenShader() or nil

    if self.useTexture and self.spriteKey then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
            shape = "cloth_fabric",
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local useShaderNow = (wetShader ~= nil)
        local mesh, count = self:ensureMesh(drawable, useShaderNow)
        if mesh and count >= 3 then
            if useShaderNow then
                wetShader:send("uWetDarkenFactor", self.wetDarkenFactor or 0.48)
                wetShader:send("uWetSaturationBoost", self.wetSaturationBoost or 0.18)
                love.graphics.setShader(wetShader)
            end
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(mesh)
            if useShaderNow then
                love.graphics.setShader()
            end
        end
    else
        local col = self.color
        local darkFactor = self.wetDarkenFactor or 0.48
        for _, q in ipairs(self.quadLinks) do
            if (not q.topLink.broken) and (not q.botLink.broken) and (not q.leftLink.broken) and (not q.rightLink.broken) then
                local avgW = ((q.tl.wetness or 0) + (q.tr.wetness or 0) + (q.br.wetness or 0) + (q.bl.wetness or 0)) * 0.25
                local shade = clamp(1.0 - avgW * darkFactor, 0.12, 1.0)
                love.graphics.setColor(col[1] * shade, col[2] * shade, col[3] * shade, col[4] or 0.90)
                love.graphics.polygon("fill", q.tl.x, q.tl.y, q.tr.x, q.tr.y, q.br.x, q.br.y, q.bl.x, q.bl.y)
            end
        end
        for _, tri in ipairs(self.triLinks) do
            if (not tri.e1.broken) and (not tri.e2.broken) and (not tri.e3.broken) then
                local avgW = ((tri.a.wetness or 0) + (tri.b.wetness or 0) + (tri.c.wetness or 0)) / 3
                local shade = clamp(1.0 - avgW * darkFactor, 0.12, 1.0)
                love.graphics.setColor(col[1] * shade, col[2] * shade, col[3] * shade, col[4] or 0.90)
                love.graphics.polygon("fill", tri.a.x, tri.a.y, tri.b.x, tri.b.y, tri.c.x, tri.c.y)
            end
        end
    end

    local linkDark = (self.wetDarkenFactor or 0.48) * 0.85
    if not debugMode then
        local bc = self.borderColor
        local borderAlpha = (type(bc) == "table") and ((bc[4] ~= nil) and bc[4] or 1.0) or 0
        if borderAlpha > 0 then
            love.graphics.setLineWidth(1.3)
            for _, link in ipairs(self.links) do
                if (not link.broken) and link.isBorder then
                    local avgW = ((link.a.wetness or 0) + (link.b.wetness or 0)) * 0.5
                    local shade = clamp(1.0 - avgW * linkDark, 0.16, 1.0)
                    love.graphics.setColor(
                        (bc[1] or 1) * shade,
                        (bc[2] or 1) * shade,
                        (bc[3] or 1) * shade,
                        borderAlpha
                    )
                    love.graphics.line(link.a.x, link.a.y, link.b.x, link.b.y)
                end
            end
        end
    else
        love.graphics.setLineWidth(1.3)
        for _, link in ipairs(self.links) do
            if (not link.broken) and (link.kind == "struct" or link.kind == "border") then
                local tension = clamp((link.strain - 1.0) / 0.65, 0, 1)
                local bc = self.borderColor or { 0.56, 0.84, 1.0, 0.95 }
                if link.collidable then
                    if link.lastContact then
                        love.graphics.setColor(1.0, 0.72, 0.28, 0.96)
                    else
                        love.graphics.setColor(0.36, 0.95, 0.80, 0.85)
                    end
                else
                    local avgW = ((link.a.wetness or 0) + (link.b.wetness or 0)) * 0.5
                    local shade = clamp(1.0 - avgW * linkDark, 0.16, 1.0)
                    love.graphics.setColor(
                        (bc[1] + (1 - bc[1]) * tension) * shade,
                        (bc[2] * (1 - tension * 0.45)) * shade,
                        (bc[3] * (1 - tension * 0.55)) * shade,
                        0.22
                    )
                end
                love.graphics.line(link.a.x, link.a.y, link.b.x, link.b.y)
            end
        end

        for _, node in ipairs(self.nodes) do
            if node.snag then
                love.graphics.setColor(1.0, 0.72, 0.28, 0.92)
                love.graphics.circle("fill", node.x, node.y, 4.5)
                love.graphics.setColor(0.08, 0.10, 0.14, 0.95)
                love.graphics.setLineWidth(1.4)
                love.graphics.circle("line", node.x, node.y, 4.5)
                love.graphics.setColor(1.0, 0.68, 0.24, 0.95)
                love.graphics.circle("line", node.x, node.y, 8)
                love.graphics.print(string.format("snag %.0f%%", clamp(node.snag.effort / node.snag.releaseEffort, 0, 1) * 100),
                    node.x + 8, node.y - 8)
            elseif node == self.grabbedNode then
                love.graphics.setColor(0.36, 0.96, 0.80, 0.95)
                love.graphics.circle("fill", node.x, node.y, 5.5)
            elseif node.pinned then
                love.graphics.setColor(0.38, 0.94, 1.0, 0.95)
                love.graphics.rectangle("fill", node.x - 4, node.y - 4, 8, 8)
                love.graphics.setColor(0.08, 0.10, 0.14, 0.95)
                love.graphics.setLineWidth(1.3)
                love.graphics.rectangle("line", node.x - 4, node.y - 4, 8, 8)
                love.graphics.setColor(0.38, 0.94, 1.0, 0.95)
                love.graphics.circle("line", node.x, node.y, 6.5)
            elseif node.collidable then
                local maxR = node.maxResistance or self.resistance or 0
                local curR = (node.resistance ~= nil) and node.resistance or maxR
                local dmg = (maxR > 1e-5) and clamp(1.0 - curR / maxR, 0, 1) or 0
                if dmg > 0.05 then
                    love.graphics.setColor(1.0, 0.82 * (1.0 - dmg * 0.72), 0.24 * (1.0 - dmg), 0.96)
                    love.graphics.circle("fill", node.x, node.y, 3.6 + dmg * 1.4)
                elseif node.snaggable ~= false then
                    love.graphics.setColor(0.46, 0.92, 1.0, 0.88)
                    love.graphics.circle("fill", node.x, node.y, 3.2)
                else
                    love.graphics.setColor(0.95, 0.92, 0.45, 0.88)
                    love.graphics.circle("fill", node.x, node.y, 3.2)
                end
            else
                local maxR = node.maxResistance or self.resistance or 0
                local curR = (node.resistance ~= nil) and node.resistance or maxR
                local dmg = (maxR > 1e-5) and clamp(1.0 - curR / maxR, 0, 1) or 0
                if dmg > 0.05 then
                    love.graphics.setColor(1.0, 0.76 * (1.0 - dmg * 0.75), 0.22 * (1.0 - dmg), 0.92)
                    love.graphics.circle("fill", node.x, node.y, 2.8 + dmg * 1.6)
                else
                    love.graphics.setColor(0.65, 0.72, 0.84, 0.30)
                    love.graphics.circle("fill", node.x, node.y, 1.8)
                end
            end
        end

        local cx, cy = self:getCentroid()
        local _, minRatio = self:getMinNodeResistance()
        local shapeTag = self.shapeName and (" " .. tostring(self.shapeName)) or ""
        local tag = string.format("%s%s [snag=%d rot=%d res=%d%% v=%.0f]", self.id, shapeTag,
            self.snagCount, self.brokenCount, math.floor(minRatio * 100 + 0.5), self.maxNodeSpeed or 0)
        love.graphics.setColor(0.05, 0.08, 0.12, 0.82)
        love.graphics.rectangle("fill", cx - 114, cy - 10, 228, 16, 4, 4)
        love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
        love.graphics.printf(tag, cx - 114, cy - 9, 228, "center")
    end
end

return Cloth
