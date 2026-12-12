import Trading38PrimitiveEffects
import Trading38Calls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- The two actual private seed mints establish initialized books and preserve prior
    ordinary approvals. Successful public initialization is a separate boundary. -/
theorem actualSeedMints (n k : Nat) (c d : Context) (first middle ready post : Runtime)
    (A : Nat → Prop) (P : Nat → Nat → Prop) (a : Allowances) (recipient scale : Nat)
    (x z u v : String)
    (firstAccount : first.lookupLocal? x=some (.word lock))
    (firstAmount : first.lookupLocal? z=some (.word minimum))
    (sameState : ready.state=middle.state)
    (secondAccount : ready.lookupLocal? u=some (.word recipient))
    (secondAmount : ready.lookupLocal? v=some (.word (scale-minimum)))
    (addressFit : recipient<2^160) (valueFit : scale-minimum<R) (enough : minimum<scale)
    (firstLayout : Layout c) (secondLayout : Layout d)
    (sep : Separation A) (lockSeen : A lock) (recipientSeen : A recipient)
    (zero : ZeroLP A first.state) (readback : Allowance.AllowanceBooks P first.state a)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (auth : AuthorizationHistory a) (wellFormed : Auth.TwinWf first.state)
    (firstRun : Source.Stmt.eval (n+13) pairModel.core.table c first
      (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal middle))
    (secondRun : Source.Stmt.eval (k+13) pairModel.core.table d ready
      (.internalCall [] (Motion.key .mint) (Motion.exprs .mint u u v))=pure (.normal post)) :
    recipient≠0 ∧ scale<R ∧ Books A post.state (initialized recipient scale) ∧
      Allowance.AllowanceBooks P post.state a ∧ Calls recipient scale (initialized recipient scale) a ∧
      Auth.TwinWf post.state := by
  obtain ⟨_,firstFit,firstBooks,firstAllow,firstWf⟩ := actualMintPreserves n c first middle A P [] a
    lock minimum x z firstAccount firstAmount (by decide) (by decide) firstLayout sep lockSeen
    (zeroBooks A first.state zero) readback apart (by decide) wellFormed firstRun
  have firstTotal : total (Trading38.mint lock minimum [])=minimum := by rfl
  have supply : total (Trading38.mint lock minimum [])<R := by
    rw [firstTotal]
    change minimum<R at firstFit
    exact firstFit
  obtain ⟨nonzero,secondFit,books,allow,wf⟩ := actualMintPreserves k d ready post A P
    (Trading38.mint lock minimum []) a recipient (scale-minimum) u v secondAccount secondAmount
    addressFit valueFit secondLayout sep recipientSeen (by rw [sameState];exact firstBooks) (by rw [sameState];exact firstAllow) apart supply (by rw [sameState];exact firstWf) secondRun
  have scaleFit : scale<R := by
    have bound := secondFit
    rw [firstTotal] at bound
    omega
  exact ⟨nonzero,scaleFit,books,allow,.start a auth,wf⟩
end Trading38
