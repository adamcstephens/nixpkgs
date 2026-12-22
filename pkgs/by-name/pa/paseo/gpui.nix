{
  meta,
  nodejs,
  rootNpmDeps,
  src,
  version,

  alsa-lib,
  apple-sdk_15,
  autoPatchelfHook,
  boost,
  buildPackages,
  callPackage,
  clang,
  cmake,
  copyDesktopItems,
  curl,
  darwinMinVersionHook,
  double-conversion,
  fast-float,
  fetchNpmDeps,
  fetchurl,
  fmt,
  folly,
  fontconfig,
  freetype,
  glog,
  lib,
  libghostty-vt,
  libglvnd,
  libx11,
  libxcb,
  libxkbcommon,
  makeDesktopItem,
  makeWrapper,
  ninja,
  nlohmann_json,
  openssl,
  pkg-config,
  python3,
  rcodesign,
  rustPlatform,
  sqlite,
  stdenv,
  tree-sitter,
  vulkan-loader,
  wayland,
}:

let
  inherit (stdenv.hostPlatform) isDarwin isLinux;
  platform = if isDarwin then "darwin-arm64" else "linux-x64";
  project = "packages/app/gpui";
  artifacts = ".artifacts/gpui";
  binary = "react-native-gpui-paseo-gpui";
  appId = "sh.paseo.gpui";
  markdown = "packages/react-native-enriched-markdown";
  highlight = "${markdown}/cpp/highlight";
  pins = lib.importJSON ./gpui-deps.json;
  grammarPackages = with tree-sitter.builtGrammars; {
    inherit
      tree-sitter-bash
      tree-sitter-c
      tree-sitter-c-sharp
      tree-sitter-cpp
      tree-sitter-css
      tree-sitter-go
      tree-sitter-html
      tree-sitter-java
      tree-sitter-javascript
      tree-sitter-json
      tree-sitter-php
      tree-sitter-python
      tree-sitter-ruby
      tree-sitter-rust
      tree-sitter-swift
      tree-sitter-typescript
      ;
    "@tree-sitter-grammars/tree-sitter-markdown" = tree-sitter-markdown;
    "@tree-sitter-grammars/tree-sitter-yaml" = tree-sitter-yaml;
  };

  v8 = callPackage ./v8.nix { v8Package = fetchurl pins.v8; };
  hermes = callPackage ./hermes.nix {
    hermesPackage = fetchurl pins.hermes;
    sourcePin = pins.hermesSource;
  };
  hermesLib = "${hermes}/bin/${platform}/release";
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "paseo-gpui";
  inherit version src;

  __structuredAttrs = true;

  npmDeps = fetchNpmDeps {
    name = "paseo-gpui-npm-deps";
    src = "${src}/${project}";
    fetcherVersion = 2;
    hash = "sha256-6oZacnn88Z5lMbRtlXmcMOb5fqCdOS0FPnsdMk7vTfM=";
  };

  cargoRoot = "${project}/desktop";
  buildAndTestSubdir = finalAttrs.cargoRoot;
  cargoHash = "sha256-JnRKuKwHbRkrS/9vFVua82c96wIuaC+6yYUO82I01IM=";
  buildFeatures = lib.optionals isDarwin [ "runtime-shaders" ];

  nativeBuildInputs = [
    clang
    (lib.getBin cmake)
    (lib.getBin ninja)
    nodejs
    (buildPackages.npmHooks.override { inherit nodejs; }).npmConfigHook
    pkg-config
    python3
    rustPlatform.bindgenHook
  ]
  ++ lib.optionals isDarwin [
    makeWrapper
    rcodesign
  ]
  ++ lib.optionals isLinux [
    autoPatchelfHook
    copyDesktopItems
  ];

  buildInputs = [
    boost
    curl
    double-conversion
    fast-float
    fmt
    folly
    freetype
    glog
    libghostty-vt.dev
    nlohmann_json
    openssl
    sqlite
    v8
  ]
  ++ lib.optionals isDarwin [
    apple-sdk_15
    (darwinMinVersionHook "15.0")
  ]
  ++ lib.optionals isLinux [
    alsa-lib
    fontconfig
    libx11
    libxcb
    libxkbcommon
    vulkan-loader
    wayland
  ];

  dontUseCmakeConfigure = true;
  dontUseNinjaBuild = true;
  dontUseNinjaInstall = true;
  npmRebuildFlags = [ "--ignore-scripts" ];

  env = {
    CI = "1";
    CMAKE_GENERATOR = "Ninja";
    NODE_OPTIONS = "--max-old-space-size=6144";
    PASEO_RENDERER = "gpui";
    RN_GPUI_JS_ENGINE = "v8";
    RN_GPUI_BUILD_FROM_SOURCE = "1";
    RN_GPUI_PREBUILT_OFFLINE = "1";
    RN_GPUI_DEV_MODE = "0";
    RN_GPUI_PACKAGING = "1";
  };

  postPatch = ''
    # Cargo vendors workspace crates into separate versioned directories.
    gpuiCrate=$(basename "$cargoDepsCopy"/source-git-*/gpui-[0-9]*)
    substituteInPlace "$cargoDepsCopy"/source-git-*/gpui_${
      if isDarwin then "apple" else "wgpu"
    }-*/src/fast/mod.rs \
      --replace-fail '/gpui/src/' "/$gpuiCrate/src/"
  ''
  + lib.optionalString isDarwin ''
    substituteInPlace "$cargoDepsCopy"/source-git-*/gpui_apple-*/build.rs \
      --replace-fail 'join("../gpui")' "join(\"../$gpuiCrate\")"
  ''
  + ''
    printf '%s\n' 'process.stdout.write("${libghostty-vt.dev}")' \
      > packages/paseo-ghostty-terminal/scripts/prepare-libghostty-vt.mjs

    substituteInPlace ${markdown}/vendor-grammars.mjs \
      --replace-fail "path.join(here, 'gen-registry.mjs')" "path.join(here, 'cpp/highlight/gen-registry.mjs')"

    npmDeps=${rootNpmDeps}
  '';

  preBuild = ''
    (
      mkdir "$TMPDIR/gpui-npm"
      TMPDIR="$TMPDIR/gpui-npm" npmRoot=${project} npmDeps=${finalAttrs.npmDeps} npmConfigHook
    )
    gpuiModules=${project}/node_modules/@react-native-gpui
    python3 ${./gpui-deps.py} check ${src} ${./gpui-deps.json} "$gpuiModules/hermes/package.json"
    npm run postinstall
    npm run build:app-deps

    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: grammar: ''
        mkdir --parents node_modules/${dirOf name}
        cp --recursive --no-target-directory ${grammar.src} node_modules/${name}
        chmod --recursive u+w node_modules/${name}
      '') grammarPackages
    )}
    node ${markdown}/vendor-grammars.mjs \
      --runtime-src ${tree-sitter.src}/lib \
      --manifest ${highlight}/grammar-versions.json \
      --vendor-dir ${highlight}/vendor

    mkdir --parents "$gpuiModules/v8/lib"
    ln --symbolic ${v8}/lib "$gpuiModules/v8/lib/${platform}"
    ln --symbolic ${v8}/include "$gpuiModules/v8/include"
    # Worklets links against Hermes even when the app runs on V8.
    ln --symbolic ${hermes}/bin "$gpuiModules/hermes/bin"

    # React Native must use the configuration of the linked Folly library.
    substituteInPlace ${project}/node_modules/react-native/ReactCommon/cmake-utils/react-native-flags.cmake \
      --replace-fail '-DFOLLY_NO_CONFIG=1' ""

    gpuiSys=$gpuiModules/core/ReactGpui/rn-gpui-sys
    # Cargo deduplicates the archive list, but the module and core archives refer to each other.
    substituteInPlace "$gpuiSys/build.rs" \
      --replace-fail 'cargo:rustc-link-lib=static:-bundle=rn_gpui_core' 'cargo:rustc-link-lib=static:-bundle,+whole-archive=rn_gpui_core'

    cpp=$gpuiSys/cpp
    substituteInPlace "$cpp/CMakeLists.txt" \
      --replace-fail 'include(''${CMAKE_CURRENT_SOURCE_DIR}/cmake/DownloadNativeDeps.cmake)' "" \
      --replace-fail 'add_subdirectory("''${RN_GPUI_CURL_SOURCE_DIR}" "''${RN_GPUI_NATIVE_DEPS_BUILD}/curl")' 'find_package(CURL REQUIRED)' \
      --replace-fail 'include(''${CMAKE_CURRENT_SOURCE_DIR}/cmake/modules/PrebuiltInstall.cmake)' ""
    cat > "$cpp/cmake/modules/ThirdParty.cmake" <<'EOF'
    find_package(Boost CONFIG REQUIRED COMPONENTS headers)
    find_package(double-conversion CONFIG REQUIRED)
    find_package(FastFloat CONFIG REQUIRED)
    find_package(fmt CONFIG REQUIRED)
    find_package(folly CONFIG REQUIRED)
    find_package(glog CONFIG REQUIRED)
    find_package(nlohmann_json CONFIG REQUIRED)
    find_package(OpenSSL REQUIRED)

    add_library(boost ALIAS Boost::headers)
    add_library(double-conversion ALIAS double-conversion::double-conversion)
    add_library(double_conversion ALIAS double-conversion::double-conversion)
    add_library(fast_float ALIAS FastFloat::fast_float)
    add_library(fmt ALIAS fmt::fmt)
    add_library(folly_runtime ALIAS Folly::folly)
    add_library(glog ALIAS glog::glog)
    add_library(glog_init INTERFACE)
    add_library(fbjni INTERFACE)
    EOF

    npm run gpui:bundle -- --dev false

    export RN_GPUI_AUTOLINK_MANIFEST="$PWD/${finalAttrs.cargoRoot}/autolink/autolink.json"
    export RN_GPUI_AUTOLINK_CMAKE="$PWD/${finalAttrs.cargoRoot}/autolink/autolink.cmake"
    export RN_GPUI_BUNDLE="$PWD/${artifacts}/paseo.bundle"
    export RN_GPUI_ASSETS_DIR="$PWD/${artifacts}/assets/assets"
  '';

  doCheck = false;

  desktopItems = lib.optionals isLinux [
    (makeDesktopItem {
      name = appId;
      desktopName = "Paseo GPUI";
      exec = "paseo-gpui";
      icon = appId;
      startupWMClass = appId;
      categories = [ "Development" ];
    })
  ];

  postInstall =
    lib.optionalString isDarwin ''
      contents="$out/Applications/Paseo GPUI.app/Contents"
      resources="$contents/Resources"
      mkdir --parents "$contents/MacOS"
      mv "$out/bin/${binary}" "$contents/MacOS/${binary}"
      makeWrapper "$contents/MacOS/${binary}" "$out/bin/paseo-gpui"

      mkdir --parents "$contents/Frameworks"
      install --mode=755 --target-directory="$contents/Frameworks" \
        target/rn-gpui-cmake/*/RelWithDebInfo/build/ReactCommon/jsi/libjsi.dylib \
        ${v8}/lib/libv8.dylib \
        ${hermesLib}/libhermesvm.dylib
      install -D packages/desktop/assets/icon.icns "$resources/icon.icns"

      python3 - '${finalAttrs.cargoRoot}/desktop.json' "$contents/Info.plist" <<'PY'
      import json
      import plistlib
      import sys
      from pathlib import Path

      config = json.loads(Path(sys.argv[1]).read_text())
      macos = config["bundle"]["macos"]
      info = {
          "CFBundleExecutable": "${binary}",
          "CFBundleIconFile": "icon.icns",
          "CFBundleIdentifier": config["identifier"],
          "CFBundleName": "Paseo GPUI",
          "CFBundlePackageType": "APPL",
          "CFBundleShortVersionString": "${version}",
          "CFBundleVersion": "${version}",
          "LSMinimumSystemVersion": macos["minimumSystemVersion"],
          **macos["infoPlist"],
      }
      Path(sys.argv[2]).write_bytes(plistlib.dumps(info))
      PY
    ''
    + lib.optionalString isLinux ''
      resources="$out/lib/${binary}"
      install -D target/rn-gpui-cmake/*/RelWithDebInfo/build/ReactCommon/jsi/libjsi.so "$out/lib/libjsi.so"
      install --mode=644 -D packages/desktop/assets/icon.png "$out/share/icons/hicolor/512x512/apps/${appId}.png"
      ln --symbolic ${binary} "$out/bin/paseo-gpui"
    ''
    + ''
      install --mode=644 -D ${artifacts}/paseo.bundle "$resources/index.bundle"
      cp --recursive ${artifacts}/assets/assets "$resources/assets"
      install --mode=644 --target-directory="$resources" packages/desktop/assets/icon.png
    '';

  preFixup = lib.optionalString isLinux ''
    addAutoPatchelfSearchPath ${hermesLib}
  '';

  postFixup = lib.optionalString isDarwin ''
    rcodesign sign --entitlements-xml-file ${finalAttrs.cargoRoot}/entitlements.mac.adhoc.plist \
      "$out/Applications/Paseo GPUI.app"
  '';

  appendRunpaths = lib.optionals isLinux [
    (lib.makeLibraryPath [
      libglvnd
      libx11
      libxcb
      libxkbcommon
      vulkan-loader
      wayland
    ])
  ];

  meta = meta // {
    description = "Experimental native GPUI client for Paseo";
    mainProgram = "paseo-gpui";
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
})
