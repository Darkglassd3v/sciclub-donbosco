#!/usr/bin/env bash
#
# Prova ruoli, RLS e trigger di schema.sql su un Postgres usa-e-getta.
#
#   ./supabase/test_ruoli.sh
#
# Serve docker. Il container viene creato e distrutto ad ogni esecuzione.
#
# Perché esiste: le policy di profiles si chiamano fra loro (can() legge
# profiles, e la policy di profiles chiama can()). Provare le funzioni come
# superuser postgres non basta a scoprirlo, perché il superuser salta la RLS:
# la prima versione di current_role() passava tutti i controlli fatti così e
# andava in ricorsione infinita al primo utente vero. Qui si prova sempre
# dentro il ruolo `authenticated`, come fa Supabase.
set -euo pipefail

CONTENITORE="scdb-test-ruoli-$$"
QUI="$(cd "$(dirname "$0")" && pwd)"

docker rm -f "$CONTENITORE" >/dev/null 2>&1 || true
docker run -d --name "$CONTENITORE" -e POSTGRES_PASSWORD=test postgres:16 >/dev/null
trap 'docker rm -f "$CONTENITORE" >/dev/null 2>&1 || true' EXIT

for _ in $(seq 1 30); do
  docker exec "$CONTENITORE" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done

psql_() { docker exec -i -e PGOPTIONS="-c client_min_messages=warning" "$CONTENITORE" psql -U postgres -v ON_ERROR_STOP=1 -q "$@"; }

# Finto ambiente Supabase: schema auth, auth.uid() presa da una variabile di
# sessione, ruolo authenticated.
psql_ <<'SQL'
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key default gen_random_uuid(), email text, encrypted_password text);
-- Su Supabase pgcrypto sta nello schema extensions (serve a reset_password).
create schema if not exists extensions;
create extension if not exists pgcrypto schema extensions;
-- Un account che c'era già prima dello schema: per lui la password conta
-- come già cambiata.
insert into auth.users (id, email, encrypted_password)
values ('a0000000-0000-0000-0000-0000000000ee', 'esistente@test', 'vecchia');
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid;
$$;
-- Come su Supabase: le rivendicazioni del token di chi chiama; qui da una variabile di sessione.
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('test.jwt', true), ''), '{}')::jsonb;
$$;
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  -- anon too, as on Supabase: the API without login.
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
end $$;
-- As on Supabase: every new function in public is executable by anon.
alter default privileges in schema public grant execute on functions to anon;
-- And every new table, view and sequence is open to anon too: only RLS stands in between.
alter default privileges in schema public grant all on tables to anon;
alter default privileges in schema public grant all on sequences to anon;
grant usage on schema public to anon;
grant usage on schema auth, public to authenticated;
SQL

# Due volte: schema.sql deve restare rieseguibile senza errori.
psql_ < "$QUI/schema.sql" >/dev/null
psql_ < "$QUI/schema.sql" >/dev/null

psql_ <<'SQL'
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on all functions in schema public to authenticated;
SQL

# ---------------------------------------------------------------------------
# Dalla scala della 2.4 ai ruoli della 2.5: un database con i ruoli vecchi,
# rilanciato lo schema, deve trovarsi utente → admin e ospite/kiosk senza
# accesso. Si finge il database di prima togliendo il vincolo sui ruoli.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-000000000001', 'vecchio-utente@test'),
  ('a0000000-0000-0000-0000-000000000002', 'vecchio-ospite@test'),
  ('a0000000-0000-0000-0000-000000000003', 'vecchio-kiosk@test');
alter table public.profiles drop constraint profiles_role_valid;
insert into public.profiles (user_id, email, role) values
  ('a0000000-0000-0000-0000-000000000001', 'vecchio-utente@test', 'utente'),
  ('a0000000-0000-0000-0000-000000000002', 'vecchio-ospite@test', 'ospite'),
  ('a0000000-0000-0000-0000-000000000003', 'vecchio-kiosk@test', 'kiosk');
SQL
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'SQL'
do $$ begin
  assert (select role from public.profiles where email = 'vecchio-utente@test') = 'admin',
         'il volontario (utente) della 2.4 non è diventato admin';
  assert (select count(*) from public.profiles where email in ('vecchio-ospite@test', 'vecchio-kiosk@test')) = 0,
         'ospite e kiosk della 2.4 hanno ancora un ruolo';
  assert not exists (select 1 from public.pending_password_changes
                      where user_id = 'a0000000-0000-0000-0000-0000000000ee'),
         'un account di prima deve cambiare la password';
end $$;
delete from auth.users where email like 'vecchio-%' or email = 'esistente@test';
SQL

# No function in public is for callers without login, and every security definer
# function pins search_path (an object named like a public one cannot be slipped in).
# Nor any table, view or sequence (dalla 3.43): repository and anon key are public, so whoever calls the
# API without login must be stopped by the privileges too, not by RLS alone. New tables included.
psql_ <<'SQL'
create table public.prova_tabella_nuova (id int);
do $$
declare
  open_to_anon text;
  loose_path   text;
  open_tables  text;
begin
  select string_agg(c.relname, ', ' order by 1) into open_tables
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and case when c.relkind = 'S' then has_sequence_privilege('anon', c.oid, 'usage, select, update')
              when c.relkind in ('r', 'v', 'm', 'p', 'f')
              then has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate, references, trigger') end;
  assert open_tables is null, format('tabelle aperte a chi non ha accesso: %s', open_tables);
  select string_agg(p.oid::regprocedure::text, ', ' order by 1) into open_to_anon
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute');
  select string_agg(p.oid::regprocedure::text, ', ' order by 1) into loose_path
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef
     and not coalesce(p.proconfig, '{}') @> array['search_path=""'];
  assert open_to_anon is null and loose_path is null,
         format('callable without login: %s | security definer without search_path '''': %s',
                coalesce(open_to_anon, '-'), coalesce(loose_path, '-'));
end $$;
drop table public.prova_tabella_nuova;
SQL

psql_ <<'SQL'
-- Dati di prova -------------------------------------------------------------
insert into public.prices (category, name, price, min_role) values
  ('ABBONAMENTO', 'PROVA 10 VIAGGI SABATO', 200, 'utente'),
  ('TESSERA', 'PROVA TESSERA ORDINARIA', 35, 'utente'),
  ('TESSERA', 'PROVA TESSERA DIRETTIVO', 0, 'admin'),
  ('TESSERA', 'PROVA TESSERA PRESIDENTE', 0, 'superadmin')
on conflict (category, name) do update set min_role = excluded.min_role;
-- Il trigger legge le gite da "N viaggi" scritto minuscolo, come nel listino
-- vero: la voce di prova in maiuscolo va completata a mano.
update public.prices set trips = 10, day = 'SABATO' where name = 'PROVA 10 VIAGGI SABATO';
-- Le tessere di prova non hanno il tipo di assicurazione nel nome: si scrive a mano.
update public.prices set insurance = 'BASE'  where name = 'PROVA TESSERA ORDINARIA';
update public.prices set insurance = 'SPORT' where name = 'PROVA TESSERA DIRETTIVO';
insert into public.departures (day, place) values ('SABATO', 'PROVA ASTI');

-- Un account nuovo nasce senza riga profiles, cioè senza accesso: le righe
-- dei ruoli le scrive il pannello Utenti (restore_account), qui postgres.
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'gite@test'),
  ('22222222-2222-2222-2222-222222222222', 'super@test'),
  ('33333333-3333-3333-3333-333333333333', 'tesoriere@test'),
  ('44444444-4444-4444-4444-444444444444', 'admin@test'),
  ('55555555-5555-5555-5555-555555555555', 'senza@test'),
  ('66666666-6666-6666-6666-666666666666', 'assic@test'),
  ('88888888-8888-8888-8888-888888888888', 'social@test');

do $$ begin
  assert (select count(*) from public.profiles) = 0, 'un account nuovo è nato con un ruolo';
end $$;

-- Gli account delle prove hanno già cambiato la password iniziale: chi deve
-- ancora cambiarla non ha permessi (can(), vedi il cambio password più sotto).
update auth.users set encrypted_password = 'cambiata' where email like '%@test' and email <> 'esistente@test';

insert into public.profiles (user_id, email, role) values
  ('11111111-1111-1111-1111-111111111111', 'gite@test',      'gite'),
  ('22222222-2222-2222-2222-222222222222', 'super@test',     'superadmin'),
  ('33333333-3333-3333-3333-333333333333', 'tesoriere@test', 'tesoriere'),
  ('44444444-4444-4444-4444-444444444444', 'admin@test',     'admin'),
  ('66666666-6666-6666-6666-666666666666', 'assic@test',     'assicurazione'),
  ('88888888-8888-8888-8888-888888888888', 'social@test',    'social');
-- senza@test resta senza riga: è il caso di chi si registra da solo.

insert into public.members (id, last_name, first_name, enrolled_at)
values ('99999999-9999-9999-9999-999999999999', 'ROSSI', 'MARIO', now());

-- Un tesserato con un abbonamento e una gita, perché ogni tabella della
-- matrice qui sotto abbia almeno una riga da leggere. La chiusura della
-- stagione più avanti lo toglie dalla stagione come tutti.
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code, city)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'PROVA', 'MATRICE', now(), 'PROVA TESSERA ORDINARIA', 'PRVMTR80A01F205X', 'ASTI');
insert into public.member_passes (member_id, pass_type)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'PROVA 10 VIAGGI SABATO');
-- Arriva da uno sci club affiliato (dalla 3.12): le righe da leggere della matrice.
insert into public.affiliated_clubs (name) values ('PROVA SCI CLUB MONCALVO');
update public.members set club_id = (select id from public.affiliated_clubs where name = 'PROVA SCI CLUB MONCALVO')
 where id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into public.trip_uses (member_id, pass_id)
select member_id, id from public.member_passes where member_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into public.ledger_entries (kind, category, quantity, unit_price) values ('ENTRATA', 'PROVA MATRICE', 1, 1);
-- Una persona della rubrica dei rimborsi del Bilancio (dalla 3.5).
insert into public.ledger_people (last_name, first_name) values ('PROVA', 'MATRICE');
-- Una stagione chiusa l'anno scorso: la stagione aperta resta quella del
-- calendario (current_season() è quella dopo l'ultima chiusa).
insert into public.season_history (season, members) values (public.season_of(now()) - interval '1 year', 0);
insert into public.sponsors (id, name, alcohol) values ('cccccccc-5555-0000-0000-000000000001', 'PROVA SPONSOR', true);
insert into public.social_events (id, kind, title, sponsor_id) values ('dddddddd-5555-0000-0000-000000000001', 'sponsor', 'PROVA CAMPAGNA', 'cccccccc-5555-0000-0000-000000000001');
-- La spesa delle inserzioni Meta della campagna, in Bilancio col collegamento al post.
insert into public.ledger_entries (kind, category, quantity, unit_price, social_event_id)
select 'USCITA', 'Pubblicità Meta', 1, 20, id from public.social_events where title = 'PROVA CAMPAGNA';
insert into public.social_contacts (name, phone) values ('PROVA CONTATTO', '333 000 0000');
-- Un numero, una chat e una domanda del bot Telegram (dalla 3.16 li gestisce il superadmin dalla pagina «Bot Telegram»).
insert into public.telegram_phones (phone, name) values ('3330009001', 'PROVA MATRICE');
insert into public.telegram_users (chat_id, name) values (9001, 'PROVA MATRICE');
insert into public.telegram_queries (chat_id, text, allowed) values (9001, '/liberi', true);

-- Una prova della matrice: `leggi` è riuscita se trova almeno una riga,
-- `scrivi` se non dà errore e tocca almeno una riga (la RLS che nega una
-- scrittura non dà errore: la fa su zero righe). Ogni prova viene annullata
-- alla fine, così l'ordine non conta e i dati restano quelli di sopra.
create or replace function public.test_prova(chi uuid, tipo text, comando text)
returns boolean
language plpgsql
as $$
declare
  n bigint;
  esito boolean := false;
begin
  perform set_config('test.uid', coalesce(chi::text, ''), true);
  begin
    if tipo = 'leggi' then
      execute format('select count(*) from (%s) x', comando) into n;
    else
      execute comando;
      get diagnostics n = row_count;
    end if;
    esito := n > 0;
    raise exception 'ANNULLA';
  exception when others then
    if sqlerrm <> 'ANNULLA' then esito := false; end if;
  end;
  return esito;
end;
$$;

set role authenticated;

-- ---------------------------------------------------------------------------
-- Matrice ruoli × permessi: chi può fare cosa, provato davvero sotto RLS.
-- Colonne: superadmin, admin, tesoriere, assicurazione, gite, social, senza
-- ruolo. È la specifica di role_permissions() in schema.sql: se cambia una,
-- cambia l'altra.
-- ---------------------------------------------------------------------------
do $$
declare
  chi constant uuid[] := array[
    '22222222-2222-2222-2222-222222222222',  -- superadmin
    '44444444-4444-4444-4444-444444444444',  -- admin
    '33333333-3333-3333-3333-333333333333',  -- tesoriere
    '66666666-6666-6666-6666-666666666666',  -- assicurazione
    '11111111-1111-1111-1111-111111111111',  -- gite
    '88888888-8888-8888-8888-888888888888',  -- social
    '55555555-5555-5555-5555-555555555555']; -- senza ruolo
  nomi constant text[] := array['superadmin', 'admin', 'tesoriere', 'assicurazione', 'gite', 'social', 'senza ruolo'];
  m constant text := '''bbbbbbbb-0000-0000-0000-000000000001''';
  prova record;
  i int;
  errori text := '';
begin
  for prova in select * from (values
    ('leggi',  'select 1 from public.members',                                   'SSSxSxx'),
    -- I comuni già scritti nelle schede (suggerimenti del form): gli stessi permessi dei soci.
    ('leggi',  'select 1 from public.member_places',                             'SSSxSxx'),
    ('leggi',  'select 1 from public.prices',                                    'SSSxSxx'),
    ('leggi',  'select 1 from public.departures',                                'SSSxxSx'),
    ('leggi',  'select 1 from public.member_passes',                             'SSSxSxx'),
    ('leggi',  'select 1 from public.trip_uses',                                 'SSSxSxx'),
    ('leggi',  'select 1 from public.ledger_entries',                            'SxSxxxx'),
    -- Le spese di una campagna restano dati di Bilancio: chi ha solo social non le vede.
    ('leggi',  'select 1 from public.ledger_entries where social_event_id is not null', 'SxSxxxx'),
    ('leggi',  'select 1 from public.season_history',                            'SxSxxxx'),
    -- La rubrica delle persone da rimborsare: dati di Bilancio come i movimenti.
    ('leggi',  'select 1 from public.ledger_people',                             'SxSxxxx'),
    ('scrivi', 'insert into public.ledger_people (last_name, first_name) values (''PROVA'', '''' || gen_random_uuid())', 'SxSxxxx'),
    ('leggi',  'select 1 from public.profiles where user_id <> auth.uid()',      'Sxxxxxx'),
    ('leggi',  'select 1 from public.accounts_without_role()',                   'Sxxxxxx'),
    ('leggi',  'select 1 from public.insurance_members()',                       'SxxSxxx'),
    -- La casella «Assicura» salvata (dalla 3.15.2): la cambia solo chi ha polizze.
    ('scrivi', 'select public.set_insurance_choice(array[' || m || ']::uuid[], false)', 'SxxSxxx'),
    -- Il riepilogo della pagina Assicurazione (dalla 3.9): solo numeri, solo a chi ha polizze.
    ('leggi',  'select 1 from public.insurance_summary()',                       'SxxSxxx'),
    ('leggi',  'select 1 from public.social_events',                             'SxxxxSx'),
    ('leggi',  'select 1 from public.sponsors',                                  'SxxxxSx'),
    ('leggi',  'select 1 from public.trip_days',                                 'SxxxxSx'),
    ('scrivi', 'update public.trip_days set color = ''#147A45'' where weekday = 5', 'SxxxxSx'),
    ('leggi',  'select 1 from public.social_settings',                           'SxxxxSx'),
    ('scrivi', 'update public.social_settings set value = ''k'' where key = ''style''', 'SxxxxSx'),
    ('leggi',  'select 1 from public.social_contacts',                           'SxxxxSx'),
    ('scrivi', 'insert into public.social_contacts (name, phone) values (''PROVA'', ''333 000 0000'')', 'SxxxxSx'),
    ('scrivi', 'insert into public.social_events (kind, title, event_date) values (''gita'', ''PROVA'', current_date)', 'SxxxxSx'),
    ('scrivi', 'update public.social_events set ad_text = ''Testo'', ad_headline = ''Titolo'', ad_description = ''Descrizione'', ad_cta = ''Scopri di più''', 'SxxxxSx'),
    -- L'ora del ritrovo delle gite (dalla 3.15.5): la scrive chi ha social, come il resto del post.
    ('scrivi', 'update public.social_events set meeting_time = ''6:30''',  'SxxxxSx'),
    ('scrivi', 'update public.sponsors set color_accent = ''#E6AC34''',          'SxxxxSx'),
    ('scrivi', 'insert into public.members (last_name, first_name) values (''PROVA'', ''NUOVO'')', 'SSxxxxx'),
    ('scrivi', 'update public.members set phone = ''1'' where id = ' || m,       'SSxxxxx'),
    -- ROSSI MARIO: iscritto ora, senza pagamenti né gite, quindi eliminabile.
    ('scrivi', 'select public.delete_member(''99999999-9999-9999-9999-999999999999'')', 'SSxxxxx'),
    ('scrivi', 'select public.set_tax_code(' || m || ', ''X'')',                   'SxxSxxx'),
    ('scrivi', 'select public.insurance_send(''BASE'', 99, array[' || m || ']::uuid[])', 'SxxSxxx'),
    ('scrivi', 'select public.settle_household(' || m || ')',                     'SSSxxxx'),
    ('scrivi', 'select public.set_amounts(' || m || ', 10, 5, ''prova'')',          'SSSxxxx'),
    ('scrivi', 'select public.add_pass(' || m || ', ''PROVA 10 VIAGGI SABATO'', false, gen_random_uuid())', 'SSxxSxx'),
    ('scrivi', 'select * from public.use_trip(' || m || ', gen_random_uuid(), null)', 'SSxxSxx'),
    ('scrivi', 'insert into public.member_passes (member_id, pass_type) values (' || m || ', ''PROVA 10 VIAGGI SABATO'')', 'SSxxxxx'),
    ('scrivi', 'insert into public.trip_uses (member_id) values (' || m || ')',   'xxxxxxx'),
    ('scrivi', 'insert into public.ledger_entries (kind, category, quantity, unit_price) values (''USCITA'', ''PROVA'', 1, 1)', 'SxSxxxx'),
    -- Il tesoriere non vede i post social, ma collega la spesa alla campagna (la pagina gli dà l'id).
    ('scrivi', 'insert into public.ledger_entries (kind, category, quantity, unit_price, social_event_id) values (''USCITA'', ''Pubblicità Meta'', 1, 1, ''dddddddd-5555-0000-0000-000000000001'')', 'SxSxxxx'),
    ('scrivi', 'update public.prices set price = price',                          'Sxxxxxx'),
    ('leggi',  'select 1 from public.settings',                                  'SSxxxxx'),
    ('scrivi', 'update public.settings set value = value',                        'Sxxxxxx'),
    ('leggi',  'select 1 from public.insurances',                                'SSSSSxx'),
    ('scrivi', 'update public.insurances set price = price',                      'Sxxxxxx'),
    ('scrivi', 'update public.departures set place = place',                      'Sxxxxxx'),
    -- Gli sci club affiliati (dalla 3.12): l'elenco lo legge chi legge le assicurazioni, lo cambia solo Gestione;
    -- i conteggi per club del Riepilogo seguono i permessi dei soci.
    ('leggi',  'select 1 from public.affiliated_clubs',                          'SSSSSSx'),
    ('scrivi', 'insert into public.affiliated_clubs (name) values (''PROVA '' || gen_random_uuid())', 'Sxxxxxx'),
    ('leggi',  'select 1 from public.club_counts',                               'SSSxSxx'),
    ('leggi',  'select 1 from public.club_totals',                               'SSSxSxx'),
    ('scrivi', 'insert into public.season_history (season, members) values (''1991-09-01'', 0)', 'Sxxxxxx'),
    ('scrivi', 'update public.profiles set role = role',                          'Sxxxxxx'),
    ('leggi',  'select 1 from public.pending_password_changes',                  'xxxxxxx'),
    ('scrivi', 'delete from public.pending_password_changes',                    'xxxxxxx'),
    ('scrivi', 'select public.reset_password(''33333333-3333-3333-3333-333333333333'', ''donbosco26!'')', 'Sxxxxxx'),
    -- La pagina «Bot Telegram» (dalla 3.16): numeri e chat abilitati li vede e li cambia solo il superadmin; il
    -- registro delle domande lo legge soltanto, perché lo scrive il bot.
    -- Quali sci club nei fogli dei soci (dalla 3.18): la scelta la leggono e la cambiano solo i ruoli con «stampe».
    -- Nel where: con count(*) Postgres non chiamerebbe nemmeno la funzione, e il permesso non si proverebbe.
    ('leggi',  'select 1 where public.print_clubs() is not null',               'SSxxSxx'),
    ('scrivi', 'select public.set_print_clubs(''tutti'')',                        'SSxxSxx'),
    -- Contenuto dei fogli pullman (dalla 3.39): lo legge chi scarica i fogli, lo cambia solo Gestione; le due righe
    -- non si aggiungono e non si tolgono.
    ('leggi',  'select 1 from public.print_sheets',                              'SSxxSxx'),
    ('scrivi', 'update public.print_sheets set group_by = group_by',            'Sxxxxxx'),
    ('scrivi', 'insert into public.print_sheets (sheet, fields) values (''prova'', array[''cognome'', ''nome''])', 'xxxxxxx'),
    ('scrivi', 'delete from public.print_sheets',                                'xxxxxxx'),
    ('leggi',  'select 1 from public.telegram_phones',                           'Sxxxxxx'),
    ('scrivi', 'insert into public.telegram_phones (phone, name) values (''3330009002'', ''PROVA'')', 'Sxxxxxx'),
    ('scrivi', 'update public.telegram_phones set name = ''PROVA NUOVO'' where phone = ''3330009001''', 'Sxxxxxx'),
    ('scrivi', 'delete from public.telegram_phones where phone = ''3330009001''',  'Sxxxxxx'),
    ('leggi',  'select 1 from public.telegram_users',                            'Sxxxxxx'),
    ('scrivi', 'insert into public.telegram_users (chat_id, name) values (9002, ''PROVA'')', 'Sxxxxxx'),
    ('scrivi', 'delete from public.telegram_users where chat_id = 9001',          'Sxxxxxx'),
    ('leggi',  'select 1 from public.telegram_queries',                          'Sxxxxxx'),
    ('scrivi', 'insert into public.telegram_queries (chat_id, text, allowed) values (9001, ''x'', true)', 'xxxxxxx'),
    ('scrivi', 'delete from public.telegram_queries',                            'xxxxxxx')
  ) as t(tipo, comando, atteso) loop
    for i in 1..7 loop
      if public.test_prova(chi[i], prova.tipo, prova.comando) <> (substr(prova.atteso, i, 1) = 'S') then
        errori := errori || format(E'\n  %s %s: %s', nomi[i],
          case when substr(prova.atteso, i, 1) = 'S' then 'NON può' else 'PUÒ' end, prova.comando);
      end if;
    end loop;
  end loop;
  if errori <> '' then
    raise exception 'Matrice dei permessi sbagliata:%', errori;
  end if;
end $$;

