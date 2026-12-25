#!/usr/bin/env python3
"""Patch UniXNU/uefi-fuxi into the first Windows-on-ARM fuxi UEFI bring-up build.

What this does (stage 1):
  * Adds the open-source SM8550 UFS host-controller driver + PCIe0 ECAM driver
    (from SharkyWoA/UEFI-sheng, AGPL-3.0-or-later) to fuxiPkg.
  * Adds ACPI tables (SM8550 MTP DSDT + sheng-format SSDT as a first pass).
  * Adds the UFSHCI / GCC / PCIe MMIO ranges to fuxi's MemoryMapLib.
  * Keeps UFS / USB / QUP SMMU streams alive in PlatformSec (MDP-only detach
    otherwise faults them).
  * Carries the proven SM8550 UFS 4.0 + ScsiDisk fixes (ABL-preinitialized UFS,
    SIMPLE task attribute, 2 MiB per-request cap).
"""
from pathlib import Path
import shutil
import sys

ROOT = Path("uefi-src")
PKG = ROOT / "Platforms/Xiaomi/fuxiPkg"
OVERLAY = Path(__file__).resolve().parent.parent / "overlay"


def sub_once(text: str, old: str, new: str, label: str) -> str:
    if old not in text:
        raise SystemExit(f"patch anchor not found: {label}")
    return text.replace(old, new, 1)


