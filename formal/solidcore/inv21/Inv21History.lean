import Inv21Removal

namespace Inv21
open Inv51

/-- Node IDs on `claimBid`'s path: from the root to the claimed bid, descending by
    `_before(bidId, id)`, adding the filled lots at every visited node. -/
def removalPath (target : Entry) : Tree → List Nat
  | .empty => []
  | .node i p n l r =>
    if target.1 = i then [i]
    else if precedes target (i,p,n) then removalPath target l ++ [i]
    else removalPath target r ++ [i]

private theorem path_subset (target : Entry) (t : Tree) :
    ∀ id ∈ removalPath target t, id ∈ t.entries.map Prod.fst := by
  induction t with
  | empty => simp [removalPath]
  | node i p n l r hl hr =>
    intro id
    rw [show (Tree.node i p n l r).entries.map Prod.fst =
      l.entries.map Prod.fst ++ i :: r.entries.map Prod.fst by simp [Tree.entries]]
    simp only [removalPath]
    split
    · simp only [List.mem_singleton]
      rintro rfl
      exact List.mem_append_right _ List.mem_cons_self
    · split
      · intro h
        rcases List.mem_append.mp h with h | h
        · exact List.mem_append_left _ (hl id h)
        · exact List.mem_append_right _ (List.mem_cons.mpr (Or.inl (List.mem_singleton.mp h)))
      · intro h
        rcases List.mem_append.mp h with h | h
        · exact List.mem_append_right _ (List.mem_cons_of_mem _ (hr id h))
        · exact List.mem_append_right _ (List.mem_cons.mpr (Or.inl (List.mem_singleton.mp h)))

theorem removal_path_nodup (target : Entry) (t : Tree)
    (unique : (t.entries.map Prod.fst).Nodup) : (removalPath target t).Nodup := by
  induction t with
  | empty => simp [removalPath]
  | node i p n l r hl hr =>
    have ids : (Tree.node i p n l r).entries.map Prod.fst =
        l.entries.map Prod.fst ++ i :: r.entries.map Prod.fst := by simp [Tree.entries]
    rw [ids] at unique
    obtain ⟨lu, ru, apart⟩ := List.nodup_append.mp unique
    obtain ⟨notRight, ru⟩ := List.nodup_cons.mp ru
    simp only [removalPath]
    split
    · simp
    · split
      · exact List.nodup_append.mpr ⟨hl lu, by simp, fun a ha b hb eq => by
          have same : b = i := List.mem_singleton.mp hb
          exact apart a (path_subset target l a ha) b (by simp [same]) eq⟩
      · exact List.nodup_append.mpr ⟨hr ru, by simp, fun a ha b hb eq => by
          have same : a = i := eq.trans (List.mem_singleton.mp hb)
          exact notRight (same ▸ path_subset target r a ha)⟩

private theorem writes_frame (t : Tree) (start : Nat) (s : Slot) (amount : Nat)
    (cache updated : Nat → Nat) (absent : s ∉ slots t start)
    (frame : ∀ id ∈ t.entries.map Prod.fst, updated id = cache id) :
    Writes s amount cache updated t start := by
  induction t generalizing start with
  | empty => trivial
  | node i p n l r hl hr =>
    simp only [Tree.entries, List.map_append, List.map_cons] at frame
    refine ⟨?_, hl _ ?_ (fun id h => frame id (by simp [h])),
      hr _ ?_ (fun id h => frame id (by simp [h]))⟩
    · simp [absent, frame i (by simp)]
    · exact fun h => absent (by simp [slots, h])
    · exact fun h => absent (List.mem_append_right _ h)

