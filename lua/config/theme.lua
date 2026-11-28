local M = {}
local poll_timer
local active_theme
local last_system_theme

local function get_theme_detector()
  if vim.fn.has("mac") == 1 then
    return {
      cmd = { "defaults", "read", "-g", "AppleInterfaceStyle" },
      parse = function(code, stdout)
        if code == 0 and stdout:lower():match("dark") then
          return "dark"
        end

        return "light"
      end,
    }
  end

  if vim.fn.executable("reg.exe") == 1 then
    return {
      cmd = {
        "reg.exe",
        "query",
        "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
        "/v",
        "AppsUseLightTheme",
      },
      parse = function(code, stdout)
        if code ~= 0 then
          return nil
        end

        local value = stdout:match("REG_DWORD%s+0x(%x+)")
        if not value then
          return nil
        end

        return tonumber(value, 16) ~= 0 and "light" or "dark"
      end,
    }
  end

  if vim.fn.executable("powershell.exe") == 1 then
    return {
      cmd = {
        "powershell.exe",
        "-NoProfile",
        "-Command",
        "(Get-ItemProperty -Path HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize).AppsUseLightTheme",
      },
      parse = function(code, stdout)
        if code ~= 0 then
          return nil
        end

        return stdout:match("1") and "light" or "dark"
      end,
    }
  end

  return nil
end

local function detect_system_theme(detector)
  if not detector then
    return nil
  end

  local result = vim.fn.system(detector.cmd)
  return detector.parse(vim.v.shell_error, result or "")
end

local function set_theme(theme)
  theme = theme or "dark"
  if active_theme == theme then
    return
  end

  vim.o.background = theme
  vim.cmd("colorscheme " .. (theme == "light" and "tokyonight-day" or "tokyonight-night"))
  active_theme = theme
end

local function start_polling(detector)
  local polling = false
  local stopped = false

  local function apply_detected(detected)
    if stopped or not detected or detected == last_system_theme then
      return
    end

    last_system_theme = detected
    set_theme(detected)
  end

  poll_timer = (vim.uv or vim.loop).new_timer()
  poll_timer:start(1000, 1000, function()
    if stopped or polling then
      return
    end

    if vim.system then
      polling = true
      vim.system(detector.cmd, { text = true }, function(obj)
        vim.schedule(function()
          polling = false
          apply_detected(detector.parse(obj.code, obj.stdout or ""))
        end)
      end)
    else
      vim.schedule(function()
        apply_detected(detect_system_theme(detector))
      end)
    end
  end)

  vim.api.nvim_create_autocmd("VimLeavePre", {
    once = true,
    callback = function()
      stopped = true
      if poll_timer and not poll_timer:is_closing() then
        poll_timer:stop()
        poll_timer:close()
      end
    end,
  })
end

function M.setup()
  local detector = get_theme_detector()
  last_system_theme = detect_system_theme(detector)
  set_theme(last_system_theme)

  vim.api.nvim_create_user_command("Light", function()
    set_theme("light")
  end, {})

  vim.api.nvim_create_user_command("Dark", function()
    set_theme("dark")
  end, {})

  if detector then
    start_polling(detector)
  end
end

return M
