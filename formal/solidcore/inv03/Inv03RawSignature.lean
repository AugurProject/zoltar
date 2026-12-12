import Inv03Bodies
import Inv03SettlementMath

open SolidCore.Solidity.Source Inv32Shapes
namespace Inv03.Bodies

theorem rawSignature : Inv32Library.LinkAt model.core.table rawKey
    [.word "weight",.word "net",.word "units",.word "rounding"] [.word "_ret0"] rawBody.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some rawBody).sound _ (by native_decide))

end Inv03.Bodies
