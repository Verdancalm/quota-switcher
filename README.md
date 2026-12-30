# Quota Switcher（额度切换器）

一款轻量、100% 合规的 **macOS 原生 SwiftUI 桌面应用 + Antigravity 配套插件**，让你一键在 **Antigravity 主力额度** 与 **Google AI Studio 官方 Gemini API 备用额度** 之间实时切换。

## 界面预览

<table>
  <tr>
    <td align="center"><b>反重力主力模式（极简收起）</b></td>
    <td align="center"><b>Gemini 备用模式（模型与用量展开）</b></td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/preview-antigravity.png" width="380" alt="反重力主力模式" /></td>
    <td valign="top"><img src="docs/preview-gemini.png" width="380" alt="Gemini 备用模式" /></td>
  </tr>
</table>

## 功能特性

- **原生 macOS 桌面应用 + 菜单栏常驻**：零第三方依赖，直接用系统 `swiftc` 编译，自带 `🟣 AGY` / `🔵 GEM` 顶部菜单栏快捷切换图标。
- **主 / 备模式智能界面**：
  - 切到 **反重力额度（主力）** 时界面自动收起成极简卡片；
  - 切到 **Gemini 额度（备用）** 时自动展开模型选择、分模型实时用量进度条和连通性测试。
- **分模型实时用量与限额监控**：支持按模型统计当日调用次数、剩余参考次数与真实消耗 Token，并支持一键打开 Google AI Studio 后台核对。
- **双向实时同步**：桌面 App 与 Antigravity 插件通过 `~/.gemini/quota-mode.json` 和 `~/.gemini/quota-usage.json` 每 2 秒自动同步。
- **100% 合规**：仅调用 Google 官方 Gemini REST API（使用用户在 Google AI Studio 合法申请的 `GEMINI_API_KEY`，保存在本地 `~/.gemini/.env`，权限 `0600`），不修改 Antigravity 内部配置，不抓包、不绕过任何限流机制。

## 环境要求

- macOS 13.0+（Apple Silicon 或 Intel）
- Xcode Command Line Tools（系统自带 `swiftc` 即可）
- 一个 [Google AI Studio](https://aistudio.google.com/apikey) 免费或付费 API Key

## 快速安装

```bash
git clone https://github.com/Verdancalm/quota-switcher.git
cd quota-switcher
zsh install.sh
```

脚本会自动：
1. 生成应用图标并编译 `额度切换.app`
2. 安装到 `~/Desktop/额度切换.app`
3. 安装配套的 Antigravity 插件到 `~/.gemini/config/plugins/gemini-worker/`
4. 自动启动 `额度切换.app`

启动后，切到 **Gemini 额度（备用）**，点击 **「填入 API Key」** 粘贴你在 Google AI Studio 申请的 Key，点 **「测试连通」** 即可使用。

## 开源协议

MIT License
