# mimalloc4p

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [zpascal.net](https://zpascal.net/) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/mimalloc4p/issues)

> Chinese version: [readme.md](readme.md) | English version: [readme_en.md](readme_en.md)

> **Development philosophy: human-centered, AI-assisted.** All of Lao Zhang's projects follow this principle: without AI, people can still competently take over and continue the existing development. For example, you can take a repository's code and carry on development completely independently of AI, relying on the source code, documentation and standard engineering workflows; AI is a force that accelerates development, not a barrier to taking over a project.

**mimalloc for Pascal — high-performance memory allocation for Delphi / FreePascal**

`mimalloc4p` is the Pascal binding for [microsoft/mimalloc](https://github.com/microsoft/mimalloc). Add one unit reference and your Delphi or FreePascal program attaches the mimalloc allocator, gaining high-performance, low-fragmentation multithreaded memory management.

mimalloc is Microsoft's open-source high-performance allocator: faster than jemalloc and tcmalloc in multithreaded workloads, with a compact codebase (about 10k LOC).

---

## Supported systems

- **Windows** (32-bit / 64-bit) — **prebuilt DLLs provided**
- **Linux** (x64, ARM, MIPS) — **build it yourself**
- **FreeBSD / OpenBSD / NetBSD** — **build it yourself**
- **macOS (OS X)** — **build it yourself**
- Other POSIX systems (with CMake support)

---

## Supported compilers and IDEs

- Delphi XE10 and later
- FreePascal (FPC) 3.0+
- CodeTyphon
- Lazarus

---

## Why choose mimalloc4p

- **Native Windows support**: mimalloc comes from Microsoft, and its Windows support and optimization are beyond what jemalloc offers.
- **Outstanding performance**: in benchmarks it beats mainstream allocators such as jemalloc and tcmalloc.
- **Multithreaded optimization**: an innovative sharded free-list design reduces contention between threads.
- **Compact code**: the mimalloc core is about 10k LOC, far lighter than jemalloc.
- **Cross-platform**: natively supports Windows, macOS, Linux, the BSDs, WASM, Haiku, MUSL and more.
- **My open-source projects ZServer4D / ZAI / zAnalysis**: when these libraries are deployed across platforms, a high-performance unified memory manager is a hard requirement.

---

## Building and obtaining the dynamic library

### Windows

The Windows platform uses **prebuilt DLLs**, bundled in this repository:

- 32-bit: `mimalloc32.dll`
- 64-bit: `mimalloc64.dll`

Just reference the `mimalloc4p.pas` unit and the matching architecture is selected automatically.

> **⚠️ Runtime dependency**:
> The prebuilt DLLs are compiled with **Visual Studio 2022** and require the **VS2022 redistributable (VC++ Redistributable)** at run time.
> Download and install the version matching your architecture from Microsoft:
> - [VC++ Redistributable for Visual Studio 2022 (x86/x64)](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist?view=msvc-170)
> If you do not want the VC runtime dependency, rebuild with MinGW or Cygwin.

---

### Linux

On Linux you need to build `libmimalloc.so` yourself and make it loadable. The recommended practice is to **deploy the built library into the project directory** so the system environment stays clean.

#### 1. Install dependencies

```bash
# Debian / Ubuntu
sudo apt-get update
sudo apt-get install git cmake build-essential

# CentOS / RHEL / Fedora
sudo yum install git cmake gcc-c++ make      # CentOS 7
sudo dnf install git cmake gcc-c++ make      # Fedora / RHEL 8+
```

#### 2. Clone and build

```bash
git clone https://github.com/microsoft/mimalloc.git
cd mimalloc
git checkout v2.1.7   # recommended stable release (or the latest tag)
mkdir build && cd build
cmake .. -DMI_BUILD_SHARED=ON   # make sure the shared library is built
make -j$(nproc)
```

After the build, the `build` directory contains:

- The real shared library: `libmimalloc.so.2.4` (the version number may differ)
- Symlink: `libmimalloc.so.2` → `libmimalloc.so.2.4`
- Symlink: `libmimalloc.so` → `libmimalloc.so.2`

#### 3. Deploy into the project directory (recommended)

Copy the shared library and its symlinks into your Pascal project output directory (or a shared `lib` subdirectory). Suppose your executable lives in `~/myapp/`:

```bash
# Copy next to the executable
cp -a libmimalloc.so.2.4 ~/myapp/
cp -a libmimalloc.so.2 ~/myapp/
cp -a libmimalloc.so ~/myapp/

# Or copy into a lib/ subdirectory
mkdir -p ~/myapp/lib
cp -a libmimalloc.so.2.4 ~/myapp/lib/
cp -a libmimalloc.so.2 ~/myapp/lib/
cp -a libmimalloc.so ~/myapp/lib/
```

#### 4. Make the program find the shared library

At run time the system must find `libmimalloc.so`. The usual methods (pick one):

**Method A: set an environment variable at run time (temporary)**

```bash
# If the library is next to the executable
LD_LIBRARY_PATH=. ./myapp

# If the library is in a lib/ subdirectory
LD_LIBRARY_PATH=./lib ./myapp
```

**Method B: bake RPATH in at build time (set once, strongly recommended)**

When compiling with FreePascal, pass `-rpath` to the linker via `-k` so the program searches the given path automatically.

- Library next to the executable:
  ```bash
  fpc -k'-rpath=$ORIGIN/' yourprogram.pas
  ```
- Library in a `lib` subdirectory:
  ```bash
  fpc -Fl./lib -k'-rpath=$ORIGIN/lib' yourprogram.pas
  ```

> `$ORIGIN` means the directory containing the executable itself. After building, verify the RPATH with `readelf -d myapp | grep RPATH`.

**Method C: install into the system directory (system-wide)**

```bash
sudo make install   # installs to /usr/local/lib by default
sudo ldconfig        # refresh the dynamic-linker cache
```

All programs can then use it directly, but it may conflict with other software, so it is not recommended in production.

#### 5. Verify the library works

You can test whether the built shared library loads with a small C program:

```c
// test.c
#include <mimalloc.h>
#include <stdio.h>
int main() {
    void* p = mi_malloc(64);
    if (p) {
        printf("mimalloc works!\n");
        mi_free(p);
        return 0;
    }
    return 1;
}
```

Compile and run:

```bash
# Note: -I points to the include directory of the mimalloc source, -L. points to the build directory
gcc test.c -I../include -L. -Wl,-rpath=. -lmimalloc -lpthread -lrt -o test
./test
```

If it prints `mimalloc works!`, the shared library was built correctly and is usable.

You can also run mimalloc's own test suite directly (from the build directory):

```bash
cmake .. -DMI_BUILD_TESTS=ON
make -j$(nproc)
ctest
```

---

### BSD (FreeBSD / OpenBSD / NetBSD)

#### FreeBSD (Ports recommended)
```bash
pkg install mimalloc
```
Or build from Ports:
```bash
cd /usr/ports/devel/mimalloc
make install clean
```

#### Build from source (generic)
Same as Linux, with CMake:
```bash
git clone https://github.com/microsoft/mimalloc.git
cd mimalloc
mkdir -p build && cd build
cmake .. -DMI_BUILD_SHARED=ON
make -j4
sudo make install
```

> If the BSD system lacks CMake, install it first: `pkg install cmake` (FreeBSD) or `pkg_add cmake` (OpenBSD).

---

### macOS (OS X)

Build the same way as Linux / BSD to produce `libmimalloc.dylib`:
```bash
git clone https://github.com/microsoft/mimalloc.git
cd mimalloc
mkdir -p build && cd build
cmake .. -DMI_BUILD_SHARED=ON
make -j4
sudo make install
```

---

## Usage

Reference the `mimalloc4p.pas` unit in your Delphi or FreePascal project to attach the memory manager automatically:

```pascal
program MyApp;

uses
  mimalloc4p,  // recommended as the first unit in uses
  Forms,
  Unit1;

begin
  Application.Initialize;
  Application.Run;
end.
```

### Manual control (optional)

If you need to restore the original memory manager at run time (for example to debug a memory leak), call:

```pascal
mimalloc4p.UnInstallMemoryHook;
```

But make sure no `FreeMem` / `GetMem` call happens afterwards, or the program will crash.

---

## ⚠️ Important notes

1. **Shutdown crash risk**
   The current `mimalloc4p.pas` **calls `UnInstallMemoryHook`** in `finalization`, restoring the original memory manager. That can make global-object destructors call `FreeMem` through the already-uninstalled memory manager and trigger an access violation.
   **Strongly recommended**: comment out `UnInstallMemoryHook` in the `finalization` section of `mimalloc4p.pas` and let the OS reclaim memory when the process exits — this is the most stable and reliable approach.
   If you must uninstall (for example to detect memory leaks), call `UnInstallMemoryHook` manually only after every object has been destroyed.

2. **`GetMem(0)` behavior**
   The current Delphi version calls `mi_malloc(Size)` directly; if `Size=0`, mimalloc may return `nil`. Some code expects `GetMem(0)` to return a non-`nil` pointer, and a later dereference then crashes.
   Recommended: guard `GetMem(0)` in your own business code, or change `do_GetMem` to allocate at least 1 byte (as the FPC version does).

3. **`AllocMem` zeroing**
   The Delphi version zeroes memory with `Fast_FillByte(Result, Size, 0)`; the FPC version zeroes the whole `TotalSize` with `Fast_FillByte`. Both implementations follow their compiler's contract.

4. **`ReallocMem` with `Size=0`**
   The FPC version explicitly frees the original pointer and returns `nil` when `Size=0`; the Delphi version calls `mi_realloc` directly and relies on mimalloc's behavior (which also usually frees), but to be safe, handle it the same way as the FPC version.

5. **Thread safety**
   mimalloc natively supports multithreading; no extra configuration is needed.

---

## Update notes

- **2026-07**: initial release
- Windows DLLs are built with Visual Studio 2022
- Linux / BSD / macOS are built with CMake + GCC/Clang

---

## Related links

- [microsoft/mimalloc - GitHub](https://github.com/microsoft/mimalloc)
- [mimalloc official documentation](https://microsoft.github.io/mimalloc/)
- [jemalloc4p - GitHub](https://github.com/PassByYou888/jemalloc4p)

---

## License

This project is open source under the MIT license. mimalloc itself is also MIT licensed.

---

*by qq600585*

---

## Project dependencies

- Toolchains, third-party components, models and other dependencies needed for building and running are described in the sections above.
- Related repositories and projects:[jemalloc4p](https://github.com/PassByYou888/jemalloc4p)。

---

## Technology Systems

Classified by source files:

- Foundation library (S01)

---

## Code Statistics

- Code lines (non-empty, non-comment): 252
- Physical lines: 333
- Code files: 1
- Language breakdown: Pascal 252 (100.0%)
- Counting rules: code lines are non-empty, non-comment lines; binaries and form/project descriptor files are excluded.

---

## Hypothetical AI Regeneration Cost Estimate

> Note: This repository was not necessarily written entirely by AI; much of the code may be human-written. The figures below are only a hypothetical budget for regenerating the entire codebase with AI from scratch, not actual expenses. Based on December 2026 API list prices (1 USD ≈ 7.1 CNY), assuming daytime work (no DeepSeek off-peak discount) and, based on statistical estimates, an average of 3 or more failed attempts per project; here we conservatively assume 3 failures (1 success + 3 failed retries = 4 attempts in total), with 5x source tokens for input and 2x for output per attempt, excluding caching and Batch discounts.
>
> No project is conjured out of thin air: every project is built through repeated failures, setbacks, and retries, which is the normal way an AI agent develops software. Before agents and the AI era became mainstream, the author also frequently overturned his own designs and architectures; each overturn was a step forward, and each overturn meant starting over from scratch. Traces of this evolution can be seen in projects such as ZServer4D and in the path from ZNet to ZNetV2.

- Source size: about 2,460 tokens (estimated at 3.34 characters/token)
- Estimated token consumption: about 49,200 input tokens, about 19,680 output tokens
- DeepSeek (deepseek-v4-pro daytime): about ¥0.97（$0.14）
- Claude (Claude Sonnet 5.5/5.6): about ¥2.10（$0.30）
- GPT (GPT-6.2 Sol): about ¥2.10（$0.30）

---

## Licensing and legal risk self-assessment checklist

> This checklist is an engineering self-assessment. It is not legal advice and does not warrant clean title; read the root `LICENSE`, `THIRD_PARTY_NOTICES.md` and `LICENSES/` before use or distribution.

- **Root license**: MIT (see the root `LICENSE`); third-party components (if any) retain their own licenses.
- **Source redistribution**: keep the root `LICENSE`, copyright notices, source-file headers and third-party license notices; when modifying third-party files, keep the original notices and state the changes.
- **Binary and model distribution**: ship this repository's license and third-party notices with the package; if Release assets contain third-party libraries or models, attach their full license texts and attribution as required upstream.
- **Commercial / closed-source distribution**: you may use the original parts after retaining the copyright and license notices; if GPL/LGPL/proprietary third-party files are included, check their obligations item by item and replace them or obtain a license first.
- **Patents and standards**: where codecs, algorithms, models or industry standards are involved, the repository license grants no patent license; perform your own FTO / patent assessment before commercial distribution.
- **No warranty**: the software is provided "as is", without warranties of merchantability, fitness for a particular purpose or non-infringement; use at your own risk.
- **Conclusion**: if you cannot accept any residual risk above, replace the relevant components, obtain a license, or stop using or distributing the project.

## About the author

**Lao Zhang (QQ: 600585)** — independent developer (PassByYou888), long-time maintainer of the Z-series open-source projects. Projects and feedback: <https://github.com/PassByYou888>.
