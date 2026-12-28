include_guard(GLOBAL)

# Apply the shared compiler, configuration, and output-directory defaults.
function(dkyb_apply_common_settings)
    set(options)
    set(oneValueArgs CXX_STANDARD)
    set(multiValueArgs EXTRA_CXX_FLAGS)
    cmake_parse_arguments(DKYB "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if(NOT CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
        message(FATAL_ERROR "dkyb projects require the GCC toolchain from DkybToolchain.cmake")
    endif()
    if(NOT DKYB_GCC_VERSION)
        set(DKYB_GCC_VERSION 14)
    endif()
    string(REGEX MATCH "^[0-9]+" _dkyb_actual_gcc_major "${CMAKE_CXX_COMPILER_VERSION}")
    if(NOT _dkyb_actual_gcc_major STREQUAL "${DKYB_GCC_VERSION}")
        message(FATAL_ERROR "dkyb projects require GCC ${DKYB_GCC_VERSION}; found ${CMAKE_CXX_COMPILER_VERSION}")
    endif()

    if(NOT DKYB_CXX_STANDARD)
        set(DKYB_CXX_STANDARD 23)
    endif()

    # Build type defaults and allowed values (single-config + multi-config generators).
    if(NOT CMAKE_CONFIGURATION_TYPES AND NOT CMAKE_BUILD_TYPE)
        set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type" FORCE)
    endif()

    set(_dkyb_build_types "Debug;Release;RelWithDebInfo;MinSizeRel;Coverage;Performance")
    set(CMAKE_BUILD_TYPE "${CMAKE_BUILD_TYPE}" CACHE STRING "Build type" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS ${_dkyb_build_types})

    if(CMAKE_CONFIGURATION_TYPES)
        set(CMAKE_CONFIGURATION_TYPES "${_dkyb_build_types}" CACHE STRING "Configs" FORCE)
    endif()

    # Uniform output layout for all generators.
    set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${CMAKE_BUILD_TYPE}/bin" CACHE PATH "Runtime output directory" FORCE)
    set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${CMAKE_BUILD_TYPE}/lib" CACHE PATH "Library output directory" FORCE)
    set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${CMAKE_BUILD_TYPE}/lib" CACHE PATH "Archive output directory" FORCE)

    foreach(_dkyb_buildType IN LISTS _dkyb_build_types)
        string(TOUPPER "${_dkyb_buildType}" _dkyb_buildTypeUpper)
        set(CMAKE_RUNTIME_OUTPUT_DIRECTORY_${_dkyb_buildTypeUpper} "${CMAKE_BINARY_DIR}/${_dkyb_buildType}/bin" CACHE PATH "Runtime output directory for ${_dkyb_buildTypeUpper}" FORCE)
        set(CMAKE_LIBRARY_OUTPUT_DIRECTORY_${_dkyb_buildTypeUpper} "${CMAKE_BINARY_DIR}/${_dkyb_buildType}/lib" CACHE PATH "Library output directory for ${_dkyb_buildTypeUpper}" FORCE)
        set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY_${_dkyb_buildTypeUpper} "${CMAKE_BINARY_DIR}/${_dkyb_buildType}/lib" CACHE PATH "Archive output directory for ${_dkyb_buildTypeUpper}" FORCE)
    endforeach()

    # Keep warning and caller-provided flags common to every configuration.
    set(_dkyb_base_flags "-rdynamic -Wall -Werror")
    if(DKYB_EXTRA_CXX_FLAGS)
        string(JOIN " " _dkyb_extra_flags ${DKYB_EXTRA_CXX_FLAGS})
        set(_dkyb_base_flags "${_dkyb_base_flags} ${_dkyb_extra_flags}")
    endif()

    set(_dkyb_coverage_flags "-g -O0 -fno-default-inline --coverage -fprofile-abs-path -fprofile-arcs -fno-inline -fno-inline-small-functions -ftest-coverage -lgcov")
    set(_dkyb_performance_flags "-O3 -DNDEBUG -march=native -flto")

    set(CMAKE_CXX_FLAGS "${_dkyb_base_flags}" CACHE STRING "Default C++ compiler flags" FORCE)
    # Enable address and undefined-behavior checks in Debug builds, including at link time.
    set(_dkyb_debug_sanitizer_flags "-fsanitize=address,undefined -fno-omit-frame-pointer")
    set(CMAKE_CXX_FLAGS_DEBUG "-g ${_dkyb_debug_sanitizer_flags}" CACHE STRING "g++ debug flags" FORCE)
    set(CMAKE_EXE_LINKER_FLAGS_DEBUG "-fsanitize=address,undefined" CACHE STRING "g++ debug linker flags" FORCE)
    set(CMAKE_SHARED_LINKER_FLAGS_DEBUG "-fsanitize=address,undefined" CACHE STRING "g++ debug shared linker flags" FORCE)
    set(CMAKE_MODULE_LINKER_FLAGS_DEBUG "-fsanitize=address,undefined" CACHE STRING "g++ debug module linker flags" FORCE)
    set(CMAKE_CXX_FLAGS_RELWITHDEBINFO "-g -O2" CACHE STRING "g++ rel+dbg flags" FORCE)
    set(CMAKE_CXX_FLAGS_RELEASE "-O2" CACHE STRING "g++ release flags" FORCE)
    set(CMAKE_CXX_FLAGS_COVERAGE "${_dkyb_coverage_flags}" CACHE STRING "g++ coverage flags" FORCE)
    set(CMAKE_CXX_FLAGS_PERFORMANCE "${_dkyb_performance_flags}" CACHE STRING "g++ performance flags" FORCE)

    set(CMAKE_CXX_STANDARD ${DKYB_CXX_STANDARD} CACHE STRING "C++ standard" FORCE)
    set(CMAKE_CXX_STANDARD_REQUIRED ON CACHE BOOL "Require C++ standard" FORCE)
    set(CMAKE_CXX_EXTENSIONS OFF CACHE BOOL "Disable compiler-specific extensions" FORCE)
    set(CMAKE_EXPORT_COMPILE_COMMANDS ON CACHE BOOL "Export compile commands for tooling" FORCE)

    message(STATUS "BUILD TYPE ${CMAKE_BUILD_TYPE}")
    message(STATUS "C++ COMPILER ${CMAKE_CXX_COMPILER} (${CMAKE_CXX_COMPILER_VERSION})")
endfunction()

# Update each checked-out submodule to its remote revision and merge that revision.
function(dkyb_update_submodules)
    find_package(Git REQUIRED)

    execute_process(
        COMMAND ${GIT_EXECUTABLE} submodule update --remote
        WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
        RESULT_VARIABLE _result
        OUTPUT_VARIABLE _output
        ERROR_VARIABLE _error
    )

    if(NOT _result EQUAL 0)
        message(FATAL_ERROR "Failed to update submodules: ${_error}")
    endif()

    execute_process(
        COMMAND ${GIT_EXECUTABLE} submodule foreach git merge --allow-unrelated-histories FETCH_HEAD
        WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
        RESULT_VARIABLE _result2
        OUTPUT_VARIABLE _output2
        ERROR_VARIABLE _error2
    )

    if(NOT _result2 EQUAL 0)
        message(FATAL_ERROR "Failed to merge submodules: ${_error2}")
    else()
        message(STATUS "Submodules updated and merged successfully")
    endif()
endfunction()
