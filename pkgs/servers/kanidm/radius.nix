{
  cargoDeps,
  env,
  meta,
  patches,
  postPatch,
  src,
  version,

  aws-lc,
  freeradius,
  lib,
  openssl,
  pkg-config,
  rustPlatform,
  talloc,
}:

rustPlatform.buildRustPackage {
  pname = "kanidm-radius";
  inherit
    version
    src
    cargoDeps
    patches
    postPatch
    env
    ;

  __structuredAttrs = true;

  nativeBuildInputs = [
    pkg-config
    rustPlatform.bindgenHook
  ];

  buildInputs = [
    aws-lc
    freeradius
    openssl
    talloc
  ];

  cargoBuildFlags = [
    "--package"
    "rlm_kanidm"
    "--lib"
    "--features"
    "extern-freeradius-module"
  ];

  doCheck = false;

  postInstall = ''
    mv $out/lib/librlm_kanidm.so $out/lib/rlm_kanidm.so
    mkdir --parents $out/etc
    cp --recursive rlm_kanidm/container $out/etc/raddb
  '';

  meta = {
    inherit (meta)
      changelog
      homepage
      license
      maintainers
      knownVulnerabilities
      ;
    description = "FreeRADIUS module for authenticating against Kanidm";
    platforms = lib.platforms.linux;
  };
}
