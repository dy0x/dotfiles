-- Follow macOS light/dark appearance.
--
-- Two signals, because either one alone can miss a switch:
--   1. The terminal. Ghostty swaps Dayfox/Gruvbox when macOS switches, tmux forwards the
--      theme-change notification (DEC 2031), and Nvim's built-in handler updates
--      'background'. We react to that through OptionSet, so the switch is instant.
--   2. Polling `defaults read -g AppleInterfaceStyle`, as a fallback for terminals that
--      don't send theme notifications.
--
-- Without (1), Nvim's built-in handler still flips 'background', which just reloads the
-- *current* scheme in the other variant (gruvbox light, or a transparent gruvbox dark
-- over Ghostty's light background) until the poll catches up.
local M = {}
local last_system
local pending = false
local stopped = false

function M.apply(appearance)
  require('theme-picker').apply {
    scheme = appearance == 'light' and 'dayfox' or 'gruvbox',
    background = appearance,
  }
end

function M.setup()
  if vim.fn.has('macunix') ~= 1 then
    M.apply(vim.o.background)
    return
  end

  local function appearance(result)
    return result.code == 0 and vim.trim(result.stdout) == 'Dark' and 'dark' or 'light'
  end

  local command = { 'defaults', 'read', '-g', 'AppleInterfaceStyle' }
  last_system = appearance(vim.system(command, { text = true }):wait())
  M.apply(last_system)

  -- Only act when the *system* value changes, so a terminal that disagrees with macOS
  -- (e.g. a theme picked by hand in Ghostty) doesn't fight the poll every few seconds.
  local function check(force)
    if pending or stopped then return end
    pending = true
    vim.system(command, { text = true }, function(result)
      vim.schedule(function()
        pending = false
        if stopped then return end
        local current = appearance(result)
        if force or current ~= last_system then
          last_system = current
          M.apply(current)
        end
      end)
    end)
  end

  local group = vim.api.nvim_create_augroup('system-theme', { clear = true })

  vim.api.nvim_create_autocmd('OptionSet', {
    group = group,
    pattern = 'background',
    callback = function()
      if require('theme-picker').applying then return end
      M.apply(vim.v.option_new)
    end,
  })

  local timer = assert(vim.uv.new_timer())
  timer:start(3000, 3000, vim.schedule_wrap(function() check(false) end))
  -- Inside tmux this needs `set -g focus-events on`.
  vim.api.nvim_create_autocmd('FocusGained', {
    group = group,
    callback = function() check(false) end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    callback = function()
      stopped = true
      timer:stop()
      timer:close()
    end,
  })
  vim.api.nvim_create_user_command('ThemeAuto', function() check(true) end, {
    desc = 'Restore the theme matching macOS appearance',
  })
end

return M
