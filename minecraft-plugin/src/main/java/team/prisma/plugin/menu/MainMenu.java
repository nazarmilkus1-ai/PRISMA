package team.prisma.plugin.menu;

import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import net.kyori.adventure.text.format.TextDecoration;
import org.bukkit.Bukkit;
import org.bukkit.Material;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.inventory.ClickType;
import org.bukkit.event.inventory.InventoryClickEvent;
import org.bukkit.event.inventory.InventoryDragEvent;
import org.bukkit.inventory.Inventory;
import org.bukkit.inventory.InventoryHolder;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.meta.ItemMeta;
import org.bukkit.plugin.java.JavaPlugin;
import team.prisma.plugin.homes.PlayerHomesStore;
import team.prisma.plugin.journey.PlayerJourneyStore;
import team.prisma.plugin.spawn.SpawnPointsStore;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * The PRISMA main menu. It is a plain chest inventory, so it works the same for Java players and for
 * Bedrock players through Geyser/Floodgate (Bedrock shows it as a chest screen). Every button runs the
 * existing command as the player, so permissions, module switches, cooldowns and warm-ups stay exactly
 * the same as when the command is typed.
 */
public final class MainMenu implements Listener {
    private enum Kind { MAIN, CHECKPOINTS, POINTS, DAILY, SHOP, BANK, ORDERS, BOUNTY, STORY, MARKET, PROFILE }

    private static final class Holder implements InventoryHolder {
        final Kind kind;
        final Map<Integer, String[]> actions = new java.util.HashMap<>();
        Inventory inventory;

        Holder(Kind kind) {
            this.kind = kind;
        }

        @Override
        public Inventory getInventory() {
            return inventory;
        }
    }

    private final JavaPlugin plugin;
    private final PlayerHomesStore homes;
    private final PlayerJourneyStore journey;
    private final SpawnPointsStore spawns;

    public MainMenu(JavaPlugin plugin, PlayerHomesStore homes, PlayerJourneyStore journey, SpawnPointsStore spawns) {
        this.plugin = plugin;
        this.homes = homes;
        this.journey = journey;
        this.spawns = spawns;
    }

    // ------------------------------------------------------------------ building

    public void open(Player player) {
        Holder holder = new Holder(Kind.MAIN);
        Inventory inventory = Bukkit.createInventory(holder, 27, Component.text("PRISMA · меню", NamedTextColor.GOLD));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);

