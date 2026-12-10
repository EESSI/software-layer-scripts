help([[
Description
===========
The European Environment for Scientific Software Installations (EESSI, pronounced as easy) is a collaboration between different European partners in HPC community.The goal of this project is to build a common stack of scientific software installations for HPC systems and beyond, including laptops, personal workstations and cloud infrastructure. 

More information
================
 - URL: https://www.eessi.io/docs/
]])
whatis("Description: The European Environment for Scientific Software Installations (EESSI, pronounced as easy) is a collaboration between different European partners in HPC community. The goal of this project is to build a common stack of scientific software installations for HPC systems and beyond, including laptops, personal workstations and cloud infrastructure.")
whatis("URL: https://www.eessi.io/docs/")
conflict("EESSI")
-- this is a version-agnostic module file, works for EESSI/2023.06, EESSI/2025.06, etc.
local eessi_version = myModuleVersion()
local eessi_repo = "/cvmfs/software.eessi.io"
local eessi_prefix = pathJoin(eessi_repo, "versions", eessi_version)
local eessi_compat_prefix = pathJoin(eessi_prefix, "compat")
local eessi_init_prefix = pathJoin(eessi_prefix, "init")
local eessi_software_layer_version_suffix = ""
local eessi_os_type = "linux"
-- for RISC-V clients we need to do some overrides, as things are stored in different CVMFS repositories
local eessi_software_subdir_override = os.getenv("EESSI_SOFTWARE_SUBDIR_OVERRIDE")
if (
    subprocess("uname -m"):gsub("\n$","") == "riscv64"
    or (eessi_software_subdir_override and string.find(eessi_software_subdir_override, "riscv64"))
    ) then
    if (eessi_version == "2023.06" or eessi_version == "20240402") then
        eessi_version_override = os.getenv("EESSI_VERSION_OVERRIDE") or ""
        index_suffix = string.find(eessi_version_override, '-')
        if index_suffix then
            eessi_software_layer_version_suffix = string.sub(eessi_version_override, index_suffix)
        end
        eessi_repo = "/cvmfs/riscv.eessi.io"
        eessi_prefix = pathJoin(eessi_repo, "versions", eessi_version .. eessi_software_layer_version_suffix)
        eessi_compat_prefix = pathJoin(eessi_prefix, "compat")
        if mode() == "load" then
            LmodMessage("RISC-V architecture detected, but there is no RISC-V support yet in the production repository.\n" ..
                        "Automatically switching to version " .. eessi_version .. " of the RISC-V development repository " .. eessi_repo .. ".\n" ..
                        "For more details about this repository, see https://www.eessi.io/docs/repositories/riscv.eessi.io/.")
        end
    elseif (eessi_version == "2025.06") then
        eessi_version_override = os.getenv("EESSI_VERSION_OVERRIDE") or ""
        index_suffix = string.find(eessi_version_override, '-')
        if index_suffix then
            eessi_software_layer_version_suffix = string.sub(eessi_version_override, index_suffix)
        end
        eessi_repo = "/cvmfs/dev.eessi.io/riscv"
        eessi_prefix = pathJoin(eessi_repo, "versions", eessi_version .. eessi_software_layer_version_suffix)
        if mode() == "load" then
            LmodMessage("This EESSI production version only provides a RISC-V compatibility layer,\n" ..
                        "software installations are provided by the EESSI development repository at " .. eessi_repo .. ".\n")
        end
        if not isDir(eessi_repo) then
            LmodError("The EESSI development repository dev.eessi.io is not mounted on your system.\n" ..
                      "This is required for RISC-V systems.")
        end
    -- RISCV and EESSI 2026.06 or later
    else
        if not os.getenv("EESSI_INIT_RISCV_SUPPRESS_SUPPORT_WARNING") then
            LmodWarning("You are loading EESSI " .. eessi_version .. " on a system with RISC-V CPU. The RISC-V target is only partially supported by this EESSI version. You may find that some modules which are available for other targets are not available for this target. (set EESSI_INIT_RISCV_SUPPRESS_SUPPORT_WARNING=1 in your environment to suppress this warning)")
        end
    end
