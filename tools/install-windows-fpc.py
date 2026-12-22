"""Install the pinned native Win64 FPC distribution into a private directory."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tarfile

VERSION = "3.2.4"
SHA256 = "8a6fd5fea8eda28d2864db0e4c61467bf2b561ac5e299c67f5db750e0c756adb"


def install(archive, root):
    with archive.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != SHA256:
            raise SystemExit("Unexpected Win64 FPC archive SHA256")

    bundle = f"fpc-{VERSION}.x86_64-win64/binary.x86_64-win64.tar"
    with tarfile.open(archive) as outer, tarfile.open(fileobj=outer.extractfile(bundle)) as packages:
        for entry in packages:
            if entry.name.startswith(("x86_64-win64-base.", "units-", "utils-fpcm.",
                                      "utils-fpcmkcfg.", "utils-fpcres.")):
                with tarfile.open(fileobj=packages.extractfile(entry)) as package:
                    package.extractall(root, filter="data")

    tools = root / "bin"
    compiler = tools / "x86_64-win64"
    cfg = compiler / "fpc.cfg"
    subprocess.run([tools / "fpcmkcfg.exe", "-d", f"basepath={root.as_posix()}", "-o", cfg], check=True)
    # The archive keeps non-core units outside the default Windows RTL tree.
    with cfg.open("a", encoding="utf-8") as out:
        out.write(f"\n-Fu{root.as_posix()}/lib/fpc/{VERSION}/units/x86_64-win64/*\n")
    for flag, expected in [("-iV", VERSION), ("-iSP", "x86_64"), ("-iTP", "x86_64"), ("-iTO", "win64")]:
        if subprocess.check_output([compiler / "fpc.exe", flag], text=True).strip() != expected:
            raise SystemExit(f"Unexpected Win64 compiler response to {flag}")


if __name__ == "__main__":
    install(Path(sys.argv[1]), Path(sys.argv[2]).resolve())
