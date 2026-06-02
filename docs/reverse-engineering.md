# Reverse Engineering Log

## Goals

1. Build a reliable local control API for receiver and transmitter state.
2. Identify the switching command needed for web control and Bitfocus Companion.
3. Document the video streaming protocol.
4. Document the USB/KVM transport protocol.

## Static Findings From Web Bundles

### Receiver

Receiver `192.168.96.101` serves `/build-16b9b7eebc86a3582424.js`.

Confirmed API wrapper behavior:

- Base URL: same host as web UI.
- Request method: `POST` for `get_data_by_api(..., ..., ..., false)` calls.
- Default endpoint: `cgi-bin/wifi_info_GET.cgi`.
- Request fields: `type`, `ssn`.
- Encryption: AES-256-ECB/PKCS#7 for `type`, `ssn`, and response body.
- Key: `55688788177044826586258753455688`.
- Default unauthenticated token before login: `actionssecurity`.

Confirmed read types:

- `get_pairing_info`
- `get_paired_tx_list`
- `get_currentResolution`
- `get_resolutionList`
- `get_systemversion`
- `get_lan_ip`
- `get_lanMac`
- `get_fixedHost`
- `get_moreaboutinfo`
- `get_hid_status`
- `get_quattro_rx_configuration`

Confirmed write/control type:

- `set_fixedHost`

Important candidate control types/endpoints:

- `cgi-bin/conference_control.cgi`
- `query_tcp_connections`
- `control_assign_host`
- `control_change`
- `control_disconnect`
- `control_disconnect_all`
- `set_hdmi_on`
- `get_paired_tx_list`
- `get_pairing_info`

### Working Control: Fixed Host

The receiver supports a Fixed Host setting through `wifi_info_GET.cgi`.

Read:

```text
type: get_fixedHost
response dynamic: 0	N/A
response fixed IP: 1	192.168.96.169
```

Set dynamic:

```text
type: set_fixedHost	0	N/A	
response: 0
```

Set fixed IP:

```text
type: set_fixedHost	1	192.168.96.169	
response: 0
```

The command is accepted through the encrypted receiver API and persists in `get_fixedHost`.

Tested results:

- Setting fixed host to current paired TX `192.168.96.169` succeeded and read back as `1	192.168.96.169`.
- Setting fixed host to second TX `192.168.96.113` also succeeded and read back as `1	192.168.96.113`, but `get_paired_tx_list` still reported only `192.168.96.169` as paired/casting.
- The receiver was restored to dynamic mode after testing: `0	N/A`.

Interpretation: Fixed Host is likely the product's intended source preference/control field, but `192.168.96.113` does not currently appear in the receiver's paired TX list, so it may need pairing before it can become an active source.

Device ID note from setup:

- One transmitter is configured as device `21`.
- One transmitter is configured as device `22`.
- The receiver currently reports only `192.168.96.169` in `get_paired_tx_list`, so the receiver is likely paired/listening in the same device-ID group as that TX.
- Setting Fixed Host to `192.168.96.113` is accepted as configuration, but does not make `.113` appear in `get_paired_tx_list`.
- Static analysis of the web UI did not reveal a web API for changing the hardware device ID. The `device_sel` item in the UI maps to hostname/device-name editing via `set_change_ssid`, not the numeric device ID.

Working hypothesis: numeric device ID `21`/`22` is a hardware/pairing-domain selector. To switch between TX units, the RX probably needs to be on the same device ID as the desired TX, or both TX units need to be paired through a mode where the RX can see multiple transmitters at once.

Helper commands:

```sh
./scripts/probe_devices.sh rx get_fixedHost
./scripts/probe_devices.sh fixed-host ip 192.168.96.169
./scripts/probe_devices.sh fixed-host ip 192.168.96.113
./scripts/probe_devices.sh fixed-host dynamic
```

### Useful Receiver Status

```text
get_moreaboutinfo:
  eth: 1
  router: ""
  usb: 2
  bt_connected: 0

get_hid_status:
  1

get_quattro_rx_configuration:
  AutoAllowRequest_ONOFF: 0
  ShareScreen_ONOFF: 0
  ThroughRouter_ONOFF: 0
  ThroughRouter_SSID: ""
  ThroughRouter_SECURITY: ""
  ThroughRouter_PSK: ""
  MultiCastMode_ONOFF: 0
  MultiCastGroupID: ""
```

