"""Compile the initializer dependency slice from the pinned helper sources.

Some earlier modules collect independent INV-39 results. Keep only the
declarations needed here, preserving their statements and proofs byte for byte.
All projected modules are recompiled against the fresh model.
"""
from functools import cache as memoize
import hashlib
import runpy
import subprocess

base = runpy.run_path("replay_support.py")
cache, scratch, lean = (base[name] for name in ("cache", "scratch", "lean"))
rows, repo, visit = (base[name] for name in ("rows", "repo", "visit"))


def pinned(name):
    row = rows[name]
    data = (cache / f"{name}.lean").read_bytes()
    if hashlib.sha256(data).hexdigest() != row["sha256"] or data != (repo / row["path"]).read_bytes():
        raise SystemExit(f"Initializer helper pin mismatch: {name}")
    return data.decode().splitlines(keepends=True)


# The line ranges are 1-based, inclusive, against the checked manifest hash.
projections = {
    "Inv39Public": (["Inv39InitBinding"], [(3, 11)], "end Inv39.Child"),
    "Inv39Authority": (["Inv39InitBinding"], [(2, 6)], "end Inv39"),  # +1: docstring added by 39eaa45433
    "Inv39RepeatBinding": (["Inv39InitBinding"], [(3, 6)], "end Inv39.Init.Repeat"),
    "Inv39MarkerSteps": (["Inv39RepeatBinding", "Inv32Assign", "Inv32QuoteGuard", "Inv39Fold"], [(3, None)], ""),
    "Inv39MarkerExecution": (["Inv39InitBinding", "Inv39Fold"], [(3, 48), (67, 83), (163, 188)], "end Inv39.Init.Marker"),
    "Inv39AuthSeq": (["Inv39InitBinding"], [(2, 4)], "end Inv39.Auth"),
    "Inv39MarkerPrefixTools": (["Inv39MarkerExecution", "Inv39AuthSeq"], [(2, None)], ""),
    "Inv39DecimalBoundReject": (["Inv39DecimalBoundExec", "Inv45FuelMonotonicity"], [(4, None)], ""),
    "Inv39DecimalBound": (["Inv39DecimalBoundReject", "Inv39InitDecimal"], [(3, 104)], "end Inv39.DecimalBound"),  # +1: PR3 migration proof edit
    "Inv39MarkerSuffixCertificate": (["Inv39MarkerSteps"], [(2, 22)], "end ActualSuffix\nend Inv39.Init.Marker"),
    "Inv39MarkerSuffixConversion": (["Inv39MarkerSuffixCertificate", "Inv39DecimalBound"], [(2, None)], ""),
    "Inv39MarkerSuffixEffects": (["Inv39MarkerSuffixCertificate", "Inv08AuthorityMemory"], [(2, 91)], "end Inv39.Init.Marker.ActualSuffix"),  # -1: PR3 migration lint edit
    "Inv39MarkerSuffix": (["Inv39MarkerSuffixConversion", "Inv39MarkerSuffixEffects"], [(3, 13)], "end Inv39.Init.Marker.ActualSuffix"),
}
built = set()


@memoize
def sliced(name):
    return name in projections or any(sliced(dep) for dep in rows[name]["imports"])


def build(name):
    if name in built:
        return
    if name in projections:
        imports, ranges, ending = projections[name]
        lines = pinned(name)
        data = "".join(f"import {dep}\n" for dep in imports)
        data += "".join("".join(lines[start - 1:stop]) for start, stop in ranges)
        data += f"\n{ending}\n"
    else:
        imports = rows[name]["imports"]
        if not sliced(name):
            visit(name)
            return
        data = "".join(pinned(name))
    for dep in imports:
        build(dep)
    source = scratch / f"{name}.lean"
    source.write_text(data)
    print(f"Build initializer proof slice: {name}", flush=True)
    subprocess.run([lean, f"--root={scratch}", "-s", "131072", "-DmaxRecDepth=32768",
                    "-o", source.with_suffix(".olean"), source], check=True)
    built.add(name)


for module in ("Inv39Public", "Inv39Authority", "Inv39MarkerExecution", "Inv39MarkerPrefixTools", "Inv39MarkerSuffix"):
    build(module)
