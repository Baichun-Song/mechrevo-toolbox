#!/bin/bash
# Packages ./dist into MechrevoToolbox-<version>.dmg. Run build.sh first.
set -euo pipefail
cd "$(dirname "$0")"

APP=dist/MechrevoToolbox.app
[ -d "$APP" ] && [ -d dist/MechrevoEC.kext ] && [ -f dist/mrctl ] || {
  echo "Run 'bash build.sh' first." >&2
  exit 1
}

VERSION=${1:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")}
DMG="dist/MechrevoToolbox-$VERSION.dmg"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ROOT="$STAGE/Mechrevo Toolbox"
mkdir -p "$ROOT/OpenCore kext" "$ROOT/Command line"

cp -R "$APP" "$ROOT/"
ln -s /Applications "$ROOT/Applications"
cp -R dist/MechrevoEC.kext "$ROOT/OpenCore kext/"
cp dist/mrctl "$ROOT/Command line/"

cat > "$ROOT/Command line/Install mrctl.command" <<'SH'
#!/bin/bash
# Installs mrctl into /usr/local/bin (prompts for administrator password).
DIR="$(cd "$(dirname "$0")" && pwd)"
sudo mkdir -p /usr/local/bin && sudo install -o root -g wheel -m 755 "$DIR/mrctl" /usr/local/bin/mrctl \
  && echo "Installed: $(ls -l /usr/local/bin/mrctl)" && /usr/local/bin/mrctl status
SH
chmod +x "$ROOT/Command line/Install mrctl.command"

cat > "$ROOT/READ ME FIRST.txt" <<TXT
Mechrevo Toolbox $VERSION — 机械革命（同方/Uniwill 模具）黑苹果工具箱
针对机械革命极光 Pro (GM5AR0O / i7-12650H + RTX 4060) 及同方现代模具 macOS 13–26 (Tahoe)

1. 安装驱动 MechrevoEC.kext（仅需在 OpenCore EFI 中操作一次）
   - 如果此前加载过 TongfangEnhancer.kext 或 VoodooWMI.kext，请先在 config.plist 中禁用，
     以免与 MechrevoEC.kext 争抢 INOU0000 / PNP0C14 ACPI 设备。
   - 将 "OpenCore kext/MechrevoEC.kext" 复制到 EFI/OC/Kexts/。
   - 在 config.plist -> Kernel -> Add 中添加：
       BundlePath     MechrevoEC.kext
       ExecutablePath Contents/MacOS/MechrevoEC
       PlistPath      Contents/Info.plist
       Arch           x86_64
       Enabled        true
   - 建议先用 U 盘 EFI 测试无误后再替换硬盘 EFI，然后重启。

2. 安装菜单栏应用 MechrevoToolbox.app
   - 将 "Mechrevo Toolbox" 拖入 Applications（应用程序）文件夹并打开。
   - 由于应用采用本地自签名（未经过 Apple 公证），首次打开若提示无法验证，请右键点击 -> 打开，
     或在终端执行：
       xattr -dr com.apple.quarantine "/Applications/MechrevoToolbox.app"
   - 启动后图标驻留于右上角菜单栏；需要管理员账户权限方可读写 EC。

3. 桌面小组件（macOS 14+）
   - 右键桌面 -> 编辑小组件 -> 搜索 "Mechrevo" 或 "机械革命" -> 添加状态小组件。

4. 命令行工具 mrctl（可选）
   - 双击 "Command line/Install mrctl.command" 安装至 /usr/local/bin，之后可在终端执行：
       mrctl status
       mrctl perf turbo
       mrctl fan manual 60 60
       mrctl fan auto

提示：本工具为开源社区项目，与机械革命 / 同方官方无关，请自担使用风险。
TXT

rm -f "$DMG"
hdiutil create -quiet -volname "Mechrevo Toolbox $VERSION" -srcfolder "$ROOT" -fs HFS+ -format UDZO -ov "$DMG"
(cd dist && shasum -a 256 "$(basename "$DMG")") | tee "$DMG.sha256"
(cd dist && md5 -q "$(basename "$DMG")" > "$(basename "$DMG").md5")
echo "MD5: $(cat "$DMG.md5")"
echo "Done: $DMG"
