{ config, lib, pkgs, ... }:
let
  cfg = config.hardware.mechrevo;
  inherit (config.boot) kernelPackages;
  ppd = config.services.power-profiles-daemon;
  led = "uniwill:multicolor:kbd_backlight";
  setColor = pkgs.writeShellScript "mechrevo-keyboard-color" ''
    set -eu
    cd /sys/class/leds/${led}
    read -r channels < multi_index
    [[ $channels == "red green blue" ]]
    [[ $1 =~ ^#[[:xdigit:]]{6}$ ]]
    # Uniwill uses 0..50 per channel. Preserve the current brightness.
    printf '%d %d %d\n' "$(( (16#''${1:1:2} * 50 + 127) / 255 ))" \
      "$(( (16#''${1:3:2} * 50 + 127) / 255 ))" \
      "$(( (16#''${1:5:2} * 50 + 127) / 255 ))" > multi_intensity
  '';
in
{
  options.hardware.mechrevo = {
    enable = lib.mkEnableOption "Mechrevo laptop support";
    powerProfiles.enable = lib.mkEnableOption "Mechrevo ACPI power profiles";
    keyboard = {
      enable = lib.mkEnableOption "Uniwill keyboard backlight and hotkeys";
      user = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "[a-zA-Z_][a-zA-Z0-9_-]*");
        default = null;
        description = "Optional local user allowed to set the keyboard RGB channels.";
      };
      colorCommand = lib.mkOption {
        type = lib.types.path;
        readOnly = true;
        description = "Executable accepting a single #RRGGBB argument.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf cfg.keyboard.enable {
      boot.extraModulePackages = [ (kernelPackages.callPackage ./uniwill-laptop { }) ];
      boot.kernelModules = [ "uniwill-laptop" ];
      hardware.mechrevo.keyboard.colorCommand = setColor;
      services.udev.extraRules = lib.optionalString (cfg.keyboard.user != null) ''
        ACTION=="add", SUBSYSTEM=="leds", KERNEL=="${led}", RUN+="${pkgs.coreutils}/bin/chown ${cfg.keyboard.user} /sys%p/multi_intensity"
      '';
    })

    (lib.mkIf cfg.powerProfiles.enable {
      boot.extraModulePackages = [ (kernelPackages.callPackage ./. { }) ];
      boot.kernelModules = [ "mechrevo-mode-key" ];
      services.power-profiles-daemon.enable = lib.mkDefault true;

      # Uniwill switches the EC to manual control. Only remap its mode button.
      services.udev.extraHwdb = ''
        evdev:name:Uniwill WMI hotkeys:dmi:*:svnMECHREVO:*:rnJIAOLONGSeries-X6xR55xK:*
         KEYBOARD_KEY_b0=battery
      '';
    })

    # The native platform profile interface needs no userspace bridge.
    (lib.mkIf (cfg.powerProfiles.enable && ppd.enable) {
      services.udev.extraRules = ''
        SUBSYSTEM=="platform", KERNEL=="mechrevo-mode-key", ATTR{control}=="button", ACTION=="add", TAG+="systemd", ENV{SYSTEMD_WANTS}+="mechrevo-profile@$attr{profile}.service"
        SUBSYSTEM=="platform", KERNEL=="mechrevo-mode-key", ATTR{control}=="button", ACTION=="change", ENV{MECHREVO_MODE_CHANGED}=="1", RUN+="${pkgs.systemd}/bin/systemctl --no-block start mechrevo-profile@$attr{profile}.service"
      '';

      systemd.services."mechrevo-profile@" = {
        description = "Apply Mechrevo firmware profile %i";
        requires = [ "power-profiles-daemon.service" ];
        after = [ "power-profiles-daemon.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${ppd.package}/bin/powerprofilesctl set %i";
        };
      };
    })
  ]);
}
