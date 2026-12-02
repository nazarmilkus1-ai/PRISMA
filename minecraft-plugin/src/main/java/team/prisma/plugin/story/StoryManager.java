package team.prisma.plugin.story;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.GameMode;
import org.bukkit.World;
import org.bukkit.entity.Enemy;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.block.BlockBreakEvent;
import org.bukkit.event.entity.EntityDeathEvent;
import org.bukkit.event.player.PlayerChangedWorldEvent;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.event.player.PlayerPortalEvent;
import org.bukkit.event.player.PlayerQuitEvent;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.scheduler.BukkitTask;
import team.prisma.plugin.cache.PlayerStateCache;
import team.prisma.plugin.http.RpcNames;
import team.prisma.plugin.http.SupabaseClient;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;

/**
 * Story, weekly contracts and seasonal events. The plugin only counts raw events (kill:ZOMBIE, mine:IRON_ORE,
 * visit:NETHER) for the objectives the database says are active, and reports them in small batches. The database
 * matches them to quests, so quests can change without a plugin release. The Nether and the End stay closed until
 * the story chapter that opens them (fail-open when the state is not loaded, so a database outage never locks anyone).
 */
public final class StoryManager implements Listener {
    private static final class State {
        volatile boolean loaded;
        volatile boolean nether = true;
        volatile boolean end = true;
        volatile int chapter = 1;
        volatile List<Pattern> keys = List.of();
        final Map<String, Integer> pending = new HashMap<>();
    }

    private final JavaPlugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final Map<UUID, State> states = new ConcurrentHashMap<>();
    private BukkitTask flushTask;

    public StoryManager(JavaPlugin plugin, SupabaseClient supabase, PlayerStateCache cache) {
        this.plugin = plugin;
        this.supabase = supabase;
        this.cache = cache;
    }

    public void start() {
        flushTask = Bukkit.getScheduler().runTaskTimer(plugin, this::flushAll, 300L, 300L);
        for (Player player : Bukkit.getOnlinePlayers()) refresh(player);
    }

    public void stop() {
        if (flushTask != null) flushTask.cancel();
        flushAll();
    }

    /** Re-reads the status (called after joins, claims and deliveries). */
    public void refresh(Player player) {
        String userId = cache.userIdOf(player.getUniqueId());
        if (userId == null) return;
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        supabase.postRpcAsync(RpcNames.MC_STORY_STATUS, body).thenAccept(result -> apply(player.getUniqueId(), result));
    }

    private void apply(UUID id, JsonObject result) {
        if (result == null || !result.has("success") || !result.get("success").getAsBoolean()) return;
        State state = states.computeIfAbsent(id, k -> new State());
        state.chapter = result.get("chapter").getAsInt();
        state.nether = result.get("nether").getAsBoolean();
        state.end = result.get("end").getAsBoolean();
        List<Pattern> patterns = new ArrayList<>();
        if (result.has("keys") && result.get("keys").isJsonArray()) {
            for (JsonElement key : result.getAsJsonArray("keys")) {
                String regex = Pattern.quote(key.getAsString()).replace("%", "\\E.*\\Q");
                patterns.add(Pattern.compile(regex));
            }
        }
        state.keys = patterns;
        state.loaded = true;
    }

    private void count(Player player, String key, int n) {
        State state = states.get(player.getUniqueId());
        if (state == null || !state.loaded) return;
        for (Pattern pattern : state.keys) {
            if (pattern.matcher(key).matches()) {
                synchronized (state.pending) {
                    state.pending.merge(key, n, Integer::sum);
                }
                return;
            }
        }
    }

    private void flush(Player player) {
        State state = states.get(player.getUniqueId());
        String userId = cache.userIdOf(player.getUniqueId());
        if (state == null || userId == null) return;
        JsonArray events = new JsonArray();
        synchronized (state.pending) {
            if (state.pending.isEmpty()) return;
            for (Map.Entry<String, Integer> entry : state.pending.entrySet()) {
                JsonObject item = new JsonObject();
                item.addProperty("key", entry.getKey());
                item.addProperty("n", entry.getValue());
                events.add(item);
            }
            state.pending.clear();
        }
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.add("p_events", events);
        UUID id = player.getUniqueId();
        supabase.postRpcAsync(RpcNames.MC_STORY_PROGRESS, body).thenAccept(result -> {
            apply(id, result);
            if (result == null || !result.has("completed")) return;
            for (JsonElement title : result.getAsJsonArray("completed")) {
                Bukkit.getScheduler().runTask(plugin, () -> {
                    Player online = Bukkit.getPlayer(id);
                    if (online != null) online.sendMessage("§a✔ Задание выполнено: §f" + title.getAsString() + " §7— забрать награду: /story");
                });
            }
        });
    }

    private void flushAll() {
        for (Player player : Bukkit.getOnlinePlayers()) flush(player);
    }

    @EventHandler
    public void onJoin(PlayerJoinEvent event) {
        // The profile cache fills a moment after joining.
        Bukkit.getScheduler().runTaskLater(plugin, () -> refresh(event.getPlayer()), 60L);
    }

    @EventHandler
    public void onQuit(PlayerQuitEvent event) {
        flush(event.getPlayer());
        states.remove(event.getPlayer().getUniqueId());
    }

    @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
    public void onKill(EntityDeathEvent event) {
        Player killer = event.getEntity().getKiller();
        if (killer == null || event.getEntity() instanceof Player) return;
        count(killer, "kill:" + event.getEntityType().name(), 1);
        if (event.getEntity() instanceof Enemy) count(killer, "kill:HOSTILE", 1);
    }

    @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
    public void onMine(BlockBreakEvent event) {
        Player player = event.getPlayer();
        if (player.getGameMode() != GameMode.SURVIVAL) return;
        count(player, "mine:" + event.getBlock().getType().name(), 1);
    }

    @EventHandler(priority = EventPriority.MONITOR)
    public void onWorldChange(PlayerChangedWorldEvent event) {
        World.Environment environment = event.getPlayer().getWorld().getEnvironment();
        if (environment == World.Environment.NETHER) count(event.getPlayer(), "visit:NETHER", 1);
        if (environment == World.Environment.THE_END) count(event.getPlayer(), "visit:THE_END", 1);
        flush(event.getPlayer());
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onPortal(PlayerPortalEvent event) {
        if (!plugin.getConfig().getBoolean("story.gate-dimensions", true)) return;
        Player player = event.getPlayer();
        if (player.isOp() || player.hasPermission("prisma.story.bypass")) return;
        if (event.getTo() == null || event.getTo().getWorld() == null) return;
        State state = states.get(player.getUniqueId());
        if (state == null || !state.loaded) return;
        World.Environment target = event.getTo().getWorld().getEnvironment();
        if (target == World.Environment.NETHER && !state.nether) {
            event.setCancelled(true);
            player.sendMessage("§cПуть в Нижний мир закрыт. Пройдите сюжет до главы 4 — §f/story §7(сейчас глава " + state.chapter + ").");
        } else if (target == World.Environment.THE_END && !state.end) {
            event.setCancelled(true);
            player.sendMessage("§cПуть в Край закрыт. Пройдите сюжет до главы 6 — §f/story §7(сейчас глава " + state.chapter + ").");
        }
    }
}
