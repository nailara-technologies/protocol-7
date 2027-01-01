-- view 'disc' of the mpv zenka : two tracks of light that find each other, beside
-- a spiral played inwards. loaded once by mpv.cmd.view, the data file says what is
-- shown and empty data hides it again. it is read as text, nothing in it is run
local opt = { data = "", from = 0, shift = 0, dj = false, click = true, reach = 64, groove = 1, height = 0, magnet = 0, fit = 1 }
local d                                                  -- the mix on show, nil : none
local ov = mp.create_osd_overlay("ass-events")
local START, last_raw, last_wall = nil, nil, nil
local K = 0.5523

local function circle(x, y, r, color, alpha, blur)
    if alpha <= 0.01 then return "" end
    local c = K * r
    return string.format("{\\an7\\pos(%.2f,%.2f)\\bord0\\shad0\\blur%.1f\\1c&H%s&\\1a&H%02X&\\p1}"
        .. "m %.1f 0 b %.1f %.1f %.1f %.1f 0 %.1f b %.1f %.1f %.1f %.1f %.1f 0 b %.1f %.1f %.1f %.1f 0 %.1f b %.1f %.1f %.1f %.1f %.1f 0{\\p0}\n",
        x, y, blur, color, math.floor(255 * (1 - math.min(alpha, 1)) + 0.5),
        r, r, c, c, r, r, -c, r, -r, c, -r, -r, -c, -c, -r, -r, c, -r, r, -c, r)
end
local function box(x, y, w, h, color, alpha, blur)
    return string.format("{\\an7\\pos(%.2f,%.2f)\\bord0\\shad0\\blur%.1f\\1c&H%s&\\1a&H%02X&\\p1}m 0 0 l %.1f 0 %.1f %.1f 0 %.1f{\\p0}\n",
        x, y, blur, color, math.floor(255 * (1 - alpha) + 0.5), w, w, h, h)
end

local function beat_at(t)
    local T, lo, hi = d.times, 1, #d.times
    if t <= T[1] then return 0 end
    if t >= T[hi] then return (hi - 1) * 16 + (t - T[hi]) * 16 / (T[hi] - T[hi - 1]) end
    while hi - lo > 1 do
        local m = math.floor((lo + hi) / 2)
        if T[m] <= t then lo = m else hi = m end
    end
    return (lo - 1) * 16 + 16 * (t - T[lo]) / (T[hi] - T[lo])
end
-- the audio position moves in steps, with a sound server by 50 ms and more, back and
-- forth. so the disc has its own clock : it runs on evenly, drawn slowly to the sound
local own, own_wall = nil, nil
local function now()
    local raw, wall = mp.get_property_number("audio-pts") or mp.get_property_number("time-pos"), mp.get_time()
    if not raw then own = nil; return nil end
    if mp.get_property_bool("pause") or mp.get_property_bool("paused-for-cache") then own = nil; return raw end
    if raw ~= last_raw then last_raw, last_wall = raw, wall end
    local speed = mp.get_property_number("speed") or 1
    local heard = raw + math.min(wall - last_wall, 0.1) * speed
    local passed = own and wall - own_wall or 0
    own = own and own + passed * speed or heard
    if math.abs(heard - own) > 0.3 then own = heard end   -- a jump, not roughness
    own, own_wall = own + (heard - own) * (1 - math.exp(-passed / 1.5)), wall
    return own
end
mp.register_event("seek", function() own, last_raw = nil, nil end)
mp.register_event("playback-restart", function() own, last_raw = nil, nil end)
local function level(b) return (tonumber(d.kick:sub(b + 1, b + 1)) or 0) / 9 end
-- kicks up to a beat : the finding counts only beats that are really struck
local struck = { [0] = 0 }
local function count_kicks()
    struck = { [0] = 0 }
    for i = 1, d.beats do struck[i] = struck[i - 1] + ((tonumber(d.kick:sub(i, i)) or 0) >= 3 and 1 or 0) end
end
local function kicks(b)
    local i = math.max(0, math.min(d.beats - 1, math.floor(b)))
    return struck[i] + (struck[i + 1] - struck[i]) * math.min(1, math.max(0, b - i))
end
local function silent(b) return d.quiet:sub(b + 1, b + 1) == "1" end
local function smooth(v) v = math.max(0, math.min(1, v)); return v * v * (3 - 2 * v) end

