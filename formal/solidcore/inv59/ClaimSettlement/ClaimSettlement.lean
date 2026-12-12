import Installation
import DepositRead
import IndexFees

set_option autoImplicit false

namespace Inv59ClaimSettlement

open Inv59Installation Inv59EntryReads Inv59.Payout Inv59CanonicalDelivery Inv59ServiceWrites
open Inv22.IndexFees (Tree book)
open Inv64.DepositRead (Cash)

/-- A successful _addFees write in the addressed index. A path goes
    root-first, with false selecting the left child. -/
structure Credit where
  root : Nat
  path : List Bool
  amount : Nat

def creditTag (amount : Nat) : List Bool → Tree → Option Tree
  | [], t =>
    let total := stored t + amount
    if total < 2 ^ 128 then some (Inv22.IndexFees.add t amount) else none
  | false :: rest, .branch left right fee => do
    let child ← creditTag amount rest left
    pure (.branch child right fee)
  | true :: rest, .branch left right fee => do
    let child ← creditTag amount rest right
    pure (.branch left child fee)
  | _ :: _, .leaf .. => none
where
  stored : Tree → Nat
    | .leaf _ _ fee | .branch _ _ fee => fee

structure Opening where
  frame : ClaimFrame
  free : Address → Nat → Nat
  cash : Address → Cash
  adapter : Address → Nat
  leaves : Address → Nat → Inv64.DepositRead.Leaf
  roots : Address → Nat → Option Tree
  rootOf : Address → Nat → Nat
  detached : Address → Nat → Option (Nat × Nat)

structure Allocation where
  unassigned : Nat
  tags : List Credit

structure CheckpointCalls where
  stopFees : Nat
  stop : Allocation
  holdingFees : Nat
  holding : Allocation
  purchaseVested : Nat
  resolutionVested : Nat
  vested : Allocation

def bump (words : Storage) (slot : Slot) (amount : Nat) : Option Storage :=
  if h : (words slot).val + amount < 2 ^ 256 then
    some (put words slot ⟨(words slot).val + amount, h⟩)
  else none

def applyCredit (roots : Nat → Option Tree) (c : Credit) : Option (Nat → Option Tree) := do
  let root ← roots c.root
  let after ← creditTag c.amount c.path root
  pure (put roots c.root (some after))

structure Accounting where
  words : Storage
  roots : Nat → Option Tree

def allocate (ledger amount : Nat) (a : Allocation) (s : Accounting) : Option Accounting := do
  if amount = 0 then
    if a.unassigned = 0 ∧ a.tags.isEmpty then some s else none
  else
    if a.tags.foldl (fun sum c => sum + c.amount) 0 + a.unassigned ≠ amount then none
    else
      let roots ← a.tags.foldlM applyCredit s.roots
      let words ← bump s.words (.localBurn ledger) a.unassigned
      pure ⟨words, roots⟩

def timed (e : Endpoints) (amount : Nat) (a : Allocation) (s : Accounting) : Option Accounting := do
  let words ← bump s.words (.settlementFees e.servicesToSettlement.receiver.val) amount
  let words ← bump words (.assigned e.ledgerToServices.receiver.val e.ledger.val) amount
  let words ← bump words (.localService e.ledger.val) amount
  allocate e.ledger.val amount a {s with words}

-- none represents the importing/checkpointing early return.
def checkpoint (e : Endpoints) (o : Opening) (calls : Option CheckpointCalls) : Option Accounting := do
  let start := ⟨o.frame.words, o.roots e.index⟩
  match calls with
  | none => pure start
  | some c =>
    let stopped ← timed e c.stopFees c.stop start
    let held ← timed e c.holdingFees c.holding stopped
    if c.purchaseVested + c.resolutionVested < 2 ^ 256 then
      allocate e.ledger.val (c.purchaseVested + c.resolutionVested) c.vested held
    else none

/-- The fee projection of _touch. Both children receive their share before
    recursion into the addressed branch. A successful concrete touch also
    obeys the checked child additions, health-tag writes and depth limit. -/
