return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  build = ":TSUpdate",
  dependencies = {
    "nvim-treesitter/nvim-treesitter-context",
  },
  config = function()
    local treesitter = require("nvim-treesitter")

    -- Mason ships an x64 Tree-sitter CLI. Prefer the native ARM64 wrapper for
    -- parser builds so the generated DLL matches the ARM64 Neovim process.
    -- Windows only: PATH is ";"-separated there. On macOS/Linux (":") this
    -- collapsed PATH into one bogus entry and hid Mason's LSP binaries.
    if vim.fn.has("win32") == 1 then
      local local_bin = vim.fn.expand("~/.local/bin")
      local mason_bin = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin")
      local path = vim.split(vim.env.PATH or "", ";", { plain = true })
      path = vim.tbl_filter(function(entry)
        return entry ~= "" and vim.fs.normalize(entry) ~= vim.fs.normalize(mason_bin)
      end, path)
      vim.env.PATH = local_bin .. ";" .. table.concat(path, ";")
      local compiler = vim.fs.joinpath(local_bin, "nvim-tree-sitter-cc.cmd")
      if vim.fn.executable(compiler) == 1 then
        vim.env.CC = compiler
      end
    end

    treesitter.setup()

    vim.api.nvim_create_autocmd("FileType", {
      pattern = { "javascript", "typescript", "typescriptreact", "cs", "python", "markdown" },
      callback = function(args)
        local lang = vim.treesitter.language.get_lang(args.match)
        if not lang or not vim.treesitter.language.add(lang) then
          return
        end

        vim.treesitter.start()

        -- Only hand indenting to Treesitter when the language actually ships an
        -- `indents` query. Without one, indentexpr() returns 0 for every line
        -- (c_sharp has no indents.scm), which silently breaks newline indent and
        -- clobbers the working runtime indent file.
        if vim.treesitter.query.get(lang, "indents") then
          vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
      end,
    })

    -- Override Treesitter's [[ and ]] mappings to prioritize LSP diagnostics
    vim.api.nvim_create_autocmd("FileType", {
      pattern = "python",
      callback = function()
        local opts = { noremap = true, silent = true, buffer = true }
        vim.keymap.set("n", "[[", "<cmd>lua vim.diagnostic.goto_prev()<CR>", opts)
        vim.keymap.set("n", "]]", "<cmd>lua vim.diagnostic.goto_next()<CR>", opts)
      end,
    })

    -- Treesitter context setup
    require("treesitter-context").setup()
  end,
}
