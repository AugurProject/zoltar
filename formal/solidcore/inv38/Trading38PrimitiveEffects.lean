import Trading38ActualMint
import Trading38ActualBurn
import Trading38PrimitiveAllowance
import Trading38PublicTransferWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

theorem actualMintPreserves (n : Nat) (c : Context) (r post : Runtime) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (dst amount : Nat) (x z : String)
    (X : r.lookupLocal? x=some (.word dst)) (Z : r.lookupLocal? z=some (.word amount))
    (addressFit : dst<2^160) (valueFit : amount<R) (layout : Layout c) (sep : Separation A) (seen : A dst)
    (before : Books A r.state b) (readback : Allowance.AllowanceBooks P r.state a)
    (apart : ∀ o sp,P o sp → Allowance.Separate A o sp)
    (totalFit : total b<R) (wellFormed : Auth.TwinWf r.state)
    (run : Source.Stmt.eval (n+13) pairModel.core.table c r
      (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal post)) :
    dst≠0 ∧ total b+amount<R ∧ Books A post.state (mint dst amount b) ∧
      Allowance.AllowanceBooks P post.state a ∧ Auth.TwinWf post.state := by
  obtain ⟨nz,fits,lp,_,stored,transient⟩ := actualWrappedMint n c r post A b dst amount x z X Z addressFit valueFit layout sep seen before totalFit run
  have allow := Allowance.mintedAllowanceBooks P r.state a dst amount nz readback
    (fun o sp included=>(apart o sp included).balances dst seen |>.symm)
    (fun o sp included=>(apart o sp included).issued.symm)
  have afterWf : Auth.TwinWf post.state := by
    constructor
    · rw [stored]
      exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ wellFormed.1)
    · rw [transient]
      exact wellFormed.2
  exact ⟨nz,fits,lp,Allowance.AllowanceBooks.ofStorageEq stored allow,afterWf⟩

theorem actualBurnPreserves (n : Nat) (c : Context) (r post : Runtime) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (src amount : Nat) (x z : String)
    (X : r.lookupLocal? x=some (.word src)) (Z : r.lookupLocal? z=some (.word amount))
    (addressFit : src<2^160) (valueFit : amount<R) (layout : Layout c) (sep : Separation A) (seen : A src)
    (before : Books A r.state b) (readback : Allowance.AllowanceBooks P r.state a)
    (apart : ∀ o sp,P o sp → Allowance.Separate A o sp)
    (totalFit : total b<R) (wellFormed : Auth.TwinWf r.state)
    (run : Source.Stmt.eval (n+13) pairModel.core.table c r
      (.internalCall [] (Motion.key .burn) (Motion.exprs .burn x x z))=pure (.normal post)) :
    src≠0 ∧ amount≤balance src b ∧ Books A post.state (burn src amount b) ∧
      Allowance.AllowanceBooks P post.state a ∧ Auth.TwinWf post.state := by
  obtain ⟨nz,enough,lp,_,stored,transient⟩ := actualWrappedBurn n c r post A b src amount x z X Z addressFit valueFit layout sep seen before totalFit run
  have allow := Allowance.burnedAllowanceBooks P r.state a src amount nz readback
    (fun o sp included=>(apart o sp included).balances src seen |>.symm)
    (fun o sp included=>(apart o sp included).issued.symm)
  have afterWf : Auth.TwinWf post.state := by
    constructor
    · rw [stored]
      exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ wellFormed.1)
    · rw [transient]
      exact wellFormed.2
  exact ⟨nz,enough,lp,Allowance.AllowanceBooks.ofStorageEq stored allow,afterWf⟩
end Trading38
