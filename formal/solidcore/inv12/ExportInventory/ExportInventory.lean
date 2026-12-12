import FreezeInventory

namespace Inv12.ExportInventory

open Inv09 (Leaf Tree)
open FreezeInventory (Index Roots Install)
open Journal (Lot Win ExportRead Entry InventoryRun live landed)
open FullAllocation (Liability owned unchosen weight)

structure Account where
  rep : Nat := 0
  commitment : Nat := 0
  batch : Nat := 0
  remaining : Nat := 0
  order : Nat := 0
  deriving DecidableEq, Repr

structure Storage where
  slot : Nat → Nat
  node : Nat → Nat
  leaf : Nat → Delivery.PositionRead
  batch : Nat → Nat
  remaining : Nat → Nat
  order : Nat → Nat
  currentBatch : Nat

def Storage.accountOf (s : Storage) (id : Nat) : Account :=
  let n := s.node id
  if n = 0 then {} else
    let leaf := s.leaf n
    ⟨if leaf.retired then 0 else leaf.rep,
      if leaf.retired then 0 else leaf.commitment, s.batch id, s.remaining n, s.order id⟩

def Storage.key (s : Storage) (owner : Nat) : Nat :=
  let id := s.slot owner
  if id = 0 ∨ (s.accountOf id).commitment = 0 then 0 else id

def Storage.choicePosition (s : Storage) (owner : Nat) : Account :=
  let id := s.key owner
  if id = 0 then {} else
    let p := s.accountOf id
    { p with batch := if p.batch = 0 then 0 else if p.batch = s.currentBatch then 1 else 2 }

def Storage.k (s : Storage) (owner : Nat) : Nat :=
  if s.slot owner = 0 then 0 else (s.accountOf (s.slot owner)).commitment

theorem choice_commitment (s : Storage) (owner : Nat) :
    (s.choicePosition owner).commitment = s.k owner := by
  by_cases missing : s.slot owner = 0
  · simp [Storage.choicePosition, Storage.key, Storage.k, missing]
  · by_cases zero : (s.accountOf (s.slot owner)).commitment = 0 <;>
      simp [Storage.choicePosition, Storage.key, Storage.k, missing, zero]

/-- At the freeze, owner slots and the ordinary index leaves agree in both
directions. The backward direction asks for reachability of a positive slot. -/
structure FreezeSlots {index : Index} (roots : Roots index) (cohortId : Nat) (s : Storage) : Prop where
  node : ∀ id, s.node id = (index.positions id).node
  leaf : ∀ n, (s.leaf n).commitment = index.k n ∧ (s.leaf n).retired = index.retired n
  backlink : ∀ e ∈ roots.entries, index.id e ≠ cohortId → s.slot (index.owner e) = index.id e
  reachable : ∀ owner, 0 < s.k owner →
    ∃ e ∈ roots.entries, index.id e ≠ cohortId ∧ index.owner e = owner ∧ index.id e = s.slot owner

private def ordinary (index : Index) (cohortId owner : Nat) (e : Leaf) : Bool :=
  index.id e != cohortId && index.owner e == owner

private theorem projected_tree (index : Index) (cohortId owner : Nat) (wins : List Lot) (tree : Tree) :
    (owned owner (FreezeInventory.project index cohortId wins tree).inventory.inventory).filter (landed []) =
      (tree.leaves.filter (ordinary index cohortId owner)).map (fun e => ⟨owner, e.commitment, none⟩) := by
  induction tree with
  | leaf e =>
    by_cases special : index.id e = cohortId
    · simp [FreezeInventory.project, special, ordinary, Journal.Root.inventory,
        FullAllocation.Root.inventory, Tree.leaves, owned, List.filter_filter, List.filter_map,
        Function.comp_def, Lot.piece, landed]
    · by_cases same : index.owner e = owner <;>
        simp [FreezeInventory.project, special, ordinary, Journal.Root.inventory,
          FullAllocation.Root.inventory, Tree.leaves, owned, same, landed]
  | branch l r il ir =>
    simp only [FreezeInventory.project, Journal.Root.inventory, FullAllocation.Root.inventory,
      owned, List.filter_append, Tree.leaves, List.map_append] at *
    rw [il, ir]

