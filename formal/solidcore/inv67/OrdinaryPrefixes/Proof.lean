import PublicRun.Correspondence
import PublicQuote.Correspondence
import ScheduledClaims.Selection

namespace Inv67.OrdinaryPrefixes

open Inv66 PublicRun

structure Metadata where
  actor : Nat
  deadline : Nat → Nat
  cutoff : Nat
  frozen : Nat → Option PublicQuote.FrozenRead

def row (m : Metadata) (q : QuestionRow) (d p : Nat) : ScheduledClaims.Row :=
  ⟨q.balances.held, q.units, q.supply, (m.frozen q.id).isSome, d, p, 0⟩

def Provenance (m : Metadata) (o s : Snapshot) : Prop :=
  ∀ q ∈ s.questions, ∃ start ∈ o.questions, ∃ d p,
    start.id = q.id ∧ ScheduledClaims.History (m.deadline q.id) m.cutoff (row m start 0 0) (row m q d p)

private theorem active {m : Metadata} {o s : Snapshot} (trace : Provenance m o s)
    (empty : ∀ q ∈ o.questions, q.balances.held = 0)
    {q : QuestionRow} (mem : q ∈ s.questions) (held : 0 < q.balances.held) :
    m.deadline q.id = 0 ∧ m.frozen q.id = none := by
  obtain ⟨start, hs, d, p, _, hist⟩ := trace q mem
  obtain ⟨hd, hf⟩ := ScheduledClaims.held_route hist (empty start hs) held
  exact ⟨hd, by simpa [row] using hf⟩

private theorem update {m : Metadata} {o s : Snapshot} (trace : Provenance m o s)
    {left right : List QuestionRow} {q : QuestionRow} {a : Account} {bal : Balances}
    (selected : s.questions = left ++ q :: right)
    (one : ∀ d p, ∃ d' p', ScheduledClaims.Call (m.deadline q.id) m.cutoff (row m q d p)
      (row m ⟨q.id, a.question, a.supply, bal⟩ d' p')) :
    Provenance m o (s.write left q right a bal) := by
  intro r hr
  change r ∈ left ++ _ :: right at hr
  rcases List.mem_append.mp hr with hl | ht
  · exact trace _ (selected ▸ List.mem_append_left _ hl)
  rcases List.mem_cons.mp ht with rfl | hr
  · obtain ⟨start, hs, d, p, id, hist⟩ := trace q (selected ▸ by simp)
    obtain ⟨d', p', call⟩ := one d p
    exact ⟨start, hs, d', p', id, hist.next call⟩
  · exact trace _ (selected ▸ by simp [hr])

/-- The selected ERC-1155 address receives all three issued amounts. -/
def received (m : Metadata) (recipient issued : Nat) : Nat :=
  if recipient = m.actor then issued else 0

def actorAfterMint (m : Metadata) (recipient issued : Nat) (balances : Balances) : Balances :=
  if recipient = m.actor then balances.split issued else balances

def batchMint (balances : Nat → Balances) (recipient issued : Nat) (owner : Nat) : Balances :=
  if owner = recipient then (balances owner).split issued else balances owner

theorem batch_actor (m : Metadata) (recipient issued : Nat) (balances : Nat → Balances) :
    batchMint balances recipient issued m.actor =
      actorAfterMint m recipient issued (balances m.actor) := by
  by_cases same : recipient = m.actor <;> simp [same, Ne.symm, batchMint, actorAfterMint]

theorem recipient_balances (m : Metadata) (recipient issued : Nat) (balances : Balances) :
    (actorAfterMint m recipient issued balances).held = balances.held + received m recipient issued ∧
    received m recipient issued ≤ issued := by
  by_cases same : recipient = m.actor <;> simp [same, received, actorAfterMint, Balances.split_held]

