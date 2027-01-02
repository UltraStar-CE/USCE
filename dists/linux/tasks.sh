#!/usr/bin/env bash

set -eo pipefail

if ! tput setaf 1 || ! tput bold || ! tput sgr0 ; then
	tput() { return 0 ; }
fi >/dev/null 2>/dev/null

root=$(pwd)

SRC="$root/deps"
mkdir -p "$SRC"
export SHELL=/bin/bash
ARCH=$(uname -m)
export PREFIX="$root/prefix/$ARCH"
export PATH="$PREFIX/bin:$PATH"
export LD_LIBRARY_PATH="$PREFIX/lib:$LD_LIBRARY_PATH"
PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig:$PKG_CONFIG_PATH"
export CMAKE_PREFIX_PATH="$PREFIX:$CMAKE_PREFIX_PATH"
[ -f /.dockerenv ] && export PPC_CONFIG_PATH="$PREFIX/etc"

export LDFLAGS="-Wl,-z,now -Wl,-z,relro -L$PREFIX/lib"
export CPPFLAGS="-I$PREFIX/include"
export CFLAGS="-O2 $CPPFLAGS"
export CXXFLAGS="$CFLAGS"

export CC="gcc"
export CXX="g++"


# multicore compilation
makearg="-j$(nproc)"

hide() {
	echo "Silently executing $@"
	if ! "$@" > "$SRC/build.log" 2>&1 ; then
		cat "$SRC/build.log"
		exit 1
	fi
}