def touch : List Bool → Tree → Option Tree
  | [], t@(.leaf ..) => some t
  | direction :: path, .branch left right fee =>
    let part := Inv22.IndexFees.leftPart left right fee
    let l := Inv22.IndexFees.add left part
    let r := Inv22.IndexFees.add right (fee - part)
    if direction then
      (touch path r).map (fun touched => .branch l touched 0)
    else
      (touch path l).map (fun touched => .branch touched r 0)
  | _, _ => none

theorem touch_preserves_effective {path : List Bool} {before after : Tree}
    (done : touch path before = some after) : book after 0 = book before 0 := by
  induction path generalizing before after with
  | nil =>
    cases before <;> simp [touch] at done
    subst after
    rfl
  | cons direction path ih =>
    cases before with
    | leaf => simp [touch] at done
    | branch left right fee =>
      let part := Inv22.IndexFees.leftPart left right fee
      have pushed := Inv22.IndexFees.push_preserves_book left right fee
      change book (.branch (Inv22.IndexFees.add left part)
        (Inv22.IndexFees.add right (fee - part)) 0) 0 = _ at pushed
      cases direction
      · change (touch path (Inv22.IndexFees.add left part)).map
          (fun t => Tree.branch t (Inv22.IndexFees.add right (fee - part)) 0) = some after at done
        cases h : touch path (Inv22.IndexFees.add left part) with
        | none => simp [h] at done
        | some t =>
          simp [h] at done
          subst after
          rw [← pushed]
          simp only [book, Nat.zero_add, Inv22.IndexFees.leftPart, Nat.zero_mul, Nat.zero_div,
            Nat.sub_zero, ih h]
      · change (touch path (Inv22.IndexFees.add right (fee - part))).map
          (fun t => Tree.branch (Inv22.IndexFees.add left part) t 0) = some after at done
        cases h : touch path (Inv22.IndexFees.add right (fee - part)) with
        | none => simp [h] at done
        | some t =>
          simp [h] at done
          subst after
          rw [← pushed]
          simp only [book, Nat.zero_add, Inv22.IndexFees.leftPart, Nat.zero_mul, Nat.zero_div,
            Nat.sub_zero, ih h]

def pathLeaf : List Bool → Tree → Option (Nat × Nat)
  | [], .leaf id _ fee => some (id, fee)
  | false :: path, .branch left _ 0 => pathLeaf path left
  | true :: path, .branch _ right 0 => pathLeaf path right
  | _, _ => none

theorem pathLeaf_in_book {path : List Bool} {tree : Tree} {id fee : Nat}
    (read : pathLeaf path tree = some (id, fee)) : (id, fee) ∈ book tree 0 := by
  induction path generalizing tree with
  | nil => cases tree <;> simp_all [pathLeaf, book]
  | cons direction path ih =>
    cases tree with
    | leaf => simp [pathLeaf] at read
    | branch left right pending =>
      cases pending with
      | succ => cases direction <;> simp [pathLeaf] at read
      | zero =>
        simp only [book, Nat.zero_add, Inv22.IndexFees.leftPart, Nat.zero_mul, Nat.zero_div,
          Nat.sub_zero]
        cases direction
        · exact List.mem_append_left _ (ih read)
        · exact List.mem_append_right _ (ih read)

def creditsAt (node : Nat) (tree : Tree) : List Nat :=
  (book tree 0).filterMap fun (id, fee) => if id = node then some fee else none

def uniqueFee (node : Nat) (tree : Tree) : Option Nat :=
  match creditsAt node tree with
  | [fee] => some fee
  | _ => none

/-- The selected stored fee after root-first touch is the checkpointed
    effective fee. Uniqueness is tested on the checkpointed root. -/
