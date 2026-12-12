import Inv16SetterStorage

set_option warningAsError true

namespace Inv16FreshRoot.SetterTrace

open Getter QuestionMap SetterStorage

/-- The remaining fuel counts loop checks, including the final stop. -/
def descend (s : DecodedStore) (key : Nat) :
    Nat → Nat → Option (List Nat × Nat)
  | 0, _ => none
  | fuel + 1, root => by
    letI : Decidable (stopsHere s key root) := by
      unfold stopsHere
      infer_instance
    exact if stopsHere s key root then some ([], root)
      else (descend s key fuel (selected (s.nodes root) key)).map
        (fun (path, stop) => (root :: path, stop))

private theorem descentOf {s : DecodedStore} {key fuel root stop : Nat} {path : List Nat}
    (success : descend s key fuel root = some (path, stop)) :
    Descent s key root path stop := by
  induction fuel generalizing root path with
  | zero => simp [descend] at success
  | succ fuel ih =>
    by_cases halt : stopsHere s key root
    · simp [descend, halt] at success
      obtain ⟨rfl, rfl⟩ := success
      exact .stop halt
    · cases deeper : descend s key fuel (selected (s.nodes root) key) with
      | none => simp [descend, halt, deeper] at success
      | some result =>
        obtain ⟨tail, last⟩ := result
        simp [descend, halt, deeper] at success
        obtain ⟨rfl, rfl⟩ := success
        exact .push halt (ih deeper)

inductive RowField where
  | key | value | links
  deriving DecidableEq

inductive Slot where
  | nodeCount | indexCount | index (question : Word) | row (id : Nat) (field : RowField)
  deriving DecidableEq

def address (base : Word) : Slot → Word
  | .nodeCount => nodeCounter base
  | .indexCount => indexCounter base
  | .index q => indexSlot base q
  | .row id .key => rowBase base id + Layout.key
  | .row id .value => rowBase base id + Layout.value
  | .row id .links => rowBase base id + Layout.links

abbrev Writes := List (Slot × Word)

def rowWrites (before : Storage) (base : Word) (id : Nat) (row : StorageNode) : Writes :=
  [(.nodeCount, replaceLow64 (before (nodeCounter base)) id),
   (.row id .key, BitVec.ofNat 256 row.key),
   (.row id .value, BitVec.ofNat 256 row.value),
   (.row id .links, replaceLinks (before (address base (.row id .links))) row)]

def indexWrites (before : Storage) (base q : Word) (s : Indices) (key : Nat) : Writes :=
  if s.index q.toNat = 0 then
    [(.indexCount, replaceLow64 (before (indexCounter base)) key),
     (.index q, replaceLow64 (before (indexSlot base q)) key)]
  else []

structure Cursor where
  root : Nat
  tree : DecodedStore
  writes : Writes

def alloc (before : Storage) (base : Word) (c : Cursor) (row : StorageNode) : Option Cursor := do
  let (id, tree) ← allocate c.tree row
  return ⟨id, tree, c.writes ++ rowWrites before base id row⟩

def join (before : Storage) (base : Word) (c : Cursor) (left right : Nat) : Option Cursor :=
  if left = 0 then some { c with root := right }
  else if right = 0 then some { c with root := left }
  else
    let first := (c.tree.nodes left).key
    alloc before base c ⟨first, 0, left, right,
      (Nat.log2 (first ^^^ (c.tree.nodes right).key) + 1) % (2 ^ 16)⟩

def seed (before : Storage) (base : Word) (c : Cursor) (stop key value : Nat) : Option Cursor := do
  let leaf ← alloc before base c ⟨key, value, 0, 0, 0⟩
  if stop = 0 ∨ (c.tree.nodes stop).key = key then
    return leaf
  else if key < (c.tree.nodes stop).key then
    join before base leaf leaf.root stop
  else
    join before base leaf stop leaf.root

def pop (before : Storage) (base : Word) (key parent : Nat) (c : Cursor) : Option Cursor :=
  let row := c.tree.nodes parent
  if key.testBit (row.bit - 1) then join before base c row.left c.root
  else join before base c c.root row.right