start_build() {
	[ -d "$SRC/$1" ] || return 1
	du -s "$PREFIX"
	date
	cd "$SRC/$1"
	if [ $# -gt 1 ] ; then
		shift
	fi
	tput setaf 2 && tput bold
	echo "==> Building $*"
	tput sgr0
	hash -r
}

activate_python() {
	if [ -e "$PREFIX/bin/activate" ] && [ -z "$VIRTUAL_ENV" ] ; then
		source "$PREFIX/bin/activate"
	fi
}

activate_python

will_install_python3_module() {
	if ! [ -x "$PREFIX/bin/python3" ] ; then
		python3 -m venv "$PREFIX"
	fi
	activate_python
}

clean_prefix() {
	tput setaf 2 && tput bold
	echo "==> Cleaning prefix"
	tput sgr0
	rm -rf "$PREFIX"
	mkdir -pv $PREFIX/{etc,bin,include,lib}
}

getver() {
	set -- `"$@" | tr '\n' ' ' | sed 's/\([^0-9[:space:]][0-9]*\|[[:space:]]\)*\(\<[0-9\.]\+\).*/\2/;s/\./ /g'` 0 0 0
	echo $(($1 * 1000000 + $2 * 1000 + $3))
}


task_cmake() {
	if ! start_build cmake ; then
		if [ `getver cmake3 --version` -gt `getver cmake --version` ] ; then
			ln -sv `which cmake3` "$PREFIX/bin/cmake"
		fi
		return 0
	fi
	rm -rf build
	mkdir -p build
	cd build
	hide ../bootstrap --parallel=$(nproc) --prefix="$PREFIX" -- -DCMAKE_INSTALL_LIBDIR:PATH="lib"
	hide make $makearg
	hide make install
	cd ..
	rm -r build
}

task_projectm() {
	start_build projectm projectm || return 0

	# USCE defaults to the GLES renderer on ARM, and projectM 4.0 can only be built for either GL or GLES
	local gles=OFF
	[ "$ARCH" != "aarch64" ] || gles=ON

	cmake -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release -DENABLE_PLAYLIST=OFF -DENABLE_GLES=$gles
	make $makearg
	make install
	local gl_pkgconfig
	gl_pkgconfig=$(pkg-config --variable=pcfiledir gl)
	test -f "$gl_pkgconfig/gl.pc"
	ln -s "$gl_pkgconfig/gl.pc" "$PREFIX/lib/pkgconfig/opengl.pc"
}

task_desktop_file_utils() {
	start_build desktop-file-utils || return 0
	CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

task_AppImageKit() {
	start_build AppImageKit || return 0
	patch -p1 < $root/appimagekit-deps.patch
	# Every bundled autotools dependency needs env when flags contain spaces.
	sed -i 's/COMMAND CC=/COMMAND ${CMAKE_COMMAND} -E env CC=/g' lib/libappimage/cmake/dependencies.cmake
	! pkg-config --exists libarchive || EXTRA_CMAKE_FLAGS="-DUSE_SYSTEM_LIBARCHIVE=ON"
	rm -rf build
	mkdir -p build
	cd build
	# Only this old packaging tool and its bundled C dependencies need -fcommon.
	cmake \
		-DCMAKE_INSTALL_PREFIX="$PREFIX" \
		-DCMAKE_BUILD_TYPE="Release" \
		-DCMAKE_C_FLAGS="$CFLAGS -fcommon" \
		-DDEPENDENCIES_CFLAGS="$CFLAGS -fcommon" \
		-DBUILD_TESTING=OFF \
		-DAPPIMAGEKIT_PACKAGE_DEBS=OFF \
		$EXTRA_CMAKE_FLAGS \
		..
	make $makearg
	make install
	cd ..
	unset EXTRA_CMAKE_FLAGS
	rm -fR build
}

task_libpng() {
	start_build libpng || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" \
		--disable-static
	make $makearg
	make install
	hide make distclean
}

task_libwebp() {
	start_build libwebp || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" \
		--disable-static --disable-libwebpmux --disable-gl --disable-sdl \
		--disable-png --disable-jpeg --disable-tiff --disable-gif --disable-wic
	make $makearg
	make install
	hide make distclean
}

task_wayland() {
	start_build wayland Wayland || return 0
	PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib -Ddocumentation=false -Dtests=false -Ddtd_validation=false build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

task_wayland_protocols() {
	start_build wayland-protocols || return 0
	PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib -Dtests=false build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

task_pulseaudio() {
	start_build pulseaudio || return 0
	mkdir -p $PREFIX/include/pulse $PREFIX/lib/pkgconfig
	cp src/pulse/*.h $PREFIX/include/pulse
	PA_API_VERSION=$(sed -n 's/^[[:space:]]*pa_api_version[[:space:]]*=[[:space:]]*//p' meson.build)
	cat > $PREFIX/include/pulse/version.h <<EOF
#ifndef fooversionhfoo
#define fooversionhfoo
#define PA_API_VERSION $PA_API_VERSION
#endif
EOF
	true | $CC -shared -o $PREFIX/lib/libpulse.so.0 -Wl,-soname,libpulse.so.0 -x c -
	ln -s libpulse.so.0 $PREFIX/lib/libpulse.so
	PA_VERSION=$(cat .tarball-version)
	sed -e "s:@prefix@:$PREFIX:;s:@exec_prefix@:$PREFIX:;s:@libdir@:$PREFIX/lib:;s:@includedir@:$PREFIX/include:;s:@PACKAGE_VERSION@:$PA_VERSION:;s:@PTHREAD_LIBS@:-pthread:;/^Libs.private/d;/^Requires:/d" < libpulse.pc.in > $PREFIX/lib/pkgconfig/libpulse.pc
}

task_pipewire() {
	start_build pipewire || return 0
	mkdir -p $PREFIX/include/pipewire/extensions $PREFIX/lib/pkgconfig
	cp src/pipewire/*.h $PREFIX/include/pipewire
	cp src/pipewire/extensions/*.h $PREFIX/include/pipewire/extensions
	cp -r spa/include/spa $PREFIX/include
	cp -r pipewire-jack/jack $PREFIX/include
	touch $PREFIX/include/pipewire/version.h
	true | $CC -shared -o $PREFIX/lib/libpipewire-0.3.so.0 -Wl,-soname,libpipewire-0.3.so.0 -x c -
	ln -s libpipewire-0.3.so.0 $PREFIX/lib/libpipewire-0.3.so
	true | $CC -shared -o $PREFIX/lib/libjack.so.0 -Wl,-soname,libjack.so.0 -x c -
	ln -s libjack.so.0 $PREFIX/lib/libjack.so
	PW_VERSION=$(sed -n "s/.*version[[:space:]]*:[[:space:]]*'\\([^']*\\)'.*/\1/p" meson.build | head -n1)
	cat > $PREFIX/lib/pkgconfig/libpipewire-0.3.pc <<EOF
Name: libpipewire
Description: stuff
Version: $PW_VERSION
Libs: -L$PREFIX/lib -lpipewire-0.3
Cflags: -I$PREFIX/include -D_REENTRANT
EOF
	cat > $PREFIX/lib/pkgconfig/jack.pc <<EOF
Name: jack
Description: stuff
Version: 1.9.17
Libs: -L$PREFIX/lib -ljack
Cflags: -I$PREFIX/include -D_REENTRANT
EOF
}

task_xkbcommon() {
	start_build xkbcommon || return 0
	mkdir -p $PREFIX/include/xkbcommon $PREFIX/lib/pkgconfig
	cp include/xkbcommon/*.h $PREFIX/include/xkbcommon
	true | $CC -shared -o $PREFIX/lib/libxkbcommon.so.0 -Wl,-soname,libxkbcommon.so.0 -x c -
	ln -s libxkbcommon.so.0 $PREFIX/lib/libxkbcommon.so
	XKBC_VERSION=$(sed -n "s/.*version[[:space:]]*:[[:space:]]*'\\([^']*\\)'.*/\1/p" meson.build | head -n1)
	cat > $PREFIX/lib/pkgconfig/xkbcommon.pc <<EOF
Name: xkbcommon
Description: stuff
Version: $XKBC_VERSION
Libs: -L$PREFIX/lib -lxkbcommon
Cflags: -I$PREFIX/include
EOF
}

task_sdl2() {
	start_build SDL2 || return 0
	patch -p1 < "$root/sdl2-capture-endpoint.patch"
	bash ./autogen.sh
	sed -i 's/GBM_BO_USE_CURSOR\>/&_64X64/g' src/video/kmsdrm/SDL_kmsdrmmouse.c
	mkdir -p build
	cd build
	../configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" CFLAGS="$CFLAGS -std=gnu99" \
		--disable-arts --disable-esd --disable-nas \
		--disable-sndio --enable-pulseaudio-shared --enable-pulseaudio \
		--enable-pipewire --enable-pipewire-shared \
		--enable-jack --enable-jack-shared \
		--enable-video-opengl --disable-video-opengles1 \
		--enable-video-wayland --enable-wayland-shared \
		--enable-video-kmsdrm --enable-kmsdrm-shared \
		--disable-video-vulkan \
		--enable-x11-shared --disable-ibus --disable-fcitx --disable-ime \
		--disable-rpath
	make $makearg
	make install
	hide make distclean
}

task_libjpeg_turbo() {
	start_build libjpeg-turbo || return 0
	rm -rf build
	mkdir -p build
	cd build
	cmake \
		-DCMAKE_CACHEFILE_DIR="$(pwd)/out" \
		-DCMAKE_INSTALL_PREFIX="$PREFIX" \
		-DCMAKE_INSTALL_LIBDIR:PATH="lib" \
		-DCMAKE_BUILD_TYPE="Release" \
		-DCMAKE_C_FLAGS="$CFLAGS" \
		-DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS" \
		-DWITH_TURBOJPEG=OFF \
		-DWITH_JAVA=OFF \
		-DWITH_ARITH_ENC=OFF \
		-DWITH_MEM_SRCDST=OFF \
		-DENABLE_SHARED=ON \
		-DENABLE_STATIC=OFF \
		..
	make $makearg
	make install
	cd ..
	rm -r build
}

task_sdl2_image() {
	start_build SDL2_image || return 0
	bash ./autogen.sh
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" \
		--disable-static --disable-jpg-shared --disable-png-shared --disable-webp-shared --disable-tif-shared --disable-tif --disable-stb-image
	make $makearg
	make install
	hide make distclean
}

task_sqlite() {
	start_build sqlite SQLite || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" \
		--disable-static
	make $makearg
	make install
	hide make distclean
}

task_portaudio() {
	start_build portaudio PortAudio || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" \
		--without-jack --disable-static
	make $makearg
	make install
	hide make distclean
}

task_nasm() {
	start_build nasm NASM || return 0
	./configure --prefix="$PREFIX" CC="$CC" CXX="$CXX"
	hide make $makearg
	hide make install
	hide make distclean
}

task_openssl() {
	start_build openssl OpenSSL || return 0
	CC="$CC" CXX="$CXX" ./config --prefix="$PREFIX" no-hw threads shared zlib-dynamic
	hide make $makearg
	hide make install_sw install_ssldirs
	hide make distclean
}

task_python() {
	start_build python Python || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX"
	hide make $makearg
	hide make install
	hide make distclean
}

task_ninja() {
	start_build ninja || return 0
	mkdir -p build
	cd build
	if cmake \
		-DCMAKE_CACHEFILE_DIR="$(pwd)/out" \
		-DCMAKE_INSTALL_PREFIX="$PREFIX" \
		-DCMAKE_INSTALL_LIBDIR:PATH="lib" \
		-DCMAKE_BUILD_TYPE="Release" \
		-DCMAKE_C_FLAGS="$CFLAGS" \
		-DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS" \
		..
	then
		hide make $makearg
		hide make install
		cd ..
	else
		cd ..
		./configure.py --bootstrap
		mv ninja "$PREFIX/bin"
		rm build.ninja
		find -name '*.pyc' | xargs rm
	fi
	rm -r build
}

task_meson() {
	start_build meson || return 0
	will_install_python3_module
	pip3 install .
}

task_dav1d() {
	start_build dav1d || return 0
	CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib -Denable_tools=false -Denable_tests=false build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

task_nv_codec_headers() {
	start_build nv-codec-headers || return 0
	make PREFIX="$PREFIX" install
}

# only needed to build libva, the AppImage uses the system's libdrm (see scan_libs.py)
task_libdrm() {
	start_build libdrm || return 0
	CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib -Dauto_features=disabled -Dtests=false build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

# DRM backend only (FFmpeg is built without X11). It loads the VA-API driver
# from the system, searched in the folders Debian/Ubuntu, Fedora/openSUSE and Arch use.
# gcc 4.9 defaults to C89.
task_libva() {
	start_build libva || return 0
	PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX" meson setup --prefix "$PREFIX" --libdir=lib -Dc_std=gnu99 -Dwith_x11=no -Dwith_glx=no -Dwith_wayland=no \
		-Ddriverdir="/usr/lib/$ARCH-linux-gnu/dri:/usr/lib64/dri:/usr/lib/dri" build
	ninja -C build $makearg
	ninja -C build install
	rm -Rf build
}

task_ffmpeg() {
	start_build ffmpeg FFmpeg || return 0
	# disable libdrm, currently only useful on devices that can use Rockchip MPP codecs
	PKG_CONFIG_PATH="$PKG_CONFIG_PATH" \
	./configure --prefix="$PREFIX" \
		--cc="$CC" \
		--cxx="$CXX" \
		--enable-gpl \
		--disable-static \
		--enable-shared \
		--enable-libdav1d \
		--disable-programs \
		--disable-doc \
		--disable-encoders \
		--disable-xlib \
		--disable-libxcb \
		--disable-libxcb-shm \
		--disable-libx264 \
		--disable-libx265 \
		--disable-libdrm \
		--disable-network \
		--disable-debug \
		--disable-indevs \
		--disable-outdevs \
		--disable-muxers \
		--disable-bsfs \
		--disable-filters \
		--disable-protocols \
		--disable-lzma \
		--disable-bzlib \
		--enable-vaapi \
		--enable-ffnvcodec \
		--disable-vdpau
	make $makearg
	make install
	hide make distclean
}

# task_fpc() {
# 	arch=$(uname -m)
# 	tput setaf 2 && tput bold
# 	echo "==> Installing fpc for $arch"
# 	cd "$SRC/fpc-$arch"
# 	tput sgr0
# 	printf "$PREFIX\nn\nn\nn" | ./install.sh
# 	"$PREFIX/lib/fpc/3.0.4/samplecfg" "$PREFIX/lib/fpc/3.0.4" "$PREFIX/etc"
# }

task_patchelf() {
	start_build patchelf PatchELF || return 0
	./configure --prefix="$PREFIX" PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CC="$CC" CXX="$CXX"
	hide make $makearg
	hide make install
	hide make distclean
}

task_opencv() {
	start_build opencv OpenCV || return 0
	rm -rf build
	mkdir -p build
	cd build
	cmake \
		-DCMAKE_CACHEFILE_DIR="$(pwd)/out" \
		-DCMAKE_INSTALL_PREFIX="$PREFIX" \
		-DCMAKE_INSTALL_LIBDIR:PATH="lib" \
		-DCMAKE_BUILD_TYPE="Release" \
		-DDCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS" \
		-DOPENCV_GENERATE_PKGCONFIG=ON \
		-DWITH_IPP=OFF \
		-DBUILD_TESTS=OFF \
		-DBUILD_opencv_apps=OFF \
		-DBUILD_opencv_calib3d=OFF \
		-DBUILD_opencv_dnn=OFF \
		-DBUILD_opencv_features2d=OFF \
		-DBUILD_opencv_flann=OFF \
		-DBUILD_opencv_gapi=OFF \
		-DBUILD_opencv_highgui=OFF \
		-DBUILD_opencv_java_bindings_generator=OFF \
		-DBUILD_opencv_ml=OFF \
		-DBUILD_opencv_objdetect=OFF \
		-DBUILD_opencv_photo=OFF \
		-DBUILD_opencv_python2=OFF \
		-DBUILD_opencv_python_bindings_generator=OFF \
		-DBUILD_opencv_python_tests=OFF \
		-DBUILD_opencv_stitching=OFF \
		-DBUILD_opencv_ts=OFF \
		-DBUILD_opencv_video=OFF \
		-DCV_TRACE=OFF \
		-DWITH_PROTOBUF=OFF \
		-DWITH_FFMPEG=OFF \
		-DWITH_ADE=OFF \
		-DWITH_QUIRC=OFF \
		-DWITH_GTK=OFF \
		-DWITH_TIFF=OFF \
		-DWITH_WEBP=OFF \
		-DWITH_JASPER=OFF \
		-DWITH_OPENJPEG=OFF \
		-DWITH_PNG=OFF \
		-DWITH_OPENEXR=OFF \
		-DWITH_GDAL=OFF \
		-DWITH_GDCM=OFF \
		-DWITH_IMGCODEC_HDR=OFF \
		-DWITH_IMGCODEC_SUNRASTER=OFF \
		-DWITH_IMGCODEC_PXM=OFF \
		-DWITH_IMGCODEC_PFM=OFF \
		..
	make $makearg
	make install
	cd ..
	rm -r build
}

task_usce() {
	start_build ../../.. UltraStar Community Edition
	local OUTPUT="$root/build/$ARCH"
	cmake -S native/phone-audio -B build/phone-audio -G Ninja -DCMAKE_BUILD_TYPE=Release -DOPENSSL_ROOT_DIR=/usr -DOPENSSL_USE_STATIC_LIBS=TRUE
	cmake --build build/phone-audio --parallel 3
	ctest --test-dir build/phone-audio --output-on-failure
	python3 tools/test_native_relay.py
	python3 tools/stage-phone-audio.py --platform linux --openssl-license /usr/share/doc/libssl-dev/copyright --openssl-license /usr/share/common-licenses/Apache-2.0
	bash ./autogen.sh
	# Earlier AppImages used SDL for capture, unlike the native Linux packages.
	./configure --prefix=/usr PKG_CONFIG_PATH="$PKG_CONFIG_PATH" CMAKE_PREFIX_PATH="$CMAKE_PREFIX_PATH" CC="$CC" CXX="$CXX" \
		PFLAGS_EXTRA="${PFLAGS_EXTRA:-} -dUSCE_APPIMAGE" --enable-debug --with-portaudio --with-libprojectM
	sleep 1
	# The game and regression builds both pass these flags directly to ld.
	local -x LDFLAGS="-O2 --sort-common --as-needed -z relro"
	make LDFLAGS="$LDFLAGS" INSTALL_DATADIR="../share/usce"
	if [ "${USCE_RUN_SONG_TESTS:-0}" = 1 ]; then
		SDL_AUDIODRIVER=dummy python3 tools/test_song_completion.py --library-dir "$PREFIX/lib"
	fi
	if [ "${USCE_RUN_PARTY_TESTS:-0}" = 1 ]; then
		SDL_AUDIODRIVER=dummy xvfb-run -a python3 tools/run_party_regressions.py --library-dir "$PREFIX/lib" --phone-library build/phone-audio/libusce-phone-audio.so
	fi
	rm -rf "$OUTPUT"
	# AppImage stages its own desktop entry, icons and versioned AppStream metadata.
	make DESTDIR="$OUTPUT/" install USCE_INSTALL_DESKTOP_METADATA=no
	for i in 32 256 512 ; do
		mkdir -p "$OUTPUT/usr/share/icons/hicolor/${i}x${i}/apps"
		cp "$root/../../icons/usce-icon_${i}.png" "$OUTPUT/usr/share/icons/hicolor/${i}x${i}/apps/usce.png"
	done
	ln -s "usr/share/icons/hicolor/256x256/apps/usce.png" "$OUTPUT/.DirIcon"
	ln -s "usr/share/icons/hicolor/256x256/apps/usce.png" "$OUTPUT/usce.png"
	mkdir -p "$OUTPUT/usr/share/applications"
	cp "$root/../usce.desktop" "$OUTPUT/usr/share/applications"
	ln -s "usr/share/applications/usce.desktop" "$OUTPUT/"
	mkdir -p "$OUTPUT/usr/share/metainfo"
	appdata="$OUTPUT/usr/share/metainfo/usce.appdata.xml"
	cp "$root/../usce.appdata.xml" "$appdata"
	version=$(cat VERSION.build)
	t=$(python3 -c 'import json; print("stable" if json.load(open("build-version.json"))["stable"] else "development")')
	if [ -n "$version" ] ; then
		if ! grep -q "version=\"$version\"" "$appdata" ; then
			set -- $(git log -n 1 --pretty=format:%ci 2>/dev/null || date -u '+%Y-%m-%d %H:%M:%S +0000')
			release="<release version=\"$version\" type=\"$t\" date=\"$1T$2${3:0:3}:${3:3}\" />"
			if grep -q '<releases>' "$appdata" ; then
				sed -i 's%\([[:space:]]*\)<releases>%&\n\1  '"$release%" "$appdata"
			else
				sed -i 's%\([[:space:]]*\)</component>%\1  <releases>'"$release"'</releases>\n&%' "$appdata"
			fi
		fi
	fi
	install -m 755 "$root/AppRun.sh" "$OUTPUT/AppRun"
	make clean
}

# START OF BUILD PROCESS

if [ "$1" == "all_deps" ]; then
	tput setaf 2 && tput bold
	echo "==> Building all dependencies"
	tput sgr0

	clean_prefix
	echo

	echo
	task_cmake
	echo
	task_ninja
	task_openssl
	echo
	task_python
	echo
	task_meson
	echo
	task_desktop_file_utils
	echo
	task_AppImageKit
	echo
	task_nasm
	echo

	task_libjpeg_turbo
	echo
	task_libpng
	echo
	task_libwebp
	echo

	task_wayland
	echo
	task_wayland_protocols
	echo
	task_pulseaudio
	echo
	task_pipewire
	echo
	task_xkbcommon
	echo
	task_sdl2
	echo
	task_sdl2_image
	echo

	task_sqlite
	echo
	task_portaudio
	echo
	echo

	task_dav1d
	echo
	task_nv_codec_headers
	echo
	task_libdrm
	echo
	task_libva
	echo
	task_ffmpeg

	# if [ -f /.dockerenv ]; then
	# 	echo
	# 	task_fpc
	# fi

	echo
	task_patchelf

	echo
	task_opencv
	echo
	task_projectm

	touch "$PREFIX/built_libs"

elif [ ! -z "$1" ]; then
	if [ "$(type -t "task_$1")" = "function" ]; then
		"task_$1"
	else
		tput setaf 1 && tput bold
		echo "==> Error: Task '$1' does not exist"
		tput sgr0
	fi
else
	echo "Usage: ./tasks.sh <task|all_deps>"
fi
