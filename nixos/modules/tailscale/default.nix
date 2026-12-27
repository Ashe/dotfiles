{ config, lib, ... }:

{
  options.tailscale = {
    enable = lib.mkEnableOption "tailscale";
    subnetRouter = lib.mkEnableOption "subnet router";
    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.tailscale;
      description = "UDP port for incoming Tailscale connections.";
    };
    localDomains = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        lab = [ "192.168.1.83" ];
      };
      description = "Domains to look up on the given nameservers, whatever DNS the tailnet sets. Setting any turns on systemd-resolved.";
    };
  };

  config = lib.mkIf config.tailscale.enable {
    services.tailscale = {
      enable = true;
      port = config.tailscale.port;
      useRoutingFeatures = lib.mkIf config.tailscale.subnetRouter "server";
      # NixOS only applies extraUpFlags when an auth key is set
      extraSetFlags = lib.mkIf config.tailscale.subnetRouter [
        "--advertise-routes=${lib.concatStringsSep "." (lib.take 3 (lib.splitString "." config.server.ip))}.0/24"
      ];
    };

    # Tailscale replaces the system's nameservers unless resolved keeps each network's own apart
    services.resolved = lib.mkIf (config.tailscale.localDomains != { }) {
      enable = true;
      dnsDelegates = lib.mapAttrs (domain: servers: {
        Delegate = {
          DNS = servers;
          Domains = [ "~${domain}" ];
        };
      }) config.tailscale.localDomains;
    };

    networking.firewall = {
      trustedInterfaces = [ "tailscale0" ];
      allowedUDPPorts = [ config.tailscale.port ];
    };
  };
}
