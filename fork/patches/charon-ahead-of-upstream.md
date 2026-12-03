# charon-ahead-of-upstream

## Summary

Pins a newer charon than upstream (`charon-pin` and the `charon` input of
`flake.lock`), so that the fork's releases can be paired with a charon nightly
release that has binaries for every platform hax supports. Currently pinned:
`49d0b6ba`, the commit of charon's `nightly-2026.12.03` release (charon
v0.1.333).

Aeneas only reads LLBC files written by the charon version (the `version` of
`charon/Cargo.toml`) of the commit it was built with, so hax needs a charon
release of that version. Commits with the same version can still translate
differently, though, so the pin is the commit of the release itself: hax then
runs exactly the pair that the fork tests.

## Invariants

- `charon-pin` and `flake.lock` name the same charon commit.
- That commit is the commit of a charon nightly release with archives for
  Linux x86_64, Linux aarch64 and macOS aarch64. A release of another commit
  with the same charon version usually also works.

## Tests

- The whole test suite, extracted with the pinned charon (on 2026-12-03, the
  outputs did not change).

## Rebase notes

- On a rebase, keep the newer of upstream's pin and this one. Drop this patch
  once upstream's `charon-pin` is at or past the pinned commit; or decide to
  keep the patch and move the pin further if the new aeneas and the
  charon releases are still incompatible.
- To move the pin further, update both files with
  `nix flake lock --override-input charon github:AeneasVerif/charon/<commit>`
  and the `charon-pin` line (see `scripts/update-charon-pin.sh`), then
  re-extract the tests.

## History

- 2026-12-03: added, pinning charon `nightly-2026.12.03` (upstream pins
  `c15e066e`, for which no charon release with a macOS archive exists).
