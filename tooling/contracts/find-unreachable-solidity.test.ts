import { expect, test } from 'bun:test'
import { findUnreachableCode } from './find-unreachable-solidity.mts'
import { analyzeSolidity } from './unreachable-ast.mts'

const { loadMainCompiler } = await import('../../solidity/ts/compile.ts')
const compiler = loadMainCompiler()
const header = '// SPDX-License-Identifier: UNLICENSED\npragma solidity ^0.8.0;\n'
const headerLines = header.split('\n').length - 1

/** Compiles the files and returns `[kind, line]` pairs, with lines counted from the first line after the header. */
function scan(files: Record<string, string>, shouldReport?: (file: string) => boolean) {
	const sources = new Map(Object.entries(files).map(([file, source]) => [file, `${header}${source}`]))
	return findUnreachableCode(analyzeSolidity(compiler, sources), shouldReport).map(finding => [finding.kind, finding.line - headerLines])
}

const single = (...lines: string[]) => scan({ 'Example.sol': lines.join('\n') })

test('statements after return, revert, break, continue, and always-failing checks are reported', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'event E();',
			'function a() external returns (uint256) { return 1;',
			'x = true; }',
			'function b() external { revert("no");',
			'emit E(); }',
			'function c() external { for (uint256 i; i < 2; i++) { break;',
			'x = false; } }',
			'function d() external { while (x) { continue;',
			'x = false; } }',
			'function e() external { require(false, "no");',
			'x = true; }',
			'function f() external { if (x) return; else revert();',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 5],
		['after-terminator', 7],
		['after-terminator', 9],
		['after-terminator', 11],
		['after-terminator', 13],
		['after-terminator', 15],
	])
})

test('statements after a branch that can fall through are not reported', () => {
	expect(single('contract Example {', 'bool public x;', 'function a(bool y) external returns (uint256) { if (y) return 1;', 'return 2; }', 'function b() external { for (;;) { if (x) break; }', 'x = true; }', '}')).toEqual([])
})

test('assembly, assert, unchecked, infinite loop, and try terminators are recognised', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { assembly { revert(0, 0) }',
			'x = true; }',
			'function b() external { assembly { return(0, 0) }',
			'x = true; }',
			'function c() external { assert(false);',
			'x = true; }',
			'function d() external { unchecked { revert(); }',
			'x = true; }',
			'function e() external { do { x = !x; } while (true);',
			'x = true; }',
			'function f() external { try this.a() { return; } catch { revert(); }',
			'x = true; }',
			'function g() external { while (true) { x = !x; }',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 4],
		['after-terminator', 6],
		['after-terminator', 8],
		['after-terminator', 10],
		['after-terminator', 12],
		['after-terminator', 14],
		['after-terminator', 16],
	])
})

test('terminators that only run on some paths do not end the block', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { assembly { if 1 { revert(0, 0) } }',
			'x = true; }',
			'function b(bool y) external { do { if (y) continue; } while (y);',
			'x = true; }',
			'function c() external { do { if (x) break; } while (true);',
			'x = true; }',
			'function d() external { try this.a() { return; } catch {}',
			'x = true; }',
			'}',
		),
	).toEqual([])
})

test('calls to helpers that always revert end the block, including through wrappers', () => {
	expect(single('contract Example {', 'bool public x;', 'function fail() internal pure { revert("no"); }', 'function failWrapped() internal pure { fail(); }', 'function a() external { failWrapped();', 'x = true; }', '}')).toEqual([['after-terminator', 6]])
})

test('calls resolve to the exact overload and override', () => {
	expect(
		single(
			'abstract contract Base { function hook() internal virtual { revert(); } function run() external { hook(); emitDone(); } function emitDone() internal {} }',
			'contract Example is Base {',
			'bool public x;',
			'function hook() internal override { x = true; }',
			'function fail() internal pure { revert(); }',
			'function fail(uint256 value) internal pure returns (uint256) { return value; }',
			'function a() external { fail(1);',
			'x = true; }',
			'function b() external { fail();',
			'x = true; }',
			'}',
		),
	).toEqual([['after-terminator', 10]])
})

test('a parameter that shares a reverting helper name is not treated as reverting', () => {
	expect(single('contract Example {', 'bool public x;', 'function fail() internal pure { revert(); }', 'function a(function() internal pure fail) internal { fail();', 'x = true; }', 'function b() external { a(fail); }', '}')).toEqual([])
})

