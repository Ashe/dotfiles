{ lib, shared-lib, ... }:

{
  # Custom module containing commonly required data for service modules
  options.server = {
    ip = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      description = "Local IP address of this machine";
    };
    router = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Local IP address of the router on this machine's network";
    };
    domain = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      description = "Local domain name for this server";
    };
    publicDomain = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Public-facing domain for externally exposed services e.g. aas.sh";
    };
    defaultPorts = lib.mkOption {
      type = with lib.types; lazyAttrsOf anything;
      default = { };
      description = ''
        Central inventory of service port defaults. Override a service's own
        port option instead; changing this inventory requires lib.mkForce.
      '';
    };
  };

  config.server.defaultPorts = shared-lib.ports;
}
