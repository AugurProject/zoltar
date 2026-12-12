import Inv16SourceLineage

namespace Inv16FreshRoot.BranchAncestry

open QuestionMap Lineage SourceLineage

/-- Child's stored native parent and raw outcome plus the already-forked
    parent's question at installation. The latter is a historical observation. -/
abbrev Row := Nat × Nat × Nat

structure World where
  pool : Ledger
  native : Nat → Option Row
  different : Nat → Bool

def World.deploy (w : World) (id : Nat) (row : Row) : World :=
  { w with native := fun k => if k = id then some row else w.native k }

def World.publish (w : World) (id : Nat) (b : Branch) (store : State) (row : Row) : World :=
  { w with
    pool := w.pool.install id b store
    different := fun k => if k = id then decide (row ≠ (b.parent, b.question, b.rawOutcome)) else w.different k }

/-- Native installation can precede this pool. Publishing a coordinator edge
    records the diagnostic comparison without putting it in the source guard. -/
inductive History (origin : Nat) : World → Prop where
  | start (existing : Nat → Option Row) : History origin ⟨Ledger.empty, existing, fun _ => false⟩
  | deploy {w id} (history : History origin w) (vacant : w.native id = none) (row : Row) :
      History origin (w.deploy id row)
  | publish {w child b store row} (history : History origin w)
      (installed : w.native child = some row)
      (outside : child ≠ origin) (fresh : w.pool.branches child = none)
      (parent : b.parent = origin ∨ w.pool.branches b.parent ≠ none)
      (tail : Tail w.pool.store (w.pool.root b.parent) b.question b.rawOutcome store b.root) :
      History origin (w.publish child b store row)
  | unchanged {w} (history : History origin w) : History origin w

/-- A shortcut, unrelated frame or rollback keeps the ledger. New native
    installations elsewhere cannot alter a row already used by this pool. -/
theorem committed {origin w} (h : History origin w) :
    Committed origin w.pool ∧ ∀ id b, w.pool.branches id = some b →
      ∃ row, w.native id = some row ∧
        w.different id = decide (row ≠ (b.parent, b.question, b.rawOutcome)) := by
  induction h with
  | start => exact ⟨.empty, by simp [Ledger.empty]⟩
  | unchanged _ ih => exact ih
  | deploy _ vacant new ih =>
    refine ⟨ih.1, ?_⟩
    intro id b slot
    obtain ⟨row, old, flag⟩ := ih.2 id b slot
    refine ⟨row, ?_, flag⟩
    simp only [World.deploy]
    split
    next same => subst id; rw [vacant] at old; contradiction
    next => exact old
  | publish _ installed outside fresh parent tail ih =>
    refine ⟨.snoc ih.1 (.install outside fresh parent tail), ?_⟩
    intro id b slot
    simp only [World.publish, Ledger.install] at slot ⊢
    split at slot
    next equal =>
      subst id
      obtain rfl := Option.some.inj slot
      exact ⟨_, installed, ite_eq_left rfl⟩
    next different =>
      obtain ⟨row, old, flag⟩ := ih.2 id b slot
      exact ⟨row, old, by simpa [different] using flag⟩

/-- A fresh deployment from these operands and a preparation from operands
    read from the native row both certify this edge, without comparing hashes. -/
theorem exact_operands (w : World) (child : Nat) (b : Branch) (store : State) :
    (w.publish child b store (b.parent, b.question, b.rawOutcome)).different child = false ∧
    ((w.deploy child (b.parent, b.question, b.rawOutcome)).native child =
      some (b.parent, b.question, b.rawOutcome)) := by
  simp [World.deploy, World.publish]

/-- Only records on this particular path are inspected. -/
inductive Checked (origin : Nat) (w : World) : Nat → List Edge → Prop where
  | originBranch : Checked origin w origin []
  | next {child b edges} (slot : w.pool.branches child = some b) (matchRow : w.different child = false)
      (parent : Checked origin w b.parent edges) :
      Checked origin w child (edges ++ [(b.question, effectiveOutcome b.rawOutcome)])

theorem Checked.retain {origin w parent edges child b store row}
    (path : Checked origin w parent edges) (vacant : w.pool.branches child = none) :
    Checked origin (w.publish child b store row) parent edges := by
  induction path with
  | originBranch => exact .originBranch
  | @next id branch prior slot matched _ ih =>
    have different : id ≠ child := fun eq => by
      subst child
      rw [vacant] at slot
      contradiction
    exact .next (by simpa [World.publish, Ledger.install, different] using slot)
      (by simpa [World.publish, different] using matched) ih

