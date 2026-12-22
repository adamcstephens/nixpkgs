{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    concatStrings
    escapeShellArgs
    literalExpression
    mapAttrsToList
    mkBefore
    mkDefault
    mkEnableOption
    mkIf
    mkOption
    optional
    optionalString
    types
    ;

  cfg = config.services.kanidm.radius;
  freeradius = config.services.freeradius.package;
  settingsFormat = pkgs.formats.toml { };
  settingsFile = settingsFormat.generate "radius.toml" cfg.settings;

  runtimeDir = "/run/radiusd";

  raddb = pkgs.runCommand "kanidm-raddb" { } ''
    cp --recursive ${freeradius}/etc/raddb $out
    chmod --recursive u+w $out
    cp --recursive ${cfg.package}/etc/raddb/. $out

    ln --symbolic ../mods-available/kanidm_rust $out/mods-enabled/kanidm
    ln --symbolic ../sites-available/check-eap-tls $out/sites-enabled/check-eap-tls
    rm $out/mods-enabled/{passwd,totp}

    rm --recursive $out/certs $out/clients.conf
    ln --symbolic ${runtimeDir}/certs $out/certs
    ln --symbolic ${runtimeDir}/clients.conf $out/clients.conf

    substituteInPlace $out/radiusd.conf \
      --replace-fail "libdir = ${freeradius}/lib" "libdir = ${freeradius}/lib:${cfg.package}/lib"
    substituteInPlace $out/mods-available/kanidm_rust \
      --replace-fail /data/radius.toml ${runtimeDir}/radius.toml
    substituteInPlace $out/mods-available/eap \
      --replace-fail /dev/shm/tlscache ${runtimeDir}/tlscache
    ${optionalString (cfg.tlsClientCa != null) ''
      substituteInPlace $out/mods-available/eap \
        --replace-fail '# ca_file = ''${cadir}/ca.pem' 'ca_file = ''${cadir}/ca.pem'
    ''}
  '';
in
{
  options.services.kanidm.radius = {
    enable = mkEnableOption "a FreeRADIUS server authenticating against Kanidm";

    package = mkOption {
      description = "The Kanidm FreeRADIUS module package to use.";
      default = config.services.kanidm.package.radius;
      defaultText = literalExpression "config.services.kanidm.package.radius";
      example = literalExpression "pkgs.kanidm_1_12.radius";
      type = types.package;
    };

    settings = mkOption {
      type = types.submodule {
        freeformType = settingsFormat.type;

        options.uri = mkOption {
          description = ''
            Address of the Kanidm server. Defaults to
            {option}`services.kanidm.server.settings.origin` if the server is
            enabled on this host.
          '';
          example = "https://idm.example.com";
          type = types.str;
        };
      };
      description = ''
        Configure the Kanidm FreeRADIUS module. See
        [the documentation](https://kanidm.github.io/kanidm/stable/integrations/radius.html)
        and [example configuration](https://github.com/kanidm/kanidm/blob/master/examples/radius.toml)
        for possible values.

        `auth_token`, `radius_clients` and the `radius_cert_path`, `radius_key_path`,
        `radius_ca_path` and `radius_ca_dir` settings are not read from here,
        use the dedicated options instead.
      '';
      example = {
        uri = "https://idm.example.com";
        radius_required_groups = [ "radius_access_allowed@idm.example.com" ];
        radius_default_vlan = 1;
        radius_groups = [
          {
            spn = "network_admins@idm.example.com";
            vlan = 20;
          }
        ];
      };
    };

    authTokenFile = mkOption {
      description = ''
        File containing the API token of a Kanidm service account that is a
        member of `idm_radius_servers`.
      '';
      example = "/run/secrets/kanidm-radius-token";
      type = types.path;
    };

    tlsCertificate = mkOption {
      description = "Certificate chain presented to EAP clients.";
      type = types.path;
    };

    tlsKey = mkOption {
      description = "Private key of the certificate presented to EAP clients.";
      type = types.path;
    };

    tlsClientCa = mkOption {
      description = ''
        CA certificates trusted to sign client certificates, which enables
        certificate login using EAP-TLS. The common name of a client certificate
        must be the name of a Kanidm account. As for password logins, the account
        needs a RADIUS secret and must be a member of a required group.
      '';
      default = null;
      type = types.nullOr types.path;
    };

    clients = mkOption {
      description = "RADIUS clients (NAS) that are allowed to query this server.";
      default = { };
      example = {
        access-point = {
          ipaddr = "10.0.10.0/24";
          secretFile = "/run/secrets/radius-access-point";
        };
      };
      type = types.attrsOf (
        types.submodule {
          options = {
            ipaddr = mkOption {
              description = "Address or network of the client.";
              example = "10.0.10.0/24";
              type = types.str;
            };

            secretFile = mkOption {
              description = "File containing the secret shared with the client.";
              type = types.path;
            };
          };
        }
      );
    };

    openFirewall = mkOption {
      description = "Whether to open the RADIUS authentication and accounting ports in the firewall.";
      default = false;
      type = types.bool;
    };
  };

  config = mkIf cfg.enable {
    services.kanidm.radius.settings.uri = mkIf config.services.kanidm.server.enable (
      mkDefault config.services.kanidm.server.settings.origin
    );

    services.freeradius = {
      enable = true;
      configDir = raddb;
    };

    systemd.services.freeradius = {
      preStart = mkBefore ''
        umask 077
        mkdir --parents ${runtimeDir}/certs ${runtimeDir}/tlscache

        {
          cat "$CREDENTIALS_DIRECTORY/tls_certificate"
          echo
          cat "$CREDENTIALS_DIRECTORY/tls_key"
        } > ${runtimeDir}/certs/server.pem
        ${optionalString (cfg.tlsClientCa != null) ''
          cat "$CREDENTIALS_DIRECTORY/tls_client_ca" > ${runtimeDir}/certs/ca.pem
        ''}

        {
          printf 'auth_token = "%s"\n' "$(< "$CREDENTIALS_DIRECTORY/auth_token")"
          cat ${settingsFile}
        } > ${runtimeDir}/radius.toml

        : > ${runtimeDir}/clients.conf
        ${concatStrings (
          mapAttrsToList (name: client: ''
            printf 'client %s {\n  ipaddr = %s\n  secret = %s\n  require_message_authenticator = yes\n  proto = *\n}\n' \
              ${
                escapeShellArgs [
                  name
                  client.ipaddr
                ]
              } "$(< "$CREDENTIALS_DIRECTORY/client-${name}")" >> ${runtimeDir}/clients.conf
          '') cfg.clients
        )}
      '';

      serviceConfig = {
        RuntimeDirectory = "radiusd";
        RuntimeDirectoryMode = "0700";
        LoadCredential = [
          "auth_token:${cfg.authTokenFile}"
          "tls_certificate:${cfg.tlsCertificate}"
          "tls_key:${cfg.tlsKey}"
        ]
        ++ optional (cfg.tlsClientCa != null) "tls_client_ca:${cfg.tlsClientCa}"
        ++ mapAttrsToList (name: client: "client-${name}:${client.secretFile}") cfg.clients;
      };
    };

    networking.firewall.allowedUDPPorts = mkIf cfg.openFirewall [
      1812
      1813
    ];
  };

  meta = {
    doc = ./kanidm-radius.md;
    maintainers = with lib.maintainers; [
      adamcstephens
      Flakebi
      oddlama
      herbetom
    ];
  };
}
