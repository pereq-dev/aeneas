# match-ended-and-ignored-shared-loans

## Summary

The context matcher (`InterpMatchCtxs.MakeMatcher.match_tavalues`, used for
the loop fixed-point checks and for `match_ctx_with_target`, which also
handles the joins after a branching) raised the recoverable "Unreachable" on
two kinds of loans found in region abstractions:

- `AEndedSharedLoan`: a function-call abstraction which stays in the context
  after its output (a shared borrow) was used then dropped. Typical case:
  `let mut it = v.iter(); if let Some(x) = it.next() { .. } else { return ..; }`
  followed by `for x in it { .. }`: the abstraction of the first `next` (with an
  ended shared loan and an ended ignored mutable borrow) is in both contexts of
  the loop match, which failed with "Could not match the contexts"
  (`InterpJoin` line 1635). We now match the shared value and the child of the
  ended loans, if the shared values don't contain borrows (otherwise we still
  fail, recoverably).
- `AIgnoredSharedLoan`: present with nested borrows, e.g. in the abstraction of
  the outer region of a call returning `Option<(&'a &'b T, usize)>`
  (`find_map` with a closure returning a `&&EncryptionKeyPair`). We now match
  the children (the comment said those are filtered when destructuring the
  abstractions, which is not the case in the matcher used by
  `match_ctx_with_target`).

Soundness: the matched values are rebuilt with the same constructors from the
matched sub-values (as for the non-ended loans); the ended loans carry no
given-back value and their shared values have no borrows, so no mapping
involving borrows/loans is introduced beyond what the sub-matches register.

## Tests

- `tests/src/loop-after-iter-next.rs` (`next` then a loop over the rest of the
  iterator, plain and zipped with a chained iterator: the shape of openmls
  `export_ratchet_tree`).
- openmls run-6 LLBC: `TreeSync::export_ratchet_tree` (treesync/mod.rs 824),
  `treesync::diff::export_ratchet_tree` (diff.rs 996) and
  `TreeSyncDiff::decryption_key` (diff.rs 882, the ignored shared loans; no
  small reproducer found) now translate.

## History

- 2026-11-16: created (openmls full extraction, triage 3, agent g).
