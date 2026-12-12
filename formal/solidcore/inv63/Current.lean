import Inv63

namespace Inv63.Current

def store (memory : Nat → α) (key : Nat) (value : α) : Nat → α :=
  fun i => if i = key then value else memory i

structure Leaf where
  rep : Nat := 0
  commitment : Nat := 0
  batch : Nat := 0
  remaining : Nat := 0
  order : Nat := 0
  fees : Nat := 0
  retired : Bool := false
  repClaimed : Bool := false

structure Account where
  positionId : Nat := 0
  free : Nat := 0
  fees : Nat := 0
  target : Nat := 0
  exported : Bool := false

structure Cohort where
  positionId : Nat := 0
  remainingLots : Nat := 0
  repPerLot : Nat := 0
  commitmentPerLot : Nat := 0

structure Capital where
  accounts : Owner → Account := fun _ => {}
  holder : Nat → Owner := fun _ => 0
  leaves : Nat → Leaf := fun _ => {}
  cohort : Cohort := {}
  lastId : Nat := 0
  currentBatch : Nat := 0
  frozen : Bool := false

def Owned (s : Capital) : Prop :=
  ∀ owner, let id := (s.accounts owner).positionId
    id ≠ 0 → id ≤ s.lastId ∧ s.holder id = owner

def writeAccount (s : Capital) (owner : Owner) (a : Account) : Capital :=
  { s with accounts := store s.accounts owner a }

def writeLeaf (s : Capital) (id : Nat) (leaf : Leaf) : Capital :=
  { s with leaves := store s.leaves id leaf }

/-- The index assigns an owner and returns the fresh ID. Installing a cohort
uses this allocation without linking the adapter's capital account. -/
def allocate (s : Capital) (owner : Owner) (leaf : Leaf) : Nat × Capital :=
  let id := s.lastId + 1
  (id, { (writeLeaf s id leaf) with holder := store s.holder id owner, lastId := id })

def create (s : Capital) (owner : Owner) (leaf : Leaf) : Capital :=
  let (id, indexed) := allocate s owner leaf
  writeAccount indexed owner { s.accounts owner with positionId := id }

def activateCapital (s : Capital) (adapter : Owner) (lots : Nat) (clearing : Clearing) : Capital :=
  if lots = 0 then s else
    let (id, indexed) := allocate s adapter
      { rep := Source.winningAmount lots clearing.repPerLot
        commitment := Source.winningAmount lots clearing.commitmentPerLot }
    { indexed with cohort := ⟨id, lots, clearing.repPerLot, clearing.commitmentPerLot⟩ }

theorem activate_owned {s : Capital} (h : Owned s) (adapter : Owner) (lots : Nat)
    (clearing : Clearing) : Owned (activateCapital s adapter lots clearing) := by
  by_cases zero : lots = 0
  · simpa [activateCapital, zero] using h
  · intro owner id live
    have old := h owner (by simpa [id, activateCapital, zero, allocate, writeLeaf] using live)
    have fresh : (s.accounts owner).positionId ≠ s.lastId + 1 := by omega
    simpa [id, activateCapital, zero, allocate, writeLeaf, store, fresh, old.2] using
      Nat.le_trans old.1 (Nat.le_succ s.lastId)

private theorem writeAccount_owned {s : Capital} (h : Owned s) (owner : Owner)
    (a : Account) (ptr : a.positionId = 0 ∨ a.positionId = (s.accounts owner).positionId) :
    Owned (writeAccount s owner a) := by
  intro o id live
  by_cases same : o = owner
  · subst o
    simp [id, writeAccount, store] at live ⊢
    rcases ptr with zero | same
    · contradiction
    · rw [same] at live ⊢
      exact h owner live
  · simpa [id, writeAccount, store, same] using h o (by
      simpa [id, writeAccount, store, same] using live)

theorem create_owned {s : Capital} (h : Owned s) (owner : Owner) (leaf : Leaf) :
    Owned (create s owner leaf) := by
  intro o id live
  by_cases same : o = owner
  · subst o
    simp [id, create, allocate, writeAccount, writeLeaf, store]
  · have old := h o (by simpa [id, create, allocate, writeAccount, writeLeaf, store, same] using live)
    have fresh : (s.accounts o).positionId ≠ s.lastId + 1 := by omega
    simp [id, create, allocate, writeAccount, writeLeaf, store, same, fresh, old.2]
    omega

/-- The effective leaf includes the lazy retirement and fee state delivered by
the index at _touch. Claim clears the fee balance and marks retired REP paid. -/
def claimedLeaf (leaf : Leaf) : Leaf :=
  { leaf with fees := 0, repClaimed := leaf.repClaimed || leaf.retired }

def settle (s : Capital) (owner : Owner) : Capital :=
  let a := s.accounts owner
  let id := a.positionId
  if id = 0 then s else
    let leaf := s.leaves id
    let released := if leaf.retired && !leaf.repClaimed then leaf.rep else 0
    let commitment := if leaf.retired then 0 else leaf.commitment
    writeAccount (writeLeaf s id (claimedLeaf leaf))
      owner { a with
        positionId := if commitment = 0 then 0 else id
        free := a.free + released
        fees := a.fees + leaf.fees }

private theorem settle_lastId (s : Capital) (owner : Owner) :
    (settle s owner).lastId = s.lastId := by
  simp only [settle]
  split <;> rfl

theorem settle_owned {s : Capital} (h : Owned s) (owner : Owner) : Owned (settle s owner) := by
  simp only [settle]
  split
  · exact h
  · apply writeAccount_owned h
    by_cases retired : (s.leaves (s.accounts owner).positionId).retired
    · simp [retired]
    · by_cases zero : (s.leaves (s.accounts owner).positionId).commitment = 0 <;>
        simp [retired, zero]

def creditFees (s : Capital) (owner : Owner) (fees : Nat) : Capital :=
  writeAccount s owner { s.accounts owner with fees := (s.accounts owner).fees + fees }

def upsert (s : Capital) (owner : Owner) (fresh : Leaf) (update : Leaf → Leaf) : Capital :=
  let id := (s.accounts owner).positionId
  if id = 0 then create s owner fresh else writeLeaf s id (update (s.leaves id))

private theorem upsert_owned {s : Capital} (h : Owned s) (owner : Owner)
    (fresh : Leaf) (update : Leaf → Leaf) : Owned (upsert s owner fresh update) := by
  simp only [upsert]
  split
  · exact create_owned h owner fresh
  · exact h

def debit (s : Capital) (id rep commitment : Nat) : Capital :=
  let p := s.leaves id
  writeLeaf s id { p with rep := p.rep - rep, commitment := p.commitment - commitment }

/-- Winning claims settle before choosing the receiver slot. The cohort debit
precedes allocation or merge. Fees removed from the auction are a separate credit. -/
def install (s : Capital) (bidder : Owner) (cohort rep commitment fees : Nat) : Capital :=
  let settled := settle s bidder
  let claimed := writeLeaf settled cohort (claimedLeaf (settled.leaves cohort))
  let moved := upsert (debit claimed cohort rep commitment) bidder
    { rep, commitment } fun leaf =>
      { leaf with rep := leaf.rep + rep, commitment := leaf.commitment + commitment
                  remaining := if leaf.batch = 0 then leaf.remaining else leaf.remaining + commitment }
  creditFees moved bidder fees

theorem install_owned {s : Capital} (h : Owned s) (owner : Owner)
    (cohort rep commitment fees : Nat) : Owned (install s owner cohort rep commitment fees) := by
  simp only [install, creditFees]
  apply writeAccount_owned
  · apply upsert_owned
    exact settle_owned h owner
  · exact .inr rfl

