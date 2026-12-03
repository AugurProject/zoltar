import Execution

namespace Inv09.RetirementAccounting

open PositionStorage ReadyRead Service

/-- Position-local projection at completed index calls. Historical dead positions
may still have a raw batch, so the strict bound applies to live queued accounts. -/
structure Slot where
  batch : Nat
  commitment : Nat
  target : Nat
  reserved : Nat
  retired : Bool

def Slot.LiveQueued (s : Slot) : Prop :=
  s.retired = false ∧ 0 < s.commitment ∧ s.batch ≠ 0

def Slot.Accounted (s : Slot) : Prop :=
  s.LiveQueued → s.target < s.commitment ∧ s.reserved = s.commitment - s.target

def vacant : Slot := ⟨0, 0, 0, 0, false⟩

def reservedFor (batch commitment target : Nat) : Nat :=
  if batch = 0 ∨ commitment = 0 then 0 else commitment - target

def createSlot (batch commitment target : Nat) : Slot :=
  ⟨batch, commitment, target, reservedFor batch commitment target, false⟩

def reinsertSlot (batch commitment target : Nat) : Slot :=
  if target ≠ 0 ∧ commitment ≤ target then createSlot 0 commitment 0
  else createSlot batch commitment target

theorem create_accounted {batch commitment target}
    (strict : target < commitment) : (createSlot batch commitment target).Accounted := by
  rintro ⟨_, live, queued⟩
  exact ⟨strict, if_neg (by
    rintro (zero | zero)
    · exact queued zero
    · exact (Nat.ne_of_gt live) zero)⟩

/-- The active arm of creation leaves the reservation mapping alone. -/
def allocateSlot (old : Slot) (batch commitment target : Nat) : Slot :=
  { createSlot batch commitment target with
    reserved := if batch = 0 then old.reserved else commitment - target }

theorem allocate_accounted {old batch commitment target}
    (strict : target < commitment) : (allocateSlot old batch commitment target).Accounted := by
  intro ⟨_, _, queued⟩
  exact ⟨strict, if_neg queued⟩

theorem reinsert_accounted (batch commitment target : Nat) :
    (reinsertSlot batch commitment target).Accounted := by
  unfold reinsertSlot
  split
  · intro ⟨_, _, queued⟩
    exact (queued rfl).elim
  · rename_i keep
    intro live
    have pos := live.2.1
    change 0 < commitment at pos
    exact create_accounted (by omega) live

/-- The queued split's raw residual is the excess over the post-debit source
commitment. Its economic-minimum branch may lower that residual to zero. -/
def splitTarget (s : Slot) (moved minimum : Nat) : Nat :=
  let excess := s.target - (s.commitment - moved)
  if excess < minimum then 0 else excess

theorem split_target_lt {s : Slot} {moved minimum : Nat}
    (accounted : s.Accounted) (live : s.LiveQueued)
    (positive : 0 < moved) (fits : moved ≤ s.commitment) :
    splitTarget s moved minimum < moved := by
  have strict := (accounted live).1
  dsimp only [splitTarget]
  split <;> omega

abbrev Book := Nat → Slot

def put (book : Book) (id : Nat) (slot : Slot) : Book :=
  fun observed => if observed = id then slot else book observed

def splitResidual (source : Slot) (moved : Nat) : Slot :=
  let remaining := source.commitment - moved
  reinsertSlot source.batch remaining (min source.target remaining)

def transferReceiver (source receiver : Slot) (moved minimum : Nat) : Slot :=
  let increased := receiver.target + (source.target - (source.commitment - moved))
  let target := if receiver.batch ≠ 0 ∧ minimum ≤ increased then increased else receiver.target
  reinsertSlot receiver.batch (receiver.commitment + moved) target

