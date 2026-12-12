"""Shared, content-addressed cache of individual Lean compiler invocations.

The front end stands in for `lean` and forwards every call it does not cache
to the next compiler (`LEAN_CACHE_NEXT`, normally the build owner's locking
wrapper). A compile is reused only when every input that can affect its result
matches a stored entry exactly: compiler and toolchain contents, normalized
arguments, module name, source bytes, the bytes of every module in the
transitive import closure as it resolves on the current `LEAN_PATH`, and the
`LEAN_*` environment. A mismatch, a damaged entry or anything this module
cannot authenticate is a miss or a bypass, never a failure.

Each successful compile is stored atomically on its own as soon as it
finishes, so a later failure in the same replay does not discard it. Failed or
partial compiles are never stored. Replay acceptance is not this module's job:
runners still check outputs, axioms and evidence exactly as before.

Usage:
  lean_cache.py exec -- LEAN_ARGS...     front end (install as `lean`)
  lean_cache.py manifest OUT --authenticated-by SEALED --root DIR...
                         [--extra FILE...]
                                         record an authenticated library
  lean_cache.py promote SOURCE TARGET    merge one store into another
  lean_cache.py verify STORE             re-hash every stored entry

Environment:
  LEAN_CACHE_NEXT       compiler to run on a miss or bypass (required)
  LEAN_CACHE_STORE      cache directory; unset means pure pass-through
  LEAN_CACHE_TOOLCHAIN  real toolchain prefix (bin/lean, lib/lean)
  LEAN_CACHE_LIBRARIES  os.pathsep list of library manifests (see below)
  LEAN_CACHE_SOURCES    os.pathsep list of OLEAN_ROOT=SOURCE_ROOT for local
                        olean directories built from those sources; the
                        sources must pass the same checks as a compiled source
  LEAN_CACHE_LOG        optional file that receives the decision log too
  LEAN_CACHE_VERIFY=1   compile even on a hit and report any difference

A library manifest records an immutable prebuilt library, such as the
SolidCore build with Mathlib and its other Lake packages: its olean roots in
search order and the digest of every file under them (all module parts,
including `.olean.server`, `.olean.private` and `.ir`), the native libraries
beside each root, and any extra files such as the Lake manifest. An import
that resolves into a manifest root is keyed by the manifest's digest, which
covers the library's whole dependency closure. The front end bypasses the
cache unless the roots still match the manifest file for file, appear on
`LEAN_PATH` in exactly the recorded order, and no other root shadows one of
their modules. A stat change triggers a full re-hash, memoized in the store.

A manifest is built only from roots that the build owner's sealed manifest
authenticates (`authenticated: true`, each root's package at its pinned
revision). The tree digest of every root is recomputed from the recorded file
digests and must equal the sealed one; the manifest records the sealed
manifest's digest, and loading fails if that file has changed.
"""
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FORMAT = 1
# Placeholders for the source path in recorded output: as given on the
# command line or resolved, in plain diagnostics or JSON-escaped.
PLACEHOLDERS = (b'\x00SRC:arg\x00', b'\x00SRC:real\x00', b'\x00SRC:arg:json\x00', b'\x00SRC:real:json\x00')
# Flags that take a value, mapped to their role. Output flags name files the
# compile writes; their paths are normalized out of the key.
OUTPUT_FLAGS = {'-o': 'olean', '-i': 'ilean', '-c': 'c', '-b': 'bc'}
VALUE_FLAGS = {'-D', '-s', '-j', '-R', '-M'}
LONG_FLAGS = {'--root': '-R', '--tstack': '-s', '--threads': '-j', '--memory': '-M'}
PLAIN_FLAGS = {'--json'}
MODULE_SUFFIXES = ('.olean', '.olean.server', '.olean.private', '.ir', '.ir.sig')
NATIVE_SUFFIXES = ('.so', '.dylib', '.dll', '.a')
# Source text that can make elaboration read the file system, the environment
# or a process, or that defines elaboration-time code doing so. Conservative:
# a match only costs a recompile.
TAINT = re.compile(rb'#eval|\brun_cmd\b|\brun_elab\b|\brun_meta\b|\binitialize\b|builtin_initialize'
                   rb'|include_str|\bIO\b|\bSystem\b|\bProcess\b|\bFS\b|readFile|readBinFile|getEnv'
                   rb'|\bunsafe\b|implemented_by|evalConst')
NAME = re.compile(r'[^\s.«»]+|«[^»]*»')
HEADER_WORDS = {'module', 'prelude', 'import', 'public', 'private', 'meta', 'all', 'runtime'}
RAW_STRING = re.compile(r'r#*"')
IDENT_CHAR = re.compile(r'[\w.!?\'₀-₉ₐ-ₜ]')
CHAR_LITERAL = re.compile(r"'(?:\\.|[^\\'\n])'")
# The constructor self-check that ends every generated Solidity model, after
# string literals are blanked. Its value is a `String`, so evaluating it runs
# no IO action; only the module name may vary.
MODEL_SELF_CHECK = re.compile(
    r'^#eval match SolidCore\.Solidity\.TypeCheck\.CheckedInput\.contract '
    r'SolidCore\.Solidity\.\w+\.importedSourceUnit "" with\n'
    r'[ ]+\| \.ok contract => if \(contract\.program\.constructorFunctionFor\? contract\.decl\)\.isSome '
    r'then "" else ""\n'
    r'[ ]+\| \.error e => "" \+\+ reprStr e\s*\Z', re.M)


