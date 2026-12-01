package team.prisma.plugin.commands;

import org.bukkit.Bukkit;
import org.bukkit.OfflinePlayer;
import org.bukkit.command.Command;
import org.bukkit.command.CommandExecutor;
import org.bukkit.command.CommandSender;
import org.bukkit.command.TabCompleter;
import org.bukkit.entity.Player;
import org.bukkit.plugin.java.JavaPlugin;
import team.prisma.plugin.clans.VillageManager;
import team.prisma.plugin.lands.LandListener;
import team.prisma.plugin.lands.LandStore;
import team.prisma.plugin.lands.LandStore.Claim;
import team.prisma.plugin.lands.LandStore.Result;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

/** /land: claim the chunk you stand in, hand out access to friends, release it again. */
public final class LandCommand implements CommandExecutor, TabCompleter {
    private static final int DEFAULT_LIMIT = 25;

    private final JavaPlugin plugin;
    private final LandStore store;
    private final VillageManager villages;

    public LandCommand(JavaPlugin plugin, LandStore store, VillageManager villages) {
        this.plugin = plugin;
        this.store = store;
        this.villages = villages;
    }

    private int limit() {
        return Math.max(1, Math.min(500, plugin.getConfig().getInt("lands.max-chunks", DEFAULT_LIMIT)));
    }

    @Override
    public boolean onCommand(CommandSender sender, Command command, String label, String[] args) {
        if (!(sender instanceof Player player)) {
            sender.sendMessage("Эта команда доступна только игрокам.");
            return true;
        }
        String sub = args.length == 0 ? "help" : args[0].toLowerCase(Locale.ROOT);
        switch (sub) {
            case "claim", "занять", "приват" -> claim(player);
            case "unclaim", "отказаться", "снять" -> unclaim(player);
            case "info", "инфо" -> info(player);
            case "list", "список" -> list(player);
            case "trust", "доверить" -> trust(player, args, true);
            case "untrust", "убрать" -> trust(player, args, false);
            case "trusted", "друзья" -> trusted(player);
            default -> help(player);
        }
        return true;
    }

    private void claim(Player player) {
        var location = player.getLocation();
        if (villages != null && villages.at(location) != null) {
            player.sendMessage("§cЭто территория клана (деревня): личную территорию здесь занять нельзя.");
            return;
        }
        Result result = store.claim(location, player.getUniqueId(), player.getName(), limit());
        switch (result) {
            case OK -> player.sendMessage("§aЧанк ваш. Занято: §f" + store.count(player.getUniqueId()) + "§a из §f" + limit()
                + "§a. Друзьям доступ: §f/land trust <ник>");
            case ALREADY_YOURS -> player.sendMessage("§eЭтот чанк уже ваш.");
            case TAKEN -> {
                Claim owner = store.at(location);
                player.sendMessage("§cЧанк уже занят игроком §f" + (owner == null ? "?" : owner.ownerName()) + "§c.");
            }
            case LIMIT -> player.sendMessage("§cЛимит исчерпан: §f" + limit() + "§c чанков. Освободите ненужные: §f/land unclaim");
            default -> player.sendMessage("§cХранилище территорий недоступно. Ничего не изменено.");
        }
    }

    private void unclaim(Player player) {
        boolean admin = player.hasPermission(LandListener.BYPASS_PERMISSION);
        Result result = store.unclaim(player.getLocation(), player.getUniqueId(), admin);
        switch (result) {
            case OK -> player.sendMessage("§aЧанк освобождён.");
            case NOT_FOUND -> player.sendMessage("§eЭтот чанк никому не принадлежит.");
            case NOT_OWNER -> player.sendMessage("§cОсвободить чанк может только его владелец.");
            default -> player.sendMessage("§cХранилище территорий недоступно. Ничего не изменено.");
        }
    }

