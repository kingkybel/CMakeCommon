cmake_minimum_required(VERSION 3.26.4)
project(DkybDependencyBuild LANGUAGES CXX)

# Make SSH-style GitHub URLs work in CI environments without SSH credentials.
execute_process(
    COMMAND git config --global url.https://github.com/.insteadOf git@github.com:
)

# Load the dependency definitions, registry, and fetch/build runner.
include(${CMAKE_CURRENT_SOURCE_DIR}/../DkybDependency.cmake)
include(${CMAKE_CURRENT_SOURCE_DIR}/../DkybDependencyRegistry.cmake)

# Use the normal cache default when no explicit root was passed to this build.
set(_dependency_cache_root "${DKYB_DEPENDENCY_CACHE_ROOT}")
if(NOT _dependency_cache_root)
    set(_dependency_cache_root "${CMAKE_BINARY_DIR}/.dkyb-dependency-cache")
endif()

include(${CMAKE_CURRENT_SOURCE_DIR}/../DkybDependencyRunner.cmake)
