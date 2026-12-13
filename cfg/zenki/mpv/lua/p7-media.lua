local pending = {}
local next_id = 0

mp.msg.info("media resolver client name: " .. mp.get_script_name())

local function finish(id, status, url, title, format, raw_options)
    local request = pending[id]
    if request == nil then
        return
    end
    pending[id] = nil
    request.timer:kill()

    if status == "ok" then
        mp.set_property("stream-open-filename", url)
        mp.set_property("file-local-options/force-media-title", title or "")
        mp.set_property("file-local-options/http-proxy", raw_options or "")
    elseif status == "ytdl" then
        mp.set_property("file-local-options/force-media-title", title or "")
        mp.set_property("file-local-options/ytdl-format", format or "best")
        mp.set_property("file-local-options/ytdl-raw-options", raw_options or "proxy=")
        mp.set_property("file-local-options/http-proxy", raw_options:match("^proxy=(.*)$") or "")
    elseif status ~= "pass" then
        mp.set_property("stream-open-filename", "p7-media-fail://" .. id)
    end
    request.hook:cont()
end

mp.register_script_message("p7-media-reply", function(id, status, url, title, format, raw_options)
    finish(id, status, url, title, format, raw_options)
end)

mp.add_hook("on_load", 5, function(hook)
    local url = mp.get_property("stream-open-filename", "")
    -- mpv makes a bare acquire:<key> an absolute path : take the reference from its end
    local key = url:match("^acquire:(%w+)$") or url:match("^/.*/acquire:(%w+)$")
    local reference = key ~= nil
    if reference then
        url = "acquire:" .. key
    end
    if not reference and not url:match("^https?://") then
        return
    end

    next_id = next_id + 1
    local id = tostring(next_id)
    local lower_url = url:lower()
    local rumble = lower_url:match("^https?://rumble%.com/") ~= nil
        or lower_url:match("^https?://www%.rumble%.com/") ~= nil
    hook:defer()
    pending[id] = {
        hook = hook,
        timer = mp.add_timeout((rumble or reference) and 47 or 17, function()
            finish(id, "fail")
        end)
    }
    mp.commandv("script-message", "p7-media-resolve", id, url)
end)

mp.register_script_message("p7-media-ping", function()
    mp.commandv("script-message", "p7-media-ready")
end)

#,,..,.,,,...,.,.,.,.,..,,,,,,,..,.,,,...,.,.,..,,...,...,...,.,,,.,.,..,,,.,,
#FGCUVUBUVMBKMJB7CT5JD2V7Y6VBD54RPZDSM6RZCB4X7XWP4ECP4VUBF7ELYPNXPK7RA536EUXJ4
#\\\|Y3IT3KV5Q5R2YRXOTQKFDDSVD5RRJD6GGQ37XEZUVCPRC2EARIN \ / AMOS7 \ YOURUM ::
#\[7]ZICZSLV4A2GVJB72FUWMMD56HVURXH7T5XSRJYD3C2GZMNZBZGDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
