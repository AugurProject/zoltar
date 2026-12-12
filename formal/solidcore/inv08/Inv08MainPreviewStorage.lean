import Inv08MainIntegralStorage
import Inv40Evaluation
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPreview
open MainExpiry

def durationAt (state : State) (base : Nat) := wordBitRange 0 48 (state.loadSlot (memberSlot base 0))
def cursorAt (state : State) (base : Nat) := wordBitRange 0 256 (state.loadSlot (memberSlot base 2))

theorem resolveDuration (c : Context) (r : Runtime) (base : Nat) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 0]=
      .ok (memberSlot base 0,packed 0 6) := by
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,scheduleLayout,
    Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem loadDuration (c : Context) (r : Runtime) (base : Nat) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 0]=.ok (.word (durationAt r.state base)) := by
  rw [Runtime.loadStorageBasePath,resolveDuration]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,durationAt,Bind.bind,Except.bind]

theorem resolveCursor (c : Context) (r : Runtime) (base : Nat) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 4]=
      .ok (memberSlot base 2,packed 0 32) := by
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,scheduleLayout,
    Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem loadCursor (c : Context) (r : Runtime) (base : Nat) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 4]=.ok (.word (cursorAt r.state base)) := by
  rw [Runtime.loadStorageBasePath,resolveCursor]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,cursorAt,Bind.bind,Except.bind]

def throughField : StorageField :=
  {name:="releasedThrough",slot:=0,ty?:=some .uint256,layout?:=some (.scalar .uint256),packedBytes:=6}
private def throughCheck : Option StorageField → Bool
  | some ⟨"releasedThrough",0,some .uint256,some (.scalar .uint256),false,0,6,false⟩ => true
  | _ => false

theorem throughRegistered : model.core.context.storageField? "releasedThrough"=some throughField := by
  have h : throughCheck (model.core.context.storageField? "releasedThrough") := by native_decide
  generalize model.core.context.storageField? "releasedThrough"=field at *
  unfold throughCheck at h
  split at h <;> first | rfl | contradiction

def throughAt (state : State) := state.loadFieldWord throughField

theorem throughRead (c : Context) (r : Runtime) (fields : c.storageFields=model.core.context.storageFields) :
    Inv40.Reads c r (.storageRead .ref "releasedThrough" []) (throughAt r.state) := by
  have lookup : c.storageField? "releasedThrough"=some throughField := by
    change c.storageFields.find? _ = _
    rw [fields]
    exact throughRegistered
  have word : r.loadStorageField c "releasedThrough"=.ok (.word (throughAt r.state)) := by
    unfold Runtime.loadStorageField
    rw [lookup]
    rfl
  intro fuel enough
  cases fuel with
  | zero => simp [Expr.orderFuel] at enough
  | succ n =>
    rw [Expr.evalFuel]
    change (do let v ← liftM (r.loadStorageField c "releasedThrough"); pure (v,r)) = _
    rw [word]
    rfl

end Inv08.MainPreview
