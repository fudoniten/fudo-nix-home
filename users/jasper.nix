inputs:

{
  username,
  email,
  home-directory ? null,
  ...
}:

systemCfg:

{
  config,
  lib,
  pkgs,
  ...
}:

with lib;
let
  # Validate required arguments
  checkArgs =
    assert assertMsg (username != null && username != "") "username is required";
    assert assertMsg (
      systemCfg ? desktop && systemCfg.desktop ? type
    ) "systemCfg.desktop.type is required";
    assert assertMsg (builtins.elem systemCfg.desktop.type [
      "x"
      "wayland"
      "darwin"
      "none"
    ]) "systemCfg.desktop.type must be one of: x, wayland, darwin, none";
    null;

  inherit (pkgs.stdenv.hostPlatform) isLinux;

  isGui = systemCfg.desktop.type != "none";

  fudoPkgs = inputs.fudo-pkgs.packages."${pkgs.stdenv.hostPlatform.system}";

  zen-browser = inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".default;

in
builtins.seq checkArgs {
  config = mkIf isGui {
    home = {
      inherit username;

      packages = with pkgs; [
        # System tools
        gnome-tweaks # GNOME customization tool

        # Games
        mcpelauncher-client # Minecraft launcher
        prismlauncher # Minecraft launcher
        fudoPkgs.mcreator # Minecraft mod maker

        # Web browsers
        google-chrome # Google Chrome browser
        zen-browser

        # Communication
        mumble # Low-latency voice chat

        # Development
        python3 # Python runtime
        pv # Pipe viewer
        racket # Racket programming language

        # Secrets management (locket dependencies)
        age # Modern encryption tool for locket secrets

        # Media
        spotify # Music streaming
        xclip # X11 clipboard utility

        # Graphics editors
        blender
        krita
        pencil2d
        synfigstudio
        inkscape
        mypaint
        gimp

        # Video editors
        kdePackages.kdenlive # Professional video editor
        shotcut # Cross-platform video editor

        # Music & Audio
        bitwig-studio
        lmms
        reaper
        ardour
        hydrogen
        carla
        qpwgraph
        pavucontrol

        # synths & plugins
        surge-xt
        vital
        lsp-plugins
      ];

      keyboard = {
        layout = "us";
        options = "";
      };
    };

    programs = {
      firefox.enable = true;
      obs-studio.enable = true;
    };

    services.gnome-keyring.enable = true;

    fudo.vr.enable = isLinux;

    xdg.desktopEntries.obs-vr = {
      name = "OBS (VR)";
      exec = "obs";
      icon = "obs";
      categories = [ "X-WiVRn-VR" ];
    };

    stylix = mkIf (isLinux && isGui) {
      cursor = mkForce {
        package = pkgs.graphite-cursors;
        name = "graphite-dark";
        size = 16;
      };

      opacity = {
        applications = 1.0;
        desktop = 1.0;
        popups = 1.0;
        terminal = 0.9;
      };

      fonts = with pkgs; {
        serif = mkDefault {
          package = liberation_ttf;
          name = "Liberation Serif";
        };
        sansSerif = mkDefault {
          package = inputs.fudo-fonts.packages.${pkgs.stdenv.hostPlatform.system}.oxanium;
          name = "Oxanium";
        };
        monospace = mkDefault {
          package = nerd-fonts.iosevka;
          name = "Iosevka Nerd Font";
        };
        emoji = mkDefault {
          package = noto-fonts-color-emoji;
          name = "Noto Color Emoji";
        };
      };
    };
  };
}
