# mechrevo-mode-key

This out-of-tree Linux driver supports the physical power mode button on the
**MECHREVO JIAOLONG Series (X6xR55xK)**. It reports firmware profiles and,
on supported firmware, exposes them through the Linux platform profile interface.

## Reference laptop

| Component | Value |
| --- | --- |
| DMI product | `JIAOLONG Series` |
| DMI board | `JIAOLONG Series-X6xR55xK` |
| BIOS | `N.1.40MRO57` |
| CPU | AMD Ryzen 9 9955HX |
| GPU | NVIDIA GeForce RTX 5070 Ti Laptop GPU |

The CPU and GPU identify the reference configuration. The driver checks
the system vendor and board name, so check these values before building:

```sh
grep . /sys/class/dmi/id/{sys_vendor,board_name,bios_version}
```

## Compatibility

The driver checks DMI vendor `MECHREVO` and board `JIAOLONG Series-X6xR55xK`.
It also requires the firmware's ACPI objects and readable mode flags.
Native control is restricted to BIOS `N.1.40MRO57` with the expected ACPI
methods and a consistent initial mode. Other BIOS versions on the same board
can use button-only mode if the required ACPI objects are present.

Native control can write to the embedded controller. For a first test, use
`read_only=1` to disable those writes. Do not remove the firmware checks
to enable control on an unverified machine.

## Build

Use a configured kernel build tree with ACPI and the platform profile API.
The Nix package has been built for Linux 7.3.8.

```sh
make -C "/lib/modules/$(uname -r)/build" M="$PWD" modules
modinfo ./mechrevo-mode-key.ko
```

With a matching running kernel and a trusted module signature if required,
load the module in button-only mode with
`sudo insmod ./mechrevo-mode-key.ko read_only=1`.

## NixOS

Place the project next to your configuration as `mechrevo-mode-key/`.
Build against the kernel selected by the host.

```nix
{ config, ... }:
{
  boot.extraModulePackages = [
    (config.boot.kernelPackages.callPackage ./mechrevo-mode-key { })
  ];
  boot.kernelModules = [ "mechrevo-mode-key" ];
  boot.extraModprobeConfig = "options mechrevo-mode-key read_only=1";
}
```

Omit the last setting to allow native control on supported firmware.

## Check the active mode

```sh
cat /sys/devices/platform/mechrevo-mode-key/control
cat /sys/devices/platform/mechrevo-mode-key/profile
```

Press the mode button and read the profile again. The reported values are
`power-saver`, `balanced` and `performance`.

- `platform` registers a Linux platform profile handler and reports changes
  through it. The kernel calls the power-saving profile `low-power`.
- `button` emits a change uevent with `MECHREVO_MODE_CHANGED=1`. A userspace
  listener is needed to mirror the firmware mode to a power management daemon.

## License

GPL-2.0-only. See [LICENSE](LICENSE).
