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
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake-common/cmake/DkybDependency.cmake)
dkyb_initialize_dependencies()
```

Include the shared presets from the consumer's `CMakePresets.json`:

```json
{
  "version": 6,
  "include": ["cmake-common/CMakePresets.json"]
}
```

Configure and build through the presets so the compiler is selected before CMake enables C++. The shared toolchain and `dkyb_apply_common_settings()` update initialized and nested submodules to their latest remote revisions during configure. Set `DKYB_UPDATE_SUBMODULES=OFF` to keep the revisions pinned by the superproject:

```bash
cmake --preset dkyb
cmake --build --preset dkyb-debug
```

The shared preset uses GCC 14 by default and places output under `build/dkyb/<configuration>/...`. Set `DKYB_GCC_VERSION` in the configure preset's `cacheVariables` to select another GCC major version. A submodule or another checkout available before configuration is required so the shared toolchain can run before `project()` selects a compiler.

If a single-configuration generator is used without a selected build type, the helper defaults to `RelWithDebInfo`.
## Dependency helpers

Each consuming repository declares its dependencies once in `cmake/DkybDependencies.cmake`. The same declarations are used by local CMake configuration and the reusable GitHub workflow.

```cmake
dkyb_project_dependency(
    NAME GTest
    PROVIDER APT
    VERSION 1.14.0
    APT_PACKAGE libgtest-dev
    CMAKE_PACKAGE GTest
)

dkyb_project_dependency(
    NAME DebugTrace
    PROVIDER GIT
    VERSION latest
    GIT_REPOSITORY https://github.com/kingkybel/DebugTrace.git
    GIT_REF refs/heads/main
    INCLUDE_SUBDIR include
)
```

Include the shared helper and initialize the declarations after `project()`:

```cmake
include(cmake-common/cmake/DkybDependency.cmake)
dkyb_initialize_dependencies()
```

APT declarations install the package when it is missing or below the requested minimum, then call the named `find_package`. Git declarations resolve the requested ref on each configure, build and install only when its commit is absent from the cache, and add the installed include directory to the project. The default local cache is `~/.cache/dkyb-dependency-cache`; set `DKYB_DEPENDENCY_CACHE_ROOT` to override it.

The lower-level `dkyb_fetch(<name> <version>)` and `dkyb_build_and_cache(<name> <version>)` functions remain available for standalone dependency jobs. `cmake/DkybDependencyRegistry.cmake` contains the built-in Git sources and archive metadata for Boost, GoogleTest, gRPC, and dkyb libraries.

### Runner + workflow

`cmake/dependency/CMakeLists.txt` and `cmake/DkybDependencyRunner.cmake` expose a `dkyb_dependency_runner` target for standalone jobs. The reusable workflow at `.github/workflows/dependency-cache.yml` can be called from another repository to build or fetch one dependency and upload its cache directory as an artifact.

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
Standalone source builds install into the dependency cache by default. Set `DKYB_DEPENDENCY_SYSTEM_INSTALL_PREFIX` to choose another prefix. `DKYB_DEPENDENCY_SYSTEM_INSTALL_USE_SUDO` defaults to `OFF`.

### Single-platform environment workflow

`cmake-single-platform.yml` provides a reusable `workflow_call` entrypoint that prepares the dependencies from the same project manifest used by CMake and caches the resulting `build/dkyb-cache` directory.

The workflow takes:

- `dependency-manifest`: path to the repository's `cmake/DkybDependencies.cmake` file (default shown below).
- `build-type`: the CMake configuration used while building the dependencies (default `Release`).
- `cmake-version`: the CMake version installed on the runner (default `3.26.4`).

The job installs Debian packages (`build-essential`, `ninja-build`, `git`, `curl`, `wget`, `unzip`, `pkg-config`, `libssl-dev`, `gcc-14`, `g++-14`, `lcov`) and processes the same dependency manifest used by local configuration. Git dependencies are cached by resolved commit, so a changed `main` branch produces a new build even when the manifest itself has not changed. The cache key also includes build type, CMake version, GCC version, platform, and CMake workflow descriptors.

The workflow stores dependency builds under `build/dkyb-cache`. Downstream jobs can restore this directory and call `dkyb_initialize_dependencies()` during their project configuration; the bootstrap sees the cached commit markers and reuses the installed dependencies.

Because all of the dkyb repositories rely on modern C++ (C++23+) we install `gcc-14`/`g++-14` on the runner and force `CC`/`CXX` to `/usr/bin/gcc-14` and `/usr/bin/g++-14` so that every downstream build uses the same compiler.

Example usage:

```yaml
jobs:
  prepare-environment:
    uses: kingkybel/cmake-common/.github/workflows/cmake-single-platform.yml@main
    with:
      dependency-manifest: cmake/DkybDependencies.cmake
```

Each repository lists its own requirements in `cmake/DkybDependencies.cmake`; the workflow no longer needs a separately maintained dependency list. A changed Git ref resolves to a new commit and cache entry even if the manifest did not change.

Repositories can also share the version-file validation used by this workflow. With CMakeCommon checked out at `cmake-common`, run `bash cmake-common/scripts/read-versions.sh .github/versions.env "$GITHUB_OUTPUT"` from a GitHub Actions step. The script validates version entries in `.github/versions.env`, requires `GCC_VERSION` and `CMAKE_VERSION`, and writes the resolved values to the requested output file. If the repository has a root-level `version.txt`, its entries override matching defaults; other values from `.github/versions.env` are kept.

Downstream builds can restore `build/dkyb-cache` using `actions/cache@v4` (reusing the same key as the environment job) and configure with the shared dkyb preset.
