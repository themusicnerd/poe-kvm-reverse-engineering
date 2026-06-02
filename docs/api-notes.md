# API Notes

## HTTP Surface

Initial narrow TCP probe:

| IP | 22 | 23 | 80 | 81 | 443 | 554 | 8000 | 8080 | 8899 | 9999 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `192.168.96.169` | refused | refused | open | refused | refused | refused | refused | refused | refused | refused |
| `192.168.96.113` | refused | refused | open | refused | refused | refused | refused | refused | refused | refused |
| `192.168.96.101` | refused | refused | open | refused | open | refused | refused | refused | refused | refused |

Broader common TCP probe on 2026-05-31 found the same practical result:

- `192.168.96.169`: only TCP `80` open in the sampled set.
- `192.168.96.113`: only TCP `80` open in the sampled set.
- `192.168.96.101`: TCP `80` and `443` open in the sampled set.
- SSH `22/tcp`: refused on all three.
- Telnet `23/tcp`: refused on all three.
- RTSP `554/tcp`: refused on all three.
- SNMP `161/tcp`: refused on all three.

Sampled TCP ports: `20, 21, 22, 23, 25, 53, 67, 68, 69, 80, 81, 82, 88, 110, 111, 123, 135, 137, 138, 139, 161, 162, 389, 443, 445, 500, 515, 548, 554, 587, 631, 800, 873, 990, 993, 995, 1080, 1900, 1935, 2049, 3000, 3306, 3389, 5000, 5353, 5900, 7000, 7547, 8000, 8008, 8080, 8081, 8443, 8554, 8888, 8899, 9000, 9090, 9999, 10000, 20000, 49152`.

UDP status is not confirmed. A quick `nc -u` send test is not reliable because UDP has no connection handshake; it only proves the local host could send packets. Use protocol-specific tests before treating UDP services such as SNMP, SSDP, mDNS, or TFTP as real.

## HTTP Methods

Transmitters on `thttpd`:

- `OPTIONS /` returns `501 Not Implemented`.
- `GET /` returns the web UI.
- `POST /` also returns the web UI index page.
- CGI endpoints accept `POST`, but direct request framing is not fully solved yet.

Receiver on `lighttpd`:

- `OPTIONS /` returns `Allow: OPTIONS, GET, HEAD, POST`.
- `GET /` returns the web UI.
- `POST /` without `Content-Length` returns `411 Length Required`.
- Encrypted API calls to `POST /cgi-bin/wifi_info_GET.cgi` are confirmed working.

## Web Bundles

Transmitters:

- Server: `thttpd/2.25b 29dec2003`
- Bundle: `/js/build.js`
- Index comment: `{commit:c01bad5,update:Thu Mar 30 11:39:38 2017 +0800}`

Receiver:

- Server: `lighttpd/1.4.35`
- Bundle: `/build-16b9b7eebc86a3582424.js`
- Customization: `/customize.js`
- Index comment: `{commit:94e31b9,update:Wed Aug 25 16:22:29 2021 +0800}`

## Receiver Encrypted Requests

The receiver Vue app wraps requests with:

- Endpoint: `POST /cgi-bin/wifi_info_GET.cgi`
- Fields: `type`, `ssn`
- Cipher: AES-256-ECB with PKCS#7 padding
- Key string: `55688788177044826586258753455688`
- Default unauthenticated `ssn`: `actionssecurity`

Useful read `type` values confirmed:

