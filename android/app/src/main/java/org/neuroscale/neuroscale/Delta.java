// 只负责从指定基包合成临时文件。完整包摘要由 Dart 复核，安装前另验包名、版本及签名。
package org.neuroscale.neuroscale;

import java.io.*;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.zip.GZIPInputStream;

/** NSD1: gzip of magic, base SHA-256, output length and interleaved
 * (absolute base offset, diff length, literal length, diff, literal) records.
 * Integers are big-endian int32. Only fixed-size buffers are allocated. */
public final class Delta {
    private Delta() {}

    public static void apply(File base, File patch, File target, int size)
            throws IOException, GeneralSecurityException {
        if (size <= 0 || size > 150 * 1024 * 1024) throw new IOException("size");
        byte[] src = new byte[65536], buf = new byte[src.length];
        try (RandomAccessFile old = new RandomAccessFile(base, "r");
             InputStream input = new BufferedInputStream(new FileInputStream(patch));
             DataInputStream in = new DataInputStream(new BufferedInputStream(new GZIPInputStream(input, 32768)))) {
            if (in.readInt() != 0x4e534431) throw new IOException("format");
            byte[] expected = new byte[32];
            in.readFully(expected);
            if (in.readInt() != size) throw new IOException("target");
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            int count;
            while ((count = old.read(src)) != -1) digest.update(src, 0, count);
            if (!MessageDigest.isEqual(expected, digest.digest())) throw new IOException("base");
            try (OutputStream out = new BufferedOutputStream(new FileOutputStream(target))) {
                int remaining = size, records = 0;
                long baseLength = old.length();
                while (remaining > 0) {
                    int offset = in.readInt(), diff = in.readInt(), literal = in.readInt();
                    if (++records > 1000000 || offset < 0 || diff < 0 || literal < 0 ||
                            (long) offset + diff > baseLength || (long) diff + literal > remaining ||
                            (diff == 0 && literal == 0)) throw new IOException("range");
                    remaining -= diff + literal;
                    if (diff > 0) old.seek(offset);
                    while (diff > 0) {
                        int n = Math.min(diff, buf.length);
                        old.readFully(src, 0, n);
                        in.readFully(buf, 0, n);
                        for (int i = 0; i < n; i++) buf[i] += src[i];
                        out.write(buf, 0, n);
                        diff -= n;
                    }
                    while (literal > 0) {
                        int n = Math.min(literal, buf.length);
                        in.readFully(buf, 0, n);
                        out.write(buf, 0, n);
                        literal -= n;
                    }
                }
                if (in.read() != -1) throw new IOException("trailing data");
            }
        }
    }
}