test('branches guarded by literal constants are reported', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { if (false) {',
			'x = true; } }',
			'function b() external { if (!false) { x = true; } else {',
			'x = false; } }',
			'function c() external { while (false) {',
			'x = true; } }',
			'function d() external pure returns (uint256) { return true ? 1 :',
			'2; }',
			'function e() external view returns (bool) { return false &&',
			'x; }',
			'}',
		),
	).toEqual([
		['constant-condition', 3],
		['constant-condition', 5],
		['constant-condition', 7],
		['constant-condition', 10],
		['constant-condition', 12],
	])
})

test('functions and modifiers only reached from dead code are unused', () => {
	expect(
		single(
			'function freeUnused() pure {}',
			'function freeUsed() pure {}',
			'contract Example {',
			'modifier unused() { _; }',
			'modifier used() { _; }',
			'function deadEnd() internal { onlyFromDeadCode(); }',
			'function onlyFromDeadCode() internal {}',
			'function privateUsed() private { freeUsed(); }',
			'function a() external used { privateUsed(); }',
			'function publicEntry() public {}',
			'}',
		),
	).toEqual([
		['unused-function', 1],
		['unused-modifier', 4],
		['unused-function', 6],
		['unused-function', 7],
	])
})

test('a same-named function elsewhere does not keep a function alive', () => {
	expect(single('library Used { function f() internal {} }', 'library AlsoUsed { function f() internal {} function g() internal {} }', 'contract Example { function a() external { Used.f(); AlsoUsed.g(); } }')).toEqual([['unused-function', 2]])
})

test('overrides of live virtual functions are live, overridden bodies never reached are not', () => {
	expect(
		single(
			'abstract contract Base {',
			'function hook() internal virtual {}',
			'function shadowed() internal virtual {}',
			'function run() external { hook(); }',
			'}',
			'contract Example is Base {',
			'function hook() internal override {}',
			'function shadowed() internal override {}',
			'function b() external { shadowed(); }',
			'}',
		),
	).toEqual([['unused-function', 3]])
})

test('events that are never emitted and errors that are never raised are reported', () => {
	expect(single('contract Example {', 'event Emitted();', 'event Silent();', 'event RawLogged(uint256 value);', 'error Raised();', 'error Unraised();', 'bytes32 private constant TOPIC = keccak256("RawLogged(uint256)");', 'function a() external { emit Emitted(); if (TOPIC == 0) revert Raised(); }', '}')).toEqual([
		['unused-event', 3],
		['unused-error', 6],
	])
})

test('an interface event is used only when that declaration is emitted', () => {
	expect(single('interface IToken { event Transfer(uint256 amount); }', 'contract Token { event Transfer(uint256 amount); function a() external { emit Transfer(1); } }')).toEqual([['unused-contract', 1]])
	expect(single('interface IEvents { event Transfer(uint256 amount); }', 'contract Token is IEvents {', 'event Other();', 'function a() external { emit Transfer(1); } }')).toEqual([['unused-event', 3]])
})

test('structs, enums, and value types are used through type names and qualified paths', () => {
	expect(
		single(
			'library Types { struct Qualified { uint256 v; } }',
			'struct Unused { uint256 v; }',
			'enum UsedEnum { A }',
			'enum UnusedEnum { A }',
			'type UsedValue is uint256;',
			'type UnusedValue is uint256;',
			'contract Example { function a(Types.Qualified memory q) external pure returns (UsedValue) { if (UsedEnum.A == UsedEnum.A) return UsedValue.wrap(q.v); return UsedValue.wrap(0); } }',
		),
	).toEqual([
		['unused-type', 2],
		['unused-type', 4],
		['unused-type', 6],
	])
})

test('interfaces, libraries, and abstract contracts need a live user; their members are not reported separately', () => {
	expect(
		single(
			'interface IUnused { function f() external; }',
			'interface ICast { function f() external; }',
			'interface IBase { function f() external; }',
			'library Unused { function f() internal {} }',
			'library Used { function f() internal {} }',
			'abstract contract Lonely { function g() internal {} }',
			'interface IOnlyDead { function f() external; }',
			'contract Deployed is IBase { function f() external { ICast(address(this)).f(); Used.f(); } function dead() internal { IOnlyDead(address(this)).f(); } }',
		),
	).toEqual([
		['unused-contract', 1],
		['unused-contract', 4],
		['unused-contract', 6],
		['unused-contract', 7],
		['unused-function', 8],
	])
})

