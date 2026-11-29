# Contributing to Pognali

## Branches and pull requests

1. Run `git fetch origin --tags`. Start each task on a branch from `origin/main`, for
   example `git switch -c fix/board-overlay origin/main`. Use `feat/`, `fix/`, `chore/`,
   or `docs/`. If the checkout is in use, create a separate worktree from `origin/main`.
2. Open one PR per task with `main` as the base. If you need changes from an open PR,
   wait for it to merge and branch from the updated `origin/main`, or put both changes
   in one PR.
3. Write branch names, commit messages, PR titles and descriptions, release notes,
   documentation, and app text in English.
4. Add a [change note](.changes/README.md) for app changes. Release normally updates the
   version and build number in `packaging/Info.plist` and adds the version section to
   `CHANGELOG.md`. For a one-off manual version bump, update both numbers and add a
   changelog section without a change note.
5. Run the checks below. Rebase on `origin/main` before pushing and rerun the checks.
   Use `git push --force-with-lease` to update a published task branch after rebasing.
6. Open the PR to `main` using the [template](.github/PULL_REQUEST_TEMPLATE.md).
   Check that CI passes and the PR is mergeable. Use **Squash and merge** once the
   checks pass. GitHub deletes the merged task branch.

## Checks

```sh
python3 scripts/check-language.py
python3 scripts/release.py check
./scripts/build-app.sh
POGNALI_TEST_STOCKFISH="$PWD/dist/Pognali.app/Contents/Helpers/stockfish" swift test
```

Run `python3 scripts/release.py check --staged` to validate the staged changes.
You can enable the repository's hooks with `git config --local core.hooksPath .githooks`
in a clone without other hooks configured. CI checks tracked text, PR metadata and
commit messages for Cyrillic characters and runs the macOS build and Stockfish tests.

## UI changes

Include before and after screenshots of the same area at the same size, plus a
full-window screenshot. Use demo data. Store screenshots on the `pr-assets` branch
under a directory named after the task branch and use links ending in `?raw=true` in
the PR. If the branch does not exist yet, create it in a separate worktree with
`git switch --orphan pr-assets`. For changes that leave the UI as it is, write
“No UI changes.”

## Releases

After a merge, the Release workflow collects notes from `.changes/` and applies the
highest version bump. It updates `Info.plist`, adds a section to `CHANGELOG.md`, removes
the notes it used, and commits `Release vX.Y.Z` to `main`. It then packages
`Pognali.app` for Apple Silicon and uploads the archive to GitHub Releases under
the `vX.Y.Z` tag.

App changes merged without a note get a patch bump and use the commit subject in
the changelog. Changes limited to docs, tests, and CI leave the version as it is.
If a build fails, rerun Release on `main`. The version is already recorded and the
workflow reuses the draft release.

For a preview, run Release on a task branch or dispatch it on `main` with
`dry_run=true`. The archive appears in the run's artifacts. To publish manually,
dispatch Release on `main` or push a `vX.Y.Z` tag that matches the app version
on the tagged commit in `main`'s history.