class Bypass(Exception):
    """This invocation cannot be authenticated; run it without the cache."""


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def file_sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as stream:
        for block in iter(lambda: stream.read(1 << 20), b''):
            digest.update(block)
    return digest.hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':')).encode()


def log(kind, module, reason):
    """Record a cache decision. With LEAN_CACHE_LOG set it goes only to that file,
    so the compiler's own stdout and stderr reach the caller byte for byte."""
    line = f'CACHE {kind} {module} {reason}'
    target = os.environ.get('LEAN_CACHE_LOG')
    if target:
        with open(target, 'a') as stream:
            stream.write(f'{time.strftime("%H:%M:%S")}\t{line}\n')
    else:
        print(line, file=sys.stderr, flush=True)


# ---------------------------------------------------------------- arguments

def parse_args(args):
    """Split a compile command line into its source, outputs and the rest.

    Returns (source, outputs {role: path}, root or None, normalized argv).
    Raises Bypass for anything that is not a plain file compile.
    """
    source, root, outputs, normalized = None, None, {}, []
    index = 0
    while index < len(args):
        arg = args[index]
        flag, value = arg, None
        if arg.startswith('--') and '=' in arg:
            flag, value = arg.split('=', 1)
            if flag not in LONG_FLAGS:
                raise Bypass(f'unsupported flag {flag}')
            flag = LONG_FLAGS[flag]
        elif arg in PLAIN_FLAGS:
            normalized.append(arg)
            index += 1
            continue
        elif arg.startswith('-') and len(arg) > 2 and arg[:2] in set(OUTPUT_FLAGS) | VALUE_FLAGS:
            flag, value = arg[:2], arg[2:]
        elif arg.startswith('-'):
            if arg not in set(OUTPUT_FLAGS) | VALUE_FLAGS:
                raise Bypass(f'unsupported flag {arg}')
            if index + 1 >= len(args):
                raise Bypass(f'missing value for {arg}')
            index += 1
            value = args[index]
        else:
            if source is not None or not arg.endswith('.lean'):
                raise Bypass('not a single .lean source')
            source = arg
            normalized.append('<source>')
            index += 1
            continue
        if flag in OUTPUT_FLAGS:
            role = OUTPUT_FLAGS[flag]
            if role in outputs:
                raise Bypass(f'repeated {flag}')
            outputs[role] = value
            normalized += [flag, f'<{role}>']
        elif flag == '-R':
            if root is not None:
                raise Bypass('repeated root')
            root = value
            normalized += ['-R', '<root>']
        else:
            normalized += [flag, value]
        index += 1
    if source is None:
        raise Bypass('no source')
    return source, outputs, root, normalized


def module_name(source, root):
    path = Path(os.path.realpath(source))
    if root is None:
        return f'<noroot>:{path.name}'
    try:
        relative = path.relative_to(os.path.realpath(root))
    except ValueError:
        raise Bypass('source outside root')
    return '.'.join(relative.with_suffix('').parts)


# ------------------------------------------------------------------ headers

def header_tokens(text):
    """Whitespace-separated tokens from the start of a source, skipping comments.

    Lazy, so a caller that stops at the end of the import header never reads
    the body. An unterminated block comment ends the token stream.
    """
    index, length = 0, len(text)
    while index < length:
        if text[index].isspace():
            index += 1
        elif text.startswith('/-', index):
            depth, index = 1, index + 2
            while depth and index < length:
                if text.startswith('/-', index):
                    depth, index = depth + 1, index + 2
                elif text.startswith('-/', index):
                    depth, index = depth - 1, index + 2
                else:
                    index += 1
            if depth:
                return
        elif text.startswith('--', index):
            end = text.find('\n', index)
            index = length if end < 0 else end
        else:
            end = index
            while end < length and not text[end].isspace() and not text.startswith(('--', '/-'), end):
                end += 1
            yield text[index:end]
            index = end


def header_prefix(tokens):
    """The leading tokens that can belong to an import header, plus one more."""
    out = []
    for token in tokens:
        out.append(token)
        if token not in HEADER_WORDS and (not out[:-1] or out[-2] not in ('import', 'all')):
            break
    return out


def header_imports(data):
    """Direct imports of a source header, including the implicit `Init`."""
    try:
        tokens = header_prefix(header_tokens(data.decode()))
    except UnicodeDecodeError:
        raise Bypass('source is not UTF-8')
    imports, prelude, index = [], False, 0
    if tokens[:1] == ['module']:
        raise Bypass('module-system source')
    if tokens[:1] == ['prelude']:
        prelude, index = True, 1
    while index < len(tokens) and tokens[index] == 'import':
        name = tokens[index + 1] if index + 1 < len(tokens) else ''
        if name in ('all', 'runtime', 'public', 'meta', 'private') or not all(
                NAME.fullmatch(part) for part in name.split('.')):
            raise Bypass(f'unsupported import {name!r}')
        imports.append(name)
        index += 2
    if index < len(tokens) and tokens[index] in ('public', 'meta', 'private'):
        raise Bypass(f'unsupported import modifier {tokens[index]}')
    return imports if prelude else ['Init'] + imports


