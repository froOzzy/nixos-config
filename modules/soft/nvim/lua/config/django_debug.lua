local M = {}

local compose_files = { "compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml" }

local function command(args, cwd)
  local result = vim.system(args, { cwd = cwd, text = true }):wait(10000)
  if result.code ~= 0 then
    error("Docker debug: " .. (result.stderr or result.stdout or "command failed"))
  end
  return result.stdout
end

local function contains(parent, child)
  return parent == child or child:sub(1, #parent + 1) == parent .. "/"
end

function M.path_mappings()
  local file = vim.api.nvim_buf_get_name(0)
  local root = vim.fs.root(file ~= "" and file or vim.fn.getcwd(), compose_files)
    or vim.fs.root(vim.fn.getcwd(), compose_files)
  assert(root, "Docker debug: no Compose file found above the current file or working directory")

  local service = vim.g.django_debug_service or "debug"
  local ids = vim.split(vim.trim(command({ "docker", "compose", "ps", "-q", service }, root)), "\n", {
    trimempty = true,
  })
  assert(#ids == 1, "Docker debug: expected one running container for service " .. service)

  local container = vim.json.decode(command({ "docker", "inspect", ids[1] }, root))[1]
  local mappings = {}
  local has_project = false
  for _, mount in ipairs(container.Mounts or {}) do
    if mount.Type == "bind" and vim.fn.isdirectory(mount.Source) == 1 then
      -- Include project mounts and nested overrides, excluding SSH and unrelated directories.
      if contains(root, mount.Source) or contains(mount.Source, root) then
        mappings[#mappings + 1] = { localRoot = mount.Source, remoteRoot = mount.Destination }
        has_project = has_project or contains(mount.Source, root)
      end
    end
  end
  assert(has_project, "Docker debug: project is not bind-mounted from this host; explicit mappings are needed")
  table.sort(mappings, function(a, b)
    if #a.localRoot == #b.localRoot then
      return a.localRoot < b.localRoot
    end
    return #a.localRoot > #b.localRoot
  end)
  return mappings
end

return M