theorem path_writes {t : Tree} {start : Nat} {s : Slot} {amount : Nat}
    {cache updated : Nat → Nat} (ordered : t.ordered)
    (unique : (t.entries.map Prod.fst).Nodup) (target : s ∈ slots t start)
    (effect : ∀ id ∈ t.entries.map Prod.fst,
      updated id = cache id + if id ∈ removalPath s.entry t then amount else 0) :
    Writes s amount cache updated t start := by
  induction t generalizing start with
  | empty => simp [slots] at target
  | node i p n l r hl hr =>
    let own : Slot := ⟨(i,p,n), start + l.weight⟩
    obtain ⟨lo, ro, lb, rb⟩ := (sorted_node own.entry l r).mp ordered
    have ids : (Tree.node i p n l r).entries.map Prod.fst =
        l.entries.map Prod.fst ++ i :: r.entries.map Prod.fst := by simp [Tree.entries]
    rw [ids] at unique effect
    obtain ⟨lu, ru, disjoint⟩ := List.nodup_append.mp unique
    obtain ⟨notRight, ru⟩ := List.nodup_cons.mp ru
    have notLeft : i ∉ l.entries.map Prod.fst := fun h => disjoint i h i List.mem_cons_self rfl
    have apart (id : Nat) (left : id ∈ l.entries.map Prod.fst)
        (right : id ∈ r.entries.map Prod.fst) : False :=
      disjoint id left id (List.mem_cons_of_mem _ right) rfl
    have rootWrite : updated i = cache i + (if s ∈ slots (.node i p n l r) start then amount else 0) := by
      rw [effect i (by simp)]
      simp only [target, ite_true, removalPath]
      split
      · simp
      · split <;> simp
    refine ⟨rootWrite, ?_⟩
    change s ∈ slots l start ++ [own] ++ slots r own.stop at target
    simp only [List.mem_append, List.mem_singleton] at target
    rcases target with (left | rfl) | right
    · have e : s.entry ∈ l.entries := slots_entries l start ▸ List.mem_map_of_mem left
      have sid := List.mem_map_of_mem (f := Prod.fst) e
      have ne : s.entry.1 ≠ i := fun h => notLeft (h ▸ sid)
      have route : removalPath s.entry (.node i p n l r) = removalPath s.entry l ++ [i] := by
        simp [removalPath, ne, show precedes s.entry (i,p,n) from lb _ e]
      constructor
      · apply hl lo lu left
        intro id h
        rw [effect id (by simp [h]), route]
        have ne : id ≠ i := fun eq => notLeft (eq ▸ h)
        simp [ne]
      · apply writes_frame
        · intro h
          have re : s.entry ∈ r.entries := slots_entries r own.stop ▸ List.mem_map_of_mem h
          exact apart _ sid (List.mem_map_of_mem re)
        · intro id h
          rw [effect id (by simp [h]), route]
          have ne : id ≠ i := fun eq => notRight (eq ▸ h)
          have absent : id ∉ removalPath s.entry l := fun mem =>
            apart id (path_subset s.entry l id mem) h
          simp [ne, absent]
    · have route : removalPath own.entry (.node i p n l r) = [i] := by simp [removalPath, own]
      constructor
      · apply writes_frame
        · intro h
          have e : own.entry ∈ l.entries := slots_entries l start ▸ List.mem_map_of_mem h
          exact notLeft (List.mem_map_of_mem e)
        · intro id h
          rw [effect id (by simp [h]), route]
          have ne : id ≠ i := fun eq => notLeft (eq ▸ h)
          simp [ne]
      · apply writes_frame
        · intro h
          have e : own.entry ∈ r.entries := slots_entries r own.stop ▸ List.mem_map_of_mem h
          exact notRight (List.mem_map_of_mem e)
        · intro id h
          rw [effect id (by simp [h]), route]
          have ne : id ≠ i := fun eq => notRight (eq ▸ h)
          simp [ne]
    · have e : s.entry ∈ r.entries := slots_entries r own.stop ▸ List.mem_map_of_mem right
      have sid := List.mem_map_of_mem (f := Prod.fst) e
      have ne : s.entry.1 ≠ i := fun h => notRight (h ▸ sid)
      have notBefore : ¬ precedes s.entry (i,p,n) := fun h =>
        before_irrefl p i (precedes_trans (rb _ e) h)
      have route : removalPath s.entry (.node i p n l r) = removalPath s.entry r ++ [i] := by
        simp [removalPath, ne, notBefore]
      constructor
      · apply writes_frame
        · intro h
          have le : s.entry ∈ l.entries := slots_entries l start ▸ List.mem_map_of_mem h
          exact apart _ (List.mem_map_of_mem le) sid
        · intro id h
          rw [effect id (by simp [h]), route]
          have ne : id ≠ i := fun eq => notLeft (eq ▸ h)
          have absent : id ∉ removalPath s.entry r := fun mem =>
            apart id h (path_subset s.entry r id mem)
          simp [ne, absent]
      · apply hr ro ru right
        intro id h
        rw [effect id (by simp [h]), route]
        have ne : id ≠ i := fun eq => notRight (eq ▸ h)
        simp [ne]