def code_only(text):
    """Source text with comments, plain string literals and char literals blanked.

    Interpolated strings (`s!"…{e}…"` and the like) keep their text, because
    their braces hold code. Raw strings (`r"…"`, `r#"…"#`) are blanked up to
    their matching closing quote. A source with an unterminated literal or
    comment is returned unchanged, so nothing can be hidden from the scan by a
    misparse.
    """
    out, index, length = [], 0, len(text)
    while index < length:
        raw = RAW_STRING.match(text, index)
        if raw and (index == 0 or not IDENT_CHAR.match(text[index - 1])):
            closing = '"' + '#' * (len(raw.group(0)) - 2)
            end = text.find(closing, raw.end())
            if end < 0:
                return text
            out.append('""')
            index = end + len(closing)
            continue
        if text.startswith('/-', index):
            depth, index = 1, index + 2
            while depth and index < length:
                if text.startswith('/-', index):
                    depth, index = depth + 1, index + 2
                elif text.startswith('-/', index):
                    depth, index = depth - 1, index + 2
                else:
                    index += 1
            if depth:
                return text
            out.append(' ')
        elif text.startswith('--', index):
            end = text.find('\n', index)
            index = length if end < 0 else end
        elif text[index] == '"':
            end = index + 1
            while end < length and text[end] != '"':
                end += 2 if text[end] == '\\' else 1
            if end >= length:
                return text
            interpolated = index > 0 and text[index - 1] == '!'
            out.append(text[index:end + 1] if interpolated else '""')
            index = end + 1
        elif text[index] == "'" and (index == 0 or not IDENT_CHAR.match(text[index - 1])) \
                and (match := CHAR_LITERAL.match(text, index)):
            out.append("' '")
            index = match.end()
        else:
            out.append(text[index])
            index += 1
    return ''.join(out)


def library_imports(data):
    """Direct imports of a library source header, module system included."""
    tokens = header_prefix(header_tokens(data.decode()))
    imports, prelude, index = [], False, 0
    if tokens[:1] == ['module']:
        index = 1
    if tokens[index:index + 1] == ['prelude']:
        prelude, index = True, index + 1
    while index < len(tokens):
        start = index
        while index < len(tokens) and tokens[index] in ('public', 'private', 'meta'):
            index += 1
        if tokens[index:index + 1] != ['import']:
            index = start
            break
        index += 1
        if tokens[index:index + 1] == ['all']:
            index += 1
        name = tokens[index] if index < len(tokens) else ''
        if not name or not all(NAME.fullmatch(part) for part in name.split('.')):
            return None
        imports.append(name)
        index += 1
    return imports if prelude else ['Init'] + imports


def tainted(data):
    """The first token that makes a source unsafe to cache, if any.

    Comments and string literals do not count. The one `#eval` the Solidity
    model generator appends, a pure `String` self-check, is allowed: its
    output is recorded and replayed like any other message.
    """
    try:
        text = code_only(data.decode())
    except UnicodeDecodeError:
        return 'non-UTF-8 text'
    text = MODEL_SELF_CHECK.sub('', text)
    match = TAINT.search(text.encode())
    return match.group(0).decode() if match else None


# --------------------------------------------------------------- libraries

def native_files(root):
    """Native libraries Lake places beside an olean root (lib/lean -> lib)."""
    parent = Path(root).parent
    return sorted(str(p) for p in parent.iterdir()
                  if p.is_file() and (p.suffix in NATIVE_SUFFIXES or '.so.' in p.name))


def walk_files(root):
    """Regular files under root, as sorted relative paths (fast, no symlink loops)."""
    found = []

    def visit(directory, prefix):
        with os.scandir(directory) as entries:
            for entry in entries:
                if entry.is_dir(follow_symlinks=True):
                    visit(entry.path, f'{prefix}{entry.name}/')
                elif entry.is_file(follow_symlinks=True):
                    found.append(f'{prefix}{entry.name}')
    if Path(root).is_dir():
        visit(root, '')
    return sorted(found)


def library_files(roots, extras):
    """Every file a manifest covers, as (label, absolute path), in a fixed order."""
    files = []
    for index, root in enumerate(roots):
        if not Path(root).exists():
            continue  # Lean skips a missing search-path entry; manifests record it as absent.
        files += [(f'root{index}/{relative}', f'{root}/{relative}') for relative in walk_files(root)]
        files += [(f'native{index}/{Path(p).name}', p) for p in native_files(root)]
    files += [(f'extra/{Path(p).name}', p) for p in extras]
    return files


def stat_row(path):
    st = os.stat(path)
    return [st.st_size, st.st_mtime_ns, st.st_ctime_ns, st.st_ino]


def module_of(relative):
    """(module name, part suffix) of a file under an olean root."""
    directory, _, name = relative.rpartition('/')
    stem, dot, suffix = name.partition('.')
    module = '.'.join(filter(None, directory.split('/') + [stem]))
    return module, dot + suffix


def manifest_body(manifest):
    return {k: v for k, v in manifest.items() if k != 'digest'}


