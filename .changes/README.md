# Release notes

For each PR that changes the app, add a file at `.changes/<branch>.md`.
Replace slashes in the branch name with hyphens. For example, use
`.changes/fix-board-overlay.md` for `fix/board-overlay`.

```md
---
bump: patch
section: Fixed
---

Board hints stay visible when you switch to a full-screen window.
```

- Use `patch` for a fix, `minor` for a feature or behavior change, and `major` for a
  breaking change from 1.0 onward. Before 1.0, breaking changes use `minor`. You can
  also specify an exact version above the current one, such as `1.0.0`.
- `section` is optional. Patch notes default to `Fixed` and the rest to `Added`.
  Other sections are `Changed`, `Deprecated`, `Removed`, and `Security`.
- Write one sentence in English that describes the change from the user's point of
  view. Use it as the PR title and in the first line of the description.
  To add more than one changelog entry, use a Markdown bullet list.

PRs limited to documentation, CI, tests, or development tools can skip the note.
Several merged PRs can ship together with the highest requested version bump.