theorem touched_leaf_fee {path : List Bool} {before after : Tree} {id stored expected : Nat}
    (done : touch path before = some after)
    (read : pathLeaf path after = some (id, stored))
    (unique : uniqueFee id before = some expected) :
    stored = expected := by
  have member : stored ∈ creditsAt id before := by
    refine List.mem_filterMap.mpr ⟨(id, stored), ?_, by simp⟩
    rw [← touch_preserves_effective done]
    exact pathLeaf_in_book read
  unfold uniqueFee at unique
  split at unique
  next fee entries =>
    rw [entries] at member
    exact (List.mem_singleton.mp member).trans (Option.some.inj unique)
  · contradiction

/-- A detached node carries its stored commitment and fee as a singleton.
    Allocation only updates the eligible forest in Accounting.roots. -/
def touchRoot (o : Opening) (e : Endpoints) (s : Accounting) (node : Nat) : Option Tree :=
  match o.detached e.index node with
  | some (commitment, fees) => some (.leaf node commitment fees)
  | none => s.roots (o.rootOf e.index node)

/-- Effective fee, including combined ancestor credit and right remainders.
    The forest correspondence binds this root and leaf node to the same index. -/
def effective (o : Opening) (e : Endpoints) (s : Accounting) (node : Nat) : Option Nat :=
  (touchRoot o e s node).bind (uniqueFee node)

def materialize (o : Opening) (e : Endpoints) (s : Accounting) : IndexWords :=
  { o.frame.indices with leafFees := fun index node =>
      if index = e.index then Fin.ofNat _ ((effective o e s node).getD 0)
      else o.frame.indices.leafFees index node }

def checkpointWords (e : Endpoints) (opening updated : Storage) : Storage
  | .settlementFees s =>
    if s = e.servicesToSettlement.receiver.val then updated (.settlementFees s)
    else opening (.settlementFees s)
  | .assigned s l =>
    if s = e.ledgerToServices.receiver.val ∧ l = e.ledger.val then updated (.assigned s l)
    else opening (.assigned s l)
  | .localService l => if l = e.ledger.val then updated (.localService l) else opening (.localService l)
  | .localBurn l => if l = e.ledger.val then updated (.localBurn l) else opening (.localBurn l)
  | key => opening key

def readFrame (o : Opening) (e : Endpoints) (a : Accounting) : ClaimFrame :=
  {o.frame with words := checkpointWords e o.frame.words a.words, indices := materialize o e a}

def ownerAt (f : ClaimFrame) : Nat :=
  capitalOwner f.target.val f.caller.val (f.words (.reportOwner f.target.val)).val

def storageAt (o : Opening) (f : ClaimFrame) (index : Address) : Inv64.DepositRead.Storage where
  owners owner := ⟨(f.words (.ownerPosition f.target.val owner)).val,
    o.free f.target owner, (f.words (.ownerFees f.target.val owner)).val⟩
  leaves id :=
    let node := (f.indices.positionNode index id).val
    { o.leaves index id with node, fees := (f.indices.leafFees index node).val }
  cash := o.cash f.target

def selectedPosition (f : ClaimFrame) : Nat :=
  (f.words (.ownerPosition f.target.val (ownerAt f))).val

def selectedNode (f : ClaimFrame) (index : Address) : Nat :=
  (f.indices.positionNode index (selectedPosition f)).val

structure Prefix where
  reads : ClaimFrame
  settled : Inv64.DepositRead.Settlement

def prepare (o : Opening) (e : Endpoints) (calls : Option CheckpointCalls) : Option Prefix := do
  let s ← checkpoint e o calls
  let f := readFrame o e s
  let owner := ownerAt f
  let id := selectedPosition f
  let node := selectedNode f e.index
  if f.target ≠ e.ledger ∨ f.recipient.val = 0 ∨ f.recipient = f.target ∨
      owner = o.adapter f.target ∨ (id ≠ 0 ∧ ¬ (effective o e s node).any (· < 2 ^ 128)) then none
  else
    match Inv64.DepositRead.settle (storageAt o f e.index) owner with
    | none => none
    | some settled => some ⟨f, settled⟩

