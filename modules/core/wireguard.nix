{
  config,
  lib,
  pkgs,
  ...
}:

# Manually started WireGuard client tunnels (never autostarted).
#
# Add a tunnel:
#   1. Encrypt the ready wg-quick config (the file name must be <interface>.conf):
#        nix shell nixpkgs#sops -c sops encrypt --input-type binary --output-type binary \
#          --filename-override modules/core/secrets/wireguard-conf/<iface>.conf \
#          /path/to/plain.conf > modules/core/secrets/wireguard-conf/<iface>.conf
#   2. `git add` it and add one entry to `tunnels` below.
# Use: `<command> up|down|status`.
let
  tunnels = {
    ITD-VPN-AAAG = {
      command = "wg-aaag";
    };
  };

  systemctl = lib.getExe' pkgs.systemd "systemctl";
  wg = lib.getExe' pkgs.wireguard-tools "wg";
  # sudo must be the setuid wrapper, not the store binary.
  sudo = "/run/wrappers/bin/sudo";

  # Tailscale policy rules (5210-5270) are consulted before `main`, so an exit node
  # or an accepted subnet route would swallow the tunnel's routes. Priority 5100
  # sends the tunnel's networks to `main` first. It must stay below 5200: Tailscale
  # treats every ip rule in [5200, 5300) as its own, and deleting one of ours there
  # triggers its "somebody deleted ip rules; restoring" resync.
  # Default and split-default routes (/0, /1, e.g. 0.0.0.0/1 + 128.0.0.0/1) are
  # skipped: a rule for them would pull tailnet traffic (100.64.0.0/10) into `main`;
  # wg-quick handles them with its own fwmark table.
  bypass = pkgs.writeShellApplication {
    name = "wg-tailscale-bypass";
    runtimeInputs = [
      pkgs.iproute2
      pkgs.wireguard-tools
      pkgs.coreutils
    ];
    text = ''
      action=$1
      iface=$2
      prio=5100
      # Remembered CIDRs: the interface is already gone at ExecStopPost.
      state="/run/wg-quick-$iface/bypass-cidrs"

      family() {
        case "$1" in
          *:*) echo -6 ;;
          *) echo -4 ;;
        esac
      }

      del_rule() {
        # Loop also removes duplicates; a missing rule is not an error.
        while ip "$(family "$1")" rule del to "$1" priority "$prio" lookup main 2>/dev/null; do :; done
      }

      case "$action" in
        start)
          : > "$state"
          wg show "$iface" allowed-ips | cut -f2 | tr ' ' '\n' | while read -r cidr; do
            case "$cidr" in
              ""|"(none)"|*/0|*/1) continue ;;
            esac
            echo "$cidr" >> "$state"
            del_rule "$cidr"
            ip "$(family "$cidr")" rule add to "$cidr" priority "$prio" lookup main
          done
          ;;
        stop)
          # systemd skips ExecStop when ExecStartPost fails, which would leave the
          # interface up while the runtime directory is removed; tear it down here.
          conf="/run/wg-quick-$iface/$iface.conf"
          if ip link show dev "$iface" >/dev/null 2>&1; then
            if [ -f "$conf" ]; then
              wg-quick down "$conf" || true
            else
              ip link del dev "$iface" || true
            fi
          fi
          if [ -f "$state" ]; then
            while read -r cidr; do
              del_rule "$cidr"
            done < "$state"
            rm -f "$state"
          fi
          # Cleanup must never fail the unit.
          exit 0
          ;;
        *)
          echo "usage: wg-tailscale-bypass start|stop <iface>" >&2
          exit 2
          ;;
      esac
    '';
  };

  mkHelper =
    iface:
    { command }:
    pkgs.writeShellApplication {
      name = command;
      text = ''
        unit="wg-quick-${iface}.service"
        case "''${1:-}" in
          up) ${sudo} ${systemctl} start "$unit" ;;
          down) ${sudo} ${systemctl} stop "$unit" ;;
          status)
            ${systemctl} --no-pager status "$unit" || true
            if ${systemctl} is-active --quiet "$unit"; then
              # Only non-secret fields: keys are never printed.
              for field in endpoints allowed-ips latest-handshakes transfer; do
                echo "== $field"
                ${sudo} ${wg} show ${iface} "$field"
              done
            fi
            ;;
          *)
            echo "usage: ${command} up|down|status" >&2
            exit 2
            ;;
        esac
      '';
    };
in
{
  sops.secrets = lib.mapAttrs' (
    iface: _:
    lib.nameValuePair "wireguard-conf/${iface}.conf" {
      sopsFile = ./secrets/wireguard-conf + "/${iface}.conf";
      format = "binary";
      owner = "root";
      mode = "0400";
    }
  ) tunnels;

  networking.wg-quick.interfaces = lib.mapAttrs (iface: _: {
    configFile = config.sops.secrets."wireguard-conf/${iface}.conf".path;
    autostart = false;
  }) tunnels;

  systemd.services = lib.mapAttrs' (
    iface: _:
    lib.nameValuePair "wg-quick-${iface}" {
      serviceConfig = {
        ExecStartPost = "${lib.getExe bypass} start ${iface}";
        ExecStopPost = "${lib.getExe bypass} stop ${iface}";
      };
    }
  ) tunnels;

  assertions =
    lib.mapAttrsToList (iface: _: {
      assertion = builtins.match "[a-zA-Z0-9_=+.-]{1,15}" iface != null;
      message = "wireguard tunnel \"${iface}\": interface name must match ^[a-zA-Z0-9_=+.-]{1,15}$ (wg-quick / kernel IFNAMSIZ limit).";
    }) tunnels
    ++ lib.mapAttrsToList (
      iface:
      { command }:
      {
        assertion = builtins.length (lib.filter (t: t.command == command) (lib.attrValues tunnels)) == 1;
        message = "wireguard tunnel \"${iface}\": command \"${command}\" is used by more than one tunnel; commands must be unique.";
      }
    ) tunnels;

  environment.systemPackages = lib.mapAttrsToList mkHelper tunnels;
}