-- my_access(): quello che le pagine leggono per disegnare barra e contenuto.
do $$ begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  assert (select role from public.my_access()) = 'tesoriere', 'my_access: ruolo sbagliato';
  -- Dalla 3.8 il tesoriere ha anche l'Elenco soci: prima ci arrivava col Riepilogo (permesso dato una volta sola).
  assert (select permissions from public.my_access()) = array['elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio'],
         'my_access: permessi del tesoriere sbagliati';
  perform set_config('test.uid', '55555555-5555-5555-5555-555555555555', false);
  assert (select count(*) from public.my_access()) = 0, 'my_access: chi non ha ruolo riceve qualcosa';
  assert not public.can('soci', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite', 'stampe', 'polizze', 'social', 'gestione'),
    'senza ruolo deve sempre dire di no';
  -- Un account nato da solo (registrazione libera accesa per sbaglio, o un accesso Google sconosciuto) ha
  -- il minimo: nessuna riga in profiles, quindi nessun ruolo, anche se entra con Google (dalla 3.4).
  perform set_config('test.jwt', '{"amr": [{"method": "oauth", "timestamp": 1}]}', false);
  assert (select count(*) from public.my_access()) = 0, 'entrato con Google senza ruolo riceve qualcosa';
  assert not public.can('soci', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite', 'stampe', 'polizze', 'social', 'gestione'),
    'entrato con Google senza ruolo ha dei permessi';
  perform set_config('test.jwt', '', false);
  perform set_config('test.uid', '', false);
  assert not public.can('soci'), 'senza login deve sempre dire di no';
end $$;

-- ---------------------------------------------------------------------------
-- "Vedi come": il superadmin guarda il sito come un altro ruolo, e il
-- database lo tratta davvero da quel ruolo. Tornare sé stessi funziona
-- sempre; nessun altro può usarlo.
-- ---------------------------------------------------------------------------
do $$
declare quante int;
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  perform public.set_view_as('tesoriere');
  assert (select role from public.my_access()) = 'tesoriere', 'vedi come: il ruolo non è cambiato';
  assert (select real_role from public.my_access()) = 'superadmin', 'vedi come: perso il ruolo vero';
  assert not public.can('soci'), 'vedi come tesoriere: può ancora modificare i soci';
  assert public.can('bilancio'), 'vedi come tesoriere: non vede il bilancio';
  assert not public.test_prova('22222222-2222-2222-2222-222222222222', 'scrivi',
    'insert into public.members (last_name, first_name) values (''PROVA'', ''VEDICOME'')'),
    'vedi come tesoriere: la RLS lo lascia iscrivere un socio';
  assert (select count(*) from public.profiles) = 1, 'vedi come tesoriere: vede gli account degli altri';

  -- Anche da un ruolo che non può niente, si torna indietro.
  perform public.set_view_as('social');
  assert not public.can('gestione'), 'vedi come social: ha ancora gestione';
  perform public.set_view_as(null);
  assert public.can('gestione'), 'tornato superadmin ma senza gestione';
  assert (select role from public.my_access()) = 'superadmin', 'tornato superadmin ma il ruolo dice altro';

  begin
    perform public.set_view_as('capo');
    raise exception 'ASSERZIONE: vedi come un ruolo inesistente';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  begin
    perform public.set_view_as('tesoriere');
    raise exception 'ASSERZIONE: un admin ha usato vedi come';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  with x as (update public.profiles set view_as = 'tesoriere', role = 'superadmin'
              where user_id = auth.uid() returning 1)
  select count(*) into quante from x;
  assert quante = 0, 'un admin ha cambiato il proprio ruolo o vedi come';
  assert (select role from public.my_access()) = 'admin', 'l''admin è diventato qualcos''altro';
end $$;

-- Chi smette di essere superadmin smette anche di vedere come.
reset role;
do $$ begin
  update public.profiles set view_as = 'gite' where email = 'super@test';
  update public.profiles set role = 'admin' where email = 'super@test';
  assert (select view_as from public.profiles where email = 'super@test') is null,
         'un superadmin retrocesso continua a vedere come un altro ruolo';
  update public.profiles set role = 'superadmin' where email = 'super@test';
end $$;
set role authenticated;

-- Solo il superadmin cambia i ruoli altrui.
do $$
declare quante int;
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  with x as (update public.profiles set role = 'superadmin' where email = 'social@test' returning 1)
  select count(*) into quante from x;
  assert quante = 0, 'un admin ha potuto cambiare il ruolo di un altro';

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  with x as (update public.profiles set role = 'social' where email = 'social@test' returning 1)
  select count(*) into quante from x;
  assert quante = 1, 'il superadmin non ha potuto cambiare un ruolo';
end $$;

-- Trigger check_card_type_role: il filtro min_role non è solo lato pagina.
-- 'admin' = admin e superadmin, 'superadmin' = solo superadmin.
do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);

  update public.members set card_type = 'PROVA TESSERA ORDINARIA', pass_type = 'PROVA 10 VIAGGI SABATO'
   where id = '99999999-9999-9999-9999-999999999999';
  assert (select card_type from public.members where id = '99999999-9999-9999-9999-999999999999')
         = 'PROVA TESSERA ORDINARIA', 'un admin non ha potuto assegnare una tessera normale';

  begin
    update public.members set card_type = 'PROVA TESSERA PRESIDENTE'
     where id = '99999999-9999-9999-9999-999999999999';
    raise exception 'ASSERZIONE: un admin ha potuto assegnare una tessera del superadmin';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  begin
    insert into public.members (last_name, first_name, card_type)
    values ('VERDI', 'LUIGI', 'PROVA TESSERA PRESIDENTE');
    raise exception 'ASSERZIONE: un admin ha potuto iscrivere un socio con una tessera del superadmin';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  -- Salvare un altro campo non deve inciampare nel controllo.
  update public.members set phone = '333' where id = '99999999-9999-9999-9999-999999999999';

  -- La tessera del direttivo la assegna l'admin.
  update public.members set card_type = 'PROVA TESSERA DIRETTIVO'
   where id = '99999999-9999-9999-9999-999999999999';
  assert (select card_type from public.members where id = '99999999-9999-9999-9999-999999999999')
         = 'PROVA TESSERA DIRETTIVO', 'un admin non ha potuto assegnare la tessera riservata';

end $$;

-- Il livello di visibilità vale solo per le tessere: un abbonamento riservato
-- lo rifiuta il database, non solo il pannello Impostazioni. Da superadmin,
-- così a dire di no è il vincolo e non la RLS del listino.
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.prices set min_role = 'admin' where name = 'PROVA 10 VIAGGI SABATO';
  raise exception 'ASSERZIONE: un abbonamento è diventato riservato';
exception when others then
  if sqlerrm like 'ASSERZIONE:%' then raise; end if;
end $$;

-- Amministrazione è solo del superadmin: il tesoriere legge lo storico ma
-- non lo scrive, quindi close_season() gli fallisce prima di azzerare.
do $$ begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  begin
    perform public.close_season('CHIUDI STAGIONE');
    raise exception 'ASSERZIONE: il tesoriere ha chiuso la stagione';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  assert (select enrolled_at from public.members where id = '99999999-9999-9999-9999-999999999999') is not null,
         'una chiusura rifiutata ha azzerato i soci';
end $$;

-- Rimozione dal pannello Utenti: la fa solo il superadmin, e chi resta senza
-- riga profiles resta senza accessi, anche se il suo account Auth esiste
-- ancora (cancellarlo davvero vorrebbe la service_role).
do $$
declare quante int;
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  with x as (delete from public.profiles where email = 'social@test' returning 1)
  select count(*) into quante from x;
  assert quante = 0, 'un admin ha potuto rimuovere un utente';

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  with x as (delete from public.profiles where email = 'social@test' returning 1)
  select count(*) into quante from x;
  assert quante = 1, 'il superadmin non ha potuto rimuovere un utente';

  perform set_config('test.uid', '88888888-8888-8888-8888-888888888888', false);
  assert not public.can('social'), 'un utente rimosso ha ancora i suoi permessi';
end $$;

-- Da dove la pagina Soci conta i numeri tessera liberi: un intero da 1 in su,
-- 21 di partenza (1-20 tenuti vuoti apposta per direttivo e famiglia).
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  assert (select value from public.settings where key = 'card_gaps_from') = '21',
         'settings: card_gaps_from non parte da 21';
  begin
    update public.settings set value = 'abc' where key = 'card_gaps_from';
    raise exception 'ASSERZIONE: card_gaps_from non numerico accettato';
  exception when check_violation then null;
  end;
  begin
    update public.settings set value = '0' where key = 'card_gaps_from';
    raise exception 'ASSERZIONE: card_gaps_from a 0 accettato';
  exception when check_violation then null;
  end;
end $$;

-- Una campagna vuole il suo sponsor, e un post normale non ne ha. (L'account
-- social qui sopra è appena stato rimosso: si prova da superadmin.)
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  begin
    insert into public.social_events (kind, title) values ('sponsor', 'SENZA SPONSOR');
    raise exception 'ASSERZIONE: campagna senza sponsor';
  exception when check_violation then null;
  end;
  begin
    update public.sponsors set color_dark = 'marrone';
    raise exception 'ASSERZIONE: colore non esadecimale accettato';
  exception when check_violation then null;
  end;
  -- La foto si sposta fra 0 e 100 (%); vuota va bene.
  insert into public.social_events (kind, title, photo_x, photo_y) values ('evento', 'PROVA FOTO', 0, 100), ('evento', 'PROVA FOTO', null, 30);
  begin
    insert into public.social_events (kind, title, photo_x) values ('evento', 'FOTO FUORI', 150);
    raise exception 'ASSERZIONE: foto spostata oltre il 100%% accettata';
  exception when check_violation then null;
  end;
  begin
    insert into public.social_events (kind, title, photo) values ('evento', 'FOTO CSS', 'data:image/jpeg;base64,AA' || chr(12) || ');outline:9px solid red');
    raise exception 'ASSERZIONE: foto con CSS dopo il base64 accettata';
  exception when check_violation then null;
  end;
  begin
    insert into public.social_events (kind, title, photo) values ('evento', 'FOTO SVG', 'data:image/svg+xml;base64,PHN2Zy8+');
    raise exception 'ASSERZIONE: foto SVG accettata';
  exception when check_violation then null;
  end;
  insert into public.social_events (kind, title, photo) values ('evento', 'FOTO BUONA', 'data:image/jpeg;base64,/9j/4AA=');
  begin
    insert into public.social_events (kind, title, photo_zoom) values ('evento', 'FOTO RIMPICCIOLITA', 90);
    raise exception 'ASSERZIONE: foto più piccola del riquadro accettata';
  exception when check_violation then null;
  end;
  -- Tipi dal 2/11: corsi, cene, gare e servizi sono evento; il weekend finisce dopo l'inizio; il colore degli eventi è esadecimale.
  begin
    insert into public.social_events (kind, title) values ('corso', 'TIPO VECCHIO');
    raise exception 'ASSERZIONE: tipo vecchio (corso) accettato';
  exception when check_violation then null;
  end;
  insert into public.social_events (kind, title, event_date, end_date) values ('weekend', 'WEEKEND', '2026-12-11', '2026-12-13');
  begin
    insert into public.social_events (kind, title, event_date, end_date) values ('weekend', 'WEEKEND AL CONTRARIO', '2026-12-13', '2026-12-11');
    raise exception 'ASSERZIONE: weekend che finisce prima di cominciare accettato';
  exception when check_violation then null;
  end;
  begin
    insert into public.social_events (kind, title, end_date) values ('weekend', 'WEEKEND SENZA INIZIO', '2026-12-13');
    raise exception 'ASSERZIONE: weekend con la fine e senza l''inizio accettato';
  exception when check_violation then null;
  end;
  assert (select value from public.social_settings where key = 'event_color') = '#147A45', 'manca il colore degli eventi di partenza';
  begin
    update public.social_settings set value = 'verde' where key = 'event_color';
    raise exception 'ASSERZIONE: colore degli eventi non esadecimale accettato';
  exception when check_violation then null;
  end;
  -- Un contatto tolto dalla rubrica esce dai post che lo avevano, gli altri restano.
  insert into public.social_contacts (id, name, phone) values
    ('dddddddd-0000-0000-0000-000000000001', 'VIA', '1'), ('dddddddd-0000-0000-0000-000000000002', 'RESTA', '2');
  insert into public.social_events (kind, title, contacts) values ('evento', 'PROVA CONTATTI',
    array['dddddddd-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000002']::uuid[]);
  delete from public.social_contacts where id = 'dddddddd-0000-0000-0000-000000000001';
  assert (select contacts from public.social_events where title = 'PROVA CONTATTI')
         = array['dddddddd-0000-0000-0000-000000000002']::uuid[], 'il contatto tolto è rimasto sul post';
  begin
    insert into public.social_contacts (name, phone) values ('Marco', '  ');
    raise exception 'ASSERZIONE: contatto senza telefono accettato';
  exception when check_violation then null;
  end;

  -- Eliminare uno sponsor porta via le sue campagne (anche una già
  -- pubblicata), e solo quelle; chi non ha il permesso social non elimina.
  insert into public.sponsors (id, name) values ('cccccccc-5555-0000-0000-000000000002', 'PROVA DA TOGLIERE');
  insert into public.social_events (kind, title, sponsor_id, published_at) values
    ('sponsor', 'CAMPAGNA 1', 'cccccccc-5555-0000-0000-000000000002', now()),
    ('sponsor', 'CAMPAGNA 2', 'cccccccc-5555-0000-0000-000000000002', null);
  insert into public.social_events (kind, title, event_date) values ('gita', 'GITA CHE RESTA', current_date);
  -- La spesa di una campagna eliminata resta in Bilancio, senza collegamento.
  insert into public.ledger_entries (kind, category, quantity, unit_price, social_event_id)
  select 'USCITA', 'SPESA CAMPAGNA 1', 1, 15, id from public.social_events where title = 'CAMPAGNA 1';

  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);   -- admin
  delete from public.sponsors where id = 'cccccccc-5555-0000-0000-000000000002';
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  assert (select count(*) from public.social_events where sponsor_id = 'cccccccc-5555-0000-0000-000000000002') = 2,
         'un admin ha eliminato uno sponsor e le sue campagne';

  delete from public.sponsors where id = 'cccccccc-5555-0000-0000-000000000002';
  assert (select count(*) from public.sponsors where id = 'cccccccc-5555-0000-0000-000000000002') = 0, 'sponsor non eliminato';
  assert (select count(*) from public.social_events where title in ('CAMPAGNA 1', 'CAMPAGNA 2')) = 0,
         'le campagne dello sponsor eliminato sono rimaste';
  assert (select count(*) from public.social_events where title = 'GITA CHE RESTA') = 1, 'eliminato un post che non c''entrava';
  assert (select count(*) from public.ledger_entries where category = 'SPESA CAMPAGNA 1' and social_event_id is null) = 1,
         'eliminata la campagna, la sua spesa doveva restare in Bilancio senza collegamento';
  assert (select count(*) from public.social_events where sponsor_id = 'cccccccc-5555-0000-0000-000000000001') = 1,
         'eliminata la campagna di un altro sponsor';
end $$;

reset role;
delete from public.ledger_entries where category = 'PROVA MATRICE';
delete from public.social_events;
delete from public.sponsors;
delete from public.season_history where season = public.season_of(now()) - interval '1 year';
drop function public.test_prova(uuid, text, text);
SQL

# Una gita segnata prima della 2.4, quando l'abbonamento era una colonna del
# socio: dopo lo schema deve essere attaccata all'abbonamento spostato.
# Il trigger legge le gite da "N viaggi" scritto minuscolo, come nel listino
# vero: la voce di prova in maiuscolo va completata a mano.
psql_ -c "update public.prices set trips = 10, day = 'SABATO' where name = 'PROVA 10 VIAGGI SABATO';"
psql_ -c "insert into public.trip_uses (member_id) values ('99999999-9999-9999-9999-999999999999');"
# Giorni delle gite cambiati dalla pagina: il martedì tolto, il sabato giallo.
psql_ -c "update public.trip_days set color = case weekday when 2 then null when 6 then '#FCCF02' else color end;"
# Contatti scritti dalla pagina: lo schema rieseguito non li tocca e non ne aggiunge.
psql_ -c "delete from public.social_contacts; insert into public.social_contacts (name, phone, hours) values ('Segreteria', '011 123 4567', 'dopo le 18');"
# Una tessera col tipo nel nome messa da Impostazioni a "nessuna" e senza posizione:
# l'assicurazione dal nome e l'ordine del modulo valgono una volta sola.
psql_ -c "insert into public.prices (category, name, price) values ('TESSERA', 'TESSERA ORDINARIA - GLOBAL NEVE BASE', 15);"
# La presciistica come in produzione prima del 5/11/2026: l'assicurazione nella voce del
# listino, e i soci che hanno anche la tessera, spenta. Lo schema rieseguito la toglie.
psql_ <<'SQL'
alter table public.prices drop constraint prices_insurance_valid;
alter table public.prices add constraint prices_insurance_valid
  check (insurance is null or category in ('TESSERA', 'PRESCIISTICA', 'FAMIGLIA'));
insert into public.prices (category, name, price, insurance) values
  ('PRESCIISTICA', 'CORSO PRESCIISTICA', 70, 'BASE'),
  ('PRESCIISTICA', 'CORSO PRESCIISTICA - REALE TOTAL SPORT', 75, 'SPORT'),
  ('PRESCIISTICA', 'CORSO PRESCIISTICA - FAMIGLIA', 50, null);
insert into public.prices (category, name, price, insurance) values ('TESSERA', 'TESSERA VECCHIA BASE', 20, 'BASE');
insert into public.members (id, last_name, first_name, enrolled_at, card_type, preski_type, total, total_manual) values
  ('dddddddd-0511-0000-0000-000000000001', 'VECCHIO', 'BASE', now(), 'TESSERA VECCHIA BASE', 'CORSO PRESCIISTICA', 90, false),
  ('dddddddd-0511-0000-0000-000000000002', 'VECCHIO', 'SPORT', now(), null, 'CORSO PRESCIISTICA - REALE TOTAL SPORT', 120, true),
  ('dddddddd-0511-0000-0000-000000000003', 'VECCHIO', 'FAMIGLIA', now(), null, 'CORSO PRESCIISTICA - FAMIGLIA', 50, false);
SQL
# Le agevolazioni famiglia come in produzione prima del 21/10: la Base dentro il prezzo.
psql_ -c "insert into public.prices (category, name, price) values ('FAMIGLIA', '3 PERSONE CON ASSICURAZIONE', 110), ('FAMIGLIA', '3 PERSONE SENZA ASSICURAZIONE', 50);"

# Lo script rieseguito non deve rimettere in gioco chi è stato rimosso: il
# backfill una tantum vede ancora il suo account in auth.users, e senza il
# "where not exists" gli ridarebbe una riga profiles per giunta da admin.
# Due volte: lo spostamento degli abbonamenti non deve raddoppiarli.
psql_ < "$QUI/schema.sql" >/dev/null
psql_ < "$QUI/schema.sql" >/dev/null

psql_ <<'SQL'
do $$ begin
  assert (select count(*) from public.profiles where email = 'social@test') = 0,
         'schema.sql ha resuscitato un utente rimosso';
  assert (select count(*) from public.profiles where email = 'senza@test') = 0,
         'schema.sql ha dato un ruolo a un account che non lo aveva';
  assert (select count(*) from public.trip_days) = 7, 'trip_days non ha una riga per giorno';
  assert (select color from public.trip_days where weekday = 2) is null, 'schema.sql ha rimesso il martedì tolto';
  assert (select color from public.trip_days where weekday = 6) = '#FCCF02', 'schema.sql ha rimesso il colore di prima al sabato';
  assert (select count(*) from public.social_contacts) = 1, 'schema.sql ha cambiato i contatti dei post';
  assert (select price = 70 and insurance is null and not course_only and public.card_price(p) = 70 from public.prices p
           where category = 'PRESCIISTICA' and name = 'CORSO PRESCIISTICA'),
         'presciistica: attesa la voce da 70 senza assicurazione';
  assert (select not active and insurance is null and not course_only from public.prices
           where category = 'PRESCIISTICA' and name = 'CORSO PRESCIISTICA - REALE TOTAL SPORT'),
         'presciistica: la voce con la Total Sport doveva spegnersi';
  assert (select course_only and insurance is null from public.prices
           where category = 'PRESCIISTICA' and name = 'CORSO PRESCIISTICA - FAMIGLIA'),
         'presciistica: la voce della famiglia deve restare solo corso';
  assert (select card_type is null and preski_type = 'CORSO PRESCIISTICA' and preski_insurance = 'BASE' and total = 90
            from public.members where id = 'dddddddd-0511-0000-0000-000000000001'),
         'presciistica con la Base: socio non spostato sul campo nuovo, o tessera non tolta';
  assert (select preski_type = 'CORSO PRESCIISTICA' and preski_insurance = 'SPORT' and total = 120 and total_manual
            from public.members where id = 'dddddddd-0511-0000-0000-000000000002'),
         'presciistica Total Sport: socio non spostato, o totale già pagato cambiato';
  assert (select preski_type = 'CORSO PRESCIISTICA - FAMIGLIA' and preski_insurance is null
            from public.members where id = 'dddddddd-0511-0000-0000-000000000003'),
         'presciistica della famiglia: non doveva avere un''assicurazione sua';
  delete from public.members where id::text like 'dddddddd-0511-%';
  delete from public.prices where name = 'TESSERA VECCHIA BASE';
  begin
    insert into public.prices (category, name, price, insurance) values ('PRESCIISTICA', 'PROVA CON ASSICURAZIONE', 70, 'BASE');
    raise exception 'ASSERZIONE: voce della presciistica con l''assicurazione accettata';
  exception when check_violation then null;
  end;
  assert (select price = 50 and insurance = 'BASE' and people = 3 and public.card_price(p) = 110 from public.prices p
           where category = 'FAMIGLIA' and name = '3 PERSONE CON ASSICURAZIONE'),
         'agevolazione: attesa la quota 50 più 3 × Base (110)';
  assert (select price = 50 and insurance is null and people = 3 and public.card_price(p) = 50 from public.prices p
           where category = 'FAMIGLIA' and name = '3 PERSONE SENZA ASSICURAZIONE'),
         'agevolazione senza assicurazione: attesa la sola quota (50)';
  assert (select price = 50 and insurance is null from public.prices
           where category = 'PRESCIISTICA' and name = 'CORSO PRESCIISTICA - FAMIGLIA'),
         'attesa la presciistica solo corso (50) per chi è coperto dall''agevolazione';
  assert (select hours from public.social_contacts) = 'dopo le 18', 'schema.sql ha perso gli orari del contatto';
  assert (select insurance is null and position is null from public.prices
           where name = 'TESSERA ORDINARIA - GLOBAL NEVE BASE'),
         'schema.sql ha rimesso l''assicurazione o l''ordine a una tessera cambiata da Impostazioni';

  -- L'abbonamento scritto nella vecchia colonna è diventato una riga, una sola.
  assert (select count(*) from public.member_passes
           where member_id = '99999999-9999-9999-9999-999999999999') = 1,
         'lo spostamento degli abbonamenti non ha creato una riga sola';
  assert (select count(*) from public.trip_uses
           where member_id = '99999999-9999-9999-9999-999999999999' and pass_id is null) = 0,
         'la gita di prima non è stata attaccata all''abbonamento';
  assert (select trips_used from public.trip_passes
           where member_id = '99999999-9999-9999-9999-999999999999') = 1,
         'la gita di prima non conta più';
end $$;
SQL

# La stagione aperta la decide l'ultima chiusura, non il calendario. Si
# finge una stagione 2030 già chiusa: la stagione aperta diventa la 2031 in
# qualunque giorno giri il test, ed è proprio il caso "oggi il calendario dice
# un'altra cosa" che una chiusura in ritardo produce davvero.
psql_ <<'SQL'
do $$ begin
  assert public.current_season() = public.season_of(now()),
         'senza stagioni chiuse la stagione aperta non è quella del calendario';
end $$;

insert into public.season_history (season, members, bank_closing) values ('2030-09-01', 0, 500);
update public.members set paid = 50, insurance_choice = true where id = '99999999-9999-9999-9999-999999999999';

set role authenticated;
do $$
declare chiusa timestamptz;
begin
  -- L'admin non legge season_history, ma la stagione aperta la vede giusta.
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert (select count(*) from public.season_history) = 0, 'un admin legge lo storico stagioni';
  assert public.current_season() = '2030-09-01'::timestamptz + interval '1 year',
         'per l''admin la stagione aperta non segue l''ultima chiusura';
  assert public.previous_bank_closing('2031-09-01') is null, 'senza il bilancio legge il saldo di chiusura';

  -- Il bilancio è del tesoriere.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);

  insert into public.ledger_entries (kind, category, quantity, unit_price)
  values ('ENTRATA', 'PROVA SPONSOR', 1, 200);
  assert (select season from public.ledger_entries where category = 'PROVA SPONSOR') = '2031-09-01',
         'un movimento nuovo non va nella stagione aperta';

  -- Il socio si è iscritto "oggi", prima del 2031: conta lo stesso, perché
  -- dopo una chiusura chi ha enrolled_at è iscritto alla stagione aperta.
  assert (select season from public.season_balance) = '2031-09-01', 'il bilancio non è della stagione aperta';
  assert (select members_collected from public.season_balance) = 50, 'il bilancio perde le quote dei soci';
  assert (select bank_opening from public.season_balance) = 500, 'il saldo proposto non è la chiusura precedente';
  assert (select bank_current from public.season_balance) = 750, 'saldo banca attuale sbagliato';
  assert (select count(*) from public.open_season) = 1, 'la stagione aperta è spezzata in più righe';
  assert (select season from public.open_season) = '2031-09-01', 'open_season ha l''etichetta sbagliata';

  -- La chiusura archivia con l'etichetta della stagione aperta, non con
  -- quella del calendario.
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  select season_closed into chiusa from public.close_season('CHIUDI STAGIONE');
  assert chiusa = '2031-09-01', 'la chiusura ha usato l''etichetta del calendario';
  assert (select bank_closing from public.season_history where season = '2031-09-01') = 750,
         'saldo di chiusura sbagliato';
  assert public.current_season() = '2032-09-01', 'dopo la chiusura la stagione aperta non avanza';
  assert (select count(*) from public.open_season) = 0, 'dopo la chiusura resta una stagione aperta';
  assert (select members_collected from public.season_balance) = 0, 'dopo la chiusura restano quote nel bilancio';
  assert (select insurance_choice from public.members where id = '99999999-9999-9999-9999-999999999999') is null,
         'dopo la chiusura resta la scelta «Assicura» della stagione vecchia';
end $$;

reset role;
delete from public.ledger_entries where category = 'PROVA SPONSOR';
delete from public.season_breakdown where season >= '2030-09-01';
delete from public.season_history where season >= '2030-09-01';
SQL

# ---------------------------------------------------------------------------
# 2.4: numero tessera, ruolo assicurazione, più abbonamenti per socio,
# socio tolto dalla stagione
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.prices (category, name, price) values
  ('ABBONAMENTO', 'Prova 5 viaggi DOMENICA', 100),
  ('ABBONAMENTO', 'Prova 5 viaggi JOLLY', 100)
on conflict (category, name) do nothing;

-- Due tesserati della stagione e un iscritto senza tessera, che
-- all'assicurazione non va mandato. Il controllo sulle tessere vuole
-- qualcuno collegato anche per postgres: si finge il superadmin.
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, card_number, tax_code, total, paid) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'BIANCHI', 'ANNA', now(), 'PROVA TESSERA ORDINARIA', '21',  'XXX', 35, 0),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'VERDI',   'LUCA', now(), 'PROVA TESSERA ORDINARIA', 'A-7', null,  35, 35),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'NERI',    'ELIO', now(), null,                      null,  null,  0,  0);
-- Il luogo di nascita va nei fogli dell'assicurazione (solo il comune).
update public.members set birth_place = 'ASTI', birth_province = 'AT' where id = 'aaaaaaaa-0000-0000-0000-000000000001';

set role authenticated;

-- L'account social era stato rimosso qui sopra: l'account Auth c'è ancora,
-- la riga profiles no. Il superadmin lo vede fra gli account senza accesso e
-- glielo ridà; nessun altro può farlo.
do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);   -- admin
  assert (select count(*) from public.accounts_without_role()) = 0, 'un admin vede gli account rimossi';
  begin
    perform public.restore_account('88888888-8888-8888-8888-888888888888', 'superadmin');
    raise exception 'ASSERZIONE: un admin ha ridato l''accesso a un account';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  assert (select count(*) from public.accounts_without_role() where email = 'social@test') = 1,
         'il superadmin non vede l''account rimosso';
  begin
    perform public.restore_account('88888888-8888-8888-8888-888888888888', 'capo');
    raise exception 'ASSERZIONE: ridato l''accesso con un ruolo inesistente';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  perform public.restore_account('88888888-8888-8888-8888-888888888888', 'social');
  assert (select count(*) from public.accounts_without_role() where email = 'social@test') = 0,
         'account ancora senza accesso dopo il ripristino';
  assert (select role from public.profiles where email = 'social@test') = 'social', 'ruolo sbagliato dopo il ripristino';
  -- Ripetuto su un account che ha già un ruolo: lo cambia, non si rompe.
  perform public.restore_account('88888888-8888-8888-8888-888888888888', 'social');

  perform set_config('test.uid', '88888888-8888-8888-8888-888888888888', false);
  assert public.can('social'), 'l''account ripristinato non ha il suo ruolo';
end $$;

