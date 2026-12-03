package quran.hb.com.quran;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.Settings;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/**
 * Automatic offline pack installer launched when QuranHW resources are missing.
 * Downloads compressed packs into app-private filesDir/QuranHW (no storage permissions needed)
 * or lets the user point to an existing /storage/emulated/0/QuranHW folder.
 */
public class PackSetupActivity extends Activity {

    public static final String BASE_PACK_URL =
            "https://github.com/benaderh/Iqra/releases/download/packs-v1/";
    public static final String ASR_MODEL_URL =
            "https://huggingface.co/Tidzo/darten-zipformer-quran/resolve/main/zipformer_p_arabic_v3.int8.onnx";
    public static final String ASR_MODEL_FILE_NAME =
            "v2_zipformer_zipformer_p_arabic_v3.int8.onnx";

    private static final int REQ_MANAGE_STORAGE = 201;

    private TextView titleView;
    private TextView statusView;
    private TextView detailView;
    private ProgressBar progressBar;
    private Button primaryBtn;
    private Button enterAppBtn;
    private Button useExternalBtn;

    private volatile boolean isRunning = false;
    private volatile boolean isCancelled = false;
    private boolean launchedMain = false;

    private static class PackItem {
        final String id;
        final String labelAr;
        final String url;
        final String fileName;
        final boolean isZip;
        final boolean essential;

        PackItem(String id, String labelAr, String url, String fileName, boolean isZip, boolean essential) {
            this.id = id;
            this.labelAr = labelAr;
            this.url = url;
            this.fileName = fileName;
            this.isZip = isZip;
            this.essential = essential;
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        buildUi();

        if (QuranStorage.hasAllOfflinePacks(this)) {
            launchQMain();
            return;
        }

        // Start automatic download/installation immediately on first launch.
        startInstallMissingPacks();
    }

    private void buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setBackgroundColor(Color.parseColor("#0F1715"));
        int pad = dp(24);
        root.setPadding(pad, pad, pad, pad);

        titleView = new TextView(this);
        titleView.setText("إعداد بيانات المصحف والتلاوة");
        titleView.setTextColor(Color.WHITE);
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 21);
        titleView.setTypeface(null, Typeface.BOLD);
        titleView.setGravity(Gravity.CENTER);
        root.addView(titleView);

        statusView = new TextView(this);
        statusView.setText("جاري التحقق من الملفات المحلية...");
        statusView.setTextColor(Color.parseColor("#A7F3D0"));
        statusView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        statusView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams lpStatus = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lpStatus.topMargin = dp(16);
        root.addView(statusView, lpStatus);

        progressBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progressBar.setMax(1000);
        progressBar.setProgress(0);
        LinearLayout.LayoutParams lpBar = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(10));
        lpBar.topMargin = dp(20);
        root.addView(progressBar, lpBar);

        detailView = new TextView(this);
        detailView.setText("");
        detailView.setTextColor(Color.parseColor("#D1D5DB"));
        detailView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        detailView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams lpDetail = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lpDetail.topMargin = dp(10);
        root.addView(detailView, lpDetail);

        primaryBtn = new Button(this);
        primaryBtn.setText("إعادة المحاولة");
        primaryBtn.setTextColor(Color.WHITE);
        primaryBtn.setBackgroundColor(Color.parseColor("#10B981"));
        primaryBtn.setVisibility(View.GONE);
        primaryBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                startInstallMissingPacks();
            }
        });
        LinearLayout.LayoutParams lpPrimary = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lpPrimary.topMargin = dp(24);
        root.addView(primaryBtn, lpPrimary);

        enterAppBtn = new Button(this);
        enterAppBtn.setText("الدخول إلى المصحف الآن");
        enterAppBtn.setTextColor(Color.WHITE);
        enterAppBtn.setBackgroundColor(Color.parseColor("#047857"));
        enterAppBtn.setVisibility(QuranStorage.hasEssentialPacks(this) ? View.VISIBLE : View.GONE);
        enterAppBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                isCancelled = true;
                launchQMain();
            }
        });
        LinearLayout.LayoutParams lpEnter = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lpEnter.topMargin = dp(12);
        root.addView(enterAppBtn, lpEnter);

        useExternalBtn = new Button(this);
        useExternalBtn.setText("استخدام مجلد QuranHW الموجود بالهاتف");
        useExternalBtn.setTextColor(Color.parseColor("#E5E7EB"));
        useExternalBtn.setBackgroundColor(Color.parseColor("#1F2937"));
        useExternalBtn.setVisibility(shouldShowExternalButton() ? View.VISIBLE : View.GONE);
        useExternalBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                requestExternalStorageIfNeeded();
            }
        });
        LinearLayout.LayoutParams lpExt = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lpExt.topMargin = dp(12);
        root.addView(useExternalBtn, lpExt);

        setContentView(root);
    }

    private boolean shouldShowExternalButton() {
        File ext = QuranStorage.getExternalRoot();
        return ext.exists() || Build.VERSION.SDK_INT >= Build.VERSION_CODES.R;
    }

    private void requestExternalStorageIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (!Environment.isExternalStorageManager()) {
                try {
                    Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION);
                    intent.setData(Uri.parse("package:" + getPackageName()));
                    startActivityForResult(intent, REQ_MANAGE_STORAGE);
                } catch (Exception e) {
                    startActivityForResult(
                            new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
                            REQ_MANAGE_STORAGE);
                }
                return;
            }
        }
        if (QuranStorage.hasEssentialPacks(this)) {
            isCancelled = true;
            launchQMain();
        } else {
            statusView.setText("مجلد QuranHW الخارجي غير مكتمل؛ جاري التحميل التلقائي...");
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_MANAGE_STORAGE && QuranStorage.hasEssentialPacks(this)) {
            isCancelled = true;
            launchQMain();
        }
    }

    private List<PackItem> buildMissingPackQueue() {
        List<PackItem> queue = new ArrayList<PackItem>();
        if (!QuranStorage.hasPackXls(this)) {
            queue.add(new PackItem("xls", "مواقيت التلاوة (.xls)", BASE_PACK_URL + "pack_xls.zip", "pack_xls.zip", true, true));
        }
        if (!QuranStorage.hasPackFonts(this)) {
            queue.add(new PackItem("fonts", "خطوط المصحف والتفسير", BASE_PACK_URL + "pack_fonts.zip", "pack_fonts.zip", true, true));
        }
        if (!QuranStorage.hasPackHI(this)) {
            queue.add(new PackItem("hi", "صفحات مصحف حفص", BASE_PACK_URL + "pack_hi.zip", "pack_hi.zip", true, true));
        }
        if (!QuranStorage.hasPackWI(this)) {
            queue.add(new PackItem("wi", "صفحات مصحف ورش", BASE_PACK_URL + "pack_wi.zip", "pack_wi.zip", true, true));
        }
        if (!QuranStorage.hasPackAudioHA(this)) {
            queue.add(new PackItem("ha_audio", "تلاوة حفص (بدون إنترنت)", BASE_PACK_URL + "pack_ha_audio.zip", "pack_ha_audio.zip", true, false));
        }
        if (!QuranStorage.hasPackAudioWA(this)) {
            queue.add(new PackItem("wa_audio", "تلاوة ورش (بدون إنترنت)", BASE_PACK_URL + "pack_wa_audio.zip", "pack_wa_audio.zip", true, false));
        }
        if (!QuranStorage.hasAsrModel(this)) {
            queue.add(new PackItem("asr_onnx", "نموذج التلاوة الصوتية الذكي", ASR_MODEL_URL, ASR_MODEL_FILE_NAME, false, false));
        }
        return queue;
    }

    private void startInstallMissingPacks() {
        if (isRunning) return;
        isRunning = true;
        isCancelled = false;
        primaryBtn.setVisibility(View.GONE);

        new Thread(new Runnable() {
            @Override
            public void run() {
                List<PackItem> queue = buildMissingPackQueue();
                if (queue.isEmpty()) {
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            launchQMain();
                        }
                    });
                    isRunning = false;
                    return;
                }

                File rootDir = QuranStorage.getInternalRoot(PackSetupActivity.this);
                if (!rootDir.exists()) rootDir.mkdirs();

                for (int i = 0; i < queue.size(); i++) {
                    if (isCancelled) break;
                    final PackItem item = queue.get(i);
                    final int stepIndex = i + 1;
                    final int totalSteps = queue.size();

                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            statusView.setText("جاري تحميل " + item.labelAr + " (" + stepIndex + "/" + totalSteps + ")");
                            detailView.setText("جاري الاتصال...");
                            progressBar.setProgress(0);
                            if (QuranStorage.hasEssentialPacks(PackSetupActivity.this)) {
                                enterAppBtn.setVisibility(View.VISIBLE);
                            }
                        }
                    });

                    boolean ok = downloadAndExtractPack(rootDir, item, stepIndex, totalSteps);
                    if (!ok && !isCancelled) {
                        final boolean essentialsOk = QuranStorage.hasEssentialPacks(PackSetupActivity.this);
                        runOnUiThread(new Runnable() {
                            @Override
                            public void run() {
                                statusView.setText("تعذر تحميل: " + item.labelAr);
                                detailView.setText("تحقق من اتصال الإنترنت ثم أعد المحاولة.");
                                primaryBtn.setVisibility(View.VISIBLE);
                                if (essentialsOk) {
                                    enterAppBtn.setVisibility(View.VISIBLE);
                                }
                            }
                        });
                        isRunning = false;
                        return;
                    }
                }

                isRunning = false;
                if (!isCancelled) {
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            launchQMain();
                        }
                    });
                }
            }
        }).start();
    }

    private boolean downloadAndExtractPack(File rootDir, final PackItem item, int stepIndex, int totalSteps) {
        File tmpFile = new File(getCacheDir(), item.fileName + ".tmp");
        HttpURLConnection conn = null;
        InputStream in = null;
        FileOutputStream out = null;

        try {
            if (tmpFile.exists()) tmpFile.delete();

            conn = openWithRedirects(item.url, 5);
            int code = conn.getResponseCode();
            if (code < 200 || code >= 300) {
                return false;
            }

            final long totalBytes = conn.getContentLengthLong();
            in = new BufferedInputStream(conn.getInputStream(), 65536);
            out = new FileOutputStream(tmpFile);

            byte[] buf = new byte[65536];
            long received = 0;
            long lastUiUpdate = 0;
            int read;
            while ((read = in.read(buf)) != -1) {
                if (isCancelled) return false;
                out.write(buf, 0, read);
                received += read;
                long now = System.currentTimeMillis();
                if (now - lastUiUpdate >= 120) {
                    lastUiUpdate = now;
                    final long r = received;
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            if (totalBytes > 0) {
                                int permille = (int) Math.min(1000L, (r * 1000L) / totalBytes);
                                progressBar.setProgress(permille);
                                detailView.setText(String.format(
                                        Locale.US,
                                        "%.1f / %.1f MB (%d%%)",
                                        r / 1048576.0,
                                        totalBytes / 1048576.0,
                                        permille / 10));
                            } else {
                                detailView.setText(String.format(Locale.US, "%.1f MB", r / 1048576.0));
                            }
                        }
                    });
                }
            }
            out.flush();
            out.close();
            out = null;
            in.close();
            in = null;

            if (item.isZip) {
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        progressBar.setProgress(1000);
                        detailView.setText("جاري فك الضغط والتثبيت...");
                    }
                });
                extractZipSafely(tmpFile, rootDir);
            } else {
                File targetModel = new File(getFilesDir(), item.fileName);
                if (targetModel.exists()) targetModel.delete();
                if (!tmpFile.renameTo(targetModel)) {
                    copyRawFile(tmpFile, targetModel);
                }
            }
            return true;
        } catch (Exception e) {
            e.printStackTrace();
            return false;
        } finally {
            try { if (out != null) out.close(); } catch (Exception ignored) {}
            try { if (in != null) in.close(); } catch (Exception ignored) {}
            if (conn != null) conn.disconnect();
            if (tmpFile.exists()) tmpFile.delete();
        }
    }

    private void copyRawFile(File src, File dst) throws IOException {
        InputStream in = new BufferedInputStream(new FileInputStream(src), 65536);
        FileOutputStream out = new FileOutputStream(dst);
        try {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) != -1) {
                out.write(buf, 0, n);
            }
            out.flush();
        } finally {
            try { out.close(); } catch (Exception ignored) {}
            try { in.close(); } catch (Exception ignored) {}
        }
    }

    private HttpURLConnection openWithRedirects(String urlStr, int maxRedirects) throws IOException {
        String current = urlStr;
        for (int i = 0; i <= maxRedirects; i++) {
            HttpURLConnection conn = (HttpURLConnection) new URL(current).openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(15000);
            conn.setReadTimeout(30000);
            conn.setRequestProperty("User-Agent", "Iqra-Android/1.0");
            int code = conn.getResponseCode();
            if (code == HttpURLConnection.HTTP_MOVED_PERM
                    || code == HttpURLConnection.HTTP_MOVED_TEMP
                    || code == HttpURLConnection.HTTP_SEE_OTHER
                    || code == 307
                    || code == 308) {
                String location = conn.getHeaderField("Location");
                conn.disconnect();
                if (location == null || location.isEmpty()) {
                    throw new IOException("Empty redirect location");
                }
                current = new URL(new URL(current), location).toString();
                continue;
            }
            return conn;
        }
        throw new IOException("Too many redirects");
    }

    private void extractZipSafely(File zipFile, File targetRoot) throws IOException {
        String canonicalRoot = targetRoot.getCanonicalPath() + File.separator;
        ZipInputStream zis = null;
        try {
            zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile), 65536));
            byte[] buf = new byte[65536];
            ZipEntry entry;
            while ((entry = zis.getNextEntry()) != null) {
                if (isCancelled) break;
                File outFile = new File(targetRoot, entry.getName());
                String canonicalOut = outFile.getCanonicalPath();
                if (!canonicalOut.startsWith(canonicalRoot)) {
                    throw new SecurityException("Blocked unsafe zip entry: " + entry.getName());
                }
                if (entry.isDirectory()) {
                    if (!outFile.exists()) outFile.mkdirs();
                } else {
                    File parent = outFile.getParentFile();
                    if (parent != null && !parent.exists()) parent.mkdirs();
                    FileOutputStream fos = new FileOutputStream(outFile);
                    try {
                        int count;
                        while ((count = zis.read(buf)) != -1) {
                            fos.write(buf, 0, count);
                        }
                        fos.flush();
                    } finally {
                        fos.close();
                    }
                }
                zis.closeEntry();
            }
        } finally {
            if (zis != null) zis.close();
        }
    }

    private void launchQMain() {
        if (launchedMain || isFinishing()) return;
        launchedMain = true;
        Intent intent = new Intent(this, QMain.class);
        intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(intent);
        finish();
    }

    private int dp(int value) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, getResources().getDisplayMetrics()));
    }

    @Override
    protected void onDestroy() {
        isCancelled = true;
        super.onDestroy();
    }
}
