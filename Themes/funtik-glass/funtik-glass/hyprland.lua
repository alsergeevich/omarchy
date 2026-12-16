-- Funtik Glass windows: a 1px neon rim (accent cooling into the foreground)
-- plus a soft accent glow inside the frame, and a neutral shadow underneath,
-- so windows read as lit glass instead of carrying a thick colored frame.
-- NOTE: Omarchy drops *.lua from git-cloned themes at install time; when
-- this file is dropped, the generated hyprland.lua still gets the neon rim
-- from colors.toml (hyprland_active_border), just without the glow, the 1px
-- width and the shadow below. For full fidelity, copy this theme folder by
-- hand (see README.md) or add the snippet to looknfeel.lua.

-- Hyprland 0.57+ wants gradients as tables; the old
-- "rgba(..) rgba(..) 45deg" string is rejected as an invalid color.
local neon_rim = {
  colors = { "rgba(8bc9ebe6)", "rgba(d6e2eeb3)" },
  angle = 45,
}
local inactive_rim = "rgba(d6e2ee2E)"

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
    rounding = 8,
    glow = {
      enabled = true,
      range = 24,
      render_power = 3,
      color = "rgba(8bc9eb73)",
      color_inactive = "rgba(8bc9eb26)",
    },
    shadow = {
      enabled = true,
      range = 18,
      render_power = 3,
      color = "rgba(0000004D)",
      color_inactive = "rgba(00000033)",
    },
  },
})

-- Keep workspaces 6-8 around even when empty, so they show in the bar.
for workspace = 6, 8 do
  hl.workspace_rule({ workspace = tostring(workspace), persistent = true })
end