def pops (before : Storage) (base : Word) (key : Nat) : List Nat → Cursor → Option Cursor
  | [], c => some c
  | parent :: tail, c => do
    let next ← pop before base key parent c
    pops before base key tail next

structure Result where
  indices : Indices
  cursor : Cursor

def Result.state (out : Result) : State := ⟨out.indices, out.cursor.tree⟩

def run (before : Storage) (base q value : Word) (s : State) (root : Root) :
    Option Result := do
  if value = 0 then none else
    let (key, indices) ← assignIndex s.indices q.toNat
    let (path, stop) ← descend s.tree key 257 root.toNat
    let start := ⟨root.toNat, s.tree, indexWrites before base q s.indices key⟩
    let initial ← seed before base start stop key value.toNat
    let final ← pops before base key path.reverse initial
    return ⟨indices, final⟩

private def Cursor.result (c : Cursor) := (c.root, c.tree)

private theorem allocResult {before base c row out} (h : alloc before base c row = some out) :
    allocate c.tree row = some out.result := by
  cases a : allocate c.tree row with
  | none => simp [alloc, a] at h
  | some pair =>
    obtain ⟨id, tree⟩ := pair
    simp [alloc, a] at h
    subst out
    rfl

private theorem joinResult {before base c left right out}
    (h : join before base c left right = some out) :
    joinUpdate c.tree left right = some out.result := by
  by_cases l : left = 0
  · obtain rfl := Option.some.inj (by simpa [join, l] using h)
    simp [joinUpdate, l, Cursor.result]
  · by_cases r : right = 0
    · obtain rfl := Option.some.inj (by simpa [join, l, r] using h)
      simp [joinUpdate, l, r, Cursor.result]
    · simpa only [joinUpdate, ite_eq_right l, ite_eq_right r] using
        allocResult (by simpa only [join, ite_eq_right l, ite_eq_right r] using h)

private theorem seedResult {before base c stop key value out}
    (h : seed before base c stop key value = some out) :
    insertAtStop c.tree stop key value = some out.result := by
  cases a : alloc before base c ⟨key, value, 0, 0, 0⟩ with
  | none => simp [seed, a] at h
  | some leaf =>
    simp only [seed, a] at h
    simp only [insertAtStop, leafUpdate, allocResult a, Cursor.result]
    by_cases stopped : stop = 0 ∨ (c.tree.nodes stop).key = key
    · simp [stopped] at h
      subst out
      simp [stopped]
    · by_cases smaller : key < (c.tree.nodes stop).key
      · simpa [stopped, smaller, Cursor.result] using
          joinResult (by simpa only [ite_eq_right stopped, ite_eq_left smaller] using! h)
      · simpa [stopped, smaller, Cursor.result] using
          joinResult (by simpa only [ite_eq_right stopped, ite_eq_right smaller] using! h)

private theorem popResult {before base key parent c out}
    (h : pop before base key parent c = some out) :
    popParent key parent c.result = some out.result := by
  by_cases right : key.testBit ((c.tree.nodes parent).bit - 1) = true
  · simpa only [popParent, Cursor.result, rebuildAncestor, siblingOf, right, ↓reduceIte] using!
      joinResult (by simpa only [pop, right, ↓reduceIte] using! h)
  · simpa only [popParent, Cursor.result, rebuildAncestor, siblingOf, right, ↓reduceIte] using!
      joinResult (by simpa only [pop, right, ↓reduceIte] using! h)

private theorem popsResult {before base key path c out}
    (h : pops before base key path c = some out) :
    runPops key path c.result = some out.result := by
  induction path generalizing c with
  | nil => exact congrArg (Option.map Cursor.result) h
  | cons parent tail ih =>
    cases a : pop before base key parent c with
    | none => simp [pops, a] at h
    | some next =>
      simpa [runPops, popResult a] using ih (by simpa [pops, a] using h)

private def last (writes : Writes) (slot : Slot) : Option Word :=
  match writes with
  | [] => none
  | (tag, word) :: tail => (last tail slot).or (if slot = tag then some word else none)

