-- ForeverSquire foundation: Needs (squire/spec/director.md).
-- The one board every module raises its needs on: a module says what it wants, never when it is met. The Director
-- reads the board; nothing polls it.
local _, FS = ...
local Needs = {}
FS.needs = Needs

local board = {}                 -- owner -> key -> need
local URGENCY = {now = true, soon = true, way = true, someday = true}

local function same(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function changed() FS.bus.publish('Needs.changed') end

function Needs.raise(owner, key, need)
    assert(type(key) == 'string' and key ~= '', owner .. ': a need needs a key')
    assert(type(need) == 'table' and type(need.words) == 'string', owner .. ': a need needs words')
    assert(URGENCY[need.urgency], owner .. ': no such urgency: ' .. tostring(need.urgency))
    board[owner] = board[owner] or {}
    if same(board[owner][key], need) then return end
    board[owner][key] = need
    changed()
end

-- One need as it stands on the board, or nothing (read-only: Send debug's readouts).
function Needs.get(owner, key) return board[owner] and board[owner][key] or nil end

function Needs.drop(owner, key)
    if board[owner] and board[owner][key] ~= nil then
        board[owner][key] = nil
        changed()
    end
end

-- Every need shown: those of modules that are ready, each with its owner and key.
function Needs.list()
    local out = {}
    for owner, needs in pairs(board) do
        if FS.state(owner) == 'ready' then
            for key, n in pairs(needs) do out[#out + 1] = {owner = owner, key = key, need = n} end
        end
    end
    table.sort(out, function(a, b) return a.owner .. ':' .. a.key < b.owner .. ':' .. b.key end)
    return out
end

-- A module's state changing changes what is shown.
FS.core:listen('Core.moduleStopped', changed)
FS.core:listen('Core.moduleSwitched', changed)
