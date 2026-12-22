{
  lib,
  stdenv,
  openssl,
  pkg-config,
  wpa_supplicant,
}:

stdenv.mkDerivation {
  pname = "eapol_test";
  inherit (wpa_supplicant) version src patches;

  strictDeps = true;
  __structuredAttrs = true;
  enableParallelBuilding = true;

  nativeBuildInputs = [ pkg-config ];

  buildInputs = [ openssl ];

  postPatch = ''
    cd wpa_supplicant
  '';

  buildConfig = ''
    CONFIG_BACKEND=file
    CONFIG_CTRL_IFACE=y
    CONFIG_DRIVER_WIRED=y
    CONFIG_EAPOL_TEST=y
    CONFIG_EAP_GTC=y
    CONFIG_EAP_MD5=y
    CONFIG_EAP_MSCHAPV2=y
    CONFIG_EAP_PEAP=y
    CONFIG_EAP_PWD=y
    CONFIG_EAP_TLS=y
    CONFIG_EAP_TTLS=y
    CONFIG_IEEE8021X_EAPOL=y
    CONFIG_L2_PACKET=linux
    CONFIG_TLS=openssl
  '';

  configurePhase = ''
    runHook preConfigure
    echo "$buildConfig" > .config
    runHook postConfigure
  '';

  # CONFIG_EAPOL_TEST turns on -Werror
  env.NIX_CFLAGS_COMPILE = "-Wno-error";

  buildFlags = [ "eapol_test" ];

  installPhase = ''
    runHook preInstall
    install -D --target-directory=$out/bin eapol_test
    runHook postInstall
  '';

  meta = {
    homepage = "https://w1.fi/wpa_supplicant/";
    description = "EAP peer that authenticates directly against a RADIUS server, for testing";
    license = lib.licenses.bsd3;
    maintainers = with lib.maintainers; [ adamcstephens ];
    platforms = lib.platforms.linux;
    mainProgram = "eapol_test";
  };
}
