import Trading38AuthWorld
open SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
theorem logPreservesTransient (c : Context) (r after : Runtime) (name : String) (vs : List Value)
    (ok : r.emitEvent c name vs = .ok after) : after.state.transient = r.state.transient := by
  unfold Runtime.emitEvent at ok
  dsimp only at ok
  split at ok
  · injection ok with h; subst after; rfl
  · contradiction
end Trading38.Auth