theorem install_credit (s : Capital) (owner : Owner) (cohort rep commitment fees : Nat)
    (distinct : ((settle s owner).accounts owner).positionId ≠ cohort) :
    let prior := settle s owner
    let id := (prior.accounts owner).positionId
    let installed := install s owner cohort rep commitment fees
    let result := (installed.accounts owner).positionId
    let old := if id = 0 then ({} : Leaf) else prior.leaves id
    result ≠ 0 ∧ (installed.leaves result).rep = old.rep + rep ∧
      (installed.leaves result).commitment = old.commitment + commitment := by
  by_cases zero : ((settle s owner).accounts owner).positionId = 0
  · simp [install, upsert, creditFees, debit, create, allocate, writeAccount, writeLeaf, store, zero]
  · simp [install, upsert, creditFees, debit, writeAccount, writeLeaf, store, zero, distinct]

theorem install_debit (s : Capital) (owner : Owner) (cohort rep commitment fees : Nat)
    (allocated : cohort ≤ s.lastId)
    (distinct : ((settle s owner).accounts owner).positionId ≠ cohort) :
    let prior := settle s owner
    let installed := install s owner cohort rep commitment fees
    (installed.leaves cohort).rep = (prior.leaves cohort).rep - rep ∧
    (installed.leaves cohort).commitment = (prior.leaves cohort).commitment - commitment := by
  have last := settle_lastId s owner
  have fresh : cohort ≠ (settle s owner).lastId + 1 := by omega
  by_cases zero : ((settle s owner).accounts owner).positionId = 0
  · simp [install, upsert, creditFees, debit, create, allocate, writeAccount, writeLeaf, store,
      claimedLeaf, zero, fresh]
  · simp [install, upsert, creditFees, debit, writeAccount, writeLeaf, store, claimedLeaf, zero,
      Ne.symm distinct]

/-- The cure prefix and tree bookkeeping operate on leaf payloads. Given a
successful nonzero transfer plan, derive source and receiver balances from the
split or merge and the delegate's subsequent replacement and free REP writes. -/
def transfer (s : Capital) (id : Nat) (receiver : Owner)
    (rep commitment reward minimum newOrder : Nat) : Capital :=
  let settled := settle s receiver
  let a := settled.accounts receiver
  let source := settled.leaves id
  let residual := source.commitment - commitment
  let movedRemaining := source.remaining - residual
  let shrunk := debit settled id rep commitment
  let sourceLeaf := shrunk.leaves id
  let shrunk := writeLeaf shrunk id
    (if source.remaining ≠ 0 && residual ≤ source.remaining then
      { sourceLeaf with remaining := 0, batch := 0 } else sourceLeaf)
  let received := upsert shrunk receiver
    { rep := a.free + reward, commitment, batch := source.batch,
      remaining := if movedRemaining < minimum then 0 else movedRemaining,
      order := if source.batch = 0 then 0 else newOrder }
    fun leaf =>
      { leaf with
        rep := leaf.rep + (a.free + reward)
        commitment := leaf.commitment + commitment
        remaining := if leaf.batch ≠ 0 && minimum ≤ leaf.remaining + movedRemaining
          then leaf.remaining + movedRemaining else leaf.remaining
        order := if leaf.batch = 0 then leaf.order else newOrder }
  let paid := writeAccount received receiver { received.accounts receiver with free := 0 }
  let old := paid.accounts (paid.holder id)
  writeAccount paid (paid.holder id) { old with free := old.free + (rep - reward) }

theorem transfer_owned {s : Capital} (h : Owned s) (id : Nat) (receiver : Owner)
    (rep commitment reward minimum newOrder : Nat) :
    Owned (transfer s id receiver rep commitment reward minimum newOrder) := by
  simp only [transfer]
  apply writeAccount_owned
  · apply writeAccount_owned
    · apply upsert_owned
      exact settle_owned h receiver
    · exact .inr rfl
  · exact .inr rfl

theorem transfer_balances (s : Capital) (id : Nat) (receiver : Owner)
    (rep commitment reward minimum newOrder : Nat)
    (allocated : id ≤ s.lastId) (ownersDiffer : receiver ≠ s.holder id)
    (distinct : ((settle s receiver).accounts receiver).positionId ≠ id) :
    let prior := settle s receiver
    let a := prior.accounts receiver
    let before := if a.positionId = 0 then ({} : Leaf) else prior.leaves a.positionId
    let after := transfer s id receiver rep commitment reward minimum newOrder
    let result := (after.accounts receiver).positionId
    (after.leaves id).rep = (prior.leaves id).rep - rep ∧
    (after.leaves id).commitment = (prior.leaves id).commitment - commitment ∧
    (after.leaves result).rep = before.rep + (a.free + reward) ∧
    (after.leaves result).commitment = before.commitment + commitment := by
  have last := settle_lastId s receiver
  have fresh : id ≠ (settle s receiver).lastId + 1 := by omega
  have holder : (settle s receiver).holder = s.holder := by
    simp only [settle]
    split <;> rfl
  have away := Ne.symm distinct
  by_cases zero : ((settle s receiver).accounts receiver).positionId = 0
  · simp [transfer, upsert, create, allocate, debit, writeAccount, writeLeaf, store, zero, fresh, holder, ownersDiffer]
    split <;> simp
  · simp [transfer, upsert, debit, writeAccount, writeLeaf, store, zero, distinct, away, holder, ownersDiffer]
    split <;> simp

structure Choice where
  rep : Nat := 0
  commitment : Nat := 0
  batch : Nat := 0
  remaining : Nat := 0
  order : Nat := 0

def choose (s : Capital) (owner : Owner) : Choice :=
  let id := (s.accounts owner).positionId
  if id = 0 then {} else
    let p := s.leaves id
    { rep := p.rep, commitment := p.commitment,
      batch := if p.batch = 0 then 0 else if p.batch = s.currentBatch then 1 else 2,
      remaining := p.remaining, order := p.order }

def exportCapital (s : Capital) (owner : Owner) : Capital :=
  let settled := settle s owner
  writeAccount settled owner { settled.accounts owner with exported := true }

theorem export_read (s : Capital) (owner : Owner) (h : Owned s) :
    let after := exportCapital s owner
    let id := (after.accounts owner).positionId
    choose (settle s owner) owner = choose after owner ∧
    (id = 0 → choose after owner = {}) ∧
    (id ≠ 0 → after.holder id = owner ∧
      (choose after owner).rep = (after.leaves id).rep ∧
      (choose after owner).commitment = (after.leaves id).commitment) := by
  have owned := writeAccount_owned (settle_owned h owner) owner
    { (settle s owner).accounts owner with exported := true } (.inr rfl)
  constructor
  · simp [choose, exportCapital, writeAccount, store]
  constructor
  · intro clear
    simp [choose, clear]
  · intro live
    exact ⟨(owned owner live).2, by simp [choose, live], by simp [choose, live]⟩

theorem settle_account (s : Capital) (owner : Owner)
    (live : (s.accounts owner).positionId ≠ 0) :
    let a := s.accounts owner
    let leaf := s.leaves a.positionId
    let after := (settle s owner).accounts owner
    after.free = a.free + (if leaf.retired && !leaf.repClaimed then leaf.rep else 0) ∧
    after.fees = a.fees + leaf.fees ∧
    after.positionId = (if leaf.retired || leaf.commitment == 0 then 0 else a.positionId) := by
  by_cases retired : (s.leaves (s.accounts owner).positionId).retired <;>
    simp [settle, live, retired, writeAccount, writeLeaf, store]

