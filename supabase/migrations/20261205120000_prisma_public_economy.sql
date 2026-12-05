-- Public, read-only economy snapshot for the website: latest exchange price, 24h change, bank fund. No personal data, no writes.
create or replace function public.get_public_economy() returns json
language plpgsql stable security definer set search_path='' as $function$
declare p numeric; ref numeric; hi numeric; lo numeric;
begin
  select price into p from public.market_ticks order by ts desc limit 1;
  if p is null then return json_build_object('available', false); end if;
  select price into ref from public.market_ticks where ts <= now() - interval '24 hours' order by ts desc limit 1;
  if ref is null then select price into ref from public.market_ticks order by ts asc limit 1; end if;
  select max(price), min(price) into hi, lo from public.market_ticks where ts >= now() - interval '24 hours';
  return json_build_object('available', true, 'price', p, 'change_pct', round((p - ref) / nullif(ref, 0) * 100, 2),
    'high', coalesce(hi, p), 'low', coalesce(lo, p),
    'pool', coalesce((select balance from public.pp_bank_pool where id), 0),
    'history', coalesce((select json_agg(json_build_array(extract(epoch from ts)::bigint, price) order by ts)
                         from (select ts, price from public.market_ticks where ts >= now() - interval '24 hours' order by ts desc limit 144) h), '[]'::json));
end;
$function$;
revoke all on function public.get_public_economy() from public, anon, authenticated;
grant execute on function public.get_public_economy() to anon, authenticated;
