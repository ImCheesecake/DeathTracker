local _, ns = ...
local UI, F, L, KL, FA = ns.UI, ns.Friends, ns.FriendsLink, ns.KillList, ns.FriendsAlerts
local G = {}
ns.Grudge = G

G.DAYS = 7
G.DEATHS = 2         -- one kill is how the game goes; a second one, on you or a friend, makes a grudge
G.AGAIN = 600        -- seconds before the same player warns again
G.SHOWN = 8          -- the display time: held 5 seconds, then Blizzard's 3-second fade
G.POP = 40
G.HORN = { Horde = 8212, Alliance = 8174 }
G.LOOK_AGAIN = 60    -- seconds before a player who killed no one is looked up again

local warned, looked, names = {}, {}, {}
local frame

local function week() return time() - G.DAYS * 86400 end

function G.Since(name) return not KL.Get(name) and week() or nil end

local function listedBy(lists, id)
    for _, f in ipairs(lists.friends) do
        if f.id == id then return true end
    end
end

local function recent(list, since)
    local n = 0
    for _, d in ipairs(list) do
        if d.time >= since then n = n + 1 end
    end
    return n
end

function G.Victims(name)
    local lists, me, weekAgo = KL.Lists(name), ns.CharacterKey(), week()
    local v = { you = {}, alts = {}, friends = {} }
    for _, d in ipairs(ns.Deaths({ player = name, since = G.Since(name), noBattle = true })) do
        table.insert(d.char == me and v.you or v.alts, d)
    end
    for _, rec in ipairs(F.Players()) do
        local list = ns.Deaths({ of = rec.id, player = name, since = not listedBy(lists, rec.id) and weekAgo or nil,
            noBattle = true })
        if #list > 0 then v.friends[#v.friends + 1] = { id = rec.id, deaths = list } end
    end
    table.sort(v.friends, function(a, b) return a.deaths[1].time > b.deaths[1].time end)
    local total, last7 = #v.you + #v.alts, recent(v.you, weekAgo) + recent(v.alts, weekAgo)
    for _, f in ipairs(v.friends) do total, last7 = total + #f.deaths, last7 + recent(f.deaths, weekAgo) end
    v.lists, v.killed, v.grudge = lists, total > 0, last7 >= G.DEATHS
    v.any = v.grudge or lists.any
    return v
end

local function painted(name, class, friendly) return UI.PlayerName(UI.CharName(name), class, friendly) end

local function friendName(f)
    local c = f.id and F.Char(F.Record(f.id), f.deaths[1].name)
    return painted(f.deaths[1].name, f.class or (c and c.class), true)
end
local function ownClass(d) return (ns.db.characters[d.char] or {}).class end
G.Painted = painted

local function friendWord(f) return "your friend " .. friendName(f) end
G.FriendName = friendName

local function oneAlt(alts)
    for _, d in ipairs(alts) do if d.name ~= alts[1].name then return nil end end
    return painted(alts[1].name, ownClass(alts[1]), true)
end