private theorem projected_root (index : Index) (cohortId owner : Nat) (wins : List Lot)
    (tree : Option Tree) :
    (owned owner (FreezeInventory.optional index cohortId wins tree).inventory.inventory).filter (landed []) =
      ((FreezeInventory.leaves tree).filter (ordinary index cohortId owner)).map
        (fun e => ⟨owner, e.commitment, none⟩) := by
  cases tree with
  | none => rfl
  | some t => exact projected_tree index cohortId owner wins t

private theorem projected_cut {index : Index} (roots : Roots index) (installed : Option Install)
    (wins : List Lot) (cash owner : Nat) :
    (owned owner (FreezeInventory.cut roots installed wins cash).inventory.pieces).filter (landed []) =
      (roots.entries.filter (ordinary index (FreezeInventory.installedId installed) owner)).map
        (fun e => ⟨owner, e.commitment, none⟩) := by
  have filterOwned (a b : List Liability) : owned owner (a ++ b) = owned owner a ++ owned owner b :=
    List.filter_append a b
  simp only [Journal.Cut.inventory, FullAllocation.Inventory.pieces]
  rw [FreezeInventory.current_projection]
  change (owned owner
    (((FreezeInventory.optional index _ wins roots.active).inventory.inventory ++
      (FreezeInventory.optional index _ wins roots.current).inventory.inventory) ++
      (FreezeInventory.optional index _ wins roots.next).inventory.inventory)).filter _ = _
  simp only [filterOwned, List.filter_append, projected_root, Roots.entries, List.map_append]

theorem freeze_owner {index : Index} (roots : Roots index) (installed : Option Install)
    (wins : List Lot) (cash : Nat) {s : Storage}
    (slots : FreezeSlots roots (FreezeInventory.installedId installed) s) (owner : Nat) :
    s.k owner = live (FreezeInventory.cut roots installed wins cash).inventory.pieces [] owner := by
  rw [live, projected_cut]
  let entries := roots.entries.filter (ordinary index (FreezeInventory.installedId installed) owner)
  change s.k owner = weight (entries.map _)
  have read (e : Leaf) (mem : e ∈ entries) :
      index.id e = s.slot owner ∧ s.k owner = e.commitment := by
    obtain ⟨member, select⟩ := List.mem_filter.mp mem
    have parts : index.id e ≠ FreezeInventory.installedId installed ∧ index.owner e = owner := by
      simpa [ordinary] using select
    have key := slots.backlink e member parts.1
    rw [parts.2] at key
    obtain ⟨id, bind, _, retired, positive, k⟩ := roots.position member
    have nz : e.id ≠ 0 := by
      intro zero
      rw [← k, zero, roots.zeroWord] at positive
      omega
    refine ⟨key.symm, ?_⟩
    simp [Storage.k, key, id, Storage.accountOf, slots.node, bind, nz,
      (slots.leaf e.id).1, (slots.leaf e.id).2, retired, k]
  have distinct : (entries.map index.id).Nodup :=
    (List.filter_sublist.map index.id).nodup roots.distinct_positions
  cases shape : entries with
  | nil =>
    suffices s.k owner = 0 by simpa [shape, weight]
    by_contra! nonzero
    obtain ⟨e, mem, special, same, _⟩ := slots.reachable owner (Nat.pos_of_ne_zero nonzero)
    have found : e ∈ entries := List.mem_filter.mpr ⟨mem, by simp [ordinary, special, same]⟩
    simp [shape] at found
  | cons e rest =>
    have head := read e (by simp [shape])
    have empty : rest = [] := by
      cases rest with
      | nil => rfl
      | cons f tail =>
        have next := read f (by simp [shape])
        simp [shape, head.1, next.1] at distinct
    simp [empty, weight, head.2]