test('unused internal and private state variables and file constants are reported, public ones are not', () => {
	expect(
		single(
			'uint256 constant USED_FREE = 1;',
			'uint256 constant UNUSED_FREE = 2;',
			'contract Example {',
			'uint256 private unusedPrivate;',
			'uint256 internal immutable unusedImmutable = 1;',
			'uint256 public publicGetter;',
			'uint256 private used;',
			'function a() external view returns (uint256) { return used + USED_FREE; }',
			'}',
		),
	).toEqual([
		['unused-variable', 2],
		['unused-variable', 4],
		['unused-variable', 5],
	])
})

test('importing a name does not use it, and unreported files still make code live', () => {
	const library = 'library L { function f() internal {} }'
	expect(scan({ 'L.sol': library, 'C.sol': 'import { L } from "L.sol";\ncontract C {}' })).toEqual([
		['unused-import', 1],
		['unused-contract', 1],
	])
	expect(scan({ 'L.sol': library, 'C.sol': 'import { L } from "L.sol";\ncontract C { function a() external { L.f(); } }' }, file => file === 'L.sol')).toEqual([])
})

test('only a canonical event signature string keeps an event alive', () => {
	expect(
		single(
			'contract Example {',
			'event Permit(address owner, address spender, uint256 value);',
			'event Logged(uint256 value);',
			"bytes32 private constant PERMIT_TYPEHASH = keccak256('Permit(address owner,address spender,uint256 value)');",
			"bytes32 private constant LOGGED_TOPIC = keccak256('Logged(uint256)');",
			'function a() external pure returns (bytes32) { return PERMIT_TYPEHASH ^ LOGGED_TOPIC; }',
			'}',
		),
	).toEqual([['unused-event', 2]])
})

test('a helper never returns when every path reverts or ends the call in assembly, unless a modifier can skip it', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'modifier maybeSkip() { if (x) return; _; }',
			'function halts() internal view { bool c = x; assembly { if c { return(0, 0) } revert(0, 0) } }',
			'function maybeReverts() internal view { bool c = x; assembly { if c { revert(0, 0) } } }',
			'function stops() internal pure { assembly { stop() } }',
			'function skipped() internal maybeSkip { revert(); }',
			'function a() external { halts();',
			'x = true; }',
			'function b() external { maybeReverts(); x = true; }',
			'function c() external { stops();',
			'x = true; }',
			'function d() external { skipped(); x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 9],
		['after-terminator', 12],
	])
})

test('named boolean constants fold like literals', () => {
	expect(
		single(
			'library Config { bool internal constant ENABLED = !DISABLED; bool internal constant DISABLED = true; }',
			'bool constant DEBUG = false;',
			'contract Example {',
			'bool public x;',
			'bool private constant STRICT = true;',
			'function a() external { if (DEBUG) {',
			'x = true; } }',
			'function b() external { if (Config.ENABLED) {',
			'x = true; } }',
			'function c() external { require(!STRICT, "off");',
			'x = true; }',
			'}',
		),
	).toEqual([
		['constant-condition', 6],
		['constant-condition', 8],
		['after-terminator', 11],
	])
})

// External functions implemented by a live contract are entry points; an internal signature nothing calls is dead with its override.
test('interface and abstract signatures must be called or implemented by live code', () => {
	expect(
		single(
			'interface IToken {',
			'function called() external;',
			'function implemented() external;',
			'function neither() external;',
			'}',
			'abstract contract Base { function hook() internal virtual; function unimplemented() internal virtual; function run() external { hook(); } }',
			'contract Token is IToken, Base {',
			'function called() external {}',
			'function implemented() external {}',
			'function neither() external {}',
			'function hook() internal override {}',
			'function unimplemented() internal override {}',
			'function use() external { IToken(address(this)).called(); }',
			'}',
		),
	).toEqual([
		['unused-function', 6],
		['unused-function', 12],
	])
	expect(single('interface IRemote {', 'function called() external;', 'function neverCalled() external;', '}', 'contract Caller { function a(IRemote remote) external { remote.called(); } }')).toEqual([['unused-function', 3]])
})

