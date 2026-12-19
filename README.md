# Claude Desktop 接入 DeepSeek（第三方推理 / Gateway）

> 不改 Claude 安装包 · 写 Claude 自己的第三方推理配置 · 一键安装 / 一键还原

把 **Claude 桌面版（Windows Microsoft Store 版）** 的模型后端换成 **DeepSeek**：保留 Claude 的界面、工具和 Agent 能力，模型跑在 DeepSeek 上，不再消耗 Claude 账号额度。

本项目是 Claude 桌面端官方「第三方推理（Third-Party Inference）」模式的一个**配置脚本**：只往 Claude 自己的用户配置目录里写文件，不动 `WindowsApps` 里的应用本体。

## 原理

Claude 桌面版支持把推理请求发给任何兼容 **Anthropic Messages API** 的网关。DeepSeek 提供了这样的接口：

```
Base URL : https://api.deepseek.com/anthropic
鉴权     : Authorization: Bearer sk-...
```

Claude 会把自己的模型名发给网关，DeepSeek 负责映射：

| Claude 里的模型 ID | DeepSeek 实际模型 |
|---|---|
| `claude-opus-*` | `deepseek-v4-pro` |
| `claude-sonnet-*` / `claude-haiku-*` | `deepseek-flash` |

所以 `inferenceModels` 里填的是 Claude 的模型 ID，界面上用 `labelOverride` 显示成 DeepSeek 的名字。

## 它改了什么

Claude 在第三方模式下使用独立的数据目录 `%LOCALAPPDATA%\Claude-3p`。脚本只写这三个文件：

| 文件 | 作用 |
|---|---|
| `claude_desktop_config.json` | 写入 `"deploymentMode": "3p"`，让 Claude 进入第三方模式 |
| `configLibrary\_meta.json` | 登记一个配置条目，并设为 `appliedId`（当前生效） |
| `configLibrary\<guid>.json` | 推理配置本体（见下） |

配置本体示例（API Key 由 Claude 启动后自行用 DPAPI 加密成 `__sealed__:...`）：

```json
{
  "deploymentMode": "3p",
  "inferenceProvider": "gateway",
  "inferenceGatewayBaseUrl": "https://api.deepseek.com/anthropic",
  "inferenceGatewayApiKey": "sk-你的密钥",
  "inferenceGatewayAuthScheme": "bearer",
  "inferenceModels": [
    { "name": "claude-opus-4-7", "labelOverride": "DeepSeek V4 Pro" },
    { "name": "claude-sonnet-4-6", "labelOverride": "DeepSeek Flash" }
  ],
  "modelDiscoveryEnabled": false
}
```

几点说明：

- **`modelDiscoveryEnabled: false`**：DeepSeek 的 Anthropic 端点上 `GET /v1/models` 返回 404，所以关掉自动发现、手动列模型。
- **`inferenceGatewayAuthScheme` 必须是 `bearer`**：DeepSeek 的兼容端点用的是 `Authorization: Bearer`，不是 Anthropic 原生的 `x-api-key`（选错会 401）。
- **`inferenceModels[].name` 必须是 Claude 的模型 ID**（如 `claude-opus-4-7`），DeepSeek 会自动映射；写 `deepseek-*` 会被 Claude 当作非 Anthropic 模型剔除。
- 文件全部 UTF-8 **无 BOM**。带 BOM 会被 Claude 判为 `developer-settings-unreadable` 之类。
- Claude 退出时会重写 `claude_desktop_config.json`，所以**先完全退出 Claude 再运行脚本**更稳。

## 前置条件

- Windows 10 / 11
- 已安装 **Claude 桌面版**（Microsoft Store 版，实测 `19.39161.4.0`）
- 一个 **DeepSeek API Key**：<https://platform.deepseek.com/api_keys>（需在开放平台充值余额，按量计费）
- Windows PowerShell 5.1 或 PowerShell 7

## 使用方法

