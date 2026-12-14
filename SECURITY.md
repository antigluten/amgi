# Security Policy

## Reporting a vulnerability

[Report a vulnerability privately on GitHub](https://github.com/antigluten/amgi/security/advisories/new).
Do not post vulnerability details in public issues or discussions.

Include the affected version or commit, the steps to reproduce, and the impact. A deck,
EPUB or dictionary file that shows the problem helps most.

## Scope

Amgi renders content that it does not control: shared Anki decks (HTML and JavaScript),
EPUB files and Yomitan dictionary archives. A file that makes the app read data outside
its own content, open other apps without a tap, or run code outside its web view is in
scope.

Vulnerabilities in the Anki engine belong upstream at
[ankitects/anki](https://github.com/ankitects/anki).

## Rust ZIP dependency alerts

[GHSA-m665-v7pm-7grj](https://github.com/advisories/GHSA-m665-v7pm-7grj) and
[GHSA-8hxf-qr8p-62x4](https://github.com/advisories/GHSA-8hxf-qr8p-62x4) concern
`zip 1.1.4` in `anki-bridge-rs/Cargo.lock`. The optional path
`fsrs → burn → burn-candle → candle-core → zip 1.1.4` was inactive on the three
checked targets at `d0f90466`. Both alerts were dismissed as `not_used` based on
those target checks, not because the locked version was patched.

From `anki-bridge-rs/`, `cargo tree --locked --offline -e normal,build --target <target>`
showed only `zip 9.0.5` and no Candle dependencies for `aarch64-apple-ios`,
`aarch64-apple-ios-sim` and `aarch64-apple-watchos-sim`. Recheck after changes to
Rust dependencies, the lockfile, enabled features or build targets.

## Supported versions

Only the latest release receives fixes.
