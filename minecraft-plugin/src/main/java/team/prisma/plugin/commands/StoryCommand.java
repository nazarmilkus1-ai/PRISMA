package team.prisma.plugin.commands;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import org.bukkit.Bukkit;
import org.bukkit.Material;
import org.bukkit.command.Command;
import org.bukkit.command.CommandExecutor;
import org.bukkit.command.CommandSender;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;
import team.prisma.plugin.cache.PlayerStateCache;
import team.prisma.plugin.http.RpcNames;
import team.prisma.plugin.http.SupabaseClient;
import team.prisma.plugin.menu.MainMenu;
import team.prisma.plugin.story.StoryManager;

import java.util.Map;
import java.util.function.Consumer;

/** /story — story chapters, weekly contracts and seasonal events in one screen. */
public final class StoryCommand implements CommandExecutor {
    private static final Map<String, String> ERRORS = Map.of(
        "NOT_A_MEMBER", "Сюжет доступен участникам с одобренной заявкой.",
        "QUEST_UNAVAILABLE", "Это задание сейчас недоступно.",
        "ALREADY_DONE", "Это задание уже выполнено.",
        "NOT_CLAIMABLE", "Награду за это задание сейчас получить нельзя."
    );

    private final Plugin plugin;
    private final SupabaseClient supabase;
    private final PlayerStateCache cache;
    private final MainMenu menu;
    private final StoryManager story;

    public StoryCommand(Plugin plugin, SupabaseClient supabase, PlayerStateCache cache, MainMenu menu, StoryManager story) {
        this.plugin = plugin;
        this.supabase = supabase;
        this.cache = cache;
        this.menu = menu;
        this.story = story;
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
        if (sub.equals("claim") && args.length > 1) claim(player, userId, args[1]);
        else if (sub.equals("deliver") && args.length > 1) deliver(player, userId, args[1]);
        else open(player, userId);
        return true;
    }

    private void open(Player player, String userId) {
        call(player, RpcNames.MC_STORY_PROGRESS, body(userId), result -> {
            story.refresh(player);
            menu.openStory(player, result);
        });
    }

    private void claim(Player player, String userId, String questId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.addProperty("p_quest_id", questId);
        call(player, RpcNames.MC_STORY_CLAIM, body, result -> {
            StringBuilder extra = new StringBuilder();
            for (JsonElement element : result.getAsJsonArray("items")) {
                JsonObject row = element.getAsJsonObject();
                Material material = Material.matchMaterial(row.get("material").getAsString());
                if (material == null) continue;
                int amount = row.get("amount").getAsInt();
                ItemOps.give(player, material, amount);
                extra.append(" §7+ §f").append(amount).append(" ").append(material.name().toLowerCase().replace('_', ' '));
            }
            player.sendMessage("§aНаграда: §f" + result.get("title").getAsString() + " §7— §f+" + result.get("paid").getAsLong() + " PP" + extra);
            if (result.get("chapter_up").getAsBoolean()) {
                Bukkit.broadcast(net.kyori.adventure.text.Component.text("[Сюжет] " + player.getName() + " открыл новую главу истории PRISMA!",
                    net.kyori.adventure.text.format.NamedTextColor.GOLD));
            }
            open(player, userId);
        });
    }

    private void deliver(Player player, String userId, String questId) {
        call(player, RpcNames.MC_STORY_PROGRESS, body(userId), status -> {
            JsonObject quest = null;
            for (JsonElement element : status.getAsJsonArray("quests")) {
                JsonObject row = element.getAsJsonObject();
                if (row.get("id").getAsString().equals(questId)) quest = row;
            }
            if (quest == null || !quest.get("kind").getAsString().equals("deliver") || quest.get("completed").getAsBoolean()) {
                player.sendMessage("§c" + ERRORS.get("QUEST_UNAVAILABLE"));
                return;
            }
            Material material = Material.matchMaterial(quest.get("target").getAsString());
            int remaining = quest.get("amount").getAsInt() - quest.get("progress").getAsInt();
            if (material == null) return;
            int give = Math.min(remaining, ItemOps.count(player, material));
            if (give <= 0 || !ItemOps.take(player, material, give)) {
                player.sendMessage("§cУ вас нет нужных предметов: " + material.name().toLowerCase().replace('_', ' ')
                    + " (обычные, без названий и чар).");
                return;
            }
            JsonObject body = new JsonObject();
            body.addProperty("p_user_id", userId);
            body.addProperty("p_quest_id", questId);
            body.addProperty("p_qty", give);
            final int taken = give;
            supabase.postRpcAsync(RpcNames.MC_STORY_DELIVER, body)
                .thenAccept(result -> Bukkit.getScheduler().runTask(plugin, () -> {
                    boolean ok = result != null && result.has("success") && result.get("success").getAsBoolean();
                    int accepted = ok ? result.get("accepted").getAsInt() : 0;
                    if (accepted < taken) ItemOps.give(player, material, taken - accepted);
                    if (ok) {
                        player.sendMessage("§aСдано: §f" + accepted + " × " + material.name().toLowerCase().replace('_', ' ')
                            + (result.get("done").getAsBoolean() ? " §7— задание выполнено, заберите награду." : ""));
                    } else {
                        String code = result != null && result.has("error") ? result.get("error").getAsString() : "?";
                        player.sendMessage("§c" + ERRORS.getOrDefault(code, "Не получилось: " + code) + " Предметы возвращены.");
                    }
                    open(player, userId);
                }))
                .exceptionally(error -> {
                    Bukkit.getScheduler().runTask(plugin, () -> {
                        ItemOps.give(player, material, taken);
                        player.sendMessage("§cОшибка связи с PRISMA, предметы возвращены.");
                    });
                    return null;
                });
        });
    }

    private static JsonObject body(String userId) {
        JsonObject body = new JsonObject();
        body.addProperty("p_user_id", userId);
        body.add("p_events", new com.google.gson.JsonArray());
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
}