1. **完全退出 Claude**（右下角托盘图标 → 退出，别只关窗口）。
2. 右键 `install.ps1` → **使用 PowerShell 运行**，或在 PowerShell 里执行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```

3. 按提示粘贴 DeepSeek API Key（不回显）。也可以直接传参：

   ```powershell
   .\install.ps1 -ApiKey "sk-xxxxxxxx"
   ```

4. 重新打开 Claude。**模型选择器里应出现 `DeepSeek V4 Pro` / `DeepSeek Flash`**。
5. 新开一个会话发消息测试。

### 验证

`%LOCALAPPDATA%\Claude-3p\logs\main.log` 里应该能看到：

```
[custom-3p] 3P mode active { provider: 'gateway' }
[custom-3p] Model discovery: off (modelDiscoveryEnabled=false); picker = 2 (inferenceModels)
[custom-3p] inference apiHost=https://api.deepseek.com/anthropic
[custom-3p] ConfigHealth recomputed { state: 'provider_answered_a_test', provider: 'gateway' }
```

也可以直接测 DeepSeek 的兼容端点：

```powershell
$key = 'sk-...'
Invoke-RestMethod -Uri 'https://api.deepseek.com/anthropic/v1/messages' -Method Post `
  -Headers @{ Authorization = "Bearer $key"; 'anthropic-version' = '2023-06-01' } `
  -ContentType 'application/json' -Body '{"model":"claude-sonnet-4-6","max_tokens":20,"messages":[{"role":"user","content":"说\"可用\""}]}'
```

## 卸载 / 还原

先退出 Claude，然后：

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

它会根据安装时留下的 `deepseek-gateway-install.json` 精确删掉那一条配置、移除 `deploymentMode`，不碰你的聊天记录和偏好设置。做完重启 Claude 即回到标准模式。

## 常见问题

**界面还是英文？**
这一版 Claude 桌面端（`19.39161.4.0`）的 **Choose your language** 只列 11 种语言，没有中文（简体 / 繁體）；虽然安装包里已经有 `zh-Hans.json` / `zh-Hant.json` 语言包，但入口没开放。中文界面可等后续版本，或使用网页版 claude.ai。**不影响对话**：发中文它就用中文回。

**`Auto mode isn't the default for the selected model. Switched to Accept edits.`**
正常提示。Auto 权限模式是 Anthropic 官方模型专属，第三方模型会退回 `Accept edits`（可自动改文件，运行命令仍需确认）。不是报错。

**模型选择器是空的 / picker = 0**
检查 `inferenceModels` 里的 `name` 是不是写成了 `deepseek-*`（要写 Claude 模型 ID）；或者把 `modelDiscoveryEnabled` 保持为 `false`。

**401 / 鉴权失败**
`inferenceGatewayAuthScheme` 设成 `bearer`；确认 Key 有余额、没有多余空格。

**能改 `WindowsApps` 里的包来加中文吗？**
不建议，也基本做不到：Windows 11 对 `WindowsApps` 有写保护，实测管理员拿所有权 + Everyone 完全控制仍然写不进去；删除后还原也被拒，只能卸载重装。所以本项目全程不碰应用包。

## 安全与合规

- 本项目的脚本不收集、不上传任何数据；你的 API Key 只写在本机 `%LOCALAPPDATA%\Claude-3p` 的配置里，Claude 启动后会自行用 DPAPI 加密。
- 使用第三方推理后，**对话内容会发送到 DeepSeek 服务器**，请按自己的隐私要求判断内容。
- 第三方网关是 Claude 桌面端官方支持的开发者模式；本项目与 Anthropic、DeepSeek 均无关联，使用请遵守各自服务条款。

## 参考

- DeepSeek API 文档：<https://api-docs.deepseek.com/zh-cn/guides/anthropic_api/>
- DeepSeek 接入 Claude Code：<https://api-docs.deepseek.com/zh-cn/quick_start/agent_integrations/claude_code/>
- Anthropic 关于使用偏好语言的说明：<https://support.claude.com/zh-CN/articles/10769299>

## License

MIT
