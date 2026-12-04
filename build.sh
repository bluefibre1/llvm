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
INSTRUMENTED_BUILD="$WORK/build-instrumented"
TRAINING_BUILD="$WORK/build-training"
RAW_PROFILES="$WORK/profiles"
MERGED_PROFILE="$WORK/llvm.profdata"
EXECUTABLE_SUFFIX=""
case "$PLATFORM" in
  macos-*)
    GENERATOR_OPTIONS=(-G "Unix Makefiles")
    HOST_COMPILER_OPTIONS=("-DCMAKE_C_COMPILER=$(xcrun --find clang)" "-DCMAKE_CXX_COMPILER=$(xcrun --find clang++)")
    PLATFORM_OPTIONS=(-DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DLLVM_ENABLE_ZLIB=FORCE_ON)
    TRAINING_C_COMPILER=clang
    TRAINING_CXX_COMPILER=clang++
    HOST_PROFDATA=(xcrun llvm-profdata)
    JOBS="$(sysctl -n hw.ncpu)"
    ;;
  linux-*)
    GENERATOR_OPTIONS=(-G "Unix Makefiles")
    HOST_COMPILER_OPTIONS=(-DCMAKE_C_COMPILER=clang-23 -DCMAKE_CXX_COMPILER=clang++-23)
    PLATFORM_OPTIONS=(-DLLVM_ENABLE_ZLIB=FORCE_ON)
    TRAINING_C_COMPILER=clang
    TRAINING_CXX_COMPILER=clang++
    HOST_PROFDATA=(llvm-profdata-23)
    JOBS="$(nproc)"
    ;;
  windows-*)
    GENERATOR_OPTIONS=(-G Ninja)
    HOST_COMPILER_OPTIONS=(-DCMAKE_C_COMPILER=clang-cl -DCMAKE_CXX_COMPILER=clang-cl)
    PLATFORM_OPTIONS=(-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_LLD=ON)
    TRAINING_C_COMPILER=clang-cl
    TRAINING_CXX_COMPILER=clang-cl
    HOST_PROFDATA=("$(dirname "$(command -v clang-cl)")/llvm-profdata")
    EXECUTABLE_SUFFIX=".exe"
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

run_and_time_stage() {
  local start="$SECONDS"
  "$@"
  echo "build: $1 took $((SECONDS - start)) seconds"
}

configure_llvm_build() {
  local build_directory="$1"
  shift
  cmake -S "$WORK/source/llvm" -B "$build_directory" \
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
    "${GENERATOR_OPTIONS[@]}" \
    "${HOST_COMPILER_OPTIONS[@]}" \
    "${PLATFORM_OPTIONS[@]}" \
    "$@"
}

build_instrumented_clang_and_lld() {
  configure_llvm_build "$INSTRUMENTED_BUILD" \
    -DLLVM_BUILD_INSTRUMENTED=IR \
    -DLLVM_PROFILE_DATA_DIR="$RAW_PROFILES"
  cmake --build "$INSTRUMENTED_BUILD" --target clang lld --parallel "$JOBS"
  rm -rf "$RAW_PROFILES"
}

train_instrumented_clang_and_lld_on_building_llvm_tblgen() {
  local build_type
  for build_type in Debug Release; do
    cmake -S "$WORK/source/llvm" -B "$TRAINING_BUILD/$build_type" \
      "${GENERATOR_OPTIONS[@]}" \
      -DCMAKE_BUILD_TYPE="$build_type" \
      -DCMAKE_C_COMPILER="$INSTRUMENTED_BUILD/bin/$TRAINING_C_COMPILER$EXECUTABLE_SUFFIX" \
      -DCMAKE_CXX_COMPILER="$INSTRUMENTED_BUILD/bin/$TRAINING_CXX_COMPILER$EXECUTABLE_SUFFIX" \
      -DLLVM_ENABLE_LLD=ON \
      -DLLVM_TARGETS_TO_BUILD=X86 \
      -DLLVM_ENABLE_ZLIB=OFF \
      -DLLVM_ENABLE_ZSTD=OFF \
      -DLLVM_ENABLE_LIBXML2=OFF \
      -DLLVM_ENABLE_LIBEDIT=OFF \
      -DLLVM_ENABLE_LIBPFM=OFF \
      -DLLVM_ENABLE_Z3_SOLVER=OFF \
      -DLLVM_INCLUDE_TESTS=OFF \
      -DLLVM_INCLUDE_EXAMPLES=OFF \
      -DLLVM_INCLUDE_BENCHMARKS=OFF \
      -DLLVM_INCLUDE_DOCS=OFF
    cmake --build "$TRAINING_BUILD/$build_type" --target llvm-tblgen --parallel "$JOBS"
  done
}

check_training_produced_profiles() {
  if ! compgen -G "$RAW_PROFILES/*.profraw" > /dev/null; then
    echo "build: training wrote no .profraw file under $RAW_PROFILES" >&2
    exit 1
  fi
}

merge_raw_profiles() {
  "${HOST_PROFDATA[@]}" merge -output="$MERGED_PROFILE" "$RAW_PROFILES"/*.profraw
  if [ ! -s "$MERGED_PROFILE" ]; then
    echo "build: merging the raw profiles produced no profile" >&2
    exit 1
  fi
}

remove_profiling_build_files() {
  rm -rf "$INSTRUMENTED_BUILD" "$TRAINING_BUILD" "$RAW_PROFILES"
}

build_static_libraries() {
  configure_llvm_build "$WORK/build" \
    -DLLVM_PROFDATA_FILE="$MERGED_PROFILE"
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

run_and_time_stage fetch_llvm_source
run_and_time_stage build_instrumented_clang_and_lld
run_and_time_stage train_instrumented_clang_and_lld_on_building_llvm_tblgen
check_training_produced_profiles
run_and_time_stage merge_raw_profiles
remove_profiling_build_files
run_and_time_stage build_static_libraries
pack_libraries_and_headers
echo "$WORK/$PACKAGE.tar.gz"