end
setenv("EESSI_VERSION_DEFAULT", eessi_version)
setenv("EESSI_VERSION", eessi_version)
setenv("EESSI_CVMFS_REPO", eessi_repo)
setenv("EESSI_OS_TYPE", eessi_os_type)
function eessiDebug(text)
    -- Allow the old environment or the new one (EESSI_MODULE_...) to enable the debug print statements
    if (mode() == "load" and (os.getenv("EESSI_DEBUG_INIT") or os.getenv("EESSI_MODULE_DEBUG_INIT"))) then
        LmodMessage(text)
    end
end
function archdetect_cpu()
    local script = pathJoin(eessi_init_prefix, 'lmod_eessi_archdetect_wrapper.sh')
    -- make sure that we grab the value for architecture before the module unsets the environment variable (in unload mode)
    local archdetect_options = os.getenv("EESSI_ARCHDETECT_OPTIONS") or (os.getenv("EESSI_ARCHDETECT_OPTIONS_OVERRIDE") or "")
    if not os.getenv("EESSI_ARCHDETECT_OPTIONS_OVERRIDE") then
        if convertToCanonical(LmodVersion()) < convertToCanonical("8.6") then
            LmodError("Loading this modulefile requires using Lmod version >= 8.6, but you can export EESSI_ARCHDETECT_OPTIONS_OVERRIDE to the available cpu architecture in the form of: x86_64/intel/haswell:x86_64/generic or aarch64/neoverse_v1:aarch64/generic")
        end
        source_sh("bash", script)
    end
    -- EESSI_ARCHDETECT_OPTIONS is set by the script (_if_ it was called)
    archdetect_options = os.getenv("EESSI_ARCHDETECT_OPTIONS") or archdetect_options
    if archdetect_options then
        eessiDebug("Got archdetect CPU options: " .. archdetect_options)
        -- archdetect_options is a colon-separated list of CPU architectures that are compatible with
        -- the host CPU and ordered from most specific to least specific, e.g.,
        --     x86_64/intel/skylake_avx512:x86_64/intel/haswell:x86_64/generic
        -- We loop over the list, and return the highest matching arch for which a directory exists for this EESSI version
        for archdetect_filter_cpu in string.gmatch(archdetect_options, "([^" .. ":" .. "]+)") do
            if isDir(pathJoin(eessi_prefix, "software", eessi_os_type, archdetect_filter_cpu, "software")) then
                eessiDebug("Selected archdetect CPU: " .. archdetect_filter_cpu)
                return archdetect_filter_cpu
            end
        end
        LmodError("Software directory check for the detected architecture failed")
    else
        -- Still need to return something
        return nil
    end
end
function archdetect_accel()
    local script = pathJoin(eessi_init_prefix, 'lmod_eessi_archdetect_wrapper_accel.sh')
    -- for unload mode, we need to grab the value before it is unset
    local archdetect_accel = os.getenv("EESSI_ACCEL_SUBDIR") or (os.getenv("EESSI_ACCELERATOR_TARGET_OVERRIDE") or "")
    if not os.getenv("EESSI_ACCELERATOR_TARGET_OVERRIDE") then
        if convertToCanonical(LmodVersion()) < convertToCanonical("8.6") then
            LmodError("Loading this modulefile requires using Lmod version >= 8.6, but you can export EESSI_ACCELERATOR_TARGET_OVERRIDE to the available accelerator architecture in the form of: accel/nvidia/cc80")
        end
        -- this script sets EESSI_ACCEL_SUBDIR
        source_sh("bash", script)
    else
        setenv("EESSI_ACCEL_SUBDIR", os.getenv("EESSI_ACCELERATOR_TARGET_OVERRIDE"))
    end
    archdetect_accel = os.getenv("EESSI_ACCEL_SUBDIR") or archdetect_accel
    eessiDebug("Got archdetect accel option: " .. archdetect_accel)
    return archdetect_accel
