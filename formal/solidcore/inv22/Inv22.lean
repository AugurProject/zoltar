import Inv22Source
import Inv62
import IndexFees

namespace Inv22
open Inv61

abbrev Path := List Bool

theorem detach_liveLots (t : Tree) (target other : Path) :
    liveLots (detach t target).2 other = if other = target then 0 else liveLots t other := by
  induction target generalizing t other with
  | nil =>
    cases t with
    | empty => simp [detach, liveLots]
    | node l r k f o =>
      cases other with
      | nil => simp [detach, liveLots, split]
      | cons b tail => cases b <;> simp [detach, liveLots, split]
  | cons side tail ih =>
    cases t with
    | empty => simp [detach, liveLots]
    | node l r k f o =>
      cases side <;> cases other with
      | nil => simp [detach, liveLots, split]
      | cons b rest =>
        cases b <;> simp [detach, liveLots, split, ih]

def bookedAt : Tree → Path → Nat
  | .empty, _ => 0
  | .node _ _ _ _ owned, [] => owned
  | .node l _ _ _ _, false :: tail => bookedAt l tail
  | .node _ r _ _ _, true :: tail => bookedAt r tail

@[simp] theorem bookedAt_credit (t : Tree) (amount : Nat) (path : Path) :
    bookedAt (credit t amount) path = bookedAt t path := by
  cases t <;> cases path with
  | nil => rfl
  | cons side tail => cases side <;> rfl

theorem detach_keeps_booked (t : Tree) (target other : Path) (different : other ≠ target) :
    bookedAt t other ≤ bookedAt (detach t target).2 other := by
  induction target generalizing t other with
  | nil =>
    cases t with
    | empty => simp [detach, bookedAt]
    | node l r k f o =>
      cases other with
      | nil => contradiction
      | cons b tail => cases b <;> simp [detach, bookedAt, split]
  | cons side tail ih =>
    cases t with
    | empty => simp [detach, bookedAt]
    | node l r k f o =>
      cases side <;> cases other with
      | nil => simp [detach, bookedAt, split]
      | cons b rest =>
        cases b <;> simp_all [detach, bookedAt, split]
        all_goals first
          | simpa using ih (credit l (partition f (weight l) k (weight l + k + weight r)).1)
              rest different
          | simpa using ih (credit r (partition f (weight l) k (weight l + k + weight r)).2.2)
              rest different

/-- At each checkpoint only the cohort's own index credit enters this budget.
    Its award can be combined with pending fees before the next removal. -/
structure State where
  tree : Tree
  indexCash : Nat
  detachedCash : Nat
  detachedLots : Nat
  /-- Cumulative historical credit by recorded bidder, even after withdrawal. -/
  awarded : Nat → Nat

def cash (s : State) : Nat := s.indexCash + totalFees s.tree + s.detachedCash
def lots (s : State) : Nat := weight s.tree + s.detachedLots

def checkpoint (s : State) (cohortCredit : Nat) : State :=
  { s with indexCash := s.indexCash + cohortCredit }

def claim (s : State) (bidder : Nat) (path : Path) : State :=
  if liveLots s.tree path = 0 then s else
    let (award, tree) := detach (credit s.tree s.indexCash) path
    { tree
      indexCash := 0
      detachedCash := s.detachedCash + award
      detachedLots := s.detachedLots + liveLots s.tree path
      awarded := fun owner => if owner = bidder then s.awarded owner + award else s.awarded owner }

def WellFormed (s : State) : Prop :=
  FeeInvariant s.tree ∧ (weight s.tree = 0 → s.indexCash = 0)

def preview (s : State) (path : Path) : Nat :=
  if liveLots s.tree path = 0 then 0 else Inv61.preview (credit s.tree s.indexCash) path

