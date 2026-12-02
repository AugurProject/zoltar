import SolidCore.Solidity.Checked

open SolidCore.Solidity.Source

namespace Inv43StoreSuffix

def createFrom (buffer : String) : Expr :=
  .contractCreate "CreationCodeChunk" (.abiEncode [.bytesCalldata] [.var buffer]) (.word 0) none true

def put (output buffer : String) : Stmt := .assign (.var output) (createFrom buffer)

def suffix : List Stmt := [put "firstChunk" "first", put "secondChunk" "second"]

def outputs : List BindingDecl := [{name := "firstChunk", ty := .address}, {name := "secondChunk", ty := .address}]

end Inv43StoreSuffix