/-- Complete successful calls of the source index. Two-position writers
share their pre-state and operands. Creation and reinsertion are reflected
at the end of their containing calls, after reservation sync. -/
inductive IndexCall : Book → Book → Prop where
  | frame (book : Book) : IndexCall book book
  | create {book id k} : 0 < k → IndexCall book (put book id (allocateSlot (book id) 0 k 0))
  | importPosition {book id batch k target} : target < k →
      IndexCall book (put book id (allocateSlot (book id) batch k target))
  | requestRetirement {book id next target} : (book id).batch = 0 →
      target < (book id).commitment →
      IndexCall book (put book id (createSlot next (book id).commitment target))
  | replace (book : Book) (id commitment : Nat) :
      IndexCall book (put book id (reinsertSlot (book id).batch commitment (book id).target))
  | split {book source receiver moved minimum} :
      source ≠ receiver → (book source).retired = false →
      0 < moved → moved ≤ (book source).commitment →
      IndexCall book (put (put book source (splitResidual (book source) moved))
        receiver (allocateSlot (book receiver) (book source).batch moved
          (splitTarget (book source) moved minimum)))
  | transferTo {book source receiver moved minimum} :
      source ≠ receiver → moved ≤ (book source).commitment →
      IndexCall book (put (put book source (splitResidual (book source) moved))
        receiver (transferReceiver (book source) (book receiver) moved minimum))
  | moveNew {book source receiver moved} :
      source ≠ receiver → (book source).batch = 0 →
      0 < moved → moved ≤ (book source).commitment →
      IndexCall book (put (put book source
        (reinsertSlot 0 ((book source).commitment - moved) (book source).target))
        receiver (allocateSlot (book receiver) 0 moved 0))
  | moveExisting {book source receiver moved} :
      source ≠ receiver → (book source).batch = 0 → moved ≤ (book source).commitment →
      IndexCall book (put (put book source
        (reinsertSlot 0 ((book source).commitment - moved) (book source).target))
        receiver (reinsertSlot (book receiver).batch ((book receiver).commitment + moved)
          (if (book receiver).batch = 0 then (book receiver).target else (book receiver).target + moved)))
  | retireResidual (book : Book) (id : Nat) :
      IndexCall book (put book id (reinsertSlot (book id).batch (book id).target (book id).target))
  | retireFull (book : Book) (id : Nat) :
      IndexCall book (put book id { book id with retired := true, reserved := 0 })

private theorem put_accounted {book : Book} {id slot}
    (incoming : ∀ observed, (book observed).Accounted) (next : slot.Accounted) :
    ∀ observed, (put book id slot observed).Accounted := by
  intro observed
  by_cases same : observed = id
  · simpa [put, same] using next
  · simpa [put, same] using incoming observed

theorem IndexCall.accounted {before after} (call : IndexCall before after)
    (incoming : ∀ id, (before id).Accounted) : ∀ id, (after id).Accounted := by
  cases call with
  | frame => exact incoming
  | create positive | importPosition positive =>
    exact put_accounted incoming (allocate_accounted positive)
  | requestRetirement _ positive =>
    exact put_accounted incoming (create_accounted positive)
  | replace | retireResidual =>
    exact put_accounted incoming (reinsert_accounted _ _ _)
  | @split source receiver moved minimum distinct alive positive fits =>
    refine put_accounted (put_accounted incoming (reinsert_accounted _ _ _)) ?_
    by_cases active : (before source).batch = 0
    · intro ⟨_, _, queued⟩
      exact (queued active).elim
    · exact allocate_accounted (split_target_lt (incoming source)
        ⟨alive, by omega, active⟩ positive fits)
  | transferTo =>
    exact put_accounted (put_accounted incoming (reinsert_accounted _ _ _))
      (reinsert_accounted _ _ _)
  | moveNew _ _ positive _ =>
    exact put_accounted (put_accounted incoming (reinsert_accounted _ _ _))
      (allocate_accounted positive)
  | moveExisting =>
    exact put_accounted (put_accounted incoming (reinsert_accounted _ _ _))
      (reinsert_accounted _ _ _)
  | retireFull =>
    apply put_accounted incoming
    intro ⟨dead, _, _⟩
    cases dead

inductive Completed : Book → Book → Prop where
  | empty (book : Book) : Completed book book
  | next {a b c} : Completed a b → IndexCall b c → Completed a c

inductive Committed : Book → Prop where
  | initial : Committed (fun _ => vacant)
  | success {before after} : Committed before → Completed before after → Committed after
  | rollback {book} : Committed book → Committed book

theorem Completed.accounted {a b} (calls : Completed a b)
    (initial : ∀ id, (a id).Accounted) : ∀ id, (b id).Accounted := by
  induction calls with
  | empty => exact initial
  | next _ call ih => exact call.accounted ih

theorem Committed.accounted {book} (history : Committed book) : ∀ id,
    (book id).Accounted := by
  induction history with
  | initial => intro id ⟨_, _, queued⟩; exact (queued rfl).elim
  | success _ calls ih => exact calls.accounted ih
  | rollback _ ih => exact ih

def readSlot (s : Store) (id : Nat) (retired : Bool) : Slot :=
  ⟨batchOf s id, (liveAccount s id).2, targetOf s (nodeOf s id), reservation s id, retired⟩

/-- The compiler layout places the retired flag in byte 14 of the packed
node word. Unbound IDs decode to the empty slot. -/
def decodedSlot (s : Store) (id : Nat) : Slot :=
  let node := nodeOf s id
  if node = 0 then vacant
  else readSlot s id (s (.node node Layout.packed) / 2^112 % 256 != 0)

/-- The accounting projection observes the retired byte of a packed leaf
word, independently of position identity, height and health epoch. -/
def retiredByte (word : Nat) : Nat := word / 2^112 % 256

