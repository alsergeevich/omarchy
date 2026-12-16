-- ===== Funtik Glass (added by funtik-glass install.sh) =====
-- Liquid-glass blur behind bar popups and notification toasts.
require("default.hypr.glass")()

hl.layer_rule({
  match = { namespace = "^omarchy-keyboard-panel$" },
  blur = true,
  ignore_alpha = 0.3,
})

hl.layer_rule({
  match = { namespace = "^omarchy-notifications$" },
  blur = true,
  ignore_alpha = 0.3,
})

-- Neon glass windows: a 1px accent -> foreground rim plus a soft accent
-- glow inside the frame, with a neutral shadow underneath. Colours are read
-- live from the current theme's colors.toml, so this survives theme
-- switches. Hyprland 0.57+ wants gradients as tables; the old
-- "rgba(..) rgba(..) 45deg" string is rejected as an invalid color.
local function theme_color_rgb(key, fallback)
  local path = os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml"
  local f = io.open(path, "r")
  if not f then return fallback end
  local text = f:read("*a")
  f:close()
  return text:match("\n" .. key .. "%s*=%s*\"#([0-9a-fA-F]+)\"")
    or text:match("^" .. key .. "%s*=%s*\"#([0-9a-fA-F]+)\"")
    or fallback
end

local outline_rgb = theme_color_rgb("foreground", "ffffff")
local accent_rgb = theme_color_rgb("accent", outline_rgb)

local neon_rim = {
  colors = { "rgba(" .. accent_rgb .. "E6)", "rgba(" .. outline_rgb .. "B3)" },
  angle = 45,
}
local inactive_rim = "rgba(" .. outline_rgb .. "2E)"

hl.config({
  general = {
    border_size = 1,
    col = {
      active_border = neon_rim,
      inactive_border = inactive_rim,
    },
  },
  group = {
    col = {
      border_active = neon_rim,
      border_inactive = inactive_rim,
    },
  },
  decoration = {
    active_opacity = 0.94,
    inactive_opacity = 0.88,
    glow = {
      enabled = true,
      range = 24,
      render_power = 3,
      color = "rgba(" .. accent_rgb .. "73)",
      color_inactive = "rgba(" .. accent_rgb .. "26)",
    },
    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      vibrancy = 0.45,
    },
    shadow = {
      enabled = true,
      range = 26,
      render_power = 3,
      color = "rgba(0000004D)",
      color_inactive = "rgba(00000033)",
    },
  },
})

-- Glass titlebar on floating windows (hyprbars): transparent, blurred
-- backdrop, no visible bar edge. Deferred by a tick because Omarchy's
-- floating-workspace setup writes the opaque theme bar colour during the
-- same config load, after the user files.
local function glass_titlebar()
  -- Omarchy rewrites these while configuring floating workspaces, so this
  -- re-asserts the glass bar when it drifts (cheap: only on change).
  if hl.get_config("plugin.hyprbars.bar_color") == "0x00000000"
     and hl.get_config("plugin.hyprbars.bar_precedence_over_border") == false then
    return
  end
  hl.config({
    plugin = {
      hyprbars = {
        bar_color = "rgba(00000000)",
        bar_blur = true,
        bar_part_of_window = true,
        bar_precedence_over_border = false,
      },
    },
  })
end

hl.timer(glass_titlebar, { timeout = 2000, type = "repeat" })
-- Keep workspaces 6-8 around even when empty, so they show in the bar.
for workspace = 6, 8 do
  hl.workspace_rule({ workspace = tostring(workspace), persistent = true })
end
-- ===== end Funtik Glass =====
