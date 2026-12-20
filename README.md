# mechrevo-laptop

Linux power profiles, keyboard lighting and hotkeys for Mechrevo laptops.
Use Make or DKMS on Linux, or import the NixOS module.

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

## Kernel requirements

Use an x86-64 kernel with ACPI, platform profile support and matching
kernel development files. The driver uses the device-based
`platform_profile_register` API from `linux/platform_profile.h`.
Older kernels with only `struct platform_profile_handler` are incompatible.
The driver source previously built on Linux 7.3.8. Check other kernels
with `make check` before installing. A successful build only checks the
kernel API, not hardware compatibility.

## Choose components

The default build produces `mechrevo-mode-key` only. If your kernel's
Uniwill driver already supports this board, use that driver for keyboard
lighting. Otherwise, add `WITH_UNIWILL=1` to build a replacement module.
This copies the kernel's Uniwill sources and applies the board descriptor
only when missing. The original source tree stays unchanged.

The optional build needs GNU Make, patch and the matching Linux sources
containing `drivers/platform/x86/uniwill`. Headers alone may omit them.
Set `KSRC` to the source root or provide the tree alongside the kernel
build directory as `source`, in the build tree itself, or at
`/usr/src/linux-<kernel-release>`. For DKMS, provide a matching tree for
each kernel before its build hook runs. A built-in Uniwill driver
(`CONFIG_UNIWILL_LAPTOP=y`) cannot be replaced this way.

Choose one installation method below. If the kernel requires signed
modules, configure signing with a trusted key before loading them.
Check installation logs for signing errors even if Make succeeds.

## DKMS

Install DKMS, build tools and matching kernel development files. From the
checkout, stage both source packages and register them independently.
For power profiles alone, omit `WITH_UNIWILL=1` and the last two commands.

```sh
sudo make install-dkms-source WITH_UNIWILL=1
sudo dkms add -m mechrevo-mode-key -v 0.1.0
sudo dkms install -m mechrevo-mode-key -v 0.1.0 -k "$(uname -r)"
sudo dkms add -m mechrevo-uniwill -v 0.1.0
sudo dkms install -m mechrevo-uniwill -v 0.1.0 -k "$(uname -r)"
```

Skip `dkms add` for packages already registered at that version.
Check `dkms status`. To unregister a component, run
`sudo dkms remove -m NAME -v 0.1.0 --all` with its package name.

## Manual build

```sh
make WITH_UNIWILL=1 KSRC=/path/to/linux
sudo make install WITH_UNIWILL=1 KSRC=/path/to/linux
sudo depmod -a
```

For power profiles alone run `make` and `sudo make install` without
the two variables. Set `KDIR` to select a prepared kernel build tree.
Repeat after kernel updates. Use `make clean` to remove build products.

## Desktop integration on systemd systems

```sh
sudo make install-integration
sudo systemd-hwdb update
sudo udevadm control --reload
sudo systemctl daemon-reload
```

Reboot to pick up the replacement driver and keyboard mapping. For an
initial power driver test run `sudo modprobe mechrevo-mode-key read_only=1`.
To load it on future boots, add `mechrevo-mode-key` to a file ending in
`.conf` under `/etc/modules-load.d/`. Persist any desired module options
separately under `/etc/modprobe.d/`. Use `modinfo -n uniwill-laptop` to
check which keyboard module will load.

The integration target installs a hwdb mapping, a udev rule, a systemd
template for the button-only fallback and an RGB utility. The fallback
expects power-profiles-daemon and `/usr/bin/powerprofilesctl`. With Uniwill in
manual mode, bind `XF86Battery` to your desktop's profile cycle action.
Without a binding the key alone will not cycle profiles. To change
the keyboard color run `sudo /usr/local/bin/mechrevo-keyboard-color '#3c90ff'`.

All three Make installation targets support staging. Use `DESTDIR` for
integration and DKMS sources, and Kbuild's `INSTALL_MOD_PATH` for modules.
The integration defaults are `PREFIX=/usr/local` and `SYSCONFDIR=/etc`.

## Check multiple kernels

Run `make check` without root to build against every available
`/lib/modules/*/build` tree. To select specific trees, run:

```sh
make check KDIRS="/path/to/first/build /path/to/second/build"
```

Each build uses a separate temporary directory. The check installs nothing
and fails if no trees are found or any build fails.

## NixOS

Import the module from a pinned checkout. Both components are optional.

```nix
{
  imports = [ ./mechrevo-laptop/nixos.nix ];

  hardware.mechrevo = {
    enable = true;
    powerProfiles.enable = true;
    keyboard.enable = true;
  };
}
```

The keyboard package builds Uniwill from the selected kernel sources and
adds the board descriptor when absent. It requires a kernel containing
`drivers/platform/x86/uniwill`. The reference configuration uses Linux 7.3.9.
For optional RGB access, set `hardware.mechrevo.keyboard.user` to a local
user. The executable at `config.hardware.mechrevo.keyboard.colorCommand`
accepts one quoted color such as `'#3c90ff'` and preserves brightness.

Uniwill enables manual EC control. On this board the mode button then
emits scan code `b0` on “Uniwill WMI hotkeys”. The power profile module
maps that event to `XF86Battery`. Bind it to your desktop's power profile
cycle action. External keyboards keep F14. Without Uniwill, the driver
continues to follow firmware profile changes directly.

Power profiles enable power-profiles-daemon by default. To use another
manager, set `services.power-profiles-daemon.enable = false`. This also
disables the button-only fallback service. To disable EC writes by the
mode driver, set `boot.extraModprobeConfig = "options mechrevo-mode-key read_only=1";`.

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

The mode driver is GPL-2.0-only. See [LICENSE](LICENSE). The Uniwill
sources from Linux retain their own SPDX notices.
