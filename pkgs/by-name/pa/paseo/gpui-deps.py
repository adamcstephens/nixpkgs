import json
import subprocess
import sys
import tarfile
from pathlib import Path


def read_json(path):
    return json.loads(path.read_text())


def prefetch(url, *args):
    return json.loads(
        subprocess.check_output(["nix", "store", "prefetch-file", "--json", *args, url])
    )


mode, source, pins_file, *args = sys.argv[1:]
project = Path(source) / "packages/app/gpui"
packages = read_json(project / "package-lock.json")["packages"]
pins = {}
for name in ("hermes", "v8"):
    package = packages[f"node_modules/@react-native-gpui/{name}"]
    pins[name] = {"url": package["resolved"], "hash": package["integrity"]}

pins_file = Path(pins_file)
if mode == "update":
    package = pins["hermes"]
    archive = prefetch(
        package["url"],
        "--hash-type",
        package["hash"].split("-", 1)[0],
        "--expected-hash",
        package["hash"],
    )
    with tarfile.open(archive["storePath"]) as tar:
        hermes = json.load(tar.extractfile("package/package.json"))["hermes"]
    rev = hermes["commit"]
    url = f"{hermes['repository']}/archive/{rev}.tar.gz"
    pins["hermesSource"] = {"rev": rev, "hash": prefetch(url, "--unpack")["hash"]}
    pins_file.write_text(json.dumps(pins, indent=2, sort_keys=True) + "\n")
elif mode == "check":
    manifest = read_json(Path(args[0]))
    recorded = read_json(pins_file)
    pins["hermesSource"] = {
        "rev": manifest["hermes"]["commit"],
        "hash": recorded["hermesSource"]["hash"],
    }
    if pins != recorded:
        sys.exit("Paseo GPUI dependency pins do not match upstream; regenerate gpui-deps.json")
else:
    sys.exit(f"Unknown mode: {mode}")
