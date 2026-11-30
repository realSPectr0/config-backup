-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- Monochrome dashboard: every part uses the normal text color
local function mono_dashboard()
  for _, g in ipairs({ "Header", "Desc", "Key", "Icon", "Footer", "Special", "Title", "File", "Dir" }) do
    vim.api.nvim_set_hl(0, "SnacksDashboard" .. g, { link = "Normal" })
  end
  -- logo + divider: same color as normal text, but bold
  local fg = vim.api.nvim_get_hl(0, { name = "Normal", link = false }).fg
  vim.api.nvim_set_hl(0, "SnacksDashboardHeader", { fg = fg, bold = true })
end
mono_dashboard()
vim.api.nvim_create_autocmd("ColorScheme", { callback = mono_dashboard })