theorem claim_transition (s : State) (bidder : Nat) (path : Path) (wf : WellFormed s) :
    let after := claim s bidder path
    WellFormed after ∧ cash after = cash s ∧ lots after = lots s ∧
    liveLots after.tree path = 0 ∧
    (∀ other, other ≠ path → liveLots after.tree other = liveLots s.tree other) ∧
    after.awarded bidder = s.awarded bidder + preview s path ∧
    (∀ owner, owner ≠ bidder → after.awarded owner = s.awarded owner) := by
  by_cases zero : liveLots s.tree path = 0
  · simp [claim, preview, zero, wf]
  · have positive := Nat.pos_of_ne_zero zero
    have rootPositive := Nat.lt_of_lt_of_le positive (liveLots_le_weight s.tree path)
    obtain ⟨credited, creditedCash⟩ :=
      credit_balances s.tree s.indexCash wf.1 (by omega)
    obtain ⟨rest, feeSum, lotSum⟩ :=
      detach_balances (credit s.tree s.indexCash) path credited (by simpa using positive)
    simp only [weight_credit, liveLots_credit] at lotSum
    have pays := detach_pays_preview (credit s.tree s.indexCash) path
    refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
    · simpa [claim, zero, WellFormed] using rest
    · simp [claim, zero, cash]
      omega
    · simp [claim, zero, lots]
      omega
    · simp [claim, zero, detach_liveLots]
    · intro other different
      simp [claim, zero, detach_liveLots, different]
    · simp [claim, preview, zero, pays]
    · intro owner different
      simp [claim, zero, different]

/-- These operations concern ordinary positions. Only a cohort claim can
    produce a bid award. -/
inductive OwnerAction where
  | ownCredit (cash : Nat)
  | settle
  | payout
  | positionEdit

inductive Event where
  | checkpoint (cohortCredit : Nat)
  | claim (path : Path)
  | owner (owner : Nat) (action : OwnerAction)

-- The price-time path and recorded bidder remain fixed after clearing.
def step (ownerOf : Path → Nat) (s : State) : Event → State
  | .checkpoint amount => checkpoint s amount
  | .claim path => claim s (ownerOf path) path
  | .owner _ _ => s

def income : Event → Nat
  | .checkpoint amount => amount
  | .claim _ | .owner _ _ => 0

def Permitted (s : State) : Event → Prop
  | .checkpoint amount => weight s.tree = 0 → amount = 0
  | .claim _ | .owner _ _ => True

inductive Trace (ownerOf : Path → Nat) : State → List Event → State → Prop
  | nil (s) : Trace ownerOf s [] s
  | cons (ok : Permitted s event) (tail : Trace ownerOf (step ownerOf s event) events e) :
      Trace ownerOf s (event :: events) e

/-- All future credits and claims exclude a removed path, including a repeated
    call and a later successful claim of another bid with the same bidder. -/
theorem history (ownerOf : Path → Nat) (s e : State) (events : List Event)
    (trace : Trace ownerOf s events e) (wf : WellFormed s) :
    WellFormed e ∧ cash e = cash s + (events.map income).sum ∧ lots e = lots s ∧
    (∀ path, liveLots s.tree path = 0 → preview e path = 0 ∧ liveLots e.tree path = 0) := by
  induction trace with
  | nil => simp [wf, preview]; intro path h; simp [h]
  | @cons s event events e ok trace ih =>
    have next : WellFormed (step ownerOf s event) ∧
        cash (step ownerOf s event) = cash s + income event ∧
        lots (step ownerOf s event) = lots s ∧
        (∀ path, liveLots s.tree path = 0 → liveLots (step ownerOf s event).tree path = 0) := by
      cases event with
      | checkpoint amount =>
        refine ⟨⟨wf.1, ?_⟩, ?_, rfl, fun _ h => h⟩
        · intro empty
          simp [step, checkpoint, wf.2 empty, ok empty]
        · simp [step, checkpoint, cash, income]
          omega
      | owner => simp [step, income, wf]
      | claim path =>
        obtain ⟨valid, balance, weight, gone, other, _, _⟩ := claim_transition s (ownerOf path) path wf
        refine ⟨valid, by simpa [step, income] using balance, weight, ?_⟩
        intro target zero
        by_cases same : target = path
        · simpa [step, same] using gone
        · simpa [step, other target same] using zero
    obtain ⟨valid, balance, weight, zero⟩ := ih next.1
    refine ⟨valid, ?_, weight.trans next.2.2.1, ?_⟩
    · rw [balance, next.2.1]
      simp [Nat.add_assoc]
    · exact fun path h => zero path (next.2.2.2 path h)

/-- REP is a principal budget, and commitment is a separate accounting total.
    Detached amounts count gross materialized lots, independent of later use. -/
theorem position_budgets (ownerOf : Path → Nat) (s e : State) (events : List Event)
    (trace : Trace ownerOf s events e) (wf : WellFormed s) (repPerLot commitmentPerLot : Nat) :
    weight e.tree * repPerLot + e.detachedLots * repPerLot = lots s * repPerLot ∧
    weight e.tree * commitmentPerLot + e.detachedLots * commitmentPerLot =
      lots s * commitmentPerLot := by
  have same := (history ownerOf s e events trace wf).2.2.1
  simp only [← Nat.add_mul]
  exact ⟨congrArg (· * repPerLot) same, congrArg (· * commitmentPerLot) same⟩

