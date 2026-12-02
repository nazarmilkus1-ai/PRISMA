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

/**
 * /bounty — head hunting without forced PvP. A bounty can only be placed on a player who opted in with
 * /bounty optin. Server rules stay vanilla+: nobody becomes a target unless they chose to.
 */
public final class BountyCommand implements CommandExecutor, TabCompleter {
    private static final Map<String, String> ERRORS = Map.of(
        "NOT_A_MEMBER", "Охота доступна участникам с одобренной заявкой.",
        "INSUFFICIENT_PP", "Не хватает PP.",
        "INVALID_AMOUNT", "Сумма награды — от 50 до 5000 PP.",
        "TARGET_NOT_FOUND", "Игрок не найден.",
        "SELF_TARGET", "Нельзя назначить награду за себя.",
        "TARGET_NOT_OPTED_IN", "Этот игрок не участвует в охоте (он не включил /bounty optin).",
        "TOO_MANY_BOUNTIES", "У вас уже 3 активные награды.",
        "HAS_BOUNTIES", "Нельзя выйти из охоты, пока за вашу голову назначены награды (они истекают через 7 дней).",
        "NOT_FOUND", "Награда не найдена."
    );

    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;

    public BountyCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu) {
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
        String sub = args.length == 0 ? "list" : args[0].toLowerCase();
        try {
            switch (sub) {
                case "optin", "on" -> optin(player, userId, true);
                case "optout", "off" -> optin(player, userId, false);
                case "set", "place" -> {
                    if (args.length < 3) {
                        player.sendMessage("§7Использование: /bounty set <ник> <сумма PP>");
                        return true;
                    }
                    place(player, userId, args[1], Long.parseLong(args[2]));
                }
                case "cancel" -> cancel(player, userId, UUID.fromString(args[1]));
                default -> list(player, userId);
            }
        } catch (IllegalArgumentException | ArrayIndexOutOfBoundsException e) {
            player.sendMessage("§cНеверные параметры. /bounty set <ник> <сумма>");
        }
        return true;
    }

    private void list(Player player, String userId) {
        call(player, RpcNames.MC_BOUNTY_LIST, body(userId), result -> menu.openBounties(player, result));
    }

    private void optin(Player player, String userId, boolean enabled) {
        JsonObject body = body(userId);
        body.addProperty("p_enabled", enabled);
        call(player, RpcNames.MC_BOUNTY_OPTIN, body, result -> {
            player.sendMessage(enabled
                ? "§eВы в охоте: за вашу голову можно назначить награду, а вас можно убивать ради неё. Выйти можно, когда наград нет."
                : "§aВы вышли из охоты. Теперь никто не может назначить награду за вас.");
            list(player, userId);
        });
    }

    private void place(Player player, String userId, String target, long amount) {
        JsonObject body = body(userId);
        body.addProperty("p_target", target);
        body.addProperty("p_amount", amount);
        call(player, RpcNames.MC_BOUNTY_PLACE, body, result -> {
            player.sendMessage("§aНаграда назначена: §f" + amount + " PP §7за голову §f" + target + "§7. Баланс: §f"
                + result.get("balance").getAsLong() + " PP");
            Bukkit.broadcast(net.kyori.adventure.text.Component.text("[Охота] За голову " + target + " назначена награда " + amount + " PP",
                net.kyori.adventure.text.format.NamedTextColor.RED));
            list(player, userId);
        });
    }

    private void cancel(Player player, String userId, UUID bountyId) {
        JsonObject body = body(userId);
        body.addProperty("p_bounty_id", bountyId.toString());
        call(player, RpcNames.MC_BOUNTY_CANCEL, body, result -> {
            player.sendMessage("§eНаграда отозвана (удержано " + result.get("fee").getAsLong() + " PP). Баланс: §f"
                + result.get("balance").getAsLong() + " PP");
            list(player, userId);
        });
    }

    private static JsonObject body(String userId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        return body;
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
        if (args.length == 1) return List.of("list", "optin", "optout", "set", "cancel");
        if (args.length == 2 && args[0].equalsIgnoreCase("set")) {
            return Bukkit.getOnlinePlayers().stream().map(Player::getName).toList();
        }
        return List.of();
    }
}
