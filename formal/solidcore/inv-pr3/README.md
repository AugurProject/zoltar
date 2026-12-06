# Reviewed PR3 migration inputs

Many invariant replays authenticate current proof and driver files by byte equality with a historical Zoltar revision. The move to [DarkFlorist/solidity-lean](https://github.com/DarkFlorist/solidity-lean) `64889b3f72f0a773f92d17fcc5f7409c12549626` and Lean 4.36.0 changes some of those files. [`pr3_reviewed.py`](pr3_reviewed.py) lets those replays accept the reviewed migrated bytes without weakening any other equality check.

[`sources.json`](sources.json) lists each migrated file under `formal/solidcore/` with two SHA-256 digests. `historical` is the digest of its bytes at the pre-migration commit `base`. `migrated` is the digest of its reviewed bytes after the migration. The rules are exact and fail closed:

- An unlisted path authenticates only when its current bytes equal its historical bytes. The loader rejects any entry for Solidity sources, `docs/` or a path outside `formal/solidcore/`, so baseline evidence keeps exact equality.
- A listed path authenticates only when its historical bytes have the listed historical digest and its current bytes have the listed migrated digest. Unmigrated bytes are rejected.
- A replay with its own audited comparison, such as the INV-51 documentation revision, passes it as `inner`. That comparison is applied to the pre-migration bytes at `base`.
- `drift` replaces `git diff --name-only REVISION -- PATHSPEC...` and omits only listed paths whose two digests match.
- `build_bytes` and `overlay` give replays that compile or run archived sources the reviewed migrated bytes in place of an archived file whose bytes have the listed historical digest. Archived files at any other revision are left unchanged.

[`lineage.json`](lineage.json) covers proof and driver files that committed branch history changed after a replay's baseline, before the migration base. Each entry bridges one exact older blob, or `null` for a file added after the baseline, to the file's exact bytes at `base`. It records the change kind (`documentation`, `compiler-pin`, `proof-refactor`, `pin-refresh`, `checker-extension` or `added-after-baseline`), the commits between, the baseline revisions that pin the older blob, and a review note. A bridged file authenticates only when its current bytes are the base bytes, or their listed migrated bytes. The loader refuses evidence paths and entries without provenance, and a test checks every digest and commit list against Git.

Shell replays use the same rules through the command line, run from the repository root:

```sh
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py check REVISION PATH...
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py clean REVISION PATHSPEC...
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py overlay TREE
```

## Registering the migration

Once the migration's edits are final, run [`register.py`](register.py) from the repository root. It never runs Lean or Lake. It lists a changed file only if one of these holds:

- Its bytes equal the pre-migration bytes after the pin substitutions (Lean 4.28.0 to 4.36.0, the Lean commit and the SolidCore revisions) and a digest map. The map contains the pairs already listed and the `old new` pairs in `--digest-map` files, such as SolidCore source and object digests.
- An `--attest` file lists the exact `sha256  path` of its reviewed bytes. The Lean build owner attests the Lean sources it compiled, and the reviewer attests structural driver edits.

Every other changed file stays unlisted and is reported, so a replay that compares it with a baseline fails.

```sh
python3 -B formal/solidcore/inv-pr3/register.py --attest LEAN_SHA256SUMS --attest DRIVER_SHA256SUMS \
  --digest-map SOLIDCORE_DIGESTS --write
python3 -B -m unittest discover -s formal/solidcore/inv-pr3
```
