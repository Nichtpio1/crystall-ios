cmake_minimum_required(VERSION 3.6)
project(Crystall)

configure_file(${CMAKE_CURRENT_LIST_DIR}/config.h.in ${CMAKE_CURRENT_LIST_DIR}/config.h)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -target arm64-apple-ios -mcpu=apple-a8 -fcommon -fobjc-arc -ObjC -F'${CMAKE_OSX_SYSROOT}/System/Cryptexes/OS/System/Library/Frameworks'")
set(CMAKE_C_FLAGS_DEBUG "-funwind-tables -g")

if("${CMAKE_HOST_SYSTEM_NAME}" MATCHES "Linux|^GNU$|Android")
set(GLOBAL_LDFLAGS "-isysroot ${CMAKE_OSX_SYSROOT} -Wl,-syslibroot,${CMAKE_OSX_SYSROOT} -fuse-ld=lld")
set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} ${GLOBAL_LDFLAGS}")
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} ${GLOBAL_LDFLAGS}")
endif()

include_directories(
  "."
  "external/AFNetworking/AFNetworking"
  "external/AFNetworking/UIKit+AFNetworking"
  "external/DBNumberedSlider/Classes"
  "external/NRFileManager"
  "external/UnzipKit"
  "external/fishhook"
  "external/lzma"
  "external/mesa"
  "external/AltKit"
  "external/Apple"
  "external/ballpa1n"
  "external/ballpa1n/wrapped"
  "external/mach"
)

# For cacio support library
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -rpath @loader_path -rpath @executable_path/java_runtimes/java-8-openjdk/lib -rpath /usr/lib/jvm/java-8-openjdk/lib")

# EXT: stub library, delete after compile awt_xawt
add_library(awt_headless SHARED
  awt_xawt/empty.m
)
target_link_libraries(awt_headless)

# EXT: cacio support library
add_library(awt_xawt SHARED
  awt_xawt/xawt_fake.m
)
target_link_libraries(awt_xawt
  "-L'${CMAKE_CURRENT_LIST_DIR}/build'"
  awt_headless
)

set(CMAKE_FRAMEWORK_PATH "${CMAKE_CURRENT_LIST_DIR}/resources/Frameworks")

set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -rpath @executable_path/Frameworks -rpath @loader_path/Frameworks")
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -rpath @executable_path/Frameworks -rpath @loader_path/Frameworks")

# ANGLE wrapper for 1.17+
add_library(tinygl4angle SHARED
  external/gl4es/string_utils.c
  external/gl4es/tinygl4angle.c
)
target_link_libraries(tinygl4angle
  "${GLOBAL_LDFLAGS}"
  "-F'${CMAKE_CURRENT_LIST_DIR}/resources/Frameworks'"
  "-framework libEGL"
  "-framework libGLESv2"
)

# AFNetworking
add_library(AFNetworking SHARED
  external/AFNetworking/AFNetworking/AFSecurityPolicy.m
  external/AFNetworking/AFNetworking/AFHTTPSessionManager.m
  external/AFNetworking/AFNetworking/AFURLRequestSerialization.m
  external/AFNetworking/AFNetworking/AFURLSessionManager.m
  external/AFNetworking/AFNetworking/AFNetworkReachabilityManager.m
  external/AFNetworking/AFNetworking/AFURLResponseSerialization.m
  external/AFNetworking/UIKit+AFNetworking/AFNetworkActivityIndicatorManager.m
  external/AFNetworking/UIKit+AFNetworking/AFAutoPurgingImageCache.m
  external/AFNetworking/UIKit+AFNetworking/AFImageDownloader.m
  external/AFNetworking/UIKit+AFNetworking/UIButton+AFNetworking.m
  external/AFNetworking/UIKit+AFNetworking/UIImageView+AFNetworking.m
)
target_link_libraries(AFNetworking
  "-framework CoreGraphics"
  "-framework CoreServices"
  "-framework Security"
  "-framework SystemConfiguration"
  "-framework UIKit"
)

# MinecraftAccount JNI
add_library(CrystallAccountJNI SHARED
  authenticator/MinecraftAccountJNI.m
)
target_link_libraries(CrystallAccountJNI)

# Web views for the stand-in MCEF mod (mods/crystall-mcef)
add_library(CrystallWebView SHARED
  web/CrystallWebView.m
)
target_link_libraries(CrystallWebView
  "-framework Foundation"
  "-framework CoreGraphics"
  "-framework QuartzCore"
  "-framework UIKit"
  "-framework WebKit"
)

