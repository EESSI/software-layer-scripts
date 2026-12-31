# Helper functions to build for a CPU family other than the one of the build host,
# using QEMU user-mode emulation (qemu-user-static + binfmt_misc).
#
# Intended to be sourced by bot/build.sh and bot/test.sh (after scripts/utils.sh).
#
# How it works:
#  - the build host must have binfmt_misc entries for the target CPU family, registered
#    with the 'F' (fix-binary) flag and a statically linked interpreter (e.g. via the
#    qemu-user-static package). Then the kernel runs every binary of the target family,
#    also those inside the build container, through QEMU automatically.
#  - the build container is pulled for the target CPU family (apptainer pull --arch ...)
#  - the CPU model that QEMU emulates is selected via $QEMU_CPU, which is passed into the
#    container. QEMU fakes /proc/cpuinfo for aarch64 and riscv64 accordingly, so that
#    archspec and compilers (-mcpu=native) detect the target CPU.
#
# Note: x86_64 as target (e.g. on an aarch64 build host) is NOT supported: QEMU does not
# fake /proc/cpuinfo for x86_64 targets, so archspec would see the host CPU.

# Map an EESSI CPU family (as in 'uname -m') to the architecture name used by
# container registries / 'apptainer pull --arch'
function eessi_container_arch_for_family() {
    case "$1" in
        x86_64)  echo "amd64" ;;
        aarch64) echo "arm64" ;;
        riscv64) echo "riscv64" ;;
        *)       return 1 ;;
    esac
}

# Map an EESSI software subdir (e.g. aarch64/neoverse_n1) to a QEMU CPU model.
# Can be overruled by setting $EESSI_QEMU_CPU_OVERRIDE (e.g. via 'exportvariable' in the bot command).
# Run 'qemu-aarch64-static -cpu help' / 'qemu-riscv64-static -cpu help' to see what your QEMU supports.
function eessi_qemu_cpu_for_subdir() {
    local subdir="$1"
    if [[ -n "${EESSI_QEMU_CPU_OVERRIDE}" ]]; then
        echo "${EESSI_QEMU_CPU_OVERRIDE}"
        return 0
    fi
    case "${subdir}" in
        aarch64/neoverse_n1)  echo "neoverse-n1" ;;
        aarch64/neoverse_v1)  echo "neoverse-v1" ;;
        aarch64/neoverse_v2)  echo "neoverse-v2" ;;
        aarch64/nvidia/grace) echo "neoverse-v2" ;;
        aarch64/a64fx)        echo "a64fx" ;;
        # Armv8.0 baseline for generic builds
        aarch64/generic)      echo "cortex-a57" ;;
        # RV64GC baseline: QEMU's 'rv64' enables many extensions by default, so switch those off
        riscv64/generic)      echo "rv64,v=false,h=false,zba=false,zbb=false,zbc=false,zbs=false,zfa=false,zicbom=false,zicboz=false,zihintntl=false,zihintpause=false,zawrs=false,sstc=false,svadu=false" ;;
        *)                    return 1 ;;
    esac
}

# Check that binfmt_misc has a usable entry for the given CPU family.
# Prints the interpreter on success, returns non-zero (with an explanation on stderr) otherwise.
function eessi_check_binfmt_for_family() {
    local family="$1"
    # EESSI_BINFMT_MISC_DIR only exists to allow testing these functions
    local entry="${EESSI_BINFMT_MISC_DIR:-/proc/sys/fs/binfmt_misc}/qemu-${family}"
    if [[ ! -r "${entry}" ]]; then
        echo "no binfmt_misc entry '${entry}' found; install qemu-user-static (or equivalent) on the build host" >&2
        return 1
    fi
    if ! grep -q '^enabled' "${entry}"; then
        echo "binfmt_misc entry '${entry}' is not enabled" >&2
        return 1
    fi
    # The 'F' flag is required: it makes the kernel open the interpreter when the entry is
    # registered, so it also works inside containers that do not contain QEMU
    if ! grep -E '^flags:' "${entry}" | grep -q 'F'; then
        echo "binfmt_misc entry '${entry}' lacks the 'F' (fix-binary) flag, it will not work inside containers" >&2
        return 1
    fi
    grep '^interpreter' "${entry}" | awk '{print $2}'
}

