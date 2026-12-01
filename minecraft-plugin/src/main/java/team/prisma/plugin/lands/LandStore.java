package team.prisma.plugin.lands;

import org.bukkit.Location;
import org.bukkit.configuration.ConfigurationSection;
import org.bukkit.configuration.file.YamlConfiguration;
import org.bukkit.plugin.java.JavaPlugin;

import java.io.File;
import java.io.IOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.logging.Level;

/**
 * Chunk claims ("территории") kept in PRISMA itself, no separate land plugin.
 * Local file of this server (lands.yml), like homes and graves; the whole map lives in memory,
 * so a protection check on the main thread is one hash lookup.
 */
public final class LandStore implements AutoCloseable {
    public record Claim(String world, int chunkX, int chunkZ, UUID owner, String ownerName, Set<UUID> trusted) {
        public boolean mayBuild(UUID player) {
            return owner.equals(player) || trusted.contains(player);
        }
    }

    public enum Result { OK, TAKEN, ALREADY_YOURS, LIMIT, NOT_FOUND, NOT_OWNER, STORAGE }

    private final JavaPlugin plugin;
    private final File file;
    private final Map<String, Claim> claims = new HashMap<>();
    private final ExecutorService writer = Executors.newSingleThreadExecutor(task -> {
        Thread thread = new Thread(task, "prisma-land-storage");
        thread.setDaemon(true);
        return thread;
    });
    private boolean healthy = true;
    private boolean closed;

    public LandStore(JavaPlugin plugin) {
        this.plugin = plugin;
        this.file = new File(plugin.getDataFolder(), "lands.yml");
        load();
    }

    private static String key(String world, int cx, int cz) {
        return world + ":" + cx + ":" + cz;
    }

    public synchronized boolean isHealthy() {
        return healthy && !closed;
    }

    public synchronized Claim at(Location location) {
        if (location == null || location.getWorld() == null) return null;
        return claims.get(key(location.getWorld().getName(), location.getBlockX() >> 4, location.getBlockZ() >> 4));
    }

    public synchronized Claim at(String world, int cx, int cz) {
        return claims.get(key(world, cx, cz));
    }

    public synchronized int count(UUID owner) {
        int total = 0;
        for (Claim claim : claims.values()) if (claim.owner().equals(owner)) total++;
        return total;
    }

    public synchronized List<Claim> list(UUID owner) {
        List<Claim> result = new ArrayList<>();
        for (Claim claim : claims.values()) if (claim.owner().equals(owner)) result.add(claim);
        return result;
    }

    public synchronized Result claim(Location location, UUID owner, String ownerName, int limit) {
        if (!isHealthy()) return Result.STORAGE;
        String id = key(location.getWorld().getName(), location.getBlockX() >> 4, location.getBlockZ() >> 4);
        Claim existing = claims.get(id);
        if (existing != null) return existing.owner().equals(owner) ? Result.ALREADY_YOURS : Result.TAKEN;
        if (count(owner) >= limit) return Result.LIMIT;
        claims.put(id, new Claim(location.getWorld().getName(), location.getBlockX() >> 4, location.getBlockZ() >> 4,
            owner, ownerName, new LinkedHashSet<>()));
        persist();
        return Result.OK;
    }

    /** Owner removes their own claim; {@code force} lets an administrator remove anyone's. */
    public synchronized Result unclaim(Location location, UUID actor, boolean force) {
        if (!isHealthy()) return Result.STORAGE;
        String id = key(location.getWorld().getName(), location.getBlockX() >> 4, location.getBlockZ() >> 4);
        Claim existing = claims.get(id);
        if (existing == null) return Result.NOT_FOUND;
        if (!force && !existing.owner().equals(actor)) return Result.NOT_OWNER;
        claims.remove(id);
        persist();
        return Result.OK;
    }

