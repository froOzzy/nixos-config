# Standalone Home Manager module: copy next to home.nix and import ./codex.nix.
# Source follows master. Flake builds require --impure; use --option tarball-ttl 0 to refresh.
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.codex-isolated;
  # The pinned upstream predates the Nix runtime. Keep its adaptation in this file.
  launcherPatch = pkgs.writeText "codex-nix-runtime.patch" ''
    diff --git a/launcher.py b/launcher.py
    index 104288e..c495453 100755
    --- a/launcher.py
    +++ b/launcher.py
    @@ -33,6 +33,31 @@ TASK_CLIENT = Path('/opt/codex/task-client.py')
     MAX_TASK_OUTPUT = 1024 * 1024
     TASK_TIMEOUT = 900
     MAX_TASK_REQUEST = 16384
    +RUNTIME: dict | None = None
    +HOST_BASH = '/usr/bin/bash'
    +HOST_MAKE = '/usr/bin/make'
    +HOST_GIT = '/usr/bin/git'
    +DIAGNOSTIC_SHELL = False
    +
    +
    +def configure_runtime(path: Path) -> None:
    +    """Load a build-generated Nix runtime; Debian keeps its existing defaults."""
    +    global RUNTIME, PROJECTS, TASK_CLIENT, HOST_BASH, HOST_MAKE, HOST_GIT
    +    data = json.loads(path.read_text(encoding='utf-8'))
    +    if not isinstance(data, dict) or data.get('version') != 1 or data.get('backend') != 'nix':
    +        fail('Некорректная конфигурация Nix runtime')
    +    for key in ('projects', 'task_client', 'bash', 'make', 'git', 'bwrap', 'codex', 'tools', 'closure', 'state'):
    +        if not isinstance(data.get(key), str) or not Path(data[key]).is_absolute():
    +            fail(f'В Nix runtime требуется абсолютный путь: {key}')
    +    environment = data.get('environment', {})
    +    if not isinstance(environment, dict) or not all(isinstance(k, str) and isinstance(v, str)
    +                                                  for k, v in environment.items()):
    +        fail('Некорректное окружение Nix runtime')
    +    RUNTIME = data
    +    PROJECTS = Path(data['projects'])
    +    TASK_CLIENT = Path(data['task_client'])
    +    HOST_BASH, HOST_MAKE = data['bash'], data['make']
    +    HOST_GIT = data['git']
     
     
     def fail(message: str) -> None:
    @@ -77,7 +102,7 @@ def load_policy(policy_path: Path, project: str, *, data: dict | None = None) ->
     
     def git_output(root: Path, *arguments: str) -> str:
         result = subprocess.run(
    -        ['/usr/bin/git', '-C', str(root), *arguments],
    +        [HOST_GIT, '-C', str(root), *arguments],
             text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10,
             env={**os.environ, 'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': '/dev/null'},
         )
    @@ -312,9 +337,9 @@ class TaskBroker:
                 if not script.is_file() or script.is_symlink():
                     fail('Taskfile/Makefile отсутствует или является ссылкой')
                 if self.cfg['runner'] == 'taskfile':
    -                command = ['/usr/bin/bash', str(script), operation, *args]
    +                command = [HOST_BASH, str(script), operation, *args]
                 else:
    -                command = ['/usr/bin/make', '--no-print-directory', '-f', str(script), '--', operation, *args]
    +                command = [HOST_MAKE, '--no-print-directory', '-f', str(script), '--', operation, *args]
                 return self._execute(command)
             except Exception as exc:
                 return {'exit_code': 2, 'output': f'Отказ runner: {exc}'}
    @@ -659,6 +684,8 @@ class LiveSync:
     
     
     def run_bwrap(stage: Path, args: list[str], *, writable: bool = True, broker: TaskBroker | None = None) -> int:
    +    if RUNTIME is not None:
    +        return run_nix_bwrap(stage, args, writable=writable, broker=broker)
         if not (PACKAGE / 'bin/codex').is_file():
             fail(f'Неполный пакет Codex: {PACKAGE}. Выполните sudo ./install.sh')
         for required in ('bin/codex-code-mode-host', 'codex-path/rg', 'codex-package.json'):
    @@ -702,22 +729,88 @@ def run_bwrap(stage: Path, args: list[str], *, writable: bool = True, broker: Ta
             '--setenv', 'TERM', os.environ.get('TERM', 'xterm-256color'),
             '--setenv', 'XDG_CACHE_HOME', '/tmp/.cache',
             '--setenv', 'CODEX_TASK_QUEUE', '/codex-task/queue' if broker is not None else ''',
    -        '--', '/runtime/bin/codex',
    +        '--', *(['/bin/bash', '--noprofile', '--norc'] if DIAGNOSTIC_SHELL else ['/runtime/bin/codex']),
             # A filtered repository may have no .git and default to read-only, which
             # rejects --add-dir. Set a writable default without disabling isolation.
             # Explicit user --sandbox flags or later -c overrides retain precedence.
             *(['-c', 'sandbox_mode="workspace-write"', '--add-dir', '/codex-task/queue']
    -          if broker is not None else []), *args,
    +          if broker is not None and not DIAGNOSTIC_SHELL else []), *args,
         ]
         return subprocess.call(command)
     
     
    +def run_nix_bwrap(stage: Path, args: list[str], *, writable: bool = True,
    +                  broker: TaskBroker | None = None) -> int:
    +    assert RUNTIME is not None
    +    runtime = RUNTIME
    +    for key in ('codex', 'bwrap', 'bash', 'closure'):
    +        if not Path(runtime[key]).is_file():
    +            fail(f'Отсутствует компонент Nix runtime: {runtime[key]}; пересоберите Home Manager')
    +    state = Path(runtime['state']).expanduser()
    +    state.mkdir(parents=True, exist_ok=True, mode=0o700)
    +    state.chmod(0o700)
    +    command = [
    +        runtime['bwrap'], '--unshare-all', '--share-net', '--die-with-parent',
    +        '--new-session', '--cap-drop', 'ALL', '--clearenv', '--tmpfs', '/',
    +        '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/tmp', '--tmpfs', '/run',
    +        '--dir', '/etc', '--dir', '/bin', '--dir', '/usr/bin', '--dir', '/nix/store',
    +        '--dir', '/home/agent/.codex',
    +        '--bind' if writable else '--ro-bind', str(stage), '/workspace',
    +        '--bind', str(state), '/home/agent/.codex', '--chdir', '/workspace',
    +        '--symlink', runtime['tools'], '/tools',
    +        '--symlink', runtime['bash'], '/bin/bash', '--symlink', '/bin/bash', '/bin/sh',
    +        '--symlink', '/tools/bin/env', '/usr/bin/env',
    +    ]
    +    # Mount individual closure roots, never the whole host /nix/store or its DB.
    +    paths = Path(runtime['closure']).read_text(encoding='utf-8').splitlines()
    +    if not paths:
    +        fail('Пустой closure Nix runtime')
    +    for raw in paths:
    +        path = Path(raw)
    +        if not re.fullmatch(r'/nix/store/[0-9a-z]{32}-[^/]+', raw) or not path.exists():
    +            fail(f'Недопустимый путь closure: {raw}')
    +        command += ['--ro-bind', raw, raw]
    +    for item in ('/etc/resolv.conf', '/etc/hosts', '/etc/nsswitch.conf'):
    +        if Path(item).exists():
    +            command += ['--ro-bind', item, item]
    +    if broker is not None:
    +        command += ['--dir', '/codex-task', '--ro-bind', str(broker.directory), '/codex-task',
    +                    '--bind', str(broker.queue), '/codex-task/queue']
    +    environment = dict(runtime.get('environment', {}))
    +    environment.update({
    +        'PATH': '/codex-task:/tools/bin' if broker is not None else '/tools/bin',
    +        'HOME': '/home/agent', 'CODEX_HOME': '/home/agent/.codex',
    +        'XDG_CONFIG_HOME': '/home/agent/.codex/.config', 'XDG_CACHE_HOME': '/tmp/.cache',
    +        'XDG_DATA_HOME': '/home/agent/.codex/.local/share', 'SHELL': '/bin/bash',
    +        'USER': 'agent', 'LOGNAME': 'agent', 'LANG': 'C.UTF-8',
    +        'TERM': os.environ.get('TERM', 'xterm-256color'),
    +        'CODEX_TASK_QUEUE': '/codex-task/queue' if broker is not None else ''',
    +    })
    +    for key, value in environment.items():
    +        command += ['--setenv', key, value]
    +    command += ['--remount-ro', '/', '--']
    +    if DIAGNOSTIC_SHELL:
    +        command += ['/bin/bash', '--noprofile', '--norc', *args]
    +    else:
    +        command += [runtime['codex']]
    +        if broker is not None:
    +            command += ['-c', 'sandbox_mode="workspace-write"', '--add-dir', '/codex-task/queue']
    +        command += args
    +    return subprocess.call(command)
    +
    +
     def main() -> int:
    +    global DIAGNOSTIC_SHELL
         parser = argparse.ArgumentParser(description='Corporate multi-project Codex launcher')
         parser.add_argument('--workspace', type=Path, default=Path.cwd())
    +    parser.add_argument('--runtime-config', type=Path, help=argparse.SUPPRESS)
    +    parser.add_argument('--shell', action='store_true', help='Диагностическая оболочка с политикой проекта')
         known, codex_args = parser.parse_known_args()
    +    if known.runtime_config is not None:
    +        configure_runtime(known.runtime_config)
    +    DIAGNOSTIC_SHELL = known.shell
         # Metadata commands are independent of the current directory and Git.
    -    if codex_args and codex_args[0] in ('--version', '-V', '--help', '-h'):
    +    if not DIAGNOSTIC_SHELL and codex_args and codex_args[0] in ('--version', '-V', '--help', '-h'):
             with tempfile.TemporaryDirectory(prefix='codex-metadata-') as temporary:
                 stage = Path(temporary) / 'workspace'
                 stage.mkdir()
    @@ -762,6 +855,6 @@ def main() -> int:
     if __name__ == '__main__':
         try:
             sys.exit(main())
    -    except (RuntimeError, OSError, yaml.YAMLError) as exc:
    +    except (RuntimeError, OSError, yaml.YAMLError, json.JSONDecodeError) as exc:
             print(f'codex-isolated: {exc}', file=sys.stderr)
             sys.exit(1)
  '';
  launcherSource = pkgs.runCommand "codex-isolated-launcher.py" {
    nativeBuildInputs = [ pkgs.patch pkgs.gnugrep ];
  } ''
    cp ${cfg.source}/launcher.py "$out"
    chmod u+w "$out"
    if ! grep -q '^def configure_runtime(' "$out"; then
      patch --batch "$out" ${launcherPatch}
    fi
  '';
  prepareConfig = pkgs.writeText "codex-prepare-config.py" ''
    """Validate and relocate the shared project registry during the Nix build."""
    import importlib.util
    from pathlib import Path
    import shutil
    import sys
    
    import yaml
    
    
    def prepare(registry_source: Path, policy_source: Path, output: Path, launcher_source: Path) -> None:
        spec = importlib.util.spec_from_file_location('codex_launcher', launcher_source)
        launcher = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(launcher)
        registry = yaml.safe_load(registry_source.read_text(encoding='utf-8'))
        if not isinstance(registry, dict) or registry.get('version') != 1 or not isinstance(registry.get('projects'), dict):
            raise ValueError('Некорректный реестр проектов')
        output.mkdir(parents=True, exist_ok=True)
        shutil.copytree(policy_source, output / 'policy')
        identities = set()
        for name, settings in registry['projects'].items():
            if not isinstance(name, str) or not isinstance(settings, dict):
                raise ValueError('Некорректная запись проекта')
            if settings.get('mode') not in ('restricted', 'workspace') or 'tasks' in settings:
                raise ValueError(f'Некорректный mode или устаревший tasks в реестре: {name}')
            remotes = settings.get('remotes')
            if not isinstance(remotes, list) or not remotes or not all(isinstance(r, str) for r in remotes):
                raise ValueError(f'Не заданы remotes: {name}')
            project_identities = {launcher.normalize_remote(remote) for remote in remotes}
            if identities & project_identities:
                raise ValueError(f'Remote совпадает с другим проектом: {name}')
            identities.update(project_identities)
            raw = settings.get('policy')
            if raw is None and settings['mode'] == 'workspace':
                continue
            if not isinstance(raw, str) or not raw.startswith('/etc/codex/policy/'):
                raise ValueError(f'Ожидается policy: /etc/codex/policy/<имя>.yaml для {name}')
            relative = launcher.normalized_rel(raw.removeprefix('/etc/codex/policy/'))
            policy = output / 'policy' / relative
            data = launcher.read_policy(policy, name)
            launcher.load_tasks(data)
            if settings['mode'] == 'restricted':
                launcher.load_policy(policy, name, data=data)
            settings['policy'] = str(policy)
        (output / 'projects.yaml').write_text(yaml.safe_dump(registry, allow_unicode=True, sort_keys=False), encoding='utf-8')
    
    
    if __name__ == '__main__':
        prepare(*(Path(arg) for arg in sys.argv[1:]))
  '';
  python = pkgs.python3.withPackages (ps:
    [ ps.pyyaml ] ++ lib.optional cfg.playwright.enable ps.playwright
  );
  fontConfig = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
  taskClient = pkgs.writeTextFile {
    name = "codex-task-client";
    executable = true;
    text = lib.replaceStrings [ "#!/usr/bin/python3" ]
      [ "#!${python}/bin/python3" ] (builtins.readFile (cfg.source + "/task-client.py"));
  };
  tools = pkgs.buildEnv {
    name = "codex-isolated-tools";
    paths = (with pkgs; [
      cfg.package bashInteractive coreutils findutils gnugrep gnused gawk
      git ripgrep cacert gnumake nodejs python bubblewrap
    ]) ++ cfg.extraPackages;
  };
  closure = pkgs.closureInfo {
    rootPaths = [ tools taskClient ] ++ lib.optionals cfg.playwright.enable [
      pkgs.playwright-driver.browsers fontConfig
    ];
  };
  # Reuse Debian YAML, relocating policy references into the immutable store.
  configuration = pkgs.runCommand "codex-isolated-configuration" {
    nativeBuildInputs = [ python ];
    registrySource = cfg.registryFile;
    policySource = cfg.policyDirectory;
  } ''
    python3 ${prepareConfig} "$registrySource" "$policySource" "$out" ${launcherSource}
  '';
  runtime = pkgs.writeText "codex-isolated-runtime.json" (builtins.toJSON {
    version = 1;
    backend = "nix";
    projects = "${configuration}/projects.yaml";
    task_client = toString taskClient;
    bash = "${pkgs.bashInteractive}/bin/bash";
    make = "${pkgs.gnumake}/bin/make";
    git = "${pkgs.git}/bin/git";
    bwrap = "${pkgs.bubblewrap}/bin/bwrap";
    codex = "${cfg.package}/bin/codex";
    tools = toString tools;
    closure = "${closure}/store-paths";
    state = "${config.xdg.stateHome}/codex-isolated";
    environment = {
      SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
      GIT_SSL_CAINFO = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    } // lib.optionalAttrs cfg.playwright.enable {
      PLAYWRIGHT_NODEJS_PATH = "${pkgs.nodejs}/bin/node";
      PLAYWRIGHT_BROWSERS_PATH = toString pkgs.playwright-driver.browsers;
      PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
      FONTCONFIG_FILE = toString fontConfig;
    };
  });
  launcher = pkgs.writeShellApplication {
    name = "codex";
    # Host tasks inherit the user's PATH, just as they do on Debian.
    runtimeInputs = [ python pkgs.git pkgs.coreutils pkgs.bashInteractive pkgs.gnumake ];
    text = ''
      umask 077
      exec ${python}/bin/python3 ${launcherSource} --runtime-config ${runtime} \
        ${lib.optionalString (cfg.defaultWorkspace != null)
          "--workspace ${lib.escapeShellArg cfg.defaultWorkspace}"} "$@"
    '';
  };
