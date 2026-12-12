"""Maximum static gas over bytecode paths between cut points.

An abstract stack tracks pushed constants, enough to resolve internal-call return
addresses and the dispatcher of a known calldata selector. Both sides of every JUMPI
whose condition is not a folded constant are explored. Paths that end in REVERT or INVALID
cannot be part of a successful execution and are dropped. Named loop headers carry an
explicit visit bound; any other cycle is an error. A JUMP to an unknown address (the
enclosing function's return) ends the path at key ``ret<pc>``. A tariff maps an opcode,
or a ``(pc, opcode)`` pair for a specific instruction, to its charged gas; reaching an end
through an opcode without a tariff is an error.
"""
import sys

sys.setrecursionlimit(100000)
ARITY = {0x00:(0,0),0x01:(2,1),0x02:(2,1),0x03:(2,1),0x04:(2,1),0x05:(2,1),0x06:(2,1),0x07:(2,1),0x08:(3,1),0x09:(3,1),0x0a:(2,1),0x0b:(2,1),
 0x10:(2,1),0x11:(2,1),0x12:(2,1),0x13:(2,1),0x14:(2,1),0x15:(1,1),0x16:(2,1),0x17:(2,1),0x18:(2,1),0x19:(1,1),0x1a:(2,1),0x1b:(2,1),0x1c:(2,1),0x1d:(2,1),
 0x20:(2,1),0x30:(0,1),0x31:(1,1),0x32:(0,1),0x33:(0,1),0x34:(0,1),0x35:(1,1),0x36:(0,1),0x37:(3,0),0x38:(0,1),0x39:(3,0),0x3a:(0,1),0x3b:(1,1),0x3c:(4,0),0x3d:(0,1),0x3e:(3,0),0x3f:(1,1),
 0x40:(1,1),0x41:(0,1),0x42:(0,1),0x43:(0,1),0x44:(0,1),0x45:(0,1),0x46:(0,1),0x47:(0,1),0x48:(0,1),0x49:(1,1),0x4a:(0,1),
 0x50:(1,0),0x51:(1,1),0x52:(2,0),0x53:(2,0),0x54:(1,1),0x55:(2,0),0x56:(1,0),0x57:(2,0),0x58:(0,1),0x59:(0,1),0x5a:(0,1),0x5b:(0,0),0x5c:(1,1),0x5d:(2,0),0x5e:(3,0),0x5f:(0,1),
 0xa0:(2,0),0xa1:(3,0),0xa2:(4,0),0xa3:(5,0),0xa4:(6,0),0xf0:(3,1),0xf1:(7,1),0xf2:(7,1),0xf3:(2,0),0xf4:(6,1),0xf5:(4,1),0xfa:(6,1),0xfd:(2,0),0xfe:(0,0),0xff:(1,0)}


M = 2**256


def fold(op, a, calldata):
    """Constant-fold the operations that select a function from known calldata."""
    if op == 0x36:
        return None if calldata is None else len(calldata)
    if op == 0x35:
        if calldata is None or a[0] is None:
            return None
        return int.from_bytes(calldata[a[0]:a[0] + 32].ljust(32, b'\0'), 'big')
    if any(x is None for x in a) or not a:
        return None
    x = a[0]
    y = a[1] if len(a) > 1 else None
    table = {0x01: lambda: (x + y) % M, 0x03: lambda: (x - y) % M, 0x10: lambda: int(x < y),
             0x11: lambda: int(x > y), 0x14: lambda: int(x == y), 0x15: lambda: int(x == 0),
             0x16: lambda: x & y, 0x17: lambda: x | y, 0x19: lambda: M - 1 - x,
             0x1b: lambda: (y << x) % M if x < 256 else 0, 0x1c: lambda: y >> x if x < 256 else 0}
    return table[op]() if op in table else None


