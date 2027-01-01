begin;
create table if not exists tenjin_private.vote_throttle(user_id uuid primary key,last_vote timestamptz not null);
alter table tenjin_private.vote_throttle enable row level security;
revoke all on tenjin_private.vote_throttle from public,anon,authenticated;
create or replace function public.tenjin_vote(product text) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); d date:=(now() at time zone 'Asia/Tokyo')::date; n integer; allowed uuid;
begin
if uid is null then raise exception 'Authentication required'; end if;
if not exists(select 1 from tenjin_private.products where id=product) then raise exception 'Invalid product'; end if;
insert into tenjin_private.vote_throttle values(uid,clock_timestamp()) on conflict(user_id) do update set last_vote=excluded.last_vote where tenjin_private.vote_throttle.last_vote <= excluded.last_vote-interval '1 second' returning user_id into allowed;
if allowed is null then raise exception 'Please wait'; end if;
insert into tenjin_private.daily(user_id,day,used) values(uid,d,1) on conflict(user_id,day) do update set used=tenjin_private.daily.used+1 where tenjin_private.daily.used<10 returning used into n;
if n is null then raise exception 'Daily limit reached'; end if;
update tenjin_private.products set votes=votes+1 where id=product;
return public.tenjin_stats();
end; $$;
revoke all on function public.tenjin_vote(text) from public,anon;
grant execute on function public.tenjin_vote(text) to authenticated;
commit;