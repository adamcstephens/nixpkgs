# Kanidm RADIUS {#module-services-kanidm-radius}

[](#opt-services.kanidm.radius.enable) runs a FreeRADIUS server that
authenticates against [Kanidm](https://kanidm.com), for example for
WPA-Enterprise Wi-Fi. It replaces the container described in the
[upstream documentation](https://kanidm.github.io/kanidm/stable/integrations/radius.html).

## Preparing Kanidm {#module-services-kanidm-radius-preparing}

Follow the upstream documentation to create a service account in
`idm_radius_servers`, a group for the users that are allowed to log in, and a
RADIUS secret for each user. Store the API token of the service account in a
file outside of the Nix store.

## Configuration {#module-services-kanidm-radius-configuration}

```nix
{ config, pkgs, ... }:
let
  certDir = config.security.acme.certs."idm.example.com".directory;
in
{
  services.kanidm = {
    package = pkgs.kanidm_1_12;

    radius = {
      enable = true;
      openFirewall = true;

      authTokenFile = "/run/secrets/kanidm-radius-token";
      tlsCertificate = "${certDir}/fullchain.pem";
      tlsKey = "${certDir}/key.pem";

      settings = {
        uri = "https://idm.example.com";
        radius_required_groups = [ "radius_access_allowed@idm.example.com" ];
        radius_groups = [
          {
            spn = "radius_access_allowed@idm.example.com";
            vlan = 20;
          }
        ];
      };

      clients.access-point = {
        ipaddr = "10.0.10.5";
        secretFile = "/run/secrets/radius-access-point";
      };
    };
  };
}
```

`uri` can be omitted if the Kanidm server is enabled on the same host. The part
of a group name after the `@` is the Kanidm domain. `radius_groups` is only
needed to assign VLANs.

`tlsCertificate` and `tlsKey` are presented to devices when they log in, and do
not have to be the certificate of the Kanidm server.

Each access point or other device that sends RADIUS requests needs an entry in
[](#opt-services.kanidm.radius.clients), and has to be configured with the same
secret.

## Certificate renewal {#module-services-kanidm-radius-certificate-renewal}

The certificate is only read when the service starts, so FreeRADIUS has to be
restarted after a renewal:

```nix
{
  security.acme.certs."idm.example.com".postRun = ''
    systemctl --no-block try-restart freeradius.service
  '';
}
```

## Certificate login {#module-services-kanidm-radius-certificate-login}

Users can log in with a client certificate using EAP-TLS once the CA that signs
the client certificates is set:

```nix
{ services.kanidm.radius.tlsClientCa = "/var/lib/radius-client-ca.pem"; }
```

The common name of a client certificate must be the name of a Kanidm account.
The account still needs a RADIUS secret and must be a member of a required group.
