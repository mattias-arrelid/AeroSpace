# /// script
# requires-python = ">=3.12"
# ///
"""Build AeroSpace from this checkout and install it over the Homebrew copy.

    uv run install-local.py [version]

The app and the `aerospace` CLI are built in release mode and signed with a
self-signed identity of this machine's own (created on first run, in a
keychain of its own). A stable signature is what keeps macOS's Accessibility
permission across rebuilds: grant it once, after the first install.

Expects AeroSpace installed with Homebrew (`brew install --cask
nikitabobko/tap/aerospace`): the CLI is replaced where the cask put it.
`brew reinstall --cask aerospace` puts the official release back.

The version defaults to the latest upstream tag with `-poltergeist` added;
`aerospace --version` also shows the commit.
"""

import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / ".release"
APP = Path("/Applications/AeroSpace.app")

# The name and keychain the existing installs were signed with: macOS ties the
# permission to the certificate, so these stay as they are.
IDENTITY = "aerospace-codesign-certificate"
KEYCHAIN = Path.home() / "Library" / "Keychains" / "aerospace-signing.keychain-db"
# Guards only a self-signed certificate worthless outside this machine; all it
# does is let codesign use the key without a prompt.
KEYCHAIN_PASSWORD = "aerospace"


def run(*args: object, cwd: Path | None = None, capture_output: bool = False) -> subprocess.CompletedProcess[str]:
    return subprocess.run([str(a) for a in args], check=True, text=True, cwd=cwd, capture_output=capture_output)


def output(*args: object) -> str:
    return run(*args, capture_output=True).stdout.strip()


def identity_hash() -> str | None:
    if not KEYCHAIN.exists():
        return None
    found = subprocess.run(
        ["security", "find-certificate", "-c", IDENTITY, "-Z", str(KEYCHAIN)],
        capture_output=True, text=True, check=False,
    )  # fmt: skip
    for line in found.stdout.splitlines():
        if line.startswith("SHA-1 hash:"):
            return line.split(":", 1)[1].strip()
    return None


def ensure_identity() -> str:
    if fingerprint := identity_hash():
        return fingerprint
    print(f"Creating the signing identity '{IDENTITY}' in {KEYCHAIN}")
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        config = tmp / "openssl.cnf"
        config.write_text(
            "[req]\ndistinguished_name = dn\nx509_extensions = ext\nprompt = no\n"
            f"[dn]\nCN = {IDENTITY}\n"
            "[ext]\nbasicConstraints = critical,CA:false\nkeyUsage = critical,digitalSignature\n"
            "extendedKeyUsage = critical,codeSigning\n"
        )
        key, certificate, p12 = tmp / "key.pem", tmp / "cert.pem", tmp / "identity.p12"
        # /usr/bin/openssl is LibreSSL, whose PKCS#12 output `security` reads.
        run(
            "/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650",
            "-config", config, "-keyout", key, "-out", certificate, capture_output=True,
        )  # fmt: skip
        run(
            "/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", certificate,
            "-name", IDENTITY, "-out", p12, "-passout", f"pass:{KEYCHAIN_PASSWORD}",
        )  # fmt: skip
        if not KEYCHAIN.exists():
            run("security", "create-keychain", "-p", KEYCHAIN_PASSWORD, KEYCHAIN)
        run("security", "set-keychain-settings", KEYCHAIN)  # Never lock by itself
        run("security", "unlock-keychain", "-p", KEYCHAIN_PASSWORD, KEYCHAIN)
        run("security", "import", p12, "-k", KEYCHAIN, "-P", KEYCHAIN_PASSWORD, "-T", "/usr/bin/codesign")
        run(
            "security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-s",
            "-k", KEYCHAIN_PASSWORD, KEYCHAIN, capture_output=True,
        )  # fmt: skip
    fingerprint = identity_hash()
    assert fingerprint
    print("New identity: after the install, grant AeroSpace Accessibility again in System Settings")
    return fingerprint