theorem Checked.deploy {origin w parent edges child row}
    (path : Checked origin w parent edges) : Checked origin (w.deploy child row) parent edges := by
  induction path with
  | originBranch => exact .originBranch
  | next slot matched _ ih => exact .next slot matched ih

/-- The selected native row provides the operands on ensureReady's fresh
    arm; no comparison against unrelated installation requests is needed. -/
theorem publish_from_native {origin w child b store edges}
    (h : History origin w) (installed : w.native child = some (b.parent, b.question, b.rawOutcome))
    (outside : child ≠ origin) (fresh : w.pool.branches child = none)
    (parent : b.parent = origin ∨ w.pool.branches b.parent ≠ none)
    (path : Checked origin w b.parent edges)
    (tail : Tail w.pool.store (w.pool.root b.parent) b.question b.rawOutcome store b.root) :
    let next := w.publish child b store (b.parent, b.question, b.rawOutcome)
    History origin next ∧ Checked origin next child (edges ++ [(b.question, effectiveOutcome b.rawOutcome)]) := by
  exact ⟨.publish h installed outside fresh parent tail,
    .next (by simp [World.publish, Ledger.install]) (exact_operands ..).1 (path.retain fresh)⟩

/-- A new native child is installed from this preparation's arguments.
    The two writes are retained together only on an enclosing commit. -/
theorem publish_after_deploy {origin w child b store edges}
    (h : History origin w) (vacant : w.native child = none)
    (outside : child ≠ origin) (fresh : w.pool.branches child = none)
    (parent : b.parent = origin ∨ w.pool.branches b.parent ≠ none)
    (path : Checked origin w b.parent edges)
    (tail : Tail w.pool.store (w.pool.root b.parent) b.question b.rawOutcome store b.root) :
    let row := (b.parent, b.question, b.rawOutcome)
    let next := (w.deploy child row).publish child b store row
    History origin next ∧ Checked origin next child (edges ++ [(b.question, effectiveOutcome b.rawOutcome)]) :=
  publish_from_native (.deploy h vacant _) (by simp [World.deploy])
    outside fresh parent path.deploy tail

theorem along_branch {origin w id edges} (h : History origin w) (path : Checked origin w id edges) :
    Ancestry origin w.pool id edges ∧ NativePath w.native origin id edges := by
  induction path with
  | originBranch => exact ⟨.originBranch, .start⟩
  | next slot matchRow _ ih =>
    obtain ⟨row, stored, flag⟩ := (committed h).2 _ _ slot
    rw [matchRow] at flag
    have exactRow := of_decide_eq_false flag.symm
    rw [Classical.not_not] at exactRow
    rw [exactRow] at stored
    exact ⟨.child slot ih.1, .next stored ih.2⟩

theorem coordinator_read {origin w id edges q word} (h : History origin w)
    (path : Ancestry origin w.pool id edges) (get : Get w.pool.store (w.pool.root id) q word) :
    publicDecode word = publicOutcome (firstProposal q edges) :=
  public_get (committed h).1 path get

/-- The coordinator's origin starts a new question namespace even when
    there are earlier native generations. An unprepared branch also reads zero. -/
theorem origin_and_unprepared {origin w q} (h : History origin w) :
    Reads w.pool.store (w.pool.root origin) q 0 ∧
    ∀ id, w.pool.branches id = none → Reads w.pool.store (w.pool.root id) q 0 := by
  exact ⟨unprepared_absent (committed h).1.sound.originBlank q, fun _ blank => unprepared_absent blank q⟩

theorem native_read {origin w id edges q word} (h : History origin w)
    (path : Checked origin w id edges) (get : Get w.pool.store (w.pool.root id) q word) :
    NativePath w.native origin id edges ∧ publicDecode word = publicOutcome (firstProposal q edges) := by
  obtain ⟨coordinator, native⟩ := along_branch h path
  exact ⟨native, coordinator_read h coordinator get⟩

#print axioms committed
#print axioms Checked.retain
#print axioms Checked.deploy
#print axioms publish_from_native
#print axioms publish_after_deploy
#print axioms exact_operands
#print axioms along_branch
#print axioms coordinator_read
#print axioms native_read
#print axioms origin_and_unprepared

end Inv16FreshRoot.BranchAncestry
