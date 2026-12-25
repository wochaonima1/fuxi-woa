# fuxi 安全测试流程（不再用 fastboot boot）

## 上次为什么出事
- 用了 `fastboot boot`：镜像没起来，但 bootloader 把槽位标记成 `slot-unbootable`，重启后反复回 fastboot。
- 已确认恢复方法：`fastboot set_active b` 后能回 Android。

## 现在的规则
1. 不改 `userdata`、`super`、`boot_b`。
2. 只把测试镜像写到空闲槽 `boot_a`，再切到 a 启动；b 槽保留完整 Android。
3. 上机前自动备份 `boot_a` + `boot_b`，校验大小 201326592 字节、`ANDROID!` 头、SHA256。
4. 要求电量 ≥ 30%、当前在 b 槽、bootloader 解锁。
5. 失败（回到 fastboot）脚本自动 `set_active b` + 重启回 Android。
6. 先测官方基线 `baseline`，再测改过的 `stage1`；一次只测一个。

## 文件
- `Mu-fuxi-baseline.img`：官方 uefi-fuxi 原样构建（只补了 UniXNU 路径）。
- `Mu-fuxi-stage1.img`：加了 UFS/PCIe/ACPI 驱动的第一阶段镜像。
- `tools/safetest.ps1`：备份 + 刷 boot_a + 切 a + 监控 + 自动回滚。
- `tools/rollback.ps1`：强制切回 b 槽，可同时恢复 boot_a 备份。
- `backups/`：每次测试前自动生成 `boot_a_时间.img`、`boot_b_时间.img` 和 `latest.txt`。

## 操作顺序
1. 手机开机进 Android，插线，电量 ≥ 30%。
2. 先跑 `安全测试-基线.cmd`（或 `safetest.ps1 -Variant baseline -Apply`），看屏幕是否出现 UEFI 界面。
3. 如果基线能进 UEFI：长按电源回 Android，再跑 `安全测试-stage1.cmd`。
4. 如果黑屏/卡住：长按电源 15 秒，再跑 `一键回滚.cmd`（`rollback.ps1 -Apply -RestoreBootA`）。
5. 回 fastboot 会自动切回 b；若没自动，手动 `fastboot set_active b` 再开机。

## 判断标准
- 离开 fastboot 且 60 秒没掉回来 = 镜像至少在跑（看屏幕）。
- 掉回 fastboot = 镜像失败，已自动回滚。
- 直接进 Android = 镜像没接管，检查是否刷错槽/镜像。
