# dyn-lifetime-upcast

## Summary

An unsize cast between two `dyn` types that differ only in their lifetime
bound (`MetaVTableUpcast` with no field path and types equal up to erased
regions), e.g. `&'a (dyn Trait + 'static)` to `&'a (dyn Trait + 'a)`, failed
with "Unsized cast between dynamic traits: unimplemented case" whenever the
cast value is a reference, because the interpreter rejected any value with
borrows. The cast is the identity on the value (same vtable, only lifetimes
change), and for a shared reference copying the borrow unchanged is sound, so
shared references are now accepted. `thiserror` generates this cast in the
derived `Error::source` for `#[source]` / `#[from]` fields. Mutable references
and boxes containing borrows are still rejected. Suitable for upstream.

## Invariants

- Only applies when the vtable path is empty and the source/target types are
  equal after region erasure; the result is the input value.

## Tests

- `tests/src/dyn.rs`: `shorten_dyn_lifetime`, `dyn_some`.

## Notes (openmls)

In openmls these casts only appear in the derived `Error::source` bodies,
which also call `source` on a `&dyn Error` (trait method call through a
vtable, trait ref kind `Dyn`): not supported, and not representable against
the Lean model of `core::error::Error` (no `source` field). The openmls-full
scenario makes `{impl core::error::Error for _}::source` opaque instead.

## History

- 2026-11-16: added (branch `openmls-triage-b`).