| Type | Decrypted result |
| --- | --- |
| `get_config_val` | `0` |
| `get_admin_password` | `**********	0` |
| `get_systemversion` | JSON system/version object |
| `get_eth_status` | `1` |
| `get_lan_ip` | Tab-separated IP/gateway/mask/DNS-ish fields |
| `get_lanMac` | Receiver MAC |
| `get_pairing_info` | JSON pairing object |
| `get_paired_tx_list` | Semicolon-separated TX records |
| `get_fixedHost` | `0	N/A` for dynamic, or `1	<ip>` for fixed IP |
| `get_moreaboutinfo` | JSON including Ethernet, USB/HID, router, Bluetooth state |
| `get_hid_status` | `1` when HID/KVM appears active |
| `get_quattro_rx_configuration` | JSON receiver mode config |
| `query_tcp_connections` | XML connection list; currently shows conference-control multicast entries |
| `get_all_tx_server_ver` | Comma-separated TX version list; currently only `192.168.96.169;1.13471.125,` |
| `get_rxmodifiedPairedFile` | `0` |

Useful write/control `type` values confirmed:

| Type | Effect |
| --- | --- |
| `set_fixedHost	0	N/A	` | Sets receiver Fixed Host mode back to dynamic |
| `set_fixedHost	1	<ip>	` | Sets receiver Fixed Host mode to a fixed IP |

EngineerMode / Developer Options after enabling receiver Debug Mode:

| Type | Current result |
| --- | --- |
| `get_debug_enable` | `1` |
| `get_debug_enable_ssh` | `1` |
| `get_debug_ota_ignore_version` | `0` |
| `get_debug_auto_mirror_enable` | `0` |
| `get_debug_auto_reboot_enable` | `0` |
| `get_debug_over_ip_enable` | `1` |
| `get_debug_hdmi_pairing` | `999`, hidden in UI |
| `get_debug_message` | `0` |
| `get_cms_enable` | `1` |
| `get_wifi_qrcode_enable` | `1` |
| `get_total_ezremote_session_enable` | `0` |
| `get_sketch_enable` | `0` |

The receiver UI maps those toggles to write types shaped as `set_<name>	0|1`, for example `set_debug_over_ip_enable	1`. These are not yet tested except `set_debug_enable	1`, which the user enabled through the browser.

The Developer Options page also exposes `cgi-bin/get_logfile.cgi`, which returns a gzip tarball after `get_debug_message`.

After the user enabled Debug Over IP, `get_debug_over_ip_enable` read back as `1`, but no new sampled TCP service appeared. A passive packet capture without polling showed only ARP, so the setting does not immediately emit an IP stream on the observed LAN.

After enabling SSH with `set_debug_enable_ssh	1`, the write returned decrypted result `0` and `get_debug_enable_ssh` read back as `1`. Port `22/tcp` stayed refused, as did alternate debug ports `2222`, `8022`, `2323`, `2022`, and `10022`. This likely needs reboot or the firmware lacks an enabled SSH daemon despite the flag.

The receiver also has many additional candidate `type` values in the bundle, including:

- `get_currentResolution`
- `get_pairing_info`
- `get_paired_tx_list`
- `get_resolutionList`
- `get_RX_wifi_ch_state`
- `get_TX_wifi_signal_strength`
- `get_systemconfig_changed`
- `get_wifi_channel`
- `set_systemconfig_changed`
- `set_hdmi_on`

Write-style or potentially disruptive values should not be run until their arguments and side effects are understood.

## ProAV CMS JSON-RPC API

The vendor CMS Tool for ProAV revealed a second API used by both receivers and transmitters:

```text
POST /cgi-bin/proav.cgi
Content-Type: multipart/form-data
field: data={"jsonrpc":"2.0","method":"...","params":{},"id":1}
```

The CMS app also contains AES helpers with key `25954788177044826586258753460570`, but the live devices accepted plain JSON-RPC in the `data` form field.

Confirmed read methods:

| Method | Notes |
| --- | --- |
| `get_device_info_proav` | Returns device name, model, firmware, MAC/IP, current `channel_id`, and capability flags. Works on RX and both TXs. |
| `get_device_status` | Returns `{"result":"online"}` on the RX. |

Confirmed control methods:

