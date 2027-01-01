begin;
create table if not exists tenjin_private.analytics_settings(id boolean primary key default true check(id), retention_days integer not null default 90 check(retention_days in (30,90,180,365)));
insert into tenjin_private.analytics_settings(id) values(true) on conflict do nothing;
alter table tenjin_private.analytics_settings enable row level security;
revoke all on tenjin_private.analytics_settings from public,anon,authenticated;
alter table tenjin_private.feedback add column if not exists review_id uuid not null default gen_random_uuid();
create unique index if not exists tenjin_feedback_review_id on tenjin_private.feedback(review_id);
create or replace function tenjin_private.require_admin() returns void language plpgsql security definer set search_path='' as $$
begin
if auth.uid() is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) or not exists(select 1 from tenjin_private.admins where user_id=auth.uid()) then raise exception 'Forbidden'; end if;
end; $$;
create or replace function public.tenjin_admin_extra(days integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Asia/Tokyo')::date; s date; p date;
begin
perform tenjin_private.require_admin();
if days is null or days not in (1,7,30) then raise exception 'Invalid period'; end if;
s:=d-days+1; p:=s-days;
return jsonb_build_object(
'previous',(select case when count(*)=0 then null else jsonb_build_object('pv',sum(n),'uv',count(distinct user_id)) end from tenjin_private.events where kind='pv' and day between p and s-1),
'ratings',(select coalesce(jsonb_object_agg(rating,n),'{}'::jsonb) from (select rating,count(*) n from tenjin_private.feedback where day between s and d group by rating) q),
'feedback',(select coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb) from (select review_id,day,rating,message,lang from tenjin_private.feedback where day between s and d order by day desc,review_id limit 100) q),
'retention',(select retention_days from tenjin_private.analytics_settings where id),
'old_events',(select count(*) from tenjin_private.events where day < d-(select retention_days from tenjin_private.analytics_settings where id)),
'old_feedback',(select count(*) from tenjin_private.feedback where day < d-(select retention_days from tenjin_private.analytics_settings where id)));
end; $$;
create or replace function public.tenjin_admin_delete_test(review uuid, confirmation text) returns integer language plpgsql security definer set search_path='' as $$
declare n integer;
begin
perform tenjin_private.require_admin();
if confirmation is distinct from 'DELETE TEST' then raise exception 'Confirmation required'; end if;
delete from tenjin_private.feedback where review_id=review and message='TEST';
get diagnostics n=row_count; return n;
end; $$;
create or replace function public.tenjin_admin_retention(days integer) returns void language plpgsql security definer set search_path='' as $$
begin
perform tenjin_private.require_admin();
if days is null or days not in (30,90,180,365) then raise exception 'Invalid retention'; end if;
update tenjin_private.analytics_settings set retention_days=days where id;
end; $$;
create or replace function public.tenjin_admin_purge(confirmation text) returns jsonb language plpgsql security definer set search_path='' as $$
declare cutoff date; e integer; f integer;
begin
perform tenjin_private.require_admin();
if confirmation is distinct from 'PURGE EXPIRED' then raise exception 'Confirmation required'; end if;
select (now() at time zone 'Asia/Tokyo')::date-retention_days into cutoff from tenjin_private.analytics_settings where id for update;
delete from tenjin_private.events where day<cutoff; get diagnostics e=row_count;
delete from tenjin_private.feedback where day<cutoff; get diagnostics f=row_count;
return jsonb_build_object('events',e,'feedback',f);
end; $$;
revoke all on function tenjin_private.require_admin(),public.tenjin_admin_extra(integer),public.tenjin_admin_delete_test(uuid,text),public.tenjin_admin_retention(integer),public.tenjin_admin_purge(text) from public,anon,authenticated;
grant execute on function public.tenjin_admin_extra(integer),public.tenjin_admin_delete_test(uuid,text),public.tenjin_admin_retention(integer),public.tenjin_admin_purge(text) to authenticated;
commit;