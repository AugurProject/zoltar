import Cohort
import Cursor
import FirstFunding

namespace Inv12.FreezeInventory

open Inv09 (Leaf Tree NodeWords storedWeight)
open Journal (Cut Root Lot)

structure Position where
  node : Nat
  owner : Nat
  batch : Nat

structure Index where
  nodes : NodeWords
  roots : Nat → Nat
  currentBatch : Nat
  nextBatch : Nat
  positionId : Nat → Nat
  positions : Nat → Position
  retired : Nat → Bool

def Index.currentRoot (s : Index) : Nat :=
  if s.currentBatch = 0 then 0 else s.roots s.currentBatch

def Index.k (s : Index) : Nat → Nat := storedWeight s.nodes false

-- Solc's totals loads all three node words, including nodes[0].
def Index.totalsK (s : Index) : Option Nat := do
  let intermediate ← Source.totalFirst (s.k (s.roots 0)) (s.k s.currentRoot)
  Source.totalLast intermediate (s.k (s.roots s.nextBatch))

def Index.id (s : Index) (leaf : Leaf) : Nat := s.positionId leaf.id

def Index.owner (s : Index) (leaf : Leaf) : Nat := (s.positions (s.id leaf)).owner

-- Use the INV09 physical node IDs and tree, restricted to the fields K reads.
-- In contrast to a root weight premise, the branch equation is a local
-- checked _refresh readback over the actual two links.
inductive Checked (s : Index) (batch : Nat) : Nat → Tree → Prop
  | leaf {entry : Leaf} :
      entry.id ≠ 0 →
      s.nodes entry.id Inv09.Source.leftOffset = 0 →
      s.nodes entry.id Inv09.Source.rightOffset = 0 →
      s.id entry ≠ 0 →
      (s.positions (s.id entry)).node = entry.id →
      (s.positions (s.id entry)).batch = batch →
      s.owner entry ≠ 0 →
      s.retired entry.id = false →
      0 < entry.commitment →
      s.k entry.id = entry.commitment →
      Checked s batch entry.id (.leaf entry)
  | branch {node leftId rightId : Nat} {left right : Tree} :
      node ≠ 0 →
      s.nodes node Inv09.Source.leftOffset = leftId →
      s.nodes node Inv09.Source.rightOffset = rightId →
      Source.refresh (s.k leftId) (s.k rightId) = some (s.k node) →
      Checked s batch leftId left → Checked s batch rightId right →
      Checked s batch node (.branch left right)

def noPosition : Nat := 0

def project (s : Index) (cohortId : Nat) (wins : List Lot) : Tree → Root
  | .leaf entry =>
    if s.id entry = cohortId then .cohort entry.commitment wins
    else .ordinary (s.owner entry) entry.commitment
  | .branch l r => .branch (project s cohortId wins l) (project s cohortId wins r)

def optional (s : Index) (cohortId : Nat) (wins : List Lot) (tree : Option Tree) : Root :=
  tree.elim .empty (project s cohortId wins)

def leaves (tree : Option Tree) : List Leaf := tree.elim [] Tree.leaves

def RootRead (s : Index) (batch node : Nat) : Option Tree → Prop
  | none => node = 0
  | some tree => Checked s batch node tree

theorem Checked.nonzero {s : Index} {batch node : Nat} {tree : Tree}
    (read : Checked s batch node tree) : node ≠ 0 := by
  cases read <;> assumption

theorem Checked.stored {s : Index} {batch node : Nat} {tree : Tree}
    (read : Checked s batch node tree) (cohortId : Nat) (wins : List Lot) :
    s.k node = (project s cohortId wins tree).stored := by
  induction read with
  | leaf _ _ _ _ _ _ _ _ _ k =>
    rw [k]
    simp only [project]
    split <;> rfl
  | branch _ _ _ add _ _ il ir =>
    rw [Inv09.Word.add_value add, il, ir]
    rfl

theorem Checked.position {s : Index} {batch node : Nat} {tree : Tree}
    (read : Checked s batch node tree) {entry : Leaf} (member : entry ∈ tree.leaves) :
    s.id entry ≠ 0 ∧ (s.positions (s.id entry)).node = entry.id ∧
    (s.positions (s.id entry)).batch = batch ∧ s.owner entry ≠ 0 ∧
    s.retired entry.id = false ∧ 0 < entry.commitment ∧ s.k entry.id = entry.commitment := by
  induction read with
  | leaf _ _ _ id binding batch owner retired live k =>
    simp [Tree.leaves] at member
    subst entry
    exact ⟨id, binding, batch, owner, retired, live, k⟩
  | branch _ _ _ _ _ _ il ir =>
    exact (List.mem_append.mp member).elim il ir

