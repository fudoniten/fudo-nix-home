# Fudo Home Manager NixOS Module
#
# This module integrates Home Manager configurations into NixOS systems.
# It provides the `fudo.home-manager` option namespace for configuring
# user home directories declaratively.
#
# Features:
# - Automatic user configuration loading from users/<username>.nix
# - Desktop type configuration (x, wayland, darwin, none)
# - Stylix theming integration
# - Support for custom user-to-config mappings (config-user option)
#
# Usage:
#   fudo.home-manager = {
#     enable = true;
#     users = [{
#       username = "niten";
#       email = "niten@fudo.org";
#       home-directory = "/home/niten";
#     }];
#     system = {
#       desktop.type = "wayland";
#       stateVersion = "25.05";
#     };
#   };

{ stylix, ... }@inputs:

{ config, lib, ... }:

with lib;
let
  cfg = config.fudo.home-manager;

  userOpts.options = with types; {
    username = mkOption { type = str; };
    email = mkOption { type = str; };
    home-directory = mkOption { type = str; };
    config-user = mkOption {
      type = nullOr str;
      description = "Name of user for which to generate config.";
      default = null;
    };
  };

  getConfigUser =
    { username, config-user, ... }:
    if isNull config-user then username else config-user;

  # Users without a users/<name>.nix get no Home Manager config at all.
  existingUsers = filter (userOpts: pathExists ./users/${getConfigUser userOpts}.nix) cfg.users;

  # Everything one user's Home Manager config is made of; flake.nix's
  # standalone mkModule.niten loads the same set, plus Locket. Separate
  # definitions, user config first, keep list options (home.packages, ...)
  # merging in close to their old order, so hosts barely rebuild.
  userModule =
    userOpts:
    mkMerge [
      (import ./users/${getConfigUser userOpts}.nix inputs userOpts cfg.system)
      { home.stateVersion = cfg.system.stateVersion; }
      {
        imports = [
          (import ./modules/modules.nix {
            inherit inputs userOpts;
            systemOpts = cfg.system;
          })
        ];
      }
      { imports = [ stylix.homeModules.stylix ]; }
    ];

in
{
  options.fudo.home-manager = with types; {
    enable = mkEnableOption "Enable Home Manager for known users.";

    users = mkOption {
      type = listOf (submodule userOpts);
      description = "List of users for whom to generate a homedir, if available.";
      default = [ ];
    };

    system = {
      desktop.type = mkOption {
        type = enum [
          "x"
          "wayland"
          "darwin"
          "none"
        ];
        default = "none";
      };

      hostname = mkOption {
        type = str;
        description = ''
          Hostname of the parent system, so a user config can enable
          host-specific features. Empty in the standalone `mkModule` path
          unless the caller passes one, so user configs must tolerate "".
        '';
        default = "";
      };

      stateVersion = mkOption {
        type = str;
        description = "State version of the parent host, which should match the user home.";
      };
    };
  };

  config = mkIf cfg.enable {
    home-manager = {
      useGlobalPkgs = true;
      users = listToAttrs (
        map (userOpts: nameValuePair userOpts.username (userModule userOpts)) existingUsers
      );
    };
  };
}