-- Eliminare per sempre: solo il superadmin, e solo un account già rimosso.
reset role;
insert into auth.users (id, email) values ('77777777-7777-7777-7777-777777777777', 'da-eliminare@test');
delete from public.profiles where user_id = '77777777-7777-7777-7777-777777777777';
set role authenticated;
do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);   -- admin
  begin
    perform public.delete_account('77777777-7777-7777-7777-777777777777');
    raise exception 'ASSERZIONE: un admin ha eliminato un account';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  -- Un account con un ruolo non si elimina: prima va rimosso.
  begin
    perform public.delete_account('11111111-1111-1111-1111-111111111111');
    raise exception 'ASSERZIONE: eliminato un account ancora attivo';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%prima premi Rimuovi%', 'errore inatteso: ' || sqlerrm;
  end;
  begin
    perform public.delete_account('22222222-2222-2222-2222-222222222222');
    raise exception 'ASSERZIONE: il superadmin ha eliminato sé stesso';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  perform public.delete_account('77777777-7777-7777-7777-777777777777');
  assert (select count(*) from public.accounts_without_role() where email = 'da-eliminare@test') = 0,
         'account eliminato ancora in elenco';
  begin
    perform public.delete_account('77777777-7777-7777-7777-777777777777');
    raise exception 'ASSERZIONE: eliminato due volte';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like 'Account non trovato%', 'errore inatteso: ' || sqlerrm;
  end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from auth.users where email = 'da-eliminare@test') = 0, 'l''account Auth è rimasto';
  assert (select count(*) from auth.users where email = 'gite@test') = 1, 'eliminato l''account sbagliato';
end $$;
set role authenticated;

-- Numero tessera: il successivo del più alto numerico, e mai due uguali.
do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert public.next_card_number() = 22, 'numero tessera proposto sbagliato (atteso 22: 21 più uno, A-7 non conta)';
  -- Una tessera chiesta fuori sequenza (il 100, come le due del 12/11/2026): la proposta è il
  -- primo numero libero da card_gaps_from in su, non il più alto più uno.
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.members set card_number = '100' where id = 'aaaaaaaa-0000-0000-0000-000000000002';
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert public.next_card_number() = 22, 'numero tessera proposto sbagliato con un buco (atteso 22, il primo libero, non 101)';
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.members set card_number = 'A-7' where id = 'aaaaaaaa-0000-0000-0000-000000000002';
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  -- Mai sotto il numero delle Impostazioni (card_gaps_from): i posti prima sono del
  -- direttivo e della famiglia, e a inizio stagione la proposta partiva da 1.
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.settings set value = '30' where key = 'card_gaps_from';
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert public.next_card_number() = 30, 'numero tessera proposto sotto card_gaps_from (atteso 30)';
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.settings set value = '21' where key = 'card_gaps_from';
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  begin
    update public.members set card_number = '21' where id = 'aaaaaaaa-0000-0000-0000-000000000002';
    raise exception 'ASSERZIONE: due soci con lo stesso numero tessera';
  exception when unique_violation then null;
  end;
end $$;

-- Assicurazione: vede e scrive solo quello che le serve.
do $$
declare
  quante int;
  anna  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
  luca  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000002';
  prima uuid;
  tesserati int;
  riepilogo record;
begin
  -- Quanti sono i tesserati lo sa chi legge i soci; l'assicurazione li conta con insurance_summary().
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  select count(*) into tesserati from public.members m where m.enrolled_at is not null and public.card_holder(m);
  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  -- Riepilogo in cima alla pagina (dalla 3.9): tesserati, assicurati, da assicurare, senza assicurazione; i conti tornano.
  select * into riepilogo from public.insurance_summary();
  assert riepilogo.card_holders = tesserati, format('riepilogo: %s tesserati invece di %s', riepilogo.card_holders, tesserati);
  assert riepilogo.insured = 0 and riepilogo.to_insure = 2, format('riepilogo: %s assicurati e %s da assicurare, attesi 0 e 2', riepilogo.insured, riepilogo.to_insure);
  assert riepilogo.card_holders = riepilogo.insured + riepilogo.to_insure + riepilogo.uninsured, 'riepilogo: i conti non tornano';
  assert public.can('polizze'), 'assicurazione non riconosciuta';
  assert not public.can('soci', 'gite', 'riepilogo'), 'assicurazione ha i permessi di chi gestisce i soci';
  assert (select count(*) from public.members) = 0, 'assicurazione legge la tabella members';
  assert (select count(*) from public.member_passes) = 0, 'assicurazione legge gli abbonamenti';
  assert (select count(*) from public.prices) = 0, 'assicurazione legge il listino';
  assert (select count(*) from public.trip_uses) = 0, 'assicurazione legge le gite';

  assert (select count(*) from public.insurance_members()) = 2, 'da assicurare: attesi i due tesserati';
  assert (select insurance from public.insurance_members() where id = anna) = 'BASE', 'tipo di assicurazione sbagliato';
  perform public.set_tax_code(anna, ' bnc nna 80a41 f205x ');

  -- Luca non ha il codice fiscale: non si assicura, e una lista vuota non si manda.
  begin
    perform public.insurance_send('BASE', 1, array[luca]);
    raise exception 'ASSERZIONE: mandata una lista senza codici fiscali';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%Nessun socio%', 'errore inatteso: ' || sqlerrm;
  end;
  assert (select count(*) from public.insurance_sent_lists()) = 0, 'la lista vuota è rimasta';

  assert public.insurance_send('BASE', 1, array[anna, luca]) = 1, 'nella lista doveva entrare solo Anna';
  assert (select count(*) from public.insurance_members()) = 1, 'Anna è ancora da assicurare';
  assert (select insured || '/' || to_insure || '/' || card_holders from public.insurance_summary()) = '1/1/' || tesserati,
         'riepilogo dopo la lista 1: attesi 1 assicurato e 1 da assicurare';

  -- Lo stesso numero due volte no.
  perform public.set_tax_code(luca, 'VRDLCU90A01F205Z');
  begin
    perform public.insurance_send('BASE', 1, array[luca]);
    raise exception 'ASSERZIONE: due liste Base con lo stesso numero';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%già stata mandata%', 'errore inatteso: ' || sqlerrm;
  end;
  -- La tessera di Luca dà la Base: in una lista Sport non entra.
  begin
    perform public.insurance_send('SPORT', 1, array[luca]);
    raise exception 'ASSERZIONE: tessera Base in una lista Sport';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  -- Il numero si sceglie: la 3 dopo la 1.
  assert public.insurance_send('BASE', 3, array[luca]) = 1, 'Luca non è entrato nella lista 3';
  assert (select count(*) from public.insurance_members()) = 0, 'restano soci da assicurare';
  assert (select string_agg(number || ':' || members, ',' order by number) from public.insurance_sent_lists()) = '1:1,3:1',
         'liste mandate sbagliate';
  select id into prima from public.insurance_sent_lists() where number = 1;
  assert (select last_name from public.insurance_list_members(prima)) = 'BIANCHI', 'la lista 1 non si riscarica';
  -- Il foglio riscaricato ha anche il luogo di nascita (tracciato dell'assicurazione, 12/11/2026).
  assert (select birth_place from public.insurance_list_members(prima)) = 'ASTI',
         'la lista riscaricata non ha il luogo di nascita';

  -- Si annulla solo l'ultima lista del tipo: la 1 no, la 3 sì, e Luca torna da assicurare.
  begin
    perform public.insurance_undo(prima);
    raise exception 'ASSERZIONE: annullata una lista che non è l''ultima';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%ultima%', 'errore inatteso: ' || sqlerrm;
  end;
  perform public.insurance_undo((select id from public.insurance_sent_lists() where number = 3));
  assert (select count(*) from public.insurance_members()) = 1, 'annullando la lista Luca non è tornato da assicurare';
  -- La decorrenza si sceglie; senza, è oggi.
  assert public.insurance_send('BASE', 2, array[luca], date '2026-11-02') = 1, 'la lista 2 non si manda';
  assert (select starts_on from public.insurance_sent_lists() where number = 2) = date '2026-11-02',
         'decorrenza scelta non salvata';
  assert (select starts_on from public.insurance_sent_lists() where number = 1) = current_date,
         'senza decorrenza la lista non parte da oggi';

  -- Più liste insieme, tutto o niente: con la Base n. 2 già usata non passa neanche la Sport.
  begin
    perform public.insurance_send_all(array['BASE', 'SPORT'], array[2, 1], array[luca]);
    raise exception 'ASSERZIONE: liste mandate con un numero già usato';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  assert (select count(*) from public.insurance_sent_lists()) = 2, 'una lista è rimasta segnata a metà';

  -- Il socio assicurato si ritrova con la ricerca, che però non dà l'elenco intero.
  assert (select count(*) from public.insurance_search('bianchi')) = 1, 'la ricerca non trova un assicurato';
  assert (select list_number from public.insurance_search('bianchi')) = 1, 'la ricerca non dice la lista';
  assert (select count(*) from public.insurance_search('anna bianchi')) = 1, 'la ricerca a due parole non trova niente';
  assert (select count(*) from public.insurance_search('')) = 0, 'la ricerca vuota restituisce soci';
  assert (select count(*) from public.insurance_search('%')) = 0, 'la ricerca usa i jolly del like';
  assert (select count(*) from public.insurance_search('elio')) = 0, 'la ricerca trova chi non ha la tessera';
  begin
    perform public.insurance_members(false);
    raise exception 'ASSERZIONE: esiste ancora l''elenco completo per l''assicurazione';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  -- La RLS lo tiene fuori da members e da insurance_lists: niente quote
  -- cambiate a mano, e le liste solo dalle funzioni.
  with x as (update public.members set total = 0 returning 1) select count(*) into quante from x;
  assert quante = 0, 'assicurazione ha cambiato le quote';
  assert (select count(*) from public.insurance_lists) = 0, 'assicurazione legge le liste senza le funzioni';

  -- Chi non è iscritto alla stagione non si tocca.
  begin
    perform public.set_tax_code('99999999-9999-9999-9999-999999999999', 'X');
    raise exception 'ASSERZIONE: codice fiscale scritto a un socio non iscritto';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  -- E non toglie nessuno dalla stagione.
  begin
    perform public.remove_from_season(anna);
    raise exception 'ASSERZIONE: assicurazione ha tolto un socio dalla stagione';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
end $$;

do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert (select tax_code from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') = 'BNCNNA80A41F205X',
         'il codice fiscale non è stato scritto ripulito';
  assert (select insurance_list_id from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') is not null,
         'Anna non risulta assicurata';
  assert (select total from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') = 35,
         'le funzioni dell''assicurazione hanno toccato altro';
  -- L'assicurazione è solo dell'assicurazione: l'admin legge i soci ma non
  -- l'elenco da assicurare, e non manda liste.
  assert (select count(*) from public.insurance_members()) = 0, 'un admin vede l''elenco da assicurare';
  begin
    perform public.set_tax_code('aaaaaaaa-0000-0000-0000-000000000002', 'X');
    raise exception 'ASSERZIONE: un admin ha scritto dall''assicurazione';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  begin
    perform public.insurance_send('BASE', 9, array['aaaaaaaa-0000-0000-0000-000000000002'::uuid]);
    raise exception 'ASSERZIONE: un admin ha mandato una lista';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
end $$;

do $$
declare chi text;
begin
  foreach chi in array array['55555555-5555-5555-5555-555555555555',     -- senza ruolo
                             '11111111-1111-1111-1111-111111111111',     -- gite
                             '88888888-8888-8888-8888-888888888888'] loop -- social
    perform set_config('test.uid', chi, false);
    assert (select count(*) from public.insurance_members()) = 0, 'senza permesso polizze vede i tesserati';
    begin
      perform public.insurance_send_all(array['BASE'], array[50], array['aaaaaaaa-0000-0000-0000-000000000002'::uuid]);
      raise exception 'ASSERZIONE: senza permesso polizze ha mandato le liste';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
    -- Anche con lista vuota il permesso si controlla per primo, non la validazione array.
    begin
      perform public.insurance_send_all(array[]::text[], array[]::int[], array[]::uuid[]);
      raise exception 'ASSERZIONE: insurance_send_all con lista vuota senza permesso non ha dato errore';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
      if sqlerrm not like '%permesso%' then
        raise exception 'ASSERZIONE: insurance_send_all senza permesso ha dato errore di validazione, non di permesso: %', sqlerrm;
      end if;
    end;
    assert (select count(*) from public.insurance_search('bianchi')) = 0, 'senza permesso polizze cerca i tesserati';
    assert (select count(*) from public.insurance_sent_lists()) = 0, 'senza permesso polizze vede le liste';
    begin
      perform public.set_tax_code('aaaaaaaa-0000-0000-0000-000000000002', 'X');
      raise exception 'ASSERZIONE: senza permesso polizze ha scritto un codice fiscale';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
    begin
      perform public.insurance_undo((select id from public.insurance_lists limit 1));
      raise exception 'ASSERZIONE: senza permesso polizze ha annullato una lista';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
  end loop;
end $$;

-- Importi: rimborso e totale a mano da Pagamenti, con lo storico.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, total, paid)
values ('aaaaaaaa-0000-0000-0000-000000000009', 'ROSSI', 'RIMBORSO', now(), 'PROVA TESSERA ORDINARIA', 245, 245);
set role authenticated;

do $$
declare
  rita constant uuid := 'aaaaaaaa-0000-0000-0000-000000000009';
  chi text;
begin
  -- Il tesoriere rimborsa: fatte 2 lezioni del corso su 8.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  perform public.set_amounts(rita, 245, 100, 'Rimborso corso: fatte 2 lezioni');
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);   -- l'admin legge
  assert (select paid from public.members where id = rita) = 100, 'rimborso non scritto';
  assert not (select total_manual from public.members where id = rita), 'il totale non è cambiato ma risulta a mano';

  -- Lo sconto sul totale: da qui il totale è a mano.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  perform public.set_amounts(rita, 200, 100, 'Sconto fratelli');
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert (select total_manual from public.members where id = rita), 'totale cambiato ma non segnato a mano';

  -- Senza motivo, o con cifre negative, no.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  begin
    perform public.set_amounts(rita, 200, 100, '  ');
    raise exception 'ASSERZIONE: importi cambiati senza motivo';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%motivo%', 'errore inatteso: ' || sqlerrm;
  end;
  begin
    perform public.set_amounts(rita, 200, -5, 'prova');
    raise exception 'ASSERZIONE: pagato negativo accettato';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  begin
    perform public.set_amounts(gen_random_uuid(), 200, 100, 'prova');
    raise exception 'ASSERZIONE: importi di un socio inesistente dati per cambiati';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%non trovato%', 'errore inatteso: ' || sqlerrm;
  end;

  -- Una modifica dal form Soci finisce nello storico anche lei, senza motivo.
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  update public.members set paid = 120 where id = rita;

  -- Lo storico: dal più recente, con motivo e chi l'ha fatto.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  assert (select count(*) from public.amount_history(rita)) = 3, 'storico: attese tre modifiche';
  assert (select reason from public.amount_history(rita) limit 1) is null, 'storico: la modifica dal form ha un motivo';
  assert (select string_agg(coalesce(reason, '-') || ' ' || old_paid || '>' || new_paid || ' ' || changed_by, ' | ')
            from public.amount_history(rita))
         = '- 100.00>120.00 admin@test | Sconto fratelli 100.00>100.00 tesoriere@test | '
           || 'Rimborso corso: fatte 2 lezioni 245.00>100.00 tesoriere@test',
         'storico sbagliato: ' || (select string_agg(coalesce(reason, '-') || ' ' || old_paid || '>' || new_paid || ' ' || changed_by, ' | ')
            from public.amount_history(rita));

  -- Chi non ha i pagamenti non cambia gli importi e non legge lo storico.
  foreach chi in array array['66666666-6666-6666-6666-666666666666',     -- assicurazione
                             '11111111-1111-1111-1111-111111111111',     -- gite
                             '88888888-8888-8888-8888-888888888888',     -- social
                             '55555555-5555-5555-5555-555555555555'] loop -- senza ruolo
    perform set_config('test.uid', chi, false);
    assert (select count(*) from public.amount_history(rita)) = 0, 'senza pagamenti legge lo storico';
    assert (select count(*) from public.member_amount_changes) = 0, 'lo storico si legge senza la funzione';
    begin
      perform public.set_amounts(rita, 0, 0, 'abuso');
      raise exception 'ASSERZIONE: senza pagamenti ha cambiato gli importi';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
  end loop;
end $$;

-- Due tipi insieme, stessa decorrenza: una lista Base e una Sport in un colpo.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code) values
  ('aaaaaaaa-0000-0000-0000-000000000010', 'GIALLI', 'BASE',  now(), 'PROVA TESSERA ORDINARIA', 'GLLBSA80A01F205X'),
  ('aaaaaaaa-0000-0000-0000-000000000011', 'GIALLI', 'SPORT', now(), 'PROVA TESSERA DIRETTIVO', 'GLLSPR80A01F205X');
set role authenticated;
do $$ begin
  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert public.insurance_send_all(array['BASE', 'SPORT'], array[10, 1],
           array['aaaaaaaa-0000-0000-0000-000000000010', 'aaaaaaaa-0000-0000-0000-000000000011']::uuid[],
           date '2026-12-01') = 2, 'due tipi insieme: attesi due soci assicurati';
  assert (select string_agg(kind || number || '@' || starts_on, ',' order by kind)
            from public.insurance_sent_lists() where (kind, number) in (('BASE', 10), ('SPORT', 1)))
         = 'BASE10@2026-12-01,SPORT1@2026-12-01', 'liste insieme sbagliate';
end $$;

-- members: RLS picks rows, not columns. Admin ('soci' without 'polizze' and 'gestione')
-- cannot put a member in a list already sent to the insurer, cannot take a member out
-- of the season (remove_from_season is superadmin only), and its amount changes on a
-- member not enrolled still reach member_amount_changes.
reset role;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code) values
  ('aaaaaaaa-0000-0000-0000-0000000ad001', 'VERDI', 'ENROLLED', now(), 'PROVA TESSERA ORDINARIA', 'VRDNRL80A01F205X'),
  ('aaaaaaaa-0000-0000-0000-0000000ad002', 'VERDI', 'NOTENROLLED', null, null, null);
set role authenticated;
do $$
declare
  sent_list uuid;
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  sent_list := (select insurance_list_id from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000010');
  assert sent_list is not null, 'setup: member 10 should be in the BASE list 10';
  begin
    update public.members set insurance_list_id = sent_list where id = 'aaaaaaaa-0000-0000-0000-0000000ad001';
    raise exception 'ASSERZIONE: admin without polizze put a member in a list already sent';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  begin
    update public.members set enrolled_at = null, total = 0, paid = 0 where id = 'aaaaaaaa-0000-0000-0000-0000000ad001';
    raise exception 'ASSERZIONE: admin took a member out of the season without remove_from_season';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  update public.members set total = 50, paid = 50 where id = 'aaaaaaaa-0000-0000-0000-0000000ad002';
end $$;
reset role;
do $$ begin
  assert exists (select 1 from public.member_amount_changes
                  where member_id = 'aaaaaaaa-0000-0000-0000-0000000ad002' and new_paid = 50),
         'amount change on a member not enrolled is missing from member_amount_changes';
end $$;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000ad001', 'aaaaaaaa-0000-0000-0000-0000000ad002');

-- La presciistica comprende la tessera. L'assicurazione è una scelta del socio
-- (members.preski_insurance: nessuna, Base o Sport), esclusiva con la tessera e
-- con l'agevolazione: decide l'elenco da assicurare e le liste.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.prices (category, name, price, min_role) values
  ('PRESCIISTICA', 'PROVA PRESCIISTICA', 70, 'utente');
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, preski_type, preski_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000012', 'GIALLI', 'PRESCI', now(), 'GLLPRS80A01F205X', 'PROVA PRESCIISTICA', 'SPORT'),
  ('aaaaaaaa-0000-0000-0000-000000000013', 'GIALLI', 'SENZA', now(), 'GLLSNZ80A01F205X', 'PROVA PRESCIISTICA', 'BASE'),
  ('aaaaaaaa-0000-0000-0000-000000000014', 'GIALLI', 'NIENTE', now(), 'GLLNNT80A01F205X', 'PROVA PRESCIISTICA', null);
-- Una tessera con l'assicurazione rimasta da prima: il socio ha detto no, non si assicura lo stesso.
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code, preski_type) values
  ('aaaaaaaa-0000-0000-0000-000000000015', 'GIALLI', 'RIMASTA', now(), 'PROVA TESSERA ORDINARIA', 'GLLRMS80A01F205X', 'PROVA PRESCIISTICA');
do $$ begin
  assert not exists (select 1 from information_schema.columns
                      where table_schema = 'public' and table_name = 'members' and column_name = 'insurance'),
         'members.insurance c''è ancora: l''assicurazione la dice la voce della presciistica';
end $$;
set role authenticated;
do $$
declare
  presci constant uuid := 'aaaaaaaa-0000-0000-0000-000000000012';
  senza  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000013';
  niente constant uuid := 'aaaaaaaa-0000-0000-0000-000000000014';
  rimasta constant uuid := 'aaaaaaaa-0000-0000-0000-000000000015';
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);  -- admin, come la pagina Soci
  assert (select public.card_price(p) from public.prices p where p.name = 'PROVA PRESCIISTICA') = 70,
         'presciistica: la voce non comprende più l''assicurazione';
  assert (select public.preski_price(m) from public.members m where m.id = senza) = 90, 'presciistica Base: attesi 70 + 20 = 90';
  assert (select public.preski_price(m) from public.members m where m.id = presci) = 115, 'presciistica Sport: attesi 70 + 45 = 115';
  assert (select public.preski_price(m) from public.members m where m.id = niente) = 70, 'presciistica senza assicurazione: attesi 70';
  assert (select public.preski_label(m) from public.members m where m.id = senza) = 'PROVA PRESCIISTICA + ' || (select i.name from public.insurances i where i.code = 'BASE'),
         'presciistica Base: l''etichetta non dice l''assicurazione';
  assert (select public.preski_label(m) from public.members m where m.id = niente) = 'PROVA PRESCIISTICA - NO ASSICURAZIONE',
         'presciistica senza assicurazione: l''etichetta non lo dice';
  -- Nel Riepilogo la presciistica si conta per voce: l'assicurazione va con la tessera compresa.
  assert (select sum(count) from public.preski_counts where name = 'PROVA PRESCIISTICA') = 4,
         'conteggi: la presciistica è ancora divisa per assicurazione';
  assert (select public.card_holder(m) from public.members m where m.id = niente),
         'presciistica senza assicurazione: comprende la tessera, deve essere tesserato';
  begin
    update public.members set card_type = 'PROVA TESSERA ORDINARIA' where id = senza;
    raise exception 'ASSERZIONE: accettate tessera e assicurazione della presciistica insieme, doppione';
  exception when check_violation then null;
  end;
  begin
    update public.members set preski_type = null where id = senza;
    raise exception 'ASSERZIONE: assicurazione della presciistica rimasta senza presciistica';
  exception when check_violation then null;
  end;

  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert (select insurance from public.insurance_members() where id = presci) = 'SPORT',
         'presciistica Sport: conta ancora l''assicurazione della tessera';
  assert (select insurance from public.insurance_members() where id = senza) = 'BASE',
         'presciistica Base: il socio non è da assicurare';
  assert not exists (select 1 from public.insurance_members() where id in (niente, rimasta)),
         'presciistica senza assicurazione: il socio risulta da assicurare';
  begin
    perform public.insurance_send('BASE', 20, array[presci]);
    raise exception 'ASSERZIONE: presciistica Sport, mandato nella lista Base';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%Nessun socio%', 'errore inatteso: ' || sqlerrm;
  end;
  assert public.insurance_send('SPORT', 20, array[presci]) = 1, 'presciistica Sport: non è entrato nella lista Sport';
  assert public.insurance_send('BASE', 21, array[senza]) = 1, 'presciistica Base: non è entrato nella lista Base';
end $$;

-- Riepilogo (richiesta dell'11/11): la presciistica comprende la tessera ordinaria della sua
-- assicurazione (Base → con la Reale Mutua Neve, Sport → con la Reale Total Sport, nessuna →
-- solo tessera). Nel Riepilogo la presciistica conta solo la sua parte (voce meno la quota della
-- tessera), e la tessera compresa va fra le tessere col suo tipo e il suo prezzo (quota più
-- assicurazione). Il totale complessivo non cambia.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.prices (category, name, price, min_role, insurance) values
  ('TESSERA', 'PROVA CONTI NEVE', 90, 'utente', 'BASE'),
  ('TESSERA', 'PROVA CONTI SPORT', 90, 'utente', 'SPORT'),
  ('TESSERA', 'PROVA CONTI SOLA', 90, 'utente', null),
  ('TESSERA', 'PROVA CONTI SCONTATA', 40, 'utente', null),
  ('PRESCIISTICA', 'PROVA PRESCI CONTI', 200, 'utente', null);
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, preski_type, preski_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000050', 'CONTI', 'NEVE', now(), 'CNTNVE80A01F205X', 'PROVA PRESCI CONTI', 'BASE'),
  ('aaaaaaaa-0000-0000-0000-000000000051', 'CONTI', 'SPORT', now(), 'CNTSPR80A01F205X', 'PROVA PRESCI CONTI', 'SPORT'),
  ('aaaaaaaa-0000-0000-0000-000000000052', 'CONTI', 'SOLA', now(), 'CNTSLA80A01F205X', 'PROVA PRESCI CONTI', null);
set role authenticated;
do $$
declare
  neve  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000050';
  sport constant uuid := 'aaaaaaaa-0000-0000-0000-000000000051';
  sola  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000052';
  attesi numeric;
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);  -- admin, come il Riepilogo
  assert (select public.preski_card(m) from public.members m where m.id = neve) = 'PROVA CONTI NEVE',
         'presciistica Base: la tessera compresa non è l''ordinaria con la Base';
  assert (select public.preski_card(m) from public.members m where m.id = sport) = 'PROVA CONTI SPORT',
         'presciistica Sport: la tessera compresa non è l''ordinaria con la Sport';
  assert (select public.preski_card(m) from public.members m where m.id = sola) = 'PROVA CONTI SOLA',
         'presciistica senza assicurazione: la tessera compresa non è la solo tessera (la più cara, non la scontata)';

  -- Presciistica: solo la sua parte, 200 - 90 = 110, una riga per voce.
  assert (select count = 3 and price = 110 and total = 330 from public.preski_counts where name = 'PROVA PRESCI CONTI'),
         'conteggi: la presciistica comprende ancora la tessera';
  -- Tessere: la tessera compresa, col prezzo di quota più assicurazione.
  assert (select count from public.card_counts where name = 'PROVA CONTI SOLA')
       = (select count(*) from public.members m where m.enrolled_at is not null and public.preski_card(m) = 'PROVA CONTI SOLA'),
         'conteggi: chi ha la presciistica senza assicurazione non è fra le solo tessera';
  assert (select price from public.card_counts where name = 'PROVA CONTI SOLA') = 90,
         'conteggi: solo tessera della presciistica col prezzo sbagliato';
  assert (select price from public.card_counts where name = 'PROVA CONTI SPORT')
       = 90 + (select i.price from public.insurances i where i.code = 'SPORT'),
         'conteggi: tessera Sport della presciistica senza l''assicurazione';

  -- Il totale non cambia: tessere, agevolazioni e presciistica insieme fanno quello che pagano i soci.
  select coalesce(sum(public.preski_price(m)) filter (where m.preski_type is not null and upper(m.preski_type) <> 'NO'), 0)
       + coalesce(sum(public.card_price(c)) filter (where c.name is not null), 0)
       + coalesce(sum(public.card_price(f)) filter (where f.name is not null), 0)
    into attesi
    from public.members m
    left join public.prices c on c.category = 'TESSERA' and c.name = m.card_type and upper(m.card_type) <> 'NO'
          and not exists (select 1 from public.prices pp where pp.category = 'PRESCIISTICA' and pp.name = m.preski_type and not pp.course_only)
    left join public.prices f on f.category = 'FAMIGLIA' and f.name = m.family_discount
   where m.enrolled_at is not null;
  assert (select coalesce(sum(total), 0) from public.preski_counts) + (select coalesce(sum(total), 0) from public.card_counts) = attesi,
         'conteggi: spostando la tessera dalla presciistica alle tessere il totale è cambiato';
