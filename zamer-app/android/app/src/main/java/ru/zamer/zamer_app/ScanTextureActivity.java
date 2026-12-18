package ru.zamer.zamer_app;

import android.app.Activity;
import android.app.ActivityManager;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.opengl.GLES20;
import android.opengl.GLSurfaceView;
import android.opengl.GLUtils;
import android.opengl.Matrix;
import android.os.Bundle;
import android.view.Gravity;
import android.view.MotionEvent;
import android.widget.*;
import java.io.*;
import java.nio.*;
import java.util.concurrent.*;
import java.util.zip.*;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/** Local, depth-tested photo mesh viewer. No network or third-party renderer. */
public final class ScanTextureActivity extends Activity {
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private GLSurfaceView gl;
    private Renderer renderer;
    private FrameLayout content;
    private TextView status;
    private boolean resumed;
    private int dp(float v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private Button button(String text, Runnable click) {
        Button b = new Button(this); b.setText(text); b.setAllCaps(false);
        b.setTextColor(Color.WHITE); b.setOnClickListener(v -> click.run()); return b;
    }
    private TextView label(String value) {
        TextView t = new TextView(this); t.setText(value); t.setTextColor(0xffe6eeed);
        t.setGravity(Gravity.CENTER); t.setPadding(dp(12), dp(10), dp(12), dp(10)); return t;
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        getWindow().setStatusBarColor(0xff172426);
        getWindow().setNavigationBarColor(0xff172426);
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL); layout.setBackgroundColor(0xff172426);
        LinearLayout bar = new LinearLayout(this); bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.addView(button("Назад", this::finish));
        TextView title = label("Фотоскан"); title.setTextSize(17);
        bar.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        bar.addView(button("Сверху", () -> camera(true)));
        bar.addView(button("Сброс", () -> camera(false)));
        layout.addView(bar);
        content = new FrameLayout(this);
        layout.addView(content, new LinearLayout.LayoutParams(-1, 0, 1));
        status = label("Читаем 3D-модель…");
        content.addView(status, new FrameLayout.LayoutParams(-1, -1));
        TextView hint = label("1 палец — вращение · 2 пальца — сдвиг и масштаб");
        hint.setTextSize(13); layout.addView(hint);
        setContentView(layout);
        worker.submit(() -> {
            try {
                String path = getIntent().getStringExtra("path");
                File root = new File(getFilesDir(), "visual_scans").getCanonicalFile();
                if (path == null) throw new IOException("Нет фотосканa");
                File file = new File(path).getCanonicalFile();
                if (!root.equals(file.getParentFile()) || !file.getName().endsWith("_textured.zip"))
                    throw new IOException("Некорректный архив фотоскана");
                ScanTextureModel model = ScanTextureModel.read(file);
                runOnUiThread(() -> { if (!isFinishing() && !isDestroyed()) attach(file, model, hint); });
            } catch (Exception e) { report("Не удалось открыть: " + e.getMessage()); }
            catch (OutOfMemoryError e) { report("Недостаточно памяти для модели"); }
        });
    }

