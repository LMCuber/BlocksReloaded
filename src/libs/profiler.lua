-- !!! chat gbb code
local profile = require("jit.profile")

local M = {}
local counts = {}
local active = false

local function ensure_parent_dir(path)
  local dir = path:match("^(.*)/[^/]+$")
  if dir and dir ~= "" then
    -- macOS/Linux mkdir -p; safe for local dev profiling
    os.execute(string.format('mkdir -p "%s"', dir:gsub('"', '\\"')))
  end
end

local function on_sample(thread, _, vmstate)
  local stack = profile.dumpstack(thread, "lZ;", -100)
  if stack == "" then return end
  local key = stack .. ";VM:" .. vmstate
  counts[key] = (counts[key] or 0) + 1
end

function M.start(mode)
  if active then return end
  counts = {}
  active = true
  profile.start(mode or "li1", on_sample)
end

function M.stop(path)
  if not active then return end
  profile.stop()
  active = false

  local out_path = path or "out/profile.folded"

  local keys = {}
  for k in pairs(counts) do keys[#keys + 1] = k end
  table.sort(keys)

  local lines = {}
  for _, k in ipairs(keys) do
    lines[#lines + 1] = k .. " " .. counts[k]
  end

  local f, err = io.open(out_path, "w")
  if not f then
    ensure_parent_dir(out_path)
    f, err = io.open(out_path, "w")
  end

  if not f then
    print("Failed to write profile:", err)
    return
  end

  if #lines > 0 then
    f:write(table.concat(lines, "\n"), "\n")
  end
  f:close()
  print("Wrote profile to:", out_path)
end

function M.is_running()
  return active
end

return M