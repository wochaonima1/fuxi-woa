# fuxi-woa（小米 13 / SM8550 的 Windows on ARM UEFI 移植实验）

基于 [UniXNU/uefi-fuxi](https://github.com/UniXNU/uefi-fuxi) 的 overlay 构建，不复制上游源码。

## 当前状态
- `stage1`：加入 UFS 4.0、PCIe0、ACPI 表、SMMU 保留，镜像能构建，**尚未通过安全刷机验证**。
- `baseline`：官方原样构建，用于对比排查是镜像问题还是启动方式问题。
- 之前的 `fastboot boot` 测试方式已废弃（会导致槽位被标记不可启动）。

## 构建
GitHub Actions -> `build-fuxi-woa-uefi` -> Run workflow -> 选择 `stage1` 或 `baseline`。

## 安全测试
见 [docs/safe-test.md](docs/safe-test.md)。
