#!/usr/bin/env python3
"""Validate pull request change notes and prepare Pognali releases."""

import argparse
from datetime import date
from pathlib import Path
import plistlib
import re
import subprocess
import sys


PLIST = "packaging/Info.plist"
CHANGELOG = "CHANGELOG.md"
CHANGES = ".changes"
SHIPPED = ("Sources", "Package.swift", "packaging", "scripts/build-app.sh", "scripts/install-app.c")
VERSION_KEY = "CFBundleShortVersionString"
BUILD_KEY = "CFBundleVersion"
BUMPS = ("patch", "minor", "major")
SECTIONS = ("Added", "Changed", "Deprecated", "Removed", "Fixed", "Security")
VERSION = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
RELEASE_HEADING = re.compile(rf"(?m)^## \[({VERSION})\][^\n]*\n")


def git(*args):
    return subprocess.check_output(["git", *args]).decode("utf-8")


def version(value):
    if not isinstance(value, str) or not re.fullmatch(VERSION, value):
        raise ValueError(f"Expected a version in X.Y.Z format, got {value!r}.")
    return tuple(map(int, value.split(".")))


def bundle(revision=None):
    data = Path(PLIST).read_bytes() if revision is None else git("show", f"{revision}:{PLIST}").encode()
    return plistlib.loads(data)


def build_number(info):
    value = info.get(BUILD_KEY)
    if not isinstance(value, str) or not re.fullmatch(r"[1-9][0-9]*", value):
        raise ValueError(f"{PLIST}: {BUILD_KEY} must be a positive integer.")
    return int(value)


def latest_tag():
    tags = git("tag", "--list", "v*").splitlines()
    return max((version(tag[1:]) for tag in tags if re.fullmatch(VERSION, tag[1:])), default=(0, 0, 0))


def note_path(path):
    return path.startswith(f"{CHANGES}/") and path.endswith(".md") and path != f"{CHANGES}/README.md"


def parse_note(path, text, floor):
    header = re.fullmatch(r"---\s*\n(.*?)\n---\s*\n(.+)", text.strip(), re.DOTALL)
    if not header:
        raise ValueError(f"{path}: expected a front matter block and changelog text.")
    fields = {}
    for line in header[1].splitlines():
        field = re.fullmatch(r"\s*(bump|section)\s*:\s*([^#]+?)(?:\s*#.*)?\s*", line)
        if not field or field[1] in fields:
            raise ValueError(f"{path}: invalid or repeated field {line!r}.")
        fields[field[1]] = field[2].strip()

    bump = fields.get("bump", "")
    if bump not in BUMPS:
        if not re.fullmatch(VERSION, bump):
            raise ValueError(f"{path}: use patch, minor, major or an exact X.Y.Z version.")
        if version(bump) <= floor:
            raise ValueError(f"{path}: {bump} must be above main and the latest release tag.")

    section = fields.get("section", "Fixed" if bump == "patch" else "Added")
    if section not in SECTIONS:
        raise ValueError(f"{path}: section must be one of {', '.join(SECTIONS)}.")
    lines = header[2].strip().splitlines()
    if len(lines) == 1 and not lines[0].startswith("- "):
        return bump, section, lines
    if lines and all(line.startswith("- ") and line[2:].strip() for line in lines):
        return bump, section, [line[2:].strip() for line in lines]
    raise ValueError(f"{path}: write one sentence or use a Markdown bullet for each line.")


def check(args):
    head = "" if args.staged else args.ref
    common = git("merge-base", args.base, "HEAD" if args.staged else args.ref).strip()
    diff = ("--cached", common) if args.staged else (common, args.ref)
    before = bundle(common)
    after = bundle(head)
    before_version = version(before[VERSION_KEY])
    after_version = version(after[VERSION_KEY])
    before_build = build_number(before)
    after_build = build_number(after)
    floor = max(version(bundle(args.base)[VERSION_KEY]), latest_tag())
    notes = [
        path for path in git("diff", "--name-only", "--diff-filter=ACMR", "-z", *diff).split("\0")
        if note_path(path)
    ]
    for path in notes:
        parse_note(path, git("show", f"{head}:{path}"), floor)

    changelog_diff = git("diff", "--unified=0", *diff, "--", CHANGELOG)
    new_sections = re.findall(rf"(?m)^\+## \[({VERSION})\]", changelog_diff)
    if after_version == before_version:
        if after_build != before_build or new_sections:
            raise ValueError("Leave the build number and version headings to Release. Add a change note instead.")
    else:
        if notes or after_version <= floor or after_build <= build_number(bundle(args.base)):
            raise ValueError("A manual version bump must be above main and the tags, raise the build number and have no change notes.")
        if new_sections != [after[VERSION_KEY]]:
            raise ValueError(f"Add a single CHANGELOG.md heading for {after[VERSION_KEY]}.")

    if not notes and after_version == before_version and git("diff", "--name-only", *diff, "--", *SHIPPED):
        print("No change note. Release will use a patch bump and the commit subject if no notes are pending.")
    else:
        print(f"Release check passed ({len(notes)} changed notes).")


