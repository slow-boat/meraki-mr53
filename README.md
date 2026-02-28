# SETUP
1. you need a tftp server. Copy from releases:
	- `u-boot.itb`
	- `mr53-factory.bin`
	- `mr53linux.itb`
2. serial cable wired to the internal console port... (beyond scope of this doc for now)
3. *see below for more details* but in a nutshell:
	- load `u-boot.itb` into ram via `ubootwrite-cryptid.py` (both in `releases`)
		`python3 ubootwrite-cryptid.py --verbose --write=u-boot.itb`
	- boot into it
		`bootm 0x42000000#config@3`
	- setup IP addresses, and blow away the Meraki stuff forever!
```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.254
run provision_all
boot
```

---
## Cloning the Repo (yes it uses submodules)

```bash
git clone --recurse-submodules https://github.com/slow-boat/meraki-mr53.git
```

Or if you already cloned without submodules:

```bash
git submodule update --init --recursive
```

# Network Architecture of the MR53

## Physical Layer

```mermaid
graph TD
    subgraph CPU["CPU — IPQ8068"]
        M0["mac .cpu0<br/>QSGMII 1G FD"]
        M1["mac .cpu1<br/>QSGMII 1G FD"]
        M2["mac .cpu2<br/>QSGMII 1G FD"]
        M3["mac .cpu3<br/>QSGMII 1G FD"]
    end

    subgraph SW["Switch — QCA8511"]
        P1["Port 1<br/>QSGMII"]
        P2["Port 2<br/>QSGMII"]
        P3["Port 3<br/>QSGMII"]
        P4["Port 4<br/>QSGMII"]
        P26["Port 26<br/>SGMII"]
        P27["Port 27<br/>SGMII+"]
        PRF1["Profile 1<br/>LACP Bond<br/>Ports 2+3+4 → 27"]
        PRF2["Profile 2<br/>Port 1 → 26"]
    end

    PHY1["ATH8033<br/>GbE PHY"]
    PHY2["AQR105<br/>Multi-GbE PHY"]

    M0 <-->|QSGMII| P1
    M1 <-->|QSGMII| P2
    M2 <-->|QSGMII| P3
    M3 <-->|QSGMII| P4

    P26 <-->|SGMII| PHY1
    P27 <-->|SGMII+| PHY2

    P2 & P3 & P4 --- PRF1
    P1 --- PRF2
    PRF1 --- P27
    PRF2 --- P26
```

---

## MDIO / Management Layer

```mermaid
graph LR
    DRV_SW["QCA8511 Driver"]
    DRV_AQ["AQR105 Driver"]
    DRV_PP["phy-proxy Driver"]

    DRV_SW -->|"MDIO: monitors link,<br/>reconfigures SGMII+<br/>to SGMII as needed"| AQR105["AQR105 PHY"]
    DRV_AQ -->|"Device tree lock:<br/>forces SGMII+ mode,<br/>bypasses SW reconfiguration"| AQR105

    DRV_PP -->|"MDIO: link events &<br/>PHY properties"| AQR105
    DRV_PP -->|"MDIO: link events &<br/>PHY properties"| ATH8033["ATH8033 PHY"]
```

---

## Software / Driver Layer

```mermaid
graph TD
    subgraph MACS["Linux MAC Interfaces"]
        C0[".cpu0"]
        C1[".cpu1"]
        C2[".cpu2"]
        C3[".cpu3"]
    end

    subgraph PP["phy-proxy Driver"]
        BOND[".cpu123<br/>LACP Bond<br/>claims .cpu1 + .cpu2 + .cpu3<br/>(matches switch Profile 1)"]
        LAN1["lan1<br/>virtual NIC<br/>claims .cpu123<br/>relocates SKBs<br/>AQR105 MDIO for link/PHY"]
        LAN2["lan2<br/>virtual NIC<br/>claims .cpu0<br/>ATH8033 MDIO for link/PHY"]
    end

    subgraph NET["Network Stack"]
        IP1["IP address / routes<br/>assigned to lan1"]
        IP2["IP address / routes<br/>assigned to lan2"]
    end

    C1 & C2 & C3 --> BOND
    BOND --> LAN1
    C0 --> LAN2

    LAN1 --> IP1
    LAN2 --> IP2
```

