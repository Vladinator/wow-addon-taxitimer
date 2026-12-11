---@meta

---How many flights the route to the taxi node is made of, `nil` if the taxi map is not open.
---@param slotIndex number The slot of the taxi node to fly to.
---@return number? numRoutes
function GetNumRoutes(slotIndex) end

---The slot of a taxi node of the route to the taxi node.
---@param slotIndex number The slot of the taxi node to fly to.
---@param routeIndex number Which flight of the route, from 1 to `GetNumRoutes(slotIndex)`.
---@param isSource boolean If it is the taxi node the flight starts from, otherwise the one it ends at.
---@return number? slotIndex
function TaxiGetNodeSlot(slotIndex, routeIndex, isSource) end
