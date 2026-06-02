# Streaming And USB Protocol Notes

## Current Confidence

Video and USB/KVM transport is only partially documented. The local web UI proves the devices are Actions Micro / EZCast-derived and product pages describe H.264 over TCP/IP with USB KVM, IR, and RS232.

## Confirmed Negative Findings

From TCP probes:

- No RTSP listener on `554/tcp`.
- No SSH or telnet.
- No obvious high-level stream listener on sampled ports such as `1935`, `5000`, `7000`, `8000`, `8080`, `8554`, `8888`, `9000`, `10000`, or `20000`.
- Receiver management is HTTP/HTTPS, but video/USB does not appear to be exposed as a normal HTTP stream from the sampled ports.

## Working Hypotheses

### Video

Confirmed from the extracted `com.winnerwave.iKVM` app:

- Video/audio receive multicast group: `224.0.200.(100+channel)`.
- Video/audio receive UDP port: `12425+channel`.
- Channel `21` maps to `224.0.200.121:12446`.
- Channel `22` maps to `224.0.200.122:12447`.
- The app binds a UDP socket, joins the multicast group, strips a 16-byte packet header, and feeds video payloads to `jmuxer` as raw H.264.
- Packet byte `1` is the media type. Type `5` is audio; other types are handled as video.
- Packet byte `3` is a marker. Video packets with marker `1` complete the current video payload; non-`1` packets are concatenated until a marker `1` packet arrives.
- Audio is PCM, handled separately by `pcm-player` as 16-bit stereo at 48 kHz.
- FFplay can receive at least some streams directly as raw H.264 over multicast UDP, even without stripping the 16-byte header first. The vendor-app unpacking path remains useful for cleaner startup and future app-native playback.
- A high-motion capture measured approximately `8.5 Mbps` on wire for one transmitter. A four-stream preview should typically sit in the tens of Mbps on wired Ethernet.

Unknown:

- Whether IR/RS232 shares a side channel with video control.
- Whether direct FFplay playback is reliable in all modes, or whether browser `MediaSource`/`jmuxer` timing is required for production-quality playback.

### USB/KVM

Likely:

- HID/KVM events are encapsulated in a proprietary side channel between RX and TX.
- USB does not appear as a standard network USB protocol from the web UI or sampled open ports.

Unknown:

- Whether keyboard is supported by a separate path. The extracted iKVM app currently shows mouse event handlers only.
- Whether full USB 2.0 is tunneled or only HID reports are transported.
- Whether the channel is encrypted, compressed, or authenticated.

## HID and USB Device Support

The receiver About page reports `USB Device : HID`, and the extracted iKVM app sends KVM input with the method `common.send_hid_raw` to multicast `224.0.202.(100+channel)` on port `12425+channel+512`.

The visible iKVM code installs browser handlers for mouse movement, mouse buttons, wheel, enter, and leave. It builds an 8-byte HID raw report:

```text
method: common.send_hid_raw
params: { KVM: true, hidrec_id: 1, size: 8, raw: [...] }
```

No keyboard event handler or keyboard hotkey source-switch path has been identified in the extracted iKVM app. Source switching is currently controlled by CMS `set_channel_id`, not by HID.

The RX USB dump from 2026-05-31 showed a Logitech receiver (`046d:c52b`) and a HID report descriptor with mouse, consumer/media, system-control, and vendor-page reports. It did not show evidence of a generic USB-over-IP tunnel for arbitrary USB classes.

Current working assumption: the product supports HID-class KVM devices only, or at least HID is the only class we have evidence for. Non-HID devices such as mass storage, cameras, audio interfaces, or generic USB serial adapters should be treated as unsupported until proven otherwise. A USB touch screen may present as HID digitizer/multitouch, but it is still a more complex HID device than a keyboard/mouse and may trigger firmware bugs.

## Receiver State Relevant To Streaming

Confirmed values from receiver API:

```text
get_currentResolution -> 1920x1080_60P
get_pairing_info:
  ThroughRouterMode: false
  MultiCastMode: false
  hostname: ER02_28B2474B
  ip: 192.168.96.101
get_paired_tx_list:
  TX MAC: fc:19:28:d8:35:85
  TX host: ET01_28D83585
  TX IP: 192.168.96.169
  TX firmware: 1.13471.133
  TX model: ProAVTx ET01
```

Note: one later `get_paired_tx_list` call briefly reported the TX IP as `169.254.203.217`, then subsequent calls again reported `192.168.96.169`. Treat TX IP reporting as stateful/unstable until we capture the real pairing traffic.

## Packet Capture Checklist

Capture scenarios:

| Scenario | Purpose |
| --- | --- |
| Idle, video showing | Baseline stream and keepalive ports |
| HDMI cable unplugged at TX | Identify video loss/control messages |
| Motion-heavy video | Separate video packets by size/rate changes |
| Keyboard single key press | Identify HID packet timing and size |
| Mouse movement | Identify mouse HID packet timing and rate |
| USB cable unplugged at TX | Identify USB link state messages |
| Switch RX from TX `.169` to TX `.113` | Identify control command and stream endpoint change |

Analysis steps after capture:

1. List conversations and byte rates:

```sh
tshark -r kvm-tx-rx.pcap -q -z conv,tcp -z conv,udp
```

2. List non-HTTP high-volume flows:

```sh
tshark -r kvm-tx-rx.pcap -T fields -e ip.src -e ip.dst -e tcp.srcport -e tcp.dstport -e udp.srcport -e udp.dstport -e frame.len |
  sort | uniq -c | sort -nr | head
```

3. Compare captures with and without motion/USB input. Protocol candidates should change in packet rate or payload length only during the relevant stimulus.

4. Try Wireshark decoders on candidate UDP flows:
   - RTP
   - MPEG-TS
   - H.264 payload

5. If a TCP stream carries video, export the stream and search for H.264 Annex B start codes:

```sh
xxd stream.bin | grep '0000 0001'
```

## Current Conclusion

Management/control is web-CGI based. The iKVM preview stream is proprietary-framed UDP multicast carrying raw H.264 video and PCM audio. It is not RTSP/RTP/MPEG-TS. FFplay can receive the H.264 multicast directly in testing, while the extracted iKVM app shows the cleaner receiver path: strip the 16-byte header, reassemble video payloads, and feed H.264 to `jmuxer`.