/-- Successful ordinary export and the coordinator's committed import of
the same position for the same caller. -/
structure ChoiceCall (s : Storage) where
  owner : Nat
  outcome : Nat
  adapter : Nat
  pending : Nat
  frozen : Bool
  exported : Bool
  recorded : Bool
  claimCommitment : Nat
  settledSlot : Nat
  returned : Account
  frozenOk : frozen = true
  freshExport : exported = false
  pendingOk : pending = 0
  ordinaryOwner : owner ≠ adapter
  freshChoice : recorded = false
  claimRead : s.slot owner ≠ 0 →
    claimCommitment = (s.accountOf (s.slot owner)).commitment
  settledRead : settledSlot =
    (if s.slot owner = 0 ∨ claimCommitment = 0 then 0 else s.slot owner)
  payloadRead : returned = (if settledSlot = 0 then {} else
    let p := s.accountOf settledSlot
    { p with batch := if p.batch = 0 then 0 else if p.batch = s.currentBatch then 1 else 2 })
  coordinatorRep : returned.rep ≠ 0
  importCommitment : returned.commitment ≠ 0

def ChoiceCall.read {s : Storage} (call : ChoiceCall s) : ExportRead :=
  ⟨⟨call.owner, call.outcome, call.returned.rep, call.returned.commitment⟩,
    call.pending, call.owner == call.adapter, call.recorded⟩

theorem settled_key {s : Storage} (call : ChoiceCall s) : call.settledSlot = s.key call.owner := by
  rw [call.settledRead, Storage.key]
  by_cases missing : s.slot call.owner = 0
  · simp [missing]
  · simp [missing, call.claimRead missing]

theorem returned_position {s : Storage} (call : ChoiceCall s) :
    call.returned = s.choicePosition call.owner := by
  rw [call.payloadRead, settled_key]
  rfl

/-- The selected auction's registration history and the ledger's claimed
bits at the export guard. Losing bids also appear in this history. -/
structure Pending {s : Storage} (call : ChoiceCall s) (pieces : List Liability)
    (delivered : List Nat) where
  registrations : List (Nat × Nat)
  claimed : Nat → Bool
  count : (registrations.filter (fun (bid, owner) => owner == call.owner && !claimed bid)).length =
    call.pending
  registered : ∀ p ∈ pieces, p.owner = call.owner → ∀ bid, p.bid = some bid →
    (bid, p.owner) ∈ registrations
  deliveredIfClaimed : ∀ p ∈ pieces, p.owner = call.owner → ∀ bid, p.bid = some bid →
    claimed bid = true → bid ∈ delivered

private theorem valid_read {s : Storage} (call : ChoiceCall s) {pieces : List Liability} {delivered : List Nat}
    (pending : Pending call pieces delivered)
    (related : s.k call.owner = live pieces delivered call.owner) :
    Journal.validExport pieces delivered call.read := by
  have empty := List.length_eq_zero_iff.mp (pending.count.trans call.pendingOk)
  have landedAll : ∀ p ∈ owned call.owner pieces, landed delivered p = true := by
    intro p member
    have ⟨mem, same⟩ := List.mem_filter.mp member
    cases ident : p.bid with
    | none => simp [landed, ident]
    | some bid =>
      have owner := beq_iff_eq.mp same
      have claimed : pending.claimed bid = true := by
        cases hit : pending.claimed bid
        · have outstanding : (bid, p.owner) ∈ pending.registrations.filter
              (fun (bid, owner) => owner == call.owner && !pending.claimed bid) := List.mem_filter.mpr
            ⟨pending.registered p mem owner bid ident, by simp [owner, hit]⟩
          rw [empty] at outstanding
          contradiction
        · rfl
      simpa [landed, ident] using pending.deliveredIfClaimed p mem owner bid ident claimed
  have noPending : (owned call.owner pieces).filter (fun p => !landed delivered p) = [] :=
    List.filter_eq_nil_iff.mpr (fun p mem => by simp [landedAll p mem])
  refine ⟨call.pendingOk, by simp [ChoiceCall.read, call.ordinaryOwner], call.freshChoice,
    Nat.pos_of_ne_zero call.coordinatorRep, Nat.pos_of_ne_zero call.importCommitment, ?_, ?_⟩
  · change call.returned.commitment = live pieces delivered call.owner
    rw [returned_position, choice_commitment, related]
  · simpa only [ChoiceCall.read, noPending, List.length_nil] using Nat.zero_le call.pending