local hover, look
local hold = { now = 0 }
-- how much the light of the points ahead differs : 0 all alike, 1 as the music is, more exaggerates
local function groove(color)
    if opt.groove == 1 then return color end
    local c = {}                                         -- blue, green, red as light, not as numbers
    for i = 1, 3 do c[i] = ((tonumber(color:sub(i * 2 - 1, i * 2), 16) or 0) / 255) ^ 2.2 end
    local function light() return 0.0722 * c[1] + 0.7152 * c[2] + 0.2126 * c[3] end
    local now = math.max(light(), 0.002)
    local to = math.min(0.35, 0.19 * (now / 0.19) ^ opt.groove)
    local most = math.max(c[1], c[2], c[3], 0.001)
    local by = math.min(to / now, 1 / most)
    for i = 1, 3 do c[i] = c[i] * by end
    local lack = to - light()                            -- full already : the rest as white
    if lack > 0.001 then
        local white = lack / (1 - light())
        for i = 1, 3 do c[i] = c[i] + (1 - c[i]) * white end
    end
    for i = 1, 3 do c[i] = math.floor(255 * math.min(1, c[i]) ^ (1 / 2.2) + 0.5) end
    return string.format("%02X%02X%02X", c[1], c[2], c[3])
end
-- cue points : start and end of every kick break of five beats and more
local cues = {}
local function find_cues()
    local gap = 0
    cues = {}
    for k = 0, d.beats - 1 do
        if level(k) == 0 then gap = gap + 1 else
            if gap >= 5 then
                if k > gap then cues[#cues + 1] = { beat = k - gap, start = true } end
                cues[#cues + 1] = { beat = k }
            end
            gap = 0
        end
    end
end
local function place_of(b, W, r)
    local p = b / 64
    local turn = math.floor(p); local a = (p - turn) * 2 * math.pi
    local R = r * (0.98 - 0.88 * (turn + 0.5 + p - turn) / math.ceil(d.beats / 64))
    return W / 2 - math.sin(a) * R, r - math.cos(a) * R
end
local function draw()
    if not d then return end
    local t, W, H = now(), mp.get_osd_size()
    if not t or not W or W < 1 then                      -- veil until the first real draw
        ov.res_x, ov.res_y, ov.data = 1280, 720, box(-2000, -2000, 6000, 6000, "2A0509", 1, 0)
        ov:update()
        return
    end
    local b = beat_at(t - opt.shift / 1000); START = START or b
    if b < START then START = b end
    local bi, here = math.floor(b), b - START + opt.from
    local since = kicks(b) - kicks(START) + opt.from
    local out, r = {}, H / 2
    local edge = W / 2 - r
    -- faint after a few beats, then opens as far as the two have found each other
    local open = 0.3 * smooth(here / 12) + 0.7 * smooth((since - 40) / 56)
    out[#out + 1] = box(0, 0, W, H, "2A0509", 1 - 0.26 * open, 0)
    local still = silent(bi) and 0 or 1
    for side = 0, 1 do
        -- the second comes in half a beat off, drifts and locks onto the first
        local off = side == 1 and 0.5 * (1 - smooth((since - 40) / 56)) or 0
        local sb = b - off
        if since >= side * 32 then
            local x = W / 2 + (side * 2 - 1) * (r + (W / 2 - r) * 0.5)
            local color = side == 0 and "FF3296" or "FF8C28"
            out[#out + 1] = box(x - 1, H * 0.1, 2, H * 0.72, color, 0.14 * still, 2)
            for n = 0, 11 do                             -- older steps flow away
                local k = math.floor(sb) - n
                if k >= 0 and (side == 0 or kicks(k) - kicks(START) + opt.from >= 32) then
                    local age = sb - k
                    local far = 1 - 0.8 ^ age
                    local size = H * 0.055 * (1 - 0.8 * far)
                    local a = level(k) * smooth(age / 0.16) * math.exp(-0.5 * age) * still
                    local y = H * 0.82 - H * 0.76 * far
                    out[#out + 1] = circle(x, y, size * 1.5, color, a * 0.4, size * 0.45)
                    out[#out + 1] = circle(x, y, size * 0.5, "FFC8D2", a * 0.6, size * 0.2)
                end
            end
        end
    end
    if open > 0 and b < d.beats then                     -- thin blacklight trail
        local turns = math.ceil(d.beats / 64)
        -- the path glides over the still disc, never off its ring : 1 ahead of the head, -1 behind
        local lean = opt.height * 0.42 * r * 0.88 / turns
        local lx, ly = -math.sin(b * math.pi / 32) * lean, -math.cos(b * math.pi / 32) * lean
        local reach = opt.dj and opt.reach or 24                -- the way ahead : faint, no glow
        local function spot(bp, size, color, alpha, blur)
            local p = bp / 64
            local turn = math.floor(p); local a = (p - turn) * 2 * math.pi
            local R = r * (0.98 - 0.88 * (turn + 0.5 + p - turn) / turns)
            out[#out + 1] = circle(W / 2 - math.sin(a) * R + lx, r - math.cos(a) * R + ly, size, color, alpha, blur)
        end
        if opt.dj then
            -- colours of the coming sound : wide with the kick, thin without, a gap in silence
            local near = math.min(reach, 64)             -- one turn in full, then events only
            for q = math.min(math.floor((b + near) * 4), d.beats * 4 - 1), math.floor(b * 4) + 1, -1 do
                local k = math.floor(q / 4)
                if not silent(k) then
                    local fade = open * (1 - (q / 4 - b) / near) ^ 0.4
                    local color = groove(d.color:sub(q * 6 + 1, q * 6 + 6))
                    local wide = level(k) > 0 and 1 or -1
                    local glow = math.min(1, math.max(0, 0.5 + 0.5 * wide * opt.groove))
                    if glow > 0 then spot(q / 4, H * 0.0075, color, fade * 0.35 * glow, 3) end
                    spot(q / 4, H * math.max(0.0014, 0.0032 + 0.001 * wide * opt.groove), color, fade, 0.7)
                end
            end
        else
            for n = math.floor(reach / 0.17), 1, -1 do
                local bp = b + n * 0.17
                if bp < d.beats then
                    -- deep blue, darker where the disk below is dark
                    local q = math.floor(bp * 4) * 6
                    local lit = math.max(tonumber(d.color:sub(q + 1, q + 2), 16) or 0,
                        tonumber(d.color:sub(q + 3, q + 4), 16) or 0, tonumber(d.color:sub(q + 5, q + 6), 16) or 0) / 255
                    lit = smooth((lit - 0.35) / 0.6)
                    spot(bp, H * 0.0025, string.format("%02X%02X%02X", math.floor(120 + 125 * lit),
                        math.floor(28 + 52 * lit), math.floor(14 + 22 * lit)),
                        open * 0.95 * (1 - n * 0.17 / reach) ^ 0.9, 0.9)
                end
            end
        end
        if opt.dj then                                   -- where the kick comes back
            for k = bi + 1, math.min(bi + reach, d.beats - 1) do
                if level(k) > 0 and level(k - 1) == 0 then
                    local gap = 1
                    while gap < 5 and k - gap > 0 and level(k - gap - 1) == 0 do gap = gap + 1 end
                    local turns_off = (k - b) / 64
                    if turns_off <= 1 or gap >= 5 then   -- far away only the long breaks count
                        local near = turns_off <= 1 and 1 - 0.4 * turns_off or 0.6 - 0.35 * (k - b - 64) / (reach - 64 + 1)
                        spot(k, H * 0.013, "FFAA3C", open * 0.6 * near, 6)
                        spot(k, H * (turns_off <= 1 and 0.0056 or 0.004), "FFEBC8", open * near, 0.8)
                    end
                end
            end
        end
        for n = 110, 0, -1 do
            local bp = b - n * 0.16
            if bp >= 0 then
                local p = bp / 64
                local turn = math.floor(p); local a = (p - turn) * 2 * math.pi
                local R = r * (0.98 - 0.88 * (turn + 0.5 + p - turn) / turns)
                local x, y = W / 2 - math.sin(a) * R + lx, r - math.cos(a) * R + ly
                local v = 0.5 + 0.5 * math.sin(bp * math.pi / 16)   -- blue <-> violet
                local color = string.format("FF%02X%02X", math.floor(110 - 80 * v), math.floor(40 + 120 * v))
                local core = string.format("FF%02X%02X", math.floor(150 - 70 * v), math.floor(90 + 110 * v))
                local a2 = open * math.exp(-n / 38)
                if n % 2 == 0 then out[#out + 1] = circle(x, y, H * 0.009, color, a2 * 0.42, 6) end
                out[#out + 1] = circle(x, y, H * 0.0024, core, a2, 0.7)
            end
        end
    end
    -- the hole : how strong the magnet pulls as hue, never as more light. the pulse sinks from there
    local now = mp.get_time()
    hold.at = hold.at or now
    hold.now = hold.now + ((opt.dj and opt.magnet or 0) - hold.now) * (1 - math.exp(-(now - hold.at) / 0.35))
    hold.at = now
    if hold.now > 0.01 then
        local m = hold.now
        local fit = ({ 1, 0.5 + 0.5 * math.cos(b * math.pi / 16), 0.12 })[opt.fit]     -- invented second deck
        local age = b - bi
        local sink = 1 - 0.24 * m * fit * smooth(age / 0.12) * math.exp(-2.6 * age) * (level(bi) > 0 and 1 or 0) / 0.75
        local function mix(from, half, full)
            local v = m < 0.5 and from + (half - from) * m * 2 or half + (full - half) * (m - 0.5) * 2
            return math.floor(v * sink + 0.5)
        end
        out[#out + 1] = circle(W / 2, r, r * 0.097, string.format("%02X%02X%02X", mix(42, 44, 46), mix(5, 2, 0), mix(9, 14, 20)), 1, 1.5)
    end
    if look then look() end
    if opt.click and hover and mp.get_time() - hover.at < 1.5 then   -- where a click would go
        for _, c in ipairs(cues) do                      -- cue points around the pointer
            local x, y = place_of(c.beat, W, r)
            local near = 1 - math.sqrt((x - hover.x) ^ 2 + (y - hover.y) ^ 2) / (H * 0.14)
            if near > 0 then out[#out + 1] = circle(x, y, H * 0.0032, c.start and "FF64BE" or "FFEBC8", 0.8 * smooth(near), 1) end
        end
        local x, y = place_of(hover.beat, W, r)
        out[#out + 1] = circle(x, y, H * (hover.cue and 0.018 or 0.011), hover.cue and hover.cue.start and "FF3296" or "FFAA3C", hover.cue and 0.8 or 0.45, 6)
        out[#out + 1] = circle(x, y, H * (hover.cue and 0.006 or 0.0036), hover.cue and hover.cue.start and "FFA0DC" or "FFEBC8", 1, 0.8)
    end
    ov.res_x, ov.res_y, ov.data = W, H, table.concat(out)
    ov:update()
end
local timer = mp.add_periodic_timer(1 / 40, draw)
timer:kill()
-- keys belong to the view : bound when it is shown, gone with it
local keys, bound = {}, false
local function key(...) keys[#keys + 1] = { ... } end
local function bind()
    if bound then return end
    for _, k in ipairs(keys) do mp.add_forced_key_binding((table.unpack or unpack)(k)) end
    bound = true
end
local function unbind()
    for _, k in ipairs(keys) do mp.remove_key_binding(k[2]) end
    bound = false
end
-- , earlier   . later : the sound may reach the ear after mpv sent it
local function move(ms) opt.shift = opt.shift + ms; mp.osd_message(string.format("light %+d ms", opt.shift), 1.5) end
key(",", "light-earlier", function() move(-10) end, { repeatable = true })
key(".", "light-later", function() move(10) end, { repeatable = true })
key("d", "dj-view", function()
    opt.dj = not opt.dj
    mp.osd_message(opt.dj and "dj view : the way ahead shows breaks and returns" or "dj view off", 1.5)
end)
-- magnet : its strength in the hole, and how an invented second deck fits
key("m", "magnet", function()
    opt.magnet = opt.magnet == 0 and 0.5 or opt.magnet == 0.5 and 1 or 0
    mp.osd_message((opt.magnet == 0 and "magnet : off" or opt.magnet == 1 and "magnet : full" or "magnet : half") .. (opt.dj and "" or "  [ seen in the dj view, d ]"), 1.5)
end)
key("n", "fit", function()
    opt.fit = opt.fit % 3 + 1
    mp.osd_message(({ "decks : in step", "decks : tempos apart", "decks : offset" })[opt.fit], 1.5)
end)
-- height : does the path seem to float over the disc, and in which direction ?
key("h", "height", function()
    opt.height = opt.height == 0 and 1 or opt.height == 1 and -1 or 0
    mp.osd_message(({ [0] = "height : still", "height : A", [-1] = "height : B" })[opt.height], 1.5)
end)
-- groove : does the head seem to sway with the light of the points it clears ?
key("g", "groove", function()
    opt.groove = opt.groove == 1 and 2 or opt.groove == 2 and 0 or 1
    mp.osd_message(({ [0] = "groove : all points alike", "groove : as the music is", "groove : strong" })[opt.groove], 1.5)
end)
-- how far the dj view looks ahead, in beats : 8 to 512, doubled over equal ways
local function reach(v)
    opt.reach = math.max(8, math.min(512, v))
    if not opt.dj then return end
    local T, b = d.times, now() and beat_at(now()) or 0
    local i = math.min(#T - 1, math.floor(b / 16) + 1)
    mp.osd_message(string.format("ahead %d beats, %d s", math.floor(opt.reach + 0.5),
        math.floor(opt.reach * (T[i + 1] - T[i]) / 16 + 0.5)), 1)
end
key("UP", "reach-more", function() reach(opt.reach * 2 ^ 0.5) end, { repeatable = true })
key("DOWN", "reach-less", function() reach(opt.reach / 2 ^ 0.5) end, { repeatable = true })
-- a midi fader sends 0 to 127 : script-message reach-fader <value>
mp.register_script_message("reach-fader", function(v) reach(8 * 2 ^ (6 * math.max(0, math.min(127, tonumber(v) or 0)) / 127)) end)
-- the drawing read backwards : angle is the place in the phrase, radius the turn
local function beat_under(x, y)
    local W, H = mp.get_osd_size(); if not W or W < 1 then return end
    local r, turns = H / 2, math.ceil(d.beats / 64)
    local dx, dy = x - W / 2, y - r
    local R = math.sqrt(dx * dx + dy * dy) / r
    if R > 1 or R < 0.085 then return end
    local part = (math.atan2 or math.atan)(-dx, -dy) / (2 * math.pi); part = part % 1
    local turn = math.floor((0.98 - R) / 0.88 * turns - part)
    local best, reach = nil, H * 0.018                   -- magnetic : the nearest cue point wins
    for _, c in ipairs(cues) do
        local cx, cy = place_of(c.beat, W, r)
        local away = math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2)
        if away < reach then best, reach = c, away end
    end
    if best then return best.beat, best end
    return math.max(0, math.min(d.beats - 1, (math.max(0, turn) + part) * 64)), nil
end
local function time_of(b)
    local T, i = d.times, math.min(#d.times - 1, math.floor(b / 16) + 1)
    return T[i] + (b - (i - 1) * 16) * (T[i + 1] - T[i]) / 16
end
local function clock(t) return string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60)) end
do
    -- asked for with every picture : as an event it waits behind the drawing
    local lx, ly
    look = function()
        local m = mp.get_property_native("mouse-pos")
        if not m or not m.hover then hover = nil; return end
        if m.x == lx and m.y == ly then return end
        local first = lx == nil
        lx, ly = m.x, m.y
        if first then return end
        local b, cue = beat_under(m.x, m.y)
        hover = b and { beat = b, cue = cue, x = m.x, y = m.y, at = mp.get_time() } or nil
        if b then mp.osd_message(clock(time_of(b)) .. (cue and (cue.start and "  kick stops" or "  kick returns") or ""), 1.2) end
    end
    key("MBTN_LEFT", "jump", function()
        local m = mp.get_property_native("mouse-pos"); local b = m and beat_under(m.x, m.y); local t = now()
        if not b or not t then return end
        local here = beat_at(t)
        b = math.max(0, math.floor(b + 0.5) + here % 1)   -- whole beats : the rhythm runs on
        opt.from, START = math.max(0, kicks(here) - kicks(START or here) + opt.from), b
        mp.commandv("seek", time_of(b), "absolute+exact")
        mp.osd_message(clock(time_of(b)), 1.5)
    end)
end

local dragging
local function hide()
    if not d then return end
    d = nil
    timer:kill(); unbind(); ov:remove()
    if dragging then mp.set_property("window-dragging", dragging) end
end
local function read_data(path)
    local f = io.open(path, "r"); if not f then return end
    local text = f:read("*a"); f:close()
    local new = { times = {}, beats = tonumber(text:match("beats=(%d+)")), kick = text:match('kick="(%d+)"'),
        quiet = text:match('quiet="([01]+)"'), color = text:match('color="(%x+)"') }
    for v in (text:match("times={([%d%.,%-]+)}") or ""):gmatch("[^,]+") do new.times[#new.times + 1] = tonumber(v) end
    local n = new.beats
    if not n or n < 64 or #new.times < 2 or #(new.kick or "") < n or #(new.quiet or "") < n
        or #(new.color or "") < n * 24 then return end
    return new
end
local function show()
    if opt.data == "" then return hide() end
    local new = read_data(opt.data)
    if not new then
        hide(); mp.msg.warn("no data for the disc in " .. opt.data); return
    end
    d, START, last_raw, last_wall, hover = new, nil, nil, nil, nil
    opt.from = 0
    count_kicks(); find_cues()
    dragging = dragging or mp.get_property("window-dragging")
    mp.set_property("window-dragging", "no")
    bind(); timer:resume(); draw()
end
require("mp.options").read_options(opt, "p7-view-disc", function(changed) if changed.data then show() end end)
-- another file : its own sound has nothing to do with this disc
mp.register_event("start-file", function()
    local path = mp.get_property("path") or ""
    if d and path:gsub("%.[^%./]+$", "") .. ".disc" ~= opt.data then hide() end
end)
show()