structure Snapshot where
  flags : Flags
  cache : Nat → Nat
  removals : List Nat

def Snapshot.initial (settled : Nat → Bool) : Snapshot :=
  ⟨⟨settled, fun _ => false⟩, fun _ => 0, []⟩

def Snapshot.refund (state : Snapshot) (id : Nat) : Snapshot :=
  { state with flags := state.flags.refund id }

def Snapshot.claim (state : Snapshot) (t : Tree) (cap : Nat) (s : Slot) : Snapshot :=
  ⟨{ state.flags with feesRemoved := detach state.flags.feesRemoved s.entry.1 },
   fun id => state.cache id + if id ∈ removalPath s.entry t then s.fill cap else 0,
   s.entry.1 :: state.removals⟩

/-- A first `claimBid` of a bid without filled lots sets its `claimed` flag and returns
    before the path loop. -/
def Snapshot.claimEmpty (state : Snapshot) (s : Slot) : Snapshot :=
  ⟨{ state.flags with feesRemoved := detach state.flags.feesRemoved s.entry.1 },
   state.cache, s.entry.1 :: state.removals⟩

/-- Each constructor describes the projection of a committed operation. -/
inductive Update (t : Tree) (cap : Nat) : Snapshot → Snapshot → Prop
  | unchanged (state) : Update t cap state state
  | refund (state : Snapshot) (id : Nat) (registered : ∃ s ∈ slots t 0, s.entry.1 = id)
      (fresh : state.flags.settled id = false) :
      Update t cap state (state.refund id)
  | claim (state : Snapshot) (s : Slot) (registered : s ∈ slots t 0)
      (winning : 0 < s.fill cap) (fresh : state.flags.feesRemoved s.entry.1 = false) :
      Update t cap state (state.claim t cap s)
  | claimEmpty (state : Snapshot) (s : Slot) (registered : s ∈ slots t 0)
      (empty : s.fill cap = 0) (fresh : state.flags.feesRemoved s.entry.1 = false) :
      Update t cap state (state.claimEmpty s)

inductive Updates (t : Tree) (cap : Nat) : Snapshot → Snapshot → Prop
  | nil (state) : Updates t cap state state
  | snoc (earlier : Updates t cap a b) (last : Update t cap b c) : Updates t cap a c

private theorem writes_zero (s : Slot) (cache : Nat → Nat) (t : Tree) (start : Nat) :
    Writes s 0 cache cache t start := by
  induction t generalizing start with
  | empty => trivial
  | node i p n l r hl hr => exact ⟨by simp, hl _, hr _⟩

def Consistent (t : Tree) (cap : Nat) (state : Snapshot) : Prop :=
  Exact cap state.flags.feesRemoved state.cache t 0 ∧
  (∀ id, state.flags.feesRemoved id = true ↔ id ∈ state.removals) ∧ state.removals.Nodup

