#!/usr/bin/env python3
"""120 loopback-only metadata feeds; no app binaries or external endpoints."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json, struct, zlib, re, time, os
ORIGIN = "http://127.0.0.1:8765"
MODE = Path(os.environ["UPGRADE_FIXTURE_MODE"])
COUNT = 120
APPS = 120
def png():
    width = height = 32
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind+data)&0xffffffff)
    raw = b"".join(b"\x00" + bytes([25,146,139])*width for _ in range(height))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB",width,height,8,2,0,0,0)) + chunk(b"IDAT",zlib.compress(raw)) + chunk(b"IEND",b"")
IMAGE = png()
def source(i):
    apps=[]
    for j in range(1, APPS+1):
        ident=f"org.example.upgrade.s{i:03d}.a{j:03d}"
        app={"name": f"Upgrade App {i:03d}-{j:03d}", "bundleIdentifier": ident,
            "developerName": "Synthetic Simulator Test",
            "localizedDescription": "Synthetic local catalog entry. No installable app exists.",
            "iconURL": ORIGIN+"/icon.png", "category": "utilities",
            "version":"1.0.0","versionDate":"2026-12-25T00:00:00Z",
            "downloadURL":ORIGIN+"/never-install.ipa","size":1,
            "versions":[{"version":"1.0.0","date":"2026-12-25T00:00:00Z","downloadURL":ORIGIN+"/never-install.ipa","size":1}]}
        apps.append(app)
    return json.dumps({"name":f"Upgrade Source {i:03d}","identifier":f"org.example.upgrade.source{i:03d}","sourceURL":f"{ORIGIN}/source/{i}.json",
        "subtitle":"Synthetic local simulator test metadata","iconURL":ORIGIN+"/icon.png",
        "apps": apps,"featuredApps":[a["bundleIdentifier"] for a in apps[:5]],"news":[]}).encode()
PAYLOADS={i:source(i) for i in range(1,COUNT+1)}
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        mode=MODE.read_text().strip() if MODE.exists() else "normal"
        print("GET",mode,self.path,flush=True)
        if self.path=="/health": body,ctype=b"ok","text/plain"
        elif self.path=="/icon.png": body,ctype=IMAGE,"image/png"
        else:
            m=re.fullmatch(r"/source/(\d+).json",self.path)
            if not m or int(m.group(1)) not in PAYLOADS:
                self.send_error(404,"Metadata only")
                return
            if mode=="unavailable":
                self.send_error(503,"Synthetic source unavailable")
                return
            if mode=="slow": time.sleep(2)
            body,ctype=PAYLOADS[int(m.group(1))],"application/json"
        self.send_response(200)
        self.send_header("Content-Type",ctype)
        self.send_header("Content-Length",str(len(body)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    def do_HEAD(self):
        print("HEAD",self.path,flush=True)
        self.send_error(405,"Metadata only")
    def log_message(self,*_): pass
if __name__=="__main__":
    ThreadingHTTPServer(("127.0.0.1",8765),Handler).serve_forever()
