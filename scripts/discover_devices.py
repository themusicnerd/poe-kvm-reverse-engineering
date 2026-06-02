#!/usr/bin/env python3
import argparse
import concurrent.futures
import ipaddress
import json
import urllib.error

from cms_control import call, describe


def classify(description):
    text = " ".join(
        str(description.get(key) or "")
        for key in ("device_name", "product_name", "model")
    ).lower()
    if "rx" in text or "receiver" in text:
        return "rx"
    if "tx" in text or "transmitter" in text:
        return "tx"
    return "unknown"


def probe(host, timeout):
    try:
        info = call(host, "get_device_info_proav", timeout=timeout)
        description = describe(host, info)
        description["role"] = classify(description)
        return description
    except (
        OSError,
        TimeoutError,
        urllib.error.URLError,
        json.JSONDecodeError,
        KeyError,
    ):
        return None


def main():
    parser = argparse.ArgumentParser(
        description="Discover ProAV/KVM devices by probing the CMS HTTP API."
    )
    parser.add_argument(
        "--subnet",
        default="192.168.96.0/24",
        help="IPv4 subnet to scan, for example 192.168.96.0/24",
    )
    parser.add_argument("--timeout", type=float, default=0.6)
    parser.add_argument("--workers", type=int, default=64)
    parser.add_argument(
        "--json",
        action="store_true",
        help="print full JSON instead of a compact table",
    )
    args = parser.parse_args()

    network = ipaddress.ip_network(args.subnet, strict=False)
    hosts = [str(host) for host in network.hosts()]
    devices = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        futures = {pool.submit(probe, host, args.timeout): host for host in hosts}
        for future in concurrent.futures.as_completed(futures):
            device = future.result()
            if device:
                devices.append(device)

    devices.sort(key=lambda item: ipaddress.ip_address(item["host"]))
    if args.json:
        print(json.dumps(devices, indent=2, sort_keys=True))
        return 0

    print("host            role  channel  device_name       product")
    print("--------------  ----  -------  ----------------  ----------------")
    for device in devices:
        print(
            f"{device['host']:<14}  "
            f"{device['role']:<4}  "
            f"{str(device.get('channel_id') or ''):<7}  "
            f"{str(device.get('device_name') or ''):<16}  "
            f"{device.get('product_name') or ''}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
