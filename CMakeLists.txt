cmake_minimum_required(VERSION 3.26)
project(DkybCMakeCommon
        VERSION 0.1.0
        DESCRIPTION "Shared CMake settings and helpers for dkyb C++ repos"
        HOMEPAGE_URL "https://github.com/kingkybel/cmake-common")

# Load shared build configuration for projects that include this repository.
include(cmake/DkybBuildSettings.cmake)

# Keep the helper repository itself lightweight; consumers call the functions they need.
message(STATUS "DkybCMakeCommon loaded. Use include(cmake/DkybBuildSettings.cmake) from consumers.")
