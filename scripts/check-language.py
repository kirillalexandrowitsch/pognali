#!/usr/bin/env python3
"""Reject Cyrillic text in tracked files and pull requests."""

import argparse
import os
from pathlib import Path
import subprocess
import sys
import unicodedata


def git(*args):
    return subprocess.check_output(["git", *args]).decode("utf-8")


def has_cyrillic(text):
    return any(not character.isascii() and "CYRILLIC" in unicodedata.name(character, "") for character in text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pull-request", action="store_true")
    args = parser.parse_args()

    paths = git("ls-files", "-z").split("\0")
    matches = []
    for name in filter(None, paths):
        path = Path(name)
        if has_cyrillic(name):
            matches.append(f"filename: {name}")
        if not path.is_file() or path.is_symlink():
            continue
        try:
            contents = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        if has_cyrillic(contents):
            matches.append(f"file: {name}")

    if args.pull_request:
        base = os.environ["PR_BASE"]
        head = os.environ["PR_HEAD"]
        if has_cyrillic(git("log", "--format=%B", f"{base}..{head}")):
            matches.append("commit messages")
        for label in ("branch", "title", "body"):
            if has_cyrillic(os.environ[f"PR_{label.upper()}"]):
                matches.append(f"pull request {label}")

    if matches:
        print("Use English throughout the repository. Cyrillic text found in:", file=sys.stderr)
        for match in matches:
            print(f"- {match}", file=sys.stderr)
        return 1
    print("Repository language check passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
