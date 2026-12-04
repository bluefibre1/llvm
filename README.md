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
Mach-O, ELF and COFF.

| Platform | Built on | Notes |
|---|---|---|
| `macos-arm64` | `macos-latest` | needs the system zlib |
| `linux-x64` | `ubuntu-22.04` | needs zlib |
| `windows-x64` | `windows-latest` | Ninja, clang-cl, static runtime (`/MT`), no zlib |

## Choosing the libraries

`libraries` lists one target name per line (`LLVMCore`, `clangSema`).
`build.sh` hands them to CMake as distribution components with the header
components and builds `install-distribution`, so only those libraries and
what they need are compiled, and it fails if the installed libraries
differ from the list. A library a listed one links to must be listed too,
or CMake refuses to configure.

## Making a release

1. Change `version`: the LLVM version and the SHA-256 of its
   `llvm-project-<version>.src.tar.xz`.
2. Run the `build` workflow by hand. With no tag it only builds and keeps
   the packages as workflow artifacts.
3. Run it with a tag, for example `23.1.6-1`. It creates a draft release
   with the three packages and `SHA256SUMS`.
4. Publish the draft when the packages are good.

## Building one platform locally

`./build.sh` builds the package for the machine it runs on, under `out/`.
It needs cmake, a C++ compiler and curl. On Windows it also needs Ninja and
clang-cl, and must run from Git Bash started inside a Visual Studio x64
developer environment (the x64 Native Tools Command Prompt).