test('contracts outside deployable files do not keep code alive', () => {
	const files = { 'L.sol': 'library L { function onlyForTests() internal {} function used() internal {} }', 'Prod.sol': 'import "L.sol";\ncontract Prod { function a() external { L.used(); } }', 'test/Harness.sol': 'import "L.sol";\ncontract Harness { function a() external { L.onlyForTests(); } }' }
	expect(scan(files)).toEqual([])
	const sources = new Map(Object.entries(files).map(([file, source]) => [file, `${header}${source}`]))
	const production = findUnreachableCode(
		analyzeSolidity(compiler, sources),
		file => !file.startsWith('test/'),
		file => !file.startsWith('test/'),
	)
	expect(production.map(finding => [finding.file, finding.kind, finding.line - headerLines])).toEqual([['L.sol', 'unused-function', 1]])
})

test('unused public library functions are reported even when the library is used', () => {
	expect(single('library L { function used() internal {} function unusedPublic() public {} }', 'contract Example { function a() external { L.used(); } }')).toEqual([['unused-function', 1]])
})

test('a halt inside an external call or delegatecall returns to the caller, but a revert still propagates', () => {
	expect(
		single(
			'library L { function halts() public pure { assembly { return(0, 0) } } }',
			'contract Example {',
			'bool public x;',
			'function h() public pure { assembly { stop() } }',
			'function r() public pure { revert(); }',
			'function haltsOrReverts(bool y) public pure { if (y) revert(); assembly { stop() } }',
			'function a() external { this.h(); L.halts(); this.haltsOrReverts(x); x = true; }',
			'function b() external { h();',
			'x = true; }',
			'function c() external { this.r();',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 9],
		['after-terminator', 11],
	])
})

test('a caller classified before its halting callee is re-evaluated', () => {
	expect(single('contract Example {', 'bool public x;', 'function f() public { if (x) g(); revert(); }', 'function g() internal pure { assembly { return(0, 0) } }', 'function a() external { this.f(); x = true; }', 'function b() external { f();', 'x = true; }', '}')).toEqual([['after-terminator', 7]])
})

test('signatures hashed into type(I).interfaceId are in use', () => {
	expect(single('interface I { function f() external; function g() external; }', 'contract Example { function supportsInterface(bytes4 id) external pure returns (bool) { return id == type(I).interfaceId; } }')).toEqual([])
})

test('comparisons the operand type decides are reported', () => {
	expect(single('contract Example {', 'function a(uint256 u, uint8 small, int8 signed, uint256 limit) external pure returns (bool, bool, bool, bool, bool, bool) {', 'return (u >= 0,', '0 > u,', 'small <= type(uint8).max,', 'small == 256,', 'signed > -129,', 'u < limit);', '}', '}')).toEqual([
		['tautological-comparison', 3],
		['tautological-comparison', 4],
		['tautological-comparison', 5],
		['tautological-comparison', 6],
		['tautological-comparison', 7],
	])
})

test('conditions decided by an earlier check on the same path are reported', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a(uint256 value, bool flag) external {',
			'require(value > 0, "zero");',
			'if (value > 0) stored = 1;',
			'if (!flag) return;',
			'if (flag) stored = 2;',
			'value = stored;',
			'if (value > 0) stored = 3;',
			'}',
			'function b() external {',
			'if (stored == 1) { stored = 4; } else if (stored == 1) { stored = 5; }',
			'if (stored == 2) { stored = 6; } else { if (stored == 2) stored = 7; }',
			'}',
			'}',
		),
	).toEqual([
		['redundant-condition', 5],
		['redundant-condition', 7],
		['redundant-condition', 12],
	])
})

test('facts end at assignments and do not survive into loops that change their variables', () => {
	expect(single('contract Example {', 'uint256 public stored;', 'function a(uint256 value) external {', 'require(value < 10, "big");', 'for (uint256 i; i < 3; i++) { if (value < 10) stored = i; value += 5; }', 'if (value < 10) stored = 1;', '}', '}')).toEqual([])
})

test('write-only state variables are reported; read, compound-assigned, and public ones are not', () => {
	expect(
		single(
			'contract Example {',
			'uint256 private writeOnly;',
			'mapping(uint256 => uint256) internal writeOnlyMap;',
			'uint256 private counted;',
			'uint256 private readBack;',
			'uint256 public exposed;',
			'function a(uint256 v) external returns (uint256) { writeOnly = v; writeOnlyMap[v] = v; counted += 1; readBack = v; exposed = v; delete writeOnly; return readBack; }',
			'}',
		),
	).toEqual([
		['write-only-variable', 2],
		['write-only-variable', 3],
	])
})