theorem RootRead.stored {s : Index} {batch node : Nat} {tree : Option Tree}
    (read : RootRead s batch node tree) (zero : s.k 0 = 0)
    (cohortId : Nat) (wins : List Lot) :
    s.k node = (optional s cohortId wins tree).stored := by
  cases tree with
  | none => simpa [RootRead, optional, Root.stored, show node = 0 from read] using zero
  | some t => exact Checked.stored read cohortId wins

def AtLeaf (s : Index) (cohortId : Nat) (wins : List Lot) (entry : Leaf) : Prop :=
  s.id entry = cohortId → (Root.cohort entry.commitment wins).Represented

private theorem project_represented (s : Index) (cohortId : Nat) (wins : List Lot)
    (tree : Tree) (atLeaf : ∀ entry ∈ tree.leaves, AtLeaf s cohortId wins entry) :
    (project s cohortId wins tree).Represented := by
  induction tree with
  | leaf entry =>
    simp only [project]
    split
    · exact atLeaf entry (by simp [Tree.leaves]) (by assumption)
    · trivial
  | branch l r il ir =>
    exact ⟨il (fun e h => atLeaf e (List.mem_append_left _ h)),
      ir (fun e h => atLeaf e (List.mem_append_right _ h))⟩

private theorem optional_represented (s : Index) (cohortId : Nat) (wins : List Lot)
    (tree : Option Tree) (atLeaf : ∀ entry ∈ leaves tree, AtLeaf s cohortId wins entry) :
    (optional s cohortId wins tree).Represented := by
  cases tree with
  | none => trivial
  | some t => exact project_represented s cohortId wins t atLeaf

private def bidIds (root : Root) : List Nat := root.inventory.inventory.filterMap FullAllocation.Liability.bid

private theorem project_bids (s : Index) (cohortId : Nat) (wins : List Lot) (tree : Option Tree) :
    bidIds (optional s cohortId wins tree) =
      ((leaves tree).map (s.id)).flatMap (fun id => if id = cohortId then wins.map Lot.bid else []) := by
  cases tree with
  | none => rfl
  | some t =>
    induction t with
    | leaf entry =>
      simp only [optional, leaves, Option.elim, Tree.leaves, List.map_cons, List.map_nil,
        List.flatMap_cons, List.flatMap_nil, List.append_nil, project]
      split
      · simp only [bidIds, Root.inventory, FullAllocation.Root.inventory, List.filterMap_map]
        change wins.filterMap (fun lot => some lot.bid) = _
        simp
      · rfl
    | branch l r il ir =>
      change bidIds (.branch (project s cohortId wins l) (project s cohortId wins r)) = _
      simp only [optional, leaves, Option.elim] at il ir
      simp only [bidIds, Root.inventory, FullAllocation.Root.inventory, List.filterMap_append] at il ir ⊢
      rw [il, ir]
      simp [leaves, Tree.leaves]

private theorem selected_bids (ids bids : List Nat) (cohortId : Nat)
    (unique : ids.Nodup) :
    ids.flatMap (fun id => if id = cohortId then bids else []) =
      if cohortId ∈ ids then bids else [] := by
  induction ids with
  | nil => simp
  | cons id ids ih =>
    obtain ⟨fresh, tail⟩ := List.nodup_cons.mp unique
    by_cases same : id = cohortId
    · subst id
      simp [ih tail, fresh]
    · simp [ih tail, same, Ne.symm same]

structure Install where
  id : Nat
  adapter : Nat
  rate : Nat
  remaining : Nat
  clearing : Nat
  book : List Bid

-- If installed, the persistent cohort slot supplies the same position
-- binding and rate as installation. Even when detached, its node word
-- has been decremented to zero by the last move.
inductive CohortRead (s : Index) : Option Install → List Lot → Prop
  | absent : CohortRead s none []
  | installed {i : Install} {wins : List Lot} :
      i.id ≠ 0 → i.adapter ≠ 0 → 0 < i.rate →
      (s.positions i.id).owner = i.adapter →
      (s.positions i.id).batch = 0 →
      (s.positions i.id).node ≠ 0 →
      Run i.rate i.clearing i.book wins i.remaining (s.k (s.positions i.id).node) →
      CohortRead s (some i) wins

