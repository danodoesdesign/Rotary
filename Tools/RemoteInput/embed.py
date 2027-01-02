"""Local build only. Embed the exact signed tool and its dependency in the signed helper."""
import hashlib
import os
import subprocess
import sys
from pathlib import Path

IMAGE = Path(os.environ.get("ROTARY_TOOLS_IMAGE", Path.home() / "Downloads/Additional_Tools_for_Xcode_27.3.dmg"))
CHECKSUM = "5e8cfc53f6fb6c6a5bfc91ad11153134eac10b0ee774e8ff50a4767ed5cc5a57"
MOUNT = "/Volumes/Additional Tools"
TOOL = MOUNT + "/Hardware/PacketLogger.app/Contents/Resources/packetlogger"
with IMAGE.open("rb") as f:
    if hashlib.file_digest(f,"sha256").hexdigest()!=CHECKSUM: raise SystemExit("Unexpected Apple disk image")
if Path(MOUNT).exists(): raise SystemExit("Eject Additional Tools before packaging")
subprocess.run(["hdiutil","attach","-readonly","-nobrowse","-noautoopen",str(IMAGE)],stdout=subprocess.DEVNULL,check=True)
try:
 tool=Path(TOOL)
 framework=tool.parents[1]/"Frameworks/PacketDecoder.framework"
 for item in [tool,framework]:
    subprocess.run(["codesign","--verify","--strict",'-R=anchor apple',str(item)],check=True)

 subprocess.run(["codesign","--verify","--strict",'-R=anchor apple and identifier "com.apple.packetlogger"',str(tool)],check=True)
 directory = Path(sys.argv[1])
 files=[tool]+[framework/"Versions/A"/p for p in ["PacketDecoder","Resources/Info.plist",
         "Resources/ATTUUIDs.plist","Resources/version.plist","_CodeSignature/CodeResources"]]
 args=[]
 lines=['import Foundation','import MachO','let assets: [(String, String)] = [']
 for i, path in enumerate(files):
    section="__apple"+str(i)
    args.extend(["-Xlinker","-sectcreate","-Xlinker","__TEXT","-Xlinker",section,"-Xlinker",str(directory/section)])
    (directory/section).write_bytes(path.read_bytes())
    lines.append(f'    ("{section}", "{path.relative_to(tool.parents[1])}"),')
 lines.append(']')
 (directory/"AppleAssets.swift").write_text("\n".join(lines))
 (directory/"assets.args").write_text("\n".join(args))
finally: subprocess.run(["diskutil","eject",MOUNT],check=True)
