package cn.tieji.log;

import android.app.Activity;
import android.content.ContentValues;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebViewClient;
import android.widget.Toast;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;

public class MainActivity extends Activity {

    private static final int REQ_FILE = 1001;
    private static final String BASE_URL = "https://tieji.app/";
    /** App 外壳版本，界面里「安装包版本」显示这个 */
    private static final String APP_VER = "2.3.1";
    /** 云端热更新源：GitHub 主仓 + 镜像，按顺序试，谁通用谁；最后一条是老的 Supabase 兜底 */
    private static final String[] REMOTE_BASES = new String[]{
            "https://kfmbzvhsohcilmeoiocc.supabase.co/storage/v1/object/public/tieji-app/",
            "https://cdn.jsdelivr.net/gh/hutaotao1/Tieji@main/",
            "https://fastly.jsdelivr.net/gh/hutaotao1/Tieji@main/",
            "https://gcore.jsdelivr.net/gh/hutaotao1/Tieji@main/",
            "https://hutaotao1.github.io/Tieji/",
            "https://raw.githubusercontent.com/hutaotao1/Tieji/main/",
            "https://gh-proxy.com/https://raw.githubusercontent.com/hutaotao1/Tieji/main/",
            "https://ghfast.top/https://raw.githubusercontent.com/hutaotao1/Tieji/main/"
    };

    private WebView web;
    private ValueCallback<Uri[]> filePathCallback;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#0E1116"));
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.setVerticalScrollBarEnabled(false);
        setContentView(web);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(true);
        s.setTextZoom(100);
        s.setSupportZoom(false);
        s.setUseWideViewPort(false);
        s.setLoadWithOverviewMode(false);
        /* 吃播的桌宠是静音透明视频，必须允许无手势自动播放，否则 WebView 里宠物只出一帧 */
        try { s.setMediaPlaybackRequiresUserGesture(false); } catch (Throwable ignored) { }