theorem updates_preserve {t : Tree} {cap : Nat} {a b : Snapshot}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (updates : Updates t cap a b) (initial : Consistent t cap a) :
    Consistent t cap b ∧ Extends a.flags.feesRemoved b.flags.feesRemoved := by
  induction updates with
  | nil => exact ⟨initial, fun _ h => h⟩
  | @snoc middle _ _ last ih =>
    obtain ⟨prior, mono⟩ := ih
    cases last with
    | unchanged => exact ⟨prior, mono⟩
    | refund => exact ⟨prior, mono⟩
    | claim s registered _ fresh =>
      have uniqueSlots : ((slots t 0).map fun a => a.entry.1).Nodup := by
        simpa [List.map_map, Function.comp_def] using
          (show (((slots t 0).map Slot.entry).map Prod.fst).Nodup by simpa [slots_entries] using unique)
      have writes := path_writes ordered unique registered
        (updated := (middle.claim t cap s).cache) (cache := middle.cache) (amount := s.fill cap)
        (fun _ _ => rfl)
      refine ⟨⟨writes_preserve _ _ _ _ _ _ _ fresh uniqueSlots
        (fun _ h eq => unique_slot uniqueSlots h registered eq) prior.1 writes, ?_, ?_⟩,
        fun id h => detach_extends _ _ id (mono id h)⟩
      · intro id
        by_cases eq : id = s.entry.1 <;> simp [Snapshot.claim, detach, eq, prior.2.1]
      · apply List.nodup_cons.mpr
        refine ⟨?_, prior.2.2⟩
        intro member
        have marked := (prior.2.1 _).mpr member
        simp [fresh] at marked
    | claimEmpty s registered empty fresh =>
      have uniqueSlots : ((slots t 0).map fun a => a.entry.1).Nodup := by
        simpa [List.map_map, Function.comp_def] using
          (show (((slots t 0).map Slot.entry).map Prod.fst).Nodup by simpa [slots_entries] using unique)
      have writes : Writes s (s.fill cap) middle.cache middle.cache t 0 := by
        rw [empty]; exact writes_zero s middle.cache t 0
      refine ⟨⟨writes_preserve _ _ _ _ _ _ _ fresh uniqueSlots
        (fun _ h eq => unique_slot uniqueSlots h registered eq) prior.1 writes, ?_, ?_⟩,
        fun id h => detach_extends _ _ id (mono id h)⟩
      · intro id
        by_cases eq : id = s.entry.1 <;> simp [Snapshot.claimEmpty, detach, eq, prior.2.1]
      · apply List.nodup_cons.mpr
        refine ⟨?_, prior.2.2⟩
        intro member
        have marked := (prior.2.1 _).mpr member
        simp [fresh] at marked

structure History (t : Tree) (cap : Nat) where
  snapshot : Nat → Snapshot
  settledAtClose : Nat → Bool
  beforeFirst : Updates t cap (Snapshot.initial settledAtClose) (snapshot 0)
  between : ∀ i, Updates t cap (snapshot i) (snapshot (i + 1))

theorem history_consistent {t : Tree} {cap : Nat} (h : History t cap)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) (i : Nat) :
    Consistent t cap (h.snapshot i) := by
  induction i with
  | zero =>
    exact (updates_preserve ordered unique h.beforeFirst
      ⟨initial_exact _ _ _, by simp [Snapshot.initial], by simp [Snapshot.initial]⟩).1
  | succ i ih => exact (updates_preserve ordered unique (h.between i) ih).1

def History.schedule {t : Tree} {cap : Nat} (h : History t cap)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) : CallSchedule t cap where
  detached i := (h.snapshot i).flags.feesRemoved
  cache i := (h.snapshot i).cache
  exactCache i := (history_consistent h ordered unique i).1
  monotone i := (updates_preserve ordered unique (h.between i)
    (history_consistent h ordered unique i)).2

theorem public_iteration {t : Tree} {cap : Nat} (h : History t cap)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (i : Nat) {after : Option Entry} {xs : List Slot} (suffix : Suffix (slots t 0) after xs) :
    next cap (h.snapshot i).flags.feesRemoved (h.snapshot i).cache t after =
      xs.find? (live cap (h.snapshot i).flags.feesRemoved) :=
  next_suffix suffix positive ordered unique (history_consistent h ordered unique i).1

