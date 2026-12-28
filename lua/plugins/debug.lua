-- debug.lua
--
-- DAP (debug adapter protocol) for debugging code. Primarily Go/Python/Rust.

return {
  'mfussenegger/nvim-dap',
  dependencies = {
    'rcarriga/nvim-dap-ui',
    'nvim-neotest/nvim-nio',
    'williamboman/mason.nvim',
    'jay-babu/mason-nvim-dap.nvim',
    'leoluz/nvim-dap-go',
    'mfussenegger/nvim-dap-python',
  },
  keys = function(_, keys)
    local dap = require 'dap'
    local dapui = require 'dapui'
    return {
      { '<F9>', dap.continue, desc = 'Debug: Start/Continue' },
      { '<leader>dc', dap.continue, desc = '[D]ebug: [C]ontinue' },
      { '<F7>', dap.step_into, desc = 'Debug: Step Into' },
      { '<F8>', dap.step_over, desc = 'Debug: Step Over' },
      { '<S-F7>', dap.step_out, desc = 'Debug: Step Out' },
      { '<leader>b', dap.toggle_breakpoint, desc = 'Debug: Toggle Breakpoint' },
      {
        '<leader>B',
        function()
          dap.set_breakpoint(vim.fn.input 'Breakpoint condition: ')
        end,
        desc = 'Debug: Conditional Breakpoint',
      },
      { '<F6>', dapui.toggle, desc = 'Debug: Toggle DAP UI' },
      { '<leader>du', dapui.toggle, desc = '[D]ebug: Toggle [U]I' },
      { '<leader>de', dapui.eval, desc = '[D]ebug: [E]val expression' },
      { '<leader>dt', dap.terminate, desc = '[D]ebug: [T]erminate session' },
      { '<leader>dC', dap.run_to_cursor, desc = '[D]ebug: Run to [C]ursor' },
      unpack(keys),
    }
  end,
  config = function()
    local dap = require 'dap'
    local dapui = require 'dapui'

    require('mason-nvim-dap').setup {
      automatic_installation = true,
      handlers = {},
      ensure_installed = { 'delve', 'codelldb', 'python' },
    }

    dapui.setup {
      mappings = {
        expand = { '<CR>', '<2-LeftMouse>', 'l', 'h' },
        open = 'o',
        remove = 'd',
        edit = 'e',
        repl = 'r',
        toggle = 't',
      },
      icons = { expanded = '▾', collapsed = '▸', current_frame = '*' },
      controls = {
        icons = {
          play = '▶',
          pause = '⏸',
          terminate = '⏹',
          step_into = '',
          step_over = '',
          step_out = '',
          step_back = '',
          run_last = '',
          disconnect = '',
        },
      },
      layouts = {
        {
          elements = {
            { id = 'scopes', size = 0.25 },
            { id = 'breakpoints', size = 0.25 },
            { id = 'stacks', size = 0.25 },
            { id = 'watches', size = 0.25 },
          },
          position = 'right',
          size = 40,
        },
        {
          elements = { { id = 'repl', size = 0.5 }, { id = 'console', size = 0.5 } },
          position = 'bottom',
          size = 10,
        },
      },
    }

    vim.api.nvim_set_hl(0, 'DapBreak', { fg = '#e51400' })
    vim.api.nvim_set_hl(0, 'DapStop', { fg = '#ffcc00' })
    local breakpoint_icons = vim.g.have_nerd_font
        and { Breakpoint = '', BreakpointCondition = '', BreakpointRejected = '', LogPoint = '', Stopped = '' }
      or { Breakpoint = '●', BreakpointCondition = '⊜', BreakpointRejected = '⊘', LogPoint = '◆', Stopped = '⭔' }
    for type, icon in pairs(breakpoint_icons) do
      local tp = 'Dap' .. type
      local hl = (type == 'Stopped') and 'DapStop' or 'DapBreak'
      vim.fn.sign_define(tp, { text = icon, texthl = hl, numhl = hl })
    end

    dap.listeners.after.event_initialized['dapui_config'] = dapui.open
    dap.listeners.before.event_terminated['dapui_config'] = dapui.close
    dap.listeners.before.event_exited['dapui_config'] = dapui.close

    dap.configurations.rust = {
      {
        name = 'Launch Rust Executable',
        type = 'codelldb',
        request = 'launch',
        program = function()
          local cwd = vim.fn.getcwd()
          local projectName = vim.fn.fnamemodify(cwd, ':t')
          local build_output = vim.fn.system 'cargo build'
          if vim.v.shell_error ~= 0 then
            print('Build failed:\n' .. build_output)
            return nil
          else
            print 'Build succeeded!'
          end
          local default_exec = cwd .. '/target/debug/' .. projectName
          return vim.fn.input('Path to executable: ', default_exec, 'file')
        end,
        cwd = '${workspaceFolder}',
        stopOnEntry = false,
      },
    }

    -- Resolve debugpy Python: prefer Mason-managed install, fall back to legacy location.
    -- Mason installs debugpy under its packages directory with its own venv.
    local mason_debugpy = vim.fn.stdpath 'data' .. '/mason/packages/debugpy/venv/bin/python'
    local legacy_debugpy = vim.fn.stdpath 'data' .. '/debugpy/bin/python'
    local debugpy_python = vim.fn.executable(mason_debugpy) == 1 and mason_debugpy or legacy_debugpy
    require('dap-python').setup(debugpy_python)
    require('dap-python').test_runner = 'pytest'

    -- uv-based launch options. They show up in the <leader>dc picker next to the defaults.
    -- The debuggee only needs the interpreter; debugpy is injected from the Mason venv.
    local function uv_python(args)
      local out = vim.fn.systemlist(vim.list_extend({ 'uv' }, args))
      if vim.v.shell_error ~= 0 then
        vim.notify('uv failed:\n' .. table.concat(out, '\n'), vim.log.levels.ERROR)
        return nil
      end
      return out[#out]
    end

    table.insert(dap.configurations.python, {
      type = 'python',
      request = 'launch',
      name = 'Launch file (uv: project env)',
      program = '${file}',
      -- .venv in the project if there is one, otherwise a uv-managed/system python.
      pythonPath = function()
        return uv_python { 'python', 'find' }
      end,
    })

    table.insert(dap.configurations.python, {
      type = 'python',
      request = 'launch',
      name = 'Launch file (uv: temporary env)',
      program = '${file}',
      -- Prompts for packages (space separated, may be empty) and asks uv for the
      -- interpreter of an ephemeral `uv run --with ...` env. uv caches these envs, so
      -- repeat runs with the same packages are instant. --no-project ignores any
      -- pyproject.toml in the cwd.
      pythonPath = function()
        local pkgs = vim.fn.input 'uv packages (space separated, empty for none): '
        local args = { 'run', '--no-project', '--quiet' }
        for _, pkg in ipairs(vim.split(pkgs, '%s+', { trimempty = true })) do
          vim.list_extend(args, { '--with', pkg })
        end
        vim.list_extend(args, { 'python', '-c', 'import sys; print(sys.executable)' })
        return uv_python(args)
      end,
    })

    -- Conda launch option. Lists base and every env under the conda install and asks which
    -- interpreter to run the file with. Set CONDA_ROOT if conda lives somewhere else.
    local function conda_envs()
      local root = vim.env.CONDA_ROOT or '/opt/miniconda3'
      local envs = { { name = 'base', python = root .. '/bin/python' } }
      for _, dir in ipairs(vim.fn.glob(root .. '/envs/*', false, true)) do
        table.insert(envs, { name = vim.fn.fnamemodify(dir, ':t'), python = dir .. '/bin/python' })
      end
      return vim.tbl_filter(function(env)
        return vim.fn.executable(env.python) == 1
      end, envs)
    end

    -- Popup picker (telescope, through ui-select). nvim-dap accepts a suspended coroutine as a
    -- config value and waits for it to resume `dap_co` with the result.
    local function pick_conda_python()
      return coroutine.create(function(dap_co)
        local envs = conda_envs()
        if #envs == 0 then
          vim.notify('No conda envs found', vim.log.levels.ERROR)
          coroutine.resume(dap_co, dap.ABORT)
          return
        end
        vim.ui.select(envs, {
          prompt = 'Conda env',
          format_item = function(env)
            return env.name
          end,
        }, function(env)
          coroutine.resume(dap_co, env and env.python or dap.ABORT)
        end)
      end)
    end

    -- Git toplevel of the current file, which for a linked worktree is the worktree itself.
    local function file_repo_root()
      local out = vim.fn.systemlist { 'git', '-C', vim.fn.expand '%:p:h', 'rev-parse', '--show-toplevel' }
      return vim.v.shell_error == 0 and out[1] or nil
    end

    table.insert(dap.configurations.python, {
      type = 'python',
      request = 'launch',
      name = 'Launch file (conda: pick env)',
      program = '${file}',
      cwd = function()
        return file_repo_root() or vim.fn.getcwd()
      end,
      -- An env can have one checkout hardwired onto sys.path (a .pth file). PYTHONPATH comes
      -- before it, so imports resolve to the checkout or worktree that holds the file.
      env = function()
        local root = file_repo_root()
        if not root then
          return {}
        end
        local inherited = vim.env.PYTHONPATH
        return { PYTHONPATH = inherited and (root .. ':' .. inherited) or root }
      end,
      pythonPath = pick_conda_python,
    })
    require('dap-go').setup {
      delve = { detached = vim.fn.has 'win32' == 0 },
    }
  end,
}
