import Inv08MainPublicReleasePhases
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

theorem currentTime (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (tm : Nat)
    (current : tm ≤ EnvWord.blockTimestamp.eval c) (word : EnvWord.blockTimestamp.eval c < Inv32Division.R)
    (found : r.lookupLocal? "until"=some (.word tm)) :
    validTime.value.eval (n+1) t c r=pure (.normal r) := by
  have timeWord := lt_of_le_of_lt current word
  have lhs := ReleaseQuote.readClean (localReads c r _ _ found) timeWord
  have env : Inv40.Reads c r (.env .blockTimestamp) (EnvWord.blockTimestamp.eval c) := by
    intro fuel enough
    cases fuel with
    | zero => change 1≤0 at enough; omega
    | succ n => simp [Expr.evalFuel]
  have rhs := ReleaseQuote.readClean env word
  have op : BinaryOp.apply c.checked .le (.word tm) (.word (EnvWord.blockTimestamp.eval c)) = .ok (.word 1) := by
    simpa [current] using! Inv32WideGuards.leWord _ _ timeWord word
  exact Inv32QuoteGuard.requireEval _ _ _ _ _ true "Future fee checkpoint"
    (ReleaseQuote.binary lhs rhs .le (by intro h; cases h) (by intro h; cases h) op _ (Nat.le_succ _))

end Inv08.MainPublicRelease