private theorem potential_mono (s : Snapshot) (l r : List QuestionRow) (q : QuestionRow)
    (a : Account) (actual upper : Balances) (held : actual.held ≤ upper.held) :
    (s.write l q r a actual).project.potential ≤ (s.write l q r a upper).project.potential := by
  apply Nat.add_le_add_right
  apply Nat.div_le_div_right
  apply Nat.mul_le_mul_right
  have claim := Nat.div_le_div_right (c := a.supply) (Nat.mul_le_mul_right a.question held)
  simp [Snapshot.write, Snapshot.project, Portfolio.claims, QuestionRow.project,
    Portfolio.Question.claim, List.sum_append_nat]
  omega

/-- The accounting snapshots omit clocks that advance without any fee-unit change.
    Each positive burn supplies the source's ordinary write only for an active
    unscheduled target. The induction establishes this condition from ownership. -/
inductive Prefix (m : Metadata) (o : Snapshot) : List PublicRun.Call → Snapshot → Prop where
  | start (valid : o.project.WellFormed) : Prefix m o [] o
  | mint {cs s} (past : Prefix m o cs s) (left right : List QuestionRow) (q : QuestionRow)
      (d h recipient : Nat) (sel : s.questions = left ++ q :: right)
      (gate : m.deadline q.id = 0) (live : m.frozen q.id = none)
      (pos : 0 < d) (issued : 0 < h) (returned : h = (mintQuote d s.weight s.project.net q.units q.supply).1)
      (target : s.weight = 0 → s.targetNum ≤ s.targetDen)
      (valid : (s.write left q right (afterMint (s.project.account q.project) d)
        (actorAfterMint m recipient h q.balances)).project.WellFormed) :
      Prefix m o (cs ++ [.mint d h]) (s.write left q right (afterMint (s.project.account q.project) d)
        (actorAfterMint m recipient h q.balances))
  | burn {cs s z} (past : Prefix m o cs s) (left right : List QuestionRow) (q : QuestionRow)
      (h p clock : Nat) (sel : s.questions = left ++ q :: right) (pos : 0 < h)
      (owned : q.balances.CanBurn h)
      (ordinary : m.deadline q.id = 0 → m.frozen q.id = none →
        p = (afterBurn (s.project.account q.project) h).1 ∧
        z = s.write left q right (afterBurn (s.project.account q.project) h).2 (q.balances.merge h))
      (valid : z.project.WellFormed) : Prefix m o (cs ++ [.redeem h p]) z
  | zero {cs s} (past : Prefix m o cs s) (q : QuestionRow) (clock : Nat)
      (member : q ∈ s.questions)
      (skip : ScheduledClaims.reserveNow (m.deadline q.id) m.cutoff clock (row m q 0 0) = false) :
      Prefix m o (cs ++ [.redeem 0 0]) s
  | zeroFrozen {cs s} (past : Prefix m o cs s) (id : Nat) (frozen : (m.frozen id).isSome) :
      Prefix m o (cs ++ [.redeem 0 0]) s

def Budget (o : Snapshot) (cs : List PublicRun.Call) (s : Snapshot) : Prop :=
  s.project.potential + payouts cs * scale ≤ o.project.potential + deposits cs * scale

private theorem extend {o s z : Snapshot} {cs : List PublicRun.Call} {call : PublicRun.Call}
    (past : Budget o cs s)
    (step : z.project.potential + call.payout * scale ≤ s.project.potential + call.deposit * scale) :
    Budget o (cs ++ [call]) z := by
  simp [Budget, payouts, deposits, List.sum_append_nat, Nat.add_mul] at *
  omega