def slotDataWords (id node : Nat) : List Address :=
  [.position id Layout.binding, .position id Layout.ownerBatch,
    .node node Layout.commitment, .node node Layout.retained, reservedSlot id]

def slotWords (id node : Nat) : List Address :=
  .node node Layout.packed :: slotDataWords id node

def Avoids (writes : List Write) (words : List Address) : Prop :=
  ∀ w ∈ writes, w.1 ∉ words

theorem read_after_writes (s : Store) (writes : List Write) (address : Address) (project : Nat → Nat)
    (apart : ∀ w ∈ writes, w.1 = address → project w.2 = project (s address)) :
    project (applyWrites s writes address) = project (s address) := by
  induction writes generalizing s with
  | nil => rfl
  | cons w tail ih =>
    have head : project (write s w address) = project (s address) := by
      by_cases same : w.1 = address
      · simpa [write, same] using apart w (by simp) same
      · simp [write, Ne.symm same]
    change project (applyWrites (write s w) tail address) = _
    rw [ih _ (fun x hx same => (apart x (List.mem_cons_of_mem _ hx) same).trans head.symm), head]

/-- Side writes may update the packed node's unrelated fields in-place. -/
def KeepsSlot (s : Store) (id : Nat) (writes : List Write) : Prop :=
  let node := nodeOf s id
  let packed := Address.node node Layout.packed
  Avoids writes (slotDataWords id node) ∧
    ∀ w ∈ writes, w.1 = packed → retiredByte w.2 = retiredByte (s packed)

private theorem keeps_slot {s : Store} {id : Nat} {writes : List Write}
    (keeps : KeepsSlot s id writes) :
    decodedSlot (applyWrites s writes) id = decodedSlot s id := by
  have reads : ∀ a ∈ slotDataWords id (nodeOf s id), applyWrites s writes a = s a := by
    intro a ha
    exact read_after_writes s writes a (fun x => x) (fun w hw eq => (keeps.1 w hw (eq ▸ ha)).elim)
  have binding : nodeOf (applyWrites s writes) id = nodeOf s id := reads _ (by simp [slotDataWords])
  have flag := read_after_writes s writes (.node (nodeOf s id) Layout.packed) retiredByte keeps.2
  unfold retiredByte at flag
  unfold decodedSlot
  rw [binding]
  simp only [readSlot, batchOf, liveAccount, binding, commitmentOf, targetOf, reservation]
  rw [reads _ (by simp [slotDataWords]), reads _ (by simp [slotDataWords]),
    reads _ (by simp [slotDataWords]), reads _ (by simp [slotDataWords]), flag]

theorem avoids_slot {s : Store} {id : Nat} {writes : List Write}
    (apart : Avoids writes (slotWords id (nodeOf s id))) :
    decodedSlot (applyWrites s writes) id = decodedSlot s id :=
  keeps_slot ⟨fun w hw ha => apart w hw (List.mem_cons_of_mem _ ha),
    fun w hw eq => (apart w hw (by simp [slotWords, eq])).elim⟩

/-- The selected writes are applied in order. The accompanying tree and
metadata writes are scoped to addresses outside the accounting read footprint.
The selected writes may touch only the chosen position's footprint among
observed positions. This permits inactive or retired leaves in the frame. -/
inductive StorageStep (before after : Store) (id : Nat) (writes : List Write) : Prop where
  | run (sideWrites : List Write) :
      after = applyWrites (applyWrites before writes) sideWrites →
      KeepsSlot (applyWrites before writes) id sideWrites →
      (∀ other, other ≠ id → Avoids writes (slotWords other (nodeOf before other))) →
      (∀ other, other ≠ id →
        KeepsSlot (applyWrites before writes) other sideWrites) →
      StorageStep before after id writes

theorem StorageStep.selected {before after id writes} (h : StorageStep before after id writes) :
    decodedSlot after id = decodedSlot (applyWrites before writes) id := by
  obtain ⟨_, ran, apart, _, _⟩ := h
  rw [ran]
  exact keeps_slot apart

theorem StorageStep.frame {before after id writes} (h : StorageStep before after id writes)
    {other : Nat} (apart : other ≠ id) : decodedSlot after other = decodedSlot before other := by
  obtain ⟨_, ran, _, main, side⟩ := h
  rw [ran, keeps_slot (side other apart), avoids_slot (main other apart)]

private theorem StorageStep.book {before after id writes} (h : StorageStep before after id writes)
    {slot : Slot} (selected : decodedSlot (applyWrites before writes) id = slot) :
    decodedSlot after = put (decodedSlot before) id slot := by
  funext other
  by_cases same : other = id
  · subst other
    simpa [put] using h.selected.trans selected
  · simpa [put, same] using h.frame same

-- A batch write preserves the owner’s low 160 bits.
def batchWrite (s : Store) (id batch : Nat) : Write :=
  let a := Address.position id Layout.ownerBatch
  (a, s a % 2^160 + batch * 2^160)

