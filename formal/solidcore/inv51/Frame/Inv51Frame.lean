import Inv51History

namespace Inv51.Frame

/-- Storage fields read by the tree projection. -/
inductive TreeField where
  /-- The bid counter. -/
  | bidCount
  /-- The root ID. -/
  | root
  /-- Lots of a bid. -/
  | bidLots
  /-- Minimum price of a bid. -/
  | bidPrice
  /-- Left link of a node. -/
  | left
  /-- Right link of a node. -/
  | right
  /-- Cached height of a node. -/
  | height
  /-- Cached subtree lots of a node. -/
  | subtreeLots
  deriving DecidableEq

/-- Logical cells. An index is a mapping key, or zero for a scalar.
    Physical storage must implement this separation for the theorem to apply. -/
inductive Cell where
  /-- A tree field at a mapping key, or at zero for a scalar. -/
  | tree (field : TreeField) (index : Nat)
  /-- A cell outside the tree projection. -/
  | other (index : Nat)
  deriving DecidableEq

/-- Engine storage over logical cells. -/
abbrev Storage := Cell → Nat
/-- The tree fields of storage. -/
abbrev TreeCells := TreeField → Nat → Nat

/-- Restricts storage to the tree fields. -/
def project (storage : Storage) : TreeCells :=
  fun field index => storage (.tree field index)

/-- A finite call trace on one engine's logical storage. Other accounts are
    abstracted away, but an ordinary call can run any number of child effects
    on this engine. An insertion stands for the entire insertion path. -/
inductive Effect where
  /-- No storage effect. -/
  | none
  /-- A store outside the tree projection. -/
  | writeOther (index value : Nat)
  /-- A complete insertion path, as an arbitrary storage update. -/
  | insertion (update : Storage → Storage)
  /-- Runs `first`, then `second`. -/
  | seq (first second : Effect)
  /-- A call frame whose effects are kept only on success. -/
  | call (success : Bool) (body : Effect)

/-- Storage after an effect, discarding the effects of failed calls. -/
def execute : Effect → Storage → Storage
  | .none, before => before
  | .writeOther index value, before =>
    fun cell => if cell = .other index then value else before cell
  | .insertion update, before => update before
  | .seq first second, before => execute second (execute first before)
  | .call success body, before =>
    if success then execute body before else before

/-- The source audit rules out a tree writer in each retained segment.
    A failed child can have an arbitrary attempted body, including committed
    grandchildren, because the whole child subtree rolls back. -/
inductive Neutral : Effect → Prop where
  /-- The empty effect is neutral. -/
  | none : Neutral .none
  /-- A store outside the projection is neutral. -/
  | writeOther (index value : Nat) : Neutral (.writeOther index value)
  /-- A sequence of neutral effects is neutral. -/
  | seq {first second} : Neutral first → Neutral second → Neutral (.seq first second)
  /-- A successful call with a neutral body is neutral. -/
  | success {body} : Neutral body → Neutral (.call true body)
  /-- A failed call is neutral whatever its body attempted. -/
  | failure (body) : Neutral (.call false body)

theorem committed_frame {body : Effect} (neutral : Neutral body) (before : Storage) :
    project (execute body before) = project before := by
  induction neutral generalizing before with
  | none => rfl
  | writeOther index value =>
    funext field key
    simp [project, execute]
  | seq _ _ first second => exact (second _).trans (first before)
  | success _ ih => exact ih before
  | failure _ => rfl

theorem reverted_frame (attempt : Effect) (before : Storage) :
    execute (.call false attempt) before = before :=
  rfl

/-- Any decoder that depends only on the projected fields, including the
    counter, carries equality into the existing decoded history model. -/
theorem reachable_after_frame (decode : TreeCells → Auction) {body : Effect}
    (neutral : Neutral body) {before : Storage} (previous : Reachable (decode (project before))) :
    Reachable (decode (project (execute body before))) := by
  rw [committed_frame neutral]
  exact previous

end Inv51.Frame

#print axioms Inv51.Frame.committed_frame
#print axioms Inv51.Frame.reverted_frame
#print axioms Inv51.Frame.reachable_after_frame
