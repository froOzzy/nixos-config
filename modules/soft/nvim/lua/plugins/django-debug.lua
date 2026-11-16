return {
  {
    "mfussenegger/nvim-dap",
    cmd = { "DjangoDebugPaths" },
    opts = function()
      local dap = require("dap")
      dap.adapters.django_docker = {
        type = "server",
        host = "127.0.0.1",
        port = 5678,
      }
      dap.configurations.python = dap.configurations.python or {}
      table.insert(dap.configurations.python, {
        name = "Django: Docker (debug)",
        type = "django_docker",
        request = "attach",
        django = true,
        justMyCode = true,
        pathMappings = function()
          return require("config.django_debug").path_mappings()
        end,
      })
      vim.api.nvim_create_user_command("DjangoDebugPaths", function()
        local ok, result = pcall(require("config.django_debug").path_mappings)
        if ok then
          vim.notify(vim.inspect(result), vim.log.levels.INFO)
        else
          vim.notify(tostring(result), vim.log.levels.ERROR)
        end
      end, { desc = "Show Docker debug path mappings", force = true })
    end,
  },
}