private theorem lastAppend (left right : Writes) (slot : Slot) :
    last (left ++ right) slot = (last right slot).or (last left slot) := by
  induction left with
  | nil => simp only [List.nil_append, last]; cases last right slot <;> rfl
  | cons head tail ih =>
    obtain ⟨tag, word⟩ := head
    simp only [List.cons_append, last, ih]
    cases last right slot <;> rfl

private def rowWord (before : Storage) (base : Word) (id : Nat) (row : StorageNode) :
    RowField → Word
  | .key => BitVec.ofNat 256 row.key
  | .value => BitVec.ofNat 256 row.value
  | .links => replaceLinks (before (address base (.row id .links))) row

def MayWrite (old count : Nat) (q : Word) (missing : Prop) : Slot → Prop
  | .nodeCount => True
  | .indexCount => missing
  | .index other => missing ∧ other = q
  | .row id _ => old < id ∧ id ≤ count

private structure Summary (before : Storage) (base q : Word) (s : State)
    (key : Nat) (c : Cursor) : Prop where
  grows : s.tree.lastId ≤ c.tree.lastId
  rootFits : c.root < 2 ^ 64
  fits : ∀ id, RowFits (c.tree.nodes id)
  node : s.tree.lastId < c.tree.lastId →
    last c.writes .nodeCount = some (replaceLow64 (before (nodeCounter base)) c.tree.lastId)
  rows : ∀ id field, last c.writes (.row id field) =
    if s.tree.lastId < id ∧ id ≤ c.tree.lastId then
      some (rowWord before base id (c.tree.nodes id) field) else none
  indices : ∀ slot, (∀ id field, slot ≠ .row id field) → slot ≠ .nodeCount →
    last c.writes slot = last (indexWrites before base q s.indices key) slot
  covered : ∀ write ∈ c.writes, MayWrite s.tree.lastId c.tree.lastId q
    (s.indices.index q.toNat = 0) write.1

private theorem startSummary {before base q s key root}
    (rootFits : root < 2 ^ 64) (fits : ∀ id, RowFits (s.tree.nodes id)) :
    Summary before base q s key ⟨root, s.tree, indexWrites before base q s.indices key⟩ := by
  refine ⟨Nat.le_refl _, rootFits, fits, fun impossible => (Nat.lt_irrefl _ impossible).elim,
    ?_, fun _ _ _ => rfl, ?_⟩
  · intro id field
    have impossible : ¬ (s.tree.lastId < id ∧ id ≤ s.tree.lastId) := by omega
    by_cases missing : s.indices.index q.toNat = 0 <;> simp [indexWrites, missing, last, impossible]
  · intro write member
    by_cases missing : s.indices.index q.toNat = 0
    · simp [indexWrites, missing] at member
      rcases member with rfl | rfl <;> simp [MayWrite, missing]
    · simp [indexWrites, missing] at member

private theorem allocSummary {before base q s key c row out}
    (pre : Summary before base q s key c) (fits : RowFits row)
    (success : alloc before base c row = some out) :
    Summary before base q s key out ∧ c.tree.lastId < out.tree.lastId := by
  by_cases room : c.tree.lastId + 1 < 2 ^ 64
  · simp [alloc, allocate, checkedIncrement, room] at success
    subst out
    have grows := pre.grows
    refine ⟨⟨by dsimp; omega, room, ?_, ?_, ?_, ?_, ?_⟩, Nat.lt_succ_self _⟩
    · intro id
      dsimp
      split
      · exact fits
      · exact pre.fits id
    · intro _
      simp [lastAppend, rowWrites, last]
    · intro id field
      by_cases fresh : id = c.tree.lastId + 1
      · subst id
        have live : s.tree.lastId < c.tree.lastId + 1 := by omega
        cases field <;> simp [lastAppend, rowWrites, last, rowWord, live]
      · have sameRange : (s.tree.lastId < id ∧ id ≤ c.tree.lastId + 1) ↔
            (s.tree.lastId < id ∧ id ≤ c.tree.lastId) := by omega
        cases field <;> simp [lastAppend, rowWrites, last, fresh, sameRange, pre.rows]
    · intro slot notRow notCount
      simp [lastAppend, rowWrites, last, notRow, notCount, pre.indices slot notRow notCount]
    · intro write member
      rcases List.mem_append.mp member with old | new
      · have covered := pre.covered write old
        change MayWrite s.tree.lastId (c.tree.lastId + 1) q
          (s.indices.index q.toNat = 0) write.1
        generalize write.1 = tag at covered ⊢
        cases tag with
        | nodeCount => exact covered
        | indexCount => exact covered
        | index => exact covered
        | row => exact ⟨covered.1, Nat.le_succ_of_le covered.2⟩
      · have live : s.tree.lastId < c.tree.lastId + 1 := by omega
        simp [rowWrites] at new
        rcases new with rfl | rfl | rfl | rfl <;> simp [MayWrite, live]
  · simp [alloc, allocate, checkedIncrement, room] at success

