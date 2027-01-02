local TOMBSTONE = {} -- unique sentinel; never collides with user values or `false`

local OrderPreservingDict = {}

OrderPreservingDict.__index = function(self, key)
  local method = OrderPreservingDict[key]
  if method ~= nil then
    return method
  end
  return self:get(key)
end

function OrderPreservingDict.new(opts)
  opts = opts or {}
  return setmetatable({
    _keys = {},          -- array of keys in insertion order (TOMBSTONE = deleted)
    _items = {},         -- parallel array of entries (TOMBSTONE = deleted)
    _index = {},         -- key -> slot index in _keys / _items
    _alive = 0,
    _tombstones = 0,
    _compact_ratio = opts.compact_ratio or 0.5,
  }, OrderPreservingDict)
end

-- Add a new entry under `key`. Returns false, "duplicate" if already present.
function OrderPreservingDict:add(key, entry)
  if key == nil or key == TOMBSTONE then
    return false, "missing_key"
  end
  if self._index[key] ~= nil then
    return false, "duplicate"
  end

  local idx = #self._keys + 1
  self._keys[idx] = key
  self._items[idx] = entry
  self._index[key] = idx
  self._alive = self._alive + 1
  return true
end

-- Insert if new, or replace the entry in place while preserving its position.
function OrderPreservingDict:upsert(key, entry)
  if key == nil or key == TOMBSTONE then
    return false, "missing_key"
  end

  local idx = self._index[key]
  if idx ~= nil then
    self._items[idx] = entry
    return "updated"
  end

  idx = #self._keys + 1
  self._keys[idx] = key
  self._items[idx] = entry
  self._index[key] = idx
  self._alive = self._alive + 1
  return "inserted"
end

-- O(1) lookup by key
function OrderPreservingDict:get(key)
  local idx = self._index[key]
  if idx == nil then
    return nil
  end
  local entry = self._items[idx]
  if entry == TOMBSTONE then
    return nil
  end
  return entry
end

-- O(1) field lookup on a table entry
function OrderPreservingDict:get_field(key, field)
  local entry = self:get(key)
  if type(entry) ~= "table" then
    return nil
  end
  return entry[field]
end

-- O(1) membership check
function OrderPreservingDict:has(key)
  return self._index[key] ~= nil
end

-- Patch non-key fields on a table entry in place
function OrderPreservingDict:patch(key, changes)
  local entry = self:get(key)
  if type(entry) ~= "table" then
    return false, "not_found"
  end
  for k, v in pairs(changes) do
    entry[k] = v
  end
  return true
end

-- Rename a key without changing its position
function OrderPreservingDict:rename(old_key, new_key)
  if old_key == new_key then
    return true
  end
  if new_key == nil or new_key == TOMBSTONE then
    return false, "missing_key"
  end
  local idx = self._index[old_key]
  if idx == nil then
    return false, "not_found"
  end
  if self._index[new_key] ~= nil then
    return false, "duplicate"
  end

  self._keys[idx] = new_key
  self._index[new_key] = idx
  self._index[old_key] = nil
  return true
end

-- O(1) tombstone removal (preserves order of remaining entries)
function OrderPreservingDict:remove(key)
  local idx = self._index[key]
  if idx == nil then
    return false
  end

  self._keys[idx] = TOMBSTONE
  self._items[idx] = TOMBSTONE
  self._index[key] = nil
  self._alive = self._alive - 1
  self._tombstones = self._tombstones + 1

  local n = #self._keys
  if n > 16 and (self._tombstones / n) >= self._compact_ratio then
    self:compact()
  end
  return true
end

-- Rebuild dense arrays and index
function OrderPreservingDict:compact()
  local next_keys = {}
  local next_items = {}
  local next_index = {}

  for i = 1, #self._keys do
    local key = self._keys[i]
    if key ~= TOMBSTONE then
      local idx = #next_keys + 1
      next_keys[idx] = key
      next_items[idx] = self._items[i]
      next_index[key] = idx
    end
  end

  self._keys = next_keys
  self._items = next_items
  self._index = next_index
  self._alive = #next_keys
  self._tombstones = 0
end

-- Stable iterator in insertion order: for key, entry in dict:entries() do
function OrderPreservingDict:entries()
  local keys = self._keys
  local items = self._items
  local n = #keys
  local i = 0

  return function()
    while i < n do
      i = i + 1
      local key = keys[i]
      if key ~= TOMBSTONE then
        return key, items[i]
      end
    end
  end
end

function OrderPreservingDict:len()
  return self._alive
end

return OrderPreservingDict