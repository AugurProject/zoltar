import OrdinaryPrefixes.Proof

namespace Inv67.PublicReservations

open Inv66 Portfolio PublicRun
open OrdinaryPrefixes (Metadata)

structure Position extends QuestionRow where
  gifted : Nat

def Position.upper (q : Position) : Question :=
  { q.toQuestionRow.project with held := q.balances.held + q.gifted }

structure World where
  cash : Nat
  /-- Stored fees plus this book’s cumulative collected fees at this boundary. -/
  escrow : Nat
  carry : Nat
  weight : Nat
  num : Nat
  den : Nat
  rows : List Position
  frozen : List (Position × Nat)

def World.project (s : World) : Reservation.State :=
  ⟨⟨s.cash, s.escrow, s.carry, s.weight, s.num, s.den, s.rows.map Position.upper⟩,
    s.frozen.map fun (q, cash) => (q.upper, cash)⟩

def World.replace (s : World) (l r : List Position) (a : Account) (q : Position) : World :=
  ⟨a.cash, a.escrow, a.carry, a.weight, if a.weight = 0 then 1 else s.num,
    if a.weight = 0 then 1 else s.den, l ++ q :: r, s.frozen⟩

def World.account (s : World) (q : Position) := s.project.active.account q.toQuestionRow.project

def mint (m : Metadata) (s : World) (l r : List Position) (q : Position) (d recipient : Nat) : World :=
  let a := afterMint (s.account q) d
  let h := (mintQuote d s.weight s.project.active.net q.units q.supply).1
  let balances := OrdinaryPrefixes.actorAfterMint m recipient h q.balances
  let gifted := if recipient = m.actor then q.gifted else q.gifted + h
  s.replace l r a ⟨⟨q.id, a.question, a.supply, balances⟩, gifted⟩

def burn (s : World) (l r : List Position) (q : Position) (h : Nat) : Nat × World :=
  let (p, a) := afterBurn (s.account q) h
  (p, s.replace l r a ⟨⟨q.id, a.question, a.supply, q.balances.merge h⟩, q.gifted⟩)

def World.cut (s : World) (l r : List Position) (q : Position) (view : Maturity.State)
    (clock : Maturity.Clock) : World :=
  let result := Reservation.zeroBurn view clock
  match result.frozenCash with
  | none => s
  | some cash =>
    let a := result.account
    ⟨a.cash, a.escrow, a.carry, a.weight, if a.weight = 0 then 1 else s.num,
      if a.weight = 0 then 1 else s.den, l ++ r, (q,cash) :: s.frozen⟩

/-- A row that ever receives paid shares (for any recipient) stays unscheduled.
    The rest of the selected book may already have scheduled or frozen claims. -/
def Routed (m : Metadata) (s : World) : Prop :=
  ∀ q ∈ s.rows, 0 < q.upper.held → m.deadline q.id = 0

def Opening (o : World) : Prop :=
  (∀ q ∈ o.rows, q.balances.held = 0 ∧ q.gifted = 0) ∧
  (∀ e ∈ o.frozen, e.1.balances.held = 0 ∧ e.1.gifted = 0)

private theorem update_route {m s l r q a} {z : Position} (old : Routed m s)
    (sel : s.rows = l ++ q :: r) (changed : 0 < z.upper.held → m.deadline z.id = 0) :
    Routed m (s.replace l r a z) := by
  intro x hx held
  change x ∈ l ++ z :: r at hx
  rcases List.mem_append.mp hx with hl | ht
  · exact old _ (sel ▸ List.mem_append_left _ hl) held
  rcases List.mem_cons.mp ht with rfl | hr
  · exact changed held
  · exact old _ (sel ▸ by simp [hr]) held

private theorem mint_step {m s l r q d recipient} (sel : s.rows = l ++ q :: r)
    (valid : s.project.WellFormed) (pos : 0 < d)
    (issued : 0 < (mintQuote d s.weight s.project.active.net q.units q.supply).1)
    (target : s.weight = 0 → s.num ≤ s.den) :
    Reservation.Step s.project d 0 0 (mint m s l r q d recipient).project := by
  have step := Portfolio.Step.mint s.project.active (l.map Position.upper) (r.map Position.upper)
    q.upper d (by simp [World.project, sel]) valid.1 pos issued target
  have ordinary := Reservation.Step.ordinary s.project _ d 0 step
  by_cases same : recipient = m.actor <;>
    simpa [World.project, World.replace, mint, World.account, Position.upper,
      Portfolio.replace, Book.account, QuestionRow.project, afterMint,
      OrdinaryPrefixes.actorAfterMint, same, Balances.split_held, Nat.add_right_comm, Nat.add_assoc,
      Nat.add_left_comm] using! ordinary