private theorem joinSummary {before base q s key c left right out}
    (pre : Summary before base q s key c) (lFit : left < 2 ^ 64) (rFit : right < 2 ^ 64)
    (success : join before base c left right = some out) :
    Summary before base q s key out ∧ c.tree.lastId ≤ out.tree.lastId := by
  by_cases l : left = 0
  · simp [join, l] at success
    subst out
    exact ⟨{ pre with rootFits := rFit }, Nat.le_refl _⟩
  · by_cases r : right = 0
    · simp [join, l, r] at success
      subst out
      exact ⟨{ pre with rootFits := lFit }, Nat.le_refl _⟩
    · have h := allocSummary pre
        (show RowFits ⟨_, 0, left, right, _⟩ from
          ⟨(pre.fits left).1, by change 0 < 2 ^ 256; decide, lFit, rFit, Nat.mod_lt _ (by decide)⟩)
        (by simpa only [join, ite_eq_right l, ite_eq_right r] using success)
      exact ⟨h.1, Nat.le_of_lt h.2⟩

private theorem seedSummary {before base q s key c stop value out}
    (pre : Summary before base q s key c) (keyFits : key < 2 ^ 256)
    (valueFits : value < 2 ^ 256) (stopFits : stop < 2 ^ 64)
    (success : seed before base c stop key value = some out) :
    Summary before base q s key out ∧ c.tree.lastId < out.tree.lastId := by
  cases a : alloc before base c ⟨key, value, 0, 0, 0⟩ with
  | none => simp [seed, a] at success
  | some leaf =>
    have made := allocSummary pre ⟨keyFits, valueFits, by change 0 < 2 ^ 64; decide,
      by change 0 < 2 ^ 64; decide, by change 0 < 2 ^ 16; decide⟩ a
    simp only [seed, a] at success
    split at success
    · obtain rfl := Option.some.inj success
      exact made
    · split at success
      · have joined := joinSummary made.1 made.1.rootFits stopFits success
        exact ⟨joined.1, Nat.lt_of_lt_of_le made.2 joined.2⟩
      · have joined := joinSummary made.1 stopFits made.1.rootFits success
        exact ⟨joined.1, Nat.lt_of_lt_of_le made.2 joined.2⟩

private theorem popsSummary {before base q s key path c out}
    (pre : Summary before base q s key c)
    (success : pops before base key path c = some out) :
    Summary before base q s key out ∧ c.tree.lastId ≤ out.tree.lastId := by
  induction path generalizing c with
  | nil =>
    obtain rfl := Option.some.inj success
    exact ⟨pre, Nat.le_refl _⟩
  | cons parent tail ih =>
    cases a : pop before base key parent c with
    | none => simp [pops, a] at success
    | some next =>
      have row := pre.fits parent
      have popped : Summary before base q s key next ∧ c.tree.lastId ≤ next.tree.lastId := by
        dsimp only [pop] at a
        split at a
        · exact joinSummary pre row.2.2.1 pre.rootFits a
        · exact joinSummary pre pre.rootFits row.2.2.2.1 a
      have later := ih popped.1 (by simpa [pops, a] using success)
      exact ⟨later.1, Nat.le_trans popped.2 later.2⟩