| Method | Params | Result |
| --- | --- | --- |
| `set_channel_id` | `{"pswd":"","channel_id":21}` | RX switched to TX `.113`, channel 21. |
| `set_channel_id` | `{"pswd":"","channel_id":22}` | RX switched to TX `.169`, channel 22. |

Useful command examples:

```sh
scripts/cms_control.py --host 192.168.96.101 info
scripts/cms_control.py --host 192.168.96.101 describe
scripts/cms_control.py --host 192.168.96.101 set-channel 21
scripts/cms_control.py --host 192.168.96.101 set-channel 22
```

The RX reports `set_channel_id` capability with range `[0,255]`. The TXs also report this capability, but source switching should be applied to the RX.

Device channel mapping confirmed on 2026-05-31:

| Device | IP | CMS `channel_id` | Multicast suffix |
| --- | --- | --- | --- |
| RX | `192.168.96.101` | `21` or `22`, depending selected source | `121` or `122` |
| TX | `192.168.96.113` | `21` | `121` |
| TX | `192.168.96.169` | `22` | `122` |

CMS methods found in the app bundle include:

- `auth`
- `logout`
- `get_device_info_proav`
- `get_device_status`
- `set_channel_id`
- `set_assigned_name`
- `set_display_mode`
- `set_hdmi_video`
- `set_transfer_edid`
- `modify_usr_password`
- `reboot`
- `reset`
- `OtaDownload`
- `OtaDownloadByUrl`
- `conference_query_connections`
- `conference_control_change`
- `conference_control_disconnect`
- `conference_control_disconnect_all`

Some methods require `pswd` and may be disruptive.

### TX Configuration Surface

Both transmitters respond to `get_device_info_proav` and report these writable capabilities:

| Capability | `.169` TX | `.113` TX | Notes |
| --- | --- | --- | --- |
| `set_channel_id` | enabled | enabled | Likely changes the TX hardware/channel ID; do not run casually because it can move the TX out of the known map. |
| `set_assigned_name` | enabled | enabled | Renames the unit in CMS/device lists. CMS app uses params `{"pswd":"","assigned_name":"<name>"}`. |
| `set_auto_dhcp_service` | enabled | enabled | DHCP/static network config control. |
| `set_hdmi_video` | enabled | enabled | HDMI/video enable toggle. |
| `OtaDownload` / `OtaDownloadByUrl` | enabled | enabled | Firmware update path. |

The current TX IDs are:

- `192.168.96.113`: `channel_id` `21`, multicast `224.0.200.121:12446`.
- `192.168.96.169`: `channel_id` `22`, multicast `224.0.200.122:12447`.

## Preview / AirView / iKVM Findings

There are two separate preview/control surfaces:

1. **iKVM multicast stream**, from the bundled `com.winnerwave.iKVM` app:
   - launch URL shape: `proav://ip=<device-ip>&group=<channel>`
   - receive stream: `224.0.200.(100+channel)` on UDP port `12425+channel`
   - KVM HID send: `224.0.202.(100+channel)` on UDP port `12425+channel+512`
   - video payload is H.264 chunks consumed by `jmuxer`; audio is PCM handled separately.
2. **AirView JPEG snapshot**, from the RX web bundle:
   - config: encrypted `wifi_info_GET.cgi` type `get_airview` / `set_airview\t0|1\t<refresh-ms>`
   - start/stop: CMS JSON-RPC `start_airview` / `stop_airview`, or encrypted types with the same names.
   - snapshot endpoint: `GET /cgi-bin/get_snapshotbinary.cgi?r=<random>&ssn=<AES(passcode)>`
   - passcode read: encrypted type `get_passcode`; current value resolves to `0000`.
   - reboot: the RX web bundle's AirView save path only writes `set_airview` and closes the popup. Unlike other developer settings such as Total EZremote Session Enable, it does not call the UI's `reboot_ok()` flow.

Snapshot testing on 2026-05-31:

- With AirView disabled, `get_snapshotbinary.cgi` returned an empty `200` or `500`.
- After `set_airview\t1\t5000` and `start_airview`, the endpoint still did not return a JPEG in direct curl tests; one response returned a firmware log line and another produced a transient web-server refusal.
- AirView was restored to disabled with `set_airview\t0\t5000`.

Current interpretation: the RX has a JPEG snapshot feature, but direct access likely depends on the full AirView page/session timing or a producer process that is not started by the minimal calls we tried. The iKVM multicast stream is currently the more concrete preview path.

The current answer to "does AirView JPEG need a reboot?" is **probably no**. The UI treats it as a runtime setting, and the earlier test was able to change `get_airview` from `0	5000` to `1	5000` and back without rebooting. The snapshot endpoint still needs more work before it is usable.

## Network Discovery

No mDNS, SSDP, or obvious vendor UDP discovery protocol has been confirmed yet. The CMS app has a `set_device_refresh` call and an internal device list, but static analysis has not exposed a standalone broadcast discovery packet we can reproduce.

The reliable discovery method for Companion, Q-SYS, and a backend webapp is to scan the selected subnet for the CMS JSON-RPC endpoint and call `get_device_info_proav`. This is read-only and returns enough to classify RX/TX devices, IP, MAC, name, product, firmware, channel ID, and multicast mapping. Use:

```sh
scripts/discover_devices.py --subnet 192.168.96.0/24
```

On 2026-05-31 this found:

```text
192.168.96.113  tx  channel 21  ET01_BF00DB2C  ProAVTx ET01
192.168.96.169  tx  channel 22  ET01_28D83585  ProAVTx ET01
```

The receiver `192.168.96.101` was host-down from the Mac during that particular discovery pass, so it did not appear in the scan.

## RS232 / UART Control

The hardware and product material indicate UART/RS232 support, and the RX debug logs show:

- serial console on `ttyS0` at `115200`
- a second 16550 UART at `ttyS1`
- `soft_uart` opening at `4800` baud

That confirms serial hardware exists, but no Ethernet API for arbitrary RS232 injection has been identified yet. Static searches of the CMS/iKVM/web bundles have not found a clear `send_serial`, `send_uart`, or `send_rs232` JSON-RPC method. Current working assumption: RS232 may be transported transparently between paired extender units, not exposed as a general IP serial socket. To prove otherwise, capture traffic while sending real RS232 through the physical ports, or inspect more firmware-side process strings when shell/debug access is available.

## Receiver Source-Control Observations

The user reports the two transmitters are configured as device IDs `21` and `22`. The receiver can be switched with the IR remote or physical buttons.

Receiver polling on 2026-05-31 while watching `get_fixedHost`, `get_paired_tx_list`, `get_pairing_info`, `get_currentResolution`, and `get_hid_status` showed no web-visible state change. A second watcher was added for the more control-looking fields:

```sh
./scripts/probe_devices.sh watch-control 2 30
```

Current stable control-state snapshot:

```text
get_fixedHost: 0	N/A
get_paired_tx_list: 0;fc:19:28:d8:35:85;ET01_28D83585;192.168.96.169;fc:19:28:d8:35:85;1.13471.133;arm;eth0;hdmi;1;1;ProAVTx ET01;unknown;ET01;Network Display
get_all_tx_server_ver: 192.168.96.169;1.13471.125,
query_tcp_connections: XML with 224.0.201.122 host ET01_28D83585 and 224.0.202.122 host (null)
```

Working hypothesis: `224.0.201.122` and `224.0.202.122` may correspond to the two hardware device-ID groups or adjacent control channels, but only `.169` is currently resolved to a real TX by the receiver web API. The `.113` transmitter remains reachable over HTTP but is not listed by receiver pairing/version APIs.

Direct network update: after connecting the Mac directly to the KVM switch on `en4` (`192.168.96.194/24`), pressing the RX/IR source switch did make these fields change. The earlier routed tests were missing the active source state because the RX was only on `.169` at that time.