        UUID id = player.getUniqueId();
        Map<Integer, PlayerHomesStore.HomePoint> myHomes = homes.list(id);
        for (int slot = 1; slot <= PlayerHomesStore.MAX_HOMES; slot++) {
            PlayerHomesStore.HomePoint home = myHomes.get(slot);
            int guiSlot = 9 + slot;
            if (home != null) {
                put(holder, inventory, guiSlot, Material.RED_BED, "Дом " + slot, NamedTextColor.GREEN, List.of(
                    where(home.x(), home.y(), home.z(), home.world()),
                    "§aЛКМ§7 — телепорт", "§eПКМ§7 — перезаписать здесь"), "home " + slot, "sethome " + slot);
            } else {
                put(holder, inventory, guiSlot, Material.GRAY_BED, "Дом " + slot + " не задан", NamedTextColor.GRAY, List.of(
                    "§aЛКМ§7 — задать на этом месте"), "sethome " + slot, "sethome " + slot);
            }
        }
        put(holder, inventory, 12, Material.COMPASS, "Спавн", NamedTextColor.AQUA,
            spawnLore(), "spawn", "spawn");
        int checkpoints = journey.checkpoints(id).size();
        put(holder, inventory, 13, Material.LODESTONE, "Контрольные точки", NamedTextColor.RED, List.of(
            "§7Сохранено: §f" + checkpoints + "§7/" + PlayerJourneyStore.MAX_CHECKPOINTS,
            "§aЛКМ§7 — список", "§eПКМ§7 — сохранить здесь"), "@checkpoints", "@checkpoint-here");
        put(holder, inventory, 14, Material.SKELETON_SKULL, "Последняя смерть", NamedTextColor.WHITE, List.of(
            "§7Показать координаты места смерти"), "lastdeath", "lastdeath");
        put(holder, inventory, 15, Material.CHEST, "Могилы", NamedTextColor.YELLOW, List.of(
            "§7Ваши могилы и как их открыть"), "grave list", "grave list");
        put(holder, inventory, 16, Material.FILLED_MAP, "Карта мира", NamedTextColor.GOLD, List.of(
            "§7Показывает только места, где вы были", "§7и ваши сохранённые точки"), "worldmap", "worldmap");
        put(holder, inventory, 20, Material.WHITE_BANNER, "Клан", NamedTextColor.LIGHT_PURPLE, List.of(
            "§7Информация о вашем клане"), "clan info", "clan");
        put(holder, inventory, 22, Material.BOOK, "Команды", NamedTextColor.GREEN, List.of(
            "§7Все команды PRISMA"), "prismacommands", "prismacommands");
        put(holder, inventory, 24, Material.KNOWLEDGE_BOOK, "Помощь", NamedTextColor.BLUE, List.of(
            "§7Правила, связь с администрацией"), "help", "help");
        put(holder, inventory, 4, Material.GOLD_INGOT, "PRISMA Points", NamedTextColor.GOLD, List.of(
            "§7Баланс, продажа ресурсов и магазин", "§aЛКМ§7 — открыть"), "pp", "pp");
        put(holder, inventory, 7, Material.PLAYER_HEAD, "Профиль", NamedTextColor.AQUA, List.of(
            "§7Ваша карточка и статистика", "§aЛКМ§7 — открыть"), "profile", "profile");
        put(holder, inventory, 5, Material.AMETHYST_CLUSTER, "Биржа", NamedTextColor.LIGHT_PURPLE, List.of(
            "§7Индекс PRISMA: график, покупка и продажа", "§aЛКМ§7 — открыть"), "market", "market");
        put(holder, inventory, 3, Material.ENCHANTED_BOOK, "Сюжет и задания", NamedTextColor.LIGHT_PURPLE, List.of(
            "§7История Призмы, недельные контракты и события", "§aЛКМ§7 — открыть"), "story", "story");
        put(holder, inventory, 0, Material.WRITABLE_BOOK, "Доска заказов", NamedTextColor.GREEN, List.of(
            "§7Закажите предметы за PP или выполните чужой заказ", "§aЛКМ§7 — открыть"), "orders", "orders");
        put(holder, inventory, 8, Material.SKELETON_SKULL, "Охота за головами", NamedTextColor.RED, List.of(
            "§7Только для тех, кто сам согласился на охоту", "§aЛКМ§7 — открыть"), "bounty", "bounty");
        put(holder, inventory, 2, Material.GOLD_BLOCK, "Банк", NamedTextColor.YELLOW, List.of(
            "§7Вклады под процент", "§aЛКМ§7 — открыть"), "bank", "bank");
        put(holder, inventory, 6, Material.CHEST_MINECART, "Награды", NamedTextColor.GREEN, List.of(
            "§7Ежедневная и недельная награда", "§aЛКМ§7 — открыть"), "daily", "daily");
        player.openInventory(inventory);
    }

    /** The bank screen: balance, fund, deposit plans with preset amounts and open deposits. */
    public void openBank(Player player, com.google.gson.JsonObject status) {
        Holder holder = new Holder(Kind.BANK);
        Inventory inventory = Bukkit.createInventory(holder, 36, Component.text("PRISMA · банк", NamedTextColor.YELLOW));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + status.get("balance").getAsLong() + " PP", NamedTextColor.GOLD, List.of(
            "§7Фонд банка: §f" + status.get("pool").getAsLong() + " PP",
            "§7Проценты платятся из фонда, он пополняется покупками и комиссиями",
            "§7Во вкладах: §f" + status.get("open_total").getAsLong() + "§7/" + status.get("max_total").getAsLong() + " PP"),
            "@noop", "@noop");
        int row = 10;
        for (com.google.gson.JsonElement planElement : status.getAsJsonArray("plans")) {
            com.google.gson.JsonObject plan = planElement.getAsJsonObject();
            int days = plan.get("days").getAsInt();
            put(holder, inventory, row, Material.CLOCK, days + " дней · " + plan.get("rate").getAsInt() + "%", NamedTextColor.AQUA, List.of(
                "§7Выберите сумму справа", "§7Комиссия §f" + status.get("fee_pct").getAsInt() + "%§7 при открытии"), "@noop", "@noop");
            int[] amounts = {50, 100, 250, 500};
            for (int i = 0; i < amounts.length; i++) {
                put(holder, inventory, row + 1 + i, Material.GOLD_NUGGET, amounts[i] + " PP", NamedTextColor.YELLOW, List.of(
                    "§aЛКМ§7 — открыть вклад на " + days + " дн."), "bank open " + days + " " + amounts[i], "bank open " + days + " " + amounts[i]);
            }
            row += 9;
        }
        int slot = 15;
        for (com.google.gson.JsonElement depositElement : status.getAsJsonArray("deposits")) {
            com.google.gson.JsonObject dep = depositElement.getAsJsonObject();
            if (slot > 17) break;
            boolean matured = dep.get("matured").getAsBoolean();
            put(holder, inventory, slot++, matured ? Material.EMERALD : Material.GRAY_DYE,
                "Вклад " + dep.get("principal").getAsLong() + " PP · " + dep.get("days").getAsInt() + " дн.",
                matured ? NamedTextColor.GREEN : NamedTextColor.GRAY, List.of(
                    "§7Проценты: §f+" + dep.get("interest").getAsLong() + " PP",
                    matured ? "§aЛКМ§7 — забрать с процентами" : "§7До срока: §f" + dep.get("matures_at").getAsString().substring(0, 10),
                    matured ? "" : "§cЛКМ§7 — снять досрочно (штраф " + status.get("penalty_pct").getAsInt() + "%, без процентов)"),
                "bank close " + dep.get("id").getAsString(), "bank close " + dep.get("id").getAsString());
        }
        put(holder, inventory, 31, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    /** Player card: PP, clan, story, streak, bank, exchange and play statistics. */
    public void openProfile(Player player, com.google.gson.JsonObject d, long hours, int kills, int deaths, int walkedKm) {
        Holder holder = new Holder(Kind.PROFILE);
        Inventory inventory = Bukkit.createInventory(holder, 27, Component.text("PRISMA · профиль", NamedTextColor.AQUA));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        boolean hasClan = d.has("clan_name") && !d.get("clan_name").isJsonNull();
        String clan = hasClan ? "[" + d.get("clan_tag").getAsString() + "] " + d.get("clan_name").getAsString() : "нет клана";
        String joined = d.has("joined") && !d.get("joined").isJsonNull() ? d.get("joined").getAsString().substring(0, 10) : "—";
        put(holder, inventory, 4, Material.PLAYER_HEAD, player.getName(), NamedTextColor.AQUA, List.of(
            "§7Клан: §f" + clan, "§7В PRISMA с: §f" + joined), "@noop", "@noop");
        put(holder, inventory, 10, Material.GOLD_INGOT, "PRISMA Points", NamedTextColor.GOLD, List.of(
            "§7Баланс: §f" + d.get("balance").getAsLong() + " PP",
            "§7В банке на вкладах: §f" + d.get("bank_open").getAsLong() + " PP",
            "§7Единиц на бирже: §f" + d.get("market_units").getAsLong()), "pp", "pp");
        put(holder, inventory, 12, Material.ENCHANTED_BOOK, "Сюжет", NamedTextColor.LIGHT_PURPLE, List.of(
            "§7Глава: §f" + d.get("chapter").getAsInt(), "§7Выполнено заданий: §f" + d.get("quests_done").getAsLong(),
            "§aЛКМ§7 — открыть задания"), "story", "story");
        put(holder, inventory, 14, Material.CHEST_MINECART, "Награды", NamedTextColor.GREEN, List.of(
            "§7Серия дней: §f" + d.get("streak").getAsInt(), "§aЛКМ§7 — забрать награду"), "daily", "daily");
        put(holder, inventory, 16, Material.WRITABLE_BOOK, "Активность", NamedTextColor.YELLOW, List.of(
            "§7Заказов на доске: §f" + d.get("orders_active").getAsLong(),
            "§7Охота за головами: " + (d.get("bounty_optin").getAsBoolean() ? "§aвключена" : "§7выключена")), "orders", "bounty");
        put(holder, inventory, 22, Material.CLOCK, "Статистика игры", NamedTextColor.WHITE, List.of(
            "§7Наиграно: §f" + hours + " ч", "§7Убито мобов: §f" + kills, "§7Смертей: §f" + deaths, "§7Пройдено: §f" + walkedKm + " км"), "@noop", "@noop");
        put(holder, inventory, 18, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    /** The exchange: price, 24h change, a 9-bar chart built from glass panes and buy/sell buttons. */
    public void openMarket(Player player, com.google.gson.JsonObject data) {
        Holder holder = new Holder(Kind.MARKET);
        Inventory inventory = Bukkit.createInventory(holder, 54, Component.text("PRISMA · биржа", NamedTextColor.LIGHT_PURPLE));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        double price = data.get("price").getAsDouble();
        double change = data.get("change_pct").getAsDouble();
        put(holder, inventory, 4, change >= 0 ? Material.LIME_DYE : Material.RED_DYE,
            "Индекс PRISMA: " + String.format(java.util.Locale.ROOT, "%.2f", price) + " PP", change >= 0 ? NamedTextColor.GREEN : NamedTextColor.RED, List.of(
                "§7За 24 ч: " + (change >= 0 ? "§a+" : "§c") + change + "%",
                "§7Макс: §f" + data.get("high").getAsString() + " §7Мин: §f" + data.get("low").getAsString(),
                "§7Комиссия: §f" + data.get("fee_pct").getAsInt() + "%", "§7Цена меняется каждые 5 минут"), "@noop", "@noop");
        com.google.gson.JsonArray history = data.getAsJsonArray("history");
        int n = history.size();
        double[] bars = new double[9];
        if (n > 0) {
            for (int b = 0; b < 9; b++) {
                int from = b * n / 9;
                int to = Math.max(from + 1, (b + 1) * n / 9);
                double sum = 0;
                int count = 0;
                for (int i = from; i < Math.min(to, n); i++) {
                    sum += history.get(i).getAsJsonArray().get(1).getAsDouble();
                    count++;
                }
                bars[b] = count == 0 ? price : sum / count;
            }
        } else {
            java.util.Arrays.fill(bars, price);
        }
        double min = java.util.Arrays.stream(bars).min().orElse(price);
        double max = java.util.Arrays.stream(bars).max().orElse(price);
        for (int b = 0; b < 9; b++) {
            int height = max - min < 1e-9 ? 2 : 1 + (int) Math.round((bars[b] - min) / (max - min) * 3);
            boolean up = b == 0 || bars[b] >= bars[b - 1];
            for (int level = 0; level < height; level++) {
                int slot = (4 - level) * 9 + b;
                put(holder, inventory, slot, up ? Material.LIME_STAINED_GLASS_PANE : Material.RED_STAINED_GLASS_PANE,
                    String.format(java.util.Locale.ROOT, "%.2f PP", bars[b]), up ? NamedTextColor.GREEN : NamedTextColor.RED,
                    List.of("§7Среднее за отрезок (24 ч / 9)"), "@noop", "@noop");
            }
        }
        long units = data.get("units").getAsLong();
        put(holder, inventory, 49, Material.GOLD_INGOT, "Баланс: " + data.get("balance").getAsLong() + " PP", NamedTextColor.GOLD, List.of(
            "§7Ваша позиция: §f" + units + " ед. §7(≈ " + data.get("value").getAsLong() + " PP)",
            "§7Вложено: §f" + data.get("spent").getAsLong() + " PP",
            "§7Сделка: от 1 до " + data.get("max_trade").getAsInt() + " ед., до 30 в день"), "@noop", "@noop");
        int[] buySizes = {1, 10, 50};
        for (int i = 0; i < buySizes.length; i++) {
            put(holder, inventory, 46 + i, Material.LIME_CONCRETE, "Купить " + buySizes[i], NamedTextColor.GREEN, List.of(
                "§7≈ " + Math.round(price * buySizes[i] * 1.02) + " PP с комиссией"), "market buy " + buySizes[i], "market buy " + buySizes[i]);
        }
        int[] sellSizes = {1, 10, 50};
        for (int i = 0; i < sellSizes.length; i++) {
            put(holder, inventory, 50 + i, Material.RED_CONCRETE, "Продать " + sellSizes[i], NamedTextColor.RED, List.of(
                "§7≈ " + Math.round(price * sellSizes[i] * 0.98) + " PP за вычетом комиссии"), "market sell " + sellSizes[i], "market sell " + sellSizes[i]);
        }
        put(holder, inventory, 45, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    private static List<String> wrap(String text, String prefix) {
        List<String> lines = new java.util.ArrayList<>();
        StringBuilder line = new StringBuilder();
        for (String word : text.split(" ")) {
            if (line.length() + word.length() > 38) {
                lines.add(prefix + line);
                line.setLength(0);
            }
            if (line.length() > 0) line.append(' ');
            line.append(word);
        }
        if (line.length() > 0) lines.add(prefix + line);
        return lines;
    }

    /** Story chapter, weekly contracts and seasonal events from one status payload. */
    public void openStory(Player player, com.google.gson.JsonObject data) {
        Holder holder = new Holder(Kind.STORY);
        Inventory inventory = Bukkit.createInventory(holder, 54, Component.text("PRISMA · сюжет и задания", NamedTextColor.LIGHT_PURPLE));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        int chapter = data.get("chapter").getAsInt();
        put(holder, inventory, 4, Material.ENCHANTED_BOOK, data.get("finished").getAsBoolean() ? "Сюжет пройден" : "Глава " + chapter,
            NamedTextColor.LIGHT_PURPLE, List.of(
                "§7Нижний мир: " + (data.get("nether").getAsBoolean() ? "§aоткрыт" : "§cзакрыт §7(глава 4)"),
                "§7Край: " + (data.get("end").getAsBoolean() ? "§aоткрыт" : "§cзакрыт §7(глава 6)")), "@noop", "@noop");
        int storySlot = 10, contractSlot = 19, seasonSlot = 28;
        for (com.google.gson.JsonElement element : data.getAsJsonArray("quests")) {
            com.google.gson.JsonObject q = element.getAsJsonObject();
            String scope = q.get("scope").getAsString();
            String kind = q.get("kind").getAsString();
            boolean completed = q.get("completed").getAsBoolean();
            boolean claimed = q.get("claimed").getAsBoolean();
            int progress = q.get("progress").getAsInt();
            int amount = q.get("amount").getAsInt();
            Material icon = claimed ? Material.LIME_DYE : completed ? Material.EMERALD : switch (kind) {
                case "kill" -> Material.IRON_SWORD;
                case "mine" -> Material.IRON_PICKAXE;
                case "deliver" -> Material.CHEST;
                default -> Material.COMPASS;
            };
            List<String> lore = new java.util.ArrayList<>(wrap(q.get("description").getAsString(), "§7"));
            lore.add("§7Прогресс: §f" + progress + "§7/" + amount);
            String reward = "§7Награда: §f" + q.get("reward_pp").getAsInt() + " PP";
            if (!q.get("reward_item").isJsonNull()) {
                reward += " §7+ §f" + q.get("reward_item_amount").getAsInt() + " " + q.get("reward_item").getAsString().toLowerCase().replace('_', ' ');
            }
            lore.add(reward);
            String id = q.get("id").getAsString();
            String command = "@noop";
            if (claimed) lore.add("§8Награда получена");
            else if (completed) { lore.add("§aЛКМ§7 — забрать награду"); command = "story claim " + id; }
            else if (kind.equals("deliver")) { lore.add("§aЛКМ§7 — сдать предметы из инвентаря"); command = "story deliver " + id; }
            int slot;
            if (scope.equals("story")) slot = storySlot++;
            else if (scope.equals("contract")) slot = contractSlot++;
            else slot = seasonSlot++;
            if (slot > 43) continue;
            String prefix = scope.equals("contract") ? "Контракт: " : scope.equals("season") ? "Событие: " : "";
            put(holder, inventory, slot, icon, prefix + q.get("title").getAsString(),
                claimed ? NamedTextColor.GRAY : completed ? NamedTextColor.GREEN : NamedTextColor.YELLOW, lore, command, command);
        }
        put(holder, inventory, 49, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    /** Order board: other players' open orders (click to fulfil) and my own (cancel or collect). */
    public void openOrders(Player player, com.google.gson.JsonObject data) {
        Holder holder = new Holder(Kind.ORDERS);
        Inventory inventory = Bukkit.createInventory(holder, 45, Component.text("PRISMA · доска заказов", NamedTextColor.GREEN));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + data.get("balance").getAsLong() + " PP", NamedTextColor.GOLD, List.of(
            "§7Заказ создаёт команда:", "§f/orders create <предмет> <кол-во> <цена>", "§7PP удерживаются, пока заказ не выполнен"), "@noop", "@noop");
        int slot = 9;
        for (com.google.gson.JsonElement element : data.getAsJsonArray("others")) {
            com.google.gson.JsonObject row = element.getAsJsonObject();
            Material icon = Material.matchMaterial(row.get("material").getAsString());
            put(holder, inventory, slot++, icon == null ? Material.PAPER : icon,
                row.get("qty").getAsInt() + " × " + row.get("material").getAsString().toLowerCase().replace('_', ' '), NamedTextColor.AQUA, List.of(
                    "§7Заказчик: §f" + row.get("poster").getAsString(),
                    "§7Награда: §f" + row.get("price").getAsLong() + " PP §7(−5% комиссия)",
                    "§aЛКМ§7 — отдать предметы и получить PP"),
                "orders fulfill " + row.get("id").getAsString(), "orders fulfill " + row.get("id").getAsString());
        }
        slot = 27;
        for (com.google.gson.JsonElement element : data.getAsJsonArray("mine")) {
            com.google.gson.JsonObject row = element.getAsJsonObject();
            boolean filled = row.get("status").getAsString().equals("filled");
            Material icon = Material.matchMaterial(row.get("material").getAsString());
            String id = row.get("id").getAsString();
            put(holder, inventory, slot++, icon == null ? Material.PAPER : icon,
                "Мой заказ: " + row.get("qty").getAsInt() + " × " + row.get("material").getAsString().toLowerCase().replace('_', ' '),
                filled ? NamedTextColor.GREEN : NamedTextColor.YELLOW, List.of(
                    "§7Цена: §f" + row.get("price").getAsLong() + " PP",
                    filled ? "§aВыполнен! §7ЛКМ — забрать предметы" : "§7Ждёт исполнителя", filled ? "" : "§cЛКМ§7 — отменить и вернуть PP"),
                filled ? "orders collect " + id : "orders cancel " + id, filled ? "orders collect " + id : "orders cancel " + id);
        }
        put(holder, inventory, 40, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    /** Bounty board plus the opt-in switch. Nobody becomes a target without choosing to. */
    public void openBounties(Player player, com.google.gson.JsonObject data) {
        Holder holder = new Holder(Kind.BOUNTY);
        Inventory inventory = Bukkit.createInventory(holder, 36, Component.text("PRISMA · охота", NamedTextColor.RED));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        boolean optedIn = data.get("opted_in").getAsBoolean();
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + data.get("balance").getAsLong() + " PP", NamedTextColor.GOLD, List.of(
            "§7Награда: §f/bounty set <ник> <50–5000>", "§7Нужно согласие цели; 10% с выплаты идёт в фонд банка"), "@noop", "@noop");
        int slot = 10;
        for (com.google.gson.JsonElement element : data.getAsJsonArray("targets")) {
            if (slot > 25) break;
            if (slot == 17) slot = 19;
            com.google.gson.JsonObject row = element.getAsJsonObject();
            put(holder, inventory, slot++, Material.PLAYER_HEAD, row.get("nickname").getAsString(), NamedTextColor.RED, List.of(
                "§7Награда за голову: §f" + row.get("total").getAsLong() + " PP", "§7Наград: §f" + row.get("n").getAsInt()), "@noop", "@noop");
        }
        slot = 28;
        for (com.google.gson.JsonElement element : data.getAsJsonArray("mine")) {
            com.google.gson.JsonObject row = element.getAsJsonObject();
            String id = row.get("id").getAsString();
            put(holder, inventory, slot++, Material.PAPER, "Моя награда: " + row.get("nickname").getAsString(), NamedTextColor.YELLOW, List.of(
                "§7" + row.get("amount").getAsLong() + " PP", "§cЛКМ§7 — отозвать (удерживается 20%)"),
                "bounty cancel " + id, "bounty cancel " + id);
        }
        put(holder, inventory, 31, optedIn ? Material.RED_DYE : Material.LIME_DYE,
            optedIn ? "Вы участвуете в охоте" : "Вы не участвуете в охоте", optedIn ? NamedTextColor.RED : NamedTextColor.GREEN, List.of(
                optedIn ? "§7За вашу голову можно назначить награду" : "§7За вас никто не может назначить награду",
                optedIn ? "§aЛКМ§7 — выйти (если нет наград)" : "§aЛКМ§7 — вступить в охоту"),
            optedIn ? "bounty optout" : "bounty optin", optedIn ? "bounty optout" : "bounty optin");
        put(holder, inventory, 35, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    private static final String[][] SHOP_CATEGORIES = {
        {"effect", "Эффекты", "POTION"}, {"buff", "Баффы", "BLAZE_POWDER"}, {"enchant", "Уникальные чары", "ENCHANTED_BOOK"},
        {"accessory", "Аксессуары", "GOLDEN_HELMET"}, {"other", "Иное", "SHULKER_BOX"}};

    /** One shop section, built from the same catalog. */
    public void openShop(Player player, com.google.gson.JsonObject catalog, String category) {
        Holder holder = new Holder(Kind.SHOP);
        String title = category;
        for (String[] c : SHOP_CATEGORIES) if (c[0].equals(category)) title = c[1];
        Inventory inventory = Bukkit.createInventory(holder, 36, Component.text("PRISMA · " + title, NamedTextColor.AQUA));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        long balance = catalog.has("balance") ? catalog.get("balance").getAsLong() : 0L;
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + balance + " PP", NamedTextColor.GOLD, List.of(), "@noop", "@noop");
        int slot = 10;
        if (catalog.has("shop") && catalog.get("shop").isJsonArray()) {
            for (com.google.gson.JsonElement element : catalog.getAsJsonArray("shop")) {
                com.google.gson.JsonObject row = element.getAsJsonObject();
                String rowCategory = row.has("category") && !row.get("category").isJsonNull() ? row.get("category").getAsString() : "effect";
                if (!rowCategory.equals(category) || slot > 25) continue;
                if (slot == 17) slot = 19;
                Material icon = Material.POTION;
                com.google.gson.JsonObject payload = row.has("payload") && row.get("payload").isJsonObject() ? row.getAsJsonObject("payload") : null;
                if (payload != null && payload.has("material")) {
                    Material m = Material.matchMaterial(payload.get("material").getAsString());
                    if (m != null) icon = m;
                }
                String description = row.has("description") && !row.get("description").isJsonNull() ? row.get("description").getAsString() : "";
                String sku = row.get("sku").getAsString();
                put(holder, inventory, slot++, icon, row.get("title").getAsString(), NamedTextColor.AQUA, List.of(
                    "§7" + description, "§7Цена: §f" + row.get("price").getAsInt() + " PP", "§aЛКМ§7 — купить"),
                    "pp buy " + sku, "pp buy " + sku);
            }
        }
        put(holder, inventory, 31, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "pp", "pp");
        player.openInventory(inventory);
    }

    /** Daily and weekly rewards screen, built from mc_daily_status. */
    public void openDaily(Player player, com.google.gson.JsonObject status) {
        Holder holder = new Holder(Kind.DAILY);
        Inventory inventory = Bukkit.createInventory(holder, 27, Component.text("PRISMA · награды", NamedTextColor.GREEN));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        boolean daily = status.get("daily_available").getAsBoolean();
        boolean weekly = status.get("weekly_available").getAsBoolean();
        int streak = status.get("streak").getAsInt();
        int weekDays = status.get("week_days").getAsInt();
        int needed = status.get("weekly_needed").getAsInt();
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + status.get("balance").getAsLong() + " PP", NamedTextColor.GOLD,
            List.of("§7Серия дней: §f" + streak), "@back", "@back");
        put(holder, inventory, 11, daily ? Material.EMERALD : Material.GRAY_DYE,
            daily ? "Забрать дневную награду" : "Дневная награда получена", daily ? NamedTextColor.GREEN : NamedTextColor.GRAY,
            List.of("§7Сегодня: §f+" + status.get("daily_reward").getAsInt() + " PP"
                    + (status.get("daily_item").getAsBoolean() ? " §7+ еда" : ""),
                "§7Чем длиннее серия, тем больше (до 8 PP)", daily ? "§aЛКМ§7 — забрать" : "§7Приходите завтра"),
            daily ? "pp claim daily" : "@noop", daily ? "pp claim daily" : "@noop");
        put(holder, inventory, 15, weekly ? Material.DIAMOND : Material.GRAY_DYE,
            weekly ? "Забрать недельную награду" : "Недельная награда", weekly ? NamedTextColor.AQUA : NamedTextColor.GRAY,
            List.of("§7Дней на этой неделе: §f" + weekDays + "§7/" + needed,
                "§7Награда: §f+" + status.get("weekly_reward").getAsInt() + " PP §7+ пузырьки опыта",
                weekly ? "§aЛКМ§7 — забрать" : "§7Нужно " + needed + " дневных награды за неделю"),
            weekly ? "pp claim weekly" : "@noop", weekly ? "pp claim weekly" : "@noop");
        put(holder, inventory, 22, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    /** The PP screen: balance, resources the server buys, and the shop. Built from the catalog the database returned. */
    public void openPoints(Player player, com.google.gson.JsonObject catalog) {
        Holder holder = new Holder(Kind.POINTS);
        Inventory inventory = Bukkit.createInventory(holder, 36, Component.text("PRISMA · Points", NamedTextColor.GOLD));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        long balance = catalog.has("balance") ? catalog.get("balance").getAsLong() : 0L;
        put(holder, inventory, 4, Material.GOLD_INGOT, "Баланс: " + balance + " PP", NamedTextColor.GOLD, List.of(
            "§7Команда §f/pp §7— то же самое"), "@back", "@back");
        int slot = 10;
        if (catalog.has("sell") && catalog.get("sell").isJsonArray()) {
            for (com.google.gson.JsonElement element : catalog.getAsJsonArray("sell")) {
                if (slot > 17) break;
                com.google.gson.JsonObject row = element.getAsJsonObject();
                String item = row.get("item").getAsString();
                Material material = Material.matchMaterial(item);
                put(holder, inventory, slot++, material == null ? Material.PAPER : material,
                    "Продать: " + row.get("title").getAsString(), NamedTextColor.GREEN, List.of(
                        "§7Цена: §f" + row.get("pp_per_16").getAsInt() + " PP §7за 16 шт.",
                        "§7Лимит на сегодня: §f" + row.get("cap_left").getAsInt() + " шт.",
                        "§aЛКМ§7 — продать всё", "§eПКМ§7 — продать 16"),
                    "pp sell " + item + " all", "pp sell " + item + " 16");
            }
        }
        int categorySlot = 19;
        for (String[] category : SHOP_CATEGORIES) {
            put(holder, inventory, categorySlot++, Material.valueOf(category[2]), category[1], NamedTextColor.AQUA, List.of(
                "§7Раздел магазина", "§aЛКМ§7 — открыть"), "pp shop " + category[0], "pp shop " + category[0]);
        }
        put(holder, inventory, 31, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    private void openCheckpoints(Player player) {
        Holder holder = new Holder(Kind.CHECKPOINTS);
        Inventory inventory = Bukkit.createInventory(holder, 27, Component.text("PRISMA · контрольные точки", NamedTextColor.RED));
        holder.inventory = inventory;
        fill(inventory, Material.BLACK_STAINED_GLASS_PANE);
        Map<String, PlayerJourneyStore.Point> points = journey.checkpoints(player.getUniqueId());
        int slot = 11;
        for (Map.Entry<String, PlayerJourneyStore.Point> entry : points.entrySet()) {
            PlayerJourneyStore.Point p = entry.getValue();
            put(holder, inventory, slot++, Material.LODESTONE, entry.getKey(), NamedTextColor.RED, List.of(
                where(p.x(), p.y(), p.z(), p.world()), "§aЛКМ§7 — телепорт"), "checkpoint go " + entry.getKey(), "checkpoint go " + entry.getKey());
        }
        if (points.isEmpty()) {
            put(holder, inventory, 13, Material.BARRIER, "Точек пока нет", NamedTextColor.GRAY, List.of(
                "§7Вернитесь в меню и нажмите ПКМ", "§7на «Контрольные точки»"), "@back", "@back");
        }
        put(holder, inventory, 22, Material.ARROW, "Назад", NamedTextColor.WHITE, List.of(), "@back", "@back");
        player.openInventory(inventory);
    }

    private List<String> spawnLore() {
        SpawnPointsStore.SpawnPoint spawn = spawns.get(SpawnPointsStore.MAIN_SPAWN_ID);
        List<String> lore = new ArrayList<>();
        lore.add(spawn == null ? "§7Основной спавн ещё не задан" : "§7Основной спавн сервера");
        lore.add("§aЛКМ§7 — телепорт");
        return lore;
    }

    private static String where(double x, double y, double z, String world) {
        return "§7" + Math.round(x) + ", " + Math.round(y) + ", " + Math.round(z) + " §8(" + world + ")";
    }

    private static void fill(Inventory inventory, Material material) {
        ItemStack pane = new ItemStack(material);
        ItemMeta meta = pane.getItemMeta();
        meta.displayName(Component.text(" "));
        pane.setItemMeta(meta);
        for (int i = 0; i < inventory.getSize(); i++) inventory.setItem(i, pane);
    }

    private static void put(Holder holder, Inventory inventory, int slot, Material material, String title,
                            NamedTextColor color, List<String> lore, String leftAction, String rightAction) {
        ItemStack item = new ItemStack(material);
        ItemMeta meta = item.getItemMeta();
        meta.displayName(Component.text(title, color).decoration(TextDecoration.ITALIC, false));
        List<Component> lines = new ArrayList<>();
        for (String line : lore) lines.add(legacy(line));
        meta.lore(lines);
        item.setItemMeta(meta);
        inventory.setItem(slot, item);
        holder.actions.put(slot, new String[]{leftAction, rightAction});
    }

    private static Component legacy(String text) {
        return net.kyori.adventure.text.serializer.legacy.LegacyComponentSerializer.legacySection()
            .deserialize(text).decoration(TextDecoration.ITALIC, false);
    }

    // ------------------------------------------------------------------ clicks

    @EventHandler(priority = EventPriority.HIGHEST, ignoreCancelled = true)
    public void onClick(InventoryClickEvent event) {
        if (!(event.getView().getTopInventory().getHolder() instanceof Holder holder)) return;
        event.setCancelled(true); // nothing can be taken out of or put into the menu
        if (!(event.getWhoClicked() instanceof Player player)) return;
        if (event.getClickedInventory() != event.getView().getTopInventory()) return;
        String[] actions = holder.actions.get(event.getSlot());
        if (actions == null) return;
        ClickType click = event.getClick();
        String action = (click == ClickType.RIGHT || click == ClickType.SHIFT_RIGHT) ? actions[1] : actions[0];
        Bukkit.getScheduler().runTask(plugin, () -> run(player, holder, action));
    }

    @EventHandler(priority = EventPriority.HIGHEST, ignoreCancelled = true)
    public void onDrag(InventoryDragEvent event) {
        if (event.getView().getTopInventory().getHolder() instanceof Holder) event.setCancelled(true);
    }

    private void run(Player player, Holder holder, String action) {
        if (!player.isOnline() || action == null) return;
        switch (action) {
            case "@checkpoints" -> openCheckpoints(player);
            case "@back" -> open(player);
            case "@noop" -> { }
            case "@checkpoint-here" -> {
                player.closeInventory();
                Map<String, PlayerJourneyStore.Point> taken = journey.checkpoints(player.getUniqueId());
                int next = 1;
                while (taken.containsKey("point" + next)) next++; // never overwrite an existing point
                player.performCommand("checkpoint set point" + next);
            }
            default -> {
                player.closeInventory();
                player.performCommand(action);
            }
        }
    }
}
