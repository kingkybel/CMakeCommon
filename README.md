![CMakeCommon banner](assets/banners/cmake_common_banner.svg)

# CMake Common

Reusable CMake settings for dkyb C++ repositories.

## What it standardizes

- Build types: `Debug`, `Release`, `RelWithDebInfo`, `MinSizeRel`, `Coverage`, `Performance`
- Default build type: `RelWithDebInfo`
- Output directories:
  - `${binary_dir}/${config}/bin`
  - `${binary_dir}/${config}/lib`
- Language defaults:
  - `CMAKE_CXX_STANDARD=23`
  - `CMAKE_CXX_EXTENSIONS=OFF`
  - `CMAKE_EXPORT_COMPILE_COMMANDS=ON`
- Baseline flags:
  - Common: `-rdynamic -Wall -Werror`
  - Debug: `-g -fsanitize=address,undefined -fno-omit-frame-pointer` (with sanitizer linker flags)
  - Coverage: gcov/coverage flags
  - Performance: `-O3 -DNDEBUG -march=native -flto`

`dkyb_apply_common_settings()` accepts `CXX_STANDARD` and `EXTRA_CXX_FLAGS` arguments. For example, `dkyb_apply_common_settings(CXX_STANDARD 20 EXTRA_CXX_FLAGS -Wextra)`.

## Consumer usage

### Option A: Git submodule (most reproducible)

```bash
git submodule add https://github.com/kingkybel/cmake-common.git cmake-common
git submodule update --init --recursive
```

Then in your root `CMakeLists.txt`:

```cmake
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake-common/cmake/DkybBuildSettings.cmake)
dkyb_apply_common_settings()
```

### Option B: FetchContent

```cmake
include(FetchContent)
FetchContent_Declare(
    dkyb_cmake_common
    GIT_REPOSITORY https://github.com/kingkybel/cmake-common.git
    GIT_TAG v0.1.0
)
FetchContent_MakeAvailable(dkyb_cmake_common)
include(${dkyb_cmake_common_SOURCE_DIR}/cmake/DkybBuildSettings.cmake)
dkyb_apply_common_settings()
```

Pin to a tag for stable/reproducible builds. If no build type is selected for a single-configuration generator, the helper defaults to `RelWithDebInfo`.
## Dependency helpers

`cmake/DkybDependency.cmake` provides helpers for fetching release archives and building dependencies from Git. Register dependency metadata with `dkyb_register_dependency(...)`, then call `dkyb_fetch(<name> <version>)` or `dkyb_build_and_cache(<name> <version>)` from your `CMakeLists.txt`.

```cmake
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/DkybDependency.cmake)
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/DkybDependencyRegistry.cmake) # optional built-in registry

# fetch a release archive if it is missing locally
set(DKYB_DEPENDENCY_CACHE_ROOT "${CMAKE_BINARY_DIR}/.dkyb-deps")
dkyb_fetch(DebugTrace latest)

# build a heavy dependency once on CI, then reuse the install tree
dkyb_build_and_cache(boost 1.90.0)
dkyb_dependency_lookup(boost 1.90.0 BUILD_PREFIX boost_install)
list(APPEND CMAKE_PREFIX_PATH "${boost_install}")
```

Use `dkyb_dependency_lookup(<name> <version> FETCH_ROOT <var>)` after `dkyb_fetch`, or `dkyb_dependency_lookup(<name> <version> BUILD_PREFIX <var>)` after `dkyb_build_and_cache`, to retrieve the resulting path. The default cache root is `${CMAKE_BINARY_DIR}/.dkyb-dependency-cache`; set `DKYB_DEPENDENCY_CACHE_ROOT` to override it.

`cmake/DkybDependencyRegistry.cmake` registers `boost`, `gtest`, `grpc`, and the dkyb libraries `debugtrace`, `typetraits`, `containerconvert`, `stringutilities`, `performancetimer`, `jsonobject`, `messagetoobject`, `threadutilities`, `ringbuffer`, `directedgraph`, `fastfurioustransformation`, and `fixdecoder`. The built-in registry provides archive downloads for Boost and GoogleTest; the entries all provide Git sources for builds. Consumers can override or extend registrations by calling `dkyb_register_dependency` again.

