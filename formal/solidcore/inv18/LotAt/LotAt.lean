import Inv54BidPrefix

set_option autoImplicit false

namespace Inv18.LotAt
open Inv51 Inv51.Storage Inv54
open Inv54.BidPrefix (Represents rootId leftId rightId rawLots add256 add256_exact)

/-- Checked uint256 subtraction on decoded unsigned operands. -/
def sub256 (a b : Nat) : Option Nat :=
  if b ≤ a then some (a - b) else none

theorem sub256_exact (a b : Word) (result : Nat)
    (success : sub256 a.toNat b.toNat = some result) :
    result = (a - b).toNat ∧ result < 2^256 := by
  unfold sub256 at success
  split at success
  · rename_i fits
    have same := Option.some.inj success
    rw [← same, BitVec.toNat_sub_of_le fits]
    exact ⟨rfl, Nat.lt_of_le_of_lt (Nat.sub_le ..) a.isLt⟩
  · cases success

/-- One fuel unit per visit, including the visit that returns. The right branch
    repeats the source's checked addition before subtracting. -/
def run (base : MappingBase) (memory : Memory) : Nat → Id → Nat → Option Word
  | 0, _, _ => none
  | fuel + 1, id, ordinal =>
    if id = 0 then none
    else
      let left := leftId base memory id
      let before := rawLots base memory left
      if ordinal ≤ before then run base memory fuel left ordinal
      else
        (add256 before (bidWeight base memory id)).bind fun through =>
          if ordinal ≤ through then some (id.zeroExtend 256)
          else
            (add256 before (bidWeight base memory id)).bind fun repeated =>
              (sub256 ordinal repeated).bind fun rest =>
                run base memory fuel (rightId base memory id) rest

/-- Linear reference lookup over the sorted list, for positive ordinals. -/
def select (ordinal : Nat) : List Entry → Option Entry
  | [] => none
  | bid :: tail =>
    if ordinal ≤ bid.2.2 then some bid else select (ordinal - bid.2.2) tail

private theorem demand_append (a b : List Entry) :
    demand (a ++ b) = demand a + demand b := by
  simp [demand]

theorem demand_entries (t : Tree) : demand t.entries = t.weight := by
  induction t with
  | empty => rfl
  | node i p n l r hl hr =>
    rw [Tree.entries, demand_append, demand_append, hl, hr]
    rfl

private theorem select_append (a b : List Entry) (ordinal : Nat) (positive : 0 < ordinal) :
    select ordinal (a ++ b) =
      if ordinal ≤ demand a then select ordinal a else select (ordinal - demand a) b := by
  induction a generalizing ordinal with
  | nil =>
    simp [demand, show ¬ ordinal ≤ 0 by omega]
  | cons bid tail ih =>
    have total : demand (bid :: tail) = bid.2.2 + demand tail := rfl
    simp only [List.cons_append, select, total]
    by_cases own : ordinal ≤ bid.2.2
    · simp [own, show ordinal ≤ bid.2.2 + demand tail by omega]
    · rw [ite_eq_right own, ih _ (by omega), ite_eq_right own]
      by_cases inside : ordinal ≤ bid.2.2 + demand tail
      · simp [inside, show ordinal - bid.2.2 ≤ demand tail by omega]
      · simp [inside, show ¬ ordinal - bid.2.2 ≤ demand tail by omega, Nat.sub_sub]

private theorem rank_tail_zero (bid : Entry) (tail : List Entry)
    (later : ∀ b ∈ tail, precedes bid b) : rank bid tail = 0 := by
  induction tail with
  | nil => rfl
  | cons b tail ih =>
    have forward := later b List.mem_cons_self
    have backward : ¬ precedes b bid := by
      unfold precedes before at *
      omega
    simpa [rank, demand, backward] using ih (fun e he => later e (List.mem_cons_of_mem _ he))

/-- The selected entry is exactly the one whose half-open rank interval
    (rank, rank + lots] contains the positive ordinal. -/
theorem select_iff (entries : List Entry) (sorted : entries.Pairwise precedes)
    (ordinal : Nat) (positive : 0 < ordinal) (bid : Entry) :
    select ordinal entries = some bid ↔
      bid ∈ entries ∧ rank bid entries < ordinal ∧ ordinal ≤ rank bid entries + bid.2.2 := by
  induction entries generalizing ordinal with
  | nil => simp [select]
  | cons head tail ih =>
    obtain ⟨earlier, sortedTail⟩ := List.pairwise_cons.mp sorted
    by_cases same : bid = head
    · subst head
      have zero := rank_tail_zero bid tail earlier
      have self : ¬ precedes bid bid := by simp [precedes, before]
      have rankZero : rank bid (bid :: tail) = 0 := by simpa [rank, demand, self] using zero
      rw [select, rankZero]
      by_cases own : ordinal ≤ bid.2.2
      · simp [own, positive]
      · rw [ite_eq_right own, ih sortedTail _ (by omega)]
        have absent : bid ∉ tail := fun h => self (earlier _ h)
        simp [absent, own]
    · by_cases member : bid ∈ tail
      · have beforeBid := earlier bid member
        have rankCons : rank bid (head :: tail) = head.2.2 + rank bid tail := by
          simp [rank, demand, beforeBid]
        rw [select, List.mem_cons, or_iff_right_of_imp (fun h => (same h).elim), rankCons]
        by_cases own : ordinal ≤ head.2.2
        · simp [own, Ne.symm same, show ¬ head.2.2 + rank bid tail < ordinal by omega]
        · rw [ite_eq_right own, ih sortedTail _ (by omega)]
          simp only [member, true_and]
          omega
      · have noMember : bid ∉ head :: tail := by simp [same, member]
        rw [select]
        by_cases own : ordinal ≤ head.2.2
        · simp [own, Ne.symm same, noMember]
        · rw [ite_eq_right own, ih sortedTail _ (by omega)]
          simp [member, noMember]

