local SceneNavigator = {}

local returnHandler = nil
local isTransitioningHandler = nil

function SceneNavigator.registerReturnToSelector(fn)
    if type(fn) == "function" or fn == nil then
        returnHandler = fn
    end
end

function SceneNavigator.registerIsTransitioning(fn)
    if type(fn) == "function" or fn == nil then
        isTransitioningHandler = fn
    end
end

function SceneNavigator.returnToSceneSelector(opts)
    if type(returnHandler) ~= "function" then
        return false
    end
    local ok = returnHandler(opts)
    return ok == true
end

function SceneNavigator.isTransitioning()
    if type(isTransitioningHandler) == "function" then
        return isTransitioningHandler() == true
    end
    return false
end

return SceneNavigator