-- The old EntryReads state retains the original pointer as an input to
-- readOwner. This write realizes the pointer clear in the committed projection.
def finishQueues (p : Prefix) (queues : State) : State :=
  { queues with
    positionOf := put queues.positionOf (p.reads.target.val, ownerAt p.reads) p.settled.account.id }

def retainedFree (o : Opening) (p : Prefix) : Address → Nat → Nat :=
  put o.free p.reads.target
    (put (o.free p.reads.target) (ownerAt p.reads) p.settled.account.free)

def retainedCash (o : Opening) (p : Prefix) : Address → Cash :=
  put o.cash p.reads.target p.settled.cash

theorem retained_frames (o : Opening) (p : Prefix) (q : State) :
    retainedFree o p p.reads.target (ownerAt p.reads) = p.settled.account.free ∧
    retainedCash o p p.reads.target = p.settled.cash ∧
    (finishQueues p q).positionOf (p.reads.target.val, ownerAt p.reads) = p.settled.account.id ∧
    (∀ ledger owner, (ledger, owner) ≠ (p.reads.target, ownerAt p.reads) →
      retainedFree o p ledger owner = o.free ledger owner) ∧
    (∀ ledger, ledger ≠ p.reads.target → retainedCash o p ledger = o.cash ledger) ∧
    (∀ key, key ≠ (p.reads.target.val, ownerAt p.reads) →
      (finishQueues p q).positionOf key = q.positionOf key) := by
  refine ⟨by simp [retainedFree], by simp [retainedCash], by simp [finishQueues], ?_, ?_, ?_⟩
  · intro ledger owner other
    by_cases same : ledger = p.reads.target
    · subst ledger
      have distinct : owner ≠ ownerAt p.reads := fun h => other (by rw [h])
      simp [retainedFree, put, distinct]
    · simp [retainedFree, put, same]
  · intro ledger other
    simp [retainedCash, put, other]
  · intro key other
    simp [finishQueues, put, other]

theorem prepare_reads {o : Opening} {e : Endpoints} {calls : Option CheckpointCalls} {p : Prefix}
    (prepared : prepare o e calls = some p) :
    p.reads.target = e.ledger ∧ p.reads.target = o.frame.target ∧
    p.reads.checkpoint = o.frame.checkpoint ∧ p.reads.caller = o.frame.caller ∧
    p.reads.recipient = o.frame.recipient ∧ p.reads.balances = o.frame.balances ∧
    ownerAt p.reads = ownerAt o.frame ∧
    ¬ (p.reads.recipient.val = 0 ∨ p.reads.recipient.val = p.reads.target.val) ∧
    Inv64.DepositRead.settle (storageAt o p.reads e.index) (ownerAt p.reads) = some p.settled ∧
    ∃ a, checkpoint e o calls = some a ∧
      p.reads.words = checkpointWords e o.frame.words a.words ∧
      p.reads.indices = materialize o e a ∧
      (selectedPosition p.reads ≠ 0 →
        ∃ fee, effective o e a (selectedNode p.reads e.index) = some fee ∧ fee < 2 ^ 128) := by
  unfold prepare at prepared
  cases h : checkpoint e o calls with
  | none => simp [h] at prepared
  | some a =>
    simp only [h, Option.bind_eq_bind, Option.bind_some] at prepared
    split at prepared
    · contradiction
    next valid =>
      split at prepared
      · contradiction
      next settled _ =>
        simp only [Option.some.injEq] at prepared
        subst p
        refine ⟨?_, rfl, rfl, rfl, rfl, rfl, rfl, ?_, by assumption, a, rfl, rfl, rfl, ?_⟩
        · exact Classical.byContradiction (fun wrong => valid (Or.inl wrong))
        · intro wrong
          apply valid
          rcases wrong with zero | self
          · exact Or.inr (Or.inl zero)
          · exact Or.inr (Or.inr (Or.inl (Fin.ext self)))

        · intro nonzero
          have accepted : (effective o e a (selectedNode (readFrame o e a) e.index)).any (· < 2 ^ 128) := by
            apply Classical.byContradiction
            intro invalid
            exact valid (Or.inr (Or.inr (Or.inr (Or.inr ⟨nonzero, invalid⟩))))
          cases hfee : effective o e a (selectedNode (readFrame o e a) e.index) with
          | none => simp [hfee] at accepted
          | some fee => exact ⟨fee, rfl, by simpa [hfee] using accepted⟩

