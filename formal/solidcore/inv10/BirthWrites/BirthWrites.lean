import First

namespace Inv10.BirthWrites
open TreeClock TreeClock.CohortClock FirstObservation

def write (slots : Nat → α) (key : Nat) (value : α) : Nat → α :=
  fun i => if i = key then value else slots i

structure Caller where
  sender : Nat
  ledger : Nat
  reportOwner : Nat

def capitalOwner (caller : Caller) : Nat :=
  if caller.sender = caller.ledger ∧ caller.reportOwner ≠ 0 then caller.reportOwner
  else caller.sender

structure Owner where
  positionId : Nat
  freeRep : Nat

-- The claim return operands are supplied at the settlement boundary.
def settle (account : Owner) (returnedRep remainingCommitment : Nat) : Owner :=
  if account.positionId = 0 then account
  else ⟨if remainingCommitment = 0 then 0 else account.positionId, account.freeRep + returnedRep⟩

structure Position where
  owner : Nat
  batch : Nat
  node : Nat
  mutation : Nat
  retiredRepClaimed : Bool

-- Sufficient fields of the fresh Node for the projected writes. Tree edges and
-- inherited tags are represented separately by the root projection.
structure Leaf where
  id : Nat
  capital : Capital
  price : Nat
  retained : Nat
  rawEpoch : Nat
  retired : Bool

structure Storage where
  lastId : Nat
  lastNode : Nat
  owners : Nat → Owner
  positions : Nat → Option Position
  nodes : Nat → Option Leaf
  roots : Nat → Option Tree
  report : Report

-- A nonempty insertion allocates an internal branch after taking the leaf ID.
def insertCounter (lastNode : Nat) (root : Option Tree) : Nat :=
  lastNode + if root.isSome then 1 else 0

theorem insert_counter_ge (lastNode : Nat) (root : Option Tree) :
    lastNode ≤ insertCounter lastNode root := Nat.le_add_right _ _

def allocate (s : Storage) (owner batch retained : Nat) (capital : Capital) (price : Nat) :
    Storage :=
  let id := s.lastId + 1
  let node := s.lastNode + 1
  let leaf : Leaf := ⟨id, capital, price, retained, 0, false⟩
  let position : Position := ⟨owner, batch, node, s.report.epoch, false⟩
  { s with
    lastId := id
    lastNode := insertCounter node (s.roots batch)
    nodes := write s.nodes node (some leaf)
    positions := write s.positions id (some position)
    roots := write s.roots batch (some (insert (⟨leaf.price, leaf.id⟩, leaf.rawEpoch) (s.roots batch))) }

def linkOwner (s : Storage) (owner id : Nat) : Storage :=
  { s with owners := write s.owners owner { s.owners owner with positionId := id } }

def ordinaryWrites (s : Storage) (owner commitment multiplier : Nat) : Storage :=
  let capital : Capital := ⟨(s.owners owner).freeRep, commitment⟩
  let cleared := { s with owners := write s.owners owner { s.owners owner with freeRep := 0 } }
  linkOwner (allocate cleared owner 0 0 capital (maxPrice capital multiplier)) owner (s.lastId + 1)

-- Split captures the numeric batch before the source is detached and reinserted.
def retainedTransfer (retained residual minimum : Nat) : Nat :=
  let transferred := retained - residual
  if transferred < minimum then 0 else transferred

def reinsertBatch (batch retained commitment : Nat) : Nat :=
  if retained ≠ 0 ∧ commitment ≤ retained then 0 else batch

