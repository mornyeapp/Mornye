# Both runners install a private copy. Clean it each time so assets from a
# previous build cannot survive, then keep the Flutter index in sync.
function(mornye_install_flutter_assets)
  # Read the same SDK path that flutter_assemble uses, local to this function.
  include("${FLUTTER_MANAGED_DIR}/ephemeral/generated_config.cmake")
  file(TO_CMAKE_PATH "${FLUTTER_ROOT}" sdk)
  set(dart "${sdk}/bin/cache/dart-sdk/bin/dart${CMAKE_EXECUTABLE_SUFFIX}")
  set(filter "${CMAKE_CURRENT_SOURCE_DIR}/../scripts/filter_native_assets.dart")
  set(assets "\$ENV{DESTDIR}${INSTALL_BUNDLE_DATA_DIR}/flutter_assets")
  install(CODE "file(REMOVE_RECURSE \"${assets}\")" COMPONENT Runtime)
  install(DIRECTORY "${PROJECT_BUILD_DIR}/flutter_assets"
    DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)
  install(CODE "
    execute_process(
      COMMAND \"${dart}\" \"${filter}\" desktop \"${assets}\"
      RESULT_VARIABLE result)
    if(NOT result STREQUAL \"0\")
      message(FATAL_ERROR \"Flutter asset filtering failed (\${result})\")
    endif()
    " COMPONENT Runtime)
endfunction()