/-- Source subtractions leave exact per-lot residuals, including an exhausted
    cohort. Owner additions are defined only on a successful checked path. -/
theorem checked_position_move (remaining filled perRep perK : Nat)
    (fits : filled ≤ remaining) (repFits : remaining * perRep < Inv62.limit)
    (kFits : remaining * perK < Inv62.limit) :
    Source.removeLots remaining filled = some (remaining - filled) ∧
    (do let rep ← Source.principal filled perRep
        Source.removeRep (remaining * perRep) rep) = some ((remaining - filled) * perRep) ∧
    (do let k ← Inv62.Source.lotCommitment filled perK
        Inv62.Source.removeCommitment (remaining * perK) k) = some ((remaining - filled) * perK) := by
  have repLe := Nat.mul_le_mul_right perRep fits
  have kLe := Nat.mul_le_mul_right perK fits
  simp [Source.removeLots, Source.principal, Source.removeRep, Inv62.Source.lotCommitment,
    Inv62.Source.removeCommitment, Inv62.mul, Inv62.sub, fits, repLe, kLe,
    Nat.lt_of_le_of_lt repLe repFits, Nat.lt_of_le_of_lt kLe kFits, Nat.sub_mul]

theorem checked_owner_credits (rep priorRep cash priorCash : Nat)
    (r : priorRep + rep < Inv62.limit) (c : priorCash + cash < Inv62.limit) :
    Source.mergeRep priorRep rep = some (priorRep + rep) ∧
    Source.award priorCash cash = some (priorCash + cash) := by
  simp [Source.mergeRep, Source.award, Inv62.add, r, c]

/-- The accounting for one owner, with disbursements attributed to that
    owner even when sent to an owner-selected recipient. -/
structure Earnings where
  pending : Nat
  booked : Nat
  paid : Nat

def Earnings.total (s : Earnings) : Nat := s.pending + s.booked + s.paid

/-- One step can affect at most one owner. A live claim settles that bidder
    before booking the exact engine detachment. No-op claims post nothing. -/
inductive Posting where
  | ordinary (action : OwnerAction)
  | bidAward (cash : Nat)

def posting (ownerOf : Path → Nat) (s : State) : Event → Option (Nat × Posting)
  | .checkpoint _ => none
  | .claim path =>
    if liveLots s.tree path = 0 then none
    else some (ownerOf path, .bidAward (detach (credit s.tree s.indexCash) path).1)
  | .owner owner action => some (owner, .ordinary action)

theorem posting_claim (ownerOf : Path → Nat) (s : State) (path : Path) :
    posting ownerOf s (.claim path) =
      if liveLots s.tree path = 0 then none
      else some (ownerOf path, .bidAward (preview s path)) := by
  by_cases zero : liveLots s.tree path = 0 <;>
    simp [posting, preview, zero, detach_pays_preview]

def Posting.income : Posting → Nat
  | .ordinary (.ownCredit cash) | .bidAward cash => cash
  | _ => 0

def Posting.apply (p : Posting) (s : Earnings) : Earnings :=
  match p with
  | .ordinary (.ownCredit cash) => { s with pending := s.pending + cash }
  | .ordinary .settle => ⟨0, s.booked + s.pending, s.paid⟩
  | .ordinary .payout => ⟨0, 0, s.paid + (s.booked + s.pending)⟩
  | .ordinary .positionEdit => s
  | .bidAward cash => ⟨0, s.booked + s.pending + cash, s.paid⟩

theorem checked_bid_booking (s : Earnings) (award : Nat)
    (fits : s.booked + s.pending + award < Inv62.limit) :
    (do let settled ← Source.settleFee s.booked s.pending
        Source.award settled award) = some ((Posting.bidAward award).apply s).booked := by
  have settledFits : s.booked + s.pending < Inv62.limit := by omega
  simp [Source.settleFee, Source.award, Inv62.add, Posting.apply, settledFits, fits]

theorem Posting.apply_total (p : Posting) (s : Earnings) :
    (p.apply s).total = s.total + p.income := by
  cases p with
  | ordinary action =>
    cases action <;> simp [Posting.apply, Posting.income, Earnings.total] <;> omega
  | bidAward => simp [Posting.apply, Posting.income, Earnings.total]; omega

abbrev Ledger := Nat → Earnings

