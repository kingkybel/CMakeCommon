# Select the shared GCC toolchain before project() enables the languages.
set(DKYB_GCC_VERSION "14" CACHE STRING "GCC version used by dkyb projects")

find_program(_dkyb_c_compiler NAMES "gcc-${DKYB_GCC_VERSION}" NO_CACHE)
find_program(_dkyb_cxx_compiler NAMES "g++-${DKYB_GCC_VERSION}" NO_CACHE)

if(NOT _dkyb_c_compiler OR NOT _dkyb_cxx_compiler)
    message(FATAL_ERROR
        "dkyb projects require GCC ${DKYB_GCC_VERSION}. Install gcc-${DKYB_GCC_VERSION} and g++-${DKYB_GCC_VERSION}, "
        "or set DKYB_GCC_VERSION to another installed GCC version."
    )
endif()

set(CMAKE_C_COMPILER "${_dkyb_c_compiler}" CACHE FILEPATH "dkyb C compiler" FORCE)
set(CMAKE_CXX_COMPILER "${_dkyb_cxx_compiler}" CACHE FILEPATH "dkyb C++ compiler" FORCE)
