-- People delete their account from inside the app (Profile & settings → Delete account), as the App Store requires:
-- public.delete_my_account(). In one transaction:
--   1. Refused while they are the only admin of a room that has other members ("You are the only admin of …"): they make
--      someone else an admin (Settings → People) or delete the room first. The app checks this before asking too.
--   2. Rooms where they are the only member are deleted like delete_room does (deleted_at, invite links revoked).
--   3. Every other room they leave as leave_room does, minus the check for upcoming shifts (like remove_member): off
--      upcoming shifts, open requests and offers closed, a swap waiting on them as the taker open again; the room's
--      admins are told "… left the room …" and the activity log says so.
--   4. Their personal events go (guests of upcoming ones are told "… cancelled …"), with the guest lists and the
--      invitations they had to other people's events.
--   5. What other people still see stays, but anonymised. Deleting the profile outright would cascade-delete other
--      people's history (shift_members, requests, offers and reactions are "on delete cascade" to profiles: past
--      shifts would lose a person, done swaps would vanish from reports and feeds) and can fail on event_guests (no
--      cascade until part 2 of 20261018000000 runs). So a new profile with no sign-in, named "Deleted user", with no
--      contact details, handle or picture, takes over their past shifts, requests, offers, messages, reactions,
--      activity lines, invite links, the rooms they created and their usage counts (app_events), and their id is
--      replaced in requests.notified / declined, offers.changes and notification dedupe keys. Nobody shares a room
--      with that profile, so the app shows its messages like those of someone who left (reports show "Deleted user").
--      Texts already written with their name in them (feed system lines, other people's notifications) stay as written.
--   6. Their own profile row goes, and with it (cascades) profile_private (email, phone, role…), their notifications,
--      room memberships and tags, and room_removals; then their auth.users row (sessions, identities) goes too.
--   Locks: the rows of their rooms first (id order, for no key update, as leave_room / remove_member / set_room_admin),
--   then their profile row, then each room's requests (lock_member_requests) before their offers (drop_member).
--   A second call, or a token still held after the deletion, finds no profile and gets "This account no longer exists."
--
-- For the "Deleted user" profile to exist without a sign-in, profiles.id no longer references auth.users. A trigger
-- keeps what that foreign key did: an account removed in the Supabase dashboard still takes its profile (and
-- everything that cascades from it) with it.
--
-- Contains DELETE and DROP CONSTRAINT statements: paste the whole file into the SQL editor of each project. Safe to run
-- more than once.

-- ---------- profiles without a sign-in ----------

create or replace function private.auth_user_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.profiles where id = old.id;
  return null;
end $$;
revoke all on function private.auth_user_deleted() from public, anon, authenticated;

create or replace trigger on_auth_user_deleted after delete on auth.users
  for each row execute function private.auth_user_deleted();

do $$ declare c text; begin
  for c in select conname from pg_constraint
           where conrelid = 'public.profiles'::regclass and contype = 'f' and confrelid = 'auth.users'::regclass loop
    execute format('alter table public.profiles drop constraint %I', c);
  end loop;
end $$;

-- ---------- delete my account ----------

create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid(); t uuid := gen_random_uuid(); v_name text; v_block text; r record;
begin
  if uid is null then raise exception 'Not signed in'; end if;
  -- their rooms, in one order, then their profile (after that nobody can add them to a room or a shift)
  perform 1 from public.rooms ro
    where ro.deleted_at is null and exists (select 1 from public.room_members m where m.room_id = ro.id and m.user_id = uid)
    order by ro.id for no key update;
  perform 1 from public.profiles where id = uid for update;
  if not found then raise exception 'This account no longer exists.'; end if;
  -- a room joined between the two steps above
  perform 1 from public.rooms ro
    where ro.deleted_at is null and exists (select 1 from public.room_members m where m.room_id = ro.id and m.user_id = uid)
    order by ro.id for no key update;

  select string_agg(ro.name, ', ' order by ro.name) into v_block
    from public.rooms ro join public.room_members m on m.room_id = ro.id and m.user_id = uid and m.is_admin
    where ro.deleted_at is null
      and not exists (select 1 from public.room_members a where a.room_id = ro.id and a.is_admin and a.user_id <> uid)
      and exists (select 1 from public.room_members o where o.room_id = ro.id and o.user_id <> uid);
  if v_block is not null then
    raise exception 'You are the only admin of %. Make someone else an admin in Settings → People, or delete the room, before you delete your account.', v_block;
  end if;

  select private.short_name(name) into v_name from public.profiles where id = uid;
  for r in select ro.id, ro.name, exists (select 1 from public.room_members o where o.room_id = ro.id and o.user_id <> uid) as shared
           from public.rooms ro join public.room_members m on m.room_id = ro.id and m.user_id = uid
           where ro.deleted_at is null order by ro.id loop
    if r.shared then
      perform private.lock_member_requests(r.id, uid);
      perform private.drop_member(r.id, uid);
      insert into public.activity (room_id, text) values (r.id, v_name || ' left the room');
      insert into public.notifications (user_id, room_id, text)
        select m.user_id, r.id, v_name || ' left the room ' || r.name from public.room_members m where m.room_id = r.id and m.is_admin;
    else
      update public.invites set revoked = true where room_id = r.id and not revoked;
      update public.rooms set deleted_at = now(), deleted_by = uid where id = r.id;
    end if;
  end loop;

  -- personal events: the guests of upcoming ones are told (personal_events_removed), then the events and guest lists go
  update public.personal_events set deleted_at = now() where user_id = uid and deleted_at is null and ends_at > now();
  delete from public.event_guests g
    where g.user_id = uid or g.event_id in (select e.id from public.personal_events e where e.user_id = uid);
  delete from public.personal_events where user_id = uid;

  -- what others still see moves to an anonymous profile
  insert into public.profiles (id, name, avatar, notify_requests) values (t, 'Deleted user', 10, false);
  update public.offers o set
      from_id = case when o.from_id = uid then t else o.from_id end,
      changes = replace(o.changes::text, uid::text, t::text)::jsonb
    where o.from_id = uid or o.request_id in (select q.id from public.requests q where q.owner_id = uid);
  update public.requests q set
      owner_id = case when q.owner_id = uid then t else q.owner_id end,
      taker_id = case when q.taker_id = uid then t else q.taker_id end,
      notified = array_replace(q.notified, uid, t), declined = array_replace(q.declined, uid, t)
    where q.owner_id = uid or q.taker_id = uid or uid = any (q.notified) or uid = any (q.declined);
  update public.shift_members set user_id = t where user_id = uid;
  update public.messages set user_id = t where user_id = uid;
  update public.reactions set user_id = t where user_id = uid;
  update public.activity set user_id = t where user_id = uid;
  update public.invites set created_by = t where created_by = uid;
  update public.rooms set created_by = case when created_by = uid then t else created_by end,
                          deleted_by = case when deleted_by = uid then t else deleted_by end
    where created_by = uid or deleted_by = uid;
  update public.app_events set user_id = t where user_id = uid;
  update public.notifications set dedupe = replace(dedupe, uid::text, t::text)
    where user_id <> uid and dedupe like '%' || uid::text || '%';

  -- the rest cascades: profile_private, notifications, room memberships and tags, room_removals
  delete from public.profiles where id = uid;
  delete from auth.users where id = uid;
end $$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
