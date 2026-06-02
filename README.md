# POE IP KVM Control Discovery

Reverse-engineering notes and helper tools for the PWAY/PWAYTek-style
`(DT)241M-IR-200M-KVM-POE` transmitter/receiver set.

The project currently documents device discovery, CMS JSON-RPC control,
receiver source switching, multicast stream mapping, HID/KVM control paths, and
early software-receiver experiments.

## Devices

| Role | IP | Current notes |
| --- | --- | --- |
| Transmitter | `192.168.96.169` | ICMP reachable, HTTP web UI on port 80, older `thttpd` UI bundle. Receiver reports this TX as paired. |
| Transmitter | `192.168.96.113` | ICMP reachable, HTTP web UI on port 80, older `thttpd` UI bundle. Not reported in the receiver paired TX list during probes so far. User reports one TX is device ID `21` and one is device ID `22`. |
| Receiver | `192.168.96.101` | Normally ICMP reachable, HTTP on port 80, HTTPS on port 443, newer `lighttpd` UI bundle. Product string: `am_8270_proavrx-eth_er01-pway-dt241`. During the latest 2026-05-31 scan it was temporarily host-down from the Mac while both TXs still responded. |
| Switch | `192.168.96.187` | Cisco SG300-28P, HTTP/HTTPS/SSH reachable. User reports Mac on port 21, RX on port 22, TXs on ports 23 and 24. |

## First Useful Entry Points

- Web UI: `http://<device>/`
- CMS JSON-RPC API: `POST /cgi-bin/proav.cgi`, multipart field `data=<json-rpc>`
- Read-only discovery: probe the subnet for CMS `get_device_info_proav`; see [scripts/discover_devices.py](scripts/discover_devices.py)
- Receiver API: `POST /cgi-bin/wifi_info_GET.cgi`
- Receiver API encryption: AES-256-ECB, PKCS#7, static UI key `55688788177044826586258753455688`
- Receiver default session token before login: `actionssecurity`
- First confirmed source control: CMS JSON-RPC `set_channel_id` on the receiver

The receiver web app encrypts both `type` and `ssn` request fields and decrypts the response. The helper script in [scripts/probe_devices.sh](scripts/probe_devices.sh) reproduces that flow with `openssl`.

## Current Receiver Facts

From `192.168.96.101`:

- Firmware version: `1.13471.133`
- Product: `am_8270_proavrx-eth_er01-pway-dt241`
- Presented model: `ProAVRx ER01`
- Hostname: `ER02_28B2474B`
- MAC: `fc:19:28:b2:47:4b`
- LAN: `192.168.96.101`, gateway `192.168.96.1`, mask `255.255.255.0`
- Pairing info UUID: `78c39472-5cd6-11f1-a460-85de9dbd8907`
- Paired TX reported by receiver:
  - `192.168.96.169`, MAC `fc:19:28:d8:35:85`, hostname `ET01_28D83585`, firmware `1.13471.133`, model `ProAVTx ET01`
- Direct ARP also finds TX `192.168.96.113` as MAC `d0:c0:bf:00:db:2c`, hostname `ET01_BF00DB2C` when the RX is switched to it.
- CMS JSON-RPC channel mapping:
  - RX `set_channel_id` to `21` switches to `192.168.96.113` / `ET01_BF00DB2C`.
  - RX `set_channel_id` to `22` switches to `192.168.96.169` / `ET01_28D83585`.
- When RX is on `.169`, `query_tcp_connections` reports control groups `224.0.201.122` and `224.0.202.122`.
- When RX is on `.113`, `query_tcp_connections` reports control groups `224.0.201.121` and `224.0.202.121`.
- Direct capture saw stream multicast:
  - `.169` -> `224.0.200.122:12447`
  - `.113` -> `224.0.200.121:12446`

## Video Preview

The extracted iKVM client and packet captures show a multicast H.264 preview
stream:

| Channel | TX | Stream |
| --- | --- | --- |
| `21` | `192.168.96.113` / `ET01_BF00DB2C` | `224.0.200.121:12446` |
| `22` | `192.168.96.169` / `ET01_28D83585` | `224.0.200.122:12447` |

In testing, FFplay can receive the raw multicast H.264 stream directly:

```sh
ffplay -fflags nobuffer -flags low_delay -probesize 1000000 -analyzeduration 1000000 "udp://@224.0.200.122:12447?fifo_size=5000000&overrun_nonfatal=1"
```

The vendor iKVM app does a cleaner unpacking path: it joins
`224.0.200.(100+channel)` on port `12425+channel`, strips a 16-byte packet
header, reassembles video payloads until marker byte `1`, and feeds H.264
payloads to `jmuxer`.

The helper bridge can reproduce that path and pipe raw H.264 to FFplay:

```sh
node scripts/ikvm_ffplay_bridge.js --channel 22 --play
```

Measured high-motion sample: approximately `8.5 Mbps` on wire for one
transmitter, so a quad preview should typically be in the tens of Mbps on a
wired LAN.

## Layout

- `docs/` stores interpreted protocol notes.
  - [docs/api-notes.md](docs/api-notes.md): management API notes.
  - [docs/reverse-engineering.md](docs/reverse-engineering.md): active reverse-engineering log.
  - [docs/control-direction.md](docs/control-direction.md): hardware/software identification and Ethernet-control strategy.
  - [docs/streaming-usb-protocol.md](docs/streaming-usb-protocol.md): video and USB/KVM transport notes.
- `captures/` documents where local packet captures live. Raw captures are not committed by default.
- `scripts/` stores repeatable discovery helpers.
- `web/control/` contains a first browser control surface for channels 21 and 22.

## Next Work

1. Turn [scripts/cms_control.py](scripts/cms_control.py) into shared backend logic for web control, Companion, or Q-SYS integrations.
2. Use [scripts/discover_devices.py](scripts/discover_devices.py) as the discovery model for Q-SYS and the webapp backend.
3. Build a small software receiver that can display one stream or a quad split.
4. Test HID keyboard support and absolute-position HID devices such as touchscreens.
5. Add labels/config for user-defined channel numbers to the web control UI rather than hard-coding `21` and `22`.
6. Continue static CMS/iKVM analysis for optional KVM control and status methods.
7. Run [scripts/scan_rx_channels.py](scripts/scan_rx_channels.py) across `00-99` during an acceptable interruption window to discover any additional active TX IDs.
