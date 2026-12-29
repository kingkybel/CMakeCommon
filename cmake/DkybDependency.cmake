include_guard(GLOBAL)

if(NOT CMAKE_SCRIPT_MODE_FILE)
    include(ExternalProject)
    include(GNUInstallDirs)
endif()

# Keep dependency installs in the shared cache unless a project chooses another prefix.
if(NOT DEFINED DKYB_DEPENDENCY_SYSTEM_INSTALL_USE_SUDO)
    set(DKYB_DEPENDENCY_SYSTEM_INSTALL_USE_SUDO OFF)
endif()

# Return the configured dependency cache root or a build-local default.
function(dkyb_dependency_cache_root _out)
    if(DKYB_DEPENDENCY_CACHE_ROOT)
        set(${_out} "${DKYB_DEPENDENCY_CACHE_ROOT}" PARENT_SCOPE)
    else()
        if(DEFINED ENV{HOME})
            set(_default_root "$ENV{HOME}/.cache/dkyb-dependency-cache")
        else()
            set(_default_root "${CMAKE_BINARY_DIR}/.dkyb-dependency-cache")
        endif()
        set(${_out} "${_default_root}" PARENT_SCOPE)
    endif()
endfunction()

# Convert a name or version into a stable key safe for paths and properties.
function(dkyb_dependency_sanitize identifier _out)
    string(REGEX REPLACE "[^A-Za-z0-9]" "_" _clean "${identifier}")
    string(TOLOWER "${_clean}" _lower)
    set(${_out} "${_lower}" PARENT_SCOPE)
endfunction()

# Store and retrieve dependency configuration as global CMake properties.
function(dkyb_dependency_register_argument NAME KEY VALUE)
    set(_prop_name "DKYB_DEP_${NAME}_${KEY}")
    set_property(GLOBAL PROPERTY "${_prop_name}" "${VALUE}")
endfunction()

function(dkyb_dependency_get_argument NAME KEY _out)
    set(_prop_name "DKYB_DEP_${NAME}_${KEY}")
    get_property(_value GLOBAL PROPERTY "${_prop_name}")
    if(_value)
        set(${_out} "${_value}" PARENT_SCOPE)
    else()
        set(${_out} "" PARENT_SCOPE)
    endif()
endfunction()

