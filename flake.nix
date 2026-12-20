# Fudo Home Manager Configuration
#
# This flake provides Home Manager configurations for Fudo Project users.
#
# Outputs:
#   nixosModules.default / nixosModules.home-configuration
#     - NixOS module for system-wide integration via fudo.home-manager options
#
#   mkModule.niten
#     - Standalone Home Manager module for the niten user configuration
#     - Can be used outside of NixOS (e.g., on macOS or non-NixOS Linux)
#
#   apps.<system>.install / apps.<system>.install-work
#     - `nix run .#install`: set up standalone Home Manager for the current
#       user on a non-NixOS machine (see install/install.sh)
#
# See README.md for usage examples and documentation.

{
  description = "Fudo Home Manager Configuration";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.05";
    nixpkgsUnstable.url = "nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Doom's module library was moved out of the core repo (upstream commit
    # eb04484, 2026-06-08) and is now the `sources/doom+` git submodule. The
    # `github:` fetcher downloads a tarball, which never contains submodules,
    # so it must be fetched with git+https and `submodules=1` — otherwise
    # `sources/doom+/modules` is empty and no module (ui/popup, lang/*, ...)
    # resolves, which breaks `doom sync` in confusing ways (e.g. the autodefs
    # `set-popup-rules!` and friends silently never get generated).
    doom-emacs = {
      url = "git+https://github.com/doomemacs/doomemacs?submodules=1";
      flake = false;
    };
    niten-doom-config = {
      url = "github:fudoniten/doom-emacs-config";
      flake = false;
    };
    fudo-pkgs = {
      url = "github:fudoniten/fudo-nix-pkgs/26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    fudo-fonts = {
      url = "github:fudoniten/fudo-fonts";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:danth/stylix/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    polymuse = {
      url = "github:fudoniten/polymuse/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    typewrite = {
      url = "github:fudoniten/typewrite.el";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    canon = {
      url = "github:fudoniten/canon.el";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Provides a Home Manager module (homeModules.beta/twilight/twilight-official)
    # with declarative support for Zen's reworked container/workspace storage
    # (zen-sessions.jsonlz4), not just the legacy policies.json Containers key.
    #
    # Follows nixpkgsUnstable rather than our stable nixpkgs: the package
    # build wants ffmpeg_9, which doesn't exist yet on the nixos-26.05
    # branch (only up to ffmpeg_7 there).
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgsUnstable";
    };
  };

  outputs =
    { nixpkgs, home-manager, ... }@inputs:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      # `nix run .#install` / `.#install-work`: bootstrap standalone Home
      # Manager (mkModule.niten) on a machine with Nix that isn't NixOS.
      # See install/install.sh.
      mkInstaller =
        system: profile:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          release = nixpkgs.lib.trivial.release;
          script = pkgs.writeShellApplication {
            name = "fudo-home-install";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.gnugrep
              home-manager.packages.${system}.home-manager
            ];
            text = ''
              FUDO_PROFILE="${profile}"
              FUDO_SYSTEM="${system}"
              FUDO_RELEASE="${release}"
              FUDO_SOURCE="github:fudoniten/fudo-nix-home/${release}"
              FUDO_DEFAULT_EMAIL="niten@fudo.org"
            ''
            + builtins.readFile ./install/install.sh;
          };
        in
        {
          type = "app";
          program = "${script}/bin/fudo-home-install";
          meta.description = "Install the niten Home Manager config (${profile}) on non-NixOS";
        };
    in
    {
      # `nix fmt`: nixfmt (the official RFC 166 style) over the whole tree.
      # `nix fmt -- --ci` checks without writing.
      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      apps = forAllSystems (system: {
        install = mkInstaller system "personal";
        install-work = mkInstaller system "work";
      });

      nixosModules = rec {
        default = home-configuration;
        home-configuration = {
          imports = [
            home-manager.nixosModules.home-manager
            (import ./module.nix inputs)
          ];
        };
      };

      mkModule.niten =
        {
          username,
          email,
          home-directory,
          stateVersion,
          desktopType ? "none",
          hostname ? "",
          ...
        }:
        let
          userOpts = { inherit username email home-directory; };
          systemOpts = {
            inherit stateVersion hostname;
            desktop.type = desktopType;
          };
        in
        {
          # Mirror what module.nix wires up on NixOS, so both paths load the
          # same modules. It also sets home.stateVersion from the host;
          # standalone there's nothing else to do it.
          home.stateVersion = stateVersion;
          imports = [
            inputs.stylix.homeModules.stylix
            (import ./modules/modules.nix { inherit inputs userOpts systemOpts; })
            ./modules/locket
            (import ./users/niten.nix inputs userOpts systemOpts)
          ];
        };
    };
}
