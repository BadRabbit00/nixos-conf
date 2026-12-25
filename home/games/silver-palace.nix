# Silver Palace (Windows game on the NTFS disk) under GE-Proton via umu-launcher,
# without Steam. NixOS only: the Arch target gets nothing.
{
  config,
  lib,
  pkgs,
  isNixOS ? true,
  ...
}:

let
  gameRoot = "/mnt/windows/Program Files/SilverPalaceLauncherGlobal";
  launcherExe = "${gameRoot}/Launcher.exe";

  # Pinned Proton from the store: umu must not download its own.
  # The `steamcompattool` output is the directory with the `proton` entry point.
  protonPath = pkgs.proton-ge-bin.steamcompattool;

  # The game artwork must not land in the repo or the store, so the icon is
  # cut out of the exe at runtime. Launcher.exe is the one that carries it
  # (single group icon, 16..256 px) and its path does not change on updates.
  # A missing disk is a normal situation; callers ignore failures anyway.
  iconExtract = pkgs.writeShellApplication {
    name = "silver-palace-icon";
    runtimeInputs = with pkgs; [
      icoutils
      coreutils
    ];
    text = ''
      exe="$1"
      root="$2"
      sizes="32 48 64 128 256"

      [ -r "$exe" ] || exit 0

      missing=0
      for s in $sizes; do
        [ -e "$root/hicolor/''${s}x''${s}/apps/silver-palace.png" ] || missing=1
      done
      [ "$missing" = 1 ] || exit 0

      tmp="$(mktemp -d)"
      trap 'rm -rf "$tmp"' EXIT

      wrestool -x -t14 "$exe" > "$tmp/icon.ico" 2>/dev/null || exit 0
      [ -s "$tmp/icon.ico" ] || exit 0
      icotool -x -o "$tmp" "$tmp/icon.ico" 2>/dev/null || exit 0

      for s in $sizes; do
        dest="$root/hicolor/''${s}x''${s}/apps/silver-palace.png"
        [ -e "$dest" ] && continue
        for f in "$tmp"/*_"''${s}"x"''${s}"x32.png; do
          [ -e "$f" ] || continue
          mkdir -p "$(dirname "$dest")"
          # Atomic: an interrupted run must not leave a truncated PNG that
          # the `-e` check above would then accept forever.
          cp "$f" "$dest.tmp" && mv "$dest.tmp" "$dest"
          break
        done
      done
    '';
  };

  silverPalace = pkgs.writeShellApplication {
    name = "silver-palace";
    runtimeInputs = with pkgs; [
      umu-launcher
      util-linux # findmnt
      coreutils
      libnotify
      iconExtract
    ];
    text = ''
      launcher_exe=${lib.escapeShellArg launcherExe}
      prefix="$HOME/Games/silver-palace/prefix"
      proton=${lib.escapeShellArg (toString protonPath)}

      fail() {
        echo "silver-palace: $1" >&2
        notify-send -u critical -i silver-palace "Silver Palace" "$1" || true
        exit 1
      }

      [ -r "$launcher_exe" ] || fail "Launcher.exe not found: is /mnt/windows mounted?"

      # The launcher writes updates and logs next to itself; no probe file,
      # read the mount flags instead. A findmnt failure must not be silent.
      opts="$(findmnt -n -o OPTIONS --target "$(dirname "$launcher_exe")")" ||
        fail "findmnt could not read the mount options of $(dirname "$launcher_exe")"
      case ",$opts," in
        *,ro,*) ro=yes ;;
        *) ro=no ;;
      esac

      # --check is read-only: no icon extraction, no prefix creation.
      if [ "''${1:-}" = "--check" ]; then
        echo "launcher: $launcher_exe"
        echo "cwd:      $(dirname "$launcher_exe")"
        echo "prefix:   $prefix"
        echo "proton:   $proton"
        echo "mount ro: $ro"
        exit 0
      fi

      # Fallback for when the disk was not mounted at activation time.
      silver-palace-icon "$launcher_exe" "''${XDG_DATA_HOME:-$HOME/.local/share}/icons" || true

      [ "$ro" = no ] || fail "/mnt/windows is mounted read-only, remount it rw first."

      mkdir -p "$prefix"

      # Offload to the NVIDIA GPU (same variables as `nvidia-offload`).
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only

      export WINEPREFIX="$prefix"
      export PROTONPATH="$proton"
      export GAMEID=umu-default

      cd "$(dirname "$launcher_exe")"
      exec umu-run "$launcher_exe" "$@"
    '';
  };
in
{
  config = lib.mkIf isNixOS {
    home.packages = [ silverPalace ];

    # Right after a rebuild the icon is there if the disk is mounted; never fails.
    home.activation.silverPalaceIcon = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe iconExtract} ${lib.escapeShellArg launcherExe} ${lib.escapeShellArg "${config.xdg.dataHome}/icons"} || true
    '';

    # StartupWMClass omitted: it cannot be known without starting the game.
    xdg.desktopEntries.silver-palace = {
      name = "Silver Palace";
      exec = lib.getExe silverPalace;
      icon = "silver-palace";
      terminal = false;
      categories = [ "Game" ];
    };
  };
}
