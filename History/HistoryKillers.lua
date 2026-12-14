local _, ns = ...
local UI = ns.UI
local Shell = ns.HistoryShell
local H = ns.History

local parts
local sortBy, query = "kills", ""
local SORTS = { { text = "Most kills first", value = "kills" }, { text = "Newest kill first", value = "last" },
    { text = "Name, A to Z", value = "name" } }
local TOTALS_HEIGHT, SORT_WIDTH, SEARCH_WIDTH = 50, 140, 130

local function killerMatch(k, player)
    return function(sel)
        if sel.kind ~= "killer" or sel.player ~= player then return false end
        if player then return sel.name == k.name end
        return sel.npc == k.npc
    end
end

local function buildKiller(row)
    UI.RowLines(row)
    row:SetScript("OnClick", function(self)
        if self.item.kind ~= "killer" then return end
        local k, player = self.item.killer, self.item.player
        Shell.ShowDetails({ kind = "killer", player = player, npc = not player and k.npc or nil, name = k.name }, killerMatch(k, player))
    end)
end

local function killerPicked(item)
    local sel = Shell.Selected()
    return sel ~= nil and killerMatch(item.killer, item.player)(sel)
end

local function nameColor(item) return UI.KillerColor(item.player and "player" or "mob", item.killer.classFile) end

