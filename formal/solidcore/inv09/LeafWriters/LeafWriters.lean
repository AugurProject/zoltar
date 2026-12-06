import Cursor

namespace Inv09.LeafWriters

structure Payload where
  rep : Nat
  commitment : Nat
  price : Nat
  retained : Nat
  deriving DecidableEq

def zeroPayload : Payload := ⟨0, 0, 0, 0⟩

structure Store where
  last : Nat
  lastPosition : Nat
  binding : Nat → Nat
  parent : Nat → Nat
  height : Nat → Nat
  payload : Nat → Payload
  /-- Ghost book at physical node keys. Only position allocation adds an entry. -/
  book : Nat → Option Payload

def set (read : Nat → α) (key : Nat) (val : α) (k : Nat) :=
  if k = key then val else read k

def initial : Store := ⟨0, 0, fun _ => 0, fun _ => 0, fun _ => 0,
  fun _ => zeroPayload, fun _ => none⟩

/-- Zero or an allocated key disjoint from every position allocation. -/
def Internal (s : Store) (k : Nat) := k ≤ s.last ∧ s.book k = none

structure Sound (s : Store) : Prop where
  zero : s.book 0 = none
  allocated : ∀ k p, s.book k = some p → k ≤ s.last
  parents : ∀ k, Internal s (s.parent k)
  positive : ∀ k, 0 < s.height k → Internal s k
  binding : ∀ i, 0 < i → i ≤ s.lastPosition → ∃ p, s.book (s.binding i) = some p
  correct : ∀ k p, s.book k = some p → s.payload k = p

theorem initial_sound : Sound initial := by
  constructor <;> simp [initial, Internal] <;> omega

def create (s : Store) (p : Payload) : Store :=
  let k := s.last + 1
  let i := s.lastPosition + 1
  ⟨k, i, set s.binding i k, set s.parent k 0, set s.height k 0, set s.payload k p,
    set s.book k (some p)⟩

def allocateBranch (s : Store) : Store := {s with last := s.last + 1}

def parentWrite (s : Store) (key parent : Nat) : Store :=
  {s with parent := set s.parent key parent}

/-- The aggregate operands are the two stored children read by _refresh.
    Height narrowing is the explicit uint16 conversion in its assignment. -/
def refresh (s : Store) (k l r : Nat) : Store :=
  let a := s.payload l
  let b := s.payload r
  {s with
    height := set s.height k ((max (s.height l) (s.height r) + 1) % (2^16)),
    payload := set s.payload k ⟨a.rep+b.rep, a.commitment+b.commitment, a.price,
      a.retained+b.retained⟩}

/-- The index also performs explicit per-position payload mutations. -/
def writePayload (s : Store) (k : Nat) (g : Payload → Payload) : Store :=
  {s with
    payload := set s.payload k (g (s.payload k)),
    book := set s.book k ((s.book k).map g)}

private theorem create_sound {s} (ok : Sound s) (p : Payload) : Sound (create s p) := by
  have preserve {k} (h : Internal s k) : Internal (create s p) k := by
    obtain ⟨le, no⟩ := h
    exact ⟨by change k ≤ s.last+1; omega, by simp [create, set, show k ≠ s.last+1 by omega, no]⟩
  have z : Internal s 0 := ⟨Nat.zero_le _, ok.zero⟩
  constructor
  · simp [create, set, ok.zero]
  · intro k v h
    by_cases same : k = s.last+1
    · simp [create, same]
    · have old := ok.allocated k v (by simpa [create, set, same] using h)
      change k ≤ s.last+1
      omega
  · intro k
    by_cases same : k = s.last+1
    · simpa [create, set, same] using preserve z
    · simpa only [create, set, ite_eq_right same] using preserve (ok.parents k)
  · intro k hi
    by_cases same : k = s.last+1
    · simp [create, set, same] at hi
    · exact preserve (ok.positive k (by simpa [create, set, same] using hi))
  · intro i pos le
    by_cases same : i = s.lastPosition+1
    · exact ⟨p, by simp [create, set, same]⟩
    · change i ≤ s.lastPosition+1 at le
      obtain ⟨v,hv⟩ := ok.binding i pos (by omega)
      have old := ok.allocated _ _ hv
      exact ⟨v, by simp [create, set, same, show s.binding i ≠ s.last+1 by omega, hv]⟩
  · intro k v h
    by_cases same : k = s.last+1
    · simpa [create, set, same] using h
    · exact (show (create s p).payload k = s.payload k by simp [create, set, same]).trans
        (ok.correct k v (by simpa [create, set, same] using h))

