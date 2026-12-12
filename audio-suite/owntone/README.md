# Owntone raw FIFO patch

`fifo.c` is the patched Owntone 29.4 output module used on the router.

Changes:
- `fifo_device_start()` calls `fifo_read_mode()` before subscribing to quality.
- `fifo_read_mode()` reads `/etc/owntone_fifo_format`; `raw` enables native PCM.
- Raw mode emits S16 stereo at the source rate from `/etc/owntone_source_rate`.

Build: replace `src/outputs/fifo.c` in the Owntone source tree, rebuild the package.
