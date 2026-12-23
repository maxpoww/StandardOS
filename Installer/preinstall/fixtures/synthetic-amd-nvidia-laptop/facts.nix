# SYNTHETIC (2026-12-23): no lab machine is one. A laptop with an AMD processor
# (its own graphics drive the screen) and an NVIDIA card beside it: the Ryzen
# gaming laptops. Written as golem-hw-detect writes it for such a machine;
# pins the chooser's list and the composed system (chooser-matrix,
# minimal-matrix) and is built by the update gate.
{ ... }:
{
  standard.hardware = {
    cores = 8;
    threads = 16;
    ramMB = 15360;
    gpu = "amd";
    intelLegacy = false;
    firmware = "uefi";
    nvidiaGen = "turing+";
    nvidiaBusId = "PCI:1:0:0";
    amdBusId = "PCI:5:0:0";
    gpu2 = "nvidia";
    gpu2BusAddr = "0000:01:00.0";
    gpu2Health = "working";
    panelDpi = 141;
    hasBluetooth = true;
    cpuVendor = "amd";
    chassis = "laptop";
  };
}
