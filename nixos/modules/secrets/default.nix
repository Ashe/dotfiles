{
  inputs,
  config,
  lib,
  ...
}:

let
  cfg = config.secrets;
  file =
    if cfg.directory != null && builtins.pathExists (cfg.directory + "/secrets.yaml") then
      cfg.directory + "/secrets.yaml"
    else
      null;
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
    if file == null then
      [ ]
    else
      lib.filter (line: line != "" && !lib.hasPrefix " " line) (
        lib.splitString "\n" (builtins.readFile file)
      );
  keyOf = line: builtins.match "([a-z][a-z0-9-]*): .*" line;
  fileKeys = map (line: lib.head (keyOf line)) (lib.filter (line: keyOf line != null) topLevelLines);
  unexpectedLines = lib.filter (
    line: keyOf line == null && line != "sops:" && !lib.hasPrefix "#ENC[" line
  ) topLevelLines;
  fileSecrets = lib.genAttrs fileKeys (_: file);
in
{
  imports = [ inputs.sops-nix.nixosModules.sops ];

  options.secrets = {
    directory = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Directory holding this host's secrets.yaml, a sops file with one secret value per top-level key, and its key.pub";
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
        {
          assertion = cfg.directory == null || file != null;
          message = "secrets: ${toString cfg.directory} has no secrets.yaml. Create it with sops, or run jj st if it's new so the flake can see it";
        }
      ];
    }
    (lib.mkIf (file != null) {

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
          message = "secrets: ${toString file} has top-level lines that aren't lowercase kebab-case keys, so some secrets would go unnoticed";
        }
      ];
    })
  ];
}
