-- PartyDungeon: JOURNEY-08 (11-27: "6. lenna yes, and when we join party mode, waiting dungeons should take the priority and
-- if either of us need to share those quests share them, if either of us needs to go and get the pre-requistes because
-- they cannot be shared that is what we do first").
--   * Questing together (QUEST-13l), with no dungeon picked (QUEST-10c's Go), the dungeon waiting for him (one of its
--     quests in his log, Game/QuestRoute.lua's pass) at the lowest level is picked by itself: Go's pickups (the
--     prerequisites he lacks) lead, then its trip (QUEST-10g); the quests he can share with her are the share rows
--     (QUEST-13d). Her addon does the same on her side, so what she lacks she fetches.
--   * Picked once a dungeon a party: stopping Go (the menu) is never undone by this.
local _, NS = ...
local G = NS.Game
local PD = {}
NS.PartyDungeon = PD

PD.EVERY = 10
PD.offered = {}
PD.GAP = 3                  -- levels over him a waiting dungeon's best quest may be (ours)

function PD.pick()
    local TG, DR = NS.Together, NS.DungeonRun
    if not (TG and TG.active and TG.active() and DR and DR.current and DR.go) then PD.offered = {}; return nil end
    if DR.current() then return nil end
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local best
    for _, d in ipairs(type(r) == 'table' and r.waiting or {}) do
        if not PD.offered[d.name] and (tonumber(d.best) or 0) <= level + PD.GAP
                and (not best or (d.best or 0) < (best.best or 0)) then
            best = d
        end
    end
    if not best then return nil end
    PD.offered[best.name] = true
    local st = TG.state()
    local who = st and st.name or 'your partner'
    G.say(string.format('Together with %s: %s waits for you both. Its shares and what you lack first, then the run.',
        tostring(who), tostring(best.name)))
    DR.go(best.name)
    return best.name
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(PD.EVERY, function() pcall(PD.pick) end) end
