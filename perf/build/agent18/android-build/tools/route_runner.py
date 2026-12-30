"""M18: run an M17/Agent 3 input route (kit3 route-v3.txt syntax) against the headless Android build.

The phone game log is mirrored into <run-dir>/game.log (adb shell tail -F), so M17's prompt_sidecar.py can follow
it unchanged. The pad state goes to the Android nop-pad listener (patch 26, 127.0.0.1:9192 on the phone) through
`adb forward tcp:<vpad-port> tcp:9192`. Steps are logged to <run-dir>/input.csv (line, t_s, wall, cmd, args, result).

Supported commands (same semantics as vpadhost.cs): wait_first_frame [s] (first 'Headless swap #1' line),
wait_log "regex" [s] (a line after the previous wait_log match), sleep S, press BTN[+BTN] [count hold_ms gap_ms],
hold BTN MS, stick L|R X Y MS, trigger L|R V MS, mark LABEL, stop. wait_perf_rows/wait_scene/wait_change -> n/a.
"""
import argparse
import csv
import datetime
import os
import re
import shlex
import socket
import subprocess
import sys
import threading
import time

BTN = {"A": 0x1000, "B": 0x2000, "X": 0x4000, "Y": 0x8000, "START": 0x0010, "BACK": 0x0020, "UP": 0x0001,
       "DOWN": 0x0002, "LEFT": 0x0004, "RIGHT": 0x0008, "LB": 0x0100, "RB": 0x0200, "LS": 0x0040, "RS": 0x0080,
       "GUIDE": 0x0400}