def post (ledger : Ledger) : Option (Nat × Posting) → Ledger
  | none => ledger
  | some (recipient, entry) =>
    fun owner => if owner = recipient then entry.apply (ledger owner) else ledger owner

def reconcile (ownerOf : Path → Nat) (s : State) (ledger : Ledger) : List Event → Ledger
  | [] => ledger
  | event :: tail =>
    reconcile ownerOf (step ownerOf s event) (post ledger (posting ownerOf s event)) tail

def ordinaryIncome (event : Event) : Nat :=
  match event with
  | .owner _ (.ownCredit cash) => cash
  | _ => 0

def ownerOrdinaryIncome (owner : Nat) (event : Event) : Nat :=
  match event with
  | .owner recipient (.ownCredit cash) => if owner = recipient then cash else 0
  | _ => 0

theorem posting_matches_owner (ownerOf : Path → Nat) (s : State) (ledger : Ledger)
    (event : Event) (owner : Nat) :
    (post ledger (posting ownerOf s event) owner).total + s.awarded owner =
      (ledger owner).total + (step ownerOf s event).awarded owner +
        ownerOrdinaryIncome owner event := by
  cases event with
  | checkpoint => simp [posting, post, step, checkpoint, ownerOrdinaryIncome]
  | owner recipient action =>
    by_cases same : owner = recipient <;> cases action <;>
      simp [posting, post, step, ownerOrdinaryIncome, same, Posting.apply_total, Posting.income,
        Nat.add_assoc, Nat.add_comm]
  | claim path =>
    by_cases zero : liveLots s.tree path = 0
    · simp [posting, post, step, claim, zero, ownerOrdinaryIncome]
    · by_cases same : owner = ownerOf path <;>
        simp [posting, post, step, claim, zero, same, ownerOrdinaryIncome,
          Posting.apply_total, Posting.income, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm]

theorem owner_reconciliation (ownerOf : Path → Nat) (s e : State) (events : List Event)
    (trace : Trace ownerOf s events e) (ledger : Ledger) (owner : Nat) :
    (reconcile ownerOf s ledger events owner).total + s.awarded owner =
      (ledger owner).total + e.awarded owner + (events.map (ownerOrdinaryIncome owner)).sum := by
  induction trace generalizing ledger with
  | nil => simp [reconcile]
  | @cons s event events e ok trace ih =>
    have next := posting_matches_owner ownerOf s ledger event owner
    have tail := ih (post ledger (posting ownerOf s event))
    simp only [reconcile, List.map_cons, List.sum_cons]
    omega

def ledgerTotal (owners : List Nat) (ledger : Ledger) : Nat :=
  (owners.map fun owner => (ledger owner).total).sum

theorem ledgerTotal_post (owners : List Nat) (ledger : Ledger) (owner : Nat) (entry : Posting)
    (unique : owners.Nodup) :
    ledgerTotal owners (post ledger (some (owner, entry))) =
      ledgerTotal owners ledger + (if owner ∈ owners then entry.income else 0) := by
  induction owners with
  | nil => simp [ledgerTotal]
  | cons head tail ih =>
    obtain ⟨absent, distinct⟩ := List.nodup_cons.mp unique
    change (post ledger (some (owner, entry)) head).total +
      ledgerTotal tail (post ledger (some (owner, entry))) =
        (ledger head).total + ledgerTotal tail ledger + (if owner ∈ head :: tail then entry.income else 0)
    rw [ih distinct]
    by_cases same : head = owner
    · subst head
      simp [post, Posting.apply_total, absent]
      omega
    · simp [post, same, Ne.symm same]
      omega

def Covers (owners : List Nat) (ownerOf : Path → Nat) : Event → Prop
  | .claim path => ownerOf path ∈ owners
  | .owner owner _ => owner ∈ owners
  | .checkpoint _ => True

def remainingCash (s : State) : Nat := s.indexCash + totalFees s.tree