private theorem branch_sound {s} (ok : Sound s) : Sound (allocateBranch s) := by
  have lift {k} (h : Internal s k) : Internal (allocateBranch s) k :=
    ⟨Nat.le_succ_of_le h.1, h.2⟩
  exact ⟨ok.zero, fun k p h => Nat.le_succ_of_le (ok.allocated k p h),
    fun k => lift (ok.parents k), fun k h => lift (ok.positive k h), ok.binding, ok.correct⟩

theorem fresh_branch {s} (ok : Sound s) : Internal (allocateBranch s) (s.last+1) := by
  refine ⟨Nat.le_refl _, ?_⟩
  change s.book (s.last+1) = none
  cases h : s.book (s.last+1) with
  | none => rfl
  | some p => have := ok.allocated _ _ h; omega

private theorem parent_sound {s k value} (ok : Sound s) (valid : Internal s value) :
    Sound (parentWrite s k value) := by
  refine ⟨ok.zero, ok.allocated, ?_, ok.positive, ok.binding, ok.correct⟩
  intro i
  by_cases same : i = k
  · simpa [parentWrite, set, same] using! valid
  · simpa [parentWrite, set, same] using! ok.parents i

private theorem refresh_sound {s k l r} (ok : Sound s) (valid : Internal s k) :
    Sound (refresh s k l r) := by
  refine ⟨ok.zero, ok.allocated, ok.parents, ?_, ok.binding, ?_⟩
  · intro i hi
    by_cases same : i = k
    · exact same ▸ valid
    · exact ok.positive i (by simpa [refresh, set, same] using hi)
  · intro i v h
    change s.book i = some v at h
    have ne : i ≠ k := fun eq => by rw [eq, valid.2] at h; contradiction
    simpa [refresh, set, ne] using ok.correct i v h

private theorem payload_sound {s k g} (ok : Sound s) : Sound (writePayload s k g) := by
  have no {i} (h : s.book i = none) : (writePayload s k g).book i = none := by
    by_cases same : i = k
    · subst k; simp [writePayload, set, h]
    · simp [writePayload, set, same, h]
  have lift {i} (h : Internal s i) : Internal (writePayload s k g) i := ⟨h.1, no h.2⟩
  have atEntry {i p} (h : s.book i = some p) :
      ∃ q, (writePayload s k g).book i = some q := by
    by_cases same : i = k
    · subst k; exact ⟨g p, by simp [writePayload, set, h]⟩
    · exact ⟨p, by simp [writePayload, set, same, h]⟩
  constructor
  · exact no ok.zero
  · intro i p h
    cases old : s.book i with
    | none => rw [no old] at h; contradiction
    | some q => exact ok.allocated _ _ old
  · exact fun i => lift (ok.parents i)
  · exact fun i h => lift (ok.positive i h)
  · intro i pos le
    obtain ⟨p,h⟩ := ok.binding i pos le
    exact atEntry h
  · intro i p h
    by_cases same : i = k
    · subst k
      cases old : s.book i with
      | none => rw [no old] at h; contradiction
      | some q => simpa [writePayload, set, old, ok.correct _ _ old] using h
    · have old : s.book i = some p := by simpa [writePayload, set, same] using h
      simpa [writePayload, set, same] using ok.correct _ _ old

/-- Frame includes the exact ghost book. Every actual payload is recovered
    through its own binding by the soundness invariant in the closing store. -/
structure Frame (s t : Store) : Prop where
  last : s.last ≤ t.last
  book : t.book = s.book
  binding : t.binding = s.binding
  count : t.lastPosition = s.lastPosition
  sound : Sound t

