# Script to load the environment module for EESSI-extend.
# If that module is not available yet, a specific version will be installed using the latest EasyBuild.
#
# This script must be sourced, since it makes changes in the current environment, like loading an EESSI-extend module.
#
# Assumptions (if one is not satisfied the script prints a message and exits)
# - EESSI version is given as first argument
# - TMPDIR is set
# - EB is set
# - EASYBUILD_INSTALLPATH needs to be set
# - Function check_exit_code is defined;
#   scripts/utils.sh in EESSI/software-layer repository defines this function, hence
#   scripts/utils.sh shall be sourced before this script is run
#
# This script is part of the EESSI software layer, see
# https://github.com/EESSI/software-layer.git
#
# author: Kenneth Hoste (@boegel, HPC-UGent)
# author: Alan O'Cais (@ocaisa, CECAM)
# author: Thomas Roeblitz (@trz42, University of Bergen)
#
# license: GPLv2
#
#
set -o pipefail

EESSI_EXTEND_EASYCONFIG="EESSI-extend-easybuild.eb"

# this script is *sourced*, not executed, so can't rely on $0 to determine path to self or script name
# $BASH_SOURCE points to correct path or script name, see also http://mywiki.wooledge.org/BashFAQ/028
if [ $# -ne 1 ]; then
    echo "Usage: source ${BASH_SOURCE} <EESSI-extend version>" >&2
    exit 1
fi

EESSI_EXTEND_VERSION="${1}-easybuild"

# make sure that environment variables that we expect to be set are indeed set
if [ -z "${TMPDIR}" ]; then
    echo "\$TMPDIR is not set; exiting" >&2
    exit 2
fi

# ${EB} is used to specify which 'eb' command should be used;
# can potentially be more than just 'eb', for example when using 'eb --optarch=GENERIC'
if [ -z "${EB}" ]; then
    echo "\$EB is not set; exiting" >&2
    exit 2
fi

# ${EASYBUILD_INSTALLPATH} points to the installation path and needs to be set
if [ -z "${EASYBUILD_INSTALLPATH}" ]; then
    echo "\$EASYBUILD_INSTALLPATH is not set; exiting" >&2
    exit 2
fi

# make sure that utility functions are defined (cfr. scripts/utils.sh script in EESSI/software-layer repo)
type check_exit_code
if [ $? -ne 0 ]; then
    echo "check_exit_code function is not defined; exiting" >&2
    exit 3
fi

# For CVMFS installations into EESSI itself, there is a single, common EESSI-extend installation per EESSI version
# for all CPU targets: it is installed under ${EESSI_PREFIX}/common, and the module file in the modules directory of each
# CPU target is a symlink to it. Other installations (e.g. site installations) keep their own installation.
eessi_extend_subpath=modules/all/EESSI-extend/${EESSI_EXTEND_VERSION}.lua
eessi_extend_installpath=${EASYBUILD_INSTALLPATH}
use_common_eessi_extend=false
if [[ -n "${EESSI_CVMFS_INSTALL}" && "${EASYBUILD_INSTALLPATH}" == "${EESSI_PREFIX}/software/"* ]]; then
    use_common_eessi_extend=true
    eessi_extend_installpath=${EESSI_PREFIX}/common
fi

echo ">> Checking for EESSI-extend module..."

common_eessi_extend_found=false
if [[ "${use_common_eessi_extend}" = true && -f "${eessi_extend_installpath}/${eessi_extend_subpath}" ]]; then
    common_eessi_extend_found=true
fi

ml_av_eessi_extend_out=${TMPDIR}/ml_av_eessi_extend.out
# need to use --ignore_cache to avoid the case that the module was removed (to be
# rebuilt) but it is still in the cache
module --ignore_cache avail 2>&1 | grep -i EESSI-extend/${EESSI_EXTEND_VERSION} &> ${ml_av_eessi_extend_out}
# a common installation counts as found, even if there is no module for this CPU target (yet)
if [[ $? -eq 0 ]] || [[ "${common_eessi_extend_found}" = true ]]; then
    if [[ "${common_eessi_extend_found}" = true ]]; then
        echo_green ">> Common module for EESSI-extend/${EESSI_EXTEND_VERSION} found at ${eessi_extend_installpath}/${eessi_extend_subpath}"
    else
        echo_green ">> Module for EESSI-extend/${EESSI_EXTEND_VERSION} found!"
    fi
    install_eessi_extend=false
    rebuild_eessi_extend=false
    # $PR_DIFF should be set by the calling script (EESSI-install-software.sh)
    if [[ ! -z ${PR_DIFF} ]] && [[ -f "$PR_DIFF" ]]; then
        # check if EESSI-extend easyconfig was modified; if so, we need to rebuild it
        grep -q "^+++ b/${EESSI_EXTEND_EASYCONFIG}" "${PR_DIFF}"
        if [[ $? -eq 0 ]]; then
            rebuild_eessi_extend=true
        fi
    fi
else
    echo_yellow ">> No module yet for EESSI-extend/${EESSI_EXTEND_VERSION}, installing it..."
    install_eessi_extend=true
    rebuild_eessi_extend=false
fi

if [ "${install_eessi_extend}" = true ] || [ "${rebuild_eessi_extend}" = true ]; then

    EB_TMPDIR=${TMPDIR}/ebtmp
    echo ">> Using temporary installation of EasyBuild (in ${EB_TMPDIR})..."
    pip_install_out=${TMPDIR}/pip_install.out
    pip3 install --prefix ${EB_TMPDIR} easybuild &> ${pip_install_out}

    # keep track of original $PATH and $PYTHONPATH values, so we can restore them
    ORIG_PATH=${PATH}
    ORIG_PYTHONPATH=${PYTHONPATH}

    # minimally configure easybuild to get EESSI-extend in the right place
    (
        export EASYBUILD_PREFIX=${TMPDIR}/easybuild
        export EASYBUILD_READ_ONLY_INSTALLDIR=1

        echo ">> Final installation of EasyBuild in ${EASYBUILD_INSTALLPATH}..."
        export PATH=${EB_TMPDIR}/bin:${PATH}
        export PYTHONPATH=$(ls -d ${EB_TMPDIR}/lib/python*/site-packages):${PYTHONPATH}
        # EESSI-extend also needs EasyBuild to be installed as a module, so install the latest release
        eb_install_out=${TMPDIR}/eb_install.out
        ok_msg="Latest EasyBuild installed, let's go!"
        fail_msg="Installing latest EasyBuild failed, that's not good... (output: ${eb_install_out})"
        ${EB} --install-latest-eb-release 2>&1 | tee ${eb_install_out}
        check_exit_code $? "${ok_msg}" "${fail_msg}"
        # Now install EESSI-extend
        # We can safely overwrite EASYBUILD_INSTALLPATH temporarily without it leaking, because we install in a subshell
        # (the symlink for this CPU target is created afterwards, and needs the original value)
        export EASYBUILD_INSTALLPATH=${eessi_extend_installpath}
        eessi_install_out=${TMPDIR}/eessi_install.out
        ok_msg="EESSI-extend/${EESSI_EXTEND_VERSION} installed, let's go!"
        fail_msg="Installing EESSI-extend/${EESSI_EXTEND_VERSION} failed, that's not good... (output: ${eessi_install_out})"

        eb_args=""
        if [[ -n "${EESSI_EASYBUILD_HOOKS_OVERRIDE}" ]]; then
            # use the same EasyBuild hooks as for the other installations, so that (for CVMFS installations of EESSI
            # 2025.06 and newer) a copy of the 'easybuild' directory is stored in the 'reprod' directory of the stack
            eb_args="--hooks=${EESSI_EASYBUILD_HOOKS_OVERRIDE}"
        fi
        if [ "${rebuild_eessi_extend}" = true ]; then
            eb_args+=" --rebuild"
        fi
        echo ">> Installing EESSI-extend in ${EASYBUILD_INSTALLPATH} with '${EB} ${eb_args} ${EESSI_EXTEND_EASYCONFIG}'..."
        ${EB} ${eb_args} "${EESSI_EXTEND_EASYCONFIG}" 2>&1 | tee ${eessi_install_out}
        check_exit_code $? "${ok_msg}" "${fail_msg}"
    )

    # restore origin $PATH and $PYTHONPATH values, and clean up environment variables that are no longer needed
    export PATH=${ORIG_PATH}
    export PYTHONPATH=${ORIG_PYTHONPATH}
    unset EB_TMPDIR ORIG_PATH ORIG_PYTHONPATH

fi

# Make sure the modules for this CPU target are symlinks to the common one. Besides the one in modules/all, EasyBuild also
# creates one in modules/<moduleclass>, so mirror all EESSI-extend module files that exist in the common directory
if [ "${use_common_eessi_extend}" = true ] && [ -f "${eessi_extend_installpath}/${eessi_extend_subpath}" ]; then
    eessi_extend_target=${eessi_extend_installpath}/${eessi_extend_subpath}
    for common_module in ${eessi_extend_installpath}/modules/*/EESSI-extend/${EESSI_EXTEND_VERSION}.lua; do
        # same relative path (e.g. modules/devel/EESSI-extend/<version>.lua), but in the prefix of this CPU target
        eessi_extend_link=${EASYBUILD_INSTALLPATH}/${common_module#${eessi_extend_installpath}/}
        # Check if the symlink already exists AND if it points directly to the module file in the common directory.
        # If not, (re)create it.
        if [[ "$(readlink "${eessi_extend_link}")" != "${eessi_extend_target}" ]]; then
            echo ">> Linking ${eessi_extend_link} to the common EESSI-extend module"
            mkdir -p $(dirname ${eessi_extend_link})
            ln -sf ${eessi_extend_target} ${eessi_extend_link}
            check_exit_code $? "Created ${eessi_extend_link}" "Failed to create symlink ${eessi_extend_link}"
        fi
    done
fi

# Check that the module is now indeed available (it should be); otherwise, error out
if [ "${install_eessi_extend}" = true ] || [ "${rebuild_eessi_extend}" = true ]; then
    module --ignore_cache avail EESSI-extend/${EESSI_EXTEND_VERSION} &> ${ml_av_eessi_extend_out}
    if [[ $? -eq 0 ]]; then
        echo_green ">> EESSI-extend/${EESSI_EXTEND_VERSION} module installed!"
    else
        fatal_error "EESSI-extend/${EESSI_EXTEND_VERSION} module failed to install?! (output of 'pip install' in ${pip_install_out}, output of 'eb' in ${eb_install_out}, output of 'module avail EESSI-extend' in ${ml_av_eessi_extend_out})"
    fi
fi

echo ">> Loading EESSI-extend/${EESSI_EXTEND_VERSION} module..."
module --ignore_cache load EESSI-extend/${EESSI_EXTEND_VERSION}

unset EESSI_EXTEND_VERSION eessi_extend_subpath eessi_extend_installpath eessi_extend_target eessi_extend_link common_module
unset use_common_eessi_extend common_eessi_extend_found
