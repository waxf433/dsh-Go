#!/usr/bin/env python3
"""Zip the 舒布 DSH Go KernelSU module with Unix permissions."""
import os
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
MOD = ROOT


def module_version():
    with open(os.path.join(ROOT, 'module.prop'), encoding='utf-8') as f:
        for line in f:
            if line.startswith('version='):
                return line.split('=', 1)[1].strip()
    return 'dev'


OUT = os.path.join(os.path.dirname(ROOT), 'Shubu-DSHGo-KernelSU-v%s.zip' % module_version())

DIR_ATTR = (0o40755 << 16) | 0x10
FILE_ATTR = (0o100644 << 16)
EXEC_ATTR = (0o100755 << 16)


def main():
    count = 0
    with zipfile.ZipFile(OUT, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for root, dirs, files in os.walk(MOD):
            dirs.sort()
            files.sort()
            rel_dir = os.path.relpath(root, MOD)
            if rel_dir != '.':
                info = zipfile.ZipInfo(rel_dir.replace(os.sep, '/') + '/')
                info.external_attr = DIR_ATTR
                info.compress_type = zipfile.ZIP_STORED
                z.writestr(info, b'')
            for f in files:
                if f == 'build_module.py':
                    continue
                path = os.path.join(root, f)
                arc = os.path.relpath(path, MOD).replace(os.sep, '/')
                info = zipfile.ZipInfo.from_file(path, arc)
                is_exec = f.endswith('.sh') or f in ('llama-server', 'shubu-router')
                info.external_attr = EXEC_ATTR if is_exec else FILE_ATTR
                info.compress_type = zipfile.ZIP_DEFLATED
                with open(path, 'rb') as fh:
                    z.writestr(info, fh.read(), compresslevel=6)
                count += 1
    print('wrote %s: %d files, %.1f MB' % (OUT, count, os.path.getsize(OUT) / 1e6))


if __name__ == '__main__':
    main()
