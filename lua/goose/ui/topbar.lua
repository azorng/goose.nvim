local M = {}

local state = require("goose.state")
local info = require("goose.info")
local config = require("goose.config")
local session = require("goose.session")

local LABELS = {
  NEW_SESSION_TITLE = "New session",
}

local function format_model_info(model)
  local cfg = config.get()
  local parts = {}

  if cfg.ui.display_model then
    model = model or info.model()
    if model then
      model = model:match("[^/]+$") or model
      table.insert(parts, model)
    end
  end

  if cfg.ui.display_goose_mode then
    local mode = info.mode()
    if mode then
      table.insert(parts, "[" .. mode .. "]")
    end
  end

  return table.concat(parts, " ")
end


local function create_winbar_text(description, model_info, win_width)
  local available_width = win_width - 2 -- 2 padding spaces

  -- If total length exceeds available width, truncate description
  if #description + 1 + #model_info > available_width then
    local space_for_desc = available_width - #model_info - 4 -- -4 for "... "
    description = description:sub(1, space_for_desc) .. "... "
  end

  local padding = string.rep(" ", available_width - #description - #model_info)
  return string.format(" %s%s%s ", description, padding, model_info):gsub("%%", "%%%%")
end

local function get_session_info()
  local active = state.active_session
  if not active then return LABELS.NEW_SESSION_TITLE end

  local saved = session.get_by_name(active.name) or active
  local pending = state.pending_session_models[active.name]
  local title = saved.description ~= "" and saved.description or LABELS.NEW_SESSION_TITLE
  return title, pending and pending.model or saved.model
end

function M.render()
  local windows = state.windows
  if not windows then return end

  local output_win = windows.output_win

  vim.schedule(function()
    if not vim.api.nvim_win_is_valid(output_win) then return end
    local title, model = get_session_info()
    vim.wo[output_win].winbar = create_winbar_text(
      title,
      format_model_info(model),
      vim.api.nvim_win_get_width(output_win)
    )
  end)
end

return M
