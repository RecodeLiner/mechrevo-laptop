{ config, lib, pkgs, ... }:
let
  cfg = config.hardware.mechrevo;
  inherit (config.boot) kernelPackages;
  ppd = config.services.power-profiles-daemon;
  led = "uniwill:multicolor:kbd_backlight";
  setColor = pkgs.writeShellScript "mechrevo-keyboard-color"
    (builtins.readFile ./integration/mechrevo-keyboard-color);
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
      services.udev.extraHwdb = builtins.readFile ./integration/90-mechrevo.hwdb;
    })

    # The native platform profile interface needs no userspace bridge.
    (lib.mkIf (cfg.powerProfiles.enable && ppd.enable) {
      services.udev.extraRules = builtins.replaceStrings
        [ "/usr/bin/systemctl" ] [ "${pkgs.systemd}/bin/systemctl" ]
        (builtins.readFile ./integration/90-mechrevo.rules);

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
