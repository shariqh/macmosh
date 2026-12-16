#!/bin/bash
# Builds mosh 1.4.0 for MacMosh and packs the release's files with their Corresponding Source (issue #261).
#
# usage: scripts/build-mosh.sh <work folder> <out folder> <build number>
#
# The workflow .github/workflows/mosh-build.yml runs it on GitHub's macos-15 runner, and it runs the same on a Mac at a
# desk: Apple silicon, macOS 15 or later, Xcode or its Command Line Tools, CMake and pkg-config. Both folders must be
# new or empty. The build number is <n> in the tag mosh-1.4.0-macmosh.<n>; a pull request's run uses 0.
#
# What it does, in order, stopping at the first failure:
#  1. Takes the three source files from the folder above scripts/ when they are there (the layout of the source
#     archive this script writes), and downloads them otherwise. Each is checked against scripts/mosh-sources.sha256
#     before anything is unpacked.
#  2. Builds abseil and protobuf as static libraries only, into a private folder, and checks that it holds no shared
#     library, so mosh's link cannot pick one.
#  3. Builds mosh against them with macOS's own CommonCrypto, ncurses and zlib, runs `make check` and records its
#     result (mosh's tests use tmux, which the runner may lack, so the result never stops the run).
#  4. Checks each program: arm64 only, only libraries under /usr/lib or /System/Library, a minimum of macOS 15.0, a
#     valid ad-hoc signature, `mosh-server --version` naming mosh 1.4.0, and `mosh-client -c` exiting 0.
#  5. Writes into the out folder the four release files and notes.md, the release's notes:
#       mosh-1.4.0-macmosh.<n>-macos-arm64.tar.gz  mosh-server, mosh-client and mosh, plain ustar, gzip flags 0
#       mosh-1.4.0-macmosh.<n>-LICENSES.tar.gz     COPYING.mosh, LICENSE.protobuf, LICENSE.abseil and SOURCE.txt
#       mosh-1.4.0-macmosh.<n>-source.tar.gz       the three source files as downloaded, this script, the checksums,
#                                                   the workflow file and BUILD-NOTES.txt
#       mosh-1.4.0-macmosh.<n>-SHA256SUMS          one line per file and per program:
#                                                   "file <name> <size> <sha256>" and "member <name> <size> <sha256>"
#
# Nothing here signs with an identity or prints a signature's details: the ad-hoc signature the linker applies is
# checked with `codesign --verify --strict`, and its one Signature line is read from a file in the work folder.
set -euo pipefail

fail() {
    echo "build-mosh.sh: FAILED: $1" >&2
    exit 1
}

say() {
    echo "build-mosh.sh: $1"
}

[ "$#" -eq 3 ] || { echo "usage: scripts/build-mosh.sh <work folder> <out folder> <build number>" >&2; exit 2; }
case "$3" in
    '' | *[!0-9]*) fail "the build number '$3' is not a whole number." ;;
esac
build=$3

mosh_version=1.4.0
protobuf_version=37.0
abseil_version=20260817.0
deployment_target=15.0
base="mosh-$mosh_version-macmosh.$build"

# The source files. mosh's SHA-256 is the one in its signed announcement (https://mosh.org/mosh-1.4.0-released.html;
# the signature itself was not checked) and in Homebrew's formula; GitHub lists no digest for mosh's asset. protobuf's
# and abseil's are the digests GitHub lists for their release assets
# (https://api.github.com/repos/protocolbuffers/protobuf/releases/tags/v37.0,
# https://api.github.com/repos/abseil/abseil-cpp/releases/tags/20260817.0). All read on 15 December 2026.
mosh_file="mosh-$mosh_version.tar.gz"
mosh_url="https://github.com/mobile-shell/mosh/releases/download/mosh-$mosh_version/$mosh_file"
protobuf_file="protobuf-$protobuf_version.tar.gz"
protobuf_url="https://github.com/protocolbuffers/protobuf/releases/download/v$protobuf_version/$protobuf_file"
abseil_file="abseil-cpp-$abseil_version.tar.gz"
abseil_url="https://github.com/abseil/abseil-cpp/releases/download/$abseil_version/$abseil_file"

