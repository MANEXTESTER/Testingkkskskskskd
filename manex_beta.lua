--// MANEX BETA  —  Auto Put & Break · Auto Take · Item Picker
--// Setup: Learn PLACE + Learn BREAK sekali, Learn DROP sekali (kalau take belum nangkep drop).

local Players  = game:GetService("Players")
local UIS      = game:GetService("UserInputService")
local GuiSvc   = game:GetService("GuiService")
local LP       = Players.LocalPlayer
local PG       = LP:WaitForChild("PlayerGui")
local VIM      = pcall(function() return game:GetService("VirtualInputManager") end) and game:GetService("VirtualInputManager")

local CFG = {
    TILE = 4,
    DROP_KW = { "drop", "pickup", "collect", "loot", "gem", "seed" },  -- nama objek yg dianggap drop
    STAFF_USERIDS  = {},                        -- FILL: {123456}
    STAFF_NAMES    = {},                        -- FILL: {"namamod"} (lowercase)
    STAFF_KEYWORDS = { "admin", "moderator" },
    STAFF_GROUPS   = {},                        -- FILL: {{id = 1234567, minRank = 200}}
    STAFF_ATTRS    = { "Role", "Rank", "Staff" },
}

local S = {
    pnb = false, hits = 3, delay = 0.18, human = true, leave = true,
    fixed = false, sweep = false, sweepR = 2, busy = false,
    mode = "Hybrid", slotBlock = 2, slotFist = 1, tilePx = 0, tapDX = 0, tapDY = 0, tapType = "Mouse",
    offsets = { Vector2.new(1, 0) }, userOff = false,
    item = "default", profiles = {}, place = nil, brk = nil, curItem = nil,
    phase = nil, base = {}, cands = {},
    take = { Gems = false, Seeds = false, Blocks = false },
    names = { Seeds = {}, Blocks = {} },
    range = 30, method = "Both", sent = 0,
}

--// ================= helpers =================
local function hrp()
    local c = LP.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end
local function rnd(x) return math.floor(x + 0.5) end

local function isShown(o)
    local c = o
    while c and c:IsA("GuiObject") do
        if not c.Visible then return false end
        c = c.Parent
    end
    local sg = o:FindFirstAncestorOfClass("ScreenGui")
    return sg == nil or sg.Enabled
end

local function click(o)
    if firesignal then
        for _, sig in ipairs({ "MouseButton1Click", "Activated", "MouseButton1Down", "MouseButton1Up", "TouchTap" }) do
            pcall(function() firesignal(o[sig]) end)
        end
    end
    if VIM and isShown(o) then
        pcall(function()
            local inset = GuiSvc:GetGuiInset()
            local x = o.AbsolutePosition.X + o.AbsoluteSize.X / 2
            local y = o.AbsolutePosition.Y + o.AbsoluteSize.Y / 2 + inset.Y
            VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
            task.wait(0.03)
            VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
        end)
    end
end

--// ================= remote spy + learn =================
local Hook = { nc = false, direct = false }
local Spy, lastCall = {}, {}
local newcc = newcclosure or function(f) return f end
local isCaller = checkcaller or function() return false end

