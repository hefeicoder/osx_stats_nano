"""Validate VERSION in CI and release the tested main commit from GitHub Actions."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

REPO = "hefeicoder/osx_stats_nano"
API = f"repos/{REPO}"
FORMULA = Path("Formula/osx-stats-nano.rb")
ARCHIVE = f"https://github.com/{REPO}/archive/refs/tags/"
SEMVER = r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}"


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def version_number(value):
    if not re.fullmatch(SEMVER, value):
        raise ValueError(f"Expected MAJOR.MINOR.PATCH, got {value!r}")
    return tuple(map(int, value.split(".")))


def check_version(version, previous, tags, head):
    number = version_number(version)
    if previous == version:
        return False
    if previous and number <= version_number(previous):
        raise ValueError("VERSION must increase")
    for tag in tags:
        if re.fullmatch("v" + SEMVER, tag) and version_number(tag[1:]) >= number:
            if tag != "v" + version or output("git", "rev-parse", tag + "^{commit}") != head:
                raise ValueError(f"VERSION must be newer than {tag}")
    return True


def update_formula(source, version, digest):
    pattern = (r'^  url "' + re.escape(ARCHIVE) + r'v(' + SEMVER +
               r')\.tar\.gz"\n  sha256 "[0-9a-f]{64}"$')
    matches = list(re.finditer(pattern, source, re.MULTILINE))
    if len(matches) != 1 or version_number(matches[0][1]) >= version_number(version):
        raise ValueError("Expected one older Nano source archive in the formula")
    match = matches[0]
    pin = f'  url "{ARCHIVE}v{version}.tar.gz"\n  sha256 "{digest}"'
    return source[:match.start()] + pin + source[match.end():]


def prepare(version, head, tags):
    tag = "v" + version
    if tag not in tags:
        output("gh", "api", f"{API}/git/refs", "-f", f"ref=refs/tags/{tag}", "-f", f"sha={head}")
    # Homebrew hashes GitHub's source tarball, not the DMG or a local git archive.
    with tempfile.TemporaryDirectory() as folder:
        archive = Path(folder) / "source.tar.gz"
        subprocess.run(["curl", "-fsSL", "--retry", "5", "--retry-all-errors",
                        "-o", archive, f"{ARCHIVE}{tag}.tar.gz"], check=True)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    FORMULA.write_text(update_formula(FORMULA.read_text(), version, digest))


def publish(version, head, dmg):
    tag = "v" + version
    if output("gh", "api", f"{API}/git/ref/tags/{tag}", "--jq", ".object.sha") != head:
        raise ValueError("Refusing to release a tag pointing to a different commit")
    remote = json.loads(output("gh", "api", f"{API}/contents/{FORMULA}?ref=main"))
    old_blob = output("git", "rev-parse", f"HEAD:{FORMULA}")
    new_blob = output("git", "hash-object", str(FORMULA))
    if new_blob == old_blob or remote["sha"] not in (old_blob, new_blob):
        raise ValueError("Formula was not prepared or changed on main. Inspect before retrying.")

    # A retry after a failed tap update must never replace an existing release.
    view = subprocess.run(["gh", "release", "view", tag, "--json", "isDraft,isPrerelease,assets"],
                          text=True, stdout=subprocess.PIPE)
    if view.returncode:
        subprocess.run(["gh", "release", "create", tag, dmg, "--verify-tag",
                        "--title", f"OSX Stats Nano {tag}", "--generate-notes"], check=True)
    else:
        release = json.loads(view.stdout)
        assets = [a["name"] for a in release["assets"] if a["state"] == "uploaded"]
        if release["isDraft"] or release["isPrerelease"] or dmg not in assets:
            raise ValueError(f"Inspect incomplete or unpublished release {tag} before retrying")

    if remote["sha"] == old_blob:
        content = base64.b64encode(FORMULA.read_bytes()).decode()
        output("gh", "api", "--method", "PUT", f"{API}/contents/{FORMULA}",
               "-f", "branch=main", "-f", f"sha={old_blob}", "-f", f"content={content}",
               "-f", f"message=Update Homebrew formula to {tag}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=["check", "prepare", "publish"])
    step = parser.parse_args().step
    version = Path("VERSION").read_text().removesuffix("\n")
    head = output("git", "rev-parse", "HEAD")
    tags = output("git", "tag", "--list", "v*").splitlines()
    base = os.environ.get("RELEASE_BASE") or "HEAD^1"
    previous = None
    if output("git", "ls-tree", base, "VERSION"):
        previous = output("git", "show", f"{base}:VERSION")
    changed = check_version(version, previous, tags, head)
    if step == "check":
        if changed:
            update_formula(FORMULA.read_text(), version, "0" * 64)
        return

    if not (changed and os.environ.get("GITHUB_REPOSITORY") == REPO and
            os.environ.get("GITHUB_EVENT_NAME") == "push" and
            os.environ.get("GITHUB_REF") == "refs/heads/main" and
            os.environ.get("GITHUB_SHA") == head):
        raise ValueError("Releases require a VERSION bump pushed to main")
    if output("gh", "api", f"{API}/contents/VERSION?ref=main",
              "-H", "Accept: application/vnd.github.raw+json") != version:
        raise ValueError("A newer VERSION is already on main")
    dmg = f"OSXStatsNano-{version}.dmg"
    if not Path(dmg).is_file():
        raise ValueError(f"Missing tested artifact {dmg}")
    if step == "prepare":
        prepare(version, head, tags)
    else:
        publish(version, head, dmg)


if __name__ == "__main__":
    main()
