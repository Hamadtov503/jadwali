package com.hamad.jadwali;

import android.Manifest;
import android.app.Activity;
import android.app.NotificationManager;
import android.content.ActivityNotFoundException;
import android.content.ContentValues;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.ColorDrawable;
import android.graphics.pdf.PdfDocument;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;

/** يعرض صفحة جدولي (web/) من داخل التطبيق، ويضيف لها التنبيهات والحفظ في الجوال. */
public class MainActivity extends Activity {
    /** نطاق محجوز من Google لملفات التطبيقات؛ لا يخرج أي طلب له إلى الشبكة. تغييره يُفقد البيانات المحفوظة. */
    private static final String HOST = "appassets.androidplatform.net";
    private static final int SAVE = 1, NOTIFY = 2;

    private WebView web;
    private byte[] pending;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG);
        web = new WebView(this);
        web.setBackgroundColor(getColor(R.color.navy));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setTextZoom(Math.min(s.getTextZoom(), 115));   // خط أكبر يكسر شبكة الأسبوع
        web.setWebViewClient(new Client());
        web.addJavascriptInterface(new Bridge(), "Android");
        setContentView(web);
        web.loadUrl("https://" + HOST + "/index.html");
    }

    private class Client extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
            if (!HOST.equals(r.getUrl().getHost())) return null;
            String path = String.valueOf(r.getUrl().getPath()).substring(1);
            String type = path.endsWith(".html") ? "text/html" : path.endsWith(".png") ? "image/png"
                    : path.endsWith(".ttf") ? "font/ttf" : "application/json";
            try {
                return new WebResourceResponse(type, "utf-8", getAssets().open(path));
            } catch (IOException e) {
                return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found", null, new ByteArrayInputStream(new byte[0]));
            }
        }

        /** أي رابط خارجي (ملف التحديث) يفتح في المتصفح، فلا تصل صفحة أخرى إلى Bridge. */
        @Override
        public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
            if (HOST.equals(r.getUrl().getHost())) return false;
            open(new Intent(Intent.ACTION_VIEW, r.getUrl()), 0);
            return true;
        }
    }

    /** ما تناديه الصفحة باسم Android. */
    private class Bridge {
        @JavascriptInterface
        public int version() {
            return BuildConfig.VERSION_CODE;
        }

        /** انتهت شاشة البداية: أشرطة النظام بلون الصفحة. */
        @JavascriptInterface
        public void ready() {
            runOnUiThread(() -> {
                int cream = Color.rgb(0xF3, 0xEC, 0xE0);
                web.setBackgroundColor(cream);
                getWindow().setBackgroundDrawable(new ColorDrawable(cream));   // يظهر لحظة إغلاق الكيبورد
                getWindow().setStatusBarColor(cream);
                getWindow().setNavigationBarColor(cream);
                getWindow().getDecorView().setSystemUiVisibility(
                        View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
            });
        }

        @JavascriptInterface
        public void setNotices(String json) {
            Notices.set(getApplicationContext(), json);
        }

        @JavascriptInterface
        public void askNotify() {
            runOnUiThread(() -> {
                if (Build.VERSION.SDK_INT >= 33) requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, NOTIFY);
                else answerNotify();
            });
        }

        /** صورة الجدول (PNG بترميز base64): تُحفظ صورةً أو صفحة PDF بحجم A4. */
        @JavascriptInterface
        public void save(String base64, boolean pdf) {
            byte[] png = Base64.decode(base64, Base64.DEFAULT);
            runOnUiThread(() -> {
                try {
                    if (pdf) {
                        pick(toPdf(png), "application/pdf", "جدول الحصص.pdf");
                    } else if (Build.VERSION.SDK_INT >= 29) {
                        toGallery(png);
                        toast("حُفظت الصورة");
                    } else {
                        pick(png, "image/png", "جدول الحصص.png");
                    }
                } catch (IOException e) {
                    toast("تعذّر الحفظ");
                }
            });
        }
    }

    private static byte[] toPdf(byte[] png) throws IOException {
        Bitmap image = BitmapFactory.decodeByteArray(png, 0, png.length);
        int w = image.getWidth() / 3, h = image.getHeight() / 3;   // الصورة بثلاثة أضعاف نقاط الصفحة
        PdfDocument doc = new PdfDocument();
        PdfDocument.Page page = doc.startPage(new PdfDocument.PageInfo.Builder(w, h, 1).create());
        page.getCanvas().drawBitmap(image, null, new RectF(0, 0, w, h), new Paint(Paint.FILTER_BITMAP_FLAG));
        doc.finishPage(page);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        doc.writeTo(out);
        doc.close();
        return out.toByteArray();
    }

    private void toGallery(byte[] png) throws IOException {
        ContentValues v = new ContentValues();
        v.put(MediaStore.Images.Media.DISPLAY_NAME, "جدول الحصص.png");
        v.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
        v.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES);
        Uri uri = getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v);
        if (uri == null) throw new IOException();
        write(uri, png);
    }

    /** يسأل أين يُحفظ الملف، ثم يكتبه في onActivityResult. */
    private void pick(byte[] data, String type, String name) {
        pending = data;
        open(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType(type).putExtra(Intent.EXTRA_TITLE, name), SAVE);
    }

    private void open(Intent intent, int request) {
        try {
            if (request == 0) startActivity(intent);
            else startActivityForResult(intent, request);
        } catch (ActivityNotFoundException e) {
            toast("لا يوجد تطبيق يفتح هذا");
        }
    }

    private void write(Uri uri, byte[] data) throws IOException {
        try (OutputStream out = getContentResolver().openOutputStream(uri)) {
            if (out == null) throw new IOException();
            out.write(data);
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request != SAVE || pending == null) return;
        if (result == RESULT_OK && data != null && data.getData() != null) {
            try {
                write(data.getData(), pending);
                toast("حُفظ الجدول");
            } catch (IOException e) {
                toast("تعذّر الحفظ");
            }
        }
        pending = null;
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        if (request == NOTIFY) answerNotify();
    }

    private void answerNotify() {
        boolean on = getSystemService(NotificationManager.class).areNotificationsEnabled();
        if (!on) toast("اسمح لتطبيق جدولي بالإشعارات من إعدادات الجهاز");
        web.evaluateJavascript("onNotifyAnswer(" + on + ")", null);
    }

    private void toast(String text) {
        Toast.makeText(this, text, Toast.LENGTH_LONG).show();
    }

    /** الرجوع يغلق النافذة المفتوحة، وإلا يخرج من التطبيق. */
    @Override
    public void onBackPressed() {
        web.evaluateJavascript("onBack()", handled -> { if (!"true".equals(handled)) moveTaskToBack(true); });
    }

    @Override
    protected void onDestroy() {
        web.destroy();
        super.onDestroy();
    }
}
