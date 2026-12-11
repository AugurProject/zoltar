import Trading38InitPrefix
import CheckedWordCall
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38.Reinit
def parameters : List BindingDecl :=
  [⟨"yesAmount",.uint256,false⟩,⟨"noAmount",.uint256,false⟩,
   ⟨"minLiquidity",.uint256,false⟩,⟨"recipient",.address,false⟩,⟨"deadline",.uint256,false⟩]
def returns : List BindingDecl := [⟨"liquidity",.uint256,false⟩]
def frame (yes no minimum recipient deadline : Nat) : Frame :=
  [("yesAmount",.word yes),("noAmount",.word no),("minLiquidity",.word minimum),
   ("recipient",.word recipient),("deadline",.word deadline),("liquidity",.word 0)]
private def metadataMatches (f : FunctionDef) : Bool := match f.params,f.returns with
  | [⟨"yesAmount",.uint256,false⟩,⟨"noAmount",.uint256,false⟩,
     ⟨"minLiquidity",.uint256,false⟩,⟨"recipient",.address,false⟩,⟨"deadline",.uint256,false⟩],
    [⟨"liquidity",.uint256,false⟩]=>true
  | _,_=>false

private theorem metadataSound (f : FunctionDef) (checked : metadataMatches f=true) :
    f.params=parameters ∧ f.returns=returns := by
  unfold metadataMatches at checked
  split at checked <;> simp_all [parameters,returns]

theorem metadata : Initializer.initializer.params=parameters ∧ Initializer.initializer.returns=returns :=
  metadataSound _ (by native_decide)

theorem found : pairModel.core.findFunctionByName? "initialize"=some Initializer.initializer := by
  change Initializer.initializer?=some Initializer.initializer
  unfold Initializer.initializer
  exact (Option.some_get _).symm

theorem initialFrame (yes no minimum recipient deadline : Nat) :
    Initializer.initializer.initialFrame? [.word yes,.word no,.word minimum,.word recipient,.word deadline]=
      some (frame yes no minimum recipient deadline) := by
  unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
  rw [metadata.1,metadata.2]
  simp [parameters,returns,frame,BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,
    BindingDecl.defaultBinding,Ty.defaultValue]
end Trading38.Reinit