end $$;
reset role;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-000000000050', 'aaaaaaaa-0000-0000-0000-000000000051',
                                        'aaaaaaaa-0000-0000-0000-000000000052');
delete from public.prices where name in ('PROVA CONTI NEVE', 'PROVA CONTI SPORT', 'PROVA CONTI SOLA', 'PROVA CONTI SCONTATA',
                                         'PROVA PRESCI CONTI');
set role authenticated;

-- Agevolazioni famiglia: le sceglie il capofamiglia al posto della tessera e
-- coprono lui e i familiari a carico, con l'assicurazione della voce (quota +
-- persone × assicurazione). La presciistica comprende la tessera: chi ha solo
-- lei, con l'assicurazione scelta, è assicurato lo stesso. I tesserati (card_holder)
-- sono anche loro, e la tessera compresa nella presciistica non si conta.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.prices (category, name, price, min_role, insurance) values
  ('FAMIGLIA', 'PROVA 3 PERSONE CON ASSICURAZIONE', 50, 'utente', 'BASE'),
  ('FAMIGLIA', 'PROVA 3 PERSONE SPORT', 50, 'utente', 'SPORT'),
  ('FAMIGLIA', 'PROVA 4 PERSONE SENZA ASSICURAZIONE', 65, 'utente', null),
  ('PRESCIISTICA', 'PROVA PRESCIISTICA - FAMIGLIA', 50, 'utente', null);
update public.prices set course_only = true where name = 'PROVA PRESCIISTICA - FAMIGLIA';
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, preski_type, preski_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000022', 'ROSA', 'SOLAPRESCI', now(), 'RSOSLP80A01F205X', 'PROVA PRESCIISTICA', 'SPORT');
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, family_discount, preski_type) values
  ('aaaaaaaa-0000-0000-0000-000000000020', 'ROSA', 'CAPO', now(), 'RSOCPA80A01F205X', 'PROVA 3 PERSONE CON ASSICURAZIONE', null),
  ('aaaaaaaa-0000-0000-0000-000000000023', 'VIOLA', 'CAPO', now(), 'VLICPA80A01F205X', 'PROVA 4 PERSONE SENZA ASSICURAZIONE', null);
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, payer_id, preski_type) values
  ('aaaaaaaa-0000-0000-0000-000000000021', 'ROSA', 'FIGLIO', now(), 'RSOFGL80A01F205X',
   'aaaaaaaa-0000-0000-0000-000000000020', 'PROVA PRESCIISTICA - FAMIGLIA'),
  ('aaaaaaaa-0000-0000-0000-000000000024', 'VIOLA', 'FIGLIO', now(), 'VLIFGL80A01F205X',
   'aaaaaaaa-0000-0000-0000-000000000023', null);
-- Familiare con la sua tessera senza assicurazione (nucleo pieno): l'agevolazione non lo copre.
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, payer_id, card_type) values
  ('aaaaaaaa-0000-0000-0000-000000000025', 'ROSA', 'CONTESSERA', now(), 'RSOCNT80A01F205X',
   'aaaaaaaa-0000-0000-0000-000000000020', 'PROVA TESSERA PRESIDENTE');
set role authenticated;
do $$
declare
  capo    constant uuid := 'aaaaaaaa-0000-0000-0000-000000000020';
  figlio  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000021';
  sola    constant uuid := 'aaaaaaaa-0000-0000-0000-000000000022';
  capo2   constant uuid := 'aaaaaaaa-0000-0000-0000-000000000023';
  figlio2 constant uuid := 'aaaaaaaa-0000-0000-0000-000000000024';
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);  -- admin, come la pagina Soci
  assert (select people from public.prices where name = 'PROVA 4 PERSONE SENZA ASSICURAZIONE') = 4,
         'agevolazione: le persone non si leggono dal nome';
  assert (select public.card_price(p) from public.prices p where p.name = 'PROVA 3 PERSONE CON ASSICURAZIONE') = 110,
         'agevolazione Base: attesi 50 + 3 × 20 = 110';
  assert (select public.card_price(p) from public.prices p where p.name = 'PROVA 3 PERSONE SPORT') = 185,
         'agevolazione Sport: attesi 50 + 3 × 45 = 185';
  assert (select public.card_price(p) from public.prices p where p.name = 'PROVA 4 PERSONE SENZA ASSICURAZIONE') = 65,
         'agevolazione senza assicurazione: attesa la sola quota';
  begin
    update public.members set card_type = 'PROVA TESSERA ORDINARIA' where id = capo;
    raise exception 'ASSERZIONE: accettati tessera e agevolazione insieme';
  exception when check_violation then null;
  end;
  assert (select count(*) from public.members m where m.id in (capo, figlio, sola, capo2, figlio2) and public.card_holder(m)) = 5,
         'tesserati: chi è coperto senza tessera non conta';
  assert (select card_holders from public.admin_summary)
       = (select count(*) from public.members m where m.enrolled_at is not null and public.card_holder(m)),
         'riepilogo: i tesserati non contano chi è coperto senza tessera';
  assert (select count = 1 and price = 110 and total = 110 from public.card_counts where name = 'PROVA 3 PERSONE CON ASSICURAZIONE'),
         'conteggi: l''agevolazione manca o ha il prezzo sbagliato';
  assert not exists (select 1 from public.card_counts c
                      where c.name = 'PROVA TESSERA ORDINARIA'
                        and c.count <> (select count(*) from public.members m
                                         where m.enrolled_at is not null
                                           and ((m.card_type = 'PROVA TESSERA ORDINARIA'
                                                 and not exists (select 1 from public.prices pp
                                                                  where pp.category = 'PRESCIISTICA' and pp.name = m.preski_type
                                                                    and not pp.course_only))
                                                or public.preski_card(m) = 'PROVA TESSERA ORDINARIA'))),
         'conteggi: la tessera compresa nella presciistica è contata due volte o per niente';

  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert (select insurance from public.insurance_members() where id = capo) = 'BASE', 'capofamiglia con l''agevolazione: non è da assicurare';
  assert (select insurance from public.insurance_members() where id = figlio) = 'BASE', 'familiare coperto dall''agevolazione: non è da assicurare';
  assert (select insurance from public.insurance_members() where id = sola) = 'SPORT', 'presciistica senza tessera: non è da assicurare';
  assert not exists (select 1 from public.insurance_members() where id in (capo2, figlio2)),
         'agevolazione senza assicurazione: il nucleo è da assicurare';
  assert not exists (select 1 from public.insurance_members() where id = 'aaaaaaaa-0000-0000-0000-000000000025'),
         'familiare con la sua tessera senza assicurazione: assicurato dall''agevolazione del capofamiglia';
  assert public.insurance_send('BASE', 30, array[capo, figlio]) = 2, 'agevolazione: il nucleo non è entrato nella lista Base';
  assert public.insurance_send('SPORT', 30, array[sola]) = 1, 'presciistica senza tessera: non è entrato nella lista Sport';
end $$;

-- Senza assicurazione nel nucleo (dalla 3.13, 25/11/2026): un membro coperto da un'agevolazione «con
-- assicurazione» può essere segnato senza (members.no_insurance), il capofamiglia o un familiare. Per lui
-- member_insurance() è vuota e non entra fra i da assicurare; gli altri del nucleo restano assicurati. La
-- casella vale solo per la copertura dell'agevolazione: chi ha la sua tessera o la presciistica con
-- l'assicurazione scelta resta assicurato come sempre.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, family_discount, no_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000030', 'NERI', 'CAPO', now(), 'NRICPA80A01F205X', 'PROVA 3 PERSONE CON ASSICURAZIONE', true);
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, payer_id, no_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000031', 'NERI', 'FIGLIO', now(), 'NRIFGL80A01F205X', 'aaaaaaaa-0000-0000-0000-000000000030', false),
  ('aaaaaaaa-0000-0000-0000-000000000032', 'NERI', 'FIGLIA', now(), 'NRIFGA80A01F205X', 'aaaaaaaa-0000-0000-0000-000000000030', true);
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, card_type, no_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000033', 'NERI', 'TESSERATO', now(), 'NRITSS80A01F205X', 'PROVA TESSERA ORDINARIA', true);
set role authenticated;
do $$
declare
  capo    constant uuid := 'aaaaaaaa-0000-0000-0000-000000000030';
  figlio  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000031';
  figlia  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000032';
  tessera constant uuid := 'aaaaaaaa-0000-0000-0000-000000000033';
begin
  -- member_insurance() legge anche il capofamiglia: con l'admin, che vede tutti i soci come la pagina Soci.
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  assert (select public.member_insurance(m) from public.members m where id = capo) is null,
         'capofamiglia senza assicurazione: member_insurance non è vuota';
  assert (select public.member_insurance(m) from public.members m where id = figlia) is null,
         'familiare senza assicurazione: member_insurance non è vuota';
  assert (select public.member_insurance(m) from public.members m where id = figlio) = 'BASE',
         'il resto del nucleo deve restare assicurato con l''agevolazione';
  assert (select public.member_insurance(m) from public.members m where id = tessera) is not null,
         'la casella vale solo per l''agevolazione: chi ha la sua tessera resta assicurato';
  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert not exists (select 1 from public.insurance_members() where id in (capo, figlia)),
         'chi è senza assicurazione è ancora fra i da assicurare';
  assert (select insurance from public.insurance_members() where id = figlio) = 'BASE',
         'il familiare assicurato non è fra i da assicurare';
end $$;
-- Il nucleo di prova non resta: le prove della chiusura contano le agevolazioni della stagione.
reset role;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-000000000031', 'aaaaaaaa-0000-0000-0000-000000000032',
  'aaaaaaaa-0000-0000-0000-000000000033', 'aaaaaaaa-0000-0000-0000-000000000030');

-- Nucleo di 3 con 2 assicurati e 1 no (dalla 3.37, 21/12/2026: 90 € invece di 110 €). Il familiare segnato
-- senza assicurazione toglie dal totale del capofamiglia il prezzo dell'assicurazione dell'agevolazione; tolta
-- la spunta, data una tessera sua, uscito dal nucleo o cancellato, il prezzo torna. Il totale scritto a mano
-- non si tocca, e nemmeno quello di un capofamiglia fuori stagione (chiusura).
reset role;
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, family_discount, total) values
  ('aaaaaaaa-0000-0000-0000-000000000034', 'VERDI', 'CAPO', now(), 'VRDCPA80A01F205X', 'PROVA 3 PERSONE CON ASSICURAZIONE', 110),
  ('aaaaaaaa-0000-0000-0000-000000000037', 'VERDI', 'SENZA', now(), 'VRDSNZ80A01F205X', 'PROVA 4 PERSONE SENZA ASSICURAZIONE', 65);
insert into public.members (id, last_name, first_name, enrolled_at, tax_code, payer_id, no_insurance) values
  ('aaaaaaaa-0000-0000-0000-000000000035', 'VERDI', 'FIGLIO', now(), 'VRDFGL80A01F205X', 'aaaaaaaa-0000-0000-0000-000000000034', false),
  ('aaaaaaaa-0000-0000-0000-000000000036', 'VERDI', 'MOGLIE', now(), 'VRDMGL80A01F205X', 'aaaaaaaa-0000-0000-0000-000000000034', true);
set role authenticated;
do $$
declare
  capo   constant uuid := 'aaaaaaaa-0000-0000-0000-000000000034';
  moglie constant uuid := 'aaaaaaaa-0000-0000-0000-000000000036';
  senza  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000037';
  totale numeric;
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  select total into totale from public.members where id = capo;
  assert totale = 90, format('familiare inserito senza assicurazione: capofamiglia a %s invece di 90', totale);
  update public.members set no_insurance = false where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 110, format('tolta la spunta: capofamiglia a %s invece di 110', totale);
  update public.members set no_insurance = true where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 90, format('rimessa la spunta: capofamiglia a %s invece di 90', totale);
  update public.members set card_type = 'PROVA TESSERA ORDINARIA' where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 110, format('familiare con la sua tessera: capofamiglia a %s invece di 110', totale);
  update public.members set card_type = null, payer_id = null where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 110, format('familiare uscito dal nucleo: capofamiglia a %s invece di 110', totale);
  update public.members set payer_id = capo where id = moglie;
  update public.members set total_manual = true where id = capo;
  update public.members set no_insurance = false where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 90, format('totale a mano toccato: capofamiglia a %s invece di 90', totale);
  update public.members set total_manual = false, total = 110 where id = capo;
  update public.members set no_insurance = true where id = moglie;
  -- Chi ha la sua agevolazione è coperto da quella: il capofamiglia non perde niente.
  update public.members set family_discount = 'PROVA 3 PERSONE CON ASSICURAZIONE' where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 110, format('familiare con la sua agevolazione: capofamiglia a %s invece di 110', totale);
  update public.members set family_discount = null where id = moglie;
  select total into totale from public.members where id = capo;
  assert totale = 90, format('tolta la sua agevolazione: capofamiglia a %s invece di 90', totale);
  update public.members set no_insurance = false where id = moglie;
  update public.members set no_insurance = true where id = moglie;
  -- L'agevolazione senza assicurazione non ha niente da togliere.
  update public.members set payer_id = senza where id = 'aaaaaaaa-0000-0000-0000-000000000035';
  update public.members set no_insurance = true where id = 'aaaaaaaa-0000-0000-0000-000000000035';
  assert (select total from public.members where id = senza) = 65, 'agevolazione senza assicurazione: totale cambiato';