def authorize (s : Capital) (owner : Owner) (commitment : Nat) : Capital :=
  let settled := settle s owner
  let a := settled.accounts owner
  let oldRep := if a.positionId = 0 then 0 else (settled.leaves a.positionId).rep
  let rep := a.free + oldRep
  let funded := writeAccount settled owner { a with free := 0 }
  upsert funded owner { rep, commitment } fun leaf => { leaf with rep, commitment }

def cure (s : Capital) (id removed : Nat) : Capital :=
  if removed = 0 then s else
    let leaf := s.leaves id
    let remaining := leaf.commitment - removed
    let freed := if remaining = 0 then leaf.rep else 0
    let next := { leaf with rep := leaf.rep - freed, commitment := remaining }
    let next := if next.remaining ≠ 0 && remaining ≤ next.remaining then
      { next with remaining := 0, batch := 0 } else next
    let owner := s.holder id
    let a := s.accounts owner
    writeAccount (writeLeaf s id next) owner { a with free := a.free + freed }

theorem cure_owned {s : Capital} (h : Owned s) (id removed : Nat) :
    Owned (cure s id removed) := by
  simp only [cure]
  split
  · exact h
  · apply writeAccount_owned
    · exact h
    · exact .inr rfl

/-- The accounting checkpoint supplies effective credits along each eligible
position's index path. Detached retired leaves have no eligible weight. -/
def checkpoint (s : Capital) (effectiveCredit : Nat → Nat) : Capital :=
  { s with leaves := fun id =>
      let leaf := s.leaves id
      if id ≠ 0 ∧ id ≤ s.lastId ∧ leaf.retired = false then
        { leaf with fees := leaf.fees + effectiveCredit id }
      else leaf }

def freeze (s : Capital) (effectiveCredit : Nat → Nat) : Capital :=
  if s.frozen then s else { checkpoint s effectiveCredit with frozen := true }

theorem freeze_owned {s : Capital} (h : Owned s) (effectiveCredit : Nat → Nat) :
    Owned (freeze s effectiveCredit) := by
  unfold freeze
  split <;> exact h

theorem freeze_export_account (s : Capital) (owner : Owner) (effectiveCredit : Nat → Nat)
    (owned : Owned s) (unfrozen : s.frozen = false)
    (live : (s.accounts owner).positionId ≠ 0) :
    let a := s.accounts owner
    let id := a.positionId
    let leaf := s.leaves id
    let frozen := freeze s effectiveCredit
    let exported := exportCapital frozen owner
    (frozen.accounts owner).positionId = id ∧
    (frozen.leaves id).fees = leaf.fees + (if leaf.retired then 0 else effectiveCredit id) ∧
    (exported.leaves id).fees = 0 ∧
    (exported.accounts owner).fees = a.fees + (leaf.fees + (if leaf.retired then 0 else effectiveCredit id)) ∧
    (exported.accounts owner).positionId =
      (if leaf.retired || leaf.commitment == 0 then 0 else id) := by
  have allocated := (owned owner live).1
  by_cases retired : (s.leaves (s.accounts owner).positionId).retired <;>
    simp [freeze, checkpoint, exportCapital, settle, unfrozen, live, allocated, retired,
      writeAccount, writeLeaf, claimedLeaf, store]

inductive Mutation : Capital → Capital → Prop where
  | settleOwner : Mutation s (settle s owner)
  | authorize : Mutation s (Current.authorize s owner commitment)
  | importChoice (empty : (s.accounts owner).positionId = 0) :
      Mutation s (create (writeAccount s owner { s.accounts owner with target := target }) owner leaf)
  | curePosition {id : Nat} : Mutation s (cure s id removed)
  | takeOver {id rep : Nat} (distinct : (s.holder id) ≠ receiver) (allocated : id ≤ s.lastId) :
      Mutation s (transfer s id receiver rep commitment reward minimum newOrder)
  | queueFullRetirement {id batch order : Nat}
      (active : (s.leaves id).batch = 0) (live : 0 < (s.leaves id).commitment)
      (queued : batch ≠ 0) (ordered : order ≠ 0) :
      Mutation s (writeLeaf s id { s.leaves id with batch, order, remaining := 0 })
  | serveFullRetirement {id : Nat} (queued : (s.leaves id).batch ≠ 0)
      (full : (s.leaves id).remaining = 0) :
      Mutation s (writeLeaf s id { s.leaves id with retired := true })
  -- Effective index writes by retirement, cure, withdrawal and maintenance.
  | indexWrite {id : Nat} : Mutation s (writeLeaf s id leaf)
  | checkpoint : Mutation s (checkpoint s effectiveCredit)
  | freeze : Mutation s (freeze s effectiveCredit)
  | promote : Mutation s { s with currentBatch := batch }
  -- Owner-account writes besides the pointer (for example a deposit or fee payment).
  | ownerWrite (same : account.positionId = (s.accounts owner).positionId)
      (exported : account.exported = (s.accounts owner).exported) :
      Mutation s (writeAccount s owner account)

theorem mutation_owned {s t : Capital} (h : Owned s) (step : Mutation s t) : Owned t := by
  cases step with
  | settleOwner => exact settle_owned h _
  | authorize =>
    apply upsert_owned
    exact writeAccount_owned (settle_owned h _) _ _ (.inr rfl)
  | importChoice =>
    apply create_owned
    apply writeAccount_owned h
    exact .inr rfl
  | curePosition => exact cure_owned h _ _
  | takeOver => exact transfer_owned h _ _ _ _ _ _ _
  | queueFullRetirement | serveFullRetirement | indexWrite | promote | checkpoint => exact h
  | freeze => exact freeze_owned h _
  | ownerWrite same _ => exact writeAccount_owned h _ _ (.inr same)

def claimCapital (s : Capital) (clearing : Clearing) (id : BidId) (owner : Owner)
    (fees : Nat) : Capital :=
  let filled := clearing.filledLots id
  if filled = 0 then s else
    let cohort := s.cohort
    let installed := install s owner cohort.positionId
      (Source.winningAmount filled cohort.repPerLot)
      (Source.winningAmount filled cohort.commitmentPerLot) fees
    { installed with cohort := { cohort with remainingLots := cohort.remainingLots - filled } }

theorem claim_owned {s : Capital} (h : Owned s) (clearing : Clearing) (id : BidId)
    (owner : Owner) (fees : Nat) : Owned (claimCapital s clearing id owner fees) := by
  simp only [claimCapital]
  split
  · exact h
  · exact install_owned h _ _ _ _ _

/-- Source-leaf checks at moveRepairAuctionShare, after bidder settlement.
The subsequent cohort fee claim changes fee fields only on this live leaf. -/
def CanSplit (s : Capital) (owner : Owner) (lots : Nat) : Prop :=
  let leaf := (settle s owner).leaves s.cohort.positionId
  let rep := Source.winningAmount lots s.cohort.repPerLot
  let commitment := Source.winningAmount lots s.cohort.commitmentPerLot
  leaf.batch = 0 ∧ leaf.retired = false ∧ 0 < rep ∧ rep ≤ leaf.rep ∧
    0 < commitment ∧ commitment ≤ leaf.commitment ∧
    leaf.rep * commitment = rep * leaf.commitment

