local M = {}

local files = { "compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml" }

function M.root(path)
  return vim.fs.root(path, files)
end

return M