/-- The modeled transaction's chronological whole-word writes, including each
    successful counter increment. -/
def physicalWrites (base : Word) (out : Result) : List (Word × Word) :=
  out.cursor.writes.map (fun write => (address base write.1, write.2))

def Relevant (count : Nat) : Slot → Prop
  | .row id _ => 0 < id ∧ id ≤ count
  | _ => True

/-- Only aliases between a potential write and a represented word matter.
    Repeated writes to the same logical counter are allowed. -/
def Separate (base q : Word) (s t : State) : Prop :=
  ∀ writer, MayWrite s.tree.lastId t.tree.lastId q (s.indices.index q.toNat = 0) writer →
    ∀ reader, Relevant t.tree.lastId reader → reader ≠ writer →
      address base reader ≠ address base writer

private theorem physicalLast {base slot} {writes : Writes}
    (separate : ∀ write ∈ writes, slot ≠ write.1 → address base slot ≠ address base write.1) :
    effectsOf (writes.map (fun write => (address base write.1, write.2))) (address base slot) =
      last writes slot := by
  induction writes with
  | nil => rfl
  | cons head tail ih =>
    obtain ⟨tag, word⟩ := head
    have later := ih (fun write member => separate write (List.mem_cons_of_mem _ member))
    by_cases same : slot = tag
    · subst slot
      simp only [List.map_cons, effectsOf, last, later]
    · have diff := separate (tag, word) (by simp) same
      simp only [List.map_cons, effectsOf, last, later, ite_eq_right same, ite_eq_right diff]

set_option maxHeartbeats 600000 in
private theorem summarize {before base q s key out}
    (summary : Summary before base q s key out.cursor)
    (grows : s.tree.lastId < out.cursor.tree.lastId)
    (assigned : assignIndex s.indices q.toNat = some (key, out.indices))
    (valid : s.Valid) (separate : Separate base q s out.state) :
    SetterEffects s out.state before (effectsOf (physicalWrites base out)) base q := by
  have atSlot (slot) (live : Relevant out.cursor.tree.lastId slot) :
      effectsOf (physicalWrites base out) (address base slot) = last out.cursor.writes slot :=
    physicalLast (fun write member diff => separate write.1 (summary.covered write member)
      slot live diff)
  have atRow (id field) (live : 0 < id ∧ id ≤ out.cursor.tree.lastId) :=
    atSlot (.row id field) live
  have atIndex (slot) (live : Relevant out.cursor.tree.lastId slot)
      (notRow : ∀ id field, slot ≠ .row id field) (notCount : slot ≠ .nodeCount) :=
    (atSlot slot live).trans (summary.indices slot notRow notCount)
  refine ⟨(atSlot .nodeCount trivial).trans (summary.node grows), ?_, ?_, ?_, ?_⟩
  · intro id new allocated
    have live : 0 < id ∧ id ≤ out.cursor.tree.lastId := ⟨by omega, allocated⟩
    have write (field : RowField) : effectsOf (physicalWrites base out)
        (address base (.row id field)) = some (rowWord before base id (out.cursor.tree.nodes id) field) :=
      (atRow id field live).trans ((summary.rows id field).trans (ite_eq_left ⟨new, allocated⟩))
    exact ⟨summary.fits id, write .key, write .value, write .links⟩
  · intro id positive retained slot member
    have live : 0 < id ∧ id ≤ out.cursor.tree.lastId := ⟨positive, Nat.le_trans retained summary.grows⟩
    have old : ¬ s.tree.lastId < id := Nat.not_lt_of_ge retained
    simp [rowSlots] at member
    rcases member with rfl | rfl | rfl
    · simpa [address, old] using (atRow id .key live).trans (summary.rows id .key)
    · simpa [address, old] using (atRow id .value live).trans (summary.rows id .value)
    · simpa [address, old] using (atRow id .links live).trans (summary.rows id .links)
  · have count := atIndex .indexCount trivial (by simp) (by decide)
    have selected := atIndex (.index q) trivial (by simp) (by simp)
    by_cases missing : s.indices.index q.toNat = 0
    · have fresh := (assignIndexSpec valid.1 assigned).2.2.2.2.2.2.1 missing
      simp [missing]
      constructor
      · simpa [address, indexWrites, missing, last, fresh.1] using count
      · simpa [address, indexWrites, missing, last, fresh.1] using selected
    · simp only [ite_eq_right missing]
      intro slot member
      simp at member
      rcases member with rfl | rfl
      · simpa [address, indexWrites, missing, last] using count
      · simpa [address, indexWrites, missing, last] using selected
  · intro other diff
    have keep := atIndex (.index other) trivial (by simp) (by simp)
    by_cases missing : s.indices.index q.toNat = 0 <;>
      simpa [address, indexWrites, missing, last, diff] using keep

