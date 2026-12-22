{
  v8Package,

  apple-sdk_15,
  clangStdenv,
  cctools,
  darwin,
  darwinMinVersionHook,
  icu,
  lib,
  ninja,
  nodejs-slim_26,
  pkg-config,
  python3,
  unixtools,
}:

let
  inherit (clangStdenv.hostPlatform) isDarwin;
  platform = if isDarwin then "darwin-arm64" else "linux-x64";
  library = if isDarwin then "libv8.dylib" else "libv8.so";
in
clangStdenv.mkDerivation {
  pname = "paseo-gpui-v8";
  inherit (nodejs-slim_26) version src patches;

  strictDeps = true;

  nativeBuildInputs = [
    ninja
    pkg-config
    python3
  ]
  ++ lib.optionals isDarwin [
    apple-sdk_15
    darwin.sigtool
    (darwinMinVersionHook "15.0")
    unixtools.sysctl
  ];
  buildInputs = [ icu ];

  dontConfigure = true;

  postPatch = lib.optionalString isDarwin ''
    substituteInPlace tools/gyp/pylib/gyp/generator/ninja.py \
      --replace-fail 'filter-libtool libtool' 'filter-libtool ${lib.getExe' cctools "libtool"}'
  '';

  buildPhase = ''
    runHook preBuild

    tar --extract --file ${v8Package} package/scripts/build-v8.sh
    substituteInPlace package/scripts/build-v8.sh \
      --replace-fail '--with-intl=full-icu' '--with-intl=system-icu' \
      --replace-fail 'icui18n icuucx icudata' "" \
      --replace-fail '-framework CoreFoundation' '$(pkg-config --libs icu-i18n icu-uc) -framework CoreFoundation' \
      --replace-fail '-latomic -lpthread -ldl -lm' '$(pkg-config --libs icu-i18n icu-uc) -latomic -lpthread -ldl -lm'
    bash package/scripts/build-v8.sh "$PWD" "$NIX_BUILD_CORES"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install --mode=755 -D package/lib/${platform}/${library} "$out/lib/${library}"
    cp --recursive package/include "$out/include"

    runHook postInstall
  '';

  meta = {
    description = "Shared V8 engine for Paseo's GPUI client";
    homepage = "https://v8.dev/";
    license = lib.licenses.bsd3;
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
}
