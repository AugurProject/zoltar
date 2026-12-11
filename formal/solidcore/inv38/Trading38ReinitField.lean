import Trading38PublicContext
import Inv32Shapes
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes
namespace Trading38.Reinit
def flagField : StorageField :=
  {name:="entered",slot:=6,ty? :=some .bool,layout? :=some (.scalar .bool),packedBytes:=1}
def FlagLayout (c : Context) := c.storageField? "entered"=some flagField
private def flagPattern : Pattern (Option StorageField) :=
  ⟨some flagField,
    fun | some ⟨"entered",6,some .bool,some (.scalar .bool),false,0,1,false⟩=>true | _=>false,
    by intro f h;split at h <;> first | rfl | contradiction⟩
theorem currentFlagLayout : FlagLayout pairModel.core.context :=
  flagPattern.sound _ (by native_decide)
theorem flagLayout {c : Context} (ctx : PublicContext c) : FlagLayout c := by
  simpa only [FlagLayout,Context.storageField?,ctx.fields] using currentFlagLayout
end Trading38.Reinit
