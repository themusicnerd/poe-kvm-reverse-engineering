# Ethernet Control Direction

## What This Hardware Appears To Be

The receiver identifies itself as:

```text
CPU: am8270
VENDOR: Actions-Microelectronics.Co.,Ltd.
PRODUCT: am_8270_proavrx-eth_er01-pway-dt241
PROJECT: ProavER01
MODEL_PRESENTABLE: ProAVRx ER01
```

The active transmitters identify as `ProAVTx ET01`, with hostnames such as `ET01_28D83585`.

Public Actions Micro material describes the `AM8270+AM8270` Ethernet extender chipset as a ProAV display Ethernet extender for 1080p60 with IR, UART, audio, KVM-over-Ethernet, many-to-many display, and support for a CMS central control system and iKVM software. That matches the device strings, the multicast streams, and the hidden receiver web UI. Public DisplayPass material describes the protocol family as supporting software-defined pairing and KVM/IR/UART/audio over DisplayPass connections.

Working identification:

- Hardware/software family: Actions Micro / EZCast / DisplayPass ProAV Ethernet extender.
- RX product target: `am_8270_proavrx-eth_er01-pway-dt241`.
- TX model family: `ET01`.
- RX hostname prefix: `ER02`, while firmware model string says `ER01`.
- Web management: Actions/EZCast-style CGI over HTTP, with encrypted receiver API on `wifi_info_GET.cgi`.

## Confirmed Ethernet Control

The source switch is controlled through the vendor CMS JSON-RPC API:

```text
POST http://<rx-ip>/cgi-bin/proav.cgi
multipart/form-data field:
data={"jsonrpc":"2.0","method":"set_channel_id","params":{"pswd":"","channel_id":21},"id":1}
```

Confirmed live results:

- `channel_id: 21` switched RX `192.168.96.101` to TX `192.168.96.113` / `ET01_BF00DB2C`.
- `channel_id: 22` switched RX `192.168.96.101` to TX `192.168.96.169` / `ET01_28D83585`.
- The RX was restored to channel `22` after the test.

The repeatable helper is [scripts/cms_control.py](../scripts/cms_control.py):

```sh
scripts/cms_control.py --host 192.168.96.101 set-channel 21
scripts/cms_control.py --host 192.168.96.101 set-channel 22
```

The browser prototype is [web/control/index.html](../web/control/index.html).

## Current Best Model

The front-panel numeric ID appears to select a hardware group. With the user's reported TX IDs `21` and `22`, the network mapping is probably:

| Hardware ID / CMS channel | Active TX | Multicast suffix | Stream group | Control groups |
| --- | --- | --- | --- | --- |
| `21` | `192.168.96.113` / `ET01_BF00DB2C` | `121` | `224.0.200.121:12446` | `224.0.201.121`, `224.0.202.121` |
| `22` | `192.168.96.169` / `ET01_28D83585` | `122` | `224.0.200.122:12447` | `224.0.201.122`, `224.0.202.122` |

## What Has Not Worked

- `set_fixedHost	1	192.168.96.113`: stores successfully but does not force the RX source.
- `set_fixedHost	1	224.0.200.121`: stores successfully but does not force the RX source.
- `set_fixedHost	1	224.0.201.121`: stores successfully but does not force the RX source.
- `conference_control.cgi` `control_assign_host` to `224.0.201.121`: no useful effect observed.
- Hidden fixed-host mode `2`, shaped as `set_fixedHost	2	<hostname>	<mac>`: no useful effect observed during the first attempt.

So fixed host is a real receiver setting, but it is not enough for the matrix/group switch in the current setup.

## Most Productive Next Steps

### 1. Build Control Surfaces

- Web: turn [web/control/index.html](../web/control/index.html) into a configurable control panel.
- Companion: add actions for specific channel IDs, current-channel polling, and feedback colors.
- Shared logic: reuse [scripts/cms_control.py](../scripts/cms_control.py) request shape.
- Q-SYS: expose the same actions and status through named controls (`rx_ip`, `channel_id`, `active_tx_name`, `active_tx_ip`, `stream_group`, `status`).

