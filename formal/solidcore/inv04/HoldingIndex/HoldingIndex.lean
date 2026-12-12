import Current
import MaturityInitial

namespace Inv04HoldingIndex

open Inv04Current MaturityLeaf
open MaturityPath (Point effect)

set_option maxHeartbeats 1000000

abbrev query := MaturityInitial.query

structure Root where
  store : Store
  id : Id

def Root.total (r : Root) : Amounts := (r.store.nodes r.id).amounts
def Root.readPrefix (r : Root) (key : Key) : Amounts := query r.store r.id key

def initial : Root := ⟨MaturityInitial.initialStore, MaturityInitial.initialRoot⟩

def encode (rate weighted : Nat) : Amounts := ⟨BitVec.ofNat 256 rate, BitVec.ofNat 256 weighted⟩

private theorem encode_add (a b c d : Nat) :
    encode (a + c) (b + d) = (encode a b).plus (encode c d) := by
  simp [encode, Amounts.plus, BitVec.ofNat_add]

private theorem replace_amount (rest old next : Amounts) :
    (rest.plus old).plus (next.plus old.negate) = rest.plus next := by
  cases rest; cases old; cases next
  have cancel (x y : Word) : x + (y + -x) = y := by
    rw [BitVec.add_comm y, ← BitVec.add_assoc, BitVec.add_right_neg, BitVec.zero_add]
  simp [Amounts.plus, Amounts.negate, BitVec.add_assoc, cancel]

def bucket (g : Nat) (q : FeeSlice) : Key := BitVec.ofNat 48 (q.deadline / g)
def amount (q : FeeSlice) : Amounts := encode q.rate (q.rate * q.deadline)

def foldAmounts (f : FeeSlice → Amounts) (qs : List FeeSlice) : Amounts :=
  qs.foldr (fun q acc => (f q).plus acc) zero

private theorem fold_context (f : FeeSlice → Amounts) (left middle right : List FeeSlice) :
    foldAmounts f (left ++ middle ++ right) =
      (foldAmounts f (left ++ right)).plus (foldAmounts f middle) := by
  induction left with
  | nil =>
    simp only [List.nil_append]
    induction middle with
    | nil => exact (MaturityLeaf.plus_zero _).symm
    | cons q qs ih =>
      change (f q).plus (foldAmounts f (qs ++ right)) =
        (foldAmounts f right).plus ((f q).plus (foldAmounts f qs))
      rw [ih, ← MaturityPrefix.plus_assoc, ← MaturityPrefix.plus_assoc,
        MaturityPrefix.plus_comm (f q) (foldAmounts f right)]
  | cons q qs ih =>
    change (f q).plus (foldAmounts f (qs ++ middle ++ right)) =
      ((f q).plus (foldAmounts f (qs ++ right))).plus (foldAmounts f middle)
    rw [ih, MaturityPrefix.plus_assoc]

private theorem fold_single (f : FeeSlice → Amounts) (q : FeeSlice) :
    foldAmounts f [q] = f q := by
  exact MaturityLeaf.plus_zero _

structure Matches (g : Nat) (r : Root) (qs : List FeeSlice) : Prop where
  total : r.total = foldAmounts amount qs
  readPrefix : ∀ cutoff, r.readPrefix cutoff = foldAmounts (fun q => effect (bucket g q) cutoff (amount q)) qs

/-- Zero signed deltas keep the root. Other edits carry the existing
    persistent index's reached-update witness. -/
inductive Edit (key : Key) (delta : Amounts) (r : Root) : Root → Prop where
  | skip (empty : delta = zero) : Edit key delta r r
  | write (next : Root) (depth : Nat) (nonzero : delta ≠ zero)
      (reached : MaturityCombined.Reached query key delta r.store depth r.id next.store next.id) :
      Edit key delta r next

theorem Edit.point {key delta r next} (h : Edit key delta r next) :
    Point query key delta r.store r.id next.store next.id := by
  cases h with
  | skip empty =>
    subst delta
    constructor
    · exact (MaturityLeaf.plus_zero _).symm
    · intro cutoff
      by_cases le : key ≤ cutoff <;>
        simpa only [effect, le, ite_true, ite_false] using (MaturityLeaf.plus_zero _).symm
  | write next depth nonzero reached =>
    exact (MaturityCombined.inclusive_update _ _ _ _ depth _ _ _ nonzero reached).1