    private void attach(File file, ScanTextureModel model, TextView hint) {
        gl = new GLSurfaceView(this);
        gl.setEGLContextClientVersion(2);
        gl.setEGLConfigChooser(true);
        gl.setPreserveEGLContextOnPause(true);
        ActivityManager am = (ActivityManager) getSystemService(Context.ACTIVITY_SERVICE);
        int budget = am != null && (am.isLowRamDevice() || am.getMemoryClass() <= 128) ? 48 : 96;
        renderer = new Renderer(file, model, budget);
        gl.setRenderer(renderer);
        gl.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
        gl.setOnTouchListener(new Touch());
        content.addView(gl, 0, new FrameLayout.LayoutParams(-1, -1));
        // Keep loading feedback over the surface until texture upload is complete.
        status.setBackgroundColor(0xcc172426);
        hint.setText((model.data.length / 15) + " граней · " + model.batches.size()
            + " фото\n1 палец — вращение · 2 пальца — сдвиг и масштаб");
        if (!resumed) gl.onPause();
    }
    private void camera(boolean top) {
        if (gl == null) return;
        gl.queueEvent(() -> renderer.reset(top)); gl.requestRender();
    }
    private void report(String text) {
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) return;
            status.setText(text); status.setVisibility(android.view.View.VISIBLE);
        });
    }
    private void ready() {
        runOnUiThread(() -> { if (!isFinishing() && !isDestroyed()) status.setVisibility(android.view.View.GONE); });
    }
    @Override protected void onResume() { super.onResume(); resumed = true; if (gl != null) gl.onResume(); }
    @Override protected void onPause() { resumed = false; if (gl != null) gl.onPause(); super.onPause(); }
    @Override protected void onDestroy() { worker.shutdownNow(); super.onDestroy(); }

    private final class Touch implements android.view.View.OnTouchListener {
        private float x, y, span;
        private int pointers;
        @Override public boolean onTouch(android.view.View v, MotionEvent e) {
            int action = e.getActionMasked(), n = e.getPointerCount();
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) { pointers = 0; return true; }
            if (action == MotionEvent.ACTION_POINTER_UP) { pointers = 0; return true; }
            int count = Math.min(2, n);
            float nx = e.getX(), ny = e.getY(), ns = 0;
            if (count == 2) {
                nx = (nx + e.getX(1)) * 0.5f; ny = (ny + e.getY(1)) * 0.5f;
                ns = (float)Math.hypot(e.getX(1) - e.getX(), e.getY(1) - e.getY());
            }
            if (action == MotionEvent.ACTION_MOVE && pointers == count) {
                final float dx = nx - x, dy = ny - y;
                final float zoom = span > 8 && ns > 8 ? ns / span : 1f;
                final boolean pan = count == 2;
                gl.queueEvent(() -> renderer.gesture(dx, dy, pan, zoom)); gl.requestRender();
            }
            x = nx; y = ny; span = ns; pointers = count; return true;
        }
    }

    private final class Renderer implements GLSurfaceView.Renderer {
        private final File archive;
        private final ScanTextureModel model;
        private final int budget;
        private int program, vbo, pos, tex, mvpLocation, sampler, width = 1, height = 1;
        private int[] textures;
        private int loaded, targetSide;
        private boolean failed, initialized;
        private float yaw = 0.7f, pitch = 0.48f, distance;
        private final float[] focus = new float[3];
        private final float[] view = new float[16], projection = new float[16], mvp = new float[16];

        Renderer(File archive, ScanTextureModel model, int budget) {
            this.archive = archive; this.model = model; this.budget = budget;
            System.arraycopy(model.center, 0, focus, 0, 3);
            distance = model.radius * 3f;
        }
        private float fit() {
            double tangent = Math.tan(Math.toRadians(25.0)) * Math.min(1.0, (double)width / height);
            return (float)(model.radius * 1.08 / Math.sin(Math.atan(tangent)));
        }
        void reset(boolean top) {
            System.arraycopy(model.center, 0, focus, 0, 3);
            yaw = top ? 0f : 0.7f; pitch = top ? 1.565f : 0.48f; distance = fit();
        }
        void gesture(float dx, float dy, boolean pan, float zoom) {
            if (!pan) {
                yaw -= dx * 0.007f;
                pitch = Math.max(-1.54f, Math.min(1.565f, pitch + dy * 0.007f));
            } else {
                float unit = distance * 0.9326f / Math.max(1, height);
                float rx = (float)Math.cos(yaw), rz = -(float)Math.sin(yaw);
                float ux = -(float)(Math.sin(yaw) * Math.sin(pitch));
                float uy = (float)Math.cos(pitch);
                float uz = -(float)(Math.cos(yaw) * Math.sin(pitch));
                focus[0] += (-dx * rx + dy * ux) * unit;
                focus[1] += dy * uy * unit;
                focus[2] += (-dx * rz + dy * uz) * unit;
                distance = Math.max(0.06f, Math.min(fit() * 4f, distance / zoom));
            }
        }
        @Override public void onSurfaceCreated(GL10 unused, EGLConfig config) {
            loaded = 0; failed = false;
            textures = new int[model.batches.size()];
            GLES20.glClearColor(0.055f, 0.075f, 0.08f, 1f);
            GLES20.glEnable(GLES20.GL_DEPTH_TEST);
            GLES20.glDepthFunc(GLES20.GL_LEQUAL);
            GLES20.glDisable(GLES20.GL_CULL_FACE);
            try {
                program = link(
                    "attribute vec3 p; attribute vec2 t; uniform mat4 m; varying vec2 uv; void main(){uv=t; gl_Position=m*vec4(p,1.0);}",
                    "precision mediump float; varying vec2 uv; uniform sampler2D photo; void main(){gl_FragColor=texture2D(photo,uv);}"
                );
                pos = GLES20.glGetAttribLocation(program, "p");
                tex = GLES20.glGetAttribLocation(program, "t");
                mvpLocation = GLES20.glGetUniformLocation(program, "m");
                sampler = GLES20.glGetUniformLocation(program, "photo");
                int[] ids = new int[1];
                GLES20.glGenBuffers(1, ids, 0); vbo = ids[0];
                GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, vbo);
                FloatBuffer data = ByteBuffer.allocateDirect(model.data.length * 4)
                    .order(ByteOrder.nativeOrder()).asFloatBuffer();
                data.put(model.data).position(0);
                GLES20.glBufferData(GLES20.GL_ARRAY_BUFFER, model.data.length * 4, data, GLES20.GL_STATIC_DRAW);
                int[] limit = new int[1];
                GLES20.glGetIntegerv(GLES20.GL_MAX_TEXTURE_SIZE, limit, 0);
                targetSide = Math.min(Math.min(1024, limit[0]),
                    (int)Math.sqrt(budget * 1024.0 * 1024.0 / (4.0 * textures.length)));
                if (targetSide < 32) throw new IOException("Размер текстур не поддерживается");
                verifyGl("сетка");
                report("Загружаем фото 0 / " + textures.length);
            } catch (Exception | OutOfMemoryError e) { fail(e); }
        }
        @Override public void onSurfaceChanged(GL10 unused, int w, int h) {
            width = Math.max(w, 1); height = Math.max(h, 1);
            GLES20.glViewport(0, 0, width, height);
            if (!initialized) { reset(false); initialized = true; }
        }
        @Override public void onDrawFrame(GL10 unused) {
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT | GLES20.GL_DEPTH_BUFFER_BIT);
            if (failed || program == 0) return;
            // Decode/upload just one JPEG per frame; pause/back need not wait for the full archive.
            if (loaded < textures.length) {
                try {
                    textures[loaded] = upload(model.batches.get(loaded).image);
                    loaded++;
                    if (loaded == textures.length) ready();
                    else {
                        if (loaded % 6 == 0) report("Загружаем фото " + loaded + " / " + textures.length);
                        gl.requestRender();
                    }
                } catch (Exception | OutOfMemoryError e) { fail(e); return; }
            }
            float cp = (float)Math.cos(pitch);
            float ex = focus[0] + distance * cp * (float)Math.sin(yaw);
            float ey = focus[1] + distance * (float)Math.sin(pitch);
            float ez = focus[2] + distance * cp * (float)Math.cos(yaw);
            Matrix.setLookAtM(view, 0, ex, ey, ez, focus[0], focus[1], focus[2], 0, 1, 0);
            float far = Math.max(30f, distance + model.radius * 8f + 20f);
            Matrix.perspectiveM(projection, 0, 50f, (float)width / height, 0.035f, far);
            Matrix.multiplyMM(mvp, 0, projection, 0, view, 0);
            GLES20.glUseProgram(program);
            GLES20.glUniformMatrix4fv(mvpLocation, 1, false, mvp, 0);
            GLES20.glUniform1i(sampler, 0);
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
            GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, vbo);
            GLES20.glEnableVertexAttribArray(pos); GLES20.glEnableVertexAttribArray(tex);
            GLES20.glVertexAttribPointer(pos, 3, GLES20.GL_FLOAT, false, 20, 0);
            GLES20.glVertexAttribPointer(tex, 2, GLES20.GL_FLOAT, false, 20, 12);
            for (int i = 0; i < loaded; i++) {
                ScanTextureModel.Batch b = model.batches.get(i);
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textures[i]);
                GLES20.glDrawArrays(GLES20.GL_TRIANGLES, b.first, b.count);
            }
        }
        private int upload(String image) throws IOException {
            try (ZipFile zip = new ZipFile(archive)) {
                ZipEntry entry = zip.getEntry(image);
                if (entry == null) throw new IOException("Нет фото " + image);
                BitmapFactory.Options opts = new BitmapFactory.Options();
                opts.inJustDecodeBounds = true;
                try (InputStream in = zip.getInputStream(entry)) { BitmapFactory.decodeStream(in, null, opts); }
                int w = opts.outWidth, h = opts.outHeight;
                if (w < 1 || h < 1 || w > 5000 || h > 5000 || (long)w * h > 8_000_000L)
                    throw new IOException("Некорректный размер JPEG");
                opts.inJustDecodeBounds = false; opts.inPreferredConfig = Bitmap.Config.ARGB_8888;
                opts.inSampleSize = 1;
                while (Math.max(w, h) / (opts.inSampleSize * 2) >= targetSide) opts.inSampleSize *= 2;
                Bitmap bitmap;
                try (InputStream in = zip.getInputStream(entry)) { bitmap = BitmapFactory.decodeStream(in, null, opts); }
                if (bitmap == null) throw new IOException("Не удалось прочитать JPEG");
                Bitmap small = bitmap;
                try {
                    int side = Math.max(bitmap.getWidth(), bitmap.getHeight());
                    if (side > targetSide) {
                        float scale = (float)targetSide / side;
                        small = Bitmap.createScaledBitmap(bitmap, Math.max(1, Math.round(bitmap.getWidth() * scale)),
                            Math.max(1, Math.round(bitmap.getHeight() * scale)), true);
                    }
                    int[] id = new int[1];
                    GLES20.glGenTextures(1, id, 0);
                    GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, id[0]);
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
                    GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, small, 0);
                    try { verifyGl("текстура"); }
                    catch (IOException e) { GLES20.glDeleteTextures(1, id, 0); throw e; }
                    return id[0];
                } finally { if (small != bitmap) small.recycle(); bitmap.recycle(); }
            }
        }
        private void fail(Throwable e) { failed = true; report("Ошибка GPU: " + e.getMessage()); }
        private void verifyGl(String step) throws IOException {
            int err = GLES20.glGetError();
            if (err != GLES20.GL_NO_ERROR) throw new IOException(step + ": OpenGL 0x" + Integer.toHexString(err));
        }
        private int shader(int type, String src) throws IOException {
            int id = GLES20.glCreateShader(type);
            GLES20.glShaderSource(id, src); GLES20.glCompileShader(id);
            int[] ok = new int[1]; GLES20.glGetShaderiv(id, GLES20.GL_COMPILE_STATUS, ok, 0);
            if (ok[0] == 0) {
                String log = GLES20.glGetShaderInfoLog(id); GLES20.glDeleteShader(id); throw new IOException(log);
            }
            return id;
        }
        private int link(String vert, String frag) throws IOException {
            int vs = shader(GLES20.GL_VERTEX_SHADER, vert), fs = shader(GLES20.GL_FRAGMENT_SHADER, frag);
            int id = GLES20.glCreateProgram();
            GLES20.glAttachShader(id, vs); GLES20.glAttachShader(id, fs); GLES20.glLinkProgram(id);
            GLES20.glDeleteShader(vs); GLES20.glDeleteShader(fs);
            int[] ok = new int[1]; GLES20.glGetProgramiv(id, GLES20.GL_LINK_STATUS, ok, 0);
            if (ok[0] == 0) {
                String log = GLES20.glGetProgramInfoLog(id); GLES20.glDeleteProgram(id); throw new IOException(log);
            }
            return id;
        }
    }
}
