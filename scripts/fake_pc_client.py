#!/usr/bin/env python3
"""Stand-in for the WO Mic Windows client, for end-to-end checks without a PC.

Connects to the phone's control port, runs the e/f/g handshake, then counts the
Opus datagrams arriving on the media port and prints a summary.

    python3 scripts/fake_pc_client.py <phone-ip> [--seconds 5] [--control 1488] [--media 49152] [--dump out.opus]
"""
import argparse
import socket
import struct
import sys
import time


def send(sock: socket.socket, tag: int, payload: bytes) -> None:
    sock.sendall(bytes([tag]) + struct.pack(">I", len(payload)) + payload)


def recv_exact(sock: socket.socket, count: int) -> bytes:
    data = b""
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise ConnectionError("control connection closed")
        data += chunk
    return data


def read_reply(sock: socket.socket, tag: int) -> bytes:
    header = recv_exact(sock, 5)
    if header[0] != tag:
        raise ValueError(f"expected tag 0x{tag:02x}, got 0x{header[0]:02x}")
    (length,) = struct.unpack(">I", header[1:5])
    return recv_exact(sock, length)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("host")
    parser.add_argument("--control", type=int, default=1488)
    parser.add_argument("--media", type=int, default=49152)
    parser.add_argument("--seconds", type=float, default=5)
    parser.add_argument("--dialect", choices=["port", "transport"], default="port",
                        help="what the stock client puts in the configure payload")
    parser.add_argument("--dump", help="write raw Opus packets (length-prefixed) here")
    args = parser.parse_args()

    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.bind(("0.0.0.0", args.media))
    udp.settimeout(1.0)

    control = socket.create_connection((args.host, args.control), timeout=5)
    send(control, 0x65, bytes([4, 4, 6, 2, 0, 0]))
    hello = read_reply(control, 0x65)
    print(f"connect reply: status={hello[0]} framing={hello[1]}")
    if args.dialect == "port":
        configure = bytes([2, 2, 0, 0]) + struct.pack(">H", args.media)
    else:
        configure = bytes([2, 2]) + struct.pack(">I", 3)
    send(control, 0x66, configure)
    print(f"configure reply: status={read_reply(control, 0x66)[0]}")
    send(control, 0x67, b"")
    print(f"start reply: status={read_reply(control, 0x67)[0]}")

    dump = open(args.dump, "wb") if args.dump else None
    packets = payload_bytes = bad = 0
    first_seq = last_seq = None
    deadline = time.monotonic() + args.seconds
    while time.monotonic() < deadline:
        try:
            datagram, _ = udp.recvfrom(4096)
        except socket.timeout:
            continue
        if len(datagram) < 11 or datagram[0] != 4:
            bad += 1
            continue
        (length, seq, timestamp) = struct.unpack(">HHI", datagram[2:10])
        payload = datagram[11:]
        if length != 7 + len(payload):
            bad += 1
            continue
        if first_seq is None:
            first_seq = seq
        last_seq = seq
        packets += 1
        payload_bytes += len(payload)
        if dump:
            dump.write(struct.pack(">H", len(payload)) + payload)
    if dump:
        dump.close()
    send(control, 0x69, b"")
    control.close()
    expected = (last_seq - first_seq + 1) & 0xFFFF if first_seq is not None else 0
    print(f"received {packets} frames ({payload_bytes} bytes Opus, {packets * 0.02:.1f} s audio), "
          f"bad={bad}, lost={expected - packets}")
    return 0 if packets > 0 else 1


if __name__ == "__main__":
    sys.exit(main())