/-- Read observations use the update history's boundary snapshots.
    An observed positive ID is decoded to its registered slot; none represents zero. -/
inductive PublicCalls (t : Tree) (cap : Nat) (h : History t cap) :
    Nat → Option Entry → List Slot → Prop
  | stop (call : next cap (h.snapshot i).flags.feesRemoved (h.snapshot i).cache t after = none) :
      PublicCalls t cap h i after []
  | visit (call : next cap (h.snapshot i).flags.feesRemoved (h.snapshot i).cache t after = some s)
      (tail : PublicCalls t cap h (i + 1) (some s.entry) rest) :
      PublicCalls t cap h i after (s :: rest)

private theorem sweep_observed {t : Tree} {cap : Nat} {h : History t cap}
    {i : Nat} {after : Option Entry} {xs visits : List Slot}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (suffix : Suffix (slots t 0) after xs) (calls : PublicCalls t cap h i after visits) :
    Sweep t cap (h.schedule ordered unique) i after xs visits := by
  induction calls generalizing xs with
  | stop call => exact .stop call
  | @visit i after s rest call _ ih =>
    have result := (public_iteration h ordered unique positive i suffix).symm.trans call
    obtain ⟨_, pre, post, split, _⟩ := List.find?_eq_some_iff_append.mp result
    exact split ▸ (Sweep.visit call (ih (suffix_advance suffix split)))

private theorem calls_of_sweep {t : Tree} {cap : Nat} {h : History t cap}
    {i : Nat} {after : Option Entry} {xs visits : List Slot}
    {ordered : t.ordered} {unique : (t.entries.map Prod.fst).Nodup}
    (run : Sweep t cap (h.schedule ordered unique) i after xs visits) :
    PublicCalls t cap h i after visits := by
  induction run with
  | stop call => exact .stop call
  | visit call _ ih => exact .visit call ih

theorem frozen_cutoff {t : Tree} {s : Slot}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (registered : s ∈ slots t 0) :
    (locate s.entry t 0).map Slot.stop = some s.stop := by
  rw [locate_correct ordered registered unique]
  rfl

theorem public_history {auction : Auction} {t : Tree} {cap : Nat}
    (reachable : Reachable auction) (decoded : auction.root = encode t)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (h : History t cap) :
    (∀ i, Consistent t cap (h.snapshot i)) ∧
    (∀ s ∈ slots t 0, (locate s.entry t 0).map Slot.stop = some s.stop) ∧
    (∃ visits, PublicCalls t cap h 0 none visits) ∧
    ∀ visits, PublicCalls t cap h 0 none visits →
      (visits.map Slot.entry).Pairwise precedes ∧ (visits.map fun s => s.entry.1).Nodup ∧
      visits.Sublist ((slots t 0).filter (live cap (h.snapshot 0).flags.feesRemoved)) ∧
      ((slots t 0).filter (live cap (h.snapshot visits.length).flags.feesRemoved)).Sublist visits ∧
      visits.length + 1 ≤ ((slots t 0).filter (live cap (h.snapshot 0).flags.feesRemoved)).length + 1 := by
  obtain ⟨_, tree, root, _, ordered, _, unique, _, _⟩ := reachable_invariant reachable
  have eq : tree = t := by
    simpa only [(encoded_metadata tree).1, (encoded_metadata t).1] using
      congrArg Stored.erase (root.symm.trans decoded)
  subst tree
  have suffix : Suffix (slots t 0) none (slots t 0) := rfl
  refine ⟨history_consistent h ordered unique, fun _ => frozen_cutoff ordered unique, ?_, ?_⟩
  · obtain ⟨visits, run, _⟩ := reachable_sweep reachable decoded positive (h.schedule ordered unique)
    exact ⟨visits, calls_of_sweep run⟩
  · intro visits calls
    have run := sweep_observed ordered unique positive suffix calls
    obtain ⟨sub, cover, _⟩ := sweep_complete run suffix positive ordered unique
    obtain ⟨order, nodup⟩ := sweep_priority ordered unique (List.Sublist.refl _) sub
    exact ⟨order, nodup, sub, by simpa using! cover, Nat.add_le_add_right sub.length_le 1⟩

