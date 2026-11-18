# hax-specs

## Summary

With `-specs hax`, `hax_lib::requires`/`ensures` annotations become Lean specs
and proof obligations (fork PRs #7, #58, #62). For `f` with a precondition and a
postcondition, Aeneas emits `f.pre`, `f.post`, `f.spec` and an obligation
`f.spec.proof`. The design is generic: `src/specs/Spec.ml` is the spec
interface, `src/specs/HaxProducer.ml` gathers hax specs (helpers in
`src/utils/HaxAttributes.ml`), `src/extract/ExtractSpec.ml` dispatches the
printing and `src/extract/ExtractHaxSpecs.ml` prints hax specs. `f.spec` is an
`mvcgen`-style Hoare triple (files that use specs `open Std.Do`); the
`step`-style backend (`-specs hax-step`) was removed (fork PR #76).

A prepass (`HaxLateSkipFilterPrePass`) removes the items hax marks as
`late_skip` (helper items without a `Uid`); decoration functions (with a `Uid`)
are consumed by the producer.

## Invariants

- Without `-specs`, the output is unchanged and the prepass is a no-op.
- Decoration functions never appear as such; only as `<fn>.pre`/`<fn>.post`.
- Arguments of spec functions are printed with `Extract.extract_App` (#58).
- `f.spec` is `@[reducible]`, like `f.pre` and `f.post`: the obligation states
  `f.spec args`, and the `spec` attribute only accepts it if it sees the Hoare
  triple through the definition. The Lean test outputs are not type-checked in
  this repository (they need `Hax`), so this is not caught by the tests.
- Specs and obligations pass every input of the function, in order: unit
  inputs, which are extracted as `_` binders, are passed as `()` (#79).
- The trait clauses of the conditions of a trait method differ from the
  method's: the clauses of the method's own generics come first, and the
  where-clauses of the trait are separate clauses. Each clause of a condition
  is instantiated with the matching trait ref of the method or one of its
  transitive parent clauses (`cond_generics`, #80): hax-lib (up to 0.5.0) adds
  the supertraits of the trait as bounds of the conditions. Not supported: a
  supertrait with associated types, which Charon turns into type parameters of
  the conditions that the method does not have (an error).
- The names `<fn>.pre`, `<fn>.post`, `<fn>.spec` and `<fn>.spec.proof` derive
  from the registered name of `<fn>` (the conditions of a default method
  `<Trait>.<m>.default` are `<Trait>.<m>.pre`/`.post`). They are registered
  (`ExtractSpec.register_names`: the conditions under their function ids, the
  spec and the obligation under `SpecId`/`ProofObligationId`) after the crate
  items, so a clash with an item of the crate, or between the names generated
  for two functions with the same registered name, is an error (#82). Such a
  clash is fatal even without `-abort-on-error`: all the clashes are
  reported, then the extraction stops before writing any file
  (`ExtractSpec.Name_clash`), since Lean would reject the duplicate
  definitions.
- Obligations are plain theorems, not `@[spec]` lemmas: users register the
  specs they prove.
- Spec and obligation files are emitted only when non-empty; their imports come
  from `Spec.required_imports`.
- With the default `-use-lean-modules`, the hax proof library (`Hax`) must be a
  Lean module: generated files are modules and `public import Hax`.

## Tests

- `tests/src/hax_specs` (expected outputs `tests/lean/HaxSpecs`): basic specs,
  const and trait generics, `future`, implicit generics, mutually recursive
  functions, unit arguments (#79), trait clauses of conditions and
  supertraits (direct, transitive and generic, #80), items whose names look
  like generated ones without clashing (#82). The test crate uses `hax-lib`
  0.4.2.
- `tests/src/hax_specs_supertrait_assoc` (known failure): a supertrait with an
  associated type.
- `tests/src/hax_specs_clash_pre` and `tests/src/hax_specs_clash_spec`
  (known failures, expected outputs `tests/src/hax_specs_clash_*.lean.out`):
  an item `foo::pre` (resp. `foo::spec`) clashes with the precondition (resp.
  the spec) of a contracted `foo`, which is an error (#82). The test runner
  passes `-abort-on-error`, so Aeneas stops at the first error: one crate per
  clash. They have the same dependencies as `hax_specs`.
- The `hax-lib` crates are vendored for the nix check (`haxSpecsVendor` in
  `flake.nix`, shared by the `hax_specs*` crates).

## Rebase notes

- The patch ends with a commit that contains only the regenerated test outputs
  `tests/lean/HaxSpecs` and `tests/lean/HaxSpecsStep`; every hand-written
  change goes into the commits before it. Never resolve conflicts in that
  commit: drop it and regenerate it on the new base with
  `make test-hax_specs test-hax_specs_step` (also part of `make test`), then
  commit exactly the changes to those two directories.
- Re-extract `test-hax_specs` and `test-hax_specs_step` one after the other:
  the two tests share one crate, and parallel cargo runs can collide while
  unpacking the same downloaded dependency ("File exists").

## History

- 2026-10-07: bootstrapped from fork PRs #7, #58, #62; ported to upstream's
  removal of LLBC builtin functions (#1320) and module-system output (#1230).
- 2026-10-20: ported to the removal of `replace_static` (#1438) and the
  promoted-constant pre-passes (#1404); the late-skip filter keeps its place
  after `filter_type_aliases`.
- 2026-11-16: `f.spec` is emitted `@[reducible]`, so that the `@[spec]`
  obligations type-check.
- 2026-12-02: extension commits folded; ported to upstream's hash-based
  decl-id maps (#1474): `IdGen` is `OrdIdGen`, the producer's sets and maps
  are `TreeSet`/`TreeMap`, and the spec printer rebuilds `trans_funs` to add
  the pre/postconditions.
- 2026-10-23: the `step`-style backend (`-specs hax-step`, its test
  `tests/src/hax_specs_step` and the `@[spec]` attribute on obligations) removed
  (fork PR #76).
- 2026-10-23: unit arguments are kept in specs and obligations (fork PR #79).
- 2026-10-23: the trait clauses of the conditions of trait methods are matched
  with the method's, supertrait clauses through parent clauses (fork PR #80).
- 2026-10-23: the names generated for specs are registered, and clashes are
  errors (fork PR #82).