def installedId (installed : Option Install) : Nat := installed.elim noPosition Install.id

structure Roots (s : Index) where
  active : Option Tree
  current : Option Tree
  next : Option Tree
  activeRead : RootRead s 0 (s.roots 0) active
  currentRead : RootRead s s.currentBatch s.currentRoot current
  nextRead : RootRead s s.nextBatch (s.roots s.nextBatch) next
  zeroWord : s.k 0 = 0
  -- Globally fresh node keys and disjoint traversals at this checkpoint.
  distinctNodes : ((leaves active ++ leaves current ++ leaves next).map Leaf.id).Nodup

def Roots.entries {s : Index} (roots : Roots s) : List Leaf :=
  leaves roots.active ++ leaves roots.current ++ leaves roots.next

theorem Roots.current_absent {s : Index} (roots : Roots s) (sentinel : s.currentBatch = 0) :
    roots.current = none := by
  have read := roots.currentRead
  simp only [Index.currentRoot, sentinel, ite_true] at read
  cases h : roots.current with
  | none => rfl
  | some t =>
    rw [h] at read
    exact (Checked.nonzero read rfl).elim

theorem Roots.position {s : Index} (roots : Roots s) {entry : Leaf}
    (member : entry ∈ roots.entries) :
    s.id entry ≠ 0 ∧ (s.positions (s.id entry)).node = entry.id ∧
    s.owner entry ≠ 0 ∧ s.retired entry.id = false ∧
    0 < entry.commitment ∧ s.k entry.id = entry.commitment := by
  have fromRoot (tree : Option Tree) {batch node : Nat} (read : RootRead s batch node tree)
      (member : entry ∈ leaves tree) :
      s.id entry ≠ 0 ∧ (s.positions (s.id entry)).node = entry.id ∧
      s.owner entry ≠ 0 ∧ s.retired entry.id = false ∧
      0 < entry.commitment ∧ s.k entry.id = entry.commitment := by
    cases tree with
    | none => simp [leaves] at member
    | some t =>
      obtain ⟨id, bind, _, owner, retired, live, k⟩ := Checked.position read member
      exact ⟨id, bind, owner, retired, live, k⟩
  rcases List.mem_append.mp member with h | h
  · rcases List.mem_append.mp h with ha | hc
    · exact fromRoot _ roots.activeRead ha
    · exact fromRoot _ roots.currentRead hc
  · exact fromRoot _ roots.nextRead h

theorem Roots.distinct_positions {s : Index} (roots : Roots s) :
    (roots.entries.map (s.id)).Nodup := by
  apply List.pairwise_map.mpr
  apply List.Pairwise.imp_of_mem (l := roots.entries) ?_
    (List.pairwise_map.mp roots.distinctNodes)
  intro a b ha hb different same
  apply different
  rw [← (roots.position ha).2.1, ← (roots.position hb).2.1, same]

theorem CohortRead.leaf {s : Index} {installed : Option Install} {wins : List Lot}
    (cohort : CohortRead s installed wins) (roots : Roots s) {entry : Leaf}
    (member : entry ∈ roots.entries) : AtLeaf s (installedId installed) wins entry := by
  obtain ⟨nonzero, binding, _, _, _, k⟩ := roots.position member
  intro same
  cases cohort with
  | absent => exact (nonzero same).elim
  | @installed i wins _ _ rate _ _ _ run =>
    change s.id entry = i.id at same
    rw [same] at binding
    rw [← k, ← binding]
    exact run.inventory rate

theorem CohortRead.exhausted {s : Index} {i : Install} {wins : List Lot}
    (cohort : CohortRead s (some i) wins) (roots : Roots s) (zero : i.remaining = 0) :
    i.id ∉ roots.entries.map s.id := by
  intro member
  obtain ⟨entry, found, id⟩ := List.mem_map.mp member
  obtain ⟨_, binding, _, _, pos, k⟩ := roots.position found
  cases cohort with
  | installed _ _ _ _ _ _ run =>
    rw [id] at binding
    have stored := run.balance.2.1
    rw [binding, k, zero, Nat.zero_mul] at stored
    omega

