package ru.zamer.zamer_app;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.zip.*;

public final class ScanTextureModelTest {
    private static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    private static File zip(String obj) throws IOException {
        File file = File.createTempFile("zamer-test", ".zip");
        file.deleteOnExit();
        try (ZipOutputStream z = new ZipOutputStream(new FileOutputStream(file))) {
            z.putNextEntry(new ZipEntry("apartment.obj"));
            z.write(obj.getBytes(StandardCharsets.UTF_8)); z.closeEntry();
            for (String name : new String[]{"photo_0000", "photo_0001"}) {
                z.putNextEntry(new ZipEntry("textures/" + name + ".jpg"));
                z.write(new byte[]{1, 2, 3}); z.closeEntry();
            }
        }
        return file;
    }
    private static void invalid(String obj) throws IOException {
        File f = zip(obj);
        try {
            ScanTextureModel.read(f);
            throw new AssertionError("Invalid OBJ accepted");
        } catch (IOException expected) {} finally { f.delete(); }
    }
    public static void main(String[] args) throws Exception {
        String header = "# Zamer S10\nmtllib apartment.mtl\nv 0 0 0\nv 2 0 0\nv 0 2 0\nv 29 29 29\n"
            + "vt 0.1 0.2\nvt 0.5 0.8\nvt 0.8 1.0\n";
        String face = "usemtl photo_0000\nf 1/1 2/2 3/3\n";
        String second = "usemtl photo_0001\nf 3/1 2/3 1/2\n";
        File file = zip(header + face + second);
        try {
            ScanTextureModel m = ScanTextureModel.read(file);
            check(m.data.length == 30 && m.batches.size() == 2);
            check(m.batches.get(0).first == 0 && m.batches.get(1).first == 3);
            check(m.batches.get(0).count == 3 && m.batches.get(1).count == 3);
            check(m.center[0] == 1 && m.center[1] == 1 && m.center[2] == 0);
            check(Math.abs(m.radius - Math.sqrt(2)) < 0.0001);
            check(Math.abs(m.data[4] - 0.8f) < 0.0001 && m.data[9] < 0.201f);
        } finally { file.delete(); }
        invalid(header + face.replace("1/1", "99/1"));
        invalid(header + face.replace("1/1", "1/99"));
        invalid(header + face.replace("photo_0000", "photo_9999"));
        invalid(header + face + face);
        invalid(header.replace("2 0 0", "NaN 0 0") + face);
        invalid(header + "usemtl photo_0000\n");
        System.out.println("ScanTextureModel: 7 cases passed");
    }
}