private theorem Frame.trans {s t u} (a : Frame s t) (b : Frame t u) : Frame s u :=
  ⟨Nat.le_trans a.last b.last, b.book.trans a.book, b.binding.trans a.binding,
    b.count.trans a.count, b.sound⟩

private theorem Frame.internal {s t k} (a : Frame s t) (b : Internal s k) : Internal t k :=
  ⟨Nat.le_trans b.1 a.last, a.book ▸ b.2⟩

private theorem identity {s} (ok : Sound s) : Frame s s :=
  ⟨Nat.le_refl _, rfl, rfl, rfl, ok⟩

private theorem parentFrame {s v} (ok : Sound s) (k) (valid : Internal s v) :
    Frame s (parentWrite s k v) := ⟨Nat.le_refl _, rfl, rfl, rfl, parent_sound ok valid⟩

private theorem refreshFrame {s k} (ok : Sound s) (valid : Internal s k) (l r) :
    Frame s (refresh s k l r) := ⟨Nat.le_refl _, rfl, rfl, rfl, refresh_sound ok valid⟩

/-- Ordered projected writes in either rotation. The link-field assignments
    between these writes do not touch parent, height or the tracked payload.
    Child operands at the two refreshes are allowed their actual post-link values. -/
def rotate (s : Store) (id pivot middle a b c d : Nat) : Store :=
  let s := parentWrite s pivot (s.parent id)
  let s := parentWrite s middle id
  let s := parentWrite s id pivot
  refresh (refresh s id a b) pivot c d

theorem rotate_frame {s id pivot} (ok : Sound s) (root : Internal s id)
    (internalPivot : Internal s pivot) (middle a b c d) :
    Frame s (rotate s id pivot middle a b c d) := by
  have p := parentFrame ok pivot (ok.parents id)
  have m := p.trans (parentFrame p.sound middle (p.internal root))
  have i := m.trans (parentFrame m.sound id (m.internal internalPivot))
  have x := i.trans (refreshFrame i.sound (i.internal root) a b)
  exact x.trans (refreshFrame x.sound (x.internal internalPivot) c d)

/-- Child reads at a rotation. Left and right have the same projected writes. -/
structure RotationReads where
  middle : Nat
  oldLeft : Nat
  oldRight : Nat
  newLeft : Nat
  newRight : Nat

def RotationReads.apply (op : RotationReads) (s : Store) (id pivot : Nat) : Store :=
  rotate s id pivot op.middle op.oldLeft op.oldRight op.newLeft op.newRight

/-- For either heavy side the inner rotation takes place if the inward
    grandchild is taller. Its returned replacement is written to the heavy
    child link before the outer rotation reads that link. -/
def heavy (s : Store) (id child inward outward : Nat) (inner outer : RotationReads) : Store × Nat :=
  if s.height inward > s.height outward then
    (outer.apply (inner.apply s child inward) id inward, inward)
  else (outer.apply s id child, child)

private theorem heavy_frame {s id child} (ok : Sound s) (root : Internal s id)
    (positive : 0 < s.height child) (inward outward inner outer) :
    let result := heavy s id child inward outward inner outer
    Frame s result.1 ∧ Internal result.1 result.2 := by
  have ch := ok.positive child positive
  unfold heavy
  split
  · rename_i taller
    have pivot := ok.positive inward (by omega)
    have first := rotate_frame ok ch pivot inner.middle inner.oldLeft inner.oldRight inner.newLeft inner.newRight
    have next := rotate_frame first.sound (first.internal root) (first.internal pivot)
      outer.middle outer.oldLeft outer.oldRight outer.newLeft outer.newRight
    exact ⟨first.trans next, (first.trans next).internal pivot⟩
  · have next := rotate_frame ok root ch outer.middle outer.oldLeft outer.oldRight outer.newLeft outer.newRight
    exact ⟨next, next.internal ch⟩

structure BalanceReads where
  l : Nat
  r : Nat
  ll : Nat
  lr : Nat
  rl : Nat
  rr : Nat
  inner : RotationReads
  outer : RotationReads

def balance (s : Store) (id : Nat) (v : BalanceReads) : Store × Nat :=
  if s.height v.l > s.height v.r + 1 then heavy s id v.l v.lr v.ll v.inner v.outer
  else if s.height v.r > s.height v.l + 1 then heavy s id v.r v.rl v.rr v.inner v.outer
  else (s, id)