def sourceWrites (s : Storage) (target : Position) (leaf : Leaf) (taken : Row)
    (rest : Option Tree) (debit commitment multiplier : Nat) : Storage :=
  let residual : Capital := ⟨leaf.capital.rep - debit, leaf.capital.commitment - commitment⟩
  let retained := min leaf.retained residual.commitment
  let batch := reinsertBatch target.batch retained residual.commitment
  let roots := write s.roots target.batch rest
  let price := if residual.commitment = 0 then 2^256 - 1 else maxPrice residual multiplier
  let lastNode := if residual.commitment = 0 then s.lastNode else insertCounter s.lastNode (roots batch)
  let roots := if residual.commitment = 0 then roots
    else write roots batch (some (insert (⟨price, leaf.id⟩, taken.2) (roots batch)))
  { s with
    positions := write s.positions leaf.id (some { target with batch := batch })
    nodes := write s.nodes target.node (some { leaf with
      capital := residual, price := price, rawEpoch := taken.2
      retained := if retained ≠ 0 ∧ residual.commitment ≤ retained then 0 else retained })
    lastNode := lastNode
    roots := roots }

def allocateReceiver (s : Storage) (receiver batch debit commitment price retained : Nat) :
    Storage :=
  linkOwner (allocate s receiver batch retained ⟨debit, commitment⟩ price) receiver (s.lastId + 1)

def replaceReceiver (s : Storage) (receiver sourceBatch destination : Nat) (capital : Capital)
    (price retained liquidationPrice : Nat) (taken : Row) (rest base : Option Tree) : Storage :=
  let node := (s.positions s.lastId).elim 0 (·.node)
  let position : Position :=
    ⟨receiver, destination, node,
      if liquidationPrice ≤ price then s.report.epoch
      else (s.positions s.lastId).elim 0 (·.mutation), false⟩
  let leaf : Leaf :=
    ⟨s.lastId, capital, price, if retained ≠ 0 ∧ capital.commitment ≤ retained then 0
      else retained, taken.2, false⟩
  { s with
    positions := write s.positions s.lastId (some position)
    nodes := write s.nodes node (some leaf)
    lastNode := insertCounter s.lastNode base
    roots := write (write s.roots sourceBatch rest) destination
      (some (insert (⟨price, s.lastId⟩, taken.2) base)) }

-- All these reads share a single allocated ID, including the key on the leaf.
def BirthRead (s : Storage) (owner id node batch : Nat) (key : Key) (capital : Capital)
    (prior : Report) (tree : Tree) : Prop :=
  s.lastId = id ∧ key.id = id ∧ node ≤ s.lastNode ∧
  (s.owners owner).positionId = id ∧
  s.positions id = some ⟨owner, batch, node, prior.epoch, false⟩ ∧
  (∃ retained, s.nodes node = some ⟨id, capital, key.price, retained, 0, false⟩) ∧
  s.roots batch = some tree ∧ (key, 0) ∈ rows 0 tree

-- The physical endpoint's position-to-node and parent path correspondence is
-- supplied by the trace projection. The stamped row and its ID are recovered.
def Endpoint (id : Nat) (key : Key) (prior final : Report) (qs : List Quote) (root : Tree) : Prop :=
  ∃ path row, readPath 0 path root = some row ∧ row.1.id = id ∧
    FirstResult key prior final qs row

theorem ordinary_birth (s : Storage) (owner commitment multiplier : Nat) :
    let capital : Capital := ⟨(s.owners owner).freeRep, commitment⟩
    let key := birthKey s.lastId capital multiplier
    BirthRead (ordinaryWrites s owner commitment multiplier) owner (s.lastId + 1) (s.lastNode + 1)
      0 key capital s.report (install key (s.roots 0)) := by
  have installed := installed_row (birthKey s.lastId ⟨(s.owners owner).freeRep, commitment⟩ multiplier)
    (s.roots 0)
  simpa [BirthRead, ordinaryWrites, allocate, linkOwner, birthKey, write, install, insert_counter_ge] using installed

theorem installation_unique (key : Key) (root : Option Tree)
    (unique : ∀ t, root = some t → UniqueRows t)
    (fresh : ∀ row ∈ contents root, row.1.id ≠ key.id) :
    UniqueRows (install key root) := by
  intro a b ha hb eq
  rcases (mem_insert _ _ _).mp ha with rfl | ha <;>
    rcases (mem_insert _ _ _).mp hb with rfl | hb
  · rfl
  · exact False.elim (fresh b hb eq.symm)
  · exact False.elim (fresh a ha eq)
  · cases root with
    | none => simp [contents] at ha
    | some tree => exact unique tree rfl a b ha hb eq

