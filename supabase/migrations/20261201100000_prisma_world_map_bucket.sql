-- Public bucket for the terrain tiles that the Minecraft plugin renders (PNG regions + index.json).
-- Reads are public (it is the community map); writes only with the service role key held by the plugin.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('world-map', 'world-map', true, 8388608, array['image/png', 'application/json'])
on conflict (id) do update
  set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