theorem project {m o cs s} (run : Prefix m o cs s)
    (empty : ∀ q ∈ o.questions, q.balances.held = 0) :
    Provenance m o s ∧ s.project.WellFormed ∧ Budget o cs s := by
  induction run with
  | start valid => exact ⟨fun q h => ⟨q, h, 0, 0, rfl, .start⟩, valid, by simp [Budget, deposits, payouts]⟩
  | @mint cs s past l r q d h recipient sel gate live pos issued returned target valid ih =>
    obtain ⟨balance, cap⟩ := recipient_balances m recipient h q.balances
    refine ⟨update ih.1 sel ?_, valid, extend ih.2.2 ?_⟩
    · intro a b
      refine ⟨a + d, b, ?_⟩
      have call := ScheduledClaims.Call.mint (cutoff := m.cutoff) (row m q a b) d h
        (mintQuote d s.weight s.project.net q.units q.supply).2 (received m recipient h) gate
        (by simp [row, live]) pos issued cap
      subst h
      simpa [row, afterMint, balance, Portfolio.Book.account, QuestionRow.project] using call
    · have ordinary := ((PublicRun.Step.mint l r q d h sel pos issued returned target rfl).toPortfolio
        ih.2.1).potential_bound
      have comparison := potential_mono s l r q (afterMint (s.project.account q.project) d)
        (actorAfterMint m recipient h q.balances) (q.balances.split h)
        (by rw [balance, Balances.split_held]; omega)
      exact Nat.le_trans (Nat.add_le_add_right comparison _) ordinary
  | @burn cs s z past l r q h p clock sel pos owned ordinary valid ih =>
    obtain ⟨bound, merge⟩ := q.balances.merge_held h owned
    have mem : q ∈ s.questions := sel ▸ by simp
    obtain ⟨gate, live⟩ := active ih.1 empty mem (by omega)
    obtain ⟨paid, rfl⟩ := ordinary gate live
    refine ⟨update ih.1 sel ?_, valid, extend ih.2.2 ?_⟩
    · intro a b
      refine ⟨a, b + p, ?_⟩
      have call := ScheduledClaims.Call.burn (deadline := m.deadline q.id) (cutoff := m.cutoff)
        (row m q a b) clock h (redeemed q.units q.supply h) p bound (fun zero => by omega)
      simpa [row, ScheduledClaims.written, ScheduledClaims.reserveNow, gate, live, afterBurn, Portfolio.Book.account,
        QuestionRow.project, merge] using call
    · exact ((PublicRun.Step.redeem l r q h p sel pos owned paid rfl).toPortfolio ih.2.1).potential_bound
  | zero _ _ _ _ _ ih | zeroFrozen _ _ _ ih =>
    exact ⟨ih.1, ih.2.1, extend ih.2.2 (by simp [PublicRun.Call.payout, PublicRun.Call.deposit])⟩

def read (m : Metadata) (s : Snapshot) (q : QuestionRow) (through : Bool) (clock : Nat) :=
  PublicQuote.readCash s.project q.project through false true (m.deadline q.id)
    m.cutoff clock (m.frozen q.id)

private theorem zero_read (m : Metadata) (s : Snapshot) (q : QuestionRow) (through : Bool)
    (clock : Nat) (zero : q.balances.held = 0) : read m s q through clock = some 0 := by
  by_cases supply : q.supply = 0
  · cases h : m.frozen q.id <;> cases through <;>
      simp [read, PublicQuote.readCash, QuestionRow.project, h, supply]
  · have nz : 0 ≠ q.supply := Ne.symm supply
    cases h : m.frozen q.id <;> cases through <;>
      simp [read, PublicQuote.readCash, PublicQuote.activeCash, PublicQuote.cashForUnits,
        QuestionRow.project, redeemed, zero, supply, nz, h] <;> split <;> rfl

theorem quote_route {m o cs s} (run : Prefix m o cs s)
    (empty : ∀ q ∈ o.questions, q.balances.held = 0)
    {q : QuestionRow} (member : q ∈ s.questions) (through : Bool) (clock : Nat) :
    (0 < q.balances.held → m.deadline q.id = 0 ∧ m.frozen q.id = none) ∧
    read m s q through clock = some (s.quote q) := by
  obtain ⟨trace, hist⟩ := project run empty
  have route := active trace empty member
  refine ⟨route, ?_⟩
  by_cases zero : q.balances.held = 0
  · simpa [Snapshot.quote, zero] using zero_read m s q through clock zero
  obtain ⟨deadline, frozen⟩ := route (by omega)
  have wf := hist.1
  have selected : q.project ∈ s.project.questions := List.mem_map_of_mem member
  have valid := wf.2.1 _ selected
  unfold read
  rw [deadline, frozen, PublicQuote.read_active _ _ _ valid]
  simp only [ne_eq, not_true_eq_false, false_and, decide_false]
  rw [PublicQuote.active_source _ _ valid, Portfolio.question_quote_source _ _ wf selected]
  rfl

