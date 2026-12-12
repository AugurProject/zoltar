import Trading38ActualSeed
import Trading38LiquidityHistory
import Trading38AuthorizationCalls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual authorization-prefix and seed mints followed by arbitrary admitted token/mint/burn interleavings.
    The authorization prefix and seed start from one zero physical LP ledger; it does not assert execution
    of the surrounding initializer lifecycle and share-transfer calls. -/
inductive SeedHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (N : Nat → Prop)
    (self recipient scale : Nat) : State → Allowances → State → Balances → Allowances → Prop where
  | seed (initial : State) (initialAuth a : Allowances) (first middle ready post : Runtime)
      (authorization : Auth.AuthorizationCalls P N self initial initialAuth first.state a) (n k : Nat) (c d : Context)
      (ctx : PublicContext c) (dtx : PublicContext d) (firstSelf : c.self=self) (secondSelf : d.self=self)
      (x z u v : String)
      (firstAccount : first.lookupLocal? x=some (.word lock))
      (firstAmount : first.lookupLocal? z=some (.word minimum))
      (sameState : ready.state=middle.state)
      (secondAccount : ready.lookupLocal? u=some (.word recipient))
      (secondAmount : ready.lookupLocal? v=some (.word (scale-minimum)))
      (addressFit : recipient<2^160) (valueFit : scale-minimum<R)
      (firstRun : Source.Stmt.eval (n+13) pairModel.core.table c first
        (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal middle))
      (secondRun : Source.Stmt.eval (k+13) pairModel.core.table d ready
        (.internalCall [] (Motion.key .mint) (Motion.exprs .mint u u v))=pure (.normal post)) :
      SeedHistory A P N self recipient scale initial initialAuth post.state (initialized recipient scale) a
  | continued {initial before post : State} {initialAuth a finalAuth : Allowances} {b final : Balances}
      (history : SeedHistory A P N self recipient scale initial initialAuth before b a)
      (segment : LiquidityHistory A P N self before b a post final finalAuth) :
      SeedHistory A P N self recipient scale initial initialAuth post final finalAuth

/-- All intermediate readbacks, ordinary ledger actions and map well-formedness
    follow from a single pre-seed state. Neither an initialized Calls witness nor
    a scale word bound is an input. -/
theorem SeedHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop}
    {self recipient scale : Nat} {initial post : State} {initialAuth finalAuth : Allowances} {final : Balances}
    (history : SeedHistory A P N self recipient scale initial initialAuth post final finalAuth)
    (enough : minimum<scale) (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (lockSeen : A lock) (recipientSeen : A recipient)
    (zero : ZeroLP A initial) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (auth : AuthorizationHistory initialAuth) (wellFormed : Auth.TwinWf initial) :
    recipient≠0 ∧ scale<R ∧ Books A post final ∧ Allowance.AllowanceBooks P post finalAuth ∧
      Calls recipient scale final finalAuth ∧ Auth.TwinWf post := by
  induction history with
  | seed initialAuth a first middle ready post authorization n k c d ctx dtx _ _ x z u v X Z same U V addressFit valueFit firstRun secondRun =>
    obtain ⟨zeroLP,afterRead,afterAuth,afterWf⟩ := authorization.preserves A [] allowSep apart nonceApart
      (zeroBooks A initial zero) readback auth wellFormed
    have afterZero : ZeroLP A first.state := ⟨zeroLP.balances,zeroLP.issued⟩
    exact actualSeedMints n k c d first middle ready post A P a recipient scale x z u v X Z same U V
      addressFit valueFit enough ctx.layout dtx.layout lpSep lockSeen recipientSeen afterZero afterRead apart afterAuth afterWf firstRun secondRun
  | continued history segment ih =>
    obtain ⟨nonzero,scaleFit,lp,allow,calls,wf⟩ := ih readback auth
    obtain ⟨afterLP,afterAllow,afterCalls,afterWf⟩ := segment.preserves recipient scale enough scaleFit lpSep allowSep
      apart nonceApart lp allow calls wf
    exact ⟨nonzero,scaleFit,afterLP,afterAllow,afterCalls,afterWf⟩
end Trading38