def allocateWrites (id node owner batch commitment target : Nat) : List Write :=
  [(.node node Layout.commitment, commitment), (.node node Layout.retained, target),
    (.node node Layout.packed, id),
    (.position id Layout.ownerBatch, owner + batch * 2^160),
    (.position id Layout.binding, node)] ++
    (if batch = 0 then [] else [(reservedSlot id, commitment - target)])

def requestWrites (s : Store) (id batch target : Nat) : List Write :=
  [batchWrite s id batch, (.node (nodeOf s id) Layout.retained, target),
    (reservedSlot id, commitmentOf s (nodeOf s id) - target)]

private def reinsertTail (s : Store) (id commitment target : Nat) : List Write :=
  let clear := target ≠ 0 ∧ commitment ≤ target
  (if clear then [(.node (nodeOf s id) Layout.retained, 0), batchWrite s id 0] else []) ++
  [(reservedSlot id, if clear then 0 else reservedFor (batchOf s id) commitment target)]

/-- Commitment and target edits precede _reinsert's conditional clear and
reservation sync. The inputs are the operands before the clear. -/
def reinsertWrites (s : Store) (id commitment target : Nat) : List Write :=
  let node := nodeOf s id
  [(.node node Layout.commitment, commitment), (.node node Layout.retained, target)] ++
    reinsertTail s id commitment target

def residualClear (id : Nat) : Write := (reservedSlot id, 0)

/-- The nonzero retained target becomes the commitment. Reinsertion then
clears the saturated target and batch. Its reservation sync sees zero. -/
def residualWrites (s : Store) (id : Nat) : List Write :=
  let node := nodeOf s id
  [residualClear id, (.node node Layout.commitment, targetOf s node),
    (.node node Layout.retained, 0), batchWrite s id 0]

theorem residual_clear_readbacks (s : Store) (id : Nat) :
    let cleared := write s (residualClear id)
    reservation cleared id = 0 ∧
    liveAccount cleared id = liveAccount s id := by
  simp [residualClear, reservation, liveAccount, nodeOf, commitmentOf, repOf, reservedSlot, write]

def setRetiredByte (word : Nat) : Nat :=
  word % 2^112 + 2^112 + word / 2^120 * 2^120

theorem retired_byte_set (word : Nat) : retiredByte (setRetiredByte word) = 1 := by
  unfold retiredByte setRetiredByte
  omega

def fullWrites (s : Store) (id : Nat) : List Write :=
  let a := Address.node (nodeOf s id) Layout.packed
  [(reservedSlot id, 0), (a, setRetiredByte (s a))]

structure FreshPosition (s : Store) (id node owner : Nat) : Prop where
  unbound : nodeOf s id = 0
  blank : reservation s id = 0
  boundNode : node ≠ 0
  idFits : id < 2^96
  ownerFits : owner < 2^160

structure LiveLeaf (s : Store) (id : Nat) : Prop where
  bound : nodeOf s id ≠ 0
  flag : s (.node (nodeOf s id) Layout.packed) / 2^112 % 256 = 0

private theorem FreshPosition.allocate {s id node owner batch k target}
    (h : FreshPosition s id node owner) :
    decodedSlot (applyWrites s (allocateWrites id node owner batch k target)) id =
      allocateSlot (decodedSlot s id) batch k target := by
  have flag : id / 2^112 = 0 := Nat.div_eq_of_lt (by have := h.idFits; omega)
  have ownerLow : owner / 2^160 = 0 := Nat.div_eq_of_lt h.ownerFits
  have decodeBatch : (owner + batch * 2^160) / 2^160 = batch := by omega
  have unbound := h.unbound
  have blank := h.blank
  simp only [nodeOf, Layout.binding] at unbound
  simp only [reservation, reservedSlot] at blank
  by_cases zero : batch = 0 <;>
    simp [allocateWrites, applyWrites, write, zero, nodeOf, decodedSlot, readSlot, batchOf,
      liveAccount, commitmentOf, targetOf, reservation, reservedSlot, Layout.binding,
      Layout.ownerBatch, Layout.packed, Layout.commitment, Layout.retained,
      unbound, blank, h.boundNode, flag, ownerLow, decodeBatch,
      allocateSlot, createSlot, vacant]

private theorem LiveLeaf.request {s id batch target} (h : LiveLeaf s id) (queued : batch ≠ 0) :
    decodedSlot (applyWrites s (requestWrites s id batch target)) id =
      createSlot batch (decodedSlot s id).commitment target := by
  have bound := h.bound
  have flag := h.flag
  simp only [nodeOf, Layout.binding, Layout.packed] at bound flag
  have decodeBatch : (s (.position id 0) % 2^160 + batch * 2^160) / 2^160 = batch := by omega
  simp [requestWrites, batchWrite, applyWrites, write, nodeOf, decodedSlot, readSlot, batchOf,
    liveAccount, commitmentOf, targetOf, reservation, reservedSlot, Layout.binding,
    Layout.ownerBatch, Layout.packed, Layout.commitment, Layout.retained, bound, flag,
    decodeBatch, createSlot, reservedFor, queued]
  intro zero
  rw [zero, Nat.zero_sub]

