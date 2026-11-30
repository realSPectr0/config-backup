-- Nerd Font icons, written as codes so they survive copy/paste
local I = {
  version = "\u{f091}", plugins = "\u{f1b2}", os = "\u{f17c}",
  clock = "\u{f017}", date = "\u{f073}",
  new = "\u{f15b}", find = "\u{f002}", recent = "\u{f0c5}", project = "\u{f07c}",
  session = "\u{f021}", config = "\u{f013}", exit = "\u{f08b}",
}

local header = [[
                               __
  ___     ___    ___   __  __ /\_\    ___ ___
 / _ `\  / __`\ / __`\/\ \/\ \\/\ \  / __` __`\
/\ \/\ \/\  __//\ \_\ \ \ \_/ |\ \ \/\ \/\ \/\ \
\ \_\ \_\ \____\ \____/\ \___/  \ \_\ \_\ \_\ \_\
 \/_/\/_/\/____/\/___/  \/__/    \/_/\/_/\/_/\/_/]]

-- pad every header line to the same width so centering keeps them aligned
local lines, width = vim.split(header, "\n"), 0
for _, l in ipairs(lines) do width = math.max(width, vim.fn.strwidth(l)) end
for i, l in ipairs(lines) do lines[i] = l .. string.rep(" ", width - vim.fn.strwidth(l)) end
header = table.concat(lines, "\n")

-- version | plugins + startup time | OS
local function info()
  local v = vim.version()
  local s = require("lazy").stats()
  local ms = math.floor(s.startuptime * 100 + 0.5) / 100
  local os_name = "Linux"
  for line in io.lines("/etc/os-release") do
    os_name = line:match('^PRETTY_NAME="(.*)"') or os_name
  end
  return {
    align = "center",
    text = {
      { string.format("%s %d.%d.%d | %s %d/%d %sms | %s %s",
        I.version, v.major, v.minor, v.patch, I.plugins, s.loaded, s.count, ms, I.os, os_name),
        hl = "SnacksDashboardDesc" },
    },
  }
end

local function clock()
  return {
    align = "center",
    padding = 1,
    text = { { string.format("%s %s - %s %s", I.clock, os.date("%H:%M:%S"), I.date, os.date("%a %d/%m/%Y")),
      hl = "SnacksDashboardDesc" } },
  }
end

return {
  {
    "folke/snacks.nvim",
    opts = {
      dashboard = {
        width = width, -- menu as wide as the logo
        sections = {
          { text = { header, hl = "SnacksDashboardHeader" }, align = "center" },
          { text = { string.rep("─", width - 8), hl = "SnacksDashboardHeader" }, align = "center" },
          info,
          clock,
          -- group 1
          { icon = I.new, key = "n", desc = "New file", action = ":ene | startinsert" },
          { icon = I.find, key = "f", desc = "Find files", action = ":lua Snacks.dashboard.pick('files')" },
          { icon = I.recent, key = "r", desc = "Recent files", action = ":lua Snacks.dashboard.pick('oldfiles')" },
          { icon = I.project, key = "p", desc = "Projects", action = ":lua Snacks.picker.projects()" },
          { icon = I.session, key = "s", desc = "Load session", section = "session", padding = 1 },
          -- group 2
          { icon = I.config, key = "c", desc = "Config", action = ":lua Snacks.dashboard.pick('files', {cwd = vim.fn.stdpath('config')})" },
          { icon = I.plugins, key = "e", desc = "Plugins", action = ":Lazy", padding = 2 },
          -- exit
          { icon = I.exit, key = "q", desc = "Exit", action = ":qa" },
        },
      },
    },
  },
}
