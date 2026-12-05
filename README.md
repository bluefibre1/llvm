# llvm

Prebuilt LLVM, clang and lld: the static libraries listed in
`libraries` and all headers, one package per platform, published as
release assets. This repository holds no LLVM source.

## What a package is

`llvm-<version>-<platform>.tar.gz` unpacks to one folder with `lib/`,
`include/` and the `version` file the package was built from. `lib/` holds one static library
per line of `libraries` and nothing else but clang's resource headers in
`lib/clang/<major>/include`; there are no CMake files. `include/` holds the
LLVM, clang and lld headers, generated ones included. Release build, no debug
information, no assertions, targets AArch64 and X86, the linker for
Mach-O, ELF and COFF. The libraries are built with profile-guided optimisation
(see below).

| Platform | Built on | Notes |
|---|---|---|
| `macos-arm64` | `macos-latest` | Apple clang; needs the system zlib |
| `linux-x64` | `ubuntu-22.04` | clang 23 from apt.llvm.org, libstdc++; needs zlib |
| `windows-x64` | `windows-2022` | Ninja, clang-cl, lld-link, static runtime (`/MT`), no zlib; links with the Visual Studio 2022 standard library or a newer one |

## Choosing the libraries

`libraries` lists one target name per line (`LLVMCore`, `clangSema`).
`build.sh` hands them to CMake as distribution components with the header
components and builds `install-distribution`, so only those libraries and
what they need are compiled, and it fails if the installed libraries
differ from the list. A library a listed one links to must be listed too,
or CMake refuses to configure.

## Profile-guided optimisation

`build.sh` builds in four steps, with one host clang per platform and the
`llvm-profdata` that belongs to it:

1. clang and lld alone, instrumented (`LLVM_BUILD_INSTRUMENTED=IR`).
2. The training: those two build `llvm-tblgen` out of the same LLVM source,
   as a Debug build (`-O0 -g`) and as a Release build, linking each with the
   instrumented lld. The build fails if no `.profraw` file results.
3. `llvm-profdata merge` of the raw profiles; the instrumented and training
   builds are then deleted.
4. The package build, with `LLVM_PROFDATA_FILE` set to the merged profile.

The profile is only used; it is not part of the package.

## Making a release

The release tag is the LLVM version in `version`; nothing else names it.

1. Change `version`: the LLVM version and the SHA-256 of its
   `llvm-project-<version>.src.tar.xz`. Commit and push it.
2. Run the `build` workflow by hand with `release` unchecked. It builds the
   three packages and keeps them as workflow artifacts.
3. When the packages are good, run it again with `release` checked. If all
   three packages build, it publishes a release tagged with the version,
   holding the three packages and `SHA256SUMS`. It fails, and releases
   nothing, if a release with that tag already exists.

To replace the release of a version, raise `LLVM_PACKAGE_REVISION` in
`version`, so a package of the same LLVM version is told from the one it
replaces. Commit and push it, delete the release and its tag with
`gh release delete <version> --cleanup-tag` (or from the release page), then
run the workflow again with `release` checked.

## Building one platform locally

`./build.sh` builds the package for the machine it runs on, under `out/`.
It needs cmake, curl and the host clang with its `llvm-profdata` (Apple's on macOS, `clang-23` and `llvm-profdata-23` on Linux). On Windows it needs Ninja,
clang-cl with lld-link and `llvm-profdata`, and must run from Git Bash started inside a Visual Studio x64
developer environment (the x64 Native Tools Command Prompt).