        web.setWebViewClient(new WebViewClient() {
            /* 动作图片本地缓存：命中直接读手机文件（秒开、可离线），
               未命中先放行让 WebView 自己下，同时后台存一份，第二次就快了 */
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest req) {
                try {
                    String u = req.getUrl().toString();
                    if (u == null || !u.startsWith("http")) return null;
                    String lower = u.toLowerCase();
                    if (!(lower.endsWith(".gif") || lower.endsWith(".jpg")
                            || lower.endsWith(".jpeg") || lower.endsWith(".png"))) return null;
                    if (lower.startsWith(BASE_URL + "sp/")) {
                        String name = u.substring(u.lastIndexOf('/') + 1);
                        try {
                            InputStream is = getAssets().open("sp/" + name);
                            return new WebResourceResponse("image/webp", null, is);
                        } catch (Throwable ignore) {
                            return null;
                        }
                    }
                    if (!lower.contains("exercises-dataset")) return null;
                    final File f = imgCacheFile(u);
                    if (f.exists() && f.length() > 300) {
                        return new WebResourceResponse(mimeOf(lower), null, new FileInputStream(f));
                    }
                    final String key = f.getName();
                    if (CACHING.add(key)) {
                        new Thread(new Runnable() {
                            public void run() {
                                try { downloadTo(u, f); } catch (Throwable ignored) { }
                                CACHING.remove(key);
                            }
                        }).start();
                    }
                    return null;
                } catch (Throwable t) {
                    return null;
                }
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
                if (filePathCallback != null) {
                    filePathCallback.onReceiveValue(null);
                }
                filePathCallback = cb;
                boolean multi = p != null && p.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE;
                String[] acc = (p != null) ? p.getAcceptTypes() : null;
                String tp = "*/*";
                if (acc != null && acc.length > 0 && acc[0] != null && acc[0].length() > 0) tp = acc[0];
                boolean img = tp.startsWith("image/");
                Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                i.addCategory(Intent.CATEGORY_OPENABLE);
                i.setType(tp);
                if (multi) i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                try {
                    startActivityForResult(Intent.createChooser(i, img ? "选择图片" : "选择文件"), REQ_FILE);
                } catch (Exception e) {
                    filePathCallback = null;
                    return false;
                }
                return true;
            }
        });

        web.addJavascriptInterface(new Bridge(), "Android");

        web.loadDataWithBaseURL(BASE_URL, loadStartupHtml(), "text/html", "utf-8", null);

        Thread t = new Thread(new Runnable() {
            public void run() {
                try {
                    checkRemote();
                } catch (Throwable ignored) {
                }
            }
        });
        t.setDaemon(true);
        t.start();
    }

    /* ---------- 图片磁盘缓存 ---------- */
    private static final Set<String> CACHING = Collections.synchronizedSet(new HashSet<String>());

    private File imgDir() {
        File d = new File(getFilesDir(), "img");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    private File imgCacheFile(String url) {
        String ext = url.toLowerCase().endsWith(".gif") ? ".gif"
                : url.toLowerCase().endsWith(".png") ? ".png" : ".jpg";
        return new File(imgDir(), md5hex(url) + ext);
    }

    private static String mimeOf(String lower) {
        if (lower.endsWith(".gif")) return "image/gif";
        if (lower.endsWith(".png")) return "image/png";
        return "image/jpeg";
    }

    private static String md5hex(String str) {
        try {
            MessageDigest md = MessageDigest.getInstance("MD5");
            byte[] b = md.digest(str.getBytes("UTF-8"));
            StringBuilder sb = new StringBuilder();
            for (byte x : b) sb.append(String.format("%02x", x));
            return sb.toString();
        } catch (Throwable t) {
            return "x" + str.hashCode();
        }
    }

    private void downloadTo(String url, File dest) {
        HttpURLConnection c = null;
        InputStream in = null;
        FileOutputStream out = null;
        File tmp = new File(dest.getPath() + ".tmp");
        try {
            URL u = new URL(url);
            c = (HttpURLConnection) u.openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(15000);
            c.setInstanceFollowRedirects(true);
            c.setRequestProperty("User-Agent", "Mozilla/5.0");
            int code = c.getResponseCode();
            if (code != 200) return;
            long len = c.getContentLength();
            if (len > 4 * 1024 * 1024) return;
            in = c.getInputStream();
            out = new FileOutputStream(tmp);
            byte[] buf = new byte[8192];
            int n, total = 0;
            while ((n = in.read(buf)) > 0) {
                out.write(buf, 0, n);
                total += n;
                if (total > 6 * 1024 * 1024) break;
            }
            out.flush();
            out.close();
            out = null;
            if (tmp.length() > 300) {
                if (dest.exists()) dest.delete();
                tmp.renameTo(dest);
            } else {
                tmp.delete();
            }
        } catch (Throwable ignored) {
        } finally {
            try { if (out != null) out.close(); } catch (Throwable e) { }
            try { if (in != null) in.close(); } catch (Throwable e) { }
            if (c != null) c.disconnect();
            if (tmp.exists() && !dest.exists()) tmp.delete();
        }
    }

    /* ---------- 本地界面文件：优先用上次热更下来的，异常时回落到内置 ---------- */
    private File cacheFile() {
        return new File(getFilesDir(), "app.html");
    }

    private String loadStartupHtml() {
        try {
            File f = cacheFile();
            if (f.exists() && f.length() > 40000) {
                String str = readFile(f);
                if (str != null && str.contains("</html>")) return str;
            }
        } catch (Throwable ignored) {
        }
        return readAsset();
    }

    private String readFile(File f) throws IOException {
        InputStream in = new java.io.FileInputStream(f);
        try {
            return readAll(in);
        } finally {
            in.close();
        }
    }

    private String readAll(InputStream in) throws IOException {
        BufferedReader r = new BufferedReader(new InputStreamReader(in, "utf-8"));
        StringBuilder sb = new StringBuilder(120000);
        String line;
        while ((line = r.readLine()) != null) {
            sb.append(line).append('\n');
        }
        r.close();
        return sb.toString();
    }

    private String md5(String s) {
        try {
            MessageDigest md = MessageDigest.getInstance("MD5");
            byte[] b = md.digest(s.getBytes("utf-8"));
            StringBuilder sb = new StringBuilder();
            for (byte x : b) sb.append(String.format("%02x", x));
            return sb.toString();
        } catch (Exception e) {
            return "len" + s.length();
        }
    }

    /* ---------- 后台检查云端：先读 1KB 的 version.json，真有新版才下 3MB 的界面 ---------- */
    private String fetchText(String url, int connectMs, int readMs) {
        HttpURLConnection c = null;
        try {
            URL u = new URL(url);
            c = (HttpURLConnection) u.openConnection();
            c.setConnectTimeout(connectMs);
            c.setReadTimeout(readMs);
            c.setInstanceFollowRedirects(true);
            c.setRequestProperty("Accept", "*/*");
            c.setRequestProperty("User-Agent", "TiejiApp/2.1");
            c.setRequestProperty("Cache-Control", "no-cache");
            if (c.getResponseCode() != 200) return null;
            return readAll(c.getInputStream());
        } catch (Throwable e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    private String verOf(String html) {
        if (html == null) return null;
        java.util.regex.Matcher m = java.util.regex.Pattern
                .compile("APP_VER\\s*=\\s*'([0-9.]+)'").matcher(html);
        return m.find() ? m.group(1) : null;
    }

    private String verField(String json) {
        if (json == null) return null;
        java.util.regex.Matcher m = java.util.regex.Pattern
                .compile("\"ver\"\\s*:\\s*\"([0-9.]+)\"").matcher(json);
        return m.find() ? m.group(1) : null;
    }

    private int parseIntSafe(String v) {
        try { return Integer.parseInt(v.trim()); } catch (Exception e) { return 0; }
    }

    private int cmpVer(String a, String b) {
        String[] pa = a.split("\\."), pb = b.split("\\.");
        for (int i = 0; i < 3; i++) {
            int x = i < pa.length ? parseIntSafe(pa[i]) : 0;
            int y = i < pb.length ? parseIntSafe(pb[i]) : 0;
            if (x > y) return 1;
            if (x < y) return -1;
        }
        return 0;
    }

    private static final java.util.concurrent.atomic.AtomicBoolean CHECKING =
            new java.util.concurrent.atomic.AtomicBoolean(false);

    private void checkRemote() {
        if (!CHECKING.compareAndSet(false, true)) return;
        boolean ok = false;
        try { ok = doCheckRemote(); } catch (Throwable ignored) { }
        finally { CHECKING.set(false); }
        if (!ok) { /* 没新版或网络不通，静默 */ }
    }

    private boolean doCheckRemote() {
        final String local = loadStartupHtml();
        final String localVer = verOf(local);
        final String localMd5 = md5(local);
        final long now = System.currentTimeMillis();
        final java.util.concurrent.atomic.AtomicBoolean done =
                new java.util.concurrent.atomic.AtomicBoolean(false);
        final java.util.concurrent.CountDownLatch latch =
                new java.util.concurrent.CountDownLatch(REMOTE_BASES.length);
        /* 多源并发抢：谁先下完用谁，慢源/死源不再拖后面的源等超时 */
        for (int i = 0; i < REMOTE_BASES.length; i++) {
            final String base = REMOTE_BASES[i];
            Thread t = new Thread(new Runnable() {
                public void run() {
                    try {
                        if (done.get()) return;
                        String rv = verField(fetchText(base + "version.json?t=" + now, 4000, 5000));
                        if (rv != null) {
                            if (localVer != null && cmpVer(rv, localVer) <= 0) return;
                        } else {
                            /* 这个源没有版本文件（老桶/内容过期）：直接跳过，别白下几 MB 旧界面 */
                            return;
                        }
                        String body = fetchText(base + "index.html?t=" + now, 5000, 60000);
                        if (body == null || body.length() < 40000 || body.indexOf("</html>") < 0) return;
                        String bv = verOf(body);
                        if (bv != null && localVer != null && cmpVer(bv, localVer) <= 0) return;
                        if (bv != null && rv != null && !bv.equals(rv)) return;
                        if (md5(body).equals(localMd5)) return;
                        if (done.compareAndSet(false, true)) applyHtml(body, bv);
                    } catch (Throwable ignored) {
                    } finally {
                        latch.countDown();
                    }
                }
            });
            t.setDaemon(true);
            t.start();
        }
        try {
            latch.await(120, java.util.concurrent.TimeUnit.SECONDS);
        } catch (Throwable ignored) {
        }
        return done.get();
    }

    private void applyHtml(final String body, final String ver) {
        try {
            File tmp = new File(getFilesDir(), "app.tmp");
            FileOutputStream fo = new FileOutputStream(tmp);
            fo.write(body.getBytes("utf-8"));
            fo.flush();
            fo.close();

            File f = cacheFile();
            if (f.exists() && !f.delete()) return;
            if (!tmp.renameTo(f)) return;

            runOnUiThread(new Runnable() {
                public void run() {
                    web.loadDataWithBaseURL(BASE_URL, body, "text/html", "utf-8", null);
                    Toast.makeText(MainActivity.this, "界面已更新 " + (ver == null ? "" : ver), Toast.LENGTH_SHORT).show();
                }
            });
        } catch (Throwable ignored) {
        }
    }

    private String readAsset() {
        try {
            InputStream in = getAssets().open("index.html");
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int r;
            while ((r = in.read(buf)) > 0) {
                bos.write(buf, 0, r);
            }
            in.close();
            return bos.toString("utf-8");
        } catch (Exception e) {
            return "<html><body style='background:#0E1116;color:#E8EDF2;font-family:sans-serif;padding:24px'>"
                    + "数据文件读取失败，请重新安装。</body></html>";
        }
    }

    public class Bridge {
        @JavascriptInterface
        public String appVersion() {
            return APP_VER;
        }

        /* 用系统浏览器/下载器打开链接：用来下载新安装包 */
        @JavascriptInterface
        public void openUrl(String url) {
            try {
                if (url == null || url.length() < 8) return;
                Intent it = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                startActivity(it);
            } catch (Throwable ignored) {
            }
        }

        @JavascriptInterface
        public void checkUpdateNow() {
            Thread t = new Thread(new Runnable() {
                public void run() {
                    if (!CHECKING.compareAndSet(false, true)) return;
                    boolean ok = false;
                    try {
                        ok = doCheckRemote();
                    } catch (Throwable ignored) {
                    } finally {
                        CHECKING.set(false);
                    }
                    final boolean got = ok;
                    runOnUiThread(new Runnable() {
                        public void run() {
                            if (!got) Toast.makeText(MainActivity.this,
                                    "已是最新界面（或网络不通）", Toast.LENGTH_SHORT).show();
                        }
                    });
                }
            });
            t.setDaemon(true);
            t.start();
        }

        @JavascriptInterface
        public boolean saveFile(String name, String content) {
            try {
                if (Build.VERSION.SDK_INT >= 29) {
                    ContentValues cv = new ContentValues();
                    cv.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
                    cv.put(MediaStore.MediaColumns.MIME_TYPE, "application/json");
                    cv.put(MediaStore.MediaColumns.RELATIVE_PATH,
                            Environment.DIRECTORY_DOWNLOADS + "/铁记");
                    Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                    if (uri == null) return false;
                    OutputStream os = getContentResolver().openOutputStream(uri);
                    if (os == null) return false;
                    os.write(content.getBytes("utf-8"));
                    os.flush();
                    os.close();
                } else {
                    File dir = new File(Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_DOWNLOADS), "铁记");
                    dir.mkdirs();
                    FileOutputStream fo = new FileOutputStream(new File(dir, name));
                    fo.write(content.getBytes("utf-8"));
                    fo.flush();
                    fo.close();
                }
                toast("已导出到 下载/铁记/" + name);
                return true;
            } catch (Exception e) {
                toast("导出失败：" + e.getMessage());
                return false;
            }
        }

        private void toast(final String msg) {
            runOnUiThread(new Runnable() {
                public void run() {
                    Toast.makeText(MainActivity.this, msg, Toast.LENGTH_LONG).show();
                }
            });
        }
    }

    @Override
    protected void onActivityResult(int req, int res, Intent data) {
        if (req == REQ_FILE) {
            Uri[] out = null;
            if (data != null && res == RESULT_OK) {
                if (data.getClipData() != null) {
                    int n = data.getClipData().getItemCount();
                    out = new Uri[n];
                    for (int k = 0; k < n; k++) out[k] = data.getClipData().getItemAt(k).getUri();
                } else if (data.getData() != null) {
                    out = new Uri[]{data.getData()};
                }
            }
            if (filePathCallback != null) {
                filePathCallback.onReceiveValue(out);
                filePathCallback = null;
            }
            return;
        }
        super.onActivityResult(req, res, data);
    }

    @Override
    public void onBackPressed() {
        if (web != null && web.canGoBack()) {
            web.goBack();
            return;
        }
        super.onBackPressed();
    }

    @Override
    protected void onPause() {
        if (web != null) web.onPause();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) web.onResume();
    }
}