private theorem descentStopFits {s key root path stop}
    (descent : Descent s key root path stop) (fits : ∀ id, RowFits (s.nodes id))
    (rootFits : root < 2 ^ 64) : stop < 2 ^ 64 := by
  induction descent with
  | stop => exact rootFits
  | @push parent _ _ _ _ ih =>
    apply ih
    have row := fits parent
    unfold selected
    split
    · exact row.2.2.2.1
    · exact row.2.2.1

theorem certificate {before base q value s root out}
    (valid : s.Valid) (rootValid : ValidInput s.tree root.toNat)
    (fits : ∀ id, RowFits (s.tree.nodes id))
    (success : run before base q value s root = some out)
    (separate : Separate base q s out.state) :
    SetNonzero s root.toNat q.toNat value.toNat out.state out.cursor.root ∧
      out.cursor.root < 2 ^ 64 ∧
      SetterEffects s out.state before (effectsOf (physicalWrites base out)) base q := by
  by_cases zero : value = 0
  · simp [run, zero] at success
  · simp only [run, ite_eq_right zero] at success
    cases a : assignIndex s.indices q.toNat with
    | none => simp [a] at success
    | some assigned =>
      obtain ⟨key, indices⟩ := assigned
      cases d : descend s.tree key 257 root.toNat with
      | none => simp [a, d] at success
      | some found =>
        obtain ⟨path, stop⟩ := found
        let start : Cursor := ⟨root.toNat, s.tree, indexWrites before base q s.indices key⟩
        simp [a, d] at success
        change (seed before base start stop key value.toNat |>.bind fun initial =>
          (pops before base key path.reverse initial).bind fun final =>
            some (⟨indices, final⟩ : Result)) = some out at success
        cases b : seed before base start stop key value.toNat with
        | none => simp [b] at success
        | some initial =>
          cases p : pops before base key path.reverse initial with
          | none => simp [b, p] at success
          | some final =>
            simp [b, p] at success
            subst out
            have visited := descentOf d
            have rootFits := root.isLt
            have indexSpec := assignIndexSpec valid.1 a
            have keyFits : key < 2 ^ 256 := by
              have bounded := indexSpec.1.2.1 q.toNat
              rw [indexSpec.2.2.2.1] at bounded
              have width := indexSpec.1.1
              omega
            have seeded := seedSummary (startSummary (before := before) (base := base)
              (q := q) (key := key) rootFits fits) keyFits value.isLt
              (descentStopFits visited fits rootFits) b
            have rebuilt := popsSummary seeded.1 p
            have nonzero : value.toNat ≠ 0 := fun h => zero (BitVec.eq_of_toNat_eq h)
            exact ⟨.success nonzero rootValid a visited (seedResult b) (popsResult p),
              rebuilt.1.rootFits, summarize rebuilt.1 (Nat.lt_of_lt_of_le seeded.2 rebuilt.2)
                a valid separate⟩

/-- The modeled storage result uses the sequential replay of the same writes. -/
def commit (base : Word) (before : Storage) (out : Result) : Storage :=
  (physicalWrites base out).foldl writeWord before

private theorem decodedRowsFit {before base s}
    (raw : s = Getter.decodeTree before (treeBase base)) (id : Nat) :
    RowFits (s.nodes id) := by
  rw [raw]
  exact ⟨BitVec.isLt _, BitVec.isLt _, BitVec.isLt _, BitVec.isLt _, BitVec.isLt _⟩