def decode(code):
    ins = {}
    pc = 0
    while pc < len(code):
        op = code[pc]
        n = op - 0x5f if 0x60 <= op <= 0x7f else 0
        ins[pc] = (op, int.from_bytes(code[pc + 1:pc + 1 + n], 'big') if n else None, pc + 1 + n)
        pc += 1 + n
    return ins


def explore(code, start, ends, tariff, stack=(), loops=None, calldata=None):
    """Return ({end: (max cost, witness pcs)}, number of distinct states)."""
    ins = decode(code)
    loops = dict(loops or {})
    headers = sorted(loops)
    memo = {}
    active = set()
    seen = set()

    def merge(into, key, cost, trail):
        if cost > into.get(key, (-1,))[0]:
            into[key] = (cost, trail)

    def state(pc, stack, counts, first):
        key = (pc, stack, counts, first)
        if key in memo:
            return memo[key]
        if key in active:
            raise ValueError(f'Unbounded cycle through {pc}')
        active.add(key)
        result = {}
        cost, trail, missing = 0, (), None
        while True:
            if pc in ends and not (first and pc == start):
                if missing:
                    raise ValueError(f'No tariff for opcode {missing[0]:#x} at {missing[1]}')
                merge(result, pc, cost, trail)
                break
            first = False
            if pc in loops:
                i = headers.index(pc)
                if counts[i] + 1 > loops[pc]:
                    break
                counts = counts[:i] + (counts[i] + 1,) + counts[i + 1:]
            op, arg, nxt = ins[pc]
            seen.add(pc)
            trail = trail + (pc,)
            if op in (0xfd, 0xfe):
                break
            if op not in tariff:
                missing = missing or (op, pc)
            cost += tariff.get((pc, op), tariff.get(op, 0))
            if op in (0x00, 0xf3):
                if missing:
                    raise ValueError(f'No tariff for opcode {missing[0]:#x} at {missing[1]}')
                merge(result, 'stop', cost, trail)
                break
            if 0x5f <= op <= 0x7f:
                stack = stack + (arg if op > 0x5f else 0,)
            elif 0x80 <= op <= 0x8f:
                k = op - 0x7f
                stack = stack + ((stack[-k] if len(stack) >= k else None),)
            elif 0x90 <= op <= 0x9f:
                k = op - 0x8f
                s = list((None,) * max(0, k + 1 - len(stack)) + stack)
                s[-1], s[-1 - k] = s[-1 - k], s[-1]
                stack = tuple(s)
            elif op in (0x56, 0x57):
                target = stack[-1] if stack else None
                if target is None:
                    if op == 0x57:
                        raise ValueError(f'Unresolved JUMPI at {pc}')
                    if missing:
                        raise ValueError(f'No tariff for opcode {missing[0]:#x} at {missing[1]}')
                    merge(result, f'ret{pc}', cost, trail)
                    break
                condition = stack[-2] if op == 0x57 and len(stack) >= 2 else None
                stack = stack[:-1] if op == 0x56 else stack[:-2]
                branches = [target] if op == 0x56 else (
                    [target, nxt] if condition is None else [target if condition else nxt])
                for nextpc in branches:
                    if ins[nextpc][0] != 0x5b and nextpc != nxt:
                        raise ValueError(f'Jump to non-JUMPDEST {nextpc}')
                    for end, (more, rest) in state(nextpc, stack, counts, False).items():
                        if missing:
                            raise ValueError(f'No tariff for opcode {missing[0]:#x} at {missing[1]}')
                        merge(result, end, cost + more, trail + rest)
                break
            else:
                pops, pushes = ARITY[op]
                args = stack[len(stack) - pops:][::-1] if pops <= len(stack) else (None,) * pops
                value = fold(op, args, calldata)
                stack = stack[:max(0, len(stack) - pops)] + ((value,) if pushes else ())
            pc = nxt
        active.discard(key)
        memo[key] = result
        return result

    result = state(start, tuple(stack), tuple(0 for _ in headers), True)
    explore.seen = seen
    return result, len(memo)
