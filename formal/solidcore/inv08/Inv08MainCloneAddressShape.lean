import Inv08MainCloneProved
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainCloneAddress
open MainClone

abbrev key := "__internal___library_SecurityPoolBoundClones_boundAddress(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev wr := "_ret___library_SecurityPoolBoundClones_word_0"
abbrev view := "#view314"
def captured := Stmt_captureReturn (seq [lit wr])
  (Stmt_internalCall (seq [lit wr]) (lit wordKey) (seq [varP a0,varP a1]))
def wordSteps := [decl a0 (Option_some (wvar "index")),decl a1 (Option_some (wvar "count")),
  decl wr Option_none,captured,assign tmp (varP wr)]
def steps := [decl tmp Option_none,block wordSteps,decl view (Option_some (wvar tmp)),
  ret (convert 160 (varP view))]
def body := block [assign "index" (wvar "index"),assign "count" (wvar "count"),Stmt_skip,block [block steps]]
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def value (c : Context) (r : Runtime) := prefixWord (bytes c r) 32
def address (c : Context) (r : Runtime) := value c r % 2^160

end Inv08.MainCloneAddress
