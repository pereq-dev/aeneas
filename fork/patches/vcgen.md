# vcgen

## Summary

Replaces the `mvcgen` support of the Lean backend with support for `vcgen`,
the tactic on Lean's `Std.WP` program logic. Lean v4.36.0 deprecates `mvcgen`
and `Std.Do`. The fork diverges from upstream here, which keeps `mvcgen`.
Supersedes `mvcgen-result-specs`.

- `RustM` has a `Std.WP` interpretation (`RustM.instWP`, `RustM.instWPMonad`
  in `Std/WP.lean`) instead of the `Std.Do` one. The exception postcondition
  `RustM.EPosts` has a slot for failure and one for divergence, read by
  `RustM.mayFail e E` and `RustM.mayDiverge E`.
- `@[step]` generates `T.vcgen_spec` instead of `T.mvcgen_spec`, through
  `spec_to_vcgen`, `dspec_to_vcgen` and `partialSpec_to_vcgen`. The registry
  field `SpecInfo.to_mvcgen` is now `to_vcgen`.
- `@[spec]` lemmas for `RustM.ok`, `RustM.fail`, `RustM.div`, `Std.bind`,
  `uncurry` and `loop`. The lemmas relating triples to `ok`
  (`triple_iff_exists_ok`, …) keep their names, restated on `Std.WP`.
- The postfix notations `x ⦃ r => Q r ⦄` and `x ⦃ Q ⦄` need
  `open Aeneas.WP.Notations`; upstream activates them with `open Aeneas`, where
  they clash with Lean's triples `⦃ P ⦄ x ⦃ Q ⦄`. Files generated with
  `-specs hax-step` open the namespace.
- `Std/WPMathlib.lean` normalizes Mathlib's `⊥`/`⊤` to `Lean.Order.bot` and
  `Lean.Order.top`, which `Std.WP` is stated on.
- `-specs hax` (`Config.Vcgen`, formerly `Mvcgen`) emits
  `⦃ True ⦄ f args ⦃ fun res => … ⦄` and obligations without an attribute.

## Invariants

- No `mvcgen`, `Std.Do` or `PostCond` in `backends/lean` and `src`.
- `@[spec]` lemmas and generated `vcgen_spec`s conclude with a triple
  `⦃ P ⦄ x ⦃ Q; E ⦄`, not with `P ⊑ wp x Q E`: the `⊑` notation needs
  `open Lean.Order`, which makes `⊤` ambiguous with Mathlib's, and is printed as
  `Lean.Order.PartialOrder.rel` otherwise.
- Generated `vcgen_spec`s of `spec` theorems leave the exception postcondition
  `E` a parameter, so that `vcgen` generates no condition for it.
- Everything in `Std/WP.lean` is stated with `Lean.Order.bot`/`top` spelled out.
- No file has the postfix notation and Lean's triples active at the same time:
  the postfix parser takes the postcondition of `⦃ P ⦄ x ⦃ Q ⦄`, which then fails
  to parse. Files that need both open `Aeneas.WP.Notations` in a section, or with
  `open … in`.
- `open` commands write `Aeneas.Std.WP`, not `WP`: with the namespace `Aeneas.WP`,
  the short form is ambiguous, which a linter reports.
- The state and result types of `loop_spec` share one universe: `vcgen` cannot
  apply the lemma at `Type (max u v)`.
- Files name the namespace of Lean's triples `_root_.Std.WP`: with
  `Aeneas.Std` open, `Std.WP` also refers to `Aeneas.Std.WP`.
- Obligations of `-specs hax` have no `@[spec]`: Lean rejects it for contracts
  with a precondition, and callers unfold a contracted function or state their
  own spec for it.

## Tests

In `backends/lean/Aeneas/Tactic/Step/Tests`:

- `VcgenSpec.lean`: the specs that `@[step]` generates from `spec` and `dspec`
  lemmas, and total correctness of library operations. Replaces upstream's
  `MvcgenSpec.lean`, whose examples it contains;
- `VcgenRustM.lean`: the exception slots at `⊥` and `⊤`, the handwritten specs
  for `ok`, `fail`, `div`, `Std.bind` and `loop`, also in higher universes,
  failing branches, an obligation in the shape that `-specs hax` emits;
- `TripleNotation.lean`: Lean's triples parse and print under `open Aeneas`, the
  postfix notation under `open Aeneas.WP.Notations`; Mathlib's `⊥`/`⊤`;
- `SpecPartial.lean`, `PartialSpecLibrary.lean`: see `partial-spec` and
  `partial-spec-library`.

`tests/lean/HaxSpecs` and `tests/lean/HaxSpecsStep` hold the extraction of hax
contracts. They import `Hax`, so they are not type-checked here.

## Rebase notes

- Never resolve a conflict in favour of upstream's `mvcgen` code: port the
  upstream change to `vcgen` instead. This includes new files that use
  `mvcgen`, and new `SpecInfo`s with a `to_mvcgen` field.
- New upstream files that use the postfix notation need
  `open Aeneas.WP.Notations`. Without it, they fail to parse at the `⦃`.
- `tests/lean/HaxSpecs` and `tests/lean/HaxSpecsStep` are regenerated with
  `make test-hax_specs test-hax_specs_step`, as described in `hax-specs`.
- hax's `main` relies on the `mvcgen` support. Until hax switches to `vcgen`,
  the `hax main` workflow (see `hax-main-ci`) fails on pushes to `dev` and in
  the nightly run. The pull request of this patch tests against hax's `vcgen`
  branch.

## History

- 2026-12-22: added.
