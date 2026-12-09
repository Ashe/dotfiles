{
  inputs,
  config,
  lib,
  ...
}:

let
  cfg = config.secrets;
  # Per-program files were folded into the host's secrets file, so any left over would go unread
  strayFiles =
    if cfg.directory == null then
      [ ]
    else
      lib.attrNames (
        lib.filterAttrs (name: _: lib.hasSuffix ".sops" name) (builtins.readDir cfg.directory)
      );

  # sops leaves a YAML file's key names in plain text, one top-level `key: ENC[...]` line each
  topLevelLines =
    if cfg.file == null then
      [ ]
    else
      lib.filter (line: line != "" && !lib.hasPrefix " " line) (
        lib.splitString "\n" (builtins.readFile cfg.file)
      );
  keyOf = line: builtins.match "([a-z][a-z0-9-]*): .*" line;
  fileKeys = map (line: lib.head (keyOf line)) (lib.filter (line: keyOf line != null) topLevelLines);
  unexpectedLines = lib.filter (
    line: keyOf line == null && line != "sops:" && !lib.hasPrefix "#ENC[" line
  ) topLevelLines;
  fileSecrets = lib.genAttrs fileKeys (_: cfg.file);
in
{
  imports = [ inputs.sops-nix.nixosModules.sops ];

  options.secrets = {
    directory = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Directory holding this host's unencrypted files, such as its key.pub and caddy-ca.crt";
    };
    file = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "This host's sops YAML file, one secret value per top-level key";
    };
    available = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      readOnly = true;
      default = fileSecrets;
      description = "Every secret this host has, by name, so modules can check `config.secrets.available ? <name>`";
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = strayFiles == [ ];
          message = "secrets: ${lib.concatStringsSep ", " strayFiles} in ${toString cfg.directory} aren't read any more. Move each into the host's secrets file as a key";
        }
      ];
    }
    (lib.mkIf (cfg.file != null) {

      # Decrypt with the host's own SSH key, which ssh-to-age turns into its age recipient in .sops.yaml
      sops = {
        age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        gnupg.sshKeyPaths = [ ];
        secrets = lib.mapAttrs (_: file: {
          sopsFile = file;
          format = "yaml";
        }) fileSecrets;
      };

      assertions = [
        {
          assertion = unexpectedLines == [ ];
          message = "secrets: ${toString cfg.file} has top-level lines that aren't lowercase kebab-case keys, so some secrets would go unnoticed";
        }
      ];
    })
  ];
}
