module
public import Aeneas.Std.WP
public import Mathlib.Order.BoundedOrder.Basic
public import Mathlib.Order.PropInstances
public import Mathlib.Order.Heyting.Basic
public section

/-!
# `Std.WP` and Mathlib's `⊥`/`⊤`

In files that import Mathlib, `⊥` and `⊤` denote `Bot.bot` and `Top.top`, whereas Lean's `Std.WP`
is stated on `Lean.Order.bot` and `Lean.Order.top`. The two are only propositionally equal. The simp
lemmas below normalize the exception postconditions of `RustM` to Lean's constants, which the lemmas
about `RustM.mayFail`/`RustM.mayDiverge` and Lean's own ones are stated on. `Prop` needs no such
lemmas: Lean and Mathlib each have `simp` lemmas that turn their own constants into `False`/`True`.

The left-hand sides name `Bot.bot`/`Top.top`, since `⊥`/`⊤` are ambiguous under `open Lean.Order`.
-/

namespace Aeneas.Std

open _root_.Std.WP Lean.Order

@[simp, grind =, agrind =]
theorem RustM.bot_eq_order_bot : (Bot.bot : RustM.EPosts) = Lean.Order.bot :=
  PartialOrder.rel_antisymm (α := RustM.EPosts)
    ⟨fun _ h => h.elim, fun _ h => h.elim, PartialOrder.rel_refl⟩ (bot_le _)

@[simp, grind =, agrind =]
theorem RustM.top_eq_order_top : (Top.top : RustM.EPosts) = Lean.Order.top :=
  PartialOrder.rel_antisymm (α := RustM.EPosts) (le_top _)
    ⟨fun _ _ => trivial, fun _ _ => trivial, PartialOrder.rel_refl⟩

end Aeneas.Std
