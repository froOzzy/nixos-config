{ config, pkgs, ... }:

let
  # Абсолютный путь к конфигу
  niriConfigPath = "/home/vladislav/.config/nixos-config/modules/environments/niri/config.kdl";
  noctaliaConfigPath = "/home/vladislav/.config/nixos-config/modules/environments/niri/config.toml";
  noctaliaColorPath = "/home/vladislav/.config/nixos-config/modules/environments/niri/cosmic.json";
  lucioleTemplatePath = "/home/vladislav/.config/nixos-config/modules/environments/niri/luciole.toml";
in

{
  xdg.mimeApps = {
    enable = true;
    defaultApplications."inode/directory" = [ "dev.noctalia.luciole.desktop" ];
  };

  # Используем home.file вместо xdg.configFile, чтобы избежать ошибки '$HOME'
  home.file.".config/niri/config.kdl" = {
    source = config.lib.file.mkOutOfStoreSymlink niriConfigPath;
  };

  home.file.".config/noctalia/config.toml" = {
    source = config.lib.file.mkOutOfStoreSymlink noctaliaConfigPath;
  };

  home.file.".config/noctalia/palettes/cosmic.json" = {
    source = config.lib.file.mkOutOfStoreSymlink noctaliaColorPath;
  };

  home.file.".config/noctalia/templates/luciole.toml" = {
    source = config.lib.file.mkOutOfStoreSymlink lucioleTemplatePath;
  };


  # Курсор
  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    
    package = pkgs.pop-icon-theme;
    name = "Pop";
    size = 24;
  };

  gtk = {
    enable = true;
  };
}
