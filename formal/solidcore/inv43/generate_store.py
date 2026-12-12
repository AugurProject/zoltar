import os
from pathlib import Path
import subprocess
import sys

sc = Path(os.environ["SC"])
sys.path.insert(0, str(sc / "prototypes/source"))
from assembly import return_prefixed_code, walk
from muldiv import compile_solc, importer, lower_assembly

target = "solidity/contracts/statoblast/CreationCodeStorage.sol"
source = Path("CreationCodeStorage.sol").read_text()
solc = os.environ["SOLC_039"]
assert "0.8.39+commit.ce47f2c8" in subprocess.check_output([solc, "--version"], text=True)
root = compile_solc(solc, {target: source}, {"*": {"": ["ast"]}})["sources"][target]["ast"]
carrier, = [node for node in root["nodes"] if node.get("name") == "CreationCodeChunk"]
library, = [node for node in root["nodes"] if node.get("name") == "CreationCodeStorage"]
constructor, = [node for node in carrier["nodes"] if node.get("kind") == "constructor"]
block, = constructor["body"]["statements"]
returned = return_prefixed_code(block, {node["id"]: node for node in walk(constructor) if "id" in node})
call = returned["expression"]
assert call["expression"]["name"] == "#yul.returnPrefixedCode"
assert call["arguments"][0]["name"] == "data"
store, = [node for node in library["nodes"] if node.get("name") == "store"]
body = store["body"]["statements"]
bindings = (("firstChunk", "first", "961:50:0"), ("secondChunk", "second", "1015:52:0"))
for i, (output, buffer, span) in enumerate(bindings):
    parameter = store["returnParameters"]["parameters"][i]
    local, = body[2 + i]["declarations"]
    assert parameter["name"] == output and local["name"] == buffer
    assignment = body[-2 + i]["expression"]
    assert assignment["nodeType"] == "Assignment" and assignment["operator"] == "="
    assert assignment["src"] == span
    assert assignment["leftHandSide"]["referencedDeclaration"] == parameter["id"]
    cast = assignment["rightHandSide"]
    assert cast["kind"] == "typeConversion" and cast["expression"]["typeName"]["name"] == "address"
    create, = cast["arguments"]
    assert create["expression"]["nodeType"] == "NewExpression"
    assert create["expression"]["typeName"]["pathNode"]["referencedDeclaration"] == carrier["id"]
    arg, = create["arguments"]
    assert arg["referencedDeclaration"] == local["id"]
    print(f"{output} = address(new CreationCodeChunk({buffer})) at {span}")
print(f"Constructor lowering: returnPrefixedCode(data) at {block['src']}")

root["nodes"] = [node for node in root["nodes"]
                 if node is carrier or node is library or node["nodeType"] == "PragmaDirective"]
library["nodes"] = [store]
lowered = lower_assembly(root)
Path("GeneratedStore.lean").write_text("import SolidCore.Solidity.Checked\nopen SolidCore.Solidity\n" + importer.render_module(
    lowered, target, "CreationCodeStorage", "Inv43MergedStore", True, analyzed_solc_039=True
))