def sealed_tree(manifest_files, index, root):
    """The sealed manifest's tree digest of one root, from recorded file digests.

    It covers every `*.olean*`, `*.ilean` and `*.ir` file, as
    sha256(json.dumps(sorted([(relative path, sha256)]))).
    """
    prefix = f'root{index}/'
    rows = [(label[len(prefix):], digest) for label, digest in manifest_files.items()
            if label.startswith(prefix) and (fnmatch.fnmatch(Path(label).name, '*.olean*')
                                             or label.endswith(('.ilean', '.ir')))]
    return sha256(json.dumps(sorted(rows)).encode()), len(rows)


def check_sealed(sealed_path, roots, files):
    sealed = json.loads(Path(sealed_path).read_text())
    if sealed.get('authenticated') is not True:
        raise SystemExit(f'{sealed_path} is not authenticated')
    declared = {os.path.realpath(r): row for r, row in sealed['roots'].items()}
    if set(declared) != set(roots):
        raise SystemExit(f'roots differ from {sealed_path}: {sorted(set(declared) ^ set(roots))}')
    for index, root in enumerate(roots):
        row = declared[root]
        if row.get('dirty') is not False:
            raise SystemExit(f'sealed root is dirty or unchecked: {root}')
        tree, count = sealed_tree(files, index, root)
        if tree != row['tree'] or count != row['files']:
            raise SystemExit(f'tree digest of {root} differs from {sealed_path}')
    return declared, {'path': os.path.realpath(sealed_path), 'sha256': file_sha256(sealed_path),
                      'packages': {root: declared[root].get('package') for root in roots}}


def import_graph(roots, labels, declared):
    """Module -> [root index, direct imports or None] for the first copy of each module.

    Imports come from the clean source checkout the sealed manifest names for
    each root (Lake builds every module from it); a module without a readable
    source records None, which makes any compile that reaches it check the
    whole library.
    """
    graph = {}
    for label in labels:
        if not label.startswith('root') or not label.endswith('.olean'):
            continue
        tag, _, relative = label.partition('/')
        index = int(tag[4:])
        module, _ = module_of(relative)
        if module in graph:
            continue
        source = declared[roots[index]].get('source')
        imports = None
        if source:
            path = Path(source, relative).with_suffix('.lean')
            try:
                imports = library_imports(path.read_bytes())
            except (OSError, UnicodeDecodeError, Bypass):
                imports = None
        graph[module] = [index, imports]
    return graph


def module_parts(labels):
    """'<root index>:<module>' -> sorted file suffixes of that module in that root."""
    parts = {}
    for label in labels:
        tag, _, relative = label.partition('/')
        if tag.startswith('root'):
            module, suffix = module_of(relative)
            parts.setdefault(f'{tag[4:]}:{module}', []).append(suffix)
    return {key: sorted(value) for key, value in sorted(parts.items())}


def build_manifest(roots, extras, sealed_path):
    roots = [os.path.realpath(r) for r in roots]
    extras = [os.path.realpath(e) for e in extras]
    if len(set(roots)) != len(roots) or not roots:
        raise SystemExit('manifest roots must be distinct and non-empty')
    files = library_files(roots, extras)
    digests = {label: file_sha256(path) for label, path in files}
    declared, authentication = check_sealed(sealed_path, roots, digests)
    manifest = {
        'format': FORMAT,
        'kind': 'lean-library',
        'version': 2,
        'roots': roots,
        'extras': extras,
        'absent': [root for root in roots if not Path(root).exists()],
        'files': digests,
        'stats': {label: stat_row(path) for label, path in files},
        'modules': import_graph(roots, digests, declared),
        'parts': module_parts(digests),
        'authentication': authentication,
    }
    manifest['digest'] = sha256(canonical(manifest_body(manifest)))
    return manifest


def label_path(manifest, label):
    tag, _, relative = label.partition('/')
    if tag == 'extra':
        return next(p for p in manifest['extras'] if Path(p).name == relative)
    if tag.startswith('native'):
        return str(Path(manifest['roots'][int(tag[6:])]).parent / relative)
    return f'{manifest["roots"][int(tag[4:])]}/{relative}'


def load_library(path, store):
    """Load a manifest and check what does not depend on the compile: its own
    digest, the sealed manifest it was built from, and that absent roots stay absent.

    Recomputing the digest of a large manifest is slow, so a verified manifest
    file is remembered in the store by the SHA-256 of its exact bytes.
    """
    try:
        raw = Path(path).read_bytes()
        manifest = json.loads(raw)
        if manifest.get('format') != FORMAT or manifest.get('kind') != 'lean-library' \
                or manifest.get('version') != 2:
            raise Bypass(f'not a version 2 library manifest: {path}')
        memo = Path(store) / f'v{FORMAT}/manifests/{sha256(raw)}.json'
        if not (memo.is_file() and json.loads(memo.read_text()).get('digest') == manifest['digest']):
            if sha256(canonical(manifest_body(manifest))) != manifest['digest']:
                raise Bypass(f'library manifest damaged: {path}')
            atomic_write(memo, canonical({'digest': manifest['digest']}))
        authentication = manifest['authentication']
        if file_sha256(authentication['path']) != authentication['sha256']:
            raise Bypass(f'sealed manifest changed since {path} was built')
        if any(Path(root).exists() for root in manifest['absent']):
            raise Bypass(f'absent library root now exists: {path}')
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise Bypass(f'library manifest unusable: {path}: {error}')
    manifest['_names'] = {}
    for key, suffixes in manifest['parts'].items():
        index, _, module = key.partition(':')
        if '.olean' in suffixes:
            manifest['_names'].setdefault(manifest['roots'][int(index)], set()).add(module)
    return manifest


