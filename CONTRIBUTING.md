# Contributing to Emberglow

Thanks for taking the time. Bug reports, fixes and small improvements are all welcome.

## Reporting a bug

Open an issue with the bug report form. The details that matter most are your macOS version, your Mac model, which displays are connected and how, and which Emberglow options were on. Display behavior differs a lot between panels, so these usually decide whether a bug can be reproduced.

Security problems do not belong in public issues. See [SECURITY.md](SECURITY.md).

## Proposing a change

For anything larger than a fix, open an issue first so the approach can be agreed before you write the code. Emberglow is deliberately small: one panel, no accounts, no network access. Changes that keep it that way are the easiest to accept.

## Setting up

You need macOS 14 or later on Apple silicon and a recent Xcode. The project is developed with Xcode 27.

```bash
git clone https://github.com/NikoHems/emberglow.git
cd emberglow
make test
make run
```

`make help` lists every target.

## Before you open a pull request

1. **Run the tests.** `make test` must pass. Logic in `EmberglowCore` should come with tests; it is written so that none of them need a real display.
2. **Run the linter.** `make lint` checks formatting with swift-format, and `make format` fixes it.
3. **Run the display check if you touched display code.** `make selftest` writes a faint tint to each display, reads it back and restores it. The screen changes for a fraction of a second.
4. **Update the changelog.** Add a line under `Unreleased` in [CHANGELOG.md](CHANGELOG.md) for anything a user would notice.
5. **Re-render the screenshots if the panel changed.** `make screenshots` draws them offscreen, so no real desktop is captured.

Keep each pull request to one change, and say in its description what you tested and on which Mac and display.

## Code conventions

- **Core and app stay separate.** `EmberglowCore` holds the display engine, color math and schedule, with no UI. `Emberglow` is the menu bar app.
- **Undocumented system calls are looked up at run time.** Anything Apple does not document must fail soft: if the call is missing, the feature disables itself and the rest keeps working.
- **Comments explain why.** Say what a reader could not work out from the code, such as an ordering constraint or a quirk of macOS.
- **No network access and no new permissions.** These are promises made in the README.

## License

By contributing, you agree that your contribution is released under the [MIT License](LICENSE).
