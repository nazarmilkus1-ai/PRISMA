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
import java.util.UUID;
import java.util.function.Consumer;

/** /bank — PRISMA Bank: term deposits in PP. All rules and money movement live in the database. */
public final class BankCommand implements CommandExecutor, TabCompleter {
    private static final Map<String, String> ERRORS = Map.of(
        "NOT_A_MEMBER", "Банк доступен участникам с одобренной заявкой.",
        "INSUFFICIENT_PP", "Не хватает PP.",
        "AMOUNT_TOO_SMALL", "Минимальный вклад — 10 PP.",
        "LIMIT_REACHED", "Лимит: не больше 5000 PP во вкладах одновременно.",
        "INVALID_TERM", "Срок вклада: 7 или 30 дней.",
        "NOT_FOUND", "Такой вклад не найден (возможно, уже закрыт)."
    );

    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;

    public BankCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu) {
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
        switch (sub) {
            case "open", "вклад" -> {
                if (args.length < 3) {
                    player.sendMessage("§7Использование: /bank open <7|30> <сумма>");
                    return true;
                }
                try {
                    open(player, userId, Integer.parseInt(args[1]), Long.parseLong(args[2]));
                } catch (NumberFormatException e) {
                    player.sendMessage("§cСрок и сумма — числа.");
                }
            }
            case "close", "снять" -> {
                if (args.length < 2) {
                    player.sendMessage("§7Использование: /bank close <id вклада> (удобнее через меню)");
                    return true;
                }
                try {
                    close(player, userId, UUID.fromString(args[1]));
                } catch (IllegalArgumentException e) {
                    player.sendMessage("§cНеверный id вклада.");
                }
            }
            default -> status(player, userId);
        }
        return true;
    }

    private void status(Player player, String userId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        call(player, RpcNames.MC_BANK_STATUS, body, result -> {
            if (!ok(result)) {
                player.sendMessage("§c" + message(result));
                return;
            }
            menu.openBank(player, result);
        });
    }

    private void open(Player player, String userId, int days, long amount) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.addProperty("p_amount", amount);
        body.addProperty("p_days", days);
        call(player, RpcNames.MC_BANK_OPEN, body, result -> {
            if (!ok(result)) {
                player.sendMessage("§c" + message(result));
                return;
            }
            player.sendMessage("§aВклад открыт: §f" + result.get("principal").getAsLong() + " PP §7(комиссия "
                + result.get("fee").getAsLong() + " PP). Баланс: §f" + result.get("balance").getAsLong() + " PP");
            status(player, userId);
        });
    }

    private void close(Player player, String userId, UUID deposit) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.addProperty("p_deposit_id", deposit.toString());
        call(player, RpcNames.MC_BANK_CLOSE, body, result -> {
            if (!ok(result)) {
                player.sendMessage("§c" + message(result));
                return;
            }
            if (result.get("early").getAsBoolean()) {
                player.sendMessage("§eДосрочное снятие: §f+" + result.get("payout").getAsLong() + " PP §7(штраф "
                    + result.get("penalty").getAsLong() + " PP, без процентов). Баланс: §f" + result.get("balance").getAsLong() + " PP");
            } else {
                player.sendMessage("§aВклад закрыт: §f+" + result.get("payout").getAsLong() + " PP §7(проценты "
                    + result.get("interest").getAsLong() + " PP). Баланс: §f" + result.get("balance").getAsLong() + " PP");
            }
            status(player, userId);
        });
    }

    private void call(Player player, String rpc, JsonObject body, Consumer<JsonObject> callback) {
        supabase.postRpcAsync(rpc, body)
            .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> callback.accept(result)))
            .exceptionally(error -> {
                Bukkit.getScheduler().runTask(plugin, () -> player.sendMessage("§cОшибка связи с PRISMA. Попробуйте позже."));
                return null;
            });
    }

    private static boolean ok(JsonObject o) {
        return o != null && o.has("success") && !o.get("success").isJsonNull() && o.get("success").getAsBoolean();
    }

    private static String message(JsonObject o) {
        String code = o != null && o.has("error") && !o.get("error").isJsonNull() ? o.get("error").getAsString() : "?";
        return ERRORS.getOrDefault(code, "Не получилось: " + code);
    }

    @Override
    public List<String> onTabComplete(CommandSender sender, Command command, String alias, String[] args) {
        if (args.length == 1) return List.of("open", "close");
        if (args.length == 2 && args[0].equalsIgnoreCase("open")) return List.of("7", "30");
        return List.of();
    }
}
