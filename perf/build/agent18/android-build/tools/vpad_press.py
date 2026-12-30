# M18: one-off vpad presses over the forwarded port (patch 26 listener), e.g. to get past a looping intro.
#   python vpad_press.py START 700 [A 700 ...]   (button hold_ms pairs, 1.5 s gap)
#   stick directions: LUP LDOWN LLEFT LRIGHT (left stick, full deflection)
import socket, sys, time

BTN = {"UP": 0x1, "DOWN": 0x2, "LEFT": 0x4, "RIGHT": 0x8, "START": 0x10, "BACK": 0x20,
       "LB": 0x100, "RB": 0x200, "A": 0x1000, "B": 0x2000, "X": 0x4000, "Y": 0x8000}
STICK = {"LUP": (0, 30000), "LDOWN": (0, -30000), "LLEFT": (-30000, 0), "LRIGHT": (30000, 0)}
s = socket.create_connection(("127.0.0.1", 19192), timeout=5)
s.sendall(b"0 0 0 0 0 0 0\n")
a = sys.argv[1:]
for i in range(0, len(a), 2):
    k = a[i].upper()
    if k in STICK:
        s.sendall(("0 0 0 %d %d 0 0\n" % STICK[k]).encode())
    else:
        s.sendall(("%d 0 0 0 0 0 0\n" % BTN[k]).encode())
    time.sleep(int(a[i + 1]) / 1000.0)
    s.sendall(b"0 0 0 0 0 0 0\n")
    time.sleep(1.5)
s.close()
import datetime, os
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "out", "logs", "vpad_press.log"), "a") as f:
    f.write("%s %s\n" % (datetime.datetime.now().strftime("%H:%M:%S"), " ".join(a)))