private theorem LiveLeaf.reinsert {s id k target} (h : LiveLeaf s id) :
    decodedSlot (applyWrites s (reinsertWrites s id k target)) id =
      reinsertSlot (decodedSlot s id).batch k target := by
  have bound := h.bound
  have flag := h.flag
  simp only [nodeOf, Layout.binding, Layout.packed] at bound flag
  by_cases clear : target ≠ 0 ∧ k ≤ target <;>
    simp [reinsertWrites, reinsertTail, batchWrite, applyWrites, write, nodeOf, decodedSlot, readSlot, batchOf,
      liveAccount, commitmentOf, targetOf, reservation, reservedSlot, Layout.binding,
      Layout.ownerBatch, Layout.packed, Layout.commitment, Layout.retained, bound, flag,
      clear, reinsertSlot, createSlot, reservedFor]

private theorem LiveLeaf.residual {s id} (h : LiveLeaf s id)
    (nonzero : targetOf s (nodeOf s id) ≠ 0) :
    decodedSlot (applyWrites s (residualWrites s id)) id =
      reinsertSlot (decodedSlot s id).batch (targetOf s (nodeOf s id)) (targetOf s (nodeOf s id)) := by
  have bound := h.bound
  have flag := h.flag
  simp only [nodeOf, Layout.binding, Layout.packed, targetOf, Layout.retained] at bound flag nonzero
  simp [residualWrites, residualClear, batchWrite, applyWrites, write, nodeOf, decodedSlot,
    readSlot, batchOf, liveAccount, commitmentOf, targetOf, reservation, reservedSlot, Layout.binding,
    Layout.ownerBatch, Layout.packed, Layout.commitment, Layout.retained, bound, flag,
    nonzero, reinsertSlot, createSlot, reservedFor]

private theorem retire_words {s id} (bound : nodeOf s id ≠ 0) :
    decodedSlot (applyWrites s (fullWrites s id)) id =
      { decodedSlot s id with retired := true, reserved := 0 } := by
  simp only [nodeOf, Layout.binding] at bound
  simp [fullWrites, setRetiredByte, applyWrites, write, nodeOf, decodedSlot, readSlot, batchOf,
    liveAccount, commitmentOf, targetOf, reservation, reservedSlot, Layout.binding,
    Layout.ownerBatch, Layout.packed, Layout.commitment, Layout.retained, bound]
  omega

def remainingAfter (s : Store) (id moved : Nat) : Nat := commitmentOf s (nodeOf s id) - moved
def excessAfter (s : Store) (id moved : Nat) : Nat := targetOf s (nodeOf s id) - remainingAfter s id moved

def debitWrites (s : Store) (id moved : Nat) : List Write :=
  reinsertWrites s id (remainingAfter s id moved) (min (targetOf s (nodeOf s id)) (remainingAfter s id moved))

def splitAllocation (s : Store) (source receiver node owner moved minimum : Nat) : List Write :=
  let excess := excessAfter s source moved
  allocateWrites receiver node owner (batchOf s source) moved (if excess < minimum then 0 else excess)

def transferTarget (s : Store) (source receiver moved minimum : Nat) : Nat :=
  let old := targetOf s (nodeOf s receiver)
  let increased := old + excessAfter s source moved
  if batchOf s receiver ≠ 0 ∧ minimum ≤ increased then increased else old

/-- Accounting writes through receiver order assignment and both commitment edits. -/
def transferPrefix (s : Store) (source receiver moved orderKey : Nat) : List Write :=
  (if batchOf s receiver = 0 then [] else [(reservedSlot receiver, 0), (orderSlot receiver, orderKey)]) ++
  [(.node (nodeOf s source) Layout.commitment, remainingAfter s source moved),
    (.node (nodeOf s receiver) Layout.commitment, commitmentOf s (nodeOf s receiver) + moved)]

private def transferTrim (s : Store) (source receiver moved minimum : Nat) : List Write :=
  (if remainingAfter s source moved < targetOf s (nodeOf s source) then
    [(.node (nodeOf s source) Layout.retained, remainingAfter s source moved)] else []) ++
  (if batchOf s receiver ≠ 0 ∧ minimum ≤ targetOf s (nodeOf s receiver) + excessAfter s source moved then
    [(.node (nodeOf s receiver) Layout.retained, transferTarget s source receiver moved minimum)] else [])

