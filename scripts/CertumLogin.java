import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.HexFormat;
import net.jsign.OSUtils;
import net.jsign.jca.CertumCloudCredentials;

// Run once, before installing or invoking any packaging tools. Only this
// process needs the account credentials. Never write them to the session.
class CertumLogin {
    // Jsign 7.7 names the cache file by SHA-1(endpoint + "|" + username).
    // Rename it so subsequent invocations need neither the email nor the seed.
    static Path tokenFile(Path cache, String username) throws Exception {
        var key = ("https://cloudsign.webnotarius.pl|" + username).getBytes(StandardCharsets.UTF_8);
        var name = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-1").digest(key));
        return cache.resolve("certumcloud").resolve(name + ".json");
    }

    public static void main(String[] args) throws Exception {
        Path cache = Path.of(System.getProperty("jsign.cachedir"));
        if (!cache.isAbsolute() || !OSUtils.getCacheDirectory("jsign").toPath().equals(cache)) {
            throw new IllegalStateException("Jsign must use the dedicated temporary directory");
        }
        String email = System.getenv("CERTUM_EMAIL");
        String seed = System.getenv("CERTUM_TOTP_SECRET");
        String token = new CertumCloudCredentials(email, seed).getAccessToken();
        Files.move(tokenFile(cache, email), tokenFile(cache, "pigtail-session"));
        // An invalid Base32 seed prevents reauthentication if the cache ever
        // expires or becomes unreadable. Check compatibility before bundling.
        if (token == null || token.isBlank() ||
                !token.equals(new CertumCloudCredentials("pigtail-session", "!").getAccessToken())) {
            throw new IllegalStateException("Jsign could not reuse the signing session");
        }
    }
}
