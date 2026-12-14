{
  lib,
  stdenv,
  kernel,
  kernelModuleMakeFlags,
}:
stdenv.mkDerivation {
  pname = "mechrevo-mode-key";
  version = kernel.modDirVersion;
  src = builtins.path {
    name = "mode-key";
    path = ./.;
    filter = path: type:
      type == "regular" && builtins.elem (baseNameOf path) [ "Makefile" "mechrevo-mode-key.c" ];
  };

  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [ "pic" "format" ];
  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "M=$(PWD)"
  ];
  buildFlags = [ "modules" ];
  # Use Kbuild's module installation and signing hooks.
  installFlags = [ "INSTALL_MOD_PATH=${placeholder "out"}" ];
  installTargets = [ "modules_install" ];

  meta = {
    description = "ACPI power profiles for Mechrevo Jiaolong X6xR55xK laptops";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
  };
}
