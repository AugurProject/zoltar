import ClaimSettlement

namespace Inv59ClaimSettlement.Examples

open Inv59Installation Inv59EntryReads Inv59.Payout Inv59ServiceWrites
open Inv22.IndexFees (Tree)

private def setup : Setup :=
  ⟨1, 0, 20, 33, 21, 22, 34, 23, 24, 25, 2, 3, 26, 27, 28, 29, 30⟩
private def origin : CapitalCreation := ⟨4, 5, 31⟩
private def child : CapitalCreation := ⟨6, 7, 32⟩
private def childEndpoints := expectedEndpoints setup child
private def originEndpoints := expectedEndpoints setup origin
private def cut : Checkpoint := ⟨1, 4, 5, 6⟩

private def history : CreationHistory :=
  ⟨⟨1, 2, 3, 0, 1⟩, cut, setup, ⟨0, 3⟩, origin, child, fun _ => none,
    replay setup ⟨0, 3⟩ ⟨⟨⟨1, 33⟩, ⟨0, 3⟩⟩, 1⟩ origin child (fun _ => none)⟩

private def snapshot : RuntimeSnapshot where
  deployment := history.deployment
  checkpoint := cut
  code address :=
    if address = 20 then some compiledWeth
    else if address = 4 then some (ledgerRuntime setup 0 origin)
    else if address = 5 then some (indexRuntime setup origin)
    else if address = 6 then some (ledgerRuntime setup 1 child)
    else if address = 7 then some (indexRuntime setup child)
    else some "01"

private def opening (retired claimed : Bool) (id : Word) (caller : Address := 6) (weth : Word := 13) : Opening where
  frame :=
    ⟨cut, 6, caller, 9, (fun
      | .reportOwner 6 => 8
      | .ownerPosition 6 8 => id
      | .ownerPosition 6 16 => 2
      | .ownerFees 6 8 => 2
      | .ownerFees 4 8 => 99
      | .assigned 2 4 => 20
      | _ => 0),
      ⟨fun index position => if index = 7 ∧ (position = 1 ∨ position = 2) then ⟨position % 2^256, Nat.mod_lt _ (by decide)⟩ else 0,
        fun index node =>
          if index = 5 then 99
          else if index = 7 ∧ node = 1 then (if retired then 8 else 2) else 0⟩,
      (fun token account => if token = 20 ∧ account = 3 then weth else 0)⟩
  free := fun _ _ => 3
  cash := fun _ => ⟨10, 7⟩
  adapter := fun _ => 15
  leaves := fun index id =>
    if index = 7 ∧ id = 1 then ⟨1, 8, 7, 1, 5, retired, claimed, if retired then 8 else 2, 0, 0⟩
    else if index = 7 ∧ id = 2 then ⟨2, 16, 16, 2, 6, false, false, 0, 0, 0⟩
    else ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩
  roots := fun index root => if index = 7 ∧ root = (if retired then 2 else 3) then
    some (if retired then .leaf 2 2 0 else .branch (.leaf 1 1 2) (.leaf 2 2 0) 3)
    else none
  rootOf := fun _ node => if retired && node == 1 then 1 else if retired then 2 else 3
  detached := fun index node =>
    if retired ∧ index = 7 ∧ node = 1 then some (1, 8) else none

private def allocations (root : Nat) : Option CheckpointCalls :=
  some ⟨0, ⟨0, []⟩, 13, ⟨0, [⟨root, [], 13⟩]⟩,
    1, 2, ⟨0, [⟨root, [], 3⟩]⟩⟩

private def calls := allocations 2
private def liveCalls : Option CheckpointCalls :=
  some ⟨0, ⟨0, []⟩, 14, ⟨0, [⟨3, [], 14⟩]⟩, 1, 1, ⟨0, [⟨3, [], 2⟩]⟩⟩

-- A first insertion takes the empty-root return. The second leaf is
-- allocated before the branch that connects the two leaves.
theorem initial_allocation :
    let firstPosition := 0 + 1
    let firstNode := 0 + 1
    let secondPosition := firstPosition + 1
    let secondNode := firstNode + 1
    let branch := secondNode + 1
    let o := opening false false 1
    (o.frame.indices.positionNode 7 firstPosition).val = firstNode ∧
    (o.frame.indices.positionNode 7 secondPosition).val = secondNode ∧
    (o.leaves 7 secondPosition).node = secondNode ∧
    (o.leaves 7 secondPosition).commitment = 2 ∧
    o.rootOf 7 firstNode = branch ∧
    o.roots 7 branch = some (.branch (.leaf firstNode 1 2) (.leaf (o.leaves 7 secondPosition).node (o.leaves 7 secondPosition).commitment 0) 3) :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

private def summary (p : Prefix) : Nat × Nat × Nat × Nat × Bool × Nat :=
  (p.settled.account.id, p.settled.account.fees, p.settled.account.free,
    p.settled.cash.retired, p.settled.leaf.claimed, p.settled.leaf.fees)

