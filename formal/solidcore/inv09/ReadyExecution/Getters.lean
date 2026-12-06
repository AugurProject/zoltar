import ReadyRead

namespace Inv09.ReadyExecution

open Mutation

/-- Construct the cursor run from the final cache representation. The bound
covers the exact accumulator expression for the selected branch. -/
private theorem cursor_executes {read cursor tree} (rep : Represents read cursor tree)
    (price : Nat) (mode : Bool) (acc : Nat)
    (fits : acc + tree.eligibleAmount price mode < Word.limit) :
    ∃ fuel, cursorQuery read price mode fuel cursor acc =
      some (acc + tree.eligibleAmount price mode) := by
  induction rep generalizing acc with
  | @leaf id leaf nonzero _ _ _ low high weights =>
    refine ⟨1, ?_⟩
    cases mode <;> by_cases zero : leaf.weight true = 0 <;>
      by_cases accept : price ≤ leaf.price <;>
      simp_all [cursorQuery, Tree.eligibleAmount, Tree.weight, Tree.minPrice, Tree.maxPrice,
        Word.add, Nat.lt_of_not_ge, Nat.not_le_of_lt]
  | @branch id li ri left right nz lk rk low high weights lrep rrep lih rih =>
    let t := Tree.branch left right
    have prune : (mode && t.weight true == 0) = (mode && t.weight mode == 0) := by
      cases mode <;> rfl
    change acc + t.eligibleAmount price mode < Word.limit at fits
    have run (fuel : Nat) :
        cursorQuery read price mode (fuel + 1) id acc =
          (if mode && t.weight mode == 0 then some acc
           else if price ≤ left.minPrice then Word.add acc (t.weight mode)
           else if right.maxPrice < price then some acc
           else if right.minPrice < price then cursorQuery read price mode fuel ri acc
           else do
             let sum ← Word.add acc (right.weight mode)
             cursorQuery read price mode fuel li sum) := by
      simp only [cursorQuery, nz, ite_false, weights, prune, low, high, rk, rrep.min_read,
        lk, rrep.weight_read, t]
    simp only [t, Tree.eligibleAmount, Tree.minPrice, Tree.maxPrice] at fits ⊢
    by_cases zero : (mode && t.weight mode == 0) = true
    · exact ⟨1, by rw [run 0]; simp [t, zero]⟩
    by_cases accept : price ≤ left.minPrice
    · have bounded : acc + t.weight mode < Word.limit := by simpa [t, zero, accept] using fits
      exact ⟨1, by rw [run 0]; simp [t, zero, accept, Word.add, bounded]⟩
    by_cases reject : right.maxPrice < price
    · exact ⟨1, by rw [run 0]; simp [t, zero, accept, reject]⟩
    by_cases goRight : right.minPrice < price
    · obtain ⟨fuel, readRight⟩ := rih acc (by simpa [t, zero, accept, reject, goRight] using fits)
      exact ⟨fuel + 1, by rw [run]; simp [t, zero, accept, reject, goRight, readRight]⟩
    · have bounded : acc + right.weight mode + left.eligibleAmount price mode < Word.limit := by
        simpa [t, zero, accept, reject, goRight, Nat.add_assoc] using fits
      obtain ⟨fuel, readLeft⟩ := lih _ bounded
      have addFits : acc + right.weight mode < Word.limit := by omega
      exact ⟨fuel + 1, by rw [run]; simp [t, zero, accept, reject, goRight,
        Word.add, addFits, readLeft, Nat.add_assoc]⟩

private theorem root_executes {words cursor root} (rep : RepresentsRoot words cursor root)
    (price : Nat) (mode : Bool) (fits : rootEligible price mode root < Word.limit) :
    ∃ fuel, cursorQuery words price mode fuel cursor 0 = some (rootEligible price mode root) := by
  cases root with
  | none => exact ⟨1, by simp [cursorQuery, (show cursor = 0 from rep), rootEligible]⟩
  | some tree => simpa [rootEligible] using cursor_executes rep price mode 0 (by simpa using! fits)

def eligibility (s : Catalogue.Snapshot) (price : Nat) (mixed : Bool) : Nat :=
  rootEligible price false s.roots.active + rootEligible price mixed s.roots.current +
    rootEligible price mixed s.roots.next

/-- Both Solidity eligibility getters execute at the restored roots whenever
the checked cohort total fits. The returned word is fixed by the cursor runs. -/
theorem eligibility_read (s : Catalogue.Snapshot) (price : Nat) (mixed : Bool)
    (fits : eligibility s price mixed < Word.limit) :
    Nonempty (Catalogue.Query s price mixed (eligibility s price mixed)) := by
  let a := rootEligible price false s.roots.active
  let c := rootEligible price mixed s.roots.current
  let n := rootEligible price mixed s.roots.next
  change a + c + n < Word.limit at fits
  obtain ⟨af, ar⟩ := root_executes s.active price false (by change a < Word.limit; omega)
  obtain ⟨cf, cr⟩ := root_executes s.current price mixed (by change c < Word.limit; omega)
  obtain ⟨nf, nr⟩ := root_executes s.next price mixed (by change n < Word.limit; omega)
  exact ⟨⟨a, c, n, a + c, af, cf, nf, ar, cr, nr,
    by simp [Word.add, show a + c < Word.limit by omega], by exact ite_eq_left fits⟩⟩

end Inv09.ReadyExecution
