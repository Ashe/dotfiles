# Mira, an AI PR reviewer, built from the mira-t3 flake input with its dashboard UI
{
  lib,
  src,
  python3Packages,
  buildNpmPackage,
  gitMinimal,
}:

let
  version = "0.11.1-unstable-${lib.substring 0 8 (src.lastModifiedDate or "19700101")}";

  ui = buildNpmPackage {
    pname = "mira-ui";
    inherit version;
    src = "${src}/ui/mira";
    npmDepsHash = "sha256-P1R8u71T49L906jTL17E4oAELfETQpxvxhuihapLo0c=";
    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';
  };
in
python3Packages.buildPythonApplication {
  pname = "mira-reviewer";
  inherit version src;
  pyproject = true;

  build-system = [ python3Packages.hatchling ];

  # Core and the serve extra, without Postgres, Bedrock or the Codex CLI
  dependencies =
    with python3Packages;
    [
      click
      httpx
      jinja2
      pydantic
      pygithub
      pyyaml
      tenacity
      tiktoken
      unidiff
      fastapi
      uvicorn
      websockets
      pyjwt
      cryptography
    ]
    ++ uvicorn.optional-dependencies.standard;

  nativeCheckInputs = with python3Packages; [
    pytestCheckHook
    pytest-asyncio
    pytest-mock
    psycopg
    gitMinimal
  ];

  # Needs boto3, which is left out with the Bedrock provider
  disabledTests = [ "test_bedrock_ignores_api_style" ];

  # Its fake client crashes on Starlette 1.10, though Mira itself is fine
  disabledTestPaths = [ "tests/test_spa_fallback_traversal.py" ];

  # Without this Mira only looks for the UI in its Docker image's /app/ui_dist
  makeWrapperArgs = [
    "--set-default"
    "MIRA_UI_DIST"
    "${ui}"
  ];

  pythonImportsCheck = [ "mira" ];

  passthru = { inherit ui; };

  meta = {
    description = "Self-hosted AI PR reviewer, with T3 Code as its model backend";
    homepage = "https://github.com/luvcie/mira-t3";
    license = lib.licenses.asl20;
    mainProgram = "mira";
    platforms = lib.platforms.linux;
  };
}
