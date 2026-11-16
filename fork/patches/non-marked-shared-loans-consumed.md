# non-marked-shared-loans-consumed

## Summary

`InterpReduceCollapse.get_non_marked_shared_loans` (used by
`eliminate_shared_borrow_markers` at the end of a collapse) computes the
shared loans and the loan projectors without markers. It had sanity checks
requiring every loan projector of the context (marked or not) to have no
`consumed` values and no `borrows`; openmls
`CommitBuilder<LoadedPsks, G>::build_internal` (the join after
`needs_welcome || create_group_info`, `commit_builder.rs` 1320) has such a
projector elsewhere in the context, and the join failed with "Internal error"
(`InterpReduceCollapse.ml` line 80).

We now simply ignore the loan projectors which have consumed values or borrows
(and the marked ones, as before).

Soundness: the set is only used to eliminate markers on shared borrows whose
loan is not marked; leaving a projector out of it can only make us eliminate
fewer markers (the collapse may then fail, as before), never more.

## Tests

- No unit test: we couldn't reproduce the context on a small example.
- openmls: `build_internal` gets past `commit_builder.rs` 1320; it now fails
  further, at the join after `if use_ratchet_tree_extension { .. }`
  (`commit_builder.rs` 1327, "Could not match the contexts").

## History

- 2026-11-16: created (openmls full extraction, triage 3 bucket h).
