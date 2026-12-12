import json
from pathlib import Path
import subprocess
import sys
import os

sc = Path(os.environ["SC"])
sys.path.insert(0, str(sc / "prototypes/source"))
from muldiv import compile_solc, importer, lower_assembly
from assembly import yul_expr

target = "solidity/contracts/statoblast/CreationCodeStorage.sol"
solc = os.environ["SOLC_039"]
assert "0.8.39+commit.ce47f2c8" in subprocess.check_output([solc, "--version"], text=True)

source = Path("CreationCodeStorage.sol").read_bytes()
outputs = {"*": {"": ["ast"]}}
ast = compile_solc(solc, {target: source.decode()}, outputs)["sources"][target]["ast"]
library, = [node for node in ast["nodes"] if node.get("name") == "CreationCodeStorage"]
store, = [node for node in library["nodes"] if node.get("name") == "store"]
guard, half, first, second, assembly, *_ = store["body"]["statements"]
expressions = [yul_expr(node["expression"]) for node in assembly["AST"]["statements"]]
assert expressions == [
    ("mcopy", ("add", "first", 32), ("add", "creationCode", 32), "firstLength"),
    ("mcopy", ("add", "second", 32), ("add", ("add", "creationCode", 32), "firstLength"),
     ("sub", ("mload", "creationCode"), "firstLength")),
]

def source_span(node):
    start, size, _ = map(int, node["src"].split(":"))
    return start, start + size

start = source_span(guard)[0]
end = source_span(assembly)[1]
projected = ("pragma solidity 0.8.39; contract Split { "
             "function split(bytes memory creationCode) external pure returns(bytes memory, bytes memory) {"
             + source[start:end].decode() + "return (first,second); } }")
Path("Split.sol").write_text(projected)
probe = compile_solc(solc, {"Split.sol": projected}, outputs)["sources"]["Split.sol"]["ast"]
lowered = lower_assembly(probe)
# Preserve native-solc IDs and references in the original prefix. Other operations
# in the library are outside the cut (including deployment-time returndatasize).
ast["nodes"] = [node for node in ast["nodes"]
                if node["nodeType"] == "PragmaDirective" or node is library]
library["nodes"] = [store]
store["body"]["statements"] = [guard, half, first, second, assembly]
original_lowered = lower_assembly(ast)
original_lib, = [node for node in original_lowered["nodes"] if node.get("name") == "CreationCodeStorage"]
original_store, = [node for node in original_lib["nodes"] if node.get("name") == "store"]
projected_contract, = [node for node in lowered["nodes"] if node.get("name") == "Split"]
projected_split, = [node for node in projected_contract["nodes"] if node.get("name") == "split"]
def imported_prefix(fn):
    prefix = fn["body"]["statements"][:5]
    assert len(prefix) == 5 and prefix[4]["nodeType"] == "Block"
    return [importer.stmt_from_node(stmt) for stmt in prefix]
assert imported_prefix(original_store) == imported_prefix(projected_split)
print("Pinned importer emits the same guard, division, allocations and copy loops in the original AST prefix and executable projection.")
Path("lowered.json").write_text(json.dumps(lowered, indent=2))
Path("GeneratedSplit.lean").write_text("import SolidCore.Solidity.Checked\nopen SolidCore.Solidity\n" + importer.render_module(
    lowered, target, "Split", "Inv43Copy.Generated", True, analyzed_solc_039=True
))
print(f"{target} store assembly {assembly['src']}")
for expr in expressions:
    print(expr)
