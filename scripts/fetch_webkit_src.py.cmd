1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

# Fetch a pinned, public upstream WebKit source snapshot. The commit SHA is
# stored in ports/webkit-win/WEBKIT_REF; using a commit-addressed codeload URL
# avoids any dependency on Kagi's private WebKit repository or GCS bucket.

import shutil
import sys
import tarfile
import urllib.request
from pathlib import Path

DOWNLOADS = Path("external/vcpkg/downloads")
SOURCE_URL = "https://codeload.github.com/WebKit/WebKit/tar.gz/{ref}"


def main() -> int:
    ref = Path("ports/webkit-win/WEBKIT_REF").read_text().strip()
    if len(ref) != 40 or any(c not in "0123456789abcdef" for c in ref):
        print(f"Invalid WebKit commit SHA: {ref}", file=sys.stderr)
        return 1

    name = f"webkit-src-{ref}.tar.gz"
    archive = DOWNLOADS / name
    if archive.exists():
        try:
            with tarfile.open(archive, "r:gz") as tar:
                tar.next()
            return 0
        except (tarfile.TarError, OSError):
            archive.unlink(missing_ok=True)

    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    temporary = DOWNLOADS / f"{name}.download"
    url = SOURCE_URL.format(ref=ref)
    print(f"Fetching public WebKit source snapshot {ref}...", flush=True)

    try:
        request = urllib.request.Request(
            url, headers={"User-Agent": "Orion-Windows-WebKit-Build"}
        )
        with urllib.request.urlopen(request, timeout=60) as response:
            with temporary.open("wb") as output:
                shutil.copyfileobj(response, output)
        # Validate that GitHub returned a readable gzip tarball before handing
        # it to vcpkg. The immutable commit URL pins the source revision.
        with tarfile.open(temporary, "r:gz") as tar:
            if tar.next() is None:
                raise tarfile.TarError("archive is empty")
        temporary.replace(archive)
    except Exception as error:
        temporary.unlink(missing_ok=True)
        print(f"Unable to fetch WebKit source from {url}: {error}", file=sys.stderr)
        return 1

    print(f"Saved {archive}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
