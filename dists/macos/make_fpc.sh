#!/usr/bin/env bash

set -e

FPC_VERSION=3.2.4
FPC_TAG="${FPC_VERSION//./_}" # Periods replaced with underscore per FPC convention
FPC_SHA256=d740b5ee5ea8afad263e88f9db27885ab9c228f1f02829695f4c2f9ee866b2b0

if [[ -z $DEPLOYMENT_TARGET_ARM64 ]]; then
    DEPLOYMENT_TARGET_ARM64=11.0
fi
if [[ -z $DEPLOYMENT_TARGET_X86_64 ]]; then
    DEPLOYMENT_TARGET_X86_64=10.15
fi
if [[ -z $INSTALL_PREFIX ]]; then
    INSTALL_PREFIX=$HOME/fpc
fi

host_arch=$(uname -m)
case "$host_arch" in
    arm64)
        native_compiler=ppca64
        native_min=$DEPLOYMENT_TARGET_ARM64
        cross_cpu=x86_64
        cross_suffix=x64
        cross_min=$DEPLOYMENT_TARGET_X86_64
        cross_extra=" -dFPC_SOFT_FPUX80"
        ;;
    x86_64)
        native_compiler=ppcx64
        native_min=$DEPLOYMENT_TARGET_X86_64
        cross_cpu=aarch64
        cross_suffix=a64
        cross_min=$DEPLOYMENT_TARGET_ARM64
        cross_extra=
        ;;
    *) echo "Unsupported macOS build host: $host_arch" >&2; exit 1 ;;
esac
sdk=$(xcrun --show-sdk-path)

# Download and extract FPC source
curl -L -O --output-dir $TMPDIR https://gitlab.com/freepascal.org/fpc/source/-/archive/release_$FPC_TAG/source-release_$FPC_TAG.tar.gz?ref_type=tags
echo "$FPC_SHA256 $TMPDIR/source-release_$FPC_TAG.tar.gz" | sha256sum -c -
tar -xf $TMPDIR/source-release_$FPC_TAG.tar.gz -C $TMPDIR
SOURCE_DIR=$TMPDIR/source-release_$FPC_TAG

# Clean installation prefix
rm -rf $INSTALL_PREFIX

# Build the native compiler and tools that the runner uses for tests.
make -C "$SOURCE_DIR" distclean all OPT="-XR$sdk -WM$native_min"
make -C "$SOURCE_DIR" install INSTALL_PREFIX="$INSTALL_PREFIX"
ln -s "../lib/fpc/$FPC_VERSION/$native_compiler" "$INSTALL_PREFIX/bin/$native_compiler"

# Darwin's fpc driver looks up both targets as ppc<suffix>, even though
# crossinstall installs the host-executable cross compiler as ppcross<suffix>.
make -C "$SOURCE_DIR" distclean crossall OPT="-XR$sdk -WM$cross_min$cross_extra" OS_TARGET=darwin CPU_TARGET="$cross_cpu"
make -C "$SOURCE_DIR" crossinstall OS_TARGET=darwin CPU_TARGET="$cross_cpu" INSTALL_PREFIX="$INSTALL_PREFIX"
ln -s "../lib/fpc/$FPC_VERSION/ppcross$cross_suffix" "$INSTALL_PREFIX/bin/ppc$cross_suffix"

# Generate fpc.cfg
mkdir -p $INSTALL_PREFIX/etc
$INSTALL_PREFIX/bin/fpcmkcfg -d basepath=$INSTALL_PREFIX/lib/fpc/\$fpcversion -o $INSTALL_PREFIX/etc/fpc.cfg

# Exercise the same driver configure will use, including both target RTLs and
# the SDK linker. Only run the executable built for this host.
printf 'program probe; begin end.\n' > "$SOURCE_DIR/probe.pas"
for arch in arm64 x86_64; do
    if [[ $arch == arm64 ]]; then cpu=aarch64; target=$DEPLOYMENT_TARGET_ARM64
    else cpu=x86_64; target=$DEPLOYMENT_TARGET_X86_64; fi
    "$INSTALL_PREFIX/bin/fpc" "-P$cpu" "-XR$sdk" "-WM$target" "-o$SOURCE_DIR/probe-$arch" "$SOURCE_DIR/probe.pas"
    lipo "$SOURCE_DIR/probe-$arch" -verify_arch "$arch"
done
"$SOURCE_DIR/probe-$host_arch"

# Cleanup
rm -rf $SOURCE_DIR
rm -f $TMPDIR/source-release_$FPC_TAG.tar.gz
