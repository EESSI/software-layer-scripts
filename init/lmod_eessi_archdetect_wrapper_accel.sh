# This can be leveraged by the source_sh() feature of Lmod
# Recent Lmod clears LD_LIBRARY_PATH while it runs (keeping the original in __LMOD_PROTECTED_LD_LIBRARY_PATH);
# restore it for archdetect only, so nvidia-smi can find the NVIDIA libraries when the drivers are
# exposed this way (like in a container)
export EESSI_ACCEL_SUBDIR=$(
    LD_LIBRARY_PATH="${__LMOD_PROTECTED_LD_LIBRARY_PATH:-$LD_LIBRARY_PATH}" \
    "$(dirname "$(readlink -f "$BASH_SOURCE")")/eessi_archdetect.sh" accelpath
)
