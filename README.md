# mechrevo-laptop

This project packages power profiles, keyboard lighting and hotkeys for NixOS.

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

Choose one installation method. Use DKMS for automatic rebuilds on
distributions with DKMS kernel hooks, or use the NixOS package on NixOS.

## DKMS

Install the tools and headers for your kernel. Examples for standard kernels:

### Arch Linux

```sh
sudo pacman -S --needed base-devel dkms linux-headers
```

For the LTS kernel use `linux-lts-headers`. If the installed headers are for
a newer kernel, boot that kernel before testing.

### Ubuntu and Debian

```sh
sudo apt update
sudo apt install build-essential dkms "linux-headers-$(uname -r)"
```

Keep the matching headers metapackage installed for future kernel updates.

### Fedora

```sh
sudo dnf install dkms gcc make elfutils-libelf-devel "kernel-devel-$(uname -r)"
```

### Register and install

Run these commands from the project root. Copy only the build inputs into
the DKMS source directory. Use a new package version for changed sources.

```sh
sudo install -d /usr/src/mechrevo-mode-key-0.1.0
sudo install -m 644 dkms.conf Kbuild Makefile mechrevo-mode-key.c /usr/src/mechrevo-mode-key-0.1.0/
sudo dkms add mechrevo-mode-key/0.1.0
sudo dkms install mechrevo-mode-key/0.1.0 -k "$(uname -r)"
dkms status mechrevo-mode-key/0.1.0
```

With Secure Boot, the kernel must trust the module signing key.
For an initial test with the module unloaded, run
`sudo modprobe mechrevo-mode-key read_only=1`. This parameter applies to
that load only. See [Check the active mode](#check-the-active-mode).

To remove the DKMS registration and its builds, unload the driver if loaded,
then run `sudo dkms remove mechrevo-mode-key/0.1.0 --all`.

## Manual build

```sh
make
modinfo ./mechrevo-mode-key.ko
sudo make install
sudo depmod -a
sudo modprobe mechrevo-mode-key read_only=1
make clean
```

For another prepared kernel tree, use `make KDIR=/path/to/build`.
Manual installations must be rebuilt after kernel updates.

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
The kernel module and DKMS package keep the name `mechrevo-mode-key`.
The manual and DKMS instructions above cover power profiles only.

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

GPL-2.0-only. See [LICENSE](LICENSE).
