# recoverable-join-failures

## Summary

Joins after a branching are *recoverable* (`Config.recover_joins`): when they
fail on an unsupported case, we don't join and duplicate the code after the
branching instead. Several failures were however not recoverable:

- `InterpJoin.match_ctx_with_target`: "Could not match the contexts" (line
  1621), now `craise_recover` (the loops call it with `~recoverable:false`, so
  only the joins after a branching are affected);
- `InterpMatchCtxs.compute_abs_borrows_loans_maps`, during the collapse of a
  joined context: an ended shared loan whose value contains loans/borrows
  ("Not implemented yet", line 201), and a concrete borrow in a shared value or
  in a projection of shared borrows (`AsbBorrow`, "Internal error", line 230).
  `compute_abs_borrows_loans_maps` and the reduce/collapse functions down from
  `collapse_ctx` now take an optional `?recoverable` (default `false`).

As the duplicated code may itself contain failing joins, recovering from all of
them can make the symbolic execution exponential (observed on openmls
`SecretTree::initialize_sender_ratchets` without the source patch). We bound
the number of recovered joins per function (`-max-recovered-joins`, default 16,
counter in domain-local storage, reset in `evaluate_function_symbolic`); after
it, failed joins are reported as errors as before.

Soundness: recovering only duplicates the code after the branching (each branch
is evaluated with its own context), which is what we do when we don't join.

## Tests

- No new unit test (the failures need large contexts; see the openmls
  functions).
- openmls: `PublicGroupDiff::compute_path` (`compute_path.rs` 101, error from
  `InterpMatchCtxs.ml` line 230) now translates.

## History

- 2026-11-16: created (openmls full extraction, triage 2).
