local M = {}
local state = require("goose.state")
local context = require("goose.context")
local session = require("goose.session")
local ui = require("goose.ui.ui")
local job = require('goose.job')
local loading = require('goose.ui.loading')
local keymap = require('goose.config').get('keymap')
local topbar = require('goose.ui.topbar')
local review = require('goose.review')
local history = require('goose.history')
local file_picker = require('goose.ui.file_picker')
local mention = require('goose.ui.mention')
local info = require('goose.info')
local provider = require('goose.provider')
local version = require('goose.version')

function M.initialize_session(new_session)
  if state.session_initialized then return end

  state.session_initialized = true
  if not new_session and not state.active_session then
    state.active_session = session.get_last_session()
  end
end

function M.select_session()
  local all_sessions = session.get_sessions()
  local filtered_sessions = vim.tbl_filter(function(s)
    return s.description ~= '' and s ~= nil
  end, all_sessions)

  if vim.tbl_isempty(filtered_sessions) then
    vim.notify("No sessions available.", vim.log.levels.WARN)
    return
  end

  ui.select_session(filtered_sessions, function(selected_session)
    if not selected_session then return end
    state.active_session = selected_session
    if state.windows then
      ui.render_output()
      ui.scroll_to_bottom()
    else
      M.open()
    end
  end)
end

function M.rename_session(new_name)
  local active = state.active_session
  if not active then
    vim.notify("No active session to rename", vim.log.levels.WARN)
    return
  end

  local function apply(name)
    name = name and vim.trim(name) or ""
    if name == "" then return end

    local ok, err = session.rename(active.name, name)
    if not ok then
      vim.notify("Failed to rename session: " .. (err or ""), vim.log.levels.ERROR)
      return
    end

    active.description = name
    if state.windows then topbar.render() end
  end

  if new_name and vim.trim(new_name) ~= "" then
    apply(new_name)
  else
    vim.ui.input({ prompt = "Session name: ", default = active.description or "" }, apply)
  end
end

function M.open(opts)
  opts = opts or { focus = "input", new_session = false }

  if not M.goose_ok() then return end
  M.initialize_session(opts.new_session)

  local are_windows_closed = state.windows == nil

  if are_windows_closed then
    context.load()
    state.last_code_win_before_goose = vim.api.nvim_get_current_win()
    state.windows = ui.create_windows()
  end

  if opts.new_session then
    state.active_session = nil
    state.last_sent_context = nil
    ui.clear_output()
    topbar.render()
  else
    if are_windows_closed or ui.is_output_empty() then
      ui.render_output()
      ui.scroll_to_bottom()
    end
  end

  if opts.focus == "input" then
    ui.focus_input({ restore_position = are_windows_closed })
  elseif opts.focus == "output" then
    ui.focus_output({ restore_position = are_windows_closed })
  end
end

function M.run(prompt, opts)
  if not M.goose_ok() then return false end
  M.before_run(opts)

  -- Add small delay to ensure stop is complete
  vim.defer_fn(function()
    job.execute(prompt,
      {
        on_start = function(message)
          require("goose.ui.output_renderer").render_stream(message)
          loading.start()
          M.after_run(prompt)
        end,
        on_output = function(output_stream)
          -- Reload all modified file buffers
          vim.cmd('checktime')

          -- for new sessions, set session data after running the command
          if not state.active_session then
            local session_id = output_stream:match("(%w+_%w+)%s+·")
            if session_id then
              vim.defer_fn(function()
                state.active_session = session.get_by_name(session_id)
              end, 100)
            end
          end

          -- process stream chunk
          local is_json = output_stream:match('^{.*}$')
          if is_json then
            require("goose.ui.output_renderer").render_stream(vim.fn.json_decode(output_stream))
          end
        end,
        on_error = function(err)
          vim.notify(
            err,
            vim.log.levels.ERROR
          )

          ui.close_windows(state.windows)
        end,
        on_exit = function()
          state.goose_run_job = nil
          loading.stop()
          review.check_cleanup_breakpoint()
          ui.render_output()
        end
      }
    )
  end, 10)
end

function M.after_run(prompt)
  review.set_breakpoint()
  context.unload_attachments()
  state.last_sent_context = vim.deepcopy(context.context)
  history.write(prompt)
end

function M.before_run(opts)
  M.stop()

  opts = opts or {}
  M.initialize_session(opts.new_session)

  M.open({
    new_session = opts.new_session or not state.active_session,
  })
end

function M.add_file_to_context()
  mention.mention(function(mention_cb)
    file_picker.pick(function(file)
      mention_cb(file.name)
      context.add_file(file.path)
    end)
  end, keymap.window.mention_file)
end

function M.configure_provider()
  provider.select(function(selection)
    if not selection then return end

    info.set(info.KEY.PROVIDER, selection.provider)
    info.set(info.KEY.MODEL, selection.model)

    -- A resumed session keeps its stored model unless --provider/--model are passed.
    if state.active_session then
      state.session_models[state.active_session.name] = {
        provider = selection.provider,
        model = selection.model,
      }
    end

    if state.windows then
      topbar.render()
    else
      vim.notify("Changed provider to " .. selection.display, vim.log.levels.INFO)
    end
  end)
end

function M.stop()
  if (state.goose_run_job) then job.stop(state.goose_run_job) end
  state.goose_run_job = nil
  loading.stop()
  if state.windows then
    ui.render_output()
    ui.write_to_input({})
    history.index = nil
  end
end

function M.goose_ok()
  if vim.fn.executable('goose') == 0 then
    vim.notify(
      "goose command not found - please install and configure goose before using this plugin",
      vim.log.levels.ERROR
    )
    return false
  end

  local supported, current = version.is_supported()

  if not supported then
    vim.notify(
      string.format("goose version %s is below minimum required %s - please update goose", current,
        version.MIN_GOOSE_VERSION),
      vim.log.levels.ERROR
    )
    return false
  end

  return true
end

return M
