{ kernel, stdenv, lib }:
stdenv.mkDerivation {
  # Keep kernel make flags such as "--eval=undefine modules" as single arguments.
  __structuredAttrs = true;
  pname = "uniwill-laptop";
  version = kernel.version;
  src = kernel.src;
  nativeBuildInputs = kernel.moduleBuildDependencies;

  unpackPhase = ''
    mkdir source
    tar -xf "$src" --strip-components=5 -C source --wildcards '*/drivers/platform/x86/uniwill/*'
    sourceRoot=source
  '';

  # Keyboard-only subset of the descriptor proposed by Armin Wolf.
  # https://lists.openwall.net/linux-kernel/2026/12/01/2245
  prePatch = ''
    if ! grep -q 'JIAOLONG Series-X6xR55xK' uniwill-acpi.c; then
      patch -p1 < ${./jiaolong.patch}
    fi
  '';

  # External modules use the prepared build tree selected by -C.
  makeFlags = builtins.filter (flag: !(lib.hasPrefix "O=" flag)) kernel.makeFlags ++ [
    "-C" "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "M=$(PWD)"
    "CONFIG_UNIWILL_LAPTOP=m"
  ];
  buildFlags = [ "modules" ];
  # Kbuild signs the module and emits the .ko.cer required by aggregateModules.
  installTargets = [ "modules_install" ];
  installFlags = [
    "INSTALL_MOD_PATH=${placeholder "out"}"
    "INSTALL_MOD_DIR=updates"
    "DEPMOD=true"
  ];
  # Do not modify the module after signing.
  dontStrip = true;
  dontPatchELF = true;
  meta.license = lib.licenses.gpl2Plus;
}