theorem prepared_touch_word {o : Opening} {e : Endpoints} {calls : Option CheckpointCalls}
    {p : Prefix} {a : Accounting} {path : List Bool} {before after : Tree} {stored : Nat}
    (prepared : prepare o e calls = some p)
    (checkpointed : checkpoint e o calls = some a)
    (position : selectedPosition p.reads ≠ 0)
    (root : touchRoot o e a (selectedNode p.reads e.index) = some before)
    (touched : touch path before = some after)
    (read : pathLeaf path after = some (selectedNode p.reads e.index, stored)) :
    (p.reads.indices.leafFees e.index (selectedNode p.reads e.index)).val = stored := by
  let node := selectedNode p.reads e.index
  obtain ⟨observed, eq, _, indices, credit⟩ := (prepare_reads prepared).2.2.2.2.2.2.2.2.2
  have same := Option.some.inj (eq.symm.trans checkpointed)
  subst observed
  obtain ⟨value, valueAt, bound⟩ := credit position
  have unique : uniqueFee node before = some value := by
    simpa [effective, root] using valueAt
  have equal := touched_leaf_fee touched read unique
  change (p.reads.indices.leafFees e.index node).val = stored
  have written : p.reads.indices.leafFees e.index node =
      Fin.ofNat _ ((effective o e a node).getD 0) := by
    rw [indices]
    simp [materialize]
  rw [written, valueAt]
  simpa [Nat.mod_eq_of_lt (by omega : value < 2 ^ 256)] using equal.symm

theorem settlement_writes {s : Inv64.DepositRead.Storage} {owner : Nat}
    {out : Inv64.DepositRead.Settlement}
    (receipt : Inv64.DepositRead.settle s owner = some out) :
    let a := s.owners owner
    let l := s.leaves a.id
    let release := if a.id ≠ 0 ∧ l.retired = true ∧ l.claimed = false then l.rep else 0
    out.account.fees = a.fees + (if a.id = 0 then 0 else l.fees) ∧
    out.account.id = (if l.retired = true ∨ l.commitment = 0 then 0 else a.id) ∧
    out.account.free = a.free + release ∧
    out.cash = ⟨s.cash.free + release, s.cash.retired - release⟩ ∧
    out.leaf = (if a.id = 0 then l else {l with fees := 0, claimed := l.claimed || l.retired}) ∧
    (a.id ≠ 0 → a.fees + l.fees < 2 ^ 256) := by
  simp only [Inv64.DepositRead.settle, Option.bind_eq_bind] at receipt
  split at receipt
  next zero =>
    injection receipt with eq
    subst out
    simp [zero]
  next nonzero =>
    simp only [Inv64.DepositRead.claim] at receipt
    split at receipt
    · contradiction
    cases ret : (s.leaves (s.owners owner).id).retired <;>
      cases claimed : (s.leaves (s.owners owner).id).claimed <;>
      simp only [ret, claimed, Bool.not_false, Bool.not_true, Bool.true_and, Bool.false_and,
        Bool.false_eq_true, ite_true, ite_false, Option.bind_some] at receipt <;>
      split at receipt <;> try contradiction
    all_goals
      injection receipt with eq
      subst out
      simp_all [Inv64.CanonicalRescue.maxWord] <;> omega

