{
  lib,
  fetchFromGitHub,
  rustPlatform,
  git,
  aws-lc,
  pkg-config,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "enroute";
  version = "0.4.2";

  src = fetchFromGitHub {
    owner = "enroute-sh";
    repo = "enroute";
    tag = "v${finalAttrs.version}";
    hash = "sha256-r0QG6NiTnlMwdWFBsxID89TTHpjvpG7F0r/oYlCx3Jc=";
  };

  cargoHash = "sha256-/yGtY3ynnNCV0qbXKTZw6G+ZUxHa6D6QWe0cmmWJsx4=";

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ aws-lc ];
  nativeCheckInputs = [ git ];

  meta = {
    description = "Programmable Git infrastructure backed by object storage";
    homepage = "https://enroute.sh";
    changelog = "https://github.com/enroute-sh/enroute/releases/tag/${finalAttrs.src.tag}";
    license = lib.licenses.asl20;
    mainProgram = "enroute";
    platforms = [
      "aarch64-darwin"
      "aarch64-linux"
      "x86_64-linux"
    ];
  };
})
