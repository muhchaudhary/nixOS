{pkgs, ...}: {
  services.mpris-proxy.enable = true;

  home.packages = with pkgs; [
    (mpv.override {scripts = [mpvScripts.mpris];})
    jellyfin-mpv-shim
    totem
    cheese
    spotify
  ];
  programs.cava.enable = true;
}
