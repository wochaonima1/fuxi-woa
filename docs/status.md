# 移植状态

## 已完成
- 确认 fuxi 的 SM8550 硬件基础：UFS 4.0（0x1d84000）、PCIe0（ECAM 0x60000000）、WLAN_EN GPIO80、PERST GPIO94、触摸 SPI4 GPIO24/25、面板 1080x2400。
- 第一阶段 UEFI 补丁：UFS + PCIe0 + ACPI + SMMU 保留 + MemoryMap 扩展。

## 下一步
1. 手机连电脑后用 `fastboot boot Mu-fuxi.img` 验证：能否亮屏、是否识别 UFS 分区。
2. 把 ACPI SSDT 改成 fuxi 专用（去掉 sheng 的 Novatek 触摸/键盘，加入 fuxi 的 FocalTech 触摸）。
3. 接入 Windows Boot Manager 自动启动（ESP 里的 `bootmgfw.efi`）。
4. 处理 Windows 驱动：Adreno 740 GPU、FocalTech 触摸、QcomPower/电池、WCN7850 WiFi/BT、音频。
5. 设计双系统分区/引导切换与回滚。