theorem claim_cohort_debit (s : Capital) (clearing : Clearing) (id : BidId) (owner : Owner)
    (fees : Nat) (positive : 0 < clearing.filledLots id)
    (canSplit : CanSplit s owner (clearing.filledLots id))
    (allocated : s.cohort.positionId ≤ s.lastId)
    (distinct : ((settle s owner).accounts owner).positionId ≠ s.cohort.positionId) :
    let filled := clearing.filledLots id
    let prior := (settle s owner).leaves s.cohort.positionId
    let claimed := claimCapital s clearing id owner fees
    let remaining := claimed.leaves s.cohort.positionId
    claimed.cohort.positionId = s.cohort.positionId ∧
    claimed.cohort.remainingLots = s.cohort.remainingLots - filled ∧
    remaining.rep + Source.winningAmount filled s.cohort.repPerLot = prior.rep ∧
    remaining.commitment + Source.winningAmount filled s.cohort.commitmentPerLot = prior.commitment := by
  obtain ⟨_, _, _, repFits, _, commitmentFits, _⟩ := canSplit
  have debit := install_debit s owner s.cohort.positionId
      (Source.winningAmount (clearing.filledLots id) s.cohort.repPerLot)
      (Source.winningAmount (clearing.filledLots id) s.cohort.commitmentPerLot) fees allocated distinct
  simpa only [claimCapital, Nat.ne_of_gt positive, ite_false, true_and] using
    And.intro ((congrArg (· + _) debit.1).trans (Nat.sub_add_cancel repFits) : _)
      ((congrArg (· + _) debit.2).trans (Nat.sub_add_cancel commitmentFits) : _)

structure World where
  pending : State
  capital : Capital

def firstClaimWorld (p : State) (s : Capital) (before after : List Bid)
    (clearing : Clearing) (id : BidId) (owner : Owner) (fees : Nat) : World :=
  let capital := claimCapital s clearing id owner fees
  let position := (capital.accounts owner).positionId
  ⟨{ p with bids := before ++ ⟨id, owner, .claimed (installReceipt clearing id owner position)⟩ :: after
            count := Source.unregister p.count owner }, capital⟩

inductive Output where
  | none
  | position (id : Nat)
  | choice (position : Choice) (target : Nat)

def exportOutput (s : Capital) (owner : Owner) : Output :=
  let settled := settle s owner
  let target := (settled.accounts owner).target
  .choice (choose settled owner) (if target = 0 then Source.bpsDenominator else target)

inductive Step : World → Event → Output → World → Prop where
  | submit {id : BidId} (h : Inv63.Step p (.submit id owner) q) :
      Step ⟨p, s⟩ (.submit id owner) .none ⟨q, s⟩
  | activate (clearing : Clearing) (adapter : Owner) (lots : Nat) (first : p.clearing = none) :
      Step ⟨p, s⟩ .activate .none
        ⟨{ p with clearing := some clearing }, activateCapital s adapter lots clearing⟩
  | firstClaim {id : BidId} (before after : List Bid) (clearing : Clearing) (fees : Nat)
      (found : p.bids = before ++ ⟨id, owner, .pending⟩ :: after)
      (activated : p.clearing = some clearing) (canDecrement : 0 < p.count owner)
      (unexported : 0 < clearing.filledLots id → (s.accounts owner).exported = false)
      (funded : 0 < clearing.filledLots id →
        s.cohort.positionId ≠ 0 ∧ s.cohort.positionId ≤ s.lastId ∧
          clearing.filledLots id ≤ s.cohort.remainingLots ∧ CanSplit s owner (clearing.filledLots id))
      (distinct : 0 < clearing.filledLots id →
        ((settle s owner).accounts owner).positionId ≠ s.cohort.positionId) :
      Step ⟨p, s⟩ (.claim id) (.position ((claimCapital s clearing id owner fees).accounts owner).positionId)
        (firstClaimWorld p s before after clearing id owner fees)
  | repeatClaim {id : BidId} (found : ⟨id, owner, .claimed receipt⟩ ∈ p.bids) :
      Step ⟨p, s⟩ (.claim id) (.position (s.accounts owner).positionId) ⟨p, s⟩
  | mutate (h : Mutation s t) : Step ⟨p, s⟩ .frame .none ⟨p, t⟩
  | exportChoice (effectiveCredit : Nat → Nat) (unexported : (s.accounts owner).exported = false)
      (guard : Source.mayExport p.count owner) :
      Step ⟨p, s⟩ (.exportChoice owner) (exportOutput (freeze s effectiveCredit) owner)
        ⟨p, exportCapital (freeze s effectiveCredit) owner⟩

/-- The batch wrapper applies a single checkpoint, then runs the same
materialization transition for each bid in calldata order. -/
inductive BatchItems : World → List BidId → List Nat → World → Prop where
  | nil : BatchItems w [] [] w
  | cons {id : Nat} : Step w (.claim bid) (.position id) v →
      BatchItems v bids positions t → BatchItems w (bid :: bids) (id :: positions) t

def Batch (w : World) (credit : Nat → Nat) (bids : List BidId)
    (positions : List Nat) (after : World) : Prop :=
  BatchItems ⟨w.pending, checkpoint w.capital credit⟩ bids positions after

/-- The canonical adapter resolves one record for each bid ID. Any successful
dispatch for an already claimed record returns its owner's pointer and frames
the entire post-checkpoint state. -/
theorem repeat_item_unchanged {p : State} {s : Capital} {bid : BidId} {owner : Owner}
    {receipt : Option Installation} {id : Nat} {after : World}
    (canonical : ∀ b ∈ p.bids, b.id = bid → b = ⟨bid, owner, .claimed receipt⟩)
    (step : Step ⟨p, s⟩ (.claim bid) (.position id) after) :
    after = ⟨p, s⟩ ∧ id = (s.accounts owner).positionId := by
  cases step with
  | firstClaim before tail _ _ found _ _ _ _ _ =>
    rename_i bidder _ _ _ _ _ _ _
    have member := canonical ⟨bid, bidder, .pending⟩ (by rw [found]; simp) rfl
    cases member
  | repeatClaim found =>
    have same := canonical _ found rfl
    cases same
    exact ⟨rfl, rfl⟩

theorem batch_repeat_unchanged {p : State} {s : Capital} {credit : Nat → Nat}
    {bid : BidId} {owner : Owner} {receipt : Option Installation}
    {ids : List Nat} {after : World}
    (canonical : ∀ b ∈ p.bids, b.id = bid → b = ⟨bid, owner, .claimed receipt⟩)
    (batch : Batch ⟨p, s⟩ credit [bid, bid] ids after) :
    after = ⟨p, checkpoint s credit⟩ ∧
    ids = [(s.accounts owner).positionId, (s.accounts owner).positionId] := by
  unfold Batch at batch
  cases batch with
  | cons first tail =>
    obtain ⟨rfl, rfl⟩ := repeat_item_unchanged canonical first
    cases tail with
    | cons second done =>
      obtain ⟨rfl, rfl⟩ := repeat_item_unchanged canonical second
      cases done
      exact ⟨rfl, rfl⟩

/-- After the wrapper checkpoint, even consecutive copies of a claimed bid
return the same pointer without writing the position, count, or credited fees. -/
theorem batch_repeat_claim (p : State) (s : Capital) (credit : Nat → Nat)
    (bid : BidId) (owner : Owner) (receipt : Option Installation)
    (found : ⟨bid, owner, .claimed receipt⟩ ∈ p.bids)
    (live : (s.accounts owner).positionId ≠ 0)
    (allocated : (s.accounts owner).positionId ≤ s.lastId)
    (active : (s.leaves (s.accounts owner).positionId).retired = false) :
    let id := (s.accounts owner).positionId
    let after := checkpoint s credit
    Batch ⟨p, s⟩ credit [bid, bid] [id, id] ⟨p, after⟩ ∧
    (after.accounts owner).positionId = id ∧
    (after.leaves id).rep = (s.leaves id).rep ∧
    (after.leaves id).commitment = (s.leaves id).commitment ∧
    (after.leaves id).fees = (s.leaves id).fees + credit id ∧
    after.cohort = s.cohort := by
  refine ⟨.cons (.repeatClaim found) (.cons (.repeatClaim found) .nil), ?_⟩
  simp [checkpoint, live, allocated, active]

