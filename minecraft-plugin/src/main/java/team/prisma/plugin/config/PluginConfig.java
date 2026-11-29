package team.prisma.plugin.config;

import org.bukkit.configuration.file.FileConfiguration;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.nio.file.Files;

public record PluginConfig(
    String supabaseUrl,
    String serviceRoleKey,
    String serverName,
    int moderationPollIntervalSeconds,
    int httpTimeoutSeconds,
    int authTimeoutSeconds
) {
    /**
     * Writes the bundled template to {@code config.yml} on the first start.
     * The real config.yml is never shipped in the JAR (it holds the service-role key), so Bukkit's
     * saveDefaultConfig() has nothing to copy; without this the plugin dir stays empty and the owner has to guess the format.
     *
     * @return true when a new file was written, false when one already exists or the template is missing
     */
    public static boolean ensureConfigFile(File dataFolder, InputStream template) throws IOException {
        try (InputStream in = template) {
            File target = new File(dataFolder, "config.yml");
            if (target.exists() || in == null) return false;
            Files.createDirectories(dataFolder.toPath());
            Files.copy(in, target.toPath());
            return true;
        }
    }

    public static PluginConfig from(FileConfiguration cfg) {
        String url = cfg.getString("supabase.url", "");
        String key = cfg.getString("supabase.service-role-key", "");
        URI parsedUrl;
        try {
            parsedUrl = URI.create(url);
        } catch (IllegalArgumentException e) {
            parsedUrl = null;
        }
        if (parsedUrl == null
            || (!"https".equalsIgnoreCase(parsedUrl.getScheme()) && !"http".equalsIgnoreCase(parsedUrl.getScheme()))
            || parsedUrl.getHost() == null
            || url.toUpperCase().contains("YOUR-PROJECT")
            || url.toUpperCase().contains("YOUR_PROJECT")
            || key.isBlank()
            || key.contains("YOUR_SUPABASE")
            || key.length() < 32) {
            throw new IllegalStateException(
                "config.yml не заполнен: укажите настоящие supabase.url и supabase.service-role-key " +
                "в plugins/PrismaPlugin/config.yml и перезапустите сервер. " +
                "(config.yml is invalid -- set a real Supabase URL and service-role key, then restart.)"
            );
        }
        return new PluginConfig(
            url.replaceAll("/+$", ""),
            key,
            cfg.getString("server-name", "primary").trim().isBlank() ? "primary" : cfg.getString("server-name", "primary").trim(),
            Math.min(300, Math.max(5, cfg.getInt("moderation-poll-interval-seconds", 20))),
            Math.min(60, Math.max(3, cfg.getInt("http-timeout-seconds", 8))),
            Math.min(600, Math.max(30, cfg.getInt("auth-timeout-seconds", 120)))
        );
    }
}