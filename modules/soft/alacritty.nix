{ pkgs, ... }:

{
  programs.alacritty = {
    enable = true;
    settings = {
      env = {
        TERM = "xterm-256color";
      };
      terminal = {
        shell = {
          program = "${pkgs.fish}/bin/fish";
          args = [ "--login" ];
        };
      };
      window = {
        opacity = 0.95;
        padding = { x = 15; y = 15; };
      };
      font = {
        size = 10;
      };
      colors = {
        primary = { background = "#1a1b26"; foreground = "#a9b1d6"; };
        normal = {
          black = "#32344a"; blue = "#7aa2f7"; cyan = "#449dab";
          green = "#9ece6a"; magenta = "#ad8ee6"; red = "#f7768e";
          white = "#787c99"; yellow = "#e0af68";
        };
        bright = {
          black = "#444b6a"; blue = "#7da6ff"; cyan = "#0db9d7";
          green = "#b9f27c"; magenta = "#bb9af7"; red = "#ff7a93";
          white = "#acb0d0"; yellow = "#ff9e64";
        };
      };
    };
  };
}
