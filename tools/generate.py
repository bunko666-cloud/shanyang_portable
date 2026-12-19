#!/usr/bin/env python3
"""Generate the three deployment artifacts from src/core.sql (single source of truth)."""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
core = (root / 'src' / 'core.sql').read_text()
assert '@extschema@' in core
comment = ("shanyang_portable (台灣長鬃山羊可攜版): pure SQL/PL/pgSQL portable edition of shanyang "
           "(Taiwan address parsing/normalization, TWD97 TM2 <-> WGS84 conversion & lightweight spatial functions, no PostGIS)")
ext = '\\echo Use "CREATE EXTENSION shanyang_portable" to load this file. \\quit\n\n' + core
(root / 'sql' / 'shanyang_portable--0.1.0.sql').write_text(ext)
(root / 'shanyang_portable.control').write_text(
    f"comment = '{comment}'\ndefault_version = '0.1.0'\nrelocatable = false\n")
plain = (
    '-- shanyang_portable 0.1.0 plain psql installer (no extension directory access needed; no superuser needed if you may CREATE in the database)\n'
    '-- Usage: psql -X -d YOURDB -f sql/shanyang_portable_plain.sql\n'
    '-- Creates schema "shanyang_portable" and creates the functions there directly (not registered as an extension).\n'
    '-- To use another schema name, replace the identifier shanyang_portable below (schema name only) before running.\n'
    '\\set ON_ERROR_STOP on\nBEGIN;\nCREATE SCHEMA IF NOT EXISTS shanyang_portable;\n'
    'SET LOCAL search_path = shanyang_portable, pg_catalog;\n\n'
    + core.replace('@extschema@', 'shanyang_portable') + '\nCOMMIT;\n')
(root / 'sql' / 'shanyang_portable_plain.sql').write_text(plain)
tle = (
    '-- shanyang_portable 0.1.0 pg_tle installer\n'
    '-- Registers shanyang_portable as a Trusted Language Extension (requires pg_tle and pgtle_admin role).\n'
    '-- Usage: psql -X -d YOURDB -f sql/shanyang_portable_pgtle.sql   then: CREATE EXTENSION shanyang_portable;\n'
    '\\set ON_ERROR_STOP on\nSELECT pgtle.install_extension(\n\'shanyang_portable\',\n\'0.1.0\',\n'
    f"'{comment}',\n$_shanyang_portable_$\n" + ext + '$_shanyang_portable_$\n);\n')
(root / 'sql' / 'shanyang_portable_pgtle.sql').write_text(tle)
print('generated')
