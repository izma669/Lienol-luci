# snapclient 0.25 prebuilt package

Two prebuilt, dynamically linked MIPS builds with their musl runtime bundled:

| target | path | loader |
|---|---|---|
| ar71xx / MIPS big-endian | `files/mips-be/` | `ld-musl-mips-sf.so.1` |
| ramips MT7620 / MT7621 / MIPS little-endian | `files/mipsel/` | `ld-musl-mipsel-sf.so.1` |

The package installs:

```text
/usr/bin/snapclient
/usr/lib/snapclient025/        (all required codec/C++ libraries + libc.so symlink)
/lib/<loader>
/etc/init.d/snapclient
/etc/config/snapclient
/usr/bin/soundcard-cap.sh
```

`LD_LIBRARY_PATH=/usr/lib/snapclient025` is set by the init script.

## Log spam

The `Failed to get chunk` log in `client/player/alsa_player.cpp` is rate-limited
to at most once every 3 seconds:

```text
patches/100-rate-limit-failed-chunk-3s.patch
```

Both binaries were built with this patch.

## Build

Big-endian ar71xx:

```sh
cmake -DCMAKE_TOOLCHAIN_FILE=<mips-be-toolchain.cmake> \
  -DBUILD_CLIENT=ON -DBUILD_SERVER=OFF \
  -DBUILD_WITH_AVAHI=OFF -DBUILD_WITH_PULSE=OFF \
  -DBoost_INCLUDE_DIR=/usr/include <snapcast-0.25-source>
```

Little-endian ramips (MT7620/MT7621):

```sh
cmake -DCMAKE_TOOLCHAIN_FILE=<mipsel-toolchain.cmake> \
  -DBUILD_CLIENT=ON -DBUILD_SERVER=OFF \
  -DBUILD_WITH_AVAHI=OFF -DBUILD_WITH_PULSE=OFF \
  -DBoost_INCLUDE_DIR=/usr/include <snapcast-0.25-source>
```

Snapcast 0.25 needs C++17. With OpenWrt 19.07 / GCC 7.5 set:

```cmake
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
```

The package itself does not compile; it installs the prebuilt binaries above.