def transferWrites (s : Store) (source receiver moved minimum orderKey : Nat) : List Write :=
  transferPrefix s source receiver moved orderKey ++ transferTrim s source receiver moved minimum ++
    reinsertTail s source (remainingAfter s source moved)
      (min (targetOf s (nodeOf s source)) (remainingAfter s source moved)) ++
    reinsertTail s receiver (commitmentOf s (nodeOf s receiver) + moved)
      (transferTarget s source receiver moved minimum)

/-- Each constructor records the ordered writes of the accounting projection.
For paired calls, the second block runs on the intermediate store. Split
captures the original source batch and excess before source reinsertion. -/
inductive DecodedCall (before after : Store) : Prop where
  | frame {writes} : after = applyWrites before writes →
      (∀ id, KeepsSlot before id writes) → DecodedCall before after
  | create {id node owner k} : 0 < k → FreshPosition before id node owner →
      StorageStep before after id (allocateWrites id node owner 0 k 0) → DecodedCall before after
  | importPosition {id node owner batch k target} : target < k →
      FreshPosition before id node owner →
      StorageStep before after id (allocateWrites id node owner batch k target) → DecodedCall before after
  | requestRetirement {id batch target} : (decodedSlot before id).batch = 0 →
      target < (decodedSlot before id).commitment → batch ≠ 0 → LiveLeaf before id →
      StorageStep before after id (requestWrites before id batch target) → DecodedCall before after
  | replace {id k} : LiveLeaf before id →
      StorageStep before after id (reinsertWrites before id k (targetOf before (nodeOf before id))) →
      DecodedCall before after
  | split {mid source receiver node owner moved minimum} :
      source ≠ receiver → LiveLeaf before source → FreshPosition mid receiver node owner →
      0 < moved → moved ≤ (decodedSlot before source).commitment →
      StorageStep before mid source (debitWrites before source moved) →
      StorageStep mid after receiver (splitAllocation before source receiver node owner moved minimum) →
      DecodedCall before after
  | transferTo {source receiver moved minimum orderKey sideWrites} :
      source ≠ receiver → nodeOf before source ≠ nodeOf before receiver →
      LiveLeaf before source → LiveLeaf before receiver →
      moved ≤ (decodedSlot before source).commitment →
      after = applyWrites (applyWrites before (transferWrites before source receiver moved minimum orderKey)) sideWrites →
      (∀ id, KeepsSlot (applyWrites before (transferWrites before source receiver moved minimum orderKey)) id sideWrites) →
      (∀ id, id ≠ source → id ≠ receiver →
        Avoids (transferWrites before source receiver moved minimum orderKey) (slotWords id (nodeOf before id))) →
      DecodedCall before after
  | moveNew {mid source receiver node owner moved} :
      source ≠ receiver → LiveLeaf before source → FreshPosition mid receiver node owner →
      (decodedSlot before source).batch = 0 → 0 < moved → moved ≤ (decodedSlot before source).commitment →
      StorageStep before mid source
        (reinsertWrites before source (remainingAfter before source moved) (targetOf before (nodeOf before source))) →
      StorageStep mid after receiver (allocateWrites receiver node owner 0 moved 0) →
      DecodedCall before after
  | moveExisting {mid source receiver moved} :
      source ≠ receiver → LiveLeaf before source → LiveLeaf before receiver → LiveLeaf mid receiver →
      (decodedSlot before source).batch = 0 → moved ≤ (decodedSlot before source).commitment →
      StorageStep before mid source
        (reinsertWrites before source (remainingAfter before source moved) (targetOf before (nodeOf before source))) →
      StorageStep mid after receiver (reinsertWrites mid receiver
        (commitmentOf before (nodeOf before receiver) + moved)
        (if batchOf before receiver = 0 then targetOf before (nodeOf before receiver)
          else targetOf before (nodeOf before receiver) + moved)) →
      DecodedCall before after
  | retireResidual {id} : LiveLeaf before id →
      targetOf before (nodeOf before id) ≠ 0 →
      StorageStep before after id (residualWrites before id) → DecodedCall before after
  | retireFull {id} : nodeOf before id ≠ 0 → targetOf before (nodeOf before id) = 0 →
      StorageStep before after id (fullWrites before id) → DecodedCall before after

private theorem LiveLeaf.decoded {s id} (h : LiveLeaf s id) :
    decodedSlot s id = readSlot s id false := by simp [decodedSlot, h.bound, h.flag]