private theorem burn_step {s l r q h} (sel : s.rows = l ++ q :: r)
    (valid : s.project.WellFormed) (pos : 0 < h) (success : q.balances.CanBurn h) :
    Reservation.Step s.project 0 (burn s l r q h).1 0 (burn s l r q h).2.project := by
  obtain ⟨owned, merged⟩ := q.balances.merge_held h success
  have fit : h ≤ q.upper.held := by change h ≤ q.balances.held + q.gifted; omega
  have step := Portfolio.Step.redeem s.project.active (l.map Position.upper) (r.map Position.upper)
    q.upper h (by simp [World.project, sel]) valid.1 pos fit
  have subtraction : q.balances.held - h + q.gifted = q.balances.held + q.gifted - h := by omega
  have ordinary := Reservation.Step.ordinary s.project _ 0 _ step
  simpa [World.project, World.replace, burn, World.account, Position.upper, Portfolio.replace,
    Book.account, QuestionRow.project, afterBurn, merged, subtraction] using! ordinary

/-- A committed zero burn runs both dedicated question checkpoints, with the
    first moving the backing and the second observing the resulting frozen ID. -/
private theorem cut_step {m s l r q} {view : Maturity.State} {t : Maturity.Clock}
    (sel : s.rows = l ++ q :: r) (valid : s.project.WellFormed) (routed : Routed m s)
    (account : view.account = s.account q) (deadline : view.deadline = m.deadline q.id)
    (clock : t.Valid view) (live : view.frozenCash = none)
    (mature : Maturity.mature view t = true) (positive : q.units ≠ 0) :
    Reservation.Step s.project 0 0 (Reservation.charge s.project.active q.upper)
      (s.cut l r q view t).project := by
  have scheduled : view.deadline ≠ 0 := (of_decide_eq_true mature).1
  have passive : q.upper.held = 0 := by
    by_cases h : 0 < q.upper.held
    · exact False.elim (scheduled (deadline.trans (routed _ (sel ▸ by simp) h)))
    · omega
  have same : s.account q = s.project.active.account q.upper := by
    have hg : q.gifted = 0 := by change q.balances.held + q.gifted = 0 at passive; omega
    simp [World.account, Book.account, Position.upper, QuestionRow.project, hg]
  have step := Reservation.Step.reserveZeroBurn s.project (l.map Position.upper) (r.map Position.upper)
    q.upper view t (by simp [World.project, sel]) valid passive (account.trans same)
    clock live mature positive
  have nonzero : view.account.question ≠ 0 := by simpa [account, World.account, Book.account, QuestionRow.project] using positive
  rw [Reservation.zeroBurn_reserves view t live mature nonzero] at step
  simpa [World.cut, Reservation.zeroBurn_reserves view t live mature nonzero, Reservation.applyCheckpoint,
    World.project, Maturity.reserve, Maturity.advance] using! step

/-- Physical book facts, independent of the proof-only gifted-share counters. -/
structure Layout (s : World) : Prop where
  ids : ((s.rows.map fun q => q.id) ++ (s.frozen.map fun e => e.1.id)).Nodup
  zeroSupply : ∀ q ∈ s.rows, q.supply = 0 → q.units = 0
  units : (s.rows.map fun q => q.units).sum ≤ s.weight
  small : s.carry < scale
  backed : s.carry ≤ s.cash * scale
  emptyCash : s.weight = 0 → s.cash = 0
  denominator : 0 < s.den
  funded : s.weight * s.num ≤ netCash s.cash s.carry * s.den

private def Caps (s : World) : Prop :=
  (∀ q ∈ s.rows, q.upper.held ≤ q.supply) ∧ (∀ e ∈ s.frozen, e.1.upper.held = 0)

private theorem wellFormed {s} (layout : Layout s) (caps : Caps s) : s.project.WellFormed := by
  refine ⟨⟨?_, ?_, ?_, layout.small, layout.backed, layout.emptyCash, layout.denominator, layout.funded⟩, ?_, ?_⟩
  · exact (List.nodup_append.mp layout.ids).1
      |> (by simpa [World.project, List.map_map, Position.upper, QuestionRow.project, Function.comp_def] using ·)
  · intro q hq
    change q ∈ s.rows.map Position.upper at hq
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hq
    exact ⟨caps.1 _ hx, layout.zeroSupply _ hx⟩
  · simpa [Portfolio.units, World.project, Position.upper, QuestionRow.project, List.map_map, Function.comp_def]
      using layout.units
  · intro e he
    obtain ⟨⟨q,c⟩, hq, rfl⟩ := List.mem_map.mp he
    exact caps.2 _ hq
  · simpa [World.project, Position.upper, QuestionRow.project, List.map_map, Function.comp_def]
      using layout.ids