test('struct fields never read are reported unless the struct crosses the ABI', () => {
	expect(
		single(
			'struct Internal { uint256 read;',
			'uint256 writtenOnly;',
			'uint256 neverTouched; }',
			'struct Exposed { uint256 a; uint256 b; }',
			'struct Hashed { uint256 a; uint256 b; }',
			'contract Example {',
			'mapping(uint256 => Internal) private records;',
			'function a(uint256 k) external returns (uint256) { records[k].writtenOnly = 1; return records[k].read; }',
			'function b() external pure returns (Exposed memory) { return Exposed(1, 2); }',
			'function c() external pure returns (bytes32) { return keccak256(abi.encode(Hashed(1, 2))); }',
			'}',
		),
	).toEqual([
		['unused-struct-field', 2],
		['unused-struct-field', 3],
	])
})

test('enum values nothing can produce are reported unless the enum takes outside values', () => {
	expect(
		single(
			'enum Internal { Default, Named,',
			'Never }',
			'enum Converted { A, B, C }',
			'enum Exposed { A, B, C }',
			'contract Example {',
			'Internal private state;',
			'function a(uint8 raw, Exposed input) external returns (bool) { state = Internal.Named; return state == Internal.Default && Converted(raw) == Converted.A && input == Exposed.A; }',
			'}',
		),
	).toEqual([['unused-enum-value', 2]])
})

test('unused imports are reported for each form of import', () => {
	const files = {
		'Types.sol': 'struct P { uint256 a; }\nlibrary Q { function q() internal pure returns (uint256) { return 1; } }',
		'Other.sol': 'library R { function r() internal pure returns (uint256) { return 2; } }',
		'Main.sol': ['import { P, Q } from "Types.sol";', 'import "Types.sol" as T;', 'import "Other.sol";', 'import "Types.sol";', 'contract Main { function a() external pure returns (uint256) { return Q.q(); } }'].join('\n'),
	}
	expect(scan(files, file => file === 'Main.sol')).toEqual([
		['unused-import', 1],
		['unused-import', 2],
		['unused-import', 3],
	])
})

test('assembly statements after a terminator and uncalled assembly functions are reported', () => {
	expect(
		single('contract Example {', 'function a(uint256 v) external pure returns (uint256 r) {', 'assembly {', 'function used(x) -> y { y := add(x, 1) }', 'function unused(x) -> y { y := x }', 'function recursive(x) -> y { y := recursive(x) }', 'if gt(v, 10) { revert(0, 0)', 'r := 1 }', 'r := used(v)', '}', '}', '}'),
	).toEqual([
		['unused-assembly-function', 5],
		['unused-assembly-function', 6],
		['after-terminator', 8],
	])
})

test('an import used only as the qualifier of a type path is used', () => {
	const files = { 'Types.sol': 'library Types { enum Kind { A, B } }', 'Main.sol': 'import { Types } from "Types.sol";\nimport "Types.sol" as T;\ncontract Main { function a(Types.Kind kind, T.Types.Kind other) external pure returns (bool) { return kind == other; } }' }
	expect(scan(files, file => file === 'Main.sol')).toEqual([])
})

test('else-if chain facts do not survive a condition with side effects', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public s;',
			'function bump() internal returns (bool) { s = 1; return false; }',
			'function a() external { if (s == 1) { s = 2; } else if (bump()) { s = 3; } else if (s == 1) { s = 4; } }',
			'function b(uint256 x) external { if (x == 1) { s = 2; } else if ((x = 1) == 0) { s = 3; } else if (x == 1) { s = 4; } }',
			'}',
		),
	).toEqual([])
})

test('struct fields read through assembly are not reported', () => {
	expect(single('struct Pair { uint256 a; uint256 b; }', 'contract Example {', 'function a() external pure returns (uint256 r) { Pair memory p = Pair(1, 2); assembly { r := mload(add(p, 32)) } }', '}')).toEqual([])
})

test('an import that a whole-file importer relies on is used', () => {
	const files = { 'C.sol': 'struct S { uint256 a; }', 'B.sol': 'import "C.sol";\ncontract B {}', 'A.sol': 'import "B.sol" as Bee;\ncontract A { function a(Bee.S memory s) external pure returns (uint256) { return s.a; } }' }
	expect(scan(files, file => file === 'B.sol')).toEqual([])
	const bare = { ...files, 'A.sol': 'import "B.sol";\ncontract A { function a(S memory s) external pure returns (uint256) { return s.a; } }' }
	expect(scan(bare, file => file === 'B.sol')).toEqual([])
})