The UI code for conference control builds these requests:

```text
Read:
  endpoint: cgi-bin/conference_control.cgi
  type: query_tcp_connections

Assign host:
  endpoint: cgi-bin/conference_control.cgi
  type: control
  control: control_assign_host
  ip_address: <client ip>

Change split/layout:
  endpoint: cgi-bin/conference_control.cgi
  type: control
  control: control_change
  split_count: <count>
  position: <position>
  ip_address: <client ip>

Disconnect one:
  endpoint: cgi-bin/conference_control.cgi
  type: control
  control: control_disconnect
  ip_address: <client ip>

Disconnect all:
  endpoint: cgi-bin/conference_control.cgi
  type: control
  control: control_disconnect_all
  ip_address: 192.168.168.20
```

Only `query_tcp_connections` should be treated as read-only. The `control_*` commands are write operations and have not been executed.

Direct `conference_control.cgi` probes so far:

- Encrypted POST with `type=query_tcp_connections`, `ssn=actionssecurity`: `500 Internal Server Error`.
- Plain JSON POST with `{"type":"query_tcp_connections"}`: `500 Internal Server Error`.
- Plain GET with `?type=query_tcp_connections`: `200 OK`, empty body.
- Browser-like JSON POST with encrypted `type=control`, `control=control_assign_host`, and `ip_address=192.168.96.113`: `500 Internal Server Error`, no receiver state change.

Next step: capture the real browser request from the receiver UI or reproduce the exact Vue Resource request headers/body/cookies for this endpoint.

### IR / Front-Panel Source Selection

The receiver can be switched between transmitters using IR or the physical RX buttons. The two transmitters are reported by the user as hardware device IDs `21` and `22`.

Polling session on 2026-05-31:

- `get_fixedHost` stayed `0	N/A`.
- `get_paired_tx_list` stayed on `192.168.96.169` only.
- `get_pairing_info`, `get_currentResolution`, and `get_hid_status` did not change.
- `query_tcp_connections` returned XML with two multicast control entries:
  - `224.0.201.122`, hostname `ET01_28D83585`
  - `224.0.202.122`, hostname `(null)`
- `get_all_tx_server_ver` returned only `192.168.96.169;1.13471.125,`.

This means the simple receiver web API state does not yet expose the visible IR/front-panel source switch, or the `.113` transmitter is not currently paired/visible to this RX over the management API. The next useful test is to run:

```sh
./scripts/probe_devices.sh watch-control 2 30
```

Then switch RX source between device IDs `21` and `22` while the watcher runs. If the screen changes but these fields remain unchanged, the source switch is likely implemented in firmware/hardware or on a transport path not reflected in `wifi_info_GET.cgi`.

Direct-network retest contradicted the earlier routed/session assumption: while connected directly to the KVM switch on `en4`, `watch-control` did show the source switch. At `2026-05-31T21:57:33+1000`, the receiver changed from `.169` to `.113`:

```text
get_paired_tx_list:
0;d0:c0:bf:00:db:2c;ET01_BF00DB2C;192.168.96.113;d0:c0:bf:00:db:2c;1.13471.127;arm;eth0;hdmi;1;1;ProAVTx ET01;unknown;ET01;Network Display

query_tcp_connections:
224.0.201.121 host ET01_BF00DB2C
224.0.202.121 host (null)
```

So `get_paired_tx_list` is better understood as the current active/paired TX, not a complete list of every configured TX.

### Direct Capture Findings

Direct capture files:

- [captures/direct-en4-baseline-20260531.pcap](../captures/direct-en4-baseline-20260531.pcap)
- [captures/direct-en4-source-switch-20260531.pcap](../captures/direct-en4-source-switch-20260531.pcap)

Network position:

- Mac on `en4`, IP `192.168.96.194/24`, switch port 21.
- RX `192.168.96.101`, MAC `fc:19:28:b2:47:4b`, switch port 22.
- TX `.169`, MAC `fc:19:28:d8:35:85`, switch port 23 or 24.
- TX `.113`, MAC `d0:c0:bf:00:db:2c`, switch port 23 or 24.
- Cisco SG300-28P switch `192.168.96.187`, MAC `04:da:d2:0a:5f:d6`.

Multicast stream/control mapping observed:

| TX | Stream | Control/status groups |
| --- | --- | --- |
| `192.168.96.169` | `224.0.200.122:12447` | `224.0.201.122`, `224.0.202.122` |
| `192.168.96.113` | `224.0.200.121:12446` | `224.0.201.121`, `224.0.202.121` |

The Cisco switch emits IGMPv2 group-specific queries for these multicast groups, for example:

```text
192.168.96.187 > 224.0.200.122: igmp query v2 [gaddr 224.0.200.122]
192.168.96.187 > 224.0.201.122: igmp query v2 [gaddr 224.0.201.122]
192.168.96.187 > 224.0.200.121: igmp query v2 [gaddr 224.0.200.121]
192.168.96.187 > 224.0.201.121: igmp query v2 [gaddr 224.0.201.121]
```

### Multicast-ID Switch Tests

The multicast suffix appears to derive from the TX hardware ID:

- device ID `21` likely maps to multicast suffix `121`
- device ID `22` likely maps to multicast suffix `122`

That mapping is strong, but using the multicast address as the switch command did not work through known web APIs:

- Fixed host to stream group `224.0.200.121` stored the value but did not switch source.
- Fixed host to control group `224.0.201.121` stored the value but did not switch source.
- `conference_control.cgi` `control_assign_host` to `224.0.201.121` returned empty and did not switch source.
- Hidden fixed-host mode `2`, which the UI builds as `set_fixedHost	2	<hostname>	<mac>`, failed with connection refusal for both known TX records and did not change source.

Working model: the RX source selection is probably an internal choice of hardware device ID / multicast subscription. The multicast address exposes the selected ID, but the source-switch command is not simply "set this multicast address" via `set_fixedHost` or `control_assign_host`.

### Transmitters

Transmitters `192.168.96.169` and `192.168.96.113` serve `/js/build.js`.

The older UI exposes a similar conference control component with:

- `query_tcp_connections`
- `control_assign_host`
- `control_change`
- `control_disconnect`
- `control_disconnect_all`

The transmitter `wifi_info_GET.cgi` direct calls are still unresolved. Direct URL-encoded and JSON probes returned empty replies, timeouts, or allocator errors. This may be due to exact request framing, old CGI assumptions, cookies/session state, or a brittle CGI parser.

## Captures

Saved pcap:

- [captures/rx-api-sample-20260531.pcap](../captures/rx-api-sample-20260531.pcap)

Contents:

- Four receiver API requests from `192.168.15.89` to `192.168.96.101:80`.
- All are `POST /cgi-bin/wifi_info_GET.cgi`.
- Request body is URL-encoded encrypted form data.
- Response body is encrypted base64 text plus chunk terminator.

The pcap is useful for validating the HTTP framing, not for video/USB. This host is routed to `192.168.96.0/24` via `192.168.14.1`, so it will not see TX-to-RX unicast video or USB traffic unless the network is mirrored.

## Required Capture Setup For Streaming/USB

To document video and USB transport, capture traffic directly on the KVM network path:

1. Put the capture machine on the same L2 segment/VLAN as the TX and RX.
2. Use a managed switch SPAN/mirror port for the TX and RX ports, or put a tap/inline bridge between switch and RX.
3. Capture all traffic for the paired TX/RX pair:

```sh
sudo tcpdump -i <mirror-interface> -nn -s 0 -w kvm-tx-rx.pcap \
  'host 192.168.96.169 or host 192.168.96.101 or ether host fc:19:28:d8:35:85 or ether host fc:19:28:b2:47:4b'
```

4. Produce separate captures for:
   - idle RX/TX paired and displaying video
   - no HDMI input
   - video motion change
   - keyboard press
   - mouse move
   - USB disconnect/reconnect
   - switching RX from TX `.169` to TX `.113`

Those deltas should identify stream ports, directionality, packet sizes, keepalives, and any separate USB/HID channel.
