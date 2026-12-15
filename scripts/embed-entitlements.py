#!/usr/bin/env python3
"""Embed entitlements into an ad-hoc signed Mach-O binary.

Fallback only: build-app.sh first tries a pure Apple codesign
ad-hoc signature with the repo entitlements files. This script runs
only if the codesign -d gate shows the restricted entitlement
(packet-tunnel-provider) really was stripped. (Builds 12-16 shipped
empty entitlements because XcodeGen rewrote the .entitlements files
as empty plists, not because codesign stripped them; build 17 used
this rewrite unconditionally and a third-party signing tool
rejected the result, so it is no longer the default path.)

This script does the minimal, verifiable edit instead: it takes the
codesign ad-hoc signature (complete superblob with CodeDirectory,
requirements, empty entitlements slot, DER slot, empty CMS slot) and
  * replaces slot 5 (CSSLOT_ENTITLEMENTS) with the real entitlements
    XML from the repo .entitlements file,
  * drops slot 7 (DER entitlements, empty dict) so readers cannot
    prefer the empty DER copy over the XML one,
  * updates the CodeDirectory special-slot hashes (slot 5 = hash of
    the new blob, slot 7 = zeroed) for every CodeDirectory present,
  * rebuilds the superblob inside the existing LC_CODE_SIGNATURE
    reserved space (codesign reserves far more than it uses).
Code pages, page hashes, identifier and flags are untouched, so the
result is a structurally valid ad-hoc signature whose entitlements
codesign -d and third-party re-signing tools can read and preserve.

Usage: embed-entitlements.py <binary> <entitlements-file>
"""
import hashlib
import struct
import sys

LC_CODE_SIGNATURE = 0x1D
CSMAGIC_SUPERBLOB = 0xFADE0CC0
CSMAGIC_ENTITLEMENTS = 0xFADE7171
CSSLOT_CODEDIRECTORY = 0
CSSLOT_ENTITLEMENTS = 5
CSSLOT_DER_ENTITLEMENTS = 7
CSSLOT_ALTERNATE_CODEDIRECTORIES = 0x1000
CSSLOT_SIGNATURESLOT = 0x10000

HASH_FUNCS = {
    1: lambda b: hashlib.sha1(b).digest(),
    2: lambda b: hashlib.sha256(b).digest(),
    3: lambda b: hashlib.sha256(b).digest(),
    4: lambda b: hashlib.sha384(b).digest(),
    5: lambda b: hashlib.sha512(b).digest(),
}


def expand_code_directory(cd, target_special):
    """Grow nSpecialSlots by inserting zeroed special-hash entries.

    Needed if codesign stripped entitlements so thoroughly that the
    CodeDirectory has fewer than 5 special slots (build 15 failure
    candidate; the real error was hidden in the build log). Inserted
    at the start of the hash area; every header offset pointing past
    the insertion point is shifted. The codesign -d hard gate in
    build-app.sh verifies the result, so a bad expansion still fails
    the build instead of shipping a broken IPA.
    """
    hash_off = struct.unpack_from(">I", cd, 16)[0]
    n_special = struct.unpack_from(">I", cd, 24)[0]
    hash_size = cd[36]
    if n_special >= target_special:
        return cd
    add = target_special - n_special
    insert_len = add * hash_size
    insert_pos = hash_off - n_special * hash_size
    out = bytearray(cd[:insert_pos] + b"\x00" * insert_len + cd[insert_pos:])
    # Blob length and nSpecialSlots.
    struct.pack_into(">I", out, 4, len(out))
    struct.pack_into(">I", out, 24, target_special)
    # Shift header offsets that point at/past the insertion point:
    # hashOffset(16) identOffset(20) scatterOffset(44) teamOffset(48)
    # preEncryptOffset(96, v>=0x20400) linkageOffset(108, v>=0x20600).
    for field in (16, 20, 44, 48, 96, 108):
        if field + 4 <= len(cd):
            val = struct.unpack_from(">I", cd, field)[0]
            if val >= insert_pos and val != 0:
                struct.pack_into(">I", out, field, val + insert_len)
    return bytes(out)


def fail(msg):
    print("embed-entitlements: error: " + msg, file=sys.stderr)
    sys.exit(1)


