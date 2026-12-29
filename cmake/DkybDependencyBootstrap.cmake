cmake_minimum_required(VERSION 3.26)

if(NOT DKYB_DEPENDENCY_MANIFEST OR NOT EXISTS "${DKYB_DEPENDENCY_MANIFEST}")
    message(FATAL_ERROR "Set DKYB_DEPENDENCY_MANIFEST to an existing DkybDependencies.cmake file")
endif()

include(${CMAKE_CURRENT_LIST_DIR}/DkybDependency.cmake)
include(${DKYB_DEPENDENCY_MANIFEST})

dkyb_dependency_cache_root(_cache_root)
if(NOT DKYB_DEPENDENCY_BUILD_TYPE)
    set(DKYB_DEPENDENCY_BUILD_TYPE Release)
endif()
if(NOT DEFINED DKYB_DEPENDENCY_APT_USE_SUDO OR DKYB_DEPENDENCY_APT_USE_SUDO STREQUAL "")
    set(DKYB_DEPENDENCY_APT_USE_SUDO ON)
endif()

find_program(_git git REQUIRED)
find_program(_cmake cmake REQUIRED)
get_property(_dependencies GLOBAL PROPERTY DKYB_PROJECT_DEPENDENCIES)
set(_apt_updated OFF)
set(_fingerprint_entries)
execute_process(COMMAND id -u OUTPUT_VARIABLE _uid OUTPUT_STRIP_TRAILING_WHITESPACE)

