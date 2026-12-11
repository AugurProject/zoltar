import Trading38PrimitiveEffects
import Trading38ContextHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual token-call segments and current private mint/burn wrappers. Pair entrypoint
    and foreign-call/callback correspondence remain separate obligations. -/
inductive LiquidityHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (N : Nat → Prop) (self : Nat) :
    State → Balances → Allowances → State → Balances → Allowances → Prop where
  | refl (s : State) (b : Balances) (a : Allowances) : LiquidityHistory A P N self s b a s b a
  | token {initial s post : State} {start b final : Balances} {initialAuth a finalAuth : Allowances}
      (history : LiquidityHistory A P N self initial start initialAuth s b a)
      (calls : ContextHistory A P N self s b a post final finalAuth) :
      LiquidityHistory A P N self initial start initialAuth post final finalAuth
  | mint {initial : State} {r post : Runtime} {start b : Balances} {initialAuth a : Allowances}
      (history : LiquidityHistory A P N self initial start initialAuth r.state b a)
      (n : Nat) (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (dst amount : Nat) (x z : String) (X : r.lookupLocal? x=some (.word dst))
      (Z : r.lookupLocal? z=some (.word amount)) (addressFit : dst<2^160) (valueFit : amount<R) (seen : A dst)
      (run : Source.Stmt.eval (n+13) pairModel.core.table c r
        (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal post)) :
      LiquidityHistory A P N self initial start initialAuth post.state (Trading38.mint dst amount b) a
  | burn {initial : State} {r post : Runtime} {start b : Balances} {initialAuth a : Allowances}
      (history : LiquidityHistory A P N self initial start initialAuth r.state b a)
      (n : Nat) (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (src amount : Nat) (x z : String) (X : r.lookupLocal? x=some (.word src))
      (Z : r.lookupLocal? z=some (.word amount)) (addressFit : src<2^160) (valueFit : amount<R)
      (ordinary : src≠lock) (seen : A src)
      (run : Source.Stmt.eval (n+13) pairModel.core.table c r
        (.internalCall [] (Motion.key .burn) (Motion.exprs .burn x x z))=pure (.normal post)) :
      LiquidityHistory A P N self initial start initialAuth post.state (Trading38.burn src amount b) a

theorem LiquidityHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : LiquidityHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial) :
    Books A post final ∧ Allowance.AllowanceBooks P post finalAuth ∧ Calls recipient scale final finalAuth ∧ Auth.TwinWf post := by
  induction history with
  | refl => exact ⟨before,readback,calls,wellFormed⟩
  | token history segment ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    exact segment.preserves recipient scale enough scaleFit lpSep allowSep apart nonceApart lp allow prior wf
  | mint history n c ctx _ dst amount x z X Z addressFit valueFit seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bound : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨nz,fits,afterLP,afterAllow,afterWf⟩ := actualMintPreserves n c _ _ A P _ _ dst amount x z X Z
      addressFit valueFit ctx.layout lpSep seen lp allow apart bound wf run
    exact ⟨afterLP,afterAllow,.mint prior dst amount nz fits,afterWf⟩
  | burn history n c ctx _ src amount x z X Z addressFit valueFit ordinary seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bound : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨nz,canPay,afterLP,afterAllow,afterWf⟩ := actualBurnPreserves n c _ _ A P _ _ src amount x z X Z
      addressFit valueFit ctx.layout lpSep seen lp allow apart bound wf run
    exact ⟨afterLP,afterAllow,.burn prior src amount nz ordinary canPay,afterWf⟩
end Trading38