def check_library(manifest, direct, toolchain_names):
    """Check the files of the library modules this compile can load.

    Follows the recorded import graph from the directly imported library
    modules. Each reached module's files must be exactly the recorded set (no
    part added or removed), no earlier library root may hold another copy, and
    each file must have its recorded stat or, after a stat change, its
    recorded digest. Native libraries and extra files are always checked. If
    the graph cannot be followed, every file of the library is checked.
    """
    graph = manifest['modules']
    reached, pending, complete = set(), list(direct), True
    while pending:
        module = pending.pop()
        if module in reached:
            continue
        if module not in graph:
            if module in toolchain_names:
                continue
            complete = False
            break
        reached.add(module)
        if graph[module][1] is None:
            complete = False
            break
        pending += graph[module][1]
    labels = [l for l in manifest['files'] if not l.startswith('root')]
    if complete:
        listings = {}
        for module in sorted(reached):
            index = graph[module][0]
            path = module.replace('.', '/')
            suffixes = manifest['parts'].get(f'{index}:{module}', [])
            labels += [f'root{index}/{path}{suffix}' for suffix in suffixes]
            directory, _, stem = path.rpartition('/')
            folder = os.path.join(manifest['roots'][index], directory)
            if folder not in listings:
                groups = {}
                try:
                    with os.scandir(folder) as entries:
                        for entry in entries:
                            name, dot, suffix = entry.name.partition('.')
                            if dot and entry.is_file():
                                groups.setdefault(name, set()).add(dot + suffix)
                except FileNotFoundError:
                    pass
                listings[folder] = groups
            if listings[folder].get(stem, set()) != set(suffixes):
                raise Bypass(f'library module files changed: {module}')
            for earlier in manifest['roots'][:index]:
                if (Path(earlier) / module.replace('.', '/')).with_suffix('.olean').exists():
                    raise Bypass(f'library module {module} is shadowed in {earlier}')
    else:
        files = library_files(manifest['roots'], manifest['extras'])
        if sorted(label for label, _ in files) != sorted(manifest['files']):
            raise Bypass('library file set changed since its manifest')
        labels = [label for label, _ in files]
    for label in labels:
        path = label_path(manifest, label)
        try:
            same = stat_row(path) == manifest['stats'][label] or file_sha256(path) == manifest['files'][label]
        except OSError:
            same = False
        if not same:
            raise Bypass(f'library changed since its manifest: {label}')
    return len(labels)


# -------------------------------------------------------------- resolution

