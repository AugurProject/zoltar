"""Check the setter source pin and the compiler's packed storage layout."""

import hashlib
from pathlib import Path
import sys

import bind as getter


PACKAGE = Path(__file__).resolve().parent


def check_pins():
    for line in (PACKAGE / 'setter-sources.sha256').read_text().splitlines():
        expected, path = line.split('  ', 1)
        actual = hashlib.sha256(Path(path).read_bytes()).hexdigest()
        getter.require(actual == expected, f'{path} differs from the setter source pin')


def main():
    check_pins()
    original = getter.layout_definitions

    def layout_definitions(layout):
        [store] = layout['storage']
        types = layout['types']
        [counter] = [
            field for field in types[store['type']]['members']
            if field['label'] == 'lastIndex'
        ]
        getter.require((counter['slot'], counter['offset'], types[counter['type']]['label'])
                       == ('3', 0, 'uint64'), 'Unexpected lastIndex layout')
        return original(layout)

    getter.layout_definitions = layout_definitions
    getter.main()


if __name__ == '__main__':
    sys.exit(main())
