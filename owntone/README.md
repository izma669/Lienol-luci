# Owntone package with raw FIFO support

This directory is a drop-in replacement for the Lienol 19.07 Owntone package
(`feeds/lienol/owntone`).

## Include into buildroot

```sh
cp -a owntone/. <openwrt>/feeds/lienol/owntone/
make package/owntone/clean
make package/owntone/compile V=s
```

The package includes:

```text
patches/999-raw-fifo.patch  raw native PCM FIFO output
files/owntone.init          current init script, writes raw by default
files/owntone.config        current UCI config (MPD 6600, audio output)
files/input-rate.sh         current FIFO/input rate helper
files/owntone-select-fifo.sh keeps Local Audio Output selected
files/owntone-playsched.sh  scheduled playlist daemon
files/owntone-playsched.init scheduled playlist service
files/playlist.html         scheduled playlist UI data
```

After building, check:

```sh
strings <build_dir>/.../owntone | grep RAWFIFO
```

If `RAWFIFO` is present, the FIFO patch is in the binary.

The service `owntone-playsched` is installed but not enabled automatically.
Enable it if you use the scheduled playlist tab:

```sh
/etc/init.d/owntone-playsched enable
/etc/init.d/owntone-playsched start
```