theorem balance_frame {s id} (ok : Sound s) (root : Internal s id) (v : BalanceReads) :
    let result := balance s id v
    Frame s result.1 ∧ Internal result.1 result.2 := by
  unfold balance
  split
  · exact heavy_frame ok root (by omega) _ _ _ _
  · split
    · exact heavy_frame ok root (by omega) _ _ _ _
    · exact ⟨identity ok, root⟩

/-- Fuel covers every terminating sequence of repair iterations. The next
    cursor is captured before refreshing, balancing and attaching. -/
def repair (s : Store) (cursor : Nat) : List BalanceReads → Store
  | [] => s
  | v :: tail =>
    if cursor = 0 then s else
    let parent := s.parent cursor
    let result := balance (refresh s cursor v.l v.r) cursor v
    repair (parentWrite result.1 result.2 parent) parent tail

theorem repair_frame {s cursor} (ok : Sound s) (root : Internal s cursor) (reads) :
    Frame s (repair s cursor reads) := by
  induction reads generalizing s cursor with
  | nil => exact identity ok
  | cons v tail ih =>
    simp only [repair]
    split
    · exact identity ok
    · have saved := ok.parents cursor
      have updated := refreshFrame ok root v.l v.r
      obtain ⟨b, _⟩ := balance_frame updated.sound (updated.internal root) v
      have rest := updated.trans b
      have joined := rest.trans (parentFrame rest.sound (balance (refresh s cursor v.l v.r) cursor v).2 (rest.internal saved))
      exact joined.trans (ih joined.sound (joined.internal saved))

/-- After the insertion descent, left and right are the children in the
    order selected by _before. The old parent was read at the terminal leaf. -/
def splice (s : Store) (cursor l r : Nat) (reads : List BalanceReads) : Store :=
  let parent := s.parent cursor
  let k := s.last + 1
  let grown := allocateBranch s
  let linked := parentWrite (parentWrite grown l k) r k
  let joined := parentWrite (refresh linked k l r) k parent
  repair joined parent reads

theorem splice_frame {s} (ok : Sound s) (cursor l r reads) : Frame s (splice s cursor l r reads) := by
  let k := s.last + 1
  have grow : Frame s (allocateBranch s) := ⟨Nat.le_succ _, rfl, rfl, rfl, branch_sound ok⟩
  have fresh := fresh_branch ok
  have lnk := parentFrame grow.sound l fresh
  have link := lnk.trans (parentFrame lnk.sound r (lnk.internal fresh))
  have branch := link.trans (refreshFrame link.sound (link.internal fresh) l r)
  have prior := grow.trans branch
  have joined := prior.trans (parentFrame prior.sound k (prior.internal (ok.parents cursor)))
  exact joined.trans (repair_frame joined.sound (joined.internal (ok.parents cursor)) reads)

def detach (s : Store) (leaf sibling : Nat) (reads : List BalanceReads) : Store :=
  let parent := s.parent leaf
  if parent = 0 then s else
  let grand := s.parent parent
  repair (parentWrite (parentWrite s sibling grand) leaf 0) grand reads

theorem detach_frame {s} (ok : Sound s) (leaf sibling reads) : Frame s (detach s leaf sibling reads) := by
  simp only [detach]
  split
  · exact identity ok
  · have saved := ok.parents (s.parent leaf)
    have bypass := parentFrame ok sibling saved
    have cut := bypass.trans (parentFrame bypass.sound leaf ⟨Nat.zero_le _, bypass.sound.zero⟩)
    exact cut.trans (repair_frame cut.sound (cut.internal saved) reads)

inductive Edit : Store → Store → Prop where
  | unchanged (s) : Edit s s
  | insertEmpty (s leaf) : Edit s (parentWrite s leaf 0)
  | insert (s cursor l r reads) : Edit s (splice s cursor l r reads)
  | remove (s leaf sibling reads) : Edit s (detach s leaf sibling reads)

