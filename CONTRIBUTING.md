# Contributing to Amgi

Thank you for your interest in contributing. This guide covers how to report
issues, suggest features, and submit code changes.

## Where things are

| You want to | Read |
|---|---|
| Build and run the app, or run the tests | [Documentation/BUILDING.md](Documentation/BUILDING.md) |
| Know how the code is laid out | [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) |
| Write code that matches the project | [Documentation/CODE_STYLE.md](Documentation/CODE_STYLE.md) |
| Surface a new engine method | [Documentation/RUST_BRIDGE.md](Documentation/RUST_BRIDGE.md) |
| Know what the app already does | [Documentation/FEATURES.md](Documentation/FEATURES.md) |

Each package also carries an `AGENTS.md` with the rules that package enforces —
worth reading before your first change there, whether or not you use a coding
agent.

## Reporting bugs

Use the [bug report form](https://github.com/antigluten/amgi/issues/new?template=bug_report.yml) and include:

- Steps to reproduce
- Expected behavior vs. actual behavior
- Amgi version, device or simulator, and OS version
- Redacted crash logs or screenshots if applicable

For security vulnerabilities, follow the [private reporting instructions](SECURITY.md) instead.

## Suggesting features

Start a discussion in [Ideas & Feature Requests](https://github.com/antigluten/amgi/discussions/categories/ideas-feature-requests).
Describe the use case and why it would benefit Amgi users.

## Branch strategy

- Feature branches off `main`
- Pull requests required for all changes
- PRs should target `main`

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/):

```
feat: add deck statistics view
fix: correct sync error handling for empty collections
refactor: extract card rendering into separate client
docs: update architecture diagram
test: add unit tests for FSRS scheduling
```

## Pull request guidelines

- Keep PRs focused — one feature or fix per PR
- Include a description of what changed and why
- Add tests for new functionality where possible
- Make sure the simulator test run passes before submitting (see [Documentation/BUILDING.md](Documentation/BUILDING.md#tests))
- Screenshots for UI changes

## Contributor License Agreement

Before your first pull request can be merged, you sign the
[Contributor License Agreement](CLA.md). CLA Assistant asks you on the pull
request. You sign once with a comment, and the signature covers all your later
pull requests.

Why: the CLA lets the maintainer relicense the project in the future,
including under other licenses. You keep your copyright, and your contribution
stays in this repository under AGPL-3.0.

## Code of conduct

This project follows the
[Contributor Covenant Code of Conduct](CODE_OF_CONDUCT.md). By participating,
you are expected to uphold this code.

## Questions?

Ask in [Questions & Support](https://github.com/antigluten/amgi/discussions/categories/questions-support).
For server setup and sync troubleshooting, use [Sync & Self-Hosting](https://github.com/antigluten/amgi/discussions/categories/sync-self-hosting).