/-- Settlement on the successful export transition uses the owner's original
pointer and reads the effective leaf after the freeze checkpoint. -/
def ExportBalances (s frozen after : Capital) (owner : Owner) : Prop :=
  let a := s.accounts owner
  let leaf := frozen.leaves a.positionId
  (after.accounts owner).free =
    a.free + (if a.positionId ≠ 0 && leaf.retired && !leaf.repClaimed then leaf.rep else 0) ∧
  (after.accounts owner).fees = a.fees + (if a.positionId = 0 then 0 else leaf.fees)

private theorem export_balances (s : Capital) (owner : Owner) (credit : Nat → Nat) :
    ExportBalances s (freeze s credit) (exportCapital (freeze s credit) owner) owner := by
  have accounts : (freeze s credit).accounts = s.accounts := by
    unfold freeze
    split <;> rfl
  by_cases zero : (s.accounts owner).positionId = 0 <;>
    simp [ExportBalances, exportCapital, settle, writeAccount, writeLeaf, store, accounts, zero]

theorem export_step_balances {p : State} {s : Capital} {owner : Owner} {output : Output}
    {after : World} (step : Step ⟨p, s⟩ (.exportChoice owner) output after) :
    ∃ credit, ExportBalances s (freeze s credit) after.capital owner := by
  cases step with
  | exportChoice credit _ _ => exact ⟨credit, export_balances s owner credit⟩

/-- The coordinator checks the returned pledged REP before it records the
choice and imports into the child. A failed suffix restores the entry world.
The projection observes the parent ledger and pending bid counts. -/
def finishChoice (entry ledgerExit : World) (position : Choice) (suffixCommits : Bool) : World :=
  if position.rep = 0 then entry else if suffixCommits then ledgerExit else entry

theorem committed_choice_balances {p : State} {s : Capital} {owner target : Nat}
    {position : Choice} {ledgerExit : World}
    (ledger : Step ⟨p, s⟩ (.exportChoice owner) (.choice position target) ledgerExit)
    (positive : position.rep ≠ 0) :
    ∃ credit, ExportBalances s (freeze s credit)
      (finishChoice ⟨p, s⟩ ledgerExit position true).capital owner := by
  simpa [finishChoice, positive] using export_step_balances ledger

theorem project {w v : World} {event : Event} {returned : Output}
    (step : Step w event returned v) : Inv63.Step w.pending event v.pending := by
  cases step with
  | submit h => exact h
  | activate clearing _ _ first => exact .activate _ clearing first
  | firstClaim before after clearing fees found activated canDecrement _unexported _funded distinct =>
    apply Inv63.Step.firstClaim _ before after _ _ clearing _ found activated canDecrement
    intro positive
    rename_i owner s p id
    have credited := install_credit s owner s.cohort.positionId
      (Source.winningAmount (clearing.filledLots id) s.cohort.repPerLot)
      (Source.winningAmount (clearing.filledLots id) s.cohort.commitmentPerLot) fees (distinct positive)
    exact Nat.pos_of_ne_zero (by
      simpa [claimCapital, Nat.ne_of_gt positive] using credited.1)
  | repeatClaim found => exact .repeatClaim _ _ _ _ found
  | mutate => exact .frame _
  | exportChoice _ _ guard => exact .exportChoice _ _ guard

private def ordinaryEvent : Event → Bool
  | .exportChoice _ => false
  | _ => true

inductive History : List Event → World → Prop where
  | empty : History [] ⟨initial, {}⟩
  | next : History events w → Step w event returned v →
      (ordinary : ordinaryEvent event = true := by rfl) → History (event :: events) v
  | choice {position : Choice} : History events w →
      Step w (.exportChoice owner) (.choice position target) ledgerExit →
      position.rep ≠ 0 → History (.exportChoice owner :: events) (finishChoice w ledgerExit position true)
  | rollback : History events w → History (.frame :: events) w

theorem choice_rollback {events w owner position target ledgerExit}
    (prior : History events w)
    (_ledger : Step w (.exportChoice owner) (.choice position target) ledgerExit)
    (suffixCommits : Bool) (failed : position.rep = 0 ∨ suffixCommits = false) :
    finishChoice w ledgerExit position suffixCommits = w ∧
    History (.frame :: events) (finishChoice w ledgerExit position suffixCommits) := by
  have undo : finishChoice w ledgerExit position suffixCommits = w := by
    rcases failed with zero | failed
    · simp [finishChoice, zero]
    · simp [finishChoice, failed]
  exact ⟨undo, by rw [undo]; exact History.rollback prior⟩

theorem history_sound {events : List Event} {w : World} (trace : History events w) :
    Inv63.Trace events w.pending ∧ Owned w.capital := by
  induction trace with
  | empty => exact ⟨.initial, by simp [Owned]⟩
  | rollback _ ih => exact ⟨.next ih.1 (.frame _), ih.2⟩
  | next _ step ordinary ih =>
    refine ⟨.next ih.1 (project step), ?_⟩
    have owned := ih.2
    cases step with
    | submit | repeatClaim => exact owned
    | activate => exact activate_owned owned _ _ _
    | firstClaim => exact claim_owned owned _ _ _ _
    | mutate h => exact mutation_owned owned h
    | exportChoice => contradiction
  | choice _ step positive ih =>
    simp only [finishChoice, ite_eq_right positive, ite_true]
    refine ⟨.next ih.1 (project step), ?_⟩
    cases step
    apply writeAccount_owned
    · exact settle_owned (freeze_owned ih.2 _) _
    · exact .inr rfl

/-- The guard uses the bid history, whereas the output uses the account read
after settlement. They share the owner key but draw from different writes. -/
theorem revised_export {events : List Event} {p : State} {s : Capital} {owner : Owner}
    (history : History events ⟨p, s⟩) (effectiveCredit : Nat → Nat)
    (unexported : (s.accounts owner).exported = false)
    (guard : Source.mayExport p.count owner) :
    let frozen := freeze s effectiveCredit
    let settled := settle frozen owner
    let after := exportCapital frozen owner
    let id := (settled.accounts owner).positionId
    (∀ bidId, (bidId, owner) ∈ events.foldr recordSubmission [] →
      ∃ bid ∈ p.bids, bid.id = bidId ∧ bid.owner = owner ∧
        ∃ clearing receipt, bid.status = .claimed receipt ∧ p.clearing = some clearing ∧
          InstallationMatches clearing bidId owner receipt) ∧
    Step ⟨p, s⟩ (.exportChoice owner)
      (.choice (choose after owner)
        (if (after.accounts owner).target = 0 then Source.bpsDenominator else (after.accounts owner).target))
      ⟨p, after⟩ ∧
    ExportBalances s frozen after owner ∧
    (id = 0 → choose settled owner = {}) ∧
    (id ≠ 0 → settled.holder id = owner ∧
      choose settled owner =
        ⟨(settled.leaves id).rep, (settled.leaves id).commitment,
          (if (settled.leaves id).batch = 0 then 0
            else if (settled.leaves id).batch = settled.currentBatch then 1 else 2),
          (settled.leaves id).remaining, (settled.leaves id).order⟩) := by
  obtain ⟨trace, owned⟩ := history_sound history
  refine ⟨export_submitted_history trace (project (.exportChoice effectiveCredit unexported guard)),
    ?_, ?_, ?_, ?_⟩
  · have step := Step.exportChoice effectiveCredit unexported guard
    have read := export_read (freeze s effectiveCredit) owner (freeze_owned owned effectiveCredit)
    simpa [exportOutput, read.1, exportCapital, writeAccount, store] using step
  · exact export_balances s owner effectiveCredit
  · intro clear
    simp [choose, clear]
  · intro live
    exact ⟨(settle_owned (freeze_owned owned effectiveCredit) owner owner live).2, by simp [choose, live]⟩