class Context:
    def __init__(self, env):
        self.env = env
        self.store = Path(env['LEAN_CACHE_STORE'])
        prefix = env.get('LEAN_CACHE_TOOLCHAIN')
        if not prefix:
            raise Bypass('LEAN_CACHE_TOOLCHAIN unset')
        self.toolchain = Path(os.path.realpath(prefix))
        self.toolchain_lib = self.toolchain / 'lib/lean'
        if not (self.toolchain / 'bin/lean').is_file() or not self.toolchain_lib.is_dir():
            raise Bypass('toolchain prefix lacks bin/lean or lib/lean')
        self.sources = {}
        for item in filter(None, env.get('LEAN_CACHE_SOURCES', '').split(os.pathsep)):
            olean_root, _, source_root = item.partition('=')
            if not source_root:
                raise Bypass(f'LEAN_CACHE_SOURCES entry without source root: {item}')
            self.sources[os.path.realpath(olean_root)] = Path(os.path.realpath(source_root))
        roots = [os.path.realpath(p) for p in env.get('LEAN_PATH', '').split(os.pathsep) if p]
        self.roots = [Path(r) for r in roots if r != str(self.toolchain_lib)] + [self.toolchain_lib]
        self._names = {}
        self.libraries = {}
        for item in filter(None, env.get('LEAN_CACHE_LIBRARIES', '').split(os.pathsep)):
            manifest = load_library(item, self.store)
            for root in manifest['roots']:
                if root in self.libraries:
                    raise Bypass(f'{root} is in two library manifests')
                if root in self.sources:
                    raise Bypass(f'{root} is both a library and a source root')
                self.libraries[root] = manifest
        for manifest in {m['digest']: m for m in self.libraries.values()}.values():
            expected = [r for r in manifest['roots'] if r not in manifest['absent']]
            present = [str(r) for r in self.roots if str(r) in expected]
            if present and present != expected:
                raise Bypass('library roots are missing or out of order on LEAN_PATH')

    def names(self, root):
        if root not in self._names:
            library = self.libraries.get(str(root))
            if library is not None:
                found = library['_names'].get(str(root), set())
            else:
                found = {module_of(f)[0] for f in walk_files(root) if f.endswith('.olean')}
            self._names[root] = found
        return self._names[root]

    def check_unshadowed(self):
        """No root may hold a module of the toolchain or of a library it does not belong to.

        Library modules import each other by name, so any other copy on the
        search path could change what a library module loads.
        """
        toolchain = self.names(self.toolchain_lib)
        library = {}
        for root in self.roots[:-1]:
            if str(root) in self.libraries:
                digest = self.libraries[str(root)]['digest']
                for name in self.names(root):
                    library.setdefault(name, set()).add(digest)
        for root in self.roots[:-1]:
            clash = toolchain & self.names(root)
            if clash:
                raise Bypass(f'{root} shadows toolchain module {min(clash)}')
            own = self.libraries.get(str(root), {}).get('digest')
            foreign = {n for n in self.names(root) if library.get(n, set()) - {own}}
            if foreign:
                raise Bypass(f'{root} shadows library module {min(foreign)}')

    def resolve(self, name):
        relative = Path(*name.split('.'))
        for root in self.roots:
            if (root / relative).with_suffix('.olean').is_file():
                return root, root / relative
        raise Bypass(f'unresolved import {name}')

    def module_digest(self, stem):
        return {suffix: file_sha256(f'{stem}{suffix}')
                for suffix in MODULE_SUFFIXES if Path(f'{stem}{suffix}').is_file()}

    def index_entry(self, olean_sha, module):
        path = index_path(self.store, olean_sha, module)
        if path.is_file():
            return json.loads(path.read_text())
        return None

    def closure(self, direct):
        """Resolve the transitive import closure on the current search path."""
        result, pending, library_direct = {}, list(direct), {}
        while pending:
            name = pending.pop()
            if name in result:
                continue
            root, stem = self.resolve(name)
            if str(root) in self.libraries:
                digests = None
            else:
                digests = self.module_digest(stem)
            if root == self.toolchain_lib:
                result[name] = ['toolchain', digests]
                continue
            if str(root) in self.libraries:
                # The manifest digest covers every file of the library's roots;
                # check_library confirms the files this compile can load.
                manifest = self.libraries[str(root)]
                library_direct.setdefault(manifest['digest'], (manifest, set()))[1].add(name)
                result[name] = ['library', manifest['digest']]
                continue
            indexed = self.index_entry(digests['.olean'], name)
            if indexed is not None:
                result[name] = ['indexed', digests]
                pending += indexed['imports']
                continue
            source_root = self.sources.get(str(root))
            if source_root is None:
                raise Bypass(f'unknown provenance of {name} in {root}')
            source = (source_root / Path(*name.split('.'))).with_suffix('.lean')
            if not source.is_file():
                raise Bypass(f'no source for {name} in {source_root}')
            data = source.read_bytes()
            taint = tainted(data)
            if taint:
                raise Bypass(f'imported {name} contains {taint}')
            result[name] = ['source', digests, sha256(data)]
            pending += header_imports(data)
        toolchain_names = self.names(self.toolchain_lib)
        for manifest, names in library_direct.values():
            check_library(manifest, names, toolchain_names)
        return dict(sorted(result.items()))

    def toolchain_digest(self):
        """Content digest of the compiler and its libraries, memoized by stat."""
        files = [self.toolchain / 'bin/lean', self.toolchain / 'bin/cadical']
        files += [self.toolchain / 'lib' / relative for relative in walk_files(self.toolchain / 'lib')]
        stats = [[str(path), *stat_row(path)] for path in files if path.is_file()]
        fingerprint = sha256(canonical(stats))
        memo = self.store / f'v{FORMAT}/toolchains/{fingerprint}.json'
        if memo.is_file():
            return json.loads(memo.read_text())['digest']
        digest = sha256(canonical([[str(Path(p).relative_to(self.toolchain)), file_sha256(p)]
                                   for p, *_ in stats]))
        atomic_write(memo, canonical({'digest': digest, 'toolchain': str(self.toolchain)}))
        return digest


def key_material(context, args, cwd):
    source, outputs, root, normalized = parse_args(args)
    source_path = Path(cwd, source)
    data = source_path.read_bytes()
    module = module_name(source_path, root and str(Path(cwd, root)))
    taint = tainted(data)
    if taint:
        raise Bypass(f'source contains {taint}')
    context.check_unshadowed()
    env = {k: v for k, v in context.env.items()
           if k.startswith('LEAN_') and k != 'LEAN_PATH' and not k.startswith('LEAN_CACHE_')}
    material = {
        'format': FORMAT,
        'toolchain': context.toolchain_digest(),
        'argv': normalized,
        'module': module,
        'source': sha256(data),
        'imports': context.closure(header_imports(data)),
        'env': dict(sorted(env.items())),
        # Search order of library roots, which decides which copy Lean loads.
        'libraries': [[str(r), context.libraries[str(r)]['digest']] for r in context.roots
                      if str(r) in context.libraries],
    }
    return material, source, outputs, module, header_imports(data)


# ---------------------------------------------------------------- storage

def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=path.parent, prefix='.tmp-')
    try:
        with os.fdopen(handle, 'wb') as stream:
            stream.write(data)
        os.replace(temporary, path)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


def entry_dir(store, key):
    return Path(store) / f'v{FORMAT}/entries/{key[:2]}/{key}'


