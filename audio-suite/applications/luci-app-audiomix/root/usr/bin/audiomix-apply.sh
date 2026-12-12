#!/bin/sh
# Apply the three-source ALSA mix configuration.
. /lib/functions.sh

config_load audiomix
config_get RATE main rate 48000
config_get DEVICE main device "hw:audio,0"
config_get FORMAT main format "S16_LE"
config_get CARD main card "audio"

case "$RATE" in 44100|48000) ;; *) RATE=48000 ;; esac
case "$FORMAT" in S16_LE|S24_LE|S32_LE) ;; *) FORMAT=S16_LE ;; esac

cat > /etc/asound.conf <<EOF
defaults.pcm.dmix.rate $RATE
defaults.pcm.dmix.format $FORMAT

pcm.!default {
    type plug
    slave.pcm "dmix_usb"
}

pcm.dmix_usb {
    type dmix
    ipc_key 2048
    ipc_perm 0666
    slave {
        pcm "$DEVICE"
        rate $RATE
        format $FORMAT
        period_size 1024
        buffer_size 16384
    }
    bindings { 0 0 1 1 }
}

pcm.owntone_vol {
    type softvol
    slave.pcm "dmix_usb"
    control { name "owntone_vol"; card $CARD }
}

pcm.in_airplay { type plug; slave.pcm "dmix_usb" }
pcm.in_gmrender { type plug; slave.pcm "dmix_usb" }

ctl.!default { type hw; card $CARD }
EOF

/etc/init.d/owntone restart >/dev/null 2>&1
/etc/init.d/shairport-sync restart >/dev/null 2>&1
/etc/init.d/gmediarender restart >/dev/null 2>&1
logger -t audiomix "applied $DEVICE $RATE $FORMAT"
exit 0
