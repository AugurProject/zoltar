import Inv08MainCloneLedgerCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies Inv32FloorStart
open Inv32Shapes
namespace Inv08.MainCloneAuthority
open MainClone

def via := block [addressDecl ledgerRet Option_none,Stmt_captureReturn (seq [lit ledgerRet])
  (Stmt_internalCall (seq [lit ledgerRet]) (lit ledgerKey) (seq [])),assign tmp (varP ledgerRet)]
def callerGuard := block [addressDecl tmp Option_none,via,addressDecl "#view411" (Option_some (varP tmp)),
  guard (bin BinaryOp_eq caller (varP "#view411")) "Only capital ledger"]

def localsAt (r : Runtime) (slot : String) (v out : Nat) :=
  ((r.declareLocal tmp (.word v)).pushScope).declareLocal slot (.word out)
theorem zeroAddress (n : Nat) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (n+1) model.core.table c r (.varDecl .address name none) = pure (.normal (r.declareLocal name (.word 0))) := by
  rw [Stmt.eval]; dsimp only; rw [Ty.defaultValue]

theorem viaExec (n : Nat) (c : Context) (r : Runtime) (v : Nat)
    (called : let rt := localsAt r ledgerRet 0 0
      Stmt.eval (n+1) model.core.table c rt (.internalCall [ledgerRet] ledgerKey []) =
        internalCallAssign (post c rt) [ledgerRet] [.word v]) :
    Stmt.eval (n+3) model.core.table c (r.declareLocal tmp (.word 0)) via.value =
      pure (.normal ((post c r).declareLocal tmp (.word v))) := by
  let slot := ledgerRet
  let src := localsAt r slot 0 0
  let written := localsAt (post c r) slot 0 v
  let doneR := localsAt (post c r) slot v v
  have put : (post c src).assignLocal? slot (.word v)=some written := by
    cases H : r.locals <;> simp [src,written,slot,localsAt,post,bytes,Runtime.allocMemory,
      Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.pushScope,LocalEnv.declare,LocalEnv.lookup?,
      LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?,H]
    all_goals rfl
  have callee : Stmt.eval (n+1) model.core.table c src (.internalCall [slot] ledgerKey []) = pure (.normal written) := by
    rw [called]; change internalCallAssign (post c src) [slot] [.word v] = _
    simp [internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,put]
  have cap := Inv32Internal.capture _ _ _ _ _ [slot] _ callee
  have cp : Stmt.evalList (n+2) model.core.table c written [.assign (.var tmp) (.var slot)] = pure (.normal doneR) := by
    apply Inv32Hoist.lastCopy _ _ _ _ _ _ _ 0 v
    all_goals cases H : r.locals <;>
      simp [doneR,written,slot,localsAt,post,bytes,Runtime.allocMemory,tmp,Inv32CeilFlags.h0,
        Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.pushScope,LocalEnv.declare,LocalEnv.lookup?,
        LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?,H,show ledgerRet≠"_sol_hoist_0" by decide]
  have decl := zeroAddress (n+1) c (r.declareLocal tmp (.word 0)).pushScope slot
  exact Inv32Hoist.block _ _ _ _ doneR _ ((seqStep _ _ _ _ _ _ _ decl).trans ((seqStep _ _ _ _ _ _ _ cap).trans cp))

/-- The current clone ABI word binds the authorized caller, including a nonzero high padding word. -/
theorem authorized (n : Nat) (c : Context) (r : Runtime) (clone : Clone c r) :
    Stmt.eval (n+57) model.core.table c r callerGuard.value=pure (.normal (post c r)) := by
  let work := r.pushScope
  let dest := localsAt work ledgerRet 0 0
  let v := MainCloneAddress.address c r
  let got := (post c work).declareLocal tmp (.word v)
  let finish := got.declareLocal "#view411" (.word v)
  have fit : v<R := lt_trans (Nat.mod_lt _ (by decide)) (by decide : 2^160<R)
  have call := viaExec (n+53) c work v (MainCloneLedger.call n c dest [ledgerRet] clone.1)
  have z := zeroAddress (n+55) c work tmp
  have saved := Inv32Hoist.declEval (n+55) model.core.table c got "#view411" .address (.var tmp) v
    (Inv32Guards.readWord _ _ _ _ _ rfl) (by rw [Ty.coerceValue?])
  have callerRead : Inv40.Reads c finish .caller v := by
    intro f enough
    cases f with
    | zero => change 1≤0 at enough;omega
    | succ f => rw [Expr.evalFuel];rw [clone.2];rfl
  have cond := ReleaseQuote.binary callerRead (localReads c finish "#view411" v rfl) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked v v fit fit)
  simp only at cond
  have good := Inv32QuoteGuard.requireEval (n+55) model.core.table c finish _ true "Only capital ledger"
    (cond _ (Nat.le_succ _))
  have nilStep : Stmt.evalList (n+56) model.core.table c finish []=pure (.normal finish) := by rw [Stmt.evalList]
  exact Inv32Hoist.block _ _ _ _ finish _ ((seqStep _ _ _ _ _ _ _ z).trans
    ((seqStep _ _ _ _ _ _ _ call).trans ((seqStep _ _ _ _ _ _ _ saved).trans
    ((seqStep _ _ _ _ _ _ _ good).trans nilStep))))

theorem postState (c : Context) (r : Runtime) : (post c r).state=r.state := rfl
theorem postLocals (c : Context) (r : Runtime) : (post c r).locals=r.locals := rfl

/-- Read the actual caller modifier prefix without accepting a shortened function body. -/
def modifierPrefix (key : String) : Option Source.Stmt := do
  let fn ← model.core.table.lookup? key
  let .block parts := fn.body | none
  let some (.block [.block [caller,.captureReturn _ _]]) := parts.getLast? | none
  return caller
abbrev releaseKey := "__internal_release(uint48)#[SolidCore.Solidity.Ty.uint 48]"
abbrev checkpointKey := "__internal_checkpoint()#[]"
abbrev fundingKey := "__internal_addStream(uint8,uint256)#[SolidCore.Solidity.Ty.uint 8, SolidCore.Solidity.Ty.uint 256]"
theorem releaseGuard : modifierPrefix releaseKey=some callerGuard.value :=
  (Option_some callerGuard).sound _ (by native_decide)
theorem checkpointGuard : modifierPrefix checkpointKey=some callerGuard.value :=
  (Option_some callerGuard).sound _ (by native_decide)
theorem fundingGuard : modifierPrefix fundingKey=some callerGuard.value :=
  (Option_some callerGuard).sound _ (by native_decide)

#print axioms authorized
end Inv08.MainCloneAuthority