# Crystall
add_executable(Crystall
  dyld_bypass_validation.m
  dyld_patch_platform.m
  main.m
  crystall_join.c
  main_hook.m
  JavaLauncher.m
  external/fishhook/fishhook.c
  UIKit+hook.m

  authenticator/BaseAuthenticator.m
  authenticator/LocalAuthenticator.m
  authenticator/MicrosoftAuthenticator.m

  ctxbridges/gl_bridge.m
  ctxbridges/mtl_bridge.m
  ctxbridges/osm_bridge.m
 
  customcontrols/ControlButton.m
  customcontrols/ControlDrawer.m
  customcontrols/ControlJoystick.m
  customcontrols/ControlLayout.m
  customcontrols/ControlSubButton.m
  customcontrols/CustomControlsUtils.m
  customcontrols/NSPredicateUtilitiesExternal.m

  external/DBNumberedSlider/Classes/DBNumberedSlider.m
  external/NRFileManager/NSFileManager+NRFileManager.m
  external/ballpa1n/HostManager.c
  external/ballpa1n/wrapped/HostManagerBridge.m
  external/mach/mach_excServer.c

  installer/FabricInstallViewController.m
  installer/ForgeInstallViewController.m
  installer/OptiFineInstallViewController.m
  installer/ModpackInstallViewController.m
  installer/FabricUtils.m
  installer/modpack/ModpackUtils.m
  installer/modpack/ModpackAPI.m
  installer/modpack/CurseForgeAPI.m
  installer/modpack/ModrinthAPI.m

  input/ControllerInput.m
  input/GyroInput.m
  input/KeyboardInput.m

  AccountAvatar.m
  AccountListViewController.m
  AppDelegate.m
  crystall_audio.m
  ContentBrowserViewController.m
  CrystallControllerNav.m
  CrystallPadKeyboard.m
  CrystallMod.m
  CrystallModLink.m
  CrystallQuickInstall.m
  CrystallDeviceExtras.m
  CrystallFocusStyle.m
  CrystallJavaDownloader.m
  CrystallBackdrop.m
  CrystallSnow.m
  CrystallBuiltInJIT.m
  CrystallMoreRAM.m
  CrystallUpdateCheck.m
  CrystallGames.m
  CrystallSteamFiles.m
  CrystallRemux.m
  CrystallShortcuts.m
  CrystallPC.m
  pclink/far.m
  pclink/invite.m
  pclink/known.m
  pclink/link.m
  pclink/link_client.m
  CrystallWatch.m
  CrystallStartup.m
  CrystallPCPage.m
  CrystallShare.m
  CrystallCrashReason.m
  CrystallKeys.m
  CrystallCrashHelp.m
  CrystallReport.m
  CrystallBenchmark.m
  CrystallBestSettings.m
  pclink/link_stream.m
  CrystallClipBuffer.m
  CrystallClips.m
  CrystallCloud.m
  CrystallServers.m
  CrystallSkins.m
  CrystallWorldViewer.m
  CrystallKeyboardLanguage.m
  worldfix.c
  CrystallLoadingView.m
  CustomControlsViewController.m
  CustomControlsViewController+UndoManager.m
  DownloadProgressViewController.m
  FileListViewController.m
  FolderBrowserViewController.m
  GameSurfaceView.m
  JavaGUIViewController.m
  LauncherMenuViewController.m
  LauncherNavigationController.m
  LauncherNewsViewController.m
  LauncherPreferences.m
  LauncherPreferencesViewController.m
  LauncherPrefContCfgViewController.m
  LauncherPrefGameDirViewController.m
  LauncherPrefManageJREViewController.m
  LauncherProfileEditorViewController.m
  LauncherProfilesViewController.m
  LauncherSplitViewController.m
  MinecraftOptionUtils.m
  MinecraftResourceDownloadTask.m
  MinecraftResourceUtils.m
  PickTextField.m
  PLLogOutputView.m
  PLPickerView.m
  PLPreferences.m
  PLPrefTableViewController.m
  PLProfiles.m
  SceneDelegate.m
  SceneExternalDelegate.m
  SurfaceViewController.m
  SurfaceViewController+ExternalDisplay.m
  SurfaceViewController+LogView.m
  SurfaceViewController+Navigation.m
  TrackedTextField.m
  egl_bridge.m
  input_bridge_v3.m
  ios_uikit_bridge.m
  utils.m
)

