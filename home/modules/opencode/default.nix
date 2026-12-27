{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:

{
  options.opencode.enable = lib.mkEnableOption "opencode";

  config = lib.mkIf config.opencode.enable {

    # Configure opencode - an opensource AI agent harness
    programs.opencode = {
      enable = true;
      package = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode;
      settings = lib.mkMerge [
        (builtins.fromJSON (builtins.readFile ./settings.json))

        # Ask Strata which models it has, so loading another one there needs no switch
        (lib.mkIf config.strata.enable {
          providers.strata = {
            name = "Strata (local)";
            package = "@ai-sdk/openai-compatible";
            settings = {
              baseURL = "http://127.0.0.1:${toString config.strata.port}/v1";
              apiKey = "{file:${config.strata.apiKeyFile}}";
            };

            # Strata lists context sizes and image support the way OpenRouter does
            discovery.format = "openrouter";
          };
        })
      ];

      # Formatters, matching the neovim conform set
      extraPackages = with pkgs; [
        rustfmt # Rust
        clang-tools # C/C++ (clang-format)
        fourmolu # Haskell
        stylua # Lua
        google-java-format # Java
        yq-go # Yaml
        jq # Json
        taplo # Toml
        libxml2 # Xml (xmllint)
      ];
    };

    xdg.configFile."opencode/cli.json" = {
      source = ./cli.json;
      force = true;
    };
  };
}
