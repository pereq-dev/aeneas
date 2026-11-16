# join-ended-regions

## Summary

In `if let Some(r) = x.get() { v.push(r.clone()) }`, the abstraction introduced
for the output of `x.get()` becomes useless in the `else` branch (its value is
`None`) and is ended by `simplify_dummy_values_useless_abs`, but not in the
`then` branch. The join kept it with markers that the collapse can't eliminate
("Internal error, please file an issue", `InterpReduceCollapse`: markers
remaining after reduce/collapse).

`InterpJoin.join_ctxs_list`: before joining a context, for the joins after a
branching (`Join` abstractions, not loops), we end in each context the
abstractions whose regions were ended in the other one, when they contain no
mutable borrows or loans (ending them gives back nothing, so the missing
synthesis has no effect on the translation).

## Tests

- `tests/src/join-ended-region.rs`.
- openmls `run4.llbc`: fixes 1 of the 10 errors from `InterpReduceCollapse.ml`
  line 1151 (`ConstraintsCapabilities::add_group_context_extensions`). The 9
  others (joins after `for` loops and `?` in `validation.rs`, `treesync/mod.rs`,
  `staged_commit.rs`, `commit_builder.rs`, `creation.rs`) have markers left for
  another reason, not investigated.

## History

- 2026-11-16: created (openmls full extraction).
