# shellcheck shell=bash
#
# Bootstrap standalone Home Manager on a machine that has Nix but isn't NixOS.
# Run via the flake app (flake.nix injects the FUDO_* variables):
#
#   nix run github:fudoniten/fudo-nix-home/26.05#install        # personal
#   nix run github:fudoniten/fudo-nix-home/26.05#install-work   # work
#
# It writes a small personal flake to ~/.config/home-manager/flake.nix that
# calls mkModule.niten for the current user, then runs the first
# `home-manager switch`. Afterwards, plain `home-manager switch` works
# (Home Manager reads ~/.config/home-manager by default).

profile="${FUDO_PROFILE:-personal}"
email=""
desktop=""
host="$(uname -n)"
dir="${XDG_CONFIG_HOME:-$HOME/.config}/home-manager"
source_url="$FUDO_SOURCE"
assume_yes=0
force=0
scale=""

usage() {
  cat <<USAGE
Usage: nix run <fudo-nix-home>#install[-work] -- [options]

Installs the niten Home Manager config for the current user (\$USER) on a
non-NixOS machine.

Options:
  --email ADDR       Git/identity email (personal default: $FUDO_DEFAULT_EMAIL;
                     required for --work)
  --work             Use the work profile (same as the install-work app)
  --personal         Use the personal profile (default)
  --desktop TYPE     x, wayland, darwin or none (default: auto-detected)
  --hostname NAME    Hostname passed to the config (default: $(uname -n))
  --scale N          Desktop UI scale, fudo.displayScale (default: 2, for 4k
                     screens; use 1 on normal 1080p-class screens)
  --dir DIR          Where to write the flake (default: $dir)
  --source URL       fudo-nix-home flake URL (default: $FUDO_SOURCE)
  --force            Overwrite an existing flake.nix in DIR
  -y, --yes          Don't ask for confirmation
  -h, --help         Show this help
USAGE
}

die() {
  echo "error: $*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --email) email="${2:?--email needs a value}"; shift 2 ;;
    --work) profile=work; shift ;;
    --personal) profile=personal; shift ;;
    --desktop) desktop="${2:?--desktop needs a value}"; shift 2 ;;
    --hostname) host="${2:?--hostname needs a value}"; shift 2 ;;
    --scale) scale="${2:?--scale needs a value}"; shift 2 ;;
    --dir) dir="${2:?--dir needs a value}"; shift 2 ;;
    --source) source_url="${2:?--source needs a value}"; shift 2 ;;
    --force) force=1; shift ;;
    -y | --yes) assume_yes=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

user="$(id -un)"
[ "$user" != root ] || die "run this as the user who'll own the config, not root"
[ -n "${HOME:-}" ] || die "\$HOME is not set"

# Desktop type: what mkModule.niten calls desktopType.
if [ -z "$desktop" ]; then
  case "$FUDO_SYSTEM" in
    *-darwin) desktop=darwin ;;
    *)
      case "${XDG_SESSION_TYPE:-}" in
        wayland) desktop=wayland ;;
        x11) desktop=x ;;
        *)
          if [ -n "${WAYLAND_DISPLAY:-}" ]; then
            desktop=wayland
          elif [ -n "${DISPLAY:-}" ]; then
            desktop=x
          else
            desktop=none
          fi
          ;;
      esac
      ;;
  esac
fi
case "$desktop" in
  x | wayland | darwin | none) ;;
  *) die "--desktop must be one of: x, wayland, darwin, none (got '$desktop')" ;;
esac

case "$scale" in
  "") ;;
  *[!0-9.]* | *.*.* | .* | *.) die "--scale must be a number like 1, 1.5 or 2 (got '$scale')" ;;
esac

if [ -z "$email" ]; then
  if [ "$profile" = work ]; then
    if [ "$assume_yes" = 1 ] || [ ! -t 0 ]; then
      die "the work profile needs --email"
    fi
    read -r -p "Work email: " email
    [ -n "$email" ] || die "the work profile needs an email"
  else
    email="$FUDO_DEFAULT_EMAIL"
  fi
fi

# These values are spliced into Nix strings; keep them boring.
for v in "$email" "$host" "$user" "$HOME" "$source_url"; do
  case "$v" in
    *\"* | *\\* | *\$*) die "unsupported character in '$v'" ;;
  esac
