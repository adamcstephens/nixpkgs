import json
import subprocess
import sys
import tarfile
from pathlib import Path
from urllib.parse import quote


def read_json(path):
    return json.loads(path.read_text())


def prefetch(url, *args):
    return json.loads(
        subprocess.check_output(["nix", "store", "prefetch-file", "--json", *args, url])
    )


def hermes_url(manifest):
    repository = manifest["repository"]["url"].removeprefix("git+").removesuffix(".git")
    tag = quote(f'@react-native-gpui/hermes@{manifest["hermes"]["engineRelease"]}', safe="")
    return f"{repository}/releases/download/{tag}/hermes-linux-x64.zip"


mode, source, pins_file, *args = sys.argv[1:]
project = Path(source) / "packages/app/gpui"
packages = read_json(project / "package-lock.json")["packages"]
v8 = packages["node_modules/@react-native-gpui/v8"]
pins = {"v8": {"url": v8["resolved"], "hash": v8["integrity"]}}
pins_file = Path(pins_file)
if mode == "update":
    package = packages["node_modules/@react-native-gpui/hermes"]
    integrity = package["integrity"]
    archive = prefetch(
        package["resolved"],
        "--hash-type",
        integrity.split("-", 1)[0],
        "--expected-hash",
        integrity,
    )
    with tarfile.open(archive["storePath"]) as tar:
        manifest = json.load(tar.extractfile("package/package.json"))
    url = hermes_url(manifest)
    pins["hermes"] = {"url": url, "hash": prefetch(url)["hash"]}
    pins_file.write_text(json.dumps(pins, indent=2, sort_keys=True) + "\n")
elif mode == "check":
    manifest = read_json(Path(args[0]))
    recorded = read_json(pins_file)
    pins["hermes"] = {"url": hermes_url(manifest), "hash": recorded["hermes"]["hash"]}
    if pins != recorded:
        sys.exit("Paseo GPUI dependency pins do not match upstream; regenerate gpui-deps.json")
else:
    sys.exit(f"Unknown mode: {mode}")