class LogMirror:
    """adb shell tail -F <phone log> -> local game.log; keeps the lines in memory for wait_log."""

    def __init__(self, adb, serial, phone_log, local_path):
        self.lines = []
        self.lock = threading.Lock()
        self.out = open(local_path, "ab", buffering=0)
        self.proc = subprocess.Popen([adb, "-s", serial, "shell", "tail -n +1 -F %s 2>/dev/null" % phone_log],
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        for raw in self.proc.stdout:
            raw = raw.replace(b"\r\n", b"\n")
            self.out.write(raw)
            with self.lock:
                self.lines.append(raw.decode("utf-8", "replace").rstrip("\n"))

    def count(self):
        with self.lock:
            return len(self.lines)

    def find(self, rx, start):
        with self.lock:
            n = len(self.lines)
            for i in range(start, n):
                if rx.search(self.lines[i]):
                    return i
        return None

    def stop(self):
        try:
            self.proc.kill()
        except OSError:
            pass


class Pad:
    def __init__(self, port):
        self.port = port
        self.sock = None
        self.st = [0, 0, 0, 0, 0, 0, 0]  # buttons lt rt lx ly rx ry

    def connect(self):
        self.sock = socket.create_connection(("127.0.0.1", self.port), timeout=5)

    def send(self):
        try:
            self.sock.sendall(("%d %d %d %d %d %d %d\n" % tuple(self.st)).encode())
        except OSError as e:
            print("pad send failed: %s" % e, flush=True)

    def buttons(self, m):
        self.st[0] = m
        self.send()


def mask(spec):
    m = 0
    for b in spec.upper().split("+"):
        m |= BTN[b]
    return m


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-dir", required=True)
    ap.add_argument("--route", required=True)
    ap.add_argument("--adb", required=True)
    ap.add_argument("--serial", default="7c2c1cc8")
    ap.add_argument("--phone-log", required=True)
    ap.add_argument("--vpad-port", type=int, default=19192)
    ap.add_argument("--seconds", type=float, default=1800)
    # slow phone (~4-7 fps): longer holds and scaled sleeps/timeouts so presses land on a polled frame
    ap.add_argument("--hold-ms", type=int, default=200, help="minimum press/hold/stick/trigger duration")
    ap.add_argument("--time-scale", type=float, default=1.0, help="multiplier for sleep, press gaps and wait_log timeouts")
    a = ap.parse_args()

    t0 = time.time()
    t_end = t0 + a.seconds
    log = LogMirror(a.adb, a.serial, a.phone_log, os.path.join(a.run_dir, "game.log"))
    ic = open(os.path.join(a.run_dir, "input.csv"), "w", newline="", encoding="utf-8")
    w = csv.writer(ic)
    w.writerow(["line", "t_s", "wall", "cmd", "args", "result"])

    def row(line, cmd, args, result):
        wall = datetime.datetime.now().strftime("%H:%M:%S.%f")[:-3]
        w.writerow([line, "%.2f" % (time.time() - t0), wall, cmd, " ".join(args), result])
        ic.flush()
        if cmd in ("mark", "wait_log", "wait_first_frame", "connect-pad") or result != "ok":
            print("%s +%4.0fs L%s %s %s -> %s" % (wall, time.time() - t0, line, cmd, " ".join(args), result),
                  flush=True)

    def wait_for(fn, timeout):
        end = min(time.time() + timeout, t_end)
        while time.time() < end:
            r = fn()
            if r is not None:
                return r
            time.sleep(0.25)
        return None

    def sleep(s):
        time.sleep(max(0.0, min(s, t_end - time.time())))

    # pad: connect once the game's listener is up
    rx_listen = re.compile(r"Vpad listener active")
    if wait_for(lambda: log.find(rx_listen, 0), 300) is None:
        row(0, "connect-pad", [], "TIMEOUT (no 'Vpad listener active' line)")
        return 1
    pad = Pad(a.vpad_port)
    for _ in range(20):
        try:
            pad.connect()
            break
        except OSError:
            time.sleep(0.5)
    if pad.sock is None:
        row(0, "connect-pad", [], "FAILED")
        return 1
    pad.send()
    rx_conn = re.compile(r"Vpad: client connected")
    ok = wait_for(lambda: log.find(rx_conn, 0), 15) is not None
    row(0, "connect-pad", [str(a.vpad_port)], "ok" if ok else "no 'client connected' line")

    last_match = 0
    steps = []
    with open(a.route, encoding="utf-8") as f:
        for n, text in enumerate(f, 1):
            text = text.split("#", 1)[0].strip() if "\"" not in text else text.strip()
            if "\"" in text:
                # keep '#' inside quotes; drop a trailing comment
                parts = shlex.split(text, comments=True, posix=True)
            else:
                parts = text.split()
            if parts:
                steps.append((n, parts[0], parts[1:]))

    for n, cmd, args in steps:
        if time.time() >= t_end:
            row(n, cmd, args, "skipped (time limit)")
            break
        res = "ok"
        if cmd == "wait_first_frame":
            rx = re.compile(r"Headless swap #1 ")
            i = wait_for(lambda: log.find(rx, 0), float(args[0]) if args else 240)
            res = "ok" if i is not None else "TIMEOUT"
        elif cmd == "wait_log":
            rx = re.compile(args[0])
            i = wait_for(lambda: log.find(rx, last_match), a.time_scale * (float(args[1]) if len(args) > 1 else 60))
            if i is None:
                res = "TIMEOUT"
            else:
                last_match = i + 1
                res = "ok: " + log.lines[i][:160]
        elif cmd in ("wait_perf_rows", "wait_scene", "wait_change"):
            res = "n/a: no perf.csv on Android"
        elif cmd == "sleep":
            sleep(a.time_scale * float(args[0]))
        elif cmd == "press":
            m = mask(args[0])
            count = int(args[1]) if len(args) > 1 else 1
            hold = max(a.hold_ms, int(args[2]) if len(args) > 2 else 200)
            gap = a.time_scale * (int(args[3]) if len(args) > 3 else 600)
            for k in range(count):
                pad.buttons(m)
                sleep(hold / 1000.0)
                pad.buttons(0)
                if k + 1 < count:
                    sleep(gap / 1000.0)
            sleep(gap / 1000.0)
        elif cmd == "hold":
            pad.buttons(mask(args[0]))
            sleep(max(a.hold_ms, int(args[1])) / 1000.0)
            pad.buttons(0)
        elif cmd == "stick":
            o = 3 if args[0].upper() == "L" else 5
            pad.st[o], pad.st[o + 1] = int(args[1]), int(args[2])
            pad.send()
            sleep(max(a.hold_ms, int(args[3])) / 1000.0)
            pad.st[o], pad.st[o + 1] = 0, 0
            pad.send()
        elif cmd == "trigger":
            o = 1 if args[0].upper() == "L" else 2
            pad.st[o] = int(args[1])
            pad.send()
            sleep(max(a.hold_ms, int(args[2])) / 1000.0)
            pad.st[o] = 0
            pad.send()
        elif cmd == "mark":
            res = "mark"
        elif cmd == "connect":
            res = "ignored (slot 0 only)"
        elif cmd == "stop":
            row(n, cmd, args, "stop")
            break
        else:
            res = "unknown command"
        row(n, cmd, args, res)

    row(0, "route-end", [], "ok")
    # release the pad so tools\vpad_press.py can connect (the listener serves one client at a time)
    try:
        pad.sock.close()
    except OSError:
        pass
    # keep mirroring the log until the time limit (the boot stage ends the game)
    while time.time() < t_end:
        time.sleep(1)
    log.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
