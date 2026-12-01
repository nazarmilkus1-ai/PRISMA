package team.prisma.plugin.lands;

import org.bukkit.Location;
import org.bukkit.block.Block;
import org.bukkit.block.Container;
import org.bukkit.entity.Entity;
import org.bukkit.entity.Player;
import org.bukkit.entity.Projectile;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.block.Action;
import org.bukkit.event.block.BlockBreakEvent;
import org.bukkit.event.block.BlockBurnEvent;
import org.bukkit.event.block.BlockExplodeEvent;
import org.bukkit.event.block.BlockFromToEvent;
import org.bukkit.event.block.BlockIgniteEvent;
import org.bukkit.event.block.BlockPistonExtendEvent;
import org.bukkit.event.block.BlockPistonRetractEvent;
import org.bukkit.event.block.BlockPlaceEvent;
import org.bukkit.event.entity.EntityChangeBlockEvent;
import org.bukkit.event.entity.EntityDamageByEntityEvent;
import org.bukkit.event.entity.EntityExplodeEvent;
import org.bukkit.event.hanging.HangingBreakByEntityEvent;
import org.bukkit.event.hanging.HangingBreakEvent;
import org.bukkit.event.player.PlayerBucketEmptyEvent;
import org.bukkit.event.player.PlayerBucketFillEvent;
import org.bukkit.event.player.PlayerInteractEntityEvent;
import org.bukkit.event.player.PlayerInteractEvent;
import org.bukkit.event.player.PlayerMoveEvent;
import team.prisma.plugin.modules.ModuleStateCache;

/** Keeps other people out of a claimed chunk: building, containers, animals, explosions, fire and flowing liquids. */
public final class LandListener implements Listener {
    public static final String BYPASS_PERMISSION = "prisma.land.bypass";
    private static final String MODULE = "minecraft-village-protection";

    private final LandStore store;
    private final ModuleStateCache modules;

    public LandListener(LandStore store, ModuleStateCache modules) {
        this.store = store;
        this.modules = modules;
    }

    private boolean off() {
        return modules.hasFreshState() && !modules.isEnabled(MODULE);
    }

    private boolean may(Player player, Location location) {
        LandStore.Claim claim = store.at(location);
        if (claim == null || claim.mayBuild(player.getUniqueId()) || player.hasPermission(BYPASS_PERMISSION)) return true;
        player.sendActionBar(net.kyori.adventure.text.Component.text(
            "§cЭто территория игрока §f" + claim.ownerName() + "§c. Здесь нельзя это делать."));
        return false;
    }

