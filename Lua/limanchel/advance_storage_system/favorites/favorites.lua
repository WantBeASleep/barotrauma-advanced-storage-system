---@type favorites.Lib
local favorites = {}

local local_store = require("limanchel.advance_storage_system.favorites.local_store")

---@class favorites.Model
local Model = {}
Model.__index = Model

---Проверяет строковое представление идентификатора типа предмета.
---@param id string
local function check_id(id)
   assert(
      type(id) == "string" and id ~= "" and not id:find("%c"),
      "Недопустимый идентификатор типа предмета"
   )
end

---Строит отсортированный список из множества идентификаторов.
---@param entries table<string, true>
---@return string[]
local function sorted_list(entries)
   local ids = {}
   for id in pairs(entries) do
      ids[#ids + 1] = id
   end
   table.sort(ids)
   return ids
end

function favorites.open()
   local entries, err = local_store.load()
   if not entries then
      return nil, err
   end
   return setmetatable({ entries = entries }, Model)
end

function Model:is_favorite(id)
   check_id(id)
   return self.entries[id] ~= nil
end

function Model:list()
   return sorted_list(self.entries)
end

function Model:set_favorite(id, enabled)
   assert(type(enabled) == "boolean", "Ожидается логический признак избранного")
   if self:is_favorite(id) == enabled then
      return true
   end

   local entries = {}
   for current_id in pairs(self.entries) do
      entries[current_id] = true
   end
   entries[id] = enabled or nil

   local saved, err = local_store.save(sorted_list(entries))
   if not saved then
      return nil, err
   end
   self.entries = entries
   return true
end

return favorites
