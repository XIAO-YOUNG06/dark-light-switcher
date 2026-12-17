# 深色 / 浅色切换器（Dark-Light Switcher）

![version](https://img.shields.io/badge/version-v1.5-blue) ![platform](https://img.shields.io/badge/platform-Windows%2010%20%2F%2011-lightgrey) ![license](https://img.shields.io/badge/license-MIT-green)

一个给 Windows 10 / 11 用的**深色 / 浅色主题快速切换小工具**：一个看得见的小面板，一键切换；还能按**日出日落**或**固定时间**自动切换。纯 PowerShell + WinForms 编写，附带一个 C# 迷你启动器，**便携免安装**。

> 切换时 **Windows 模式（系统、任务栏、开始菜单）** 与 **默认应用模式** 始终一起切换，两者保持一致。

## ⬇️ 立即下载（便携免安装）

| 下载方式 | 位置 |
| --- | --- |
| **直接下载（推荐）** | [**`DarkLightSwitcher-v1.5.zip`**](DarkLightSwitcher-v1.5.zip) —— 就在本仓库根目录，点一下即可下载 |
| **GitHub Releases** | [Releases · v1.5](https://github.com/XIAO-YOUNG06/dark-light-switcher/releases/latest) |

下载 zip 解压后，双击里面的 **`1-启动切换器.cmd`** 即可打开切换面板。纯绿色软件，**无需安装、不需要管理员权限**。

> 不想下载 zip 也可以直接用仓库里的 [`dist/`](dist/) 文件夹，内容完全相同。

![面板预览](screenshots/panel.png)

## 功能特性

- **一键切换**：面板上点「切换到深色 / 切换到浅色」立刻生效；也可以用托盘图标左键单击切换。
- **自动切换**
  - 按日出日落：内置天文算法，本地计算，不联网；内置 30 个常用城市，也可自定义经纬度。
  - 按固定时间：默认 19:00 进入深色、06:00 回到浅色，可自行修改。
- **后台托盘常驻**：到点自动切换；托盘菜单可选深色 / 浅色 / 自动 / 详细设置 / 打开系统颜色设置。
- **系统模式 + 默认应用模式同步**：一次切换，任务栏、开始菜单、应用配色一起变。
- **便携免安装**：不需要管理员权限、不写系统目录；配置和日志就放在程序文件夹里，删掉文件夹即卸载。
- **可靠的切换方式**：优先调用 Windows 自身的主题接口；在接口无效的系统上自动降级到兼容方式并给出提示（详见下文「工作原理」）。
- **可选的开机自启**：把 `ThemeSwitcher.exe` 的快捷方式放进 `shell:startup` 即可在登录后自动托盘常驻。

## 快速开始

1. 下载根目录的 **`DarkLightSwitcher-v1.5.zip`** 并解压（或直接用仓库里的 **`dist/`** 文件夹 / 克隆整个仓库）。
2. 双击 **`1-启动切换器.cmd`**（等同于运行 `ThemeSwitcher.exe panel`）→ 弹出切换面板。
3. 点 **「切换到深色」** 或 **「切换到浅色」** → 立刻生效。
4. 需要自动切换：在面板下方「自动切换」下拉框里选 **「自动 · 按日出日落」** 或 **「自动 · 按固定时间」**。选完会自动把托盘程序启动到后台。
5. 希望**登录后自动托盘常驻**：在文件资源管理器地址栏输入 `shell:startup` 回车，把 `ThemeSwitcher.exe` 的快捷方式放进去（不带参数 = 只启动托盘）。

**系统要求**：Windows 10 / 11（自带 Windows PowerShell 5.1 即可），无需安装任何运行时或依赖。

## 面板说明

| 位置 | 作用 |
| --- | --- |
| 顶部状态行 | 当前主题、当前模式（手动 / 自动），以及下次何时切换、切成什么 |
| 「切换到深色」/「切换到浅色」 | 立刻切换（会暂停自动切换，可在下拉框里重新开启） |
| 「自动切换」下拉框 | 关闭自动 / 自动 · 按日出日落 / 自动 · 按固定时间 |
| 「详细设置…」 | 城市、经纬度、固定时间、切换方式 |
| 「系统颜色设置」 | 打开 Windows 原生「个性化 → 颜色」页面 |
| 「启动托盘常驻」 | 手动启动后台托盘（选自动时也会自动启动） |

托盘程序是可选的：只用面板按钮切换，不需要托盘；只有「到点自动切换」才需要它在后台运行。托盘图标位于任务栏右下角的 `^` 隐藏图标区（Windows 11 默认折叠新图标）。

更详细的图文说明见 [`dist/使用说明.md`](dist/使用说明.md)。

## 自动切换

- **按日出日落**：本地计算（误差约 1 分钟，不需要联网），城市在「详细设置…」里选，支持自定义经纬度。
- **按固定时间**：默认 19:00 进深色、06:00 回浅色，可在「详细设置…」里修改。
- **前提**：托盘程序要在后台运行。本工具不写注册表启动项、也不创建计划任务；想要开机自启，请自行把快捷方式放进 `shell:startup`（见上文第 5 步）。

## 工作原理

Windows 没有公开 API 可以修改「设置 → 个性化 → 颜色 → 选择模式」这个开关。系统设置界面内部调用的是 `uxtheme.dll` 中两个未公开函数：

```
#132  SetAppsUseLightTheme      （默认应用模式）
#135  SetSystemUsesLightTheme   （Windows 模式：任务栏 / 开始菜单）
```

本工具提供三档「切换方式」：

| 模式 | 行为 |
| --- | --- |
| **自动（推荐）** | 先调用上面两个接口；切换后立即复查，若未生效则自动改用兼容方式并弹出通知。探测结果会记入 `config.json`，之后直接走可用的路径 |
| 仅 Windows 接口 | 只调用接口，**不写注册表**；无效时只提示 |
| 仅兼容方式 | 写入当前用户的主题取值：`HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize` 下的 `AppsUseLightTheme` 与 `SystemUsesLightTheme`（与点一下设置里的开关等价） |

说明：

- 兼容方式写入的两个值是 Windows 自己保存深色 / 浅色选择的地方，**仅当前用户**，不影响其他账户、不需要管理员权限，随时可以在「设置 → 个性化 → 颜色」里改回。
- 不同 Windows 版本上这两个未公开函数的表现可能不同（有的版本无效）。工具会自动探测并降级，无需手动配置。
- 部分已打开的窗口或系统组件可能需要一两秒、或重新打开后才刷新配色。

## 目录结构

```
DarkLightSwitcher/
├─ README.md                 本文件
├─ LICENSE                   MIT 许可证
├─ .gitignore                忽略本地配置 / 日志等
├─ DarkLightSwitcher-v1.5.zip 便携包（直接下载；即 dist/ 的压缩版，解压后双击 1-启动切换器.cmd）
├─ dist/                     成品包（开箱即用，复制走就能跑）
│  ├─ ThemeSwitcher.exe     迷你启动器（C# 编译，静默拉起脚本，无黑框）
│  ├─ ThemePanel.ps1         切换面板（主界面）
│  ├─ ThemeTray.ps1          后台托盘程序（菜单 / 设置窗口 / 自动切换定时器）
│  ├─ ThemeCore.ps1          公共核心：切换主题、日出日落计算、配置、日志
│  ├─ ThemeToggle.ps1        命令行快速切换
│  ├─ theme*.ico             图标（浅色 / 深色 / 中性）
│  ├─ *.cmd                  双击入口脚本
│  ├─ 使用说明.md             详细使用说明
│  ├─ 面板预览.png            界面截图
│  └─ config.example.json    配置示例（首次运行会自动生成 config.json）
├─ src/                      源代码与构建脚本
│  ├─ ThemeCore.ps1 / ThemeTray.ps1 / ThemePanel.ps1 / ThemeToggle.ps1
│  ├─ Launcher.cs            启动器源码
│  ├─ make_icon.ps1          生成图标
│  ├─ build_launcher.ps1     编译 ThemeSwitcher.exe
│  └─ to-bom.ps1             把脚本转成 UTF-8 with BOM（兼容 PowerShell 5.1 中文）
└─ screenshots/
   └─ panel.png              界面截图
```

`config.json` 与 `theme.log` 是运行时生成的本地文件，**不会**提交到本仓库；仓库只提供 `config.example.json` 作为字段示例。

## 从源码构建

需要 Windows 自带的 Windows PowerShell 5.1 与 .NET Framework 4 的 `csc.exe`（系统自带，无需额外安装）。

```powershell
cd src
# 1) 生成三个图标 theme.ico / theme-light.ico / theme-dark.ico
powershell -ExecutionPolicy Bypass -File .\make_icon.ps1
# 2) 编译启动器 ThemeSwitcher.exe（会用到刚生成的 theme.ico）
powershell -ExecutionPolicy Bypass -File .\build_launcher.ps1
```

然后把 `src` 里的 `ThemeCore.ps1`、`ThemeTray.ps1`、`ThemePanel.ps1`、`ThemeToggle.ps1`、
生成的 `ThemeSwitcher.exe` 与三个 `theme*.ico` 复制到 `dist/` 即可。

> 脚本以 **UTF-8 with BOM** 保存（Windows PowerShell 5.1 需要 BOM 才能正确解析中文注释与字符串）。
> 修改脚本后运行 `src\to-bom.ps1` 可把同一目录下的 `.ps1` 批量转为带 BOM 的 UTF-8。

## 命令行用法

```powershell
powershell -ExecutionPolicy Bypass -File .\ThemeToggle.ps1 -Mode Toggle   # 在深色 / 浅色之间切换
powershell -ExecutionPolicy Bypass -File .\ThemeToggle.ps1 -Mode Dark     # 切到深色（暂停自动）
powershell -ExecutionPolicy Bypass -File .\ThemeToggle.ps1 -Mode Light    # 切到浅色（暂停自动）
powershell -ExecutionPolicy Bypass -File .\ThemeToggle.ps1 -Mode Auto     # 恢复自动模式
powershell -ExecutionPolicy Bypass -File .\ThemeToggle.ps1 -Mode Status   # 查看当前状态
powershell -ExecutionPolicy Bypass -File .\ThemePanel.ps1                 # 打开切换面板
```

`ThemeSwitcher.exe` 支持的参数：无参数（启动托盘常驻）、`panel`（打开面板）、`settings`（托盘并打开设置窗口）、`toggle` / `dark` / `light` / `auto`。

## 常见问题

**双击 `1-启动切换器.cmd` 没反应，或托盘图标找不到？**

托盘图标在任务栏右下角 `^` 隐藏图标区里（Windows 11 默认折叠新图标）。想固定显示：右键任务栏 → 任务栏设置 → 其他系统托盘图标 → 打开「切换器」。或者直接用面板按钮，不需要托盘。

如果完全没有面板窗口：看 `theme.log` 最后几行；如果是 `ThemeSwitcher.exe` 被杀毒软件误拦，改用 `9-备用启动方式.cmd`（直接用 PowerShell 打开面板）。

**选了「自动」又弹回「关闭自动」/ 设置保存不下来？**

程序需要往自己文件夹里的 `config.json` 写设置。如果你把它放在了普通用户没有写权限的位置（例如 D 盘根目录、Program Files），写文件会失败。解决办法：把整个文件夹挪到有写权限的位置（如 `文档`、`桌面`、`%LOCALAPPDATA%`），或者给该文件夹授予当前用户「修改」权限，例如管理员 PowerShell 中：

```powershell
icacls "你的工具文件夹路径" /grant "$env:USERDOMAIN\$env:USERNAME:(OI)(CI)M" /T
```

**点了切换完全没反应？**

「详细设置…」→ 切换方式 → 选「仅兼容方式」，再点一次切换。工具在「自动」模式下也会自行探测并降级。

**切换后任务栏 / 开始菜单没马上变？**

一般 1–2 秒内会变；少数已经打开的窗口或系统组件需要重新打开才生效。

**怎么彻底卸载？**

关闭面板、从托盘菜单退出，然后删除工具文件夹（以及你自建的快捷方式）即可。没有安装任何东西，也不会残留系统文件。

## 隐私

- 完全本地运行，**不联网**、不采集、不上传任何数据。
- 配置保存在程序目录的 `config.json`，运行日志为 `theme.log`；两者都在 `.gitignore` 中，不会进入仓库。

## 许可证

[MIT](LICENSE) © 2026 XIAO-YOUNG06
