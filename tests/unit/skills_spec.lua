require('goose.context') -- Load dependencies before the fixture changes cwd.
local module_path = vim.fn.fnamemodify(vim.api.nvim_get_runtime_file('lua/goose/skills.lua', false)[1], ':p')
describe('goose.skills discovery', function()
  local root, cwd, expand
  before_each(function()
    root, cwd, expand = vim.fn.tempname(), vim.fn.getcwd(), vim.fn.expand
    vim.fn.mkdir(root, 'p')
    vim.cmd.cd(root)
    vim.fn.expand = function(path, ...)
      return path:sub(1, 2) == '~/' and root .. '/home/' .. path:sub(3) or expand(path, ...)
    end
  end)
  after_each(function()
    vim.fn.expand = expand
    vim.cmd.cd(cwd)
    vim.fn.delete(root, 'rf')
  end)

  it('discovers shared symlinks, skips invalid targets and keeps project precedence', function()
    local function skill(path, name, description)
      vim.fn.mkdir(path, 'p')
      vim.fn.writefile({ '---', 'name: ' .. name, 'description: ' .. description, '---' }, path .. '/SKILL.md')
    end
    local shared = root .. '/home/.agents/skills'
    skill(root .. '/.agents/skills/priority', 'priority', 'project')
    skill(root .. '/.goose/skills/legacy', 'legacy', 'compatible')
    skill(shared .. '/priority', 'priority', 'global')
    skill(root .. '/home/.config/agents/skills/configured', 'configured', 'global config')
    skill(root .. '/source', 'shared-example', 'symlink')
    assert(vim.loop.fs_symlink(root .. '/source', shared .. '/linked'))
    assert(vim.loop.fs_symlink(root .. '/missing', shared .. '/dangling'))
    vim.fn.writefile({ 'not a directory' }, root .. '/file')
    assert(vim.loop.fs_symlink(root .. '/file', shared .. '/file-link'))
    local found = {}
    for _, item in ipairs(dofile(module_path).get_completable()) do
      found[item.word] = item.menu
    end
    assert.same({
      ['#priority'] = 'project', ['#legacy'] = 'compatible',
      ['#shared-example'] = 'symlink', ['#configured'] = 'global config',
    }, found)
  end)
end)
