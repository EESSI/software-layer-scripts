#!/bin/bash
#
# Test scripts/native_flags/check_native_flags.sh for one EESSI version.
# The committed references are for the build hosts, not for CI runners,
# so this generates references for the current host and tests against those.
#
# usage: test_native_flags.sh <EESSI version>

set -e

# A new EESSI version has to be added to the list of supported toolchains before anything can be
# built for it, so skip (rather than fail) versions for which nothing is available yet
function skip() {
    echo "::warning::Skipping test for EESSI ${version}: $1"
    exit 3    # tells the workflow that this version was skipped
}

version=$1
if [[ ! -d /cvmfs/software.eessi.io/versions/${version} ]]; then
    skip "it does not exist in CernVM-FS yet"
fi

source /cvmfs/software.eessi.io/versions/${version}/init/lmod/bash

export EESSI_NATIVE_FLAGS_REFERENCE_DIR=$(mktemp -d)
script=./scripts/native_flags/check_native_flags.sh
refdir=${EESSI_NATIVE_FLAGS_REFERENCE_DIR}/${EESSI_SOFTWARE_SUBDIR}
log=$(mktemp)

# Run this before checking whether any toolchain is available: with no toolchains it still has to
# succeed, and errors (like not finding the list of supported toolchains) must not end up as a skip
${script} --generate

# The script only warns about unavailable toolchains, so check for ourselves whether there is
# anything to test for this EESSI version
toolchains_file=common/config/eessi_supported_toolchains.toml
available=0
for toolchain in $(python3 scripts/native_flags/get_supported_toolchains.py ${toolchains_file} ${version}); do
    if module is-avail ${toolchain}; then
        available=1
    fi
done
if [[ ${available} -eq 0 ]]; then
    skip "none of its toolchains are available yet"
fi

# Toolchains are available, so compilers must have been found. The script only warns if it finds
# none, so check that references were actually generated
ls ${refdir}/gcc-*.txt

echo ">>> Checking against the references that were just generated (should pass)"
${script}

# Without this, a check that never reports a mismatch would pass this test
echo ">>> Checking against a modified reference (should fail)"
reference=$(ls ${refdir}/gcc-*.txt | head -n 1)
echo '-mfake-flag' >> ${reference}
if ${script} > ${log} 2>&1; then
    cat ${log}
    echo "ERROR: check passed, despite a modified reference" >&2
    exit 1
fi
cat ${log}
grep 'DO NOT MATCH' ${log}
