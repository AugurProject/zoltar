import PublicReservations.Certificate

namespace Inv67.FirstPurchase

open Inv66 PublicRun PublicReservations
open OrdinaryPrefixes (Metadata)

/-- The implemented mint guard and the funded-reservation test both call
    requiredCash, which rounds the target and then rounds to raw collateral. -/
def required (s : World) := ceilDiv (ceilDiv (s.weight * s.num) s.den + s.carry) scale

theorem funding_test (s : World) (q : Position) (den : 0 < s.den)
    (backed : s.carry ≤ s.cash * scale) :
    required s ≤ s.cash ↔ s.weight * s.num ≤ s.project.active.net * s.den :=
  (funded_iff_requiredCash (s.account q) s.num s.den den backed).symm

/-- A dedicated reservation on a fee-free active row, including a book in runoff.
    No token balances change. A positive first purchase can be reached after an
    earlier zero burn removed a row, so the first-purchase opening is dynamic. -/
def cut (s : World) (left right : List Position) (q : Position) : World :=
  let v := scaledValue q.units s.project.active.net s.weight
  let full := q.units = s.weight
  let paid := if full then s.cash else v / scale
  let dust := if full then (0,0) else
    if required s ≤ s.cash then carry s.carry (v%scale) else (0,s.carry)
  ⟨s.cash - dust.1 - paid, s.escrow + dust.1, dust.2, s.weight - q.units,
   if full then 1 else s.num, if full then 1 else s.den, left ++ right, (q,paid)::s.frozen⟩

/-- Prefix before the first purchase. Each completed burn is forced to have
    quantity zero by the actual three token balances (see only_zero_burn). -/
inductive Before (o : World) : List Call → World → Prop where
  | start : Before o [] o
  | unchanged {cs s} : Before o cs s → Before o (cs ++ [.redeem 0 0]) s
  | reserve {cs s} : Before o cs s → (l r : List Position) → (q : Position) →
      s.rows = l ++ q::r → 0 < q.units →
      Before o (cs ++ [.redeem 0 0]) (cut s l r q)

theorem before_purchase {o cs s} (past : Before o cs s) (empty : Opening o) :
    Opening s ∧ deposits cs = 0 ∧ payouts cs = 0 := by
  induction past with
  | start => exact ⟨empty,rfl,rfl⟩
  | unchanged _ ih =>
    simpa [deposits,payouts,Call.deposit,Call.payout,List.sum_append_nat] using ih
  | reserve _ l r q sel _ ih =>
    obtain ⟨⟨rows,frozen⟩,dep,paid⟩ := ih
    simp only [deposits,payouts,List.map_append,List.map_cons,List.map_nil,List.sum_append_nat,
      List.sum_cons,List.sum_nil,Call.deposit,Call.payout,Nat.add_zero] at *
    refine ⟨⟨?_,?_⟩,dep,paid⟩
    · intro a ha
      apply rows
      rw [sel]
      rcases List.mem_append.mp ha with h | h <;> simp [h]
    · intro a ha
      rcases List.mem_cons.mp ha with eq | old
      · subst a
        exact rows _ (by simp [sel])
      · exact frozen _ old

theorem only_zero_burn {o cs s} (past : Before o cs s) (empty : Opening o)
    (q : Position) (selected : q ∈ s.rows ∨ ∃ cash, (q,cash) ∈ s.frozen)
    (h : Nat) (ok : q.balances.CanBurn h) : h = 0 := by
  have zero := (before_purchase past empty).1
  have held : q.balances.held = 0 := by
    rcases selected with live | ⟨cash,frozen⟩
    · exact (zero.1 _ live).1
    · exact (zero.2 _ frozen).1
  have := (q.balances.merge_held h ok).1
  omega

theorem after_purchase {m : Metadata} {o cutState s cs later value clock}
    (past : Before o cs cutState) (empty : Opening o) (suffix : Prefix m cutState later s)
    (reads : Reads m s value clock) (coverage : Coverage cutState s) :
    payouts (cs ++ later) + observed s value ≤ deposits (cs ++ later) := by
  obtain ⟨opening,dep,paid⟩ := before_purchase past empty
  have endpoint := deposits_only suffix opening reads coverage
  simpa [deposits,payouts,List.sum_append_nat] using
    (show payouts cs + payouts later + observed s value ≤ deposits cs + deposits later from by
      simpa [dep,paid] using endpoint)


theorem before_purchase_reads {m o cs s value clock} (past : Before o cs s)
    (empty : Opening o) (reads : Reads m s value clock) :
    payouts cs + observed s value ≤ deposits cs := by
  obtain ⟨opening,dep,paid⟩ := before_purchase past empty
  have zero {q : Position} (h : q.balances.held = 0)
      (through : Bool) (frozen : Option PublicQuote.FrozenRead) :
      PublicQuote.readCash s.project.active q.toQuestionRow.project through false true
        (m.deadline q.id) m.cutoff clock frozen = some 0 := by
    by_cases sup : q.supply = 0
    · simp [PublicQuote.readCash,QuestionRow.project,sup]
    · have ne := Ne.symm sup
      cases frozen <;> simp [PublicQuote.readCash,QuestionRow.project,sup,ne,h,
        PublicQuote.activeCash,redeemed,PublicQuote.cashForUnits] <;> split <;> rfl
  have sumZero {α} (xs : List α) (f : α → Nat) (all : ∀ x ∈ xs, f x = 0) :
      (xs.map f).sum = 0 := by
    induction xs with
    | nil => rfl
    | cons x xs ih =>
      change f x + (xs.map f).sum = 0
      rw [all x (by simp), ih (fun y hy => all y (by simp [hy]))]
  have active := sumZero s.rows value (by
    intro q hq
    obtain ⟨through,read⟩ := reads.active q hq
    exact Option.some.inj (read.symm.trans (zero (opening.1 q hq).1 through none)))
  have frozen := sumZero s.frozen (fun pair => value pair.1) (by
    intro e he
    obtain ⟨through,same,read⟩ := reads.frozen e he
    exact Option.some.inj (read.symm.trans
      (zero (opening.2 e he).1 through (some ⟨e.2,e.1.units,same⟩))))
  show payouts cs + ((s.rows.map value).sum + (s.frozen.map fun e => value e.1).sum) ≤ deposits cs
  rw [active, frozen, dep, paid]
  exact Nat.le_refl 0

#print axioms funding_test
#print axioms only_zero_burn
#print axioms before_purchase_reads
#print axioms after_purchase
end Inv67.FirstPurchase
