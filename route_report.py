"""Print every profession's route (PROF-62) from his saved data: the route overhaul's read-only check.

    python route_report.py                 # every leveled profession
    python route_report.py Engineering     # one

Runs the addon's own engine (Rules/Routes.lua) in a plain Lua on the saved file, as replay.py does.
"""
import sys

import replay

SECONDARY = ('Cooking', 'First Aid')
DATA = ('GuideData.lua', 'NodeData.lua', 'Items.lua', 'NoDisenchant.lua', 'XpFood.lua', 'FarmData.lua',
        'FarmLoops.lua', 'SkinData.lua', 'Recipes.lua')
GAME_DATA = replay.SAVED.parents[4] / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data'


def runtime():
    """A Lua with the addon's core, rules and reference data, his saved file read, RR.setup/RR.ctx defined."""
    lua = replay.core_runtime(strict=False)
    for f in DATA:
        lua.execute(f'assert(loadfile("{(replay.ADDON / "Data" / f).as_posix()}"))("ArthasForever2", NS)')
    feed = GAME_DATA / 'Feed.lua'                   # his live price feed, as the game has it
    if feed.exists():
        lua.execute(f'assert(loadfile("{feed.as_posix()}"))("ArthasForever2", NS)')
    env = replay.load_saved(lua, replay.SAVED)
    setup(lua)
    return lua, env['ArthasForever2DB']


def setup(lua):
    lua.execute('''
    RR = {}
    -- the store and a view, the reference data in full as NS.loadRefs (Game/Boot.lua) adds it in the game
    function RR.setup(db, side)
        side = side or 'A'
        local store = NS.Store.new({facts = db.facts, observed = db.observed or {}}, function() return os.time() end)
        local g = NS.GuideData
        for _, name in ipairs({'npcs', 'prices', 'trainers', 'lessons', 'bags', 'petfood', 'zones', 'places'}) do
            store:addRef('guide.' .. name, g[name] or {}, 'guide')
        end
        local sells = {}
        for npc, list in pairs(g.vendors or {}) do
            local n = g.npcs and g.npcs[npc]
            if n and tostring(n[2]):find(side, 1, true) then
                local z = g.zones and g.zones[n[3]]
                local place = z and {map = z[2], x = n[4] / 100, y = n[5] / 100, zone = z[1]} or nil
                for _, it in ipairs(list) do
                    local id = math.abs(it)
                    sells[id] = sells[id] or {}
                    table.insert(sells[id], {npc = npc, name = n[1], limited = it < 0 or nil, place = place})
                end
            end
        end
        store:addRef('guide.sells', sells, 'guide')
        store:addRef('guide.nodes', NS.NodeData, 'nodes')
        local feed = ArthasForever2Data
        local market
        for k in pairs(feed and feed.prices or {}) do
            if k:find(side == 'H' and ':Horde' or ':Alliance', 1, true) then market = k end
        end
        store:addRef('prices', market and feed.prices[market] or {}, feed and feed.generated)
        local snap = db.snaps and db.snaps[1]
        for name, r in pairs(snap and snap.refs or {}) do
            if not store.refs[name] then store:addRef(name, r.data, r.stamp) end
        end
        return store, store:view(os.time())
    end
    -- a character's context with the planner's holdings, as the game builds it
    function RR.ctx(view, who)
        local plan = NS.Planner.build(view, who)
        local out = {holdingsOf = function(c) return plan.holdings and plan.holdings[c] or {} end}
        return NS.Rules.context(view, who, who, {id = 'route'}, out)
    end
    ''')


