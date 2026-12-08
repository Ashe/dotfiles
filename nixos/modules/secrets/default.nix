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
in
{
  imports = [ inputs.sops-nix.nixosModules.sops ];

  options.secrets = {
    directory = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Directory holding this host's sops-encrypted <name>.sops files";
    };
    available = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      readOnly = true;
      default = lib.mapAttrs' (
        name: _: lib.nameValuePair (lib.removeSuffix ".sops" name) "${cfg.directory}/${name}"
      ) files;
      description = "Every secret in the directory, by name, so modules can check `config.secrets.available ? <name>`";
    };
  };

  config = lib.mkIf (cfg.directory != null) {

    # Decrypt with the host's own SSH key, which ssh-to-age turns into its age recipient in .sops.yaml
    sops = {
      age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      gnupg.sshKeyPaths = [ ];
      defaultSopsFormat = "binary";
      secrets = lib.mapAttrs (_: file: { sopsFile = file; }) cfg.available;
    };
  };
}