local function desc(v, d)
    d = d or 0
    local t = typeof(v)
    if t == "string" then return '"' .. v:sub(1, 24) .. '"'
    elseif t == "Instance" then return v.Name
    elseif t == "table" then
        if d > 0 then return "{..}" end
        local o, n = {}, 0
        for k, x in pairs(v) do
            n += 1; if n > 4 then o[#o + 1] = ".." break end
            o[#o + 1] = tostring(k) .. "=" .. desc(x, d + 1)
        end
        return "{" .. table.concat(o, ",") .. "}"
    end
    return tostring(v)
end
local function descArgs(args)
    local o = {}
    local n = args.n or #args
    for i = 1, math.min(n, 10) do o[i] = desc(args[i]) end
    return ("[%d] "):format(n) .. table.concat(o, ", ")
end

local function record(self, method, args)
    pcall(function()
        local now = os.clock()
        if lastCall[self] and now - lastCall[self] < 0.003 then return end
        lastCall[self] = now
        local root = hrp()
        local rec = { remote = self, method = method, args = args, ppos = root and root.Position, t = now }
        local key = self:GetFullName()
        local e = Spy[key] or { n = 0 }
        e.n += 1; e.t = now; e.last = descArgs(args); e.name = self.Name; Spy[key] = e
        if S.phase == "base" then S.base[self] = true
        elseif S.phase == "act" and not S.base[self] then S.cands[#S.cands + 1] = rec end
    end)
end

local function installHook()
    if hookmetamethod then
        pcall(function()
            local old
            old = hookmetamethod(game, "__namecall", newcc(function(self, ...)
                local m = getnamecallmethod()
                if (m == "FireServer" or m == "InvokeServer") and typeof(self) == "Instance" then
                    local args = { ... }
                    args.n = select("#", ...)
                    if args[1] == "__mx_test" then Hook.nc = true
                    elseif not isCaller() then record(self, m, args) end
                end
                return old(self, ...)
            end))
        end)
    end
    if hookfunction then
        for _, cls in ipairs({ "RemoteEvent", "UnreliableRemoteEvent", "RemoteFunction" }) do
            pcall(function()
                local inst = Instance.new(cls)
                local fname = cls == "RemoteFunction" and "InvokeServer" or "FireServer"
                local orig
                orig = hookfunction(inst[fname], newcc(function(self, ...)
                    if typeof(self) == "Instance" then
                        local args = { ... }
                        args.n = select("#", ...)
                        if args[1] == "__mx_test2" then Hook.direct = true
                        elseif not isCaller() then record(self, fname, args) end
                    end
                    return orig(self, ...)
                end))
            end)
        end
    end
    local t = Instance.new("RemoteEvent")
    pcall(function() t:FireServer("__mx_test") end)
    pcall(function() t.FireServer(t, "__mx_test2") end)
end

-- koordinat tile di args + kalibrasi ukuran tile
local TILE_TRY = { CFG.TILE, 4, 3, 5, 2, 6, 8, 1, 10 }
local function detectCoord(tpl)
    if not tpl.ppos then return end
    local px, py = tpl.ppos.X, tpl.ppos.Y
    local best
    local function try(kind, i, u, v, extra)
        if type(u) ~= "number" or type(v) ~= "number" then return end
        for _, T in ipairs(TILE_TRY) do
            for _, mode in ipairs({ "grid", "world" }) do
                local tu = mode == "world" and rnd(u / T) or rnd(u)
                local tv = mode == "world" and rnd(v / T) or rnd(v)
                local dx, dy = tu - rnd(px / T), tv - rnd(py / T)
                if math.abs(dx) <= 4 and math.abs(dy) <= 4 then
                    local sc = math.abs(dx) + math.abs(dy)
                    if not best or sc < best.sc then
                        best = { kind = kind, i = i, T = T, mode = mode, dx = dx, dy = dy, sc = sc, extra = extra }
                    end
                end
            end
        end
    end
    for i, v in ipairs(tpl.args) do
        local t = typeof(v)
        if t == "Vector2" or t == "Vector3" then
            try(t == "Vector2" and "v2" or "v3", i, v.X, v.Y)
        elseif t == "number" and type(tpl.args[i + 1]) == "number" then
            try("num", i, v, tpl.args[i + 1])
        elseif t == "table" then
            local kx = v.x ~= nil and "x" or (v.X ~= nil and "X")
            local ky = v.y ~= nil and "y" or (v.Y ~= nil and "Y")
            if kx and ky then try("tbl", i, v[kx], v[ky], { kx = kx, ky = ky }) end
        end
    end
    return best
end

local function describeCoord(c)
    if not c then return "koordinat tidak terdeteksi (arg dipakai apa adanya)" end
    return ("koordinat arg#%d (%s, %s T=%d) offset %d,%d"):format(c.i, c.kind, c.mode, c.T, c.dx, c.dy)
end

local function build(tpl, off)
    local root = hrp(); if not root then return end
    local p = root.Position
    local out = table.clone(tpl.args)
    if S.fixed then return out end          -- replay persis (tile yg dulu kamu learn)
    local c = tpl.coord
    if c then
        local gx, gy = rnd(p.X / c.T), rnd(p.Y / c.T)
        local U, V = gx + off.X, gy + off.Y
        if c.mode == "world" then U, V = U * c.T, V * c.T end
        if c.kind == "v2" then out[c.i] = Vector2.new(U, V)
        elseif c.kind == "v3" then out[c.i] = Vector3.new(U, V, tpl.args[c.i].Z)
        elseif c.kind == "num" then out[c.i] = U; out[c.i + 1] = V
        elseif c.kind == "tbl" then
            local t = table.clone(tpl.args[c.i]); t[c.extra.kx] = U; t[c.extra.ky] = V; out[c.i] = t
        end
        return out
    end
    local gx, gy = rnd(p.X / CFG.TILE), rnd(p.Y / CFG.TILE)
    for i, v in ipairs(tpl.args) do
        local t = typeof(v)
        if t == "Vector2" then out[i] = Vector2.new(gx + off.X, gy + off.Y)
        elseif t == "Vector3" then out[i] = Vector3.new((gx + off.X) * CFG.TILE, (gy + off.Y) * CFG.TILE, v.Z) end
    end
    return out
end

local function send(tpl, off)
    if not tpl then return end
    while S.busy do task.wait(0.03) end
    local a = build(tpl, off); if not a then return end
    local n = a.n or table.maxn(a)
    local ok, err = pcall(function()
        if tpl.method == "FireServer" then tpl.remote:FireServer(unpack(a, 1, n))
        else tpl.remote:InvokeServer(unpack(a, 1, n)) end
    end)
    local key = "[MX] " .. tpl.remote.Name
    local e = Spy[key] or { n = 0 }
    e.n += 1; e.t = os.clock(); e.last = descArgs(a); e.name = key; Spy[key] = e
    S.sent += 1
    if not ok then S.err = tostring(err):sub(1, 60) end
end

installHook()

--// ================= simpan / muat template (tidak perlu learn ulang tiap execute) =================
local HttpService = game:GetService("HttpService")
local FILE = "manex_beta.json"

local function resolvePath(path)
    local cur = game
    for seg in tostring(path):gmatch("[^%.]+") do
        if cur == game then
            local ok, svc = pcall(game.GetService, game, seg)
            cur = ok and svc or game:FindFirstChild(seg)
        else
            cur = cur and cur:FindFirstChild(seg)
        end
        if not cur then return nil end
    end
    return cur
end

local function ser(v)
    local t = typeof(v)
    if t == "Vector2" then return { _t = "v2", x = v.X, y = v.Y }
    elseif t == "Vector3" then return { _t = "v3", x = v.X, y = v.Y, z = v.Z }
    elseif t == "Instance" then return { _t = "inst", p = v:GetFullName() }
    elseif t == "table" then
        local e = {}
        for k, x in pairs(v) do e[#e + 1] = { k = ser(k), v = ser(x) } end
        return { _t = "tbl", e = e }
    elseif t == "nil" then return { _t = "nil" }
    elseif t == "string" or t == "number" or t == "boolean" then return v end
    return { _t = "str", s = tostring(v) }
end
local function deser(v)
    if type(v) ~= "table" then return v end
    local t = v._t
    if t == "v2" then return Vector2.new(v.x, v.y)
    elseif t == "v3" then return Vector3.new(v.x, v.y, v.z)
    elseif t == "inst" then return resolvePath(v.p)
    elseif t == "tbl" then
        local o = {}
        for _, e in ipairs(v.e) do o[deser(e.k)] = deser(e.v) end
        return o
    elseif t == "nil" then return nil
    elseif t == "str" then return v.s end
    return v
end

local function stTpl(tpl)
    if not tpl or not tpl.remote then return nil end
    local a = {}
    local n = tpl.args.n or table.maxn(tpl.args)
    for i = 1, n do a[i] = ser(tpl.args[i]) end
    return { path = tpl.remote:GetFullName(), name = tpl.remote.Name, method = tpl.method, args = a, n = n,
             ppos = tpl.ppos and ser(tpl.ppos), coord = tpl.coord }
end
local function ldTpl(d)
    if not d then return nil end
    local r = resolvePath(d.path)
    if not r then
        for _, x in ipairs(game:GetDescendants()) do
            if x.Name == d.name and (x:IsA("RemoteEvent") or x:IsA("RemoteFunction") or x:IsA("UnreliableRemoteEvent")) then r = x break end
        end
    end
    if not r then return nil end
    local args = {}
    for i, v in ipairs(d.args) do args[i] = deser(v) end
    args.n = d.n or #d.args
    return { remote = r, method = d.method, args = args, ppos = d.ppos and deser(d.ppos), coord = d.coord }
end

local function saveState()
    if not writefile then return end
    pcall(function()
        local prof, offs = {}, {}
        for k, tpl in pairs(S.profiles) do prof[k] = stTpl(tpl) end
        for _, o in ipairs(S.offsets) do offs[#offs + 1] = { o.X, o.Y } end
        writefile(FILE, HttpService:JSONEncode({
            place = stTpl(S.place), brk = stTpl(S.brk), profiles = prof, offsets = offs, userOff = S.userOff,
            hits = S.hits, delay = S.delay, fixed = S.fixed, range = S.range, method = S.method, sweepR = S.sweepR,
        }))
    end)
end

local function loadState()
    if not (isfile and readfile and isfile(FILE)) then return nil end
    local ok, d = pcall(function() return HttpService:JSONDecode(readfile(FILE)) end)
    if not ok or type(d) ~= "table" then return nil end
    pcall(function()
        S.place, S.brk = ldTpl(d.place), ldTpl(d.brk)
        for k, v in pairs(d.profiles or {}) do local t = ldTpl(v); if t then S.profiles[k] = t end end
        if d.offsets and #d.offsets > 0 then
            S.offsets = {}
            for _, o in ipairs(d.offsets) do S.offsets[#S.offsets + 1] = Vector2.new(o[1], o[2]) end
        end
        S.userOff = d.userOff or false
        S.hits = d.hits or S.hits; S.delay = d.delay or S.delay; S.fixed = d.fixed or false
        S.range = d.range or S.range; S.method = d.method or S.method; S.sweepR = d.sweepR or S.sweepR
    end)
    if S.place or S.brk then
        return ("Template dimuat otomatis  |  PLACE: %s  BREAK: %s"):format(S.place and S.place.remote.Name or "-", S.brk and S.brk.remote.Name or "-")
    end
end

--// ================= PnB loop =================
local function jwait(d)
    if S.human then
        d = d * (0.75 + math.random() * 0.7)
        if math.random() < 0.04 then d = d + 0.3 + math.random() * 0.8 end
    end
    task.wait(d)
end

S.say = function() end

--// ================= drop system =================
local dropSet, sigs, info = {}, {}, {}     -- dropSet[carrier]=true | sigs["Class|Name"]=true | info cache
local IGNORE = {
    Attachment = 1, ParticleEmitter = 1, Sound = 1, Beam = 1, Trail = 1, Weld = 1, WeldConstraint = 1,
    Motor6D = 1, Highlight = 1, Script = 1, LocalScript = 1, ModuleScript = 1, UIStroke = 1, UICorner = 1,
    UIGradient = 1, UIListLayout = 1, UIPadding = 1, UIScale = 1, UIGridLayout = 1, Decal = 1, Texture = 1,
}

local function carrierClass(o)
    return o:IsA("BasePart") or o:IsA("Model") or o:IsA("BillboardGui") or o:IsA("SurfaceGui") or o:IsA("GuiObject")
end

local function nameHit(o)
    if sigs[o.ClassName .. "|" .. o.Name] then return true end
    if o:IsA("GuiObject") then return false end   -- elemen UI game (mis. Page_seeds) bukan drop, kecuali hasil Learn DROP
    local n = o.Name:lower()
    for _, k in ipairs(CFG.DROP_KW) do if n:find(k, 1, true) then return true end end
end

local function consider(o)
    if IGNORE[o.ClassName] or not carrierClass(o) or not nameHit(o) then return end
    local ch = LP.Character
    if ch and o:IsDescendantOf(ch) then return end
    local top = o
    while top.Parent and top.Parent ~= workspace and top.Parent ~= PG and carrierClass(top.Parent) and nameHit(top.Parent) do
        top = top.Parent
    end
    dropSet[top] = true
end

local function repopulate()
    table.clear(dropSet); table.clear(info)
    task.spawn(function()
        local n = 0
        for _, root in ipairs({ workspace, PG }) do
            for _, o in ipairs(root:GetDescendants()) do
                n += 1; if n % 600 == 0 then task.wait() end
                consider(o)
            end
        end
    end)
end
workspace.DescendantAdded:Connect(consider)
PG.DescendantAdded:Connect(consider)
repopulate()

local function dropPos(o)
    if o:IsA("BasePart") then return o.Position end
    if o:IsA("Model") then
        local ok, cf = pcall(o.GetPivot, o)
        if ok then return cf.Position end
    end
    if o:IsA("BillboardGui") or o:IsA("SurfaceGui") then
        local a = o.Adornee or o.Parent
        if a and a:IsA("BasePart") then return a.Position end
        if a and a:IsA("Attachment") then return a.WorldPosition end
    end
    local p = o:FindFirstAncestorWhichIsA("BasePart")
    if p then return p.Position end
end

local function attrStr(o)
    local t = {}
    for k, v in pairs(o:GetAttributes()) do t[#t + 1] = k .. ":" .. tostring(v) end
    return table.concat(t, " ")
end

local function dropName(o)
    for _, k in ipairs({ "ItemName", "Item", "DisplayName", "Name", "name", "ItemId", "Id", "id" }) do
        local v = o:GetAttribute(k); if v ~= nil then return tostring(v) end
    end
    local n = 0
    for _, d in ipairs(o:GetDescendants()) do
        n += 1; if n > 40 then break end
        if d:IsA("StringValue") and d.Name:lower():find("name") then return d.Value end
        if d:IsA("TextLabel") and d.Text ~= "" and not d.Text:match("^x?%d+$") then return d.Text end
    end
    return o.Name
end

local function getInfo(o)
    local e = info[o]
    if e and os.clock() - e.t < 2.5 then return e end
    local nm = dropName(o)
    local blob = (o.Name .. " " .. nm .. " " .. attrStr(o)):lower()
    local cat = blob:find("gem", 1, true) and "Gems" or (blob:find("seed", 1, true) and "Seeds" or "Blocks")
    e = { cat = cat, name = nm, t = os.clock() }
    info[o] = e
    return e
end

local recent = {}
local function take(o, pos, root)
    local cd = o:FindFirstChildWhichIsA("ClickDetector", true)
    if cd and fireclickdetector then pcall(fireclickdetector, cd) end
    local pp = o:FindFirstChildWhichIsA("ProximityPrompt", true)
    if pp and fireproximityprompt then pcall(fireproximityprompt, pp) end
    if o:IsA("GuiObject") then click(o) return end
    local part = (o:IsA("BasePart") and o) or o:FindFirstChildWhichIsA("BasePart", true)
        or ((o:IsA("BillboardGui") or o:IsA("SurfaceGui")) and (o.Adornee or o.Parent))
    local m = S.method
    if (m == "Touch" or m == "Both") and part and part:IsA("BasePart") and firetouchinterest then
        pcall(function() firetouchinterest(root, part, 0); firetouchinterest(root, part, 1) end)
    end
    if m == "Teleport" or m == "Both" or not firetouchinterest then
        S.busy = true
        local back = root.CFrame
        root.CFrame = CFrame.new(pos.X, pos.Y, back.Position.Z) * back.Rotation
        task.wait(0.1)
        root.CFrame = back
        S.busy = false
    end
end

task.spawn(function()
    while true do
        task.wait(S.human and (0.3 + math.random() * 0.3) or 0.25)
        local root = hrp()
        if root and (S.take.Gems or S.take.Seeds or S.take.Blocks) then
            local snap = {}
            for o in pairs(dropSet) do snap[#snap + 1] = o end
            for _, o in ipairs(snap) do
                if not o:IsDescendantOf(game) then
                    dropSet[o] = nil; info[o] = nil
                else
                    local inf = getInfo(o)
                    if S.take[inf.cat] then
                        local sel = S.names[inf.cat]
                        if not sel or next(sel) == nil or sel[inf.name] then
                            local pos = dropPos(o)
                            if pos and (pos - root.Position).Magnitude <= S.range
                               and (not recent[o] or os.clock() - recent[o] > 1.5) then
                                recent[o] = os.clock()
                                take(o, pos, root)
                                task.wait(0.06)
                            end
                        end
                    end
                end
            end
        end
    end
end)

-- sweep collect: gerak singkat ke tile sekitar (server ambil drop dari posisi), tanpa filter jenis
task.spawn(function()
    while true do
        task.wait(S.human and (2.2 + math.random() * 1.6) or 2.2)
        local root = hrp()
        if S.sweep and root then
            S.busy = true
            local back = root.CFrame
            local Tt = (S.place and S.place.coord and S.place.coord.T) or CFG.TILE
            local pts = {}
            for _, o in ipairs(S.offsets) do pts[#pts + 1] = Vector3.new(o.X * Tt, o.Y * Tt, 0) end
            for d = -S.sweepR, S.sweepR do if d ~= 0 then pts[#pts + 1] = Vector3.new(d * Tt, 0, 0) end end
            for _, v in ipairs(pts) do
                if not S.sweep then break end
                root.CFrame = back + v
                task.wait(0.12)
            end
            root.CFrame = back
            S.busy = false
        end
    end
end)

-- learn drop: objek baru yg muncul (workspace / PlayerGui) setelah kamu break block
local function learnDrop(onStatus, onDone)
    if S.dropLearn then return end
    S.dropLearn = true
    local phase, noise, news, conns = "base", {}, {}, {}
    local function onAdd(o)
        if IGNORE[o.ClassName] then return end
        local ch = LP.Character
        if ch and o:IsDescendantOf(ch) then return end
        local key = o.ClassName .. "|" .. o.Name
        if phase == "base" then noise[key] = true
        elseif phase == "act" and not noise[key] then
            local e = news[key] or { n = 0, class = o.ClassName, name = o.Name, carrier = carrierClass(o) }
            e.n += 1; news[key] = e
        end
    end
    conns[1] = workspace.DescendantAdded:Connect(onAdd)
    conns[2] = PG.DescendantAdded:Connect(onAdd)
    task.spawn(function()
        for i = 15, 1, -1 do onStatus(("Diam dulu... %.1f"):format(i / 10)); task.wait(0.1) end
        phase = "act"
        for i = 6, 1, -1 do onStatus(("SEKARANG break 1 block! (%d)"):format(i)); task.wait(1) end
        phase = nil
        for _, c in ipairs(conns) do c:Disconnect() end
        S.dropLearn = nil
        local list = {}
        for key, e in pairs(news) do if e.carrier and e.n <= 12 then list[#list + 1] = { key = key, e = e } end end
        table.sort(list, function(a, b) return a.e.n > b.e.n end)
        onDone(list)
    end)
end

--// ================= staff watcher =================
local staffIds, staffNames = {}, {}
for _, v in ipairs(CFG.STAFF_USERIDS) do staffIds[v] = true end
for _, v in ipairs(CFG.STAFF_NAMES) do staffNames[v:lower()] = true end

local function leaveNow(p, why)
    S.pnb = false
    for k in pairs(S.take) do S.take[k] = false end
    pcall(function() LP:Kick("Staff terdeteksi: " .. p.Name .. " (" .. why .. ")") end)
end

local function checkStaff(p)
    if p == LP or not S.leave then return end
    if staffIds[p.UserId] then return leaveNow(p, "id") end
    local n, d = p.Name:lower(), p.DisplayName:lower()
    if staffNames[n] then return leaveNow(p, "name") end
    for _, k in ipairs(CFG.STAFF_KEYWORDS) do
        if n:find(k, 1, true) or d:find(k, 1, true) then return leaveNow(p, "keyword") end
    end
    for _, a in ipairs(CFG.STAFF_ATTRS) do
        local v = p:GetAttribute(a)
        if v ~= nil and v ~= "" and v ~= 0 and v ~= false and tostring(v):lower() ~= "player" then
            return leaveNow(p, "attr " .. a)
        end
    end
    for _, g in ipairs(CFG.STAFF_GROUPS) do
        task.spawn(function()
            local ok, rank = pcall(p.GetRankInGroup, p, g.id)
            if ok and rank >= g.minRank then leaveNow(p, "group") end
        end)
    end
end
Players.PlayerAdded:Connect(checkStaff)
for _, p in ipairs(Players:GetPlayers()) do checkStaff(p) end
task.spawn(function()
    while task.wait(5) do
        if S.leave then for _, p in ipairs(Players:GetPlayers()) do checkStaff(p) end end
    end
end)

--// ================= backpack picker core =================
local BAD = { "border", "frame", "stroke", "outline", "background", "bg", "rarity", "select", "highlight",
              "glow", "shadow", "lock", "empty", "bracket", "corner", "cursor", "overlay" }
local function badName(n)
    n = n:lower()
    for _, b in ipairs(BAD) do if n:find(b, 1, true) then return true end end
end
local function imgKey(d) return d.Image .. "|" .. tostring(d.ImageRectOffset) end

local function slotInfo(f, freq)
    local imgs, count, label = {}, nil, nil
    local function visit(d)
        if d:IsA("ImageLabel") or d:IsA("ImageButton") then
            if d.Image ~= "" then imgs[#imgs + 1] = d end
        elseif d:IsA("TextLabel") or d:IsA("TextButton") then
            local t = d.Text
            if t ~= "" then
                if t:match("^x?%d+$") then count = count or (t:gsub("^x", "")) else label = label or t end
            end
        end
    end
    visit(f)
    for _, d in ipairs(f:GetDescendants()) do visit(d) end
    local icon, bf, br, ba
    local fa = math.max(f.AbsoluteSize.X * f.AbsoluteSize.Y, 1)
    for _, d in ipairs(imgs) do
        if d == f or not badName(d.Name) then
            local fq = freq and freq[imgKey(d)] or 1
            local area = d.AbsoluteSize.X * d.AbsoluteSize.Y
            local inset = (area / fa) < 0.9 and 0 or 1
            if not icon or fq < bf or (fq == bf and (inset < br or (inset == br and area > ba))) then
                icon, bf, br, ba = d, fq, inset, area
            end
        end
    end
    return icon, count, label, bf
end

local function makeFreq(slots)
    local freq = {}
    for _, o in ipairs(slots) do
        local seen = {}
        local function add(d)
            if (d:IsA("ImageLabel") or d:IsA("ImageButton")) and d.Image ~= "" then
                local k = imgKey(d)
                if not seen[k] then seen[k] = true; freq[k] = (freq[k] or 0) + 1 end
            end
        end
        add(o)
        for _, d in ipairs(o:GetDescendants()) do add(d) end
    end
    return freq
end

local GENERIC = { slot = true, item = true, frame = true, imagebutton = true, textbutton = true, template = true }

local function backpackRoot()
    for _, d in ipairs(PG:GetDescendants()) do
        local hit
        if d:IsA("TextBox") then
            hit = (d.PlaceholderText or ""):lower():find("backpack", 1, true) or d.Text:lower():find("backpack", 1, true)
        elseif d:IsA("TextLabel") or d:IsA("TextButton") then
            hit = d.Text:lower():find("sort: backpack", 1, true)
        end
        if hit and isShown(d) then
            local c = d.Parent
            for _ = 1, 10 do
                if not c or c == PG then break end
                for _, x in ipairs(c:GetDescendants()) do
                    if (x:IsA("TextLabel") or x:IsA("TextButton")) and x.Text:upper() == "TRASH" then return c end
                end
                c = c.Parent
            end
        end
    end
end

local function findSlots(root, minN)
    local groups, out, n = {}, {}, 0
    for _, o in ipairs((root or PG):GetDescendants()) do
        n += 1; if n % 400 == 0 then task.wait() end
        if o:IsA("GuiObject") and not o:IsA("ScrollingFrame") and o.Visible
           and o.AbsoluteSize.X >= 20 and o.AbsoluteSize.X <= 160 and o.Parent then
            if slotInfo(o) then
                local g = groups[o.Parent] or {}
                g[#g + 1] = o; groups[o.Parent] = g
            end
        end
    end
    for _, g in pairs(groups) do
        if #g >= minN and isShown(g[1]) then for _, o in ipairs(g) do out[#out + 1] = o end end
    end
    return out
end

local function toItem(o, freq)
    if o.Name:lower():find("empty", 1, true) then return end
    local icon, count, label, fq = slotInfo(o, freq)
    if not icon or (freq and fq and fq >= 3) then return end
    local id = icon.Image:match("%d+") or icon.Image
    local nm = label
    if not nm then
        for k, v in pairs(o:GetAttributes()) do
            if type(v) == "string" and tostring(k):lower():find("name") then nm = v break end
        end
    end
    local ln = o.Name:lower()
    if not nm and not GENERIC[ln] and not ln:match("^%d+$") and not ln:match("^item_?%d*$") then nm = o.Name end
    nm = nm or ("#" .. tostring(id):sub(-4))
    return {
        key = icon.Image .. "|" .. tostring(icon.ImageRectOffset), name = nm, count = count,
        image = icon.Image, rectOff = icon.ImageRectOffset, rectSize = icon.ImageRectSize,
    }
end

local function findTabs(root)
    if not root then return end
    for _, d in ipairs(root:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text == "All" then
            local btn = d:IsA("GuiButton") and d or d:FindFirstAncestorWhichIsA("GuiButton")
            if btn and btn.Parent then
                local tabs = {}
                for _, sib in ipairs(btn.Parent:GetChildren()) do
                    if sib:IsA("GuiButton") and isShown(sib) then
                        local t = sib:IsA("TextButton") and sib.Text or ""
                        if t == "" then
                            for _, x in ipairs(sib:GetDescendants()) do
                                if x:IsA("TextLabel") and x.Text ~= "" then t = x.Text break end
                            end
                        end
                        if t ~= "" then tabs[#tabs + 1] = { name = t, btn = sib } end
                    end
                end
                if #tabs >= 2 then return tabs end
            end
        end
    end
end

local catalog, catOrder = {}, {}

local function selectItem(it)
    local all = findSlots(nil, 3)
    local f1 = makeFreq(all)
    for _, o in ipairs(all) do
        local x = toItem(o, f1)
        if x and x.key == it.key then click(o) return true end
    end
    local root = backpackRoot()
    if root then
        local tabs = findTabs(root)
        if tabs and it.cat then
            for _, t in ipairs(tabs) do if t.name == it.cat then click(t.btn) task.wait(0.25) break end end
        end
        local sl = findSlots(root, 5)
        local f2 = makeFreq(sl)
        for _, o in ipairs(sl) do
            local x = toItem(o, f2)
            if x and x.key == it.key then click(o) return true end
        end
    end
    return false
end

local function isPunch(it)
    local n = it.name:lower()
    return n:find("fist", 1, true) or n:find("punch", 1, true)
end

local function scanBackpack()
    local root = backpackRoot()
    if not root then error("Backpack belum terbuka. Buka backpack dulu.", 0) end
    catalog, catOrder = {}, {}
    local function add(cat, o, freq)
        local it = toItem(o, freq); if not it or isPunch(it) then return end
        it.cat = cat
        catalog[cat] = catalog[cat] or {}
        for _, e in ipairs(catalog[cat]) do if e.key == it.key then return end end
        table.insert(catalog[cat], it)
    end
    local tabs = findTabs(root)
    if tabs then
        for _, t in ipairs(tabs) do
            click(t.btn); task.wait(0.3)
            catOrder[#catOrder + 1] = t.name
            local sl = findSlots(root, 5)
            local fr = makeFreq(sl)
            for _, o in ipairs(sl) do add(t.name, o, fr) end
        end
        click(tabs[1].btn)
    else
        catOrder[1] = "All"
        local sl = findSlots(root, 5)
        local fr = makeFreq(sl)
        for _, o in ipairs(sl) do add("All", o, fr) end
    end
    local n = 0
    for _, l in pairs(catalog) do n += #l end
    return n, tabs ~= nil
end

--// ================= tap mode: pakai input game sendiri (client ikut update, tidak "hantu") =================
local function tileScreenPos(off)
    local root = hrp(); if not root then return end
    local c = workspace.CurrentCamera; if not c then return end
    local vp = c.ViewportSize
    if S.tilePx > 0 then
        return Vector2.new(vp.X / 2 + off.X * S.tilePx + S.tapDX, vp.Y / 2 - off.Y * S.tilePx + S.tapDY)
    end
    local Tt = (S.place and S.place.coord and S.place.coord.T) or CFG.TILE
    local p, vis = c:WorldToScreenPoint(root.Position + Vector3.new(off.X * Tt, off.Y * Tt, 0))
    if not vis then return end
    return Vector2.new(p.X + S.tapDX, p.Y + S.tapDY)
end

local function tapAt(pt)
    if not VIM then return false end
    if S.marker then S.marker(pt) end
    pcall(function()
        if S.tapType == "Touch" and VIM.SendTouchEvent then
            VIM:SendTouchEvent(7, 0, pt.X, pt.Y)
            task.wait(0.04)
            VIM:SendTouchEvent(7, 2, pt.X, pt.Y)
        else
            VIM:SendMouseButtonEvent(pt.X, pt.Y, 0, true, game, 0)
            task.wait(0.04)
            VIM:SendMouseButtonEvent(pt.X, pt.Y, 0, false, game, 0)
        end
    end)
    return true
end

-- hotbar = grup slot paling bawah (3-8 slot), urut dari kiri
local function hotbarSlots()
    local groups, n = {}, 0
    for _, o in ipairs(PG:GetDescendants()) do
        n += 1; if n % 500 == 0 then task.wait() end
        if o:IsA("GuiObject") and not o:IsA("ScrollingFrame") and o.Visible and o.Parent
           and o.AbsoluteSize.X >= 30 and o.AbsoluteSize.X <= 170 and slotInfo(o) then
            local g = groups[o.Parent] or {}
            g[#g + 1] = o; groups[o.Parent] = g
        end
    end
    local best, bestY
    for par, g in pairs(groups) do
        if #g >= 3 and #g <= 8 and isShown(g[1]) then
            local y = par.AbsolutePosition.Y
            if not best or y > bestY then best, bestY = g, y end
        end
    end
    if best then table.sort(best, function(a, b) return a.AbsolutePosition.X < b.AbsolutePosition.X end) end
    return best
end

local function selSlot(i)
    local h = S.hot
    if h then for _, o in ipairs(h) do if not o.Parent then h = nil break end end end
    if not h then h = hotbarSlots(); S.hot = h end
    local o = h and h[i]
    if not o then S.err = "hotbar tidak ketemu"; return false end
    click(o); task.wait(0.12)
    return true
end

task.spawn(function()
    local cycles = 0
    while task.wait() do
        if S.pnb then
            local mode = S.mode
            local ok = (mode == "Remote" and S.place and S.brk) or (mode == "Hybrid" and S.brk) or (mode == "Tap")
            if not ok then
                task.wait(0.4)
            else
                for _, off in ipairs(S.offsets) do
                    if not S.pnb then break end
                    if mode == "Remote" then
                        send(S.place, off)
                        jwait(S.delay)
                        for _ = 1, S.hits do
                            if not S.pnb then break end
                            send(S.brk, off); jwait(S.delay)
                        end
                    else
                        local pt = tileScreenPos(off)
                        if not pt then S.err = "tile di luar layar"; task.wait(0.5) break end
                        selSlot(S.slotBlock)
                        tapAt(pt); S.sent += 1
                        jwait(S.delay + 0.08)
                        if mode == "Tap" then
                            selSlot(S.slotFist)
                            for _ = 1, S.hits do
                                if not S.pnb then break end
                                tapAt(pt); S.sent += 1; jwait(S.delay)
                            end
                        else
                            for _ = 1, S.hits do
                                if not S.pnb then break end
                                send(S.brk, off); jwait(S.delay)
                            end
                        end
                    end
                end
                cycles += 1
                if S.human and cycles % math.random(25, 45) == 0 then task.wait(1.5 + math.random() * 3) end
            end
        end
    end
end)

local loadedMsg = loadState()

--// ================= UI: MANEX BETA =================
local parentGui = (gethui and gethui()) or game:GetService("CoreGui")
pcall(function() parentGui:FindFirstChild("MANEX_BETA"):Destroy() end)

local T = {
    bg = Color3.fromRGB(14, 15, 22), card = Color3.fromRGB(24, 26, 38), card2 = Color3.fromRGB(34, 37, 54),
    acc = Color3.fromRGB(124, 92, 255), acc2 = Color3.fromRGB(56, 189, 248),
    on = Color3.fromRGB(52, 211, 153), danger = Color3.fromRGB(239, 68, 90),
    txt = Color3.fromRGB(240, 242, 250), dim = Color3.fromRGB(128, 134, 160),
}
local FONT, FONTB = Enum.Font.Gotham, Enum.Font.GothamBold

local function mk(cls, props, kids)
    local i = Instance.new(cls)
    for k, v in pairs(props) do i[k] = v end
    for _, k in ipairs(kids or {}) do k.Parent = i end
    return i
end
local function corner(r) return mk("UICorner", { CornerRadius = UDim.new(0, r or 10) }) end
local function pad(l, t, r, b)
    return mk("UIPadding", { PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t), PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t) })
end
local function grad(a, b)
    return mk("UIGradient", { Color = ColorSequence.new(a, b), Rotation = 30 })
end

local gui = mk("ScreenGui", { Name = "MANEX_BETA", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true, Parent = parentGui })
local uiScale = mk("UIScale", { Scale = 1 })

local main = mk("Frame", {
    Size = UDim2.fromOffset(330, 250), Position = UDim2.fromOffset(12, 56), BackgroundColor3 = T.bg, Parent = gui,
}, { corner(14), mk("UIStroke", { Color = T.acc, Thickness = 1.4, Transparency = 0.35 }), uiScale })

-- header
local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = T.card, Parent = main }, { corner(14) })
mk("Frame", { Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 1, -14), BackgroundColor3 = T.card, BorderSizePixel = 0, Parent = header })
mk("TextLabel", {
    Size = UDim2.fromOffset(70, 38), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1,
    Text = "MANEX", Font = FONTB, TextSize = 17, TextColor3 = T.txt, TextXAlignment = Enum.TextXAlignment.Left, Parent = header,
}, { grad(T.txt, T.acc2) })
mk("TextLabel", {
    Size = UDim2.fromOffset(40, 16), Position = UDim2.fromOffset(78, 11), BackgroundColor3 = T.acc,
    Text = "BETA", Font = FONTB, TextSize = 9, TextColor3 = T.txt, Parent = header,
}, { corner(8) })
local function hbtn(x, text, color)
    return mk("TextButton", {
        Size = UDim2.fromOffset(30, 26), Position = UDim2.new(1, x, 0, 6), BackgroundColor3 = color,
        Text = text, Font = FONTB, TextSize = 16, TextColor3 = T.txt, AutoButtonColor = true, Parent = header,
    }, { corner(8) })
end
local minBtn = hbtn(-70, "–", T.card2)
local closeBtn = hbtn(-36, "×", T.danger)

-- tabs
local tabBar = mk("Frame", { Size = UDim2.new(1, -16, 0, 30), Position = UDim2.fromOffset(8, 44), BackgroundTransparency = 1, Parent = main },
    { mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })

local pageHolder = mk("Frame", { Size = UDim2.new(1, -16, 1, -84), Position = UDim2.fromOffset(8, 78), BackgroundTransparency = 1, Parent = main })
local pages, tabBtns = {}, {}

local function showPage(name)
    for n, p in pairs(pages) do p.Visible = (n == name) end
    for n, b in pairs(tabBtns) do
        b.BackgroundColor3 = (n == name) and T.acc or T.card
        b.TextColor3 = (n == name) and T.txt or T.dim
    end
end

local function newPage(name, order)
    local p = mk("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false, Parent = pageHolder,
    }, { mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }), pad(0, 0, 4, 8) })
    pages[name] = p
    local b = mk("TextButton", {
        Size = UDim2.new(0.2, -4, 1, 0), BackgroundColor3 = T.card, Text = name, Font = FONTB, TextSize = 12,
        TextColor3 = T.dim, LayoutOrder = order, Parent = tabBar,
    }, { corner(8) })
    b.MouseButton1Click:Connect(function() showPage(name) end)
    tabBtns[name] = b
    p:SetAttribute("n", 0)
    return p
end
local function nxt(page) local n = page:GetAttribute("n") + 1; page:SetAttribute("n", n); return n end

local function Section(page, text)
    mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, Text = text:upper(), Font = FONTB, TextSize = 10,
        TextColor3 = T.dim, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = nxt(page), Parent = page,
    }, { pad(2, 0) })
end

local function Label(page, text, h)
    return mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, h or 30), BackgroundColor3 = T.card, Text = text, Font = FONT, TextSize = 11,
        TextColor3 = T.dim, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
        LayoutOrder = nxt(page), Parent = page,
    }, { corner(8), pad(8, 5) })
end

local function Button(page, text, cb, color)
    local b = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = color or T.acc, Text = text, Font = FONTB, TextSize = 13,
        TextColor3 = T.txt, LayoutOrder = nxt(page), Parent = page,
    }, { corner(10) })
    if not color then grad(T.acc, T.acc2).Parent = b end
    b.MouseButton1Click:Connect(function() cb(b) end)
    return b
end

local function Toggle(page, text, cb, init)
    local state = init or false
    local row = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = T.card, Text = "", AutoButtonColor = false, LayoutOrder = nxt(page), Parent = page,
    }, { corner(10) })
    mk("TextLabel", {
        Size = UDim2.new(1, -64, 1, 0), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1, Text = text,
        Font = FONT, TextSize = 13, TextColor3 = T.txt, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
    })
    local sw = mk("Frame", { Size = UDim2.fromOffset(42, 22), Position = UDim2.new(1, -52, 0.5, -11), BackgroundColor3 = T.card2, Parent = row }, { corner(11) })
    local knob = mk("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = T.dim, Parent = sw }, { corner(8) })
    local function paint()
        sw.BackgroundColor3 = state and T.on or T.card2
        knob.BackgroundColor3 = state and T.txt or T.dim
        knob.Position = state and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
    end
    paint()
    row.MouseButton1Click:Connect(function() state = not state; paint(); cb(state) end)
end

local function Stepper(page, label, init, min, max, step, fmt, cb)
    local val = init
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = T.card, LayoutOrder = nxt(page), Parent = page }, { corner(10) })
    mk("TextLabel", {
        Size = UDim2.new(1, -130, 1, 0), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1, Text = label,
        Font = FONT, TextSize = 13, TextColor3 = T.txt, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
    })
    local v = mk("TextLabel", {
        Size = UDim2.fromOffset(44, 28), Position = UDim2.new(1, -84, 0.5, -14), BackgroundTransparency = 1,
        Text = (fmt or "%s"):format(val), Font = FONTB, TextSize = 13, TextColor3 = T.acc2, Parent = row,
    })
    local function mkb(x, t, d)
        local b = mk("TextButton", {
            Size = UDim2.fromOffset(28, 28), Position = UDim2.new(1, x, 0.5, -14), BackgroundColor3 = T.card2,
            Text = t, Font = FONTB, TextSize = 16, TextColor3 = T.txt, Parent = row,
        }, { corner(8) })
        b.MouseButton1Click:Connect(function()
            val = math.clamp(math.floor((val + d * step) / step * 1 + 0.5) * step, min, max)
            val = tonumber(("%.3f"):format(val))
            v.Text = (fmt or "%s"):format(val); cb(val)
        end)
    end
    mkb(-120, "–", -1); mkb(-36, "+", 1)