theorem other_inventory (pieces : List Liability) (owner other : Nat) (different : other ≠ owner) :
    owned other (unchosen owner pieces) = owned other pieces := by
  rw [owned, unchosen, List.filter_filter, owned]
  apply List.filter_congr
  intro p _
  by_cases same : p.owner = other
  · simp [same, different]
  · simp [same]

def Storage.deliveryPosition (s : Storage) (id : Nat) : Delivery.PositionRead :=
  if s.node id = 0 then ⟨0, 0, false, false⟩ else s.leaf (s.node id)

structure Move (before after : Storage) (win : Win) : Prop where
  slot : (win.reads.accounts win.piece.owner).positionId = before.slot win.piece.owner
  leaf : win.position (before.slot win.piece.owner) = before.deliveryPosition (before.slot win.piece.owner)
  write : after.k win.piece.owner =
    (Delivery.winBacking win.reads win.receipt win.backing win.position).ownerCommitment
  frame : ∀ other, other ≠ win.piece.owner → after.k other = before.k other

private theorem Move.settled {before after : Storage} {win : Win} (move : Move before after win) :
    (Delivery.settleBacking win.backing (win.reads.accounts win.piece.owner).positionId
      (win.position (win.reads.accounts win.piece.owner).positionId)).ownerCommitment =
        before.k win.piece.owner := by
  rw [move.slot, move.leaf]
  by_cases absent : before.slot win.piece.owner = 0
  · simp [Delivery.settleBacking, Storage.k, absent]
  · by_cases node : before.node (before.slot win.piece.owner) = 0 <;>
      simp [Delivery.settleBacking, Storage.k, Storage.deliveryPosition, Storage.accountOf, absent, node]

/-- A trace of local readbacks. No constructor assumes a sum over an owner's
inventory. Chosen owners are removed logically because export leaves their
physical index positions in place. -/
inductive Execution : Storage → List Nat → List Liability → List Nat → List Entry → List Liability → Prop
  | done {s chosen pieces delivered} : Execution s chosen pieces delivered [] pieces
  | move {before after chosen pieces delivered rest remainder time} (win : Win)
      (readback : Move before after win) (unexported : win.piece.owner ∉ chosen)
      (member : win.piece ∈ pieces) (fresh : win.bid ∉ delivered)
      (tail : Execution after chosen pieces (win.bid :: delivered) rest remainder) :
      Execution before chosen pieces delivered (⟨time, .materialize win⟩ :: rest) remainder
  | choose {before after chosen pieces delivered rest remainder time} (call : ChoiceCall before)
      (pending : Pending call pieces delivered) (unexported : call.owner ∉ chosen)
      (frame : ∀ other, other ≠ call.owner → after.k other = before.k other)
      (tail : Execution after (call.owner :: chosen) (unchosen call.owner pieces) delivered rest remainder) :
      Execution before chosen pieces delivered (⟨time, .choose call.read⟩ :: rest) remainder
  | frame {before after chosen pieces delivered rest remainder} (entry : Entry)
      (kind : match entry.action with | .materialize _ | .choose _ => False | _ => True)
      (frame : ∀ owner, after.k owner = before.k owner)
      (tail : Execution after chosen pieces delivered rest remainder) :
      Execution before chosen pieces delivered (entry :: rest) remainder

