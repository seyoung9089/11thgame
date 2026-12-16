-- 번개 피하기: 랭킹·코인·상점 서버 구조 (Supabase / Postgres)
-- 데이터(플레이어 키 포함)는 여기에 넣지 않습니다. 키가 공개되면 남의 코인을 쓸 수 있기 때문입니다.

create table public.bolt_scores (
  id uuid primary key default gen_random_uuid(),
  player_key uuid not null unique,
  name text not null check (char_length(name) between 1 and 10),
  avatar smallint not null default 0 check (avatar between 0 and 30),
  score integer not null check (score between 0 and 100000),
  play_time real not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  best_time real not null default 0,
  hat text not null default 'none',
  fx text not null default 'dust'
);
create index bolt_scores_score_idx on public.bolt_scores (score desc);
create index bolt_scores_best_time_idx on public.bolt_scores (best_time desc);

create table public.bolt_wallet (
  player_key uuid primary key,
  coins integer not null default 0 check (coins >= 0),
  owned text[] not null default '{}',
  last_finish timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.bolt_scores enable row level security;
alter table public.bolt_wallet enable row level security;
create policy "bolt_scores public read" on public.bolt_scores for select to anon, authenticated using (true);
revoke all on public.bolt_scores from anon, authenticated;
revoke all on public.bolt_wallet from anon, authenticated;
grant select (id, name, avatar, score, play_time, best_time, hat, fx, updated_at) on public.bolt_scores to anon, authenticated;

create or replace function public.bolt_item_price(p_item text) returns integer language sql immutable set search_path to '' as $$
  select case p_item
    when 'hat_party' then 40 when 'hat_flower' then 60 when 'hat_top' then 70
    when 'hat_wizard' then 90 when 'hat_crown' then 150
    when 'hat_sprout' then 30 when 'hat_bunny' then 50 when 'hat_helmet' then 50
    when 'hat_chef' then 60 when 'hat_santa' then 70 when 'hat_pirate' then 80
    when 'hat_cowboy' then 80 when 'hat_grad' then 90 when 'hat_devil' then 100 when 'hat_halo' then 100
    when 'hat_phoenix' then 260 when 'hat_cosmos' then 300 when 'hat_thunder' then 340
    when 'hat_dragonhorn' then 270 when 'hat_ice' then 280 when 'hat_sakura' then 260 when 'hat_dj' then 290
    when 'hat_astro' then 310 when 'hat_gat' then 320 when 'hat_cake' then 260 when 'hat_jellyfish' then 300
    when 'hat_trophy' then 380 when 'hat_mushroom' then 260 when 'hat_neon' then 310 when 'hat_sun' then 420
    when 'fx_sparkle' then 50 when 'fx_heart' then 60 when 'fx_fire' then 80
    when 'fx_rainbow' then 120 when 'fx_bolt' then 150
    when 'fx_foot' then 30 when 'fx_bubble' then 40 when 'fx_leaf' then 40 when 'fx_smoke' then 40
    when 'fx_water' then 50 when 'fx_snow' then 60 when 'fx_note' then 70 when 'fx_petal' then 70
    when 'fx_galaxy' then 130 when 'fx_gold' then 140
    when 'fx_aurora' then 260 when 'fx_nova' then 300 when 'fx_dragon' then 340
    when 'fx_meteor' then 340 when 'fx_sakura' then 260 when 'fx_lava' then 310 when 'fx_ocean' then 280
    when 'fx_neon' then 300 when 'fx_music' then 270 when 'fx_candy' then 260 when 'fx_ghost' then 290
    when 'fx_firework' then 360 when 'fx_crystal' then 320 when 'fx_butterfly' then 260 when 'fx_taegeuk' then 380
    when 'fx_eleven' then 11
    when 'dash_wind' then 40 when 'dash_smoke' then 50 when 'dash_star' then 60 when 'dash_heart' then 60
    when 'dash_bubble' then 70 when 'dash_ink' then 90 when 'dash_rainbow' then 100 when 'dash_pixel' then 120
    when 'dash_flash' then 300 when 'dash_dragon' then 340 when 'dash_thunder' then 360 when 'dash_blackhole' then 380
    when 'dash_slash' then 330 when 'dash_phoenix' then 360 when 'dash_frost' then 320 when 'dash_sun' then 380 when 'dash_galaxy' then 350 when 'dash_blossom' then 300 when 'dash_taegeuk' then 370 when 'dash_aurora' then 340
    else null end
$$;

CREATE OR REPLACE FUNCTION public.bolt_wallet_get(p_key uuid)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare v public.bolt_wallet;
begin
  if p_key is null then raise exception 'missing key'; end if;
  select * into v from public.bolt_wallet where player_key = p_key;
  if not found then return json_build_object('coins', 0, 'owned', '[]'::json); end if;
  return json_build_object('coins', v.coins, 'owned', to_json(v.owned));
end $function$;

CREATE OR REPLACE FUNCTION public.bolt_buy(p_key uuid, p_item text)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare v public.bolt_wallet; v_price int := public.bolt_item_price(p_item);
begin
  if p_key is null then raise exception 'missing key'; end if;
  if v_price is null then raise exception 'unknown item'; end if;
  insert into public.bolt_wallet (player_key) values (p_key) on conflict (player_key) do nothing;
  select * into v from public.bolt_wallet where player_key = p_key for update;
  if p_item = any(v.owned) then return json_build_object('coins', v.coins, 'owned', to_json(v.owned)); end if;
  if v.coins < v_price then raise exception 'not enough coins'; end if;
  update public.bolt_wallet set coins = coins - v_price, owned = array_append(owned, p_item), updated_at = now()
    where player_key = p_key returning * into v;
  return json_build_object('coins', v.coins, 'owned', to_json(v.owned));
end $function$;

CREATE OR REPLACE FUNCTION public.bolt_finish_game(p_key uuid, p_coins integer, p_time real)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare v public.bolt_wallet;
begin
  if p_key is null then raise exception 'missing key'; end if;
  if p_time is null or p_time < 1 or p_time > 3600 then raise exception 'bad time'; end if;
  if p_coins is null or p_coins < 0 or p_coins > floor(p_time * 0.8) + 6 then raise exception 'bad coins'; end if;
  insert into public.bolt_wallet (player_key) values (p_key) on conflict (player_key) do nothing;
  select * into v from public.bolt_wallet where player_key = p_key for update;
  if v.last_finish is not null and now() - v.last_finish < make_interval(secs => p_time * 0.7) then
    raise exception 'too fast';
  end if;
  update public.bolt_wallet set coins = coins + p_coins, last_finish = now(), updated_at = now()
    where player_key = p_key returning * into v;
  return json_build_object('coins', v.coins, 'owned', to_json(v.owned));
end $function$;

CREATE OR REPLACE FUNCTION public.bolt_submit_score(p_key uuid, p_name text, p_avatar integer, p_score integer, p_time real, p_hat text DEFAULT NULL::text, p_fx text DEFAULT NULL::text)
 RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_owned text[];
  v_hat text;
  v_fx text;
  v_row public.bolt_scores;
  v_rank int;
  v_trank int;
begin
  if p_key is null then raise exception 'missing key'; end if;
  if char_length(v_name) < 1 or char_length(v_name) > 10 then raise exception 'bad name'; end if;
  if p_avatar is null or p_avatar < 0 or p_avatar > 30 then raise exception 'bad avatar'; end if;
  if p_time is null or p_time < 0 or p_time > 1800 then raise exception 'bad time'; end if;
  if p_score is null or p_score < 0 or p_score > (p_time * 400 + 1000) then raise exception 'bad score'; end if;

  select owned into v_owned from public.bolt_wallet where player_key = p_key;
  v_owned := coalesce(v_owned, '{}');
  v_hat := case when p_hat is null then null
                when p_hat like 'hat\_%' and public.bolt_item_price(p_hat) is not null and p_hat = any(v_owned) then p_hat
                else 'none' end;
  v_fx := case when p_fx is null then null
               when p_fx like 'fx\_%' and public.bolt_item_price(p_fx) is not null and p_fx = any(v_owned) then p_fx
               else 'dust' end;

  insert into public.bolt_scores (player_key, name, avatar, score, play_time, best_time, hat, fx)
  values (p_key, v_name, p_avatar, p_score, p_time, p_time, coalesce(v_hat, 'none'), coalesce(v_fx, 'dust'))
  on conflict (player_key) do update set
    name = excluded.name,
    avatar = excluded.avatar,
    score = greatest(public.bolt_scores.score, excluded.score),
    play_time = case when excluded.score > public.bolt_scores.score then excluded.play_time else public.bolt_scores.play_time end,
    best_time = greatest(public.bolt_scores.best_time, excluded.best_time),
    hat = coalesce(v_hat, public.bolt_scores.hat),
    fx = coalesce(v_fx, public.bolt_scores.fx),
    updated_at = now()
  returning * into v_row;

  select count(*) + 1 into v_rank from public.bolt_scores where score > v_row.score;
  select count(*) + 1 into v_trank from public.bolt_scores where best_time > v_row.best_time;
  return json_build_object('id', v_row.id, 'best', v_row.score, 'rank', v_rank, 'best_time', v_row.best_time, 'time_rank', v_trank);
end;
$function$;

revoke execute on function public.bolt_item_price(text) from public, anon, authenticated;
revoke execute on function public.bolt_wallet_get(uuid) from public;
revoke execute on function public.bolt_buy(uuid, text) from public;
revoke execute on function public.bolt_finish_game(uuid, integer, real) from public;
revoke execute on function public.bolt_submit_score(uuid, text, integer, integer, real, text, text) from public;
grant execute on function public.bolt_wallet_get(uuid) to anon, authenticated;
grant execute on function public.bolt_buy(uuid, text) to anon, authenticated;
grant execute on function public.bolt_finish_game(uuid, integer, real) to anon, authenticated;
grant execute on function public.bolt_submit_score(uuid, text, integer, integer, real, text, text) to anon, authenticated;
