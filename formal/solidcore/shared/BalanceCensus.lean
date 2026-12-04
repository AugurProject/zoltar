import Inv39Balances

namespace Inv39

def census (rows : Balances) (accounts : List Nat) : Nat :=
  (accounts.map fun account => balance account rows).sum

private theorem balance_other (rows : Balances) {excluded account : Nat}
    (distinct : account ≠ excluded) :
    balance account (Inv39.other excluded rows) = balance account rows := by
  simpa [setBalance, balance, distinct, Ne.symm distinct] using balanceSet excluded 0 account rows

theorem census_le_total (accounts : List Nat) (distinct : accounts.Nodup) (rows : Balances) :
    census rows accounts ≤ total rows := by
  induction accounts generalizing rows with
  | nil => simp [census]
  | cons account rest ih =>
    obtain ⟨outside, unique⟩ := List.nodup_cons.mp distinct
    have same : rest.map (fun a => balance a (Inv39.other account rows)) =
        rest.map (fun a => balance a rows) :=
      List.map_congr_left fun a ha => balance_other rows (fun eq => outside (eq ▸ ha))
    have remaining := ih unique (Inv39.other account rows)
    unfold census at remaining
    rw [same] at remaining
    have split := Inv39.splitTotal account rows
    simp only [census, List.map_cons, List.sum_cons]
    omega

end Inv39
