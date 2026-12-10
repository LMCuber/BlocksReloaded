local engine = {}

engine.ecs = require("src.libs.engine.ssecs")
engine.state = require("src.libs.engine.state")

function engine.preupdate()
    engine.state.transition()
end

return engine