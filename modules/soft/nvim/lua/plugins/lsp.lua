return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      setup = {
        pyright = function(server, opts)
          vim.lsp.config(server, opts)
          vim.lsp.enable(server)
          return true
        end,
      },
      servers = {
        pyright = {
          mason = false,
          root_dir = function(bufnr, on_dir)
            require("config.pyright_docker").root_dir(bufnr, on_dir)
          end,
          on_init = function(client)
            require("config.pyright_docker").configure(client)
          end,
          settings = {
            python = {
              analysis = {
                typeCheckingMode = "off",
                autoSearchPaths = true,
                useLibraryCodeForTypes = true,
                diagnosticMode = "workspace",
                disable = {
                  "unusedImport",
                  "unusedVariable",
                  "undefinedVariable",
                  "reportMissingImports",
                  "reportUnusedImport",
                  "reportUnusedVariable",
                  "reportUnusedClass",
                  "reportUnusedFunction",
                },
                autoFormat = false,
              },
            },
          },
          capabilities = {
            documentFormattingProvider = false,
          },
        },
        ruff = {
          filetypes = { "python" },
          single_file_support = true,
          init_options = { settings = { format = { enabled = true } } },
          capabilities = { documentFormattingProvider = true },
          keys = {
            {
              "<leader>co",
              LazyVim.lsp.action["source.organizeImports"],
              desc = "Organize Imports",
            },
          },
        },
      },
    },
  },
}
