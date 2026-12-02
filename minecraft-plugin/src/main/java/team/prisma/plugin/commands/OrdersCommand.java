package team.prisma.plugin.commands;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.Material;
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
 * /orders — the order board. The PP price is held by the database from the moment an order is placed.
 * Fulfilling takes the items first; if the database refuses (order gone), they are handed back.
 */
public final class OrdersCommand implements CommandExecutor, TabCompleter {
    private static final Map<String, String> ERRORS = Map.of(
        "NOT_A_MEMBER", "Доска заказов доступна участникам с одобренной заявкой.",
        "INSUFFICIENT_PP", "Не хватает PP.",
        "INVALID_ORDER", "Неверный заказ: предмет, количество 1–2304, цена 1–5000 PP.",
        "TOO_MANY_ORDERS", "У вас уже 5 активных заказов.",
        "ORDER_GONE", "Этот заказ уже недоступен.",
        "OWN_ORDER", "Нельзя выполнить свой заказ."
    );

    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;

    public OrdersCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu) {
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
                case "create", "new", "создать" -> {
                    if (args.length < 4) {
                        player.sendMessage("§7Использование: /orders create <предмет> <количество> <цена PP>");
                        return true;
                    }
                    Material material = Material.matchMaterial(args[1]);
                    if (material == null || !material.isItem()) {
                        player.sendMessage("§cНеизвестный предмет: " + args[1]);
                        return true;
                    }
                    create(player, userId, material, Integer.parseInt(args[2]), Long.parseLong(args[3]));
                }
                case "fulfill" -> fulfill(player, userId, UUID.fromString(args[1]));
                case "collect" -> collect(player, userId, UUID.fromString(args[1]));
                case "cancel" -> cancel(player, userId, UUID.fromString(args[1]));
                default -> list(player, userId);
            }
        } catch (IllegalArgumentException | ArrayIndexOutOfBoundsException e) {
            player.sendMessage("§cНеверные параметры. /orders create <предмет> <кол-во> <цена>");
        }
        return true;
    }

    private void list(Player player, String userId) {
        JsonObject body = body(userId);
        call(player, RpcNames.MC_ORDER_LIST, body, result -> menu.openOrders(player, result));
    }

    private void create(Player player, String userId, Material material, int qty, long price) {
        JsonObject body = body(userId);
        body.addProperty("p_material", material.name());
        body.addProperty("p_qty", qty);
        body.addProperty("p_price", price);
        call(player, RpcNames.MC_ORDER_CREATE, body, result -> {
            player.sendMessage("§aЗаказ создан: §f" + qty + " × " + material.name().toLowerCase().replace('_', ' ')
                + " §7за §f" + price + " PP§7 (PP удержаны до выполнения). Баланс: §f" + result.get("balance").getAsLong() + " PP");
            list(player, userId);
        });
    }

    private void fulfill(Player player, String userId, UUID orderId) {
        // Look the order up first so we know what to take from the inventory.
        call(player, RpcNames.MC_ORDER_LIST, body(userId), listing -> {
            JsonObject order = null;
            for (JsonElement element : listing.getAsJsonArray("others")) {
                JsonObject row = element.getAsJsonObject();
                if (row.get("id").getAsString().equals(orderId.toString())) order = row;
            }
            if (order == null) {
                player.sendMessage("§c" + ERRORS.get("ORDER_GONE"));
                return;
            }
            Material material = Material.matchMaterial(order.get("material").getAsString());
            int qty = order.get("qty").getAsInt();
            if (material == null || !ItemOps.take(player, material, qty)) {
                player.sendMessage("§cНужно " + qty + " × " + order.get("material").getAsString().toLowerCase().replace('_', ' ')
                    + " (обычные предметы, без названий и чар).");
                return;
            }
            JsonObject body = body(userId);
            body.addProperty("p_order_id", orderId.toString());
            supabase.postRpcAsync(RpcNames.MC_ORDER_FULFILL, body)
                .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> {
                    if (ok(result)) {
                        player.sendMessage("§aЗаказ выполнен: §f+" + result.get("paid").getAsLong() + " PP §7(комиссия 5%). Баланс: §f"
                            + result.get("balance").getAsLong() + " PP");
                    } else {
                        ItemOps.give(player, material, qty);
                        player.sendMessage("§c" + message(result) + " Предметы возвращены.");
                    }
                    list(player, userId);
                }))
                .exceptionally(error -> {
                    Bukkit.getScheduler().runTask(plugin, () -> {
                        ItemOps.give(player, material, qty);
                        player.sendMessage("§cОшибка связи с PRISMA, предметы возвращены.");
                    });
                    return null;
                });
        });
    }

    private void collect(Player player, String userId, UUID orderId) {
        JsonObject body = body(userId);
        body.addProperty("p_order_id", orderId.toString());
        call(player, RpcNames.MC_ORDER_COLLECT, body, result -> {
            Material material = Material.matchMaterial(result.get("material").getAsString());
            if (material == null) return;
            int qty = result.get("qty").getAsInt();
            ItemOps.give(player, material, qty);
            player.sendMessage("§aПолучено по заказу: §f" + qty + " × " + material.name().toLowerCase().replace('_', ' '));
            list(player, userId);
        });
    }

    private void cancel(Player player, String userId, UUID orderId) {
        JsonObject body = body(userId);
        body.addProperty("p_order_id", orderId.toString());
        call(player, RpcNames.MC_ORDER_CANCEL, body, result -> {
            player.sendMessage("§eЗаказ отменён, PP возвращены. Баланс: §f" + result.get("balance").getAsLong() + " PP");
            list(player, userId);
        });
    }

    private static JsonObject body(String userId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        return body;
    }

    /** Runs the RPC; a failed result prints its message, a successful one goes to the callback on the main thread. */
    private void call(Player player, String rpc, JsonObject body, Consumer<JsonObject> onSuccess) {
        supabase.postRpcAsync(rpc, body)
            .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> {
                if (!ok(result)) player.sendMessage("§c" + message(result));
                else onSuccess.accept(result);
            }))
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
        if (args.length == 1) return List.of("list", "create");
        return List.of();
    }
}
