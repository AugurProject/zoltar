import Inv42
import Inv16Getter
import Inv51Packed
import Inv42PhysicalLayout

namespace Inv42.Physical

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityPersistence
  MaturityCollapse MaturityPath MaturityParentReturn RetainedRebuild SameModel
open Inv16FreshRoot.Getter (mappingSlot Storage)

def cell (base : Word) (id : Id) (lane : Fin 3) : Word :=
  mappingSlot (id.zeroExtend 256) (base + Layout.nodes) + BitVec.ofNat 256 lane.val

def counter (base : Word) : Word := base + Layout.counter

def readCounter (base : Word) (storage : Storage) : Id :=
  (storage (counter base)).extractLsb' 0 48

def readRow (base : Word) (storage : Storage) (id : Id) : Node :=
  ⟨storage (cell base id Layout.path),
    ⟨storage (cell base id Layout.units), storage (cell base id Layout.correction)⟩⟩

def decode (base : Word) (storage : Storage) : Store :=
  ⟨readCounter base storage, readRow base storage⟩

structure RepresentsStore (base : Word) (storage : Storage) (s : Store) : Prop where
  frontier : readCounter base storage = s.lastId
  rows : ∀ id, id ≤ s.lastId → readRow base storage id = s.nodes id

theorem RepresentsStore.frame {base storage s} (rep : RepresentsStore base storage s) :
    Frame s (decode base storage) :=
  ⟨by change s.lastId ≤ readCounter base storage; rw [rep.frontier]; exact BitVec.le_refl _,
    rep.rows⟩

/-- Only addresses accessed across this allocation interval need separation.
Row zero is covered even when the initial frontier is zero. -/
structure Separated (base : Word) (old limit : Id) : Prop where
  counterApart : ∀ id, id ≤ limit → ∀ lane, cell base id lane ≠ counter base
  freshApart : ∀ fresh, old < fresh → fresh ≤ limit → ∀ id, id ≤ fresh →
    ∀ x y, (id ≠ fresh ∨ x ≠ y) → cell base id x ≠ cell base fresh y

private def append (s : Store) (row : Node) : Store :=
  ⟨s.lastId + 1, fun id => if id = s.lastId + 1 then row else s.nodes id⟩

