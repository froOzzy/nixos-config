
{ pkgs, config, ... }:

{
  home-manager.users."vladislav" = { pkgs, ... }: {
    home.packages = with pkgs; [
      docker
      docker-compose
      bitwarden-desktop
      obsidian
      cosmic-store
      sublime3
      qbittorrent
      onlyoffice-desktopeditors
      telegram-desktop
      pre-commit
      kubectl
      k9s
      qwen-code
      uv
      unzip
      nodejs
      grim
      marktext
    ];

    imports = [
      ./modules/environments/cosmic/home.nix
      ./modules/environments/niri/home.nix
      #./modules/soft/alacritty.nix
      ./modules/soft/ghostty.nix
      ./modules/soft/fish.nix
      ./modules/soft/firefox.nix
      ./modules/soft/plane.nix
      ./modules/soft/lazygit.nix
      ./modules/soft/nvim/neovim.nix
      ./modules/soft/pycharm.nix
      ./modules/soft/thunderbird.nix
      ./modules/soft/filezilla.nix
      ./modules/soft/screenshot.nix
      ./modules/soft/codex.nix
      ./modules/soft/codex-isolated.nix
      ./modules/soft/lazygit.nix
    ];

    home.sessionVariables = {
      SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";
    };

    systemd.user.sessionVariables = {
      SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";
    };

    home.stateVersion = "26.05";
  };
}
