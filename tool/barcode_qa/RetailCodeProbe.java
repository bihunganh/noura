package com.example.noura;

import java.io.BufferedInputStream;
import java.io.DataInputStream;

/** Test-only binary stdin harness for the exact reader used by RetailScanActivity. */
public final class RetailCodeProbe {
    public static void main(String[] args) throws Exception {
        DataInputStream input = new DataInputStream(new BufferedInputStream(System.in));
        for (;;) {
            int width = input.readInt();
            if (width == 0) return;
            int height = input.readInt();
            if (width < 0 || height <= 0 || width > 4096 || height > 4096) {
                throw new IllegalArgumentException("Invalid synthetic frame size");
            }
            byte[] y = new byte[width * height];
            input.readFully(y);
            String result = RetailCode.read(y, width, height);
            System.out.println(result == null ? "-" : result);
        }
    }
}
