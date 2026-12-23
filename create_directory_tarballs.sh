#!/bin/bash
# Comment 2026-12-23: This script seems to be useful for bootstrapping a new repository and
# https://github.com/EESSI/software-layer-scripts/commit/72972b6c8424c42d719ed25cb6840603a94e931f
# suggests it may have been used for the original bootstrap of software.eessi.io
# However, it is undocumented, and unclear if this is still actively used
# If this needs to be used again, please test carefully if it still does what it is supposed to do

set -eo pipefail

if [ $# -ne 1 ]; then
    echo "Usage: $0 <EESSI version>" >&2
    exit 1
fi

version=$1

SOFTWARE_LAYER_SCRIPTS_TARBALL_URL="https://github.com/EESSI/software-layer-scripts/tarball/main"

TOPDIR=$(dirname $(realpath $0))

source $TOPDIR/scripts/utils.sh

# Check if the EESSI version number encoded in the filename
# is valid, i.e. matches the format YYYY.DD
if ! echo "${version}" | egrep -q '^20[0-9][0-9]\.(0[0-9]|1[0-2])$'
then
    fatal_error "${version} is not a valid EESSI version."
fi

# Create tarball of init directory
tartmp=$(mktemp -t -d init.XXXXX)
mkdir "${tartmp}/${version}"
tarname="eessi-${version}-init-$(date +%s).tar.gz"
curl -Ls ${SOFTWARE_LAYER_SCRIPTS_TARBALL_URL} | tar xzf - -C "${tartmp}/${version}" --strip-components=1 --no-wildcards-match-slash --wildcards '*/init/'
source "${tartmp}/${version}/init/minimal_eessi_env"
if [ "${EESSI_VERSION}" != "${version}" ]
then
  fatal_error "Specified version ${version} does not match version ${EESSI_VERSION} in the init files!"
fi
tar czf "${tarname}" -C "${tartmp}" "${version}"
rm -rf "${tartmp}"

echo_green "Done! Created tarball ${tarname}."

# Create tarball of scripts directory
# Version check has already been performed and would have caused script to exit at this point in case of problems
tartmp=$(mktemp -t -d scripts.XXXXX)
mkdir "${tartmp}/${version}"
tarname="eessi-${version}-scripts-$(date +%s).tar.gz"
curl -Ls ${SOFTWARE_LAYER_SCRIPTS_TARBALL_URL} | tar xzf - -C "${tartmp}/${version}" --strip-components=1 --no-wildcards-match-slash --wildcards '*/scripts/'
tar czf "${tarname}" -C "${tartmp}" "${version}"
rm -rf "${tartmp}"

echo_green "Done! Created tarball ${tarname}."

# Create tarball of common directory (EasyBuild hooks and configuration files)
tartmp=$(mktemp -t -d common.XXXXX)
mkdir "${tartmp}/${version}"
tarname="eessi-${version}-common-$(date +%s).tar.gz"
curl -Ls ${SOFTWARE_LAYER_SCRIPTS_TARBALL_URL} | tar xzf - -C "${tartmp}/${version}" --strip-components=1 --no-wildcards-match-slash --wildcards '*/common/'
tar czf "${tarname}" -C "${tartmp}" "${version}"
rm -rf "${tartmp}"

echo_green "Done! Created tarball ${tarname}."
