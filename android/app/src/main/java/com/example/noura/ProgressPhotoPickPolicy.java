package com.example.noura;

import java.io.IOException;
import java.io.InputStream;
import java.util.Arrays;
import java.util.function.BooleanSupplier;
import java.util.zip.CRC32;

/** Bounded header/stream checks, not a replacement for server full decoding. */
public final class ProgressPhotoPickPolicy {
    public static final int MAX_BYTES = 10 * 1024 * 1024;
    private ProgressPhotoPickPolicy() {}
    private static void need(boolean ok) throws IOException {
        if (!ok) throw new IOException("PRIVATE_PHOTO_UNAVAILABLE");
    }
    private static int u(byte value) { return value & 255; }
    private static long word(byte[] b, int i) {
        return ((long) u(b[i]) << 24) | ((long) u(b[i+1]) << 16) | ((long) u(b[i+2]) << 8) | u(b[i+3]);
    }
    private static void dimensions(long w, long h) throws IOException {
        need(w > 0 && h > 0 && w <= Integer.MAX_VALUE && h <= Integer.MAX_VALUE && w * h <= 20_000_000L);
    }
    public static void validate(byte[] bytes) throws IOException {
        need(bytes != null && bytes.length >= 4 && bytes.length <= MAX_BYTES);
        if (bytes.length >= 33 && u(bytes[0]) == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71) {
            need(bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10 && word(bytes,8) == 13 && bytes[12] == 73 && bytes[13] == 72 && bytes[14] == 68 && bytes[15] == 82);
            CRC32 crc = new CRC32();crc.update(bytes,12,17);need(crc.getValue() == word(bytes,29));
            dimensions(word(bytes,16),word(bytes,20));return;
        }
        need(u(bytes[0]) == 255 && u(bytes[1]) == 216 && u(bytes[bytes.length-2]) == 255 && u(bytes[bytes.length-1]) == 217);
        int at = 2;
        while (at < bytes.length-2) {
            need(u(bytes[at++]) == 255);
            while (at < bytes.length && u(bytes[at]) == 255) at++;
            need(at < bytes.length);int marker = u(bytes[at++]);
            need(marker != 0 && marker != 216 && marker != 217 && marker != 218);
            need(at+2 <= bytes.length);int length = u(bytes[at])*256+u(bytes[at+1]);
            need(length >= 2 && length <= bytes.length-at);
            if (marker >= 192 && marker <= 207 && marker != 196 && marker != 200 && marker != 204) {
                need(length >= 8);dimensions(u(bytes[at+5])*256+u(bytes[at+6]),u(bytes[at+3])*256+u(bytes[at+4]));return;
            }
            at += length;
        }
        need(false);
    }
    public static byte[] readBounded(InputStream stream, BooleanSupplier canceled) throws IOException {
        need(stream != null && canceled != null && !canceled.getAsBoolean());
        byte[] buffer = new byte[MAX_BYTES+1];int size = 0;
        try {
            while (true) {
                need(!canceled.getAsBoolean() && !Thread.currentThread().isInterrupted());
                int read = stream.read(buffer,size,Math.min(65536,buffer.length-size));
                need(!canceled.getAsBoolean() && !Thread.currentThread().isInterrupted());
                if (read == -1) break;
                need(read > 0 && read <= MAX_BYTES-size);size += read;
            }
            byte[] result = Arrays.copyOf(buffer,size);
            try {validate(result);return result;} catch (IOException error) {Arrays.fill(result,(byte)0);throw error;}
        } catch (IOException | RuntimeException error) {
            throw new IOException("PRIVATE_PHOTO_UNAVAILABLE");
        } finally {Arrays.fill(buffer,(byte)0);}
    }
}
