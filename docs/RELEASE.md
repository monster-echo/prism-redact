# 《棱镜密扫 / Prism Redact》构建、签名与上架发布指南

## 1. 应用包信息

| 配置项 | 值 | 位置 |
| :--- | :--- | :--- |
| 应用名称 | 棱镜密扫 / Prism Redact | `AppScope/resources/base/element/string.json` |
| 应用包名 | `tech.zhongbei.prismredact` | `AppScope/app.json5` |
| 初始版本 | `1.0.0` (`versionCode: 1000100`) | `AppScope/app.json5` |
| SDK 目标 | `targetSdkVersion: 26.0.0` / `compatibleSdkVersion: 6.0.0(20)` | `build-profile.json5` |
| IAP 商品 IDs | `redact_pro_lifetime` (¥28)、`workbench_pro_lifetime` (¥38)、`workbench_upgrade_addon` (¥10) | `entry/src/main/ets/common/Constants.ets` |
| 最小权限 | `ohos.permission.CAMERA`（按需动态申请）、`ohos.permission.INTERNET`（仅 `@kit.IAPKit`） | `entry/src/main/module.json5` |

---

## 2. 本地前置验证与构建命令

```bash
# 1. UI 规范、主题、图标与合规静态检查
node --test tests/*.test.mjs
python3 scripts/contrast_audit.py . --config contrast-audit.json --fail-on-hardcoded --out /tmp/prism-redact-audit
python3 scripts/icon_scan.py entry/src/main/ets
./scripts/check-whatsnew.sh

# 2. 宿主机 ArkTS 单元测试与集成测试
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_HOME/tools/ohpm/bin:$PATH"
ohpm install --all
hvigorw --mode module -p module=entry@default -p product=default test --no-daemon

# 3. 本地构建产物
./scripts/build.sh debug     # 输出 entry/build/default/outputs/default/entry-default-unsigned.hap
./scripts/build.sh app       # 输出 build/outputs/default/prism-redact-default-unsigned.app
```

---

## 3. 申请 `tech.zhongbei.prismredact` 专属发布证书与 Profile

> **注意**：HarmonyOS Profile (`.p7b`) 与包名 `tech.zhongbei.prismredact` 及发布证书公钥强绑定，**不可跨应用复用**。

1. 登录 **AppGallery Connect (AGC)** → **我的应用** → 创建 HarmonyOS 应用（包名填写 `tech.zhongbei.prismredact`）。
2. 前往 **用户与访问 → 证书管理**（或 AGC 证书管理页）：
   - 使用 DevEco Studio 或 `keytool` 生成密钥库 `prismredact.p12` 与 CSR 请求文件；
   - 在 AGC 创建 **发布证书（Release）** 并下载 `.cer` 文件（例如 `prismredact.cer`）。
3. 前往 **Profile 管理** → 新建 **发布 Profile**：
   - 绑定应用 `tech.zhongbei.prismredact` 与上述发布证书，下载 `.p7b` 文件（例如 `prismredact.p7b`）。
4. 如需使用 GitHub Actions 自动上传 AGC，在 AGC **用户与访问 → API 密钥 → Connect API** 创建 API 客户端，记录：
   - `AGC_CLIENT_ID`
   - `AGC_CLIENT_SECRET`
   - `AGC_APP_ID`（在「我的应用 → 应用信息」获取）

---

## 4. 配置 GitHub Actions Secrets（CI 自动签名与发布）

在 GitHub 仓库 **Settings → Secrets and variables → Actions** 中配置以下 Secrets：

| Secret 名称 | 内容格式 | 必需性 |
| :--- | :--- | :--- |
| `HARMONY_KEYSTORE_P12` | `base64 -i prismredact.p12 \| tr -d '\n'`（单行 Base64） | 正式签名包必需 |
| `HARMONY_KEYSTORE_PASSWORD` | `.p12` 密钥库密码 | 正式签名包必需 |
| `HARMONY_KEY_ALIAS` | `.p12` 中的私钥别名 | 正式签名包必需 |
| `HARMONY_KEY_PASSWORD` | 私钥密码 | 正式签名包必需 |
| `HARMONY_CERTIFICATE_CER` | `base64 -i prismredact.cer \| tr -d '\n'`（单行 Base64） | 正式签名包必需 |
| `HARMONY_PROFILE_P7B` | `base64 -i prismredact.p7b \| tr -d '\n'`（单行 Base64） | 正式签名包必需 |
| `AGC_CLIENT_ID` | AGC Connect API Client ID | `harmony-v*` 上架必需 |
| `AGC_CLIENT_SECRET` | AGC Connect API Client Secret | `harmony-v*` 上架必需 |
| `AGC_APP_ID` | AGC 应用 APP ID | `harmony-v*` 上架必需 |

### 触发规则与降级行为

- **推送 `v*` tag（如 `git tag v1.0.0 && git push origin v1.0.0`）**：
  - 若 6 项 `HARMONY_*` Secrets 已配置：执行全量检查 → 运行 `hvigorw test` → 构建并签名 `prismredact-1.0.0.app` → 打包上传至 GitHub Release；
  - 若签名 Secrets 尚未配置：不会中断流程，输出警告并上传未签名验证包 `prismredact-1.0.0-unsigned.zip` 至 GitHub Release。
- **推送 `harmony-v*` tag（如 `harmony-v1.0.0`）**：
  - 除完成签名与 GitHub Release 外，自动触发 `publish-appgallery` Job 上传 `.app` 与 `whatsnew/{zh-CN,en-US}.txt` 到 AGC 草稿（上传与云端编译通过后，仍需在 AGC 控制台人工确认提交审核）。

---

## 5. 本地一键签名（`scripts/sign-local.sh`）

将证书文件放入 `.local/signing/`（请勿提交至 Git）：

```text
.local/signing/
├── prismredact.p12
├── prismredact.cer
└── prismredact.p7b
```

然后执行：

```bash
./scripts/build.sh app
export HARMONY_KEYSTORE_PASSWORD='***'
export HARMONY_KEY_ALIAS='***'
export HARMONY_KEY_PASSWORD='***'
./scripts/sign-local.sh
```

脚本会调用 `hap-sign-tool.jar` 完成 `sign-app` 与 `verify-app` 校验，输出已签名包至 `.local/signing/`。
