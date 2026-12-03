# llvm

Prebuilt LLVM, clang and lld: static libraries and
headers, one package per platform, published as release assets. This
repository holds no LLVM source.

## What a package is

`llvm-<version>-<platform>.tar.gz` unpacks to one folder with `lib/`,
`include/` and a `package` file naming it. Release build, no debug
information, no assertions, targets AArch64 and X86, the linker for
Mach-O, ELF and COFF.

| Platform | Built on | Notes |
|---|---|---|
| `macos-arm64` | `macos-latest` | needs the system zlib |
| `linux-x64` | `ubuntu-22.04` | needs zlib |
| `windows-x64` | `windows-latest` | clang-cl, static runtime (`/MT`), no zlib |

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
It needs cmake, a C++ compiler and curl; on Windows, run it from Git Bash
with Visual Studio's ClangCL toolset installed.
