# fuxi-woa

小米 13（`fuxi`，SM8550）Android + Windows 11 ARM64 双系统移植工程。

当前进度：**UEFI 第一阶段**（在 UniXNU/uefi-fuxi 官方固件上加入 UFS 存储、PCIe0/WiFi 和 ACPI 表）。
还不是可安装的 Windows 镜像；不会修改手机分区，只通过 `fastboot boot` 临时引导测试。

## 文件

- `overlay/Drivers/` — SM8550 开源 UFS、PCIe0 驱动（来自 SharkyWoA/UEFI-sheng，AGPL-3.0-or-later）
- `overlay/AcpiTables/` — 第一阶段 ACPI 表（暂用 sheng 的 SM8550 表，后续换成 fuxi 专用）
- `scripts/patch_fuxi.py` — 给官方 `uefi-fuxi` 打补丁
- `.github/workflows/build.yml` — GitHub Actions 自动构建 `Mu-fuxi.img`

## 构建

GitHub Actions 手动运行 `build-fuxi-woa-uefi`，产物为 `fuxi-woa-stage1`。

## 风险

`fastboot boot` 不改分区，但测试前仍需备份 `boot`；刷入分区版本前必须确认能临时引导。
