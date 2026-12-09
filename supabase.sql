-- شغّل الملف كله في Supabase > SQL Editor > New query
create extension if not exists pgcrypto;

create table if not exists public.quizzes (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null default encode(gen_random_bytes(6),'hex'),
  owner_name text not null,
  owner_token text not null default encode(gen_random_bytes(24),'hex'),
  questions jsonb not null,
  created_at timestamptz not null default now()
);
create table if not exists public.quiz_results (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  player_name text not null,
  score int not null check(score between 0 and 10),
  answers jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.quizzes enable row level security;
alter table public.quiz_results enable row level security;
revoke all on public.quizzes from anon, authenticated;
revoke all on public.quiz_results from anon, authenticated;

create or replace function public.create_quiz(p_owner_name text,p_questions jsonb)
returns jsonb language plpgsql security definer set search_path=public as $$
declare q public.quizzes;
begin
 if length(trim(p_owner_name)) not between 1 and 35 then raise exception 'اسم غير صالح'; end if;
 if jsonb_typeof(p_questions)<>'array' or jsonb_array_length(p_questions)<>10 then raise exception 'لازم 10 أسئلة'; end if;
 insert into public.quizzes(owner_name,questions) values(trim(p_owner_name),p_questions) returning * into q;
 return jsonb_build_object('slug',q.slug,'owner_token',q.owner_token);
end; $$;

create or replace function public.get_quiz(p_slug text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare q public.quizzes;
begin
 select * into q from public.quizzes where slug=p_slug;
 if not found then return null; end if;
 return jsonb_build_object('slug',q.slug,'owner_name',q.owner_name,'questions',
   (select jsonb_agg(jsonb_build_object('question',x->>'question','a',x->>'a','b',x->>'b','correct',(x->>'correct')::int) order by ord)
    from jsonb_array_elements(q.questions) with ordinality e(x,ord)));
end; $$;

create or replace function public.submit_quiz_result(p_slug text,p_player_name text,p_score int,p_answers jsonb)
returns jsonb language plpgsql security definer set search_path=public as $$
declare q public.quizzes; r public.quiz_results;
begin
 if length(trim(p_player_name)) not between 1 and 35 then raise exception 'اكتب اسم صالح'; end if;
 if p_score not between 0 and 10 or jsonb_typeof(p_answers)<>'array' or jsonb_array_length(p_answers)<>10 then raise exception 'بيانات النتيجة غير صحيحة'; end if;
 select * into q from public.quizzes where slug=p_slug;
 if not found then raise exception 'الاختبار غير موجود'; end if;
 insert into public.quiz_results(quiz_id,player_name,score,answers) values(q.id,trim(p_player_name),p_score,p_answers) returning * into r;
 return jsonb_build_object('ok',true);
end; $$;

create or replace function public.get_quiz_results(p_slug text,p_owner_token text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare q public.quizzes; res jsonb;
begin
 select * into q from public.quizzes where slug=p_slug and owner_token=p_owner_token;
 if not found then raise exception 'رابط لوحة النتائج غير صحيح'; end if;
 select coalesce(jsonb_agg(jsonb_build_object(
   'player_name',r.player_name,'score',r.score,'created_at',r.created_at,
   'answers',(select jsonb_agg(jsonb_build_object('question',a->>'question','selected',a->>'selected','is_correct',a->>'correct') order by ord)
      from jsonb_array_elements(r.answers) with ordinality z(a,ord))
 ) order by r.created_at desc),'[]'::jsonb) into res
 from public.quiz_results r where r.quiz_id=q.id;
 return jsonb_build_object('owner_name',q.owner_name,'results',res);
end; $$;

revoke all on function public.create_quiz(text,jsonb) from public;
revoke all on function public.get_quiz(text) from public;
revoke all on function public.submit_quiz_result(text,text,int,jsonb) from public;
revoke all on function public.get_quiz_results(text,text) from public;
grant execute on function public.create_quiz(text,jsonb) to anon, authenticated;
grant execute on function public.get_quiz(text) to anon, authenticated;
grant execute on function public.submit_quiz_result(text,text,int,jsonb) to anon, authenticated;
grant execute on function public.get_quiz_results(text,text) to anon, authenticated;