private theorem fresh_gt (s : Store) (room : s.lastId ≠ 281474976710655#48) :
    s.lastId < (append s row).lastId := by
  change s.lastId.toNat < (s.lastId + 1#48).toNat
  rw [checkedNext_toNat _ room]
  omega

/-- The append trace records successful allocations only. Nonallocating
helper returns contribute an identity step. -/
inductive Appends : Store → Store → Prop where
  | same (s : Store) : Appends s s
  | one (s : Store) (row : Node) (room : s.lastId ≠ 281474976710655#48) :
      Appends s (append s row)
  | trans : Appends s mid → Appends mid next → Appends s next

private theorem leaf_appends {s next : Store} {key : Key} {amounts : Amounts} {out : Id}
    (returned : leaf s key amounts = .returned next out) : Appends s next := by
  by_cases empty : amounts = zero
  · simp [leaf, empty] at returned
    exact returned.1 ▸ .same s
  · by_cases full : s.lastId = 281474976710655#48
    · simp [leaf, empty, full] at returned
    · simp [leaf, empty, full] at returned
      exact returned.1 ▸ .one s (packLeaf key amounts) full

private theorem branch_appends {s next : Store} {level packed : Word} {out : Id}
    (returned : branch s level packed = .returned next out) : Appends s next := by
  by_cases collapse : (liveSlots (slotAt packed)).length < 2
  · simp [branch, collapse] at returned
    exact returned.1 ▸ .same s
  · by_cases full : s.lastId = 281474976710655#48
    · simp [branch, collapse, full] at returned
    · simp [branch, collapse, full] at returned
      exact returned.1 ▸ .one s _ full

theorem decoded_appends {key : Key} {delta : Amounts} {s next : Store} {root out : Id}
    (run : Decoded key delta s root next out) : Appends s next := by
  induction run with
  | empty returned => exact leaf_appends returned
  | sameKey returned =>
    simp only [update, runReached, importedSameKeyArm, importedLeafBody, Bool.and_self,
      ite_true] at returned
    split at returned
    · exact leaf_appends returned
    · contradiction
  | split _ _ first second => exact .trans (leaf_appends first) (branch_appends second)
  | descend _ _ _ _ returned ih =>
    unfold reachedBranch at returned
    split at returned
    · exact .trans ih (branch_appends returned)
    · contradiction

theorem public_appends {key : Key} {delta : Amounts} {s next : Store} {root out : Id}
    (returned : runPublic key delta s root = .returned next out) : Appends s next := by
  unfold runPublic at returned
  split at returned
  · obtain ⟨rfl, _⟩ := Outcome.returned.inj returned
    exact .same s
  · exact decoded_appends (decoded_of_runAdd returned)

theorem runs_appends {updates s root next out} (runs : Runs updates s root next out) :
    Appends s next := by
  induction runs with
  | start => exact .same _
  | step returned _ ih => exact .trans (public_appends returned) ih

private def counterField : Inv51.Storage.Field := ⟨0, 0, 48⟩

private def rowWord (row : Node) (lane : Fin 3) : Word :=
  if lane = Layout.path then row.path
  else if lane = Layout.units then row.amounts.units
  else row.amounts.correction

private def writeRow (base : Word) (storage : Storage) (id : Id) (row : Node) : Storage :=
  fun address =>
    if address = cell base id Layout.path then row.path
    else if address = cell base id Layout.units then row.amounts.units
    else if address = cell base id Layout.correction then row.amounts.correction
    else storage address

private def writeAppend (base : Word) (storage : Storage) (id : Id) (row : Node) : Storage :=
  writeRow base (Inv51.Storage.writeField storage (counter base) counterField id) id row

private theorem writeRow_elsewhere {base storage id row address}
    (apart : ∀ lane, address ≠ cell base id lane) :
    writeRow base storage id row address = storage address := by
  simp [writeRow, apart]

private theorem writeRow_here {base storage id row} {lane : Fin 3}
    (apart : ∀ other, lane ≠ other → cell base id lane ≠ cell base id other) :
    writeRow base storage id row (cell base id lane) = rowWord row lane := by
  by_cases path : lane = Layout.path
  · simp [writeRow, rowWord, path]
  · by_cases units : lane = Layout.units
    · rw [writeRow, rowWord, ite_eq_right (apart _ path), ite_eq_right path, units]
      simp
    · have corr : lane = Layout.correction := by
        apply Fin.ext
        have hp : lane.val ≠ 0 := fun h => path (Fin.ext h)
        have hu : lane.val ≠ 1 := fun h => units (Fin.ext h)
        have bound := lane.isLt
        change lane.val = 2
        omega
      rw [writeRow, rowWord, ite_eq_right (apart _ path), ite_eq_right path,
        ite_eq_right (apart _ units), ite_eq_right units, corr]
      simp

private theorem read_replaced_counter (word : Word) (id : Id) :
    (Inv51.Storage.replaceField counterField word id).extractLsb' 0 48 = id := by
  apply BitVec.eq_of_getLsbD_eq
  intro bit bound
  rw [BitVec.getLsbD_extractLsb', Nat.zero_add]
  -- `id : BitVec 48` matches `BitVec counterField.width` only after unfolding.
  erw [Inv51.Storage.replace_bit counterField word id bit (by omega)]
  simp [counterField, bound]

private theorem writeAppend_oldRow {base storage s row old limit}
    (sep : Separated base old limit) (fresh : old < (append s row).lastId)
    (bound : (append s row).lastId ≤ limit) {id : Id} (earlier : id < (append s row).lastId)
    (lane : Fin 3) :
    writeAppend base storage (append s row).lastId row (cell base id lane) =
      storage (cell base id lane) := by
  rw [writeAppend, writeRow_elsewhere (fun other =>
    sep.freshApart _ fresh bound id (BitVec.le_of_lt earlier) lane other
      (.inl (BitVec.ne_of_lt earlier)))]
  exact Inv51.Storage.writeField_elsewhere _ _ _ _ _
    (sep.counterApart id (BitVec.le_trans (BitVec.le_of_lt earlier) bound) lane)

private theorem append_rep {base storage s row old limit}
    (sep : Separated base old limit) (lower : old ≤ s.lastId)
    (bound : (append s row).lastId ≤ limit) (room : s.lastId ≠ 281474976710655#48)
    (rep : RepresentsStore base storage s) :
    RepresentsStore base (writeAppend base storage (append s row).lastId row) (append s row) := by
  have gt := fresh_gt (row := row) s room
  have fresh := Nat.lt_of_le_of_lt lower gt
  constructor
  · unfold readCounter writeAppend
    rw [writeRow_elsewhere (fun lane => Ne.symm (sep.counterApart _ bound lane))]
    -- `BitVec 48` matches `BitVec counterField.width` only after unfolding.
    erw [Inv51.Storage.writeField_here]
    rw [read_replaced_counter]
  · intro id le
    by_cases same : id = (append s row).lastId
    · subst id
      have read (lane : Fin 3) :=
        writeRow_here (base := base) (row := row)
          (storage := Inv51.Storage.writeField storage (counter base) counterField (append s row).lastId)
          (lane := lane) (fun other different =>
            sep.freshApart _ fresh bound _ (BitVec.le_refl _) lane other (.inr different))
      rw [show (append s row).nodes (append s row).lastId = row from ite_eq_left rfl]
      have unitsPath : Layout.units ≠ Layout.path := by decide
      have correctionPath : Layout.correction ≠ Layout.path := by decide
      have correctionUnits : Layout.correction ≠ Layout.units := by decide
      simp [readRow, writeAppend, read, rowWord, unitsPath, correctionPath, correctionUnits]
    · have earlier : id < (append s row).lastId := BitVec.lt_of_le_ne le same
      have oldBound : id ≤ s.lastId := by
        change id.toNat < (s.lastId + 1#48).toNat at earlier
        rw [checkedNext_toNat _ room] at earlier
        exact Nat.le_of_lt_succ earlier
      simp only [readRow, writeAppend_oldRow sep fresh bound earlier]
      change readRow base storage id = if id = s.lastId + 1 then row else s.nodes id
      have distinct : id ≠ s.lastId + 1 := same
      rw [ite_eq_right distinct]
      exact rep.rows id oldBound

/-- Chronological word replay for the append trace. Each allocation writes
the packed counter and the three full words of one row. -/
inductive Writes (base : Word) : Store → Store → Storage → Storage → Prop where
  | same (s : Store) (storage : Storage) : Writes base s s storage storage
  | one (s : Store) (row : Node) (room : s.lastId ≠ 281474976710655#48)
      (storage : Storage) :
      Writes base s (append s row) storage (writeAppend base storage (append s row).lastId row)
  | trans : Writes base s mid before during → Writes base mid next during after →
      Writes base s next before after

theorem Appends.replay {s next : Store} (appends : Appends s next) (base : Word)
    (before : Storage) : ∃ after, Writes base s next before after := by
  induction appends generalizing before with
  | same s => exact ⟨before, .same s before⟩
  | one s row room => exact ⟨_, .one s row room before⟩
  | trans _ _ left right =>
    obtain ⟨_, first⟩ := left before
    obtain ⟨_, second⟩ := right _
    exact ⟨_, .trans first second⟩

theorem Writes.frontier {base s next before after} (writes : Writes base s next before after) :
    s.lastId ≤ next.lastId := by
  induction writes with
  | same => exact BitVec.le_refl _
  | one s _ room _ => exact BitVec.le_of_lt (fresh_gt s room)
  | trans _ _ first second => exact BitVec.le_trans first second

theorem Writes.noAllocation {base s next before after}
    (writes : Writes base s next before after) (same : s.lastId = next.lastId) :
    after = before := by
  induction writes with
  | same => rfl
  | one s row room _ => exact ((BitVec.ne_of_lt (fresh_gt (row := row) s room)) same).elim
  | trans first second left right =>
    have middle := BitVec.le_antisymm first.frontier
      (same.symm ▸ second.frontier)
    rw [right (middle.symm.trans same), left middle]

theorem Writes.readback {base s next before after old limit}
    (writes : Writes base s next before after) (sep : Separated base old limit)
    (lower : old ≤ s.lastId) (upper : next.lastId ≤ limit)
    (rep : RepresentsStore base before s) : RepresentsStore base after next := by
  induction writes with
  | same => exact rep
  | one _ _ room _ => exact append_rep sep lower upper room rep
  | trans left right first second =>
    exact second (BitVec.le_trans lower left.frontier) upper
      (first lower (BitVec.le_trans right.frontier upper) rep)

theorem Writes.oldCells {base s next before after old limit}
    (writes : Writes base s next before after) (sep : Separated base old limit)
    (lower : old ≤ s.lastId) (upper : next.lastId ≤ limit)
    (id : Id) (bounded : id ≤ s.lastId) (lane : Fin 3) :
    after (cell base id lane) = before (cell base id lane) := by
  induction writes with
  | same => rfl
  | one s row room _ =>
    have gt := fresh_gt (row := row) s room
    exact writeAppend_oldRow sep (Nat.lt_of_le_of_lt lower gt) upper
      (Nat.lt_of_le_of_lt bounded gt) lane
  | trans left right first second =>
    rw [second (BitVec.le_trans lower left.frontier) upper (BitVec.le_trans bounded left.frontier),
      first lower (BitVec.le_trans right.frontier upper) bounded]

theorem Writes.outside {base s next before after}
    (writes : Writes base s next before after) (address : Word)
    (notCounter : address ≠ counter base)
    (outside : ∀ id, s.lastId < id → id ≤ next.lastId → ∀ lane, address ≠ cell base id lane) :
    after address = before address := by
  induction writes with
  | same => rfl
  | one s row room _ =>
    rw [writeAppend, writeRow_elsewhere (outside _ (fresh_gt (row := row) s room) (BitVec.le_refl _))]
    exact Inv51.Storage.writeField_elsewhere _ _ _ _ _ notCounter
  | trans left right first second =>
    rw [second (fun id lo hi => outside id (Nat.lt_of_le_of_lt left.frontier lo) hi),
      first (fun id lo hi => outside id lo (BitVec.le_trans hi right.frontier))]

theorem Writes.counterPadding {base s next before after old limit}
    (writes : Writes base s next before after) (sep : Separated base old limit)
    (upper : next.lastId ≤ limit) {bit : Nat} (highBit : 48 ≤ bit) (bound : bit < 256) :
    (after (counter base)).getLsbD bit = (before (counter base)).getLsbD bit := by
  induction writes with
  | same => rfl
  | one _ _ _ _ =>
    rw [writeAppend, writeRow_elsewhere (fun lane => Ne.symm (sep.counterApart _ upper lane))]
    erw [Inv51.Storage.writeField_here, Inv51.Storage.replace_bit _ _ _ _ bound]
    simp [counterField, show ¬ bit < 48 by omega]
  | trans _ right first second =>
    rw [second upper, first (BitVec.le_trans right.frontier upper)]

/-- The modeled public normal return. The guard keeps the complete uint64
input root. An active return narrows the root and zero-extends the result. -/
inductive PublicReturn (base : Word) (key : Key) (delta : Amounts)
    (before : Storage) (root : BitVec 64) : Storage → BitVec 64 → Prop where
  | guarded : key = 0 ∨ delta = zero → PublicReturn base key delta before root before root
  | active {s next : Store} {after : Storage} {out : Id} :
      key ≠ 0 → delta ≠ zero → RepresentsStore base before s →
      runPublic key delta s (root.setWidth 48) = .returned next out →
      Writes base s next before after →
      PublicReturn base key delta before root after (out.setWidth 64)

abbrev Queries := (Key → Option Amounts) × (Key → Option Amounts) × Word

def queries (s : Store) (root : Id) : Queries :=
  (fun key => Inv42.get s key 25 root, fun cutoff => pinnedPrefix s cutoff 25 root,
    totalUnits s root)

def readQueries (base : Word) (storage : Storage) (root : BitVec 64) : Queries :=
  queries (decode base storage) (root.setWidth 48)

private theorem canonical (id : Id) : (id.setWidth 64).setWidth 48 = id := by
  rw [BitVec.setWidth_setWidth_of_le _ (by decide : 48 ≤ 64), BitVec.setWidth_eq]

theorem zero_sentinel {base delta before root after out}
    (returned : PublicReturn base 0 delta before root after out) :
    after = before ∧ out = root ∧ readQueries base after out = readQueries base before root := by
  cases returned with
  | guarded => exact ⟨rfl, rfl, rfl⟩
  | active positive => exact (positive rfl).elim

theorem readback_queries {base storage s root entries}
    (rep : RepresentsStore base storage s) (model : Model s 25 root entries)
    (empty : (s.nodes 0).amounts = zero) :
    readQueries base storage (root.setWidth 64) = queries s root := by
  have rawEmpty : ((decode base storage).nodes 0).amounts = zero := by
    change (readRow base storage 0).amounts = zero
    rw [rep.rows 0 (Nat.zero_le _), empty]
  obtain ⟨point, prefixes, total⟩ :=
    observations model (model.preserve rep.frame) empty rawEmpty (fun _ => rfl)
  unfold readQueries queries
  rw [canonical, funext point, funext prefixes, total]

private theorem queries_eq {s next root out}
    (h : (∀ key, Inv42.get s key 25 root = Inv42.get next key 25 out) ∧
      (∀ cutoff, pinnedPrefix s cutoff 25 root = pinnedPrefix next cutoff 25 out) ∧
      totalUnits s root = totalUnits next out) :
    queries s root = queries next out := by
  unfold queries
  rw [funext h.1, funext h.2.1, h.2.2]

theorem positive_update {base before after s next root out key delta entries}
    (positive : key ≠ 0) (model : Model s 25 root entries)
    (empty : (s.nodes 0).amounts = zero)
    (returned : runPublic key delta s root = .returned next out)
    (beforeRep : RepresentsStore base before s) (writes : Writes base s next before after)
    (sep : Separated base s.lastId next.lastId) :
    RepresentsStore base after next ∧
    (∀ query, (readQueries base after (out.setWidth 64)).1 query =
      some ((sum (pointEntries entries query)).plus (if query = key then delta else zero))) ∧
    (∀ cutoff, (readQueries base after (out.setWidth 64)).2.1 cutoff =
      some ((sum (through entries cutoff)).plus (effect key cutoff delta))) := by
  have rep := writes.readback sep (BitVec.le_refl _) (BitVec.le_refl _) beforeRep
  obtain ⟨_, finalModel, frame, _⟩ := Inv42.step returned empty model
  have nextEmpty : (next.nodes 0).amounts = zero := by
    rwa [frame.rows 0 (Nat.zero_le _)]
  rw [readback_queries rep finalModel nextEmpty]
  refine ⟨rep, fun query => point_update (query := query) returned positive empty model, ?_⟩
  intro cutoff
  simpa only [queries, contribution, ite_eq_right positive] using
    prefix_update (cutoff := cutoff) returned empty model

theorem positive_residues {base before after s next root out key delta entries}
    (positive : key ≠ 0) (model : Model s 25 root entries)
    (empty : (s.nodes 0).amounts = zero)
    (returned : runPublic key delta s root = .returned next out)
    (beforeRep : RepresentsStore base before s) (writes : Writes base s next before after)
    (sep : Separated base s.lastId next.lastId) :
    ∃ prior result,
      (readQueries base before (root.setWidth 64)).1 key = some prior ∧
      (readQueries base after (out.setWidth 64)).1 key = some result ∧
      result.units.toNat = (prior.units.toNat + delta.units.toNat) % 2^256 ∧
      result.correction.toNat = (prior.correction.toNat + delta.correction.toNat) % 2^256 := by
  let prior := sum (pointEntries entries key)
  have oldPoint : (readQueries base before (root.setWidth 64)).1 key = some prior := by
    rw [readback_queries beforeRep model empty]
    exact get_sound model empty key
  obtain ⟨_, point, _⟩ := positive_update positive model empty returned beforeRep writes sep
  exact ⟨prior, prior.plus delta, oldPoint, by simpa only [↓reduceIte] using! point key,
    independent_residues prior delta⟩

theorem runs_readback {base before after s next root out updates entries}
    (runs : Runs updates s root next out) (model : Model s 25 root entries)
    (empty : (s.nodes 0).amounts = zero)
    (beforeRep : RepresentsStore base before s) (writes : Writes base s next before after)
    (sep : Separated base s.lastId next.lastId) :
    readQueries base after (out.setWidth 64) = queries next out := by
  have rep := writes.readback sep (BitVec.le_refl _) (BitVec.le_refl _) beforeRep
  obtain ⟨_, finalModel, frame, _⟩ := runs.accumulates empty model
  have nextEmpty : (next.nodes 0).amounts = zero := by
    rwa [frame.rows 0 (Nat.zero_le _)]
  exact readback_queries rep finalModel nextEmpty

theorem retained {base before after s next root out old updates entries snapshot}
    (runs : Runs updates s root next out) (model : Model s 25 root entries)
    (historical : Model s 25 old snapshot) (empty : (s.nodes 0).amounts = zero)
    (beforeRep : RepresentsStore base before s) (writes : Writes base s next before after)
    (sep : Separated base s.lastId next.lastId) :
    readRow base after old = readRow base before old ∧
    readQueries base after (old.setWidth 64) = readQueries base before (old.setWidth 64) := by
  have rep := writes.readback sep (BitVec.le_refl _) (BitVec.le_refl _) beforeRep
  obtain ⟨_, _, frame, _⟩ := runs.accumulates empty model
  have nextEmpty : (next.nodes 0).amounts = zero := by
    rwa [frame.rows 0 (Nat.zero_le _)]
  constructor
  · rw [rep.rows old (BitVec.le_trans historical.bounded frame.frontier),
      beforeRep.rows old historical.bounded, frame.rows old historical.bounded]
  · rw [readback_queries rep (historical.preserve frame) nextEmpty,
      readback_queries beforeRep historical empty]
    exact (queries_eq (runs.retained model historical empty)).symm

theorem permutation {base before left right s a b root ra rb xs ys entries}
    (first : Runs xs s root a ra) (second : Runs ys s root b rb) (reordered : xs.Perm ys)
    (model : Model s 25 root entries) (empty : (s.nodes 0).amounts = zero)
    (rep : RepresentsStore base before s)
    (writesLeft : Writes base s a before left) (writesRight : Writes base s b before right)
    (sepLeft : Separated base s.lastId a.lastId) (sepRight : Separated base s.lastId b.lastId) :
    readQueries base left (ra.setWidth 64) = readQueries base right (rb.setWidth 64) := by
  rw [runs_readback first model empty rep writesLeft sepLeft,
      runs_readback second model empty rep writesRight sepRight]
  exact queries_eq (first.permutation second reordered model empty)

theorem inverse {base before after s next root out key delta entries}
    (runs : Runs [⟨key, delta⟩, ⟨key, delta.negate⟩] s root next out)
    (model : Model s 25 root entries) (empty : (s.nodes 0).amounts = zero)
    (rep : RepresentsStore base before s) (writes : Writes base s next before after)
    (sep : Separated base s.lastId next.lastId) :
    readQueries base after (out.setWidth 64) = readQueries base before (root.setWidth 64) := by
  rw [runs_readback runs model empty rep writes sep, readback_queries rep model empty]
  exact (queries_eq (runs.inverse model empty)).symm

theorem public_replay {base before s next root out key delta}
    (returned : runPublic key delta s root = .returned next out)
    (rep : RepresentsStore base before s) :
    ∃ after, Writes base s next before after ∧
      PublicReturn base key delta before (root.setWidth 64) after (out.setWidth 64) := by
  by_cases guard : key = 0 ∨ delta = zero
  · simp only [runPublic, ite_eq_left guard] at returned
    obtain ⟨rfl, rfl⟩ := Outcome.returned.inj returned
    exact ⟨before, .same _ _, .guarded guard⟩
  · obtain ⟨after, writes⟩ := (public_appends returned).replay base before
    exact ⟨after, writes, .active (fun h => guard (.inl h)) (fun h => guard (.inr h)) rep
      (by rwa [canonical]) writes⟩

/-- The modeled returns carry uint64 words throughout the history. -/
inductive WordRuns (base : Word) : List Entry → Storage → BitVec 64 → Storage → BitVec 64 → Prop
  | start : WordRuns base [] storage root storage root
  | step : PublicReturn base entry.deadline entry.amounts before root during middle →
      WordRuns base rest during middle after out →
      WordRuns base (entry :: rest) before root after out

theorem word_runs {base before s next root out updates old limit}
    (runs : Runs updates s root next out) (rep : RepresentsStore base before s)
    (sep : Separated base old limit) (lower : old ≤ s.lastId) (upper : next.lastId ≤ limit) :
    ∃ after, Writes base s next before after ∧
      WordRuns base updates before (root.setWidth 64) after (out.setWidth 64) := by
  induction runs generalizing before with
  | start => exact ⟨before, .same _ _, .start⟩
  | step returned rest ih =>
    obtain ⟨during, first, publicReturn⟩ := public_replay returned rep
    obtain ⟨_, suffix⟩ := (runs_appends rest).replay base during
    have midUpper := BitVec.le_trans suffix.frontier upper
    obtain ⟨after, last, history⟩ :=
      ih (first.readback sep lower midUpper rep) (BitVec.le_trans lower first.frontier) upper
    exact ⟨after, .trans first last, .step publicReturn history⟩

private def advance (key : Key) (delta : Amounts) : Outcome → Outcome
  | .returned s root => runPublic key delta s root
  | failure => failure

private def returnedRoot : Outcome → Option Id
  | .returned _ id => some id
  | _ => none

/-- Two permutations of the same three positive-key deltas can return
different IDs. Both schedules leave only the correction at key two. -/
theorem different_root_ids :
    let start := Outcome.returned MaturityInitial.initialStore MaturityInitial.initialRoot
    let units : Amounts := ⟨1, 0⟩
    let correction : Amounts := ⟨0, 1⟩
    returnedRoot (advance 2 correction (advance 1 units.negate (advance 1 units start))) = some 2 ∧
    returnedRoot (advance 1 units.negate (advance 1 units (advance 2 correction start))) = some 1 := by
  constructor <;> rfl

private def exampleStart := Outcome.returned MaturityInitial.initialStore 0
private def exampleUnits : Amounts := ⟨1, 0⟩
private def exampleCorrection : Amounts := ⟨0, 1⟩
private def exampleA : Entry := ⟨1, exampleUnits⟩
private def exampleB : Entry := ⟨1, exampleUnits.negate⟩
private def exampleC : Entry := ⟨2, exampleCorrection⟩
private def leftExample :=
  advance 2 exampleCorrection
    (advance 1 exampleUnits.negate (advance 1 exampleUnits exampleStart))
private def rightExample :=
  advance 1 exampleUnits.negate
    (advance 1 exampleUnits (advance 2 exampleCorrection exampleStart))

private def exampleStore : Outcome → Store
  | .returned s _ => s
  | _ => MaturityInitial.initialStore

private def smallCell (i : Fin 12) : Word :=
  cell 0 (BitVec.ofNat 48 (i.val / 3)) ⟨i.val % 3, Nat.mod_lt _ (by decide)⟩

private theorem example_separated : Separated 0 0 3 := by
  have counterApart : ∀ i : Fin 12, smallCell i ≠ counter 0 := by native_decide
  have distinct : ∀ i j : Fin 12, i ≠ j → smallCell i ≠ smallCell j := by native_decide
  let index (id : Id) (lane : Fin 3) (bound : id ≤ 3) : Fin 12 :=
    ⟨3 * id.toNat + lane.val, by
      have hi : id.toNat ≤ 3 := bound
      have hl := lane.isLt
      omega⟩
  have atIndex (id : Id) (lane : Fin 3) (bound : id ≤ 3) :
      smallCell (index id lane bound) = cell 0 id lane := by
    have hl := lane.isLt
    have div : (3 * id.toNat + lane.val) / 3 = id.toNat := by omega
    have mod : (3 * id.toNat + lane.val) % 3 = lane.val := by omega
    simp [smallCell, index, div, mod]
  constructor
  · intro id bound lane
    rw [← atIndex id lane bound]
    exact counterApart _
  · intro fresh _ bound id earlier x y apart
    have lower := BitVec.le_trans earlier bound
    rw [← atIndex id x lower, ← atIndex fresh y bound]
    apply distinct
    intro same
    have eq := congrArg Fin.val same
    change 3 * id.toNat + x.val = 3 * fresh.toNat + y.val at eq
    have hx := x.isLt
    have hy := y.isLt
    exact apart.elim (fun h => h (BitVec.eq_of_toNat_eq (by omega)))
      (fun h => h (Fin.ext (by omega)))

/-- Both orders start from empty physical storage at base zero. The roots
are the returned uint64 words and the observations read the two word images. -/
theorem physical_example :
    Separated 0 0 3 ∧
    ∃ left right : Storage, ∃ leftRoot rightRoot : BitVec 64,
      Writes 0 MaturityInitial.initialStore (exampleStore leftExample) (fun _ => 0) left ∧
      Writes 0 MaturityInitial.initialStore (exampleStore rightExample) (fun _ => 0) right ∧
      WordRuns 0 [exampleA, exampleB, exampleC] (fun _ => 0) 0 left leftRoot ∧
      WordRuns 0 [exampleC, exampleA, exampleB] (fun _ => 0) 0 right rightRoot ∧
      leftRoot = 2 ∧ rightRoot = 1 ∧ leftRoot ≠ rightRoot ∧
      readQueries 0 left leftRoot = readQueries 0 right rightRoot := by
  let a := exampleA
  let b := exampleB
  let c := exampleC
  let la := advance 1 exampleUnits exampleStart
  let lb := advance 1 exampleUnits.negate la
  let rc := advance 2 exampleCorrection exampleStart
  let ra := advance 1 exampleUnits rc
  have laReturn : la = .returned (exampleStore la) 1 := by rfl
  have lbReturn : lb = .returned (exampleStore lb) 0 := by rfl
  have lcReturn : leftExample = .returned (exampleStore leftExample) 2 := by rfl
  have rcReturn : rc = .returned (exampleStore rc) 1 := by rfl
  have raReturn : ra = .returned (exampleStore ra) 3 := by rfl
  have rbReturn : rightExample = .returned (exampleStore rightExample) 1 := by rfl
  have lab : runPublic 1 exampleUnits.negate (exampleStore la) 1 = .returned (exampleStore lb) 0 := by
    conv at lbReturn => lhs; change advance 1 exampleUnits.negate la; rw [laReturn]
    exact lbReturn
  have lbc : runPublic 2 exampleCorrection (exampleStore lb) 0 =
      .returned (exampleStore leftExample) 2 := by
    conv at lcReturn => lhs; change advance 2 exampleCorrection lb; rw [lbReturn]
    exact lcReturn
  have rca : runPublic 1 exampleUnits (exampleStore rc) 1 = .returned (exampleStore ra) 3 := by
    conv at raReturn => lhs; change advance 1 exampleUnits rc; rw [rcReturn]
    exact raReturn
  have rab : runPublic 1 exampleUnits.negate (exampleStore ra) 3 =
      .returned (exampleStore rightExample) 1 := by
    conv at rbReturn => lhs; change advance 1 exampleUnits.negate ra; rw [raReturn]
    exact rbReturn
  have first : Runs [a, b, c] MaturityInitial.initialStore 0 (exampleStore leftExample) 2 :=
    .step laReturn (.step lab (.step lbc (.start _ _)))
  have second : Runs [c, a, b] MaturityInitial.initialStore 0 (exampleStore rightExample) 1 :=
    .step rcReturn (.step rca (.step rab (.start _ _)))
  have reordered : [a, b, c].Perm [c, a, b] :=
    (List.Perm.cons a (List.Perm.swap c b [])).trans (List.Perm.swap c a [b])
  have rep : RepresentsStore 0 (fun _ => 0) MaturityInitial.initialStore := ⟨rfl, fun _ _ => rfl⟩
  have short : Separated 0 0 2 :=
    ⟨fun id hi => example_separated.counterApart id (Nat.le_trans hi (by decide)),
     fun fresh lo hi => example_separated.freshApart fresh lo (Nat.le_trans hi (by decide))⟩
  obtain ⟨left, lw, leftHistory⟩ := word_runs first rep short (by decide) (by decide)
  obtain ⟨right, rwrites, rightHistory⟩ := word_runs second rep example_separated (by decide) (by decide)
  exact ⟨example_separated, left, right, 2, 1, lw, rwrites, leftHistory, rightHistory, rfl, rfl, by decide,
    permutation first second reordered (SplitModel.initial_model 24) rfl rep lw rwrites
      short example_separated⟩

private def fixtureAmounts (result : Option Amounts) : List Nat :=
  match result with
  | none => []
  | some a => [a.units.toNat, a.correction.toNat]

/-- Export the concrete transition inputs and the expected counter/row writes and
query results. The EVM driver independently executes the pinned Solidity bodies. -/
def emitFixtures : IO Unit := do
  let a := exampleA
  let b := exampleB
  let c := exampleC
  let guarded : Entry := ⟨0, exampleUnits⟩
  let noDelta : Entry := ⟨1, zero⟩
  for (initialRoot, entries) in [(0x12000000000000#64, [guarded, noDelta, a, b, c]),
      (0#64, [c, a, b])] do
    IO.println "history"
    let mut before : Storage := fun _ => 0
    let mut root := initialRoot
    for entry in entries do
      let s := decode 0 before
      let some (next, out) := Inv42.add entry.deadline entry.amounts s root
        | throw (IO.userError "Fixture update failed")
      let mut writes : List (List Nat) := []
      for id in [s.lastId.toNat + 1 : next.lastId.toNat + 1] do
        let fresh := BitVec.ofNat 48 id
        let row := next.nodes fresh
        before := writeAppend 0 before fresh row
        writes := writes ++ [[(counter 0).toNat, (before (counter 0)).toNat]]
        for lane in [Layout.path, Layout.units, Layout.correction] do
          writes := writes ++ [[(cell 0 fresh lane).toNat, (rowWord row lane).toNat]]
      let (point, inclusiveRead, total) := readQueries 0 before out
      let checks := if out = (out.setWidth 48).setWidth 64 then
        [[total.toNat]] ++ ([0, 1, 2, 3, 4] : List Key).map
          (fun k => [k.toNat] ++ fixtureAmounts (point k) ++ fixtureAmounts (inclusiveRead k))
        else []
      let header := [root.toNat, entry.deadline.toNat, entry.amounts.units.toNat,
        entry.amounts.correction.toNat, out.toNat]
      let fields := (header :: [writes.length] :: writes ++ checks).map
        (fun ns => "[" ++ String.intercalate "," (ns.map toString) ++ "]")
      IO.println ("[" ++ String.intercalate "," fields ++ "]")
      root := out

#print axioms public_appends
#print axioms runs_appends
#print axioms Appends.replay
#print axioms Writes.noAllocation
#print axioms Writes.readback
#print axioms Writes.oldCells
#print axioms Writes.outside
#print axioms Writes.counterPadding
#print axioms public_replay
#print axioms word_runs
#print axioms zero_sentinel
#print axioms readback_queries
#print axioms positive_update
#print axioms positive_residues
#print axioms retained
#print axioms permutation
#print axioms inverse
#print axioms different_root_ids
#print axioms physical_example

end Inv42.Physical
