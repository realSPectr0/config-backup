-- Ported 2026-12-08 from hyprland.conf + modules/*.conf (Hyprland 0.57 dropped .conf).
-- Old config kept in modules/ and ~/.config/hypr.bak-2026-12-08 for reference.

---------------- PROGRAMS ----------------
local home        = os.getenv("HOME")
local terminal    = "kitty"
local fileManager = "files"
local qslock      = home .. "/.config/quickshell/lock/lock.sh"
local anicli      = home .. "/.local/bin/ani-cli --rofi"
local mainMod     = "SUPER"

---------------- MONITORS ----------------
hl.monitor({ output = "eDP-1", mode = "1920x1200@165.01", position = "1920x0", scale = 1.25 })
hl.monitor({ output = "desc:ASUSTek COMPUTER INC VZ249QG1R MCLMDW008292", mode = "1920x1080@74.97", position = "5376x-57", scale = 1 })
hl.monitor({ output = "desc:LG Electronics LG ULTRAGEAR 607NTBKPA965", mode = "1920x1080@200.07", position = "3456x-58", scale = 1 })
hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1 })
hl.workspace_rule({ workspace = "1", monitor = "desc:LG Electronics LG ULTRAGEAR 607NTBKPA965", default = true })

---------------- ENVIRONMENT ----------------
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_IM_MODULE", "fcitx")
hl.env("XMODIFIERS", "@im=fcitx")
hl.env("SDL_IM_MODULE", "fcitx")
hl.env("GLFW_IM_MODULE", "ibus")
hl.env("AQ_DRM_DEVICES", home .. "/.config/hypr/nvidia-card:" .. home .. "/.config/hypr/intel-card")
hl.env("bitdepth", "10")
-- WebKitGTK 2.54 + NVIDIA: DMA-BUF renderer shows blank/blurred windows and pins a CPU core
hl.env("WEBKIT_DISABLE_DMABUF_RENDERER", "1")

---------------- AUTOSTART ----------------
hl.on("hyprland.start", function()
    for _, cmd in ipairs({
        "fcitx5",
        "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_SESSION_DESKTOP DESKTOP_SESSION HYPRLAND_INSTANCE_SIGNATURE",
        "nm-applet",
        "blueman-applet",
        "awww-daemon",
        "sleep 2 && ~/.config/hypr/scripts/wallpaper-video.sh restore",
        "wal -R",
        "wl-paste --type text --watch cliphist store",
        "wl-paste --type image --watch cliphist store",
        "python3 ~/startpage/z.startpage/scripts/media-bridge.py",
        "python3 ~/startpage/z.startpage/scripts/stats-bridge.py",
        "python3 ~/.config/quickshell/lock/notif-logger.py",
        "hypridle",
        "quickshell -p ~/.config/quickshell/startpage/shell.qml",
        "hyprctl setcursor Bibata-Modern-Ice 24",
        "/usr/lib/polkit-kde-authentication-agent-1",
        "~/.config/waybar/Scripts/waybar-theme.sh --restore",
    }) do
        hl.exec_cmd(cmd)
    end
end)

---------------- LOOK AND FEEL ----------------
hl.config({
    general = {
        gaps_in = 5,
        gaps_out = 12,
        border_size = 4,
        col = {
            active_border   = { colors = { "rgba(adc6ffee)", "rgba(debcdfee)" }, angle = 45 },
            inactive_border = "rgba(44474faa)",
        },
        resize_on_border = false,
        allow_tearing = false,
        layout = "dwindle",
    },
    decoration = {
        rounding = 10,
        rounding_power = 2,
        active_opacity = 0.95,
        inactive_opacity = 0.8,
        dim_inactive = false,
        shadow = { enabled = true, range = 100, render_power = 3, color = "rgba(1a1a1aff)" },
        blur = {
            enabled = true, size = 9, passes = 2, noise = 0.06, contrast = 1.5,
            xray = false, brightness = 1, vibrancy = 1,
            new_optimizations = true, ignore_opacity = true,
        },
    },
    animations = { enabled = true },
    dwindle = { preserve_split = true },
    master = { new_status = "master" },
    misc = { force_default_wallpaper = -1, disable_hyprland_logo = false },
    xwayland = { force_zero_scaling = true },
    input = {
        kb_layout = "us",
        follow_mouse = 1,
        sensitivity = 0,
        touchpad = { natural_scroll = false, disable_while_typing = false },
    },
})

hl.curve("fluent_decel", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1 } } })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4, bezier = "fluent_decel", style = "slidevert" })
hl.animation({ leaf = "windows",    enabled = true, speed = 2, bezier = "fluent_decel", style = "slide" })

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.device({ name = "epic-mouse-v1", sensitivity = -0.5 })

---------------- KEYBINDS ----------------
local function run(cmd) return hl.dsp.exec_cmd(cmd) end

hl.bind(mainMod .. " + T", run(terminal))
hl.bind(mainMod .. " + E", run(fileManager))
hl.bind(mainMod .. " + RETURN", run("~/.config/hypr/scripts/open-app-launcher.sh"))
hl.bind(mainMod .. " + L", run(qslock))
hl.bind(mainMod .. " + CONTROL + SPACE", run(anicli))
hl.bind(mainMod .. " + N", run("~/.config/hypr/scripts/qs_manager.sh toggle notifications"))
hl.bind(mainMod .. " + SHIFT + N", run("swaync-client -d -sw"))
hl.bind(mainMod .. " + X", run("~/.config/rofi/powermenu.sh"))

-- keyboard layout switch (bindln)
for _, k in ipairs({ "ALT + SHIFT_L", "ALT + SHIFT_R", "SHIFT + ALT_L", "SHIFT + ALT_R" }) do
    hl.bind(k, run("hyprctl switchxkblayout all next"), { locked = true, release = true, non_consuming = true })
end

hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + SHIFT + M", run("~/.config/hypr/scripts/toggle-monitor-mode.sh"))

for _, d in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(mainMod .. " + " .. d, hl.dsp.focus({ direction = d }))
    hl.bind(mainMod .. " + SHIFT + " .. d, hl.dsp.window.move({ direction = d }))
end

for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", run("~/.config/quickshell/lucidshot/snap.sh open"))
hl.bind(mainMod .. " + CONTROL + SHIFT + Escape", run("~/.config/quickshell/lucidshot/snap.sh close; pkill -x slurp; pkill -x hyprpicker"))
hl.bind("Escape", run("~/.config/hypr/scripts/esc-close.sh"), { non_consuming = true })
hl.bind(mainMod .. " + SHIFT + W", run("~/.config/waybar/Scripts/waybar-theme.sh"))
hl.bind(mainMod .. " + W", run("~/.config/hypr/scripts/open-wallpaper-picker.sh"))
hl.bind(mainMod .. " + CONTROL + W", run("~/.config/hypr/scripts/qs_manager.sh toggle wallpaper"))
hl.bind(mainMod .. " + Escape", run("~/.local/bin/settings toggle"))
hl.bind(mainMod .. " + F8", run("~/.local/bin/autoclick toggle"))

hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind("XF86AudioRaiseVolume", run("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        run("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     run("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",  run("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",run("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true })
hl.bind("XF86AudioNext",  run("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", run("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  run("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  run("playerctl previous"),   { locked = true })

-- passthrough submap (Right Ctrl + Right Alt toggles)
hl.bind("CTRL_R + ALT_R", hl.dsp.submap("passthrough"))
hl.define_submap("passthrough", function()
    hl.bind("CTRL_R + ALT_R", hl.dsp.submap("reset"))
end)

hl.bind(mainMod .. " + A", run("~/.config/hypr/scripts/ask-screen-draw.py"))
hl.bind(mainMod .. " + SHIFT + A", run("~/.config/hypr/scripts/ask-screen-draw.py --full"))
hl.bind(mainMod .. " + ALT + A", run("~/.config/hypr/scripts/ask-screen.py"))
hl.bind(mainMod .. " + ALT + SHIFT + A", run("~/.config/hypr/scripts/ask-screen.py --full"))
-- Lucid Skydive: talk or type and Lucid drives the desktop (again to stop; double Esc also stops)
hl.bind(mainMod .. " + ALT + S", run("~/.local/bin/lucid --skydive"))

---------------- WINDOW / LAYER RULES ----------------
hl.window_rule({ name = "suppress-maximize-events", match = { class = ".*" }, suppress_event = "maximize" })
hl.window_rule({
    name = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})
hl.window_rule({ name = "move-hyprland-run", match = { class = "hyprland-run" }, move = "20 monitor_h-120", float = true })
hl.window_rule({ name = "iwdgui-float", match = { class = ".*[Ii]wdgui.*" }, float = true, center = true, size = "720 520" })
hl.window_rule({ name = "pavucontrol-float", match = { class = ".*[Pp]avucontrol.*" }, float = true, center = true, size = "900 600" })
hl.window_rule({
    name = "quickshell-settings",
    match = { class = "^org\\.quickshell$", title = "^Settings$" },
    float = true, center = true, size = "1200 700",
})
hl.window_rule({ name = "askscreen-overlay", match = { class = "^[Aa]skscreen$" }, float = true, pin = true, no_blur = true })

for _, l in ipairs({
    { "swaync-notification-window", "swaync-notification-window", "slide right" },
    { "swaync-control-center", "^swaync-control-center$", "slide right" },
    { "wofi-launcher", "^wofi$", "popin 60%" },
    { "rofi-launcher", "^rofi$", "popin 60%" },
}) do
    hl.layer_rule({ name = l[1], match = { namespace = l[2] }, animation = l[3], blur = true, ignore_alpha = 0.5 })
end