private theorem Matches.edit {g r next left right} {old new : FeeSlice}
    (h : Matches g r (left ++ [old] ++ right))
    (same : bucket g old = bucket g new)
    (edit : Edit (bucket g new) ((amount new).plus (amount old).negate) r next) :
    Matches g next (left ++ [new] ++ right) := by
  obtain ⟨cache, reads⟩ := edit.point
  refine ⟨?_, ?_⟩
  · change next.total = r.total.plus _ at cache
    rw [cache, h.total, fold_context, fold_context, fold_single, fold_single, replace_amount]
  · intro cutoff
    have read := reads cutoff
    change next.readPrefix cutoff = (r.readPrefix cutoff).plus _ at read
    rw [read, h.readPrefix, fold_context, fold_context, fold_single, fold_single, same]
    by_cases included : bucket g new ≤ cutoff
    · simpa only [effect, ite_eq_left included] using
        replace_amount (foldAmounts (fun q => effect (bucket g q) cutoff (amount q))
          (left ++ right)) (amount old) (amount new)
    · simp [effect, included, Amounts.plus, zero]

private theorem Matches.drop {g r next left right} {old : FeeSlice}
    (h : Matches g r (left ++ [old] ++ right))
    (edit : Edit (bucket g old) (amount old).negate r next) :
    Matches g next (left ++ right) := by
  obtain ⟨cache, reads⟩ := edit.point
  refine ⟨?_, ?_⟩
  · change next.total = r.total.plus _ at cache
    rw [cache, h.total, fold_context, fold_single]
    cases foldAmounts amount (left ++ right)
    simp [Amounts.plus, Amounts.negate, BitVec.add_assoc, BitVec.add_right_neg]
  · intro cutoff
    have read := reads cutoff
    change next.readPrefix cutoff = (r.readPrefix cutoff).plus _ at read
    rw [read, h.readPrefix, fold_context, fold_single]
    cases foldAmounts (fun q => effect (bucket g q) cutoff (amount q)) (left ++ right)
    by_cases included : bucket g old ≤ cutoff <;>
      simp [effect, included, Amounts.plus, Amounts.negate, zero, BitVec.add_assoc, BitVec.add_right_neg]

private theorem Matches.insert {g r next left right} {new : FeeSlice}
    (h : Matches g r (left ++ right))
    (edit : Edit (bucket g new) (amount new) r next) :
    Matches g next (left ++ [new] ++ right) := by
  obtain ⟨cache, reads⟩ := edit.point
  refine ⟨?_, ?_⟩
  · change next.total = r.total.plus _ at cache
    rw [cache, h.total, fold_context, fold_single]
  · intro cutoff
    have read := reads cutoff
    change next.readPrefix cutoff = (r.readPrefix cutoff).plus _ at read
    rw [read, h.readPrefix, fold_context, fold_single]

inductive Replace (g : Nat) (old new : FeeSlice) (r : Root) : Root → Prop where
  | same {next} (same : bucket g old = bucket g new)
      (edit : Edit (bucket g new) ((amount new).plus (amount old).negate) r next) :
      Replace g old new r next
  | move {mid next} (different : bucket g old ≠ bucket g new)
      (drop : Edit (bucket g old) (amount old).negate r mid)
      (insert : Edit (bucket g new) (amount new) mid next) :
      Replace g old new r next

theorem Replace.matches {g old new r next left right} (step : Replace g old new r next)
    (h : Matches g r (left ++ [old] ++ right)) :
    Matches g next (left ++ [new] ++ right) := by
  cases step with
  | same same edit => exact h.edit same edit
  | move _ drop insert => exact (h.drop drop).insert insert

def sumBy (f : FeeSlice → Nat) (qs : List FeeSlice) : Nat := (qs.map f).sum

