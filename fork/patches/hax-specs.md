# hax-specs

## Summary

With `-specs hax`, `hax_lib::requires`/`ensures` annotations become Lean specs
and proof obligations (fork PRs #7, #58, #62). For `f` with a precondition and a
postcondition, Aeneas emits `f.pre`, `f.post`, `f.spec` and an obligation
`f.spec.proof` (tagged `@[step]` by the `step`-style backend). The design is
generic: `src/specs/Spec.ml` is the spec interface, `src/specs/HaxProducer.ml` gathers hax specs (helpers in
`src/utils/HaxAttributes.ml`), `src/extract/ExtractSpec.ml` dispatches the
printing and `src/extract/ExtractHaxSpecs.ml` prints hax specs. Two backends:
`vcgen`-style (`-specs hax`, see `vcgen`) and `step`-style (`-specs hax-step`).

A prepass (`HaxLateSkipFilterPrePass`) removes the items hax marks as
`late_skip` (helper items without a `Uid`); decoration functions (with a `Uid`)
are consumed by the producer.

## Invariants

- Without `-specs`, the output is unchanged and the prepass is a no-op.
- Decoration functions never appear as such; only as `<fn>.pre`/`<fn>.post`.
- Arguments of spec functions are printed with `Extract.extract_App` (#58).
- `f.spec` is `@[reducible]`, like `f.pre` and `f.post`: the obligation states
  `f.spec args`, and `vcgen` only finds the Hoare triple through the definition
  if it is reducible. The Lean test outputs are not type-checked in this
  repository (they need `Hax`); `VcgenRustM.lean` tests a handwritten
  obligation of the same shape instead.
- `@[step]` does not see through `f.spec`, reducible or not: it warns that the
  obligations of `-specs hax-step` are not supported and does not register them.
- Spec and obligation files are emitted only when non-empty; their imports come
  from `Spec.required_imports`.
- With the default `-use-lean-modules`, the hax proof library (`Hax`) must be a
  Lean module: generated files are modules and `public import Hax`.

## Tests

- `tests/src/hax_specs` (expected outputs `tests/lean/HaxSpecs`) and
  `tests/src/hax_specs_step` (same sources, `tests/lean/HaxSpecsStep`): basic
  specs, const and trait generics, `future`, implicit generics, mutually
  recursive functions.
- The `hax-lib` crates are vendored for the nix check (`haxSpecsVendor` in
  `flake.nix`).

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
- 2026-12-22: `vcgen` turns the `mvcgen`-style backend into a `vcgen`-style one;
  its obligations lose `@[spec]`.