end
-- archdetect finds the best compatible architecture, e.g., x86_64/amd/zen3
local archdetect = archdetect_cpu()
-- archdetect_accel() attempts to identify an accelerator, e.g., accel/nvidia/cc80
local archdetect_accel = archdetect_accel()
-- eessi_cpu_family is derived from  the archdetect match, e.g., x86_64
local eessi_cpu_family
if os.getenv("EESSI_CPU_FAMILY_OVERRIDE") then
    eessi_cpu_family = os.getenv("EESSI_CPU_FAMILY_OVERRIDE")
else
    eessi_cpu_family = archdetect:match("([^/]+)")
end
local eessi_software_subdir = archdetect
-- eessi_eprefix is the base location of the compat layer, e.g., /cvmfs/software.eessi.io/versions/<EESSI_VERSION>/compat/linux/x86_64
local eessi_eprefix = pathJoin(eessi_compat_prefix, eessi_os_type, eessi_cpu_family)
-- eessi_software_path is the location of the software installations, e.g.,
-- /cvmfs/software.eessi.io/versions/<EESSI_VERSION>/software/linux/x86_64/amd/zen3
local eessi_software_path = pathJoin(eessi_prefix, "software", eessi_os_type, eessi_software_subdir)
local eessi_modules_subdir = pathJoin("modules", "all")
-- eessi_module_path is the location of the _CPU_ module files, e.g.,
-- /cvmfs/software.eessi.io/versions/<EESSI_VERSION>/software/linux/x86_64/amd/zen3/modules/all
local eessi_module_path = pathJoin(eessi_software_path, eessi_modules_subdir)
local eessi_site_software_path
-- If EESSI_SITE_SOFTWARE_PREFIX is defined, replace /cvmfs/software.eessi.io (or more generally EESSI_CVMFS_REPO)
-- by that prefix. This ensures that the directory still contains the os/vendor/arch/micro-arch/accelerator etc
-- If it is not defined, default to a site installation prefix under host_injections
site_prefix = os.getenv("EESSI_SITE_SOFTWARE_PREFIX")
if site_prefix then
    eessi_site_software_path = string.gsub(eessi_software_path, eessi_repo, site_prefix)
else
    eessi_site_software_path = string.gsub(eessi_software_path, "versions", "host_injections")
end
-- Site module path is the same as the EESSI one, but with `versions` changed to `host_injections`, e.g.,
--  /cvmfs/software.eessi.io/host_injections/<EESSI_VERSION>/software/linux/x86_64/amd/zen3/modules/all
local eessi_site_module_path = pathJoin(eessi_site_software_path, eessi_modules_subdir)
setenv("EPREFIX",  eessi_eprefix)
eessiDebug("Setting EPREFIX to " .. eessi_eprefix)
setenv("EESSI_CPU_FAMILY", eessi_cpu_family)
eessiDebug("Setting EESSI_CPU_FAMILY to " .. eessi_cpu_family)
setenv("EESSI_SITE_SOFTWARE_PATH", eessi_site_software_path)
eessiDebug("Setting EESSI_SITE_SOFTWARE_PATH to " .. eessi_site_software_path)
setenv("EESSI_SITE_MODULEPATH", eessi_site_module_path)
eessiDebug("Setting EESSI_SITE_MODULEPATH to " .. eessi_site_module_path)
setenv("EESSI_SOFTWARE_SUBDIR", eessi_software_subdir)
eessiDebug("Setting EESSI_SOFTWARE_SUBDIR to " .. eessi_software_subdir)
setenv("EESSI_PREFIX", eessi_prefix)
eessiDebug("Setting EESSI_PREFIX to " .. eessi_prefix)
setenv("EESSI_INIT_PREFIX", eessi_init_prefix)
eessiDebug("Setting EESSI_INIT_PREFIX to " .. eessi_init_prefix)
setenv("EESSI_EPREFIX", eessi_eprefix)
eessiDebug("Setting EPREFIX to " .. eessi_eprefix)
prepend_path("PATH", pathJoin(eessi_eprefix, "bin"))
eessiDebug("Adding " .. pathJoin(eessi_eprefix, "bin") .. " to PATH")
prepend_path("PATH", pathJoin(eessi_eprefix, "usr", "bin"))
eessiDebug("Adding " .. pathJoin(eessi_eprefix, "usr", "bin") .. " to PATH")
setenv("EESSI_SOFTWARE_LAYER_VERSION_SUFFIX", eessi_software_layer_version_suffix)
eessiDebug("Setting EESSI_SOFTWARE_LAYER_VERSION_SUFFIX to " .. eessi_software_layer_version_suffix)
setenv("EESSI_SOFTWARE_PATH", eessi_software_path)
eessiDebug("Setting EESSI_SOFTWARE_PATH to " .. eessi_software_path)
setenv("EESSI_MODULEPATH", eessi_module_path)
eessiDebug("Setting EESSI_MODULEPATH to " .. eessi_module_path)
-- We ship our spider cache, so this location does not need to be spider-ed
if ( mode() ~= "spider" ) then
    prepend_path("MODULEPATH", eessi_module_path)
    eessiDebug("Adding " .. eessi_module_path .. " to MODULEPATH")
