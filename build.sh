#!/bin/bash
set -euo pipefail

REPOSITORY="$(cd "$(dirname "$0")" && pwd)"
source "$REPOSITORY/version"

WORK="${LLVM_BUILD_WORK:-$REPOSITORY/out}"
SOURCE_ARCHIVE="llvm-project-$LLVM_VERSION.src.tar.xz"
SOURCE_URL="https://github.com/llvm/llvm-project/releases/download/llvmorg-$LLVM_VERSION/$SOURCE_ARCHIVE"
SOURCE_PROJECTS=(llvm clang lld cmake third-party libc libunwind/include)
SOURCE_SYMLINKS_NOT_BUILT=("*/clang/test" "*/llvm/utils/mlgo-utils/*.py")
HEADER_COMPONENTS=(llvm-headers clang-headers clang-resource-headers lld-headers)

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) PLATFORM="macos-arm64" ;;
  Linux-x86_64) PLATFORM="linux-x64" ;;
  Linux-aarch64) PLATFORM="linux-arm64" ;;
  MINGW*-x86_64 | MSYS*-x86_64) PLATFORM="windows-x64" ;;
  *) echo "build: no package is defined for $(uname -s) $(uname -m)" >&2; exit 2 ;;
esac

PACKAGE="llvm-$LLVM_VERSION-$PLATFORM"
PLATFORM_OPTIONS=()
case "$PLATFORM" in
  macos-*)
    PLATFORM_OPTIONS=(-DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DLLVM_ENABLE_ZLIB=FORCE_ON)
    JOBS="$(sysctl -n hw.ncpu)"
    ;;
  linux-*)
    PLATFORM_OPTIONS=(-DLLVM_ENABLE_ZLIB=FORCE_ON)
    JOBS="$(nproc)"
    ;;
  windows-*)
    PLATFORM_OPTIONS=(-G Ninja -DCMAKE_C_COMPILER=clang-cl -DCMAKE_CXX_COMPILER=clang-cl -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded -DLLVM_ENABLE_ZLIB=OFF)
    JOBS="$NUMBER_OF_PROCESSORS"
    ;;
esac

sha256_of() {
  if command -v sha256sum > /dev/null; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

fetch_llvm_source() {
  if [ -d "$WORK/source/llvm" ]; then
    return
  fi
  mkdir -p "$WORK"
  curl -fsSL -o "$WORK/$SOURCE_ARCHIVE" "$SOURCE_URL"
  if [ "$(sha256_of "$WORK/$SOURCE_ARCHIVE")" != "$LLVM_SOURCE_SHA256" ]; then
    echo "build: $SOURCE_ARCHIVE does not have the checksum the version file records" >&2
    exit 1
  fi
  rm -rf "$WORK/source.partial"
  mkdir -p "$WORK/source.partial"
  tar -xf "$WORK/$SOURCE_ARCHIVE" -C "$WORK/source.partial" --strip-components=1 \
    "${SOURCE_SYMLINKS_NOT_BUILT[@]/#/--exclude=}" \
    "${SOURCE_PROJECTS[@]/#/llvm-project-$LLVM_VERSION.src/}"
  mv "$WORK/source.partial" "$WORK/source"
  rm -f "$WORK/$SOURCE_ARCHIVE"
}

list_shipped_libraries() {
  grep . "$REPOSITORY/libraries"
}

join_distribution_components() {
  { list_shipped_libraries; printf '%s\n' "${HEADER_COMPONENTS[@]}"; } | paste -sd';' -
}

build_static_libraries() {
  cmake -S "$WORK/source/llvm" -B "$WORK/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$WORK/$PACKAGE" \
    -DLLVM_ENABLE_PROJECTS="clang;lld" \
    -DLLVM_TARGETS_TO_BUILD="AArch64;X86" \
    -DLLVM_DISTRIBUTION_COMPONENTS="$(join_distribution_components)" \
    -DLLVM_ENABLE_ASSERTIONS=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DLLVM_BUILD_LLVM_DYLIB=OFF \
    -DLLVM_LINK_LLVM_DYLIB=OFF \
    -DLLVM_ENABLE_ZSTD=OFF \
    -DLLVM_ENABLE_LIBXML2=OFF \
    -DLLVM_ENABLE_LIBEDIT=OFF \
    -DLLVM_ENABLE_LIBPFM=OFF \
    -DLLVM_ENABLE_Z3_SOLVER=OFF \
    -DLLVM_ENABLE_BINDINGS=OFF \
    -DLLVM_INCLUDE_TESTS=OFF \
    -DLLVM_INCLUDE_EXAMPLES=OFF \
    -DLLVM_INCLUDE_BENCHMARKS=OFF \
    -DLLVM_INCLUDE_DOCS=OFF \
    -DLLVM_BUILD_TOOLS=OFF \
    -DLLVM_BUILD_UTILS=OFF \
    -DLLVM_INSTALL_UTILS=OFF \
    -DCLANG_BUILD_TOOLS=OFF \
    -DCLANG_INCLUDE_TESTS=OFF \
    -DCLANG_INCLUDE_DOCS=OFF \
    -DCLANG_ENABLE_STATIC_ANALYZER=OFF \
    -DLLD_BUILD_TOOLS=OFF \
    "${PLATFORM_OPTIONS[@]}"
  rm -rf "$WORK/$PACKAGE"
  cmake --build "$WORK/build" --config Release --target install-distribution --parallel "$JOBS"
}

installed_library_names() {
  local file
  for file in "$WORK/$PACKAGE"/lib/*.a "$WORK/$PACKAGE"/lib/*.lib; do
    [ -e "$file" ] || continue
    file="$(basename "$file")"
    file="${file%.*}"
    echo "${file#lib}"
  done
}

check_only_shipped_libraries_are_installed() {
  if ! diff <(installed_library_names | LC_ALL=C sort) <(list_shipped_libraries | LC_ALL=C sort); then
    echo "build: the installed libraries are not the ones the libraries file lists" >&2
    exit 1
  fi
}

pack_libraries_and_headers() {
  check_only_shipped_libraries_are_installed
  cp "$REPOSITORY/version" "$WORK/$PACKAGE/version"
  tar -czf "$WORK/$PACKAGE.tar.gz" -C "$WORK" "$PACKAGE"
  echo "$(sha256_of "$WORK/$PACKAGE.tar.gz")  $PACKAGE.tar.gz" > "$WORK/$PACKAGE.tar.gz.sha256"
}

fetch_llvm_source
build_static_libraries
pack_libraries_and_headers
echo "$WORK/$PACKAGE.tar.gz"