theorem Edit.frame {s t} (edit : Edit s t) (ok : Sound s) : Frame s t := by
  cases edit with
  | unchanged => exact identity ok
  | insertEmpty => exact parentFrame ok _ ⟨Nat.zero_le _, ok.zero⟩
  | insert => exact splice_frame ok ..
  | remove => exact detach_frame ok ..

inductive History : Store → Prop where
  | init : History initial
  | allocate {s} (h : History s) (p) : History (create s p)
  | write {s} (h : History s) (k g) : History (writePayload s k g)
  | tree {s t} (h : History s) (edit : Edit s t) : History t

theorem History.sound {s} (h : History s) : Sound s := by
  induction h with
  | init => exact initial_sound
  | allocate _ _ ih => exact create_sound ih _
  | write _ _ _ ih => exact payload_sound ih
  | tree _ e ih => exact (e.frame ih).sound

/-- The selected IDs of a transfer cannot resolve to the same economic
    words. Fresh node keys follow the same counter used by splicing. -/
theorem History.binding_unique {s} (h : History s) :
    ∀ i j, 0 < i → i ≤ s.lastPosition → 0 < j → j ≤ s.lastPosition →
      s.binding i = s.binding j → i = j := by
  induction h with
  | init => simp [initial]; omega
  | tree h edit ih =>
    have preserve := edit.frame h.sound
    simpa [preserve.binding, preserve.count] using ih
  | write _ _ _ ih => exact ih
  | @allocate old h p ih =>
    intro i j ip il jp jl eq
    change i ≤ old.lastPosition+1 at il
    change j ≤ old.lastPosition+1 at jl
    have oldKey (k) (pos : 0 < k) (le : k ≤ old.lastPosition) : old.binding k ≤ old.last := by
      obtain ⟨v,hv⟩ := h.sound.binding k pos le
      exact h.sound.allocated _ _ hv
    by_cases a : i = old.lastPosition+1 <;> by_cases b : j = old.lastPosition+1
    · exact a.trans b.symm
    · have := oldKey j jp (by omega)
      simp [create, set, a, b] at eq
      omega
    · have := oldKey i ip (by omega)
      simp [create, set, a, b] at eq
      omega
    · exact ih i j ip (by omega) jp (by omega) (by simpa [create, set, a, b] using eq)

theorem Frame.read {s t} (frame : Frame s t) (ok : Sound s) {id}
    (positive : 0 < id) (issued : id ≤ s.lastPosition) :
    t.binding id = s.binding id ∧ t.payload (t.binding id) = s.payload (s.binding id) := by
  obtain ⟨p,h⟩ := ok.binding id positive issued
  refine ⟨congrFun frame.binding id, ?_⟩
  rw [frame.binding]
  exact (frame.sound.correct _ _ (frame.book ▸ h)).trans (ok.correct _ _ h).symm

theorem edit_read {s t} (history : History s) (edit : Edit s t) {id}
    (positive : 0 < id) (issued : id ≤ s.lastPosition) :
    t.payload (t.binding id) = s.payload (s.binding id) :=
  ((edit.frame history.sound).read history.sound positive issued).2

def setRetained (target : Nat) (p : Payload) : Payload := {p with retained := target}

def requestWrite (s : Store) (id target : Nat) : Store :=
  writePayload s (s.binding id) (setRetained target)

/-- Supply unrelated node words directly. Commitment, price and target are
    the ordinary fields from the projected writer store at every physical key. -/
def words (s : Store) (other : NodeWords) : NodeWords := fun key offset =>
  if offset = Source.commitmentOffset then (s.payload key).commitment
  else if offset = Source.priceOffset then (s.payload key).price
  else if offset = Source.retainedCommitmentOffset then (s.payload key).retained
  else other key offset

/-- The nonzero binding checked by _touch suffices to identify an issued ID. -/
theorem History.issued {s id} (history : History s) (known : s.binding id ≠ 0) :
    0 < id ∧ id ≤ s.lastPosition := by
  induction history with
  | init => exact False.elim (known rfl)
  | tree h e ih =>
    have frame := e.frame h.sound
    rw [frame.binding] at known
    rw [frame.count]
    exact ih known
  | write _ _ _ ih => exact ih known
  | @allocate old h p ih =>
    by_cases newId : id = old.lastPosition+1
    · simp [create, newId]
    · have oldBinding : old.binding id ≠ 0 := by simpa [create, set, newId] using known
      have ⟨pos, le⟩ := ih oldBinding
      exact ⟨pos, Nat.le_succ_of_le le⟩