theorem ledger_budget_step (owners : List Nat) (ownerOf : Path → Nat) (s : State)
    (ledger : Ledger) (event : Event) (unique : owners.Nodup)
    (covers : Covers owners ownerOf event) (wf : WellFormed s) (ok : Permitted s event) :
    WellFormed (step ownerOf s event) ∧
    remainingCash (step ownerOf s event) + ledgerTotal owners (post ledger (posting ownerOf s event)) =
      remainingCash s + ledgerTotal owners ledger + (income event + ordinaryIncome event) := by
  cases event with
  | checkpoint amount =>
    refine ⟨⟨wf.1, ?_⟩, ?_⟩
    · intro empty
      simp [step, checkpoint, wf.2 empty, ok empty]
    · simp [step, checkpoint, income, ordinaryIncome, remainingCash, posting, post]
      omega
  | owner owner action =>
    change owner ∈ owners at covers
    simp [step, wf, remainingCash, posting, ledgerTotal_post owners ledger owner _ unique,
      covers, income]
    cases action <;> simp [ordinaryIncome, Posting.income, Nat.add_assoc]
  | claim path =>
    change ownerOf path ∈ owners at covers
    obtain ⟨valid, balance, _⟩ := claim_transition s (ownerOf path) path wf
    refine ⟨valid, ?_⟩
    by_cases zero : liveLots s.tree path = 0
    · simp [posting, post, step, claim, zero, income, ordinaryIncome]
    · simp [claim, zero, cash] at balance
      simp [posting, step, claim, zero, remainingCash, income, ordinaryIncome,
        ledgerTotal_post owners ledger _ _ unique, covers, Posting.income]
      omega

/-- Count live cohort fees and owner balances exactly once. Historical
    detached cash is already represented in the starting owner ledger. -/
theorem ledger_budget (owners : List Nat) (ownerOf : Path → Nat) (s e : State)
    (events : List Event) (trace : Trace ownerOf s events e) (ledger : Ledger)
    (unique : owners.Nodup) (covers : ∀ event ∈ events, Covers owners ownerOf event)
    (wf : WellFormed s) :
    remainingCash e + ledgerTotal owners (reconcile ownerOf s ledger events) =
      remainingCash s + ledgerTotal owners ledger +
        (events.map fun event => income event + ordinaryIncome event).sum := by
  induction trace generalizing ledger with
  | nil => simp [reconcile]
  | @cons s event events e ok trace ih =>
    obtain ⟨valid, budget⟩ := ledger_budget_step owners ownerOf s ledger event unique
      (covers event (List.mem_cons_self ..)) wf ok
    have tail := ih (post ledger (posting ownerOf s event))
      (fun item mem => covers item (List.mem_cons_of_mem _ mem)) valid
    simp only [reconcile, List.map_cons, List.sum_cons]
    omega

theorem final_budget (s : State) (bidder : Nat) (path : Path) (wf : WellFormed s)
    (last : Sole s.tree path) :
    let after := claim s bidder path
    after.indexCash = 0 ∧ FeesCleared after.tree ∧ after.detachedCash = cash s := by
  have positive := (sole_liveLots s.tree path last).1
  obtain ⟨award, clear⟩ := final_removal_drains_fees s.tree path last wf.1 s.indexCash
  simp [claim, Nat.ne_of_gt positive, clear, award, cash]
  omega

/-- The middle bid's difference of floors need not be monotone while the
    cohort's credit is still pending. Its committed payout is the later preview. -/
theorem pending_preview_can_fall :
    let side := Inv61.Tree.node .empty .empty 2 0 0
    let s : State := ⟨.node side side 1 0 0, 2, 0, 0, fun _ => 0⟩
    preview s [] = 1 ∧ preview (checkpoint s 1) [] = 0 ∧
      (claim (checkpoint s 1) 7 []).awarded 7 = 0 ∧
      cash (claim (checkpoint s 1) 7 []) = 3 := by
  simp [preview, checkpoint, claim, cash, liveLots, detach, Inv61.preview, credit, totalFees,
    split, weight, partition]

theorem pending_receiver (p after : Inv62.Position) (fill perLot sourceId sourceK freshId : Nat)
    (pending : Inv62.Pending p) (filled : fill ≠ 0)
    (success : Inv62.claim p False fill perLot sourceId sourceK freshId = some after) :
    after.id = p.id ∧ after.batch = p.batch ∧
    after.reserved = p.commitment - p.target ∧ Inv62.reduction after = Inv62.reduction p := by
  obtain ⟨_, id, batch, _, _, reserved, reduction⟩ :=
    Inv62.claim_preserves_request p after fill perLot sourceId sourceK freshId pending filled success
  exact ⟨id, batch, reserved, reduction⟩

#print axioms detach_keeps_booked
#print axioms claim_transition
#print axioms history
#print axioms position_budgets
#print axioms checked_position_move
#print axioms checked_owner_credits
#print axioms posting_claim
#print axioms checked_bid_booking
#print axioms posting_matches_owner
#print axioms owner_reconciliation
#print axioms ledger_budget
#print axioms final_budget
#print axioms pending_receiver
#print axioms pending_preview_can_fall

end Inv22
