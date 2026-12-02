-- PRISMA Points shop sections: effects, buffs, unique enchantments, accessories, other (no raw resources: that is the exchanger).
-- Prices are PP sinks. Items are described by payload; the plugin builds the stack (material, name, enchants, colour).

alter table public.pp_shop_items add column if not exists category text not null default 'other';
alter table public.pp_shop_items drop constraint if exists pp_shop_items_kind_check;
alter table public.pp_shop_items add constraint pp_shop_items_kind_check check (kind in ('effect', 'item'));
alter table public.pp_shop_items drop constraint if exists pp_shop_items_category_check;
alter table public.pp_shop_items add constraint pp_shop_items_category_check
  check (category in ('effect', 'buff', 'enchant', 'accessory', 'other'));

update public.pp_shop_items set category = 'effect' where kind = 'effect' and category = 'other';

insert into public.pp_shop_items(sku, title, description, price, kind, category, payload, sort) values
  ('strength_10', 'Сила I · 10 мин', 'Больше урона в ближнем бою', 20, 'effect', 'buff', '{"effect":"STRENGTH","seconds":600,"amplifier":0}', 110),
  ('resist_10', 'Сопротивление · 10 мин', 'Меньше получаемого урона', 20, 'effect', 'buff', '{"effect":"RESISTANCE","seconds":600,"amplifier":0}', 120),
  ('fireres_30', 'Огнеупорность · 30 мин', 'Огонь и лава не страшны', 12, 'effect', 'buff', '{"effect":"FIRE_RESISTANCE","seconds":1800,"amplifier":0}', 130),
  ('water_30', 'Подводное дыхание · 30 мин', 'Дышать под водой', 8, 'effect', 'buff', '{"effect":"WATER_BREATHING","seconds":1800,"amplifier":0}', 140),
  ('ench_sword', 'Клинок Призмы', 'Алмазный меч: Острота VI, Прочность IV, Зачарование «Починка»', 350, 'item', 'enchant',
    '{"material":"DIAMOND_SWORD","name":"Клинок Призмы","enchants":{"SHARPNESS":6,"UNBREAKING":4,"MENDING":1}}', 210),
  ('ench_pick', 'Кирка Призмы', 'Алмазная кирка: Эффективность VI, Прочность IV, Починка', 300, 'item', 'enchant',
    '{"material":"DIAMOND_PICKAXE","name":"Кирка Призмы","enchants":{"EFFICIENCY":6,"UNBREAKING":4,"MENDING":1}}', 220),
  ('ench_book_mending', 'Книга «Починка»', 'Зачарованная книга Починки', 150, 'item', 'enchant',
    '{"material":"ENCHANTED_BOOK","name":"Книга Призмы: Починка","enchants":{"MENDING":1}}', 230),
  ('ench_boots', 'Сапоги Призмы', 'Алмазные сапоги: Подводная ходьба III, Лёгкость падения IV, Прочность III', 250, 'item', 'enchant',
    '{"material":"DIAMOND_BOOTS","name":"Сапоги Призмы","enchants":{"DEPTH_STRIDER":3,"FEATHER_FALLING":4,"UNBREAKING":3}}', 240),
  ('acc_crown', 'Корона PRISMA', 'Золотой шлем-корона с Прочностью III', 120, 'item', 'accessory',
    '{"material":"GOLDEN_HELMET","name":"Корона PRISMA","enchants":{"UNBREAKING":3}}', 310),
  ('acc_cloak', 'Плащ Призмы', 'Фиолетовый кожаный нагрудник', 80, 'item', 'accessory',
    '{"material":"LEATHER_CHESTPLATE","name":"Плащ Призмы","color":"#7C5CFF","enchants":{"UNBREAKING":3}}', 320),
  ('acc_boots', 'Ботинки странника', 'Фиолетовые кожаные ботинки, Лёгкость падения IV', 90, 'item', 'accessory',
    '{"material":"LEATHER_BOOTS","name":"Ботинки странника","color":"#7C5CFF","enchants":{"FEATHER_FALLING":4}}', 330),
  ('misc_nametag', 'Бирка', 'Именная бирка для питомца', 15, 'item', 'other', '{"material":"NAME_TAG","amount":1}', 410),
  ('misc_totem', 'Тотем бессмертия', 'Спасает от смерти один раз', 250, 'item', 'other', '{"material":"TOTEM_OF_UNDYING","amount":1}', 420),
  ('misc_shulker', 'Шалкер-бокс', 'Переносной ящик на 27 слотов', 120, 'item', 'other', '{"material":"SHULKER_BOX","amount":1}', 430)
on conflict (sku) do nothing;

create or replace function public.mc_pp_catalog(p_user_id uuid)
returns json
language plpgsql stable security definer set search_path=''
as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return json_build_object('success', true,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user_id), 0),
    'sell', coalesce((select json_agg(json_build_object('item', s.item, 'title', s.title, 'pp_per_16', s.pp_per_16,
        'cap_left', greatest(s.daily_cap - coalesce(d.qty, 0), 0)) order by s.pp_per_16)
      from public.pp_sell_prices s
      left join public.pp_sell_daily d on d.user_id = p_user_id and d.item = s.item and d.day = (now() at time zone 'utc')::date
      where s.active), '[]'::json),
    'shop', coalesce((select json_agg(json_build_object('sku', i.sku, 'title', i.title, 'description', i.description,
        'price', i.price, 'kind', i.kind, 'category', i.category, 'payload', i.payload) order by i.sort)
      from public.pp_shop_items i where i.active), '[]'::json));
end;
$function$;
revoke all on function public.mc_pp_catalog(uuid) from public, anon, authenticated;
grant execute on function public.mc_pp_catalog(uuid) to service_role;
