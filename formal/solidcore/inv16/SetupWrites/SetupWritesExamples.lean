import Inv16SetupWrites

set_option warningAsError true

namespace Inv16FreshRoot.SetupWrites.Examples

open Getter QuestionMap SetterStorage PrepareHistory
open CoordinatorStorage (childKey publicRead readRoot rootSlot)

private def call : CallSite := ⟨1, 2, 3, 10, 4⟩
private def request : Invocation := ⟨0, 0, childKey 0 0, rfl⟩
private def child := request.childReply
private def parentClock : Word := (1 <<< 96) + (100 <<< 48) + 20
private def neighbors : Word := (0xcd <<< 248) + (0x1234 <<< 24) + (1 <<< 16) + (1 <<< 8)
private def oldPacked : Word := neighbors + (9 <<< 184)
private def entry : Storage :=
  [(clockSlot 0, parentClock), (clockSlot child, (0xbe <<< 248) + (1 <<< 104)),
   (parentSlot child, (0xab <<< 248) + 17), (outcomeSlot child, 99),
   (rootSlot child, oldPacked)].foldl writeWord zeroStore

private def world (s : Storage) : World := fun a => if a = call.coordinator then s else zeroStore

/-- Identical numerical slot in the pool account. It has no effect on the
coordinator even though it overwrites the corresponding pool word. -/
private def poolWrites : List AccountWrite := [(call.pool, rootSlot child, 37)]

private def fresh : Bool := Id.run do
  let some cut := runSetup (world entry) call request 0 105 120 poolWrites
    | return false
  let some (out, final) := FirstFixExecution.prepare cut State.empty 0 (fun _ => 42) Lineage.invalid
    | return false
  return !prepared entry child && prepared cut child &&
    poolEffects (world entry) poolWrites call.pool (rootSlot child) == 37 &&
    cut (clockSlot child) == (0xbe <<< 248) + (1 <<< 96) + (120 <<< 48) + 25 &&
    cut (parentSlot child) == (0xab <<< 248) &&
    cut (outcomeSlot child) == 0 &&
    cut (rootSlot child) == oldPacked + 1 &&
    readRoot cut 0 == readRoot entry 0 &&
    out.cursor.root == 1 &&
    final (rootSlot child) == neighbors + (1 <<< 184) + 1 &&
    final (clockSlot child) == cut (clockSlot child) &&
    final (parentSlot child) == cut (parentSlot child) &&
    final (outcomeSlot child) == cut (outcomeSlot child) &&
    publicRead final child 42 == some (true, 0) &&
    (match runTail cut State.empty 0 42 Lineage.invalid with
    | some (s, storage) => s.tree.lastId == 1 && storage (rootSlot child) == final (rootSlot child)
    | none => false)

#guard fresh

/-- A descendant hits the inherited question at a nonzero parent root
and publishes that root over a different, nonzero previous child root. -/
private def inherited : Bool := Id.run do
  let some cut := runSetup (world entry) call request 0 105 120 poolWrites
    | return false
  let some (s, first) := runTail cut State.empty 0 42 Lineage.invalid
    | return false
  let next : Invocation := ⟨child, 1, childKey child 1, rfl⟩
  let pending := writeWord first (rootSlot next.childReply, oldPacked)
  let some nextCut := runSetup (world pending) call next 0 125 150 []
    | return false
  let some (t, final) := runTail nextCut s child 42 ⟨1, by decide⟩
    | return false
  return readRoot nextCut child == 1 && readRoot nextCut next.childReply == 9 &&
    readRoot final child == 1 && readRoot final next.childReply == 1 &&
    final (rootSlot next.childReply) == neighbors + (1 <<< 184) + 1 &&
    t.tree.lastId == s.tree.lastId && publicRead final next.childReply 42 == some (true, 0)

#guard inherited

/-- An already prepared child returns even when the fresh clock would
fail its deadline guard. The original packed word comes back unchanged. -/
private def early : Bool := Id.run do
  let previous := writeWord entry (rootSlot child, oldPacked + 1)
  let (selected, some returned) := enter (world previous) call request
    | return false
  return selected == child &&
    returned call.coordinator (rootSlot child) == oldPacked + 1 &&
    returned call.coordinator (clockSlot child) == previous (clockSlot child) &&
    returned call.pool (rootSlot child) == 0 &&
    (runSetup (world previous) call request 0 105 (1 <<< 48) poolWrites).isNone

#guard early

end Inv16FreshRoot.SetupWrites.Examples
