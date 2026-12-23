{
  name = "open-artifacts";

  nodes.machine =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.curl ];
      systemd.tmpfiles.rules = [ "f /run/open-artifacts-test-secret 0600 root root - test-value" ];
      services.open-artifacts = {
        enable = true;
        port = 18765;
        credentials.OA_TEST_SECRET = "/run/open-artifacts-test-secret";
      };
    };

  testScript = ''
    machine.wait_for_unit("open-artifacts.service")
    machine.wait_for_open_port(18765)
    machine.succeed(
        'pid=$(systemctl show --property=MainPID --value open-artifacts.service); '
        'tr "\\0" "\\n" < "/proc/$pid/environ" | grep --line-regexp "OA_TEST_SECRET=test-value"'
    )
    html = machine.succeed("curl --fail --silent --show-error http://127.0.0.1:18765/")
    assert "<title>Open Artifacts</title>" in html
  '';
}