private theorem caps_of {s} (wf : s.project.WellFormed) : Caps s := by
  constructor
  · intro q hq
    exact (wf.1.2.1 q.upper (List.mem_map_of_mem hq)).1
  · rintro ⟨q,c⟩ hq
    exact wf.2.1 (q.upper,c) (List.mem_map_of_mem hq)

private theorem caps_update {s l r q a} {z : Position} (old : Caps s)
    (sel : s.rows = l ++ q :: r) (changed : z.upper.held ≤ z.supply) : Caps (s.replace l r a z) := by
  refine ⟨?_, old.2⟩
  intro x hx
  change x ∈ l ++ z :: r at hx
  rcases List.mem_append.mp hx with hl | ht
  · exact old.1 _ (sel ▸ List.mem_append_left _ hl)
  rcases List.mem_cons.mp ht with rfl | hr
  · exact changed
  · exact old.1 _ (sel ▸ by simp [hr])

/-- The selected active rows have no frozen ID. Frozen entries live in the
    separate list, including any inherited opening tranches. -/
inductive Prefix (m : Metadata) (o : World) : List PublicRun.Call → World → Prop where
  | start (valid : Layout o) : Prefix m o [] o
  | purchase {cs s} (past : Prefix m o cs s) (l r : List Position) (q : Position) (d h recipient : Nat)
      (sel : s.rows = l ++ q :: r) (gate : m.deadline q.id = 0)
      (positive : 0 < d) (issued : 0 < h) (returned : h = (mintQuote d s.weight s.project.active.net q.units q.supply).1)
      (target : s.weight = 0 → s.num ≤ s.den)
      (valid : Layout (mint m s l r q d recipient)) :
      Prefix m o (cs ++ [.mint d h]) (mint m s l r q d recipient)
  | redeem {cs s z} (past : Prefix m o cs s) (l r : List Position) (q : Position) (h paid : Nat)
      (sel : s.rows = l ++ q :: r) (positive : 0 < h) (owned : q.balances.CanBurn h)
      (ordinary : m.deadline q.id = 0 → (paid,z) = burn s l r q h)
      (valid : Layout z) : Prefix m o (cs ++ [.redeem h paid]) z
  | reserve {cs s} (past : Prefix m o cs s) (l r : List Position) (q : Position)
      (view : Maturity.State) (t : Maturity.Clock) (sel : s.rows = l ++ q :: r)
      (account : view.account = s.account q) (deadline : view.deadline = m.deadline q.id)
      (cutoff : view.minimumFinalAfter = m.cutoff) (clock : t.Valid view) (live : view.frozenCash = none)
      (mature : Maturity.mature view t = true) (positive : q.units ≠ 0)
      (valid : Layout (s.cut l r q view t)) :
      Prefix m o (cs ++ [.redeem 0 0]) (s.cut l r q view t)
  | zeroActive {cs s} (past : Prefix m o cs s) (q : Position) (member : q ∈ s.rows) (clock : Nat)
      (unchanged : ¬ (m.deadline q.id ≠ 0 ∧ m.deadline q.id < clock ∧ m.cutoff < clock ∧ q.units ≠ 0)) :
      Prefix m o (cs ++ [.redeem 0 0]) s
  | zeroFrozen {cs s} (past : Prefix m o cs s) (q : Position) (cash : Nat)
      (member : (q,cash) ∈ s.frozen) : Prefix m o (cs ++ [.redeem 0 0]) s

