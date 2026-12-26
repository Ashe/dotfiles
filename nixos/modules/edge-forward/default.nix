{ config, lib, ... }:

let
  cfg = config.edge-forward;
  interface = "wg-edge";
  inherit (config.server.defaultPorts) caddy;

  missing =
    lib.optional (
      cfg.privateKeyFile == null
    ) "edge-tunnel-private-key in the host's secrets.yaml (run jj st if the file is new)"
    ++ lib.optional (cfg.peerPublicKey == null) "edge-forward.peerPublicKey";
  active = cfg.enable && missing == [ ];
in
{
  options.edge-forward = {
    enable = lib.mkEnableOption "forwarding of public web traffic through WireGuard to a home server running the edge-tunnel module";

    address = lib.mkOption {
      type = lib.types.str;
      default = "10.83.0.1";
      description = "This machine's IPv4 address inside the tunnel. The edge-tunnel module's keepalive pings it.";
    };

    peerAddress = lib.mkOption {
      type = lib.types.str;
      default = "10.83.0.2";
      description = "The home server's IPv4 address inside the tunnel, which gets ports 80 and 443 with the visitor's own address as the source.";
    };

    peerPublicKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "WireGuard public key of the home server. The tunnel stays off while this is null.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.edgeTunnel;
      description = "UDP port WireGuard listens on, which the home server dials out to.";
    };

    privateKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default =
        if config.secrets.available ? edge-tunnel-private-key then
          config.sops.secrets.edge-tunnel-private-key.path
        else
          null;
      defaultText = lib.literalExpression "the path of edge-tunnel-private-key in the host's secrets, or null without it";
      description = "File holding this machine's WireGuard private key. The tunnel stays off while this is null.";
    };
  };

  config = lib.mkIf cfg.enable {
    warnings = lib.optional (
      !active
    ) "edge-forward: nothing is forwarded until these are set: ${lib.concatStringsSep " and " missing}";

    sops.secrets = lib.mkIf (config.secrets.available ? edge-tunnel-private-key) {
      edge-tunnel-private-key.restartUnits = [ "wireguard-${interface}.service" ];
    };

    # On from the start, so turning the tunnel on later doesn't swap the firewall of a machine only reachable over SSH
    networking.nftables = {
      enable = true;

      # The source address stays the visitor's, since the home server bans and trusts by address
      tables.edge-forward = lib.mkIf active {
        family = "inet";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat; policy accept;
            iifname != "${interface}" fib daddr type local tcp dport { ${toString caddy.http}, ${toString caddy.https} } dnat ip to ${cfg.peerAddress}
          }

          # Naming the tunnel both ways keeps traffic off the public interface when the tunnel is gone
          chain forward {
            type filter hook forward priority filter; policy drop;
            iifname "${interface}" ct state established,related accept
            oifname "${interface}" ct state established,related accept
            iifname != "${interface}" oifname "${interface}" ct state new ct status dnat accept
          }
        '';
      };
    };
    networking.wireguard.interfaces = lib.mkIf active {
      ${interface} = {
        ips = [ "${cfg.address}/32" ];
        listenPort = cfg.port;
        inherit (cfg) privateKeyFile;
        peers = [
          {
            name = "home";
            publicKey = cfg.peerPublicKey;
            allowedIPs = [ "${cfg.peerAddress}/32" ];
          }
        ];
      };
    };
    networking.firewall = {
      allowedUDPPorts = lib.optional active cfg.port;

      # Nobody outside the tunnel can pose as an address inside it
      checkReversePath = "strict";
    };
    boot.kernel.sysctl = lib.mkIf active { "net.ipv4.ip_forward" = 1; };
  };
}
