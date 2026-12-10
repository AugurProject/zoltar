import Inv54CurrentReads
import Inv51Claims

set_option autoImplicit false

namespace Inv54.Current
open Inv51 Inv54.Eligibility

/-- A successful open refund, and the subsequent book extension. The quote is taken
    before settlement; merely setting a settled flag is insufficient evidence. -/
def RefundWitness (terms : Terms) (s : OpenBook) (key : Nat) : Prop :=
  ∃ cut bid amount, History terms empty cut ∧ cut.bids key = some bid ∧
    bid.owner ≠ 0 ∧ cut.settled key = false ∧ quote terms cut key = some amount ∧
    0 < amount ∧ History terms cut s

theorem RefundWitness.extend {terms : Terms} {s t : OpenBook} {key : Nat}
    (witness : RefundWitness terms s key) (later : History terms s t) :
    RefundWitness terms t key := by
  obtain ⟨cut, bid, amount, run, read, owner, fresh, quoted, positive, tail⟩ := witness
  exact ⟨cut, bid, amount, run, read, owner, fresh, quoted, positive, tail.append later⟩

/-- The guarded open calls relevant to pre-finalization claims. Submission resets both
    flags on its fresh key. Refunds require a positive public quote. Claims require
    settlement and write only the claimed flag; they cannot change the book. -/
inductive BeforeFinalization (terms : Terms) : OpenBook → (Nat → Bool) → Prop
  | start : BeforeFinalization terms empty (fun _ => false)
  | submit {s claimed} (prior : BeforeFinalization terms s claimed) (bid : Bid)
      (allowed : Step terms s (s.admit bid)) :
      BeforeFinalization terms (s.admit bid)
        (fun key => if key = s.book.bidCount + 1 then false else claimed key)
  | refund {s claimed} (prior : BeforeFinalization terms s claimed) (key : Nat) (bid : Bid)
      (read : s.bids key = some bid) (owner : bid.owner ≠ 0)
      (fresh : s.settled key = false) (amount : Nat)
      (quoted : quote terms s key = some amount) (positive : 0 < amount) :
      BeforeFinalization terms (s.refund key) claimed
  | claim {s claimed} (prior : BeforeFinalization terms s claimed) (key : Nat)
      (settled : s.settled key = true) (fresh : claimed key = false) :
      BeforeFinalization terms s (mark claimed key)

/-- Every settled or claimed bid carries an actual successful earlier refund.
    No zero-fill premise is assumed. -/
theorem preclaim_provenance {terms : Terms} {s : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) :
    History terms empty s ∧
      ∀ key, s.settled key = true ∨ claimed key = true → RefundWitness terms s key := by
  induction run with
  | start => exact ⟨.refl, by simp [empty]⟩
  | @submit s claimed prior bid allowed ih =>
    obtain ⟨history, witnesses⟩ := ih
    have tail : History terms s (s.admit bid) := .next .refl allowed
    refine ⟨history.append tail, ?_⟩
    intro key marked
    by_cases same : key = s.book.bidCount + 1
    · simp [OpenBook.admit, same] at marked
    · apply RefundWitness.extend (witnesses key ?_) tail
      simpa [OpenBook.admit, same] using marked
  | @refund s claimed prior key bid read owner fresh amount quoted positive ih =>
    obtain ⟨history, witnesses⟩ := ih
    have tail : History terms s (s.refund key) := .next .refl (.refund s key)
    refine ⟨history.append tail, ?_⟩
    intro other marked
    by_cases same : other = key
    · subst other
      exact ⟨s, bid, amount, history, read, owner, fresh, quoted, positive, tail⟩
    · apply RefundWitness.extend (witnesses other ?_) tail
      simpa [OpenBook.refund, same] using marked
  | @claim s claimed prior key settled fresh ih =>
    obtain ⟨history, witnesses⟩ := ih
    refine ⟨history, ?_⟩
    intro other marked
    by_cases same : other = key
    · subst other
      exact witnesses key (Or.inl settled)
    · apply witnesses other
      simpa [mark, same] using marked

/-- A refund certificate excludes this bid at every allowed closing cap and floor,
    even after more admissions. -/
theorem refund_witness_zero {terms : Terms} {s : OpenBook} {key : Nat}
    (witness : RefundWitness terms s key) {bid : Bid} (read : s.bids key = some bid)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    allocation terms s (bid.entry key) cap floor = 0 := by
  obtain ⟨cut, original, amount, run, atCut, owner, fresh, quoted, positive, later⟩ := witness
  have persists := ((later.facts run.reached).2 key original atCut).1
  have same : original = bid := Option.some.inj (persists.symm.trans read)
  subst original
  obtain ⟨actual, evaluated, _, excluded, monotone, _⟩ :=
    Inv54.Eligibility.catalogue run later atCut owner fresh
  have equal : actual = amount := Option.some.inj (evaluated.symm.trans quoted)
  exact monotone (excluded.mp (equal ▸ positive)) cap floor within

/-- The common INV-21/51 start premise, derived from guarded calls and INV-54:
    every bid already claimed at the frozen close has zero final allocation. -/
theorem preclaimed_zero {terms : Terms} {s t : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) (later : History terms s t)
    {key : Nat} {bid : Bid} (read : t.bids key = some bid) (marked : claimed key = true)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    allocation terms t (bid.entry key) cap floor = 0 :=
  refund_witness_zero
    (RefundWitness.extend ((preclaim_provenance run).2 key (Or.inr marked)) later)
    read cap floor within

/-- Frozen `previewBid` fill indexed by the registered bid key. -/
def frozenFill (terms : Terms) (s : OpenBook) (cap floor key : Nat) : Nat :=
  match s.bids key with
  | none => 0
  | some bid => allocation terms s (bid.entry key) cap floor

/-- Discharge INV-51's `Claims.start` premise on the final decoded book. -/
theorem preclaims_start {terms : Terms} {s t : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) (later : History terms s t)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    Claims t.book.root.erase (frozenFill terms t cap floor) claimed (fun _ => 0) := by
  apply Claims.start
  intro entry member marked
  obtain ⟨bid, read, minimum, lots⟩ :=
    (((preclaim_provenance run).1.append later).reached.rows entry.1 entry.2.1 entry.2.2).mp member
  simp only [frozenFill, read]
  exact preclaimed_zero run later read marked cap floor within

/-- The node counters already match at finalization, including bids claimed early. -/
theorem preclaims_match {terms : Terms} {s t : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) (later : History terms s t)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    Matches claimed (frozenFill terms t cap floor) (fun _ => 0) t.book.root.erase := by
  obtain ⟨_, tree, root, _, ordered, _, unique, _, _⟩ :=
    ((preclaim_provenance run).1.append later).reached.tree
  have decoded : t.book.root.erase = tree := by rw [root, (encoded_metadata tree).1]
  apply claims_match _ _ (decoded ▸ ordered) (decoded ▸ unique)
  exact preclaims_start run later cap floor within

end Inv54.Current

#print axioms Inv54.Current.preclaim_provenance
#print axioms Inv54.Current.refund_witness_zero
#print axioms Inv54.Current.preclaimed_zero

#print axioms Inv54.Current.preclaims_start
#print axioms Inv54.Current.preclaims_match

#print axioms Inv54.Current.RefundWitness.extend
