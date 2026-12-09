{
  config,
  lib,
  pkgs,
  ...
}:

let
  # nix run .#caddy-ca -- <host> adds the root CA's key to the host's secrets and its cert to the host's folder
  hasCaKey = config.secrets.available ? caddy-ca-private-key;
  hasCaCert = config.caddy.caCertificate != null;
  useCa = hasCaKey && hasCaCert;

  # Copy the cert on its own so Caddy's config doesn't change with every commit to the repo
  caCert = pkgs.writeText "caddy-ca.crt" (builtins.readFile config.caddy.caCertificate);
in
{
  options.caddy = {
    enable = lib.mkEnableOption "caddy";
    httpPort = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.caddy.http;
      description = "Port for Caddy's HTTP listener.";
    };
    httpsPort = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.caddy.https;
      description = "Port for Caddy's HTTPS listener.";
    };
    caCertificate = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Root CA certificate that signs local sites, whose key is caddy-ca-private-key in the host's secrets. When null, Caddy generates its own root at runtime.";
    };
    adminPort = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.caddy.admin;
      description = "Port for Caddy's loopback admin API.";
    };
    services = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            createReverseProxy = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = ''
                Whether the caddy module should automatically create a
                reverse-proxy for this service. Defaults to true.
                If set to false, it is expected that caddy is handled manually.
              '';
            };
            host = lib.mkOption {
              type = lib.types.str;
              default = "127.0.0.1";
              description = ''
                Host/IP the backend service listens on. Defaults to localhost.
              '';
            };
            port = lib.mkOption {
              type = lib.types.port;
              description = ''
                Port the service listens on. If null, you must create the
                matching vhost name yourself.
              '';
            };
            backendProtocol = lib.mkOption {
              type = lib.types.enum [
                "http"
                "https"
              ];
              default = "http";
              description = ''
                Protocol the backend service speaks. Most services use http.
                Use https for services like Cockpit that only accept HTTPS
                connections.
              '';
            };
            public = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether this service is exposed publicly via the external domain
              '';
            };
          };
        }
      );
      default = { };
    };
  };

  config = lib.mkIf config.caddy.enable {

    # Caddy reads the root CA key itself
    sops.secrets = lib.mkIf hasCaKey { caddy-ca-private-key.owner = config.services.caddy.user; };

    # Enable caddy, a reverse proxy that allows access to services via subdomains
    services.caddy =
      let

        # The HTTPS port is forwarded for public services, so outsiders could otherwise reach local ones by Host header
        lanOnly = ''
          @outside not remote_ip private_ranges 100.64.0.0/10
          abort @outside
        '';

        # Generate a vhost config for a given service and domain
        # Also log all requests as JSON so CrowdSec can read them via journald
        mkVhost =
          {
            name,
            svc,
            domain,
            local,
          }:
          lib.nameValuePair "${name}.${domain}" {
            extraConfig = ''
              ${lib.optionalString local "tls internal"}
              ${lib.optionalString local lanOnly}
              log {
                output stdout
                format json
              }
            ''
            + lib.optionalString svc.createReverseProxy ''
              reverse_proxy ${svc.backendProtocol}://${svc.host}:${toString svc.port} {
                ${lib.optionalString (svc.backendProtocol == "https") ''
                  transport http {
                    tls_insecure_skip_verify
                  }
                ''}
              }
            '';
          };

        # Hosts that are available by default when caddy is enabled
        defaultHosts = {

          # Expose internal certificate so that caddy can easily be trusted
          "cert.${config.server.domain}" = {
            extraConfig =
              let
                outputFile = "${config.server.domain}-ca.crt";

                # Caddy doesn't copy a configured root into its storage
                certDir =
                  if useCa then
                    pkgs.linkFarm "caddy-ca" [
                      {
                        name = "root.crt";
                        path = caCert;
                      }
                    ]
                  else
                    "/var/lib/caddy/.local/share/caddy/pki/authorities/local/";
              in
              ''
                tls internal
                ${lanOnly}
                redir / /${outputFile} 302
                route /${outputFile} {
                    header Content-Type application/x-pem-file
                    header Content-Disposition 'attachment; filename="${outputFile}"'
                    rewrite * /root.crt
                    file_server {
                      root ${certDir}
                    }
                }
                respond / 404
              '';
          };
        };

        # All services get an internal vhost
        localVirtualHosts = lib.mapAttrs' (
          name: svc:
          mkVhost {
            inherit name svc;
            domain = config.server.domain;
            local = true;
          }
        ) config.caddy.services;

        # Public services also get an external vhost
        publicVirtualHosts = lib.mapAttrs' (
          name: svc:
          mkVhost {
            inherit name svc;
            domain = config.server.publicDomain;
            local = false;
          }
        ) (lib.filterAttrs (_: svc: svc.public) config.caddy.services);
      in
      {
        enable = true;
        httpPort = config.caddy.httpPort;
        httpsPort = config.caddy.httpsPort;
        # Make Caddy's otherwise implicit admin listener explicit and configurable.
        # Abort before redir and route so lanOnly guards every handler
        # Skip installing the root into the system trust store, which is read-only on NixOS
        globalConfig = ''
          admin localhost:${toString config.caddy.adminPort}
          order abort first
          skip_install_trust
        ''
        + lib.optionalString useCa ''
          pki {
            ca local {
              root {
                cert ${caCert}
                key ${config.sops.secrets.caddy-ca-private-key.path}
              }
            }
          }
        '';
        virtualHosts = lib.mkMerge [
          defaultHosts
          localVirtualHosts
          (lib.optionalAttrs (config.server.publicDomain != null) publicVirtualHosts)
        ];
      };

    # Monitor caddy availability via uptime-kuma
    uptime-kuma.monitors.caddy = {
      type = "port";
      port = config.caddy.adminPort;
    };

    # Allow HTTP and HTTPS traffic through the firewall
    networking.firewall.allowedTCPPorts = [
      config.caddy.httpPort
      config.caddy.httpsPort
    ];

    systemd.services.caddy =
      let
        caddyDataDir = "/var/lib/caddy/.local/share/caddy";
        caddyPkiDir = "${caddyDataDir}/pki/authorities/local";
      in
      {
        # Ensure the PKI directory exists with proper permissions
        preStart = ''
          mkdir -p ${caddyPkiDir}
          chown -R caddy:caddy ${caddyDataDir}
        ''
        # Caddy reuses a stored intermediate even when another root signed it, so drop it and its leaves
        + lib.optionalString useCa ''
          if [ -e ${caddyPkiDir}/intermediate.crt ] \
            && ! ${lib.getExe pkgs.openssl} verify -CAfile ${caCert} ${caddyPkiDir}/intermediate.crt >/dev/null 2>&1; then
            rm -f ${caddyPkiDir}/intermediate.crt ${caddyPkiDir}/intermediate.key
            rm -rf ${caddyDataDir}/certificates/local
          fi
        '';

        # certutil is required to install internal root cert when using tls internal
        # Without it, certificate generation fails silently
        path = [ pkgs.nssTools ];
      };

    # Allow crowdsec to monitor caddy's logs for threats
    crowdsec.collections = [ "crowdsecurity/caddy" ];
    crowdsec.acquisitions.caddy = {
      journalmatch = "_SYSTEMD_UNIT=caddy.service";
      type = "syslog";
    };

    # Create homepage entry for caddy
    homepage.services.Caddy = {
      icon = "caddy.png";
      description = "Reverse proxy";
      ping = "http://127.0.0.1:${toString config.caddy.adminPort}";
      widget = {
        type = "caddy";
        url = "http://127.0.0.1:${toString config.caddy.adminPort}";
      };
    };

    assertions = lib.flatten [
      {
        assertion = hasCaKey == hasCaCert;
        message = ''
          caddy: the host has only one of caddy-ca-private-key in its secrets and caddy.caCertificate.
              Restore the missing one, or remove both and run 'nix run .#caddy-ca -- <host>'.
        '';
      }

      (lib.mapAttrsToList (name: svc: [
        # Public service but no publicDomain set
        {
          assertion = !svc.public || config.server.publicDomain != null;
          message = ''
            caddy: service '${name}' has public = true, but server.publicDomain is not set.
                Either:
                    A: Set 'server.publicDomain' (see server module), or
                    B: Set 'caddy.services.${name}.public = false'.
          '';
        }

        # Public service but crowdsec not enabled
        {
          assertion = !svc.public || config.crowdsec.enable;
          message = ''
            caddy: service '${name}' has public = true, but crowdsec is not enabled.
                Either:
                    A: Enable crowdsec before exposing '${name}' publicly, or
                    B: Set 'caddy.services.${name}.public = false'.
          '';
        }

        # Public service but no matching crowdsec acquisition registered
        {
          assertion = !svc.public || builtins.hasAttr name config.crowdsec.acquisitions;
          message = ''
            caddy: service '${name}' has public = true, but no crowdsec acquisition named '${name}' exists.
                Either:
                    A: Create the 'crowdsec.acquisitions.${name}' source in the '${name}' module, or
                    B: Set 'caddy.services.${name}.public = false'.
          '';
        }

      ]) config.caddy.services)
    ];
  };
}