theorem detach_read {tree : Tree} {carry : Nat} {path : List Bool} {row : Row}
    (read : readPath carry path tree = some row) :
    ∃ rest, remove carry path tree = some (row, rest) := by
  induction path generalizing carry tree with
  | nil =>
    cases tree with
    | leaf key stamp =>
      have h : (key, max carry stamp) = row := Option.some.inj read
      exact ⟨none, by simp [remove, h]⟩
    | branch => simp [readPath] at read
  | cons dir path ih =>
    cases tree with
    | leaf => simp [readPath] at read
    | branch stamp left right =>
      cases dir
      · obtain ⟨rest, h⟩ := ih (by simpa [readPath] using read)
        cases rest with
        | none => exact ⟨some (tagged (max carry stamp) right), by simp [remove, h]⟩
        | some kept =>
          exact ⟨some (balance (.branch 0 kept (tagged (max carry stamp) right))), by simp [remove, h]⟩
      · obtain ⟨rest, h⟩ := ih (by simpa [readPath] using read)
        cases rest with
        | none => exact ⟨some (tagged (max carry stamp) left), by simp [remove, h]⟩
        | some kept =>
          exact ⟨some (balance (.branch 0 (tagged (max carry stamp) left) kept)), by simp [remove, h]⟩

theorem ordinary_first (s : Storage) (caller : Caller)
    (returnedRep remaining commitment multiplier bornAt deadline : Nat) (arrivals : List Arrival)
    {root : Tree} {final : Report} {finalBatch : Nat}
    (empty : (settle (s.owners (capitalOwner caller)) returnedRep remaining).positionId = 0)
    (steps :
      let owner := capitalOwner caller
      let account := settle (s.owners owner) returnedRep remaining
      let key := birthKey s.lastId ⟨account.freeRep, commitment⟩ multiplier
      PositionSteps key 0 s.report (install key (s.roots 0))
        (operating deadline arrivals) finalBatch final root)
    (unique : UniqueRows root) :
    let owner := capitalOwner caller
    let account := settle (s.owners owner) returnedRep remaining
    let settled := { s with owners := write s.owners owner account }
    let capital : Capital := ⟨account.freeRep, commitment⟩
    let key := birthKey s.lastId capital multiplier
    let after := if account.positionId = 0 then ordinaryWrites settled owner commitment multiplier
      else settled
    BirthRead after owner (s.lastId + 1) (s.lastNode + 1)
      0 key capital s.report (install key (s.roots 0)) ∧
    Endpoint (s.lastId + 1) key s.report final (operating deadline arrivals) root := by
  dsimp only at steps ⊢
  rw [ite_eq_left empty]
  have birth := ordinary_birth
    { s with owners := write s.owners (capitalOwner caller) (settle (s.owners (capitalOwner caller)) returnedRep remaining) }
    (capitalOwner caller) commitment multiplier
  simp [write] at birth
  refine ⟨birth, ?_⟩
  obtain ⟨path, row, read, result⟩ := first_observation_readback bornAt birth.2.2.2.2.2.2.2 steps unique
  have id := congrArg Key.id result.1
  exact ⟨path, row, read, id,
    ordinary_creation s.roots s.lastId _ multiplier bornAt deadline arrivals steps unique read id⟩

structure Split where
  caller : Caller
  targetId : Nat
  debit : Nat
  commitment : Nat
  reward : Nat
  multiplier : Nat
  minimum : Nat
  current : Nat
  next : Nat
  place : Placement
  liquidationPrice : Nat
  returnedRep : Nat
  remaining : Nat

