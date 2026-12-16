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

## 每时段音量目标

定时音量页面每个时段都有“控制”下拉，选项由 `/usr/bin/audiomix-targets.sh` 动态读取 `/proc/asound/cards` 生成，保存到 `vgN_target`，默认 `auto`。

- `auto`（显示为“硬件音量自动”）：每次执行都重新解析第一个非 Loopback 物理声卡，换声卡/重新枚举无需改 `hw:0`/`hw:1`。
- `hw:<card>`：指定硬件声卡，运行时仍会校验，卡不存在则回退到自动检测。
- `ctrl:<card>:<control>`：动态检测到的任意 ALSA playback 控件（例如 `ctrl:audio:PCM`）；运行时校验，控件不存在则回退。
- `sw:owntone_vol`：操作 Owntone 软件音量；依赖 Owntone 正在运行且 Local Audio Output 已选中，稳定性弱于硬件目标，不建议用于夜间安全音量。

下拉菜单由 `audiomix-targets.sh` 读取 `/proc/asound/cards` 和 `amixer scontrols` 动态生成，除 `auto` 外会列出每张声卡的 `hw:<card>` 以及所有 playback 控件。

不要把声卡编号写死；如果以后新增目标类型，需要同步修改 `audiomix-targets.sh`、`audiomix-volume.sh` 和 schedule.html 的选项加载。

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