end $$;
reset role;
-- Cancellare un socio lo fa solo il database (nessuna policy di delete): il prezzo torna lo stesso.
do $$ begin perform set_config('test.uid', '', false); end $$;
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000036';
do $$ begin
  assert (select total from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000034') = 110,
         'familiare cancellato: il capofamiglia non ha ripreso il prezzo dell''assicurazione';
end $$;
-- Chiusura: capofamiglia e familiare azzerati nello stesso UPDATE, il capofamiglia resta a 0.
update public.members set payer_id = 'aaaaaaaa-0000-0000-0000-000000000034', no_insurance = true
 where id = 'aaaaaaaa-0000-0000-0000-000000000035';
update public.members set enrolled_at = null, total = 0, payer_id = null, no_insurance = false
 where id in ('aaaaaaaa-0000-0000-0000-000000000034', 'aaaaaaaa-0000-0000-0000-000000000035');
do $$ begin
  assert (select total from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000034') = 0,
         'chiusura: il capofamiglia azzerato ha ripreso il prezzo dell''assicurazione';
end $$;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-000000000035', 'aaaaaaaa-0000-0000-0000-000000000034',
  'aaaaaaaa-0000-0000-0000-000000000037');

-- La ricerca dell'assicurazione si ferma a 20 risultati.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (last_name, first_name, enrolled_at, card_type)
select 'MOLTI', 'NOME' || chr(64 + i), now(), 'PROVA TESSERA ORDINARIA' from generate_series(1, 25) i;
set role authenticated;
do $$ begin
  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert (select count(*) from public.insurance_search('molti')) = 20, 'la ricerca non si ferma a 20 risultati';
end $$;

-- Assicurazione e importi da saldare (dall'11/11/2026): chi ha un saldo da versare resta da
-- assicurare e la pagina lo segna in rosso (debt). Chi assicurare lo sceglie la pagina, socio per
-- socio, senza salvarlo: l'esclusione fino al saldo (insurance_hold, set_insurance_hold) non c'è
-- più. Il debito è quello del nucleo familiare, come in Pagamenti: il familiare a carico segue il
-- capofamiglia; chi è a credito o in pari non è a debito.
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code, total, paid) values
  ('aaaaaaaa-0000-0000-0000-000000000040', 'NERI', 'CAPODEBITO', now(), 'PROVA TESSERA ORDINARIA', 'NRECPD80A01F205X', 100, 40),
  ('aaaaaaaa-0000-0000-0000-000000000042', 'BLU', 'CREDITO', now(), 'PROVA TESSERA ORDINARIA', 'BLECRD80A01F205X', 35, 50),
  ('aaaaaaaa-0000-0000-0000-000000000043', 'BLU', 'PARI', now(), 'PROVA TESSERA ORDINARIA', 'BLEPRA80A01F205X', 35, 35);
insert into public.members (id, last_name, first_name, enrolled_at, card_type, tax_code, total, paid, payer_id) values
  ('aaaaaaaa-0000-0000-0000-000000000041', 'NERI', 'FIGLIODEBITO', now(), 'PROVA TESSERA ORDINARIA', 'NREFGL80A01F205X', 35, 0,
   'aaaaaaaa-0000-0000-0000-000000000040');
set role authenticated;
do $$
declare
  capo    constant uuid := 'aaaaaaaa-0000-0000-0000-000000000040';
  figlio  constant uuid := 'aaaaaaaa-0000-0000-0000-000000000041';
  credito constant uuid := 'aaaaaaaa-0000-0000-0000-000000000042';
  pari    constant uuid := 'aaaaaaaa-0000-0000-0000-000000000043';
begin
  assert not exists (select 1 from information_schema.columns
                      where table_schema = 'public' and table_name = 'members' and column_name = 'insurance_hold'),
         'members.insurance_hold c''è ancora: chi assicurare lo sceglie la pagina';
  assert to_regprocedure('public.set_insurance_hold(uuid, boolean)') is null,
         'set_insurance_hold() c''è ancora: chi assicurare lo sceglie la pagina';

  perform set_config('test.uid', '66666666-6666-6666-6666-666666666666', false);
  assert (select debt from public.insurance_members() where id = capo) = 95,
         'debito del capofamiglia sbagliato: atteso il saldo del nucleo, 60 + 35 = 95';
  assert (select debt from public.insurance_members() where id = figlio) = 95,
         'il familiare a carico non segue il debito del nucleo del capofamiglia';
  assert (select debt from public.insurance_members() where id = credito) = 0, 'chi è a credito risulta a debito';
  assert (select debt from public.insurance_members() where id = pari) = 0, 'chi è in pari risulta a debito';

  -- Dal 26/11/2026 (3.15.1) anche il nucleo e quanto ha versato sul totale, come in Pagamenti: la
  -- pagina distingue chi ha dato un acconto da chi non ha versato nulla e raggruppa i nuclei.
  assert (select household_id from public.insurance_members() where id = figlio) = capo,
         'il familiare a carico non porta il nucleo del capofamiglia';
  assert (select household_id from public.insurance_members() where id = credito) = credito,
         'chi paga per sé non è il nucleo di se stesso';
  assert (select (household_paid, household_total) from public.insurance_members() where id = figlio)
         = (40::numeric, 135::numeric),
         'versato e totale del nucleo diversi da Pagamenti: attesi 40 su 100 + 35 = 135';
  assert (select (household_paid, household_total) from public.insurance_members() where id = credito)
         = (50::numeric, 35::numeric),
         'versato e totale di chi paga per sé diversi da Pagamenti';

  -- La casella «Assicura» si salva nel database (dalla 3.15.2): chi apre la pagina dopo la ritrova.
  -- null = la regola della pagina (accesa tranne per chi non ha versato nulla).
  assert (select insurance_choice from public.insurance_members() where id = figlio) is null,
         'senza scelta la casella non segue la regola della pagina';
  assert public.set_insurance_choice(array[figlio, credito], false) = 2, 'la scelta non si salva per i due soci';
  assert (select insurance_choice from public.insurance_members() where id = figlio) = false,
         'la scelta salvata non torna nella lista';
  assert public.set_insurance_choice(array[credito], null) = 1, 'la scelta non torna alla regola';
  assert (select insurance_choice from public.insurance_members() where id = credito) is null,
         'tornata alla regola la scelta resta salvata';

  -- Si manda chi è nel file scelto dalla pagina, anche se è a debito; gli altri restano da assicurare.
  assert public.insurance_send_all(array['BASE'], array[40], array[capo, pari]) = 2,
         'la lista con i soli soci scelti non parte';
  assert exists (select 1 from public.insurance_members() where id = figlio)
     and exists (select 1 from public.insurance_members() where id = credito),
         'un socio non scelto è stato assicurato lo stesso';
end $$;

-- Più abbonamenti per socio.
do $$
declare
  anna constant uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
  i int;
begin
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

  -- add_pass: ripetibile, e il prezzo finisce nel totale (e nell'acconto se pagato).
  perform public.add_pass(anna, 'Prova 5 viaggi DOMENICA', true, 'cccccccc-0000-0000-0000-000000000001');
  perform public.add_pass(anna, 'Prova 5 viaggi DOMENICA', true, 'cccccccc-0000-0000-0000-000000000001');
  assert (select count(*) from public.member_passes where member_id = anna) = 1, 'add_pass ripetuto ha venduto due abbonamenti';
  assert (select total from public.members where id = anna) = 135, 'add_pass non ha sommato il prezzo al totale';
  assert (select paid from public.members where id = anna) = 100, 'add_pass pagato non ha sommato l''acconto';

  perform public.add_pass(anna, 'Prova 5 viaggi JOLLY', false, 'cccccccc-0000-0000-0000-000000000002');
  assert (select total from public.members where id = anna) = 235, 'secondo abbonamento non sommato';
  assert (select paid from public.members where id = anna) = 100, 'abbonamento da pagare finito nell''acconto';
  assert (select pass_type from public.members where id = anna) = 'Prova 5 viaggi DOMENICA + Prova 5 viaggi JOLLY',
         'riassunto pass_type sbagliato';
  assert (select trips_total from public.trip_passes where member_id = anna) = 10, 'le gite di due abbonamenti non si sommano';
  assert (select passes from public.trip_passes where member_id = anna) = 2, 'trip_passes non conta gli abbonamenti';

  -- Ordine di scelta: il giorno scelto, poi JOLLY, poi il più vecchio.
  perform public.use_trip(anna, 'dddddddd-0000-0000-0000-000000000001', 'DOMENICA');
  assert (select trips_used from public.pass_status where member_id = anna and pass_type = 'Prova 5 viaggi DOMENICA') = 1,
         'la gita di domenica non è stata scalata dall''abbonamento della domenica';
  perform public.use_trip(anna, 'dddddddd-0000-0000-0000-000000000002', 'SABATO');
  assert (select trips_used from public.pass_status where member_id = anna and pass_type = 'Prova 5 viaggi JOLLY') = 1,
         'senza abbonamento del sabato la gita non è stata scalata dal jolly';
  perform public.use_trip(anna, 'dddddddd-0000-0000-0000-000000000002', 'SABATO');
  assert (select count(*) from public.trip_uses where member_id = anna) = 2, 'un ritentativo ha scalato una seconda gita';

  -- Chiamata della versione precedente (senza giorno): il più vecchio.
  perform public.use_trip(anna, 'dddddddd-0000-0000-0000-000000000003');
  assert (select trips_used from public.pass_status where member_id = anna and pass_type = 'Prova 5 viaggi DOMENICA') = 2,
         'senza giorno la gita non è stata scalata dall''abbonamento più vecchio';

  -- Finiti tutti e due, si rifiuta.
  for i in 1..7 loop
    perform public.use_trip(anna, gen_random_uuid(), 'DOMENICA');
  end loop;
  assert (select trips_left from public.trip_passes where member_id = anna) = 0, 'residuo sbagliato dopo dieci gite';
  begin
    perform public.use_trip(anna, gen_random_uuid(), 'DOMENICA');
    raise exception 'ASSERZIONE: scalata una gita da abbonamenti esauriti';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like 'Abbonamento esaurito%', 'errore inatteso: ' || sqlerrm;
  end;

  begin
    perform public.use_trip('aaaaaaaa-0000-0000-0000-000000000002', gen_random_uuid(), null);
    raise exception 'ASSERZIONE: scalata una gita a chi non ha abbonamenti';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like 'Questo socio non ha un abbonamento%', 'errore inatteso: ' || sqlerrm;
  end;

  -- Un abbonamento con gite non si toglie; uno senza sì, e il riassunto segue.
  -- Toglierli e rimetterli è del form Soci (permesso soci).
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  begin
    delete from public.member_passes where member_id = anna and pass_type = 'Prova 5 viaggi JOLLY';
    raise exception 'ASSERZIONE: tolto un abbonamento con gite già fatte';
  exception when foreign_key_violation then null;
  end;
  insert into public.member_passes (member_id, pass_type) values (anna, 'Prova 5 viaggi DOMENICA');
  assert (select pass_type from public.members where id = anna) = 'Prova 5 viaggi DOMENICA ×2 + Prova 5 viaggi JOLLY',
         'riassunto pass_type sbagliato con due abbonamenti uguali';
  delete from public.member_passes
   where id = (select pass_id from public.pass_status
                where member_id = anna and trips_used = 0);
  assert (select count(*) from public.member_passes where member_id = anna) = 2, 'abbonamento senza gite non tolto';

  assert (select count from public.pass_counts where name = 'Prova 5 viaggi DOMENICA') = 1, 'Riepilogo: abbonamenti venduti sbagliati';

  -- Chi non ha un ruolo non vede e non vende abbonamenti.
  perform set_config('test.uid', '55555555-5555-5555-5555-555555555555', false);
  assert (select count(*) from public.member_passes) = 0, 'senza ruolo vede gli abbonamenti';
  begin
    perform public.add_pass(anna, 'Prova 5 viaggi JOLLY', false, gen_random_uuid());
    raise exception 'ASSERZIONE: senza ruolo ha venduto un abbonamento';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
end $$;

-- Togliere dalla stagione un socio tesserato per sbaglio: solo il superadmin,
-- e non se paga per dei familiari o ha gite segnate.
do $$
declare
  luca constant uuid := 'aaaaaaaa-0000-0000-0000-000000000002';
  elio constant uuid := 'aaaaaaaa-0000-0000-0000-000000000003';
  chi  text;
  gita uuid;
begin
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
  perform public.add_pass(luca, 'Prova 5 viaggi JOLLY', true, gen_random_uuid());
  perform public.use_trip(luca, 'eeeeeeee-0000-0000-0000-000000000001', 'JOLLY');
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  update public.members set payer_id = luca where id = elio;

  foreach chi in array array['11111111-1111-1111-1111-111111111111',     -- gite
                             '33333333-3333-3333-3333-333333333333',     -- tesoriere
                             '44444444-4444-4444-4444-444444444444'] loop -- admin
    perform set_config('test.uid', chi, false);
    begin
      perform public.remove_from_season(luca);
      raise exception 'ASSERZIONE: un non superadmin ha tolto un socio dalla stagione';
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
      assert sqlerrm like 'Solo il superadmin%', 'errore inatteso: ' || sqlerrm;
    end;
  end loop;

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  begin
    perform public.remove_from_season(luca);
    raise exception 'ASSERZIONE: tolto un capofamiglia con familiari a carico';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%paga per dei familiari%', 'errore inatteso: ' || sqlerrm;
  end;

  update public.members set payer_id = null where id = elio;
  begin
    perform public.remove_from_season(luca);
    raise exception 'ASSERZIONE: tolto un socio con gite segnate';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%gite segnate%', 'errore inatteso: ' || sqlerrm;
  end;

  select id into gita from public.trip_uses where client_id = 'eeeeeeee-0000-0000-0000-000000000001';
  perform public.cancel_trip(gita);
  perform public.remove_from_season(luca);

  assert (select enrolled_at from public.members where id = luca) is null, 'il socio è ancora iscritto';
  assert (select card_type is null and card_number is null and total = 0 and paid = 0 and pass_type is null
            from public.members where id = luca), 'dati di stagione non azzerati';
  assert (select last_name from public.members where id = luca) = 'VERDI', 'l''anagrafica è stata toccata';
  assert (select tax_code from public.members where id = luca) = 'VRDLCU90A01F205Z', 'il codice fiscale è stato toccato';
  assert (select count(*) from public.member_passes where member_id = luca) = 0, 'abbonamenti rimasti';
  assert (select count(*) from public.insurance_search('verdi') where id = luca) = 0, 'ancora fra i tesserati della stagione';

  begin
    perform public.remove_from_season(luca);
    raise exception 'ASSERZIONE: tolto due volte';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%non è iscritto%', 'errore inatteso: ' || sqlerrm;
  end;
end $$;

-- Il giorno del corso: solo sabato o domenica. La chiusura qui sotto lo azzera.
do $$
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);  -- admin
  update public.members set course_type = 'CORSO SCI ADULTI', course_day = 'SABATO'
   where id = 'aaaaaaaa-0000-0000-0000-000000000001';
  assert found, 'giorno del corso: l''admin non riesce a scriverlo';
  begin
    update public.members set course_day = 'LUNEDI' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
    raise exception 'ASSERZIONE: giorno del corso fuori elenco accettato';
  exception when check_violation then null;
  end;
end $$;

-- Riepilogo per sci club (dalla 3.12.2): club_counts divide ogni tabella fra Don Bosco (club vuoto) e i club affiliati,
-- con numero, prezzo e totale. Sommati, i gruppi devono dare esattamente le viste del Riepilogo di prima.
do $$
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  -- Un socio iscritto con la tessera passa al club di prova: il socio della matrice qui non è più iscritto.
  update public.members set club_id = (select id from public.affiliated_clubs where name = 'PROVA SCI CLUB MONCALVO')
   where id = (select id from public.members
                where enrolled_at is not null and card_type is not null and upper(card_type) <> 'NO' and club_id is null
                order by id limit 1);
  assert found, 'club_counts: nessun socio iscritto con la tessera da dare al club di prova';
  assert exists (select 1 from public.club_counts where club is null and section = 'TESSERE'),
         'club_counts: manca il gruppo Don Bosco (soci senza club)';
  assert exists (select 1 from public.club_counts where club = 'PROVA SCI CLUB MONCALVO' and section = 'TESSERE' and price is not null),
         'club_counts: manca la tessera del socio di prova del club, col prezzo';
  assert (select sum(count) from public.club_counts where section = 'TESSERE') = (select sum(count) from public.card_counts)
     and (select sum(total) from public.club_counts where section = 'TESSERE') = (select sum(total) from public.card_counts),
         'club_counts: le tessere dei gruppi non danno quelle di card_counts';
  assert (select coalesce(sum(count), 0) from public.club_counts where section = 'PRESCIISTICA') = (select coalesce(sum(count), 0) from public.preski_counts)
     and (select coalesce(sum(total), 0) from public.club_counts where section = 'PRESCIISTICA') = (select coalesce(sum(total), 0) from public.preski_counts),
         'club_counts: la presciistica dei gruppi non dà quella di preski_counts';
  assert (select coalesce(sum(count), 0) from public.club_counts where section = 'ABBONAMENTI') = (select coalesce(sum(count), 0) from public.pass_counts),
         'club_counts: gli abbonamenti dei gruppi non danno quelli di pass_counts';
  assert (select coalesce(sum(count), 0) from public.club_counts where section = 'CORSI') = (select coalesce(sum(count), 0) from public.course_counts),
         'club_counts: i corsi dei gruppi non danno quelli di course_counts';
  -- Gli incassi per gruppo (club_totals): sommati, quelli di season_totals.
  assert exists (select 1 from public.club_totals where club is null)
     and exists (select 1 from public.club_totals where club = 'PROVA SCI CLUB MONCALVO'),
         'club_totals: mancano Don Bosco o il club di prova';
  assert (select sum(members) from public.club_totals) = (select total_members from public.season_totals)
     and (select sum(total_due) from public.club_totals) = (select total_due from public.season_totals)
     and (select sum(total_collected) from public.club_totals) = (select total_collected from public.season_totals)
     and (select sum(outstanding) from public.club_totals) = (select outstanding from public.season_totals),
         'club_totals: gli incassi dei gruppi non danno quelli di season_totals';
end $$;

-- Uno sci club affiliato (dalla 3.12): la chiusura archivia quanti ne sono arrivati, e il club resta sulla
-- persona per la stagione dopo.
do $$
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  insert into public.affiliated_clubs (name) values ('PROVA CLUB CHIUSURA');
  update public.members set club_id = (select id from public.affiliated_clubs where name = 'PROVA CLUB CHIUSURA')
   where id = 'aaaaaaaa-0000-0000-0000-000000000001';
  assert found, 'sci club di provenienza: il superadmin non riesce a scriverlo';
end $$;

-- La chiusura conta gli abbonamenti venduti e li toglie dalla stagione nuova.
do $$
declare chiusa timestamptz;
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  select season_closed into chiusa from public.close_season('CHIUDI STAGIONE');
  assert (select count from public.season_breakdown
           where season = chiusa and category = 'PASS' and label = 'Prova 5 viaggi DOMENICA') = 1,
         'chiusura: abbonamenti della domenica contati male';
  assert (select count from public.season_breakdown
           where season = chiusa and category = 'PASS' and label = 'Prova 5 viaggi JOLLY') = 1,
         'chiusura: abbonamenti jolly contati male';
  assert (select pass_type from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') is null,
         'chiusura: riassunto abbonamento non azzerato';
  assert (select course_day from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') is null,
         'chiusura: giorno del corso non azzerato';
  assert (select insurance_list_id from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') is null,
         'chiusura: assicurazione non azzerata';
  -- Come il Riepilogo: la presciistica per voce, la tessera compresa fra le tessere.
  -- Cinque soci con la PROVA PRESCIISTICA: i quattro GIALLI e ROSA SOLAPRESCI (agevolazioni).
  assert (select sum(count) from public.season_breakdown
           where season = chiusa and category = 'PRESKI' and label = 'PROVA PRESCIISTICA') = 5,
         format('chiusura: presciistica ancora divisa per assicurazione (%s)',
                (select string_agg(label || ':' || count, ', ') from public.season_breakdown
                  where season = chiusa and category = 'PRESKI'));
  assert not exists (select 1 from public.season_breakdown
                      where season = chiusa and category = 'PRESKI'
                        and (label like '% + %' or label like '% - NO ASSICURAZIONE')),
         'chiusura: presciistica ancora con l''assicurazione nell''etichetta';
  assert (select total from public.season_breakdown
           where season = chiusa and category = 'CARD' and label = 'PROVA 3 PERSONE CON ASSICURAZIONE') = 110,
         'chiusura: agevolazione famiglia non contata';
  assert not (select total_manual from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000009'),
         'chiusura: totale a mano non azzerato';
  assert (select count from public.season_breakdown
           where season = chiusa and category = 'CLUB' and label = 'PROVA CLUB CHIUSURA') = 1,
         'chiusura: i soci arrivati dallo sci club affiliato non sono archiviati';
  assert (select club_id from public.members where id = 'aaaaaaaa-0000-0000-0000-000000000001') is not null,
         'chiusura: lo sci club di provenienza è stato azzerato';
  assert (select count(*) from public.trip_passes) = 0, 'chiusura: abbonamenti vecchi ancora nella stagione nuova';
  assert (select count(*) from public.member_passes) > 0, 'chiusura: gli abbonamenti venduti sono stati cancellati';
end $$;

reset role;

-- Ricerca soci (dalla 3.12.1): «rossi» cerca dentro cognome, nome, codice fiscale e chiave del nome
-- (ilike '%rossi%'), che un indice btree non aiuta. Gli indici trigram (pg_trgm, GIN) sì: devono esserci e,
-- senza scansioni sequenziali né per indice ordinato, la ricerca deve passare da loro.
do $$
declare
  riga record;
  piano text := '';
begin
  assert (select count(*) from pg_indexes
           where schemaname = 'public' and tablename = 'members' and indexdef ilike '%gin_trgm_ops%') = 4,
         'ricerca soci: mancano gli indici trigram su cognome, nome, codice fiscale e chiave del nome';
  perform set_config('enable_seqscan', 'off', true);
  perform set_config('enable_indexscan', 'off', true);
  for riga in execute $q$explain select id from public.members
      where last_name ilike '%ross%' or first_name ilike '%ross%' or tax_code ilike '%ross%' or name_key like '%ROSS%'$q$ loop
    piano := piano || riga."QUERY PLAN" || E'\n';
  end loop;
  assert piano like '%members_last_name_trgm%' and piano like '%members_tax_code_trgm%',
         'ricerca soci: il piano non usa gli indici trigram: ' || piano;
end $$;

delete from public.season_breakdown;
delete from public.season_history;
SQL

# ---------------------------------------------------------------------------
# Permessi scelti dal superadmin (role_grants, dalla 2.6). Il seme è la
# matrice di prima (la matrice grande in cima lo prova riga per riga); qui:
# chi può cambiarli, cosa non si può dare, che cambiarli cambi davvero la RLS,
# il registro, e che riapplicare lo schema non rimetta i permessi tolti.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
-- test_prova è stata tolta sopra: serve di nuovo (stessa definizione).
create or replace function public.test_prova(chi uuid, tipo text, comando text)
returns boolean
language plpgsql
as $$
declare
  n bigint;
  esito boolean := false;
begin
  perform set_config('test.uid', coalesce(chi::text, ''), true);
  begin
    if tipo = 'leggi' then
      execute format('select count(*) from (%s) x', comando) into n;
    else
      execute comando;
      get diagnostics n = row_count;
    end if;
    esito := n > 0;
    raise exception 'ANNULLA';
  exception when others then
    if sqlerrm <> 'ANNULLA' then esito := false; end if;
  end;
  return esito;
end;
$$;
set role authenticated;
do $$
declare
  r       text;
  chi     uuid;
  sbagli  text;
  super   constant uuid := '22222222-2222-2222-2222-222222222222';
  gite    constant uuid := '11111111-1111-1111-1111-111111111111';
  iscrivi constant text := 'insert into public.members (last_name, first_name) values (''PROVA'', ''GRANT'')';
begin
  foreach r in array array['admin', 'tesoriere', 'assicurazione', 'gite', 'social'] loop
    assert public.role_permissions(r) = public.default_role_permissions(r), 'seme diverso dalla matrice di partenza: ' || r;
  end loop;

  -- La tabella non si legge né si scrive direttamente, neanche dal superadmin.
  perform set_config('test.uid', super::text, false);
  assert (select count(*) from public.role_grants) = 0, 'role_grants si legge senza passare dalle funzioni';
  begin
    insert into public.role_grants values ('gite', 'soci');
    raise exception 'ASSERZIONE: role_grants scritta direttamente';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;

  -- Solo il superadmin, e non mentre guarda il sito come un altro ruolo.
  foreach chi in array array['44444444-4444-4444-4444-444444444444', '33333333-3333-3333-3333-333333333333',
                             gite::text, '55555555-5555-5555-5555-555555555555']::uuid[] loop
    perform set_config('test.uid', chi::text, false);
    begin
      perform public.set_role_grants('{"gite": ["gite", "soci"]}');
      raise exception 'ASSERZIONE: % ha cambiato i permessi', chi;
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
    begin
      perform 1 from public.role_grants_matrix();
      raise exception 'ASSERZIONE: % legge la matrice dei permessi', chi;
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
    assert (select count(*) from public.role_grant_history()) = 0, 'il registro dei permessi si legge senza essere superadmin';
  end loop;
  perform set_config('test.uid', super::text, false);
  perform public.set_view_as('admin');
  begin
    perform public.set_role_grants('{"gite": ["gite", "soci"]}');
    raise exception 'ASSERZIONE: in vedi come admin si cambiano i permessi';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  perform public.set_view_as(null);

  -- Valori che non passano. L'ultimo mischia un ruolo buono e uno sbagliato:
  -- tutto o niente, l'admin non deve cambiare.
  foreach sbagli in array array['{"gite": ["gestione"]}', '{"superadmin": []}', '{"gite": ["capo"]}',
                                '{"gite": "soci"}', '[]', '{"admin": ["soci"], "gite": ["gestione"]}'] loop
    begin
      perform public.set_role_grants(sbagli::jsonb);
      raise exception 'ASSERZIONE: accettato %', sbagli;
    exception when others then
      if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    end;
  end loop;
  assert public.role_permissions('admin') = public.default_role_permissions('admin'), 'una matrice rifiutata ha cambiato l''admin';
  assert (select count(*) from public.role_grant_history()) = 0, 'una matrice rifiutata è finita nel registro';
  assert public.role_permissions('superadmin') @> array['gestione'], 'il superadmin ha perso gestione';

  -- Dare "soci" al ruolo gite apre davvero l'iscrizione nel database.
  assert not public.test_prova(gite, 'scrivi', iscrivi), 'gite iscrive un socio senza il permesso soci';
  perform set_config('test.uid', super::text, false);
  perform public.set_role_grants('{"gite": ["cerca", "gite", "stampe", "soci"], "social": ["social"]}');
  assert public.test_prova(gite, 'scrivi', iscrivi), 'gite con il permesso soci non iscrive';
  perform set_config('test.uid', gite::text, false);
  assert (select permissions from public.my_access()) = array['soci', 'cerca', 'gite', 'stampe'], 'my_access: permessi nuovi di gite sbagliati';

  -- Registro: solo il ruolo cambiato (social era già così), con chi e cosa.
  perform set_config('test.uid', super::text, false);
  assert (select count(*) from public.role_grant_history()) = 1, 'registro: righe sbagliate dopo il primo salvataggio';
  assert (select h.role = 'gite' and h.added = array['soci'] and h.removed = '{}' and h.changed_by = 'super@test'
            from public.role_grant_history() h), 'registro: riga sbagliata';

  -- Togliere richiude. Al ruolo gite resta solo "gite": riapplicare lo schema
  -- (sotto) non deve ridargli cerca e stampe.
  perform public.set_role_grants('{"gite": ["gite"], "admin": ["soci", "pagamenti", "riepilogo"]}');
  assert not public.test_prova(gite, 'scrivi', iscrivi), 'tolto soci, gite iscrive ancora';
  perform set_config('test.uid', super::text, false);
  assert (select count(*) from public.role_grant_history()) = 3, 'registro: righe sbagliate dopo il secondo salvataggio';
  assert (select array_agg(h.role order by h.role) from public.role_grants_matrix() h) =
         array['admin', 'assicurazione', 'gite', 'social', 'tesoriere'], 'matrice: ruoli sbagliati';
end $$;
SQL

# Riapplicare lo schema non rimette i permessi tolti dal superadmin.
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'SQL'
do $$ begin
  assert public.role_permissions('admin') = array['soci', 'pagamenti', 'riepilogo'],
         'riapplicare lo schema ha cambiato i permessi scelti dal superadmin';
  assert public.role_permissions('gite') = array['gite'],
         'riapplicare lo schema ha ridato cerca e stampe al ruolo gite';
end $$;
-- "Ripristina" della pagina: rimanda i permessi di partenza.
set role authenticated;
do $$
declare r text;
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  perform public.set_role_grants((select jsonb_object_agg(m.role, to_jsonb(m.defaults)) from public.role_grants_matrix() m));
  foreach r in array array['admin', 'tesoriere', 'assicurazione', 'gite', 'social'] loop
    assert public.role_permissions(r) = public.default_role_permissions(r), 'ripristino non riuscito: ' || r;
  end loop;
end $$;
reset role;
drop function public.test_prova(uuid, text, text);
SQL

# ---------------------------------------------------------------------------
# 2.6: doppioni (name_key, doppio inserimento) ed eliminazione dei soci.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
-- Vero se il comando fallisce con un messaggio che contiene `atteso`.
create or replace function public.test_rifiuta(comando text, atteso text)
returns boolean language plpgsql as $$
begin
  execute comando;
  return false;
exception when others then
  if position(atteso in sqlerrm) = 0 then raise notice 'messaggio inatteso: %', sqlerrm; end if;
  return position(atteso in sqlerrm) > 0;
end $$;

-- Schede di prova, scritte dal superuser come farebbe l'archivio.
insert into public.members (id, last_name, first_name, birth_date, paid, enrolled_at, created_at) values
  ('dddddddd-0000-0000-0000-000000000001', 'D''ANGELO', 'MARIA', '1970-01-01', 0, null, '2000-01-01'),
  ('dddddddd-0000-0000-0000-000000000002', 'PAGATO',    'PIERO', null, 30, now(), now()),
  ('dddddddd-0000-0000-0000-000000000003', 'CAPO',      'FAMIGLIA', null, 0, now(), now()),
  ('dddddddd-0000-0000-0000-000000000004', 'FIGLIO',    'FAMIGLIA', null, 0, now(), now()),
  ('dddddddd-0000-0000-0000-000000000005', 'GITANTE',   'GINO', null, 0, now(), now()),
  ('dddddddd-0000-0000-0000-000000000006', 'ASSICURATO','ALDO', null, 0, now(), now()),
  ('dddddddd-0000-0000-0000-000000000007', 'DOPPIONE',  'DINO', '1980-05-05', 0, null, '2000-01-01');
update public.members set payer_id = 'dddddddd-0000-0000-0000-000000000003' where id = 'dddddddd-0000-0000-0000-000000000004';
insert into public.trip_uses (member_id) values ('dddddddd-0000-0000-0000-000000000005');
insert into public.insurance_lists (id, kind, number) values ('eeeeeeee-0000-0000-0000-000000000001', 'BASE', 900);
update public.members set insurance_list_id = 'eeeeeeee-0000-0000-0000-000000000001' where id = 'dddddddd-0000-0000-0000-000000000006';
-- Il doppione d'archivio ha un abbonamento e una modifica degli importi: se
-- ne vanno con lui e devono tornare con il ripristino.
insert into public.member_passes (member_id, pass_type) values ('dddddddd-0000-0000-0000-000000000007', 'PROVA 10 VIAGGI SABATO');
insert into public.member_amount_changes (member_id, old_total, new_total, old_paid, new_paid, reason)
values ('dddddddd-0000-0000-0000-000000000007', 0, 10, 0, 0, 'prova');

do $$ begin
  assert (select name_key from public.members where id = 'dddddddd-0000-0000-0000-000000000001') = 'DANGELO MARIA',
         'name_key: l''apostrofo non è stato tolto';
  assert public.norm_name('  d''Àngelo ') = 'DANGELO', 'norm_name: accenti, spazi o minuscole';
end $$;

set role authenticated;
do $$ begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);  -- admin

  -- Ricerca: "DANGELO" trova D'ANGELO.
  assert exists (select 1 from public.members where name_key like '%DANGELO%'), 'ricerca: DANGELO non trova D''ANGELO';

  -- Due inserimenti della stessa persona a pochi minuti: il secondo si ferma.
  insert into public.members (last_name, first_name, birth_date) values ('PROVA', 'DOPPIA', '2001-02-03');
  assert public.test_rifiuta($q$insert into public.members (last_name, first_name, birth_date) values ('Prova', 'Doppia', '2001-02-03')$q$,
         'appena inserito'), 'doppio inserimento: il secondo è passato';
  -- Un omonimo con un'altra data di nascita passa.
  insert into public.members (last_name, first_name, birth_date) values ('PROVA', 'DOPPIA', '1950-01-01');
  -- Due omonimi senza data di nascita: il secondo si ferma, e il messaggio dice come
  -- inserirlo se è davvero un'altra persona (la data di nascita), non solo «cercalo».
  insert into public.members (last_name, first_name) values ('PROVA', 'OMONIMO');
  assert public.test_rifiuta($q$insert into public.members (last_name, first_name) values ('PROVA', 'OMONIMO')$q$,
         'data di nascita'), 'omonimo senza data: il messaggio non dice di scrivere la data di nascita';

  -- I rifiuti, uno per motivo.
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-000000000002')$q$, 'ha versato'),
         'elimina: passato un socio che ha pagato';
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-000000000003')$q$, 'paga per dei familiari'),
         'elimina: passato un capofamiglia';
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-000000000005')$q$, 'gite segnate'),
         'elimina: passato un socio con gite';
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-000000000006')$q$, 'assicurazione'),
         'elimina: passato un socio già assicurato';
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-00000000ffff')$q$, 'non trovato'),
         'elimina: un socio che non c''è';

  -- Chi non ha il permesso soci non elimina, nemmeno un doppione.
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);  -- gite
  assert public.test_rifiuta($q$select public.delete_member('dddddddd-0000-0000-0000-000000000007')$q$, 'permesso'),
         'elimina: il ruolo gite ha eliminato un socio';

  -- Il doppione d'archivio si elimina; il familiare a carico anche (paga un altro).
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);
  perform public.delete_member('dddddddd-0000-0000-0000-000000000007');
  perform public.delete_member('dddddddd-0000-0000-0000-000000000004');
  assert not exists (select 1 from public.members where id in ('dddddddd-0000-0000-0000-000000000007',
                                                              'dddddddd-0000-0000-0000-000000000004')),
         'elimina: le schede sono ancora lì';
  -- member_deletions non si legge dalle pagine, e restore_member non si chiama.
  assert public.test_rifiuta('select 1 from public.member_deletions', 'permission denied'),
         'member_deletions: si legge da un utente collegato';
  assert public.test_rifiuta($q$select public.restore_member(gen_random_uuid())$q$, 'permission denied'),
         'restore_member: si chiama da un utente collegato';
end $$;
reset role;

do $$
declare
  d record;
begin
  perform set_config('test.uid', '', false);
  select * into d from public.member_deletions where member_id = 'dddddddd-0000-0000-0000-000000000007';
  assert d.last_name = 'DOPPIONE' and d.deleted_by = '44444444-4444-4444-4444-444444444444',
         'member_deletions: manca chi è stato eliminato o da chi';
  assert jsonb_array_length(d.data -> 'passes') = 1 and jsonb_array_length(d.data -> 'amount_changes') = 1,
         'member_deletions: abbonamento o storico non copiati';

  -- Una scheda eliminata prima che una colonna esistesse non ce l'ha nella copia: si
  -- ripristina lo stesso, e la colonna prende il valore predefinito.
  update public.member_deletions set data = data #- '{member,total_manual}' where id = d.id;

  -- Ripristino dall'SQL Editor (superuser, nessun utente collegato).
  assert public.restore_member(d.id) = 'dddddddd-0000-0000-0000-000000000007', 'ripristino: id sbagliato';
  assert not (select total_manual from public.members where id = 'dddddddd-0000-0000-0000-000000000007'),
         'ripristino: colonna assente nella copia senza il valore predefinito';
  assert (select name_key from public.members where id = 'dddddddd-0000-0000-0000-000000000007') = 'DOPPIONE DINO',
         'ripristino: la scheda non è tornata';
  assert (select created_at from public.members where id = 'dddddddd-0000-0000-0000-000000000007') = '2000-01-01',
         'ripristino: la data di creazione è cambiata';
  assert (select count(*) from public.member_passes where member_id = 'dddddddd-0000-0000-0000-000000000007') = 1,
         'ripristino: abbonamento perso';
  assert (select count(*) from public.member_amount_changes where member_id = 'dddddddd-0000-0000-0000-000000000007') = 1,
         'ripristino: storico importi perso';
  assert not exists (select 1 from public.member_deletions where id = d.id), 'ripristino: la copia è rimasta';
  -- I controlli spenti durante il ripristino sono di nuovo accesi.
  assert (select bool_and(tgenabled = 'O') from pg_trigger
           where tgrelid = 'public.members'::regclass
             and tgname in ('check_card_type_role', 'members_no_double_insert')),
         'ripristino: un trigger è rimasto spento';
end $$;

delete from public.members where id::text like 'dddddddd-%' or last_name = 'PROVA' and first_name = 'DOPPIA';
delete from public.insurance_lists where id = 'eeeeeeee-0000-0000-0000-000000000001';
drop function public.test_rifiuta(text, text);
SQL

# ---------------------------------------------------------------------------
# Profilo personale (dalla 3.47.0): ognuno scrive nome, cognome e sci club della propria riga, con set_my_profile(), e
# nient'altro. Non chi non ha un accesso, né chi ha ancora la password iniziale, che è pubblica.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into auth.users (id, email) values ('78787878-7878-7878-7878-787878787878', 'iniziale@test');
insert into public.profiles (user_id, email, role) values ('78787878-7878-7878-7878-787878787878', 'iniziale@test', 'gite');
set role authenticated;
do $$
declare
  prova text;
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  perform public.set_my_profile('  Paola ', 'Neri', (select id from public.affiliated_clubs where name = 'PROVA SCI CLUB MONCALVO'));
  assert (select (p.first_name, p.last_name, c.name, p.role) = ('Paola', 'Neri', 'PROVA SCI CLUB MONCALVO', 'tesoriere')
            from public.profiles p join public.affiliated_clubs c on c.id = p.club_id where p.user_id = auth.uid()), 'profilo non salvato';
  assert (select (first_name, last_name) = ('Paola', 'Neri') from public.my_access()), 'my_access non dà il nome per la barra';
  perform public.set_my_profile('Paola', 'Neri', null);
  assert (select club_id is null from public.profiles where user_id = auth.uid()), 'il Don Bosco non si può riscegliere';
  update public.profiles set role = 'superadmin', first_name = 'X' where user_id = auth.uid();
  assert (select (role, first_name) = ('tesoriere', 'Paola') from public.profiles where user_id = auth.uid()), 'la propria riga si scrive senza la funzione';
  foreach prova in array array['', '   ', repeat('A', 61)] loop
    begin
      perform public.set_my_profile(prova, 'Neri', null);
      raise exception 'accettato il nome «%»', prova;
    exception when raise_exception or check_violation then
      if sqlerrm like 'accettato%' then raise; end if;
    end;
  end loop;
  foreach prova in array array['78787878-7878-7878-7878-787878787878', '99999999-0000-0000-0000-000000000000'] loop
    perform set_config('test.uid', prova, false);
    begin
      perform public.set_my_profile('Luca', 'Verdi', null);
      raise exception 'profilo scritto da %', prova;
    exception when raise_exception then
      if sqlerrm not like 'Account senza accesso%' then raise; end if;
    end;
  end loop;
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  assert (select count(*) from public.profiles where first_name is not null) = 1, 'scritto anche il profilo di altri';
end $$;
reset role;
do $$ begin
  assert not has_function_privilege('anon', 'public.set_my_profile(text, text, bigint)', 'execute'), 'anon può chiamare set_my_profile()';
end $$;
delete from auth.users where id = '78787878-7878-7878-7878-787878787878';
update public.profiles set first_name = null, last_name = null;
SQL

# ---------------------------------------------------------------------------
# Cambio della password al primo accesso: gli account nati dopo lo schema la
# devono cambiare finché la password in auth.users non cambia davvero; il
# superadmin la riporta a quella iniziale e l'obbligo torna.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
do $$
declare
  tesoriere constant uuid := '33333333-3333-3333-3333-333333333333';
  nuovo constant uuid := '77777777-7777-7777-7777-777777777777';
begin
  -- Un account nuovo, tesoriere: con la password iniziale (pubblica, nel
  -- repository) non vede niente finché non la cambia, anche dall'API.
  insert into auth.users (id, email) values (nuovo, 'nuovo@test');
  insert into public.profiles (user_id, email, role) values (nuovo, 'nuovo@test', 'tesoriere');
  perform set_config('test.uid', nuovo::text, false);
  assert (select change_password from public.my_access()), 'un account nuovo non deve cambiare la password';
  -- Le policy usano can(): niente permessi, niente righe.
  assert not public.can('pagamenti'), 'con la password iniziale da cambiare ha già i permessi';

  update auth.users set email = email where id = nuovo;
  update auth.users set encrypted_password = encrypted_password where id = nuovo;
  assert (select change_password from public.my_access()), 'obbligo tolto senza cambiare la password';

  -- Come fa Supabase Auth con updateUser({ password }).
  update auth.users set encrypted_password = 'nuova' where id = nuovo;
  assert not (select change_password from public.my_access()), 'password cambiata ma obbligo rimasto';
  assert public.can('pagamenti'), 'password cambiata ma niente permessi';

  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  perform public.reset_password(tesoriere, 'donbosco26!');
  assert (select encrypted_password = extensions.crypt('donbosco26!', encrypted_password)
            from auth.users where id = tesoriere), 'reset_password: la password non è quella data';
  perform set_config('test.uid', tesoriere::text, false);
  assert (select change_password from public.my_access()), 'dopo il reset la password va cambiata di nuovo';
  assert not public.can('pagamenti'), 'dopo il reset ha i permessi con la password iniziale';

  begin
    perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
    perform public.reset_password(tesoriere, 'corta');
    raise exception 'reset_password ha accettato una password corta';
  exception when raise_exception then
    if sqlerrm not like '%almeno 8%' then raise; end if;
  end;
  -- Entrato con Google (accesso dalla 3.4): l'obbligo di cambiare la password non vale per quella sessione,
  -- che non usa la password; la password iniziale resta bloccata se qualcuno la usa.
  perform set_config('test.uid', tesoriere::text, false);
  perform set_config('test.jwt', '{"amr": [{"method": "oauth", "timestamp": 1}]}', false);
  assert not (select change_password from public.my_access()), 'entrato con Google ma deve cambiare la password';
  assert public.can('pagamenti'), 'entrato con Google ma niente permessi';
  perform set_config('test.jwt', '{"amr": [{"method": "password", "timestamp": 1}]}', false);
  assert (select change_password from public.my_access()), 'con la password iniziale l''obbligo è sparito';
  assert not public.can('pagamenti'), 'con la password iniziale ha i permessi';
  -- La password iniziale non resta in vita: entrato con Google, retire_initial_password() la sostituisce con una
  -- casuale che nessuno conosce, e l'obbligo sparisce anche per l'accesso con la password.
  perform public.retire_initial_password();
  assert (select change_password from public.my_access()), 'con la password ha ritirato la password iniziale';
  perform set_config('test.jwt', '{"amr": [{"method": "oauth", "timestamp": 1}]}', false);
  perform public.retire_initial_password();
  perform set_config('test.jwt', '{"amr": [{"method": "password", "timestamp": 1}]}', false);
  assert not (select change_password from public.my_access()), 'entrato con Google ma la password iniziale è ancora valida';
  assert not exists (select 1 from auth.users where id = tesoriere
                       and encrypted_password = extensions.crypt('donbosco26!', encrypted_password)),
    'la password iniziale funziona ancora';
  perform set_config('test.jwt', '', false);

  -- Il tesoriere torna con la password sua, per le prove dopo.
  update auth.users set encrypted_password = 'ricambiata' where id = tesoriere;
  delete from public.profiles where user_id = nuovo;
  delete from auth.users where id = nuovo;
  perform set_config('test.uid', '', false);
end $$;
SQL

# ---------------------------------------------------------------------------
# Rinominare una voce del listino rinomina anche le scelte dei soci: il form
# Soci e il pannello gite le cercano per nome.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.prices (category, name, price) values
  ('CORSO', 'PROVA CORSO VECCHIO', 100),
  ('ABBONAMENTO', 'PROVA 5 VIAGGI DOMENICA', 120);
insert into public.members (id, last_name, first_name, enrolled_at, course_type)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'ROSSI', 'RINOMINA', now(), 'PROVA CORSO VECCHIO');
insert into public.member_passes (member_id, pass_type)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'PROVA 5 VIAGGI DOMENICA');

