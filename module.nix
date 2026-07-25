{ options, config, lib, pkgs, ... }:

let
  cfg = config.preservation;

  inherit (import ./lib.nix { inherit lib; })
    mkRegularMountUnits
    mkInitrdMountUnits
    mkRegularTmpfilesRules
    mkInitrdTmpfilesRules
    mkInitrdTmpfilesService
    mkRegularTmpfilesService
    ;

  escapeArgument = lib.strings.escapeC [
    "\t"
    "\n"
    "\r"
    " "
    "\\"
  ];

  settingsEntryToRule = path: entry: ''
    '${entry.type}' '${path}' '${entry.mode}' '${entry.user}' '${entry.group}' '${entry.age}' ${escapeArgument entry.argument}
  '';

  pathsToRules = lib.mapAttrsToList (
    path: types: lib.concatStrings (lib.mapAttrsToList (_type: settingsEntryToRule path) types)
  );

  mkRuleFileContent = settings: lib.concatStrings (pathsToRules settings);

  configPathSuffix = "preservation.conf";
  configPath = "/etc/${configPathSuffix}";

  persistentStoragePaths = lib.mapAttrsToList (_: pcfg: pcfg.persistentStoragePath) cfg.preserveAt;
in
{
  imports = [
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    preservation.regularTmpfilesRules = lib.mkMerge (
      lib.flatten (lib.mapAttrsToList mkRegularTmpfilesRules cfg.preserveAt)
      ++ lib.singleton (lib.mkDefault { })
    );

    preservation.initrdTmpfilesRules = lib.mkMerge (
      lib.flatten (lib.mapAttrsToList mkInitrdTmpfilesRules cfg.preserveAt)
      ++ lib.singleton (lib.mkDefault { })
    );

    boot.initrd.systemd = {
      targets.initrd-preservation = {
        description = "Initrd Preservation Mounts";
        before = [ "initrd.target" ];
        wantedBy = [ "initrd.target" ];
      };
      contents."${configPath}".source =
        pkgs.writeText "preservation.conf" (mkRuleFileContent cfg.initrdTmpfilesRules);
      mounts = lib.flatten (lib.mapAttrsToList mkInitrdMountUnits cfg.preserveAt);
      services.systemd-tmpfiles-setup-preservation = mkInitrdTmpfilesService configPath persistentStoragePaths;
    };

    systemd = {
      targets.preservation = {
        description = "Preservation Mounts";
        before = [ "sysinit.target" ];
        wantedBy = [ "sysinit.target" ];
      };
      mounts = lib.flatten (lib.mapAttrsToList mkRegularMountUnits cfg.preserveAt);
      services = {
        systemd-tmpfiles-setup-preservation =
          mkRegularTmpfilesService true configPath persistentStoragePaths
            "";
        systemd-tmpfiles-resetup-preservation =
          mkRegularTmpfilesService false configPath persistentStoragePaths
            config.environment.etc."${configPathSuffix}".source;
      };
    };

    environment.etc."${configPathSuffix}".source =
      pkgs.writeText "preservation.conf" (mkRuleFileContent cfg.regularTmpfilesRules);
  };
}