def load_entry(path):
    """Return the record of a complete, undamaged entry, else None."""
    try:
        record = json.loads((path / 'record.json').read_text())
        if record.get('format') != FORMAT or record.get('key') != path.name:
            return None
        if sha256(canonical(record['keyMaterial'])) != record['key']:
            return None
        for digest in [*record['outputs'].values(), record['stdout'], record['stderr']]:
            if file_sha256(path / 'blobs' / digest) != digest:
                return None
        return record
    except (OSError, ValueError, KeyError, TypeError):
        return None


def publish_entry(store, record, blobs):
    """Write an entry into a fresh directory and rename it into place."""
    final = entry_dir(store, record['key'])
    if final.exists():
        if load_entry(final) is not None:
            return False
        # Damaged: move it aside atomically, then replace it.
        aside = final.with_name(f'.tmp-damaged-{os.getpid()}-{final.name}')
        try:
            os.rename(final, aside)
            shutil.rmtree(aside)
        except OSError:
            return False
    final.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(dir=final.parent, prefix='.tmp-'))
    try:
        (staging / 'blobs').mkdir()
        for digest, data in blobs.items():
            (staging / 'blobs' / digest).write_bytes(data)
        (staging / 'record.json').write_bytes(canonical(record))
        try:
            os.rename(staging, final)
        except OSError:
            if final.exists():
                return False
            raise
        return True
    finally:
        if staging.exists():
            shutil.rmtree(staging)


def index_path(store, olean_sha, module):
    """Index record of a module whose olean a stored compile produced."""
    return Path(store) / f'v{FORMAT}/index/{olean_sha}/{sha256(module.encode())}.json'


def publish_index(store, olean_sha, module, imports):
    path = index_path(store, olean_sha, module)
    entry = {'module': module, 'imports': sorted(set(imports))}
    if path.is_file():
        return json.loads(path.read_text()) == entry
    atomic_write(path, canonical(entry))
    return True


# ------------------------------------------------------------- templating

def output_sites(source_arg, real_source):
    """(pattern, placeholder, text) for each way Lean may print the source path."""
    sites = []
    for index, text in enumerate((source_arg, real_source)):
        plain = text.encode()
        escaped = json.dumps(text)[1:-1].encode()
        sites.append((re.compile(rb'(?m)^' + re.escape(plain) + rb'(?=:\d)'), PLACEHOLDERS[index], plain))
        sites.append((re.compile(rb'(?<="fileName":")' + re.escape(escaped) + rb'(?=")'),
                      PLACEHOLDERS[index + 2], escaped))
    return sites


def to_template(data, source_arg, real_source, forbidden):
    """Replace source-path sites by placeholders; None if not portable."""
    if b'\x00' in data:
        return None
    for pattern, placeholder, _ in output_sites(source_arg, real_source):
        data = pattern.sub(lambda _: placeholder, data)
    for text in forbidden:
        if text.encode() in data:
            return None
    return data


def from_template(template, source_arg, real_source):
    for _, placeholder, text in output_sites(source_arg, real_source):
        template = template.replace(placeholder, text)
    return template


# ------------------------------------------------------------- front end

def _die_with_parent():
    try:
        import ctypes
        import signal
        ctypes.CDLL(None).prctl(1, signal.SIGTERM)  # PR_SET_PDEATHSIG
    except (OSError, AttributeError):
        pass


def run_next(next_compiler, args, capture=True):
    return subprocess.run([next_compiler, *args], capture_output=capture, preexec_fn=_die_with_parent)


def materialize(path, data):
    target = Path(path)
    if not target.parent.is_dir():
        raise FileNotFoundError(target.parent)
    atomic_write(target, data)