def Split.receiver (x : Split) : Nat := capitalOwner x.caller
def Split.batch (x : Split) : Nat := batchId x.current x.next x.place
def Split.settled (x : Split) (s : Storage) : Storage :=
  { s with owners := write s.owners x.receiver (settle (s.owners x.receiver) x.returnedRep x.remaining) }

def Split.capital (x : Split) (s : Storage) : Capital :=
  ⟨((x.settled s).owners x.receiver).freeRep + x.reward, x.commitment⟩

def Split.retained (x : Split) (leaf : Leaf) : Nat :=
  retainedTransfer leaf.retained (leaf.capital.commitment - x.commitment) x.minimum

def Split.destination (x : Split) (leaf : Leaf) : Placement :=
  destinationAfterReplace x.place (x.retained leaf) x.commitment

def Split.prepared (x : Split) (s : Storage) (target : Position) (leaf : Leaf)
    (taken : Row) (rest : Option Tree) : Storage :=
  sourceWrites (x.settled s) target leaf taken rest x.debit x.commitment x.multiplier

-- Execute the projected source edit by following the target's position entry,
-- node pointer, and batch root, then validating the detached leaf identity.
def Split.prepareAt (x : Split) (s : Storage) (path : List Bool) : Option Storage := do
  let target ← s.positions x.targetId
  let leaf ← s.nodes target.node
  let root ← s.roots target.batch
  let (row, rest) ← remove 0 path root
  if leaf.id = x.targetId ∧ row.1 = ⟨leaf.price, x.targetId⟩ ∧ target.batch = x.batch then
    some (x.prepared s target leaf row rest)
  else none

def Split.allocated (x : Split) (s : Storage) (prepared : Storage) (leaf : Leaf) : Storage :=
  allocateReceiver prepared x.receiver x.batch x.debit x.commitment
    (maxPrice (x.capital s) x.multiplier) (x.retained leaf)

def Split.completed (x : Split) (s prepared : Storage) (leaf : Leaf)
    (taken : Row) (rest : Option Tree) : Storage :=
  let allocated := x.allocated s prepared leaf
  let destination := batchId x.current x.next (x.destination leaf)
  let base := splitDestination prepared.roots rest x.current x.next x.place
    (x.retained leaf) x.commitment
  if ((x.settled s).owners x.receiver).positionId = 0 then
    replaceReceiver allocated x.receiver x.batch destination (x.capital s)
      (maxPrice (x.capital s) x.multiplier) (x.retained leaf) x.liquidationPrice taken rest base
  else x.settled s