def main():
    if len(sys.argv) != 3:
        fail("usage: embed-entitlements.py <binary> <entitlements-file>")
    binary_path, ent_path = sys.argv[1], sys.argv[2]
    with open(binary_path, "rb") as f:
        data = bytearray(f.read())
    with open(ent_path, "rb") as f:
        ent_xml = f.read()
    if b"packet-tunnel-provider" not in ent_xml:
        fail("entitlements file does not contain packet-tunnel-provider")

    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != 0xFEEDFACF:
        fail("not a 64-bit Mach-O (magic %#x)" % magic)
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    sig_off = sig_size = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == LC_CODE_SIGNATURE:
            sig_off, sig_size = struct.unpack_from("<II", data, off + 8)
        off += cmdsize
    if sig_off is None:
        fail("no LC_CODE_SIGNATURE; sign ad-hoc with codesign first")

    sb_magic, sb_len, sb_count = struct.unpack_from(">III", data, sig_off)
    if sb_magic != CSMAGIC_SUPERBLOB:
        fail("bad superblob magic %#x" % sb_magic)
    entries = []  # (slot type, blob bytes)
    for i in range(sb_count):
        slot, offset = struct.unpack_from(">II", data, sig_off + 12 + i * 8)
        blob_magic, blob_len = struct.unpack_from(">II", data, sig_off + offset)
        blob = bytes(data[sig_off + offset:sig_off + offset + blob_len])
        if len(blob) != blob_len:
            fail("truncated blob for slot %d" % slot)
        entries.append([slot, blob])

    ent_blob = struct.pack(">II", CSMAGIC_ENTITLEMENTS, 8 + len(ent_xml)) + ent_xml

    new_entries = []
    replaced = False
    for slot, blob in entries:
        if slot == CSSLOT_ENTITLEMENTS:
            new_entries.append([slot, ent_blob])
            replaced = True
        elif slot == CSSLOT_DER_ENTITLEMENTS:
            continue  # drop empty DER entitlements
        else:
            new_entries.append([slot, blob])
    if not replaced:
        # Insert before the CMS signature slot if present.
        idx = next((i for i, e in enumerate(new_entries)
                    if e[0] == CSSLOT_SIGNATURESLOT), len(new_entries))
        new_entries.insert(idx, [CSSLOT_ENTITLEMENTS, ent_blob])

    # Update CodeDirectory special-slot hashes in place.
    for entry in new_entries:
        slot, blob = entry
        if slot != CSSLOT_CODEDIRECTORY and not (
                CSSLOT_ALTERNATE_CODEDIRECTORIES <= slot < CSSLOT_SIGNATURESLOT):
            continue
        cd = bytearray(blob)
        hash_off = struct.unpack_from(">I", cd, 16)[0]
        n_special = struct.unpack_from(">I", cd, 24)[0]
        hash_size = cd[36]
        hash_type = cd[37]
        if hash_type not in HASH_FUNCS:
            fail("unknown CodeDirectory hash type %d" % hash_type)
        digest = HASH_FUNCS[hash_type](ent_blob)[:hash_size]
        if len(digest) != hash_size:
            fail("hash size mismatch: digest %d, CodeDirectory %d"
                 % (len(digest), hash_size))
        if n_special < CSSLOT_DER_ENTITLEMENTS:
            cd = bytearray(expand_code_directory(bytes(cd),
                                                 CSSLOT_DER_ENTITLEMENTS))
            hash_off = struct.unpack_from(">I", cd, 16)[0]
            n_special = struct.unpack_from(">I", cd, 24)[0]
        pos = hash_off - CSSLOT_ENTITLEMENTS * hash_size
        cd[pos:pos + hash_size] = digest
        if n_special >= CSSLOT_DER_ENTITLEMENTS:
            pos = hash_off - CSSLOT_DER_ENTITLEMENTS * hash_size
            cd[pos:pos + hash_size] = b"\x00" * hash_size
        entry[1] = bytes(cd)

    # Rebuild the superblob.
    header_len = 12 + len(new_entries) * 8
    offsets = []
    pos = header_len
    for slot, blob in new_entries:
        offsets.append(pos)
        pos += len(blob)
    total = pos
    if total > sig_size:
        # Fallback: drop alternate CodeDirectories and the (empty,
        # ad-hoc) CMS slot to fit the reserved space. The primary
        # CodeDirectory alone is a valid ad-hoc signature; the
        # codesign -d gate in build-app.sh verifies the result.
        kept = [e for e in new_entries
                if e[0] == CSSLOT_CODEDIRECTORY
                or e[0] < CSSLOT_ALTERNATE_CODEDIRECTORIES]
        header_len = 12 + len(kept) * 8
        offsets = []
        pos = header_len
        for slot, blob in kept:
            offsets.append(pos)
            pos += len(blob)
        if pos <= sig_size:
            new_entries, total = kept, pos
        else:
            fail("rebuilt superblob %d bytes exceeds reserved %d"
                 % (total, sig_size))
    out = bytearray(sig_size)
    struct.pack_into(">III", out, 0, CSMAGIC_SUPERBLOB, total, len(new_entries))
    for i, ((slot, blob), offset) in enumerate(zip(new_entries, offsets)):
        struct.pack_into(">II", out, 12 + i * 8, slot, offset)
        out[offset:offset + len(blob)] = blob
    data[sig_off:sig_off + sig_size] = out

    with open(binary_path, "wb") as f:
        f.write(data)
    print("embed-entitlements: %s entitlements embedded (%d bytes XML, "
          "superblob %d/%d)" % (binary_path, len(ent_xml), total, sig_size))


if __name__ == "__main__":
    main()