    private boolean claimed(Location location) {
        return store.at(location) != null;
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onBreak(BlockBreakEvent event) {
        if (!off() && !may(event.getPlayer(), event.getBlock().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onPlace(BlockPlaceEvent event) {
        if (!off() && !may(event.getPlayer(), event.getBlockPlaced().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onInteract(PlayerInteractEvent event) {
        if (off()) return;
        Block block = event.getClickedBlock();
        if (block == null) return;
        boolean trample = event.getAction() == Action.PHYSICAL
            && block.getType() == org.bukkit.Material.FARMLAND;
        boolean opensStorage = event.getAction() == Action.RIGHT_CLICK_BLOCK
            && block.getState() instanceof Container;
        if ((trample || opensStorage) && !may(event.getPlayer(), block.getLocation())) {
            event.setCancelled(true);
        }
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onInteractEntity(PlayerInteractEntityEvent event) {
        if (off()) return;
        Entity target = event.getRightClicked();
        if ((target instanceof org.bukkit.entity.ArmorStand || target instanceof org.bukkit.entity.ItemFrame
            || target instanceof org.bukkit.entity.Animals || target instanceof org.bukkit.entity.Vehicle)
            && !may(event.getPlayer(), target.getLocation())) {
            event.setCancelled(true);
        }
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onHit(EntityDamageByEntityEvent event) {
        if (off()) return;
        Entity victim = event.getEntity();
        if (victim instanceof Player) return; // PvP is not a land matter
        Entity attacker = event.getDamager();
        if (attacker instanceof Projectile projectile && projectile.getShooter() instanceof Entity shooter) attacker = shooter;
        boolean protectedVictim = victim instanceof org.bukkit.entity.Animals
            || victim instanceof org.bukkit.entity.ArmorStand
            || victim instanceof org.bukkit.entity.ItemFrame
            || victim instanceof org.bukkit.entity.Villager;
        if (!protectedVictim || !claimed(victim.getLocation())) return;
        if (attacker instanceof Player player) {
            if (!may(player, victim.getLocation())) event.setCancelled(true);
        } else {
            event.setCancelled(true);
        }
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onHangingBreak(HangingBreakEvent event) {
        if (off()) return;
        if (event instanceof HangingBreakByEntityEvent byEntity && byEntity.getRemover() instanceof Player player) {
            if (!may(player, event.getEntity().getLocation())) event.setCancelled(true);
            return;
        }
        if (claimed(event.getEntity().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onEmptyBucket(PlayerBucketEmptyEvent event) {
        if (!off() && !may(event.getPlayer(), event.getBlock().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onFillBucket(PlayerBucketFillEvent event) {
        if (!off() && !may(event.getPlayer(), event.getBlock().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onMobGriefing(EntityChangeBlockEvent event) {
        if (off() || event.getEntity() instanceof Player) return;
        if (claimed(event.getBlock().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onBlockExplode(BlockExplodeEvent event) {
        if (!off()) event.blockList().removeIf(block -> claimed(block.getLocation()));
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onEntityExplode(EntityExplodeEvent event) {
        if (!off()) event.blockList().removeIf(block -> claimed(block.getLocation()));
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onBurn(BlockBurnEvent event) {
        if (!off() && claimed(event.getBlock().getLocation())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onIgnite(BlockIgniteEvent event) {
        if (off() || !claimed(event.getBlock().getLocation())) return;
        Player igniter = event.getPlayer();
        if (igniter == null || !may(igniter, event.getBlock().getLocation())) event.setCancelled(true);
    }

    /** Lava and water must not run from outside into somebody's chunk. */
    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onLiquidFlow(BlockFromToEvent event) {
        if (off()) return;
        LandStore.Claim target = store.at(event.getToBlock().getLocation());
        if (target == null) return;
        LandStore.Claim source = store.at(event.getBlock().getLocation());
        if (source == null || !source.owner().equals(target.owner())) event.setCancelled(true);
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onPistonExtend(BlockPistonExtendEvent event) {
        if (off()) return;
        LandStore.Claim own = store.at(event.getBlock().getLocation());
        for (Block moved : event.getBlocks()) {
            Block destination = moved.getRelative(event.getDirection());
            if (crossesBorder(own, destination.getLocation()) || crossesBorder(own, moved.getLocation())) {
                event.setCancelled(true);
                return;
            }
        }
    }

    @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
    public void onPistonRetract(BlockPistonRetractEvent event) {
        if (off()) return;
        LandStore.Claim own = store.at(event.getBlock().getLocation());
        for (Block moved : event.getBlocks()) {
            if (crossesBorder(own, moved.getLocation())) {
                event.setCancelled(true);
                return;
            }
        }
    }

    private boolean crossesBorder(LandStore.Claim own, Location location) {
        LandStore.Claim there = store.at(location);
        return there != null && (own == null || !own.owner().equals(there.owner()));
    }

    /** Tells a player which land they walk into, once per chunk change. */
    @EventHandler(ignoreCancelled = true)
    public void onMove(PlayerMoveEvent event) {
        Location from = event.getFrom();
        Location to = event.getTo();
        if (to == null || (from.getBlockX() >> 4 == to.getBlockX() >> 4 && from.getBlockZ() >> 4 == to.getBlockZ() >> 4
            && from.getWorld() == to.getWorld())) return;
        if (off()) return;
        LandStore.Claim now = store.at(to);
        LandStore.Claim before = store.at(from);
        if (now == null && before == null) return;
        if (now != null && before != null && now.owner().equals(before.owner())) return;
        Player player = event.getPlayer();
        if (now != null) {
            player.sendActionBar(net.kyori.adventure.text.Component.text(
                (now.mayBuild(player.getUniqueId()) ? "§aВаша территория" : "§6Территория игрока §f" + now.ownerName())));
        } else {
            player.sendActionBar(net.kyori.adventure.text.Component.text("§7Вы покинули территорию"));
        }
    }
}