-- Reachability of the positive installed node is a writer obligation.
-- Given that coverage, the tests of membership and positive lots agree.
theorem CohortRead.live_iff {s : Index} {i : Install} {wins : List Lot}
    (cohort : CohortRead s (some i) wins) (roots : Roots s)
    (reachable : 0 < i.remaining → i.id ∈ (leaves roots.active).map s.id) :
    i.id ∈ roots.entries.map s.id ↔ 0 < i.remaining := by
  constructor
  · intro member
    by_contra! h
    exact cohort.exhausted roots (by omega) member
  · intro positive
    obtain ⟨entry, member, same⟩ := List.mem_map.mp (reachable positive)
    exact List.mem_map.mpr ⟨entry, List.mem_append_left _ (List.mem_append_left _ member), same⟩

def cut {s : Index} (roots : Roots s) (installed : Option Install) (wins : List Lot)
    (cash : Nat) : Cut :=
  ⟨cash, optional s (installedId installed) wins roots.active,
    if s.currentBatch = 0 then none else some (optional s (installedId installed) wins roots.current),
    optional s (installedId installed) wins roots.next⟩

theorem current_projection {s : Index} (roots : Roots s) (installed : Option Install)
    (wins : List Lot) (cash : Nat) :
    (cut roots installed wins cash).currentRoot = optional s (installedId installed) wins roots.current := by
  by_cases h : s.currentBatch = 0
  · simp [cut, Cut.currentRoot, h, roots.current_absent h, optional]
  · simp [cut, Cut.currentRoot, h]

theorem cut_bid_ids {s : Index} (roots : Roots s) (installed : Option Install)
    (wins : List Lot) (cash : Nat) :
    ((cut roots installed wins cash).inventory.pieces.filterMap FullAllocation.Liability.bid) =
      if installedId installed ∈ roots.entries.map s.id then wins.map Lot.bid else [] := by
  rw [← selected_bids _ _ _ roots.distinct_positions]
  simp only [Cut.inventory, FullAllocation.Inventory.pieces, List.filterMap_append, current_projection]
  change (bidIds (optional s _ wins roots.active) ++ bidIds (optional s _ wins roots.current)) ++
    bidIds (optional s _ wins roots.next) = _
  simp [project_bids, Roots.entries]

theorem cut_represented {s : Index} (roots : Roots s) {installed : Option Install} {wins : List Lot}
    (cohort : CohortRead s installed wins) (cash : Nat) :
    (cut roots installed wins cash).Represented := by
  unfold Cut.Represented
  rw [current_projection]
  refine ⟨optional_represented _ _ _ _ (fun e h =>
      cohort.leaf roots (List.mem_append_left _ (List.mem_append_left _ h))),
    optional_represented _ _ _ _ (fun e h =>
      cohort.leaf roots (List.mem_append_left _ (List.mem_append_right _ h))),
    optional_represented _ _ _ _ (fun e h =>
      cohort.leaf roots (List.mem_append_right _ h)), ?_⟩
  rw [cut_bid_ids]
  split
  · cases cohort with
    | absent => simp
    | installed _ _ _ _ _ _ run => exact run.balance.2.2.1
  · simp

theorem outstanding_bid_ids {s : Index} (roots : Roots s) {installed : Option Install} {wins : List Lot}
    (cohort : CohortRead s installed wins) (cash : Nat)
    (coverage : ∀ i, installed = some i → 0 < i.remaining → i.id ∈ (leaves roots.active).map s.id) :
    ((cut roots installed wins cash).inventory.pieces.filterMap FullAllocation.Liability.bid) =
      wins.map Lot.bid := by
  rw [cut_bid_ids]
  cases cohort with
  | absent => simp
  | @installed i wins id adapter rate owner batch node run =>
    by_cases zero : i.remaining = 0
    · have exhausted := (CohortRead.installed id adapter rate owner batch node run).exhausted roots zero
      change (if i.id ∈ roots.entries.map s.id then wins.map Lot.bid else []) = _
      rw [ite_eq_right exhausted]
      cases wins with
      | nil => rfl
      | cons lot tail =>
        have remaining := run.balance.1
        have positive := (run.balance.2.2.2 lot List.mem_cons_self).1
        simp [lots, zero] at remaining
        omega
    · have mem := ((CohortRead.installed id adapter rate owner batch node run).live_iff roots
        (coverage i rfl)).mpr (Nat.pos_of_ne_zero zero)
      exact ite_eq_left mem

