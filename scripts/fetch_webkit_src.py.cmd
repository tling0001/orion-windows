1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

# Fetch a pinned, public upstream WebKit source snapshot. GitHub's generated
# codeload archives can reject WebKit's very large repository with HTTP 422,
# so fetch the exact commit through Git's upload-pack protocol and create the
# source archive locally. No Kagi repository, GCS bucket, or credentials used.

import gzip
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

DOWNLOADS = Path("external/vcpkg/downloads")
SOURCE_REPOSITORY = "https://github.com/WebKit/WebKit.git"


def run_git(args: list[str], *, cwd: Path | None = None) -> None:
    command = ["git", *args]
    print("+ " + " ".join(command), flush=True)
    subprocess.run(command, cwd=cwd, check=True)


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
                if tar.next() is not None:
                    return 0
        except (tarfile.TarError, OSError):
            pass
        archive.unlink(missing_ok=True)

    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    checkout = DOWNLOADS / f"webkit-git-{ref}"
    temporary = DOWNLOADS / f"{name}.download"
    shutil.rmtree(checkout, ignore_errors=True)
    temporary.unlink(missing_ok=True)

    try:
        checkout.mkdir(parents=True)
        run_git(["init", "--quiet"], cwd=checkout)
        run_git(["remote", "add", "origin", SOURCE_REPOSITORY], cwd=checkout)
        # Blob filtering avoids downloading history and blobs unrelated to the
        # pinned tree. git archive lazily obtains the blobs required by source.
        run_git(
            ["-c", "protocol.version=2", "fetch", "--depth=1", "--filter=blob:none",
             "origin", ref],
            cwd=checkout,
        )
        run_git(["checkout", "--quiet", "--detach", "FETCH_HEAD"], cwd=checkout)

        print(f"Creating source archive for WebKit {ref}...", flush=True)
        archive_process = subprocess.Popen(
            ["git", "archive", "--format=tar", "FETCH_HEAD"],
            cwd=checkout,
            stdout=subprocess.PIPE,
        )
        assert archive_process.stdout is not None
        with gzip.open(temporary, "wb", compresslevel=6) as output:
            shutil.copyfileobj(archive_process.stdout, output, length=1024 * 1024)
        result = archive_process.wait()
        if result != 0:
            raise subprocess.CalledProcessError(result, "git archive")

        with tarfile.open(temporary, "r:gz") as tar:
            if tar.next() is None:
                raise tarfile.TarError("archive is empty")
        temporary.replace(archive)
    except Exception as error:
        temporary.unlink(missing_ok=True)
        print(f"Unable to fetch WebKit source commit {ref}: {error}", file=sys.stderr)
        return 1
    finally:
        shutil.rmtree(checkout, ignore_errors=True)

    print(f"Saved {archive}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
