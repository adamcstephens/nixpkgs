{
  meta,
  nodejs,
  rootNpmDeps,
  src,
  version,

  autoPatchelfHook,
  boost,
  buildPackages,
  callPackage,
  clang,
  cmake,
  copyDesktopItems,
  curl,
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
  libglvnd,
  libx11,
  libxcb,
  libxkbcommon,
  makeDesktopItem,
  ninja,
  nlohmann_json,
  openssl,
  pkg-config,
  python3,
  rustPlatform,
  sqlite,
  tree-sitter,
  unzip,
  vulkan-loader,
  wayland,
}:

let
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
  hermes = fetchurl pins.hermes;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "paseo-gpui";
  inherit version src;

  __structuredAttrs = true;

  npmDeps = fetchNpmDeps {
    name = "paseo-gpui-npm-deps";
    src = "${src}/${project}";
    fetcherVersion = 2;
    hash = "sha256-4oaCHYxl8jOat2qMpymGZdrWMsC5Olye+nshMx8gY9E=";
  };

  cargoRoot = "${project}/desktop";
  buildAndTestSubdir = finalAttrs.cargoRoot;
  cargoHash = "sha256-ASxaLA/cSdtSMBuNbaeN32ixwi8gKTPGb0PW/RlRekI=";

  nativeBuildInputs = [
    autoPatchelfHook
    clang
    (lib.getBin cmake)
    copyDesktopItems
    (lib.getBin ninja)
    nodejs
    (buildPackages.npmHooks.override { inherit nodejs; }).npmConfigHook
    pkg-config
    python3
    unzip
  ];

  buildInputs = [
    boost
    curl
    double-conversion
    fast-float
    fmt
    folly
    fontconfig
    freetype
    glog
    libx11
    libxcb
    libxkbcommon
    nlohmann_json
    openssl
    sqlite
    v8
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
    substituteInPlace "$cargoDepsCopy"/source-git-*/gpui_wgpu-*/src/fast/mod.rs \
      --replace-fail '../../../gpui/src/fast/buffer_shrink.rs' "../../../$gpuiCrate/src/fast/buffer_shrink.rs"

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
    grammars=$(node --eval 'console.log(Object.keys(require("./${highlight}/grammar-versions.json").grammars).join(","))')
    node ${markdown}/vendor-grammars.mjs \
      --runtime-src ${tree-sitter.src}/lib \
      --manifest ${highlight}/grammar-versions.json \
      --vendor-dir ${highlight}/vendor \
      --only "$grammars"
    node ${highlight}/gen-registry.mjs \
      --vendor-dir ${highlight}/vendor \
      --languages "$grammars" \
      --out ${highlight}/vendor/generated
    substituteInPlace ${markdown}/desktop/CMakeLists.txt \
      --replace-fail 'json html css markdown yaml go java javascript python c rust bash typescript tsx' "''${grammars//,/ }"

    mkdir --parents "$gpuiModules/v8/lib"
    ln --symbolic ${v8}/lib "$gpuiModules/v8/lib/linux-x64"
    ln --symbolic ${v8}/include "$gpuiModules/v8/include"
    # Worklets links against Hermes even when the app runs on V8.
    node "$gpuiModules/hermes/scripts/fetch-binaries.mjs" --from ${hermes}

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

  desktopItems = [
    (makeDesktopItem {
      name = appId;
      desktopName = "Paseo GPUI";
      exec = "paseo-gpui";
      icon = appId;
      startupWMClass = appId;
      categories = [ "Development" ];
    })
  ];

  postInstall = ''
    resources="$out/lib/${binary}"
    install --mode=644 -D ${artifacts}/paseo.bundle "$resources/index.bundle"
    cp --recursive ${artifacts}/assets/assets "$resources/assets"
    install --mode=644 --target-directory="$out/lib" \
      "$gpuiModules/hermes/bin/linux-x64/release/libhermesvm.so" \
      target/rn-gpui-cmake/*/RelWithDebInfo/build/ReactCommon/jsi/libjsi.so
    install --mode=644 --target-directory="$resources" packages/desktop/assets/icon.png
    install --mode=644 -D packages/desktop/assets/icon.png "$out/share/icons/hicolor/512x512/apps/${appId}.png"
    ln --symbolic ${binary} "$out/bin/paseo-gpui"
  '';

  appendRunpaths = [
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
    platforms = [ "x86_64-linux" ];
  };
})
