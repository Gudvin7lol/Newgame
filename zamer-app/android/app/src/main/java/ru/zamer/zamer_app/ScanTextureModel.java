package ru.zamer.zamer_app;

import java.io.*;
import java.util.*;
import java.util.zip.*;

/** Reader for Zamer's generated S10 OBJ subset, not a general OBJ importer. */
final class ScanTextureModel {
    static final int MAX_FACES = 180000, MAX_VERTICES = 120000, MAX_TEXTURES = 160;
    static final class Batch {
        final String image;
        final int first, count;
        Batch(String image, int first, int count) {
            this.image = image; this.first = first; this.count = count;
        }
    }
    final float[] data;  // position XYZ, Android bitmap UV; three unique corners per face
    final List<Batch> batches;
    final float[] center;
    final float radius;
    private ScanTextureModel(float[] data, List<Batch> batches, float[] center, float radius) {
        this.data = data; this.batches = Collections.unmodifiableList(batches);
        this.center = center; this.radius = radius;
    }

    static ScanTextureModel read(File file) throws IOException {
        if (!file.isFile() || file.length() > 200_000_000L) throw new IOException("Недоступный архив");
        try (ZipFile zip = new ZipFile(file)) {
            ZipEntry obj = zip.getEntry("apartment.obj");
            if (obj == null || obj.getSize() < 0 || obj.getSize() > 65_000_000L)
                throw new IOException("Нет подходящей OBJ-сетки");
            float[] positions = new float[MAX_VERTICES * 3];
            float[] uv = new float[MAX_FACES * 6];
            float[] vertices = new float[MAX_FACES * 15];
            int pCount = 0, uvCount = 0, used = 0, start = 0;
            String material = null;
            Set<String> seen = new HashSet<>();
            List<Batch> batches = new ArrayList<>();
            float[] lo = {Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY};
            float[] hi = {Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY};
            try (BufferedReader r = new BufferedReader(new InputStreamReader(zip.getInputStream(obj), "UTF-8"))) {
                String line;
                while ((line = r.readLine()) != null) {
                    if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
                    if (line.length() > 1024) throw new IOException("Слишком длинная строка OBJ");
                    if (line.isEmpty() || line.charAt(0) == '#' || line.startsWith("mtllib ")) continue;
                    String[] s = line.split(" +");
                    switch (s[0]) {
                        case "v":
                            require(s.length == 4 && pCount < MAX_VERTICES && material == null);
                            for (int j = 0; j < 3; j++) positions[pCount * 3 + j] = number(s[j + 1], -30f, 30f);
                            pCount++;
                            break;
                        case "vt":
                            require(s.length == 3 && uvCount < MAX_FACES * 3 && material == null);
                            uv[uvCount * 2] = number(s[1], 0, 1);
                            uv[uvCount * 2 + 1] = 1f - number(s[2], 0, 1);
                            uvCount++;
                            break;
                        case "usemtl":
                            require(s.length == 2 && s[1].matches("photo_[0-9]{4}") && seen.size() < MAX_TEXTURES);
                            if (material != null) {
                                require(used > start);
                                batches.add(new Batch(material, start / 5, (used - start) / 5));
                            }
                            require(seen.add(s[1]));
                            material = "textures/" + s[1] + ".jpg";
                            ZipEntry image = zip.getEntry(material);
                            require(image != null && image.getSize() > 0 && image.getSize() <= 12_000_000L);
                            start = used;
                            break;
                        case "f":
                            require(s.length == 4 && material != null && used <= vertices.length - 15);
                            for (int k = 1; k <= 3; k++) {
                                String[] pair = s[k].split("/", -1);
                                require(pair.length == 2);
                                int p = Integer.parseInt(pair[0]) - 1, t = Integer.parseInt(pair[1]) - 1;
                                require(p >= 0 && p < pCount && t >= 0 && t < uvCount);
                                for (int j = 0; j < 3; j++) {
                                    float v = positions[p * 3 + j];
                                    lo[j] = Math.min(lo[j], v); hi[j] = Math.max(hi[j], v);
                                    vertices[used++] = v;
                                }
                                vertices[used++] = uv[t * 2]; vertices[used++] = uv[t * 2 + 1];
                            }
                            break;
                        default: throw new IOException("Неподдерживаемая строка OBJ: " + s[0]);
                    }
                }
            } catch (NumberFormatException e) { throw new IOException("Некорректное число OBJ", e); }
            require(material != null && used > start);
            batches.add(new Batch(material, start / 5, (used - start) / 5));
            float[] center = new float[3];
            float sum = 0;
            for (int j = 0; j < 3; j++) {
                center[j] = (lo[j] + hi[j]) / 2f;
                float extent = (hi[j] - lo[j]) / 2f;
                sum += extent * extent;
            }
            return new ScanTextureModel(Arrays.copyOf(vertices, used), batches, center,
                Math.max(0.1f, (float)Math.sqrt(sum)));
        }
    }
    private static void require(boolean valid) throws IOException {
        if (!valid) throw new IOException("Некорректная или слишком большая текстурная сетка");
    }
    private static float number(String s, float min, float max) throws IOException {
        float v = Float.parseFloat(s);
        require(!Float.isNaN(v) && !Float.isInfinite(v) && v >= min && v <= max);
        return v;
    }
}
