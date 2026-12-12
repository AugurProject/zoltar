import Routes

namespace Inv46Committed
open Inv46

def source : Book := ⟨10 * scale, 9, 0, root.target⟩

def cursor : ChildFunding.Cursor :=
  ⟨⟨1, fun _ => source.cash, fun _ => source.units, fun _ => 0, fun _ => source.target⟩, 1⟩

def equalTime : FeeWindow := ⟨true, 20, 20, 8, 8⟩

def zeroHolding : FeeWindow := ⟨true, 20, 21, 8, 8⟩

example : Accrual zeroHolding source [(0, charge source 0)] (charge source 0) :=
  .charged _ (by unfold FeeWindow.charging; decide) (by decide) (by decide) (by decide) (by decide)

example : charge { source with cash := 11, carry := 17 } 0 =
    { source with cash := 11, carry := 17 } :=
  charge_zero _ (by decide)

example : (charge { source with cash := 11, carry := 17 } source.units).target = source.target := rfl

example : release source source.units false = root := release_all _ _

example : matured 21 20 2 (word - 3) = 5 := by decide

example : matured 20 20 2 (word - 3) = 0 := by decide

theorem noReservation (mode : Bool) : Freeze mode source [(0, source), (0, source)] source 0 :=
  .run (.skipped (w := equalTime) _ (by unfold FeeWindow.charging; decide)) 20 0 0 0 (by decide) (by decide) 0 (by decide) (by decide)

example :
    let child := cursor.child 0 0
    child.book.requiredCash = source.requiredCash := by
  -- The actual zero-funded fork keeps the raw target after sealing.
  dsimp only
  have checkpoint : Checkpoint source [] source := .skipped _
  have fresh : ChildFunding.UntouchedCarry cursor.store := by intro id beyond; rfl
  have result := seal_then_child (source := cursor) (parent := 0) (auction := 0)
    checkpoint (noReservation false) rfl ⟨by decide, Or.inl rfl⟩ (by unfold Book.runoff; decide) fresh
  exact result.2.2.1

example :
    let post := cursor.repair.book
    Route source [(0, source), (0, source), (0, post)] post := by
  exact .repair cursor 1 (.skipped _) (noReservation true) (.skipped _)
    (fun _ => ⟨rfl, rfl⟩) (by decide) (by decide) (.skipped _)

example :
    let partlyFunded := (cursor.child 4 5).book
    AtTarget source.units source.requiredCash partlyFunded ∧ partlyFunded.runoff := by
  have fresh : ChildFunding.UntouchedCarry cursor.store := by intro id beyond; rfl
  change AtTarget _ _ (cursor.child 4 5).book ∧ (cursor.child 4 5).book.runoff
  rw [child_book _ _ _ fresh]
  exact ⟨⟨rfl, rfl, rfl, by decide⟩, by unfold Book.runoff; decide⟩

example : cursor.repair.book.cash = source.requiredCash ∧
    (cursor.repair.child 10 0).book.target = ⟨10 * scale, source.units⟩ ∧
    (cursor.repair.child 10 0).book.requiredCash = source.requiredCash := by
  have under : ChildFunding.runoff cursor.store cursor.id := by decide
  obtain ⟨cash, funded⟩ := ChildFunding.repair_exact cursor.store cursor.id under
  have fresh : ChildFunding.UntouchedCarry cursor.repair.store := by intro id beyond; rfl
  have result := ChildFunding.funded_child cursor.repair.store cursor.id 10 0 fresh (by decide) funded
  exact ⟨cash, result.1, result.2.2.trans cash⟩

example : Freeze false source [(0, source), (source.units, root)] root source.units := by
  exact .run (.skipped (w := equalTime) _ (by unfold FeeWindow.charging; decide))
    21 20 source.units 0 (by decide) (by decide) source.units (by decide) (by decide)

example : cursor.repair.book.cash = source.requiredCash := by
  have before : Checkpoint source [] source := .skipped _
  have after : Checkpoint cursor.repair.book [] cursor.repair.book := .skipped _
  have recheck : Checkpoint source [] cursor.book := .skipped _
  obtain ⟨_, readEq, postSame⟩ := repair_same_units
    before (noReservation true) after (fun _ => rfl) recheck rfl rfl (by decide)
  have exactCash := (repair_post (cursor := cursor) after postSame (by decide) (by decide)).2
  exact exactCash.trans (congrArg Book.requiredCash readEq)

end Inv46Committed
