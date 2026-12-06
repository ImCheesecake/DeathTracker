local _, ns = ...
local F = ns.Friends
local KL = {}
ns.KillList = KL

KL.NOTE = 60
KL.SHARED = 50

local function list()
    ns.db.killList = ns.db.killList or {}
    return ns.db.killList
end

local function share() C_Timer.After(1, ns.FriendsLink.Broadcast) end

function KL.Get(name) return name and list()[name] end

function KL.Add(name, classFile)
    list()[name] = { class = classFile, added = time(), note = "" }
    share()
end

function KL.Remove(name)
    list()[name] = nil
    share()
end

-- A "|" would start an escape code in the raid warning and in chat. A friend's record may hold anything.
function KL.Clean(text)
    text = strtrim(((text or ""):gsub("|", "")))
    local n = 0
    for at in text:gmatch("()[^\128-\191]") do
        n = n + 1
        if n > KL.NOTE then return strtrim(text:sub(1, at - 1)) end
    end
    return text
end

function KL.SetNote(name, note)
    local e = list()[name]
    note = KL.Clean(note)
    if not e or e.note == note then return end
    e.note = note
    share()
end

-- What friends get: the newest KL.SHARED, in name order so the record only changes when the list does.
function KL.Entries()
    local out = {}
    for name, e in pairs(list()) do
        out[#out + 1] = { name = name, class = e.class, added = e.added or 0, note = e.note or "" }
    end
    table.sort(out, function(a, b) return a.added > b.added end)
    for i = #out, KL.SHARED + 1, -1 do out[i] = nil end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Whose lists name this player: yours, and each friend who shares counts, newest first.
function KL.Lists(name)
    local out = { mine = KL.Get(name), friends = {} }
    for _, rec in ipairs(F.Players()) do
        for _, e in ipairs(rec.killList or {}) do
            if e.name == name then out.friends[#out.friends + 1] = { id = rec.id, entry = e } end
        end
    end
    table.sort(out.friends, function(a, b) return a.entry.added > b.entry.added end)
    out.any = out.mine ~= nil or #out.friends > 0
    return out
end