    private void info(Player player) {
        Claim claim = store.at(player.getLocation());
        if (claim == null) {
            player.sendMessage("§7Этот чанк свободен. Занять: §f/land claim");
            return;
        }
        player.sendMessage("§6Чанк §f" + claim.chunkX() + ", " + claim.chunkZ() + "§6 — владелец §f" + claim.ownerName()
            + (claim.mayBuild(player.getUniqueId()) ? " §a(у вас есть доступ)" : ""));
    }

    private void list(Player player) {
        List<Claim> own = store.list(player.getUniqueId());
        if (own.isEmpty()) {
            player.sendMessage("§7У вас нет территорий. Встаньте в нужный чанк и введите §f/land claim");
            return;
        }
        player.sendMessage("§6Ваши чанки (§f" + own.size() + "§6 из §f" + limit() + "§6):");
        for (Claim claim : own.stream().limit(30).toList()) {
            player.sendMessage("§7• §f" + claim.world() + " §7— чанк " + claim.chunkX() + ", " + claim.chunkZ()
                + " §8(блоки " + (claim.chunkX() * 16) + ", " + (claim.chunkZ() * 16) + ")");
        }
    }

    private void trust(Player player, String[] args, boolean add) {
        if (args.length < 2) {
            player.sendMessage("§cУкажите ник: §f/land " + (add ? "trust" : "untrust") + " <ник>");
            return;
        }
        OfflinePlayer friend = Bukkit.getPlayerExact(args[1]);
        if (friend == null) friend = Bukkit.getOfflinePlayerIfCached(args[1]);
        if (friend == null) {
            player.sendMessage("§cИгрок §f" + args[1] + "§c не найден: он должен хотя бы раз зайти на сервер.");
            return;
        }
        if (friend.getUniqueId().equals(player.getUniqueId())) {
            player.sendMessage("§eЭто вы сами.");
            return;
        }
        Result result = store.setTrusted(player.getUniqueId(), friend.getUniqueId(), add);
        switch (result) {
            case OK -> player.sendMessage(add
                ? "§a" + friend.getName() + " теперь может строить на всех ваших чанках."
                : "§aДоступ у " + friend.getName() + " убран.");
            case NOT_FOUND -> player.sendMessage("§cСначала займите хотя бы один чанк: §f/land claim");
            default -> player.sendMessage("§cХранилище территорий недоступно. Ничего не изменено.");
        }
    }

    private void trusted(Player player) {
        List<String> names = new ArrayList<>();
        for (UUID id : store.trustedOf(player.getUniqueId())) {
            String name = Bukkit.getOfflinePlayer(id).getName();
            names.add(name == null ? id.toString().substring(0, 8) : name);
        }
        player.sendMessage(names.isEmpty() ? "§7Доступ пока никому не выдан." : "§6Друзья на ваших чанках: §f" + String.join(", ", names));
    }

    private void help(Player player) {
        player.sendMessage("§6Территории PRISMA §7— защита вашей постройки от гриферов");
        player.sendMessage("§f/land claim §7— занять чанк, в котором вы стоите (до " + limit() + ")");
        player.sendMessage("§f/land unclaim §7— освободить этот чанк");
        player.sendMessage("§f/land info §7— чей это чанк");
        player.sendMessage("§f/land list §7— ваши чанки");
        player.sendMessage("§f/land trust <ник> §7/ §funtrust <ник> §7— дать или забрать доступ");
        player.sendMessage("§f/land trusted §7— кому выдан доступ");
    }

    @Override
    public List<String> onTabComplete(CommandSender sender, Command command, String alias, String[] args) {
        if (args.length == 1) {
            return List.of("claim", "unclaim", "info", "list", "trust", "untrust", "trusted").stream()
                .filter(option -> option.startsWith(args[0].toLowerCase(Locale.ROOT))).toList();
        }
        if (args.length == 2 && (args[0].equalsIgnoreCase("trust") || args[0].equalsIgnoreCase("untrust"))) {
            return Bukkit.getOnlinePlayers().stream().map(Player::getName)
                .filter(name -> name.toLowerCase(Locale.ROOT).startsWith(args[1].toLowerCase(Locale.ROOT))).toList();
        }
        return List.of();
    }
}