/-- The coordinator's committed payload, account credits and historical bid
receipts all belong to the same call and owner. -/
theorem committed_export {events : List Event} {p : State} {s : Capital}
    {owner target : Nat} {position : Choice} {ledgerExit : World}
    (prior : History events ⟨p, s⟩)
    (ledger : Step ⟨p, s⟩ (.exportChoice owner) (.choice position target) ledgerExit)
    (positive : position.rep ≠ 0) :
    let committed := finishChoice ⟨p, s⟩ ledgerExit position true
    let id := (committed.capital.accounts owner).positionId
    History (.exportChoice owner :: events) committed ∧ p.count owner = 0 ∧
    id ≠ 0 ∧ committed.capital.holder id = owner ∧ position = choose committed.capital owner ∧
    (∃ credit, ExportBalances s (freeze s credit) committed.capital owner) ∧
    (∀ bidId, (bidId, owner) ∈ events.foldr recordSubmission [] →
      ∃ bid ∈ p.bids, bid.id = bidId ∧ bid.owner = owner ∧
        ∃ clearing receipt, bid.status = .claimed receipt ∧ p.clearing = some clearing ∧
          InstallationMatches clearing bidId owner receipt) := by
  have receipts := export_submitted_history (history_sound prior).1 (project ledger)
  have balances := committed_choice_balances ledger positive
  refine ⟨.choice prior ledger positive, ?_⟩
  simp only [finishChoice, positive, ite_false, ite_true] at balances ⊢
  generalize eq : Output.choice position target = out at ledger
  cases ledger with
  | exportChoice credit unexported guard =>
    have selected := (Output.choice.inj eq).1
    have read := export_read (freeze s credit) owner (freeze_owned (history_sound prior).2 credit)
    have payload := selected.trans read.1
    have live : ((exportCapital (freeze s credit) owner).accounts owner).positionId ≠ 0 := by
      intro zero
      exact positive (congrArg Choice.rep (payload.trans (read.2.1 zero)))
    exact ⟨guard, live, (read.2.2 live).1, payload, balances, receipts⟩

theorem pending_blocks_choice {events : List Event} {w v : World} {owner : Owner}
    {output : Output} {bid : Bid} (history : History events w)
    (found : bid ∈ w.pending.bids) (own : bid.owner = owner) (pending : bid.status = .pending) :
    ¬ Step w (.exportChoice owner) output v := by
  intro step
  have trace := (history_sound history).1
  exact pending_blocks_export (submitted_history trace).2 found own pending (project step)

theorem zero_fill (p : State) (s : Capital) (before after : List Bid) (clearing : Clearing)
    (id : BidId) (owner : Owner) (fees : Nat) (zero : clearing.filledLots id = 0) :
    let next := firstClaimWorld p s before after clearing id owner fees
    next.capital = s ∧ next.pending.count owner = p.count owner - 1 ∧
    next.pending.bids = before ++ ⟨id, owner, .claimed none⟩ :: after := by
  simp [firstClaimWorld, claimCapital, installReceipt, Source.unregister, zero]

/-- The allocated repair cohort belongs to the one activated clearing.
A zero-lot activation preserves the unallocated cohort. -/
def RatesAgree (p : State) (c : Cohort) : Prop :=
  c.positionId ≠ 0 → ∃ clearing, p.clearing = some clearing ∧
    c.repPerLot = clearing.repPerLot ∧ c.commitmentPerLot = clearing.commitmentPerLot

private theorem settle_cohort (s : Capital) (owner : Owner) : (settle s owner).cohort = s.cohort := by
  simp only [settle]
  split <;> rfl

private theorem upsert_cohort (s : Capital) (owner : Owner) (leaf : Leaf) (update : Leaf → Leaf) :
    (upsert s owner leaf update).cohort = s.cohort := by simp only [upsert]; split <;> rfl

private theorem freeze_cohort (s : Capital) (credit : Nat → Nat) :
    (freeze s credit).cohort = s.cohort := by unfold freeze; split <;> rfl

private theorem mutation_cohort {s t : Capital} (step : Mutation s t) : t.cohort = s.cohort := by
  cases step with
  | settleOwner => apply settle_cohort
  | authorize => simp only [authorize, upsert_cohort, writeAccount, settle_cohort]
  | takeOver => simp only [transfer, writeAccount, upsert_cohort, writeLeaf, debit, settle_cohort]
  | curePosition => unfold cure; split <;> rfl
  | freeze => apply freeze_cohort
  | importChoice | queueFullRetirement | serveFullRetirement | indexWrite | promote | checkpoint | ownerWrite => rfl

private theorem rates_step {w v event output} (step : Step w event output v)
    (rates : RatesAgree w.pending w.capital.cohort) : RatesAgree v.pending v.capital.cohort := by
  cases step with
  | submit h => cases h; exact rates
  | activate clearing adapter lots first =>
    unfold activateCapital
    split
    · intro allocated
      obtain ⟨_, hit, _⟩ := rates allocated
      simp_all
    · exact fun _ => ⟨clearing, rfl, rfl, rfl⟩
  | firstClaim before after clearing fees found activated canDecrement unexported funded distinct =>
    unfold firstClaimWorld claimCapital
    dsimp only
    split <;> exact rates
  | repeatClaim => exact rates
  | mutate h => simpa only [mutation_cohort h] using rates
  | exportChoice =>
    simpa only [exportCapital, writeAccount, settle_cohort, freeze_cohort] using rates

theorem history_rates {events w} (history : History events w) : RatesAgree w.pending w.capital.cohort := by
  induction history with
  | empty => intro nonzero; exact False.elim (nonzero rfl)
  | next _ step _ ih => exact rates_step step ih
  | rollback _ ih => exact ih
  | choice _ step positive ih => simpa [finishChoice, positive] using rates_step step ih