def sign(path: Path, fingerprint: str, *extra: str) -> None:
    run("security", "unlock-keychain", "-p", KEYCHAIN_PASSWORD, KEYCHAIN)
    run("codesign", "--force", "--sign", fingerprint, "--keychain", KEYCHAIN, "--timestamp=none", *extra, path,
        capture_output=True)  # fmt: skip


def installed_cli() -> Path:
    found = shutil.which("aerospace")
    cli = Path(found).resolve() if found else None
    if cli is None or "Caskroom" not in cli.parts:
        sys.exit("Install AeroSpace with Homebrew first: brew install --cask nikitabobko/tap/aerospace")
    return cli


def main() -> None:
    cli = installed_cli()
    tag = output("git", "-C", ROOT, "describe", "--tags", "--abbrev=0").removeprefix("v")
    version = sys.argv[1] if len(sys.argv) > 1 else f"{tag}-poltergeist"
    fingerprint = ensure_identity()

    OUT.mkdir(exist_ok=True)
    build_info = OUT / "build-info.txt"
    commit = output("git", "-C", ROOT, "rev-parse", "HEAD")
    build_info.write_text(f"{version}\n{commit}\n{commit[:8]}\n")

    print(f"Building AeroSpace {version} ({commit[:8]})")
    log = OUT / "build-app.log"
    with log.open("w") as stream:
        built = subprocess.run(
            [
                "/usr/bin/xcrun", "xcodebuild", "build", "-scheme", "AeroSpace",
                "-destination", "generic/platform=macOS", "-configuration", "Release",
                "-derivedDataPath", ".xcode-build",
                # The project names a swiftly toolchain; build with Xcode's.
                "TOOLCHAINS=com.apple.dt.toolchain.XcodeDefault",
                f"MARKETING_VERSION={version}", "AEROSPACE_CODE_SIGN_IDENTITY=-",
                f"AEROSPACE_BUILD_INFO_LDFLAGS=-sectcreate __TEXT __aero_build {build_info}",
                "MACOSX_DEPLOYMENT_TARGET=13.0",
            ],
            cwd=ROOT / "xcode", stdout=stream, stderr=subprocess.STDOUT, check=False,
        )  # fmt: skip
    if built.returncode != 0:
        print("".join(log.read_text().splitlines(True)[-20:]))
        sys.exit(f"xcodebuild failed; the whole log is in {log}")
    app = OUT / "AeroSpace.app"
    shutil.rmtree(app, ignore_errors=True)
    run("ditto", ROOT / "xcode/.xcode-build/Build/Products/Release/AeroSpace.app", app)
    sign(app, fingerprint, "--preserve-metadata=entitlements")

    swift = ["swift", "build", "--disable-sandbox", "-c", "release", "--product", "aerospace"]
    link = ["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__aero_build", "-Xlinker", str(build_info)]
    run(*swift, *link, cwd=ROOT, capture_output=True)
    built_cli = OUT / "aerospace"
    shutil.copy(Path(output(*swift, "--show-bin-path")) / "aerospace", built_cli)
    sign(built_cli, fingerprint)

    print("Installing")
    subprocess.run(["osascript", "-e", 'quit app "AeroSpace"'], check=False, capture_output=True)
    for _ in range(20):
        if subprocess.run(["pgrep", "-x", "AeroSpace"], check=False, capture_output=True).returncode != 0:
            break
        time.sleep(0.5)
    else:
        sys.exit("AeroSpace did not quit")
    shutil.rmtree(APP, ignore_errors=True)
    run("ditto", app, APP)
    shutil.copy(built_cli, cli)
    run("open", "-a", APP)
    for _ in range(30):
        answer = subprocess.run(["aerospace", "--version"], capture_output=True, text=True, check=False)
        if f"server version: {version}" in answer.stdout:
            print(answer.stdout.strip().splitlines()[-1])
            return
        time.sleep(0.5)
    sys.exit("AeroSpace started but does not answer: does it still have the Accessibility permission?")


if __name__ == "__main__":
    main()