# Register download, source-control, and CMake options for a dependency.
function(dkyb_register_dependency NAME)
    set(options)
    set(oneValueArgs GIT_REPOSITORY ARCHIVE_URL_TEMPLATE LATEST_ASSET_URL LATEST_GIT_TAG SOURCE_SUBDIR VERSION_TRANSFORM GIT_TAG_TEMPLATE)
    set(multiValueArgs CMAKE_ARGS)
    cmake_parse_arguments(DKYB_DEP_REG "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if(DKYB_DEP_REG_GIT_REPOSITORY)
        dkyb_dependency_register_argument(${NAME} GIT_REPOSITORY "${DKYB_DEP_REG_GIT_REPOSITORY}")
    endif()
    if(DKYB_DEP_REG_ARCHIVE_URL_TEMPLATE)
        dkyb_dependency_register_argument(${NAME} ARCHIVE_URL_TEMPLATE "${DKYB_DEP_REG_ARCHIVE_URL_TEMPLATE}")
    endif()
    if(DKYB_DEP_REG_LATEST_ASSET_URL)
        dkyb_dependency_register_argument(${NAME} LATEST_ASSET_URL "${DKYB_DEP_REG_LATEST_ASSET_URL}")
    endif()
    if(DKYB_DEP_REG_LATEST_GIT_TAG)
        dkyb_dependency_register_argument(${NAME} LATEST_GIT_TAG "${DKYB_DEP_REG_LATEST_GIT_TAG}")
    endif()
    if(DKYB_DEP_REG_SOURCE_SUBDIR)
        dkyb_dependency_register_argument(${NAME} SOURCE_SUBDIR "${DKYB_DEP_REG_SOURCE_SUBDIR}")
    endif()
    if(DKYB_DEP_REG_CMAKE_ARGS)
        dkyb_dependency_register_argument(${NAME} CMAKE_ARGS "${DKYB_DEP_REG_CMAKE_ARGS}")
    endif()
    if(DKYB_DEP_REG_VERSION_TRANSFORM)
        dkyb_dependency_register_argument(${NAME} VERSION_TRANSFORM "${DKYB_DEP_REG_VERSION_TRANSFORM}")
    endif()
    if(DKYB_DEP_REG_GIT_TAG_TEMPLATE)
        dkyb_dependency_register_argument(${NAME} GIT_TAG_TEMPLATE "${DKYB_DEP_REG_GIT_TAG_TEMPLATE}")
    endif()
endfunction()

# Record one dependency declaration from a project's DkybDependencies.cmake file.
function(dkyb_project_dependency)
    set(options)
    set(oneValueArgs NAME PROVIDER VERSION APT_PACKAGE CMAKE_PACKAGE GIT_REPOSITORY GIT_REF INCLUDE_SUBDIR)
    set(multiValueArgs CMAKE_ARGS)
    cmake_parse_arguments(DKYB_PROJECT_DEP "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if(NOT DKYB_PROJECT_DEP_NAME OR NOT DKYB_PROJECT_DEP_PROVIDER)
        message(FATAL_ERROR "dkyb_project_dependency requires NAME and PROVIDER")
    endif()
    string(TOUPPER "${DKYB_PROJECT_DEP_PROVIDER}" _provider)
    if(NOT _provider STREQUAL "APT" AND NOT _provider STREQUAL "GIT")
        message(FATAL_ERROR "Dependency ${DKYB_PROJECT_DEP_NAME} has unsupported provider '${DKYB_PROJECT_DEP_PROVIDER}'")
    endif()
    if(_provider STREQUAL "APT" AND NOT DKYB_PROJECT_DEP_APT_PACKAGE)
        message(FATAL_ERROR "APT dependency ${DKYB_PROJECT_DEP_NAME} requires APT_PACKAGE")
    endif()
    if(_provider STREQUAL "GIT" AND NOT DKYB_PROJECT_DEP_GIT_REPOSITORY)
        message(FATAL_ERROR "Git dependency ${DKYB_PROJECT_DEP_NAME} requires GIT_REPOSITORY")
    endif()

    get_property(_dependencies GLOBAL PROPERTY DKYB_PROJECT_DEPENDENCIES)
    list(FIND _dependencies "${DKYB_PROJECT_DEP_NAME}" _dependency_index)
    if(NOT _dependency_index EQUAL -1)
        message(FATAL_ERROR "Dependency ${DKYB_PROJECT_DEP_NAME} is declared more than once")
    endif()
    set_property(GLOBAL APPEND PROPERTY DKYB_PROJECT_DEPENDENCIES "${DKYB_PROJECT_DEP_NAME}")
    foreach(_key IN ITEMS PROVIDER VERSION APT_PACKAGE CMAKE_PACKAGE GIT_REPOSITORY GIT_REF INCLUDE_SUBDIR CMAKE_ARGS)
        set_property(GLOBAL PROPERTY "DKYB_PROJECT_DEP_${DKYB_PROJECT_DEP_NAME}_${_key}" "${DKYB_PROJECT_DEP_${_key}}")
    endforeach()
endfunction()

# Run the shared dependency bootstrap and expose installed packages to this project.
function(dkyb_initialize_dependencies)
    set(options)
    set(oneValueArgs MANIFEST)
    cmake_parse_arguments(DKYB "${options}" "${oneValueArgs}" "" ${ARGN})
    if(NOT DKYB_MANIFEST)
        set(DKYB_MANIFEST "${CMAKE_SOURCE_DIR}/cmake/DkybDependencies.cmake")
    endif()
    if(NOT EXISTS "${DKYB_MANIFEST}")
        message(STATUS "No dependency manifest at ${DKYB_MANIFEST}")
        return()
    endif()

    if(NOT DKYB_DEPENDENCY_BUILD_TYPE)
        set(DKYB_DEPENDENCY_BUILD_TYPE Release)
    endif()
    if(NOT DEFINED DKYB_DEPENDENCY_APT_USE_SUDO)
        set(DKYB_DEPENDENCY_APT_USE_SUDO ON)
    endif()

    include("${DKYB_MANIFEST}")
    get_property(_dependencies GLOBAL PROPERTY DKYB_PROJECT_DEPENDENCIES)
    set(_dkyb_apt_packages_available)
    foreach(_name IN LISTS _dependencies)
        get_property(_provider GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_PROVIDER")
        get_property(_version GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_VERSION")
        get_property(_package GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_CMAKE_PACKAGE")
        if(NOT _provider STREQUAL "APT" OR NOT _package)
            continue()
        endif()

        if(_version AND NOT _version STREQUAL "latest")
            find_package(${_package} ${_version} QUIET)
        else()
            find_package(${_package} QUIET)
        endif()
        if(${_package}_FOUND)
            list(APPEND _dkyb_apt_packages_available "${_name}")
        endif()
    endforeach()

    execute_process(
        COMMAND "${CMAKE_COMMAND}"
            "-DDKYB_DEPENDENCY_MANIFEST=${DKYB_MANIFEST}"
            "-DDKYB_DEPENDENCY_CACHE_ROOT=${DKYB_DEPENDENCY_CACHE_ROOT}"
            "-DDKYB_DEPENDENCY_BUILD_TYPE=${DKYB_DEPENDENCY_BUILD_TYPE}"
            "-DDKYB_DEPENDENCY_APT_USE_SUDO=${DKYB_DEPENDENCY_APT_USE_SUDO}"
            "-DDKYB_DEPENDENCY_APT_PACKAGES_AVAILABLE=${_dkyb_apt_packages_available}"
            "-DDKYB_C_COMPILER=${CMAKE_C_COMPILER}"
            "-DDKYB_CXX_COMPILER=${CMAKE_CXX_COMPILER}"
            "-DDKYB_CXX_COMPILER_ID=${CMAKE_CXX_COMPILER_ID}"
            "-DDKYB_CXX_COMPILER_VERSION=${CMAKE_CXX_COMPILER_VERSION}"
            "-P" "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/DkybDependencyBootstrap.cmake"
        RESULT_VARIABLE _bootstrap_result
    )
    if(NOT _bootstrap_result EQUAL 0)
        message(FATAL_ERROR "Failed to prepare dependencies from ${DKYB_MANIFEST}")
    endif()

    foreach(_name IN LISTS _dependencies)
        get_property(_provider GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_PROVIDER")
        get_property(_version GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_VERSION")
        get_property(_package GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_CMAKE_PACKAGE")
        get_property(_include_subdir GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_INCLUDE_SUBDIR")

        if(_provider STREQUAL "GIT")
            dkyb_dependency_cache_root(_cache_root)
            dkyb_dependency_sanitize("${_name}" _name_key)
            string(REGEX REPLACE "[^A-Za-z0-9_.-]" "_" _toolchain_key "${CMAKE_CXX_COMPILER_ID}-${CMAKE_CXX_COMPILER_VERSION}")
            set(_install_prefix "${_cache_root}/install/${_toolchain_key}/${DKYB_DEPENDENCY_BUILD_TYPE}/${_name_key}")
            list(APPEND CMAKE_PREFIX_PATH "${_install_prefix}")
            if(_include_subdir)
                include_directories(SYSTEM "${_install_prefix}/${_include_subdir}")
            else()
                include_directories(SYSTEM "${_install_prefix}/include")
            endif()
        endif()

        if(_provider STREQUAL "APT" AND _package)
            if(_version)
                find_package(${_package} ${_version} REQUIRED)
            else()
                find_package(${_package} REQUIRED)
            endif()
        elseif(_package)
            if(_version AND NOT _version STREQUAL "latest")
                find_package(${_package} ${_version} CONFIG REQUIRED)
            else()
                find_package(${_package} CONFIG REQUIRED)
            endif()
        endif()
    endforeach()
    set(CMAKE_PREFIX_PATH "${CMAKE_PREFIX_PATH}" PARENT_SCOPE)
endfunction()

# Store and retrieve results associated with one resolved dependency version.
function(dkyb_dependency_record NAME VERSION KEY VALUE)
    dkyb_dependency_sanitize("${VERSION}" _version_key)
    set(_prop_name "DKYB_DEP_${NAME}_${_version_key}_${KEY}")
    set_property(GLOBAL PROPERTY "${_prop_name}" "${VALUE}")
endfunction()

function(dkyb_dependency_lookup NAME VERSION KEY _out)
    dkyb_dependency_sanitize("${VERSION}" _version_key)
    set(_prop_name "DKYB_DEP_${NAME}_${_version_key}_${KEY}")
    get_property(_value GLOBAL PROPERTY "${_prop_name}")
    if(_value)
        set(${_out} "${_value}" PARENT_SCOPE)
    else()
        set(${_out} "" PARENT_SCOPE)
    endif()
endfunction()

# Resolve the special "latest" request to a registered tag when available.
function(dkyb_dependency_resolve_version NAME VERSION _out)
    if(VERSION STREQUAL "latest")
        dkyb_dependency_get_argument(${NAME} LATEST_GIT_TAG _latest_git)
        if(_latest_git)
            set(${_out} "${_latest_git}" PARENT_SCOPE)
        else()
            set(${_out} "latest" PARENT_SCOPE)
        endif()
    else()
        set(${_out} "${VERSION}" PARENT_SCOPE)
    endif()
endfunction()

# Download and unpack a registered release archive into the dependency cache.
function(dkyb_fetch NAME VERSION)
    dkyb_dependency_resolve_version(${NAME} ${VERSION} _resolved_version)
    dkyb_dependency_cache_root(_cache_root)
    dkyb_dependency_sanitize("${_resolved_version}" _version_key)
    set(_target_root "${_cache_root}/${NAME}/${_version_key}")

    if(EXISTS "${_target_root}/.dkyb-fetch-ok")
        message(STATUS "${NAME}@${_resolved_version} already fetched; using cache at ${_target_root}")
        dkyb_dependency_record(${NAME} ${_resolved_version} FETCH_ROOT "${_target_root}")
        return()
    endif()

    file(MAKE_DIRECTORY "${_target_root}")
    dkyb_dependency_get_argument(${NAME} ARCHIVE_URL_TEMPLATE _template)
    dkyb_dependency_get_argument(${NAME} LATEST_ASSET_URL _latest_asset)

    dkyb_dependency_get_argument(${NAME} VERSION_TRANSFORM _version_transform)
    set(_template_version "${_resolved_version}")
    if(_version_transform STREQUAL "underscore")
        string(REPLACE "." "_" _template_version "${_template_version}")
    elseif(_version_transform STREQUAL "hyphen")
        string(REPLACE "." "-" _template_version "${_template_version}")
    endif()

    if(_resolved_version STREQUAL "latest" AND _latest_asset)
        set(_artifact_url "${_latest_asset}")
    elseif(_template)
        string(REPLACE "<version>" "${_template_version}" _artifact_url "${_template}")
    else()
        message(FATAL_ERROR "No download template recorded for dependency ${NAME}")
    endif()

    file(TIMESTAMP "${_target_root}" _unused OUTPUT_FORMAT UNIX)
    set(_asset_filename "${NAME}-${_resolved_version}.archive")
    set(_download_path "${_target_root}/${_asset_filename}")

    message(STATUS "Downloading ${NAME}@${_resolved_version} from ${_artifact_url}")
    file(DOWNLOAD
        ${_artifact_url}
        ${_download_path}
        SHOW_PROGRESS
        STATUS _download_status
        LOG log)
    list(GET _download_status 0 _status_code)
    if(NOT _status_code EQUAL 0)
        list(GET _download_status 1 _status_msg)
        message(FATAL_ERROR "Failed to download ${_artifact_url}: ${_status_msg}")
    endif()

    set(_extract_dir "${_target_root}/contents")
    file(MAKE_DIRECTORY "${_extract_dir}")
    file(ARCHIVE_EXTRACT INPUT "${_download_path}" DESTINATION "${_extract_dir}")

    file(WRITE "${_target_root}/.dkyb-fetch-ok" "${_resolved_version}")
    dkyb_dependency_record(${NAME} ${_resolved_version} FETCH_ROOT "${_extract_dir}")

    message(STATUS "Fetched ${NAME}@${_resolved_version} into ${_extract_dir}")
endfunction()

# Configure an ExternalProject build and install it into the chosen prefix.
function(dkyb_build_and_cache NAME VERSION)
    set(_requested_version "${VERSION}")
    dkyb_dependency_resolve_version(${NAME} ${VERSION} _resolved_version)
    dkyb_dependency_cache_root(_cache_root)

    dkyb_dependency_get_argument(${NAME} GIT_REPOSITORY _repo)
    if(NOT _repo)
        message(FATAL_ERROR "Dependency ${NAME} has no Git repository registered")
    endif()

    dkyb_dependency_get_argument(${NAME} SOURCE_SUBDIR _source_subdir)
    dkyb_dependency_get_argument(${NAME} CMAKE_ARGS _extra_cmake_args)

    if(_resolved_version STREQUAL "latest")
        dkyb_dependency_get_argument(${NAME} LATEST_GIT_TAG _git_tag)
        if(NOT _git_tag)
            dkyb_dependency_get_argument(${NAME} GIT_TAG_TEMPLATE _git_tag)
            if(NOT _git_tag)
                set(_git_tag "main")
            endif()
        endif()
        if(_git_tag MATCHES "^refs/")
            set(_git_ref "${_git_tag}")
        else()
            set(_git_ref "refs/heads/${_git_tag}")
        endif()
        find_package(Git REQUIRED)
        execute_process(
            COMMAND ${GIT_EXECUTABLE} ls-remote "${_repo}" "${_git_ref}"
            RESULT_VARIABLE _ls_remote_result
            OUTPUT_VARIABLE _ls_remote_output
            ERROR_VARIABLE _ls_remote_error
            OUTPUT_STRIP_TRAILING_WHITESPACE
        )
        if(NOT _ls_remote_result EQUAL 0)
            message(FATAL_ERROR "Failed to resolve ${NAME} Git ref ${_git_ref}: ${_ls_remote_error}")
        endif()
        string(REGEX MATCH "^[0-9a-fA-F]+" _git_commit "${_ls_remote_output}")
        if(NOT _git_commit)
            message(FATAL_ERROR "Git ref ${_git_ref} was not found in ${_repo}")
        endif()
        set(_git_tag "${_git_commit}")
        set(_resolved_version "${_git_commit}")
    else()
        dkyb_dependency_get_argument(${NAME} GIT_TAG_TEMPLATE _git_tag_template)
        if(_git_tag_template)
            string(REPLACE "<version>" "${_resolved_version}" _git_tag "${_git_tag_template}")
        else()
            set(_git_tag "${_resolved_version}")
        endif()
    endif()

    dkyb_dependency_sanitize("${NAME}" _name_key)
    dkyb_dependency_sanitize("${_resolved_version}" _version_key_sanitized)
    set(_target_name "dkyb_build_${_name_key}_${_version_key_sanitized}")
    set(_external_prefix "${_cache_root}/${NAME}/${_version_key_sanitized}/external")
    set(_tmp_root "${_external_prefix}/tmp")
    file(MAKE_DIRECTORY "${_external_prefix}")
    file(MAKE_DIRECTORY "${_tmp_root}")

    if(DKYB_DEPENDENCY_SYSTEM_INSTALL_PREFIX)
        set(_install_prefix "${DKYB_DEPENDENCY_SYSTEM_INSTALL_PREFIX}")
    else()
        set(_install_prefix "${_cache_root}/install")
    endif()

    if(TARGET ${_target_name})
        message(STATUS "Build target ${_target_name} already defined")
    else()
        set(_configure_args
            "-DCMAKE_INSTALL_PREFIX=${_install_prefix}"
            -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
            -S <SOURCE_DIR>
            -B <BINARY_DIR>
        )
        if(CMAKE_C_COMPILER)
            list(APPEND _configure_args "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}")
        endif()
        if(CMAKE_CXX_COMPILER)
            list(APPEND _configure_args "-DCMAKE_CXX_COMPILER=${CMAKE_CXX_COMPILER}")
        endif()
        if(_extra_cmake_args)
            list(APPEND _configure_args ${_extra_cmake_args})
        endif()

        set(_external_args
            PREFIX "${_external_prefix}"
            GIT_REPOSITORY "${_repo}"
            GIT_TAG "${_git_tag}"
            CMAKE_ARGS ${_configure_args}
            # The source ref is pinned to a commit above; a changed "latest" ref creates a new cache key.
            UPDATE_DISCONNECTED ON
            INSTALL_DIR "${_install_prefix}"
            TMP_DIR "${_tmp_root}"
        )
        if(_source_subdir)
            list(APPEND _external_args SOURCE_SUBDIR "${_source_subdir}")
        endif()

        message(STATUS "Configuring build for ${NAME}@${_resolved_version}")
        set(_install_command
            ${CMAKE_COMMAND} --install <BINARY_DIR> --prefix "${_install_prefix}"
        )
        if(DKYB_DEPENDENCY_SYSTEM_INSTALL_USE_SUDO)
            set(_install_command sudo env "PATH=$ENV{PATH}" ${_install_command})
        endif()
        list(APPEND _install_command COMMAND ${CMAKE_COMMAND} -E touch "${_external_prefix}/.dkyb-build-ok")

        ExternalProject_Add(
            ${_target_name}
            ${_external_args}
            INSTALL_COMMAND ${_install_command}
        )
    endif()

    dkyb_dependency_record(${NAME} ${_requested_version} BUILD_PREFIX "${_install_prefix}")
    dkyb_dependency_record(${NAME} ${_requested_version} BUILD_TARGET ${_target_name})
    if(NOT _requested_version STREQUAL _resolved_version)
        dkyb_dependency_record(${NAME} ${_resolved_version} BUILD_PREFIX "${_install_prefix}")
        dkyb_dependency_record(${NAME} ${_resolved_version} BUILD_TARGET ${_target_name})
    endif()
endfunction()
