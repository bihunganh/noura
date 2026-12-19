package com.example.noura;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.hardware.Camera;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.graphics.SurfaceTexture;
import android.view.*;
import android.widget.*;

/** Private DEV scanner. Preview frames never leave this activity. */
@SuppressWarnings("deprecation")
public final class RetailScanActivity extends Activity implements TextureView.SurfaceTextureListener {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (!"com.example.noura.assistantm6dev".equals(getPackageName()) || state!=null) {
            finish();
            return;
        }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        LinearLayout box=new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setBackgroundColor(Color.BLACK);
        box.setOnApplyWindowInsetsListener((v,i)->{
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
            return i;
        });
        TextView title=new TextView(this);
        title.setText("Đặt mã vạch ở giữa khung hình. Giữ máy thẳng và đủ sáng.");
        title.setTextSize(18);
        title.setTextColor(Color.WHITE);
        title.setPadding(32,32,32,32);
        box.addView(title);
        TextureView preview=new TextureView(this);
        preview.setSurfaceTextureListener(this);
        box.addView(preview,new LinearLayout.LayoutParams(-1,0,1));
        Button stop=new Button(this);
        stop.setText("Hủy và nhập tay");
        stop.setOnClickListener(v -> { closeCamera(); finish(); });
        box.addView(stop);
        setContentView(box);
        if (!allowed()) requestPermissions(new String[]{Manifest.permission.CAMERA},803);
    }

    private boolean allowed() {
        return checkSelfPermission(Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED;
    }
    @Override public void onRequestPermissionsResult(int request,String[] names,int[] grants) {
        super.onRequestPermissionsResult(request,names,grants);
        if (request!=803) return;
        if (!allowed()) { setResult(RESULT_FIRST_USER); finish(); }
        else startPreview();
    }

    // The legacy camera sends callbacks to the looper that opened it. Serialize
    // all camera calls there, even across rapid close/reopen of the scanner.
    private static Handler cameraHandler() {
        HandlerThread worker = new HandlerThread("NouraRetailCamera");
        worker.start();
        return new Handler(worker.getLooper());
    }
    private static final Handler CAMERA = cameraHandler();

    private SurfaceTexture surface;
    private boolean resumed;
    private volatile Scan active;

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        startPreview();
    }

    @Override protected void onPause() {
        resumed = false;
        closeCamera();
        super.onPause();
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int w, int h) {
        surface = texture;
        startPreview();
    }

    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int w, int h) {}
    @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) {}

    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) {
        if (texture == surface) {
            surface = null;
            closeCamera();
        }
        // The worker still owns the preview target until stop/release completes.
        CAMERA.post(texture::release);
        return false;
    }

    private void closeCamera() {
        Scan old = active;
        active = null;
        if (old != null) CAMERA.post(old::close);
    }

    private void startPreview() {
        if (!resumed || surface == null || active != null || isFinishing() || !allowed()) return;
        Scan next = new Scan(surface, getWindowManager().getDefaultDisplay().getRotation() * 90);
        active = next;
        CAMERA.post(next::open);
    }

    private final class Scan {
        private final SurfaceTexture target;
        private final int rotation;
        // Worker-only state. No frames are kept between callbacks.
        private Camera camera;
        private String candidate;
        private int matches;
        private boolean completed;

        Scan(SurfaceTexture target, int rotation) {
            this.target = target;
            this.rotation = rotation;
        }

        void close() {
            Camera old = camera;
            camera = null;
            candidate = null;
            if (old == null) return;
            try {
                old.setPreviewCallback(null);
                old.setErrorCallback(null);
                old.stopPreview();
            } catch (RuntimeException ignored) {
                // A disconnected camera may already have stopped.
            } finally {
                try { old.release(); } catch (RuntimeException ignored) {}
            }
        }

        private void complete(String code) {
            if (completed || active != this) return;
            completed = true;
            runOnUiThread(() -> {
                if (active != this || isFinishing() || !resumed) return;
                closeCamera();
                if (code == null) setResult(RESULT_FIRST_USER + 1);
                else setResult(RESULT_OK, new Intent().putExtra("gtin", code));
                finish();
            });
        }

        void open() {
            if (active != this) return;
            try {
                Camera.CameraInfo info = new Camera.CameraInfo();
                int count = Camera.getNumberOfCameras();
                int id = 0;
                for (; id < count; id++) {
                    Camera.getCameraInfo(id, info);
                    if (info.facing == Camera.CameraInfo.CAMERA_FACING_BACK) break;
                }
                if (id == count) { complete(null); return; }
                if (active != this) return;
                camera = Camera.open(id);
                if (active != this) { close(); return; }
                camera.setErrorCallback((e, c) -> {
                    if (c == camera) complete(null);
                });
                camera.setDisplayOrientation((info.orientation + 360 - rotation) % 360);
                Camera.Parameters p = camera.getParameters();
                if (p.getSupportedFocusModes() != null &&
                        p.getSupportedFocusModes().contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                    p.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
                }
                Camera.Size best = null;
                for (Camera.Size size : p.getSupportedPreviewSizes()) {
                    if (size.width <= 1280 && (best == null || size.width > best.width)) best = size;
                }
                if (best != null) p.setPreviewSize(best.width, best.height);
                p.setPreviewFormat(android.graphics.ImageFormat.NV21);
                camera.setParameters(p);
                if (active != this) { close(); return; }
                Camera.Size size = camera.getParameters().getPreviewSize();
                camera.setPreviewTexture(target);
                camera.setPreviewCallback((frame, c) -> {
                    if (c != camera || active != this || completed) return;
                    String code = RetailCode.read(frame, size.width, size.height);
                    if (code == null) { candidate = null; matches = 0; return; }
                    matches = code.equals(candidate) ? matches + 1 : 1;
                    candidate = code;
                    if (matches >= 3) complete(code);
                });
                if (active == this) camera.startPreview();
                else close();
            } catch (Exception e) {
                close();
                complete(null);
            }
        }
    }
}
