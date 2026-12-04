import Inv51InsertionSubmit

namespace Inv51.Insertion
open Storage

/-- Logical cells of packed memory: tree fields through the packed reads, and other indices as
    raw words. -/
def logical (base : MappingBase) (m : Memory) : Frame.Storage
  | .tree field index =>
    let i := BitVec.ofNat 96 index
    match field with
    | .bidCount => counter m
    | .root => (rootId m).toNat
    | .bidLots => bidWeight base m i
    | .bidPrice => price base m i
    | .left => (child .left base m i).toNat
    | .right => (child .right base m i).toNat
    | .height => height base m i
    | .subtreeLots => weight base m i
  | .other index => (m (BitVec.ofNat 256 index)).toNat

theorem projection_field {base m n}
    (eq : Frame.project (logical base n) = Frame.project (logical base m))
    (field : Frame.TreeField) (i : Id) :
    logical base n (.tree field i.toNat) = logical base m (.tree field i.toNat) :=
  congrFun (congrFun eq field) i.toNat

theorem projected_reads {base m n}
    (eq : Frame.project (logical base n) = Frame.project (logical base m)) (i : Id) :
    entry base n i = entry base m i ∧ height base n i = height base m i ∧
    weight base n i = weight base m i ∧
    child .left base n i = child .left base m i ∧
    child .right base n i = child .right base m i := by
  have ident : BitVec.ofNat 96 i.toNat = i := by simp
  have take (f : Frame.TreeField) := projection_field eq f i
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · simp only [entry]
    have w := take .bidLots
    have p := take .bidPrice
    simp only [logical, ident] at w p
    rw [w, p]
  · simpa only [logical, ident] using take .height
  · simpa only [logical, ident] using take .subtreeLots
  · apply BitVec.eq_of_toNat_eq
    simpa only [logical, ident] using take .left
  · apply BitVec.eq_of_toNat_eq
    simpa only [logical, ident] using take .right

theorem Rep.projected {base m n id t} (rep : Rep base m id t)
    (eq : Frame.project (logical base n) = Frame.project (logical base m)) : Rep base n id t := by
  induction rep with
  | empty h w =>
    have reads := projected_reads eq 0
    exact .empty (reads.2.1.trans h) (reads.2.2.1.trans w)
  | node nz head _ _ offL offR apart il ir =>
    obtain ⟨e, h, w, l, r⟩ := projected_reads eq _
    exact .node nz ⟨e.trans head.1, h.trans head.2.1, w.trans head.2.2.1,
      l.trans head.2.2.2.1, r.trans head.2.2.2.2⟩ il ir offL offR apart

theorem AuctionRep.projected {base m n s} (rep : AuctionRep base m s)
    (eq : Frame.project (logical base n) = Frame.project (logical base m)) : AuctionRep base n s := by
  have count : counter n = counter m := projection_field eq .bidCount 0
  have root : rootId n = rootId m := BitVec.eq_of_toNat_eq (projection_field eq .root 0)
  refine ⟨count.trans rep.count, root.symm ▸ rep.tree.projected eq, ?_⟩
  intro i hi
  obtain ⟨_, _, _, l, r⟩ := projected_reads eq i
  rw [l, r]
  exact rep.unused i hi

theorem neutral_refines {base m n s body} (rep : AuctionRep base m s) (neutral : Frame.Neutral body)
    (trace : Frame.project (logical base n) =
      Frame.project (Frame.execute body (logical base m))) :
    AuctionRep base n s :=
  rep.projected (trace.trans (Frame.committed_frame neutral _))

/-- All-zero storage of a newly deployed engine. -/
def zeroMemory : Memory := fun _ => 0

theorem zero_rep (base : MappingBase) : AuctionRep base zeroMemory ⟨0, .empty⟩ := by
  have sentinel : Rep base zeroMemory 0 .empty := by
    constructor
    · change (readField nodeHeight (0 : Word)).toNat = 0
      decide
    · change (readField nodeSubtreeLots (0 : Word)).toNat = 0
      decide
  refine ⟨rfl, ?_, ?_⟩
  · have root : rootId zeroMemory = 0 := by decide
    rw [root]
    exact sentinel
  · intro i _
    constructor
    · change readField nodeLeft (0 : Word) = (0 : Id)
      decide
    · change readField nodeRight (0 : Word) = (0 : Id)
      decide

/-- Engine-local committed history under the documented source correspondence. -/
inductive History (base : MappingBase) : Memory → Prop where
  /-- Any memory with the projection of zero storage. -/
  | genesis {m} (initial : Frame.project (logical base m) =
      Frame.project (logical base zeroMemory)) : History base m
  /-- A submission whose start and end states match the previous and next states in projection. -/
  | submit {m n beforeWrite published bidder price lots} (prev : History base m)
      (beforeIncrement : Frame.project (logical base beforeWrite) = Frame.project (logical base m))
      (run : Submit base beforeWrite bidder price lots published)
      (afterPublish : Frame.project (logical base n) = Frame.project (logical base published)) :
      History base n
  /-- A neutral effect applied to a historical state. -/
  | frame {m n body} (prev : History base m) (neutral : Frame.Neutral body)
      (trace : Frame.project (logical base n) =
        Frame.project (Frame.execute body (logical base m))) : History base n

theorem history_refines {base m} (sep : Separation base) (history : History base m) :
    ∃ s, Reachable s ∧ AuctionRep base m s := by
  induction history with
  | genesis initial => exact ⟨_, .genesis, (zero_rep base).projected initial⟩
  | submit _ beforeIncrement run afterPublish ih =>
    obtain ⟨s, previous, rep⟩ := ih
    obtain ⟨next, success, committed⟩ := submit_refines sep previous (rep.projected beforeIncrement) run
    exact ⟨next, .submit previous success, committed.projected afterPublish⟩
  | frame _ neutral trace ih =>
    obtain ⟨s, previous, rep⟩ := ih
    exact ⟨s, .unchanged previous, neutral_refines rep neutral trace⟩

theorem catalogue_of_history {base m} (sep : Separation base) (history : History base m) :
    ∃ s, AuctionRep base m s ∧ s.bidCount ≤ bidLimit ∧ s.root.valid ∧ s.root.erase.ordered ∧
      height base m (rootId m) ≤ 137 := by
  obtain ⟨s, reachable, rep⟩ := history_refines sep history
  obtain ⟨valid, ordered, bound⟩ := catalogue reachable
  exact ⟨s, rep, (reachable_invariant reachable).countBound, valid, ordered,
    rep.tree.metadata.1.symm ▸ bound⟩

end Inv51.Insertion