def totalRate := sumBy FeeSlice.rate
def endedRate (t : Nat) := sumBy (fun q => if q.deadline ≤ t then q.rate else 0)
def weightedEnds (t : Nat) := sumBy (fun q => if q.deadline ≤ t then q.rate * q.deadline else 0)

def OnGrid (g : Nat) (q : FeeSlice) : Prop :=
  q.rate = 0 ∨ (0 < q.deadline ∧ q.deadline < 2^33 ∧ g ∣ q.deadline)

private theorem bucket_test {g t : Nat} {q : FeeSlice} (positive : 0 < g)
    (clock : t < 2^48) (deadline : q.deadline < 2^33) (grid : g ∣ q.deadline) :
    bucket g q ≤ BitVec.ofNat 48 (t / g) ↔ q.deadline ≤ t := by
  have qfit : q.deadline / g < 2^48 := by
    have := Nat.div_le_self q.deadline g
    omega
  have tfit := Nat.lt_of_le_of_lt (Nat.div_le_self t g) clock
  rw [bucket, BitVec.le_def, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
    Nat.mod_eq_of_lt qfit, Nat.mod_eq_of_lt tfit, Nat.le_div_iff_mul_le positive,
    Nat.div_mul_cancel grid]

private theorem fold_total (qs : List FeeSlice) :
    foldAmounts amount qs = encode (totalRate qs) (sumBy (fun q => q.rate * q.deadline) qs) := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    change (amount q).plus (foldAmounts amount qs) = encode
      (q.rate + totalRate qs) (q.rate * q.deadline + sumBy (fun q => q.rate * q.deadline) qs)
    rw [ih, encode_add]
    rfl

private theorem fold_ended (g t : Nat) (qs : List FeeSlice) (positive : 0 < g)
    (clock : t < 2^48) (grid : ∀ q ∈ qs, OnGrid g q) :
    foldAmounts (fun q => effect (bucket g q) (BitVec.ofNat 48 (t / g)) (amount q)) qs =
      encode (endedRate t qs) (weightedEnds t qs) := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    have head : effect (bucket g q) (BitVec.ofNat 48 (t / g)) (amount q) =
        encode (if q.deadline ≤ t then q.rate else 0)
          (if q.deadline ≤ t then q.rate * q.deadline else 0) := by
      rcases grid q (by simp) with hz | ⟨_, width, aligned⟩
      · by_cases included : bucket g q ≤ BitVec.ofNat 48 (t / g) <;>
          simp [effect, included, amount, hz, encode, zero]
      · simp only [effect, bucket_test positive clock width aligned]
        split <;> rfl
    change (effect (bucket g q) (BitVec.ofNat 48 (t / g)) (amount q)).plus
      (foldAmounts _ qs) =
      encode ((if q.deadline ≤ t then q.rate else 0) + endedRate t qs)
        ((if q.deadline ≤ t then q.rate * q.deadline else 0) + weightedEnds t qs)
    rw [head, ih (fun p hp => grid p (by simp [hp])), encode_add]