def front_end(args, env=None, cwd=None):
    """Run one compiler invocation through the cache; return its exit code."""
    env = dict(os.environ if env is None else env)
    cwd = cwd or os.getcwd()
    next_compiler = env.get('LEAN_CACHE_NEXT')
    if not next_compiler:
        print('LEAN_CACHE_NEXT is not set', file=sys.stderr)
        return 2
    if not env.get('LEAN_CACHE_STORE'):
        return run_next(next_compiler, args, capture=False).returncode
    label = next((a for a in reversed(args) if a.endswith('.lean')), ' '.join(args)[:60] or '-')
    try:
        context = Context(env)
        material, source_arg, outputs, module, imports = key_material(context, args, cwd)
    except Bypass as reason:
        if any(a.endswith('.lean') for a in args):
            log('bypass', label, reason)
        return run_next(next_compiler, args, capture=False).returncode
    except OSError as error:
        log('bypass', label, f'input unreadable: {error}')
        return run_next(next_compiler, args, capture=False).returncode
    key = sha256(canonical(material))
    real_source = os.path.realpath(Path(cwd, source_arg))
    record = load_entry(entry_dir(context.store, key))
    verify = env.get('LEAN_CACHE_VERIFY') == '1'
    if record is not None and not verify:
        try:
            blobs = entry_dir(context.store, key) / 'blobs'
            for role, path in outputs.items():
                if role not in record['outputs']:
                    raise FileNotFoundError(role)
                materialize(Path(cwd, path), (blobs / record['outputs'][role]).read_bytes())
            stdout = from_template((blobs / record['stdout']).read_bytes(), source_arg, real_source)
            stderr = from_template((blobs / record['stderr']).read_bytes(), source_arg, real_source)
        except OSError as error:
            log('miss', module, f'entry unusable: {error}')
        else:
            sys.stdout.buffer.write(stdout)
            sys.stdout.flush()
            sys.stderr.buffer.write(stderr)
            sys.stderr.flush()
            log('hit', module, key[:16])
            return 0
    else:
        log('miss', module, 'verify' if record is not None else key[:16])
    result = run_next(next_compiler, args)
    sys.stdout.buffer.write(result.stdout)
    sys.stdout.flush()
    sys.stderr.buffer.write(result.stderr)
    sys.stderr.flush()
    if result.returncode != 0:
        log('nostore', module, f'exit {result.returncode}')
        return result.returncode
    produced = {}
    for role, path in outputs.items():
        target = Path(cwd, path)
        if not target.is_file():
            log('nostore', module, f'missing output {role}')
            return result.returncode
        produced[role] = target.read_bytes()
    # Any other mention of the scratch locations would replay stale paths.
    places = [cwd, Path(cwd, source_arg).parent, *(Path(cwd, p).parent for p in outputs.values())]
    forbidden = {source_arg, real_source} | {str(p) for p in places} | {os.path.realpath(p) for p in places}
    forbidden = {text for text in forbidden if len(Path(text).parts) > 2}
    templates = [to_template(data, source_arg, real_source, forbidden) for data in (result.stdout, result.stderr)]
    if None in templates:
        log('nostore', module, 'output names scratch paths')
        return 0
    if record is not None:
        same = (all(sha256(produced[r]) == record['outputs'].get(r) for r in produced)
                and [sha256(t) for t in templates] == [record['stdout'], record['stderr']])
        log('verify-ok' if same else 'verify-mismatch', module, key[:16])
        return 0
    blobs = {sha256(data): data for data in [*produced.values(), *templates]}
    entry = {
        'format': FORMAT,
        'key': key,
        'keyMaterial': material,
        'module': module,
        'outputs': {role: sha256(data) for role, data in produced.items()},
        'stdout': sha256(templates[0]),
        'stderr': sha256(templates[1]),
        'created': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
    }
    try:
        stored = publish_entry(context.store, entry, blobs)
        if 'olean' in produced and not publish_index(context.store, sha256(produced['olean']), module, imports):
            log('nostore', module, 'olean index conflict')
    except OSError as error:
        log('nostore', module, f'store failed: {error}')
        return 0
    log('store' if stored else 'nostore', module, key[:16] if stored else 'entry exists')
    return 0


# ---------------------------------------------------------------- maintenance

def promote(source, target):
    """Copy every verified entry and index record of SOURCE into TARGET."""
    copied = skipped = 0
    for path in sorted(Path(source).glob(f'v{FORMAT}/entries/*/*')):
        if path.name.startswith('.tmp-'):
            continue
        record = load_entry(path)
        if record is None:
            print(f'damaged entry skipped: {path.name}', file=sys.stderr)
            skipped += 1
            continue
        blobs = {p.name: p.read_bytes() for p in (path / 'blobs').iterdir()}
        copied += publish_entry(target, record, blobs)
    for path in sorted(Path(source).glob(f'v{FORMAT}/index/*/*.json')):
        entry = json.loads(path.read_text())
        if path != index_path(source, path.parent.name, entry['module']) or not publish_index(
                target, path.parent.name, entry['module'], entry['imports']):
            print(f'index conflict skipped: {path}', file=sys.stderr)
            skipped += 1
    print(f'promoted {copied} entries, skipped {skipped}')
    return 1 if skipped else 0


def verify_store(store):
    bad = [p.name for p in Path(store).glob(f'v{FORMAT}/entries/*/*')
           if not p.name.startswith('.tmp-') and load_entry(p) is None]
    for name in bad:
        print(f'damaged entry: {name}')
    return 1 if bad else 0


def manifest_command(argv):
    out, roots, extras, sealed, target = None, [], [], [], None
    for arg in argv:
        if arg in ('--root', '--extra', '--authenticated-by'):
            target = {'--root': roots, '--extra': extras, '--authenticated-by': sealed}[arg]
        elif target is not None:
            target.append(arg)
            target = None
        elif out is None:
            out = arg
        else:
            raise SystemExit(f'unexpected argument {arg}')
    if out is None or not roots or target is not None or len(sealed) != 1:
        raise SystemExit('usage: lean_cache.py manifest OUT --authenticated-by SEALED --root DIR... '
                         '[--extra FILE...]')
    manifest = build_manifest(roots, extras, sealed[0])
    atomic_write(Path(out), canonical(manifest))
    print(f'{manifest["digest"]}  {len(manifest["files"])} files')
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == 'exec' and argv[1] == '--':
        return front_end(argv[2:])
    if argv[:1] == ['manifest']:
        return manifest_command(argv[1:])
    if len(argv) == 3 and argv[0] == 'promote':
        return promote(argv[1], argv[2])
    if len(argv) == 2 and argv[0] == 'verify':
        return verify_store(argv[1])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
