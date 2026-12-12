import Inv16PrepareHistory

set_option warningAsError true

namespace Inv16FreshRoot.PrepareHistory.Examples

open Getter QuestionMap SetterStorage
open CoordinatorStorage (childKey publicRead readRoot rootSlot)
open Inv16Coordinator (raw)

private def yes : Lineage.Outcome := ⟨1, by decide⟩
private def no : Lineage.Outcome := ⟨2, by decide⟩

/-- At the fresh cut the setup has already set the packed prepared byte. -/
private def setup (storage : Storage) (child : AlreadyFixed.Universe) : Storage :=
  writeWord storage (rootSlot child, storage (rootSlot child) ||| 1)

private def multiLevel : Bool := Id.run do
  let a := childKey 0 (raw Lineage.invalid)
  let sibling := childKey 0 (raw yes)
  let b := childKey a (raw yes)
  let c := childKey b (raw yes)
  let d := childKey c (raw no)
  let some (s₁, w₁) := runTail (setup zeroStore a) State.empty 0 42 Lineage.invalid
    | return false
  let some (s₂, w₂) := runTail (setup w₁ sibling) s₁ 0 42 yes
    | return false
  let some (s₃, w₃) := runTail (setup w₂ b) s₂ a 43 yes
    | return false
  let some (s₄, w₄) := runTail (setup w₃ c) s₃ b 44 yes
    | return false
  let some (s₅, w₅) := runTail (setup w₄ d) s₄ c 42 no
    | return false
  let some (reused, w₆) := runReuse w₅ c (raw no)
    | return false
  return reused == d && prepared w₆ d &&
    s₄.tree.lastId == 7 && s₅.tree.lastId == s₄.tree.lastId &&
    readRoot w₆ d == readRoot w₄ c &&
    publicRead w₆ d 42 == some (true, 0) &&
    publicRead w₆ d 43 == some (true, 1) &&
    publicRead w₆ d 44 == some (true, 1) &&
    publicRead w₆ b 44 == some (false, 0) &&
    publicRead w₆ sibling 42 == some (true, 1) &&
    publicRead w₆ sibling 43 == some (false, 0) &&
    publicRead w₆ a 42 == some (true, 0) &&
    (runReuse zeroStore 0 (raw yes)).isNone

#guard multiLevel

end Inv16FreshRoot.PrepareHistory.Examples