-- Checkpoint and the subsequent coordinator calls are outside the tree
-- projection. These equalities identify their successful source readbacks.
structure Reads (s : Index) where
  ledgerWord : Nat
  sealedCash : Nat
  coordinatorCash : Nat
  coordinatorK : Nat
  checkpointTotals : s.totalsK = some ledgerWord
  settlementRead : coordinatorCash = sealedCash
  frozenGetter : coordinatorK = ledgerWord

theorem freeze_inventory {s : Index} (roots : Roots s) {installed : Option Install} {wins : List Lot}
    (cohort : CohortRead s installed wins) (reads : Reads s) :
    let frozen := cut roots installed wins reads.sealedCash
    frozen.Represented ∧
    reads.coordinatorCash = frozen.cash ∧
    reads.coordinatorK = (Inv11.GrossShare.snapshot frozen.seal).commitment ∧
    reads.coordinatorK = FullAllocation.weight frozen.inventory.pieces := by
  dsimp only
  have represented := cut_represented roots cohort reads.sealedCash
  have h := reads.checkpointTotals
  unfold Index.totalsK at h
  cases first : Source.totalFirst (s.k (s.roots 0)) (s.k s.currentRoot) with
  | none => simp [first] at h
  | some intermediate =>
    simp only [first] at h
    have total := Inv09.Word.add_value h
    rw [Inv09.Word.add_value first, roots.activeRead.stored roots.zeroWord (installedId installed) wins,
      roots.currentRead.stored roots.zeroWord (installedId installed) wins,
      roots.nextRead.stored roots.zeroWord (installedId installed) wins] at total
    let frozen := cut roots installed wins reads.sealedCash
    have k : reads.coordinatorK = frozen.active.stored + frozen.currentRoot.stored + frozen.next.stored := by
      rw [reads.frozenGetter, total, current_projection]
      rfl
    refine ⟨represented, reads.settlementRead, ?_, ?_⟩
    · rw [(Inv11.GrossShare.frozen_operands frozen.seal).2]
      exact k
    · rw [k, Root.stored_eq _ represented.1, Root.stored_eq _ represented.2.1,
        Root.stored_eq _ represented.2.2.1]
      simp [Cut.inventory, FullAllocation.Inventory.pieces, FullAllocation.weight,
        ← FullAllocation.root_inventory_weight, Nat.add_assoc]

theorem first_funding_freeze {s : Index} (roots : Roots s) {installed : Option Install} {wins : List Lot}
    (cohort : CohortRead s installed wins) (reads : Reads s) (trace : Journal.Trace)
    (same : trace.cut = cut roots installed wins reads.sealedCash)
    (coverage : ∀ i, installed = some i → 0 < i.remaining → i.id ∈ (leaves roots.active).map s.id)
    (key : Inv11.ChildSlots.Key) (time : Nat) (world : FirstFunding.World)
    (first : world.frozen = false) :
    trace.cut.Represented ∧ FullAllocation.AtFreeze (trace.sourceView key) trace.cut.inventory ∧
    (FirstFunding.freeze trace time world).cash = reads.coordinatorCash ∧
    (FirstFunding.freeze trace time world).commitment = reads.coordinatorK ∧
    trace.cut.inventory.pieces.filterMap FullAllocation.Liability.bid = wins.map Lot.bid := by
  obtain ⟨represented, cash, k, _⟩ := freeze_inventory roots cohort reads
  rw [← same] at represented cash k
  exact ⟨represented, Journal.at_freeze trace key represented,
    by simp [FirstFunding.freeze, first, cash],
    by simp [FirstFunding.freeze, first, k],
    same ▸ outstanding_bid_ids roots cohort reads.sealedCash coverage⟩

#print axioms Checked.nonzero
#print axioms Checked.stored
#print axioms Checked.position
#print axioms RootRead.stored
#print axioms Roots.current_absent
#print axioms Roots.position
#print axioms Roots.distinct_positions
#print axioms CohortRead.leaf
#print axioms CohortRead.exhausted
#print axioms CohortRead.live_iff
#print axioms current_projection
#print axioms cut_bid_ids
#print axioms cut_represented
#print axioms outstanding_bid_ids
#print axioms freeze_inventory
#print axioms first_funding_freeze

end Inv12.FreezeInventory
