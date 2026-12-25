# fuxi 硬件要点（从 fuxi.dtb 提取）

| 项目 | fuxi 值 |
|---|---|
| SoC / RAM | SM8550-AB，8/12/16GB（UEFI 默认 12GB 动态 FDT） |
| UFS | `ufshc@1d84000`，QCOM24A5，UFS 4.0 |
| PCIe0 / WiFi | WCN7850，ECAM 0x60000000，WLAN_EN GPIO80，PERST GPIO94，CLKREQ GPIO95 |
| 触摸 | FocalTech SPI（`spi@a90000`，GPIO24 reset / GPIO25 irq，SPI4） |
| 显示 | 1080x2400 `m3_38_0c_0a_dsc_cmd`，ABL 帧缓冲 0xB8000000 |
| 按键 | SPMI PMIC 电源/音量键 |