### 2. Continue CMS/iKVM Static Analysis

The downloaded CMS Tool `1.0.35` package is in [downloads/CMS-Tool-1.0.35.pkg.zip](../downloads/CMS-Tool-1.0.35.pkg.zip), with static extraction under [analysis/cms-tool-1.0.35](../analysis/cms-tool-1.0.35). It contains:

- `com.actions.cms.proav`, the CMS Electron app.
- `com.winnerwave.iKVM`, the bundled iKVM Electron app.
- iKVM URL scheme: `proav://`.
- iKVM stream formulas:
  - video/audio receive group `224.0.200.(100+group)`
  - video/audio receive port `12425+group`
  - HID send group `224.0.202.(100+group)`
  - HID send port `12425+group+(2*256)`

The RX web bundle also exposes an AirView snapshot path at `/cgi-bin/get_snapshotbinary.cgi`, but direct curl tests have not produced a JPEG yet. Details are in [docs/api-notes.md](api-notes.md).

### 2a. Device Discovery for Control Apps

For Companion, Q-SYS, and the web control backend, the practical discovery mechanism is an HTTP CMS scan:

```sh
scripts/discover_devices.py --subnet 192.168.96.0/24
```

This probes `POST /cgi-bin/proav.cgi` with `get_device_info_proav`, classifies devices by their returned product/model strings, and derives multicast groups from the channel ID. No confirmed mDNS, SSDP, or vendor UDP broadcast discovery has been found yet. The CMS Tool has an internal device refresh/list mechanism, but the reproducible path today is the HTTP scan.

### 3. Channel Discovery

The RX reports `set_channel_id` range `[0,255]`; user-facing devices appear to use two-digit IDs such as `00-99`. For discovery, we should implement a controlled scan that:

1. Saves the starting RX channel.
2. Iterates candidate channels.
3. Sets the RX channel.
4. Reads `get_device_info_proav`, `get_paired_tx_list`, and `query_tcp_connections`.
5. Records channels where a TX resolves.
6. Restores the starting channel.

This scan should be run only when temporary video interruptions are acceptable.

Initial helper:

```sh
scripts/scan_rx_channels.py --host 192.168.96.101 --start 0 --end 99
```

Use `--dry-run` for request-path validation without switching channels.

### 4. Explore Debug Enable Writes Carefully

The receiver reports:

```text
get_debug_enable: 1
get_debug_enable_ssh: 0
get_debug_over_ip_enable: 0
get_debug_hdmi_pairing: 999
```

The main Debug Mode has been enabled from the receiver EngineerMode page. It exposes Developer Options in the UI, but it does not open SSH, Telnet, or another TCP service by itself. A focused TCP probe still showed only `80/tcp` and `443/tcp` open on the RX.

Known Developer Options API controls from the web bundle:

| UI label | Read type | Write type | Current state |
| --- | --- | --- | --- |
| Debug Mode | `get_debug_enable` | `set_debug_enable	0|1` | `1` |
| Debug SSH | `get_debug_enable_ssh` | `set_debug_enable_ssh	0|1` | `1` |
| Force OTA Update | `get_debug_ota_ignore_version` | `set_debug_ota_ignore_version	0|1` | `0` |
| Auto Reconnect Mirroring | `get_debug_auto_mirror_enable` | `set_debug_auto_mirror_enable	0|1` | `0` |
| Auto Reboot | `get_debug_auto_reboot_enable` | `set_debug_auto_reboot_enable	0|1` | `0` |
| Debug Over IP | `get_debug_over_ip_enable` | `set_debug_over_ip_enable	0|1` | `1` |
| Debug HDMI pairing | `get_debug_hdmi_pairing` | `set_debug_hdmi_pairing	0|1` | hidden, returns `999` |

The UI also exposes a `Download Debug Message` action. It first calls `get_debug_message`, then downloads `cgi-bin/get_logfile.cgi`, which returns a gzip tarball.

Downloaded debug archive:

- Archive: [captures/rx-debug-log-20260531.tar.gz](../captures/rx-debug-log-20260531.tar.gz)
- Extracted working copy: [analysis/rx-debug-log-20260531](../analysis/rx-debug-log-20260531)
- Contents include `dmesg.txt`, `messages`, `version.conf`, ARP table, HID descriptor/report dump, receiver config JSON, and a nested `ET01_28D83585.tar.gz` transmitter log archive.

The archive confirms more low-level hardware detail:

- OS: Buildroot, BusyBox `1.22.1`.
- Kernel: Linux `3.10.24`.
- CPU/SoC platform: ARMv7 dual-core, `Machine: phoenix`, `model: Realtek_CA7_CA7`, Realtek toolchain.
- Kernel command line exposes UART console: `console=ttyS0,115200`.
- Root filesystem: UBIFS on NAND.
- RX firmware product: `am_8270_proavrx-eth_er01-pway-dt241`.
- Nested TX firmware product: `am_8270_proavtx-eth_et01-pway-dt241`.
- Physical/input drivers include `mainkey`, `sidekey`, `channelkey`, `modekey`, and `switchkey`.
- The RX log records front-panel switch activity as `Get switch key status: 1` around the source-switch capture time, but it does not log the actual selected multicast group/source command.

Debug Over IP was enabled from the receiver UI after Debug Mode. Follow-up checks:

- `get_debug_over_ip_enable` changed to `1`.
- `get_debug_enable_ssh` stayed `0`.
- Broad sampled TCP probe still found only `80/tcp` and `443/tcp` open.
- A clean passive capture with no polling showed only ARP, no spontaneous IP debug stream.
- A fresh debug archive did not show an obvious new daemon/startup log for Debug Over IP.

Debug Over IP may therefore be a flag consumed by another vendor tool, a mode that only affects later debug actions, a UDP/control path outside the sampled checks, or a setting that requires reboot to fully apply.

Files from this test:

- [captures/rx-debug-log-over-ip-on-20260531.tar.gz](../captures/rx-debug-log-over-ip-on-20260531.tar.gz)
- [analysis/rx-debug-log-over-ip-on-20260531](../analysis/rx-debug-log-over-ip-on-20260531)
- [captures/rx-debug-over-ip-20260531.pcap](../captures/rx-debug-over-ip-20260531.pcap): includes the HTTP debug-log download.
- [captures/rx-debug-over-ip-passive-20260531.pcap](../captures/rx-debug-over-ip-passive-20260531.pcap): clean passive capture, only ARP observed.

Remaining debug write types should still be treated as potentially disruptive. `Debug SSH` is more invasive and may expose a shell service or require unknown credentials.

Debug SSH was enabled through the encrypted receiver API using `set_debug_enable_ssh	1`. The write returned success and `get_debug_enable_ssh` now reads back as `1`. However, the RX did not start listening on `22/tcp` or common alternate debug ports (`2222`, `8022`, `2323`, `2022`, `10022`) during the live session. A fresh debug archive after enabling SSH contained no obvious `ssh`, `sshd`, or `dropbear` log entries.

Current interpretation: the SSH flag is persisted, but the service probably requires a reboot to start, or this product build has the UI/API flag without the daemon installed/enabled in init scripts.

File from this test:

- [captures/rx-debug-log-ssh-on-20260531.tar.gz](../captures/rx-debug-log-ssh-on-20260531.tar.gz)
- [analysis/rx-debug-log-ssh-on-20260531](../analysis/rx-debug-log-ssh-on-20260531)

### 4. Hardware Console If Ethernet Stalls

If mirrored captures still show no control packet and the web API has no switch command, the next best route is opening one RX and finding UART. The AM8270 product is Linux/EZCast-derived enough that a serial console may expose the command, config file, or process responsible for hardware group selection.

### 5. Fallback Control

If Ethernet switching remains locked behind vendor/private firmware, the practical Companion path is an IR blaster action that sends the learned remote codes for ID selection. That is less elegant than Ethernet control but likely reliable and low risk.