theorem branches :
    (prepare (opening true false 1) childEndpoints calls).map summary =
      some (0, 10, 10, 0, true, 0) ∧
    (prepare (opening false false 1) childEndpoints liveCalls).map summary =
      some (1, 10, 3, 7, false, 0) ∧
    (prepare (opening true false 0) childEndpoints calls).map summary =
      some (0, 2, 3, 7, false, 0) ∧
    (prepare (opening true false 1 10) childEndpoints calls).map summary =
      some (0, 0, 3, 7, false, 0) := ⟨rfl, rfl, rfl, rfl⟩

-- Synthetic: the claimed flag is set while the owner pointer still names the leaf.
theorem synthetic_already_claimed :
    (prepare (opening true true 1) childEndpoints calls).map summary =
      some (0, 10, 3, 7, true, 0) := rfl

theorem rejected_settlement :
    prepare {opening true false 1 with cash := fun _ => ⟨10, 6⟩} childEndpoints calls = none ∧
    prepare {opening true false 1 with adapter := fun _ => 8} childEndpoints calls = none ∧
    prepare (opening true false 3) childEndpoints calls = none ∧
    prepare (opening true false 1) originEndpoints calls = none := by decide

private def retired := opening true false 1

private theorem installed : Installed setup history.args origin child history.before history.observed :=
  ⟨rfl, by decide, rfl, by decide, by decide, by decide, rfl⟩

private theorem addressed (weth : Word) :
    ChildClaimAt history snapshot (fun _ => "01") (opening true false 1 6 weth).frame := by
  refine ⟨⟨rfl, rfl, rfl, rfl, rfl, ?_, rfl, rfl, rfl, rfl, rfl⟩, rfl⟩
  intro address member
  simp [history, setup, moduleAddresses] at member
  rcases member with h | h | h | h | h | h | h | h | h | h | h | h | h | h | h <;>
    subst address <;> decide

private def prefixFor (o : Opening) (allocation := calls) : Prefix :=
  (prepare o childEndpoints allocation).getD ⟨o.frame, ⟨⟨0, 0, 0⟩, ⟨0, 0⟩,
    ⟨0, 0, 0, 0, 0, false, false, 0, 0, 0⟩⟩⟩

private def retiredPrefix := prefixFor retired
private def live := opening false false 1
private def livePrefix := prefixFor live liveCalls

theorem live_touch_application :
    (livePrefix.reads.indices.leafFees 7 1).val = 8 ∧
    (livePrefix.reads.indices.leafFees 7 2).val = 13 := by
  let root : Tree := .branch (.leaf 1 1 2) (.leaf 2 2 0) 19
  let accounting := (checkpoint childEndpoints live liveCalls).getD
    ⟨live.frame.words, live.roots 7⟩
  have sameFee := prepared_touch_word (a := accounting)
    (path := [false]) (before := root)
    (after := .branch (.leaf 1 1 8) (.leaf 2 2 13) 0) (stored := 8)
    (o := live) (e := childEndpoints) (calls := liveCalls) (p := livePrefix)
    rfl rfl (by decide) rfl rfl rfl
  exact ⟨sameFee, rfl⟩

theorem detached_touch_application :
    (retiredPrefix.reads.indices.leafFees 7 1).val = 8 ∧
    (retiredPrefix.reads.indices.leafFees 7 2).val = 16 := by
  let singleton : Tree := .leaf 1 1 8
  let accounting := (checkpoint childEndpoints retired calls).getD
    ⟨retired.frame.words, retired.roots 7⟩
  have sameFee := prepared_touch_word (a := accounting)
    (path := []) (before := singleton) (after := singleton) (stored := 8)
    (o := retired) (e := childEndpoints) (calls := calls) (p := retiredPrefix)
    rfl rfl (by decide) rfl rfl rfl
  exact ⟨sameFee, rfl⟩

private def committedSummary (out : Readout × CommittedSettlement) :=
  let (r, c) := out
  let q := c.delivery.queues
  (r.amount, c.delivery.trace.map (fun (payment : Payment) => (payment.sender, payment.recipient, payment.amount)),
    q.positionOf (6, 8), q.owners (6, 8), q.leafFees (6, 1), q.leafFees (6, 2),
    q.owners (4, 8), q.leafFees (4, 1), q.capital 4, c.delivery.balances 9,
    c.free 6 8, (c.cash 6).free, (c.cash 6).retired, c.claimed 7 1)

theorem public_application :
    (committedClaim history retired retiredPrefix).map committedSummary =
      some (10, [(3, 2, 13), (2, 6, 13), (6, 9, 10)], 0, 0, 0, 16, 99, 99, 20, 10,
        10, 17, 0, true) := by
  have applied := installed_claim installed (addressed 13) (calls := calls) (p := retiredPrefix)
    rfl (by decide)
  exact congrArg (Option.map committedSummary) applied

theorem failed_delivery_application :
    let unfunded := opening true false 1 6 12
    committedClaim history unfunded (prefixFor unfunded) = none := by
  dsimp only
  exact installed_claim installed (addressed 12) (calls := calls)
    (p := prefixFor (opening true false 1 6 12)) rfl (by decide)

#print axioms initial_allocation
#print axioms branches
#print axioms rejected_settlement
#print axioms installed
#print axioms addressed
#print axioms synthetic_already_claimed
#print axioms live_touch_application
#print axioms detached_touch_application
#print axioms public_application
#print axioms failed_delivery_application

end Inv59ClaimSettlement.Examples
