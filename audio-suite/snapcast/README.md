# Snapcast notes

The router runs only `snapserver` (v0.25.0). Snapclient is intentionally **not**
run on the main router; it belongs on the playback endpoints.

## Files

```text
system/etc/init.d/snapserver
system/etc/snapserver.conf
system/etc/init.d/snapclient
system/etc/init.d/snapclient-usb
system/etc/init.d/snapfifo-router
system/etc/init.d/snaprate-watch
system/usr/bin/snaprate-watch.sh
system/usr/bin/snap-stream-switch.sh
system/usr/bin/snapfifo-tee.sh
snapcast/snapfifo-router.c
snapcast/snapfifo-keepalive.c
snapcast/snapclient-package/       OpenWrt 0.25 client package + patches
snapcast/snapclient-package/files/mips-be/  prebuilt big-endian client + musl libs
applications/luci-app-snapcast/
applications/luci-app-snapclient/
```

The `mips-be` directory is the only prebuilt exception in this repository: it
contains the big-endian musl loader, required shared libraries and the
`snapclient` binary for the endpoint device. All router-side code is source.

## Server

The stream reads Owntone's raw FIFO:

```text
/tmp/snapfifo -> snapserver -> clients
```

`snaprate-watch.sh` keeps the stream sample format in sync with Owntone's
current source rate and restarts Snapserver only when the format changes.

## Client

Snapclient is packaged under `applications/luci-app-snapclient` for endpoint
routers. Do not install/start it on the main router.

No binaries or credentials are committed.
