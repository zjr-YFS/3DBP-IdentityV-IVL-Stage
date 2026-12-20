import socket, time, json
for _ in range(40):
    try:
        s = socket.create_connection(("127.0.0.1", 45700), timeout=2); break
    except OSError: time.sleep(0.4)
s.recv(4096)
s.sendall((json.dumps({"cmd":"light_color","prefix":"RF_BeamIn","r":1.0,"g":0.12,"b":0.12})+"\n").encode())
s.sendall((json.dumps({"cmd":"light_scale","scale":1.8})+"\n").encode())
print("IPC sent: beam recolor red + light_scale 1.8")
time.sleep(1.0); s.close()
