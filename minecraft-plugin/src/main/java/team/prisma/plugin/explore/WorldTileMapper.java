package team.prisma.plugin.explore;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.Chunk;
import org.bukkit.ChunkSnapshot;
import org.bukkit.Color;
import org.bukkit.World;
import org.bukkit.block.data.BlockData;
import org.bukkit.entity.Player;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.scheduler.BukkitTask;
import team.prisma.plugin.http.SupabaseClient;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.logging.Level;

/**
 * Builds the web map without a second plugin: while people play, the chunks around them are painted
 * top-down (one block = one pixel, the same colours vanilla maps use, with relief shading) into
 * 512x512 region PNGs. Dirty regions are saved locally and uploaded to the public "world-map" bucket,
 * together with index.json, so the PRISMA site can draw the real terrain next to clan territories.
 * Only chunks that were really visited are painted; nothing is pre-generated, so memory and CPU stay small.
 */
public final class WorldTileMapper {
    private static final int REGION_CHUNKS = 32;
    private static final int REGION_PIXELS = REGION_CHUNKS * 16;
    private static final int SCAN_RADIUS = 3;
    private static final int MAX_CHUNKS_PER_PASS = 10;
    private static final long CHUNK_REFRESH_MS = 15 * 60_000L;
    private static final int MAX_LOADED_REGIONS = 12;
    private static final String BUCKET = "world-map";

    private record RegionKey(String world, int x, int z) {}

    private final JavaPlugin plugin;
    private final SupabaseClient supabase;
    private final File root;
    private final Map<RegionKey, int[]> loaded = new LinkedHashMap<>(16, 0.75f, true);
    private final Set<RegionKey> dirty = new HashSet<>();
    private final Map<String, Long> chunkStamp = new HashMap<>();
    private final Map<RegionKey, Long> versions = new HashMap<>();
    private final ExecutorService io = Executors.newSingleThreadExecutor(task -> {
        Thread thread = new Thread(task, "prisma-map-io");
        thread.setDaemon(true);
        return thread;
    });
    private BukkitTask scanTask;
    private BukkitTask flushTask;
    private boolean indexDirty = true;

    public WorldTileMapper(JavaPlugin plugin, SupabaseClient supabase) {
        this.plugin = plugin;
        this.supabase = supabase;
        this.root = new File(plugin.getDataFolder(), "map");
    }

    public void start() {
        indexLocalRegions();
        scanTask = Bukkit.getScheduler().runTaskTimer(plugin, this::scan, 100L, 100L);
        flushTask = Bukkit.getScheduler().runTaskTimer(plugin, this::flush, 1200L, 1200L);
    }

