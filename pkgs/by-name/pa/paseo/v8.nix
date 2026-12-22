{
  v8Package,

  clangStdenv,
  icu,
  lib,
  ninja,
  nodejs-slim_26,
  pkg-config,
  python3,
}:

clangStdenv.mkDerivation {
  pname = "paseo-gpui-v8";
  inherit (nodejs-slim_26) version src;

  strictDeps = true;

  nativeBuildInputs = [
    ninja
    pkg-config
    python3
  ];
  buildInputs = [ icu ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild

    tar --extract --file ${v8Package} package/scripts/build-v8.sh
    substituteInPlace package/scripts/build-v8.sh \
      --replace-fail '--with-intl=full-icu' '--with-intl=system-icu' \
      --replace-fail 'icui18n icuucx icudata' "" \
      --replace-fail '-latomic -lpthread -ldl -lm' '$(pkg-config --libs icu-i18n icu-uc) -latomic -lpthread -ldl -lm'
    bash package/scripts/build-v8.sh "$PWD" "$NIX_BUILD_CORES"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install --mode=755 -D package/lib/linux-x64/libv8.so "$out/lib/libv8.so"
    cp --recursive package/include "$out/include"

    runHook postInstall
  '';

  meta = {
    description = "Shared V8 engine for Paseo's GPUI client";
    homepage = "https://v8.dev/";
    license = lib.licenses.bsd3;
    platforms = [ "x86_64-linux" ];
  };
}
