-- Site view of the story: chapter, gates and quests of the signed-in participant (read-only; progress is earned in the game).
create or replace function public.participant_story_status() returns json
language plpgsql security definer set search_path='' as $$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.story_status(me);
end; $$;
revoke all on function public.participant_story_status() from public, anon;
grant execute on function public.participant_story_status() to authenticated;
