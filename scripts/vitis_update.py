"""Update the Vitis workspace to a new XSA and rebuild the application.

    vitis -s scripts/vitis_update.py <workspace> <xsa> [app_src_dir]

  * mfx_zu3   : platform hardware replaced by <xsa>, BSPs regenerated, platform rebuilt
                (picks up new peripherals such as axi_gpio_sw and the new bitstream)
  * mfx_audio : sources copied from [app_src_dir] (default: none), then rebuilt
"""
import os
import shutil
import sys

import vitis

ws, xsa = sys.argv[1], sys.argv[2]
src = sys.argv[3] if len(sys.argv) > 3 else None

client = vitis.create_client()
client.set_workspace(ws)

platform = client.get_component("mfx_zu3")
platform.update_hw(xsa)
for name in ("standalone_psu_cortexa53_0", "zynqmp_fsbl"):
    platform.get_domain(name=name).regenerate()
platform.build()
print("vitis_update: platform rebuilt")

if src:
    dst = os.path.join(ws, "mfx_audio", "src")
    for f in os.listdir(src):
        if f.endswith((".c", ".h")):
            shutil.copy2(os.path.join(src, f), os.path.join(dst, f))
    print("vitis_update: sources copied from", src)

app = client.get_component("mfx_audio")
app.build()
print("vitis_update: app built")
vitis.dispose()