function G.Rows(v, named)
    local parts = {}
    if #v.you > 0 then parts[#parts + 1] = "you " .. UI.Times(#v.you) end
    if #v.alts > 0 then
        parts[#parts + 1] = (named and oneAlt(v.alts) or "your other characters") .. " " .. UI.Times(#v.alts)
    end
    if #v.friends == 1 then
        parts[#parts + 1] = friendWord(v.friends[1]) .. " " .. UI.Times(#v.friends[1].deaths)
    elseif #v.friends > 1 then
        parts[#parts + 1] = ("%d of your friends"):format(#v.friends)
    end
    if #parts == 0 then return {} end
    local rows = { "They killed " .. parts[1] }
    if #parts > 1 then rows[2] = "and " .. UI.AndList({ unpack(parts, 2) }) end
    return rows
end

local function last(d, n)
    return (n == 1 and ", %s in %s" or ", last time %s in %s"):format(UI.Date(d.time), d.zone or "?")
end

local function quoted(note) return UI.Colored(('"%s"'):format(note), UI.COLOR.white) end
local function listOwner(f) return f.who or FA.ClassName(f.id) end

local function since(e) return e.added and e.added > 0 and " since " .. UI.Date(e.added) or "" end

local function grudgeRows(v)
    local rows = G.Rows(v)
    if #rows > 0 then rows[#rows] = rows[#rows] .. "." end
    return rows
end

function G.ListRows(v)
    local l = v.lists
    local e = l.mine or l.friends[1].entry
    local more = l.mine and 0 or #l.friends - 1
    local rows = { ("On %s kill list"):format(l.mine and "your" or listOwner(l.friends[1]) .. "'s")
        .. (more > 0 and (" and %d more %s"):format(more, UI.Plural(more, "friend's", "friends'")) or since(e)) }
    if e.note ~= "" then rows[2] = quoted(e.note) end
    if v.grudge then
        for _, r in ipairs(grudgeRows(v)) do rows[#rows + 1] = r end
    end
    return rows
end

local function listPart(lists)
    local who = {}
    if lists.mine then who[1] = { mine = true, entry = lists.mine } end
    for _, f in ipairs(lists.friends) do who[#who + 1] = { name = listOwner(f), entry = f.entry } end
    local function noted(e) return e.entry.note ~= "" and (': "%s"'):format(e.entry.note) or "" end
    if #who == 1 then
        return ("on %s kill list%s%s"):format(who[1].mine and "your" or who[1].name .. "'s", since(who[1].entry),
            noted(who[1]))
    end
    local each = {}
    for i, e in ipairs(who) do each[i] = (e.mine and "you" or e.name) .. noted(e) end
    return "on the kill lists of " .. UI.AndList(each)
end

-- After a part with its own commas ("you once, last time today in Duskwood"), the last "and" takes one too.
local function andList(parts)
    local text = UI.AndList(parts)
    if #parts > 1 and parts[1]:find(",") then
        text = table.concat(parts, ", ", 1, #parts - 1) .. ", and " .. parts[#parts]
    end
    return text
end

function G.ChatLine(name, v)
    local parts = {}
    if #v.you > 0 then parts[#parts + 1] = "you " .. UI.Times(#v.you) .. last(v.you[1], #v.you) end
    local alts, order = {}, {}
    for _, d in ipairs(v.alts) do
        if not alts[d.name] then order[#order + 1] = d.name end
        alts[d.name] = alts[d.name] or { n = 0, d = d }
        alts[d.name].n = alts[d.name].n + 1
    end
    for _, alt in ipairs(order) do
        local a = alts[alt]
        parts[#parts + 1] = painted(alt, ownClass(a.d), true) .. " " .. UI.Times(a.n) .. (#parts == 0 and last(a.d, a.n) or "")
    end
    local friends = {}
    for _, f in ipairs(v.friends) do
        local first = #parts == 0 and #friends == 0
        friends[#friends + 1] = (#v.friends == 1 and friendWord(f) or friendName(f)) .. " " .. UI.Times(#f.deaths)
            .. (first and last(f.deaths[1], #f.deaths) or "")
    end
    if #friends == 1 then
        parts[#parts + 1] = friends[1]
    elseif #friends > 1 then
        friends[1] = "your friends " .. friends[1]
        parts[#parts + 1] = UI.AndList(friends)
    end
    local killed = #parts > 0 and (" They killed %s."):format(andList(parts)) or ""
    if v.lists and v.lists.any then
        return ("%s is near, %s.%s"):format(name, listPart(v.lists), v.grudge and killed or "")
    end
    return ("%s is near.%s"):format(name, killed)
end

function G.Show(name, v, classFile, madeUp)
    local shown = painted(name, classFile)
    if ns.InBattle() then return UI.Say(G.ChatLine(shown, v)) end
    frame = frame or UI.RaidWarning(G.POP)
    local listed = v.lists and v.lists.any
    local rows = listed and G.ListRows(v) or grudgeRows(v)
    frame:Warn(shown .. " is near.\n" .. table.concat(rows, "\n"), G.SHOWN,
        not madeUp and { name = name, color = UI.ClassColor(classFile) } or nil)
    PlaySound(G.HORN[UnitFactionGroup("player")] or G.HORN.Alliance)
    UI.Say(G.ChatLine(shown, v))
end

local function victimOf(v)
    if #v.you > 0 then return v.you[1].name, #v.you, ownClass(v.you[1]) end
    if #v.alts > 0 then return v.alts[1].name, #v.alts, ownClass(v.alts[1]) end
    local f = v.friends[1]
    local c = f.id and F.Char(F.Record(f.id), f.deaths[1].name)
    return f.deaths[1].name, #f.deaths, f.class or (c and c.class)
end

local function tellFriends(name, v, classFile)
    local victim, n, victimClass = victimOf(v)
    local zone = GetRealZoneText() or ""
    for id in pairs(F.Store().players) do
        if F.Shares(id) and not F.InGroup(id) and L.Online(id) then
            L.SendTo(id, ("K^%s^%s^%s^%s^%d^%s^%s"):format(F.Me(), F.Clean(name), F.Clean(zone), F.Clean(victim), n,
                F.Clean(classFile), F.Clean(victimClass)))
        end
    end
end

function G.Check(name, classFile)
    local now = time()
    if (warned[name] and now - warned[name] < G.AGAIN) or (looked[name] and now - looked[name] < G.LOOK_AGAIN) then
        return
    end
    looked[name] = now
    local v = G.Victims(name)
    if not v.any then return end
    warned[name] = now
    G.Show(name, v, classFile)
    if not ns.InBattle() and v.killed then tellFriends(name, v, classFile) end
end

-- Revenge reads the name here: PARTY_KILL gives only the GUID.
function G.Known(guid) return names[guid] end

local function seen(unit)
    local player, enemy = UnitIsPlayer(unit), UnitCanAttack("player", unit)
    if issecretvalue(player) or issecretvalue(enemy) or not player or not enemy then return end
    local first, surname = UnitName(unit)
    if not first or issecretvalue(first) or issecretvalue(surname) then return end
    local _, classFile = UnitClass(unit)
    local name, guid = NameUtil.GetFullNameWithoutRealm(first, surname), UnitGUID(unit)
    classFile = ns.Readable(classFile)
    if guid and not issecretvalue(guid) then names[guid] = { name = name, class = classFile } end
    if ns.db.settings.grudge then G.Check(name, classFile) end
end

ns.OnEvent("PLAYER_TARGET_CHANGED", function() seen("target") end)
ns.OnEvent("UPDATE_MOUSEOVER_UNIT", function() seen("mouseover") end)
ns.OnEvent("NAME_PLATE_UNIT_ADDED", seen)

function G.FriendLine(name, friend, zone, victim, n, mine)
    local killed = mine > 0 and "you " .. UI.Times(mine) or victim .. " " .. UI.Times(n)
    return ("%s is near %s in %s. They killed %s."):format(name, friend, zone, killed)
end

L.On("K", function(id, p)
    if not ns.db.settings.grudge or not F.Shares(id) then return end
    local name, zone, victim, n = p[3], p[4], p[5], tonumber(p[6]) or 0
    if not name or name == "" then return end
    local mine = #ns.Deaths({ player = name, since = G.Since(name), noBattle = true })
    local k = F.Known(id)
    UI.Say(G.FriendLine(painted(name, p[7] ~= "" and p[7] or nil), painted(k.char or F.Name(id), k.class, true),
        zone ~= "" and zone or "?", painted(victim ~= "" and victim or "?", p[8] ~= "" and p[8] or nil, true), n, mine))
end)

function G.Preview()
    local d = { name = "you", time = time() - 86400, zone = "Duskwood" }
    G.Show("Jugger Stormhammer", { you = { d, d }, alts = {}, friends = {} }, "SHAMAN", true)
end
