"""Publish only a verified package from the current integration branch commit.

Versions are immutable: bump the project version and plugin manifest together
before publishing a new binary. No credentials or game data are packaged here.
"""
import datetime
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile


def run(*args):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE).stdout.strip()


def main():
    package = Path(sys.argv[1])
    repo = os.environ["GITHUB_REPOSITORY"]
    sha = os.environ["GITHUB_SHA"]
    if os.environ.get("GITHUB_REF") != "refs/heads/thai-voice-local":
        raise SystemExit("Publishing is allowed only from thai-voice-local.")
    if run("git", "rev-parse", "HEAD") != sha:
        raise SystemExit("Unexpected checkout commit.")
    if run("git", "ls-remote", "origin", "refs/heads/thai-voice-local").split()[0] != sha:
        print("Newer integration commit exists; skipping stale publish.")
        return

    with zipfile.ZipFile(package) as archive:
        if archive.testzip() is not None:
            raise SystemExit("Corrupt plugin archive.")
        names = archive.namelist()
        required = {"LICENSE.txt", "UPSTREAM-NOTICE.txt", "Font/NotoSansThai-Medium.ttf", "ThaiVoicePython/python.exe", "ThaiVoicePython/worker.py"}
        if not required.issubset(set(n.replace("\\", "/") for n in names)):
            raise SystemExit("Required resources or upstream notices missing.")
        manifests = [name for name in names if name == "EchoglossianThaiVoice.json"]
        if len(manifests) != 1 or "EchoglossianThaiVoice.dll" not in names:
            raise SystemExit("Plugin DLL and manifest must be in ZIP root.")
        manifest = json.loads(archive.read(manifests[0]).decode("utf-8-sig"))

    version = manifest.get("AssemblyVersion", "")
    if not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+\.\d+", version):
        raise SystemExit("Expected a four-part AssemblyVersion.")
    if manifest.get("InternalName") != "EchoglossianThaiVoice" or manifest.get("DalamudApiLevel") != 15:
        raise SystemExit("Unexpected plugin identity or Dalamud API.")
    source = Path("scripts/ThaiVoiceLocal/Install-ThaiVoice.ps1").read_text(encoding="utf-8-sig")
    source_version = re.search(r"(?m)^\$version = '(\d+\.\d+\.\d+\.\d+)'$", source)
    if not source_version or source_version.group(1) != version:
        raise SystemExit("Package and source versions differ.")

    index_path = Path("pluginmaster.json")
    if index_path.exists():
        previous = json.loads(index_path.read_text(encoding="utf-8-sig"))[0]
        old_version = previous["AssemblyVersion"]
        if tuple(map(int, version.split("."))) <= tuple(map(int, old_version.split("."))):
            print(f"Version {version} already published or older than {old_version}; bump version to publish.")
            return

    tag = f"v{version}"
    existing = subprocess.run(
        ["gh", "release", "view", tag, "--repo", repo, "--json", "assets,tagName,isDraft"],
        text=True, capture_output=True,
    )
    if existing.returncode == 0:
        # A previous attempt may have published the release but failed to push the index.
        tag_refs = run("git", "ls-remote", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}")
        refs = dict(line.split()[::-1] for line in tag_refs.splitlines())
        if refs.get(f"refs/tags/{tag}^{{}}", refs.get(f"refs/tags/{tag}")) != sha:
            raise SystemExit("Release tag points to another source commit; bump version.")
        release = json.loads(existing.stdout)
        if release["isDraft"]:
            raise SystemExit("Existing release is draft; review it manually.")
        if not any(asset["name"] == "latest.zip" for asset in release["assets"]):
            run("gh", "release", "upload", tag, str(package), "--repo", repo)
    else:
        # Do not treat permission/network failures as proof that a release is absent.
        # gh release create will fail safely if the tag/release already exists.
        run("gh", "release", "create", tag, str(package), "--repo", repo,
            "--target", sha, "--title", f"EchoglossianThaiVoice {version}",
            "--notes", "Unofficial experimental fork with integrated Thai TTS. Includes bundled offline Thai female MakHamTTS Paradee voice; no API key required for that mode. Also supports Windows SAPI and Azure Speech. Requires Dalamud API 15. Disable stock Echoglossian and ThaiTextToTalk before loading. Build/package verified; not tested in-game. Upstream: lokinmodar/Echoglossian (a2ac7b3bf248a8397fd3bb9d09a978b7b3a200e1). Upstream license and notices included; licensing notices conflict. Not endorsed by the original author.",
            "--prerelease")

    release = json.loads(run("gh", "release", "view", tag, "--repo", repo, "--json", "assets,isDraft"))
    if release["isDraft"] or not any(a["name"] == "latest.zip" and a.get("size", 0) > 0 for a in release["assets"]):
        raise SystemExit("Release asset not verified; refusing to publish index.")

    url = f"https://github.com/{repo}/releases/download/{tag}/latest.zip"
    allowed = ("Author", "Contributors", "Name", "InternalName", "AssemblyVersion", "Description", "Punchline",
               "ApplicableVersion", "DalamudApiLevel", "Tags", "IconUrl", "LoadPriority")
    entry = {key: manifest[key] for key in allowed if key in manifest}
    entry.update({
        "RepoUrl": f"https://github.com/{repo}",
        "DownloadLinkInstall": url,
        "DownloadLinkUpdate": url,
        "DownloadLinkTesting": url,
        "TestingAssemblyVersion": version,
        "LastUpdated": int(datetime.datetime.now(datetime.timezone.utc).timestamp()),
        "IsHide": False,
        "IsTestingExclusive": False,
        "DownloadCount": 0,
        "AcceptsFeedback": False,
    })
    index_path.write_text(json.dumps([entry], ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    run("git", "config", "user.name", "github-actions[bot]")
    run("git", "config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com")
    run("git", "add", "pluginmaster.json")
    run("git", "commit", "-m", f"Publish Dalamud plugin index for {version}")
    # Non-force push: a newer integration commit cannot be overwritten.
    run("git", "push", "origin", "HEAD:thai-voice-local")
    print(f"Published {version}: https://raw.githubusercontent.com/{repo}/thai-voice-local/pluginmaster.json")


if __name__ == "__main__":
    main()