---

## Summary Table

| Interface | Underlying MACs | Switch Ports | Switch Profile | PHY       | Link Speed |
|-----------|-----------------|--------------|----------------|-----------|------------|
| `lan1`    | .cpu1/2/3 (bond `.cpu123`) | 2, 3, 4 (LACP) | Profile 1 → Port 27 | AQR105 (Multi-GbE) | Up to multi-Gbit |
| `lan2`    | .cpu0           | 1            | Profile 2 → Port 26 | ATH8033 (GbE)      | 1 Gbit |

> Both `lan1` and `lan2` present to the system as standard single NIC interfaces (similar to DSA), with IP assignment handled by the normal network stack.

---

# U-boot (with network) for Meraki MR53

This is source code taken from here (thanks [Hal Martin](https://github.com/halmartin) ) and his work on getting ethernet going in the bootloader.

This version is destructive for existing meraki nand layout, but sets us up for easy provisioning.

Big thanks to all the other guys on that [Openwrt thread](https://forum.openwrt.org/t/adding-openwrt-support-for-meraki-mr53/67505/1) that contributed so far.
## Mods:
- modified ubootwrite-cryptid.py initial uploading image via serial, or getting console access from meraki bootloader.
- modified u-boot source with working networking
- build environment setup `. build.sh`
	- this will install the required gcc cross compiler to /opt if missing
	- run `makemr53` to do a clean .itb build
- within u-boot environment there are some new commands

### `run provision_all` 
Installs  `u-boot.itb` and `mr53-factory.bin` from your tftp server into nand. Do this after fist loading the u-boot.itb via `ubootwrite-cryptid.py` over serial port. Run `boot` to start the new image from nand.

**You need to set up your IP addresses first- for example**
```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.254
run provision_all
boot
```
### `run provision_uboot`
- install `u-boot.itb` into `bootkernel1` and `bootkernel2` mtd partitions. Run `reset` to reboot the bootloader into our new one via nand.
```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.254
run provision_uboot
reset
```
### `run provision_ubi`
- install  `mr53-factory.bin` into mtd `ubi` part. Run `boot` to start it
```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.254
run provision_ubi
boot
```
### run tftpbootfit
- download and boot `mr53linux.itb` from tftp server- doesn't touch flash. Useful for development.
```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.254
run tftpbootfit
```
## Using serial loader for initial uboot provisioning
MR53s are now e-waste, so no problems blowing away Meraki firmware.

### prerequisites
- python3
- pyserial
- picocom (or similar tool for accessing serial port)
- 3.3V level USB-serial adapter soldered onto the MR53 serial pads.
	- avoid adapters with strong bus hold... these seem to not work.
	- I bought some really cheap ones with IDC flying leads that were like this. Fail.
### process
- Run this- it will put the u-boot.itb into RAM at 0x42000000.
	 **This is painfully slow... ~10minutes!**
```
python3 ubootwrite-cryptid.py --verbose --write=u-boot.itb
```
- when this is finished, we can access the serial console, eg:
```
picocom -b115200 /dev/ttyUSB0
```
**to exit picocom- *`ctrl-a-q`****

Boot into our new uboot:
```
bootm 0x42000000#config@3
```
Then follow the provisioning steps above- make sure the tftp server is up etc.
# Background of the mission:
- bought 4x MR53s a few years ago for peanuts thinking "how hard could it be?"
- Used ghidra to decompile [Hal Martin's](https://github.com/halmartin)itb file and find the missing switch init calls.
- modified u-boot build so it just works and gives us a shiny meraki u-boot compatible .itb