/-- After a first winning fee detachment, even later cursor calls with a
    different cutoff exclude that bid. Settlement alone preserves every read. -/
theorem catalogue_updates {t : Tree} {cap : Nat} {s : Slot} {before later : Snapshot}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (initial : Consistent t cap before) (registered : s ∈ slots t 0)
    (winning : 0 < s.fill cap) (fresh : before.flags.feesRemoved s.entry.1 = false)
    (updates : Updates t cap (before.claim t cap s) later)
    {after : Option Entry} {xs : List Slot} (suffix : Suffix (slots t 0) after xs) :
    (∀ id, next cap (before.refund id).flags.feesRemoved (before.refund id).cache t after =
      next cap before.flags.feesRemoved before.cache t after) ∧
    next cap later.flags.feesRemoved later.cache t after ≠ some s := by
  refine ⟨fun _ => rfl, ?_⟩
  have claimed := (updates_preserve ordered unique
    (.snoc (.nil before) (.claim before s registered winning fresh)) initial).1
  obtain ⟨consistent, persists⟩ := updates_preserve ordered unique updates claimed
  have marked := persists s.entry.1 (by simp [Snapshot.claim, detach])
  rw [next_suffix suffix positive ordered unique consistent.1]
  intro returned
  have accepted := List.find?_some returned
  simp [live, marked] at accepted

private theorem find?_congr {xs : List Slot} {p q : Slot → Bool}
    (same : ∀ a ∈ xs, p a = q a) : xs.find? p = xs.find? q := by
  induction xs with
  | nil => rfl
  | cons a xs ih =>
    rw [List.find?_cons, List.find?_cons, same a List.mem_cons_self,
      ih (fun b hb => same b (List.mem_cons_of_mem _ hb))]

/-- A first claim of a bid without filled lots sets its flag but leaves every cursor read
    unchanged: such a bid is never a live winner, and no cache changes. -/
theorem empty_claim_cursor {t : Tree} {cap : Nat} {s : Slot} {state : Snapshot}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (initial : Consistent t cap state) (registered : s ∈ slots t 0)
    (empty : s.fill cap = 0) (fresh : state.flags.feesRemoved s.entry.1 = false)
    {after : Option Entry} {xs : List Slot} (suffix : Suffix (slots t 0) after xs) :
    next cap (state.claimEmpty s).flags.feesRemoved (state.claimEmpty s).cache t after =
      next cap state.flags.feesRemoved state.cache t after := by
  have claimed := (updates_preserve ordered unique
    (.snoc (.nil state) (.claimEmpty state s registered empty fresh)) initial).1
  rw [next_suffix suffix positive ordered unique claimed.1,
    next_suffix suffix positive ordered unique initial.1]
  have uniqueSlots : ((slots t 0).map fun a => a.entry.1).Nodup := by
    simpa [List.map_map, Function.comp_def] using
      (show (((slots t 0).map Slot.entry).map Prod.fst).Nodup by simpa [slots_entries] using unique)
  have inBook : ∀ a ∈ xs, a ∈ slots t 0 := by
    intro a ha
    cases after with
    | none => exact (show slots t 0 = xs from suffix) ▸ ha
    | some target =>
      obtain ⟨pre, b, _, book⟩ := suffix
      rw [book]; simp [ha]
  have same : ∀ a ∈ xs, live cap (state.claimEmpty s).flags.feesRemoved a =
      live cap state.flags.feesRemoved a := by
    intro a ha
    by_cases h : a.entry.1 = s.entry.1
    · have eq := unique_slot uniqueSlots (inBook a ha) registered h
      subst eq
      simp [live, Snapshot.claimEmpty, detach, empty]
    · simp [live, Snapshot.claimEmpty, detach, h]
  exact find?_congr same

end Inv21
