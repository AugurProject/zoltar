import Uni03ForkAccountingStatements
open SolidCore.Solidity.Source
namespace Uni03

def forkFields : List EventField := [⟨.address,true⟩,⟨.uint256,true⟩,⟨.uint256,true⟩,⟨.uint256,false⟩,⟨.uint256,false⟩,⟨.uint256,false⟩,⟨.uint256,false⟩]
def forkTopic : Nat := 110146660401729652538315625782618524439896614522744838569081371189528125245088
def forkEvent : EventDecl := ⟨"UniverseForked",3,some forkTopic,forkFields⟩

theorem encodedFork (owner uid question timestamp threshold migration supply : Nat)
    (ownerFits : abiAddressFits owner) :
    ∃ event, forkEvent.encodeFields? [.word owner,.word uid,.word question,.word timestamp,.word threshold,.word migration,.word supply]=some event := by
  have data : ∃ bs, abiEncodeValues? [.uint256,.uint256,.uint256,.uint256]
      [.word timestamp,.word threshold,.word migration,.word supply]=some bs := by
    simp [abiEncodeValues?,Ty.staticAbiHeadWords?,Ty.listAbiHeadWords?,Ty.abiHeadWords?,abiEncodeValuesAux?,Ty.isDynamicAbi,abiEncodeStaticValue?,abiStaticBytes?]
  obtain ⟨bs,B⟩ := data
  simp [forkEvent,forkFields,EventDecl.encodeFields?,EventDecl.encodeFields?.encode,ownerFits,
    abiEventTopic?,Ty.isHashedEventIndexed,abiStaticBytes?,Bind.bind,Option.bind]
  rw [B]
  exact ⟨_,rfl⟩

theorem emitForkSuccess (c : Context) (r : Runtime) (uid question timestamp threshold migration supply : Nat)
    (ownerFits : abiAddressFits c.sender) (decl : c.eventDecl? "UniverseForked"=some forkEvent) :
    ∃ post, r.emitEvent c "UniverseForked" [.word c.sender,.word uid,.word question,.word timestamp,.word threshold,.word migration,.word supply]=.ok post := by
  obtain ⟨event,encoded⟩ := encodedFork c.sender uid question timestamp threshold migration supply ownerFits
  simp [Runtime.emitEvent,Value.untagFixedBytes,decl,encoded,forkEvent,forkFields,Bind.bind,Option.bind] at *

#print axioms emitForkSuccess
end Uni03
