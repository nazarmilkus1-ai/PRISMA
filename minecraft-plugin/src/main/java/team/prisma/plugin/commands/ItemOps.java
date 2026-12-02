package team.prisma.plugin.commands;

import org.bukkit.Material;
import org.bukkit.entity.Player;
import org.bukkit.inventory.ItemStack;

import java.util.Map;

/** Plain-stack inventory helpers shared by the economy commands. Renamed or enchanted items are never touched. */
final class ItemOps {
    private ItemOps() {
    }

    static int count(Player player, Material material) {
        int total = 0;
        for (ItemStack stack : player.getInventory().getStorageContents()) {
            if (stack != null && stack.getType() == material && !stack.hasItemMeta()) total += stack.getAmount();
        }
        return total;
    }

    /** Removes exactly {@code want} items, or nothing when the player has fewer. */
    static boolean take(Player player, Material material, int want) {
        if (count(player, material) < want) return false;
        int left = want;
        ItemStack[] contents = player.getInventory().getStorageContents();
        for (int i = 0; i < contents.length && left > 0; i++) {
            ItemStack stack = contents[i];
            if (stack == null || stack.getType() != material || stack.hasItemMeta()) continue;
            int remove = Math.min(left, stack.getAmount());
            if (remove == stack.getAmount()) contents[i] = null; else stack.setAmount(stack.getAmount() - remove);
            left -= remove;
        }
        player.getInventory().setStorageContents(contents);
        return true;
    }

    static void give(Player player, Material material, int amount) {
        int left = amount;
        while (left > 0) {
            int part = Math.min(left, material.getMaxStackSize());
            Map<Integer, ItemStack> rest = player.getInventory().addItem(new ItemStack(material, part));
            for (ItemStack extra : rest.values()) player.getWorld().dropItemNaturally(player.getLocation(), extra);
            left -= part;
        }
    }
}