theorem project {m o cs s} (run : Prefix m o cs s) (empty : Opening o) :
    Routed m s ∧ s.project.WellFormed ∧ ∃ costs,
      Reservation.Run o.project (deposits cs) (payouts cs) costs s.project := by
  induction run with
  | start layout =>
    have valid := wellFormed layout (show Caps o by
      constructor
      · intro q hq
        obtain ⟨hz,hg⟩ := empty.1 _ hq
        simp [Position.upper,hz,hg]
      · intro e he
        obtain ⟨hz,hg⟩ := empty.2 _ he
        simp [Position.upper,hz,hg])
    refine ⟨?_, valid, 0, Reservation.Run.nil valid⟩
    intro q hq hold
    obtain ⟨hz, hg⟩ := empty.1 _ hq
    change 0 < q.balances.held + q.gifted at hold
    omega
  | @purchase cs s past l r q d h recipient sel gate pos issued returned target layout ih =>
    obtain ⟨routed, pre, cost, history⟩ := ih
    obtain rfl := returned
    have bound := (caps_of pre).1 q (sel ▸ by simp)
    have valid := wellFormed layout (caps_update (caps_of pre) sel (by
      change (OrdinaryPrefixes.actorAfterMint m recipient _ q.balances).held +
        (if recipient = m.actor then q.gifted else q.gifted + _) ≤ q.supply + _
      change q.balances.held + q.gifted ≤ q.supply at bound
      by_cases same : recipient = m.actor <;>
        simp [OrdinaryPrefixes.actorAfterMint,same,Balances.split_held, World.account, Book.account,
          QuestionRow.project, World.project, Book.net, Account.net] at * <;> omega))
    have step := mint_step (m := m) (recipient := recipient) sel pre pos issued target
    refine ⟨update_route routed sel (fun _ => gate), valid, cost + 0, ?_⟩
    simpa [payouts, deposits, List.sum_append_nat, PublicRun.Call.deposit, PublicRun.Call.payout]
      using Reservation.Run.snoc history step valid
  | @redeem cs s z past l r q h paid sel pos owned ordinary layout ih =>
    obtain ⟨routed, pre, cost, history⟩ := ih
    have enough := (q.balances.merge_held h owned).1
    have gate := routed q (sel ▸ by simp) (show 0 < q.balances.held + q.gifted by omega)
    have pair := ordinary gate
    have cash := congrArg Prod.fst pair
    have next := congrArg Prod.snd pair
    change paid = (burn s l r q h).1 at cash
    change z = (burn s l r q h).2 at next
    subst z
    subst paid
    have bound := (caps_of pre).1 q (sel ▸ by simp)
    have valid := wellFormed layout (caps_update (caps_of pre) sel (by
      change (q.balances.merge h).held + q.gifted ≤ q.supply - h
      rw [(q.balances.merge_held h owned).2]
      change q.balances.held + q.gifted ≤ q.supply at bound
      omega))
    have step := burn_step sel pre pos owned
    refine ⟨update_route routed sel (fun _ => gate),valid,cost+0,?_⟩
    simpa [payouts, deposits, List.sum_append_nat, PublicRun.Call.deposit, PublicRun.Call.payout]
      using Reservation.Run.snoc history step valid
  | @reserve cs s past l r q view t sel account deadline cutoff clock live mature positive layout ih =>
    obtain ⟨routed, pre, cost, history⟩ := ih
    have step := cut_step sel pre routed account deadline clock live mature positive
    have nonzero : view.account.question ≠ 0 := by
      simpa [account, World.account, Book.account, QuestionRow.project] using positive
    have passive : q.upper.held = 0 := by
      by_cases pos : 0 < q.upper.held
      · exact False.elim ((of_decide_eq_true mature).1 (deadline.trans (routed _ (sel ▸ by simp) pos)))
      · omega
    have old := caps_of pre
    have valid := wellFormed layout (show Caps _ by
      simp only [Caps, World.cut, Reservation.zeroBurn_reserves view t live mature nonzero, Maturity.reserve,
        Maturity.advance]
      constructor
      · intro x hx
        apply old.1 x
        rw [sel]
        rcases List.mem_append.mp hx with hl | hr
        · simp [hl]
        · simp [hr]
      · intro e he
        rcases List.mem_cons.mp he with rfl | ht
        · exact passive
        · exact old.2 _ ht)
    refine ⟨?_, valid, cost + Reservation.charge s.project.active q.upper, ?_⟩
    · intro x hx held
      simp only [World.cut, Reservation.zeroBurn_reserves view t live mature nonzero, Maturity.reserve,
        Maturity.advance] at hx
      apply routed x _ held
      rw [sel]
      rcases List.mem_append.mp hx with hl | hr
      · simp [hl]
      · simp [hr]
    · simpa [payouts, deposits, List.sum_append_nat, PublicRun.Call.deposit, PublicRun.Call.payout]
        using Reservation.Run.snoc history step valid
  | zeroActive _ _ _ _ _ ih | zeroFrozen _ _ _ _ ih =>
    simpa [payouts, deposits, List.sum_append_nat, PublicRun.Call.deposit, PublicRun.Call.payout] using ih

#print axioms project

end Inv67.PublicReservations
