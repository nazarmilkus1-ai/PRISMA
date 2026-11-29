package team.prisma.plugin.config;

import org.bukkit.configuration.file.YamlConfiguration;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

import static org.junit.jupiter.api.Assertions.*;

class PluginConfigTest {
    private static final String KEY = "a".repeat(40);

    private static YamlConfiguration yaml(String text) {
        return YamlConfiguration.loadConfiguration(new InputStreamReader(
            new ByteArrayInputStream(text.getBytes(StandardCharsets.UTF_8)), StandardCharsets.UTF_8));
    }

    @Test
    void ensureConfigFile_создаётФайлИзШаблонаПриПервомЗапуске(@TempDir File dir) throws IOException {
        File folder = new File(dir, "PrismaPlugin");
        InputStream template = new ByteArrayInputStream("server-name: \"primary\"\n".getBytes(StandardCharsets.UTF_8));

        assertTrue(PluginConfig.ensureConfigFile(folder, template));

        assertEquals("server-name: \"primary\"\n", Files.readString(new File(folder, "config.yml").toPath()));
    }

    @Test
    void ensureConfigFile_неПерезаписываетСуществующийФайл(@TempDir File dir) throws IOException {
        Files.writeString(new File(dir, "config.yml").toPath(), "мой ключ\n");
        InputStream template = new ByteArrayInputStream("шаблон\n".getBytes(StandardCharsets.UTF_8));

        assertFalse(PluginConfig.ensureConfigFile(dir, template));

        assertEquals("мой ключ\n", Files.readString(new File(dir, "config.yml").toPath()));
    }

    @Test
    void ensureConfigFile_безШаблонаНичегоНеСоздаёт(@TempDir File dir) throws IOException {
        assertFalse(PluginConfig.ensureConfigFile(dir, null));
        assertFalse(new File(dir, "config.yml").exists());
    }

    @Test
    void шаблонИзJarЧитаетсяИНеПроходитПроверкуПустым() throws IOException {
        try (InputStream in = PluginConfigTest.class.getResourceAsStream("/config.yml.example")) {
            assertNotNull(in, "config.yml.example должен лежать в JAR");
            YamlConfiguration template = YamlConfiguration.loadConfiguration(new InputStreamReader(in, StandardCharsets.UTF_8));
            assertNotNull(template.getString("supabase.url"));
            assertEquals("primary", template.getString("server-name"));
            assertThrows(IllegalStateException.class, () -> PluginConfig.from(template),
                "плагин не должен стартовать с заглушками из шаблона");
        }
    }

    @Test
    void from_принимаетНастоящиеЗначенияИОбрезаетСлэшИГраницы() {
        PluginConfig config = PluginConfig.from(yaml(
            "supabase:\n  url: \"https://abcdefghij.supabase.co/\"\n  service-role-key: \"" + KEY + "\"\n"
                + "moderation-poll-interval-seconds: 1\nhttp-timeout-seconds: 999\nauth-timeout-seconds: 1\n"));

        assertEquals("https://abcdefghij.supabase.co", config.supabaseUrl());
        assertEquals(KEY, config.serviceRoleKey());
        assertEquals("primary", config.serverName());
        assertEquals(5, config.moderationPollIntervalSeconds());
        assertEquals(60, config.httpTimeoutSeconds());
        assertEquals(30, config.authTimeoutSeconds());
    }

    @Test
    void from_отклоняетКороткийКлючИНеHttpАдрес() {
        assertThrows(IllegalStateException.class, () -> PluginConfig.from(yaml(
            "supabase:\n  url: \"https://abcdefghij.supabase.co\"\n  service-role-key: \"short\"\n")));
        assertThrows(IllegalStateException.class, () -> PluginConfig.from(yaml(
            "supabase:\n  url: \"ftp://abcdefghij.supabase.co\"\n  service-role-key: \"" + KEY + "\"\n")));
        assertThrows(IllegalStateException.class, () -> PluginConfig.from(yaml("")));
    }
}