theorem request_read {s detached t id target accepted} (history : History s)
    (remove : Edit s detached) (insert : Edit (requestWrite detached id target) t)
    (known : s.binding id ≠ 0)
    (healthy : accepted ≤ (s.payload (s.binding id)).price) (word : target < Word.limit)
    (other : NodeWords) :
    let before := s.payload (s.binding id)
    let after := t.payload (t.binding id)
    t.binding id = s.binding id ∧ after = setRetained target before ∧
    after.commitment - target = before.commitment - target ∧
    cursorQuery (words t other) accepted true 1 (t.binding id) 0 = some target := by
  obtain ⟨positive, issued⟩ := history.issued known
  have cut := remove.frame history.sound
  obtain ⟨node, p⟩ := cut.read history.sound positive issued
  have h : History (requestWrite detached id target) := .write (.tree history remove) _ _
  have ins := insert.frame h.sound
  have issued' : id ≤ (requestWrite detached id target).lastPosition := cut.count ▸ issued
  obtain ⟨newNode, q⟩ := ins.read h.sound positive issued'
  have stable : t.binding id = s.binding id := newNode.trans node
  have words : t.payload (t.binding id) = setRetained target (s.payload (s.binding id)) := by
    simpa [requestWrite, writePayload, set, p] using q
  refine ⟨stable, words, by simp [words, setRetained], ?_⟩
  have nz : t.binding id ≠ 0 := stable ▸ known
  have high : accepted ≤ (t.payload (t.binding id)).price := words ▸ healthy
  have retained : (t.payload (t.binding id)).retained = target := by rw [words]; rfl
  by_cases zero : target = 0 <;>
    simp [cursorQuery, storedWeight, LeafWriters.words, Source.commitmentOffset,
      Source.priceOffset, Source.retainedCommitmentOffset, nz, high, retained, Word.add, word, zero]

def reduce (p : Payload) : Payload := {p with commitment := p.retained}

/-- In the partial Ready arm, commitment is read from the surviving retained
    word. _reinsert's nonzero/equality guard then clears the retained word. -/
def partialWrite (s : Store) (id : Nat) : Store :=
  let k := s.binding id
  let reduced := writePayload s k reduce
  let p := reduced.payload k
  if p.retained != 0 && p.commitment ≤ p.retained then writePayload reduced k (setRetained 0)
  else reduced

theorem partial_read {s detached t id} (history : History s) (remove : Edit s detached)
    (insert : Edit (partialWrite detached id) t)
    (known : s.binding id ≠ 0)
    (partialTarget : (s.payload (s.binding id)).retained ≠ 0) :
    t.binding id = s.binding id ∧
    t.payload (t.binding id) = setRetained 0 (reduce (s.payload (s.binding id))) := by
  obtain ⟨positive, issued⟩ := history.issued known
  have cut := remove.frame history.sound
  obtain ⟨node, p⟩ := cut.read history.sound positive issued
  have target : (detached.payload (detached.binding id)).retained ≠ 0 := p ▸ partialTarget
  have write : partialWrite detached id = writePayload
      (writePayload detached (detached.binding id) reduce) (detached.binding id) (setRetained 0) := by
    simp [partialWrite, writePayload, set, reduce, target]
  rw [write] at insert
  have h := History.write (History.write (.tree history remove) (detached.binding id) reduce)
    (detached.binding id) (setRetained 0)
  have ins := insert.frame h.sound
  obtain ⟨newNode, q⟩ := ins.read h.sound positive (cut.count ▸ issued)
  exact ⟨newNode.trans node, by simpa [writePayload, set, p] using q⟩

#print axioms fresh_branch
#print axioms balance_frame
#print axioms repair_frame
#print axioms History.sound
#print axioms History.binding_unique
#print axioms History.issued
#print axioms edit_read
#print axioms request_read
#print axioms partial_read

end Inv09.LeafWriters