theorem positive_fill {events : List Event} {p : State} (s : Capital) (clearing : Clearing) (id : BidId) (owner : Owner)
    (fees : Nat) (positive : 0 < clearing.filledLots id)
    (history : History events ⟨p, s⟩) (activated : p.clearing = some clearing)
    (allocated : s.cohort.positionId ≠ 0)
    (distinct : ((settle s owner).accounts owner).positionId ≠ s.cohort.positionId) :
    let prior := settle s owner
    let old := if (prior.accounts owner).positionId = 0 then ({} : Leaf)
      else prior.leaves (prior.accounts owner).positionId
    let next := claimCapital s clearing id owner fees
    let result := (next.accounts owner).positionId
    InstallationMatches clearing id owner (installReceipt clearing id owner result) ∧
    (next.leaves result).rep = old.rep + clearing.filledLots id * clearing.repPerLot ∧
    (next.leaves result).commitment =
      old.commitment + clearing.filledLots id * clearing.commitmentPerLot := by
  obtain ⟨stored, hit, repRate, commitmentRate⟩ := history_rates history allocated
  change s.cohort.repPerLot = stored.repPerLot at repRate
  change s.cohort.commitmentPerLot = stored.commitmentPerLot at commitmentRate
  have same := Option.some.inj (hit.symm.trans activated)
  subst stored
  have credit := install_credit s owner s.cohort.positionId
    (Source.winningAmount (clearing.filledLots id) clearing.repPerLot)
    (Source.winningAmount (clearing.filledLots id) clearing.commitmentPerLot) fees distinct
  simp only [claimCapital, Nat.ne_of_gt positive, ite_false, repRate, commitmentRate]
  exact ⟨installReceipt_matches _ _ _ _ (fun _ => Nat.pos_of_ne_zero credit.1), credit.2⟩

theorem repeat_claim (p : State) (s : Capital) (id : BidId) (owner : Owner)
    (receipt : Option Installation) (found : ⟨id, owner, .claimed receipt⟩ ∈ p.bids) :
    Step ⟨p, s⟩ (.claim id) (.position (s.accounts owner).positionId) ⟨p, s⟩ :=
  .repeatClaim found

/-- The wrapper forwards the actual claim return ID. The cure and subsequent
transfer use that same ID. A cure-only suffix has no transfer write. -/
theorem bid_takeover {events : List Event} {p q : State} {s t : Capital}
    {bid : BidId} {id : Nat} (history : History events ⟨p, s⟩)
    (claim : Step ⟨p, s⟩ (.claim bid) (.position id) ⟨q, t⟩)
    (removed : Nat) {receiver : Owner} {commitment reward minimum newOrder : Nat}
    (sourceMax repairPrice : Nat)
    (repaired : (commitment = 0) ↔
      removed ≠ 0 ∧ (((cure t id removed).leaves id).commitment = 0 ∨ sourceMax ≥ repairPrice))
    (transferInputs : commitment ≠ 0 →
      (cure t id removed).holder id ≠ receiver ∧ id ≤ (cure t id removed).lastId) :
    let cured := cure t id removed
    let source := cured.leaves id
    let debit := if commitment = source.commitment then source.rep else reward
    if removed ≠ 0 ∧ (source.commitment = 0 ∨ sourceMax ≥ repairPrice) then
      commitment = 0 ∧ History (.frame :: .claim bid :: events) ⟨q, cured⟩
    else
      commitment ≠ 0 ∧ History (.frame :: .frame :: .claim bid :: events)
        ⟨q, transfer cured id receiver debit commitment reward minimum newOrder⟩ := by
  have curedHistory : History (.frame :: .claim bid :: events) ⟨q, cure t id removed⟩ :=
    .next (.next history claim) (.mutate .curePosition)
  dsimp only
  split
  · rename_i h
    exact ⟨repaired.mpr h, curedHistory⟩
  · rename_i h
    have pos : commitment ≠ 0 := fun zero => h (repaired.mp zero)
    exact ⟨pos, .next curedHistory (.mutate (.takeOver (transferInputs pos).1 (transferInputs pos).2))⟩

private def exampleClearing : Clearing :=
  ⟨fun id => if id = 1 then 2 else if id = 2 then 3 else 0, 7, 11⟩

private def submitted (s : State) (id : BidId) (owner : Owner) : State :=
  { s with bids := ⟨id, owner, .pending⟩ :: s.bids, count := Source.register s.count owner }

private def exampleSubmitted : State := submitted (submitted initial 1 10) 2 20
private def examplePending : State := { exampleSubmitted with clearing := some exampleClearing }
private def exampleCapital : Capital := activateCapital {} 99 5 exampleClearing
private def exampleClaimed : World :=
  firstClaimWorld examplePending exampleCapital [⟨2, 20, .pending⟩] [] exampleClearing 1 10 0
/-- The outstanding lots alone do not authorize a split. -/
theorem depleted_leaf_blocks_claim :
    let short := writeLeaf exampleCapital 1 { exampleCapital.leaves 1 with rep := 13 }
    short.cohort.remainingLots = 5 ∧
    ∀ output after, ¬ Step ⟨examplePending, short⟩ (.claim 1) output after := by
  refine ⟨rfl, ?_⟩
  intro output after step
  cases step with
  | firstClaim before tail clearing fees found activated _ _ funded _ =>
    have eq : exampleClearing = clearing := Option.some.inj activated
    subst clearing
    have split := (funded (by decide)).2.2.2
    have fit := split.2.2.2.1
    change 14 ≤ 13 at fit
    omega
  | repeatClaim found =>
    simp [examplePending, exampleSubmitted, submitted, initial] at found

private def exampleCredit (id : Nat) : Nat := if id = 2 then 6 else if id = 1 then 9 else 0

/-- Two bids fill five lots. The first claim consumes two of those lots, and a
later checkpoint distributes fees in the same 2:3 ratio before export. -/
theorem activation_to_export_trace :
    let s := exampleClaimed.capital
    let frozen := freeze s exampleCredit
    let exported := exportCapital frozen 10
    History [.claim 1, .activate, .submit 2 20, .submit 1 10] exampleClaimed ∧
    Step exampleClaimed (.exportChoice 10) (.choice ⟨14, 22, 0, 0, 0⟩ Source.bpsDenominator)
      ⟨exampleClaimed.pending, exported⟩ ∧
    History [.exportChoice 10, .claim 1, .activate, .submit 2 20, .submit 1 10]
      ⟨exampleClaimed.pending, exported⟩ ∧
    Owned s ∧
    exampleCapital.cohort = ⟨1, 5, 7, 11⟩ ∧
    (exampleCapital.leaves 1).rep = 35 ∧ (exampleCapital.leaves 1).commitment = 55 ∧
    s.cohort = ⟨1, 3, 7, 11⟩ ∧ s.lastId = 2 ∧
    s.holder 1 = 99 ∧ (s.accounts 99).positionId = 0 ∧ (s.accounts 20).positionId = 0 ∧
    (s.leaves 1).rep = 21 ∧ (s.leaves 1).commitment = 33 ∧
    s.holder 2 = 10 ∧ (s.accounts 10).positionId = 2 ∧
    (s.leaves 2).fees = 0 ∧ (s.accounts 10).fees = 0 ∧ s.frozen = false ∧
    frozen.frozen = true ∧ (frozen.leaves 2).fees = 6 ∧ (frozen.accounts 10).fees = 0 ∧
    (exported.accounts 10).positionId = 2 ∧ (exported.accounts 10).fees = 6 ∧
    (exported.accounts 10).exported = true ∧ (exported.leaves 2).fees = 0 ∧
    (exported.leaves 1).fees = 9 ∧
    let committed := finishChoice exampleClaimed ⟨exampleClaimed.pending, exported⟩
      ⟨14, 22, 0, 0, 0⟩ true
    (committed.capital.accounts 10).free = 0 ∧ (committed.capital.accounts 10).fees = 6 := by
  have first : History [.submit 1 10] ⟨submitted initial 1 10, {}⟩ :=
    .next .empty (.submit (.submit _ _ _ (by simp [initial]) rfl (by decide)))
  have second : History [.submit 2 20, .submit 1 10] ⟨exampleSubmitted, {}⟩ :=
    .next first (.submit (.submit _ _ _ (by simp [submitted, initial]) rfl (by decide)))
  have activated : History [.activate, .submit 2 20, .submit 1 10] ⟨examplePending, exampleCapital⟩ :=
    .next second (.activate exampleClearing 99 5 rfl)
  have claim : Step ⟨examplePending, exampleCapital⟩ (.claim 1) (.position 2) exampleClaimed :=
    .firstClaim (p := examplePending) (s := exampleCapital) (id := 1) (owner := 10)
      [⟨2, 20, .pending⟩] [] exampleClearing 0 rfl rfl (by decide)
      (fun _ => rfl) (fun _ => by unfold CanSplit; decide) (fun _ => by decide)
  have history := History.next activated claim
  have ledger : Step exampleClaimed (.exportChoice 10)
      (.choice ⟨14, 22, 0, 0, 0⟩ Source.bpsDenominator)
      ⟨exampleClaimed.pending, exportCapital (freeze exampleClaimed.capital exampleCredit) 10⟩ :=
    .exportChoice exampleCredit rfl rfl
  refine ⟨history, ledger, History.choice history ledger (by decide),
    (history_sound history).2, ?_⟩
  repeat' first | apply And.intro | rfl