private theorem Execution.refine {s chosen pieces delivered entries remainder}
    (execution : Execution s chosen pieces delivered entries remainder)
    (ids : (pieces.filterMap Liability.bid).Nodup)
    (related : ∀ owner, owner ∉ chosen → s.k owner = live pieces delivered owner) :
    InventoryRun pieces delivered entries remainder := by
  induction execution with
  | done => exact .done
  | @move before after chosen pieces delivered rest remainder time win move unexported member fresh tail ih =>
    have settled := move.settled.trans (related _ unexported)
    apply InventoryRun.materialize win member fresh settled
    apply ih ids
    intro owner unchosen
    by_cases same : owner = win.piece.owner
    · subst owner
      exact move.write.trans (Journal.materialization_frame win pieces delivered ids member fresh settled)
    · rw [move.frame owner same, related owner unchosen, Journal.live_move ids member rfl fresh owner,
        ite_eq_right (Ne.symm same), Nat.add_zero]
  | choose call pending fresh frame tail ih =>
    apply InventoryRun.choose call.read (valid_read call pending (related _ fresh))
    apply ih ((List.filter_sublist.filterMap Liability.bid).nodup ids)
    intro other unseen
    have different : other ≠ call.owner := fun eq => unseen (by simp [eq])
    have prior : other ∉ _ := fun mem => unseen (List.mem_cons_of_mem _ mem)
    rw [frame other different, related other prior, live, live, other_inventory _ _ _ different]
  | frame entry kind frames tail ih =>
    exact .frame entry kind (ih ids (fun owner still => (frames owner).trans (related owner still)))

theorem from_freeze {index : Index} (roots : Roots index) {installed : Option Install} {wins : List Lot}
    (cohort : FreezeInventory.CohortRead index installed wins) (cash : Nat) {s : Storage}
    (slots : FreezeSlots roots (FreezeInventory.installedId installed) s)
    {entries : List Entry} {remainder : List Liability}
    (execution : Execution s [] (FreezeInventory.cut roots installed wins cash).inventory.pieces [] entries remainder) :
    InventoryRun (FreezeInventory.cut roots installed wins cash).inventory.pieces [] entries remainder :=
  execution.refine (FreezeInventory.cut_represented roots cohort cash).2.2.2
    (fun owner _ => freeze_owner roots installed wins cash slots owner)

theorem coordinator_event {s : Storage} (call : ChoiceCall s) (source time : Nat) :
    (Entry.mk time (.choose call.read)).slots source =
      .choose source ⟨call.owner, call.outcome, (s.choicePosition call.owner).rep,
        (s.accountOf call.settledSlot).commitment⟩ := by
  have nonzero : call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, zero])
  simp [Entry.slots, ChoiceCall.read, call.payloadRead, nonzero, Storage.choicePosition,
    ← settled_key call]

theorem coordinator_counters {s : Storage} (call : ChoiceCall s) (source time : Nat)
    (key : Inv11.ChildSlots.Key) (seals : Nat → Inv11.GrossShare.Seal)
    (storage : Inv11.ChildSlots.Storage) :
    let child := key ⟨source, call.outcome⟩
    let next := Inv11.ChildSlots.step key seals storage ((Entry.mk time (.choose call.read)).slots source)
    (next.counters child).backing = (storage.counters child).backing + (s.choicePosition call.owner).rep ∧
    (next.counters child).commitment =
      (storage.counters child).commitment + (s.accountOf call.settledSlot).commitment := by
  rw [coordinator_event]
  simp [Inv11.ChildSlots.step, Inv11.ChildSlots.allocate, Inv11.ChildSlots.write, Inv12.addChoice]

#print axioms coordinator_counters
#print axioms choice_commitment
#print axioms freeze_owner
#print axioms settled_key
#print axioms returned_position
#print axioms other_inventory
#print axioms from_freeze
#print axioms coordinator_event

end Inv12.ExportInventory