theorem split_first (s : Storage) (x : Split) (target : Position) (leaf : Leaf)
    {sourceTree : Tree} {sourcePath replacementPath : List Bool}
    {sourceRow receiverRow : Row} {sourceRest : Option Tree}
    {final : Report} {root : Tree} {finalBatch : Nat}
    (targetRead : s.positions x.targetId = some target)
    (nodeRead : s.nodes target.node = some leaf)
    (idRead : leaf.id = x.targetId)
    (targetSlot : (s.owners target.owner).positionId = x.targetId)
    (distinct : target.owner ≠ x.receiver)
    (batch : target.batch = x.batch)
    (sourceRoot : s.roots target.batch = some sourceTree)
    (sourceDetach : remove 0 sourcePath sourceTree = some (sourceRow, sourceRest))
    (targetRow : sourceRow.1 = ⟨leaf.price, x.targetId⟩)
    (empty : ((x.settled s).owners x.receiver).positionId = 0)
    (bornAt deadline : Nat) (arrivals : List Arrival)
    (uniqueBefore : ∀ t, (x.prepared s target leaf sourceRow sourceRest).roots x.batch = some t →
      UniqueRows t)
    (bounded : ∀ row ∈ contents ((x.prepared s target leaf sourceRow sourceRest).roots x.batch),
      row.1.id ≤ s.lastId)
    (replacementRead : readPath 0 replacementPath
      (install (birthKey s.lastId (x.capital s) x.multiplier)
        ((x.prepared s target leaf sourceRow sourceRest).roots x.batch)) = some receiverRow)
    (receiverId : receiverRow.1.id = s.lastId + 1)
    (steps : ∀ rest, remove 0 replacementPath
      (install (birthKey s.lastId (x.capital s) x.multiplier)
        ((x.prepared s target leaf sourceRow sourceRest).roots x.batch)) = some (receiverRow, rest) →
      PositionSteps (birthKey s.lastId (x.capital s) x.multiplier)
        (batchId x.current x.next (x.destination leaf)) s.report
        (insert receiverRow (splitDestination (x.prepared s target leaf sourceRow sourceRest).roots
          rest x.current x.next x.place (x.retained leaf) x.commitment))
        (operating deadline arrivals) finalBatch final root)
    (unique : UniqueRows root) :
    let prepared := x.prepared s target leaf sourceRow sourceRest
    let key := birthKey s.lastId (x.capital s) x.multiplier
    let destination := batchId x.current x.next (x.destination leaf)
    x.prepareAt s sourcePath = some prepared ∧
    ∃ rest, remove 0 replacementPath (install key (prepared.roots x.batch)) = some (receiverRow, rest) ∧
      let after := x.completed s prepared leaf receiverRow rest
      (after.owners target.owner).positionId = x.targetId ∧
      BirthRead after x.receiver (s.lastId + 1) (prepared.lastNode + 1) destination key (x.capital s) s.report
        (insert receiverRow (splitDestination prepared.roots rest x.current x.next x.place
          (x.retained leaf) x.commitment)) ∧
      Endpoint (s.lastId + 1) key s.report final (operating deadline arrivals) root := by
  refine ⟨?_, ?_⟩
  · have rootRead : s.roots x.batch = some sourceTree := batch ▸ sourceRoot
    simp [Split.prepareAt, targetRead, nodeRead, rootRead, sourceDetach, idRead, targetRow, batch]
  obtain ⟨rest, detach⟩ := detach_read replacementRead
  let prepared := x.prepared s target leaf sourceRow sourceRest
  let key := birthKey s.lastId (x.capital s) x.multiplier
  have allocatedUnique : UniqueRows (install key (prepared.roots x.batch)) :=
    installation_unique _ _ uniqueBefore (fun row mem same => by
      have bound := bounded row mem
      change row.1.id = s.lastId + 1 at same
      omega)
  have detached := split_replacement (destination := splitDestination prepared.roots rest
    x.current x.next x.place (x.retained leaf) x.commitment) allocatedUnique detach receiverId
  have history := steps rest detach
  obtain ⟨path, row, read, result⟩ := first_observation_readback bornAt detached.2 history unique
  have observedId := congrArg Key.id result.1
  refine ⟨rest, detach, ?_, ?_, path, row, read, observedId, ?_⟩
  · dsimp only [Split.completed]
    rw [ite_eq_left empty]
    simpa [Split.allocated, allocateReceiver, replaceReceiver, linkOwner, allocate,
      Split.prepared, sourceWrites, Split.settled, write, distinct] using targetSlot
  · dsimp only [Split.completed]
    rw [ite_eq_left empty]
    have written := detached.2
    have counter := Nat.le_trans (insert_counter_ge (prepared.lastNode + 1) (prepared.roots x.batch))
      (insert_counter_ge _ (splitDestination prepared.roots rest x.current x.next x.place
        (x.retained leaf) x.commitment))
    rw [detached.1] at written ⊢
    simpa [BirthRead, replaceReceiver, Split.allocated, allocateReceiver, linkOwner, allocate,
      Split.prepared, sourceWrites, Split.settled, write, birthKey, key, prepared] using And.intro counter written
  · exact ordinary_split prepared.roots x.current x.next x.place (x.retained leaf)
      x.commitment key bornAt deadline arrivals allocatedUnique detach receiverId history unique read observedId

#print axioms insert_counter_ge
#print axioms ordinary_birth
#print axioms installation_unique
#print axioms detach_read
#print axioms ordinary_first
#print axioms split_first

end Inv10.BirthWrites