def main(argv=None):
    argv = argv if argv is not None else sys.argv[1:]
    only = set(argv)
    lua, db = runtime()
    run = lua.eval('''function(db, only)
        local store, view = RR.setup(db)
        local acct = (db.facts.settings.account or {}).v or {}
        local jobs = {}
        for prof, who in pairs(acct.levelers or {}) do
            if NS.Routes.recipes(prof)[1] then jobs[#jobs + 1] = {prof, who} end
        end
        if acct.cook then jobs[#jobs + 1] = {'Cooking', acct.cook} end
        for c, s in pairs(db.facts.settings or {}) do
            if type(s) == 'table' and s.v and s.v.firstAid == true then jobs[#jobs + 1] = {'First Aid', c} end
        end
        table.sort(jobs, function(a, b) return a[1] .. a[2] < b[1] .. b[2] end)
        local lines = {}
        local function say(x) lines[#lines + 1] = x end
        for _, j in ipairs(jobs) do
            local prof, who = j[1], j[2]
            if not only or only[prof] then
                local ctx = RR.ctx(view, who)
                local ok, r = pcall(NS.Routes.route, ctx, prof, who, 300)
                if not ok then say('== ' .. prof .. ': ERROR ' .. tostring(r))
                elseif r.gathering then say('== ' .. prof .. ': ' .. NS.Planner.short(who) .. ' levels it by gathering (no route)')
                else
                    say(string.format('== %s: %s, skill %s -> %d: parts and lessons %s, back %s, net %s', prof,
                        NS.Planner.short(who), tostring(r.from), r.to, NS.U.money(math.floor(r.spend or 0)),
                        NS.U.money(math.floor(r.back or 0)), (r.gold < 0 and '+' or '') .. NS.U.money(math.floor(math.abs(r.gold)))))
                    if (r.from or 0) < 150 then say('   to 150: parts and lessons ' .. NS.U.money(math.floor(r.spendTo150 or 0))) end
                    local ti, li = 1, 1
                    for _, sg in ipairs(r.segments) do
                        while r.trainings[ti] and r.trainings[ti].at <= sg.from do
                            say(string.format('   at %d: train %s %s (level %d)', r.trainings[ti].at, r.trainings[ti].word, prof, r.trainings[ti].level))
                            ti = ti + 1
                        end
                        local learnt = {}
                        while r.learns[li] and r.learns[li].at <= sg.from do
                            local l = r.learns[li]
                            learnt[#learnt + 1] = string.format('%s (%s %s)', l.name, l.how, NS.U.money(math.floor(l.fee)))
                            li = li + 1
                        end
                        if #learnt > 0 then say('   learn: ' .. table.concat(learnt, ', ')) end
                        local parts = {}
                        for item, n in pairs(sg.parts) do parts[#parts + 1] = string.format('%d %s', math.ceil(n - 1e-6), ctx:name(item)) end
                        table.sort(parts)
                        local cols = {}
                        for c in pairs(sg.colours) do cols[#cols + 1] = c end
                        table.sort(cols)
                        local made = {}
                        for name, n in pairs(sg.made) do
                            if name ~= sg.recipe then made[#made + 1] = string.format('%d %s', math.ceil(n - 1e-6), name) end
                        end
                        table.sort(made)
                        local back = {}
                        for w in pairs(sg.back or {}) do back[#back + 1] = w end
                        table.sort(back)
                        say(string.format('   %3d-%3d  %-30s %4d crafts  %-8s %-13s %s  [%s]%s%s', sg.from, sg.to, sg.recipe,
                            math.ceil(sg.crafts - 1e-6), sg.how, table.concat(cols, '/'), NS.U.money(math.floor(sg.gold)),
                            table.concat(parts, ', '), #made > 0 and ('  makes ' .. table.concat(made, ', ')) or '',
                            #back > 0 and ('  -> ' .. table.concat(back, '/')) or ''))
                    end
                    local items = {}
                    for item, e in pairs(r.sources) do items[#items + 1] = {item = item, e = e} end
                    table.sort(items, function(a, b) return a.e.need * (a.e.cost or 0) > b.e.need * (b.e.cost or 0) end)
                    say('   to have:')
                    for _, x in ipairs(items) do
                        local e = x.e
                        say(string.format('      %-28s need %5d  held %5d  %-7s %s%s%s', ctx:name(x.item), e.need, e.held,
                            tostring(e.how), e.cost and NS.U.money(math.floor(e.cost)) or '?', e.usual and ' usual' or '',
                            e.via and (' (' .. NS.Planner.short(tostring(e.via)) .. ')') or ''))
                    end
                    local sold = {}
                    for item, n in pairs(r.sold or {}) do sold[#sold + 1] = string.format('%d %s', math.ceil(n - 1e-6), ctx:name(item)) end
                    if #sold > 0 then table.sort(sold); say('   sold on confirmed sales: ' .. table.concat(sold, ', ')) end
                    local okW, w = pcall(NS.Routes.watch, ctx, prof, who, 300, r)
                    if okW and w and #w.watch > 0 then
                        local names = {}
                        for _, x in ipairs(w.watch) do names[#names + 1] = string.format('%s (at %d, about %s)', x.name, x.at, NS.U.money(math.floor(x.fee))) end
                        say(string.format('   watch the house for: %s; together they would save %s%s', table.concat(names, ', '),
                            NS.U.money(math.floor(math.max(0, w.saves))), w.further > 0 and string.format(' and reach %d further', w.further) or ''))
                    elseif not okW then say('   watch: ERROR ' .. tostring(w)) end
                    for _, b in ipairs(r.blockers) do say('   BLOCKED' .. (b.at > 0 and (' at ' .. b.at) or '') .. ': ' .. b.why) end
                end
            end
        end
        return table.concat(lines, string.char(10))
    end''')
    tbl = lua.table_from({p: True for p in only}) if only else None
    print(run(db, tbl))
    return 0


if __name__ == '__main__':
    sys.exit(main())
