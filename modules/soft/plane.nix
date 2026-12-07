{ pkgs, ... }:

{
  xdg.desktopEntries.plane = {
    name = "Plane";
    exec = "${pkgs.chromium}/bin/chromium --app=https://plane.osintforce.ru/";
    icon = "${./plane.png}";
    terminal = false;
    categories = [ "Office" "ProjectManagement" ];
  };
}
