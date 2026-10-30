# TestFlight / 发布准备（P6）

> 本机无 Apple Developer 账号与签名证书，归档/上传步骤需在配置好签名后执行。

## 前置条件

1. 在 [developer.apple.com](https://developer.apple.com) 注册 Apple Developer Program（$99/年）。
2. Xcode 中配置签名：
   - `xcodegen generate`
   - 打开 `Legado.xcodeproj` → TARGETS → Legado → Signing & Capabilities
   - 选择 Team、Bundle Identifier `io.legado.app`（或你的域名反写）
3. 在 App Store Connect 创建 App（Bundle ID 与项目一致）。

## 归档

```bash
xcodegen generate
xcodebuild -project Legado.xcodeproj -scheme Legado \
  -destination 'generic/platform=iOS' \
  -archivePath build/Legado.xcarchive \
  -allowProvisioningUpdates \
  archive
```

## 导出 .ipa

```bash
xcodebuild -exportArchive \
  -archivePath build/Legado.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export
```

`ExportOptions.plist`（TestFlight）：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
</dict>
</plist>
```

## 上传（altool / Transporter）

```bash
xcrun altool --upload-app -f build/export/Legado.ipa \
  -t ios -u <AppleID> -p <app-specific-password>
```

或使用 Xcode 自带 **Transporter** 应用上传。

## 发布前检查清单

- [ ] App 图标（已生成 `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`）
- [ ] 启动屏（`UILaunchScreen` 已配置）
- [ ] 隐私声明（App 无敏感权限；若接入网络书源需明确内容合规）
- [ ] 书源内容合规策略：默认内置书源为演示；上架版建议默认不含网络书源（规避审核风险）
- [ ] TestFlight 内测分发（外部测试组需 Beta App Review）

## 已知注意点

- 本项目继承 GPL-3.0：如公开发布需开源对应源码（legado-ios 已开源在仓库内）。
- Widget（LegadoWidget）与主 App 通过 URL scheme `legado://` 深链；共享数据需 App Group（后续）。
