{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  options.zen-browser = {
    enable = lib.mkEnableOption "zen-browser";
    certificates = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      description = "CA certificates Zen imports into its own certificate store and trusts.";
    };
  };

  config = lib.mkIf config.zen-browser.enable {

    home.packages =
      let
        zen = inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default;

        # Zen reads policies from the unwrapped package, which extraPolicies reaches but wrapFirefox's options don't
        withCertificates =
          if config.zen-browser.certificates != [ ] && pkgs.stdenv.hostPlatform.isLinux then
            zen.override {
              extraPolicies.Certificates.Install = map (c: "${c}") config.zen-browser.certificates;
            }
          else
            zen;
      in
      [ (config.lib.nixGL.wrap withCertificates) ];

    warnings = lib.optional (
      config.zen-browser.certificates != [ ] && !pkgs.stdenv.hostPlatform.isLinux
    ) "zen-browser.certificates is only applied on Linux";
  };
}
