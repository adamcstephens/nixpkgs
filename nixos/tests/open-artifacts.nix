{
  name = "open-artifacts";

  nodes.machine =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.curl ];
      services.open-artifacts = {
        enable = true;
        port = 18765;
      };
    };

  testScript = ''
    machine.wait_for_unit("open-artifacts.service")
    machine.wait_for_open_port(18765)
    html = machine.succeed("curl --fail --silent --show-error http://127.0.0.1:18765/")
    assert "<title>Open Artifacts</title>" in html
  '';
}
