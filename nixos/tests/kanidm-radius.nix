{ kanidmPackage, pkgs, ... }:
let
  certs = import ./common/acme/server/snakeoil-certs.nix;
  serverDomain = certs.domain;

  # copy certs to store to work around mount namespacing
  certsPath = pkgs.runCommand "snakeoil-certs" { } ''
    mkdir $out
    cp ${certs."${serverDomain}".cert} $out/snakeoil.crt
    cp ${certs."${serverDomain}".key} $out/snakeoil.key
  '';

  eapCerts = pkgs.runCommand "kanidm-radius-eap-certs" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    openssl req -x509 -newkey rsa:2048 -nodes -days 36500 -subj "/CN=EAP client CA" \
      -keyout ca.key -out $out/ca.crt
    for user in alloweduser denieduser; do
      openssl req -newkey rsa:2048 -nodes -subj "/CN=$user" -keyout $out/$user.key -out $user.csr
      openssl x509 -req -in $user.csr -CA $out/ca.crt -CAkey ca.key -CAcreateserial -days 36500 \
        -out $out/$user.crt
    done
  '';

  eapTlsConfig =
    user:
    pkgs.writeText "eap-tls-${user}.conf" ''
      network={
        key_mgmt=IEEE8021X
        eap=TLS
        ca_cert="${certs.ca.cert}"
        identity="${user}"
        client_cert="${eapCerts}/${user}.crt"
        private_key="${eapCerts}/${user}.key"
      }
    '';

  clientSecret = "client-secret";
  vlan = 20;
in
{
  name = "kanidm-radius-${kanidmPackage.version}";
  meta.maintainers = with pkgs.lib.maintainers; [
    adamcstephens
    Flakebi
    oddlama
  ];

  _module.args.kanidmPackage = pkgs.lib.mkDefault pkgs.kanidm_1_12;

  nodes.server =
    { lib, pkgs, ... }:
    {
      services.kanidm = {
        package = kanidmPackage;
        server = {
          enable = true;
          settings = {
            origin = "https://${serverDomain}";
            domain = serverDomain;
            bindaddress = "[::]:443";
            tls_chain = "${certsPath}/snakeoil.crt";
            tls_key = "${certsPath}/snakeoil.key";
          };
        };
        client = {
          enable = true;
          settings.uri = "https://${serverDomain}";
        };
        radius = {
          enable = true;
          settings = {
            radius_required_groups = [ "radius_access_allowed@${serverDomain}" ];
            radius_groups = [
              {
                spn = "radius_access_allowed@${serverDomain}";
                inherit vlan;
              }
            ];
          };
          authTokenFile = "/run/kanidm-radius-token";
          tlsCertificate = "${certsPath}/snakeoil.crt";
          tlsKey = "${certsPath}/snakeoil.key";
          tlsClientCa = "${eapCerts}/ca.crt";
          clients.localhost = {
            ipaddr = "127.0.0.1";
            secretFile = pkgs.writeText "client-secret" clientSecret;
          };
        };
      };

      # The API token only exists once the test script has created the service account.
      systemd.services.freeradius.wantedBy = lib.mkForce [ ];

      security.pki.certificateFiles = [ certs.ca.cert ];

      networking.hosts."::1" = [ serverDomain ];

      users.users.kanidm.shell = pkgs.bashInteractive;

      environment.systemPackages = [
        kanidmPackage
        pkgs.eapol_test
        pkgs.freeradius
        pkgs.ripgrep
      ];
    };

  testScript =
    { nodes, ... }:
    let
      filteredConfig = pkgs.lib.converge (pkgs.lib.filterAttrsRecursive (
        _: v: v != null
      )) nodes.server.services.kanidm.server.settings;
      serverConfigFile = (pkgs.formats.toml { }).generate "server.toml" filteredConfig;
    in
    ''
      server.wait_for_unit("kanidm.service")
      server.wait_until_succeeds("curl --location --silent --fail https://${serverDomain} | grep Kanidm")

      with subtest("Provision RADIUS accounts"):
          idm_admin_password = server.succeed("su --login kanidm --command 'kanidmd recover-account --config-path ${serverConfigFile} idm_admin 2>&1 | rg --only-matching \'[A-Za-z0-9]{48}\' '").strip().removeprefix("'").removesuffix("'")
          server.succeed(f"KANIDM_PASSWORD={idm_admin_password} kanidm login --name idm_admin")

          server.succeed("kanidm service-account create radius_service_account 'RADIUS Service Account' idm_admin")
          server.succeed("kanidm group add-members idm_radius_servers radius_service_account")
          server.succeed("kanidm service-account api-token generate radius_service_account radius | tail --lines=1 > /run/kanidm-radius-token")

          server.succeed("kanidm group create radius_access_allowed")
          for user in ["alloweduser", "denieduser"]:
              server.succeed(f"kanidm person create {user} {user}")
              server.succeed(f"kanidm person radius generate-secret {user}")
          server.succeed("kanidm group add-members radius_access_allowed alloweduser")

          def radius_secret(user):
              return server.succeed(f"kanidm person radius show-secret {user}").strip().split(": ")[-1]

      with subtest("Start FreeRADIUS"):
          server.succeed("systemctl start freeradius.service")
          server.wait_for_unit("freeradius.service")

      with subtest("Member of a required group is accepted"):
          output = server.succeed(f"radtest alloweduser {radius_secret('alloweduser')} 127.0.0.1 0 ${clientSecret}")
          assert "Access-Accept" in output, output
          assert 'Tunnel-Private-Group-Id:0 = "${toString vlan}"' in output, output

      with subtest("Wrong secret is rejected"):
          output = server.fail("radtest alloweduser wrong 127.0.0.1 0 ${clientSecret}")
          assert "Access-Reject" in output, output

      with subtest("Non-member of a required group is rejected"):
          output = server.fail(f"radtest denieduser {radius_secret('denieduser')} 127.0.0.1 0 ${clientSecret}")
          assert "Access-Reject" in output, output

      def peap_login(user, password):
          config = f"""
            network={{
              key_mgmt=IEEE8021X
              eap=PEAP
              phase2="auth=MSCHAPV2"
              ca_cert="${certs.ca.cert}"
              identity="{user}"
              password="{password}"
            }}
          """
          server.succeed(f"cat > peap.conf <<'EOF'{config}\nEOF")
          return "eapol_test -c peap.conf -s ${clientSecret}"

      with subtest("Password login using PEAP"):
          server.succeed(peap_login("alloweduser", radius_secret("alloweduser")))
          server.fail(peap_login("alloweduser", "wrong"))
          server.fail(peap_login("denieduser", radius_secret("denieduser")))

      with subtest("Certificate login using EAP-TLS"):
          server.succeed("eapol_test -c ${eapTlsConfig "alloweduser"} -s ${clientSecret}")
          server.fail("eapol_test -c ${eapTlsConfig "denieduser"} -s ${clientSecret}")
    '';
}
