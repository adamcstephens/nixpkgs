{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs,
}:

buildNpmPackage (finalAttrs: {
  pname = "open-artifacts";
  version = "0.35.0";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "openartifactsai";
    repo = "open-artifacts";
    tag = "v${finalAttrs.version}";
    hash = "sha256-HDJCHTm0DETETeQ7UNFOO/HkVQlX/cEergaPDG9p/kg=";
  };

  npmDepsHash = "sha256-zp3mCo5aspG8UNLOlWpBURSoAb94+3S+wzzMA/+8pQ4=";

  nativeBuildInputs = [ makeWrapper ];

  postBuild = ''
    node scripts/build-skill.mjs
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib
    cp -r skills/open-artifacts $out/lib/
    makeWrapper ${lib.getExe nodejs} $out/bin/open-artifacts \
      --add-flags "$out/lib/open-artifacts/scripts/open-artifacts.mjs"

    runHook postInstall
  '';

  meta = {
    description = "Local editors, CLI and MCP server for artifacts created by AI agents";
    homepage = "https://github.com/openartifactsai/open-artifacts";
    changelog = "https://github.com/openartifactsai/open-artifacts/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.asl20;
    maintainers = with lib.maintainers; [ adamcstephens ];
    mainProgram = "open-artifacts";
  };
})
