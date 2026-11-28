{
  pkgs,
  inputs,
  ...
}: let
  # GameMode's start/end hook (run as root through pkexec): CPU energy
  # performance preference to `performance` for the game, then back to what
  # it was (balance_performance by default; on the laptop whatever its power
  # management set). No-op on CPUs without EPP.
  cpuEpp = pkgs.writeShellScript "gamemode-cpu-epp" ''
    set -eu
    saved=/run/gamemode-cpu-epp
    shopt -s nullglob
    files=(/sys/devices/system/cpu/cpu[0-9]*/cpufreq/energy_performance_preference)
    [ ''${#files[@]} -gt 0 ] || exit 0
    case "''${1:-}" in
      start)
        [ -e "$saved" ] || cat "''${files[0]}" >"$saved"
        for f in "''${files[@]}"; do echo performance >"$f"; done
        ;;
      end)
        [ -e "$saved" ] || exit 0
        epp=$(cat "$saved")
        for f in "''${files[@]}"; do echo "$epp" >"$f"; done
        rm -f "$saved"
        ;;
      *) exit 2 ;;
    esac
  '';
in {
  # Provides programs.steam.platformOptimizations.
  imports = [inputs.nix-gaming.result.nixosModules.platformOptimizations];

  programs.gamemode = {
    enable = true;
    settings = {
      # Leave the governor alone: on amd-pstate-epp, gamemode's switch to
      # `performance` and back leaves the EPP at `performance` until reboot.
      # Set the EPP directly instead, and put back whatever it was.
      general = {
        desiredgov = "powersave";
        defaultgov = "powersave";
      };
      custom = {
        start = "/run/wrappers/bin/pkexec ${cpuEpp} start";
        end = "/run/wrappers/bin/pkexec ${cpuEpp} end";
      };
    };
  };
  # Only this helper, only for the active local session, without a password.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.policykit.exec" &&
          action.lookup("program") == "${cpuEpp}" &&
          subject.local && subject.active && subject.isInGroup("gamemode")) {
        return polkit.Result.YES;
      }
    });
  '';
  programs.gamescope.enable = true;
  users.users.muhammad.extraGroups = ["gamemode"];
  programs.steam = {
    enable = true;
    package = pkgs.steam.override {
      # Steam's sandbox shares the host's /tmp: under gamescope (Gaming Mode),
      # Steam asks gamescope for a screenshot at /tmp/steamXXXXXX.png and then
      # reads it back; with a private /tmp it never finds the file (the
      # shutter sound plays, nothing is saved).
      privateTmp = false;
      # The Steam client runs in a pressure-vessel container, which only
      # brings in the host's GBM backends when it can find them: NixOS keeps
      # them in /run/opengl-driver*/lib/gbm, where it doesn't look. Without
      # NVIDIA's backend, game recording ("Couldn't create GBM device") falls
      # back to copying every frame through the CPU. Each libgbm skips the
      # other architecture's directory.
      extraEnv.GBM_BACKENDS_PATH = "/run/opengl-driver/lib/gbm:/run/opengl-driver-32/lib/gbm";
      # The wrapper sets LD_PRELOAD itself (extest), overwriting the caller's.
      # STEAM_NO_EXTEST (Gaming Mode): leave extest out. It only makes Steam
      # Input's emulated mouse/keyboard (XTest) work on a Wayland desktop;
      # gamescope's Xwayland takes XTest itself, and there extest panicked in
      # XTestFakeButtonEvent (src/wayland.rs), aborting Steam.
      # STEAM_EXTRA_LD_PRELOAD: a library to preload in front (Gaming Mode on
      # the desktop: steam-ui-fix.nix).
      extraProfile = ''
        if [ -n "''${STEAM_NO_EXTEST:-}" ]; then
          unset LD_PRELOAD
        fi
        if [ -n "''${STEAM_EXTRA_LD_PRELOAD:-}" ]; then
          export LD_PRELOAD="$STEAM_EXTRA_LD_PRELOAD''${LD_PRELOAD:+:$LD_PRELOAD}"
        fi
      '';
    };
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];
    localNetworkGameTransfers.openFirewall = true;
    extest.enable = true;
    protontricks.enable = true;
    platformOptimizations.enable = true;
  };
}