private theorem integral_parts (t : Nat) (qs : List FeeSlice)
    (grid : ∀ q ∈ qs, OnGrid g q) :
    endedRate t qs ≤ totalRate qs ∧
    (totalRate qs - endedRate t qs) * t + weightedEnds t qs = holdingIntegral qs t ∧
    holdingIntegral qs t ≤ totalRate qs * 2^33 ∧ weightedEnds t qs ≤ holdingIntegral qs t := by
  induction qs with
  | nil => simp [endedRate, totalRate, weightedEnds, holdingIntegral, sumBy]
  | cons q qs ih =>
    obtain ⟨ended, parts, limit, weighted⟩ := ih (fun p hp => grid p (by simp [hp]))
    have headBound : q.rate * min t q.deadline ≤ q.rate * 2^33 := by
      rcases grid q (by simp) with hz | ⟨_, width, _⟩
      · simp [hz]
      · exact Nat.mul_le_mul_left _ (by omega)
    change (if q.deadline ≤ t then q.rate else 0) + endedRate t qs ≤ q.rate + totalRate qs ∧
      (q.rate + totalRate qs - ((if q.deadline ≤ t then q.rate else 0) + endedRate t qs)) * t +
        ((if q.deadline ≤ t then q.rate * q.deadline else 0) + weightedEnds t qs) =
        q.rate * min t q.deadline + holdingIntegral qs t ∧
      q.rate * min t q.deadline + holdingIntegral qs t ≤ (q.rate + totalRate qs) * 2^33 ∧
      (if q.deadline ≤ t then q.rate * q.deadline else 0) + weightedEnds t qs ≤
        q.rate * min t q.deadline + holdingIntegral qs t
    rw [Nat.add_mul]
    by_cases h : q.deadline ≤ t
    · simp only [ite_eq_left h, Nat.min_eq_right h]
      rw [show q.rate + totalRate qs - (q.rate + endedRate t qs) =
          totalRate qs - endedRate t qs by omega]
      rw [Nat.min_eq_right h] at headBound
      omega
    · have h' : t ≤ q.deadline := by omega
      simp only [ite_eq_right h, Nat.zero_add, Nat.min_eq_left h']
      rw [show q.rate + totalRate qs - endedRate t qs =
          q.rate + (totalRate qs - endedRate t qs) by omega, Nat.add_mul]
      rw [Nat.min_eq_left h'] at headBound
      omega

def indexedIntegral (g : Nat) (r : Root) (t : Nat) : Nat :=
  let ended := r.readPrefix (BitVec.ofNat 48 (t / g))
  (r.total.units.toNat - ended.units.toNat) * t + ended.correction.toNat

theorem indexed_integral {g r qs t} (matched : Matches g r qs) (positive : 0 < g)
    (clock : t < 2^48) (grid : ∀ q ∈ qs, OnGrid g q) (cap : totalRate qs < 2^208) :
    indexedIntegral g r t = holdingIntegral qs t ∧
      (r.readPrefix (BitVec.ofNat 48 (t / g))).units.toNat ≤ r.total.units.toNat ∧
      indexedIntegral g r t < 2^241 := by
  obtain ⟨ended, parts, bound, weighted⟩ := integral_parts t qs grid
  have fit : holdingIntegral qs t < 2^241 :=
    Nat.lt_of_le_of_lt bound (Nat.mul_lt_mul_of_pos_right cap (by decide))
  have rateFit : totalRate qs < 2^256 := by omega
  have endedFit : endedRate t qs < 2^256 := by omega
  have weightedFit : weightedEnds t qs < 2^256 := by omega
  have total := matched.total.trans (fold_total qs)
  have read := (matched.readPrefix _).trans (fold_ended g t qs positive clock grid)
  unfold indexedIntegral
  rw [total, read]
  simp only [encode, BitVec.toNat_ofNat, Nat.mod_eq_of_lt rateFit, Nat.mod_eq_of_lt endedFit,
    Nat.mod_eq_of_lt weightedFit, parts]
  exact ⟨trivial, ended, fit⟩

structure State where
  book : Book
  root : Root
  clock : Nat
  slices : List FeeSlice

def indexedDebit (g : Nat) (s : State) (after : Nat) (funded : Bool) : Nat :=
  if funded && decide (s.clock < after) then
    indexedIntegral g s.root after - indexedIntegral g s.root s.clock
  else 0

def advanceSlices (s : State) (after : Nat) (funded : Bool) : List FeeSlice :=
  s.slices.map (fun q => q.advance s.clock after funded)

def checkpoint (g : Nat) (s : State) (after : Nat) (funded : Bool) : State :=
  { s with
    book := if funded && decide (s.clock < after) then charge s.book (indexedDebit g s after funded)
      else s.book
    clock := after
    slices := advanceSlices s after funded }

structure Invariant (g : Nat) (s : State) : Prop where
  book : Inv04Current.Reachable s.book
  index : Matches g s.root s.slices
  clock : s.clock < 2^48
  grid : ∀ q ∈ s.slices, OnGrid g q
  rateCap : totalRate s.slices < 2^208
  valid : ∀ q ∈ s.slices, q.Valid s.clock
  included : sliceUnits s.slices ≤ s.book.units

theorem indexed_debit {g s after funded} (h : Invariant g s) (positive : 0 < g)
    (forward : s.clock ≤ after) (width : after < 2^48) :
    indexedDebit g s after funded = holdingDebit s.slices s.clock after funded := by
  by_cases time : s.clock < after
  · cases funded
    · simp [indexedDebit, holdingDebit, FeeSlice.debit]
    · have old := (indexed_integral h.index positive h.clock h.grid h.rateCap).1
      have new := (indexed_integral h.index positive width h.grid h.rateCap).1
      simpa only [indexedDebit, time, decide_true, Bool.and_true, ite_true, old, new] using
        holding_integral_delta s.slices s.clock after forward
  · have eq : after = s.clock := by omega
    subst after
    cases funded <;> simp [indexedDebit, holdingDebit, FeeSlice.debit]

private theorem materialized_loss (qs : List FeeSlice) (before after : Nat) (funded : Bool)
    (forward : before ≤ after) (valid : ∀ q ∈ qs, q.Valid before) :
    sliceUnits (qs.map (fun q => q.advance before after funded)) +
      holdingDebit qs before after funded = sliceUnits qs := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    have loss := (holding_bound [q] before after funded forward
      (fun p hp => valid p (by simp at hp; simp [hp]))).1
    change q.debit before after funded + 0 ≤ q.units + 0 at loss
    have tail := ih (fun p hp => valid p (by simp [hp]))
    change (q.units - q.debit before after funded +
      sliceUnits (qs.map (fun q => q.advance before after funded))) +
      (q.debit before after funded + holdingDebit qs before after funded) = q.units + sliceUnits qs
    omega

private theorem preserve_amounts (qs : List FeeSlice) (before after : Nat) (funded : Bool)
    (f : FeeSlice → Amounts) (stable : ∀ q, f (q.advance before after funded) = f q) :
    foldAmounts f (qs.map (fun q => q.advance before after funded)) = foldAmounts f qs := by
  induction qs with
  | nil => rfl
  | cons q qs ih =>
    change (f (q.advance before after funded)).plus (foldAmounts f _) =
      (f q).plus (foldAmounts f qs)
    rw [stable, ih]

theorem checkpoint_invariant {g s after funded} (h : Invariant g s) (positive : 0 < g)
    (forward : s.clock ≤ after) (width : after < 2^48)
    (paid : (funded && decide (s.clock < after)) = true → s.book.rem ≤ s.book.cash * S) :
    Invariant g (checkpoint g s after funded) := by
  have debit := indexed_debit h positive forward width (funded := funded)
  have loss := materialized_loss s.slices s.clock after funded forward h.valid
  refine ⟨?_, ?_, width, ?_, ?_, ?_, ?_⟩
  · change Inv04Current.Reachable (if funded && decide (s.clock < after) then _ else _)
    split
    · rename_i active
      rw [debit]
      exact h.book.next (holding_writer _ _ _ _ _ (reachable_safe h.book) forward h.valid h.included
        (paid active))
    · exact h.book
  · constructor
    · exact h.index.total.trans (preserve_amounts s.slices s.clock after funded amount (fun _ => rfl)).symm
    · intro cutoff
      exact (h.index.readPrefix cutoff).trans
        (preserve_amounts s.slices s.clock after funded _ (fun _ => rfl)).symm
  · intro q hq
    obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
    exact h.grid p hp
  · simpa only [checkpoint, advanceSlices, totalRate, sumBy, List.map_map] using h.rateCap
  · intro q hq
    obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
    exact p.advance_valid s.clock after funded forward (h.valid p hp)
  · change sliceUnits (advanceSlices s after funded) ≤
      (if funded && decide (s.clock < after) then _ else _ : Book).units
    split
    · rw [debit]
      change _ ≤ s.book.units - holdingDebit s.slices s.clock after funded
      have := h.included
      dsimp only [advanceSlices]
      omega
    · exact Nat.le_trans (Nat.le.intro loss) h.included

def freshState : State := ⟨fresh, initial, 0, []⟩

/-- External accounting steps supply their local Current writer and slice
    obligations. Holding checkpoints derive their writer from the index. -/
inductive Step (g : Nat) : State → State → Prop where
  | checkpoint (s after funded) (forward : s.clock ≤ after) (width : after < 2^48)
      (paid : (funded && decide (s.clock < after)) = true → s.book.rem ≤ s.book.cash * S) :
      Step g s (checkpoint g s after funded)
  | insert (s nextBook nextRoot left right q)
      (split : s.slices = left ++ right)
      (write : Edit (bucket g q) (amount q) s.root nextRoot)
      (writer : Writer s.book nextBook) (grid : OnGrid g q) (valid : q.Valid s.clock)
      (cap : totalRate (left ++ [q] ++ right) < 2^208)
      (included : sliceUnits (left ++ [q] ++ right) ≤ nextBook.units) :
      Step g s { s with book := nextBook, root := nextRoot, slices := left ++ [q] ++ right }
  | replace (s nextBook nextRoot left right old new)
      (split : s.slices = left ++ [old] ++ right)
      (write : Replace g old new s.root nextRoot)
      (writer : Writer s.book nextBook) (grid : OnGrid g new) (valid : new.Valid s.clock)
      (cap : totalRate (left ++ [new] ++ right) < 2^208)
      (included : sliceUnits (left ++ [new] ++ right) ≤ nextBook.units) :
      Step g s { s with book := nextBook, root := nextRoot, slices := left ++ [new] ++ right }
  | drop (s nextBook nextRoot left right old)
      (split : s.slices = left ++ [old] ++ right)
      (write : Edit (bucket g old) (amount old).negate s.root nextRoot)
      (writer : Writer s.book nextBook)
      (cap : totalRate (left ++ right) < 2^208)
      (included : sliceUnits (left ++ right) ≤ nextBook.units) :
      Step g s { s with book := nextBook, root := nextRoot, slices := left ++ right }
  | frame (s nextBook) (writer : Writer s.book nextBook)
      (included : sliceUnits s.slices ≤ nextBook.units) :
      Step g s { s with book := nextBook }

inductive Reachable (g : Nat) : State → Prop where
  | create : Reachable g freshState
  | next : Reachable g s → Step g s next → Reachable g next

private theorem context_property {qs left middle right : List FeeSlice} {new : FeeSlice}
    {property : FeeSlice → Prop} (split : qs = left ++ middle ++ right)
    (old : ∀ p ∈ qs, property p) (added : property new) :
    ∀ p ∈ left ++ [new] ++ right, property p := by
  intro p hp
  rcases List.mem_append.mp hp with inLeft | inRight
  · rcases List.mem_append.mp inLeft with hl | hnew
    · exact old p (by simp [split, hl])
    · exact List.mem_singleton.mp hnew ▸ added
  · exact old p (by simp [split, inRight])

theorem reachable_invariant {g s} (trace : Reachable g s) (positive : 0 < g) :
    Invariant g s := by
  induction trace with
  | create =>
    exact ⟨.create, ⟨rfl, MaturityInitial.initial_facts.2.2.2.2.2.2⟩, by decide,
      by simp [freshState], by decide, by simp [freshState], by decide⟩
  | @next s next _ step ih =>
    cases step with
    | checkpoint _ _ forward width paid =>
      exact checkpoint_invariant ih positive forward width paid
    | insert _ _ left right q split write writer grid valid cap included =>
      have idx := ih.index
      rw [split] at idx
      have splitList : s.slices = left ++ [] ++ right := by simpa using split
      refine ⟨ih.book.next writer, idx.insert write, ih.clock, ?_, cap, ?_, included⟩
      · exact context_property (property := fun p => OnGrid g p) splitList (fun p hp => ih.grid p hp) grid
      · exact context_property (property := fun p => p.Valid s.clock) splitList (fun p hp => ih.valid p hp) valid
    | replace _ _ left right old new split write writer grid valid cap included =>
      have idx := ih.index
      rw [split] at idx
      refine ⟨ih.book.next writer, write.matches idx, ih.clock, ?_, cap, ?_, included⟩
      · exact context_property (property := fun p => OnGrid g p) split (fun p hp => ih.grid p hp) grid
      · exact context_property (property := fun p => p.Valid s.clock) split (fun p hp => ih.valid p hp) valid
    | drop _ _ left right old split write writer cap included =>
      have idx := ih.index
      rw [split] at idx
      have survives (p : FeeSlice) (hp : p ∈ left ++ right) : p ∈ s.slices := by
        rcases List.mem_append.mp hp with hl | hr
        · simp [split, hl]
        · simp [split, hr]
      exact ⟨ih.book.next writer, idx.drop write, ih.clock,
        fun p hp => ih.grid p (survives p hp), cap,
        fun p hp => ih.valid p (survives p hp), included⟩
    | frame _ writer included =>
      exact ⟨ih.book.next writer, ih.index, ih.clock, ih.grid, ih.rateCap, ih.valid, included⟩

theorem reachable_debit {g s after funded} (trace : Reachable g s) (positive : 0 < g)
    (forward : s.clock ≤ after) (width : after < 2^48) :
    indexedDebit g s after funded = holdingDebit s.slices s.clock after funded ∧
    sliceUnits (advanceSlices s after funded) + indexedDebit g s after funded = sliceUnits s.slices := by
  have h := reachable_invariant trace positive
  have debit := indexed_debit h positive forward width (funded := funded)
  exact ⟨debit, debit.symm ▸ materialized_loss s.slices s.clock after funded forward h.valid⟩

theorem replace_schedule {g s nextRoot left right old} (trace : Reachable g s)
    (positive : 0 < g) (split : s.slices = left ++ [old] ++ right)
    (rate deadline minRate : Nat) (minimum : 0 < minRate)
    (budget : rate * (deadline - s.clock) ≤ feeBudget old.units
      (Inv66.ceilDiv (old.supply * minRate) (10^18)) (net s.book) s.book.units)
    (grid : OnGrid g { old with rate := rate, deadline := deadline })
    (cap : totalRate (left ++ [{ old with rate := rate, deadline := deadline }] ++ right) < 2^208)
    (write : Replace g old { old with rate := rate, deadline := deadline } s.root nextRoot) :
    Reachable g { s with root := nextRoot, slices :=
      left ++ [{ old with rate := rate, deadline := deadline }] ++ right } := by
  have invariant := reachable_invariant trace positive
  have valid := invariant.valid old (by simp [split])
  have included := invariant.included
  rw [split] at included
  have validNew := old.install_budget s.clock rate deadline (net s.book) s.book.units
    minRate valid minimum budget
  exact trace.next (.replace _ _ _ _ _ _ _ split write (.frame _) grid validNew cap
    (by simpa [sliceUnits] using included))

/-- The cumulative debit of a stored stream, clipping to its end and
    skipping the subtraction when the clipped time precedes its start. -/
def storedDebit (q : FeeSlice) (seconds : Nat → Nat) (start t : Nat) : Nat :=
  if start < min t q.deadline then
    q.rate * (seconds (min t q.deadline) - seconds start)
  else 0

theorem stored_debit_delta (q : FeeSlice) (seconds : Nat → Nat) (start before after : Nat)
    (started : start ≤ before) (forward : before ≤ after) (funded : Bool)
    (monotone : ∀ a b, a ≤ b → seconds a ≤ seconds b)
    (interval : ∀ t, before ≤ t → t ≤ after →
      seconds t = seconds before + (if funded then t - before else 0)) :
    storedDebit q seconds start after - storedDebit q seconds start before =
      q.debit before after funded := by
  by_cases expired : q.deadline ≤ before
  · have old := Nat.min_eq_right expired
    have new := Nat.min_eq_right (Nat.le_trans expired forward)
    simp [storedDebit, FeeSlice.debit, old, new]
  · have old : min before q.deadline = before := Nat.min_eq_left (by omega)
    have within := interval (min after q.deadline) (by omega) (by omega)
    have base := monotone start before started
    have exactDelta : storedDebit q seconds start before + q.debit before after funded =
        storedDebit q seconds start after := by
      unfold storedDebit FeeSlice.debit
      rw [old, within]
      by_cases was : start < before
      · have now : start < min after q.deadline := by omega
        simp only [ite_eq_left was, ite_eq_left now]
        cases funded
        · simp
        · simp only [ite_true]
          rw [← Nat.mul_add]
          congr 1
          omega
      · have eq : start = before := by omega
        subst start
        simp only [Nat.lt_irrefl, ite_false, Nat.zero_add]
        by_cases now : before < min after q.deadline
        · simp only [ite_eq_left now, Nat.add_sub_cancel_left]
          cases funded <;> simp
        · have eq : min after q.deadline = before := by omega
          simp [eq]
    omega

theorem indexed_debit_from_stored {g s after funded} (trace : Reachable g s)
    (positive : 0 < g) (forward : s.clock ≤ after) (width : after < 2^48)
    (seconds : Nat → Nat) (startOf : FeeSlice → Nat)
    (started : ∀ q ∈ s.slices, startOf q ≤ s.clock)
    (monotone : ∀ a b, a ≤ b → seconds a ≤ seconds b)
    (interval : ∀ t, s.clock ≤ t → t ≤ after →
      seconds t = seconds s.clock + (if funded then t - s.clock else 0)) :
    indexedDebit g s after funded =
      sumBy (fun q => storedDebit q seconds (startOf q) after -
        storedDebit q seconds (startOf q) s.clock) s.slices := by
  rw [(reachable_debit trace positive forward width).1]
  have maps (qs : List FeeSlice) (hs : ∀ q ∈ qs, startOf q ≤ s.clock) :
      qs.map (fun q => storedDebit q seconds (startOf q) after -
        storedDebit q seconds (startOf q) s.clock) =
      qs.map (fun q => q.debit s.clock after funded) := by
    induction qs with
    | nil => rfl
    | cons q qs ih =>
      simp only [List.map_cons, stored_debit_delta q seconds (startOf q) s.clock after
        (hs q (by simp)) forward funded monotone interval, ih (fun p hp => hs p (by simp [hp]))]
  exact congrArg List.sum (maps s.slices started).symm

theorem checkpoint_queries_agree {g s after funded} (trace : Reachable g s)
    (positive : 0 < g) (forward : s.clock ≤ after) (width : after < 2^48) :
    let sliceBook := if funded && decide (s.clock < after) then
      charge s.book (holdingDebit s.slices s.clock after funded)
      else s.book
    let indexedBook := (checkpoint g s after funded).book
    required indexedBook = required sliceBook ∧
      required (forkInput indexedBook) = required (forkInput sliceBook) := by
  simp only [checkpoint, (reachable_debit trace positive forward width).1, and_self]

theorem required_cash_queries {g s} (trace : Reachable g s) (positive : 0 < g) :
    ReadConclusion s.book ∧ (forkInput s.book).rem = 0 ∧ ReadConclusion (forkInput s.book) ∧
    required s.book ≤ limit - 1 ∧ required (forkInput s.book) ≤ limit - 1 ∧
    (s.book.units * s.book.num + (s.book.den - 1)) / s.book.den + s.book.rem < 2^256 ∧
    ((forkInput s.book).units * (forkInput s.book).num + ((forkInput s.book).den - 1)) /
      (forkInput s.book).den < 2^256 := by
  have projected := (reachable_invariant trace positive).book
  have safe := reachable_safe projected
  obtain ⟨ordinary, carry, fork⟩ := ordinary_and_fork projected
  have hf := historical_fit _ fork
  rw [carry, Nat.add_zero] at hf
  exact ⟨ordinary, carry, fork, required_cap _ safe, required_cap _ (fork_input_safe _ safe),
    historical_fit _ ordinary, hf⟩

/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  -- INV-42's split geometry includes a native compiler check.
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv04HoldingIndex.reachable_debit, ``Inv04HoldingIndex.indexed_debit_from_stored,
      ``Inv04HoldingIndex.required_cash_queries, ``Inv04HoldingIndex.checkpoint_queries_agree,
      ``Inv04HoldingIndex.replace_schedule] do
    for dependency in ← collectAxioms name do
      unless allowed.contains dependency || nativeDecideAxiom (← getEnv) dependency do
        throwError "Unexpected axiom {dependency} in {name}"

end Inv04HoldingIndex
