import Trading38Supply
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38
/-- The current contract tables and a nonpayable call; block and transaction context are unrestricted. -/
structure PublicContext (c : Context) : Prop where
  fields : c.storageFields=pairModel.core.context.storageFields
  events : c.eventDecls=pairModel.core.context.eventDecls
  noValue : c.value=0

theorem PublicContext.layout {c : Context} (ctx : PublicContext c) : Layout c := by
  constructor
  · change c.storageFields.find? _=_
    rw [ctx.fields]
    exact currentLayout.balances
  · change c.storageFields.find? _=_
    rw [ctx.fields]
    exact currentLayout.supply
  · change ∃ topic,c.eventDecls.find? _=some (transferDecl topic)
    rw [ctx.events]
    exact currentLayout.transfer

theorem PublicContext.accepts {c : Context} (ctx : PublicContext c) (f : FunctionDef) :
    f.acceptsValue c.value=true := by
  simp [FunctionDef.acceptsValue,ctx.noValue,wordEq]
end Trading38
