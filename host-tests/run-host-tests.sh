#!/bin/bash
# run-host-tests.sh — Taproom host tests (Linux VM).
#
# Taproom's logic files are Foundation-only, so they compile under
# plain swiftc on Linux. The round-trip test additionally compiles
# BrewStore's REAL parser (BrewSourceParser.swift + BrewPayment.swift
# + BrewURLCodes.swift from the BrewStore tree, read-only) with
# BrewStore's host-test models stub — the same compile BrewStore-
# Source verification used. BREWSTORE_DIR overrides the location.
#
# Usage: ./run-host-tests.sh            (from host-tests/)
# Swift toolchain: the ipeddle one,
#   ~/.local/share/ipeddle/toolchains/swift-6.4.1/usr/bin/swiftc

set -u
cd "$(dirname "$0")"

SWIFTC="${SWIFTC:-swiftc}"
if ! command -v "$SWIFTC" >/dev/null 2>&1; then
    CANDIDATE="$HOME/.local/share/ipeddle/toolchains/swift-6.4.1/usr/bin/swiftc"
    if [ -x "$CANDIDATE" ]; then
        SWIFTC="$CANDIDATE"
    else
        echo "no swiftc found (tried PATH and $CANDIDATE)" >&2
        exit 1
    fi
fi

ROOT="$(cd ../Sources/Taproom && pwd)"
BREWSTORE_DIR="${BREWSTORE_DIR:-$HOME/workspace/brustore-131}"
WORK="$(mktemp -d /tmp/tap-host-tests.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

echo "swiftc: $SWIFTC"
echo "brewstore reference tree: $BREWSTORE_DIR"

# CZlib C target: ZipInflate.swift imports CZlib, so tests that
# compile the real ZipArchive need the module map + object built
# up front (same pattern as BrewStore's runner).
CZLIB_DIR="$ROOT/CZlib"
CZLIB_WORK="$WORK/CZlib"
mkdir -p "$CZLIB_WORK"
cp "$CZLIB_DIR/include/CZlib.h" "$CZLIB_WORK/CZlib.h"
cat > "$CZLIB_WORK/module.modulemap" <<'EOF'
module CZlib {
    header "CZlib.h"
    export *
}
EOF
CC="${CC:-cc}"
if ! "$CC" -O2 -I"$CZLIB_DIR/include" -c "$CZLIB_DIR/czlib.c" -o "$WORK/czlib.o"; then
    echo "COMPILE FAILED: CZlib (czlib.c)" >&2
    exit 1
fi

# IPA fixtures for TapIPAHostTest.
python3 make-ipa-fixtures.py "$WORK/fixtures" >/dev/null || exit 1
export TAP_FIXTURES="$WORK/fixtures"

LOGIC="$ROOT/TapModels.swift $ROOT/TapSourceJSON.swift"
FAIL=0
run_test() {
    local test_file="$1"
    local sources="$2"
    local out="$WORK/$(basename "$test_file" .swift)"
    echo "--- $test_file"
    # swiftc only allows top-level code in a file named main.swift.
    cp "$test_file" "$WORK/main.swift"
    # shellcheck disable=SC2086
    if ! "$SWIFTC" -I "$CZLIB_WORK" $sources "$WORK/main.swift" \
            "$WORK/czlib.o" -lz -o "$out"; then
        echo "COMPILE FAILED: $test_file" >&2
        FAIL=1
        return
    fi
    if ! "$out"; then
        echo "TEST FAILED: $test_file" >&2
        FAIL=1
    fi
}

# Round-trip through BrewStore's real parser (native + AltStore
# family paths) — the core proof Taproom's output is readable.
run_test TapRoundTripHostTest.swift \
    "$LOGIC \
     $BREWSTORE_DIR/host-tests/BruModelsHostStub.swift \
     $BREWSTORE_DIR/Sources/BrewStore/Sources/BrewPayment.swift \
     $BREWSTORE_DIR/Sources/BrewStore/Sources/BrewSourceParser.swift \
     $BREWSTORE_DIR/Sources/BrewStore/Sources/BrewURLCodes.swift"

run_test TapValidationHostTest.swift \
    "$LOGIC $ROOT/TapValidation.swift"

run_test TapImportHostTest.swift \
    "$LOGIC $ROOT/TapImport.swift"

run_test TapDiffHostTest.swift \
    "$LOGIC $ROOT/TapDiff.swift"

run_test TapStoreHostTest.swift \
    "$LOGIC $ROOT/TapStore.swift"

run_test TapGitHubHostTest.swift \
    "$LOGIC $ROOT/TapGitHub.swift"

run_test TapIPAHostTest.swift \
    "$ROOT/TapModels.swift $ROOT/TapIPA.swift \
     $ROOT/ZipArchive.swift $ROOT/ZipInflate.swift"

# v1.0.1: host-identity rule for the compiled-in file-picker fix.
run_test TapPickerIdentityHostTest.swift \
    "$ROOT/TapPickerIdentity.swift"

# v1.0.5: preview fidelity rules (BrewStore parser/viewer decisions).
run_test TapPreviewRulesHostTest.swift \
    "$LOGIC $ROOT/TapPreviewRules.swift"

# v1.0.6: performance-pass equivalence (row models, search,
# publish snapshot, tolerant decode, single-pass save).
run_test TapPerfHostTest.swift \
    "$LOGIC $ROOT/TapValidation.swift $ROOT/TapPreviewRules.swift \
     $ROOT/TapStore.swift $ROOT/TapPerf.swift"

if [ "$FAIL" -ne 0 ]; then
    echo "HOST TESTS FAILED" >&2
    exit 1
fi
echo "ALL HOST TESTS PASSED"