    /** Trust or untrust applies to every claim of the owner, like a friend list. */
    public synchronized Result setTrusted(UUID owner, UUID friend, boolean trusted) {
        if (!isHealthy()) return Result.STORAGE;
        boolean any = false;
        for (Claim claim : claims.values()) {
            if (!claim.owner().equals(owner)) continue;
            any = true;
            if (trusted) claim.trusted().add(friend);
            else claim.trusted().remove(friend);
        }
        if (!any) return Result.NOT_FOUND;
        persist();
        return Result.OK;
    }

    public synchronized Set<UUID> trustedOf(UUID owner) {
        Set<UUID> all = new LinkedHashSet<>();
        for (Claim claim : claims.values()) if (claim.owner().equals(owner)) all.addAll(claim.trusted());
        return all;
    }

    private void load() {
        if (!file.exists()) return;
        try {
            YamlConfiguration yaml = YamlConfiguration.loadConfiguration(file);
            ConfigurationSection section = yaml.getConfigurationSection("claims");
            if (section == null) return;
            for (String name : section.getKeys(false)) {
                ConfigurationSection item = section.getConfigurationSection(name);
                if (item == null) continue;
                String world = item.getString("world");
                String owner = item.getString("owner");
                if (world == null || owner == null) continue;
                Set<UUID> trusted = new LinkedHashSet<>();
                for (String raw : item.getStringList("trusted")) {
                    try {
                        trusted.add(UUID.fromString(raw));
                    } catch (IllegalArgumentException ignored) {
                        // a damaged line must not drop the whole claim
                    }
                }
                int cx = item.getInt("cx");
                int cz = item.getInt("cz");
                claims.put(key(world, cx, cz), new Claim(world, cx, cz, UUID.fromString(owner),
                    item.getString("owner-name", "?"), trusted));
            }
        } catch (RuntimeException error) {
            healthy = false;
            plugin.getLogger().log(Level.SEVERE,
                "[Lands] lands.yml повреждён, территории только для чтения до исправления файла", error);
        }
    }

    private void persist() {
        Map<String, Claim> snapshot = new HashMap<>();
        for (Map.Entry<String, Claim> entry : claims.entrySet()) {
            Claim c = entry.getValue();
            snapshot.put(entry.getKey(), new Claim(c.world(), c.chunkX(), c.chunkZ(), c.owner(), c.ownerName(), new HashSet<>(c.trusted())));
        }
        try {
            writer.execute(() -> write(snapshot));
        } catch (RejectedExecutionException error) {
            write(snapshot);
        }
    }

    private void write(Map<String, Claim> snapshot) {
        YamlConfiguration yaml = new YamlConfiguration();
        int index = 0;
        for (Claim c : snapshot.values()) {
            String base = "claims." + index++;
            yaml.set(base + ".world", c.world());
            yaml.set(base + ".cx", c.chunkX());
            yaml.set(base + ".cz", c.chunkZ());
            yaml.set(base + ".owner", c.owner().toString());
            yaml.set(base + ".owner-name", c.ownerName());
            List<String> trusted = new ArrayList<>();
            for (UUID id : c.trusted()) trusted.add(id.toString());
            yaml.set(base + ".trusted", trusted);
        }
        try {
            Files.createDirectories(file.getParentFile().toPath());
            Path temp = new File(file.getParentFile(), "lands.yml.tmp").toPath();
            Files.writeString(temp, yaml.saveToString());
            try {
                Files.move(temp, file.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            } catch (AtomicMoveNotSupportedException unsupported) {
                Files.move(temp, file.toPath(), StandardCopyOption.REPLACE_EXISTING);
            }
        } catch (IOException error) {
            plugin.getLogger().log(Level.SEVERE, "[Lands] Не удалось сохранить lands.yml", error);
        }
    }

    @Override
    public void close() {
        synchronized (this) {
            if (closed) return;
            closed = true;
        }
        writer.shutdown();
        try {
            writer.awaitTermination(5, java.util.concurrent.TimeUnit.SECONDS);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
    }
}
