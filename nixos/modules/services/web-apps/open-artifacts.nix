{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.open-artifacts;
  home = "/var/lib/open-artifacts";
  daemon = "${lib.getExe cfg.package} daemon run --port ${toString cfg.port}";
in
{
  options.services.open-artifacts = {
    enable = lib.mkEnableOption "the Open Artifacts daemon";

    package = lib.mkPackageOption pkgs "open-artifacts" { };

    port = lib.mkOption {
      type = lib.types.port;
      default = 4800;
      description = ''
        Preferred port for the daemon on `127.0.0.1`.
        If the port is in use, the daemon tries the next 20 ports in order.
        All local users can access the web interface.
      '';
    };

    credentials = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = {
        OA_SIGNING_KEYS = "/run/secrets/open-artifacts-signing-keys";
      };
      description = ''
        Absolute paths to credential files, keyed by environment variable name.
        The daemon receives each file's contents in the corresponding
        environment variable. Use paths outside the Nix store for secrets.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        Extra environment variables for the daemon. By default, idle shutdown
        and automatic runtime updates are disabled. The module manages `HOME`
        and `OPEN_ARTIFACTS_HOME` and ignores overrides for these variables.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.open-artifacts = {
      description = "Open Artifacts daemon";
      wantedBy = [ "multi-user.target" ];
      confinement.enable = true;

      environment = {
        OPEN_ARTIFACTS_IDLE_MS = "0";
        OPEN_ARTIFACTS_RUNTIME_UPDATE = "off";
      }
      // cfg.environment
      // {
        HOME = home;
        OPEN_ARTIFACTS_HOME = "${home}/.agents/open-artifacts";
      };

      serviceConfig = {
        ExecStart =
          if cfg.credentials == { } then
            daemon
          else
            pkgs.writeShellScript "open-artifacts-start" ''
              set -e
              ${lib.concatStrings (
                lib.mapAttrsToList (name: _: ''
                  set -- "$(<"$CREDENTIALS_DIRECTORY"/${lib.escapeShellArg name})"
                  export ${lib.escapeShellArg name}="$1"
                '') cfg.credentials
              )}
              exec ${daemon}
            '';
        LoadCredential = lib.mapAttrsToList (name: path: "${name}:${toString path}") cfg.credentials;
        Restart = "on-failure";
        DynamicUser = true;
        StateDirectory = "open-artifacts";
        StateDirectoryMode = "0700";
        WorkingDirectory = home;
        UMask = "0077";

        CapabilityBoundingSet = "";
        LockPersonality = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
      };
    };
  };

  meta.maintainers = with lib.maintainers; [ adamcstephens ];
}