foreach(_name IN LISTS _dependencies)
    get_property(_provider GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_PROVIDER")
    get_property(_version GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_VERSION")
    get_property(_package GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_APT_PACKAGE")
    get_property(_repository GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_GIT_REPOSITORY")
    get_property(_ref GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_GIT_REF")
    get_property(_cmake_args GLOBAL PROPERTY "DKYB_PROJECT_DEP_${_name}_CMAKE_ARGS")

    if(_provider STREQUAL "APT")
        list(APPEND _fingerprint_entries "${_name}:apt:${_package}:${_version}")
        if(DKYB_DEPENDENCY_RESOLVE_ONLY)
            continue()
        endif()
        list(FIND DKYB_DEPENDENCY_APT_PACKAGES_AVAILABLE "${_name}" _apt_package_index)
        if(NOT _apt_package_index EQUAL -1)
            message(STATUS "Dependency ${_name}: CMake package already available")
            continue()
        endif()
        find_program(_dpkg_query dpkg-query REQUIRED)
        find_program(_dpkg dpkg REQUIRED)
        find_program(_apt_get apt-get REQUIRED)
        execute_process(
            COMMAND "${_dpkg_query}" -W "-f=\${Version}" "${_package}"
            RESULT_VARIABLE _query_result
            OUTPUT_VARIABLE _installed_version
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
        )
        set(_package_ok OFF)
        if(_query_result EQUAL 0)
            if(NOT _version)
                set(_package_ok ON)
            else()
                execute_process(
                    COMMAND "${_dpkg}" --compare-versions "${_installed_version}" ge "${_version}"
                    RESULT_VARIABLE _version_result
                )
                if(_version_result EQUAL 0)
                    set(_package_ok ON)
                endif()
            endif()
        endif()

        if(NOT _package_ok)
            if(_uid STREQUAL "0" OR NOT DKYB_DEPENDENCY_APT_USE_SUDO)
                set(_apt_prefix)
            else()
                find_program(_sudo sudo REQUIRED)
                set(_apt_prefix "${_sudo}")
            endif()
            if(NOT _apt_updated)
                execute_process(COMMAND ${_apt_prefix} "${_apt_get}" update RESULT_VARIABLE _apt_update_result)
                if(NOT _apt_update_result EQUAL 0)
                    message(FATAL_ERROR "apt-get update failed while preparing ${_name}")
                endif()
                set(_apt_updated ON)
            endif()
            execute_process(
                COMMAND ${_apt_prefix} "${_apt_get}" install -y "${_package}"
                RESULT_VARIABLE _apt_install_result
            )
            if(NOT _apt_install_result EQUAL 0)
                message(FATAL_ERROR "Failed to install apt package ${_package} for ${_name}")
            endif()
            if(_version)
                execute_process(
                    COMMAND "${_dpkg_query}" -W "-f=\${Version}" "${_package}"
                    RESULT_VARIABLE _query_result
                    OUTPUT_VARIABLE _installed_version
                    OUTPUT_STRIP_TRAILING_WHITESPACE
                )
                execute_process(
                    COMMAND "${_dpkg}" --compare-versions "${_installed_version}" ge "${_version}"
                    RESULT_VARIABLE _version_result
                )
                if(NOT _version_result EQUAL 0)
                    message(FATAL_ERROR "${_package} ${_installed_version} is older than required ${_version}")
                endif()
            endif()
        endif()
        message(STATUS "Dependency ${_name}: apt package ${_package} ${_installed_version}")

    elseif(_provider STREQUAL "GIT")
        if(NOT _ref)
            if(_version AND NOT _version STREQUAL "latest")
                set(_ref "${_version}")
            else()
                set(_ref main)
            endif()
        endif()
        if(_ref MATCHES "^refs/")
            set(_query_ref "${_ref}")
        else()
            set(_query_ref "refs/heads/${_ref}")
        endif()
        execute_process(
            COMMAND "${_git}" ls-remote "${_repository}" "${_query_ref}"
            RESULT_VARIABLE _ls_result
            OUTPUT_VARIABLE _ls_output
            ERROR_VARIABLE _ls_error
            OUTPUT_STRIP_TRAILING_WHITESPACE
        )
        if(NOT _ls_result EQUAL 0)
            message(FATAL_ERROR "Failed to resolve ${_name} ${_ref}: ${_ls_error}")
        endif()
        string(REGEX MATCH "^[0-9a-fA-F]+" _commit "${_ls_output}")
        if(NOT _commit)
            message(FATAL_ERROR "Git ref ${_query_ref} was not found in ${_repository}")
        endif()
        list(APPEND _fingerprint_entries "${_name}:git:${_commit}")
        if(DKYB_DEPENDENCY_RESOLVE_ONLY)
            continue()
        endif()

        string(REGEX REPLACE "[^A-Za-z0-9]" "_" _name_key "${_name}")
        string(TOLOWER "${_name_key}" _name_key)
        string(REGEX REPLACE "[^A-Za-z0-9_.-]" "_" _toolchain_key "${DKYB_CXX_COMPILER_ID}-${DKYB_CXX_COMPILER_VERSION}")
        set(_source_dir "${_cache_root}/source/${_name_key}/${_commit}")
        set(_install_prefix "${_cache_root}/install/${_toolchain_key}/${DKYB_DEPENDENCY_BUILD_TYPE}/${_name_key}")
        set(_marker "${_cache_root}/built/${_name_key}/${_commit}/${_toolchain_key}/${DKYB_DEPENDENCY_BUILD_TYPE}.ok")

        if(NOT EXISTS "${_marker}")
            file(REMOVE_RECURSE "${_source_dir}" "${_install_prefix}")
            get_filename_component(_source_parent "${_source_dir}" DIRECTORY)
            file(MAKE_DIRECTORY "${_source_parent}")
            execute_process(
                COMMAND "${_git}" clone --no-checkout --recurse-submodules "${_repository}" "${_source_dir}"
                RESULT_VARIABLE _clone_result
            )
            if(NOT _clone_result EQUAL 0)
                message(FATAL_ERROR "Failed to clone ${_repository} for ${_name}")
            endif()
            execute_process(
                COMMAND "${_git}" -C "${_source_dir}" fetch --recurse-submodules origin "${_commit}"
                RESULT_VARIABLE _fetch_result
            )
            if(NOT _fetch_result EQUAL 0)
                message(FATAL_ERROR "Failed to fetch ${_name} commit ${_commit}")
            endif()
            execute_process(
                COMMAND "${_git}" -C "${_source_dir}" checkout --detach "${_commit}"
                RESULT_VARIABLE _checkout_result
            )
            if(NOT _checkout_result EQUAL 0)
                message(FATAL_ERROR "Failed to check out ${_name} commit ${_commit}")
            endif()
            execute_process(
                COMMAND "${_git}" -C "${_source_dir}" submodule update --init --recursive
                RESULT_VARIABLE _submodule_result
            )
            if(NOT _submodule_result EQUAL 0)
                message(FATAL_ERROR "Failed to initialize ${_name} submodules")
            endif()

            set(_build_dir "${_cache_root}/build/${_name_key}/${_commit}/${_toolchain_key}/${DKYB_DEPENDENCY_BUILD_TYPE}")
            file(MAKE_DIRECTORY "${_build_dir}")
            execute_process(
                COMMAND "${_cmake}" -S "${_source_dir}" -B "${_build_dir}"
                    "-DCMAKE_INSTALL_PREFIX=${_install_prefix}"
                    "-DCMAKE_BUILD_TYPE=${DKYB_DEPENDENCY_BUILD_TYPE}"
                    "-DBUILD_TESTING=OFF"
                    "-DCMAKE_C_COMPILER=${DKYB_C_COMPILER}"
                    "-DCMAKE_CXX_COMPILER=${DKYB_CXX_COMPILER}"
                    ${_cmake_args}
                RESULT_VARIABLE _configure_result
            )
            if(NOT _configure_result EQUAL 0)
                message(FATAL_ERROR "CMake configure failed for ${_name}@${_commit}")
            endif()
            execute_process(
                COMMAND "${_cmake}" --build "${_build_dir}" --config "${DKYB_DEPENDENCY_BUILD_TYPE}"
                RESULT_VARIABLE _build_result
            )
            if(NOT _build_result EQUAL 0)
                message(FATAL_ERROR "Build failed for ${_name}@${_commit}")
            endif()
            execute_process(
                COMMAND "${_cmake}" --install "${_build_dir}" --config "${DKYB_DEPENDENCY_BUILD_TYPE}"
                RESULT_VARIABLE _install_result
            )
            if(NOT _install_result EQUAL 0)
                message(FATAL_ERROR "Install failed for ${_name}@${_commit}")
            endif()
            get_filename_component(_marker_dir "${_marker}" DIRECTORY)
            file(MAKE_DIRECTORY "${_marker_dir}")
            file(WRITE "${_marker}" "${_commit}\n")
        endif()
        message(STATUS "Dependency ${_name}: Git ${_ref} at ${_commit}")
    endif()
endforeach()

if(DKYB_DEPENDENCY_FINGERPRINT_FILE)
    string(JOIN "\n" _fingerprint ${_fingerprint_entries})
    file(WRITE "${DKYB_DEPENDENCY_FINGERPRINT_FILE}" "${_fingerprint}\n")
endif()
