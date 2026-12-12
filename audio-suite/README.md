# OpenWrt audio suite sources

Three-source audio integration for the ipq40xx router:

```text
Owntone / AirPlay / GMediaRender
        ↓
   ALSA dmix_usb
        ↓
   USB DAC (hw:audio,0)
```

Owntone also exports raw PCM through `/tmp/snapfifo` to Snapserver.

## Layout

```text
applications/luci-app-audiomix/   LuCI page + ALSA/hardware-volume/scheduler scripts
applications/luci-app-gmediarender/ LuCI model/controller/views
applications/luci-app-snapcast/   Snapcast server LuCI
applications/luci-app-snapclient/ Snapcast client LuCI (endpoints only)
owntone/fifo.c                    Patched Owntone 29.4 FIFO output
snapcast/                         snapfifo helper sources + notes
system/                           Router init scripts and ALSA example
luci/owntone/                     Owntone LuCI model/controller/status view
```

## Dependencies

Runtime packages used by this setup:

```text
luci-base
alsa-utils
curl
owntone 29.4
shairport-sync-openssl 3.2.2
gmediarender
snapserver
ffmpeg / ffprobe
sox
```

Not every package is in the default feed; install the ones available for the
target and rebuild Owntone with `owntone/fifo.c`.

## Install without rebuilding an ipk

```sh
# from the repository root, on the router
cp -a system/etc/. /etc/
cp -a system/usr/. /usr/
cp -a luci/owntone/. /usr/lib/lua/luci/model/cbi/  # see filenames below
```

The LuCI application trees are intended to be copied into an OpenWrt/LuCI
buildroot as `applications/luci-app-audiomix` and
`applications/luci-app-gmediarender`, then selected in menuconfig.

## Owntone raw FIFO

`/etc/init.d/owntone` writes `raw` to `/etc/owntone_fifo_format` by default, so
the FIFO exports native PCM at the source rate. Replace `src/outputs/fifo.c`
with `owntone/fifo.c`, rebuild, and make sure the init script also writes
`/etc/owntone_source_rate`.

## Notes

- Do not run a Snapclient on the main router.
- The hardware volume guard only changes the USB PCM mixer.
- Owntone's software volume uses `owntone_vol`; keep `Local Audio Output`
  selected together with the `snapcast` FIFO output.
- The scheduled playlist daemon lives with Owntone (`owntone-playsched`), not
  with the audio mixer. Its schedule keys are `ps1..ps4` in `/etc/config/owntone`.
- No router binaries or credentials are stored in this repository. The only
  prebuilt files are the big-endian Snapclient/musl bundle under
  `snapcast/snapclient-package/files/mips-be/`.
