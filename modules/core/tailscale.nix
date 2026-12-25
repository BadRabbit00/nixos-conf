{ config, pkgs, lib, ... }:

let
  tailscale = lib.getExe config.services.tailscale.package;

  # Short wrapper: `ts up|down|status`.
  ts = pkgs.writeShellApplication {
    name = "ts";
    text = ''
      case "''${1:-}" in
        up) shift; exec ${tailscale} up "$@" ;;
        down) shift; exec ${tailscale} down "$@" ;;
        status) shift; exec ${tailscale} status "$@" ;;
        *)
          echo "usage: ts up|down|status" >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  # Tailnet client to reach a remote server. Login is done manually (`tailscale up`).
  # openFirewall, trustedInterfaces and Tailscale SSH are intentionally left off:
  # client only, minimal exposure.
  services.tailscale = {
    enable = true;
    # Loose reverse-path filter so accepted subnet routes / exit nodes work with the firewall.
    useRoutingFeatures = "client";
    # Lets the regular user run tailscale without sudo.
    extraSetFlags = [ "--operator=BadRabbit" ];
  };

  environment.systemPackages = [ ts ];
}
