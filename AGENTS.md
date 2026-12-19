# Agent instructions

## Bundle handbook

Before you set up something another Bundle app already has (iCloud sync, sharing, widgets, a build Mac, TestFlight, App Store submission, a Mac download or the Homebrew tap), or release this app, read the matching page in the Bundle handbook: https://github.com/bundlellc/handbook (private; Bundle members only). If a page is wrong or missing, fix it there by pull request as part of the same work.

MacMosh is the reference for two parts of the handbook. Its release is the model for [the Mac download page](https://github.com/bundlellc/handbook/blob/main/shipping/mac-download-homebrew.md), and `design/look-tokens.json` is the source of the Bundle look until it moves to the handbook's `design/` folder. When you change either, update the handbook in the same work.

## Branches

- Merge your pull request with `gh pr merge <number> --delete-branch`, so its branch goes when it merges. Never delete `main` or `staging` ([branch cleanup](https://github.com/bundlellc/handbook/blob/main/shipping/branches.md)).
