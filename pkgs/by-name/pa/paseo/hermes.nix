{
  hermesPackage,
  sourcePin,

  apple-sdk_15,
  clangStdenv,
  cmake,
  darwinMinVersionHook,
  fetchFromGitHub,
  icu,
  lib,
  ninja,
  python3,
}:

let
  inherit (clangStdenv.hostPlatform) isDarwin;
  platform = if isDarwin then "darwin-arm64" else "linux-x64";
  library = if isDarwin then "libhermesvm.dylib" else "libhermesvm.so";
in
clangStdenv.mkDerivation {
  pname = "paseo-gpui-hermes";
  version = "0-unstable-${builtins.substring 0 7 sourcePin.rev}";

  src = fetchFromGitHub {
    owner = "facebook";
    repo = "hermes";
    inherit (sourcePin) rev hash;
  };

  strictDeps = true;
  nativeBuildInputs = [
    cmake
    ninja
    python3
  ]
  ++ lib.optionals isDarwin [
    apple-sdk_15
    (darwinMinVersionHook "15.0")
  ];
  buildInputs = [ icu ];

  postPatch = ''
    tar --extract --file ${hermesPackage} --wildcards 'package/patches/*.patch'
    for enginePatch in package/patches/*.patch; do
      patch --strip=1 --input="$PWD/$enginePatch"
    done
  ''
  + lib.optionalString (!isDarwin) ''
    substituteInPlace lib/Platform/Unicode/ICULoader.cpp \
      --replace-fail '"libicui18n.so."' '"${lib.getLib icu}/lib/libicui18n.so."'
  '';

  cmakeFlags = [
    "-DHERMES_ENABLE_NAPI=ON"
    "-DHERMES_ENABLE_INTL=ON"
    "-DHERMES_ICU_RUNTIME_LOAD=ON"
    "-DHERMES_ICU_HEADERS_DIR=${lib.getDev icu}/include"
    "-DHERMES_ENABLE_TEST_SUITE=OFF"
  ];
  ninjaFlags = [
    "hermesvm"
    "hermesc"
  ];

  installPhase = ''
    runHook preInstall

    install -D lib/${library} "$out/bin/${platform}/release/${library}"
    install -D bin/hermesc "$out/bin/${platform}/hermesc"

    runHook postInstall
  '';

  meta = {
    description = "Hermes VM used by Paseo GPUI's native worklets";
    homepage = "https://hermesengine.dev/";
    license = lib.licenses.mit;
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
}