private theorem cached {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (h : Represents base memory id t) : rawLots base memory id = t.weight := by
  cases t with
  | empty => exact h.2
  | node _ _ _ _ _ => exact h.2.2.2.2.1

/-- All arithmetic on a visit fits the word. On a right step the
    residual ordinal is positive, fits the word, and is in range. -/
theorem visit_bounds (left own right ordinal : Nat)
    (valid : 0 < ordinal ∧ ordinal ≤ left + own + right)
    (total : left + own + right ≤ lotLimit) :
    ordinal < 2^256 ∧ left + own < 2^256 ∧
      (left + own < ordinal →
        0 < ordinal - (left + own) ∧ ordinal - (left + own) ≤ right ∧
        ordinal - (left + own) < 2^256) := by
  have limit : lotLimit < 2^256 := by decide
  omega

/-- For every sufficient fuel budget, the stored traversal and the sorted
    list select the same bid. Success also rules out cursor zero and
    checked-arithmetic failure along the executed path. -/
theorem run_select {base : MappingBase} {memory : Memory}
    (t : Tree) (id : Id) (fuel ordinal : Nat)
    (represented : Represents base memory id t) (enough : t.height ≤ fuel)
    (positive : 0 < ordinal) (inRange : ordinal ≤ t.weight) (total : t.weight ≤ lotLimit) :
    ∃ bid, select ordinal t.entries = some bid ∧
      ∃ result, run base memory fuel id ordinal = some result ∧ result.toNat = bid.1 := by
  induction t generalizing id fuel ordinal with
  | empty => simp [Tree.weight] at inRange; omega
  | node i p n l r hl hr =>
    obtain ⟨nonzero, key, _, own, _, left, right⟩ := represented
    simp only [Tree.height] at enough
    simp only [Tree.weight] at inRange total
    obtain ⟨_, addFits, rightBounds⟩ := visit_bounds l.weight n r.weight ordinal
      ⟨positive, inRange⟩ total
    cases fuel with
    | zero => omega
    | succ fuel =>
      have entries : (Tree.node i p n l r).entries = l.entries ++ (i,p,n) :: r.entries := by
        simp [Tree.entries, List.append_assoc]
      rw [entries, select_append _ _ _ positive, demand_entries]
      simp only [run, ite_eq_right nonzero, cached left, own]
      by_cases inLeft : ordinal ≤ l.weight
      · rw [ite_eq_left inLeft, ite_eq_left inLeft]
        exact hl _ _ _ left (by omega) positive inLeft (by omega)
      · rw [ite_eq_right inLeft, ite_eq_right inLeft]
        simp only [add256, ite_eq_left addFits, Option.bind_some, select]
        by_cases inOwn : ordinal ≤ l.weight + n
        · rw [ite_eq_left inOwn, ite_eq_left (show ordinal - l.weight ≤ n by omega)]
          refine ⟨(i,p,n), rfl, id.zeroExtend 256, rfl, ?_⟩
          exact (BitVec.toNat_setWidth_of_le (b := id) (by decide : 96 ≤ 256)).trans key
        · have beyond : l.weight + n < ordinal := by omega
          obtain ⟨pos, range, _⟩ := rightBounds beyond
          rw [ite_eq_right inOwn, ite_eq_right (show ¬ ordinal - l.weight ≤ n by omega), Nat.sub_sub]
          simp only [sub256, ite_eq_left (show l.weight + n ≤ ordinal by omega), Option.bind_some]
          exact hr _ _ _ right (by omega) pos range (by omega)

/-- On a represented reachable INV-51 snapshot, the production lookup
    returns the unique bid covering the one-based ordinal. The fuel can
    be the represented tree height itself. -/
theorem represented_lotAt {base : MappingBase} {memory : Memory} {s : Auction}
    (reachable : Reachable s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (ordinal : Word) (positive : 0 < ordinal.toNat)
    (inRange : ordinal.toNat ≤ rawLots base memory (rootId memory))
    (fuel : Nat) (enough : s.root.height ≤ fuel) :
    s.root.height ≤ 137 ∧ ∃ result, run base memory fuel (rootId memory) ordinal.toNat = some result ∧
      ∃ bid, result.toNat = bid.1 ∧ ∀ candidate,
        (candidate ∈ s.root.erase.entries ∧ rank candidate s.root.erase.entries < ordinal.toNat ∧
          ordinal.toNat ≤ rank candidate s.root.erase.entries + candidate.2.2) ↔ candidate = bid := by
  obtain ⟨cap, t, root, balance, sorted, count, _, _, total⟩ := reachable_invariant reachable
  rw [root, (encoded_metadata t).1] at represented ⊢
  rw [root, (encoded_metadata t).2.1] at enough
  rw [cached represented] at inRange
  rw [(encoded_metadata t).2.1]
  obtain ⟨bid, selected, result, execution, key⟩ :=
    run_select t (rootId memory) fuel ordinal.toNat represented enough positive inRange total
  refine ⟨maximum_height t balance (count ▸ cap), result, execution, bid, key, fun candidate => ?_⟩
  rw [← select_iff t.entries sorted ordinal.toNat positive candidate, selected, Option.some.injEq]
  exact eq_comm

end Inv18.LotAt

#print axioms Inv18.LotAt.represented_lotAt
#print axioms Inv18.LotAt.run_select
#print axioms Inv18.LotAt.visit_bounds
#print axioms Inv18.LotAt.sub256_exact
