{ pkgs, ... }:

{
  programs.niri.enable = true;
  programs.luciole.enable = true;
  services.displayManager.noctalia-greeter.enable = true;

  environment.systemPackages = with pkgs; [
    noctalia
  ];
}
