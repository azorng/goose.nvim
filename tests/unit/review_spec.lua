local review = require('goose.review')
local helpers = require('tests.helpers')

describe('goose.review Git worktrees', function()
  local root, cwd, input, select, notify, snapshots, original_path
  local function git(...)
    local output = vim.fn.system(vim.list_extend({ 'git' }, { ... }))
    assert.equal(0, vim.v.shell_error, output)
    return output
  end
  local function snapshot(path)
    return vim.fn.stdpath('data') .. '/goose/snapshot/' .. vim.fn.sha256(path)
  end
  before_each(function()
    original_path = vim.env.PATH
    root, cwd = vim.fn.tempname(), vim.fn.getcwd()
    input, select, notify = vim.fn.input, vim.ui.select, vim.notify
    snapshots = {}
    vim.fn.mkdir(root, 'p')
    vim.fn.input = function() return 'y' end
    vim.ui.select = function(items, _, callback)
      for index, item in ipairs(items) do
        if item == 'tracked.txt' then callback(item, index); return end
      end
      error('Tracked diff missing')
    end
    vim.notify = function() end
    review.reset_git_status()
  end)
  after_each(function()
    vim.env.PATH = original_path
    pcall(review.close_diff)
    helpers.reset_editor()
    vim.fn.input, vim.ui.select, vim.notify = input, select, notify
    vim.cmd.cd(cwd)
    for _, path in ipairs(snapshots) do vim.fn.delete(path, 'rf') end
    vim.fn.delete(root, 'rf')
    review.reset_git_status()
  end)

  it('skips Git snapshots when Git is unavailable', function()
    vim.cmd.cd(root)
    vim.env.PATH = root
    review.set_breakpoint()
    assert.is_nil(vim.loop.fs_stat(snapshot(root)))
    review.check_cleanup_breakpoint()
  end)

  it('reviews and reverts normal/linked checkouts while rejecting bare and non-Git directories', function()
    local repo, worktree = root .. '/repo', root .. '/worktree'
    git('init', '-q', repo)
    vim.fn.writefile({ 'base' }, repo .. '/tracked.txt')
    vim.fn.mkdir(repo .. '/nested')
    vim.fn.writefile({ 'nested base' }, repo .. '/nested/tracked.txt')
    git('-C', repo, 'add', 'tracked.txt', 'nested/tracked.txt')
    git('-C', repo, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
      '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'fixture')
    git('-C', repo, 'worktree', 'add', '-qb', 'fixture-worktree', worktree)
    for _, path in ipairs({ repo, worktree }) do
      vim.cmd.cd(path)
      review.reset_git_status()
      table.insert(snapshots, snapshot(path))
      vim.fn.writefile({ 'pre-existing edit' }, 'tracked.txt')
      review.set_breakpoint()
      vim.fn.writefile({ 'agent edit' }, 'tracked.txt')
      vim.fn.writefile({ 'agent-created file' }, 'new.txt')
      review.review()
      assert.equal(2, #review.__changed_files)
      assert.is_true(vim.wo.diff)
      review.close_diff()
      review.revert_all()
      assert.same({ 'pre-existing edit' }, vim.fn.readfile('tracked.txt'))
      assert.is_nil(vim.loop.fs_stat('new.txt'))
      assert.equal('', git('diff', '--cached'))

      vim.cmd.cd(path .. '/nested')
      table.insert(snapshots, snapshot(vim.fn.getcwd()))
      review.set_breakpoint()
      vim.fn.writefile({ 'agent edit' }, 'tracked.txt')
      review.review()
      local head_buf = vim.fn.winbufnr(vim.fn.winnr('h'))
      assert.same({ 'nested base' }, vim.api.nvim_buf_get_lines(head_buf, 0, -1, false))
      review.close_diff()
      review.revert_all()
      assert.same({ 'nested base' }, vim.fn.readfile('tracked.txt'))
      assert.same({ 'pre-existing edit' }, vim.fn.readfile('../tracked.txt'))
    end
    local container = root .. '/container'
    git('init', '--bare', '-q', container .. '/.bare')
    vim.fn.writefile({ 'gitdir: ./.bare' }, container .. '/.git')
    for _, path in ipairs({ container, root }) do
      vim.cmd.cd(path)
      table.insert(snapshots, snapshot(path))
      review.set_breakpoint()
      local message
      vim.notify = function(text) message = text end
      review.review()
      assert.equal('Error: Not in a git project.', message)
      assert.is_nil(vim.loop.fs_stat(snapshot(path)))
    end
  end)
end)
