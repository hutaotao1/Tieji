-- 铁记 1.8 · 组队共享热量池（在 Supabase SQL Editor 整段执行一次）
create table if not exists public.tieji_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text unique not null,
  owner uuid not null references public.tieji_users(id) on delete cascade,
  floor_kcal int not null default 1200,
  max_members int not null default 6,
  created_at timestamptz not null default now()
);
create table if not exists public.tieji_group_members (
  group_id uuid not null references public.tieji_groups(id) on delete cascade,
  user_id uuid not null references public.tieji_users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
create table if not exists public.tieji_group_day (
  group_id uuid not null references public.tieji_groups(id) on delete cascade,
  user_id uuid not null references public.tieji_users(id) on delete cascade,
  d date not null,
  target int not null default 0,
  kcal int not null default 0,
  part text default '',
  photos int not null default 0,
  meals int not null default 0,
  detail jsonb default '{}'::jsonb,
  upd timestamptz not null default now(),
  primary key (group_id, user_id, d)
);
create table if not exists public.tieji_group_likes (
  group_id uuid not null references public.tieji_groups(id) on delete cascade,
  d date not null,
  from_id uuid not null references public.tieji_users(id) on delete cascade,
  to_id uuid not null references public.tieji_users(id) on delete cascade,
  primary key (group_id, d, from_id, to_id)
);

alter table public.tieji_group_day add column if not exists detail jsonb default '{}'::jsonb;

alter table public.tieji_groups enable row level security;
alter table public.tieji_group_members enable row level security;
alter table public.tieji_group_day enable row level security;
alter table public.tieji_group_likes enable row level security;

create or replace function public.tj_gp_uid(p_token text)
returns uuid language sql security definer set search_path = public as $$
  select t.user_id from public.tieji_tokens t where t.token = p_token;
$$;

-- 我的小组状态
create or replace function public.tj_group_state(p_token text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_id uuid; v_g public.tieji_groups;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  select g.* into v_g from public.tieji_group_members m
    join public.tieji_groups g on g.id = m.group_id
   where m.user_id = v_id limit 1;
  if v_g.id is null then return jsonb_build_object('ok', true, 'group', null); end if;
  return jsonb_build_object('ok', true, 'uid', v_id,
    'group', jsonb_build_object(
      'id', v_g.id, 'name', v_g.name, 'code', v_g.code,
      'floor', v_g.floor_kcal, 'max', v_g.max_members, 'owner', v_g.owner,
      'members', coalesce((
        select jsonb_agg(jsonb_build_object(
          'uid', u.id, 'name', u.name,
          'target', coalesce(d.target, 0), 'kcal', coalesce(d.kcal, 0),
          'part', coalesce(d.part, ''), 'photos', coalesce(d.photos, 0),
          'meals', coalesce(d.meals, 0), 'detail', coalesce(d.detail, '{}'::jsonb), 'upd', d.upd,
          'likes', (select count(*) from public.tieji_group_likes l
                     where l.group_id = v_g.id and l.d = d.d and l.to_id = u.id),
          'liked', exists(select 1 from public.tieji_group_likes l
                     where l.group_id = v_g.id and l.d = d.d and l.to_id = u.id and l.from_id = v_id)
        ) order by m2.joined_at)
        from public.tieji_group_members m2
        join public.tieji_users u on u.id = m2.user_id
        left join public.tieji_group_day d
          on d.group_id = v_g.id and d.user_id = u.id and d.d = current_date
       where m2.group_id = v_g.id), '[]'::jsonb)
    ));
end $$;

-- 建组
create or replace function public.tj_group_create(p_token text, p_name text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare v_id uuid; v_gid uuid; v_code text; n int := 0;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  p_name := btrim(coalesce(p_name, ''));
  if char_length(p_name) < 2 then return jsonb_build_object('ok', false, 'err', '小组名字至少 2 个字'); end if;
  if char_length(p_name) > 14 then return jsonb_build_object('ok', false, 'err', '小组名字 14 字以内'); end if;
  if exists (select 1 from public.tieji_group_members where user_id = v_id) then
    return jsonb_build_object('ok', false, 'err', '你已经在一个小组里了，先退出再加入');
  end if;
  loop
    v_code := upper(substr(encode(gen_random_bytes(8), 'base64'), 1, 6));
    v_code := translate(v_code, '0O1Il+/=', '23456789');
    exit when not exists (select 1 from public.tieji_groups g where g.code = v_code);
    n := n + 1;
    if n > 40 then return jsonb_build_object('ok', false, 'err', '生成邀请码失败，再试一次'); end if;
  end loop;
  insert into public.tieji_groups(name, code, owner) values (p_name, v_code, v_id) returning id into v_gid;
  insert into public.tieji_group_members(group_id, user_id) values (v_gid, v_id);
  return jsonb_build_object('ok', true, 'gid', v_gid, 'code', v_code);
end $$;

-- 加入
create or replace function public.tj_group_join(p_token text, p_code text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_id uuid; v_g public.tieji_groups; v_cnt int;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  if exists (select 1 from public.tieji_group_members where user_id = v_id) then
    return jsonb_build_object('ok', false, 'err', '你已经在一个小组里了，先退出再加入');
  end if;
  select g.* into v_g from public.tieji_groups g where g.code = upper(btrim(p_code));
  if v_g.id is null then return jsonb_build_object('ok', false, 'err', '邀请码不对，检查一下大小写'); end if;
  select count(*) into v_cnt from public.tieji_group_members where group_id = v_g.id;
  if v_cnt >= v_g.max_members then return jsonb_build_object('ok', false, 'err', '这个小组满员了（最多 ' || v_g.max_members || ' 人）'); end if;
  insert into public.tieji_group_members(group_id, user_id) values (v_g.id, v_id);
  return jsonb_build_object('ok', true, 'gid', v_g.id);
end $$;

-- 退组
create or replace function public.tj_group_leave(p_token text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_id uuid; v_g public.tieji_groups; v_next uuid; v_left int;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  select g.* into v_g from public.tieji_group_members m
    join public.tieji_groups g on g.id = m.group_id where m.user_id = v_id limit 1;
  if v_g.id is null then return jsonb_build_object('ok', true); end if;
  delete from public.tieji_group_members where group_id = v_g.id and user_id = v_id;
  select count(*) into v_left from public.tieji_group_members where group_id = v_g.id;
  if v_left = 0 then
    delete from public.tieji_groups where id = v_g.id;
  elsif v_g.owner = v_id then
    select user_id into v_next from public.tieji_group_members
     where group_id = v_g.id order by joined_at limit 1;
    update public.tieji_groups set owner = v_next where id = v_g.id;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- 上报今天的数据（1.8.5 起多带一份当天明细，队友点开卡片能看见吃了什么、练了什么）
-- 先把这个名字下所有旧版本清掉，避免参数个数不同时创建出重载、RPC 调用报歧义
do $$
declare r record;
begin
  for r in select p.oid::regprocedure as sig
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where p.proname = 'tj_group_push' and n.nspname = 'public'
  loop
    execute 'drop function if exists public.' || r.sig || ' cascade';
  end loop;
end $$;
create or replace function public.tj_group_push(p_token text, p_target int, p_kcal int, p_part text, p_photos int, p_meals int, p_detail jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_id uuid; v_gid uuid;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  select group_id into v_gid from public.tieji_group_members where user_id = v_id limit 1;
  if v_gid is null then return jsonb_build_object('ok', true, 'nogroup', true); end if;
  insert into public.tieji_group_day(group_id, user_id, d, target, kcal, part, photos, meals, detail, upd)
  values (v_gid, v_id, current_date, coalesce(p_target,0), coalesce(p_kcal,0),
          coalesce(p_part,''), coalesce(p_photos,0), coalesce(p_meals,0),
          coalesce(p_detail,'{}'::jsonb), now())
  on conflict (group_id, user_id, d) do update
    set target = excluded.target, kcal = excluded.kcal, part = excluded.part,
        photos = excluded.photos, meals = excluded.meals,
        detail = excluded.detail, upd = now();
  return jsonb_build_object('ok', true);
end $$;

-- 点赞 / 取消
create or replace function public.tj_group_like(p_token text, p_to uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_id uuid; v_gid uuid; v_on boolean;
begin
  v_id := public.tj_gp_uid(p_token);
  if v_id is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  if v_id = p_to then return jsonb_build_object('ok', false, 'err', '不能给自己点赞'); end if;
  select group_id into v_gid from public.tieji_group_members where user_id = v_id limit 1;
  if v_gid is null then return jsonb_build_object('ok', false, 'err', '你还没加入小组'); end if;
  if not exists (select 1 from public.tieji_group_members where group_id = v_gid and user_id = p_to) then
    return jsonb_build_object('ok', false, 'err', '对方不在这个小组');
  end if;
  delete from public.tieji_group_likes
   where group_id = v_gid and d = current_date and from_id = v_id and to_id = p_to;
  if found then
    v_on := false;
  else
    insert into public.tieji_group_likes(group_id, d, from_id, to_id) values (v_gid, current_date, v_id, p_to);
    v_on := true;
  end if;
  return jsonb_build_object('ok', true, 'on', v_on);
end $$;

grant execute on function public.tj_group_state(text) to anon, authenticated;
grant execute on function public.tj_group_create(text, text) to anon, authenticated;
grant execute on function public.tj_group_join(text, text) to anon, authenticated;
grant execute on function public.tj_group_leave(text) to anon, authenticated;
grant execute on function public.tj_group_push(text, int, int, text, int, int, jsonb) to anon, authenticated;
grant execute on function public.tj_group_like(text, uuid) to anon, authenticated;

-- ============ v1.8.3 群聊 ============
create table if not exists public.tieji_group_msgs (
  id bigserial primary key,
  group_id uuid not null references public.tieji_groups(id) on delete cascade,
  user_id uuid not null references public.tieji_users(id) on delete cascade,
  body text not null,
  kind text not null default 'text',
  created_at timestamptz not null default now()
);
create index if not exists tieji_group_msgs_gid_idx on public.tieji_group_msgs (group_id, id desc);
alter table public.tieji_group_msgs enable row level security;

create or replace function public.tj_msg_send(p_token text, p_body text, p_kind text default 'text')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_uid uuid; v_gid uuid; n int;
begin
  v_uid := public.tj_gp_uid(p_token);
  if v_uid is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  select m.group_id into v_gid from public.tieji_group_members m where m.user_id = v_uid limit 1;
  if v_gid is null then return jsonb_build_object('ok', false, 'err', '还没有组队'); end if;
  p_body := btrim(coalesce(p_body, ''));
  if length(p_body) = 0 then return jsonb_build_object('ok', false, 'err', '内容不能为空'); end if;
  p_body := left(p_body, 200);
  select count(*) into n from public.tieji_group_msgs
   where group_id = v_gid and user_id = v_uid and created_at > now() - interval '10 seconds';
  if n >= 5 then return jsonb_build_object('ok', false, 'err', '发得太快了，歇一下'); end if;
  insert into public.tieji_group_msgs(group_id, user_id, body, kind)
    values (v_gid, v_uid, p_body, case when coalesce(p_kind,'text') = 'system' then 'system' else 'text' end);
  delete from public.tieji_group_msgs where group_id = v_gid and created_at < now() - interval '30 days';
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.tj_msg_list(p_token text, p_since timestamptz default null)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_uid uuid; v_gid uuid; v_rows jsonb;
begin
  v_uid := public.tj_gp_uid(p_token);
  if v_uid is null then return jsonb_build_object('ok', false, 'err', '登录已失效，重新登录一下'); end if;
  select m.group_id into v_gid from public.tieji_group_members m where m.user_id = v_uid limit 1;
  if v_gid is null then return jsonb_build_object('ok', true, 'msgs', '[]'::jsonb); end if;
  select coalesce(jsonb_agg(x order by (x->>'id')::bigint), '[]'::jsonb) into v_rows from (
    select jsonb_build_object('id', m.id, 'uid', m.user_id, 'name', u.name,
                              'body', m.body, 'kind', m.kind,
                              't', to_char(m.created_at at time zone 'Asia/Shanghai', 'MM-DD HH24:MI')) as x
      from (select * from public.tieji_group_msgs
             where group_id = v_gid and (p_since is null or created_at > p_since)
             order by id desc limit 200) m
      join public.tieji_users u on u.id = m.user_id
  ) s;
  return jsonb_build_object('ok', true, 'msgs', v_rows);
end $$;

grant execute on function public.tj_msg_send(text, text, text) to anon, authenticated;
grant execute on function public.tj_msg_list(text, timestamptz) to anon, authenticated;
