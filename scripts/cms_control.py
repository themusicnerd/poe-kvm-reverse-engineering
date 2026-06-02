#!/usr/bin/env python3
import argparse
import json
import sys
import urllib.error
import urllib.request
import uuid


def multipart_body(fields):
    boundary = "----poekvm-" + uuid.uuid4().hex
    chunks = []
    for name, value in fields.items():
        chunks.append(f"--{boundary}\r\n".encode())
        chunks.append(
            f'Content-Disposition: form-data; name="{name}"\r\n\r\n'.encode()
        )
        chunks.append(str(value).encode())
        chunks.append(b"\r\n")
    chunks.append(f"--{boundary}--\r\n".encode())
    return boundary, b"".join(chunks)


def call(host, method, params=None, request_id=1, timeout=5):
    payload = {
        "jsonrpc": "2.0",
        "method": method,
        "params": params or {},
        "id": request_id,
    }
    boundary, body = multipart_body({"data": json.dumps(payload, separators=(",", ":"))})
    req = urllib.request.Request(
        f"http://{host}/cgi-bin/proav.cgi",
        data=body,
        headers={
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "User-Agent": "POEKVMCONTROL/0.1",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def multicast_for_channel(channel):
    group = 100 + int(channel)
    return {
        "channel_id": int(channel),
        "stream_ip": f"224.0.200.{group}",
        "stream_port": 12425 + int(channel),
        "conference_control_ip": f"224.0.201.{group}",
        "kvm_control_ip": f"224.0.202.{group}",
        "kvm_control_port": 12425 + int(channel) + (2 * 256),
    }


def describe(host, info):
    result = info.get("result", {})
    channel = result.get("channel_id")
    description = {
        "host": host,
        "device_name": result.get("dev_name"),
        "product_name": result.get("product_name"),
        "model": result.get("model"),
        "version": result.get("version"),
        "ip": result.get("lan_ip_addr"),
        "mac": result.get("lan_mac_addr"),
        "channel_id": channel,
        "resolution": result.get("resolution"),
        "hdmi": result.get("hdmi"),
        "hdmi_video": result.get("hdmi_video"),
        "capability": result.get("capability", {}),
    }
    if channel is not None:
        description["multicast"] = multicast_for_channel(channel)
    return description


def main():
    parser = argparse.ArgumentParser(description="Call the ProAV CMS JSON-RPC API.")
    parser.add_argument("--host", default="192.168.96.101", help="target RX/TX IP")
    parser.add_argument("--password", default="", help="device admin password if set")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("info")
    sub.add_parser("describe")
    sub.add_parser("status")

    set_channel = sub.add_parser("set-channel")
    set_channel.add_argument("channel", type=int)

    raw = sub.add_parser("raw")
    raw.add_argument("method")
    raw.add_argument("params", nargs="?", default="{}")

    args = parser.parse_args()
    try:
        if args.command == "info":
            result = call(args.host, "get_device_info_proav")
        elif args.command == "describe":
            result = describe(args.host, call(args.host, "get_device_info_proav"))
        elif args.command == "status":
            result = call(args.host, "get_device_status")
        elif args.command == "set-channel":
            result = call(
                args.host,
                "set_channel_id",
                {"pswd": args.password, "channel_id": args.channel},
            )
        else:
            result = call(args.host, args.method, json.loads(args.params))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
