import QuoteReadModel

open Inv54.QuoteRead SolidCore.Solidity SolidCore.Solidity.Source

/-- Print the full checked body, executable storage metadata and internal
    table so replay can compare the actual lowering to the pinned digest. -/
private def binding : IO Unit := do
  let .ok model := checked | throw (IO.userError (reprStr checked))
  let some entry := model.core.findFunction? (.selector selector) |
    throw (IO.userError "Quote selector missing")
  IO.println (reprStr (entry, model.core.context.storageFields, model.core.table))

#eval binding
