{
  inputs,
  config,
  lib,
  ...
}:

let
  cfg = config.secrets;
  files =
    if cfg.directory == null then
      { }
    else
      lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".sops" name) (
        builtins.readDir cfg.directory
      );
  directorySecrets = lib.mapAttrs' (
    name: _: lib.nameValuePair (lib.removeSuffix ".sops" name) "${cfg.directory}/${name}"
  ) files;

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
      description = "Directory holding this host's plain files and any sops-encrypted <name>.sops files";
    };
    file = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "This host's sops YAML file, one secret value per top-level key";
    };
    available = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      readOnly = true;
      default = directorySecrets // fileSecrets;
      description = "Every secret this host has, by name, so modules can check `config.secrets.available ? <name>`";
    };
  };

  config = lib.mkIf (cfg.directory != null || cfg.file != null) {

    # Decrypt with the host's own SSH key, which ssh-to-age turns into its age recipient in .sops.yaml
    sops = {
      age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      gnupg.sshKeyPaths = [ ];
      defaultSopsFormat = "binary";
      secrets =
        lib.mapAttrs (_: file: { sopsFile = file; }) directorySecrets
        // lib.mapAttrs (_: file: {
          sopsFile = file;
          format = "yaml";
        }) fileSecrets;
    };

    assertions = [
      {
        assertion = unexpectedLines == [ ];
        message = "secrets: ${toString cfg.file} has top-level lines that aren't lowercase kebab-case keys, so some secrets would go unnoticed";
      }
      {
        assertion = lib.intersectLists (lib.attrNames directorySecrets) fileKeys == [ ];
        message = "secrets: ${lib.concatStringsSep ", " (lib.intersectLists (lib.attrNames directorySecrets) fileKeys)} exist both as files and as keys";
      }
    ];
  };
}