    public void stop() {
        if (scanTask != null) scanTask.cancel();
        if (flushTask != null) flushTask.cancel();
        flush();
        io.shutdown();
        try {
            io.awaitTermination(10, java.util.concurrent.TimeUnit.SECONDS);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
    }

    private void indexLocalRegions() {
        File[] worlds = root.listFiles(File::isDirectory);
        if (worlds == null) return;
        for (File worldDir : worlds) {
            File[] files = worldDir.listFiles((dir, name) -> name.matches("r\\.-?\\d+\\.-?\\d+\\.png"));
            if (files == null) continue;
            for (File file : files) {
                String[] parts = file.getName().split("\\.");
                try {
                    versions.put(new RegionKey(worldDir.getName(), Integer.parseInt(parts[1]), Integer.parseInt(parts[2])),
                        file.lastModified());
                } catch (NumberFormatException ignored) {
                    // not one of ours
                }
            }
        }
    }

    /** Main thread: paint a few new or stale chunks near each player. */
    private void scan() {
        try {
            int budget = MAX_CHUNKS_PER_PASS;
            long now = System.currentTimeMillis();
            for (Player player : Bukkit.getOnlinePlayers()) {
                World world = player.getWorld();
                if (world.getEnvironment() != World.Environment.NORMAL) continue;
                int pcx = player.getLocation().getBlockX() >> 4;
                int pcz = player.getLocation().getBlockZ() >> 4;
                for (int dx = -SCAN_RADIUS; dx <= SCAN_RADIUS && budget > 0; dx++) {
                    for (int dz = -SCAN_RADIUS; dz <= SCAN_RADIUS && budget > 0; dz++) {
                        int cx = pcx + dx;
                        int cz = pcz + dz;
                        if (!world.isChunkLoaded(cx, cz)) continue;
                        String stampKey = world.getName() + ":" + cx + ":" + cz;
                        Long stamp = chunkStamp.get(stampKey);
                        if (stamp != null && now - stamp < CHUNK_REFRESH_MS) continue;
                        chunkStamp.put(stampKey, now);
                        paint(world, world.getChunkAt(cx, cz, false));
                        budget--;
                    }
                }
            }
            if (chunkStamp.size() > 200_000) chunkStamp.clear();
        } catch (RuntimeException error) {
            plugin.getLogger().log(Level.WARNING, "[Map] scan failed", error);
        }
    }

    private void paint(World world, Chunk chunk) {
        ChunkSnapshot snapshot = chunk.getChunkSnapshot(true, false, false);
        int cx = chunk.getX();
        int cz = chunk.getZ();
        RegionKey key = new RegionKey(world.getName(), Math.floorDiv(cx, REGION_CHUNKS), Math.floorDiv(cz, REGION_CHUNKS));
        int[] pixels = region(key);
        int baseX = Math.floorMod(cx, REGION_CHUNKS) * 16;
        int baseZ = Math.floorMod(cz, REGION_CHUNKS) * 16;
        int minY = world.getMinHeight();
        int[][] heights = new int[16][16];
        for (int x = 0; x < 16; x++) for (int z = 0; z < 16; z++) heights[x][z] = snapshot.getHighestBlockYAt(x, z);
        for (int z = 0; z < 16; z++) {
            for (int x = 0; x < 16; x++) {
                int y = heights[x][z];
                int argb = 0;
                if (y > minY) {
                    BlockData data = snapshot.getBlockData(x, y, z);
                    Color color = data.getMapColor();
                    if (color != null && !data.getMaterial().isAir()) {
                        double shade = 1.0;
                        if (z > 0) {
                            int north = heights[x][z - 1];
                            if (y > north) shade = 1.14;
                            else if (y < north) shade = 0.86;
                        }
                        argb = 0xFF000000
                            | (clamp(color.getRed() * shade) << 16)
                            | (clamp(color.getGreen() * shade) << 8)
                            | clamp(color.getBlue() * shade);
                    }
                }
                pixels[(baseZ + z) * REGION_PIXELS + baseX + x] = argb;
            }
        }
        dirty.add(key);
        indexDirty = true;
    }

    private static int clamp(double value) {
        return Math.max(0, Math.min(255, (int) Math.round(value)));
    }

    private int[] region(RegionKey key) {
        int[] pixels = loaded.get(key);
        if (pixels != null) return pixels;
        pixels = new int[REGION_PIXELS * REGION_PIXELS];
        File file = file(key);
        if (file.exists()) {
            try {
                BufferedImage image = ImageIO.read(file);
                if (image != null && image.getWidth() == REGION_PIXELS && image.getHeight() == REGION_PIXELS) {
                    image.getRGB(0, 0, REGION_PIXELS, REGION_PIXELS, pixels, 0, REGION_PIXELS);
                }
            } catch (IOException | RuntimeException error) {
                plugin.getLogger().log(Level.WARNING, "[Map] cannot read " + file.getName() + ", starting this region again", error);
            }
        }
        loaded.put(key, pixels);
        // Evict the least recently used region, but never one that still has unsaved pixels.
        if (loaded.size() > MAX_LOADED_REGIONS) {
            var iterator = loaded.entrySet().iterator();
            while (iterator.hasNext() && loaded.size() > MAX_LOADED_REGIONS) {
                var entry = iterator.next();
                if (!dirty.contains(entry.getKey()) && entry.getValue() != pixels) iterator.remove();
            }
        }
        return pixels;
    }

    private File file(RegionKey key) {
        return new File(new File(root, key.world()), "r." + key.x() + "." + key.z() + ".png");
    }

    /** Main thread: snapshot dirty regions, then encode, save and upload off the main thread. */
    private void flush() {
        if (dirty.isEmpty() && !indexDirty) return;
        Map<RegionKey, int[]> toWrite = new HashMap<>();
        for (RegionKey key : dirty) {
            int[] pixels = loaded.get(key);
            if (pixels != null) toWrite.put(key, pixels.clone());
        }
        dirty.clear();
        boolean writeIndex = indexDirty || !toWrite.isEmpty();
        indexDirty = false;
        long version = System.currentTimeMillis();
        for (RegionKey key : toWrite.keySet()) versions.put(key, version);
        JsonObject index = writeIndex ? buildIndex(version) : null;
        try {
            io.execute(() -> {
                for (Map.Entry<RegionKey, int[]> entry : toWrite.entrySet()) {
                    byte[] png = encode(entry.getValue());
                    if (png == null) continue;
                    save(file(entry.getKey()), png);
                    supabase.uploadObject(BUCKET, entry.getKey().world() + "/r." + entry.getKey().x() + "." + entry.getKey().z() + ".png",
                        png, "image/png");
                }
                if (index != null) {
                    supabase.uploadObject(BUCKET, "index.json", index.toString().getBytes(StandardCharsets.UTF_8), "application/json");
                }
            });
        } catch (java.util.concurrent.RejectedExecutionException ignored) {
            // shutting down: the pixels stay on disk from the previous flush
        }
    }

    private JsonObject buildIndex(long version) {
        JsonObject index = new JsonObject();
        index.addProperty("updated", version);
        index.addProperty("regionSize", REGION_PIXELS);
        JsonArray regions = new JsonArray();
        List<RegionKey> keys = new ArrayList<>(versions.keySet());
        for (RegionKey key : keys) {
            JsonObject item = new JsonObject();
            item.addProperty("world", key.world());
            item.addProperty("x", key.x());
            item.addProperty("z", key.z());
            item.addProperty("v", versions.get(key));
            regions.add(item);
        }
        index.add("regions", regions);
        return index;
    }

    private static byte[] encode(int[] pixels) {
        BufferedImage image = new BufferedImage(REGION_PIXELS, REGION_PIXELS, BufferedImage.TYPE_INT_ARGB);
        image.setRGB(0, 0, REGION_PIXELS, REGION_PIXELS, pixels, 0, REGION_PIXELS);
        try (ByteArrayOutputStream out = new ByteArrayOutputStream(64 * 1024)) {
            ImageIO.write(image, "png", out);
            return out.toByteArray();
        } catch (IOException | RuntimeException error) {
            return null;
        }
    }

    private void save(File file, byte[] png) {
        try {
            file.getParentFile().mkdirs();
            File temp = new File(file.getParentFile(), file.getName() + ".tmp");
            java.nio.file.Files.write(temp.toPath(), png);
            java.nio.file.Files.move(temp.toPath(), file.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException error) {
            plugin.getLogger().log(Level.WARNING, "[Map] cannot save " + file.getName(), error);
        }
    }
}
