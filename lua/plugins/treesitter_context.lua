-- Pin the enclosing block header (e.g. a Jenkins `stage('...')`) at the top of the window while scrolling.
return {
  'nvim-treesitter/nvim-treesitter-context',
  event = 'VeryLazy',
  opts = {
    max_lines = 4,
    multiline_threshold = 1,
    trim_scope = 'outer',
  },
  keys = {
    {
      '<leader>tc',
      '<cmd>TSContext toggle<cr>',
      desc = 'Toggle treesitter context',
    },
    {
      '[c',
      function()
        require('treesitter-context').go_to_context(vim.v.count1)
      end,
      desc = 'Jump to context',
    },
  },
}
