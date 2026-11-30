# Contributing to Faceplate

Thanks for helping. Bug reports and ideas go in [issues](https://github.com/mitchjd/faceplate/issues), and code
comes in as a pull request from your fork.

## Before you start

For anything bigger than a small fix, open an issue first, so we can agree on the approach before you spend time on
it.

## How the code is laid out

Faceplate is one Swift package shared by a Mac app and a Windows app. Read [CLAUDE.md](CLAUDE.md) first: it
explains the modules, the decisions behind them and the rules for new features. The main one: anything that
decides what the deck shows goes in **FaceplateCore**, with a test, so both platforms get it from one place.

## Building and testing

- **Mac:** `scripts/bundle.sh --open` builds and opens the app. `swift run FaceplateCoreTests` runs the tests.
- **Windows:** install [Swift for Windows](https://www.swift.org/install/windows/), then run
  `scripts\package-windows.ps1`. `swift test` runs the tests there.

For visible changes, include before and after screenshots in the pull request. `scripts/dev/` has scripts that take
them in a fixed setup.

## Commits

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/), such as
`fix(audio): reconnect when the output device changes`.

By contributing, you agree that your work is released under the project's [MIT license](LICENSE).
