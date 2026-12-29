module
import Aeneas.Std.Scalar
import Aeneas.Tactic.Step

/-!
# Tests: `vcgen` on `RustM`

The interpretation of `RustM` in `Std.WP`, with its exception postconditions `⊥` (total
correctness, the default) and `⊤` (partial correctness), and the handwritten `@[spec]` lemmas for
`ok`, `fail`, `div`, `Std.bind` and `loop`.
-/

namespace Aeneas.Step.VcgenRustMTests

open Aeneas Aeneas.Std RustM Aeneas.Std.WP
open _root_.Std.WP

set_option experimental.vcgen true

/- ## `ok` and `fail`

`vcgen` proves triples; that a triple does not hold is proved from the weakest precondition. -/

example : ⦃ True ⦄ (ok 3 : RustM Nat) ⦃ fun r => r = 3 ⦄ := by
  vcgen

example : ⦃ True ⦄ (fail .panic : RustM Nat) ⦃ fun r => r = 3; ⊤ ⦄ := by
  vcgen
  simp

example : ¬ ⦃ True ⦄ (fail .panic : RustM Nat) ⦃ fun r => r = 3 ⦄ := by
  simp [RustM.triple_iff_wp]

/- ## Exception postconditions -/

example (e : Error) : ¬ mayFail e (Lean.Order.bot : RustM.EPosts) := by simp
example : ¬ mayDiverge (Lean.Order.bot : RustM.EPosts) := by simp
example (e : Error) : mayFail e (Lean.Order.top : RustM.EPosts) := by simp
example : mayDiverge (Lean.Order.top : RustM.EPosts) := by simp

example (e : Error) : ¬ mayFail e (Lean.Order.bot : RustM.EPosts) := by agrind
example : mayDiverge (Lean.Order.top : RustM.EPosts) := by agrind

example (P : Error → Prop) (D : Prop) (h : P .panic) :
    ⦃ True ⦄ (fail .panic : RustM Nat) ⦃ fun _ => False; estack⟨P, fun _ => D⟩ ⦄ := by
  vcgen
  exact h

example (P : Error → Prop) (D : Prop) (h : D) :
    ⦃ True ⦄ (div : RustM Nat) ⦃ fun _ => False; estack⟨P, fun _ => D⟩ ⦄ := by
  vcgen
  exact h

/-- Partial correctness allows divergence, total correctness does not. -/
example : ⦃ True ⦄ (div : RustM Nat) ⦃ fun _ => False; ⊤ ⦄ := by
  vcgen
  simp

example : ¬ ⦃ True ⦄ (div : RustM Nat) ⦃ fun _ => True ⦄ := by
  simp [RustM.triple_iff_wp]

/- ## `Std.bind`, which translated `do` blocks use, across universes too -/

example (x y : U32) (h : x.val + y.val ≤ U32.max) :
    ⦃ True ⦄ (Std.bind (x + y) fun z => ok z.val) ⦃ fun r => r = x.val + y.val ⦄ := by
  vcgen <;> simp_all
  scalar_tac

example (x : U32) : ⦃ True ⦄ (Std.bind (ok x) fun _ => ok Nat) ⦃ fun r => r = Nat ⦄ := by
  vcgen

/- ## Branches that fail -/

example (c : Prop) [Decidable c] (hc : c) :
    ⦃ True ⦄ (if c then RustM.ok 1 else RustM.fail .panic) ⦃ fun r => r = 1 ⦄ := by
  vcgen
  contradiction

example (c : Prop) [Decidable c] :
    ⦃ True ⦄ (if c then RustM.ok 1 else RustM.fail .panic) ⦃ fun r => r = 1; ⊤ ⦄ := by
  vcgen
  simp

/-- A contradictory context. -/
example (x : U32) (h : x.val < 3) (h' : 5 < x.val) :
    ⦃ True ⦄ (x + x) ⦃ fun _ => False ⦄ := by
  vcgen

/- ## Loops -/

def countUp (n : U32) : RustM U32 :=
  loop (fun i => if i < n then do let j ← i + 1#u32; ok (.cont j) else ok (.done i)) 0#u32

/-- `vcgen` takes the loop specification with its invariant and measure. -/
example (n : U32) : ⦃ True ⦄ countUp n ⦃ fun r => r = n ⦄ := by
  vcgen [countUp, loop_spec (fun i : U32 => i.val ≤ n.val) (· < ·) (fun i => n.val - i.val)
    Nat.lt_wfRel.wf]
  all_goals try simp only [RustM.mayFail_bot, RustM.mayDiverge_bot, or_false]
  all_goals scalar_tac

def countdown (n : Nat) : RustM Nat :=
  loop (fun i => if i = 0 then ok (.done 0) else ok (.cont (i - 1))) n

/-- Partial correctness needs no measure. -/
example (n : Nat) : ⦃ True ⦄ countdown n ⦃ fun r => r = 0; ⊤ ⦄ := by
  vcgen [countdown, loop_spec (fun _ => True) (fun (_ _ : Nat) => False) id
    ⟨fun _ => ⟨_, fun _ h => h.elim⟩⟩]
  simp

/- ## Triples and `ok` -/

example (x y : U8) (h : x.val + y.val ≤ U8.max) :
    ∃ z, x + y = ok z ∧ z.val = x.val + y.val := by
  apply triple_iff_exists_ok.1
  vcgen
  · assumption
  · simp; scalar_tac

/- ## Universe polymorphism

The specs also apply to programs whose values live in a higher universe (here `Type 1`), like the
generic code that Aeneas extracts. -/

example : ⦃ True ⦄ (ok Nat : RustM Type) ⦃ fun r => r = Nat ⦄ := by
  vcgen

example : ⦃ True ⦄ (fail .panic : RustM Type) ⦃ fun r => r = Nat; ⊤ ⦄ := by
  vcgen
  simp

example (x : RustM Type) (h : x = ok Nat) : ⦃ True ⦄ x ⦃ fun r => r = Nat ⦄ := by
  vcgen [h]

def countdownULift (n : ULift.{1} Nat) : RustM (ULift.{1} Nat) :=
  loop (fun i => if i.down = 0 then ok (.done ⟨0⟩) else ok (.cont ⟨i.down - 1⟩)) n

example (n : ULift.{1} Nat) : ⦃ True ⦄ countdownULift n ⦃ fun r => r.down = 0 ⦄ := by
  -- The type annotation fixes the universe of `ULift.down`, which `vcgen` cannot infer.
  vcgen [countdownULift,
    loop_spec (fun _ : ULift.{1} Nat => True) (· < ·) ULift.down Nat.lt_wfRel.wf]
  exact .inl (by dsimp only; omega)

/- ## Obligations in the shape that the extraction emits with `-specs hax`

`vcgen` must find the triple behind `incr.spec`, which works only if it is `@[reducible]`. -/

def incr (x : U32) : RustM U32 := x + 1#u32

@[reducible] def incr.spec (x : U32) : Prop :=
  x.val < 5 → ⦃ True ⦄ incr x ⦃ fun res => res.val = x.val + 1 ⦄

theorem incr.spec.proof (x : U32) : incr.spec x := by
  vcgen [incr]
  all_goals try simp only [RustM.mayFail_bot]
  all_goals scalar_tac

end Aeneas.Step.VcgenRustMTests