end

local function InputRow(page, label, default, cb)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = T.card, LayoutOrder = nxt(page), Parent = page }, { corner(10) })
    mk("TextLabel", {
        Size = UDim2.new(0.55, 0, 1, 0), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1, Text = label,
        Font = FONT, TextSize = 13, TextColor3 = T.txt, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
    })
    local tb = mk("TextBox", {
        Size = UDim2.new(0.38, 0, 0, 28), Position = UDim2.new(0.6, 0, 0.5, -14), BackgroundColor3 = T.card2, Text = tostring(default),
        Font = FONT, TextSize = 13, TextColor3 = T.txt, ClearTextOnFocus = false, Parent = row,
    }, { corner(8) })
    tb.FocusLost:Connect(function() cb(tb.Text, tb) end)
    return tb
end

-- chips (wrap) / grid
local function ChipBox(page)
    local box = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
        LayoutOrder = nxt(page), Parent = page,
    }, { mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
    local api = {}
    function api.set(list)
        for _, c in ipairs(box:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
        for i, it in ipairs(list) do
            local b = mk("TextButton", {
                Size = UDim2.fromOffset(0, 30), AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = it.on and T.acc or T.card, Text = it.text, Font = FONTB, TextSize = 12,
                TextColor3 = it.on and T.txt or T.dim, LayoutOrder = i, Parent = box,
            }, { corner(15), pad(12, 0) })
            b.MouseButton1Click:Connect(it.cb)
        end
    end
    return api
end

-- toast (tetap tampil walau panel disembunyikan)
local toast = mk("TextLabel", {
    Size = UDim2.fromOffset(280, 34), Position = UDim2.new(0.5, -140, 0, 48), BackgroundColor3 = T.bg, Text = "",
    Font = FONTB, TextSize = 13, TextColor3 = T.txt, Visible = false, ZIndex = 20, Parent = gui,
}, { corner(10), mk("UIStroke", { Color = T.acc, Thickness = 1.2 }) })
local function say(t, hold)
    toast.Text = t; toast.Visible = t ~= ""
    if hold then local mine = t; task.delay(hold, function() if toast.Text == mine then toast.Visible = false end end) end
end

S.say = say
local markerF = mk("Frame", {
    Size = UDim2.fromOffset(18, 18), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = T.danger,
    Visible = false, ZIndex = 30, Parent = gui,
}, { corner(9), mk("UIStroke", { Color = T.txt, Thickness = 2 }) })
S.marker = function(pt)
    markerF.Position = UDim2.fromOffset(pt.X, pt.Y); markerF.Visible = true
    task.delay(0.5, function() markerF.Visible = false end)
end

-- drag helper (tap vs drag)
local function draggable(handle, target, onTap)
    local dragging, moved, start, origin
    handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging, moved, start, origin = true, false, i.Position, target.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - start
            if d.Magnitude > 8 then moved = true end
            if moved then target.Position = UDim2.new(origin.X.Scale, origin.X.Offset + d.X, origin.Y.Scale, origin.Y.Offset + d.Y) end
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if not moved and onTap then onTap() end
        end
    end)
end

-- floating button
local fab = mk("TextButton", {
    Size = UDim2.fromOffset(42, 42), Position = UDim2.new(0, 8, 0.5, -21), BackgroundColor3 = T.acc, Text = "M",
    Font = FONTB, TextSize = 18, TextColor3 = T.txt, AutoButtonColor = false, Visible = false, ZIndex = 15, Parent = gui,
}, { corner(21), grad(T.acc, T.acc2), mk("UIStroke", { Color = T.txt, Thickness = 1, Transparency = 0.6 }) })

local function setOpen(v) main.Visible = v; fab.Visible = not v end
draggable(header, main)
draggable(fab, fab, function() setOpen(true) end)
minBtn.MouseButton1Click:Connect(function() setOpen(false) end)
closeBtn.MouseButton1Click:Connect(function()
    S.pnb = false
    for k in pairs(S.take) do S.take[k] = false end
    gui:Destroy()
end)

--// ---------- PAGE: PnB ----------
local pPnb  = newPage("PnB", 1)
local pItem = newPage("Item", 2)
local pTake = newPage("Take", 3)
local pSafe = newPage("Safe", 4)
local pDev  = newPage("Dev", 5)

local status = Label(pPnb, ("Hook: namecall %s | direct %s"):format(Hook.nc and "OK" or "GAGAL", Hook.direct and "OK" or "GAGAL"), 44)

if loadedMsg then status.Text = loadedMsg end

local function pick(cands)
    for _, r in ipairs(cands) do
        for _, v in ipairs(r.args) do
            local t = typeof(v)
            if t == "Vector2" or t == "Vector3" or t == "CFrame" then return r end
        end
    end
    return cands[1]
end

local offBox
local function learn(kind, btn, base)
    if S.phase then return end
    S.base, S.cands, S.phase = {}, {}, "base"
    task.spawn(function()
        for i = 15, 1, -1 do
            btn.Text = ("Diam dulu... %.1f"):format(i / 10); say("JANGAN SENTUH LAYAR... " .. ("%.1f"):format(i / 10)); task.wait(0.1)
        end
        S.phase = "act"
        for i = 5, 1, -1 do
            local t = ("SEKARANG %s 1x!  (%d)"):format(kind, i)
            btn.Text = t; say(t); task.wait(1)
        end
        S.phase = nil
        local r = pick(S.cands)
        if not r then
            btn.Text = base
            say("Gagal: tidak ada remote baru", 4)
            status.Text = "Tidak ada remote baru. Cek Spy log di tab Dev."
            return
        end
        r.coord = detectCoord(r)
        if kind == "PLACE" then
            S.place = r; S.profiles[S.item] = r
            if r.coord and not S.userOff then
                S.offsets = { Vector2.new(r.coord.dx, r.coord.dy) }
                if offBox then offBox.Text = ("%d,%d"):format(r.coord.dx, r.coord.dy) end
            end
        else
            S.brk = r
        end
        btn.Text = base .. " ✓ " .. r.remote.Name
        say(kind .. " tersimpan ✓ " .. r.remote.Name, 4)
        status.Text = ("%s: %s\nargs: %s\n%s"):format(kind, r.remote.Name, descArgs(r.args), describeCoord(r.coord))
        status.Size = UDim2.new(1, 0, 0, 60)
        saveState()
    end)
end

Section(pPnb, "Setup (sekali)")
local lp, lb
lp = Button(pPnb, "1. Learn PLACE", function() learn("PLACE", lp, "1. Learn PLACE") end)
lb = Button(pPnb, "2. Learn BREAK", function() learn("BREAK", lb, "2. Learn BREAK") end)
Section(pPnb, "Mode PnB")
local modeBox = ChipBox(pPnb)
local function renderMode()
    local l = {}
    for _, m in ipairs({ "Hybrid", "Tap", "Remote" }) do
        l[#l + 1] = { text = m, on = S.mode == m, cb = function() S.mode = m; renderMode() end }
    end
    modeBox.set(l)
end
renderMode()
Label(pPnb, "Hybrid: place lewat tap (client ikut update), break lewat remote. Tap: semua lewat tap. Remote: semua lewat remote.", 44)
Stepper(pPnb, "Slot hotbar BLOCK", S.slotBlock, 1, 8, 1, "%d", function(v) S.slotBlock = v end)
Stepper(pPnb, "Slot hotbar FIST", S.slotFist, 1, 8, 1, "%d", function(v) S.slotFist = v end)
Section(pPnb, "Auto Put & Break")
Toggle(pPnb, "Auto PnB", function(v)
    if v and S.mode == "Remote" and not (S.place and S.brk) then say("Learn PLACE & BREAK dulu", 3) end
    if v and S.mode == "Hybrid" and not S.brk then say("Learn BREAK dulu", 3) end
    S.pnb = v
    if v and S.mode ~= "Remote" then setOpen(false); say("PnB jalan — tap tombol M untuk buka panel", 3) end
end)
local pnbLbl = Label(pPnb, "PnB: idle", 24)
task.spawn(function()
    while task.wait(0.5) do
        if not gui.Parent then break end
        pnbLbl.Text = ("PnB: %s | aksi: %d%s"):format(S.pnb and "JALAN" or "idle", S.sent, S.err and ("  err: " .. S.err) or "")
    end
end)
Toggle(pPnb, "Tile tetap (replay persis hasil learn)", function(v) S.fixed = v; saveState() end, S.fixed)
Button(pPnb, "Test PLACE 1x", function()
    if not S.place then say("Learn PLACE dulu", 2) return end
    send(S.place, S.offsets[1]); say("PLACE terkirim → " .. S.place.remote.Name, 2)
end, T.card2)
Button(pPnb, "Test BREAK 1x", function()
    if not S.brk then say("Learn BREAK dulu", 2) return end
    send(S.brk, S.offsets[1]); say("BREAK terkirim → " .. S.brk.remote.Name, 2)
end, T.card2)
Stepper(pPnb, "Hit per block", S.hits, 1, 15, 1, "%d", function(v) S.hits = v; saveState() end)
Stepper(pPnb, "Delay (detik)", S.delay, 0.08, 1.5, 0.02, "%.2f", function(v) S.delay = v; saveState() end)
local function offString()
    local o = {}
    for i, v in ipairs(S.offsets) do o[i] = ("%d,%d"):format(v.X, v.Y) end
    return table.concat(o, " ")
end
offBox = InputRow(pPnb, "Target X,Y", offString(), function(t)
    S.userOff = true
    local list = {}
    for x, y in t:gmatch("(-?%d+)%s*,%s*(-?%d+)") do list[#list + 1] = Vector2.new(tonumber(x), tonumber(y)) end
    if #list > 0 then S.offsets = list end
    saveState()
end)
Label(pPnb, "Multi target: 1,0 2,0 -1,0", 22)
Section(pPnb, "Tap (kalibrasi)")
local tBox = ChipBox(pPnb)
local function renderTap()
    local l = {}
    for _, m in ipairs({ "Mouse", "Touch" }) do
        l[#l + 1] = { text = "Input: " .. m, on = S.tapType == m, cb = function() S.tapType = m; renderTap() end }
    end
    tBox.set(l)
end
renderTap()
Stepper(pPnb, "Ukuran tile px (0=auto)", S.tilePx, 0, 200, 4, "%d", function(v) S.tilePx = v end)
Stepper(pPnb, "Koreksi tap X", S.tapDX, -80, 80, 4, "%d", function(v) S.tapDX = v end)
Stepper(pPnb, "Koreksi tap Y", S.tapDY, -80, 80, 4, "%d", function(v) S.tapDY = v end)
Button(pPnb, "Tampilkan titik tap (tanpa tap)", function()
    local pt = tileScreenPos(S.offsets[1])
    if pt then S.marker(pt); say(("titik tap: %d, %d"):format(pt.X, pt.Y), 2) else say("tile di luar layar", 2) end
end, T.card2)
Button(pPnb, "Test TAP place", function()
    local pt = tileScreenPos(S.offsets[1]); if not pt then say("tile di luar layar", 2) return end
    selSlot(S.slotBlock); tapAt(pt); say("TAP place dikirim", 2)
end, T.card2)
Button(pPnb, "Test TAP punch", function()
    local pt = tileScreenPos(S.offsets[1]); if not pt then say("tile di luar layar", 2) return end
    selSlot(S.slotFist); tapAt(pt); say("TAP punch dikirim", 2)
end, T.card2)

--// ---------- PAGE: Item ----------
Section(pItem, "Backpack game")
local itemBox, catBox, selLbl, curCat
local scanBtn
local function renderItems() end

local pickItem
function renderItems()
    local cats = {}
    for _, c in ipairs(catOrder) do
        cats[#cats + 1] = { text = c, on = c == curCat, cb = function() curCat = c; renderItems() end }
    end
    catBox.set(cats)
    for _, c in ipairs(itemBox:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
    for _, it in ipairs(catalog[curCat] or {}) do
        local sel = S.curItem and S.curItem.key == it.key
        local cell = mk("TextButton", { BackgroundColor3 = sel and T.acc or T.card, Text = "", Parent = itemBox }, { corner(10) })
        mk("ImageLabel", {
            Size = UDim2.fromOffset(34, 34), Position = UDim2.new(0.5, -17, 0, 5), BackgroundTransparency = 1,
            Image = it.image, ImageRectOffset = it.rectOff, ImageRectSize = it.rectSize, Parent = cell,
        })
        mk("TextLabel", {
            Size = UDim2.new(1, -4, 0, 24), Position = UDim2.fromOffset(2, 42), BackgroundTransparency = 1, TextWrapped = true,
            Text = it.name .. (it.count and (" x" .. it.count) or ""), Font = FONT, TextSize = 9, TextColor3 = T.txt, Parent = cell,
        })
        cell.MouseButton1Click:Connect(function() pickItem(it); renderItems() end)
    end
end

scanBtn = Button(pItem, "Scan backpack  (buka backpack dulu)", function()
    scanBtn.Text = "Scanning..."
    local ok, n, hasTabs = pcall(scanBackpack)
    if not ok then
        scanBtn.Text = "Scan backpack  (buka backpack dulu)"; say(tostring(n), 4); return
    end
    scanBtn.Text = ("Scan ulang  (%d item)"):format(n)
    if n == 0 then say("Tidak ada item terbaca — pakai Dev > slot dump", 4)
    else
        say(("%d item terbaca%s"):format(n, hasTabs and "" or " (tab kategori tidak ketemu)"), 3)
        curCat = catalog["Blocks"] and "Blocks" or catOrder[1]
        renderItems()
    end
end)
catBox = ChipBox(pItem)
itemBox = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.card, LayoutOrder = nxt(pItem), Parent = pItem,
}, { corner(10), pad(4, 4), mk("UIGridLayout", { CellSize = UDim2.fromOffset(62, 70), CellPadding = UDim2.fromOffset(4, 4) }) })
selLbl = Label(pItem, "Item aktif: (belum dipilih)", 36)

function pickItem(it)
    S.item, S.curItem = it.key, it
    S.place = S.profiles[it.key] or S.place
    local okSel = selectItem(it)
    selLbl.Text = ("Item aktif: %s [%s]\n%s"):format(it.name, it.cat or "-",
        S.profiles[it.key] and "place sudah di-learn ✓" or "pakai PLACE terakhir — Learn PLACE ulang kalau item beda")
    if not okSel then say("Slot tidak ketemu — buka backpack", 3) end
end

--// ---------- PAGE: Take ----------
local seenNames = { Seeds = {}, Blocks = {} }
local seedBox, blockBox, learnBox, takeInfo

local function chipsFor(cat, box)
    local list = { { text = "Semua", on = next(S.names[cat]) == nil, cb = function() S.names[cat] = {}; chipsFor(cat, box) end } }
    local names = {}
    for n in pairs(seenNames[cat]) do names[#names + 1] = n end
    for n in pairs(S.names[cat]) do if not seenNames[cat][n] then names[#names + 1] = n end end
    table.sort(names)
    for _, n in ipairs(names) do
        list[#list + 1] = {
            text = n, on = S.names[cat][n] == true,
            cb = function() S.names[cat][n] = (not S.names[cat][n]) or nil; chipsFor(cat, box) end,
        }
    end
    box.set(list)
end

local function refreshDrops()
    seenNames = { Seeds = {}, Blocks = {} }
    local c = { Gems = 0, Seeds = 0, Blocks = 0 }
    local total = 0
    for o in pairs(dropSet) do
        if o:IsDescendantOf(game) then
            local inf = getInfo(o)
            c[inf.cat] += 1; total += 1
            if seenNames[inf.cat] then seenNames[inf.cat][inf.name] = true end
        end
    end
    takeInfo.Text = ("Terdeteksi: Gems %d | Seeds %d | Blocks %d  (total %d)"):format(c.Gems, c.Seeds, c.Blocks, total)
    chipsFor("Seeds", seedBox); chipsFor("Blocks", blockBox)
end

Section(pTake, "Auto take")
Toggle(pTake, "Take Gems", function(v) S.take.Gems = v end)
Toggle(pTake, "Take Seeds", function(v) S.take.Seeds = v end)
Toggle(pTake, "Sweep collect (ambil semua drop sekitar)", function(v) S.sweep = v end)
Stepper(pTake, "Radius sweep (tile)", S.sweepR, 1, 4, 1, "%d", function(v) S.sweepR = v; saveState() end)
Section(pTake, "Seed yang diambil (kosong = semua)")
seedBox = ChipBox(pTake)
Toggle(pTake, "Take Blocks", function(v) S.take.Blocks = v end)
Section(pTake, "Block yang diambil (kosong = semua)")
blockBox = ChipBox(pTake)
takeInfo = Label(pTake, "Terdeteksi: -", 24)
Button(pTake, "Scan drop sekarang", function() refreshDrops(); say("Daftar drop diperbarui", 2) end, T.card2)

Section(pTake, "Belum kedeteksi? Learn DROP")
local ld
local learnRes = {}
local function renderLearn()
    local list = {}
    for _, r in ipairs(learnRes) do
        list[#list + 1] = {
            text = ("%s (%s) x%d"):format(r.e.name, r.e.class, r.e.n), on = sigs[r.key] == true,
            cb = function() sigs[r.key] = (not sigs[r.key]) or nil; repopulate(); renderLearn() end,
        }
    end
    learnBox.set(list)
end
ld = Button(pTake, "Learn DROP  (break 1 block)", function()
    learnDrop(function(t) ld.Text = t; say(t) end, function(list)
        ld.Text = "Learn DROP  (break 1 block)"
        learnRes = list
        if #list == 0 then say("Tidak ada objek baru. Coba lagi / Dev > Copy drop dump", 4) return end
        for i = 1, math.min(#list, 2) do sigs[list[i].key] = true end
        repopulate()
        say(#list .. " kandidat drop — tap untuk on/off", 4)
        renderLearn()
        task.delay(1.5, refreshDrops)
    end)
end)
learnBox = ChipBox(pTake)
Section(pTake, "Pengaturan")
Stepper(pTake, "Jarak (stud)", S.range, 5, 150, 5, "%d", function(v) S.range = v end)
local mBox = ChipBox(pTake)
local function renderMethod()
    local l = {}
    for _, m in ipairs({ "Touch", "Teleport", "Both" }) do
        l[#l + 1] = { text = m, on = S.method == m, cb = function() S.method = m; renderMethod() end }
    end
    mBox.set(l)
end
renderMethod()
task.spawn(function()
    while task.wait(3) do
        if not gui.Parent then break end
        if pages.Take.Visible then pcall(refreshDrops) end
    end
end)
pcall(refreshDrops)

--// ---------- PAGE: Safe ----------
Section(pSafe, "Keamanan")
Toggle(pSafe, "Humanize (delay acak + jeda)", function(v) S.human = v end, true)
Toggle(pSafe, "Auto leave kalau staff masuk", function(v) S.leave = v end, true)
Label(pSafe, "Isi STAFF_USERIDS / STAFF_NAMES / STAFF_GROUPS di bagian CFG script untuk daftar staff game ini.", 44)

--// ---------- PAGE: Dev ----------
Section(pDev, "Tampilan")
Stepper(pDev, "Ukuran UI", 1, 0.7, 1.4, 0.1, "%.1f", function(v) uiScale.Scale = v end)
Section(pDev, "Spy log (remote keluar)")
local spyLbl = Label(pDev, "...", 110)
spyLbl.Font = Enum.Font.Code; spyLbl.TextSize = 10
local function sortedSpy()
    local l = {}
    for k, e in pairs(Spy) do l[#l + 1] = { k = k, e = e } end
    table.sort(l, function(a, b) return a.e.t > b.e.t end)
    return l
end
task.spawn(function()
    while task.wait(0.5) do
        if not gui.Parent then break end
        if pages.Dev.Visible then
            local l, o = sortedSpy(), {}
            for i = 1, math.min(#l, 7) do o[i] = ("%s x%d  %s"):format(l[i].e.name, l[i].e.n, l[i].e.last) end
            spyLbl.Text = #o > 0 and table.concat(o, "\n") or "(belum ada remote tertangkap)"
        end
    end
end)

local function copyBtn(page, text, build)
    Button(page, text, function(b)
        local ok, res = pcall(build)
        if ok and res and setclipboard then setclipboard(res); b.Text = "Copied ✓"
        else b.Text = ok and "setclipboard tidak ada" or "Gagal" end
        task.delay(1.8, function() b.Text = text end)
    end, T.card2)
end

copyBtn(pDev, "Copy spy log", function()
    local o = {}
    for _, x in ipairs(sortedSpy()) do o[#o + 1] = ("%s  x%d  %s"):format(x.k, x.e.n, x.e.last) end
    return table.concat(o, "\n")
end)
Button(pDev, "Clear spy log", function() table.clear(Spy) end, T.card2)

copyBtn(pDev, "Copy DIAGNOSA (kirim ke Lunyx)", function()
    local o = {}
    local function add(x) o[#o + 1] = x end
    local env = getfenv()
    add("== executor ==")
    for _, n in ipairs({ "hookmetamethod", "hookfunction", "firetouchinterest", "fireclickdetector", "fireproximityprompt",
        "firesignal", "setclipboard", "writefile", "readfile", "isfile", "getconnections", "checkcaller", "newcclosure", "gethui" }) do
        add(("%s=%s"):format(n, tostring(env[n] ~= nil)))
    end
    add(("hook namecall=%s direct=%s"):format(tostring(Hook.nc), tostring(Hook.direct)))
    local root = hrp()
    add("== player ==")
    add("hrp=" .. (root and tostring(root.Position) or "nil"))
    local cam = workspace.CurrentCamera
    add("camera=" .. (cam and (tostring(cam.CameraType) .. " " .. tostring(cam.CFrame.Position) .. " fov=" .. cam.FieldOfView) or "nil"))
    add("== template ==")
    for _, k in ipairs({ "place", "brk" }) do
        local t = S[k]
        add(k .. ": " .. (t and (t.remote:GetFullName() .. " " .. t.method .. " args=" .. descArgs(t.args) .. " | " .. describeCoord(t.coord)
            .. " ppos=" .. tostring(t.ppos)) or "nil"))
    end
    add(("mode fixed=%s offsets=%s hits=%s delay=%s"):format(tostring(S.fixed), (function()
        local x = {} for i, v in ipairs(S.offsets) do x[i] = v.X .. "," .. v.Y end return table.concat(x, " ") end)(), S.hits, S.delay))
    add("== workspace children ==")
    local n = 0
    for _, c in ipairs(workspace:GetChildren()) do
        n += 1; if n > 40 then break end
        add(("%s <%s> desc=%d"):format(c.Name, c.ClassName, #c:GetDescendants()))
    end
    add("== playergui ==")
    for _, c in ipairs(PG:GetChildren()) do
        add(("%s <%s> enabled=%s desc=%d"):format(c.Name, c.ClassName, tostring(c:IsA("ScreenGui") and c.Enabled), #c:GetDescendants()))
    end
    add("== drops ==")
    local dc = 0
    for d in pairs(dropSet) do dc += 1; if dc <= 6 then add(d:GetFullName() .. " <" .. d.ClassName .. ">") end end
    add("dropSet=" .. dc)
    add("== spy (terbaru) ==")
    for i, x in ipairs(sortedSpy()) do if i > 10 then break end add(("%s x%d %s"):format(x.k, x.e.n, x.e.last)) end
    return table.concat(o, "\n")
end)

copyBtn(pDev, "Copy drop dump", function()
    local lines, root = {}, hrp()
    for o in pairs(dropSet) do
        if o:IsDescendantOf(game) then
            local pos = dropPos(o)
            local dist = (pos and root) and ("%.0f"):format((pos - root.Position).Magnitude) or "?"
            lines[#lines + 1] = ("%s <%s> dist=%s | %s | cat=%s nama=%s"):format(o:GetFullName(), o.ClassName, dist, attrStr(o), getInfo(o).cat, getInfo(o).name)
            for i, d in ipairs(o:GetDescendants()) do
                if i > 12 then break end
                local ex = ""
                if d:IsA("TextLabel") then ex = "text=" .. d.Text elseif d:IsA("ImageLabel") then ex = "img=" .. d.Image end
                lines[#lines + 1] = ("   %s <%s> %s"):format(d.Name, d.ClassName, ex)
            end
        end
        if #lines > 250 then break end
    end
    if #lines == 0 then lines[1] = "(dropSet kosong)" end
    return table.concat(lines, "\n")
end)

copyBtn(pDev, "Copy slot dump (backpack)", function()
    local root = backpackRoot()
    if not root then error("backpack tertutup") end
    local sl, lines = findSlots(root, 5), {}
    for i = 1, math.min(#sl, 4) do
        local o = sl[i]
        lines[#lines + 1] = ("SLOT %s <%s> %dx%d"):format(o.Name, o.ClassName, o.AbsoluteSize.X, o.AbsoluteSize.Y)
        for _, d in ipairs(o:GetDescendants()) do
            local ex = ""
            if d:IsA("ImageLabel") or d:IsA("ImageButton") then
                ex = ("img=%s rect=%s %dx%d"):format(d.Image, tostring(d.ImageRectOffset), d.AbsoluteSize.X, d.AbsoluteSize.Y)
            elseif d:IsA("TextLabel") or d:IsA("TextButton") then ex = "text=" .. d.Text end
            lines[#lines + 1] = ("  %s <%s> %s"):format(d.Name, d.ClassName, ex)
        end
    end
    return table.concat(lines, "\n")
end)

copyBtn(pDev, "Copy GUI dump", function()
    local lines = {}
    for _, d in ipairs(PG:GetDescendants()) do
        if d:IsA("GuiObject") and isShown(d) then
            local txt = (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text or ""
            local img = (d:IsA("ImageLabel") or d:IsA("ImageButton")) and d.Image or ""
            if txt ~= "" or img ~= "" or d:IsA("GuiButton") then
                local depth, c = 0, d.Parent
                while c and c ~= PG do depth += 1; c = c.Parent end
                lines[#lines + 1] = ("%s%s <%s> %s %s"):format(("  "):rep(depth), d.Name, d.ClassName, txt:sub(1, 20), img:sub(1, 30))
                if #lines >= 350 then break end
            end
        end
    end
    return table.concat(lines, "\n")
end)

showPage("PnB")