set role authenticated;
do $$
declare
  chi constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000aa';
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.prices set name = 'PROVA CORSO NUOVO' where name = 'PROVA CORSO VECCHIO';
  update public.prices set name = 'PROVA 5 VIAGGI DOMENICA BIS' where name = 'PROVA 5 VIAGGI DOMENICA';
  assert (select course_type from public.members where id = chi) = 'PROVA CORSO NUOVO',
         'rinomina: il corso del socio ha ancora il nome vecchio';
  assert (select pass_type from public.member_passes where member_id = chi) = 'PROVA 5 VIAGGI DOMENICA BIS',
         'rinomina: l''abbonamento ha ancora il nome vecchio';
  assert (select pass_type from public.members where id = chi) = 'PROVA 5 VIAGGI DOMENICA BIS',
         'rinomina: il riassunto degli abbonamenti del socio non è aggiornato';
  perform set_config('test.uid', '', false);
end $$;
reset role;
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000aa';
delete from public.prices where name in ('PROVA CORSO NUOVO', 'PROVA 5 VIAGGI DOMENICA BIS');

-- Assicurazioni a parte (2.8): il socio paga la quota della tessera più
-- l'assicurazione; quella del direttivo la paga il club.
do $$ begin
  assert (select count(*) from public.insurances) = 2, 'attese le due assicurazioni, Base e Sport';
  assert not exists (select 1 from public.insurances where code = 'PLUS'), 'la Neve Plus doveva sparire';
  -- Le tessere di prova sono scritte dopo il passaggio: le riletture dello
  -- schema non devono togliere di nuovo l'assicurazione dal prezzo.
  assert (select price from public.prices where name = 'PROVA TESSERA ORDINARIA') = 35,
         'schema.sql riletto ha cambiato la quota della tessera';
  assert (select public.card_price(p) from public.prices p where name = 'PROVA TESSERA ORDINARIA') = 55,
         'card_price: quota 35 + Base 20';
  insert into public.members (id, last_name, first_name, enrolled_at, card_type)
  values ('aaaaaaaa-0000-0000-0000-0000000000ab', 'ROSSI', 'ASSICURATO', now(), 'PROVA TESSERA ORDINARIA');
  assert (select price from public.card_counts where name = 'PROVA TESSERA ORDINARIA') = 55,
         'card_counts senza il prezzo dell''assicurazione';
  delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000ab';
  update public.prices set insurance_paid = false where name = 'PROVA TESSERA DIRETTIVO';
  assert (select public.card_price(p) from public.prices p where name = 'PROVA TESSERA DIRETTIVO') = 0,
         'il direttivo paga un''assicurazione che paga il club';
  assert (select public.card_price(p) from public.prices p where name = 'PROVA 10 VIAGGI SABATO') = 200,
         'card_price ha cambiato il prezzo di un abbonamento';
  begin
    delete from public.insurances where code = 'BASE';
    raise exception 'tolta un''assicurazione che una tessera usa ancora';
  exception when foreign_key_violation then null;
  end;
  begin
    update public.prices set insurance = 'NESSUNA' where name = 'PROVA TESSERA ORDINARIA';
    raise exception 'una tessera ha preso un''assicurazione che non esiste';
  exception when foreign_key_violation then null;
  end;
  -- Prezzi in euro interi o con i 50 centesimi (22/10/2026), mai negativi.
  declare prima numeric;
  begin
    select price into prima from public.prices where name = 'PROVA TESSERA ORDINARIA';
    update public.prices set price = 35.5 where name = 'PROVA TESSERA ORDINARIA';
    update public.prices set price = prima where name = 'PROVA TESSERA ORDINARIA';
    select price into prima from public.insurances where code = 'BASE';
    update public.insurances set price = 20.5 where code = 'BASE';
    update public.insurances set price = prima where code = 'BASE';
  end;
  begin
    update public.prices set price = 35.3 where name = 'PROVA TESSERA ORDINARIA';
    raise exception 'il listino ha preso un prezzo coi centesimi';
  exception when check_violation then null;
  end;
  begin
    update public.prices set price = -1 where name = 'PROVA TESSERA ORDINARIA';
    raise exception 'il listino ha preso un prezzo negativo';
  exception when check_violation then null;
  end;
  begin
    update public.insurances set price = 20.3 where code = 'BASE';
    raise exception 'un''assicurazione ha preso un prezzo coi centesimi';
  exception when check_violation then null;
  end;
end $$;
SQL

# ---------------------------------------------------------------------------
# 2.8: una voce della barra, un permesso. Il passaggio da "gite" (che apriva
# Cerca socio, Gite e Stampe) a cerca, gite e stampe, rifatto come era la
# produzione: col check vecchio e senza le due righe nuove.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
alter table public.role_grants drop constraint role_grants_permission_valid;
-- Allora non c'era nemmeno l'Elenco soci (3.8).
delete from public.role_grants where permission in ('cerca', 'stampe', 'elenco');
alter table public.role_grants add constraint role_grants_permission_check
  check (permission in ('soci', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'gite', 'polizze', 'social'));
do $$ begin
  assert public.role_permissions('gite') = array['gite'], 'preparazione: il ruolo gite doveva avere solo gite';
end $$;
SQL
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'SQL'
insert into public.members (id, last_name, first_name, enrolled_at)
values ('aaaaaaaa-0000-0000-0000-0000000000ac', 'ROSSI', 'PERMESSI', now());
set role authenticated;
do $$
declare
  super constant uuid := '22222222-2222-2222-2222-222222222222';
  gite  constant uuid := '11111111-1111-1111-1111-111111111111';
  chi   constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000ac';
  errore text;
begin
  assert public.role_permissions('gite') = array['cerca', 'gite', 'stampe'], 'passaggio: il ruolo gite non ha le tre voci';
  assert public.role_permissions('admin') @> array['soci', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe'],
         'passaggio: l''admin ha perso qualcosa';
  assert public.role_permissions('tesoriere') = public.default_role_permissions('tesoriere'), 'passaggio: tesoriere cambiato';

  -- Ogni voce da sola: Cerca socio e Stampe leggono i soci ma non segnano le
  -- gite né vendono abbonamenti; Gite sì.
  perform set_config('test.uid', super::text, false);
  perform public.set_role_grants('{"gite": ["cerca"]}');
  perform set_config('test.uid', gite::text, false);
  assert (select count(*) from public.members where id = chi) = 1, 'solo cerca: non legge i soci';
  begin
    perform public.use_trip(chi, gen_random_uuid(), null);
  exception when others then errore := sqlerrm;
  end;
  assert errore = 'Non hai il permesso di segnare le gite.', 'solo cerca: segna una gita (' || coalesce(errore, 'riuscito') || ')';

  perform set_config('test.uid', super::text, false);
  perform public.set_role_grants('{"gite": ["stampe"]}');
  perform set_config('test.uid', gite::text, false);
  assert (select count(*) from public.members where id = chi) = 1, 'solo stampe: non legge i soci';
  errore := null;
  begin
    perform public.add_pass(chi, 'PROVA 10 VIAGGI SABATO', false, gen_random_uuid());
  exception when others then errore := sqlerrm;
  end;
  assert errore = 'Non hai il permesso di vendere abbonamenti.', 'solo stampe: vende un abbonamento (' || coalesce(errore, 'riuscito') || ')';

  perform set_config('test.uid', super::text, false);
  perform public.set_role_grants('{"gite": ["gite"]}');
  perform set_config('test.uid', gite::text, false);
  errore := null;
  begin
    perform public.use_trip(chi, gen_random_uuid(), null);
  exception when others then errore := sqlerrm;
  end;
  assert errore is distinct from 'Non hai il permesso di segnare le gite.', 'solo gite: non può segnare le gite';

  -- Nomi della barra: li scrive solo il superadmin, li leggono tutti.
  perform set_config('test.uid', super::text, false);
  insert into public.nav_labels (key, label) values ('cerca', 'Ricerca');
  perform set_config('test.uid', gite::text, false);
  assert (select label from public.nav_labels where key = 'cerca') = 'Ricerca', 'nomi della barra: gite non li legge';
  begin
    update public.nav_labels set label = 'Altro' where key = 'cerca';
  exception when others then null;
  end;
  perform set_config('test.uid', super::text, false);
  assert (select label from public.nav_labels where key = 'cerca') = 'Ricerca', 'nomi della barra: gite li cambia';
  begin
    insert into public.nav_labels (key, label) values ('gite', 'Un nome troppo lungo per la barra');
    raise exception 'ASSERZIONE: nome di più di 20 lettere accettato';
  exception when check_violation then null;
  end;
  delete from public.nav_labels;
  perform public.set_role_grants('{"gite": ["cerca", "gite", "stampe"]}');
  perform set_config('test.uid', '', false);
end $$;
reset role;
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000ac';
SQL

# ---------------------------------------------------------------------------
# 15/10/2026: incassare un nucleo con un credito dentro. Il capofamiglia deve
# 100, il figlio ha versato 30 di troppo: la pagina chiede 70, e il database
# deve registrare 70, non 100 lasciando i 30 "da restituire".
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.members (id, last_name, first_name, enrolled_at, total, paid) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'NUCLEO', 'PADRE', now(), 100, 0),
  ('aaaaaaaa-0000-0000-0000-0000000000af', 'CREDITO', 'SOLO', now(), 10, 25);