set_option maxHeartbeats 2000000 in
set_option linter.unusedSimpArgs false in
private theorem transfer_reads {s source receiver moved minimum orderKey}
    (apart : source ≠ receiver) (nodes : nodeOf s source ≠ nodeOf s receiver)
    (live : LiveLeaf s source) (receiverLive : LiveLeaf s receiver) :
    let out := applyWrites s (transferWrites s source receiver moved minimum orderKey)
    decodedSlot out source = splitResidual (decodedSlot s source) moved ∧
    decodedSlot out receiver = transferReceiver (decodedSlot s source) (decodedSlot s receiver) moved minimum := by
  have srcBound := live.bound
  have dstBound := receiverLive.bound
  have srcFlag := live.flag
  have dstFlag := receiverLive.flag
  have sourceReserved : 3 * source ≠ 3 * receiver := by omega
  have sourceOrder : 3 * source ≠ 3 * receiver + 1 := by omega
  have receiverOrder : 3 * receiver ≠ 3 * receiver + 1 := by omega
  have ownerLow (id : Nat) : s (.position id 0) % 2^160 / 2^160 = 0 :=
    Nat.div_eq_of_lt (Nat.mod_lt _ (by decide))
  have least : min (targetOf s (nodeOf s source)) (remainingAfter s source moved) =
      if remainingAfter s source moved < targetOf s (nodeOf s source) then
        remainingAfter s source moved else targetOf s (nodeOf s source) := by
    by_cases lt : remainingAfter s source moved < targetOf s (nodeOf s source)
    · rw [if_pos lt, Nat.min_eq_right (Nat.le_of_lt lt)]
    · rw [if_neg lt, Nat.min_eq_left (Nat.le_of_not_gt lt)]
  rw [live.decoded, receiverLive.decoded]
  change decodedSlot (applyWrites s (transferWrites s source receiver moved minimum orderKey)) source =
      reinsertSlot (batchOf s source) (remainingAfter s source moved)
        (min (targetOf s (nodeOf s source)) (remainingAfter s source moved)) ∧
    decodedSlot (applyWrites s (transferWrites s source receiver moved minimum orderKey)) receiver =
      reinsertSlot (batchOf s receiver) (commitmentOf s (nodeOf s receiver) + moved)
        (transferTarget s source receiver moved minimum)
  unfold transferWrites transferPrefix transferTrim reinsertTail reinsertSlot
  by_cases sourceClear : min (targetOf s (nodeOf s source)) (remainingAfter s source moved) ≠ 0 ∧
      remainingAfter s source moved ≤ min (targetOf s (nodeOf s source)) (remainingAfter s source moved) <;>
    by_cases receiverClear : transferTarget s source receiver moved minimum ≠ 0 ∧
      commitmentOf s (nodeOf s receiver) + moved ≤ transferTarget s source receiver moved minimum
  all_goals
    simp (disch := assumption) only [if_pos, if_neg]
    by_cases queued : batchOf s receiver = 0 <;>
      by_cases trim : remainingAfter s source moved < targetOf s (nodeOf s source) <;>
      by_cases carry : minimum ≤ targetOf s (nodeOf s receiver) + excessAfter s source moved
  all_goals
    simp only [least, transferTarget, queued, trim, carry, ne_eq, not_true_eq_false, not_false_eq_true,
      true_and, false_and, if_true, if_false, List.nil_append, List.cons_append, createSlot, reservedFor,
      true_or, Nat.zero_sub]
    simp only [nodeOf, Layout.binding] at nodes srcBound dstBound
    simp only [nodeOf, Layout.binding, Layout.packed] at srcFlag dstFlag
    simp only [batchOf, Layout.ownerBatch] at queued
    simp [decodedSlot, readSlot, liveAccount, batchWrite, batchOf, commitmentOf, targetOf,
      nodeOf, reservation, reservedSlot, orderSlot, Layout.binding, Layout.ownerBatch,
      Layout.commitment, Layout.retained, Layout.packed, applyWrites, write, remainingAfter,
      excessAfter, apart, Ne.symm apart, nodes, Ne.symm nodes, srcBound, dstBound, srcFlag,
      dstFlag, queued, sourceReserved, Ne.symm sourceReserved, sourceOrder, receiverOrder, ownerLow]