here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
sums="$here/mosh-sources.sha256"
workflow="$root/.github/workflows/mosh-build.yml"
for file in "$here/build-mosh.sh" "$sums" "$workflow"; do
    [ -f "$file" ] || fail "$file is missing; the source archive needs it."
done
for name in "$mosh_file" "$protobuf_file" "$abseil_file"; do
    grep -Eq "^[0-9a-f]{64}  $name\$" "$sums" || fail "scripts/mosh-sources.sha256 has no line for $name."
done
[ "$(grep -c '' "$sums")" -eq 3 ] || fail "scripts/mosh-sources.sha256 must hold exactly three lines."

[ "$(uname -s)" = Darwin ] || fail "this builds for macOS and runs only on a Mac."
[ "$(uname -m)" = arm64 ] || fail "this builds arm64 programs and runs only on a Mac with Apple silicon."
for tool in curl shasum tar gzip cmake pkg-config make cc c++ lipo otool vtool codesign perl od; do
    command -v "$tool" > /dev/null || fail "$tool is not installed."
done

# A folder given here must be new or empty, so nothing from an earlier run is packed by mistake.
fresh_folder() {
    mkdir -p "$1" || fail "could not make the folder $1."
    [ -z "$(ls -A "$1")" ] || fail "the folder $1 is not empty."
    (cd "$1" && pwd)
}
work=$(fresh_folder "$1")
out=$(fresh_folder "$2")
[ "$work" != "$out" ] || fail "the work folder and the out folder must differ."

downloads="$work/downloads"
prefix="$work/prefix"
checks="$work/checks"
pack="$work/pack"
mkdir -p "$downloads" "$work/src" "$work/build" "$prefix" "$checks" "$pack"
jobs=$(sysctl -n hw.ncpu)

# Only this build's private folder is searched for pkg-config files, so a copy of protobuf installed elsewhere (by
# Homebrew, say) is never used.
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
unset PKG_CONFIG_PATH
export MACOSX_DEPLOYMENT_TARGET="$deployment_target"

# 1. The sources.
say "the sources"
fetch() {
    local name=$1 url=$2
    if [ -f "$root/$name" ]; then
        say "$name: taken from $root"
        cp "$root/$name" "$downloads/$name"
    else
        say "$name: downloading $url"
        curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --retry-delay 5 -o "$downloads/$name" "$url" ||
            fail "could not download $url."
    fi
}
fetch "$mosh_file" "$mosh_url"
fetch "$protobuf_file" "$protobuf_url"
fetch "$abseil_file" "$abseil_url"
(cd "$downloads" && shasum -a 256 --strict -c "$sums") ||
    fail "a source file's SHA-256 is not the one in scripts/mosh-sources.sha256; nothing was unpacked."

