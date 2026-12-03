package team.prisma.plugin.commands;

import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.Statistic;
import org.bukkit.command.Command;
import org.bukkit.command.CommandExecutor;
import org.bukkit.command.CommandSender;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;
import team.prisma.plugin.cache.PlayerStateCache;
import team.prisma.plugin.http.RpcNames;
import team.prisma.plugin.http.SupabaseClient;
import team.prisma.plugin.menu.MainMenu;

/** /profile — player card and statistics. Server-side numbers come from mc_profile; play stats come from Bukkit. */
public final class ProfileCommand implements CommandExecutor {
    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;

    public ProfileCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu) {
        this.plugin = plugin;
        this.supabase = supabase;
        this.cache = cache;
        this.menu = menu;
    }

    @Override
    public boolean onCommand(CommandSender sender, Command command, String label, String[] args) {
        if (!(sender instanceof Player player)) {
            sender.sendMessage("Эта команда доступна только игрокам.");
            return true;
        }
        String userId = cache.userIdOf(player.getUniqueId());
        if (userId == null) {
            player.sendMessage("§cПрофиль ещё не синхронизирован. Перезайдите на сервер.");
            return true;
        }
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        supabase.postRpcAsync(RpcNames.MC_PROFILE, body)
            .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> {
                if (result == null || !result.has("success") || !result.get("success").getAsBoolean()) {
                    player.sendMessage("§cПрофиль доступен участникам с одобренной заявкой.");
                    return;
                }
                long hours = player.getStatistic(Statistic.PLAY_ONE_MINUTE) / 20L / 3600L;
                int kills = player.getStatistic(Statistic.MOB_KILLS);
                int deaths = player.getStatistic(Statistic.DEATHS);
                int walkedKm = (int) (player.getStatistic(Statistic.WALK_ONE_CM) / 100_000L);
                menu.openProfile(player, result, hours, kills, deaths, walkedKm);
            }))
            .exceptionally(error -> {
                Bukkit.getScheduler().runTask(plugin, () -> player.sendMessage("§cОшибка связи с PRISMA. Попробуйте позже."));
                return null;
            });
        return true;
    }
}
