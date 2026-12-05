\set ON_ERROR_STOP on
insert into core.members(id, display_name, status, joined_at) values ('00000000-0000-0000-0000-0000000000e1', 'Hero', 'member', now());
insert into core.identities(member_id, kind, external_id) values ('00000000-0000-0000-0000-0000000000e1', 'web', '00000000-0000-0000-0000-0000000000e9');

insert into story.chapters(id, title, unlocks, sort) values (1, 'Обсерватория', null, 1), (2, 'Эхо', 'NETHER', 2), (3, 'Конец', null, 3);
insert into story.journal_entries(id, chapter_id, title, body) values ('letter_arden', 1, 'Письмо Ардена', 'Если кто-нибудь найдёт эти записи...');
insert into story.quests(id, scope, chapter_id, sort, title, reward_pp, journal_entry) values
  ('c1_logs', 'story', 1, 1, 'Первые брёвна', 10, null),
  ('c1_archive', 'story', 1, 2, 'Архив Ардена', 20, 'letter_arden'),
  ('c2_iron', 'story', 2, 1, 'Железо', 15, null);
insert into story.quest_steps(id, quest_id, sort, kind, target, amount, description) values
  ('c1_logs_1', 'c1_logs', 1, 'mine', '%_LOG', 4, 'Добыть 4 бревна'),
  ('c1_archive_1', 'c1_archive', 1, 'visit_place', 'valdor_archive', 1, 'Найти архив'),
  ('c1_archive_2', 'c1_archive', 2, 'talk', 'keeper', 1, 'Поговорить с Хранителем'),
  ('c2_iron_1', 'c2_iron', 1, 'mine', '%IRON_ORE', 2, 'Добыть железо');
insert into story.quests(id, scope, period, title, reward_pp) values ('wk_zombie', 'contract', 'weekly', 'Контракт: нежить', 5);
insert into story.quests(id, scope, chapter_id, title) values ('never_open', 'story', 3, 'Закрытая');
insert into story.quest_steps(id, quest_id, kind, target, amount) values ('wk_zombie_1', 'wk_zombie', 'kill', 'ZOMBIE', 3), ('never_1', 'never_open', 'kill', 'ZOMBIE', 1);

set role service_role;
do $$ declare r json; m uuid := '00000000-0000-0000-0000-0000000000e1'; begin
  assert public.svc_story_event('00000000-0000-0000-0000-0000000000ff', 'mine', 'OAK_LOG', 1)->>'error' = 'NOT_A_MEMBER';
  r := public.svc_story_event(m, 'mine', 'OAK_LOG', 3);
  assert json_array_length(r->'completed') = 0, 'three of four logs do not finish the quest';
  r := public.svc_story_event(m, 'mine', 'BIRCH_LOG', 5);
  assert json_array_length(r->'completed') = 1 and (r->'completed'->0->>'id') = 'c1_logs', 'wildcard target matches and the count is capped: ' || r;
  r := public.svc_story_event(m, 'mine', 'OAK_LOG', 5);
  assert json_array_length(r->'completed') = 0, 'a finished quest cannot pay twice';
  r := public.svc_story_event(m, 'mine', 'IRON_ORE', 5);
  assert json_array_length(r->'completed') = 0, 'chapter 2 quests are closed in chapter 1';
  r := public.svc_story_event(m, 'visit_place', 'valdor_archive');
  assert json_array_length(r->'completed') = 0 and r->>'chapter_advanced_to' is null, 'a quest needs all its steps';
  r := public.svc_story_event(m, 'talk', 'keeper');
  assert (r->'completed'->0->>'id') = 'c1_archive', 'last step completes the quest: ' || r;
  assert (r->>'chapter_advanced_to')::int = 2 and r->>'unlocks' = 'NETHER', 'finishing the chapter opens the next and reports the unlock: ' || r;
  r := public.svc_story_event(m, 'mine', 'DEEPSLATE_IRON_ORE', 2);
  assert (r->'completed'->0->>'id') = 'c2_iron', 'chapter 2 quests work now: ' || r;
  assert r->>'chapter_advanced_to' = '3', 'chapter 3 is reached';
  -- the last chapter has a quest nobody can finish by design; the member stays in it
  r := public.svc_story_event(m, 'kill', 'ZOMBIE', 10);
  assert (select count(*) from json_array_elements(r->'completed') x where x->>'id' = 'wk_zombie') = 1, 'weekly contract completes: ' || r;
  assert json_array_length(public.svc_story_event(m, 'kill', 'ZOMBIE', 10)->'completed') = 0, 'weekly contract pays once per week';
end $$;
reset role;

do $$ begin
  assert (select balance from economy.accounts where member_id = '00000000-0000-0000-0000-0000000000e1') = 10 + 20 + 15 + 5, 'rewards paid exactly once each';
  assert (select count(*) from story.member_journal) = 1, 'journal entry unlocked';
  assert (select count(*) from ops.outbox where target = 'plugin' and topic = 'story.chapter') = 2, 'chapter events emitted once per chapter';
  assert (select coalesce(sum(delta), 0) from economy.ledger) = 0, 'ledger still balanced';
end $$;

select t.as_user('00000000-0000-0000-0000-0000000000e9');
set role authenticated;
do $$ declare s json; begin
  s := public.app_story_status();
  assert (s->>'chapter')::int = 3 and json_array_length(s->'journal') = 1, 'status reflects progress: ' || s;
end $$;
reset role;
