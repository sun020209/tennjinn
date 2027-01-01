-- Run once in a dedicated Supabase project. Enable anonymous sign-ins and CAPTCHA/rate limits in Auth settings.
begin;
create schema if not exists tenjin_private;
revoke all on schema tenjin_private from public, anon, authenticated;
create table tenjin_private.products(id text primary key, votes bigint not null default 0 check(votes>=0));
insert into tenjin_private.products(id) values ('plain'),('choc'),('sweet'),('mentaiko'),('seasonal');
create table tenjin_private.daily(user_id uuid not null, day date not null, used integer not null check(used between 0 and 10), primary key(user_id,day));
alter table tenjin_private.products enable row level security;
alter table tenjin_private.daily enable row level security;
create function public.tenjin_stats() returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); d date:=(now() at time zone 'Asia/Tokyo')::date; n integer;
begin
if uid is null then raise exception 'Authentication required'; end if;
select used into n from tenjin_private.daily where user_id=uid and day=d;
return jsonb_build_object('remaining',10-coalesce(n,0),'counts',(select jsonb_object_agg(id,votes) from tenjin_private.products));
end; $$;
create function public.tenjin_vote(product text) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); d date:=(now() at time zone 'Asia/Tokyo')::date; n integer;
begin
if uid is null then raise exception 'Authentication required'; end if;
if not exists(select 1 from tenjin_private.products where id=product) then raise exception 'Invalid product'; end if;
insert into tenjin_private.daily(user_id,day,used) values(uid,d,1)
on conflict(user_id,day) do update set used=tenjin_private.daily.used+1 where tenjin_private.daily.used<10 returning used into n;
if n is null then raise exception 'Daily limit reached'; end if;
update tenjin_private.products set votes=votes+1 where id=product;
return public.tenjin_stats();
end; $$;
revoke all on function public.tenjin_stats() from public,anon;
revoke all on function public.tenjin_vote(text) from public,anon;
grant execute on function public.tenjin_stats() to authenticated;
grant execute on function public.tenjin_vote(text) to authenticated;
commit;