private def exampleEvents : List Event := [.claim 1, .activate, .submit 2 20, .submit 1 10]

/-- The selected bid was already claimed. Materialization returns its live
position ID in both calls. A complete cure exits before receiver settlement;
a positive repair takes the transfer path using that same returned ID. -/
theorem takeover_suffixes :
    let w := exampleClaimed
    let cured := cure w.capital 2 22
    let moved := transfer w.capital 2 20 1 11 1 1 0
    History (.frame :: .claim 1 :: exampleEvents) ⟨w.pending, cured⟩ ∧
    cured.accounts 20 = w.capital.accounts 20 ∧
    History (.frame :: .frame :: .claim 1 :: exampleEvents) ⟨w.pending, moved⟩ ∧
    (moved.leaves 2).commitment = 11 ∧ (moved.accounts 20).positionId = 3 := by
  have item : Step exampleClaimed (.claim 1) (.position 2) exampleClaimed :=
    .repeatClaim (owner := 10) (by exact List.Mem.tail _ (.head _))
  have early := bid_takeover (receiver := 20) (commitment := 0) (reward := 0)
    (minimum := 1) (newOrder := 0) activation_to_export_trace.1 item 22 0 1
    (by decide) (by decide)
  have positive := bid_takeover (receiver := 20) (commitment := 11) (reward := 1)
    (minimum := 1) (newOrder := 0) activation_to_export_trace.1 item 0 0 1
    (by decide) (by decide)
  exact ⟨early.2, rfl, positive.2, rfl, rfl⟩

theorem batch_repeat_trace :
    let before := exampleClaimed
    let after : World := ⟨before.pending, checkpoint before.capital exampleCredit⟩
    History exampleEvents before ∧
    Batch before exampleCredit [1, 1] [2, 2] after ∧
    after.pending.count 10 = 0 ∧ after.capital.cohort.remainingLots = 3 ∧
    (after.capital.leaves 1).rep = 21 ∧ (after.capital.leaves 1).commitment = 33 ∧
    (after.capital.leaves 2).rep = 14 ∧ (after.capital.leaves 2).commitment = 22 ∧
    (before.capital.leaves 2).fees = 0 ∧ (after.capital.leaves 2).fees = 6 ∧
    (after.capital.accounts 10).fees = 0 := by
  refine ⟨activation_to_export_trace.1, ?_, ?_⟩
  · have found : ⟨1, 10, .claimed (installReceipt exampleClearing 1 10 2)⟩ ∈
        exampleClaimed.pending.bids := .tail _ (.head _)
    exact (batch_repeat_claim exampleClaimed.pending exampleClaimed.capital exampleCredit
      1 10 _ found (by decide) (by decide) rfl).1
  · repeat' first | apply And.intro | rfl

private def exampleQueued : Capital :=
  let accrued := checkpoint exampleClaimed.capital exampleCredit
  writeLeaf accrued 2 { accrued.leaves 2 with batch := 1, order := 1, remaining := 0 }

private def exampleRetired : Capital :=
  writeLeaf exampleQueued 2 { exampleQueued.leaves 2 with retired := true }

theorem retirement_to_export_trace :
    let before : World := ⟨exampleClaimed.pending, exampleRetired⟩
    let after := exportCapital (freeze before.capital (fun _ => 0)) 10
    History (.frame :: .frame :: .frame :: exampleEvents) before ∧
    Step before (.exportChoice 10) (.choice {} Source.bpsDenominator)
      ⟨before.pending, after⟩ ∧
    (before.capital.accounts 10).positionId = 2 ∧
    (before.capital.accounts 10).free = 0 ∧
    (before.capital.leaves 2).rep = 14 ∧ (before.capital.leaves 2).fees = 6 ∧
    (before.capital.leaves 2).repClaimed = false ∧
    (after.accounts 10).free = 14 ∧ (after.accounts 10).fees = 6 ∧
    (after.accounts 10).positionId = 0 ∧
    (after.leaves 2).repClaimed = true ∧ (after.leaves 2).fees = 0 ∧
    settle after 10 = after ∧
    finishChoice before ⟨before.pending, after⟩ {} true = before := by
  have accrued : History (.frame :: exampleEvents)
      ⟨exampleClaimed.pending, checkpoint exampleClaimed.capital exampleCredit⟩ :=
    .next activation_to_export_trace.1 (.mutate .checkpoint)
  have queued : History (.frame :: .frame :: exampleEvents)
      ⟨exampleClaimed.pending, exampleQueued⟩ :=
    .next accrued (.mutate (.queueFullRetirement rfl (by decide) (by decide) (by decide)))
  have retired : History (.frame :: .frame :: .frame :: exampleEvents)
      ⟨exampleClaimed.pending, exampleRetired⟩ :=
    .next queued (.mutate (.serveFullRetirement (by decide) rfl))
  refine ⟨retired, .exportChoice (fun _ => 0) rfl rfl, ?_⟩
  have release : ((exportCapital (freeze exampleRetired (fun _ => 0)) 10).accounts 10).free = 14 := by
    rfl -- negative replay: free
  have fees : ((exportCapital (freeze exampleRetired (fun _ => 0)) 10).accounts 10).fees = 6 := by
    rfl -- negative replay: fees
  exact ⟨rfl, rfl, rfl, rfl, rfl, release, fees, rfl, rfl, rfl, rfl, rfl⟩

#print axioms Inv63.Current.choice_rollback
#print axioms Inv63.Current.takeover_suffixes
#print axioms Inv63.Current.committed_choice_balances
#print axioms Inv63.Current.export_step_balances
#print axioms Inv63.Current.batch_repeat_unchanged
#print axioms Inv63.Current.batch_repeat_claim
#print axioms Inv63.Current.batch_repeat_trace
#print axioms Inv63.Current.retirement_to_export_trace
#print axioms Inv63.Current.depleted_leaf_blocks_claim
#print axioms Inv63.Current.claim_cohort_debit
#print axioms Inv63.Current.freeze_export_account
#print axioms Inv63.Current.activation_to_export_trace
#print axioms Inv63.Current.settle_account
#print axioms Inv63.Current.transfer_balances
#print axioms Inv63.Current.committed_export
#print axioms Inv63.Current.revised_export
#print axioms Inv63.Current.pending_blocks_choice
#print axioms Inv63.Current.zero_fill
#print axioms Inv63.Current.history_rates
#print axioms Inv63.Current.positive_fill
#print axioms Inv63.Current.repeat_claim
#print axioms Inv63.Current.bid_takeover

end Inv63.Current
