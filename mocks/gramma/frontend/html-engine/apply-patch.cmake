# Applies PATCH to SOURCE_DIR once. A source that already carries the patch is left as it is, so a
# second configure does not fail; a patch that no longer fits stops the build.
execute_process(COMMAND git apply --check --reverse "${PATCH}"
    WORKING_DIRECTORY "${SOURCE_DIR}" RESULT_VARIABLE applied OUTPUT_QUIET ERROR_QUIET)
if(applied EQUAL 0)
    return()
endif()
execute_process(COMMAND git apply --whitespace=nowarn "${PATCH}"
    WORKING_DIRECTORY "${SOURCE_DIR}" RESULT_VARIABLE result ERROR_VARIABLE error)
if(NOT result EQUAL 0)
    message(FATAL_ERROR "${PATCH} no longer applies to ${SOURCE_DIR}. Review it against upstream.\n${error}")
endif()
