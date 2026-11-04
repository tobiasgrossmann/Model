//
//  FitCoachAppApp-Bridging-Header.h
//  FitCoachApp
//
//  Bridging header for the on-device GGUF inference engine.
//
//  IMPORTANT: This header is NOT wired into the default Xcode project.
//  The app builds and runs without llama.cpp (using the remote engine and
//  the rule-based fallback). To enable on-device GGUF inference:
//
//    1. Build llama.cpp for iOS (see App/README.md) and place the static
//       libraries (libllama.a, libggml.a, ...) and headers (llama.h, ...)
//       somewhere the app target can find them, e.g. App/FitCoachApp/llama/.
//    2. In the FitCoachApp target's Build Settings, set:
//         SWIFT_OBJC_BRIDGING_HEADER = FitCoachAppApp-Bridging-Header.h
//         SWIFT_ACTIVE_COMPILATION_CONDITIONS = USE_LLAMA_CPP
//         HEADER_SEARCH_PATHS = $(SRCROOT)/llama/include
//         LIBRARY_SEARCH_PATHS = $(SRCROOT)/llama/lib
//         OTHER_LDFLAGS = -llama -lggml -lggml-base -lggml-metal -lc++
//    3. Add the static libraries to the target's Link Binary With Libraries.
//
//  The `USE_LLAMA_CPP` condition gates the LocalGGUFModelEngine source file
//  and its usage in ChatViewModel, so the app compiles cleanly with or
//  without llama.cpp.
//

#ifndef FitCoachAppApp_Bridging_Header_h
#define FitCoachAppApp_Bridging_Header_h

#include "llama.h"

#endif /* FitCoachAppApp_Bridging_Header_h */