def main() -> None:
    if not PKG.is_dir():
        raise SystemExit(f"fuxiPkg not found at {PKG}")

    baseline = "--baseline" in sys.argv[1:]

    # --- 1. Copy drivers + ACPI tables into fuxiPkg -------------------------
    for drv in ("ShengUfsHcDxe", "ShengPcie0Dxe"):
        shutil.copytree(OVERLAY / "Drivers" / drv, PKG / "Drivers" / drv, dirs_exist_ok=True)
    shutil.copytree(OVERLAY / "AcpiTables", PKG / "AcpiTables", dirs_exist_ok=True)

    # --- 1b. DeviceBuild.py: add UniXNU / DarwinBoot package paths ---------
    db = PKG / "DeviceBuild.py"
    dbtxt = db.read_text()
    if 'drivers", "DarwinBoot"' not in dbtxt:
        old_pp = "    PackagesPath = (\n"
        new_pp = (
            "    PackagesPath = (\n"
            "        os.path.join(os.environ.get(\"UNIXNU_ROOT\", os.path.join(WorkspaceRoot, \"..\", \"UniXNU\")), \"package\"),\n"
            "        os.path.join(os.environ.get(\"UNIXNU_ROOT\", os.path.join(WorkspaceRoot, \"..\", \"UniXNU\")), \"drivers\", \"DarwinBoot\"),\n"
        )
        if old_pp not in dbtxt:
            raise SystemExit("DeviceBuild.py PackagesPath anchor not found")
        db.write_text(dbtxt.replace(old_pp, new_pp, 1))

    if baseline:
        print("[OK] fuxi baseline setup applied (no stage1 drivers/ACPI)")
        return

    # --- 2. DSC: libraries + components ------------------------------------
    dsc = PKG / "fuxi.dsc"
    dtxt = dsc.read_text()
    if "UefiScsiLib|" not in dtxt:
        dtxt = sub_once(
            dtxt,
            "  FdtLib|MdePkg/Library/BaseFdtLib/BaseFdtLib.inf\n",
            "  FdtLib|MdePkg/Library/BaseFdtLib/BaseFdtLib.inf\n"
            "  UefiScsiLib|MdePkg/Library/UefiScsiLib/UefiScsiLib.inf\n",
            "dsc FdtLib",
        )
    extra_components = (
        "  fuxiPkg/Drivers/ShengUfsHcDxe/ShengUfsHcDxe.inf\n"
        "  fuxiPkg/Drivers/ShengPcie0Dxe/ShengPcie0Dxe.inf\n"
        "  MdeModulePkg/Bus/Ufs/UfsPassThruDxe/UfsPassThruDxe.inf\n"
        "  MdeModulePkg/Bus/Scsi/ScsiBusDxe/ScsiBusDxe.inf\n"
        "  MdeModulePkg/Bus/Scsi/ScsiDiskDxe/ScsiDiskDxe.inf\n"
        "  MdeModulePkg/Universal/Acpi/AcpiTableDxe/AcpiTableDxe.inf\n"
        "  MdeModulePkg/Universal/Acpi/AcpiPlatformDxe/AcpiPlatformDxe.inf\n"
    )
    if "ShengUfsHcDxe.inf" not in dtxt:
        dtxt = sub_once(dtxt, "[Components]\n", "[Components]\n" + extra_components, "dsc [Components]")
    dsc.write_text(dtxt)

    # --- 3. FDF: drivers + ACPI raw table FFS ------------------------------
    fdf = PKG / "fuxi.fdf"
    ftxt = fdf.read_text()
    aml = [
        "APIC_Gicv2m.aml",
        "DSDT_MTP.aml",
        "FACP.aml",
        "GTDT.aml",
        "IORT_Sheng.aml",
        "MCFG_Sheng.aml",
        "PPTT.aml",
        "SSDT_Sheng.aml",
    ]
    sections = "\n".join(f"    SECTION RAW = fuxiPkg/AcpiTables/{name}" for name in aml)
    block = (
        "  # --- fuxi-woa stage 1: UFS + PCIe0 + ACPI -------------------------\n"
        "  INF fuxiPkg/Drivers/ShengUfsHcDxe/ShengUfsHcDxe.inf\n"
        "  INF fuxiPkg/Drivers/ShengPcie0Dxe/ShengPcie0Dxe.inf\n"
        "  INF MdeModulePkg/Bus/Ufs/UfsPassThruDxe/UfsPassThruDxe.inf\n"
        "  INF MdeModulePkg/Bus/Scsi/ScsiBusDxe/ScsiBusDxe.inf\n"
        "  INF MdeModulePkg/Bus/Scsi/ScsiDiskDxe/ScsiDiskDxe.inf\n"
        "  INF MdeModulePkg/Universal/Acpi/AcpiTableDxe/AcpiTableDxe.inf\n"
        "  INF MdeModulePkg/Universal/Acpi/AcpiPlatformDxe/AcpiPlatformDxe.inf\n"
        "  FILE FREEFORM = 7E374E25-8E01-4FEE-87F2-390C23C606CD {\n"
        f"{sections}\n"
        "  }\n\n"
    )
    if "ShengUfsHcDxe.inf" not in ftxt:
        ftxt = sub_once(ftxt, "  # SmBios\n", block + "  # SmBios\n", "fdf # SmBios")
    fdf.write_text(ftxt)

    # --- 4. MemoryMapLib: SM8550 UFS/GCC/PCIe0 MMIO -------------------------
    mml = PKG / "Library/MemoryMapLib/MemoryMapLib.c"
    mtxt = mml.read_text()
    if '"GCC"' not in mtxt:
        mtxt = sub_once(
            mtxt,
            '  {"IPC_ROUTER_TOP",                  0x00400000, 0x00100000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n',
            '  {"GCC",                             0x00100000, 0x00100000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n'
            '  {"IPC_ROUTER_TOP",                  0x00400000, 0x00100000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n',
            "memmap GCC",
        )
    if '"PCIE0_PARF_PHY"' not in mtxt:
        mtxt = sub_once(
            mtxt,
            '  {"CRYPTO0 CRYPTO",                  0x01DC0000, 0x00040000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n',
            '  {"PCIE0_PARF_PHY",                  0x01C00000, 0x00020000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n'
            '  {"UFS_MEM_UFS",                     0x01D80000, 0x00040000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n'
            '  {"CRYPTO0 CRYPTO",                  0x01DC0000, 0x00040000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n',
            "memmap UFS/PCIe",
        )
    if '"PCIE0_ECAM_MEM"' not in mtxt:
        mtxt = sub_once(
            mtxt,
            '  {"NOMAP",                           0x80000000, 0x01200000, HobOnlyNoCacheSetting, MEM_RES, UNCACHEABLE, Reserv, UNCACHED_UNBUFFERED_XN},\n',
            '  {"PCIE0_ECAM_MEM",                  0x60000000, 0x04000000, AddDev, MMAP_IO, UNCACHEABLE, MmIO, NS_DEVICE},\n'
            '  {"NOMAP",                           0x80000000, 0x01200000, HobOnlyNoCacheSetting, MEM_RES, UNCACHEABLE, Reserv, UNCACHED_UNBUFFERED_XN},\n',
            "memmap PCIe ECAM",
        )
    mml.write_text(mtxt)

    # --- 5. SMMU: keep UFS / USB / QUP streams alive -------------------------
    psec = PKG / "Library/PlatformSecLib/PlatformSec.c"
    ptxt = psec.read_text()
    if "0x0060" not in ptxt:
        old_block = (
            "  // Set MDP SIDs\n"
            "  CONST UINT16 MdpStreams[] = { 0x1C00, 0x1C01, 0x1C03, 0x1C04, 0x2801, 0x2C01 };\n"
            "\n"
            "  // Detach IOMMU Domains\n"
            "  ArmSmmuDetach (MdpStreams, ARRAY_SIZE (MdpStreams));\n"
        )
        new_block = (
            "  // Keep display + UFS + USB0 + QUP DMA streams on their ABL identity\n"
            "  // mappings; every other SMMU stream is set to fault by ArmSmmuDetach.\n"
            "  CONST UINT16 KeepStreams[] = {\n"
            "    0x1C00, 0x1C01, 0x1C03, 0x1C04, 0x2801, 0x2C01, // MDP/display\n"
            "    0x0060,                                         // UFS\n"
            "    0x0040,                                         // USB0 DWC3\n"
            "    0x00A3, 0x00B6, 0x0423, 0x0436                  // QUP1/QUP2 DMA\n"
            "  };\n"
            "\n"
            "  // Detach non-kept IOMMU domains\n"
            "  ArmSmmuDetach (KeepStreams, ARRAY_SIZE (KeepStreams));\n"
        )
        if old_block not in ptxt:
            raise SystemExit("PlatformSec.c anchor not found")
        psec.write_text(ptxt.replace(old_block, new_block, 1))

    # --- 6. UFS 4.0 + ScsiDisk fixes from UEFI-sheng -------------------------
    ufs_pt = ROOT / "Mu_Basecore/MdeModulePkg/Bus/Ufs/UfsPassThruDxe/UfsPassThru.c"
    utxt = ufs_pt.read_text().replace("\r\n", "\n")
    old_init = (
        "  Status = UfsFinishDeviceInitialization (Private);\n"
        "  if (EFI_ERROR (Status)) {\n"
        '    DEBUG ((DEBUG_ERROR, "Device failed to finish initialization, Status = %r\\n", Status));\n'
        "    goto Error;\n"
        "  }"
    )
    new_init = (
        "  if ((mUfsHcPlatform == NULL) || !mUfsHcPlatform->SkipLinkStartup) {\n"
        "    Status = UfsFinishDeviceInitialization (Private);\n"
        "    if (EFI_ERROR (Status)) {\n"
        '      DEBUG ((DEBUG_ERROR, "Device failed to finish initialization, Status = %r\\n", Status));\n'
        "      goto Error;\n"
        "    }\n"
        "  } else {\n"
        "    /* ABL leaves UFS 4.0 in UFS-Sleep/PowerDown; wake to UFS-Active via SSU to WLUN 0xD0. */\n"
        "    EFI_EXT_SCSI_PASS_THRU_SCSI_REQUEST_PACKET SsuPkt;\n"
        "    UINT8 SsuCdb[6] = { 0x1B, 0x00, 0x00, 0x00, 0x10, 0x00 };\n"
        "    UINT8 SsuSense[32];\n"
        "    ZeroMem (&SsuPkt, sizeof (SsuPkt));\n"
        "    ZeroMem (SsuSense, sizeof (SsuSense));\n"
        "    SsuPkt.Timeout         = UFS_TIMEOUT;\n"
        "    SsuPkt.Cdb             = SsuCdb;\n"
        "    SsuPkt.CdbLength       = sizeof (SsuCdb);\n"
        "    SsuPkt.DataDirection   = EFI_EXT_SCSI_DATA_DIRECTION_READ;\n"
        "    SsuPkt.SenseData       = SsuSense;\n"
        "    SsuPkt.SenseDataLength = sizeof (SsuSense);\n"
        "    Status = UfsExecScsiCmds (Private, UFS_WLUN_UFS_DEV, &SsuPkt, NULL);\n"
        '    DEBUG ((DEBUG_ERROR, "UfsPassThru: SSU(Active, 0xD0) -> %r TargetSt=%x SK=%x ASC=%x\\n", Status, SsuPkt.TargetStatus, SsuSense[2], SsuSense[12]));\n'
        "  }"
    )
    if "SkipLinkStartup" not in utxt:
        if old_init not in utxt:
            raise SystemExit("UfsPassThru.c anchor not found")
        ufs_pt.write_text(utxt.replace(old_init, new_init, 1))

    ufs_hci = ROOT / "Mu_Basecore/MdeModulePkg/Bus/Ufs/UfsPassThruDxe/UfsPassThruHci.c"
    htxt = ufs_hci.read_text().replace("\r\n", "\n")
    htxt = htxt.replace("Flags = BIT0 | BIT6;", "Flags = BIT6;")
    htxt = htxt.replace("Flags = BIT0 | BIT5;", "Flags = BIT5;")
    htxt = htxt.replace("Flags = BIT0;", "Flags = 0;")
    htxt = htxt.replace(
        'DEBUG ((DEBUG_ERROR, "UfsExecScsiCmds() fails with Target Failure\\n"));',
        'DEBUG ((DEBUG_ERROR, "UfsExecScsiCmds() TargetFail LUN=%x CDB0=%x OCS=%x Resp=%x St=%x\\n", Lun, ((UINT8 *)Packet->Cdb)[0], TransReq->Trd->Ocs, Response->Response, Response->Status));',
    )
    ufs_hci.write_text(htxt)

    scsi_disk = ROOT / "Mu_Basecore/MdeModulePkg/Bus/Scsi/ScsiDiskDxe/ScsiDisk.c"
    stxt = scsi_disk.read_text().replace("\r\n", "\n")
    old_maxblk = (
        "  if (!ScsiDiskDevice->Cdb16Byte) {\n"
        "    MaxBlock = 0xFFFF;\n"
        "  } else {\n"
        "    MaxBlock = 0xFFFFFFFF;\n"
        "  }"
    )
    new_maxblk = (
        old_maxblk
        + "\n  if (BlockSize != 0 && MaxBlock > (0x200000U / BlockSize)) {\n"
        "    MaxBlock = 0x200000U / BlockSize;\n"
        "  }"
    )
    if "0x200000U / BlockSize" not in stxt:
        if stxt.count(old_maxblk) < 2:
            raise SystemExit(f"ScsiDisk.c MaxBlock anchors found: {stxt.count(old_maxblk)}")
        stxt = stxt.replace(old_maxblk, new_maxblk)
    scsi_disk.write_text(stxt)

    print("[OK] fuxi-woa stage 1 patches applied")


if __name__ == "__main__":
    main()
