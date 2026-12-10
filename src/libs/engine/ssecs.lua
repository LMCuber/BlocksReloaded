local ecs = {
    comps = {},
    indices = {},
    counts = {},
    entity_count = 0,

    singletons = {},
}

function ecs.bind_comp(name)
    ecs.comps[name] = {}
    ecs.indices[name] = {}
    ecs.counts[name] = 0
end

function ecs.create()
    ecs.entity_count = ecs.entity_count + 1
    return ecs.entity_count
end

-- function ecs.get_max(...)
--     return 
-- end

function ecs.add(e_id, comp)
    local name = comp._name
    if not name then error("component has no _name attribute") end

    -- save the actual data
    table.insert(ecs.comps[name], comp)

    -- save that this component stores this entity
    table.insert(ecs.indices[name], ecs.entity_count)

    -- increase the count for this specific component
    ecs.counts[name] = ecs.counts[name] + 1
end

return ecs