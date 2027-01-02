-- Format on save with conform.nvim. Everything here runs synchronously in BufWritePre,
-- so the file on disk is the formatted one and the buffer is left unmodified.
--
-- Go: gopls formats (gofumpt and the import grouping live in its settings, lsp.lua);
--     imports are organized first with a synchronous code action.
-- JS/TS/JSON: biome (format + organize imports, no lint fixes) in projects with a biome
--     config; otherwise organize imports with ts_ls, then prettier if the project
--     configures it, else ts_ls formatting.
local M = {}

local lazy_available = pcall(require, "lazy")
if not lazy_available then
  return M
end

local biome_configs = { "biome.json", "biome.jsonc" }
local prettier_configs = {
  ".prettierrc", ".prettierrc.json", ".prettierrc.yaml", ".prettierrc.yml",
  ".prettierrc.json5", ".prettierrc.js", ".prettierrc.cjs", ".prettierrc.mjs",
  ".prettierrc.toml", "prettier.config.js", "prettier.config.cjs", "prettier.config.mjs",
}

local js_filetypes = {
  javascript = true, javascriptreact = true, typescript = true, typescriptreact = true,
}

-- Apply a source.organizeImports-style code action from `client_name`, synchronously.
local function organize_imports(bufnr, client_name, kind)
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = client_name })[1]
  if not client then
    return
  end
  local params = {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
    range = {
      start = { line = 0, character = 0 },
      ["end"] = { line = vim.api.nvim_buf_line_count(bufnr), character = 0 },
    },
    context = { only = { kind }, diagnostics = {} },
  }
  local res = client:request_sync("textDocument/codeAction", params, 1000, bufnr)
  for _, action in ipairs(res and res.result or {}) do
    if not action.edit and client:supports_method("codeAction/resolve") then
      local resolved = client:request_sync("codeAction/resolve", action, 1000, bufnr)
      action = resolved and resolved.result or action
    end
    if action.edit then
      vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
    end
  end
end

local function js_formatters(bufnr)
  if vim.fs.root(bufnr, biome_configs) then
    return { "biome", "biome-organize-imports" }
  end
  if vim.fs.root(bufnr, prettier_configs) then
    return { "prettier" }
  end
  return {} -- falls back to ts_ls formatting (lsp_format = "fallback")
end

M.plugins = {
  {
    "stevearc/conform.nvim",
    event = "BufWritePre",
    cmd = "ConformInfo",
    keys = {
      {
        "<leader>f",
        function()
          require("conform").format({ async = true, lsp_format = "fallback" })
        end,
        desc = "Format",
      },
    },
    opts = {
      formatters_by_ft = {
        javascript = js_formatters,
        javascriptreact = js_formatters,
        typescript = js_formatters,
        typescriptreact = js_formatters,
        json = function(bufnr)
          return vim.fs.root(bufnr, biome_configs) and { "biome" } or {}
        end,
        -- go: nothing listed, so gopls formats via lsp_format = "fallback"
      },
      formatters = {
        -- Never format with biome's defaults in a project that doesn't use biome.
        biome = { require_cwd = true },
        ["biome-organize-imports"] = { require_cwd = true },
      },
      format_on_save = function(bufnr)
        local ft = vim.bo[bufnr].filetype
        if ft == "go" then
          organize_imports(bufnr, "gopls", "source.organizeImports")
        elseif js_filetypes[ft] and not vim.fs.root(bufnr, biome_configs) then
          -- organizeImports.ts only sorts and merges; unused imports are a separate action.
          organize_imports(bufnr, "ts_ls", "source.removeUnusedImports.ts")
          organize_imports(bufnr, "ts_ls", "source.organizeImports.ts")
        end
        return { timeout_ms = 3000, lsp_format = "fallback" }
      end,
    },
  },
}

return M
