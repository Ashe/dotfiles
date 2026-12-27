{
  config,
  lib,
  inputs,
  pkgs,
  shared-lib,
  ...
}:

let
  cfg = config.strata;
  package = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.strata;

  # Lists every model Strata has installed, so new ones need a service restart rather than a switch
  writeConfig = pkgs.writeShellApplication {
    name = "strata-llama-swap-config";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      shopt -s nullglob
      cd "$RUNTIME_DIRECTORY"

      # Copies, since only the app adds the reserve and only when it starts a model itself
      for model in "${config.xdg.dataHome}"/strata/install/strata-*.json; do
        jq --arg reserve ${toString cfg.vramReserve} \
          'if .args | index("--vram-reserve-mib") then . else .args += ["--vram-reserve-mib", $reserve] end' \
          "$model" > "''${model##*/}"
      done

      models=("$PWD"/strata-*.json)
      [ ''${#models[@]} -gt 0 ] || models=(/dev/null)

      jq --null-input --arg cli ${lib.getExe' package "strata-cli"} \
        --argjson port ${toString cfg.port} --argjson ttl ${toString (cfg.idleMinutes * 60)} \
        --from-file ${./llama-swap.jq} "''${models[@]}" > llama-swap.json
    '';
  };
in
{
  options.strata = {
    enable = lib.mkEnableOption "Strata, with its models served on demand";
    port = lib.mkOption {
      type = lib.types.port;
      default = shared-lib.ports.strata;
      description = "Port on this machine where llama-swap serves Strata's models";
    };
    idleMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 15;
      description = "Minutes without a request before the loaded model is stopped, which frees its memory";
    };
    vramReserve = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 1536;
      description = "MiB of graphics memory models leave free for the desktop, unless Strata set its own amount for one";
    };
  };

  config = lib.mkIf cfg.enable {

    # Install Strata - runs large language models locally
    home.packages = [ package ];

    # Start whichever model a request names, and stop the one before it
    systemd.user.services.strata = {
      Unit.Description = "Strata models on demand, through llama-swap";
      Service = {
        RuntimeDirectory = "strata";
        ExecStartPre = lib.getExe writeConfig;
        ExecStart = "${lib.getExe pkgs.llama-swap} -config %t/strata/llama-swap.json -listen 127.0.0.1:${toString cfg.port}";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