theorem settlement_amount {s : Inv64.DepositRead.Storage} {owner : Nat}
    {out : Inv64.DepositRead.Settlement}
    (receipt : Inv64.DepositRead.settle s owner = some out) :
    let a := s.owners owner
    (if a.id = 0 then some a.fees else checkedAdd a.fees (s.leaves a.id).fees) =
      some out.account.fees := by
  have writes := settlement_writes receipt
  by_cases zero : (s.owners owner).id = 0
  · simp [zero] at writes ⊢
    exact writes.1.symm
  · simp [zero, checkedAdd, writes.2.2.2.2.2 zero, writes.1]

def payoutInput (origin child : Endpoints) (p : Prefix) : State :=
  decode child.custody (bindIndex origin child p.reads.words p.reads.indices)

theorem payout_amount {o : Opening} {origin child : Endpoints}
    {calls : Option CheckpointCalls} {p : Prefix}
    (different : origin.ledger ≠ child.ledger)
    (prepared : prepare o child calls = some p) :
    materializedAmount p.reads.target.val (ownerAt p.reads) (payoutInput origin child p) =
      some p.settled.account.fees := by
  have info := prepare_reads prepared
  have apart : p.reads.target.val ≠ origin.ledger.val := by
    intro eq
    exact different ((Fin.ext eq).symm.trans info.1)
  have atChild : p.reads.target.val = child.ledger.val := congrArg Fin.val info.1
  have distinct : child.ledger.val ≠ origin.ledger.val := atChild ▸ apart
  simpa [payoutInput, materializedAmount, selectedLeaf, decode, bindIndex, storageAt,
    distinct, atChild] using settlement_amount info.2.2.2.2.2.2.2.2.1

def payoutRead (c : Custody) (p : Prefix) (s : State) : Readout :=
  let ledger := p.reads.target.val
  let cleared := clearedEntitlement ledger (ownerAt p.reads) s
  let amount := p.settled.account.fees
  if amount = 0 then ⟨0, p.reads.recipient.val, cleared, []⟩
  else ⟨amount, p.reads.recipient.val, afterFunding ledger cleared,
    ledgerFundingTrace c ledger s ++ [⟨ledger, p.reads.recipient.val, amount⟩]⟩

theorem payout_frames (c : Custody) (p : Prefix) (s : State) :
    let ledger := p.reads.target.val
    let owner := ownerAt p.reads
    let position := s.positionOf (ledger, owner)
    let leaf := selectedLeaf ledger position s
    let q := finishQueues p (payoutRead c p s).queues
    q.owners (ledger, owner) = 0 ∧
    (position ≠ 0 → q.leafFees leaf = 0) ∧
    (∀ key, key ≠ (ledger, owner) → q.owners key = s.owners key) ∧
    (∀ key, key ≠ leaf → q.leafFees key = s.leafFees key) ∧
    (∀ l, l ≠ ledger → q.capital l = s.capital l ∧ q.localService l = s.localService l) ∧
    q.localBurn = s.localBurn ∧ q.serviceBurn = s.serviceBurn := by
  dsimp only
  let ledger := p.reads.target.val
  let owner := ownerAt p.reads
  let cleared := clearedEntitlement ledger owner s
  obtain ⟨selected, leaf, others, otherLeaves⟩ :=
    entitlement_slots (s := s) (ledger := ledger) (owner := owner)
  have funding := (funding_slots (s := cleared) (ledger := ledger)).2
  by_cases zero : p.settled.account.fees = 0
  · simp only [payoutRead, zero, ite_true]
    exact ⟨selected, leaf, others, otherLeaves, fun _ _ => ⟨rfl, rfl⟩, rfl, rfl⟩
  · simp only [payoutRead, zero, ite_false]
    refine ⟨?_, ?_, ?_, ?_, funding, ?_, ?_⟩
    all_goals
      unfold afterFunding
      split <;> first | exact selected | exact leaf | exact others | exact otherLeaves | rfl

