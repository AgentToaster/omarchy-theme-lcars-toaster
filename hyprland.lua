-- LCARS: solid orange on the focused window, dim plum on the rest, square-ish
-- panels with a small radius, black gutters like the frame's own spacing.
local active_border_color = "rgb(ff9900)"
local inactive_border_color = "rgb(3a2a40)"

hl.config({
  general = {
    border_size = 3,
    gaps_in = 4,
    gaps_out = 6,
    col = {
      active_border = active_border_color,
      inactive_border = inactive_border_color,
    },
  },
  decoration = {
    rounding = 6,
  },
  group = {
    col = {
      border_active = active_border_color,
      border_inactive = inactive_border_color,
    },
  },
})
