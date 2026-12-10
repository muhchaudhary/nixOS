# Easy Anti-Cheat Linux v2 (Fortnite's Linux beta): an extra "NixOS EAC" boot
# entry, built by eacnix (the `eacnix` pin), that boots this same system on
# Bazzite's signed kernel through Fedora's Microsoft-signed shim and grub, with
# Universal Blue's signed NVIDIA open modules. The normal boot is unchanged.
#
# EAC only accepts it with Secure Boot on. The normal systemd-boot entry is
# unsigned, so Secure Boot stays off day to day and goes on only for this:
#   one-time: sudo eacnix-enroll-mok, reboot, "Enroll MOK" in MokManager
#             sudo easyanticheat_eos authorizeuser --uid=1000   (in the EAC boot)
#   to play:  BIOS → Secure Boot on → F11 → "NixOS EAC"; check with sudo eacnix-check
#   after:    BIOS → Secure Boot off (the normal entry won't boot with it on)
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  # Epic's EAC service: one binary that is both its installer and the
  # socket-activated service. Only the service half runs here; the units its
  # installer would write to /usr/lib/systemd are declared below instead.
  # Epic's CDN may republish under the same URL: if the hash stops matching,
  # `nix store prefetch-file <url>` and update it.
  easyanticheat_eos = pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "easyanticheat_eos";
    version = "0-unstable-2026-12-04";
    src = pkgs.fetchurl {
      url = "https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup";
      hash = "sha256-98oWSxibiBl+2KcEG65UMQ9R2FntJoU8g3A+G+jUWAw=";
    };
    dontUnpack = true;
    nativeBuildInputs = [pkgs.autoPatchelfHook];
    buildInputs = [(lib.getLib pkgs.systemdMinimal) pkgs.libgcc];
    installPhase = "install -Dm555 ${finalAttrs.src} $out/bin/easyanticheat_eos";
    meta = {
      license = lib.licenses.unfree;
      mainProgram = "easyanticheat_eos";
      platforms = ["x86_64-linux"];
    };
  });
  # eacnix's packages unpack RPMs with `rpm` in nativeBuildInputs, but nixpkgs'
  # rpm now has a `dev` output, which stdenv picks there instead of the one
  # with rpm2cpio ("do not know how to unpack source archive …rpm"). Hand them
  # an `rpm` that is just rpm2cpio, through the pkgs the module sees, rather
  # than overlaying rpm for the whole system.
  rpm2cpioOnly = pkgs.runCommand "rpm2cpio" {} ''
    mkdir -p $out/bin
    ln -s ${pkgs.rpm}/bin/rpm2cpio $out/bin/rpm2cpio
  '';
  eacnixModule = lib.setDefaultModuleLocation "${inputs.eacnix.src}/modules/eacnix.nix" (
    {
      config,
      options,
      lib,
      pkgs,
      ...
    } @ args:
      import "${inputs.eacnix.src}/modules/eacnix.nix" (args
        // {
          pkgs = pkgs // {callPackage = pkgs.newScope {rpm = rpm2cpioOnly;};};
        })
  );
in {
  imports = [eacnixModule];

  # eacnix builds NVIDIA's userspace with nvidiaPackages.mkDriver, which asks
  # for this. (Set here, not in nilla.nix: nilla-utils hands nixpkgs.config
  # through wrapped in mkDefault, and nested values like this one stay wrapped.)
  nixpkgs.config.nvidia.acceptLicense = true;

  eacnix = {
    enable = true;
    # Fedora ships no signed NVIDIA modules; Bazzite's kernel comes with
    # Universal Blue's signed open ones (and NVIDIA's userspace to match).
    vendor = "bazzite";
    nvidia.enable = true;
    # List "NixOS EAC" in the firmware's boot menu (F11).
    boot.addToBootOrder = true;
  };

  specialisation.eac.configuration = {
    # EAC wants kexec disabled from boot, not by a sysctl set later by systemd
    # (eacnix's default, which EAC rejects).
    boot.kernelParams = ["sysctl.kernel.kexec_load_disabled=1"];

    environment.systemPackages = [easyanticheat_eos];

    # The units embedded in Epic's binary. Users who may play are files in
    # /var/lib/easyanticheat_eos/authorizedusers/ (`authorizeuser --uid=`).
    systemd.sockets.easyanticheat_eos = {
      description = "Easy Anti-Cheat (Epic Online Services) - starts the anti-cheat service when a protected game launches";
      documentation = ["https://easy.ac"];
      socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
      wantedBy = ["sockets.target"];
      upheldBy = ["sockets.target"];
    };
    systemd.services.easyanticheat_eos = {
      description = "Easy Anti-Cheat (Epic Online Services)";
      documentation = ["https://easy.ac"];
      requires = ["easyanticheat_eos.socket"];
      startLimitIntervalSec = 10;
      startLimitBurst = 20;
      environment.EAC_MODE_SERVICE = "1";
      serviceConfig = {
        ExecStart = lib.getExe easyanticheat_eos;
        Type = "notify";
        NotifyAccess = "main";
        NonBlocking = true;
        TimeoutStartSec = 10;
        StateDirectory = "easyanticheat_eos";
      };
    };
  };
}
