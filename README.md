# 铁记 Tieji

自用的健身记录 App（Android WebView 外壳 + 单文件前端）。这个仓库同时承担两件事：

1. **界面热更新的源**：手机上的 App 启动时读 `version.json`，发现有新版就下载 `index.html` 换上，不用重新装包。
2. **源码存档**：前端、Android 外壳、打包脚本、数据库建表脚本都在这里。

## 目录

```
index.html                前端整包（App 实际加载的就是它，也是热更新下载的文件）
version.json              版本清单：ver / size / md5 / at / note（App 先读它，1KB）
app/                      Android 外壳工程（AndroidManifest.xml、src、res）
tools/pkwall/             吃播对战墙的源码（css / html / js）与注入脚本
tools/build.sh            本地打 APK（需要 JDK17 + Android SDK）
tools/publish.sh          一键发布：同步 index.html → 生成 version.json → 提交推送
db/组队.sql               组队功能所需的数据表
```

## 怎么发一版新界面

```bash
# 1. 改前端（源文件在聊天目录里的 铁记.html，同时把里面的 APP_VER 加 1）
# 2. 发布
bash tools/publish.sh ../铁记.html "这次改了什么"
```

`publish.sh` 会做三件事：把源文件复制成 `index.html`、按里面的 `APP_VER` 重写 `version.json`、提交并推送。
推上去之后 `.github/workflows/refresh-cdn.yml` 会自动校验版本号与 md5，并刷新 jsDelivr 缓存，手机下次打开就能拿到新版。

## App 侧的取数顺序

外壳里写死了 4 个源，依次尝试，5～6 秒没响应就换下一个：

| 顺序 | 地址 | 说明 |
|---|---|---|
| 1 | `https://cdn.jsdelivr.net/gh/hutaotao1/Tieji@main/` | 国内一般能通，push 后由 Actions 主动刷缓存 |
| 2 | `https://hutaotao1.github.io/Tieji/` | GitHub Pages，缓存约 10 分钟 |
| 3 | `https://raw.githubusercontent.com/hutaotao1/Tieji/main/` | 直连 GitHub，国内时通时不通 |
| 4 | `.../tieji-app/`（Supabase Storage） | 老的兜底源，GitHub 全挂时才用 |

每个源都是先取 `version.json` 比对版本，只有确实更新才下载 3MB 的 `index.html`，避免每次启动白跑流量。

## 本地打包 APK

需要 JDK17 与 Android SDK（build-tools 34、platform android-34）：

```bash
bash tools/build.sh          # 产物在上级目录的 铁记.apk
```

签名用的是工程里的 `debug.jks`（没有提交到仓库）。如果要让 GitHub Actions 云端出包，把 keystore 以 base64 存进仓库 Secrets（`KEYSTORE_B64`、`KEYSTORE_PASS`、`KEY_ALIAS`），再启用 `build-apk.yml`。
