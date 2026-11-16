# assert-false-join

## Summary

`debug_assert!(false)` in a branch (`if let Some(l) = .. { .. } else {
debug_assert!(false); None }`) followed by a join failed with "Internal error,
please file an issue" (`InterpStatements.ml` line 1063, sanity check of
`eval_switch_with_join`: all the branch results must be `Unit`)
(`MlsGroup::stage_applied_proposal_values`, `staged_commit.rs:519`).

Since `assert-concrete`, an assertion on a constant operand evaluates to a
`Panic` *result* (it is not re-evaluated), while a `panic` statement in
symbolic mode stops the evaluation (no context, `panic` node in the symbolic
AST). The `Panic` result then reached the join.

`InterpStatements.eval_statement_raw`: in symbolic mode, an assertion which
always fails is handled like the `panic` statement (no context, `panic` node
after the evaluation of the operand).

## Tests

- `tests/src/assert-false-join.rs` (failed before; `fail panic` in the
  `none` branch).
- openmls (`processing` slice, which contains `staged_commit.rs`):
  `stage_applied_proposal_values` is translated (no other change).

## History

- 2026-11-16: created (openmls full extraction, triage 2).
