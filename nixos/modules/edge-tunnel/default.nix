{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.edge-tunnel;
  interface = "wg-edge";
  chain = "edge-tunnel";
  table = "5183";

  # Tailscale's rules start at 5210, and an exit node there would otherwise catch the replies
  rulePriority = "5100";

  active = cfg.enable && cfg.privateKeyFile != null;

  # Caddy trusts private addresses, and nobody on the internet has any of these
  nonPublicSources = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.0.0.0/24"
    "192.0.2.0/24"
    "192.168.0.0/16"
    "198.18.0.0/15"
    "198.51.100.0/24"
    "203.0.113.0/24"
    "224.0.0.0/3"
  ];

  ip = "${pkgs.iproute2}/bin/ip";
  iptables = "${config.networking.firewall.package}/bin/iptables -w -t mangle";
  ip6tables = "${config.networking.firewall.package}/bin/ip6tables -w -t mangle";

  cleanup = ''
    ${iptables} -D PREROUTING -i ${interface} -j ${chain} 2>/dev/null || true
    ${iptables} -D FORWARD -i ${interface} -j DROP 2>/dev/null || true
    ${iptables} -F ${chain} 2>/dev/null || true
    ${iptables} -X ${chain} 2>/dev/null || true
    ${ip6tables} -D PREROUTING -i ${interface} -j DROP 2>/dev/null || true
    ${ip} rule del priority ${rulePriority} 2>/dev/null || true
    ${ip} route flush table ${table} 2>/dev/null || true
  '';
in
{
  options.edge-tunnel = {
    enable = lib.mkEnableOption "a WireGuard tunnel to a VPS that forwards public web traffic to Caddy, so public DNS doesn't show the home IP";

    address = lib.mkOption {
      type = lib.types.str;
      default = "10.83.0.2";
      description = "This server's IPv4 address inside the tunnel. The VPS forwards ports 80 and 443 to it without changing the visitor's address, and allows only this address as a /32 for this peer.";
    };

    peerAddress = lib.mkOption {
      type = lib.types.str;
      default = "10.83.0.1";
      description = "The VPS's IPv4 address inside the tunnel, which the keepalive pings.";
    };

    endpoint = lib.mkOption {
      type = lib.types.str;
      example = "1.2.3.4:51820";
      description = "Public IP address and WireGuard port of the VPS, which this server dials out to.";
    };

    publicKey = lib.mkOption {
      type = lib.types.str;
      description = "WireGuard public key of the VPS.";
    };

    privateKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default =
        if config.secrets.available ? edge-tunnel-private-key then
          config.sops.secrets.edge-tunnel-private-key.path
        else
          null;
      defaultText = lib.literalExpression "the path of edge-tunnel-private-key in the host's secrets, or null without it";
      description = "File holding this server's WireGuard private key. The tunnel stays off while this is null.";
    };
  };

  config = lib.mkIf cfg.enable {
    warnings = lib.optional (
      !active
    ) "edge-tunnel: the tunnel is off until the host's secrets file has edge-tunnel-private-key";

    sops.secrets = lib.mkIf (config.secrets.available ? edge-tunnel-private-key) {
      edge-tunnel-private-key.restartUnits = [ "wireguard-${interface}.service" ];
    };

    networking.wireguard.interfaces = lib.mkIf active {
      ${interface} = {
        ips = [ "${cfg.address}/32" ];
        inherit (cfg) privateKeyFile;

        # A default route in the main table would send the VPN and everything else through the VPS
        allowedIPsAsRoutes = false;

        peers = [
          {
            name = "vps";
            inherit (cfg) publicKey endpoint;
            allowedIPs = [ "0.0.0.0/0" ];
            persistentKeepalive = 25;
          }
        ];

        # Filters in mangle, before the interface exists, because Tailscale accepts forwarded traffic ahead of other filter rules
        preSetup = ''
          ${cleanup}
          ${iptables} -N ${chain}
          ${lib.concatMapStringsSep "\n" (
            source: "${iptables} -A ${chain} -s ${source} -j DROP"
          ) nonPublicSources}
          ${iptables} -A ${chain} ! -d ${cfg.address} -j DROP
          ${iptables} -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
          ${iptables} -A ${chain} -p tcp -m conntrack --ctstate NEW -m multiport --dports ${toString config.caddy.httpPort},${toString config.caddy.httpsPort} -j RETURN
          ${iptables} -A ${chain} -j DROP
          ${iptables} -A PREROUTING -i ${interface} -j ${chain}
          ${iptables} -A FORWARD -i ${interface} -j DROP
          ${ip6tables} -A PREROUTING -i ${interface} -j DROP

          # Replies fail rather than leave by the home connection while the tunnel is down
          ${ip} route add unreachable default metric 4294967295 table ${table}
          ${ip} rule add from ${cfg.address} lookup ${table} priority ${rulePriority}
        '';
        postSetup = "${ip} route add default dev ${interface} table ${table}";
        # The unit stops at a failed link deletion, which would leave the rules behind
        preShutdown = ''
          if ! ${ip} link show ${interface} >/dev/null 2>&1; then
            ${cleanup}
            exit 0
          fi
        '';
        postShutdown = cleanup;
      };
    };

    # WireGuard looks for a restarted VPS only when data goes unanswered, which its own keepalives don't count as
    systemd.services."wireguard-${interface}-ping" = lib.mkIf active {
      description = "Reconnect ${interface} soon after the VPS restarts";
      bindsTo = [ "wireguard-${interface}.service" ];
      after = [ "wireguard-${interface}.service" ];
      wantedBy = [ "wireguard-${interface}.service" ];
      unitConfig.StartLimitIntervalSec = 0;
      serviceConfig = {
        ExecStart = "${pkgs.iputils}/bin/ping -q -i 10 -I ${cfg.address} ${cfg.peerAddress}";
        DynamicUser = true;
        Restart = "always";
        RestartSec = "10s";
      };
    };

    # Goes out to the VPS and back, so it needs the VPS, the tunnel, the forwarding and Caddy all working
    uptime-kuma.monitors.edge-tunnel = lib.mkIf active {
      type = "port";
      host = lib.head (lib.splitString ":" cfg.endpoint);
      port = config.caddy.httpsPort;
    };
  };
}