# Set up QEMU emulation if the target software subdir is for a different CPU family than the host.
# Sets & exports:
#  - EESSI_EMULATED (1 if emulation is used, empty otherwise)
#  - EESSI_TARGET_CPU_FAMILY (CPU family of the target, e.g. aarch64)
#  - EESSI_CONTAINER_ARCH (architecture to pull the build container for, picked up by eessi_container.sh)
#  - EESSI_QEMU_CPU (QEMU CPU model, passed into the container as $QEMU_CPU by eessi_container.sh)
# Arguments: $1 = target software subdir (e.g. aarch64/neoverse_n1), $2 = host CPU family (uname -m)
function eessi_setup_emulation() {
    local subdir="$1"
    local host_family="$2"
    local target_family="${subdir%%/*}"
    export EESSI_TARGET_CPU_FAMILY="${target_family:-${host_family}}"
    export EESSI_EMULATED=

    if [[ -z "${subdir}" || "${target_family}" == "${host_family}" ]]; then
        echo "qemu_emulation: native build (host: ${host_family}, target: ${subdir:-<autodetect>})"
        return 0
    fi

    echo "qemu_emulation: host CPU family '${host_family}' differs from target '${subdir}', using QEMU emulation"

    if [[ "${target_family}" == "x86_64" ]]; then
        fatal_error "qemu_emulation: emulating x86_64 is not supported (QEMU does not fake /proc/cpuinfo for x86_64)"
    fi

    local interpreter
    interpreter=$(eessi_check_binfmt_for_family "${target_family}") \
        || fatal_error "qemu_emulation: cannot emulate ${target_family} on this build host (see message above)"
    echo "qemu_emulation: binfmt_misc interpreter for ${target_family}: ${interpreter}"

    EESSI_CONTAINER_ARCH=$(eessi_container_arch_for_family "${target_family}") \
        || fatal_error "qemu_emulation: unknown container architecture for CPU family '${target_family}'"
    export EESSI_CONTAINER_ARCH

    EESSI_QEMU_CPU=$(eessi_qemu_cpu_for_subdir "${subdir}") \
        || fatal_error "qemu_emulation: no QEMU CPU model known for '${subdir}'; set EESSI_QEMU_CPU_OVERRIDE"
    export EESSI_QEMU_CPU

    # check that the installed QEMU knows this CPU model (models differ between QEMU versions, e.g.
    # neoverse-v2 is not in QEMU 8.2); otherwise every process in the container would fail to start.
    # The interpreter is often a '*-binfmt-P' symlink, which expects binfmt-style arguments, so resolve it first
    local qemu_bin cpu_model="${EESSI_QEMU_CPU%%,*}"
    qemu_bin=$(readlink -f "${interpreter}")
    if [[ -x "${qemu_bin}" ]]; then
        if ! "${qemu_bin}" -cpu help 2>/dev/null | grep -qw -- "${cpu_model}"; then
            fatal_error "qemu_emulation: CPU model '${cpu_model}' is not supported by ${qemu_bin} ('${qemu_bin} -cpu help' lists the supported ones)"
        fi
    else
        echo_yellow "qemu_emulation: could not run ${qemu_bin} to check whether it supports CPU model '${cpu_model}'"
    fi

    export EESSI_EMULATED=1
    echo "qemu_emulation: EESSI_CONTAINER_ARCH='${EESSI_CONTAINER_ARCH}', EESSI_QEMU_CPU='${EESSI_QEMU_CPU}'"
}