private theorem opening_valid {m o cs s} (run : Prefix m o cs s) : o.project.WellFormed := by
  induction run <;> assumption

private theorem opening_potential (o : Snapshot)
    (empty : ∀ q ∈ o.questions, q.balances.held = 0) : o.project.potential = o.carry := by
  have zero (qs : List QuestionRow) (h : ∀ q ∈ qs, q.balances.held = 0) :
      Portfolio.claims (qs.map QuestionRow.project) = 0 := by
    induction qs with
    | nil => rfl
    | cons q qs ih =>
      change q.balances.held * q.units / q.supply + Portfolio.claims (qs.map QuestionRow.project) = 0
      simp [h q (by simp), ih (fun r hr => h r (by simp [hr]))]
  simp [Portfolio.Book.potential, Portfolio.Book.value, Snapshot.project, zero _ empty]

/-- Every finite prefix of the public-call projection bounds recorded cash and all
    requested endpoint reads. Opening frozen rows are held outside active weight
    and can only be touched by a zero burn; their token rows remain constant. -/
theorem prefix_no_profit {m o cs s} (run : Prefix m o cs s)
    (empty : ∀ q ∈ o.questions, q.balances.held = 0)
    (openingFrozen : List QuestionRow)
    (emptyFrozen : ∀ q ∈ openingFrozen, q.balances.held = 0)
    (through : QuestionRow → Bool) (clock : Nat) (quoted : QuestionRow → Nat)
    (reads : ∀ q ∈ s.questions ++ openingFrozen, read m s q (through q) clock = some (quoted q)) :
    (∀ q ∈ s.questions, 0 < q.balances.held → m.deadline q.id = 0 ∧ m.frozen q.id = none) ∧
    payouts cs + ((s.questions ++ openingFrozen).map quoted).sum ≤ deposits cs := by
  refine ⟨fun q hq => (quote_route run empty hq (through q) clock).1, ?_⟩
  obtain ⟨_, valid, budget⟩ := project run empty
  have openingValid := opening_valid run
  have small : o.carry < scale := openingValid.2.2.2.1
  have bound := Portfolio.aggregate_quote_bound s.project valid
  rw [← Snapshot.quoteSum_eq valid] at bound
  unfold Budget at budget
  rw [opening_potential o empty] at budget
  have ordinary : payouts cs + s.quoteSum ≤ deposits cs := by
    have hs : 0 < scale := by decide
    have h : (payouts cs + s.quoteSum) * scale < (deposits cs + 1) * scale := by
      simp only [Nat.add_mul, Nat.one_mul]
      omega
    exact Nat.le_of_lt_succ (Nat.lt_of_mul_lt_mul_right h)
  have recorded : s.questions.map quoted = s.questions.map s.quote := by
    apply List.map_congr_left
    intro q hq
    exact Option.some.inj ((reads q (List.mem_append_left _ hq)).symm.trans
      (quote_route run empty hq (through q) clock).2)
  have frozen : openingFrozen.map quoted = openingFrozen.map (fun _ => 0) := by
    apply List.map_congr_left
    intro q hq
    exact Option.some.inj ((reads q (List.mem_append_right _ hq)).symm.trans
      (zero_read m s q (through q) clock (emptyFrozen q hq)))
  have noFrozenCash (qs : List QuestionRow) : (qs.map (fun _ => (0 : Nat))).sum = 0 := by
    induction qs <;> simp_all
  simpa [List.map_append, List.sum_append_nat, recorded, frozen, noFrozenCash] using
    (show payouts cs + (s.questions.map s.quote).sum ≤ deposits cs from ordinary)

#print axioms batch_actor
#print axioms recipient_balances
#print axioms project
#print axioms quote_route
#print axioms prefix_no_profit

end Inv67.OrdinaryPrefixes