done

flake="$dir/flake.nix"

echo "About to install Home Manager ($profile profile):"
echo "  user:          $user"
echo "  home:          $HOME"
echo "  email:         $email"
echo "  hostname:      $host"
echo "  system:        $FUDO_SYSTEM"
echo "  desktop type:  $desktop"
echo "  display scale: ${scale:-2 (default)}"
echo "  release:       $FUDO_RELEASE"
echo "  flake:         $flake"
if [ -e "$flake" ] && [ "$force" = 0 ]; then
  echo "  ($flake exists; reusing it. Pass --force to regenerate.)"
fi
echo

if [ "$assume_yes" = 0 ] && [ -t 0 ]; then
  read -r -p "Continue? [Y/n] " answer
  case "$answer" in
    "" | [yY]*) ;;
    *) echo "Aborted."; exit 1 ;;
  esac
fi

# Flakes must be on for `home-manager switch` now and later. Turn them on
# for this run, and persistently if the user's Nix doesn't have them.
export NIX_CONFIG="extra-experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
nix_conf="${XDG_CONFIG_HOME:-$HOME/.config}/nix/nix.conf"
if ! nix config show experimental-features 2>/dev/null | grep -qw flakes \
  && ! grep -qs 'flakes' "$nix_conf"; then
  echo "Enabling flakes in $nix_conf"
  mkdir -p "$(dirname "$nix_conf")"
  echo "extra-experimental-features = nix-command flakes" >>"$nix_conf"
fi

if [ ! -e "$flake" ] || [ "$force" = 1 ]; then
  extra_modules=""
  case "$FUDO_SYSTEM" in
    *-linux)
      extra_modules+="
            # Non-NixOS integration: XDG_DATA_DIRS for app menus, and GPU
            # drivers for Nix-built GUI apps (activation prints a one-time
            # sudo command to install them).
            targets.genericLinux.enable = true;"
      ;;
  esac
  if [ "$desktop" != none ] && [ "$desktop" != darwin ]; then
    if [ -n "$scale" ]; then
      extra_modules+="
            # Desktop UI scale (2 suits 4k; 1 is normal size for 1080p).
            fudo.displayScale = $scale;"
    else
      extra_modules+="
            # Desktop UI scale. The default, 2, suits 4k screens; set 1 for
            # normal size on a 1080p-class screen.
            # fudo.displayScale = 1;"
    fi
  fi
  if [ "$profile" = work ]; then
    extra_modules+="
            home.sessionPath = [ \"\$HOME/bin\" ];
            programs.git.lfs.enable = true;"
  fi

  mkdir -p "$dir"
  if [ -e "$flake" ]; then
    cp "$flake" "$flake.backup-$(date +%Y%m%d%H%M%S)"
  fi
  cat >"$flake" <<NIX
# Generated by fudo-nix-home#install ($profile profile). Edit freely;
# rerunning the installer leaves this file alone unless given --force.
#
#   home-manager switch                                     # apply changes
#   nix flake update --flake ~/.config/home-manager       # pull updates
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-$FUDO_RELEASE";
    home-manager = {
      url = "github:nix-community/home-manager/release-$FUDO_RELEASE";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    fudo-nix-home = {
      url = "$source_url";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      fudo-nix-home,
      ...
    }:
    {
      homeConfigurations."$user" = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "$FUDO_SYSTEM";
          config.allowUnfree = true;
        };
        modules = [
          (fudo-nix-home.mkModule.niten {
            username = "$user";
            email = "$email";
            home-directory = "$HOME";
            stateVersion = "$FUDO_RELEASE";
            desktopType = "$desktop";
            hostname = "$host";
          })
          {
            programs.home-manager.enable = true;$extra_modules
          }
        ];
      };
    };
}
NIX
  echo "Wrote $flake"
fi

echo "Running the first home-manager switch (existing dotfiles are kept as *.backup)..."
home-manager switch -b backup --flake "$dir#$user"

cat <<DONE

Done. Open a new terminal (or log out and back in) to pick up the new
environment. From now on:

  home-manager switch                                  # apply edits to $flake
  nix flake update --flake $dir && home-manager switch # update everything

If the switch above printed a 'sudo .../non-nixos-gpu-setup' command, run it
once so Nix-built GUI apps (kitty, Emacs) can use the GPU.
DONE
