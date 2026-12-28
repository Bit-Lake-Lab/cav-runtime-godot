#!/usr/bin/env python3
"""For the tests: check the Godot zip in this folder against SHA512-SUMS.txt, and unpack it."""
import hashlib
import pathlib
import zipfile

sums = dict(reversed(line.split()) for line in open("SHA512-SUMS.txt"))
archive = next(pathlib.Path(".").glob("*.zip"))
if hashlib.sha512(archive.read_bytes()).hexdigest() != sums[archive.name]:
    raise SystemExit(f"{archive}: its SHA-512 is not the published one")
zipfile.ZipFile(archive).extractall(".")