# Each file is unpacked into a folder of its own, which must then hold exactly one folder.
unpack() {
    local name=$1 into="$work/src/$2"
    mkdir -p "$into"
    tar -xzf "$downloads/$name" -C "$into" || fail "could not unpack $name."
    set -- "$into"/*
    [ "$#" -eq 1 ] && [ -d "$1" ] || fail "$name does not unpack to one folder."
    echo "$1"
}
mosh_src=$(unpack "$mosh_file" mosh)
protobuf_src=$(unpack "$protobuf_file" protobuf)
abseil_src=$(unpack "$abseil_file" abseil)

# 2. abseil and protobuf, static, into the private folder.
#
# Options common to both: a Release build (which defines NDEBUG, as mosh's build does below), arm64, macOS 15.0,
# C++17 (the standard Homebrew's abseil and protobuf use, https://github.com/Homebrew/homebrew-core/blob/HEAD/Formula/a/abseil.rb),
# and no shared libraries.
# CMAKE_OSX_ARCHITECTURES: https://cmake.org/cmake/help/latest/variable/CMAKE_OSX_ARCHITECTURES.html
# CMAKE_OSX_DEPLOYMENT_TARGET: https://cmake.org/cmake/help/latest/variable/CMAKE_OSX_DEPLOYMENT_TARGET.html
# BUILD_SHARED_LIBS: https://cmake.org/cmake/help/latest/variable/BUILD_SHARED_LIBS.html
# CMAKE_INSTALL_LIBDIR=lib puts the pkg-config files in $prefix/lib/pkgconfig:
# https://cmake.org/cmake/help/latest/module/GNUInstallDirs.html
common=(
    -DCMAKE_BUILD_TYPE=Release
    "-DCMAKE_INSTALL_PREFIX=$prefix"
    -DCMAKE_INSTALL_LIBDIR=lib
    "-DCMAKE_PREFIX_PATH=$prefix"
    -DCMAKE_OSX_ARCHITECTURES=arm64
    "-DCMAKE_OSX_DEPLOYMENT_TARGET=$deployment_target"
    -DCMAKE_CXX_STANDARD=17
    -DCMAKE_CXX_STANDARD_REQUIRED=ON
    -DBUILD_SHARED_LIBS=OFF
)

say "abseil $abseil_version"
# ABSL_PROPAGATE_CXX_STD (default ON), ABSL_BUILD_TESTING (default OFF) and ABSL_ENABLE_INSTALL are options of
# abseil's CMakeLists.txt at this tag: https://github.com/abseil/abseil-cpp/blob/20260817.0/CMakeLists.txt
# ABSL_BUILD_TESTING and ABSL_ENABLE_INSTALL are also described in
# https://github.com/abseil/abseil-cpp/blob/20260817.0/CMake/README.md ("CMake Option Synopsis").
cmake -S "$abseil_src" -B "$work/build/abseil" "${common[@]}" \
    -DABSL_PROPAGATE_CXX_STD=ON \
    -DABSL_BUILD_TESTING=OFF \
    -DABSL_ENABLE_INSTALL=ON || fail "abseil's CMake configuration failed."
cmake --build "$work/build/abseil" --parallel "$jobs" || fail "abseil did not build."
cmake --install "$work/build/abseil" || fail "abseil did not install."

say "protobuf $protobuf_version"
# protobuf 37.0 has no protobuf_ABSL_PROVIDER option. It finds abseil with find_package(absl CONFIG) through
# CMAKE_PREFIX_PATH, and protobuf_LOCAL_DEPENDENCIES_ONLY=ON makes a missing abseil an error instead of a download
# (https://github.com/protocolbuffers/protobuf/blob/v37.0/cmake/README.md, "Abseil and Google Test";
# https://github.com/protocolbuffers/protobuf/blob/v37.0/cmake/abseil-cpp.cmake). protobuf_BUILD_TESTS (default OFF),
# protobuf_BUILD_SHARED_LIBS (static is the default) and protobuf_WITH_ZLIB are options of
# https://github.com/protocolbuffers/protobuf/blob/v37.0/CMakeLists.txt and the README's "Enabling Tests", "DLLs vs.
# Static Linking" and "ZLib Support". zlib support is only for protobuf's own gzip streams, which mosh does not use.
# protobuf 37.0 names abseil 20250814.1 for its own Bazel and fallback builds (cmake/dependencies.cmake); Homebrew
# builds protobuf 37.0 against abseil 20260817.0. Whether this static build accepts it is settled by the first run.
cmake -S "$protobuf_src" -B "$work/build/protobuf" "${common[@]}" \
    -Dprotobuf_BUILD_SHARED_LIBS=OFF \
    -Dprotobuf_BUILD_TESTS=OFF \
    -Dprotobuf_LOCAL_DEPENDENCIES_ONLY=ON \
    -Dprotobuf_FORCE_FETCH_DEPENDENCIES=OFF \
    -Dprotobuf_WITH_ZLIB=OFF || fail "protobuf's CMake configuration failed."
cmake --build "$work/build/protobuf" --parallel "$jobs" || fail "protobuf did not build."
cmake --install "$work/build/protobuf" || fail "protobuf did not install."

shared=$(find "$prefix" \( -name '*.dylib' -o -name '*.tbd' -o -name '*.so' \) -print)
[ -z "$shared" ] || fail "the private folder holds a shared library: $shared"
[ -x "$prefix/bin/protoc" ] || fail "protobuf installed no protoc."
[ -f "$prefix/lib/pkgconfig/protobuf.pc" ] || fail "protobuf installed no pkg-config file."
pkg-config --exists protobuf || fail "pkg-config cannot read protobuf and the abseil libraries it names."
say "protobuf for mosh: $(pkg-config --modversion protobuf)"

# 3. mosh. The flags are Homebrew's for 1.4.0 (https://github.com/Homebrew/homebrew-core/blob/HEAD/Formula/m/mosh.rb):
# -DNDEBUG, which must match the abseil build (https://github.com/protocolbuffers/protobuf/issues/9947), and
# -std=gnu++17. CommonCrypto is named, though it is configure's default when its header exists
# (https://github.com/mobile-shell/mosh/blob/mosh-1.4.0/configure.ac). PROTOC is set so configure takes this build's
# protoc and no other. LIBS names CoreFoundation: abseil's time zone code calls it on a Mac (CFTimeZoneCopyDefault in
# local_time_zone), and a static abseil does not bring the framework with it, so without it the link stops with those
# symbols undefined (the first pull request run, 15 December 2026).
say "mosh $mosh_version"
(cd "$mosh_src" &&
    ./configure --prefix="$work/mosh-install" --with-crypto-library=apple-common-crypto --disable-silent-rules \
        PROTOC="$prefix/bin/protoc" CFLAGS="-O2 -DNDEBUG" CXXFLAGS="-O2 -DNDEBUG -std=gnu++17" \
        LIBS="-framework CoreFoundation" &&
    make -j"$jobs") || fail "mosh did not build."

# make check: its result is recorded, never a stop. A hung test ends after 20 minutes (perl's alarm, then exec).
say "mosh: make check"
check_status=0
(cd "$mosh_src" && perl -e 'alarm shift @ARGV; exec @ARGV or die "exec: $!\n"' 1200 make check) || check_status=$?
case "$check_status" in
    0) make_check="passed" ;;
    142) make_check="stopped after 20 minutes" ;;
    *) make_check="failed (exit $check_status)" ;;
esac
say "make check $make_check"
if [ "$check_status" -ne 0 ] && [ -f "$mosh_src/src/tests/test-suite.log" ]; then
    tail -n 40 "$mosh_src/src/tests/test-suite.log"
fi

(cd "$mosh_src" && make install) || fail "mosh did not install."
bin="$work/mosh-install/bin"
for program in mosh-server mosh-client mosh; do
    [ -f "$bin/$program" ] || fail "mosh installed no $program."
done

# 4. The checks.
say "the checks"
for program in mosh-server mosh-client; do
    file="$bin/$program"

    archs=$(lipo -archs "$file") || fail "lipo could not read $program."
    [ "$archs" = arm64 ] || fail "$program is built for '$archs', not arm64 only."

    otool -L "$file" > "$checks/$program.libraries.txt" || fail "otool could not read $program."
    while read -r library _; do
        case "$library" in
            *libcrypto* | *libssl* | *protobuf* | *absl*) fail "$program loads $library." ;;
            /usr/lib/* | /System/Library/*) ;;
            *) fail "$program loads $library, which is not under /usr/lib or /System/Library." ;;
        esac
    done < <(sed 1d "$checks/$program.libraries.txt")
    say "$program loads $(sed 1d "$checks/$program.libraries.txt" | awk '{print $1}' | tr '\n' ' ')"

    vtool -show-build "$file" > "$checks/$program.build.txt" || fail "vtool could not read $program."
    minos=$(awk '$1 == "minos" {print $2}' "$checks/$program.build.txt")
    [ "$minos" = "$deployment_target" ] || fail "$program's minimum macOS is '$minos', not $deployment_target."
    platform=$(awk '$1 == "platform" {print $2}' "$checks/$program.build.txt")
    [ "$platform" = MACOS ] || fail "$program's platform is '$platform', not MACOS."

    # The signature: valid (exit status only), and ad-hoc. The display goes to a file in the work folder, of which
    # only the Signature line is read and nothing is printed.
    codesign --verify --strict "$file" 2> /dev/null || fail "$program has no valid signature."
    codesign --display --verbose=2 "$file" > "$checks/$program.signature.txt" 2>&1 ||
        fail "codesign could not read $program's signature."
    grep -qx 'Signature=adhoc' "$checks/$program.signature.txt" || fail "$program's signature is not ad-hoc."
done

"$bin/mosh-server" --version > "$checks/mosh-server-version.txt" 2>&1 || fail "mosh-server --version failed."
version_line=$(sed -n 1p "$checks/mosh-server-version.txt")
case "$version_line" in
    *"(mosh $mosh_version)"*) say "mosh-server --version: $version_line" ;;
    *) fail "mosh-server --version printed '$version_line', without (mosh $mosh_version)." ;;
esac

# Homebrew's own test of mosh. It asks terminfo for the number of colours, so TERM is set: setupterm exits when TERM
# names no terminal.
TERM=xterm-256color "$bin/mosh-client" -c > "$checks/mosh-client-colors.txt" 2>&1 || fail "mosh-client -c failed."
say "mosh-client -c: $(sed -n 1p "$checks/mosh-client-colors.txt")"

[ "$(sed -n 1p "$bin/mosh")" = '#!/usr/bin/env perl' ] || fail "the mosh script's first line is not #!/usr/bin/env perl."

# 5. The release's files.
say "the release's files"
repository=${GITHUB_REPOSITORY:-shariqh/macmosh}
page="https://github.com/$repository/releases/tag/$base"

# A plain ustar archive with the named files at its top level, gzip with no name or time (flags 0).
# COPYFILE_DISABLE=1 keeps macOS's tar from adding ._ files; the listing is checked either way.
pack_files() {
    local archive=$1 folder=$2
    shift 2
    (cd "$folder" && COPYFILE_DISABLE=1 tar --format ustar --uid 0 --gid 0 --uname root --gname wheel -cf - "$@") |
        gzip -n -9 > "$archive" || fail "could not pack $(basename "$archive")."
    [ "$(od -An -tu1 -j3 -N1 "$archive" | tr -d ' ')" = 0 ] || fail "$(basename "$archive")'s gzip flags are not 0."
}

listing_is() {
    local archive=$1 expected=$2
    [ "$(tar -tzf "$archive")" = "$expected" ] || fail "$(basename "$archive") does not hold exactly: $expected"
}

programs="$pack/programs"
mkdir -p "$programs"
for program in mosh-server mosh-client mosh; do
    cp "$bin/$program" "$programs/$program"
    chmod 755 "$programs/$program"
done
pack_files "$out/$base-macos-arm64.tar.gz" "$programs" mosh-server mosh-client mosh
listing_is "$out/$base-macos-arm64.tar.gz" "$(printf 'mosh-server\nmosh-client\nmosh')"

licenses="$pack/licenses"
mkdir -p "$licenses"
cp "$mosh_src/COPYING" "$licenses/COPYING.mosh"
cp "$protobuf_src/LICENSE" "$licenses/LICENSE.protobuf"
cp "$abseil_src/LICENSE" "$licenses/LICENSE.abseil"
cat > "$licenses/SOURCE.txt" <<EOF
mosh-server, mosh-client and mosh are mosh $mosh_version, built for MacMosh (build $build).
mosh is free software under the GNU General Public License version 3 or later; COPYING.mosh is that licence.
The programs also hold protobuf $protobuf_version (LICENSE.protobuf) and abseil $abseil_version (LICENSE.abseil).

The Corresponding Source of these programs is the file $base-source.tar.gz on this page:
$page
EOF
chmod 644 "$licenses"/*
pack_files "$out/$base-LICENSES.tar.gz" "$licenses" COPYING.mosh LICENSE.protobuf LICENSE.abseil SOURCE.txt
listing_is "$out/$base-LICENSES.tar.gz" "$(printf 'COPYING.mosh\nLICENSE.protobuf\nLICENSE.abseil\nSOURCE.txt')"

# The build notes record where and with what this build was made. ImageOS and ImageVersion are the variables GitHub's
# runner images set (unverified by their documentation; empty at a desk), and the job log names the image too.
xcode=$(xcodebuild -version 2> /dev/null) || xcode=""
xcode=$(printf '%s\n' "$xcode" | tr '\n' ' ' | sed 's/ *$//')
[ -n "$xcode" ] || xcode="no Xcode found (Command Line Tools only)"
compiler=$(c++ --version 2> /dev/null | sed -n 1p) || compiler="unknown"
if [ -n "${GITHUB_RUN_ID:-}" ]; then
    made_by="the workflow run ${GITHUB_SERVER_URL:-https://github.com}/$repository/actions/runs/$GITHUB_RUN_ID (attempt ${GITHUB_RUN_ATTEMPT:-1}), commit ${GITHUB_SHA:-unknown}"
else
    made_by="a Mac at a desk, outside GitHub"
fi

source_name="$base-source"
source_folder="$pack/$source_name"
mkdir -p "$source_folder/scripts" "$source_folder/.github/workflows"
for name in "$mosh_file" "$protobuf_file" "$abseil_file"; do
    cp "$downloads/$name" "$source_folder/$name"
done
cp "$here/build-mosh.sh" "$source_folder/scripts/build-mosh.sh"
cp "$sums" "$source_folder/scripts/mosh-sources.sha256"
cp "$workflow" "$source_folder/.github/workflows/mosh-build.yml"
(cd "$source_folder" && shasum -a 256 --strict -c scripts/mosh-sources.sha256 > /dev/null) ||
    fail "a source file changed while it was copied."
cat > "$source_folder/BUILD-NOTES.txt" <<EOF
mosh $mosh_version for MacMosh, build $build: how it was built

This archive is the Corresponding Source of the programs in $base-macos-arm64.tar.gz, published on
$page

What it holds
- $mosh_file, $protobuf_file and $abseil_file, exactly as downloaded from
  $mosh_url
  $protobuf_url
  $abseil_url
- scripts/build-mosh.sh, which builds them, and scripts/mosh-sources.sha256, the SHA-256 of each source file.
- .github/workflows/mosh-build.yml, the GitHub workflow that ran the script.

How to build it again
You need a Mac with Apple silicon and macOS $deployment_target or later, Apple's Xcode or its Command Line Tools,
CMake and pkg-config.
1. Unpack this archive and go into its folder: cd $source_name
2. Run: scripts/build-mosh.sh ../mosh-work ../mosh-out $build
   The two folders must be new or empty. The script takes the three source files from this folder, checks each
   against scripts/mosh-sources.sha256, builds abseil and protobuf as static libraries, builds mosh against them,
   checks the programs and writes the release's files into ../mosh-out.
Whether two builds give the same bytes has not been checked.

How this build was made
- Made by: $made_by
- Runner image: ${ImageOS:-not a GitHub runner} ${ImageVersion:-}
- macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion))
- Xcode: $xcode
- Compiler: $compiler
- CMake: $(cmake --version | sed -n 1p)
- pkg-config: $(pkg-config --version)
- make check: $make_check
EOF
chmod 644 "$source_folder/BUILD-NOTES.txt" "$source_folder"/*.tar.gz "$source_folder/scripts/mosh-sources.sha256" \
    "$source_folder/.github/workflows/mosh-build.yml"
chmod 755 "$source_folder/scripts/build-mosh.sh"
pack_files "$out/$base-source.tar.gz" "$pack" "$source_name"
say "build notes:"
sed -n '/^How this build was made$/,$p' "$source_folder/BUILD-NOTES.txt"

sums_out="$out/$base-SHA256SUMS"
line() {
    local kind=$1 name=$2 file=$3 size sum
    size=$(wc -c < "$file" | tr -d ' ')
    sum=$(shasum -a 256 "$file" | awk '{print $1}')
    echo "$kind $name $size $sum"
}
{
    for suffix in macos-arm64.tar.gz LICENSES.tar.gz source.tar.gz; do
        line file "$base-$suffix" "$out/$base-$suffix"
    done
    for program in mosh-server mosh-client mosh; do
        line member "$program" "$programs/$program"
    done
} > "$sums_out"
cat "$sums_out"

cat > "$out/notes.md" <<EOF
mosh $mosh_version, built by MacMosh's CI for Apple silicon and macOS 15 or later. MacMosh downloads these files itself.
Source: $base-source.tar.gz, on this page.
mosh is free software under the GNU GPL version 3 or later. The licences are in $base-LICENSES.tar.gz.
EOF

expected=$(printf '%s\n' "$base-macos-arm64.tar.gz" "$base-LICENSES.tar.gz" "$base-source.tar.gz" "$base-SHA256SUMS" notes.md |
    LC_ALL=C sort)
[ "$(LC_ALL=C ls "$out")" = "$expected" ] || fail "the out folder does not hold exactly the four files and notes.md."
say "all checks passed; make check $make_check; the files are in $out"