theorem DecodedCall.projects {before after} (call : DecodedCall before after) :
    IndexCall (decodedSlot before) (decodedSlot after) := by
  cases call with
  | frame ran apart =>
    have same : decodedSlot after = decodedSlot before := by
      rw [ran]
      exact funext (fun id => keeps_slot (apart id))
    rw [same]
    exact .frame _
  | create positive fresh h =>
    rw [h.book fresh.allocate]
    exact .create positive
  | importPosition strict fresh h =>
    rw [h.book fresh.allocate]
    exact .importPosition strict
  | requestRetirement active strict queued live h =>
    rw [h.book (live.request queued)]
    exact .requestRetirement active strict
  | @replace id k live h =>
    rw [h.book live.reinsert]
    simpa [live.decoded, readSlot] using IndexCall.replace (decodedSlot before) id k
  | split apart live fresh positive fits left right =>
    have leftBook := left.book live.reinsert
    have rightBook := right.book fresh.allocate
    rw [rightBook, left.frame (Ne.symm apart), leftBook]
    simpa [debitWrites, splitAllocation, remainingAfter, excessAfter, splitResidual, splitTarget,
      live.decoded, readSlot, liveAccount] using
      IndexCall.split apart (by rw [live.decoded]; rfl) positive fits
  | @transferTo source receiver moved minimum orderKey sideWrites apart nodes live receiverLive fits ran sideFrame frame =>
    have ⟨left, right⟩ := transfer_reads (moved := moved) (minimum := minimum) (orderKey := orderKey)
      apart nodes live receiverLive
    have book : decodedSlot after = put (put (decodedSlot before) source
        (splitResidual (decodedSlot before source) moved)) receiver
        (transferReceiver (decodedSlot before source) (decodedSlot before receiver) moved minimum) := by
      funext id
      rw [ran, keeps_slot (sideFrame id)]
      by_cases sourceId : id = source
      · subst id
        simpa [put, apart] using left
      · by_cases receiverId : id = receiver
        · subst id
          simpa [put] using right
        · simp [put, sourceId, receiverId, avoids_slot (frame id sourceId receiverId)]
    rw [book]
    exact .transferTo apart fits
  | moveNew apart live fresh active positive fits left right =>
    have leftBook := left.book live.reinsert
    have rightBook := right.book fresh.allocate
    rw [rightBook, left.frame (Ne.symm apart), leftBook]
    have batchZero := active
    simp only [live.decoded, readSlot] at batchZero
    simpa [remainingAfter, live.decoded, readSlot, liveAccount, batchZero] using
      IndexCall.moveNew apart active positive fits
  | moveExisting apart live receiverLive midLive active fits left right =>
    have leftBook := left.book live.reinsert
    have rightBook := right.book midLive.reinsert
    rw [rightBook, left.frame (Ne.symm apart), leftBook]
    have batchZero := active
    simp only [live.decoded, readSlot] at batchZero
    simpa [remainingAfter, live.decoded, receiverLive.decoded, readSlot, liveAccount, batchZero] using
      IndexCall.moveExisting apart active fits
  | @retireResidual id live nonzero h =>
    rw [h.book (live.residual nonzero)]
    simpa [live.decoded, readSlot] using IndexCall.retireResidual (decodedSlot before) id
  | retireFull bound _ h =>
    rw [h.book (retire_words bound)]
    exact .retireFull _ _

inductive CommittedStore : Store → Prop where
  | initial {s} : (∀ id, nodeOf s id = 0) → CommittedStore s
  | success {before after} : CommittedStore before → DecodedCall before after → CommittedStore after
  | rollback {before after} : CommittedStore before →
      after = before → CommittedStore after

theorem CommittedStore.projects {s} (history : CommittedStore s) : Committed (decodedSlot s) := by
  induction history with
  | @initial initialStore empty =>
    have same : decodedSlot initialStore = fun _ => vacant := funext (fun id => by simp [decodedSlot, empty id])
    rw [same]
    exact .initial
  | success _ call ih => exact .success ih (.next (.empty _) call.projects)
  | rollback _ same ih => rw [same]; exact .rollback ih

theorem CommittedStore.accounted {s} (history : CommittedStore s) :
    ∀ id, (decodedSlot s id).Accounted :=
  history.projects.accounted

theorem ready_input_accounting {s : Store} {cut : Cut s} {id price demand healthy ahead reduction book}
    (history : Committed book)
    (observed : book id = readSlot s id false)
    (preview : Preview cut id price demand healthy ahead reduction) :
    0 < reduction ∧ reservation s id = reduction := by
  have live := preview.ready
  unfold previewStatus at live
  have queued : batchOf s id ≠ 0 := by
    intro zero
    simp [zero] at live
  have commitment : 0 < (liveAccount s id).2 := by
    by_cases h : (liveAccount s id).2 = 0
    · simp [h] at live
    · exact Nat.pos_of_ne_zero h
  have h := history.accounted id
  rw [observed] at h
  obtain ⟨strict, amount⟩ := h ⟨rfl, commitment, queued⟩
  have sub := (Word.sub_value preview.subtracted).2
  change targetOf s (nodeOf s id) < (liveAccount s id).2 at strict
  change reservation s id = (liveAccount s id).2 - targetOf s (nodeOf s id) at amount
  exact ⟨by omega, amount.trans sub.symm⟩

theorem ready_input_from_store {s : Store} {cut : Cut s} {id price demand healthy ahead reduction}
    (history : CommittedStore s) (bound : nodeOf s id ≠ 0)
    (live : s (.node (nodeOf s id) Layout.packed) / 2^112 % 256 = 0)
    (preview : Preview cut id price demand healthy ahead reduction) :
    0 < reduction ∧ reservation s id = reduction :=
  ready_input_accounting history.projects (by simp [decodedSlot, bound, live]) preview

end Inv09.RetirementAccounting