def app_commits_since_version(current):
    # The parent of the first plist change with an older version predates the current release.
    for revision in git("log", "--first-parent", "--format=%H", "--", PLIST).splitlines():
        parent = git("rev-list", "--parents", "-n", "1", revision).split()[1:]
        if not parent or not git("ls-tree", parent[0], "--", PLIST) or bundle(parent[0])[VERSION_KEY] != current:
            return git("log", "--reverse", "--first-parent", "--full-history", "--format=%s",
                       f"{revision}..HEAD", "--", *SHIPPED).splitlines()
    return []


def prepare(args):
    info = bundle()
    current = info[VERSION_KEY]
    major, minor, patch = version(current)
    floor = max((major, minor, patch), latest_tag())
    paths = [path for path in git("ls-files", "-z", "--", CHANGES).split("\0") if note_path(path)]
    paths.sort(key=lambda path: (git("log", "-1", "--diff-filter=A", "--format=%ct", "--", path).strip(), path))
    notes = [parse_note(path, Path(path).read_text(encoding="utf-8"), floor) for path in paths]
    if not notes:
        commits = app_commits_since_version(current)
        if not commits:
            print(f"Nothing to release since {current}.")
            return
        subjects = [re.sub(r"\s+\(#\d+\)$", "", subject) for subject in commits]
        notes = [("patch", "Changed", subjects)]

    candidates = {"patch": (major, minor, patch + 1), "minor": (major, minor + 1, 0), "major": (major + 1, 0, 0)}
    next_version = max(candidates[bump] if bump in candidates else version(bump) for bump, _, _ in notes)
    if next_version <= floor:
        raise ValueError("The next version is already tagged or would go backwards.")
    next_text = ".".join(map(str, next_version))
    entry = f"## [{next_text}] — {date.today().isoformat()}\n"
    for section in SECTIONS:
        items = [item for _, group, lines in notes if group == section for item in lines]
        if items:
            entry += f"\n### {section}\n\n" + "".join(f"- {item}\n" for item in items)

    changelog = Path(CHANGELOG).read_text(encoding="utf-8")
    marker = "## [Unreleased]\n"
    if changelog.count(marker) != 1 or any(match[1] == next_text for match in RELEASE_HEADING.finditer(changelog)):
        raise ValueError(f"{CHANGELOG}: expected one Unreleased heading and no heading for {next_text}.")
    print(f"{current} → {next_text}\n\n{entry}")
    if args.dry_run:
        return

    info[VERSION_KEY] = next_text
    info[BUILD_KEY] = str(build_number(info) + 1)
    Path(PLIST).write_bytes(plistlib.dumps(info, sort_keys=False))
    Path(CHANGELOG).write_text(changelog.replace(marker, f"{marker}\n{entry}"), encoding="utf-8")
    for path in paths:
        Path(path).unlink()


def release_notes(args):
    changelog = Path(CHANGELOG).read_text(encoding="utf-8")
    headings = list(RELEASE_HEADING.finditer(changelog))
    current = next((heading for heading in headings if heading[1] == args.version), None)
    if current is None:
        if args.require_section:
            return 1
        print("Список изменений находится в CHANGELOG.md.")
        return
    older = [heading for heading in headings if heading.start() > current.start()]
    end = next((heading.start() for heading in older if heading[1] == args.since), len(changelog))
    body = changelog[current.end():end].strip()
    print(body or "Список изменений находится в CHANGELOG.md.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True)
    check_parser = commands.add_parser("check")
    check_parser.add_argument("--base", default="origin/main")
    target = check_parser.add_mutually_exclusive_group()
    target.add_argument("--ref", default="HEAD")
    target.add_argument("--staged", action="store_true")
    check_parser.set_defaults(run=check)

    prepare_parser = commands.add_parser("prepare")
    prepare_parser.add_argument("--dry-run", action="store_true")
    prepare_parser.set_defaults(run=prepare)

    notes_parser = commands.add_parser("notes")
    notes_parser.add_argument("version")
    notes_parser.add_argument("--since")
    notes_parser.add_argument("--require-section", action="store_true")
    notes_parser.set_defaults(run=release_notes)
    commands.add_parser("version").set_defaults(run=lambda _: print(bundle()[VERSION_KEY]))

    args = parser.parse_args()
    try:
        return args.run(args)
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Release check failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
