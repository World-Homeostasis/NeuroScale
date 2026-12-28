import java.io.File;
import java.nio.file.Files;
import org.neuroscale.neuroscale.Delta;

// Run the exact Android decoder before uploading any patch.
public class DeltaCheck {
    public static void main(String[] args) throws Exception {
        File base = new File(args[0]), patch = new File(args[1]), apk = new File(args[2]);
        File check = File.createTempFile("delta-", ".apk");
        try {
            Delta.apply(base, patch, check, Math.toIntExact(apk.length()));
            if (Files.mismatch(apk.toPath(), check.toPath()) != -1)
                throw new IllegalStateException("APK reconstruction differs");
        } finally {
            Files.deleteIfExists(check.toPath());
        }
    }
}
