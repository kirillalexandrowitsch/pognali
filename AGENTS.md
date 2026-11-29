# Pognali Git workflow

- Use English throughout the repository, including branch names, commit subjects and bodies,
  pull request titles and descriptions, changelog entries, documentation, and app text.
- For every repository change, fetch `origin/main` and create a branch from it using
  `feat/<slug>`, `fix/<slug>`, `chore/<slug>`, or `docs/<slug>`. If the checkout is in
  use, create a separate worktree.
- Open one pull request per task with `main` as the base. Before pushing, rebase onto
  `origin/main` and run the checks. Confirm the pull request is mergeable after pushing.
  When the user asks to merge, use squash once the checks pass.
- Add a change note in `.changes/` for app changes. Use the same sentence about the user
  outcome in the note, the PR title, and the first line of its description. Release updates
  the app version and changelog. Include before and after screenshots and a full-window
  screenshot for UI changes as described in [CONTRIBUTING.md](CONTRIBUTING.md).
- After an app change is merged, check the Release workflow and link the published version.
  See [CONTRIBUTING.md](CONTRIBUTING.md) for details and commands.