### Runner + workflow

`cmake/dependency/CMakeLists.txt` and `cmake/DkybDependencyRunner.cmake` expose a `dkyb_dependency_runner` target. Configure with `DKYB_DEPENDENCY_NAME`, optional `DKYB_DEPENDENCY_VERSION` (defaults to `latest`), and optional `DKYB_DEPENDENCY_BUILD` (defaults to `OFF`, meaning fetch). The reusable workflow at `.github/workflows/dependency-cache.yml` can be called from another repository to build or fetch one dependency and upload its cache directory as an artifact.

Example workflow usage (in another repo):

```yaml
jobs:
  cache-boost:
    uses: kingkybel/cmake-common/.github/workflows/dependency-cache.yml@main
    with:
      dependency-name: boost
      dependency-version: 1.90.0
      build: true
```

The workflow restores `build/dkyb-cache`, configures the dependency runner, runs `dkyb_dependency_runner`, and uploads the selected dependency's cache directory as an artifact. Its default build type is `Release`, and its default CMake version is `3.26.4`. Subsequent workflow consumers can download the artifact or restore the cache key to reuse the files.
Set `DKYB_DEPENDENCY_SYSTEM_INSTALL_PREFIX` to control where built headers/libraries are installed; it defaults to `/usr`. Set `DKYB_DEPENDENCY_SYSTEM_INSTALL_USE_SUDO=OFF` to install without `sudo` (for example, into a workspace or cache directory).

### Single-platform environment workflow

`cmake-single-platform.yml` provides a reusable `workflow_call` entrypoint that builds a collection of dependencies, installs the packages that those builds rely on, and caches the resulting `build/dkyb-cache` directory so subsequent runs are instant unless the dependency list or the CMake descriptors change.

The workflow takes:

- `dependency-list`: newline-separated entries in the form `name:version`. Lines that start with `#` are ignored and blank lines are skipped.
- `build-type`: the CMake configuration used while building the dependencies (default `Release`).
- `cmake-version`: the CMake version installed on the runner (default `3.26.4`).

The job installs Debian packages (`build-essential`, `ninja-build`, `git`, `curl`, `wget`, `unzip`, `pkg-config`, `libssl-dev`, `gcc-14`, `g++-14`, `lcov`), runs the dependency driver for each requested dependency, installs each dependency into `build/dkyb-cache/install`, and writes a sentinel file to skip dependencies already built in a restored cache. The cache key includes the normalized dependency list, build type, CMake version, GCC version, platform, and hashes of the CMake descriptors and workflow file.

Because dependencies now land under `build/dkyb-cache/install`, the workflow emits the `install-prefix` output so downstream jobs can add `-DCMAKE_PREFIX_PATH=${{ needs.prepare-environment.outputs.install-prefix }}` when they configure their own builds. This keeps the generated headers/libs inside the cached directory and avoids needing to install into `/usr` on a fresh runner.

Because all of the dkyb repositories rely on modern C++ (C++23+) we install `gcc-14`/`g++-14` on the runner and force `CC`/`CXX` to `/usr/bin/gcc-14` and `/usr/bin/g++-14` so that every downstream build uses the same compiler.

Example usage:

```yaml
jobs:
  prepare-environment:
    uses: kingkybel/cmake-common/.github/workflows/cmake-single-platform.yml@main
    with:
      dependency-list: |
        gtest:1.17.0
        boost:1.90.0
        grpc:1.58.1
        debugtrace:latest
        directedgraph:latest
```

When a repository like `DebugTrace` only needs `gtest`, the workflow can be invoked with a single entry and it will reuse the cache key as long as the `dependency-list` string and the files under `cmake/` remain unchanged. `DirectedGraph` can request the bigger set of dependencies it needs (`gtest`, `boost`, `debugtrace`, etc.) and still benefit from the same cache-friendly behavior.

Downstream builds can then restore `build/dkyb-cache` using `actions/cache@v4` (reusing the same key as the environment job) and run `cmake` with `-DCMAKE_PREFIX_PATH=build/dkyb-cache/install` to find the cached artifacts.