theorem read_after_checkpoint {o : Opening} {origin child : Endpoints}
    {calls : Option CheckpointCalls} {p : Prefix}
    (different : origin.ledger ≠ child.ledger)
    (prepared : prepare o child calls = some p)
    (funding : p.settled.account.fees ≠ 0 →
      (payoutInput origin child p).localService p.reads.target.val ≠ 0 →
      (payoutInput origin child p).capital p.reads.target.val ≠ 0) :
    readEntry child.custody (payoutInput origin child p)
      (claimFromStorage p.reads.words p.reads.target.val p.reads.caller.val p.reads.recipient.val) =
      some (payoutRead child.custody p (payoutInput origin child p)) := by
  let ledger := p.reads.target.val
  let owner := ownerAt p.reads
  let s := payoutInput origin child p
  have info := prepare_reads prepared
  have eligible := info.2.2.2.2.2.2.2.1
  have amount := payout_amount different prepared
  by_cases zero : p.settled.account.fees = 0
  · change materializedAmount ledger owner s = some p.settled.account.fees at amount
    rw [zero] at amount
    simp only [claimFromStorage, readEntry, eligible, ite_false]
    change (do
      let settled ← readOwner ledger owner s
      ledgerSend child.custody ledger p.reads.recipient.val (settled.owners (ledger, owner))
        (clearOwner ledger owner settled)) = some (payoutRead child.custody p s)
    by_cases pointer : s.positionOf (ledger, owner) = 0
    · have stored : s.owners (ledger, owner) = 0 := by
        simpa [materializedAmount, pointer] using amount
      simp [readOwner, pointer, ledgerSend, stored, payoutRead, clearedEntitlement, clearOwner, zero, ledger, owner]
    · have stored : checkedAdd (s.owners (ledger, owner))
          (s.leafFees (selectedLeaf ledger (s.positionOf (ledger, owner)) s)) = some 0 := by
        simpa only [materializedAmount, pointer, ite_false] using amount
      simp [readOwner, pointer, selectedLeaf, stored, ledgerSend, payoutRead, zero,
        clearedEntitlement, clearOwner, ledger, owner] at *
  · have exactRead := owner_exact (c := child.custody) (caller := p.reads.caller.val)
      (reportOwner := (p.reads.words (.reportOwner p.reads.target.val)).val)
      eligible amount (funding zero)
    simpa [claimFromStorage, ownerAt, payoutRead, zero] using exactRead

structure CommittedSettlement where
  delivery : Committed
  free : Address → Nat → Nat
  cash : Address → Cash
  claimed : Address → Nat → Bool

def projectSettlement (o : Opening) (index : Address) (p : Prefix) (delivery : Committed)
    (pointer free : Nat) (cash : Cash) (claimed : Bool) : CommittedSettlement :=
  let ledger := p.reads.target
  let owner := ownerAt p.reads
  let id := selectedPosition p.reads
  { delivery := {delivery with queues := {delivery.queues with
      positionOf := put delivery.queues.positionOf (ledger.val, owner) pointer}}
    free := put o.free ledger (put (o.free ledger) owner free)
    cash := put o.cash ledger cash
    claimed := fun i position =>
      if id ≠ 0 ∧ i = index ∧ position = id then claimed else (o.leaves i position).claimed }

def committedClaim (history : CreationHistory) (o : Opening) (p : Prefix) :
    Option (Readout × CommittedSettlement) :=
  let e := expectedEndpoints history.setup history.child
  (decodedClaim history.observed p.reads.words p.reads.indices p.reads.balances
    p.reads.caller.val p.reads.recipient.val).map fun (r, c) =>
      ({r with queues := finishQueues p r.queues},
        projectSettlement o e.index p c p.settled.account.id p.settled.account.free
          p.settled.cash p.settled.leaf.claimed)

/-- Compose the derived read, settlement writes and public installation theorem.
    A single successful delivery commits the queue, token and REP effects. -/
