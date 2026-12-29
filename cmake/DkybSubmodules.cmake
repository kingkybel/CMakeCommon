include_guard(GLOBAL)

# Initialize submodules and move them to the latest commit on their remote branch.
function(dkyb_update_submodules)
    get_property(_already_updated GLOBAL PROPERTY DKYB_SUBMODULES_UPDATED)
    if(_already_updated)
        return()
    endif()

    # Toolchain files also run inside try_compile() projects, which have no
    # checkout to update.
    if(NOT EXISTS "${CMAKE_SOURCE_DIR}/.git")
        return()
    endif()

    find_program(_dkyb_git git)
    if(NOT _dkyb_git)
        message(FATAL_ERROR "Git is required to update submodules")
    endif()

    execute_process(
        COMMAND "${_dkyb_git}" submodule update --init --recursive --remote
        WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
        RESULT_VARIABLE _result
        OUTPUT_VARIABLE _output
        ERROR_VARIABLE _error
    )

    if(NOT _result EQUAL 0)
        message(FATAL_ERROR "Failed to update submodules: ${_error}")
    endif()
    if(_output)
        message(STATUS "${_output}")
    endif()
    message(STATUS "Submodules updated to their remote revisions")
    set_property(GLOBAL PROPERTY DKYB_SUBMODULES_UPDATED TRUE)
endfunction()
