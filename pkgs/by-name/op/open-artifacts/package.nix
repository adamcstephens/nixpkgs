{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs,
}:

buildNpmPackage (finalAttrs: {
  pname = "open-artifacts";
  version = "0.32.0";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "openartifactsai";
    repo = "open-artifacts";
    tag = "v${finalAttrs.version}";
    hash = "sha256-Vf4qHhkpyPac1vS9G8bs8BZujfCuenEo57lLXNNX7AU=";
  };

  npmDepsHash = "sha256-HMFr3sZ1BWSbMJerqMCfsCCHWcX0OGvJxKQrvGIyPPI=";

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
