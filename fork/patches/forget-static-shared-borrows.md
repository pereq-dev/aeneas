# forget-static-shared-borrows

## Summary

The `log` macros (`log::debug!(..)` etc.) expand to

    log::__private_api::log(logger, args, level,
        &(target, module_path!(), log::__private_api::loc()), ())

where `loc()` returns a `&'static Location<'static>` (and `Location<'a>`
contains a `&'a str`). The region abstractions created by those calls own the
static region, so they are never ended, and they keep:

- the ended shared loan of the symbolic `Location<'static>` (with a loan
  projector over its nested static borrow), from the call to `loc()`;
- projections of the static shared borrows nested in the
  `&(&str, &'static str, &'static Location<'static>)` argument, from the call
  to `log`.

Those nested borrows made any later join fail ("Nested borrows are not
supported yet" in `destructure_abs`, then "Not implemented" in
`InterpJoin`), i.e., any function with a log call inside, or before, a loop.

Static shared borrows are never given back, so we don't need to track them:

- `eliminate_ended_shared_loans` (called by the context simplification) now
  also drops the ended shared loans of symbolic values whose type only contains
  the static region and no mutable borrows
  (`ended_shared_loan_only_static_borrows`), and the non-empty
  `AProjSharedBorrow` projections of the abstractions which only own the
  static region;
- `destructure_abs` ignores the same values instead of failing.

openmls: removes 33 of the 42 "Nested borrows are not supported yet" errors
(all those coming from `log::*!` calls).

Regression test: `tests/src/loop-static-nested-borrows.rs` (mimics the
expansion of the `log` macros without depending on the `log` crate).
