package team.prisma.plugin.listeners;

import com.google.gson.JsonObject;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Bukkit;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.entity.PlayerDeathEvent;
import org.bukkit.plugin.Plugin;
import team.prisma.plugin.cache.PlayerStateCache;
import team.prisma.plugin.http.RpcNames;
import team.prisma.plugin.http.SupabaseClient;

/** Pays a bounty when one player kills another. The database decides: the victim must have opted in. */
public final class BountyListener implements Listener {
    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;

    public BountyListener(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache) {
        this.plugin = plugin;
        this.supabase = supabase;
        this.cache = cache;
    }

    @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
    public void onDeath(PlayerDeathEvent event) {
        Player victim = event.getEntity();
        Player killer = victim.getKiller();
        if (killer == null || killer.getUniqueId().equals(victim.getUniqueId())) return;
        String killerId = cache.userIdOf(killer.getUniqueId());
        String victimId = cache.userIdOf(victim.getUniqueId());
        if (killerId == null || victimId == null) return;
        JsonObject body = new JsonObject();
        body.addProperty("p_killer_id", killerId);
        body.addProperty("p_victim_id", victimId);
        String killerName = killer.getName();
        String victimName = victim.getName();
        supabase.postRpcAsync(RpcNames.MC_BOUNTY_CLAIM, body).thenAccept(result -> {
            if (result == null || !result.has("paid") || result.get("paid").getAsLong() <= 0) return;
            long paid = result.get("paid").getAsLong();
            Bukkit.getScheduler().runTask(plugin, () -> {
                Bukkit.broadcast(Component.text("[Охота] " + killerName + " получил награду " + paid + " PP за голову " + victimName,
                    NamedTextColor.RED));
                Player online = Bukkit.getPlayerExact(killerName);
                if (online != null) online.sendMessage("§6Награда за голову: §f+" + paid + " PP");
            });
        });
    }
}