in {
  options.programs.codex-isolated = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Включить Codex с политиками, Bubblewrap и двусторонней синхронизацией.";
    };
    source = lib.mkOption {
      type = lib.types.path;
      default = builtins.fetchGit {
        url = "https://git.medrocket.ru/public_packages/codex-isolated.git";
        ref = "master";
        allRefs = true;
      };
      description = "Исходники обёртки из master; сборка flakes требует --impure.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.codex;
      description = "Пакет Codex CLI, запускаемый внутри песочницы.";
    };
    registryFile = lib.mkOption {
      type = lib.types.path;
      default = cfg.source + "/projects.yaml";
      description = "Реестр проектов в формате projects.yaml этого репозитория.";
    };
    policyDirectory = lib.mkOption {
      type = lib.types.path;
      default = cfg.source + "/policies";
      description = "Каталог политик, на которые ссылается реестр.";
    };
    defaultWorkspace = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Рабочий каталог по умолчанию; null использует текущий каталог.";
    };
    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Дополнительные инструменты, доступные внутри песочницы.";
    };
    playwright.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Добавить Python Playwright, браузеры и шрифты в песочницу.";
    };
  };
  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = pkgs.stdenv.hostPlatform.isLinux;
      message = "programs.codex-isolated поддерживает только Linux (Bubblewrap).";
    }];
    home.packages = [ launcher ];
  };
}