local function fillKiller(row, item)
    local k = item.killer
    row.title:SetText(k.name)
    UI.Tint(row.title, nameColor(item))
    row.right:SetText(UI.Count(k.kills, "kill", "kills"))
    local bits = {}
    if item.player and k.class then bits[#bits + 1] = k.race and (k.race .. " " .. k.class) or k.class end
    bits[#bits + 1] = UI.AndList(k.spells)
    bits[#bits + 1] = k.place
    row.line2:SetText(table.concat(bits, ", "))
    row.right2:SetText("last " .. UI.At(k.last, true))
    row.tint = killerPicked(item) and UI.COLOR.selected or item.player and Shell.KillListTint(k.name) or nil
end

local function killerTip(row, item)
    local k, lines = item.killer, {}
    lines[#lines + 1] = Shell.KillerLine(k.deaths[1])
    local f = Shell.Filter()
    if not f.char and not f.name then
        local on = {}
        for _, c in ipairs(H.KillsOn(k.deaths)) do on[#on + 1] = UI.CharName(c.name) .. " " .. c.kills end
        lines[#lines + 1] = UI.TipPair("Kills on", table.concat(on, ", "))
    end
    if k.zone then lines[#lines + 1] = UI.TipPair("Most kills in", k.zone) end
    if item.player then Shell.KillListLines(lines, k.name) end
    UI.Tooltip(row, k.name, nameColor(item), lines,
        killerPicked(item) and "Click to close the details." or ("Click to show how %s kills %s."):format(k.name, Shell.Whom()))
end

local KILLS_SHOWN = 6

local function fastest(deaths)
    local best
    for _, d in ipairs(deaths) do
        local deadIn = H.DeadIn(H.Fight(d))
        if deadIn and (not best or deadIn < best) then best = deadIn end
    end
    return best
end

-- An older Recent event's mob has no NPC id, so it is found by its name.
local function findKiller(sel)
    local f = sel.of and { of = sel.of } or sel.mine and {} or Shell.Filter()
    for _, k in ipairs(sel.player and H.Players(f) or H.Mobs(f)) do
        if (sel.player and k.name == sel.name) or (not sel.player and (sel.npc and k.npc == sel.npc or not sel.npc and k.name == sel.name)) then
            return { killer = k, player = sel.player }
        end
    end
end
Shell.FindKiller = findKiller

local function killerDetails(panel, sel)
    if sel.kind ~= "killer" then return false end
    local item = findKiller(sel)
    if not item then return false end
    local whose = (sel.of or sel.mine) and { of = sel.of, mine = sel.mine } or nil
    local whom = sel.of and ns.Friends.Name(sel.of) or sel.mine and "you" or Shell.Whom()
    local k = item.killer
    if not item.player and k.npc then panel:Model(k.npc) end
    panel:Title(k.name, nameColor(item))
    panel:Line(UI.Join(Shell.KillerLine(k.deaths[1]), k.zone), "white")
    if item.player and not Shell.Theirs(sel) then Shell.KillListControls(panel, k.name, k.classFile, nameColor(item)) end
    local stats = { { "Kills", k.kills } }
    local quick = fastest(k.deaths)
    if quick then stats[#stats + 1] = { k.kills > 1 and "Fastest" or "Dead in", UI.Seconds(quick) } end
    stats[#stats + 1] = { "Last", UI.Capital(UI.Date(k.last)) }
    panel:Stats(stats)
    panel:Label(("How %s %s"):format(item.player and "they hit" or "it hits", whom))
    local isKiller = item.player and function(h) return h.source == k.name end or function(h) return h.npc == k.npc end
    for i, s in ipairs(H.KillerHits(k.deaths, isKiller)) do
        if i > 4 then break end
        panel:Hit({ icon = s.icon, name = s.name, amount = "",
            note = ("%s, biggest %s"):format(UI.Count(s.hits, "hit", "hits"), BreakUpLargeNumbers(s.biggest)) })
    end
    panel:Label(item.player and "Deaths they caused" or "Deaths it caused")
    for i, d in ipairs(k.deaths) do
        if i > KILLS_SHOWN then break end
        Shell.DeathPick(panel, d, whose)
    end
    local focus = { npc = not item.player and k.npc or nil, player = item.player and k.name or nil, text = "deaths to " .. k.name,
        of = sel.of, mine = sel.mine }
    Shell.KillerButton(panel, k.name, item.player, focus)
end

local function buildKillers(content)
    parts = { content = content }
    parts.totals = UI.Totals(content, { { "killers" }, { "kills by mobs" }, { "kills by players" }, { "most kills in" } })
    parts.view = UI.TabbedList(content, { "Mobs", "Players" },
        { killer = { template = "Button", extent = 40, build = buildKiller, fill = fillKiller, tip = killerTip },
            note = { template = "Frame", extent = 30, build = UI.GroupRow, fill = UI.FillNote } }, Shell.Refresh, nil,
        function() return ('No killers match "%s".'):format(query) end, TOTALS_HEIGHT, true)
    parts.tabs, parts.list = parts.view.tabs, parts.view.list
    parts.search = UI.SearchBox(content, SEARCH_WIDTH, function(text)
        if text == query then return end
        query = text
        Shell.Refresh()
    end)
    parts.search:SetPoint("TOPRIGHT", -24, -16 - TOTALS_HEIGHT)
    parts.sort = UI.Dropdown(content, SORT_WIDTH, SORTS, function() return sortBy end, function(value)
        sortBy = value
        Shell.Refresh()
    end)
    parts.sort:SetPoint("RIGHT", parts.search, "LEFT", -12, 0)
    return parts
end

local function killerItems(killers, player)
    local out = {}
    for i, k in ipairs(H.SortKillers(H.MatchKillers(killers, query), sortBy)) do
        out[i] = { kind = "killer", killer = k, player = player }
    end
    return out
end

local function refreshKillers()
    local f = Shell.Filter()
    local mobs, players = H.Mobs(f), H.Players(f)
    local any = parts.view.Show({ mobs, players }, { killerItems(mobs, false), killerItems(players, true) })
    parts.totals.SetShown(any)
    parts.search:SetShown(any)
    parts.sort:SetShown(any)
    if any then
        local t = H.KillerTotals(mobs, players)
        parts.totals.Set({ t.killers, t.mobs, t.players, t.zone or "" })
    end
    return any
end

local function resetKillers()
    if not parts then return end
    sortBy, query = "kills", ""
    parts.search:SetText("")
    parts.sort:GenerateMenu()
end

Shell.AddPage({ key = "killers", title = "Killers", tip = "Who killed you most: mobs and players.",
    every = "every killer",
    empty = { "No killers yet.", "Every mob and player that kills you is listed here.",
        "No killers match the filter.", "The red X on Filter shows every killer again." },
    Build = buildKillers, Refresh = refreshKillers, Details = killerDetails, Closed = resetKillers })
Shell.KillerDetails = killerDetails
