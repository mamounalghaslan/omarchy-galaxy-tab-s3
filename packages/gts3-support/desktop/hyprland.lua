-- Omarchy on a Galaxy Tab S3. Loaded by ~/.config/hypr/hyprland.lua; gts3-support replaces this file on updates,
-- so put your own settings there, after the line that loads it.

-- the turn of the screen that gts3-rotate last set; the touch panel and the pen must turn with it
local function transform()
  local state = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
  local file = io.open(state .. "/gts3/transform", "r")
  local value = file and tonumber(file:read("*l"))
  if file then file:close() end
  return value or 0
end

-- 2048x1536 on 9.7 inches. A scale picked in Omarchy's display panel wins.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 2, transform = transform() })

hl.config({
  input = {
    touchdevice = { transform = transform() },
    tablet = { transform = transform() },
  },
  -- the display driver complains when the pointer has a layer of its own
  cursor = { no_hardware_cursors = 1 },
})

-- the keys around the screen: power, Home and Recent. Back stays Back, which browsers understand.
o.rebind("XF86PowerOff", "Sleep", "gts3-power key")
o.bind("SUPER + SUPER_L", "Omarchy menu", { menu = "root" }, { release = true })
o.bind("code:128", "On-screen keyboard", "gts3-osk toggle")

-- the lock screen has no on-screen keyboard
hl.unbind("SUPER + CTRL + L")
