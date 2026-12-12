import Trading38Models
import Trading38UpdateShape
import Inv39WordField
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes
namespace Trading38
abbrev updateKey := "__internal__update(address,address,uint256)#[SolidCore.Solidity.Ty.address false, SolidCore.Solidity.Ty.address false, SolidCore.Solidity.Ty.uint 256]"
def balanceField : StorageField :=
  {name:="_balances",slot:=0,layout? := some (.mapping .address (.scalar .uint256))}
def supplyField : Inv39.WordField.Field := ⟨"_totalSupply",2⟩
def transferFields : List EventField := [⟨.address,true⟩,⟨.address,true⟩,⟨.uint256,false⟩]
def transferDecl (topic : Nat) : Source.EventDecl := ⟨"Transfer",2,some topic,transferFields⟩
structure Layout (c : Context) : Prop where
  balances : c.storageField? "_balances"=some balanceField
  supply : c.storageField? "_totalSupply"=some supplyField.field
  transfer : ∃ topic,c.eventDecl? "Transfer"=some (transferDecl topic)
private def balancePattern : Pattern (Option StorageField) :=
  ⟨some balanceField,
    fun | some ⟨"_balances",0,none,some (.mapping .address (.scalar .uint256)),false,0,32,false⟩=>true | _=>false,
    by intro f h;split at h <;> first | rfl | contradiction⟩
private def supplyPattern : Pattern (Option StorageField) :=
  ⟨some supplyField.field,
    fun | some ⟨"_totalSupply",2,some .uint256,some (.scalar .uint256),false,0,32,false⟩=>true | _=>false,
    by intro f h;split at h <;> first | rfl | contradiction⟩
private def eventCheck : Option Source.EventDecl → Bool
  | some ⟨"Transfer",2,some _,[⟨.address,true⟩,⟨.address,true⟩,⟨.uint256,false⟩]⟩=>true
  | _=>false
private theorem eventSound (f : Option Source.EventDecl) (h : eventCheck f=true) : ∃ topic,f=some (transferDecl topic) := by
  unfold eventCheck at h
  split at h
  · exact ⟨_,rfl⟩
  · contradiction
private def metadata (f : InternalFunction) : Bool :=
  match f.params,f.returns with
  | [⟨"from",.address,false⟩,⟨"to",.address,false⟩,⟨"value",.uint256,false⟩],[]=>true
  | _,_=>false
private theorem metadataSound (f : InternalFunction) (h : metadata f=true) :
    f.params=[⟨"from",.address,false⟩,⟨"to",.address,false⟩,⟨"value",.uint256,false⟩] ∧ f.returns=[] := by
  unfold metadata at h
  generalize f.params=ps at *
  generalize f.returns=rs at *
  split at h <;> simp_all
private def allCheck (m : TypeCheck.CheckedContract) : Bool :=
  match m.core.table.lookup? updateKey with
  | some f => metadata f && Update.body.test f.body && balancePattern.test (m.core.context.storageField? "_balances") &&
      supplyPattern.test (m.core.context.storageField? "_totalSupply") && eventCheck (m.core.context.eventDecl? "Transfer")
  | none => false
private theorem checkedFacts : allCheck pairModel=true := by native_decide
/-- The complete current inherited update body, signature, LP layouts and Transfer declaration. -/
theorem updateLinked : ∃ f,pairModel.core.table.lookup? updateKey=some f ∧
    f.params=[⟨"from",.address,false⟩,⟨"to",.address,false⟩,⟨"value",.uint256,false⟩] ∧
    f.returns=[] ∧ f.body=Update.body.value ∧ Layout pairModel.core.context := by
  have h := checkedFacts
  cases found : pairModel.core.table.lookup? updateKey with
  | none => simp only [allCheck,found,Bool.false_eq_true] at h
  | some f =>
    simp only [allCheck,found,Bool.and_eq_true] at h
    rcases h with ⟨⟨⟨⟨metaOk,body⟩,balances⟩,supply⟩,event⟩
    obtain ⟨params,returns⟩ := metadataSound f metaOk
    exact ⟨f,rfl,params,returns,Update.body.sound _ body,
      ⟨balancePattern.sound _ balances,supplyPattern.sound _ supply,eventSound _ event⟩⟩

theorem currentLayout : Layout pairModel.core.context := by
  obtain ⟨_,_,_,_,_,layout⟩ := updateLinked
  exact layout

end Trading38