insert into public.members (id, last_name, first_name, enrolled_at, total, paid, payer_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000ae', 'NUCLEO', 'FIGLIO', now(), 0, 30, 'aaaaaaaa-0000-0000-0000-0000000000ad');
set role authenticated;
do $$
declare
  padre constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000ad';
  figlio constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000ae';
  solo constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000af';
  esito record;
  errore text;
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  assert (select sum(balance) from public.members where id = padre or payer_id = padre) = 70, 'nucleo: saldo atteso 70';
  begin
    perform public.settle_household(padre, 100);
  exception when others then errore := sqlerrm;
  end;
  assert errore like 'Il saldo del nucleo è cambiato%', 'incassata una cifra diversa da quella confermata: ' || coalesce(errore, 'riuscito');
  select * into esito from public.settle_household(padre, 70);
  assert esito.amount = 70 and esito.members_settled = 2, 'incasso: attesi 70 € e due soci, ' || esito.amount || ' e ' || esito.members_settled;
  assert (select sum(balance) from public.members where id = padre or payer_id = padre) = 0, 'il nucleo non è a zero dopo l''incasso';
  assert (select paid from public.members where id = figlio) = 0, 'il credito del figlio non è stato usato';
  -- Solo a credito: niente da incassare, e il credito resta (si restituisce con set_amounts).
  select * into esito from public.settle_household(solo);
  assert esito.amount = 0 and esito.members_settled = 0, 'incassato un nucleo a credito';
  assert (select paid from public.members where id = solo) = 25, 'il credito è sparito senza essere restituito';
  perform set_config('test.uid', '', false);
end $$;
reset role;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000000ae');
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-0000000000af');
SQL

# ---------------------------------------------------------------------------
# 11/12/2026 (3.34.0): come ha pagato il socio. members.payment_method accetta solo contanti, bonifico e
# satispay, e resta vuota per i pagamenti registrati prima. L'incasso del nucleo salva il metodo sui soci che
# pagano, non su chi aveva solo un credito; con un metodo sconosciuto non incassa niente.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.members (id, last_name, first_name, enrolled_at, total, paid) values
  ('aaaaaaaa-0000-0000-0000-0000000000b1', 'METODO', 'PADRE', now(), 100, 0);
insert into public.members (id, last_name, first_name, enrolled_at, total, paid, payer_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000b2', 'METODO', 'FIGLIO', now(), 50, 0, 'aaaaaaaa-0000-0000-0000-0000000000b1'),
  ('aaaaaaaa-0000-0000-0000-0000000000b3', 'METODO', 'CREDITO', now(), 0, 20, 'aaaaaaaa-0000-0000-0000-0000000000b1');
set role authenticated;
do $$
declare
  padre constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000b1';
  esito record;
  errore text;
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  assert (select payment_method from public.members where id = padre) is null, 'un pagamento di prima ha già un metodo';
  begin
    perform public.settle_household(padre, 130, 'assegno');
  exception when others then errore := sqlerrm;
  end;
  assert errore like 'Metodo di pagamento non valido%', 'incassato con un metodo sconosciuto: ' || coalesce(errore, 'riuscito');
  assert (select paid from public.members where id = padre) = 0, 'il metodo sconosciuto ha incassato lo stesso';
  select * into esito from public.settle_household(padre, 130, 'satispay');
  assert esito.amount = 130, 'incasso col metodo: attesi 130, ' || esito.amount;
  assert (select payment_method from public.members where id = padre) = 'satispay', 'metodo non salvato sul capofamiglia';
  assert (select payment_method from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000b2') = 'satispay',
    'metodo non salvato sul familiare che pagava';
  assert (select payment_method from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000b3') is null,
    'metodo salvato su chi aveva solo un credito';
  perform set_config('test.uid', '', false);
end $$;
reset role;
do $$
begin
  begin
    update public.members set payment_method = 'assegno' where id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
    raise exception 'ASSERZIONE: metodo «assegno» accettato';
  exception when check_violation then null;
  end;
  update public.members set payment_method = 'contanti' where id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
  update public.members set payment_method = 'bonifico' where id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
  update public.members set payment_method = null where id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
end $$;
-- 3.34.1: anche POS, nel vincolo e nell'incasso.
insert into public.members (id, last_name, first_name, enrolled_at, total, paid) values
  ('aaaaaaaa-0000-0000-0000-0000000000b4', 'METODO', 'POS', now(), 80, 0);
set role authenticated;
do $$
declare
  esito record;
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  select * into esito from public.settle_household('aaaaaaaa-0000-0000-0000-0000000000b4', 80, 'pos');
  assert esito.amount = 80, 'incasso col POS: attesi 80, ' || esito.amount;
  assert (select payment_method from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000b4') = 'pos',
    'POS non salvato';
  perform set_config('test.uid', '', false);
end $$;
reset role;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000000b2', 'aaaaaaaa-0000-0000-0000-0000000000b3',
  'aaaaaaaa-0000-0000-0000-0000000000b4');
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000b1';
SQL

# ---------------------------------------------------------------------------
# 2/1/2027 (3.48.0): «Incassa una parte». Uno del nucleo versa una parte del saldo: la cifra sta sulla sua scheda, il
# conto resta uno solo. Non si incassa più del residuo, né una cifra confermata su un saldo intanto cambiato. Riepilogo
# e Pagamenti contano gli stessi euro prima, dopo una parte e dopo il saldo; il dovuto non cambia mai.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.members (id, last_name, first_name, enrolled_at, total, paid) values
  ('aaaaaaaa-0000-0000-0000-0000000000d1', 'PARTE', 'PADRE', now(), 110, 20),
  ('aaaaaaaa-0000-0000-0000-0000000000d3', 'PARTE', 'ESTRANEO', now(), 40, 0);
insert into public.members (id, last_name, first_name, enrolled_at, total, paid, payer_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000d2', 'PARTE', 'FIGLIO', now(), 0, 0, 'aaaaaaaa-0000-0000-0000-0000000000d1');
-- Lo schema riapplicato ricrea la vista: su Supabase il permesso torna da solo (privilegi predefiniti), qui no.
grant select on public.households to authenticated;
set role authenticated;
do $$
declare
  padre constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000d1';
  figlio constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000d2';
  estraneo constant uuid := 'aaaaaaaa-0000-0000-0000-0000000000d3';
  prima record;
  dopo record;
  caso record;
  errore text;
  resto numeric;
begin
  assert not has_function_privilege('anon', 'public.collect_part(uuid, uuid, numeric, numeric, text)', 'execute'), 'anon può incassare una parte';
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);  -- gite: senza pagamenti
  begin
    perform public.collect_part(padre, figlio, 30, 90, 'contanti');
  exception when others then errore := sqlerrm;
  end;
  assert errore like 'Non hai il permesso%', 'chi non ha pagamenti incassa una parte: ' || coalesce(errore, 'riuscito');

  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  select * into prima from public.season_totals;
  for caso in select * from (values
    ('importo nullo',       figlio,   null::numeric, 90::numeric, 'contanti', 'L''importo%'),
    ('importo zero',        figlio,   0,             90,          'contanti', 'L''importo%'),
    ('importo negativo',    figlio,   -5,            90,          'contanti', 'L''importo%'),
    ('importo NaN',         figlio,   'NaN',         90,          'contanti', 'L''importo%'),
    ('millesimi',           figlio,   0.004,         90,          'contanti', 'L''importo%'),
    ('oltre il residuo',    figlio,   90.50,         90,          'contanti', '%supera%'),
    ('saldo cambiato',      figlio,   30,            110,         'contanti', 'Il saldo del nucleo è cambiato%'),
    ('saldo non detto',     figlio,   30,            null,        'contanti', 'Il saldo del nucleo è cambiato%'),
    ('metodo sconosciuto',  figlio,   30,            90,          'assegno',  'Metodo di pagamento non valido%'),
    ('metodo mancante',     figlio,   30,            90,          null,       'Metodo di pagamento non valido%'),
    ('fuori dal nucleo',    estraneo, 30,            90,          'contanti', '%non fa parte%')
  ) as v (nome, chi, importo, atteso, metodo, messaggio) loop
    errore := null;
    begin
      perform public.collect_part(padre, caso.chi, caso.importo, caso.atteso, caso.metodo);
    exception when others then errore := sqlerrm;
    end;
    assert errore like caso.messaggio, caso.nome || ': ' || coalesce(errore, 'riuscito');
  end loop;
  select * into dopo from public.season_totals;
  assert prima = dopo, 'un incasso rifiutato ha cambiato il Riepilogo';

  resto := public.collect_part(padre, figlio, 30, 90, 'satispay');
  assert resto = 60, 'residuo atteso 60, ' || resto;
  assert (select (paid, payment_method, total) = (30, 'satispay', 0) from public.members where id = figlio), 'la parte non è sulla scheda di chi versa';
  assert (select (paid, payment_method is null, total) = (20, true, 110) from public.members where id = padre), 'è cambiato anche il capofamiglia';
  assert (select (household_total, household_paid, household_balance) = (110, 50, 60) from public.households where head_id = padre), 'Pagamenti non conta la parte';
  select * into dopo from public.season_totals;
  assert dopo.total_due = prima.total_due and dopo.total_members = prima.total_members
    and dopo.total_collected = prima.total_collected + 30 and dopo.outstanding = prima.outstanding - 30, 'il Riepilogo non torna dopo una parte';
  assert (select sum(total_collected) from public.club_totals) = dopo.total_collected, 'i totali per sci club non tornano';
  assert (select h.reason from public.amount_history(figlio) h limit 1) = 'Incasso di una parte dalla pagina Pagamenti', 'parte senza motivo nello storico';

  -- Il resto tutto insieme: come «Incassa», nessuno resta a debito o a credito.
  resto := public.collect_part(padre, figlio, 60, 60, 'contanti');
  assert resto = 0, 'residuo atteso 0, ' || resto;
  assert not exists (select 1 from public.members where (id = padre or payer_id = padre) and balance <> 0), 'nucleo saldato con debiti e crediti fra i suoi soci';
  select * into dopo from public.season_totals;
  assert dopo.total_due = prima.total_due and dopo.total_collected = prima.total_collected + 90
    and dopo.outstanding = prima.outstanding - 90, 'il Riepilogo non torna dopo il saldo';
  assert current_setting('sciclub.motivo', true) = '', 'il motivo resta per le modifiche dopo';
  perform set_config('test.uid', '', false);
end $$;
reset role;
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000d2';
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000000d1', 'aaaaaaaa-0000-0000-0000-0000000000d3');
SQL

# ---------------------------------------------------------------------------
# 22/10/2026: una partenza rinominata in Impostazioni (es. un errore di
# battitura) cambia nome anche nei soci che l'hanno scelta, solo nel suo giorno
# e solo dove c'è quel luogo intero. Prima restava il vecchio, «non più fra le
# partenze», e nei fogli del pullman i soci finivano in due gruppi.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
insert into public.departures (day, place) values ('SABATO', 'PROVA PIAZA'), ('DOMENICA', 'PROVA PIAZA');
insert into public.members (id, last_name, first_name, saturday_departure, sunday_departure) values
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'PARTENZA', 'UNO', 'PROVA PIAZA, ALTRO', 'PROVA PIAZA'),
  ('aaaaaaaa-0000-0000-0000-0000000000c2', 'PARTENZA', 'DUE', 'PROVA PIAZA BIS', null);
set role authenticated;
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  update public.departures set place = 'PROVA PIAZZA' where day = 'SABATO' and place = 'PROVA PIAZA';
  perform set_config('test.uid', '', false);
end $$;
reset role;
do $$ begin
  assert (select saturday_departure from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000c1') = 'PROVA PIAZZA, ALTRO',
         'partenza rinominata: il socio ha ancora il nome vecchio';
  assert (select sunday_departure from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000c1') = 'PROVA PIAZA',
         'partenza rinominata di sabato: cambiata anche la domenica';
  assert (select saturday_departure from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000c2') = 'PROVA PIAZA BIS',
         'partenza rinominata: cambiato un luogo che la contiene soltanto';
end $$;
delete from public.members where id in ('aaaaaaaa-0000-0000-0000-0000000000c1', 'aaaaaaaa-0000-0000-0000-0000000000c2');
delete from public.departures where place in ('PROVA PIAZA', 'PROVA PIAZZA');

-- Email in minuscolo; anagrafica, codice fiscale e indirizzo in maiuscolo; senza spazi ai lati:
-- comunque si salvi un socio (richiesta del 29/10/2026, email con maiuscole sparse).
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  insert into public.members (id, last_name, first_name, email, tax_code, birth_place, birth_province, address, city, province)
  values ('eeeeeeee-0000-0000-0000-000000000001', ' Prova ', 'normalizzata', ' Prova.Normalizzata@Example.IT ', 'rssmra80a01a479x ',
          'asti', 'at', 'via roma 1', 'asti', 'at');
  assert (select email = 'prova.normalizzata@example.it' and last_name = 'PROVA' and first_name = 'NORMALIZZATA' and tax_code = 'RSSMRA80A01A479X'
                 and birth_place = 'ASTI' and birth_province = 'AT' and address = 'VIA ROMA 1' and city = 'ASTI' and province = 'AT'
          from public.members where id = 'eeeeeeee-0000-0000-0000-000000000001'), 'socio non normalizzato all''inserimento';
  update public.members set email = 'NUOVA@Example.it', first_name = 'Normale' where id = 'eeeeeeee-0000-0000-0000-000000000001';
  assert (select email = 'nuova@example.it' and first_name = 'NORMALE' from public.members where id = 'eeeeeeee-0000-0000-0000-000000000001'),
         'socio non normalizzato alla modifica';
  -- Apostrofi tipografici dritti, spazi doppi singoli; telefono con le sole cifre, ma solo se è un
  -- numero unico (due numeri nello stesso campo non si incollano).
  update public.members set city = 'Isola d’Asti', address = 'via  roma   1', phone = '333 123.45-67', birth_place = 'Castell´Alfero'
  where id = 'eeeeeeee-0000-0000-0000-000000000001';
  assert (select city = 'ISOLA D''ASTI' and address = 'VIA ROMA 1' and phone = '3331234567' and birth_place = 'CASTELL''ALFERO'
          from public.members where id = 'eeeeeeee-0000-0000-0000-000000000001'), 'apostrofi, spazi o telefono non sistemati';
  update public.members set phone = '333 1234567 / 0141 123456' where id = 'eeeeeeee-0000-0000-0000-000000000001';
  assert (select phone from public.members where id = 'eeeeeeee-0000-0000-0000-000000000001') = '333 1234567 / 0141 123456',
         'due numeri nello stesso campo incollati';
  delete from public.members where id = 'eeeeeeee-0000-0000-0000-000000000001';
end $$;
SQL

# Bilancio (12/11/2026): movimenti collegati a un post, spese anticipate da rimborsare,
# fatture in PDF nel database. Tutto solo col permesso bilancio.
psql_ <<'SQL'
reset role;
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.social_events (id, kind, title, event_date) values
  ('dddddddd-7777-0000-0000-000000000001', 'evento', 'PROVA PRESCIISTICA SPONSORIZZATA', current_date),
  ('dddddddd-7777-0000-0000-000000000002', 'gita', 'PROVA GITA VECCHIA', public.current_season()::date - 30);
set role authenticated;
do $$
declare
  movimento  uuid;
  anticipato uuid;
  pdf        text := encode(convert_to('%PDF-1.4 fattura di prova', 'UTF8'), 'base64');
  troppo     text := encode(convert_to('%PDF', 'UTF8') || decode(repeat('00', 2 * 1024 * 1024), 'hex'), 'base64');
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  -- Fase 1: i post della stagione da collegare a un movimento.
  assert exists (select 1 from public.ledger_social_events()
                  where id = 'dddddddd-7777-0000-0000-000000000001' and title = 'PROVA PRESCIISTICA SPONSORIZZATA'),
         'Bilancio: il tesoriere non vede i post della stagione da collegare';
  assert not exists (select 1 from public.ledger_social_events() where id = 'dddddddd-7777-0000-0000-000000000002'),
         'Bilancio: fra i post da collegare compaiono quelli delle stagioni passate';
  insert into public.ledger_entries (kind, category, quantity, unit_price, social_event_id)
  values ('USCITA', 'Pubblicità Meta', 1, 30, 'dddddddd-7777-0000-0000-000000000001') returning id into movimento;

  -- Fase 2: uscita anticipata da un socio, poi rimborsata.
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by)
  values ('USCITA', 'Altro', 1, 12.5, 'ROSSI MARIO') returning id into anticipato;
  assert (select advanced_by = 'ROSSI MARIO' and refunded_on is null from public.ledger_entries where id = anticipato),
         'Bilancio: spesa anticipata non salvata come da rimborsare';
  update public.ledger_entries set refunded_on = current_date where id = anticipato;
  assert (select refunded_on = current_date from public.ledger_entries where id = anticipato), 'Bilancio: rimborso non segnato';
  begin
    insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by) values ('ENTRATA', 'Altro', 1, 5, 'ROSSI MARIO');
    raise exception 'ASSERZIONE: un''entrata anticipata da un socio è stata accettata';
  exception when check_violation then null;
  end;
  begin
    insert into public.ledger_entries (kind, category, quantity, unit_price, refunded_on) values ('USCITA', 'Altro', 1, 5, current_date);
    raise exception 'ASSERZIONE: rimborsata una spesa che nessuno aveva anticipato';
  exception when check_violation then null;
  end;

  -- Fase 3: fattura in PDF, solo PDF e al massimo 2 MB.
  perform public.set_ledger_receipt(movimento, 'fattura meta.pdf', pdf);
  assert (select file_name = 'fattura meta.pdf' and content_base64 = pdf from public.ledger_receipt(movimento)),
         'Bilancio: la fattura riletta non è uguale a quella caricata';
  perform public.set_ledger_receipt(movimento, 'fattura corretta.pdf', pdf);
  assert (select file_name from public.ledger_receipt(movimento)) = 'fattura corretta.pdf', 'Bilancio: la fattura non si sostituisce';
  begin
    perform public.set_ledger_receipt(movimento, 'foto.jpg', encode(convert_to('JPEG', 'UTF8'), 'base64'));
    raise exception 'ASSERZIONE: accettato un file che non è un PDF';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%PDF%', 'errore inatteso per un file non PDF: ' || sqlerrm;
  end;
  begin
    perform public.set_ledger_receipt(movimento, 'grande.pdf', troppo);
    raise exception 'ASSERZIONE: accettato un PDF oltre i 2 MB';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%2 MB%', 'errore inatteso per un PDF troppo grande: ' || sqlerrm;
  end;

  -- Senza il permesso bilancio non si vede e non si scrive niente.
  perform set_config('test.uid', '88888888-8888-8888-8888-888888888888', false);  -- social
  assert (select count(*) from public.ledger_social_events()) = 0, 'Bilancio: senza permesso vede i post da collegare';
  assert (select count(*) from public.ledger_receipt(movimento)) = 0, 'Bilancio: senza permesso scarica una fattura';
  assert (select count(*) from public.ledger_receipts) = 0, 'Bilancio: senza permesso legge le fatture dalla tabella';
  begin
    perform public.set_ledger_receipt(movimento, 'x.pdf', pdf);
    raise exception 'ASSERZIONE: senza permesso bilancio ha caricato una fattura';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
    assert sqlerrm like '%permesso%', 'errore inatteso senza permesso: ' || sqlerrm;
  end;

  -- Eliminato il movimento, la fattura sparisce con lui.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  delete from public.ledger_entries where id = movimento;
  assert not exists (select 1 from public.ledger_receipts where entry_id = movimento),
         'Bilancio: eliminato il movimento, la fattura è rimasta';
  delete from public.ledger_entries where id = anticipato;
end $$;
reset role;
delete from public.social_events where id in ('dddddddd-7777-0000-0000-000000000001', 'dddddddd-7777-0000-0000-000000000002');
SQL

# ---------------------------------------------------------------------------
# Rubrica delle persone da rimborsare (dalla 3.5): «Anticipata da» non è più testo libero. La stessa
# persona scritta in due ordini («FEDERICO COSSETTA» e «COSSETTA FEDERICO») è una persona sola.
# ---------------------------------------------------------------------------
psql_ <<'SQL'
-- Spese scritte dalla pagina di prima, solo col testo: senza trigger, come nel database di oggi.
set session_replication_role = replica;
insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by, created_at) values
  ('USCITA', 'PROVA RIMBORSO', 1, 10, 'FEDERICO COSSETTA', now() - interval '5 days'),
  ('USCITA', 'PROVA RIMBORSO', 1, 20, 'FEDERICO COSSETTA', now() - interval '4 days'),
  ('USCITA', 'PROVA RIMBORSO', 1, 30, 'COSSETTA FEDERICO', now() - interval '1 day'),
  ('USCITA', 'PROVA RIMBORSO', 1, 40, 'VERDI  LUCA', now() - interval '2 days');
set session_replication_role = origin;
do $$
declare
  persone int;
begin
  -- Lo spostamento: per ogni nome, la persona con le stesse parole in qualunque ordine. Il nome
  -- della persona è la scrittura usata per ultima.
  perform public.link_ledger_advances();
  assert (select count(*) from public.ledger_people where public.person_key(last_name || ' ' || first_name) = 'COSSETTA FEDERICO') = 1,
    'COSSETTA FEDERICO e FEDERICO COSSETTA non sono una persona sola';
  assert exists (select 1 from public.ledger_people where last_name = 'COSSETTA' and first_name = 'FEDERICO'),
    'il nome della persona non è la scrittura usata per ultima (COSSETTA FEDERICO)';
  assert (select count(distinct advanced_by_id) from public.ledger_entries
           where category = 'PROVA RIMBORSO' and advanced_by in ('COSSETTA FEDERICO', 'FEDERICO COSSETTA')) = 1,
    'le spese della stessa persona non sono collegate alla stessa persona';
  assert not exists (select 1 from public.ledger_entries where category = 'PROVA RIMBORSO' and advanced_by_id is null),
    'una spesa anticipata è rimasta senza persona';
  assert (select count(*) from public.ledger_entries where category = 'PROVA RIMBORSO' and advanced_by = 'COSSETTA FEDERICO') = 3,
    'il testo delle spese non dice il nome della persona';
  assert exists (select 1 from public.ledger_people where last_name = 'VERDI' and first_name = 'LUCA'),
    'VERDI  LUCA (due spazi) non è diventata VERDI LUCA';
  persone := (select count(*) from public.ledger_people);
  perform public.link_ledger_advances();
  assert (select count(*) from public.ledger_people) = persone, 'lo spostamento rifatto crea persone nuove';
end $$;

set role authenticated;
do $$
declare
  cossetta uuid;
  nuova uuid;
begin
  -- Il tesoriere, che tiene il Bilancio: sotto RLS la rubrica la legge solo lui.
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  cossetta := (select id from public.ledger_people where last_name = 'COSSETTA');
  -- La pagina di prima scrive ancora il testo: in minuscolo e con spazi in più è la stessa persona.
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by)
  values ('USCITA', 'PROVA RIMBORSO 2', 1, 5, '  federico   cossetta ') returning advanced_by_id into nuova;
  assert nuova = cossetta, 'il testo scritto dalla pagina di prima non trova la persona';
  -- Un nome di una parola sola, scritto due volte: la stessa persona, non un errore.
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by) values ('USCITA', 'PROVA RIMBORSO 2', 1, 7, 'Zeta');
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by) values ('USCITA', 'PROVA RIMBORSO 2', 1, 8, 'ZETA');
  assert (select count(distinct advanced_by_id) from public.ledger_entries where category = 'PROVA RIMBORSO 2' and unit_price in (7, 8)) = 1,
    'un nome di una parola sola non ritrova la sua persona';
  -- La pagina nuova manda la persona: il testo lo scrive il database.
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by_id)
  values ('USCITA', 'PROVA RIMBORSO 2', 1, 6, cossetta);
  assert (select advanced_by from public.ledger_entries where category = 'PROVA RIMBORSO 2' and unit_price = 6) = 'COSSETTA FEDERICO',
    'con la sola persona il testo della spesa resta vuoto';
  -- Tolta la persona, la spesa torna pagata dal club.
  update public.ledger_entries set advanced_by_id = null, advanced_by = null where category = 'PROVA RIMBORSO 2' and unit_price = 6;
  assert (select advanced_by is null from public.ledger_entries where category = 'PROVA RIMBORSO 2' and unit_price = 6),
    'tolta la persona, il testo è rimasto';
  begin
    insert into public.ledger_people (last_name, first_name) values ('Federico', 'Cossetta');
    raise exception 'la stessa persona con nome e cognome scambiati è entrata due volte';
  exception when unique_violation then null;
  end;
  begin
    insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by_id) values ('ENTRATA', 'PROVA', 1, 1, cossetta);
    raise exception 'un''entrata è stata anticipata da una persona';
  exception when check_violation then null;
  end;
  begin
    delete from public.ledger_people where id = cossetta;
    raise exception 'si è cancellata una persona con delle spese';
  exception when foreign_key_violation then null;
  end;
end $$;
reset role;
delete from public.ledger_entries where category like 'PROVA RIMBORSO%';
SQL

# ---------------------------------------------------------------------------
# Elenco soci (dalla 3.8): un permesso suo, da dare ai ruoli in Gestione > Ruoli, con la voce della barra
# rinominabile. Chi ha solo «elenco» legge i soci della stagione ma non li modifica.
# ---------------------------------------------------------------------------
psql_ <<'FINE'
do $$
begin
  assert 'elenco' = any (public.role_permissions('superadmin')), 'il superadmin non ha l''Elenco soci';
  assert 'elenco' = any (public.default_role_permissions('admin')), 'l''admin non parte con l''Elenco soci';
  assert 'elenco' = any (public.default_role_permissions('tesoriere')), 'il tesoriere non parte con l''Elenco soci';
  assert (select array_position(public.role_permissions('superadmin'), 'elenco')) = 2, 'Elenco soci non è subito dopo Soci';
end $$;
set role authenticated;
do $$
declare
  vecchi jsonb;
begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  vecchi := jsonb_build_object('social', to_jsonb(public.role_permissions('social')));
  perform public.set_role_grants('{"social": ["elenco"]}');
  assert public.role_permissions('social') = array['elenco'], 'set_role_grants non accetta elenco';
  insert into public.nav_labels (key, label) values ('elenco', 'Tesserati') on conflict (key) do update set label = excluded.label;
  delete from public.nav_labels where key = 'elenco';
  perform set_config('test.uid', '88888888-8888-8888-8888-888888888888', false);
  assert public.can('elenco'), 'con elenco can(elenco) dice no';
  assert exists (select 1 from public.members), 'con solo elenco non legge i soci';
  assert exists (select 1 from public.member_passes), 'con solo elenco non legge gli abbonamenti';
  assert exists (select 1 from public.prices), 'con solo elenco non legge il listino';
  begin
    insert into public.members (last_name, first_name) values ('PROVA', 'ELENCO');
    raise exception 'con solo elenco ha scritto un socio';
  exception when insufficient_privilege then null;
  end;
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
  perform public.set_role_grants(vecchi);
end $$;
reset role;
FINE

