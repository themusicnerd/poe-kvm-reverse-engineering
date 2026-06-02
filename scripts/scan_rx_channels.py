#!/usr/bin/env python3
import argparse
import json
import time

from cms_control import call, describe


def main():
    parser = argparse.ArgumentParser(description="Scan RX channel IDs safely.")
    parser.add_argument("--host", default="192.168.96.101")
    parser.add_argument("--password", default="")
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--end", type=int, default=99)
    parser.add_argument("--delay", type=float, default=0.8)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    initial = call(args.host, "get_device_info_proav")
    initial_channel = initial.get("result", {}).get("channel_id")
    rows = []

    try:
        for channel in range(args.start, args.end + 1):
            if not args.dry_run:
                call(
                    args.host,
                    "set_channel_id",
                    {"pswd": args.password, "channel_id": channel},
                )
                time.sleep(args.delay)
            info = call(args.host, "get_device_info_proav")
            rows.append(describe(args.host, info))
            print(json.dumps(rows[-1], sort_keys=True), flush=True)
    finally:
        if initial_channel is not None and not args.dry_run:
            call(
                args.host,
                "set_channel_id",
                {"pswd": args.password, "channel_id": initial_channel},
            )

    print(json.dumps({"initial_channel": initial_channel, "results": rows}, indent=2))


if __name__ == "__main__":
    raise SystemExit(main())
