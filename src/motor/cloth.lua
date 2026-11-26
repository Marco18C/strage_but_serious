local Assets = require("src.assets")

local Cloth = {}
Cloth.__index = Cloth

local SURFACE_EPS = 0.08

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

local function sweepSegmentAgainstCapsule(x0, y0, x1, y1, x1c, y1c, x2c, y2c, R)
    local vx = x2c - x1c
    local vy = y2c - y1c
    local segLen = math.sqrt(vx * vx + vy * vy)
    if segLen <= 1e-5 then
        return sweepSegmentAgainstCircle(x0, y0, x1, y1, x1c, y1c, R)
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

    local hRect, tRect, rNx, rNy = sweepSegmentAgainstAABB(lx0, ly0, lx1, ly1, segLen * 0.5, R)
    if hRect and tRect < bestT then
        bestT = tRect
        bestNx = rNx * ux + rNy * pxAxis
        bestNy = rNx * uy + rNy * pyAxis
        anyHit = true
    end

    local h1, t1, c1Nx, c1Ny = sweepSegmentAgainstCircle(x0, y0, x1, y1, x1c, y1c, R)
    if h1 and t1 < bestT then
        bestT = t1
        bestNx, bestNy = c1Nx, c1Ny
        anyHit = true
    end

    local h2, t2, c2Nx, c2Ny = sweepSegmentAgainstCircle(x0, y0, x1, y1, x2c, y2c, R)
    if h2 and t2 < bestT then
        bestT = t2
        bestNx, bestNy = c2Nx, c2Ny
        anyHit = true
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
                    cols[#cols + 1] = {
                        kind = "capsule",
                        sourceType = "limb",
                        id = limb.id .. "_pivot_" .. tostring(segIdx),
                        segIdx = segIdx,
                        x1 = cap.x1,
                        y1 = cap.y1,
                        x2 = cap.x2,
                        y2 = cap.y2,
                        r = cap.radius,
                        vx = cap.vx or 0,
                        vy = cap.vy or 0,
                        ref = limb
                    }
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
        local cx, cy = closestPointOnSegment(px, py, col.x1, col.y1, col.x2, col.y2)
        local minDist = col.r + radius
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
        return sweepSegmentAgainstCapsule(x0, y0, x1, y1, col.x1, col.y1, col.x2, col.y2, col.r + radius)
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
        local c1x, c1y, tSeg, c2x, c2y = closestPointsBetweenSegments(a.x, a.y, b.x, b.y, col.x1, col.y1, col.x2, col.y2)
        local minDist = col.r + sr
        local dx = c1x - c2x
        local dy = c1y - c2y
        local dSq = dx * dx + dy * dy

        if prevAx then
            local pc1x, pc1y, _, pc2x, pc2y = closestPointsBetweenSegments(prevAx, prevAy, prevBx, prevBy, col.x1, col.y1, col.x2, col.y2)
            local v0x = pc1x - pc2x
            local v0y = pc1y - pc2y
            local v0LenSq = v0x * v0x + v0y * v0y
            if v0LenSq > 1e-6 and (v0x * dx + v0y * dy) < 0 then
                local sweptHit = sweepSegmentAgainstCapsule(pc1x, pc1y, c1x, c1y, col.x1, col.y1, col.x2, col.y2, minDist)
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
    opts = opts or {}
    local cols = math.max(2, opts.cols or 7)
    local rows = math.max(2, opts.rows or 6)
    local width = math.max(24, opts.width or 170)
    local height = math.max(24, opts.height or 120)
    local startX = opts.x or 640
    local startY = opts.y or 300

    local breakable = (opts.breakable == true) or (opts.allowTear == true)

    local self = setmetatable({
        id = opts.id or ("cloth_" .. tostring(math.random(1000, 9999))),
        label = opts.label or opts.id or "Prenda",
        zIndex = opts.zIndex or 13,
        visible = (opts.visible ~= false),

        cols = cols,
        rows = rows,
        width = width,
        height = height,
        spawnX = startX,
        spawnY = startY,

        damping = clamp(opts.damping or 0.95, 0.80, 0.999),
        stiffness = clamp(opts.stiffness or 0.88, 0.10, 1.0),
        elasticity = clamp(opts.elasticity or 0.35, 0.0, 1.0),
        iterations = math.max(1, opts.iterations or 6),
        nodeRadius = math.max(2, opts.nodeRadius or 5),
        segmentRadius = math.max(1, opts.segmentRadius or opts.nodeRadius or 4),
        enableShear = (opts.enableShear ~= false),

        defaultNodeCollision = (opts.defaultNodeCollision ~= false),
        nodeCollisionMap = opts.nodeCollisionMap or nil,
        defaultSegmentCollision = (opts.defaultSegmentCollision == true),
        segmentCollisionMap = opts.segmentCollisionMap or nil,

        breakable = breakable,
        allowTear = breakable,
        tearThreshold = math.max(1.25, opts.tearThreshold or 1.85),
        maxStretchRatio = math.max(1.20, opts.maxStretchFactor or opts.maxStretchRatio or 1.75),
        maxStretchFactor = math.max(1.20, opts.maxStretchFactor or opts.maxStretchRatio or 1.75),

        snagEnabled = (opts.snagEnabled ~= false),
        snagFrictionThreshold = clamp(opts.snagFrictionThreshold or 0.55, 0.05, 1.0),
        snagReleaseEffort = math.max(0.25, opts.snagReleaseEffort or 1.25),
        snagSnapForce = math.max(30, opts.snagSnapForce or 125),
        snagSlipDistance = math.max(8, opts.snagSlipDistance or 26),
        snagCooldown = opts.snagCooldown or 0.45,
        drapeAnchors = opts.drapeAnchors or nil,
        needsDrapeSync = (opts.drapeAnchors ~= nil),

        grabRadius = opts.grabRadius or 40,
        grabMinFingers = math.max(0, opts.grabMinExtendedFingers or opts.grabMinFingers or 1),
        grabMinExtendedFingers = math.max(0, opts.grabMinExtendedFingers or opts.grabMinFingers or 1),
        grabMinContractedFingers = math.max(0, opts.grabMinContractedFingers or opts.grabMinClosedFingers or 1),
        grabRequireContracted = (opts.grabRequireContracted == true),
        grabStrength = clamp(opts.grabStrength or 0.78, 0.1, 1.0),
        reactionForce = opts.reactionForce or 0.42,

        stretchThreshold = opts.stretchThreshold or 1.14,
        slideSpeedThreshold = opts.slideSpeedThreshold or 45,

        spriteKey = opts.spriteKey or nil,
        spriteOpts = opts.spriteOpts or nil,
        useTexture = (opts.useTexture ~= false),
        color = opts.color or { 0.24, 0.44, 0.68, 0.92 },
        borderColor = opts.borderColor or { 0.56, 0.84, 1.0, 0.95 },
        accentColor = opts.accentColor or { 0.45, 0.92, 0.84, 0.92 },

        callbacks = {
            onStretch = opts.onStretch,
            onSlide = opts.onSlide,
            onSnag = opts.onSnag,
            onUnsnag = opts.onUnsnag,
            onTear = opts.onTear,
            onClearBody = opts.onClearBody
        },

        nodes = {},
        links = {},
        quadLinks = {},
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
        globalSnagCooldown = 0,
        drapeSettleTime = 0,
        lastSnagInfo = nil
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
    return self.nodes[self:nodeIndex(col, row)]
end

function Cloth:resolveNodeCollision(col, row, idx)
    local map = self.nodeCollisionMap
    if type(map) == "function" then
        return map(col, row, idx, self.cols, self.rows) == true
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
    return self.defaultNodeCollision == true
end

function Cloth:resolveSegmentCollision(a, b, kind, orientation, linkIdx)
    local map = self.segmentCollisionMap
    if type(map) == "function" then
        return map(a, b, kind, orientation, linkIdx, self.cols, self.rows) == true
    elseif type(map) == "table" then
        if map[linkIdx] ~= nil then
            return map[linkIdx] == true
        end
        local key1 = string.format("%d,%d-%d,%d", a.col, a.row, b.col, b.row)
        local key2 = string.format("%d,%d-%d,%d", b.col, b.row, a.col, a.row)
        if map[key1] ~= nil then return map[key1] == true end
        if map[key2] ~= nil then return map[key2] == true end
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
        local node = self.nodes[col]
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
    local node = (row == nil) and self.nodes[col] or self:getNode(col, row)
    return node ~= nil and node.collidable == true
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

function Cloth:buildGrid()
    self.nodes = {}
    self.links = {}
    self.quadLinks = {}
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

    local left = self.spawnX - self.width * 0.5
    local top = self.spawnY - self.height * 0.5
    local dx = self.width / (self.cols - 1)
    local dy = self.height / (self.rows - 1)

    for r = 1, self.rows do
        for c = 1, self.cols do
            local x = left + (c - 1) * dx
            local y = top + (r - 1) * dy
            local idx = #self.nodes + 1
            self.nodes[idx] = {
                id = idx,
                col = c,
                row = r,
                x = x,
                y = y,
                oldX = x,
                oldY = y,
                safeX = x,
                safeY = y,
                iterX = x,
                iterY = y,
                blocked = false,
                blockNx = 0,
                blockNy = 0,
                u = (c - 1) / (self.cols - 1),
                v = (r - 1) / (self.rows - 1),
                invMass = 1.0,
                pinned = false,
                collidable = self:resolveNodeCollision(c, r, idx),
                snag = nil,
                neighbors = {}
            }
        end
    end

    local function addLink(a, b, kind, orientation)
        local d = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        local linkIdx = #self.links + 1
        local link = {
            id = linkIdx,
            a = a,
            b = b,
            restLength = math.max(1, d),
            kind = kind,
            orientation = orientation,
            collidable = self:resolveSegmentCollision(a, b, kind, orientation, linkIdx),
            lastContact = false,
            broken = false,
            strain = 1.0
        }
        self.links[linkIdx] = link
        if kind == "struct" then
            a.neighbors[#a.neighbors + 1] = b
            b.neighbors[#b.neighbors + 1] = a
        end
        return link
    end

    local hLinks = {}
    local vLinks = {}

    for r = 1, self.rows do
        for c = 1, self.cols do
            local n = self:getNode(c, r)
            if c < self.cols then
                hLinks[self:nodeIndex(c, r)] = addLink(n, self:getNode(c + 1, r), "struct", "h")
            end
            if r < self.rows then
                vLinks[self:nodeIndex(c, r)] = addLink(n, self:getNode(c, r + 1), "struct", "v")
            end
            if self.enableShear then
                if c < self.cols and r < self.rows then
                    addLink(n, self:getNode(c + 1, r + 1), "shear", "d")
                end
                if c > 1 and r < self.rows then
                    addLink(n, self:getNode(c - 1, r + 1), "shear", "d")
                end
            end
        end
    end

    for r = 1, self.rows - 1 do
        for c = 1, self.cols - 1 do
            self.quadLinks[#self.quadLinks + 1] = {
                tl = self:getNode(c, r),
                tr = self:getNode(c + 1, r),
                bl = self:getNode(c, r + 1),
                br = self:getNode(c + 1, r + 1),
                topLink = hLinks[self:nodeIndex(c, r)],
                botLink = hLinks[self:nodeIndex(c, r + 1)],
                leftLink = vLinks[self:nodeIndex(c, r)],
                rightLink = vLinks[self:nodeIndex(c + 1, r)]
            }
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
            local cid = anc.bodyNodeId or ("anchor_" .. tostring(anc.col) .. "_" .. tostring(anc.row))
            if bodyMesh and anc.bodyNodeId and bodyMesh.getNodeWorldPosition then
                ax, ay = bodyMesh:getNodeWorldPosition(anc.bodyNodeId)
            end
            ax = ax + (anc.offsetX or 0)
            ay = ay + (anc.offsetY or 0)
            resolved[#resolved + 1] = {
                anc = anc,
                node = node,
                cid = cid,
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
        local rowStep = self.height / (self.rows - 1)
        if actualSpan > 12 then
            local colSpan = math.max(1, rightA.anc.col - leftA.anc.col)
            for r = 1, self.rows do
                for c = 1, self.cols do
                    local n = self:getNode(c, r)
                    local t = (c - leftA.anc.col) / colSpan
                    local gx = leftA.ax + spanX * t
                    local gy = leftA.ay + spanY * t + (r - 1) * rowStep
                    n.x = gx
                    n.y = gy
                    n.oldX = gx
                    n.oldY = gy
                    n.safeX = gx
                    n.safeY = gy
                    n.iterX = gx
                    n.iterY = gy
                end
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
        local effort = self.snagReleaseEffort * (anc.effortMultiplier or 1.0)
        if self:addSnag(node, item.cid, "body", item.ax, item.ay, effort, anc.nx or 0, anc.ny or -1, true) then
            node.snag.offsetX = anc.offsetX or 0
            node.snag.offsetY = anc.offsetY or 0
        end
    end
end

function Cloth:reset(bodyMesh)
    self:buildGrid()
    if bodyMesh then
        self:applyDrapeAnchors(bodyMesh)
    end
    return self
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
    if not node or node.snag then
        return false
    end
    if (not silent) and (not node.collidable) then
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
    local p = pad or 24
    local minX, maxX = math.huge, -math.huge
    local minY, maxY = math.huge, -math.huge
    for _, n in ipairs(self.nodes) do
        if n.x < minX then minX = n.x end
        if n.x > maxX then maxX = n.x end
        if n.y < minY then minY = n.y end
        if n.y > maxY then maxY = n.y end
    end
    return px >= (minX - p) and px <= (maxX + p) and py >= (minY - p) and py <= (maxY + p)
end

function Cloth:isGrabbed()
    return self.grabbedNode ~= nil
end

function Cloth:isBroken()
    return self.brokenCount > 0
end

function Cloth:getStats()
    return {
        snagCount = self.snagCount,
        brokenCount = self.brokenCount,
        tearCount = self.tearCount,
        maxStrain = self.maxStrain,
        contactCount = self.contactCount,
        clearedBody = self.clearedBody,
        grabbed = (self.grabbedNode ~= nil)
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
    local cx, cy = nil, nil
    if hand and hand:isInContact() then
        cx, cy = hand:getContactPoint()
    end

    for _, node in ipairs(self.nodes) do
        local s = node.snag
        if s then
            s.time = s.time + dt
            updateColliderAnchorForSnag(s, bodyMesh, parts, limbs)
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
        local bestNode = nil
        local bestDistSq = self.grabRadius * self.grabRadius
        for _, node in ipairs(self.nodes) do
            local dSq = (node.x - cx) ^ 2 + (node.y - cy) ^ 2
            if dSq <= bestDistSq then
                bestDistSq = dSq
                bestNode = node
            end
        end
        if bestNode then
            self.grabbedNode = bestNode
            self.grabCluster = {}
            for _, nb in ipairs(bestNode.neighbors) do
                self.grabCluster[#self.grabCluster + 1] = nb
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

    if not n.snag then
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
        if not nb.snag then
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

                if allowTear and self.breakable and (self.drapeSettleTime <= 0) and strain >= self.tearThreshold then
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
    for iter = 1, self.iterations do
        self:solveConstraintPass(iter == 1, false)
        if colliders and #colliders > 0 then
            self:resolveHardNodeCollisions(colliders, false, nil)
            self:resolveHardSegmentCollisions(colliders, false, nil, nil)
        end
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

function Cloth:finalizeContactsAndReactions(dt, bodyMesh, nodeHits, segHits, colliders)
    local contacts = 0
    local maxSlideSpeed = 0
    local slideX, slideY = 0, 0
    local react = self.reactionForce

    for node, rec in pairs(nodeHits) do
        contacts = contacts + 1
        local vx = (node.x - node.oldX) / dt
        local vy = (node.y - node.oldY) / dt
        local col = rec.col
        local nx, ny = rec.nx, rec.ny
        local pen = math.min(rec.pen, 28)

        -- Strip remaining inward normal velocity & project previous position outside collider
        local rvx = vx - (col.vx or 0)
        local rvy = vy - (col.vy or 0)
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

        if col.sourceType == "body" then
            local fric = clamp(1 - (col.snagFriction or 0.3) * 0.28, 0.4, 0.98)
            node.oldX = node.x - (node.x - node.oldX) * fric
            node.oldY = node.y - (node.y - node.oldY) * fric
        elseif col.sourceType == "body_poly" then
            local sf = rec.edge and rec.edge.snagFriction or 0.35
            local fric = clamp(1 - sf * 0.28, 0.4, 0.98)
            node.oldX = node.x - (node.x - node.oldX) * fric
            node.oldY = node.y - (node.y - node.oldY) * fric
        end

        applyBilateralImpulse(col, nx, ny, pen, react, 8, 0.08, rec.edge)

        if self.snagEnabled and (not self.grabbedNode) and (not node.snag) then
            if col.sourceType == "body" then
                if (col.pinCloth or (col.snagFriction or 0) >= self.snagFrictionThreshold) and tangSpeed >= 38 and math.random() < 0.08 then
                    local minDist = col.r + self.nodeRadius
                    if self:addSnag(node, col.id, "body", col.x + nx * minDist, col.y + ny * minDist,
                            self.snagReleaseEffort, nx, ny) then
                        node.snag.offsetX = nx * minDist
                        node.snag.offsetY = ny * minDist
                    end
                end
            elseif col.sourceType == "body_poly" and rec.edge then
                local edge = rec.edge
                if (edge.pinCloth or (edge.snagFriction or 0) >= self.snagFrictionThreshold) and tangSpeed >= 38 and math.random() < 0.08 then
                    local bTarget = ((node.x - edge.a.x) ^ 2 + (node.y - edge.a.y) ^ 2 <= (node.x - edge.b.x) ^ 2 + (node.y - edge.b.y) ^ 2)
                        and edge.a or edge.b
                    if self:addSnag(node, bTarget.id, "body", node.x, node.y, self.snagReleaseEffort, nx, ny) then
                        node.snag.offsetX = node.x - bTarget.x
                        node.snag.offsetY = node.y - bTarget.y
                    end
                end
            elseif col.sourceType == "part" then
                local spd = math.sqrt(vx * vx + vy * vy)
                if spd >= 45 and math.random() < 0.06 then
                    local px, py = col.ref:getWorldPosition()
                    if self:addSnag(node, col.id, "part", node.x, node.y, self.snagReleaseEffort * 0.9, nx, ny) then
                        node.snag.offsetX = node.x - px
                        node.snag.offsetY = node.y - py
                    end
                end
            elseif col.sourceType == "limb" then
                if tangSpeed >= 42 and math.random() < 0.07 then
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
            contacts = contacts + 1
            local col = rec.col
            local pen = math.min(rec.pen, 28)
            local segVx = ((link.a.x - link.a.oldX) + (link.b.x - link.b.oldX)) * 0.5 / dt
            local segVy = ((link.a.y - link.a.oldY) + (link.b.y - link.b.oldY)) * 0.5 / dt
            local rvx = segVx - (col.vx or 0)
            local rvy = segVy - (col.vy or 0)
            local tangSpeed = math.abs(rvx * (-rec.ny) + rvy * rec.nx)
            if tangSpeed > maxSlideSpeed then
                maxSlideSpeed = tangSpeed
                slideX, slideY = rec.hitX, rec.hitY
            end
            applyBilateralImpulse(col, rec.nx, rec.ny, pen, react, 6, 0.05, rec.edge)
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

    for _, node in ipairs(self.nodes) do
        node.blocked = false
        node.blockNx = 0
        node.blockNy = 0
        -- Sweep external displacement (e.g. pullNode) against colliders before Verlet step
        if node.collidable and (not node.pinned) and (not node.snag) then
            if (node.x - node.safeX) ^ 2 + (node.y - node.safeY) ^ 2 > 1e-4 then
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
            local vx = clamp((node.x - node.oldX) * damp, -maxStep, maxStep)
            local vy = clamp((node.y - node.oldY) * damp, -maxStep, maxStep)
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

    local hand = ctx.hand
    local canGrab = (ctx.canGrab ~= false)
    local grabActive, grabX, grabY, grabGrip = self:acquireHandGrab(hand, canGrab)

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

    -- Post-substep finalization: tear breakable over-strained links OR cap unbreakable stretch without pulling into colliders
    if self.breakable and (self.drapeSettleTime <= 0) then
        for _, link in ipairs(self.links) do
            if not link.broken then
                local dx = link.b.x - link.a.x
                local dy = link.b.y - link.a.y
                local strain = math.sqrt(dx * dx + dy * dy) / link.restLength
                link.strain = strain
                if strain >= self.tearThreshold then
                    self:tearLink(link, strain)
                end
            end
        end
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

    self:finalizeContactsAndReactions(clamped, ctx.bodyMesh, nodeHits, segHits, colliders)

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
        node.safeX = node.x
        node.safeY = node.y
    end
end

function Cloth.updateAll(cloths, dt, ctx)
    if not cloths or #cloths == 0 then
        return
    end
    ctx = ctx or {}
    local hand = ctx.hand
    local grabbedIdx = nil

    local sorted = {}
    for i, c in ipairs(cloths) do
        sorted[i] = c
        if c:isGrabbed() then
            grabbedIdx = c
        end
    end
    table.sort(sorted, function(a, b)
        return (a.zIndex or 0) > (b.zIndex or 0)
    end)

    local claimAssigned = (grabbedIdx ~= nil)
    for _, c in ipairs(sorted) do
        local allowGrab = false
        if c == grabbedIdx then
            allowGrab = true
        elseif (not claimAssigned) and c:canHandGrab(hand) then
            local cx, cy = hand:getContactPoint()
            if c:containsPoint(cx, cy, c.grabRadius) then
                allowGrab = true
                claimAssigned = true
            end
        end
        c:update(dt, {
            hand = hand,
            entity = ctx.entity,
            bodyMesh = ctx.bodyMesh,
            parts = ctx.parts,
            limbs = ctx.limbs,
            canGrab = allowGrab
        })
    end
end

function Cloth:ensureMesh(drawable)
    local verts = {}
    local col = self.color
    local a = col[4] or 0.92

    for _, q in ipairs(self.quadLinks) do
        local intact = (not q.topLink.broken)
            and (not q.botLink.broken)
            and (not q.leftLink.broken)
            and (not q.rightLink.broken)
        if intact then
            local tl, tr, bl, br = q.tl, q.tr, q.bl, q.br
            verts[#verts + 1] = { tl.x, tl.y, tl.u, tl.v, 1, 1, 1, a }
            verts[#verts + 1] = { tr.x, tr.y, tr.u, tr.v, 1, 1, 1, a }
            verts[#verts + 1] = { br.x, br.y, br.u, br.v, 1, 1, 1, a }
            verts[#verts + 1] = { tl.x, tl.y, tl.u, tl.v, 1, 1, 1, a }
            verts[#verts + 1] = { br.x, br.y, br.u, br.v, 1, 1, 1, a }
            verts[#verts + 1] = { bl.x, bl.y, bl.u, bl.v, 1, 1, 1, a }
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

    if self.useTexture and self.spriteKey then
        local drawable = Assets.get(self.spriteKey, self.width, self.height, self.spriteOpts or {
            shape = "cloth_fabric",
            bgColor = self.color,
            borderColor = self.borderColor,
            accentColor = self.accentColor
        })
        local mesh, count = self:ensureMesh(drawable)
        if mesh and count >= 3 then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(mesh)
        end
    else
        local col = self.color
        for _, q in ipairs(self.quadLinks) do
            if (not q.topLink.broken) and (not q.botLink.broken) and (not q.leftLink.broken) and (not q.rightLink.broken) then
                love.graphics.setColor(col[1], col[2], col[3], col[4] or 0.90)
                love.graphics.polygon("fill", q.tl.x, q.tl.y, q.tr.x, q.tr.y, q.br.x, q.br.y, q.bl.x, q.bl.y)
            end
        end
    end

    love.graphics.setLineWidth(1.3)
    for _, link in ipairs(self.links) do
        if (not link.broken) and link.kind == "struct" then
            local tension = clamp((link.strain - 1.0) / 0.65, 0, 1)
            local bc = self.borderColor
            if debugMode and link.collidable then
                if link.lastContact then
                    love.graphics.setColor(1.0, 0.72, 0.28, 0.96)
                else
                    love.graphics.setColor(0.36, 0.95, 0.80, 0.85)
                end
            else
                love.graphics.setColor(
                    bc[1] + (1 - bc[1]) * tension,
                    bc[2] * (1 - tension * 0.45),
                    bc[3] * (1 - tension * 0.55),
                    (debugMode and not link.collidable) and 0.22 or (0.35 + tension * 0.50)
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
        end
    end

    if debugMode then
        for _, node in ipairs(self.nodes) do
            if node.snag then
                love.graphics.setColor(1.0, 0.68, 0.24, 0.95)
                love.graphics.circle("line", node.x, node.y, 8)
                love.graphics.print(string.format("snag %.0f%%", clamp(node.snag.effort / node.snag.releaseEffort, 0, 1) * 100),
                    node.x + 8, node.y - 8)
            elseif node == self.grabbedNode then
                love.graphics.setColor(0.36, 0.96, 0.80, 0.95)
                love.graphics.circle("fill", node.x, node.y, 5.5)
            elseif node.collidable then
                love.graphics.setColor(0.46, 0.92, 1.0, 0.88)
                love.graphics.circle("fill", node.x, node.y, 3.2)
            else
                love.graphics.setColor(0.65, 0.72, 0.84, 0.30)
                love.graphics.circle("fill", node.x, node.y, 1.8)
            end
        end

        local cx, cy = self:getCentroid()
        local tag = string.format("%s [brk=%s snag=%d rot=%d]", self.id,
            self.breakable and "SI" or "NO", self.snagCount, self.brokenCount)
        love.graphics.setColor(0.05, 0.08, 0.12, 0.82)
        love.graphics.rectangle("fill", cx - 86, cy - 10, 172, 16, 4, 4)
        love.graphics.setColor(0.92, 0.96, 1.0, 0.95)
        love.graphics.printf(tag, cx - 86, cy - 9, 172, "center")
    end
end

return Cloth