end

-- Make sure the EESSI cache is found, this is specified in the lmodrc.lua in the eessi_software_path
prepend_path("LMOD_RC", pathJoin(eessi_software_path, ".lmod", "lmodrc.lua"))
eessiDebug("Adding " .. pathJoin(eessi_software_path, ".lmod", "lmodrc.lua") .. " to LMOD_RC")
-- Make sure that a cache for site installations can also be found
prepend_path("LMOD_RC", pathJoin(eessi_site_software_path , ".lmod", "lmodrc.lua"))
eessiDebug("Adding " .. pathJoin(eessi_site_software_path , ".lmod", "lmodrc.lua") .. " to LMOD_RC")
-- Allow a Jupyter server started with EESSI loaded to find all it's hardcoded kernels
prepend_path("JUPYTER_PATH", pathJoin(eessi_software_path, ".jupyter"))
eessiDebug("Adding " .. pathJoin(eessi_software_path, ".jupyter") .. " to JUPYTER_PATH")

-- Use pushenv for LMOD_PACKAGE_PATH as this may be set locally by the site
pushenv("LMOD_PACKAGE_PATH", pathJoin(eessi_software_path, ".lmod"))
eessiDebug("Setting LMOD_PACKAGE_PATH to " .. pathJoin(eessi_software_path, ".lmod"))

-- the accelerator may have an empty value and we need to give some flexibility
-- * construct the path we expect to find
-- * then check it exists
-- * then update the modulepath
if not (archdetect_accel == nil or archdetect_accel == '') then
    -- The CPU subdirectory of the accelerator installations is _usually_ the same as host CPU, but this can be overridden
    eessi_accel_software_subdir = os.getenv("EESSI_ACCEL_SOFTWARE_SUBDIR_OVERRIDE") or eessi_software_subdir
    -- CPU location of the accelerator installations, e.g.,
    -- /cvmfs/software.eessi.io/versions/<EESSI_VERSION>/software/linux/x86_64/amd/zen3
    eessi_accel_software_path = pathJoin(eessi_prefix, "software", eessi_os_type, eessi_accel_software_subdir)
    -- location of the accelerator modules, e.g.,
    -- /cvmfs/software.eessi.io/versions/<EESSI_VERSION>/software/linux/x86_64/amd/zen3/accel/nvidia/cc80/modules/all
    eessi_module_path_accel = pathJoin(eessi_accel_software_path, archdetect_accel, eessi_modules_subdir)
    eessiDebug("Checking if " .. eessi_module_path_accel .. " exists")
    if not isDir(eessi_module_path_accel) then
        -- fall back to major version GPU arch if the exact one is not an option (i.e, 7.5 -> 7.0)
        local original_archdetect_accel = archdetect_accel
        archdetect_accel =  archdetect_accel:sub(1,-2) .. "0"
        eessiDebug("No directory for " .. original_archdetect_accel .. ", trying " .. archdetect_accel)
        eessi_module_path_accel = pathJoin(eessi_accel_software_path, archdetect_accel, eessi_modules_subdir)
    end
    if isDir(eessi_module_path_accel) then
        -- set the accelerator target based on what actually exists
        setenv("EESSI_ACCELERATOR_TARGET", archdetect_accel)
        setenv("EESSI_MODULEPATH_ACCEL", eessi_module_path_accel)
        if ( mode() ~= "spider" ) then
            prepend_path("MODULEPATH", eessi_module_path_accel)
            eessiDebug("Using accelerator modules at: " .. eessi_module_path_accel)
        end
    end
