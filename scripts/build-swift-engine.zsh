#!/bin/zsh
# Builds the Swift package's one Rust library, crates/relaymark-apple: a static
# library for every Apple platform the package supports (Apple silicon only),
# the uniffi Swift bindings of every crate it re-exports (relaymark-ffi and
# yniffi), and target/swift-engine/RelayMarkFFI.xcframework with its zip and
# checksum. One staticlib means one Rust standard library in every app; see
# docs/engineering/apple-rust-library.md.
#
#   scripts/build-swift-engine.zsh            build only; RELAYMARK_LOCAL_ENGINE=1
#                                             makes the package use this build
#   scripts/build-swift-engine.zsh --publish  also upload the zip as release
#                                             engine-<commit> and point
#                                             Package.swift at it
#
# The framework is never committed: Package.swift names the release asset by
# URL and checksum. Publish from a commit whose engine is committed, then
# commit Package.swift with the generated bindings.
set -euo pipefail

root=${0:A:h:h}
cd $root

# One build per checkout at a time. Every run deletes and rebuilds
# target/swift-engine and moves the generated bindings into the Swift sources,
# so a second run in the same checkout removed the first run's
# work/generated/relaymark_ffi.swift mid-build ("No such file or directory"),
# and during --publish it could replace the archive between its checksum and
# the upload. The wait is bounded; on timeout nothing is built or published.
if [[ -z ${RELAYMARK_ENGINE_BUILD_LOCKED:-} ]]; then
  mkdir -p target
  wait_seconds=${RELAYMARK_ENGINE_LOCK_WAIT:-3600}
  RELAYMARK_ENGINE_BUILD_LOCKED=1 lockf -k -t $wait_seconds target/swift-engine.lock zsh ${0:A} "$@" || {
    rc=$?
    (( rc == 75 )) && print -u2 "Another engine build in this checkout held the lock for ${wait_seconds}s; nothing was built."
    exit $rc
  }
  exit 0
fi

publish=false
[[ ${1:-} == --publish ]] && publish=true
repository=boldflight/relay-mark
if $publish && [[ -n $(git status --porcelain -- crates Cargo.toml Cargo.lock) ]]; then
  print -u2 "Commit the engine before publishing it."
  exit 1
fi

targets=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin aarch64-apple-visionos aarch64-apple-visionos-sim)
out=target/swift-engine
work=$out/work
framework=$out/RelayMarkFFI.xcframework
archive=$out/RelayMarkFFI.xcframework.zip
sources=adapters/swift/Sources

# Rust keeps source paths for its panic messages. Name them without the
# builder's own folders, which would otherwise be published in every library.
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo --remap-path-prefix=${RUSTUP_HOME:-$HOME/.rustup}=/rustup --remap-path-prefix=$root=/relay-mark"

rustup target add $targets >/dev/null
for target in $targets; do
  cargo build --locked --release -p relaymark-apple --target $target
done

rm -rf $out
cargo run --locked --release -p relaymark-apple --features bindgen --bin uniffi-bindgen -- \
  generate --library target/aarch64-apple-darwin/release/librelaymark_apple.a --language swift --out-dir $work/generated
# Megazord packaging, as in Mozilla's application-services: every binding
# shares one C module, RelayMarkFFI (each crate's uniffi.toml), so the
# xcframework has one module map and one umbrella header over each
# binding's header. The folder named after the module is where the Swift
# compiler finds the module map.
module_dir=$work/headers/RelayMarkFFI
mkdir -p $module_dir
umbrella=()
for crate source in relaymark_ffi $sources/RelayMarkEngine/RelayMarkFFI.swift yniffi $sources/Yniffi/Yniffi.swift; do
  # A binding that imports another module would compile to nothing.
  if ! grep -qx 'import RelayMarkFFI' $work/generated/$crate.swift; then
    print -u2 "$crate does not import RelayMarkFFI; set ffi_module_name in its uniffi.toml."
    exit 1
  fi
  mv $work/generated/${crate}FFI.h $module_dir/
  rm $work/generated/${crate}FFI.modulemap
  mkdir -p ${source:h}
  mv $work/generated/$crate.swift $source
  umbrella+=("#include \"${crate}FFI.h\"")
done
if [[ -n $(ls $work/generated) ]]; then
  print -u2 "Unplaced bindings: $(ls $work/generated). Add each new binding to the loop above."
  exit 1
fi
print -l -- "// Every uniffi binding in librelaymark_apple.a." $umbrella > $module_dir/RelayMarkFFI.h
print -r -- 'module RelayMarkFFI {
    umbrella header "RelayMarkFFI.h"
    export *
}' > $module_dir/module.modulemap

libraries=()
for target in $targets; do
  mkdir -p $work/$target
  # Debug symbols are most of each archive and no app ships them.
  strip -S -o $work/$target/librelaymark_apple.a target/$target/release/librelaymark_apple.a
  libraries+=(-library $work/$target/librelaymark_apple.a -headers $work/headers)
done

xcodebuild -create-xcframework $libraries -output $framework
rm -rf $work
if personal=$(grep -rlaF -e /Users/ -e $HOME/ $framework); then
  print -u2 "These files name a folder on this Mac; nothing was packaged or published:\n$personal"
  exit 1
fi
ditto -c -k --norsrc --keepParent $framework $archive
checksum=$(xcrun swift package compute-checksum $archive)

if $publish; then
  tag=engine-$(git rev-parse --short=12 HEAD)
  gh release create $tag $archive -R $repository --target $(git rev-parse HEAD) --prerelease \
    --title "Swift engine $tag" --notes "relaymark-core for the Swift package, built by scripts/build-swift-engine.zsh."
  url=https://github.com/$repository/releases/download/$tag/RelayMarkFFI.xcframework.zip
  sed -i '' -E \
    -e "s#^let engineURL = \".*\"#let engineURL = \"$url\"#" \
    -e "s#^let engineChecksum = \".*\"#let engineChecksum = \"$checksum\"#" Package.swift
  print "url: $url"
fi
print "checksum: $checksum"