Observed active-source mapping:

| Active TX | MAC | Hostname | Stream multicast | Conference/control multicast |
| --- | --- | --- | --- | --- |
| `192.168.96.169` | `fc:19:28:d8:35:85` | `ET01_28D83585` | `224.0.200.122:12447` | `224.0.201.122`, `224.0.202.122` |
| `192.168.96.113` | `d0:c0:bf:00:db:2c` | `ET01_BF00DB2C` | `224.0.200.121:12446` | `224.0.201.121`, `224.0.202.121` |

The multicast suffix appears to track the hardware device ID group: `.121` for one TX and `.122` for the other. The user reports the front-panel IDs are `21` and `22`, so this likely corresponds to ID `21` -> multicast suffix `121`, ID `22` -> multicast suffix `122`. Confirm which IP is physically set to `21` versus `22` before relying on that mapping.

`set_fixedHost` remains only partially useful. It sets `get_fixedHost` to `1	<ip>` and returns success, but in direct tests it did not reliably change the receiver active-source API state from `.169` to `.113`. Restoring dynamic mode with `set_fixedHost	0	N/A	` works.

Additional switch-control tests:

- `set_fixedHost	1	224.0.200.121	`: stored as fixed-host value, but active TX stayed `.169` / `.122`.
- `set_fixedHost	1	224.0.201.121	`: stored as fixed-host value, but active TX stayed `.169` / `.122`.
- `conference_control.cgi` `control_assign_host` with `ip_address=224.0.201.121`: returned an empty response and did not change active TX.
- Hidden fixed-host device mode, matching the receiver UI shape, was attempted:
  - `set_fixedHost	2	ET01_BF00DB2C	d0:c0:bf:00:db:2c`
  - `set_fixedHost	2	ET01_28D83585	fc:19:28:d8:35:85`
  - Both attempts failed the HTTP request with a transient connection refusal and left active TX unchanged.

Conclusion so far: the last two/three digits of the multicast groups identify the selected hardware device ID, but setting those multicast addresses through the known web API paths is not itself the source-switch command.

Update: the source switch command is the CMS JSON-RPC method `set_channel_id` on `/cgi-bin/proav.cgi`.

## Transmitter Open Item

The older transmitter bundle uses plain `POST /cgi-bin/wifi_info_GET.cgi` through Vue Resource and references useful `type` values such as:

- `read_total_resource`
- `get_lanIp_addr`
- `get_lanMac`
- `get_wfintf_info	JSON`
- `get_ethernet_ability`
- `query_tcp_connections`
- `compare_psk_modfiy`
- `login_user_password	admin	<password>	`

Direct probes with URL-encoded and JSON bodies returned empty responses or CGI errors such as:

```text
*** Error in `wifi_info_GET.cgi': munmap_chunk(): invalid pointer
```

That suggests the transmitter endpoint is sensitive to exact request framing, headers, cookies, or UI flow. The saved UI bundle in `discovery/raw/` is the next source of truth.

## Online References

Public pages for the PWAY/PWAY DT241M family consistently describe it as an H.264 HDMI/KVM-over-IP extender supporting TCP/IP, one-to-many or many-to-many use through PoE switches, USB KVM, IR, and RS232. The pages found so far are mostly reseller/manual pages, not protocol documentation.

Useful references:

- Manuals Plus: `PWAY KVM HDMI over IP Extender User Manual`
- Braumers and TDSD product pages for `PWAY DT241M`, `DT241M-TX`, and `DT241M-RX`
- 4PDA Actions/EZCast teardown thread. Not this exact PWAY unit, but relevant because it documents the same Actions Micro / EZCast-style CGI family, including `wifi_info_GET.cgi`, `conference_control.cgi`, `get_my_ip.cgi`, `get_my_mac.cgi`, `windir.cgi`, and `thttpd/2.25b`.
