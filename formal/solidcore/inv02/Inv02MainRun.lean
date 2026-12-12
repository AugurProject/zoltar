import Inv02MainWrappers

open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32QuoteExpr

namespace Inv02.Main

/-- The guarded inverse invokes the current backing helper with the argument order
    `rep, multiplier, commitment`; both intermediate floors remain in the callee. -/
theorem inverse_run (n : Nat) (t : FunctionTable) (prod : Inv32Internal.ProductLinked t)
    (floor : Inv32FloorCall.FloorLinked t) (backed : BackedLinked t)
    (c : Context) (r : Runtime) (rep k m : Nat)
    (hr : rep < R) (hk : k < R) (hm : m < R) (kp : 0 < k) (mp : 0 < m)
    (hb : rep * 10000 / m < R) (hp : price rep k m < R) :
    Stmt.eval (n+22) t c (Getter.frame r rep k m) inverseBody =
      pure (.returned (Getter.frame r rep k m) [.word (price rep k m)]) := by
  apply wrapper_run (n+17) t c r rep k m (price rep k m) hr hk hm kp hp
    true backedRet backedKey (w "rep").core (w "multiplier").core (w "commitment").core
    rep m k (by decide)
  · exact ⟨Inv32Guards.clean _ _ _ _ _ hr (Inv32Guards.readWord _ _ _ _ _ rfl),
      Inv32Guards.clean _ _ _ _ _ hm (Inv32Guards.readWord _ _ _ _ _ rfl),
      Inv32Guards.clean _ _ _ _ _ hk (Inv32Guards.readWord _ _ _ _ _ rfl)⟩
  · obtain ⟨fn, found, params, returns, body⟩ := backed
    apply call3 (n+17) t c _ backedKey fn backedRet "rep" "multiplier" "divisor"
      rep m k (price rep k m) found params returns rfl rfl rfl
    rw [body]
    exact backed_run n t prod floor {c with checked := true} _ rep m k hr hm hk mp kp hb hp

/-- The inspection harness delegates to the current free inverse helper. -/
theorem harness_run (n : Nat) (t : FunctionTable) (prod : Inv32Internal.ProductLinked t)
    (floor : Inv32FloorCall.FloorLinked t) (backed : BackedLinked t) (inverse : InverseLinked t)
    (c : Context) (r : Runtime) (rep k m : Nat)
    (hr : rep < R) (hk : k < R) (hm : m < R) (kp : 0 < k) (mp : 0 < m)
    (hb : rep * 10000 / m < R) (hp : price rep k m < R) :
    Stmt.eval (n+27) t c (Getter.frame r rep k m) harnessBody =
      pure (.returned (Getter.frame r rep k m) [.word (price rep k m)]) := by
  apply wrapper_run (n+22) t c r rep k m (price rep k m) hr hk hm kp hp
    false inverseRet inverseKey (w "rep").core (w "commitment").core (w "multiplier").core
    rep k m (by decide)
  · exact ⟨Inv32Guards.clean _ _ _ _ _ hr (Inv32Guards.readWord _ _ _ _ _ rfl),
      Inv32Guards.clean _ _ _ _ _ hk (Inv32Guards.readWord _ _ _ _ _ rfl),
      Inv32Guards.clean _ _ _ _ _ hm (Inv32Guards.readWord _ _ _ _ _ rfl)⟩
  · obtain ⟨fn, found, params, returns, body⟩ := inverse
    apply call3 (n+22) t c _ inverseKey fn inverseRet "rep" "commitment" "multiplier"
      rep k m (price rep k m) found params returns rfl rfl rfl
    rw [body]
    exact inverse_run n t prod floor backed {c with checked := true} _ rep k m hr hk hm kp mp hb hp

end Inv02.Main