if("${CMAKE_HOST_SYSTEM_NAME}" MATCHES "Linux|^GNU$|Android")
target_sources(Crystall PUBLIC non_darwin_utils.m)
endif()

target_link_libraries(Crystall
  PUBLIC AFNetworking
  lzma
  "-F'${CMAKE_CURRENT_LIST_DIR}/build'"
  "-F'${CMAKE_CURRENT_LIST_DIR}/resources/Frameworks'"
  "-framework AltKit"
  "-framework AudioToolbox"
  "-framework AuthenticationServices"
  "-framework AVFoundation"
  "-framework CAltKit"
  "-framework CoreFoundation"
  "-framework CoreGraphics"
  "-framework CoreImage"
  "-framework CoreMedia"
  "-framework CoreMotion"
  "-framework GameController"
  "-framework ImageIO"
  "-framework IOKit"
  "-framework PhotosUI"
  "-framework QuartzCore"
  "-framework QuickLook"
  "-framework ReplayKit"
  "-framework UIKit"
  "-framework UniformTypeIdentifiers"
  "-framework UserNotifications"
  "-framework UnzipKit"
  "-framework WebKit"
  "-weak_framework SafariServices"
)

# Shortcuts app actions (intents/CrystallIntents.swift), compiled and test-linked beforehand by
# scripts/app_intents.sh. Without them (no Swift here, or it failed) Crystall builds as before.
set(CRYSTALL_INTENTS_OBJ "${CMAKE_CURRENT_LIST_DIR}/build/CrystallIntents.o")
set(CRYSTALL_INTENTS_FLAGS_FILE "${CMAKE_CURRENT_LIST_DIR}/build/intents-link-flags.txt")
if(EXISTS "${CRYSTALL_INTENTS_OBJ}" AND EXISTS "${CRYSTALL_INTENTS_FLAGS_FILE}" AND SWIFT_LIB_DIR)
  # The extra flags the test link took: weak Swift concurrency, the linker's record for the metadata step
  file(STRINGS "${CRYSTALL_INTENTS_FLAGS_FILE}" CRYSTALL_INTENTS_FLAGS)
  message(STATUS "Linking the Shortcuts actions (Swift libraries in ${SWIFT_LIB_DIR}, extra: ${CRYSTALL_INTENTS_FLAGS})")
  target_link_libraries(Crystall PUBLIC
    "${CRYSTALL_INTENTS_OBJ}"
    "-L'${SWIFT_LIB_DIR}'"
    "-L'${CMAKE_OSX_SYSROOT}/usr/lib/swift'"
    "-Wl,-rpath,/usr/lib/swift"
    # iOS 16+ only: older systems start without it
    "-weak_framework AppIntents"
    ${CRYSTALL_INTENTS_FLAGS}
  )
endif()

# FFmpeg (scripts/build_ffmpeg_ios.sh) for turning MKV/WebM backgrounds into MP4 (CrystallRemux.m):
# only when scripts/ffmpeg_check.sh could build CrystallRemux.m with it
set(CRYSTALL_FFMPEG_OK "${CMAKE_CURRENT_LIST_DIR}/build/ffmpeg-ok.txt")
if(EXISTS "${CRYSTALL_FFMPEG_OK}")
  file(STRINGS "${CRYSTALL_FFMPEG_OK}" CRYSTALL_FFMPEG_DIR LIMIT_COUNT 1)
  target_include_directories(Crystall PRIVATE "${CRYSTALL_FFMPEG_DIR}/include")
  target_compile_definitions(Crystall PRIVATE CRYSTALL_FFMPEG=1)
  target_link_libraries(Crystall PUBLIC
    "${CRYSTALL_FFMPEG_DIR}/lib/libavformat.a"
    "${CRYSTALL_FFMPEG_DIR}/lib/libavcodec.a"
    "${CRYSTALL_FFMPEG_DIR}/lib/libavutil.a"
    "-lz")
endif()

# worldfix.c
target_link_libraries(Crystall PUBLIC "-lz")

set_target_properties(Crystall PROPERTIES
  MACOSX_BUNDLE TRUE
  MACOSX_FRAMEWORK_IDENTIFIER org.cmake.ExecutableTarget
  MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_LIST_DIR}/Info.plist")