theorem installed_claim {history : CreationHistory} {snapshot : RuntimeSnapshot}
    {compiledModules : Address → String} {o : Opening} {calls : Option CheckpointCalls} {p : Prefix}
    (installed : Installed history.setup history.args history.origin history.child
      history.before history.observed)
    (addressed : ChildClaimAt history snapshot compiledModules o.frame)
    (prepared : prepare o (expectedEndpoints history.setup history.child) calls = some p)
    (funding :
      let s := payoutInput (expectedEndpoints history.setup history.origin)
        (expectedEndpoints history.setup history.child) p
      p.settled.account.fees ≠ 0 →
        s.localService p.reads.target.val ≠ 0 → s.capital p.reads.target.val ≠ 0) :
    let e := expectedEndpoints history.setup history.child
    let r := payoutRead e.custody p
      (payoutInput (expectedEndpoints history.setup history.origin) e p)
    let s := storageAt o p.reads e.index
    let a := s.owners (ownerAt p.reads)
    let leaf := s.leaves a.id
    let release := if a.id ≠ 0 ∧ leaf.retired = true ∧ leaf.claimed = false then leaf.rep else 0
    let pointer := if leaf.retired = true ∨ leaf.commitment = 0 then 0 else a.id
    committedClaim history o p =
      (sends (o.frame.balances history.setup.configuredToken) r.trace).map (fun balances =>
        let queues := {r.queues with
          positionOf := put r.queues.positionOf (p.reads.target.val, ownerAt p.reads) pointer}
        ({r with queues}, projectSettlement o e.index p ⟨r.queues, balances, r.trace⟩
          pointer (a.free + release) ⟨s.cash.free + release, s.cash.retired - release⟩
          (leaf.claimed || leaf.retired))) := by
  have info := prepare_reads prepared
  have atReads : ChildClaimAt history snapshot compiledModules p.reads := by
    constructor
    · rw [info.2.2.1]
      exact addressed.runtime
    · rw [info.2.1]
      exact addressed.addressed
  have different : (expectedEndpoints history.setup history.origin).ledger ≠
      (expectedEndpoints history.setup history.child).ledger := installed.2.2.2.1
  have read := read_after_checkpoint different prepared funding
  dsimp only [committedClaim]
  rw [corresponding_claim installed atReads]
  change _ = (sends (o.frame.balances history.setup.configuredToken) _).map _
  unfold executeClaim executeEntry
  change (do
      let readout ← readEntry (expectedEndpoints history.setup history.child).custody
        (payoutInput (expectedEndpoints history.setup history.origin)
          (expectedEndpoints history.setup history.child) p)
        (claimFromStorage p.reads.words p.reads.target.val p.reads.caller.val p.reads.recipient.val)
      let balances ← sends (p.reads.balances history.setup.configuredToken) readout.trace
      pure (readout, Committed.mk readout.queues balances readout.trace)).map _ = _
  rw [read, info.2.2.2.2.2.1]
  simp only [Option.bind_eq_bind, Option.bind_some]
  have effects := settlement_writes info.2.2.2.2.2.2.2.2.1
  obtain ⟨_, pointer, free, cash, leaf, _⟩ := effects
  simp only [finishQueues, pointer, free, cash, leaf]
  cases (sends (o.frame.balances history.setup.configuredToken)
    (payoutRead (expectedEndpoints history.setup history.child).custody p
      (payoutInput (expectedEndpoints history.setup history.origin)
        (expectedEndpoints history.setup history.child) p)).trace)
  · rfl
  · by_cases zero : selectedPosition p.reads = 0
    · simp [projectSettlement, zero]
    · have nonzero : ((storageAt o p.reads
          (expectedEndpoints history.setup history.child).index).owners (ownerAt p.reads)).id ≠ 0 :=
        zero
      simp [projectSettlement, zero, nonzero]

#print axioms touch_preserves_effective
#print axioms pathLeaf_in_book
#print axioms touched_leaf_fee
#print axioms retained_frames
#print axioms prepare_reads
#print axioms prepared_touch_word
#print axioms settlement_writes
#print axioms settlement_amount
#print axioms payout_amount
#print axioms payout_frames
#print axioms read_after_checkpoint
#print axioms installed_claim

end Inv59ClaimSettlement
