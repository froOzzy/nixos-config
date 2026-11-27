local M = {}
local compose = require("config.compose")
local uv = vim.uv
local syncing = {}
local last_error

local function report_error(err)
  last_error = "PyrightDocker: " .. tostring(err)
  vim.notify(last_error, vim.log.levels.ERROR)
end

function M.show_error()
  if not last_error then
    vim.notify("PyrightDocker: no error recorded in this Neovim session")
    return
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(last_error, "\n", { plain = true }))
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  vim.cmd.split()
  vim.api.nvim_win_set_buf(0, buf)
end

local python_paths = [[
import json, os, site, sys
site_dirs = {os.path.realpath(path) for path in site.getsitepackages() + [site.getusersitepackages()] if path}
print(json.dumps(list(dict.fromkeys(
    os.path.realpath(path) for path in sys.path if path and os.path.isdir(path)
    and (os.path.realpath(path) in site_dirs or os.path.basename(path) in ("site-packages", "dist-packages"))
))))
]]

local function cache_dir(root)
  return vim.fs.joinpath(vim.fn.stdpath("cache"), "pyright-docker", vim.fn.sha256(uv.fs_realpath(root) or root))
end

function M.root_dir(bufnr, on_dir)
  local markers = vim.lsp.config.pyright.root_markers
  local root = vim.fs.root(bufnr, markers)
  local compose_root = compose.root(bufnr)
  if compose_root and (not root or (root ~= compose_root and not vim.startswith(root, compose_root .. "/"))) then
    root = compose_root
  end
  on_dir(root)
end

function M.configure(client)
  local root = client.config.root_dir and compose.root(client.config.root_dir)
  if not root then
    return
  end
  local current = vim.fs.joinpath(cache_dir(root), "current")
  if not uv.fs_stat(current) then
    return
  end
  local settings = vim.deepcopy(client.settings)
  local analysis = settings.python.analysis
  local paths = vim.tbl_filter(function(path)
    return not vim.startswith(path, current .. "/")
  end, analysis.extraPaths or {})
  local index = 1
  local path = vim.fs.joinpath(current, tostring(index))
  while uv.fs_stat(path) do
    paths[#paths + 1] = path
    index = index + 1
    path = vim.fs.joinpath(current, tostring(index))
  end
  analysis.extraPaths = paths
  client.settings = settings
  client:notify("workspace/didChangeConfiguration", { settings = settings })
end

-- Run Docker asynchronously so large dependency copies do not block the editor.
local function command(root, args, timeout)
  local thread = coroutine.running()
  vim.system(args, { cwd = root, text = true, timeout = timeout }, vim.schedule_wrap(function(result)
    local ok, err = coroutine.resume(thread, result)
    if not ok then
      report_error(err)
    end
  end))
  local result = coroutine.yield()
  if result.code ~= 0 then
    local message = vim.trim(result.stderr or "")
    error(message ~= "" and message or ("Docker exited with code " .. result.code), 0)
  end
  return vim.trim(result.stdout or "")
end

local function lines(output)
  return vim.split(output, "\n", { trimempty = true })
end

local function select_service(services)
  if #services == 1 then
    return services[1]
  end
  local thread = coroutine.running()
  vim.ui.select(services, { prompt = "Compose service for Pyright" }, function(service)
    vim.schedule(function()
      local ok, err = coroutine.resume(thread, service)
      if not ok then
        report_error(err)
      end
    end)
  end)
  return coroutine.yield()
end

local function sync(root, service, python, stage)
  local ids = lines(command(root, { "docker", "compose", "ps", "--status", "running", "-q", service }, 10000))
  assert(#ids == 1, "Expected one running container for Compose service " .. service)
  local container = ids[1]
  local paths = vim.json.decode(command(root, { "docker", "exec", container, python, "-c", python_paths }, 15000))
  assert(#paths > 0, "No active site-packages found for " .. python)
  for index, path in ipairs(paths) do
    local dest = vim.fs.joinpath(stage, tostring(index))
    assert(uv.fs_mkdir(dest, 448))
    command(root, { "docker", "cp", container .. ":" .. path .. "/.", dest }, 300000)
  end
end

local function publish(dir, stage)
  local current = vim.fs.joinpath(dir, "current")
  local old = uv.fs_readlink(current)
  local link = stage .. ".link"
  assert(uv.fs_symlink(vim.fs.basename(stage), link))
  local ok, err = uv.fs_rename(link, current)
  if not ok then
    uv.fs_unlink(link)
    error(err, 0)
  end
  if old and old:match("^packages%-%w+$") then
    vim.fn.delete(vim.fs.joinpath(dir, old), "rf")
  end
end

function M.run(args)
  local file = vim.api.nvim_buf_get_name(0)
  local root = compose.root(file ~= "" and file or vim.fn.getcwd())
  if #args > 2 or not root then
    report_error("use :PyrightDocker [service [python]] inside a Compose project")
    return
  end
  local dir = cache_dir(root)
  if syncing[dir] then
    vim.notify("PyrightDocker: a sync is already running for this project", vim.log.levels.WARN)
    return
  end
  syncing[dir] = true
  coroutine.wrap(function()
    local stage
    local ok, err = pcall(function()
      local services = lines(command(root, { "docker", "compose", "ps", "--status", "running", "--services" }, 10000))
      if #services == 0 then
        error(
          "No running Compose services in " .. root
            .. "\nRun docker compose ps -a from that directory with the same Compose options used to start the project.",
          0
        )
      end
      local service = args[1] or select_service(services)
      if not service then
        return
      end
      assert(vim.tbl_contains(services, service), "Compose service is not running: " .. service)
      vim.fn.mkdir(dir, "p", 448)
      stage = assert(uv.fs_mkdtemp(vim.fs.joinpath(dir, "packages-XXXXXX")))
      sync(root, service, args[2] or "python", stage)
      publish(dir, stage)
      stage = nil

      for _, client in ipairs(vim.lsp.get_clients({ name = "pyright" })) do
        local client_root = client.config.root_dir and compose.root(client.config.root_dir)
        if client_root and cache_dir(client_root) == dir then
          M.configure(client)
        end
      end
      vim.notify("PyrightDocker: synced dependencies from " .. service)
    end)
    syncing[dir] = nil
    if stage then
      vim.fn.delete(stage, "rf")
    end
    if not ok then
      report_error(err)
    end
  end)()
end

return M
