-- Rules: the rule interface. A rule lives in its own file under Rules/, named by its RULES.md id,
-- and only SAYS things: what a character wants or keeps, what a spare stack is worth, where an unmet
-- want can come from, and what to remind. Only the planner decides (docs/history/REDESIGN.md, "The shape").
--
--   NS.Rules.add{
--       id = 'BAG-04', title = 'The field kit stays in the bags',
--       wants  = function(ctx) ... ctx:keep{...} ctx:want{...} ctx:remind{...} end,
--       fate   = function(ctx, stack) ... ctx:offer{fate = 'sell', value = 1200, why = '...'} end,
--       source = function(ctx, want)  ... ctx:offer{kind = 'house', cost = 500, why = '...'} end,
--       mailable = function(ctx, want, stack, n) return n end,   -- may another character's spare
--                                                                -- stack go by mail, and how many?
--       claimable = function(ctx, want, stack, n) return n end,  -- may another rule's want take this
--                                                                -- character's own stack, and how many?
--   }
--
-- A rule reads facts only through ctx (never the game), and never changes what it reads.
local _, NS = ...
local U = NS.U
local R = {list = {}, byId = {}}
NS.Rules = R

function R.add(def)
    assert(type(def) == 'table' and type(def.id) == 'string', 'a rule needs an id')
    assert(not R.byId[def.id], 'two rules with the id ' .. def.id)
    assert(def.wants or def.fate or def.source or def.mailable or def.claimable, def.id .. ' says nothing')
    R.byId[def.id] = def
    R.list[#R.list + 1] = def
    table.sort(R.list, function(a, b) return a.id < b.id end)
    return def
end

-- Tests start from a clean book.
function R.reset() R.list = {}; R.byId = {} end

-- The context a rule sees. One per character per phase; the planner fills `out`.
local Ctx = {}
Ctx.__index = Ctx
R.Ctx = Ctx

function R.context(view, char, current, rule, out)
    return setmetatable({view = view, char = char, current = char == current, now = view.now,
        rule = rule, out = out}, Ctx)
end

function Ctx:fact(kind, key) return (self.view:get(kind, key)) end
function Ctx:mine(kind) return (self.view:get(kind, self.char)) end
function Ctx:keys(kind) return self.view:keys(kind) end
function Ctx:ref(name, key) return self.view:ref(name, key) end
function Ctx:observed(id) return self.view:observed(id) end

-- A setting for this character, else the account's, else the default.
function Ctx:setting(name, default)
    local mine = self.view:get('settings', self.char)
    if mine and mine[name] ~= nil then return mine[name] end
    local acct = self.view:get('settings', 'account')
    if acct and acct[name] ~= nil then return acct[name] end
    return default
end

-- What this character holds of an item, at one place or everywhere ('worn', 'bags', 'bank',
-- 'mail', 'transit', or nil for all).
-- OTHER-14 (11-27, his stutter report: plan pieces of 36-48 ms in PROF-70a, FIGHT-04, AH-56, AH-61; replayed on his
-- saved data, the time went to the same lookups asked thousands of times a build): what a character holds, by an index of its holdings list
-- made once for that list.
local heldIndex = setmetatable({}, {__mode = 'k'})
function Ctx:held(item, where)
    local list = self.out.holdingsOf(self.char)
    local idx = heldIndex[list]
    if not idx then
        idx = {}
        for _, h in ipairs(list) do
            local e = idx[h.item]
            if not e then e = {total = 0, at = {}}; idx[h.item] = e end
            e.total = e.total + h.count
            if h.place ~= nil then e.at[h.place] = (e.at[h.place] or 0) + h.count end
        end
        heldIndex[list] = idx
    end
    local e = idx[item]
    if not e then return 0 end
    if where == nil then return e.total end
    return e.at[where] or 0
end

-- What a rule says. `items` is one key or a list of keys any of which counts (pet foods);
-- `tier` is a money-list step (Planner.TIERS); `where` is where it must be ('bags', 'bank',
-- 'worn' or 'any'), or 'stay': kept where it is, never moved.
local function wantOf(self, w, acquire)
    local items = w.items or {w.item}
    if type(items) ~= 'table' then items = {items} end
    assert(#items > 0, self.rule.id .. ': a want without an item')
    assert(NS.Planner.TIER_RANK[w.tier or 'must'], self.rule.id .. ': unknown tier ' .. tostring(w.tier))
    assert((w.count or 1) > 0, self.rule.id .. ': a want of nothing')
    -- Fields a rule adds (equipSlot for a put-on, ...) ride along to the errands' steps.
    local out = {}
    for k, v in pairs(w) do out[k] = v end
    out.item = nil
    out.rule, out.char, out.items, out.count = self.rule.id, w.char or self.char, items, w.count or 1
    out.where, out.tier, out.acquire = w.where or 'any', w.tier or 'must', acquire
    out.why = w.why or self.rule.title
    return out
end
function Ctx:want(w) self.out.want(wantOf(self, w, w.acquire ~= false)) end
function Ctx:keep(w) self.out.want(wantOf(self, w, false)) end

-- A reminder: text (a few words), why, tier, where ('town', 'field' or 'any'), urgent, and any of
-- kind (the errand's kind: 'train', 'repair', 'destroy', ...), place ({kind = 'trainer'|'vendor'|
-- 'bank'|'mailbox'|'house', npc = id}), item, count, stack, cost: all kept for the errands.
function Ctx:remind(r)
    assert(r.text, self.rule.id .. ': a reminder without text')
    local out = {}
    for k, v in pairs(r) do out[k] = v end
    out.rule, out.char = self.rule.id, self.char
    out.id = r.id or r.text
    out.why = r.why or self.rule.title
    out.tier = r.tier or 'must'
    out.where = r.where or 'any'
    self.out.remind(out)
end

-- A fate for a spare stack, or a source for an unmet want, with its worth or cost in copper.
function Ctx:offer(o)
    o.rule = self.rule.id
    o.why = o.why or self.rule.title
    self.out.offer(o)
end