# Il passaggio della produzione dalla 3.7: check senza «elenco», nessuna riga «elenco». Chi ha soci o riepilogo lo
# riceve una volta sola; rifatto lo schema, chi l'ha perso non lo riprende.
psql_ <<'FINE'
delete from public.role_grants where permission = 'elenco';
alter table public.role_grants drop constraint role_grants_permission_valid;
alter table public.role_grants add constraint role_grants_permission_valid
  check (permission in ('soci', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite', 'stampe', 'polizze', 'social'));
insert into public.role_grants (role, permission) values ('assicurazione', 'soci') on conflict do nothing;
FINE
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'FINE'
do $$ begin
  assert 'elenco' = any (public.role_permissions('assicurazione')), 'passaggio 3.8: assicurazione con soci non ha l''elenco';
  assert 'elenco' = any (public.role_permissions('tesoriere')), 'passaggio 3.8: tesoriere con riepilogo non ha l''elenco';
  assert 'elenco' = any (public.role_permissions('admin')), 'passaggio 3.8: admin non ha l''elenco';
  assert not ('elenco' = any (public.role_permissions('gite'))), 'passaggio 3.8: gite ha ricevuto l''elenco';
end $$;
delete from public.role_grants where role = 'assicurazione' and permission = 'elenco';
FINE
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'FINE'
do $$ begin
  assert not ('elenco' = any (public.role_permissions('assicurazione'))), 'schema rifatto: l''elenco tolto è tornato';
end $$;
delete from public.role_grants where role = 'assicurazione' and permission = 'soci';
FINE

# Bot Telegram (dalla 3.15, 26/11/2026): numeri di tessera liberi e telefono di un socio, solo per la funzione del bot
# (service_role). Né anon né authenticated possono chiamare le funzioni o leggere le tabelle del bot.
psql_ <<'FINE'
insert into public.settings (key, value) values ('card_gaps_from', '21') on conflict (key) do update set value = '21';
do $$ begin perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', false); end $$;
insert into public.members (id, last_name, first_name, card_number, phone, enrolled_at) values
  ('cccccccc-0000-0000-0000-000000000901', 'TELEGRAM', 'PRIMO', '21', '333 1111111', now()),
  ('cccccccc-0000-0000-0000-000000000902', 'TELEGRAM', 'SECONDO', '23', null, now()),
  ('cccccccc-0000-0000-0000-000000000903', 'D''ANGELO', 'TELEGRAM', '24', '333 2222222', now())
on conflict (id) do nothing;
update public.members set payer_id = 'cccccccc-0000-0000-0000-000000000901' where id = 'cccccccc-0000-0000-0000-000000000902';
do $$
declare liberi int[];
begin
  liberi := array(select public.telegram_free_cards(3));
  assert liberi[1] = 22 and array_length(liberi, 1) = 3 and not (21 = any (liberi)) and not (23 = any (liberi)) and not (24 = any (liberi)),
         format('telegram: numeri liberi sbagliati %s', liberi);
  assert (select count(*) from public.telegram_free_cards(500)) = 50, 'telegram: i numeri liberi non si fermano a 50';
  assert (select count(*) from public.telegram_phone_search('telegram')) = 3, 'telegram: la ricerca per cognome non trova i tre soci';
  assert (select replace(phone, ' ', '') from public.telegram_phone_search('telegram primo')) = '+393331111111', 'telegram: telefono del socio sbagliato';
  assert (select replace(payer_phone, ' ', '') from public.telegram_phone_search('telegram secondo')) = '+393331111111',
         'telegram: senza telefono suo manca quello di chi paga per lui';
  assert (select count(*) from public.telegram_phone_search('dangelo')) = 1, 'telegram: «dangelo» non trova D''ANGELO';
  assert (select count(*) from public.telegram_phone_search('')) = 0, 'telegram: la ricerca vuota restituisce soci';
  assert (select count(*) from public.telegram_phone_search('a')) = 0, 'telegram: una lettera sola restituisce soci';
  -- Di chi è un numero (dalla 3.30.0): scritto in qualunque forma, anche solo un pezzo di almeno 6 cifre.
  assert (select string_agg(first_name, ',') from public.telegram_phone_search('+39 333 111 1111')) = 'PRIMO',
         'telegram: «+39 333 111 1111» non trova il socio con quel numero';
  assert (select string_agg(first_name, ',') from public.telegram_phone_search('0039 333.111.1111')) = 'PRIMO',
         'telegram: «0039 333.111.1111» non trova il socio con quel numero';
  assert (select string_agg(last_name, ',') from public.telegram_phone_search('2222222')) = 'D''ANGELO',
         'telegram: un pezzo del numero non trova il socio';
  assert (select count(*) from public.telegram_phone_search('33311')) = 0, 'telegram: cinque cifre cercate come telefono';
end $$;

-- Prefisso internazionale (dalla 3.42.0): +39 se non si dice altro; un numero scritto col suo prefisso si divide da solo,
-- da qualunque pagina arrivi. phone_full è il numero da chiamare.
do $$
declare
  socio constant uuid := 'cccccccc-0000-0000-0000-000000000903';
  prova record; letto record;
begin
  for prova in select * from (values
      -- scritto, prefisso della scheda, prefisso atteso, numero atteso, completo atteso
      ('333 2222222',         '+39',  '+39',  '3332222222',   '+393332222222'),
      ('+31 6 12345678',      '+39',  '+31',  '612345678',    '+31612345678'),
      ('0031612345678',       '+39',  '+31',  '612345678',    '+31612345678'),
      ('612345678',           '+31',  '+31',  '612345678',    '+31612345678'),
      ('612345678',           '0031', '+31',  '612345678',    '+31612345678'),
      ('612345678',           '31',   '+31',  '612345678',    '+31612345678'),
      ('+1 212 555 0100',     '+39',  '+1',   '2125550100',   '+12125550100'),
      ('+352 621 123 456',    '+39',  '+352', '621123456',    '+352621123456'),
      ('+39 0141 123456',     '+39',  '+39',  '0141123456',   '+390141123456'),
      ('+39 333 2222222',     '+31',  '+39',  '3332222222',   '+393332222222'),
      ('393332222222',        '+39',  '+39',  '3332222222',   '+393332222222'),
      -- Un numero tedesco che comincia per 39 resta tedesco.
      ('39123456789',         '+49',  '+49',  '39123456789',  '+4939123456789'),
      ('333 1111111 / 0141',  '+39',  '+39',  '333 1111111 / 0141', '333 1111111 / 0141'),
      ('3332222222',          '',     '+39',  '3332222222',   '+393332222222'),
      (null,                  '+39',  '+39',  null,           null)
    ) as v (scritto, prefisso, atteso_prefisso, atteso_numero, atteso_completo)
  loop
    update public.members set phone = prova.scritto, phone_prefix = prova.prefisso where id = socio;
    -- Salvata di nuovo com'è, la scheda non cambia.
    update public.members set phone = phone where id = socio;
    select phone, phone_prefix, phone_full into letto from public.members where id = socio;
    assert (letto.phone_prefix, letto.phone, letto.phone_full) is not distinct from (prova.atteso_prefisso, prova.atteso_numero, prova.atteso_completo),
           format('telefono «%s» con prefisso «%s»: letto %s', prova.scritto, prova.prefisso, letto);
  end loop;
  begin
    update public.members set phone_prefix = '+12345' where id = socio;
    raise exception 'ASSERZIONE: un prefisso di cinque cifre passa';
  exception when check_violation then null;
  end;
  assert (select phone_prefix from public.members where id = 'cccccccc-0000-0000-0000-000000000902') = '+39',
         'telefono: un socio senza prefisso scritto non ha +39';

  -- Il bot: il numero completo, e la ricerca di un numero estero in ogni forma.
  update public.members set phone = '+31 6 12345678' where id = socio;
  assert (select phone from public.telegram_phone_search('+31 612345678')) = '+31612345678', 'telegram: numero estero col + non trovato';
  assert (select phone from public.telegram_phone_search('0031612345678')) = '+31612345678', 'telegram: numero estero con 00 non trovato';
  assert (select phone from public.telegram_phone_search('612345678')) = '+31612345678', 'telegram: numero estero senza prefisso non trovato';
  -- Il 39 degli italiani non conta come un pezzo del numero: «393331» è di chi ha 393 331…, non di tutti i +39 333 1….
  update public.members set phone = '+39 393 3310000' where id = socio;
  assert (select string_agg(last_name, ',') from public.telegram_phone_search('393331')) = 'D''ANGELO', 'telegram: il prefisso 39 trovato come pezzo del numero';
  update public.members set phone = '+39 333 2222222' where id = socio;
end $$;
set role authenticated;
do $$ begin
  begin
    perform public.telegram_phone_search('telegram');
    raise exception 'ASSERZIONE: authenticated legge i telefoni del bot';
  exception when insufficient_privilege then null;
  end;
  -- Dalla 3.16 le chat abilitate le legge il superadmin (pagina «Bot Telegram»); un admin non ne vede nessuna.
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', true);
  assert not exists (select 1 from public.telegram_users), 'telegram: un admin legge le chat abilitate del bot';
  assert not exists (select 1 from public.telegram_phones), 'telegram: un admin legge i numeri abilitati del bot';
end $$;
reset role;
set role anon;
do $$ begin
  begin
    perform public.telegram_free_cards(3);
    raise exception 'ASSERZIONE: anon legge i numeri liberi del bot';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.telegram_users;
    raise exception 'ASSERZIONE: anon legge le chat abilitate del bot';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.telegram_phones;
    raise exception 'ASSERZIONE: anon legge i numeri abilitati del bot';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
-- Gli abbonati di un giorno (dalla 3.45.0): solo iscritti e stagione aperta, due abbonamenti dello stesso giorno in una riga
-- sola, i jolly a parte, in ordine di cognome. Tutto annullato alla fine: le prove dopo contano gli abbonamenti.
begin;
delete from public.trip_uses;
delete from public.member_passes;
insert into public.prices (category, name, price) values
  ('ABBONAMENTO', 'Bot 5 viaggi MARTEDÌ', 100), ('ABBONAMENTO', 'Bot 5 viaggi JOLLY', 120);
insert into public.members (id, last_name, first_name, enrolled_at) values
  ('cccccccc-0000-0000-0000-000000000904', 'TELEGRAM', 'NON ISCRITTO', null);
insert into public.member_passes (id, member_id, pass_type, season) values
  ('cccccccc-0000-0000-0001-000000000001', 'cccccccc-0000-0000-0000-000000000901', 'Bot 5 viaggi MARTEDÌ', public.current_season()),
  ('cccccccc-0000-0000-0001-000000000002', 'cccccccc-0000-0000-0000-000000000901', 'Bot 5 viaggi MARTEDÌ', public.current_season()),
  ('cccccccc-0000-0000-0001-000000000003', 'cccccccc-0000-0000-0000-000000000901', 'Bot 5 viaggi JOLLY', public.current_season()),
  ('cccccccc-0000-0000-0001-000000000004', 'cccccccc-0000-0000-0000-000000000902', 'Bot 5 viaggi MARTEDÌ', public.current_season() - interval '1 year'),
  ('cccccccc-0000-0000-0001-000000000005', 'cccccccc-0000-0000-0000-000000000903', 'Bot 5 viaggi MARTEDÌ', public.current_season()),
  ('cccccccc-0000-0000-0001-000000000006', 'cccccccc-0000-0000-0000-000000000904', 'Bot 5 viaggi MARTEDÌ', public.current_season());
insert into public.trip_uses (member_id, pass_id) values
  ('cccccccc-0000-0000-0000-000000000901', 'cccccccc-0000-0000-0001-000000000001'),
  ('cccccccc-0000-0000-0000-000000000901', 'cccccccc-0000-0000-0001-000000000002'),
  ('cccccccc-0000-0000-0000-000000000901', 'cccccccc-0000-0000-0001-000000000003');
do $$
declare letto text;
begin
  select string_agg(concat_ws(' ', card_number, last_name, first_name, trips_used, trips_left), ' / ') into letto
    from public.telegram_passes('MARTEDI');
  assert letto = '24 D''ANGELO TELEGRAM 0 5 / 21 TELEGRAM PRIMO 2 8', format('telegram: abbonati del martedì sbagliati: %s', letto);
  select string_agg(concat_ws(' ', card_number, last_name, first_name, trips_used, trips_left), ' / ') into letto
    from public.telegram_passes('JOLLY');
  assert letto = '21 TELEGRAM PRIMO 1 4', format('telegram: jolly sbagliati: %s', letto);
  assert not exists (select 1 from public.telegram_passes('SABATO')), 'telegram: abbonati del sabato inventati';
end $$;
rollback;
do $$
declare r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    assert not has_function_privilege(r, 'public.telegram_passes(text)', 'execute'), format('telegram: %s legge gli abbonati del bot', r);
  end loop;
end $$;
-- Abilitare per numero di telefono (26/11/2026): il superadmin mette i numeri in telegram_phones; chi condivide
-- dal bot il suo numero ed è in lista viene abilitato da solo. Il numero si confronta senza spazi, + e prefisso 39.
insert into public.telegram_phones (phone, name) values ('3331234567', 'VOLONTARIO DI PROVA') on conflict do nothing;
do $$ begin
  assert public.telegram_enable_by_phone(111, '+39 333 1234567') = 'VOLONTARIO DI PROVA', 'telegram: numero in lista non abilitato';
  assert exists (select 1 from public.telegram_users where chat_id = 111 and name = 'VOLONTARIO DI PROVA'), 'telegram: chat non scritta fra le abilitate';
  assert public.telegram_enable_by_phone(111, '393331234567') = 'VOLONTARIO DI PROVA', 'telegram: seconda volta non va';
  assert public.telegram_enable_by_phone(222, '3339999999') is null, 'telegram: numero fuori lista abilitato';
  assert not exists (select 1 from public.telegram_users where chat_id = 222), 'telegram: chat fuori lista scritta';
  -- Dalla 3.16 la chat ricorda con quale numero è entrata: togliendo il numero si toglie anche la chat.
  assert (select phone from public.telegram_users where chat_id = 111) = '3331234567',
         'telegram: la chat abilitata col numero non ricorda il numero';
end $$;
insert into public.telegram_phones (phone, name) values ('3337654321', 'DA TOGLIERE');
select public.telegram_enable_by_phone(444, '3337654321') \g /dev/null
set role authenticated;
do $$ begin
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', true);
  delete from public.telegram_phones where phone = '3337654321';
end $$;
reset role;
do $$ begin
  assert not exists (select 1 from public.telegram_phones where phone = '3337654321'), 'telegram: il superadmin non toglie un numero';
  assert not exists (select 1 from public.telegram_users where chat_id = 444),
         'telegram: tolto il numero, la sua chat può ancora usare il bot';
end $$;
set role authenticated;
do $$ begin
  begin
    perform public.telegram_enable_by_phone(333, '3331234567');
    raise exception 'ASSERZIONE: authenticated abilita chat del bot';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
-- Risposte del bot cancellate dopo 10 minuti (dalla 3.15.3): la funzione del bot ricorda ogni risposta in
-- telegram_replies; telegram_take_due_replies() toglie e restituisce quelle più vecchie, da cancellare su Telegram.
insert into public.telegram_replies (chat_id, message_id, sent_at) values
  (111, 1, now() - interval '11 minutes'), (111, 2, now() - interval '1 minute');
do $$ begin
  assert (select array_agg(message_id) from public.telegram_take_due_replies(10)) = array[1::bigint],
         'telegram: le risposte scadute non sono solo quella di 11 minuti fa';
  assert (select array_agg(message_id) from public.telegram_replies) = array[2::bigint],
         'telegram: la risposta scaduta resta da cancellare, o quella nuova è sparita';
  assert not exists (select 1 from public.telegram_take_due_replies(10)), 'telegram: la stessa risposta presa due volte';
end $$;
set role authenticated;
do $$ begin
  begin
    perform 1 from public.telegram_replies;
    raise exception 'ASSERZIONE: authenticated legge le risposte del bot';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.telegram_take_due_replies(10);
    raise exception 'ASSERZIONE: authenticated prende le risposte del bot da cancellare';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
set role anon;
do $$ begin
  begin
    insert into public.telegram_replies (chat_id, message_id) values (1, 1);
    raise exception 'ASSERZIONE: anon scrive le risposte del bot';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
delete from public.telegram_replies where chat_id = 111;
delete from public.telegram_users where chat_id = 111;
delete from public.telegram_phones where phone = '3331234567';
delete from public.members where id in ('cccccccc-0000-0000-0000-000000000902', 'cccccccc-0000-0000-0000-000000000901',
  'cccccccc-0000-0000-0000-000000000903');
FINE

# Chat attivate prima della 3.16 (revisione del 27/11/2026): non ricordano il numero. Rilanciato lo schema, il numero si
# ritrova dal nome (scritto da telegram_enable_by_phone), se nella lista un solo numero ha quel nome; se no resta
# vuoto. Un numero già in lista non si può scrivere una seconda volta in un'altra forma (393331234567, 00393331234567).
psql_ <<'FINE'
insert into public.telegram_phones (phone, name) values ('3335550000', 'VECCHIO VOLONTARIO'),
  ('3335550001', 'OMONIMO'), ('3335550002', 'OMONIMO');
insert into public.telegram_users (chat_id, name) values (555, 'VECCHIO VOLONTARIO'), (556, 'OMONIMO');
FINE
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'FINE'
do $$ begin
  assert (select phone from public.telegram_users where chat_id = 555) = '3335550000',
         'telegram: la chat attivata prima della 3.16 non ritrova il suo numero';
  assert (select phone from public.telegram_users where chat_id = 556) is null,
         'telegram: con due numeri dello stesso nome la chat prende un numero a caso';
  begin
    insert into public.telegram_phones (phone, name) values ('393335550000', 'DOPPIONE');
    raise exception 'ASSERZIONE: lo stesso numero scritto due volte in forme diverse';
  exception when unique_violation then null;
  end;
  assert exists (select 1 from pg_indexes where schemaname = 'public' and tablename = 'telegram_queries'
                   and indexdef like '%(at DESC)%'),
         'telegram: le ultime domande della pagina si leggono senza indice';
end $$;
delete from public.telegram_users where chat_id in (555, 556);
delete from public.telegram_phones where phone in ('3335550000', '3335550001', '3335550002');
FINE

# Bilancio (27/11/2026): un rimborso unico a una persona copre le sue spese anticipate dalla più vecchia,
# finché basta; quello che avanza resta come credito per le spese dopo. La voce «Pubblicità Meta» di Social
# diventa «Pubblicità». Tutto solo col permesso bilancio.
psql_ <<'SQL'
reset role;
set role authenticated;
do $$
declare
  persona uuid;
  e1 uuid; e2 uuid; e3 uuid; e4 uuid; a_mano uuid;
  r1 uuid; r2 uuid;
begin
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);  -- tesoriere
  insert into public.ledger_people (last_name, first_name) values ('PROVA', 'RIMBORSI') returning id into persona;
  insert into public.ledger_entries (kind, category, entry_date, quantity, unit_price, advanced_by_id)
    values ('USCITA', 'Pubblicità', current_date - 3, 1, 10, persona) returning id into e1;
  insert into public.ledger_entries (kind, category, entry_date, quantity, unit_price, advanced_by_id)
    values ('USCITA', 'Pubblicità', current_date - 2, 1, 20, persona) returning id into e2;
  insert into public.ledger_entries (kind, category, entry_date, quantity, unit_price, advanced_by_id)
    values ('USCITA', 'Pubblicità', current_date - 1, 1, 5, persona) returning id into e3;
  -- Segnata a mano col pulsante della riga, senza rimborso registrato: il rimborso unico non la tocca.
  insert into public.ledger_entries (kind, category, entry_date, quantity, unit_price, advanced_by_id, refunded_on)
    values ('USCITA', 'Pubblicità', current_date - 5, 1, 7, persona, current_date - 4) returning id into a_mano;

  insert into public.ledger_refunds (person_id, amount, method) values (persona, 32, 'CONTANTI') returning id into r1;
  assert (select refund_id = r1 and refunded_on is not null from public.ledger_entries where id = e1), 'rimborso: la spesa più vecchia non è coperta';
  assert (select refund_id = r1 and refunded_on is not null from public.ledger_entries where id = e2), 'rimborso: la seconda spesa non è coperta';
  assert (select refund_id is null and refunded_on is null from public.ledger_entries where id = e3), 'rimborso: coperta una spesa oltre l''importo';
  assert (select refund_id is null and refunded_on = current_date - 4 from public.ledger_entries where id = a_mano),
         'rimborso: toccata una spesa segnata a mano';
  assert (select credit = 2 and owed = 5 from public.ledger_refund_balance where person_id = persona),
         'rimborso: credito o debito sbagliati dopo 32 € su 35 €';

  -- Una spesa nuova non passa davanti a una più vecchia ancora da coprire.
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by_id)
    values ('USCITA', 'Pubblicità', 1, 2, persona) returning id into e4;
  assert (select refunded_on is null from public.ledger_entries where id = e4), 'rimborso: la spesa nuova passa davanti alla vecchia';

  -- Un altro rimborso copre il resto e consuma il credito.
  insert into public.ledger_refunds (person_id, amount, method, refund_date) values (persona, 5, 'BONIFICO', current_date) returning id into r2;
  assert (select count(*) from public.ledger_entries where id in (e3, e4) and refund_id is not null) = 2,
         'rimborso: il secondo rimborso non copre le spese rimaste';
  assert (select credit = 0 and owed = 0 from public.ledger_refund_balance where person_id = persona), 'rimborso: credito rimasto dopo aver coperto tutto';

  -- Con credito, una spesa nuova che ci sta è coperta subito; una che non ci sta resta da rimborsare.
  delete from public.ledger_entries where id = e4;
  assert (select credit = 2 from public.ledger_refund_balance where person_id = persona), 'rimborso: eliminata una spesa coperta, il credito non torna';
  insert into public.ledger_entries (kind, category, quantity, unit_price, advanced_by_id)
    values ('USCITA', 'Pubblicità', 1, 1.5, persona) returning id into e4;
  assert (select refund_id is not null from public.ledger_entries where id = e4), 'rimborso: il credito non copre la spesa nuova';

  -- Annullato il primo rimborso, le spese tornano da rimborsare e il secondo copre quello che può.
  delete from public.ledger_refunds where id = r1;
  assert (select refunded_on is null from public.ledger_entries where id = e1), 'rimborso: annullato, la spesa resta rimborsata';
  assert (select credit = 5 and owed = 36.5 from public.ledger_refund_balance where person_id = persona),
         'rimborso: dopo l''annullamento credito o debito sbagliati';

  begin
    insert into public.ledger_refunds (person_id, amount) values (persona, 0);
    raise exception 'ASSERZIONE: accettato un rimborso di zero euro';
  exception when check_violation then null;
  end;

  -- La voce di Social si chiama come quella del Bilancio.
  insert into public.ledger_entries (kind, category, quantity, unit_price) values ('USCITA', 'Pubblicità Meta', 1, 1);
  perform set_config('test.uid', '88888888-8888-8888-8888-888888888888', false);  -- social
  assert (select count(*) from public.ledger_refunds) = 0, 'rimborso: senza permesso bilancio si leggono i rimborsi';
  assert (select count(*) from public.ledger_refund_balance) = 0, 'rimborso: senza permesso bilancio si leggono i crediti';
  begin
    insert into public.ledger_refunds (person_id, amount) values (persona, 1);
    raise exception 'ASSERZIONE: senza permesso bilancio ha registrato un rimborso';
  exception when others then
    if sqlerrm like 'ASSERZIONE:%' then raise; end if;
  end;
  perform set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);
  delete from public.ledger_refunds where person_id = persona;
  delete from public.ledger_entries where advanced_by_id = persona or category = 'Pubblicità Meta';
  delete from public.ledger_people where id = persona;
end $$;
SQL
# Lo schema rieseguito porta le spese di Social alla voce «Pubblicità».
psql_ -c "insert into public.ledger_entries (kind, category, quantity, unit_price) values ('USCITA', 'Pubblicità Meta', 1, 1)"
psql_ < "$QUI/schema.sql" >/dev/null
psql_ -c "do \$\$ begin assert not exists (select 1 from public.ledger_entries where category = 'Pubblicità Meta'), 'schema: resta la voce Pubblicità Meta'; end \$\$; delete from public.ledger_entries where category = 'Pubblicità' and unit_price = 1;"

# Fogli dei soci (dalla 3.18): di partenza solo i soci del Don Bosco; la scelta accetta «tutti», «donbosco» o un
# sci club affiliato che esiste, e resta nel database per tutti i computer.
psql_ <<'FINE'
set role authenticated;
do $$
declare club text;
begin
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', true);   -- gite
  club := (select id::text from public.affiliated_clubs order by name limit 1);
  assert club is not null, 'fogli: nessuno sci club affiliato da scegliere';
  assert public.print_clubs() = 'donbosco', format('fogli: la scelta di partenza è %s', public.print_clubs());
  perform public.set_print_clubs(club);
  assert public.print_clubs() = club, 'fogli: la scelta di uno sci club non resta';
  begin
    perform public.set_print_clubs('moncalvo');
    raise exception 'ASSERZIONE: accettata una scelta che non è uno sci club';
  exception when others then
    if sqlerrm like 'ASSERZIONE%' then raise; end if;
  end;
  begin
    perform public.set_print_clubs(gen_random_uuid()::text);
    raise exception 'ASSERZIONE: accettato uno sci club che non esiste';
  exception when others then
    if sqlerrm like 'ASSERZIONE%' then raise; end if;
  end;
  foreach club in array array['999999', '', null] loop
    begin
      perform public.set_print_clubs(club);
      raise exception 'ASSERZIONE: accettata la scelta «%»', coalesce(club, 'null');
    exception when others then
      if sqlerrm like 'ASSERZIONE%' then raise; end if;
    end;
  end loop;
  perform public.set_print_clubs('donbosco');
end $$;
reset role;
-- Uno sci club scelto e poi tolto: la scelta torna Don Bosco invece di svuotare i fogli. Il vincolo della tabella
-- rifiuta un valore che non è una scelta.
update public.settings set value = '999999' where key = 'print_clubs';
set role authenticated;
do $$ begin
  perform set_config('test.uid', '11111111-1111-1111-1111-111111111111', true);   -- gite
  assert public.print_clubs() = 'donbosco', format('fogli: con uno sci club che non c''è più la scelta è %s', public.print_clubs());
end $$;
reset role;
update public.settings set value = 'donbosco' where key = 'print_clubs';
do $$ begin
  begin
    update public.settings set value = 'moncalvo' where key = 'print_clubs';
    raise exception 'ASSERZIONE: la tabella accetta una scelta che non esiste';
  exception when check_violation then null;
  end;
end $$;
set role anon;
do $$ begin
  begin
    perform public.print_clubs();
    raise exception 'ASSERZIONE: anon legge la scelta dei fogli';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_print_clubs('tutti');
    raise exception 'ASSERZIONE: anon cambia la scelta dei fogli';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Contenuto dei fogli pullman (dalla 3.39): la configurazione di partenza e quello che la tabella rifiuta.
do $$
declare sbagliata text;
begin
  assert (select fields = array['tessera', 'cognome', 'nome', 'partenza', 'corso', 'luogo', 'telefono'] and sort_by = 'cognome' and group_by = array['corso']
          from public.print_sheets where sheet = 'corsisti'), 'fogli: configurazione di partenza dei corsisti';
  assert (select fields = array['tessera', 'cognome', 'nome', 'partenza', 'luogo', 'nascita', 'gite', 'telefono'] and sort_by = 'cognome' and group_by = '{}'
          from public.print_sheets where sheet = 'abbonamenti'), 'fogli: configurazione di partenza degli abbonamenti';
  foreach sbagliata in array array[
    'fields = array[''cognome'']', 'fields = array[''cognome'', ''nome'', ''tax_code'']', 'fields = array[''cognome'', ''nome'', null]',
    'fields = array[''cognome'', ''nome'', ''gite'']', 'sort_by = ''prova''', 'fields = null',
    'group_by = array[''note'']', 'group_by = array[''corso'', null]', 'group_by = null'] loop
    begin
      execute 'update public.print_sheets set ' || sbagliata || ' where sheet = ''corsisti''';
      raise exception 'ASSERZIONE: fogli, accettato %', sbagliata;
    exception when check_violation or not_null_violation then null;
    end;
  end loop;
  begin
    update public.print_sheets set by_course = true where sheet = 'abbonamenti';
    raise exception 'ASSERZIONE: fogli, abbonamenti raggruppati per corso';
  exception when check_violation then null;
  end;
  update public.print_sheets set sort_by = 'eta', group_by = array['partenza', 'corso'] where sheet = 'corsisti';
end $$;
FINE
# Riapplicare lo schema non rimette la configurazione di partenza sopra quella scelta.
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'FINE'
do $$ begin
  assert (select sort_by = 'eta' and group_by = array['partenza', 'corso'] from public.print_sheets where sheet = 'corsisti'), 'fogli: lo schema riapplicato cancella la scelta';
end $$;
-- Dalla 3.39 alla 3.40: la casella «Raggruppa per corso» (by_course) diventa il primo livello di group_by.
alter table public.print_sheets drop column group_by;
FINE
psql_ < "$QUI/schema.sql" >/dev/null
psql_ <<'FINE'
do $$ begin
  assert (select group_by = array['corso'] from public.print_sheets where sheet = 'corsisti')
    and (select group_by = '{}' from public.print_sheets where sheet = 'abbonamenti'), 'fogli: by_course non è passato a group_by';
end $$;

-- 3.28: il sesso del socio (members.sex), scelto a mano nella scheda: M, F o vuoto, nient'altro.
insert into public.members (id, last_name, first_name, sex) values ('aaaaaaaa-0000-0000-0000-0000000000f1', 'SESSO', 'PROVA', 'F');
do $$ begin
  assert (select sex from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000f1') = 'F', 'sesso: F non salvato';
  update public.members set sex = null where id = 'aaaaaaaa-0000-0000-0000-0000000000f1';
  begin
    update public.members set sex = 'X' where id = 'aaaaaaaa-0000-0000-0000-0000000000f1';
    raise exception 'ASSERZIONE: la tabella accetta il sesso X';
  exception when check_violation then null;
  end;
end $$;
-- 3.28, security review: la nota del socio ha nel database lo stesso limite della scheda (500 caratteri), perché
-- dalla 3.24 la leggono tutti i volontari in Cerca socio e nel pannello gite.
do $$ begin
  update public.members set notes = repeat('a', 500) where id = 'aaaaaaaa-0000-0000-0000-0000000000f1';
  begin
    update public.members set notes = repeat('a', 501) where id = 'aaaaaaaa-0000-0000-0000-0000000000f1';
    raise exception 'ASSERZIONE: la tabella accetta una nota di 501 caratteri';
  exception when check_violation then null;
  end;
end $$;
delete from public.members where id = 'aaaaaaaa-0000-0000-0000-0000000000f1';
FINE

# Prestazioni (dalla 3.43): season_members e search_members() leggono i soci più in fretta, con la RLS di chi chiama.
# - season_members dà le stesse colonne calcolate delle funzioni card_holder(), member_insurance() e preski_label().
# - search_members() trova gli stessi soci del filtro che faceva la pagina Soci.
# - Chi non ha un permesso sui soci (social, chi non ha un ruolo) non ne legge nessuno; senza accesso è un errore.
psql_ <<'FINE'
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
insert into public.prices (category, name, price, min_role, insurance, insurance_paid, people, course_only) values
  ('TESSERA', 'VISTA BASE', 20, 'utente', 'BASE', true, null, false),
  ('TESSERA', 'VISTA SOLA', 20, 'utente', null, false, null, false),
  ('FAMIGLIA', 'VISTA 3 PERSONE', 90, 'utente', 'BASE', true, 3, false),
  ('PRESCIISTICA', 'VISTA PRESCI', 70, 'utente', null, false, null, false),
  ('PRESCIISTICA', 'VISTA PRESCI SOLO CORSO', 60, 'utente', null, false, null, true);
insert into public.members (id, last_name, first_name, tax_code, card_number, enrolled_at, card_type, family_discount, preski_type, preski_insurance, no_insurance) values
  ('cccccccc-0000-0000-0000-000000000001', 'D''ANGELO', 'NICOLÒ', 'DNGNCL80A01A479X', '9041', now(), 'VISTA BASE', null, null, null, false),
  ('cccccccc-0000-0000-0000-000000000002', 'VISTASOLA', 'ANNA', null, '9042', now(), 'VISTA SOLA', null, null, null, false),
  ('cccccccc-0000-0000-0000-000000000003', 'VISTACAPO', 'CARLO', null, '9043', now(), null, 'VISTA 3 PERSONE', null, null, false),
  ('cccccccc-0000-0000-0000-000000000004', 'VISTACAPO', 'SENZA', null, '9044', now(), null, 'VISTA 3 PERSONE', null, null, true),
  ('cccccccc-0000-0000-0000-000000000005', 'VISTAPRESCI', 'BASE', null, null, now(), null, null, 'VISTA PRESCI', 'BASE', false),
  ('cccccccc-0000-0000-0000-000000000006', 'VISTAPRESCI', 'NIENTE', null, null, now(), null, null, 'VISTA PRESCI', null, false),
  ('cccccccc-0000-0000-0000-000000000007', 'VISTAPRESCI', 'SOLO CORSO', null, null, now(), null, null, 'VISTA PRESCI SOLO CORSO', null, false),
  ('cccccccc-0000-0000-0000-000000000008', 'VISTANULLA', 'NESSUNA', null, null, now(), null, null, null, null, false),
  ('cccccccc-0000-0000-0000-000000000009', 'VISTAVECCHIO', 'CAPO', null, null, null, null, null, null, null, false);
insert into public.members (id, last_name, first_name, enrolled_at, payer_id, card_type, no_insurance) values
  ('cccccccc-0000-0000-0000-000000000011', 'VISTAFIGLIO', 'COPERTO', now(), 'cccccccc-0000-0000-0000-000000000003', null, false),
  ('cccccccc-0000-0000-0000-000000000012', 'VISTAFIGLIO', 'SENZA', now(), 'cccccccc-0000-0000-0000-000000000003', null, true),
  ('cccccccc-0000-0000-0000-000000000013', 'VISTAFIGLIO', 'CON TESSERA', now(), 'cccccccc-0000-0000-0000-000000000003', 'VISTA SOLA', false),
  ('cccccccc-0000-0000-0000-000000000014', 'VISTAFIGLIO', 'DI VECCHIO', now(), 'cccccccc-0000-0000-0000-000000000009', null, false);
update public.members set sunday_departure = 'ASTI, CANELLI', saturday_departure = 'NIZZA' where id = 'cccccccc-0000-0000-0000-000000000002';
-- Quello che chiedeva la pagina Soci: ogni parola in cognome, nome, codice fiscale o chiave del nome; una di sole cifre è
-- la tessera esatta, senza gli zeri davanti.
create function pg_temp.come_prima(parole text[]) returns setof uuid language plpgsql as $$
declare filtro text := 'true'; p text;
begin
  foreach p in array parole loop
    filtro := filtro || case when p ~ '^\d+$' then format(' and card_number = %L', ltrim(p, '0'))
      else format(' and (last_name ilike %1$L or first_name ilike %1$L or tax_code ilike %1$L%2$s)', '%' || p || '%',
                  case when public.norm_name(p) <> '' then format(' or name_key like %L', '%' || public.norm_name(p) || '%') else '' end) end;
  end loop;
  return query execute 'select id from public.members where ' || filtro;
end $$;
set role authenticated;
do $$
declare
  diversi text;
  parole  text;
  casi constant text[] := array['vista', 'VISTAPRESCI base', 'd''angelo', 'dangelo', 'd''ang nic', 'nicolò', 'nicolo', '9041', '009041',
    'vistasola 9042', 'vistasola 9041', 'dngncl80', '80a01', 'angelo 80a01', 'zzz', '''', '-', 'o', ''];
begin
  perform set_config('test.uid', '44444444-4444-4444-4444-444444444444', false);   -- admin
  assert (select count(*) from public.season_members where last_name like 'VISTA%') = 11, 'season_members: solo gli iscritti, tutti';
  select string_agg(m.last_name || ' ' || m.first_name, ', ') into diversi
    from public.members m left join public.season_members v using (id)
   where m.enrolled_at is not null
     and (v.id is null or (v.card_holder, v.member_insurance, v.preski_label)
          is distinct from (public.card_holder(m), public.member_insurance(m), public.preski_label(m)));
  assert diversi is null, 'season_members diversa dalle funzioni per: ' || diversi;
  assert (select count(distinct (card_holder, member_insurance, preski_label)) from public.season_members where last_name like 'VISTA%') >= 5,
         'season_members: i casi di prova sono tutti uguali';
  -- Le partenze del pullman (dalla 3.46.0), per le colonne e il filtro dell'Elenco soci.
  assert (select (sunday_departure, saturday_departure) = ('ASTI, CANELLI', 'NIZZA') from public.season_members where last_name = 'VISTASOLA'),
         'season_members: mancano le partenze';
  foreach parole in array casi loop
    assert (select coalesce(array_agg(id order by id), '{}') from public.search_members(string_to_array(parole, ' ')) )
         = (select coalesce(array_agg(x order by x), '{}') from pg_temp.come_prima(string_to_array(parole, ' ')) x),
      format('search_members: «%s» non trova gli stessi soci di prima', parole);
  end loop;
  assert (select count(*) from public.search_members(array['VISTA'])) = 12, 'search_members: cerca in tutto l''archivio';
  -- Chi non ha un permesso sui soci: social e un account senza ruolo.
  foreach parole in array array['88888888-8888-8888-8888-888888888888', '55555555-5555-5555-5555-555555555555'] loop
    perform set_config('test.uid', parole, false);
    assert not exists (select 1 from public.season_members), 'season_members: letta senza permesso da ' || parole;
    assert not exists (select 1 from public.search_members(array['VISTA'])), 'search_members: letta senza permesso da ' || parole;
    assert not exists (select 1 from public.search_members('{}')), 'search_members: tutto l''archivio senza permesso a ' || parole;
  end loop;
end $$;
set role anon;
do $$ begin
  begin
    perform 1 from public.season_members;
    raise exception 'ASSERZIONE: anon legge season_members';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.search_members(array['VISTA']);
    raise exception 'ASSERZIONE: anon cerca i soci';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
FINE

echo "test ruoli: tutto a posto"
