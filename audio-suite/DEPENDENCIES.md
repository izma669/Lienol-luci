# Dependencies

## Runtime

| Component | Purpose |
|---|---|
| `luci-base` | LuCI pages |
| `alsa-utils` | `amixer`, `aplay` |
| `curl` | volume / Owntone API |
| `owntone` 29.4 | local library, AirPlay receiver, raw FIFO |
| `shairport-sync-openssl` 3.2.2 | AirPlay receiver |
| `gmediarender` | UPnP/DLNA renderer |
| `snapserver` | Snapcast server |
| `snapclient` 0.25 | Snapcast endpoint client (mips-be bundle included) |
| `ffmpeg` / `ffprobe` | cover/lyrics metadata and embedding |
| `sox` | optional test tone |

## Build

Use the OpenWrt 19.07 ipq40xx SDK/tree with the same musl toolchain.

```sh
# LuCI packages
cp -a applications/luci-app-audiomix  <buildroot>/package/luci-app-audiomix
cp -a applications/luci-app-gmediarender <buildroot>/package/luci-app-gmediarender
make menuconfig   # select LuCI -> Applications -> audiomix / gmediarender
make package/luci-app-audiomix/compile V=s
```

For Owntone, replace `src/outputs/fifo.c` with `owntone/fifo.c` in the
Owntone 29.4 package source and rebuild the `owntone` package.

No prebuilt binaries are committed.
