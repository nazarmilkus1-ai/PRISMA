package team.prisma.plugin.commands;

import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.command.Command;
import org.bukkit.command.CommandExecutor;
import org.bukkit.command.CommandSender;
import org.bukkit.command.TabCompleter;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;
import team.prisma.plugin.cache.PlayerStateCache;
import team.prisma.plugin.http.RpcNames;
import team.prisma.plugin.http.SupabaseClient;
import team.prisma.plugin.menu.MainMenu;

import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/** /market — the PRISMA Exchange: a PP-priced index traded against the bank fund. Price and rules live in the database. */
public final class MarketCommand implements CommandExecutor, TabCompleter {
    private static final Map<String, String> ERRORS = Map.of(
        "NOT_A_MEMBER", "Биржа доступна участникам с одобренной заявкой.",
        "INSUFFICIENT_PP", "Не хватает PP.",
        "INVALID_UNITS", "За одну сделку можно от 1 до 100 единиц.",
        "DAILY_LIMIT", "Лимит: 30 сделок в день.",
        "POSITION_LIMIT", "Лимит позиции: не больше 500 единиц.",
        "MARKET_FULL", "Рынок сейчас переполнен (ограничен фондом банка). Попробуйте позже или продайте часть.",
        "NOT_ENOUGH_UNITS", "У вас нет столько единиц."
    );

    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;

    public MarketCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu) {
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
        String sub = args.length == 0 ? "menu" : args[0].toLowerCase();
        if ((sub.equals("buy") || sub.equals("sell")) && args.length > 1) {
            try {
                trade(player, userId, sub, Integer.parseInt(args[1]));
            } catch (NumberFormatException e) {
                player.sendMessage("§cКоличество — число. /market buy 10");
            }
        } else {
            status(player, userId);
        }
        return true;
    }

    private void status(Player player, String userId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        call(player, RpcNames.MC_MARKET_STATUS, body, result -> menu.openMarket(player, result));
    }

    private void trade(Player player, String userId, String side, int units) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.addProperty("p_side", side);
        body.addProperty("p_units", units);
        call(player, RpcNames.MC_MARKET_TRADE, body, result -> {
            if (side.equals("buy")) {
                player.sendMessage("§aКуплено §f" + units + " ед. §7по " + result.get("price").getAsString() + " PP, оплачено §f"
                    + result.get("paid").getAsLong() + " PP §7(с комиссией 2%). Баланс: §f" + result.get("balance").getAsLong() + " PP");
            } else {
                long pnl = result.get("pnl").getAsLong();
                player.sendMessage("§aПродано §f" + units + " ед. §7по " + result.get("price").getAsString() + " PP, получено §f"
                    + result.get("received").getAsLong() + " PP §7(" + (pnl >= 0 ? "§a+" : "§c") + pnl + " PP§7). Баланс: §f"
                    + result.get("balance").getAsLong() + " PP");
            }
            status(player, userId);
        });
    }

    private void call(Player player, String rpc, JsonObject body, Consumer<JsonObject> onSuccess) {
        supabase.postRpcAsync(rpc, body)
            .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> {
                if (result == null || !result.has("success") || !result.get("success").getAsBoolean()) {
                    String code = result != null && result.has("error") ? result.get("error").getAsString() : "?";
                    player.sendMessage("§c" + ERRORS.getOrDefault(code, "Не получилось: " + code));
                } else {
                    onSuccess.accept(result);
                }
            }))
            .exceptionally(error -> {
                Bukkit.getScheduler().runTask(plugin, () -> player.sendMessage("§cОшибка связи с PRISMA. Попробуйте позже."));
                return null;
            });
    }

    @Override
    public List<String> onTabComplete(CommandSender sender, Command command, String alias, String[] args) {
        if (args.length == 1) return List.of("buy", "sell");
        if (args.length == 2) return List.of("1", "10", "50", "100");
        return List.of();
    }
}
