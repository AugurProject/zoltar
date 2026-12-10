import Inv08MainCloneAddressCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainCloneLedger
open MainClone

abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev br := "_ret___library_SecurityPoolBoundClones_boundAddress_0"
def captured := Stmt_captureReturn (seq [lit br])
  (Stmt_internalCall (seq [lit br]) (lit MainCloneAddress.key) (seq [varP a0,varP a1]))
def boundSteps := [decl a0 (Option_some (num 0)),decl a1 (Option_some (num 1)),
  addressDecl br Option_none,captured,assign tmp (varP br)]
def body := block [Stmt_skip,block [addressDecl tmp Option_none,block boundSteps,ret (varP tmp)]]
def fn? := model.core.table.lookup? ledgerKey
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def frame : Frame := [("_ret0",.word 0)]
def entry (r : Runtime) := r.withFrame frame
def root (r : Runtime) := (entry r).pushScope.pushScope
def named (r : Runtime) (v : Nat) := (root r).declareLocal tmp (.word v)
def arg0 (r : Runtime) (v : Nat) := (named r v).pushScope.declareLocal a0 (.word 0)
def args (r : Runtime) (v : Nat) := (arg0 r v).declareLocal a1 (.word 1)
def result (r : Runtime) (v w : Nat) := (args r v).declareLocal br (.word w)
macro "clone_ledger_write" : tactic => `(tactic|
  simp [result,args,arg0,named,root,entry,frame,a0,a1,br,tmp,Inv32CeilFlags.h0,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?,
    post,bytes,Runtime.allocMemory])

theorem zeroAddress (n : Nat) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (n+1) model.core.table c r (.varDecl .address name none)=
      pure (.normal (r.declareLocal name (.word 0))) := by
  rw [Stmt.eval];dsimp only;rw [Ty.defaultValue]

end Inv08.MainCloneLedger