end

-- prepend the site module path last so it has priority
prepend_path("MODULEPATH", eessi_site_module_path)
eessiDebug("Adding " .. eessi_site_module_path .. " to MODULEPATH")

-- If EESSI_SITE_SOFTWARE_PREFIX is defined, replace /cvmfs/software.eessi.io (or more generally EESSI_CVMFS_REPO)
-- by that prefix to get the site accelerator path. This ensures that the directory still contains the 
-- os/vendor/arch/micro-arch/accelerator etc. If it is not defined, default to a site installation prefix under
-- host_injections
-- Note that we need the eessi_module_path_accel to construct either of these site installation accelerator paths
if eessi_module_path_accel then
    if site_prefix then
        eessi_module_path_site_accel = string.gsub(eessi_module_path_accel, eessi_repo, site_prefix)
    else
        eessi_module_path_site_accel = string.gsub(eessi_module_path_accel, "versions", "host_injections")
    end
    if isDir(eessi_module_path_site_accel) then
        setenv("EESSI_SITE_MODULEPATH_ACCEL", eessi_module_path_site_accel)
        prepend_path("MODULEPATH", eessi_module_path_site_accel)
        eessiDebug("Using site accelerator modules at: " .. eessi_module_path_site_accel)
    end
end

-- allow sites to add a family directive to the EESSI module,
-- e.g. for preventing that users load two different/incompatible stacks at the same time
family_name = os.getenv("EESSI_MODULE_FAMILY_NAME")
if family_name then
    family(family_name)
end

-- Change the PS1 to indicate you have EESSI loaded. For this to work, it requires that
-- PS1 exists _and_ is exported (i.e, an environment variable, *not* a shell variable)
-- (doesn't help with a csh or fish prompt, but we just live with that)
local quiet_load = false
if os.getenv("EESSI_MODULE_UPDATE_PS1") then
    local prompt = os.getenv("PS1")
    if prompt then
        local prefix = "{EESSI/" .. eessi_version .. "} "
        if mode() == "load" then
            -- Prepend prefix to PS1 without evaluating its contents
            execute{cmd="PS1=\"" .. prefix .. "$PS1\"", modeA={"load"}}
        elseif mode() == "unload" then
            -- Strip the prefix from beginning of PS1
            execute{cmd="PS1=\"${PS1#\"" .. prefix .. "\"}\"", modeA={"unload"}}
        end
    end
end

-- allow sites to make the EESSI module sticky by defining EESSI_MODULE_STICKY (to any value)
local load_message = "Module for EESSI/" .. eessi_version .. " loaded successfully"
if os.getenv("EESSI_MODULE_STICKY") then
    add_property("lmod","sticky")
    load_message = load_message .. " (requires '--force' option to unload or purge)"
end

-- set CURL_CA_BUNDLE and friends on RHEL-based systems
ca_bundle_file_rhel = "/etc/pki/tls/certs/ca-bundle.crt"
if isFile(ca_bundle_file_rhel) then
    pushenv("CURL_CA_BUNDLE", ca_bundle_file_rhel)
    pushenv("REQUESTS_CA_BUNDLE", ca_bundle_file_rhel)
    pushenv("SSL_CERT_FILE", ca_bundle_file_rhel)
    eessiDebug("Setting CURL_CA_BUNDLE,REQUESTS_CA_BUNDLE,SSL_CERT_FILE to " .. ca_bundle_file_rhel)
end

-- Avoid locale related problems by (temporarily) overwriting the locale with one we know exists ('locale -a')
pushenv ("LANG", "C.utf8")
pushenv ("LC_ALL", "C.utf8")
pushenv ("LC_CTYPE", "C.utf8")
pushenv ("LC_MESSAGES", "C.utf8")

if mode() == "load" then
    if not os.getenv("EESSI_MODULE_QUIET_LOAD") then
        LmodMessage(load_message)
    end
end
