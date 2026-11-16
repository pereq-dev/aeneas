# join-shared-region-cont

## Summary

When joining a symbolic value with another value (`MakeJoinMatcher`,
`no_loans_no_bottoms_to_symbolic_value_with_borrows`) we introduce one region
abstraction per region of the (refreshed) type. The continuation of each
abstraction took inputs/outputs (loan/borrow projectors) as soon as the *type*
contained mutable borrows, even when the region of the abstraction only
appears in shared borrows. With `Result<CommitBuilder<'a, _, &'b mut MlsGroup>, E>`
(where `'a` only appears in a `PhantomData<&'a ()>`), the abstraction for
`'a` got a continuation taking a left-marked loan projector as input; after
the reduce merged it with the abstraction of the loop (whose continuation has
no outputs for a shared region), nothing bound this input and the collapse
failed with "Internal error" (markers remaining,
`InterpReduceCollapse.ml` line 1285).

We now only introduce inputs/outputs if the region of the abstraction projects
mutable borrows (`ty_has_mut_borrow_for_region_in_set`), like the similar code
in `InterpJoin` already does. Otherwise the continuation is `() := ()`.

Soundness: projections of shared borrows give nothing back; this is the same
continuation as the one we generate when the type has no mutable borrows at
all.

## Tests

- `tests/src/join-shared-region-cont.rs` (a `PhantomData<&'a ()>` and a
  `&'a u32` field).
- openmls: `CommitBuilder::propose_psks` (`commit_builder.rs` 375) now
  translates.

## History

- 2026-11-16: created (openmls full extraction, triage 3 bucket h).
