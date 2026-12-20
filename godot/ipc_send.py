import socket, time, json, sys
for attempt in range(40):
    try:
        s = socket.create_connection(("127.0.0.1", 45700), timeout=2)
        break
    except OSError:
        time.sleep(0.4)
else:
    print("IPC: 连不上 45700"); sys.exit(1)
s.settimeout(2)
print("IPC ready msg:", s.recv(4096).decode("utf-8", "replace").strip()[:120])
s.sendall((json.dumps({"cmd":"camera","preset":"CAM_MV_AudA","instant":True})+"\n").encode())
time.sleep(1.0)
s.close()
print("IPC sent camera -> CAM_MV_AudA")
