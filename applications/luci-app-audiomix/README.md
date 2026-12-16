# luci-app-audiomix

三路音源（Owntone / AirPlay / GMediaRender）到 USB 声卡的混音页面。

## 声卡初始化流程

固件升级、换 USB 声卡、VirtualHere 释放、USB 重新枚举之后，ALSA 的
card 编号和名称都可能变化。**不要把 `hw:1` 写死。**

在以下位置检查：

```text
服务 → 音频混合 → 声卡检测 → 检测并初始化声卡
```

它调用：

```text
/usr/bin/audiomix-init.sh
```

脚本流程：

1. 读取 `/proc/asound/cards`，跳过 `Loopback`，取第一个物理声卡。
2. 读取 `/proc/asound/cardN/stream0` 支持的采样率、格式。
3. 写入 `/etc/config/audiomix` 的 `device`、`card`、`rate`、`format`。
4. 调用 `/usr/bin/audiomix-apply.sh` 生成 `/etc/asound.conf`。
5. 重启 Owntone / AirPlay / GMediaRender。

## 定时音量控制声卡

定时音量页的“定时控制声卡”从 `/proc/asound/cards` 动态生成，默认 `auto`，自动跟随第一个非 Loopback 声卡。保存的选择写在 `/etc/config/audiomix` 的 `volume_card`；换声卡或 USB 重新枚举后保持 `auto` 即可，不要写死 `hw:0`/`hw:1`。

## 以后改硬件/格式时

- 增加格式或采样率支持时，同步修改 `audiomix-init.sh` 的探测逻辑和
  `luasrc/model/cbi/audiomix.lua` 的下拉选项。
- Owntone 的 `mixer_device` 使用 `hw:$card`，由 `card` 变量动态生成；
  **不要恢复为固定 `hw:0`/`hw:1`**。
- 修改后至少检查：

```sh
cat /proc/asound/cards
cat /proc/asound/cardN/stream0
grep -n mixer_device /var/etc/owntone.conf
amixer -c audio sget owntone_vol
```