theorem postRepresentation {before base q value s root out}
    (valid : s.Valid) (rootValid : ValidInput s.tree root.toNat)
    (raw : s.tree = Getter.decodeTree before (treeBase base))
    (pre : Readback.StorageRep s before base) (counters : CounterRep s before base)
    (success : run before base q value s root = some out)
    (separate : Separate base q s out.state) :
    Readback.StorageRep out.state (commit base before out) base ∧
      CounterRep out.state (commit base before out) base := by
  obtain ⟨step, _, writes⟩ := certificate valid rootValid (decodedRowsFit raw) success separate
  rw [commit, ← applyEffectsOf]
  exact SetterStorage.postRepresentation valid pre counters step writes

open AlreadyFixed (Universe prepareTail)
open CoordinatorStorage (assignRoot childKey publicRead readRoot)
open Inv16Coordinator (encode raw)
open Lineage (Outcome Reads storedWord)

private abbrev fixedTree := CoordinatorStorage.Layout.fixedTree

/-- Callback using the modeled write replay on normal nonzero completion. -/
def setter (base : Word) (s : State)
    (before : Storage) (root : Root) (q value : Word) : Option (Storage × Root) :=
  (run before base q value s root).map
    (fun out => (commit base before out, BitVec.ofNat 64 out.cursor.root))

theorem firstFix {before s parent forkQuestion proposal out}
    (valid : s.Valid) (rootValid : ValidInput s.tree (readRoot before parent).toNat)
    (rawRows : s.tree = Getter.decodeTree before (treeBase fixedTree))
    (pre : CoordinatorStorage.StorageRep s before) (counters : CounterRep s before fixedTree)
    (miss : Reads s (readRoot before parent).toNat (forkQuestion parent).toNat (storedWord none))
    (success : run before fixedTree (forkQuestion parent) (encode (some proposal))
      s (readRoot before parent) = some out)
    (separate : Separate fixedTree (forkQuestion parent) s out.state)
    (assignment : AssignmentSeparate out.state fixedTree (childKey parent (raw proposal))) :
    let root := readRoot before parent
    let child := childKey parent (raw proposal)
    let next := BitVec.ofNat 64 out.cursor.root
    let after := commit fixedTree before out
    (∃ result, prepareTail (Readback.physicalMap fixedTree (setter fixedTree s)) before
      (readRoot before) forkQuestion parent child (raw proposal) = some result ∧
      result.actions = [.get root (forkQuestion parent),
        .set root (forkQuestion parent) (encode (some proposal)), .assignFixedRoot child next] ∧
      result.store = after ∧ result.fixedRoots child = readRoot (assignRoot after child next) child) ∧
    publicRead (assignRoot after child next) child (forkQuestion parent) =
      some (Composition.publicValue (some proposal)) := by
  obtain ⟨step, width, writes⟩ :=
    certificate valid rootValid (decodedRowsFit rawRows) success separate
  have valueExact : (encode (some proposal)).toNat = storedWord (some proposal) :=
    Nat.mod_eq_of_lt (FirstWrite.encodedInRange proposal)
  rw [valueExact] at step
  have rootExact : (BitVec.ofNat 64 out.cursor.root).toNat = out.cursor.root := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt width]
  have invoked : setter fixedTree s before (readRoot before parent) (forkQuestion parent)
      (encode (some proposal)) =
      some (applyEffects before (effectsOf (physicalWrites fixedTree out)),
        BitVec.ofNat 64 out.cursor.root) := by
    simp [setter, success, commit, applyEffectsOf]
  rw [show commit fixedTree before out =
    applyEffects before (effectsOf (physicalWrites fixedTree out)) from (applyEffectsOf _ _).symm]
  exact SetterStorage.firstFix valid rootValid pre counters miss (rootExact.symm ▸ step)
    writes invoked assignment

#print axioms certificate
#print axioms postRepresentation
#print axioms firstFix

end Inv16FreshRoot.SetterTrace
