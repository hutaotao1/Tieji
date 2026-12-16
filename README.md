# 铁记 · GitHub 托管

安卓健身记录 App，前端是单文件 `index.html`（就是 `铁记.html`），外面套一个 WebView 壳。

## 目录

| 路径 | 作用 |
| --- | --- |
| `index.html` | 前端主体（改界面就改这个，改完跑 `tools/publish.sh`） |
| `version.json` | 热更新版本清单（ver / size / md5） |
| `apk.json` | 安装包版本清单（ver / size / md5 / 下载地址），Actions 打完包自动写 |
| `app/` | Android 工程（Manifest、Java、res、精灵图压缩包） |
| `tools/build.sh` | 打 APK（本地和 CI 通用） |
| `tools/publish.sh` | 发布前端：同步 index.html → 重写 version.json → 提交推送 |
| `db/组队.sql` | 组队相关表结构 |

## 只改界面（不用装 Android 工具）

```bash
bash tools/publish.sh ../铁记.html "这次改了什么"
```

推上去后 `refresh-cdn` 会自动校验 md5 并清 jsDelivr 缓存，手机下次检查更新就能拿到。

## 出 APK

改 `app/AndroidManifest.xml` 的 `versionCode/versionName`，推 main（或手动 Actions → build-apk → Run workflow）即可：

- Actions 拉代码 → 用 Secret 里的签名还原 `app/debug.jks` → `tools/build.sh` → 产物挂到 `Release v<versionName>` → 自动生成 `apk.json`
- 手机端「我的 → 检查更新」会看到「下载新版安装包」按钮，点它走系统浏览器下载安装（签名一致，覆盖安装不丢记录）

需要的 Secrets：`KEYSTORE_B64`（debug.jks 的 base64）、`KEYSTORE_PASS`、`KEY_PASS`。

## 热更新地址（前端按顺序试）

1. `https://cdn.jsdelivr.net/gh/hutaotao1/Tieji@main/`
2. `https://hutaotao1.github.io/Tieji/`
3. `https://raw.githubusercontent.com/hutaotao1/Tieji/main/`
4. Supabase（老源，兜底）
