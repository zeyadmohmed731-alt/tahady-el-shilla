-- RLS + question-selection tests. Run in the Supabase SQL Editor on a TEST project. Ends with ROLLBACK (nothing persists).
-- a1 = host, a2 = room member, a3 = outsider who also writes custom questions. Any failed assert aborts with its message.
begin;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1','host@t.test'),('00000000-0000-0000-0000-0000000000a2','member@t.test'),('00000000-0000-0000-0000-0000000000a3','outsider@t.test');

-- 1) host creates a room; bad category is rejected
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',true); set local role authenticated;
do $$ declare r record; begin
  select * into r from create_room('football');
  perform set_config('test.room', r.room_id::text, true); perform set_config('test.code', r.code, true);
  assert (select count(*) from rooms) = 1, 'host must see own room';
  assert (select count(*) from room_players) = 1, 'host must see lobby players (no recursion)';
  begin perform create_room('custom'); assert false, 'custom without quiz allowed';
  exception when others then assert sqlerrm = 'BAD_CATEGORY', 'expected BAD_CATEGORY, got ' || sqlerrm; end;
  begin insert into questions (owner, category, body, options, correct_index)
          values ('00000000-0000-0000-0000-0000000000a1','football','a1 private question','["a","b","c","d"]',0);
  end;
end $$;

-- 2) outsider: sees nothing; can add a PRIVATE question tagged football; cannot forge owner
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a3","role":"authenticated"}',true); set local role authenticated;
do $$ declare v uuid; begin
  assert (select count(*) from rooms) = 0, 'outsider must not see rooms';
  assert (select count(*) from room_players) = 0, 'outsider must not see room_players';
  begin perform start_match(current_setting('test.room')::uuid); assert false, 'outsider started a match';
  exception when others then assert sqlerrm = 'NOT_HOST', 'expected NOT_HOST, got ' || sqlerrm; end;
  insert into questions (owner, category, body, options, correct_index)
    values ('00000000-0000-0000-0000-0000000000a3','football','poisoned question','["a","b","c","d"]',0) returning id into v;
  perform set_config('test.pq', v::text, true);
  begin insert into questions (owner, category, body, options, correct_index) values ('00000000-0000-0000-0000-0000000000a1','football','forged','["a","b","c","d"]',0);
        assert false, 'forged owner accepted'; exception when insufficient_privilege then null; end;
  begin insert into questions (owner, category, body, options, correct_index) values (null,'football','builtin-forge','["a","b","c","d"]',0);
        assert false, 'owner NULL (built-in) insert accepted'; exception when insufficient_privilege then null; end;
  begin update questions set owner = null where id = v; assert false, 'owner column updatable';
        exception when insufficient_privilege then null; end;
  begin perform correct_index from questions limit 1; assert false, 'answer key readable';
        exception when insufficient_privilege then null; end;
  assert (select count(*) from my_questions()) = 1, 'owner must get own question via my_questions()';
end $$;

-- 3) member joins by code; bad code rejected; cannot start
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}',true); set local role authenticated;
do $$ begin
  perform join_room(current_setting('test.code'));
  begin perform join_room('abc'); assert false, 'bad code accepted'; exception when others then assert sqlerrm = 'BAD_CODE', sqlerrm; end;
  assert (select count(*) from rooms) = 1, 'member must see room';
  assert (select count(*) from room_players) = 2, 'member must see both players';
  begin perform start_match(current_setting('test.room')::uuid); assert false, 'member started a match';
  exception when others then assert sqlerrm = 'NOT_HOST', 'expected NOT_HOST, got ' || sqlerrm; end;
end $$;

-- 4) host: cannot see the private question; start the public match
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',true); set local role authenticated;
do $$ begin
  assert (select count(*) from questions where id = current_setting('test.pq')::uuid) = 0, 'host can read a3 private question';
  assert (select count(*) from my_questions()) = 1, 'a1 my_questions must return only own rows';
  perform set_config('test.match', start_match(current_setting('test.room')::uuid)::text, true);
end $$;

-- 5) as superuser: the public match contains ONLY built-in questions and is ranked
reset role;
do $$ declare m record; begin
  select * into m from matches where id = current_setting('test.match')::uuid;
  assert array_position(m.question_ids, current_setting('test.pq')::uuid) is null, 'private question leaked into public match';
  assert (select count(*) from questions where id = any (m.question_ids) and owner is not null) = 0, 'non built-in question in public match';
  assert m.ranked, 'public match must be ranked';
end $$;

-- 6) member sees match; outsider does not
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}',true); set local role authenticated;
do $$ begin
  assert (select count(*) from matches) = 1, 'member must see match';
  assert (select count(*) from match_players) = 2, 'member must see match_players';
end $$;
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a3","role":"authenticated"}',true); set local role authenticated;
do $$ begin
  assert (select count(*) from matches) = 0, 'outsider must not see matches';
  assert (select count(*) from match_players) = 0, 'outsider must not see match_players';
  begin update profiles set xp = 99999; assert false, 'xp was editable'; exception when insufficient_privilege then null; end;
  begin insert into rooms (code, host, category) values ('000000','00000000-0000-0000-0000-0000000000a3','x'); assert false, 'direct room insert';
        exception when others then null; end;
end $$;

-- 7) custom-quiz room: only its owner/public can use it; match is unranked and uses only the quiz
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a3","role":"authenticated"}',true); set local role authenticated;
do $$ declare v uuid; r record; begin
  insert into quizzes (owner, title, category, is_public) values ('00000000-0000-0000-0000-0000000000a3','q','custom',false) returning id into v;
  insert into quiz_questions (quiz_id, question_id, position) values (v, current_setting('test.pq')::uuid, 1);
  perform set_config('test.quiz', v::text, true);
  select * into r from create_room('custom', v);
  perform set_config('test.qroom', r.room_id::text, true);
  perform set_config('test.qmatch', start_match(r.room_id)::text, true);
  assert (select not ranked from matches where id = current_setting('test.qmatch')::uuid), 'quiz match must be unranked';
  assert (select question_ids = array[current_setting('test.pq')::uuid] from matches where id = current_setting('test.qmatch')::uuid), 'quiz match must use only quiz questions';
end $$;
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',true); set local role authenticated;
do $$ declare v uuid; begin
  begin perform create_room('custom', current_setting('test.quiz')::uuid); assert false, 'used a3 private quiz';
  exception when others then assert sqlerrm = 'QUIZ_NOT_ALLOWED', 'expected QUIZ_NOT_ALLOWED, got ' || sqlerrm; end;
  select id into v from my_questions() limit 1;      -- a1 private question
  perform set_config('test.p1', v::text, true);
end $$;
reset role; select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-0000000000a3","role":"authenticated"}',true); set local role authenticated;
do $$ begin   -- cannot attach someone else's private question to own quiz
  begin insert into quiz_questions (quiz_id, question_id, position) values (current_setting('test.quiz')::uuid, current_setting('test.p1')::uuid, 2);
        assert false, 'attached foreign private question'; exception when insufficient_privilege then null; end;
end $$;

-- 8) anon cannot execute RPCs or touch questions
reset role; set local role anon;
do $$ begin
  begin perform create_room('football'); assert false, 'anon executed create_room'; exception when insufficient_privilege then null; end;
  begin perform my_questions(); assert false, 'anon executed my_questions'; exception when insufficient_privilege then null; end;
  begin perform 1 from questions; assert false, 'anon read questions'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'ALL TESTS PASSED' as result;
rollback;
