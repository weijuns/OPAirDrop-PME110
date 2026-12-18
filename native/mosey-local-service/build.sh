#!/bin/sh
set -eu
NDK=${ANDROID_NDK_HOME:-${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/27.1.12297006}
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
HOST_TAG=darwin-x86_64
case $(uname -s) in Linux) HOST_TAG=linux-x86_64 ;; esac
mkdir -p "$ROOT/module/payload/native"
"$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin/aarch64-linux-android35-clang" \
    -shared -fPIC -Wall -Werror -Wl,-z,max-page-size=16384 \
    "$ROOT/native/mosey-local-service/local_service.c" -ldl -llog \
    -o "$ROOT/module/payload/native/libmosey_local_service.so"
