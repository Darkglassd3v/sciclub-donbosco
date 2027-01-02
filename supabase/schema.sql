-- Sci Club Don Bosco 2.0 — schema Supabase/Postgres
-- Sostituisce il Google Sheet "SOCI 2026" (fogli SOCI, PREZZI, PARTENZE).
--
-- Eseguire una sola volta su un progetto Supabase nuovo (dopo aver lanciato
-- supabase/reset_legacy.sql se il database viene da uno schema italiano):
--   Supabase Dashboard > SQL Editor > incolla questo file > Run
-- Poi eseguire in ordine i file di supabase/migration/ per caricare i dati,
-- e supabase/verifica.sql per controllare che sia andato tutto bene.
-- Su un database nuovo i blocchi "una volta sola" (assicurazione separata dalla
-- quota, ordine del modulo) girano col listino ancora vuoto e non partono più:
-- assicurazione, quota e posizione delle tessere vanno messe da Impostazioni,
-- o il listino va caricato da un backup recente (supabase/migration/backup-*).
-- Account, chiavi e pubblicazione: docs/ACCOUNT.md; regole del database: docs/SVILUPPO.md

-- ---------------------------------------------------------------------------
-- Tabelle di configurazione (ex fogli PREZZI e PARTENZE)
-- ---------------------------------------------------------------------------

create table if not exists public.prices (
  id          bigint generated always as identity primary key,
  category    text not null check (category in ('TESSERA', 'FAMIGLIA', 'ABBONAMENTO', 'CORSO', 'PRESCIISTICA')),
  name        text not null,
  price       numeric(10, 2) not null default 0,
  active      boolean not null default true,
  unique (category, name)
);

comment on table public.prices is 'Listino: ex foglio PREZZI. Le categorie corrispondono a quelle lette da getPrices() nella 1.x.';

-- Dalla 2.8 le voci si mostrano nell'ordine del modulo di carta del
-- tesseramento, non per prezzo: chi iscrive lo copia dall'alto in basso. Si
-- cambia da Impostazioni; una voce senza posizione va in fondo, per prezzo.
-- La colonna nasce con l'ordine del modulo 2026/2027, una volta sola: poi
-- l'ordine lo decide Impostazioni (anche "vuoto = in fondo"), e riapplicare lo
-- schema non lo rimette.
do $$
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'prices' and column_name = 'position') then
    return;
  end if;
  alter table public.prices add column position smallint;
  update public.prices p set position = v.posizione
    from (values
      ('TESSERA', 'TESSERA ORDINARIA - GLOBAL NEVE BASE', 1),
      ('TESSERA', 'SOLO TESSERA - NO ASSICURAZIONE', 2),
      ('TESSERA', 'TESSERA ORDINARIA - GLOBAL SPORT', 3),
      ('TESSERA', 'TESSERA SCONTATA - NEVE PLUS', 4),
      ('TESSERA', 'TESSERA SCONTATA - NO ASSICURAZIONE', 5),
      ('TESSERA', 'TESSERA DIRETTIVO', 6),
      ('FAMIGLIA', '3 PERSONE SENZA ASSICURAZIONE', 1),
      ('FAMIGLIA', '4 PERSONE SENZA ASSICURAZIONE', 2),
      ('FAMIGLIA', '5 PERSONE SENZA ASSICURAZIONE', 3),
      ('FAMIGLIA', '3 PERSONE CON ASSICURAZIONE', 4),
      ('FAMIGLIA', '4 PERSONE CON ASSICURAZIONE', 5),
      ('FAMIGLIA', '5 PERSONE CON ASSICURAZIONE', 6),
      ('ABBONAMENTO', 'Abbonamento 5 viaggi MARTEDÌ', 1),
      ('ABBONAMENTO', 'Abbonamento 5 viaggi DOMENICA', 2),
      ('ABBONAMENTO', 'Abbonamento 5 viaggi SABATO', 3),
      ('ABBONAMENTO', 'Abbonamento 5 viaggi JOLLY', 4),
      ('CORSO', 'CORSO SCI ADULTI', 1),
      ('CORSO', 'CORSO SCI 10 - 14', 2),
      ('CORSO', 'CORSO SCI BABY FINO 10', 3),
      ('CORSO', 'CORSO SNOWBOARD 4 PARTECIPANTI', 4)
    ) as v (categoria, nome, posizione)
   where p.category = v.categoria and p.name = v.nome;
end $$;

comment on column public.prices.position is 'Ordine della voce nella sua categoria, come sul modulo di carta; vuoto = in fondo, per prezzo.';

create table if not exists public.departures (
  id          bigint generated always as identity primary key,
  day         text not null check (day in ('SABATO', 'DOMENICA')),
  place       text not null,
  active      boolean not null default true,
  unique (day, place)
);

comment on table public.departures is 'Luoghi di partenza per giorno: ex foglio PARTENZE.';

-- ---------------------------------------------------------------------------
-- Soci (members)
--
-- Come nella 1.x, la tabella è cumulativa: ogni iscrizione stagionale è una
-- riga. Una persona che si iscrive per più stagioni ha più righe. Il filtro di
-- stagione avviene in lettura: close_season() svuota enrolled_at, quindi chi
-- ce l'ha è iscritto alla stagione aperta (vedi current_season()).
--
-- Differenze volute rispetto al foglio Google della 1.x (fix ai suoi problemi, descritti
-- in docs/DOCUMENTAZIONE.md fino all'08/10/2026: si ritrova nella storia di git):
--   * `balance` è una colonna GENERATA (total - paid): non può più andare
--     fuori sincrono. Nella 1.x la colonna saldo del foglio era stale e
--     Admin.gs doveva ricalcolarla a mano ad ogni lettura.
--   * le colonne hanno il nome giusto: nel foglio le etichette di colonna 21 e
--     23 erano invertite rispetto al contenuto reale.
--   * `payer_id` è una vera foreign key verso members(id), non testo libero.
--     Nella 1.x si chiamava `payerCode` ed era documentato come "codice
--     fiscale del pagante" ma conteneva in realtà l'UUID: nome e contenuto
--     ora coincidono.
--   * il totale del nucleo familiare non è più una colonna copiata e mantenuta
--     a mano da updateFamilyTotal(): è la vista households, sempre coerente
--     per costruzione.
-- ---------------------------------------------------------------------------

create table if not exists public.members (
  id                uuid primary key default gen_random_uuid(),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),

  -- Data di iscrizione alla stagione: è questa (non created_at) a decidere in
  -- che stagione ricade un socio. Nella 1.x le due cose erano la stessa colonna
  -- del foglio, riscritta ad ogni salvataggio: un socio di archivio rientrava
  -- nella stagione corrente semplicemente risalvandolo. Qui created_at resta la
  -- data reale di creazione della riga e enrolled_at viene aggiornata dal
  -- form ad ogni iscrizione.
  enrolled_at       timestamptz not null default now(),

  -- id della riga nel vecchio foglio Google, conservato per tracciabilità e
  -- per risolvere i collegamenti familiari in fase di migrazione. Gli ID
  -- storici non sono UUID validi (formati misti), quindi restano testo.
  legacy_id         text unique,

  -- id del pagante nel vecchio foglio (colonna "ID PAGANTE"). Serve alla
  -- migrazione per ricostruire i nuclei familiari e resta come traccia: la
  -- fonte di verità per i collegamenti è payer_id.
  legacy_payer_id   text,

  last_name         text not null,
  first_name        text not null,
  birth_place       text,
  birth_province    text,
  tax_code          text,
  birth_date        date,
  address           text,
  city              text,
  province          text,
  postal_code       text,
  phone             text,
  email             text,

  card_type         text,
  family_discount   text,
  pass_type         text,
  -- La presciistica è un corso in palestra che si aggiunge a tutto il resto:
  -- con una colonna sua non esclude l'abbonamento alle gite.
  preski_type       text,
  sunday_departure  text,
  saturday_departure text,
  course_type       text,
  -- Lo stesso corso si fa di sabato o di domenica: lo sceglie il socio.
  course_day        text,

  total            numeric(10, 2) not null default 0,
  paid              numeric(10, 2) not null default 0,
  balance           numeric(10, 2) generated always as (total - paid) stored,

  card_number       text,

  -- capofamiglia: chi paga per questo socio. NULL = paga per sé.
  payer_id          uuid references public.members (id) on delete set null,

  notes             text
);

-- ---------------------------------------------------------------------------
-- Aggiornamento di database già esistenti
--
-- `create table if not exists` NON aggiunge colonne a una tabella già creata:
-- su un database nato da una versione precedente di questo file le colonne
-- nuove verrebbero saltate in silenzio, e la migrazione fallirebbe con
-- "column ... does not exist". Queste ALTER rendono lo script capace di
-- aggiornare, non solo di creare. Su un database nuovo non fanno nulla.
-- ---------------------------------------------------------------------------

alter table public.members add column if not exists enrolled_at timestamptz not null default now();
alter table public.members add column if not exists legacy_payer_id text;
alter table public.members add column if not exists card_number     text;
alter table public.members add column if not exists notes           text;
alter table public.members add column if not exists preski_type     text;
alter table public.members add column if not exists course_day      text;
alter table public.members drop constraint if exists members_course_day_valid;
alter table public.members add constraint members_course_day_valid
  check (course_day in ('SABATO', 'DOMENICA'));

-- Dalla 3.28 il sesso del socio, scelto a mano nella scheda: M, F o vuoto se non si sa. Non si ricava dal codice
-- fiscale: scelto a parte, permette alla scheda di accorgersi di un codice sbagliato e di proporre quello giusto.
alter table public.members add column if not exists sex             text;
-- Prefisso internazionale del telefono (dalla 3.42.0), a parte: serve ai link per chiamare, a WhatsApp e al bot. Finora
-- tutti italiani. `phone` resta il numero senza prefisso; phone_full è quello intero (+393331234567), da leggere per
-- chiamare, cercare e mostrare; un telefono che non è un numero unico resta com'è scritto.
alter table public.members add column if not exists phone_prefix    text not null default '+39';
alter table public.members add column if not exists phone_full      text
  generated always as (case when phone ~ '^[0-9]{6,15}$' then phone_prefix || phone else phone end) stored;
alter table public.members drop constraint if exists members_phone_prefix_valid;
alter table public.members add constraint members_phone_prefix_valid check (phone_prefix ~ '^\+[1-9][0-9]{0,2}$');
alter table public.members drop constraint if exists members_sex_valid;
alter table public.members add constraint members_sex_valid check (sex in ('M', 'F'));
-- La nota ha nel database lo stesso limite della scheda (dalla 3.28): dalla 3.24 la leggono tutti i volontari.
alter table public.members drop constraint if exists members_notes_length;
alter table public.members add constraint members_notes_length check (char_length(notes) <= 500);

comment on column public.members.balance is 'Colonna generata: sempre total - paid. Non scrivibile.';
comment on column public.members.payer_id is 'Capofamiglia che paga per questo socio. NULL = socio indipendente.';
comment on column public.members.legacy_id is 'ID della riga nel Google Sheet 1.x (colonna 24). Solo tracciabilità.';
comment on column public.members.legacy_payer_id is 'ID del pagante nel Google Sheet 1.x (colonna 26). Traccia: la fonte di verità è payer_id.';
comment on column public.members.enrolled_at is 'Data di iscrizione alla stagione: è questa a decidere in che stagione ricade il socio.';

create index if not exists members_last_name_first_name_idx on public.members (last_name, first_name);
create index if not exists members_tax_code_idx  on public.members (tax_code);
create index if not exists members_payer_id_idx   on public.members (payer_id);
create index if not exists members_enrolled_at_idx on public.members (enrolled_at);

-- un socio non può pagare per se stesso tramite payer_id
alter table public.members drop constraint if exists members_payer_not_self;
alter table public.members add constraint members_payer_not_self check (payer_id is null or payer_id <> id);

-- updated_at automatico
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists members_set_updated_at on public.members;
create trigger members_set_updated_at
  before update on public.members
  for each row execute function public.set_updated_at();

-- Numero tessera: non ci possono essere due soci con lo stesso. close_season()
-- lo azzera per tutti, quindi "unico nella tabella" vuol dire "unico nella
-- stagione aperta": l'anno dopo i numeri ripartono. I NULL non si scontrano
-- fra loro, quindi chi non ha ancora un numero non dà fastidio.
--
-- Il form propone il numero da sé (next_card_number(), sotto): due operatori
-- che iscrivono nello stesso momento si vedono proporre lo stesso, e questo
-- vincolo fa fallire il secondo salvataggio invece di lasciare passare il
-- doppione. La pagina a quel punto propone il successivo.
alter table public.members drop constraint if exists members_card_number_key;
alter table public.members add constraint members_card_number_key unique (card_number);

-- next_card_number(), il numero da proporre, è più sotto: legge settings.

-- ---------------------------------------------------------------------------
-- Stagione
--
-- Stessa regola della 1.x: la stagione parte il 1° settembre. Se siamo a
-- settembre o dopo, parte quest'anno; altrimenti l'anno scorso.
-- Qui serve solo alle viste che seguono: più sotto, dopo season_history,
-- current_season() diventa "la stagione aperta".
-- ---------------------------------------------------------------------------

create or replace function public.current_season()
returns timestamptz
language sql
stable
as $$
  select case
    when extract(month from now()) >= 9
      then make_timestamptz(extract(year from now())::int,     9, 1, 0, 0, 0)
    else   make_timestamptz(extract(year from now())::int - 1, 9, 1, 0, 0, 0)
  end;
$$;

comment on function public.current_season is 'Inizio della stagione corrente (1 settembre). Equivale al calcolo seasonStart della 1.x.';

-- ---------------------------------------------------------------------------
-- Vista: nuclei familiari / households (ex getAdminData di Admin.gs)
--
-- Un "nucleo" è un socio senza payer_id più tutti quelli che lo indicano come
-- pagante. Totale, acconto e saldo sono aggregati sul nucleo. Sostituisce sia
-- l'aggregazione JS lato server della 1.x sia la colonna 27 del foglio.
-- ---------------------------------------------------------------------------

-- Fino alla 2.5 la vista aveva anche il numero di polizza: `create or replace`
-- non toglie colonne, quindi si ricrea.
drop view if exists public.households;
create view public.households as
with heads as (
  -- Le colonne una per una: con `select *` la vista dipenderebbe da ogni
  -- colonna di members, e nessuna si potrebbe più togliere.
  select id, last_name, first_name, tax_code, card_number, enrolled_at, total, paid, balance
    from public.members where payer_id is null
)
select
  h.id                                        as head_id,
  h.last_name,
  h.first_name,
  h.tax_code,
  h.card_number,
  h.enrolled_at,
  h.total                                     as head_total,
  h.paid                                      as head_paid,
  h.balance                                   as head_balance,
  count(d.id)                                 as dependents_count,
  h.total + coalesce(sum(d.total),  0)        as household_total,
  h.paid  + coalesce(sum(d.paid),   0)        as household_paid,
  h.balance + coalesce(sum(d.balance), 0)     as household_balance
from heads h
left join public.members d on d.payer_id = h.id
group by h.id, h.last_name, h.first_name, h.tax_code,
         h.card_number, h.enrolled_at, h.total, h.paid, h.balance;

comment on view public.households is 'Aggregazione per nucleo familiare. Sostituisce getAdminData() e la colonna TOTALE FAMILIARI A CARICO.';

-- ---------------------------------------------------------------------------
-- Vista: riepilogo stagione / season_totals (ex getRiepilogo di Riepilogo.gs)
-- ---------------------------------------------------------------------------

create or replace view public.season_totals as
select
  count(*)                                  as total_members,
  coalesce(sum(total), 0)                   as total_due,
  coalesce(sum(paid),  0)                   as total_collected,
  coalesce(sum(balance), 0)                 as outstanding
from public.members
where enrolled_at is not null;

comment on view public.season_totals is 'KPI della stagione corrente. Sostituisce i totali calcolati in getRiepilogo().';

-- card_counts (tessere per tipo) sta più sotto, dopo card_price(): il prezzo
-- della tessera comprende quello dell'assicurazione.

-- pass_counts sta più sotto, con gli abbonamenti dei soci (member_passes):
-- dalla 2.4 un socio può averne più di uno, e si contano gli abbonamenti
-- venduti, non le persone.

create or replace view public.course_counts as
select course_type as name, count(*) as count
from public.members
where enrolled_at is not null
  and course_type is not null
  and upper(course_type) <> 'NO'
group by course_type;

-- preski_counts (presciistica per voce e assicurazione) sta più sotto, con preski_price().

-- Le partenze sono liste separate da virgola come nella 1.x: vengono esplose.
-- I comuni già scritti nelle schede, con quante volte: suggerimenti del form Soci (Città di nascita e
-- di residenza) e la provincia e il CAP da proporre col comune scelto (i più usati).
create or replace view public.member_places as
select 'citta'::text as kind, city as place, province, postal_code, count(*)::int as n
from public.members
where city is not null and city <> ''
group by city, province, postal_code
union all
select 'nascita'::text, birth_place, birth_province, null::text, count(*)::int
from public.members
where birth_place is not null and birth_place <> ''
group by birth_place, birth_province;

create or replace view public.departure_counts as
select 'SABATO' as day, trim(place) as place, count(*) as count
from public.members, unnest(string_to_array(saturday_departure, ',')) as place
where enrolled_at is not null
  and saturday_departure is not null
  and upper(saturday_departure) <> 'NO'
  and trim(place) <> ''
group by trim(place)
union all
select 'DOMENICA' as day, trim(place) as place, count(*) as count
from public.members, unnest(string_to_array(sunday_departure, ',')) as place
where enrolled_at is not null
  and sunday_departure is not null
  and upper(sunday_departure) <> 'NO'
  and trim(place) <> ''
group by trim(place);

-- ---------------------------------------------------------------------------
-- Ruoli e permessi
--
-- Fino alla 2.4 i ruoli erano una scala (ospite < kiosk < assicurazione <
-- utente < admin < superadmin) e ogni policy chiedeva "almeno il ruolo X".
-- Dalla 2.5 non regge più: il tesoriere vede il Bilancio e non modifica i
-- soci, l'admin modifica i soci e non vede il Bilancio. Nessuno dei due sta
-- "sopra" l'altro. Ogni ruolo ha quindi un elenco di permessi, scritto in un
-- punto solo (role_permissions), e le policy chiedono un permesso (can()).
-- Dalla 2.6 l'elenco lo sceglie il superadmin (tabella role_grants, pagina
-- Gestione > Ruoli); qui sotto la divisione di partenza.
--
--   superadmin    — tutto, più "vedi come" (view_as) per provare il sito con
--                   gli occhi di un altro ruolo.
--   admin         — soci (iscrizioni e modifiche), pagamenti, Riepilogo
--                   della stagione in corso, pannello gite, tessere riservate.
--   tesoriere     — pagamenti, Riepilogo con le stagioni chiuse, Bilancio.
--                   I soci li legge ma non li modifica.
--   assicurazione — solo codice fiscale e liste dei tesserati, dalle
--                   funzioni insurance_*: non ha accesso alla tabella members.
--   gite          — a schermo "Utente": ricerca soci e pannello gite dal
--                   telefono (segna le gite, vende un abbonamento).
--   social        — pagina Social: post e campagne degli sponsor.
--
-- Permessi:
--   soci       members in scrittura, abbonamenti dal form Soci
--   pagamenti  pagina Pagamenti (settle_household)
--   riepilogo  pagina Riepilogo ed Excel dei tesserati
--   storico    stagioni chiuse (season_history, season_breakdown)
--   bilancio   movimenti e saldo banca
--   gite       ricerca soci e pannello gite (use_trip, cancel_trip, add_pass)
--   polizze    liste dell'assicurazione e codice fiscale dei tesserati
--   social     post, campagne e sponsor
--   gestione   Amministrazione (chiusura stagione), Utenti, Impostazioni,
--              togliere un socio dalla stagione
--
-- Non esistono più 'ospite' e 'kiosk'. Un account senza riga in profiles non
-- può fare niente: è così che nasce un account nuovo (lo crea il pannello
-- Utenti, che subito dopo gli dà il ruolo scelto) ed è così che resta chi
-- viene rimosso. Chi si registrasse da solo con la chiave anon pubblica
-- otterrebbe un account cieco, in elenco fra quelli "senza accesso".
--
-- Il ruolo vive in profiles, non in auth.users, per poterlo leggere/scrivere
-- con RLS normali invece che con l'Admin API (che richiede service_role e non
-- va usata dal browser, vedi docs/ACCOUNT.md).
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  email      text not null,
  role       text not null,
  created_at timestamptz not null default now()
);

-- Il superadmin che guarda il sito come un altro ruolo: current_role()
-- risponde con questo, così policy, pagine e barra si comportano esattamente
-- come per quel ruolo. Vale solo se il ruolo vero è superadmin.
alter table public.profiles add column if not exists view_as text;
-- Nome e cognome di chi usa il sito (dalla 3.47.0): vedi set_my_profile() più sotto. Qui perché my_access() li legge.
alter table public.profiles add column if not exists first_name text
  constraint profiles_first_name_valid check (first_name = btrim(first_name) and length(first_name) between 1 and 60);
alter table public.profiles add column if not exists last_name text
  constraint profiles_last_name_valid check (last_name = btrim(last_name) and length(last_name) between 1 and 60);
alter table public.profiles alter column role drop default;

-- Dalla scala della 2.4 ai ruoli della 2.5. Prima di rimettere il vincolo:
--   utente (volontario: iscrizioni e incassi) → admin, che fa le stesse cose;
--   ospite e kiosk → senza accesso (riga tolta), come un account rimosso.
-- Rieseguite non trovano più niente: il vincolo sotto non ammette quei ruoli.
alter table public.profiles drop constraint if exists profiles_role_valid;
alter table public.profiles drop constraint if exists profiles_view_as_valid;
update public.profiles set role = 'admin' where role = 'utente';
delete from public.profiles where role in ('ospite', 'kiosk');

alter table public.profiles add constraint profiles_role_valid
  check (role in ('gite', 'assicurazione', 'social', 'tesoriere', 'admin', 'superadmin'));
alter table public.profiles add constraint profiles_view_as_valid
  check (view_as in ('gite', 'assicurazione', 'social', 'tesoriere', 'admin'));

comment on table public.profiles is 'Un ruolo per utente Supabase Auth. Senza riga: nessun accesso (account nuovo o rimosso).';
comment on column public.profiles.view_as is 'Solo superadmin: il ruolo con cui sta guardando il sito ("vedi come"). NULL = sé stesso.';

-- Chi smette di essere superadmin smette anche di "vedere come".
create or replace function public.clear_view_as()
returns trigger
language plpgsql
as $$
begin
  if new.role <> 'superadmin' then
    new.view_as := null;
  end if;
  return new;
end;
$$;

drop trigger if exists clear_view_as on public.profiles;
create trigger clear_view_as
  before insert or update on public.profiles
  for each row execute function public.clear_view_as();

-- Fino alla 2.4 ogni account nuovo nasceva con una riga 'ospite'. Adesso
-- nasce senza riga: stesso effetto (non vede niente), un ruolo in meno.
drop trigger if exists on_auth_user_created on auth.users;
drop function if exists public.handle_new_profile();

-- Fotografia una tantum: chi ha già un account oggi è il direttivo, che ha
-- già accesso pieno. Non li retrocede al ruolo minimo dei nuovi login.
--
-- "where not exists" la limita alla primissima esecuzione, quando profiles è
-- ancora vuota. Senza, riguarderebbe anche chi è stato rimosso dal pannello
-- Utenti — la rimozione cancella la riga profiles, non l'account Auth — e un
-- rilancio dello script rimetterebbe in gioco come admin proprio le persone a
-- cui l'accesso era stato tolto.
insert into public.profiles (user_id, email, role)
select id, email, 'admin' from auth.users
where not exists (select 1 from public.profiles)
on conflict (user_id) do nothing;

-- Nessuno è superadmin subito dopo questa migration: va promosso a mano,
-- vedi docs/ACCOUNT.md ("Promuovere il primo superadmin").

-- Il ruolo con cui la richiesta va trattata: quello "visto come" per il
-- superadmin che lo ha scelto, altrimenti il ruolo vero. Null senza riga.
--
-- security definer NON e' opzionale qui: la policy profiles_select_all qui
-- sotto chiama can(), che chiama questa funzione, che rilegge profiles, che
-- rivaluta le policy... Con security invoker ogni lettura di un ruolo finisce
-- in ricorsione infinita ("stack depth limit exceeded") appena la RLS e'
-- attiva, cioe' per ogni utente reale (il test come superuser postgres non lo
-- vede: il superuser bypassa la RLS). Da definer la funzione gira come
-- proprietario della tabella e la RLS di profiles non si applica, quindi la
-- catena si ferma. Legge comunque solo la riga di auth.uid().
create or replace function public.current_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when p.role = 'superadmin' and p.view_as is not null then p.view_as else p.role end
    from public.profiles p
   where p.user_id = auth.uid();
$$;

comment on function public.current_role is 'Ruolo con cui trattare la richiesta corrente ("vedi come" compreso), o null.';

-- I permessi di partenza di ogni ruolo: quelli fissi fino alla 2.5. Servono
-- da seme della tabella role_grants e al pulsante "Ripristina" della pagina
-- Ruoli. Il superadmin non c'è: ha sempre tutto (vedi role_permissions).
create or replace function public.default_role_permissions(role text)
returns text[]
language sql
immutable
as $$
  select case role
    when 'admin'         then array['soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe']
    when 'tesoriere'     then array['elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio']
    when 'assicurazione' then array['polizze']
    when 'gite'          then array['cerca', 'gite', 'stampe']
    when 'social'        then array['social']
    else array[]::text[]
  end;
$$;

comment on function public.default_role_permissions is 'Permessi di partenza di un ruolo (quelli fino alla 2.5): seme di role_grants e "Ripristina".';

-- Dalla 2.6 i permessi dei ruoli li sceglie il superadmin (Gestione > Ruoli).
-- Il superadmin e il permesso 'gestione' non stanno nella tabella e i check
-- non li fanno entrare: nessuno può chiudersi fuori o diventare superadmin
-- da qui. Un permesso nuovo di una release futura non va a nessun ruolo
-- finché il superadmin non lo spunta.
-- Il seme si scrive solo quando la tabella nasce: con "on conflict do
-- nothing" ogni riapplicazione dello schema rimetterebbe i permessi tolti.
do $$
begin
  if to_regclass('public.role_grants') is null then
    create table public.role_grants (
      role       text not null check (role in ('admin', 'tesoriere', 'assicurazione', 'gite', 'social')),
      permission text not null check (permission in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'storico',
                                                     'bilancio', 'cerca', 'gite', 'stampe',
                                                     'polizze', 'social')),
      primary key (role, permission)
    );
    insert into public.role_grants (role, permission)
    select r, unnest(public.default_role_permissions(r))
      from unnest(array['admin', 'tesoriere', 'assicurazione', 'gite', 'social']) r;
  end if;
end $$;

-- Dalla 2.8 una voce della barra, un permesso: "gite" apriva Cerca socio, Gite
-- e Stampe, ora sono cerca, gite e stampe. Una volta sola (parte finché manca
-- il check col nome nuovo): chi aveva "gite" riceve anche le altre due, così
-- nessuno perde niente. Riapplicato, lo schema non ridà i permessi che il
-- superadmin ha tolto dopo.
do $$
begin
  if exists (select 1 from pg_constraint where conname = 'role_grants_permission_valid') then
    return;
  end if;
  alter table public.role_grants drop constraint if exists role_grants_permission_check;
  alter table public.role_grants add constraint role_grants_permission_valid
    check (permission in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio',
                          'cerca', 'gite', 'stampe', 'polizze', 'social'));
  insert into public.role_grants (role, permission)
  select g.role, nuovo
    from public.role_grants g, unnest(array['cerca', 'stampe']) nuovo
   where g.permission = 'gite'
  on conflict do nothing;
  -- Un database di prima della 2.8 riceve qui anche l'Elenco soci della 3.8 (il blocco sotto non parte più,
  -- perché questo check lo conosce già): come lì, a chi ha soci o riepilogo.
  insert into public.role_grants (role, permission)
  select distinct g.role, 'elenco'
    from public.role_grants g
   where g.permission in ('soci', 'riepilogo')
  on conflict do nothing;
end $$;

-- Dalla 3.8 l'Elenco soci ha un permesso suo, «elenco». Una volta sola (parte finché il check non lo conosce):
-- chi lo apriva nella 3.7, cioè chi ha soci o riepilogo, lo riceve, così nessuno lo perde. Riapplicato, lo
-- schema non lo ridà a chi il superadmin lo ha tolto dopo.
do $$
begin
  if pg_get_constraintdef((select oid from pg_constraint where conname = 'role_grants_permission_valid')) like '%elenco%' then
    return;
  end if;
  alter table public.role_grants drop constraint role_grants_permission_valid;
  alter table public.role_grants add constraint role_grants_permission_valid
    check (permission in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio',
                          'cerca', 'gite', 'stampe', 'polizze', 'social'));
  insert into public.role_grants (role, permission)
  select distinct g.role, 'elenco'
    from public.role_grants g
   where g.permission in ('soci', 'riepilogo')
  on conflict do nothing;
end $$;

-- Nessuna policy: si legge e si scrive solo con le funzioni qui sotto.
alter table public.role_grants enable row level security;

-- Chi ha cambiato i permessi, quando e cosa: la pagina Ruoli mostra le ultime modifiche.
create table if not exists public.role_grant_changes (
  id         bigint generated always as identity primary key,
  changed_at timestamptz not null default clock_timestamp(),
  changed_by text,
  role       text not null,
  added      text[] not null default '{}',
  removed    text[] not null default '{}'
);
alter table public.role_grant_changes enable row level security;

-- I permessi di un ruolo: li leggono can() per le policy e my_access() per le
-- pagine. Stesso ordine di prima (quello della barra). Definer perché la
-- tabella non ha policy: chiunque la chiami ottiene la stessa risposta.
create or replace function public.role_permissions(role text)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when role_permissions.role = 'superadmin' then
      array['soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite', 'stampe', 'polizze', 'social', 'gestione']
    else coalesce((
      select array_agg(g.permission order by array_position(
               array['soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite', 'stampe', 'polizze', 'social'],
               g.permission))
        from public.role_grants g
       where g.role = role_permissions.role), array[]::text[])
  end;
$$;

comment on function public.role_permissions is 'Permessi di un ruolo: superadmin tutto, gli altri da role_grants. Lo usano can() e my_access().';

-- Cambio della password al primo accesso (dalla 2.7). Gli account nascono
-- tutti con la stessa password iniziale (web/utenti.html), quindi chi entra
-- per la prima volta deve sceglierne una sua prima di vedere qualunque pagina.
-- Una riga qui = password ancora da cambiare. La mette il database quando
-- nasce un account (o quando il superadmin la riporta a quella iniziale, vedi
-- reset_password) e la toglie solo lui, quando la password in auth.users
-- cambia davvero: dal browser non si toglie. Gli account che c'erano prima di
-- questa tabella non hanno riga, cioè contano come password già cambiata.
create table if not exists public.pending_password_changes (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

-- Nessuna policy: la leggono can() e my_access() e la scrivono i trigger più sotto.
alter table public.pending_password_changes enable row level security;

comment on table public.pending_password_changes is 'Account che devono ancora cambiare la password iniziale. Senza riga: già cambiata.';

-- true se la sessione di chi chiama è nata da un accesso con Google (dalla 3.4) e non con la password: lo
-- dice il token di Supabase («amr», il metodo di accesso). L'obbligo di cambiare la password iniziale
-- serve perché quella password è pubblica; chi entra con Google non la usa, quindi per lui non vale,
-- mentre la stessa password resta bloccata per chiunque provi a entrare con quella.
create or replace function public.signed_in_with_oauth()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(auth.jwt() -> 'amr' @> '[{"method": "oauth"}]'::jsonb, false);
$$;

comment on function public.signed_in_with_oauth is 'true se la sessione di chi chiama viene da un accesso con Google (amr oauth) e non dalla password.';

-- true se chi ha fatto la richiesta ha almeno uno dei permessi passati.
-- Nelle policy va scritta dentro una select, `(select public.can('soci'))`:
-- così Postgres la calcola una volta per query e non per ognuna delle
-- migliaia di righe di members.
create or replace function public.can(variadic perms text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  -- Con la password iniziale ancora da cambiare, nessun permesso: è pubblica (nel
  -- repository), e l'obbligo di cambiarla lo facevano solo le pagine, non l'API.
  select coalesce(public.role_permissions(public.current_role()) && perms, false)
     and (public.signed_in_with_oauth()
          or not exists (select 1 from public.pending_password_changes c where c.user_id = auth.uid()));
$$;

comment on function public.can is 'true se il ruolo di chi chiama (vedi come compreso) ha almeno uno dei permessi e ha già cambiato la password iniziale, o è entrato con Google.';

-- I nomi delle voci della barra (dalla 2.8), scelti dal superadmin in Gestione
-- > Ruoli: la chiave è il permesso della voce. Una voce senza riga tiene il
-- nome scritto nelle pagine. Al massimo 20 lettere: la barra deve stare sul
-- telefono. Li leggono tutti i collegati, perché tutti vedono la barra.
create table if not exists public.nav_labels (
  key   text primary key check (key in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe',
                                        'polizze', 'bilancio', 'social', 'gestione')),
  label text not null check (label = btrim(label) and length(label) between 1 and 20)
);

comment on table public.nav_labels is 'Nomi delle voci della barra scelti dal superadmin; senza riga vale il nome scritto nelle pagine.';

-- Il check scritto nel create table non cambia su una tabella che c'è già: dalla 3.8 anche «elenco».
alter table public.nav_labels drop constraint if exists nav_labels_key_check;
alter table public.nav_labels add constraint nav_labels_key_check
  check (key in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe', 'polizze', 'bilancio', 'social', 'gestione'));

alter table public.nav_labels enable row level security;
drop policy if exists nav_labels_select on public.nav_labels;
drop policy if exists nav_labels_write  on public.nav_labels;
create policy nav_labels_select on public.nav_labels
  for select to authenticated using (true);
create policy nav_labels_write on public.nav_labels
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- (La tabella pending_password_changes è più sopra, prima di can() che la legge.)

-- Definer: le scritture su auth.users le fa l'utente di Supabase Auth, che
-- su questa tabella non ha diritti.
create or replace function public.require_password_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.pending_password_changes (user_id) values (new.id) on conflict do nothing;
  return null;
end;
$$;

create or replace function public.password_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.pending_password_changes p where p.user_id = new.id;
  return null;
end;
$$;

drop trigger if exists require_password_change on auth.users;
create trigger require_password_change
  after insert on auth.users
  for each row execute function public.require_password_change();

drop trigger if exists password_changed on auth.users;
create trigger password_changed
  after update of encrypted_password on auth.users
  for each row when (old.encrypted_password is distinct from new.encrypted_password)
  execute function public.password_changed();

-- Quello che serve alle pagine per disegnare barra e contenuto: email, nome (dalla 3.47.1), ruolo
-- con cui si sta guardando, ruolo vero, permessi e se la password è ancora
-- da cambiare. Una chiamata sola. Il drop serve perché le colonne restituite
-- sono cambiate nella 2.7 e nella 3.47.1 (create or replace non lo permette); i permessi li
-- ridà il blocco "revoke/grant" più sotto.
drop function if exists public.my_access();
create function public.my_access()
returns table (email text, role text, real_role text, permissions text[], change_password boolean, first_name text, last_name text)
language sql
stable
security definer
set search_path = ''
as $$
  select p.email, public.current_role(), p.role, public.role_permissions(public.current_role()),
         not public.signed_in_with_oauth()
           and exists (select 1 from public.pending_password_changes c where c.user_id = p.user_id),
         p.first_name, p.last_name
    from public.profiles p
   where p.user_id = auth.uid();
$$;

comment on function public.my_access is 'Email, nome, ruolo effettivo, ruolo vero, permessi di chi è collegato e se deve cambiare la password.';

-- "Vedi come": solo il superadmin, controllato sul ruolo VERO. Così tornare
-- sé stessi (null) funziona sempre, anche mentre si guarda come un ruolo che
-- non potrebbe fare niente.
create or replace function public.set_view_as(role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select p.role from public.profiles p where p.user_id = auth.uid()) is distinct from 'superadmin' then
    raise exception 'Solo un superadmin può vedere il sito come un altro ruolo.';
  end if;
  update public.profiles p
     set view_as = nullif(set_view_as.role, 'superadmin')
   where p.user_id = auth.uid();
end;
$$;

comment on function public.set_view_as is 'Superadmin: guarda il sito come un altro ruolo (null o superadmin per tornare sé stesso).';

alter table public.profiles enable row level security;

drop policy if exists profiles_select_own        on public.profiles;
drop policy if exists profiles_select_superadmin on public.profiles;
drop policy if exists profiles_update_superadmin on public.profiles;
drop policy if exists profiles_delete_superadmin on public.profiles;
drop policy if exists profiles_select_all        on public.profiles;
drop policy if exists profiles_update            on public.profiles;
drop policy if exists profiles_delete            on public.profiles;

-- Ognuno legge la propria riga; chi ha il permesso gestione le legge e le
-- modifica tutte per gestire i ruoli altrui. L'insert passa solo da
-- restore_account(): niente policy insert, quindi è bloccato di default.
create policy profiles_select_own on public.profiles
  for select to authenticated using (user_id = auth.uid());

create policy profiles_select_all on public.profiles
  for select to authenticated using ((select public.can('gestione')));

create policy profiles_update on public.profiles
  for update to authenticated
  using ((select public.can('gestione')))
  with check ((select public.can('gestione')));

-- Rimuovere un utente dal pannello Utenti cancella la sua riga qui: senza
-- ruolo current_role() torna null e ogni policy lo nega, quindi l'accesso è
-- revocato anche se l'account Auth resta in piedi.
create policy profiles_delete on public.profiles
  for delete to authenticated using ((select public.can('gestione')));

-- Gli account senza riga profiles: quelli appena creati e quelli rimossi dal
-- pannello Utenti. Security definer perché auth.users non è leggibile dal
-- browser; entrambe rispondono solo a chi ha gestione e restituiscono solo id
-- ed email.
create or replace function public.accounts_without_role()
returns table (user_id uuid, email text)
language sql
stable
security definer
set search_path = ''
as $$
  select u.id, u.email::text
    from auth.users u
   where public.can('gestione')
     and not exists (select 1 from public.profiles p where p.user_id = u.id)
   order by u.email;
$$;

comment on function public.accounts_without_role is 'Account Auth senza riga profiles (nuovi o rimossi dal pannello Utenti). Solo superadmin.';

-- Dà l'accesso, con il ruolo scelto, a un account che non ce l'ha: appena
-- creato dal pannello Utenti, o rimosso in precedenza. Su un account che ha
-- già un ruolo lo cambia. Il ruolo lo controlla il vincolo profiles_role_valid.
create or replace function public.restore_account(user_id uuid, role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('gestione') then
    raise exception 'Solo un superadmin può dare l''accesso a un account.';
  end if;

  insert into public.profiles (user_id, email, role)
  select u.id, u.email, restore_account.role
    from auth.users u
   where u.id = restore_account.user_id
  on conflict on constraint profiles_pkey do update set role = excluded.role;

  if not found then
    raise exception 'Account non trovato: ricarica la pagina.';
  end if;
end;
$$;

comment on function public.restore_account is 'Dà l''accesso con il ruolo scelto a un account senza ruolo (nuovo o rimosso). Solo superadmin.';

-- Elimina per sempre un account già rimosso. Gira come proprietario
-- (postgres), l'unico che può cancellare da auth.users: con l'account se ne
-- vanno a cascata sessioni, identità e la riga profiles.
--
-- Solo su un account già senza ruolo: prima Rimuovi, poi Elimina. Così un
-- clic sbagliato non cancella un account attivo, e il superadmin non può
-- eliminare sé stesso (la sua riga non si rimuove, vedi web/utenti.html).
create or replace function public.delete_account(user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('gestione') then
    raise exception 'Solo un superadmin può eliminare un account.';
  end if;

  if exists (select 1 from public.profiles p where p.user_id = delete_account.user_id) then
    raise exception 'Si elimina solo un account già rimosso: prima premi Rimuovi.';
  end if;

  delete from auth.users u where u.id = delete_account.user_id;
  if not found then
    raise exception 'Account non trovato: ricarica la pagina.';
  end if;
end;
$$;

comment on function public.delete_account is 'Elimina per sempre un account Auth già rimosso dal pannello Utenti (senza riga profiles). Solo superadmin.';

-- Chi ha dimenticato la password: il superadmin la riporta a quella iniziale
-- (la passa il pannello Utenti, che la conosce) e al prossimo accesso la
-- persona deve sceglierne una nuova. Scrive l'hash bcrypt in auth.users come
-- lo scrive Supabase Auth: niente Admin API, quindi niente service_role.
-- La riga in pending_password_changes va messa dopo l'update, che l'ha
-- appena tolta (trigger password_changed).
create or replace function public.reset_password(user_id uuid, password text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('gestione') then
    raise exception 'Solo un superadmin può reimpostare una password.';
  end if;
  if length(coalesce(reset_password.password, '')) < 8 then
    raise exception 'La password deve avere almeno 8 caratteri.';
  end if;

  update auth.users u
     set encrypted_password = extensions.crypt(reset_password.password, extensions.gen_salt('bf', 10))
   where u.id = reset_password.user_id;
  if not found then
    raise exception 'Account non trovato: ricarica la pagina.';
  end if;

  insert into public.pending_password_changes (user_id) values (reset_password.user_id)
  on conflict do nothing;
end;
$$;

comment on function public.reset_password is 'Riporta la password di un account a quella data e obbliga a cambiarla al prossimo accesso. Solo superadmin.';

-- Pagina Ruoli: per ogni ruolo configurabile i permessi di adesso e quelli
-- di partenza (per "Ripristina"). Solo superadmin.
create or replace function public.role_grants_matrix()
returns table (role text, permissions text[], defaults text[])
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.can('gestione') then
    raise exception 'Solo un superadmin vede i permessi dei ruoli.';
  end if;
  return query
    select r.nome, public.role_permissions(r.nome), public.default_role_permissions(r.nome)
      from unnest(array['admin', 'tesoriere', 'assicurazione', 'gite', 'social'])
           with ordinality as r(nome, n)
     order by r.n;
end;
$$;

comment on function public.role_grants_matrix is 'Permessi attuali e di partenza dei ruoli configurabili. Solo superadmin.';

-- Salva la matrice in una volta: {"gite": ["gite", "soci"], ...}. I ruoli
-- assenti non cambiano. Tutto o niente: un valore sbagliato annulla tutto.
-- Ogni ruolo cambiato lascia una riga in role_grant_changes.
create or replace function public.set_role_grants(grants jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  ruolo  text;
  valore jsonb;
  nuovi  text[];
  vecchi text[];
  chi    text;
begin
  if not public.can('gestione') then
    raise exception 'Solo un superadmin può cambiare i permessi dei ruoli.';
  end if;
  if jsonb_typeof(set_role_grants.grants) is distinct from 'object' then
    raise exception 'Matrice dei permessi non valida: ricarica la pagina.';
  end if;

  select p.email into chi from public.profiles p where p.user_id = auth.uid();

  for ruolo, valore in select * from jsonb_each(set_role_grants.grants) loop
    if ruolo not in ('admin', 'tesoriere', 'assicurazione', 'gite', 'social') then
      raise exception 'Il ruolo % non si configura da qui.', ruolo;
    end if;
    if jsonb_typeof(valore) is distinct from 'array' then
      raise exception 'Permessi del ruolo % non validi: ricarica la pagina.', ruolo;
    end if;
    nuovi := array(select distinct jsonb_array_elements_text(valore));
    if exists (select 1 from unnest(nuovi) x
                where x not in ('soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio',
                                'cerca', 'gite', 'stampe', 'polizze', 'social')) then
      raise exception 'Permesso non assegnabile al ruolo % (Gestione resta del superadmin).', ruolo;
    end if;

    vecchi := public.role_permissions(ruolo);
    continue when vecchi @> nuovi and nuovi @> vecchi;

    delete from public.role_grants g where g.role = ruolo and g.permission <> all (nuovi);
    insert into public.role_grants (role, permission)
    select ruolo, x from unnest(nuovi) x
    on conflict do nothing;

    insert into public.role_grant_changes (changed_by, role, added, removed)
    values (chi, ruolo,
            array(select unnest(nuovi) except select unnest(vecchi)),
            array(select unnest(vecchi) except select unnest(nuovi)));
  end loop;
end;
$$;

comment on function public.set_role_grants is 'Salva i permessi dei ruoli configurabili, tutto o niente, con il registro. Solo superadmin.';

-- Le ultime modifiche ai permessi, per la pagina Ruoli. Solo superadmin.
create or replace function public.role_grant_history()
returns table (changed_at timestamptz, changed_by text, role text, added text[], removed text[])
language sql
stable
security definer
set search_path = ''
as $$
  select c.changed_at, c.changed_by, c.role, c.added, c.removed
    from public.role_grant_changes c
   where public.can('gestione')
   order by c.changed_at desc, c.id desc
   limit 20;
$$;

comment on function public.role_grant_history is 'Ultime 20 modifiche ai permessi dei ruoli. Solo superadmin.';

-- Chi entra con Google e ha ancora la password iniziale (pubblica, nel repository): la si sostituisce con
-- una casuale che nessuno conosce. Senza questo la password iniziale resterebbe valida per sempre, perché
-- chi entra con Google non la cambia mai, e chiunque la conosca potrebbe entrare con quella e cambiarla al
-- posto del titolare. Il trigger password_changed toglie l'obbligo. Con una sessione nata dalla password
-- non fa niente. Se poi serve la password, il superadmin la reimposta dal pannello Utenti.
create or replace function public.retire_initial_password()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.signed_in_with_oauth() then
    return;
  end if;
  update auth.users u
     set encrypted_password = extensions.crypt(encode(extensions.gen_random_bytes(32), 'base64'), extensions.gen_salt('bf', 10))
   where u.id = auth.uid()
     and exists (select 1 from public.pending_password_changes c where c.user_id = u.id);
end;
$$;

comment on function public.retire_initial_password is 'Entrato con Google: sostituisce la password iniziale ancora da cambiare con una casuale. Con la password non fa niente.';

-- Supabase dà execute ad anon di default: senza login le funzioni non
-- farebbero comunque niente, ma la porta resta chiusa.
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.can(text[])', 'public.my_access()', 'public.set_view_as(text)',
    'public.signed_in_with_oauth()', 'public.retire_initial_password()',
    'public.accounts_without_role()', 'public.restore_account(uuid, text)',
    'public.delete_account(uuid)', 'public.reset_password(uuid, text)', 'public.role_permissions(text)',
    'public.role_grants_matrix()', 'public.set_role_grants(jsonb)',
    'public.role_grant_history()'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke all on function %s from anon', f);
    end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Chi può vedere/scegliere una voce di listino. Vale solo per
-- category='TESSERA' (es. "TESSERA DIRETTIVO" a min_role='admin'); le altre
-- categorie restano a 'utente', cioè visibili a chiunque possa vedere il
-- listino. Il vincolo prices_min_role_only_card lo impone: prima valeva per
-- gli abbonamenti, e un abbonamento rimasto riservato da allora torna a
-- 'utente' qui sotto invece di far fallire lo script.
--
-- I valori sono quelli della scala della 2.4 e restano per non riscrivere il
-- listino: 'utente' = chiunque iscriva soci, 'admin' = admin e superadmin,
-- 'superadmin' = solo superadmin. Li interpreta card_allowed().
alter table public.prices add column if not exists min_role text not null default 'utente';

alter table public.prices drop constraint if exists prices_min_role_valid;
alter table public.prices add constraint prices_min_role_valid
  check (min_role in ('utente', 'admin', 'superadmin'));

update public.prices set min_role = 'utente'
 where category <> 'TESSERA' and min_role <> 'utente';

alter table public.prices drop constraint if exists prices_min_role_only_card;
alter table public.prices add constraint prices_min_role_only_card
  check (category = 'TESSERA' or min_role = 'utente');

comment on column public.prices.min_role is 'Chi vede/sceglie questa voce (solo category=TESSERA): utente = tutti, admin = admin e superadmin, superadmin = solo superadmin.';

-- true se chi chiama può assegnare una tessera con quel min_role. La stessa
-- regola la ripete la pagina Soci (allowedCard() in web/shared.js) per
-- non mostrare le voci che il database rifiuterebbe.
create or replace function public.card_allowed(min_role text)
returns boolean
language sql
stable
as $$
  select coalesce(min_role, 'utente') = 'utente'
      or public.current_role() = 'superadmin'
      or public.current_role() = min_role;
$$;

-- Il tablet in negozio (ruolo kiosk) non c'è più, e con lui la sua ricerca.
drop function if exists public.kiosk_search(text[]);
drop view if exists public.members_kiosk_search;

-- ---------------------------------------------------------------------------
-- Assicurazione
--
-- Ogni tesserato va assicurato. L'assicurazione ha tre coperture (Neve Base,
-- Neve Plus, Global Sport, in ordine di copertura e di prezzo) e riceve dal
-- club tre elenchi separati, numerati per tipo e per stagione: "8 Lista Neve
-- Base", "5 Lista Neve Plus", "3 Lista Global Sport". Il tipo lo decide la
-- tessera (prices.insurance), o la voce della presciistica, che la comprende. Chi prepara gli elenchi scarica l'Excel dei
-- nuovi, lo manda e preme "Segna come inviata": è quello, e non lo scarico, a
-- rendere assicurati i soci della lista (members.insurance_list_id). Senza
-- codice fiscale non si assicura: il socio resta fuori finché non lo si
-- scrive. close_season() svuota insurance_list_id: ogni stagione riparte.
--
-- Il ruolo 'assicurazione' non ha policy su members né su insurance_lists:
-- le sue sole porte sono queste funzioni, che danno i campi che servono e
-- scrivono solo il codice fiscale e le liste. Con una policy di update,
-- invece, potrebbe cambiare anche quote e acconti chiamando l'API a mano: la
-- RLS sceglie le righe, non le colonne.
-- ---------------------------------------------------------------------------

-- Le assicurazioni, con nome e prezzo (dalla 2.8). Prima erano tre codici
-- fissi (BASE, PLUS, SPORT), con i nomi scritti nelle pagine e il prezzo
-- dentro quello della tessera. Ora la tessera ha la sua quota e
-- l'assicurazione il suo prezzo: il socio paga la somma (card_price()), a meno
-- che l'assicurazione la paghi il club (prices.insurance_paid, il direttivo).
-- Si aggiungono e si tolgono da Impostazioni; il codice si ricava dal nome e
-- non cambia, perché lo usano le liste già mandate. Niente "attiva": una che
-- non serve più si cancella, e la chiave esterna lo impedisce finché una
-- voce del listino o una lista la usa.
create table if not exists public.insurances (
  code   text primary key check (code ~ '^[A-Z0-9_]+$'),
  name   text not null unique,
  price  numeric(10, 2) not null default 0 check (price >= 0)
);

comment on table public.insurances is 'Assicurazioni date dalle tessere: nome e prezzo, che si somma alla quota della tessera.';

alter table public.insurances enable row level security;
drop policy if exists insurances_select on public.insurances;
drop policy if exists insurances_write  on public.insurances;
create policy insurances_select on public.insurances
  for select to authenticated using ((select public.can('soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe', 'polizze')));
create policy insurances_write on public.insurances
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- Sci club affiliati (dalla 3.12, 23/11/2026): club che si sono uniti al nostro, come lo Sci Club Moncalvo. I loro
-- soci li tesseriamo noi e l'incasso è nostro, quindi il bilancio non cambia: il club serve solo a sapere da dove
-- arriva il socio (members.club_id), nel Riepilogo e nell'Elenco soci. L'elenco si scrive in Impostazioni.
create table if not exists public.affiliated_clubs (
  id    bigint generated always as identity primary key,
  name  text not null unique check (btrim(name) <> '')
);

comment on table public.affiliated_clubs is 'Sci club affiliati da cui può arrivare un socio (Sci club di provenienza della scheda).';

alter table public.affiliated_clubs enable row level security;
drop policy if exists affiliated_clubs_select on public.affiliated_clubs;
drop policy if exists affiliated_clubs_write  on public.affiliated_clubs;
-- Dalla 3.47.0 ogni permesso: chi è collegato sceglie il suo sci club in «Profilo personale».
create policy affiliated_clubs_select on public.affiliated_clubs
  for select to authenticated using ((select public.can('soci', 'elenco', 'pagamenti', 'riepilogo', 'storico', 'bilancio', 'cerca', 'gite',
    'stampe', 'polizze', 'social', 'gestione')));
create policy affiliated_clubs_write on public.affiliated_clubs
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- Un club che ha ancora soci non si elimina (restrict): prima si tolgono dai soci, o si rinomina.
-- La chiusura della stagione non lo azzera: chi arriva da un club ci resta anche l'anno dopo.
alter table public.members add column if not exists club_id bigint references public.affiliated_clubs (id) on delete restrict;
create index if not exists members_club_id_idx on public.members (club_id) where club_id is not null;
comment on column public.members.club_id is 'Sci club affiliato da cui arriva il socio; vuoto per i soci del Don Bosco.';

-- Nome, cognome e sci club di chi usa il sito (dalla 3.47.0): li scrive lui in «Profilo personale» e firmano i messaggi ai
-- soci, come il sollecito dei Pagamenti. Vuoto lo sci club: Don Bosco, come per i soci.
alter table public.profiles add column if not exists club_id bigint references public.affiliated_clubs (id) on delete restrict;

-- Definer: ognuno scrive solo questi tre campi della sua riga; una policy di update gli lascerebbe cambiare anche il ruolo.
create or replace function public.set_my_profile(first_name text, last_name text, club_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(btrim(set_my_profile.first_name), '') = '' or coalesce(btrim(set_my_profile.last_name), '') = '' then
    raise exception 'Scrivere nome e cognome.';
  end if;
  -- Con la password iniziale, che è pubblica, non si scrive niente: come can().
  update public.profiles p
     set first_name = btrim(set_my_profile.first_name), last_name = btrim(set_my_profile.last_name), club_id = set_my_profile.club_id
   where p.user_id = auth.uid()
     and (public.signed_in_with_oauth()
          or not exists (select 1 from public.pending_password_changes c where c.user_id = p.user_id));
  if not found then
    raise exception 'Account senza accesso o con la password iniziale ancora da cambiare.';
  end if;
end;
$$;

comment on function public.set_my_profile is 'Chi è collegato scrive il proprio nome, cognome e sci club (vuoto: Don Bosco).';
revoke all on function public.set_my_profile(text, text, bigint) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.set_my_profile(text, text, bigint) from anon;
  end if;
end $$;
grant execute on function public.set_my_profile(text, text, bigint) to authenticated;

-- Il tipo di assicurazione di ogni tessera; vuoto = la tessera non assicura
-- (SOLO TESSERA, SCONTATA - NO ASSICURAZIONE). La scontata dei nati prima del
-- 1947 ha la Base, il direttivo la Global Sport, la più completa.
-- Le agevolazioni famiglia hanno anche loro la colonna; la presciistica no: dal
-- 5/11/2026 l'assicurazione la sceglie il socio (members.preski_insurance).
alter table public.prices add column if not exists insurance text;

comment on column public.prices.insurance is 'Tessere e agevolazioni: assicurazione che dà (insurances.code); vuoto = nessuna.';

-- L'assicurazione scelta per il socio (members.insurance, 21/10/2026), tolta il
-- giorno dopo; dal 5/11/2026 c'è members.preski_insurance, più sotto.
alter table public.members drop column if exists insurance;

-- Una volta sola, al passaggio alle assicurazioni a parte (14/10/2026): le due
-- assicurazioni decise col direttivo, la Neve Plus tolta insieme alla sua
-- tessera, e le tessere che passano dal prezzo con l'assicurazione dentro alla
-- sola quota. Parte solo se manca insurance_paid: rieseguito non toglie di
-- nuovo l'assicurazione dai prezzi.
do $$
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'prices' and column_name = 'insurance_paid') then
    return;
  end if;
  alter table public.prices add column insurance_paid boolean not null default true;
  insert into public.insurances (code, name, price) values
    ('BASE', 'Global Neve Base', 20), ('SPORT', 'Global Neve Sport', 45)
  on conflict (code) do nothing;
  -- Le tessere del listino hanno il tipo nel nome. Solo quelle ancora senza
  -- tipo: uno scritto a mano non si tocca. Una volta sola: poi lo decide
  -- Impostazioni, anche "nessuna".
  update public.prices p set insurance = i.code
    from public.insurances i
   where p.category = 'TESSERA' and p.insurance is null
     and upper(p.name) not like '%NO ASSICURAZIONE%'
     and i.code = case
           when p.name = 'TESSERA DIRETTIVO' or upper(p.name) like '%GLOBAL SPORT%' then 'SPORT'
           when upper(p.name) like '%NEVE BASE%' then 'BASE'
         end;
  delete from public.prices p
   where p.category = 'TESSERA' and p.insurance = 'PLUS'
     and not exists (select 1 from public.members m where m.card_type = p.name);
  update public.prices set insurance = null, active = false where insurance = 'PLUS';
  update public.prices p set price = greatest(p.price - i.price, 0)
    from public.insurances i
   where p.category = 'TESSERA' and p.insurance = i.code and p.price > 0;
  -- Il direttivo ha la Global Sport ma non la paga: la sua tessera costa 0.
  update public.prices set insurance_paid = false
   where category = 'TESSERA' and insurance is not null and price = 0;
end $$;

comment on column public.prices.insurance_paid is 'Tessere: false = l''assicurazione la paga il club (il direttivo) e non si somma alla quota.';

-- Il vincolo su chi può avere l'assicurazione (prices_insurance_valid) sta più sotto,
-- dopo aver tolto quella dalle voci della presciistica.
alter table public.prices drop constraint if exists prices_insurance_valid;
alter table public.prices drop constraint if exists prices_insurance_fkey;
alter table public.prices add constraint prices_insurance_fkey
  foreign key (insurance) references public.insurances (code);

-- Agevolazioni famiglia (dal 21/10/2026): al posto della tessera, le sceglie il
-- capofamiglia e coprono lui e i familiari a carico. Le persone si leggono dal
-- nome ("3 PERSONE CON ASSICURAZIONE"), come i viaggi degli abbonamenti, e il
-- socio paga la quota più l'assicurazione di ognuna (card_price()). Sempre dal
-- nome, anche rinominando: le persone le dice lui.
alter table public.prices add column if not exists people int;

comment on column public.prices.people is 'Agevolazioni famiglia: quante persone copre (dal nome, "3 PERSONE"). NULL per le altre voci.';

create or replace function public.fill_family_people()
returns trigger
language plpgsql
as $$
begin
  new.people := case when new.category = 'FAMIGLIA'
                     then nullif(substring(upper(new.name) from '(\d+)\s*PERSON'), '')::int end;
  return new;
end;
$$;

drop trigger if exists fill_family_people on public.prices;
create trigger fill_family_people
  before insert or update on public.prices
  for each row execute function public.fill_family_people();

update public.prices set name = name where category = 'FAMIGLIA' and people is null;

alter table public.prices drop constraint if exists prices_people_valid;
alter table public.prices add constraint prices_people_valid
  check (people is null or (category = 'FAMIGLIA' and people > 0));

-- O la tessera o l'agevolazione: l'agevolazione comprende la tessera.
alter table public.members drop constraint if exists members_card_or_family;
alter table public.members add constraint members_card_or_family
  check (card_type is null or family_discount is null);

-- Una volta sola (21/10/2026): le agevolazioni «CON ASSICURAZIONE» passano dal
-- prezzo con dentro la Base (3 persone 110) alla quota più la Base per persona
-- (50 + 3 × 20), e arriva la presciistica solo corso per chi è coperto
-- dall'agevolazione (90 − 40 della tessera con la Base). Parte solo se nessuna
-- agevolazione ha già un'assicurazione: rieseguito non tocca i prezzi.
do $$
declare
  base numeric;
begin
  select price into base from public.insurances where code = 'BASE';
  if base is null
     or exists (select 1 from public.prices where category = 'FAMIGLIA' and insurance is not null)
     or not exists (select 1 from public.prices where category = 'FAMIGLIA' and upper(name) like '%CON ASSICURAZIONE%') then
    return;
  end if;
  update public.prices set price = price - people * base, insurance = 'BASE'
   where category = 'FAMIGLIA' and upper(name) like '%CON ASSICURAZIONE%'
     and people is not null and price >= people * base;
  insert into public.prices (category, name, price)
  values ('PRESCIISTICA', 'CORSO PRESCIISTICA - FAMIGLIA', 50)
  on conflict (category, name) do nothing;
end $$;

-- Prezzi in euro interi o con i 50 centesimi (22/10/2026, regola di tutto il
-- sito; prima solo interi): altri centesimi scritti per sbaglio sballerebbero
-- i totali.
alter table public.prices drop constraint if exists prices_price_valid;
alter table public.prices add constraint prices_price_valid
  check (price >= 0 and price * 2 = trunc(price * 2));
alter table public.insurances drop constraint if exists insurances_price_valid;
alter table public.insurances add constraint insurances_price_valid
  check (price >= 0 and price * 2 = trunc(price * 2));

-- Quello che paga il socio per una voce del listino: il prezzo, più quello
-- dell'assicurazione se la tessera ne dà una e non la paga il club (per ogni
-- persona, nelle agevolazioni famiglia). Prende la
-- riga intera: così PostgREST la offre come colonna calcolata
-- (select=price:card_price), e le pagine non devono rifare la somma.
create or replace function public.card_price(p public.prices)
returns numeric(10, 2)
language sql
stable
set search_path = ''
as $$
  select (p.price + coalesce((select i.price from public.insurances i
                               where i.code = p.insurance and p.insurance_paid), 0)
                    * coalesce(p.people, 1))::numeric(10, 2);
$$;

comment on function public.card_price(public.prices) is 'Prezzo che paga il socio: quota più assicurazione (per persona, nelle agevolazioni), se la paga lui.';

revoke all on function public.card_price(public.prices) from public;
grant execute on function public.card_price(public.prices) to authenticated;

-- La presciistica slegata dall'assicurazione (5/11/2026). La voce del listino dice
-- solo il corso, che comprende la tessera; l'assicurazione la sceglie il socio
-- (members.preski_insurance: nessuna, Base o Sport) e si somma alla voce. Con
-- l'assicurazione dentro la voce non si poteva togliere, e chi non la voleva finiva
-- lo stesso nell'elenco da assicurare. La voce della famiglia resta «solo corso»
-- (prices.course_only): niente tessera e niente assicurazione, le dà l'agevolazione.
alter table public.prices add column if not exists course_only boolean not null default false;
comment on column public.prices.course_only is 'Presciistica: true = solo il corso, per chi è coperto dall''agevolazione famiglia; false = comprende la tessera.';

alter table public.members add column if not exists preski_insurance text;
comment on column public.members.preski_insurance is 'Assicurazione scelta con la presciistica (insurances.code); vuoto = nessuna. Esclusiva con tessera e agevolazione.';
alter table public.members drop constraint if exists members_preski_insurance_fkey;
alter table public.members add constraint members_preski_insurance_fkey
  foreign key (preski_insurance) references public.insurances (code);

-- Una volta sola: parte finché una voce della presciistica ha ancora l'assicurazione.
-- I soci la portano sul campo nuovo e lasciano la tessera, che era un doppione; la
-- voce con la Total Sport (75 + 45) si spegne, ora è la voce unica più la Sport (70 +
-- 45). I totali non si toccano: quello fatto pagare vale.
do $$
begin
  if not exists (select 1 from public.prices where category = 'PRESCIISTICA' and insurance is not null) then
    return;
  end if;
  update public.prices set course_only = true where category = 'PRESCIISTICA' and insurance is null;
  update public.members m set preski_insurance = p.insurance, card_type = null
    from public.prices p
   where p.category = 'PRESCIISTICA' and p.name = m.preski_type
     and p.insurance is not null and m.family_discount is null;
  update public.members set preski_type = 'CORSO PRESCIISTICA'
   where preski_type = 'CORSO PRESCIISTICA - REALE TOTAL SPORT';
  update public.prices set active = false
   where category = 'PRESCIISTICA' and name = 'CORSO PRESCIISTICA - REALE TOTAL SPORT';
  update public.prices set insurance = null where category = 'PRESCIISTICA';
end $$;

alter table public.prices drop constraint if exists prices_insurance_valid;
alter table public.prices add constraint prices_insurance_valid
  check (insurance is null or category in ('TESSERA', 'FAMIGLIA'));
-- Due assicurazioni sulla stessa persona sarebbero un doppione.
alter table public.members drop constraint if exists members_preski_insurance_alone;
alter table public.members add constraint members_preski_insurance_alone
  check (preski_insurance is null or (preski_type is not null and card_type is null and family_discount is null));

-- Quello che paga il socio per la presciistica: la voce più l'assicurazione scelta.
create or replace function public.preski_price(m public.members)
returns numeric
language sql
stable
set search_path = ''
as $$
  select p.price + coalesce((select i.price from public.insurances i where i.code = m.preski_insurance), 0)
    from public.prices p
   where p.category = 'PRESCIISTICA' and p.name = m.preski_type;
$$;

-- Come si legge la presciistica di un socio nei riepiloghi: dice sempre se è assicurata.
create or replace function public.preski_label(m public.members)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when m.preski_insurance is not null
      then m.preski_type || ' + ' || (select i.name from public.insurances i where i.code = m.preski_insurance)
    when exists (select 1 from public.prices p
                  where p.category = 'PRESCIISTICA' and p.name = m.preski_type and not p.course_only)
      then m.preski_type || ' - NO ASSICURAZIONE'
    else m.preski_type
  end;
$$;

comment on function public.preski_price(public.members) is 'Prezzo della presciistica del socio: voce più assicurazione scelta.';
comment on function public.preski_label(public.members) is 'Presciistica del socio con la sua assicurazione, per i riepiloghi.';
revoke all on function public.preski_price(public.members) from public;
revoke all on function public.preski_label(public.members) from public;
grant execute on function public.preski_price(public.members) to authenticated;
grant execute on function public.preski_label(public.members) to authenticated;

-- La tessera compresa nella presciistica (richiesta dell'11/11/2026): quella ordinaria
-- dell'assicurazione scelta, cioè la più cara fra le tessere per tutti con quell'assicurazione
-- (mai la scontata né il direttivo); senza assicurazione, la solo tessera. Nessuna per la
-- presciistica «solo corso», che ha la tessera dall'agevolazione famiglia. È la stessa scelta
-- della colonna Tipo tessera nell'Excel del Riepilogo (coveringCard() in riepilogo.html).
create or replace function public.preski_card(m public.members)
returns text
language sql
stable
set search_path = ''
as $$
  select t.name
    from public.prices p
    join public.prices t on t.category = 'TESSERA' and t.min_role = 'utente'
                        and t.insurance is not distinct from m.preski_insurance
   where p.category = 'PRESCIISTICA' and p.name = m.preski_type and not p.course_only
   order by t.price desc, t.name
   limit 1;
$$;

-- La parte della presciistica senza la tessera compresa: la voce meno la quota della tessera
-- (l'assicurazione va con la tessera, in card_price()). Senza una tessera compresa (solo corso,
-- o nessuna tessera adatta nel listino) resta il prezzo intero, così il totale non cambia.
create or replace function public.preski_course_price(m public.members)
returns numeric
language sql
stable
set search_path = ''
as $$
  select case when c.name is null then public.preski_price(m) else p.price - c.price end
    from public.prices p
    left join public.prices c on c.category = 'TESSERA' and c.name = public.preski_card(m)
   where p.category = 'PRESCIISTICA' and p.name = m.preski_type;
$$;

comment on function public.preski_card(public.members) is 'Tessera compresa nella presciistica del socio: l''ordinaria della sua assicurazione, o la solo tessera.';
comment on function public.preski_course_price(public.members) is 'Prezzo della presciistica senza la tessera compresa (voce meno la quota della tessera).';
revoke all on function public.preski_card(public.members) from public;
revoke all on function public.preski_course_price(public.members) from public;
grant execute on function public.preski_card(public.members) to authenticated;
grant execute on function public.preski_course_price(public.members) to authenticated;

-- Conteggi della presciistica, una riga per voce: solo la parte della presciistica. La tessera
-- compresa, con la sua assicurazione, si conta fra le tessere (card_counts).
create or replace view public.preski_counts as
select
  m.preski_type                                   as name,
  count(*)                                        as count,
  public.preski_course_price(m)                   as price,
  count(*) * public.preski_course_price(m)        as total
from public.members m
where m.enrolled_at is not null
  and m.preski_type is not null
  and upper(m.preski_type) <> 'NO'
group by m.preski_type, public.preski_course_price(m);

-- Conteggi per tipologia, col prezzo che paga il socio (quota più assicurazione):
-- le tessere, le agevolazioni famiglia che le sostituiscono e la tessera compresa
-- nella presciistica, col suo tipo (preski_card()). Una tessera scritta su chi ha
-- anche la presciistica non si conta due volte: vale quella compresa.
create or replace view public.card_counts as
select
  v.name                          as name,
  count(*)                        as count,
  c.price                         as price,
  count(*) * coalesce(c.price, 0) as total
from (
  select m.card_type as name, 'TESSERA' as category
    from public.members m
   where m.enrolled_at is not null
     and m.card_type is not null
     and upper(m.card_type) <> 'NO'
     and not exists (select 1 from public.prices pp
                      where pp.category = 'PRESCIISTICA' and pp.name = m.preski_type and not pp.course_only)
  union all
  select public.preski_card(m), 'TESSERA'
    from public.members m
   where m.enrolled_at is not null and m.preski_type is not null and public.preski_card(m) is not null
  union all
  select m.family_discount, 'FAMIGLIA'
    from public.members m
   where m.enrolled_at is not null and m.family_discount is not null
) v
left join lateral (
  select public.card_price(p)::numeric(10, 2) as price
    from public.prices p
   where p.category = v.category and p.name = v.name
) c on true
group by v.name, c.price;

-- Una lista mandata all'assicurazione. Il numero lo propone la pagina
-- (l'ultimo del tipo più uno) ma si può cambiare: i tre tipi vanno avanti
-- ognuno per conto suo (Base alla 8 mentre la Plus è alla 5). Due liste dello
-- stesso tipo e della stessa stagione non hanno mai lo stesso numero.
create table if not exists public.insurance_lists (
  id         uuid primary key default gen_random_uuid(),
  season     timestamptz not null default public.current_season(),
  kind       text not null references public.insurances (code),
  number     int not null check (number > 0),
  starts_on  date not null default current_date,
  sent_at    timestamptz not null default now(),
  sent_by    uuid default auth.uid(),
  unique (season, kind, number)
);

comment on table public.insurance_lists is 'Liste mandate all''assicurazione: tipo, numero progressivo per tipo e stagione, decorrenza.';

-- Fino alla 2.8 il tipo aveva un check coi tre codici fissi: ora è una chiave
-- esterna sulle assicurazioni.
alter table public.insurance_lists drop constraint if exists insurance_lists_kind_check;
alter table public.insurance_lists drop constraint if exists insurance_lists_kind_fkey;
alter table public.insurance_lists add constraint insurance_lists_kind_fkey
  foreign key (kind) references public.insurances (code);

-- Nessuna policy: si legge e si scrive solo dalle funzioni qui sotto.
alter table public.insurance_lists enable row level security;

alter table public.members add column if not exists insurance_list_id uuid
  references public.insurance_lists (id) on delete set null;
create index if not exists members_insurance_list_idx on public.members (insurance_list_id);

comment on column public.members.insurance_list_id is 'Lista con cui il socio è stato assicurato in questa stagione; vuoto = da assicurare.';

-- Dal 7 all'11/11/2026 un socio a debito si poteva escludere dalla lista fino al saldo
-- (insurance_hold, set_insurance_hold). Ora chi assicurare lo sceglie la pagina, socio per socio,
-- senza salvarlo: colonna e funzione si tolgono (nessun socio era escluso).
drop function if exists public.set_insurance_hold(uuid, boolean);
alter table public.members drop column if exists insurance_hold;

-- Fino al primo rilascio della 2.4 insurance_members(only_pending) dava, con
-- false, tutti i tesserati della stagione: l'assicurazione poteva scaricare
-- l'elenco completo dei soci chiamando l'API a mano. L'elenco completo è del
-- Riepilogo (permesso riepilogo, che legge members con la sua RLS); qui restano
-- chi è da assicurare e una ricerca con pochi risultati per le correzioni.
-- Senza assicurazione nel nucleo (dalla 3.13, 25/11/2026): chi è coperto da un'agevolazione famiglia «con
-- assicurazione», capofamiglia o familiare, può non essere assicurato (la pagina Soci toglie l'assicurazione
-- dal totale del capofamiglia). Vale solo per la copertura dell'agevolazione, non per una tessera propria né
-- per la presciistica, che ha la sua assicurazione scelta.
alter table public.members add column if not exists no_insurance boolean not null default false;
comment on column public.members.no_insurance is 'Coperto dall''agevolazione famiglia ma senza assicurazione (dalla 3.13).';

-- La casella «Assicura» della pagina Assicurazione, salvata (dalla 3.15.2): true dentro la prossima lista,
-- false fuori, null la regola della pagina (dentro, tranne chi non ha versato nulla). La scrive solo
-- set_insurance_choice(); la chiusura della stagione e l'uscita dalla stagione la azzerano.
alter table public.members add column if not exists insurance_choice boolean;
comment on column public.members.insurance_choice is 'Scelta «Assicura» della pagina Assicurazione: true dentro, false fuori, null la regola (dalla 3.15.2).';

-- L'assicurazione di un socio. Con la presciistica che comprende la tessera è quella
-- scelta con lei, anche nessuna: una tessera rimasta da prima non assicura chi ha
-- detto no. Altrimenti, nell'ordine: della tessera, dell'agevolazione famiglia che ha
-- scelto, o di quella del capofamiglia che paga per lui. NULL = non assicurato.
-- Con no_insurance l'agevolazione (sua o del capofamiglia) non lo assicura.
create or replace function public.member_insurance(m public.members)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when exists (select 1 from public.prices p
                  where p.category = 'PRESCIISTICA' and p.name = m.preski_type and not p.course_only)
      then m.preski_insurance
    else coalesce(
      (select p.insurance from public.prices p where p.category = 'TESSERA' and p.name = m.card_type),
      (select p.insurance from public.prices p where p.category = 'FAMIGLIA' and p.name = m.family_discount
          and not m.no_insurance),
      -- Chi ha la sua tessera (nucleo pieno) non è coperto dal capofamiglia.
      (select p.insurance from public.members c
         join public.prices p on p.category = 'FAMIGLIA' and p.name = c.family_discount
        where c.id = m.payer_id and c.enrolled_at is not null and m.card_type is null and not m.no_insurance))
  end;
$$;

comment on function public.member_insurance(public.members) is 'Assicurazione del socio: quella scelta con la presciistica, altrimenti della tessera, dell''agevolazione o di quella del capofamiglia.';

-- Nucleo con un familiare senza assicurazione (dalla 3.37, 21/12/2026: 3 persone, 2 assicurate, 90 € invece
-- di 110 €). Il capofamiglia non paga l'assicurazione di chi ne è senza: il familiare coperto
-- dall'agevolazione (senza tessera né agevolazione sua) e segnato no_insurance la toglie dal totale del capofamiglia, e la
-- rimette quando non lo è più (spunta tolta, tessera sua, altro capofamiglia, cancellato). Prima la nota del
-- form diceva di abbassare il totale a mano. Non tocca il totale scritto a mano né un capofamiglia fuori
-- stagione: la chiusura azzera tutti nello stesso UPDATE e i trigger AFTER lo vedono già azzerato.
-- Security definer come log_amount_change: tocca solo il totale del capofamiglia.
-- shortcut: rimette il prezzo di oggi dell'assicurazione, non quello tolto; se cambia a stagione in corso,
-- correggere a mano il totale del capofamiglia (i prezzi si fissano a inizio stagione).
create or replace function public.family_insurance_refund()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  motivo constant text := current_setting('sciclub.motivo', true);
begin
  if tg_op = 'UPDATE' and (old.payer_id, old.card_type, old.family_discount, old.no_insurance)
                          is not distinct from (new.payer_id, new.card_type, new.family_discount, new.no_insurance) then
    return null;
  end if;
  if tg_op <> 'INSERT' then
    if old.no_insurance and old.card_type is null and old.family_discount is null and old.payer_id is not null then
      perform set_config('sciclub.motivo', 'Familiare senza assicurazione tolto dal nucleo o assicurato', true);
      update public.members c set total = c.total + i.price
        from public.prices p join public.insurances i on i.code = p.insurance
       where c.id = old.payer_id and c.enrolled_at is not null and not c.total_manual
         and p.category = 'FAMIGLIA' and p.name = c.family_discount and p.insurance_paid;
    end if;
  end if;
  if tg_op <> 'DELETE' then
    if new.no_insurance and new.card_type is null and new.family_discount is null and new.payer_id is not null then
      perform set_config('sciclub.motivo', 'Familiare senza assicurazione nel nucleo', true);
      update public.members c set total = c.total - i.price
        from public.prices p join public.insurances i on i.code = p.insurance
       where c.id = new.payer_id and c.enrolled_at is not null and not c.total_manual
         and p.category = 'FAMIGLIA' and p.name = c.family_discount and p.insurance_paid;
    end if;
  end if;
  perform set_config('sciclub.motivo', coalesce(motivo, ''), true);
  return null;
end;
$$;

revoke all on function public.family_insurance_refund() from public;

drop trigger if exists family_insurance_refund on public.members;
create trigger family_insurance_refund
  after insert or update of payer_id, card_type, family_discount, no_insurance or delete on public.members
  for each row execute function public.family_insurance_refund();

-- Tesserato: ha la tessera, o ne è coperto (presciistica che la comprende,
-- agevolazione famiglia sua o del capofamiglia). Colonna calcolata per le
-- pagine (select=...&card_holder=is.true).
create or replace function public.card_holder(m public.members)
returns boolean
language sql
stable
set search_path = ''
as $$
  select (m.card_type is not null and upper(m.card_type) <> 'NO')
      or m.family_discount is not null
      or exists (select 1 from public.prices p
                  where p.category = 'PRESCIISTICA' and p.name = m.preski_type and not p.course_only)
      or exists (select 1 from public.members c
                  where c.id = m.payer_id and c.enrolled_at is not null and c.family_discount is not null);
$$;

comment on function public.card_holder(public.members) is 'Tesserato: tessera, presciistica che la comprende o agevolazione famiglia (sua o del capofamiglia).';

revoke all on function public.member_insurance(public.members) from public;
revoke all on function public.card_holder(public.members) from public;
grant execute on function public.member_insurance(public.members) to authenticated;
grant execute on function public.card_holder(public.members) to authenticated;

-- Resoconto rapido del pannello amministrazione: tre numeri della stagione.
-- Incasso corsi = iscritti al corso x prezzo di listino (sabato o domenica
-- indifferente): paid e' un acconto unico per riga, quindi l'incassato per voce
-- non esiste. Tesserati = card_holder() (tessera, o coperto da presciistica o
-- agevolazione), "NO" vale come vuoto.
create or replace view public.admin_summary as
select
  (select coalesce(sum(p.price), 0)
     from public.members m
     join public.prices p on p.category = 'CORSO' and p.name = m.course_type
    where m.enrolled_at is not null)            as courses_income,
  (select coalesce(sum(paid), 0) from public.members
    where enrolled_at is not null)              as total_collected,
  (select count(*) from public.members m
    where m.enrolled_at is not null and public.card_holder(m))  as card_holders;

drop function if exists public.insurance_members(boolean);
-- `create or replace` non può cambiare le colonne di una funzione: prima la
-- si toglie.
drop function if exists public.insurance_members();

-- Il saldo che il nucleo familiare del socio deve ancora versare, lo stesso della pagina
-- Pagamenti (vista households): per un familiare a carico, quello del nucleo del
-- capofamiglia. Zero per chi è in pari o a credito. Serve solo alle funzioni
-- dell'assicurazione: nessun ruolo la chiama da sé, perché darebbe il saldo di qualunque nucleo.
create or replace function public.member_debt(m public.members)
returns numeric
language sql
stable
set search_path = ''
as $$
  select greatest(coalesce((select h.household_balance from public.households h
                             where h.head_id = coalesce(m.payer_id, m.id)), 0), 0);
$$;

comment on function public.member_debt(public.members) is 'Saldo ancora da versare dal nucleo familiare del socio (zero se in pari o a credito), come in Pagamenti.';

revoke all on function public.member_debt(public.members) from public, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.member_debt(public.members) from anon;
  end if;
end $$;

-- I tesserati della stagione aperta ancora da assicurare, con il tipo della
-- loro tessera (o quello scelto con la presciistica). Ci sono anche quelli
-- senza codice fiscale: la pagina li mostra, perché lo si scriva, ma in una
-- lista non entrano. debt è il saldo da versare del nucleo; household_id (il
-- capofamiglia), household_paid e household_total sono il nucleo come in Pagamenti
-- (dalla 3.15.1): la pagina distingue chi ha dato un acconto da chi non ha versato
-- nulla e mostra insieme i soci dello stesso nucleo. insurance_choice è la casella
-- «Assicura» salvata (dalla 3.15.2).
create or replace function public.insurance_members()
returns table (id uuid, last_name text, first_name text, birth_date date,
               birth_place text, birth_province text, tax_code text,
               card_type text, card_number text, insurance text,
               debt numeric, household_id uuid, household_paid numeric,
               household_total numeric, insurance_choice boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select t.id, t.last_name, t.first_name, t.birth_date,
         t.birth_place, t.birth_province, t.tax_code,
         t.card_type, t.card_number, t.tipo, t.debt, t.nucleo,
         coalesce(h.household_paid, 0), coalesce(h.household_total, 0), t.insurance_choice
    from (select m.*, public.member_insurance(m) as tipo, public.member_debt(m) as debt,
                 coalesce(m.payer_id, m.id) as nucleo
            from public.members m
           where public.can('polizze')
             and m.enrolled_at is not null
             and m.insurance_list_id is null) t
    left join public.households h on h.head_id = t.nucleo
   where t.tipo is not null
   -- id in fondo: con omonimi l'ordine resta lo stesso fra una pagina e
   -- l'altra (la pagina legge a blocchi di 1000, vedi allRows()).
   order by t.tipo, t.last_name, t.first_name, t.id;
$$;

comment on function public.insurance_members is 'Tesserati della stagione aperta ancora da assicurare, con il tipo di assicurazione (member_insurance(): presciistica, tessera o agevolazione famiglia), il debito del nucleo e il nucleo con versato e totale come in Pagamenti.';

-- Salva la casella «Assicura» di alcuni soci ancora da assicurare (dalla 3.15.2): chi apre la pagina
-- dopo trova le stesse scelte. choice null riporta alla regola della pagina. Solo chi ha polizze; tocca
-- solo insurance_choice, mai importi o liste. Restituisce quanti soci ha cambiato.
create or replace function public.set_insurance_choice(member_ids uuid[], choice boolean)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  cambiati int;
begin
  if not public.can('polizze') then
    raise exception 'Non hai il permesso di scegliere chi assicurare.';
  end if;
  update public.members m
     set insurance_choice = set_insurance_choice.choice
   where m.id = any(set_insurance_choice.member_ids)
     and m.enrolled_at is not null
     and m.insurance_list_id is null;
  get diagnostics cambiati = row_count;
  return cambiati;
end;
$$;

comment on function public.set_insurance_choice is 'Salva la casella «Assicura» dei soci da assicurare: true dentro, false fuori, null la regola della pagina.';

-- Per correggere un codice fiscale già salvato: cerca fra i tesserati della
-- stagione, anche quelli già assicurati. Ogni parola (almeno due lettere)
-- deve comparire in cognome, nome, codice fiscale o numero tessera. Al
-- massimo 20 risultati e nessun indirizzo: serve a ritrovare una persona, non
-- a scaricare l'elenco dei soci.
drop function if exists public.insurance_search(text);
create or replace function public.insurance_search(testo text)
returns table (id uuid, last_name text, first_name text, birth_date date,
               birth_place text, birth_province text, tax_code text,
               card_number text, insurance text, list_number int)
language sql
stable
security definer
set search_path = ''
as $$
  -- Toglie % e _, che nel like sotto farebbero da jolly.
  with parole as (
    select distinct p
      from unnest(string_to_array(upper(regexp_replace(coalesce(testo, ''), '[%_]', '', 'g')), ' ')) p
     where length(p) >= 2
  )
  select m.id, m.last_name, m.first_name, m.birth_date,
         m.birth_place, m.birth_province, m.tax_code,
         m.card_number, l.kind, l.number
    from public.members m
    left join public.insurance_lists l on l.id = m.insurance_list_id
   where public.can('polizze')
     and (select count(*) from parole) > 0
     and m.enrolled_at is not null
     and m.card_type is not null and upper(m.card_type) <> 'NO'
     and not exists (
       select 1 from parole
        where upper(concat_ws(' ', m.last_name, m.first_name, m.tax_code, m.card_number))
              not like '%' || parole.p || '%')
   order by m.last_name, m.first_name
   limit 20;
$$;

comment on function public.insurance_search is 'Ricerca fra i tesserati della stagione per correggere il codice fiscale: al massimo 20 risultati, senza indirizzi.';

-- Scrive il codice fiscale di un tesserato della stagione, e nient'altro. Si
-- corregge qui perché è qui che lo si controlla prima di spedirlo.
-- Fino alla 2.5 set_insurance() scriveva anche il numero di polizza.
drop function if exists public.set_insurance(uuid, text, text);
create or replace function public.set_tax_code(member_id uuid, tax_code text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('polizze') then
    raise exception 'Non hai il permesso di modificare i dati dell''assicurazione.';
  end if;

  update public.members m set
    tax_code = nullif(upper(regexp_replace(set_tax_code.tax_code, '\s', '', 'g')), '')
   where m.id = set_tax_code.member_id
     and m.enrolled_at is not null;

  if not found then
    raise exception 'Socio non trovato fra gli iscritti della stagione: ricarica la pagina.';
  end if;
end;
$$;

comment on function public.set_tax_code is 'Scrive il codice fiscale di un iscritto della stagione. Solo con il permesso polizze.';

-- Le liste mandate nella stagione aperta, con quanti soci ha ciascuna: la
-- pagina ne ricava l'ultima di ogni tipo e il numero da proporre.
create or replace function public.insurance_sent_lists()
returns table (id uuid, kind text, number int, starts_on date, sent_at timestamptz, members bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, l.kind, l.number, l.starts_on, l.sent_at, count(m.id)
    from public.insurance_lists l
    left join public.members m on m.insurance_list_id = l.id
   where public.can('polizze')
     and l.season = public.current_season()
   group by l.id, l.kind, l.number, l.starts_on, l.sent_at
   order by l.kind, l.number desc;
$$;

comment on function public.insurance_sent_lists is 'Liste mandate all''assicurazione nella stagione aperta, con il numero di soci.';

-- Il riepilogo in cima alla pagina Assicurazione (dalla 3.9): solo numeri, mai nomi, perché chi ha soltanto il
-- permesso polizze non legge i soci. Fra i tesserati della stagione (card_holder(), come l'Elenco soci): assicurati
-- (in una lista inviata), da assicurare (con un'assicurazione, non ancora in lista: gli stessi di
-- insurance_members()) e senza assicurazione (la tessera non la comprende). Senza polizze nessuna riga.
create or replace function public.insurance_summary()
returns table (card_holders bigint, insured bigint, to_insure bigint, uninsured bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select count(*),
         count(*) filter (where t.insurance_list_id is not null),
         count(*) filter (where t.insurance_list_id is null and t.tipo is not null),
         count(*) filter (where t.insurance_list_id is null and t.tipo is null)
    from (select m.insurance_list_id, public.member_insurance(m) as tipo
            from public.members m
           where m.enrolled_at is not null and public.card_holder(m)) t
  having public.can('polizze');
$$;

comment on function public.insurance_summary is 'Riepilogo della pagina Assicurazione: tesserati della stagione, assicurati, da assicurare e senza assicurazione. Solo con polizze.';

-- "Segna come inviata": crea la lista con il numero e la decorrenza scelti
-- (la pagina propone l'ultimo numero più uno e oggi) e ci mette i soci
-- dell'Excel appena scaricato (member_ids), non tutti quelli da assicurare
-- adesso: chi si è iscritto nel frattempo non era nel file e resta per la
-- prossima. Solo chi è ancora da assicurare, ha quel tipo di tessera e ha il
-- codice fiscale. Restituisce quanti soci sono entrati.
-- Fino al 30/09 la decorrenza era sempre oggi, senza parametro: con due
-- versioni in piedi la chiamata sarebbe ambigua.
drop function if exists public.insurance_send(text, int, uuid[]);
create or replace function public.insurance_send(kind text, list_number int, member_ids uuid[],
                                                 starts_on date default current_date)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  lista uuid;
  quanti int;
begin
  if not public.can('polizze') then
    raise exception 'Non hai il permesso di mandare le liste dell''assicurazione.';
  end if;
  if insurance_send.kind is null
     or not exists (select 1 from public.insurances i where i.code = insurance_send.kind) then
    raise exception 'Tipo di assicurazione sconosciuto.';
  end if;
  if insurance_send.list_number is null or insurance_send.list_number < 1 then
    raise exception 'Il numero della lista deve essere 1 o più.';
  end if;
  if insurance_send.starts_on is null then
    raise exception 'Scrivi la data di decorrenza della lista.';
  end if;
  if exists (select 1 from public.insurance_lists l
              where l.season = public.current_season()
                and l.kind = insurance_send.kind
                and l.number = insurance_send.list_number) then
    raise exception 'La lista numero % di questo tipo è già stata mandata: scegli un altro numero.', insurance_send.list_number;
  end if;

  insert into public.insurance_lists (kind, number, starts_on)
  values (insurance_send.kind, insurance_send.list_number, insurance_send.starts_on)
  returning id into lista;

  update public.members m set insurance_list_id = lista
   where m.id = any (insurance_send.member_ids)
     and m.enrolled_at is not null
     and m.insurance_list_id is null
     and nullif(trim(m.tax_code), '') is not null
     and public.member_insurance(m) = insurance_send.kind;
  get diagnostics quanti = row_count;

  -- Una lista vuota non si manda: l'eccezione annulla anche la riga appena
  -- scritta, e il numero resta libero.
  if quanti = 0 then
    raise exception 'Nessun socio da assicurare in questa lista: ricarica la pagina.';
  end if;
  return quanti;
end;
$$;

comment on function public.insurance_send is 'Segna come inviata una lista: numero e decorrenza scelti, soci del file scaricato.';

-- Le liste dei tre tipi insieme, con la stessa decorrenza: la pagina scarica
-- e segna tutto in un colpo. Tutto o niente: se una lista non passa (numero
-- già usato, nessun socio) non se ne segna nessuna, e si riprova intera.
-- kinds e list_numbers vanno in coppia: la lista di kinds[i] ha il numero
-- list_numbers[i]. member_ids sono i soci dei file scaricati, di tutti i tipi.
create or replace function public.insurance_send_all(kinds text[], list_numbers int[], member_ids uuid[],
                                                     starts_on date default current_date)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  totale int := 0;
  i int;
begin
  if not public.can('polizze') then
    raise exception 'Non hai il permesso di mandare le liste dell''assicurazione.';
  end if;
  if coalesce(array_length(insurance_send_all.kinds, 1), 0) = 0
     or array_length(insurance_send_all.kinds, 1) <> coalesce(array_length(insurance_send_all.list_numbers, 1), 0) then
    raise exception 'Nessuna lista da mandare.';
  end if;
  for i in 1 .. array_length(insurance_send_all.kinds, 1) loop
    totale := totale + public.insurance_send(insurance_send_all.kinds[i], insurance_send_all.list_numbers[i],
                                             insurance_send_all.member_ids, insurance_send_all.starts_on);
  end loop;
  return totale;
end;
$$;

comment on function public.insurance_send_all is 'Segna come inviate più liste insieme (una per tipo), con la stessa decorrenza. Tutto o niente.';

-- Annulla l'invio di una lista (file mai partito, numero sbagliato): i suoi
-- soci tornano da assicurare. Solo l'ultima di ogni tipo, perché la
-- numerazione che l'assicurazione ha già ricevuto non abbia buchi a metà.
create or replace function public.insurance_undo(list_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.insurance_lists;
begin
  if not public.can('polizze') then
    raise exception 'Non hai il permesso di annullare le liste dell''assicurazione.';
  end if;
  select * into l from public.insurance_lists x where x.id = insurance_undo.list_id;
  if not found or l.season <> public.current_season() then
    raise exception 'Lista non trovata fra quelle di questa stagione: ricarica la pagina.';
  end if;
  if exists (select 1 from public.insurance_lists x
              where x.season = l.season and x.kind = l.kind and x.number > l.number) then
    raise exception 'Si annulla solo l''ultima lista mandata di ogni tipo.';
  end if;
  -- insurance_list_id va a null da sé (on delete set null).
  delete from public.insurance_lists x where x.id = l.id;
end;
$$;

comment on function public.insurance_undo is 'Annulla l''ultima lista mandata di un tipo: i suoi soci tornano da assicurare.';

-- I soci di una lista già mandata, per riscaricarne l'Excel uguale. Dal 12/11/2026 anche il
-- luogo di nascita (tracciato dell'assicurazione): cambiano le colonne, quindi la si ricrea.
drop function if exists public.insurance_list_members(uuid);
create or replace function public.insurance_list_members(list_id uuid)
returns table (last_name text, first_name text, birth_place text, birth_date date, tax_code text,
               kind text, number int, starts_on date)
language sql
stable
security definer
set search_path = ''
as $$
  select m.last_name, m.first_name, m.birth_place, m.birth_date, m.tax_code, l.kind, l.number, l.starts_on
    from public.insurance_lists l
    join public.members m on m.insurance_list_id = l.id
   where public.can('polizze')
     and l.id = insurance_list_members.list_id
   order by m.last_name, m.first_name, m.id;
$$;

comment on function public.insurance_list_members is 'I soci di una lista già mandata all''assicurazione, per riscaricarla.';

do $$
declare f text;
begin
  foreach f in array array[
    'public.insurance_members()', 'public.insurance_search(text)', 'public.set_tax_code(uuid, text)',
    'public.set_insurance_choice(uuid[], boolean)',
    'public.insurance_sent_lists()', 'public.insurance_send(text, int, uuid[], date)',
    'public.insurance_send_all(text[], int[], uuid[], date)',
    'public.insurance_undo(uuid)', 'public.insurance_list_members(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke all on function %s from anon', f);
    end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Row Level Security
--
-- Nella 1.x l'accesso era protetto dal login Google: le web app Apps Script
-- non erano raggiungibili senza un account autorizzato. Qui la chiave anon è
-- pubblica per definizione (finisce nel JS del browser), quindi il controllo
-- deve stare nelle policy: nessun accesso anonimo, solo utenti autenticati.
--
-- I soci contengono dati personali (codice fiscale, telefono, indirizzi, anche
-- di minori): non vanno esposti in lettura pubblica.
--
-- Gli account del direttivo si creano dalla dashboard Supabase
-- (Authentication > Users > Add user). Non c'è registrazione self-service.
--
-- Dalla 2.1 le policy non sono più piatte (basta essere autenticati): ogni
-- tabella chiede il permesso giusto tramite can(), vedi la sezione Ruoli e
-- permessi qui sopra. Leggere i soci serve a chi li iscrive, a chi incassa,
-- al Riepilogo e al pannello gite; scriverli solo a chi ha il permesso soci.
-- ---------------------------------------------------------------------------

alter table public.members    enable row level security;
alter table public.prices     enable row level security;
alter table public.departures enable row level security;

drop policy if exists members_select on public.members;
drop policy if exists members_insert on public.members;
drop policy if exists members_update on public.members;
drop policy if exists members_delete on public.members;

create policy members_select on public.members
  for select to authenticated using ((select public.can('soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe')));

create policy members_insert on public.members
  for insert to authenticated with check ((select public.can('soci')));

create policy members_update on public.members
  for update to authenticated using ((select public.can('soci'))) with check ((select public.can('soci')));

-- La cancellazione resta esclusa: si archivia, non si cancella. Se serve
-- davvero, si fa dalla dashboard Supabase con l'utente service_role.

-- La RLS sopra basta a dire "chi può scrivere su members", ma non "quale
-- card_type può scrivere": min_role vive su prices, non su members, quindi
-- serve un controllo in più. Senza questo trigger, filtrare le opzioni
-- riservate solo nel form (web/index.html) sarebbe un controllo di sola
-- facciata: basterebbe chiamare l'API direttamente per assegnare comunque una
-- tessera come TESSERA DIRETTIVO.
--
-- Fino alla 2.2 il controllo era sugli abbonamenti (check_pass_type_role):
-- lo si toglie qui, così su un database esistente non ne restano due.
drop trigger if exists check_pass_type_role on public.members;
drop function if exists public.check_pass_type_role();

create or replace function public.check_card_type_role()
returns trigger
language plpgsql
as $$
declare
  cambiato  boolean;
  richiesto text;
begin
  cambiato := (tg_op = 'INSERT' and new.card_type is not null)
           or (tg_op = 'UPDATE' and new.card_type is distinct from old.card_type);
  if not cambiato or new.card_type is null then
    return new;
  end if;

  select min_role into richiesto
    from public.prices
   where category = 'TESSERA' and name = new.card_type;

  if richiesto is not null and not public.card_allowed(richiesto) then
    raise exception 'Non hai il permesso di assegnare la tessera "%".', new.card_type;
  end if;
  return new;
end;
$$;

drop trigger if exists check_card_type_role on public.members;
create trigger check_card_type_role
  before insert or update on public.members
  for each row execute function public.check_card_type_role();

-- members_update asks only for 'soci', and RLS picks rows, not columns. Two columns
-- belong to other permissions: insurance_list_id to 'polizze' (insurance_send/undo),
-- and taking a member out of the season (enrolled_at back to null, amounts not logged)
-- to 'gestione' (close_season, remove_from_season). Without a logged-in user (SQL
-- Editor, service_role) nothing is checked, as everywhere else.
create or replace function public.check_member_guarded_columns()
returns trigger
language plpgsql
as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if ((tg_op = 'INSERT' and new.insurance_list_id is not null)
      or (tg_op = 'UPDATE' and new.insurance_list_id is distinct from old.insurance_list_id))
     and not public.can('polizze') then
    raise exception 'Solo chi gestisce le polizze può cambiare la lista dell''assicurazione di un socio.';
  end if;
  if tg_op = 'UPDATE' and old.enrolled_at is not null and new.enrolled_at is null
     and not public.can('gestione') then
    raise exception 'Solo il superadmin può togliere un socio dalla stagione.';
  end if;
  return new;
end;
$$;

drop trigger if exists check_member_guarded_columns on public.members;
create trigger check_member_guarded_columns
  before insert or update on public.members
  for each row execute function public.check_member_guarded_columns();

-- Un nome, una città o un indirizzo: maiuscolo, apostrofi dritti (’ ` ´ → '), spazi doppi
-- ridotti a uno, senza spazi ai lati.
create or replace function public.normalize_member_word(t text)
returns text
language sql
immutable
set search_path = ''
as $$ select upper(btrim(regexp_replace(translate(t, '’`´', ''''''''), '\s+', ' ', 'g'))) $$;

-- Email in minuscolo; anagrafica, codice fiscale e indirizzo in maiuscolo (normalize_member_word);
-- senza spazi ai lati. Il telefono con le sole cifre (via spazi, punti, trattini), ma solo se ne
-- resta un numero unico: due numeri nello stesso campo restano come sono. Scritto col prefisso del
-- paese (+31…, 0031…; per gli italiani anche 39 e nove o dieci cifre), il prefisso passa in
-- phone_prefix (dalla 3.42.0). Vale per ogni strada
-- (form, Excel caricati, funzioni): il 29/10/2026 metà delle email aveva maiuscole sparse, due
-- codici fiscali erano in minuscolo, città e indirizzi avevano apostrofi e spazi misti.
create or replace function public.normalize_member_text()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  digits  text := regexp_replace(btrim(new.phone), '[ .\-]', '', 'g');
  prefix  text := coalesce('+' || nullif(ltrim(regexp_replace(new.phone_prefix, '[^0-9]', '', 'g'), '0'), ''), '+39');
  abroad  text;   -- il numero col prefisso del paese davanti, senza + né 00
  country text;
begin
  if digits ~ '^(\+|00)[1-9][0-9]{6,14}$' then
    abroad := regexp_replace(digits, '^(\+|00)', '');
  elsif prefix = '+39' and digits ~ '^39[0-9]{9,10}$' then
    abroad := digits;
  end if;
  if abroad is not null then
    -- I prefissi dei paesi (ITU E.164): una cifra 1 e 7, due quelli elencati, tre tutti gli altri.
    country := left(abroad, case when abroad ~ '^[17]' then 1
                                 when abroad ~ '^(2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58])' then 2
                                 else 3 end);
    prefix := '+' || country;
    digits := substr(abroad, length(country) + 1);
  end if;
  new.phone_prefix   := prefix;
  new.email          := lower(btrim(new.email));
  new.tax_code       := upper(btrim(new.tax_code));
  new.last_name      := public.normalize_member_word(new.last_name);
  new.first_name     := public.normalize_member_word(new.first_name);
  new.birth_place    := public.normalize_member_word(new.birth_place);
  new.birth_province := upper(btrim(new.birth_province));
  new.address        := public.normalize_member_word(new.address);
  new.city           := public.normalize_member_word(new.city);
  new.province       := upper(btrim(new.province));
  new.phone          := case when digits ~ '^\+?[0-9]{6,15}$' then digits else btrim(new.phone) end;
  return new;
end;
$$;

drop trigger if exists members_normalize_text on public.members;
create trigger members_normalize_text
  before insert or update on public.members
  for each row execute function public.normalize_member_text();

-- I numeri salvati prima della 3.42.0 col prefisso dentro: il trigger li divide. Rieseguibile.
update public.members set phone = phone
 where phone ~ '^(\+|00)[1-9][0-9]{6,14}$' or (phone_prefix = '+39' and phone ~ '^39[0-9]{9,10}$');

-- Fino alla 2.5 il numero di polizza lo scriveva solo l'assicurazione
-- (trigger check_policy_number). Il numero non c'è più: chi è assicurato
-- lo dice la lista (members.insurance_list_id, vedi "Assicurazione").
drop trigger if exists check_policy_number on public.members;
drop function if exists public.check_policy_number();

drop policy if exists prices_select on public.prices;
drop policy if exists prices_write  on public.prices;
create policy prices_select on public.prices
  for select to authenticated using ((select public.can('soci', 'elenco', 'pagamenti', 'riepilogo', 'cerca', 'gite', 'stampe')));
create policy prices_write on public.prices
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

drop policy if exists departures_select on public.departures;
drop policy if exists departures_write  on public.departures;
-- Le partenze servono al form Soci, anche in sola lettura dall'Elenco soci (27/11/2026), e, come luoghi da
-- suggerire, ai post social.
create policy departures_select on public.departures
  for select to authenticated using ((select public.can('soci', 'elenco', 'social')));
create policy departures_write on public.departures
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- Una partenza rinominata in Impostazioni (es. un errore di battitura) cambia nome
-- anche nei soci che l'hanno scelta: in members i luoghi sono testo ("A, B"), non
-- chiavi. Solo nel suo giorno e solo il luogo intero ("ASTI" non tocca "ASTI BIS").
-- Senza, il socio teneva il nome vecchio e nei fogli del pullman i gruppi erano due.
create or replace function public.departure_list_rename(lista text, vecchio text, nuovo text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when vecchio = any (select trim(x) from unnest(string_to_array(lista, ',')) as x)
    then (select string_agg(case when trim(p) = vecchio then nuovo else trim(p) end, ', ' order by n)
            from unnest(string_to_array(lista, ',')) with ordinality as t(p, n))
    else lista end;
$$;

create or replace function public.departures_rename()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.place is distinct from old.place and new.day = old.day then
    if old.day = 'SABATO' then
      update public.members
         set saturday_departure = public.departure_list_rename(saturday_departure, old.place, new.place)
       where saturday_departure <> public.departure_list_rename(saturday_departure, old.place, new.place);
    else
      update public.members
         set sunday_departure = public.departure_list_rename(sunday_departure, old.place, new.place)
       where sunday_departure <> public.departure_list_rename(sunday_departure, old.place, new.place);
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.departures_rename() from public;

drop trigger if exists departures_rename on public.departures;
create trigger departures_rename
  after update of place on public.departures
  for each row execute function public.departures_rename();

-- Impostazioni del club, una riga per voce (come social_settings). Per ora
-- card_gaps_from: da che numero la pagina Soci conta i numeri tessera liberi,
-- quelli magari dimenticati registrando le tessere. Sotto, i posti sono tenuti
-- vuoti apposta per direttivo e famiglia (al 22/10/2026 i primi 20). Si cambia
-- dalle Impostazioni; la legge chi iscrive i soci.
create table if not exists public.settings (
  key   text primary key,
  value text not null
);
alter table public.settings drop constraint if exists settings_card_gaps_from_valid;
alter table public.settings add constraint settings_card_gaps_from_valid
  check (key <> 'card_gaps_from' or value ~ '^[1-9][0-9]{0,8}$');
insert into public.settings (key, value) values ('card_gaps_from', '21')
on conflict (key) do nothing;
comment on table public.settings is 'Impostazioni del club (card_gaps_from = da che numero la pagina Soci segnala i numeri tessera liberi).';

alter table public.settings enable row level security;
drop policy if exists settings_select on public.settings;
drop policy if exists settings_write  on public.settings;
create policy settings_select on public.settings
  for select to authenticated using ((select public.can('soci', 'gestione')));
create policy settings_write on public.settings
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- Il numero da proporre: il primo libero da card_gaps_from (le Impostazioni,
-- dal 23/10/2026) in su. Sotto quel numero ci sono i posti del direttivo e
-- della famiglia (es. 1-20), che si tesserano più tardi: non si propongono mai.
-- Dal 12/11/2026 si riempiono i buchi sopra: due soci hanno voluto le tessere
-- 100 e 101, e la proposta deve restare il numero successivo della sequenza
-- (59), non 102.
--
-- I numeri scritti in altri formati (lettere, trattini) non contano: non
-- hanno un "successivo". Security invoker: legge solo quello che la RLS di
-- members e settings lascia già vedere.
create or replace function public.next_card_number()
returns bigint
language sql
stable
security invoker
set search_path = ''
as $$
  with used as (
    select m.card_number::bigint as n
      from public.members m
     where m.card_number ~ '^[0-9]{1,15}$'
  ), start as (
    select coalesce((select s.value::bigint from public.settings s where s.key = 'card_gaps_from'), 1) as f
  )
  -- I candidati sono il primo numero ammesso e ogni numero subito dopo uno dato: il più
  -- piccolo che nessuno ha è il primo buco (o il successivo del più alto, senza buchi).
  select min(c.n)
    from (select f as n from start
          union all
          select u.n + 1 from used u, start where u.n >= start.f) c
   where not exists (select 1 from used u where u.n = c.n);
$$;

comment on function public.next_card_number is 'Numero tessera da proporre: il primo numero libero da card_gaps_from in su (solo i numeri di sole cifre contano).';

-- Le viste ereditano la RLS delle tabelle sottostanti (security invoker).
alter view public.households      set (security_invoker = true);
alter view public.season_totals   set (security_invoker = true);
alter view public.card_counts     set (security_invoker = true);
alter view public.course_counts   set (security_invoker = true);
alter view public.preski_counts   set (security_invoker = true);
alter view public.departure_counts set (security_invoker = true);
alter view public.member_places    set (security_invoker = true);
alter view public.admin_summary    set (security_invoker = true);

-- ---------------------------------------------------------------------------
-- Realtime: permette alle pagine di ricevere gli aggiornamenti via websocket
-- senza ricaricare (es. il pannello pagamenti si aggiorna quando un altro
-- operatore salva un'iscrizione).
-- ---------------------------------------------------------------------------

-- Su Supabase la publication esiste già. Il blocco la crea se manca (utile per
-- test su un Postgres normale) e ignora il caso "tabella già pubblicata", così
-- lo script resta rieseguibile senza errori.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;

  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'members'
  ) then
    alter publication supabase_realtime add table public.members;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Chiusura della stagione
--
-- A settembre si ricomincia da capo: le anagrafiche restano (sono le stesse
-- persone, anno dopo anno), mentre tesseramento, pagamenti, partenze e nuclei
-- familiari appartengono alla stagione appena finita e vanno azzerati.
--
-- Nella 1.x questo si faceva a mano sul foglio: si duplicava il file, si
-- selezionavano le colonne e si cancellavano. Bastava una selezione storta per
-- perdere un'anagrafica, e la stagione precedente restava in un file sparso su
-- Drive che nessuno ritrovava più.
--
-- A differenza della prima versione della 2.0 (che copiava l'intera riga di
-- ogni socio in soci_storico), qui lo storico non duplica l'anagrafica: tiene
-- solo i numeri che servono a rileggere "com'era andata" un anno — i cinque
-- totali di season_history più i conteggi per tipologia di season_breakdown.
-- L'anagrafica resta dov'è, in members: è la stessa persona, anno dopo anno.
--
-- close_season() legge le stesse viste di riepilogo che il Riepilogo mostra
-- per la stagione corrente (filtrate sulle sole righe che sta per azzerare
-- tramite la tabella temporanea da_chiudere), scrive season_history e
-- season_breakdown e infine azzera, tutto nella stessa transazione.
--
-- Cosa viene azzerato: assicurazione, tessera, tipologia tessera, agevolazione
-- famiglia, abbonamento, corso, partenze, totale, acconto, capofamiglia
-- (payer_id), note e data di iscrizione.
-- Cosa resta: nome, cognome, nascita, codice fiscale, residenza, telefono,
-- email, legacy_id.
-- ---------------------------------------------------------------------------

-- Inizio della stagione (1° settembre) a cui appartiene un istante qualsiasi.
create or replace function public.season_of(moment timestamptz)
returns timestamptz
language sql
immutable
as $$
  select case
    when extract(month from moment) >= 9
      then make_timestamptz(extract(year from moment)::int,     9, 1, 0, 0, 0)
    else   make_timestamptz(extract(year from moment)::int - 1, 9, 1, 0, 0, 0)
  end;
$$;

comment on function public.season_of is 'Il 1° settembre della stagione in cui cade il timestamp passato.';

-- Dopo la chiusura un socio non è iscritto a nessuna stagione finché non lo si
-- risalva dal form: enrolled_at deve poter essere vuota. Le viste del
-- riepilogo filtrano con `enrolled_at is not null`: dopo la chiusura restano
-- solo gli iscritti alla stagione aperta.
alter table public.members alter column enrolled_at drop not null;

-- Una riga per stagione chiusa: i cinque totali che servono al direttivo.
-- Chiudere due volte la stessa stagione somma sui valori esistenti (on
-- conflict do update), così resta una sola riga per anno anche se la
-- chiusura viene lanciata più volte (es. soci iscritti dopo una prima
-- chiusura parziale).
create table if not exists public.season_history (
  season      timestamptz primary key,
  members     bigint not null default 0,
  total       numeric(10, 2) not null default 0,
  collected   numeric(10, 2) not null default 0,
  outstanding numeric(10, 2) not null default 0,
  closed_at   timestamptz not null default now()
);

comment on table public.season_history is 'Un socio per stagione chiusa: i cinque totali che servivano nel Riepilogo. Scrive solo close_season().';

-- La stagione aperta: quella dopo l'ultima chiusa, o quella del calendario se
-- non se n'è mai chiusa una. Dalla 2.3 la stagione cambia quando il direttivo
-- la chiude, non il 1° settembre: una stagione chiusa a ottobre deve restare
-- aperta fino ad allora, con quote, movimenti e saldo banca al loro posto, e
-- la chiusura deve archiviarla con la sua etichetta e non con quella nuova.
--
-- Security definer perché season_history la legge solo il superadmin: senza,
-- all'admin la stagione tornerebbe quella del calendario. Restituisce solo
-- una data.
create or replace function public.current_season()
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select max(h.season) from public.season_history h) + interval '1 year',
    public.season_of(now()));
$$;

comment on function public.current_season is 'Inizio della stagione aperta: quella dopo l''ultima chiusa, altrimenti la stagione del calendario (1 settembre).';

-- I conteggi per tipologia di una stagione chiusa: poche decine di righe,
-- la stessa lettura del Riepilogo ma di un anno archiviato.
create table if not exists public.season_breakdown (
  season  timestamptz not null,
  category text not null check (category in ('CARD', 'PASS', 'COURSE', 'COURSE_INCOME', 'PRESKI', 'DEPARTURE', 'CLUB')),
  label   text not null,
  -- Valorizzato solo per le partenze (SABATO/DOMENICA), stringa vuota altrove:
  -- fa parte della chiave, quindi non può essere NULL.
  day     text not null default '',
  count   bigint not null default 0,
  -- Solo per le tessere: le altre categorie non hanno un prezzo di listino
  -- univoco da moltiplicare.
  total   numeric(10, 2),
  primary key (season, category, label, day)
);

-- COURSE_INCOME: una riga sola, l'incasso dei corsi (iscritti x listino), che
-- il Riepilogo di una stagione chiusa mostra come riquadro e non come corso.
-- CLUB (dalla 3.12): quanti soci arrivavano da ogni sci club affiliato, label = nome del club.
alter table public.season_breakdown drop constraint if exists season_breakdown_category_check;
alter table public.season_breakdown add constraint season_breakdown_category_check
  check (category in ('CARD', 'PASS', 'COURSE', 'COURSE_INCOME', 'PRESKI', 'DEPARTURE', 'CLUB'));

comment on table public.season_breakdown is 'Conteggi per tipologia (tessere/abbonamenti/corsi/partenze) di una stagione chiusa. Scrive solo close_season().';

-- Il bilancio di una stagione chiusa. NULL = stagione chiusa prima che il
-- bilancio esistesse: dato non disponibile, non zero.
alter table public.season_history add column if not exists bank_opening numeric(10, 2);
alter table public.season_history add column if not exists other_income numeric(10, 2);
alter table public.season_history add column if not exists expenses     numeric(10, 2);
alter table public.season_history add column if not exists bank_closing numeric(10, 2);

-- Movimenti extra: entrate e uscite non legate alle quote dei soci (skipass,
-- pullman, maestri...). Non si azzerano alla chiusura: restano legati alla
-- loro stagione.
create table if not exists public.ledger_entries (
  id          uuid primary key default gen_random_uuid(),
  season      timestamptz not null default public.current_season(),
  entry_date  date not null default current_date,
  kind        text not null check (kind in ('ENTRATA', 'USCITA')),
  category    text not null,
  description text,
  quantity    numeric(10, 2) not null default 1 check (quantity > 0),
  unit_price  numeric(10, 2) not null check (unit_price >= 0),
  amount      numeric(10, 2) generated always as (quantity * unit_price) stored,
  created_by  uuid default auth.uid(),
  created_at  timestamptz not null default now()
);

create index if not exists ledger_entries_season_idx on public.ledger_entries (season);

-- La voce «Sponsor» del Bilancio si chiama «Contributo» (27/11/2026): i movimenti già scritti la seguono.
-- Rieseguibile: dopo la prima volta non trova più niente.
update public.ledger_entries set category = 'Contributo' where category = 'Sponsor';
-- Le spese per le inserzioni registrate da Social vanno nella voce «Pubblicità» del Bilancio (27/11/2026).
update public.ledger_entries set category = 'Pubblicità' where category = 'Pubblicità Meta';

comment on table public.ledger_entries is 'Movimenti extra (entrate/uscite) di una stagione, oltre alle quote dei soci.';

-- Il saldo in banca a inizio stagione, scritto a mano dal direttivo.
create table if not exists public.season_accounts (
  season       timestamptz primary key,
  bank_opening numeric(10, 2) not null default 0,
  updated_at   timestamptz not null default now()
);

drop trigger if exists season_accounts_set_updated_at on public.season_accounts;
create trigger season_accounts_set_updated_at
  before update on public.season_accounts
  for each row execute function public.set_updated_at();

comment on table public.season_accounts is 'Saldo banca a inizio stagione.';

-- Saldo di chiusura dell'ultima stagione chiusa prima di `before`. Security
-- definer apposta: lo storico lo legge solo il superadmin, ma il saldo da
-- proporre serve anche a chi compila il bilancio, e questa funzione
-- restituisce quel numero e nient'altro, solo a chi ha il permesso bilancio.
create or replace function public.previous_bank_closing(before timestamptz)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select h.bank_closing from public.season_history h
   where public.can('bilancio') and h.season < before order by h.season desc limit 1;
$$;

revoke all on function public.previous_bank_closing(timestamptz) from public;
-- Supabase dà l'esecuzione ad anon esplicitamente: togliere a public non basta.
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.previous_bank_closing(timestamptz) from anon;
  end if;
end $$;
grant execute on function public.previous_bank_closing(timestamptz) to authenticated;

-- Il bilancio della stagione corrente, una riga. Senza saldo iniziale scritto
-- propone la chiusura della stagione precedente (bank_opening_set = false).
create or replace view public.season_balance as
with s as (
  select public.current_season() as season
), t as (
  select
    s.season,
    a.bank_opening as bank_opening_manual,
    public.previous_bank_closing(s.season) as bank_opening_prev,
    (select coalesce(sum(m.paid), 0) from public.members m
      where m.enrolled_at is not null) as members_collected,
    (select coalesce(sum(l.amount), 0) from public.ledger_entries l
      where l.season = s.season and l.kind = 'ENTRATA') as other_income,
    (select coalesce(sum(l.amount), 0) from public.ledger_entries l
      where l.season = s.season and l.kind = 'USCITA') as expenses
  from s
  left join public.season_accounts a on a.season = s.season
)
select
  season,
  coalesce(bank_opening_manual, bank_opening_prev, 0)                  as bank_opening,
  bank_opening_manual is not null                                      as bank_opening_set,
  members_collected,
  other_income,
  expenses,
  members_collected + other_income                                     as total_collected,
  coalesce(bank_opening_manual, bank_opening_prev, 0)
    + members_collected + other_income - expenses                      as bank_current
from t;

alter view public.season_balance set (security_invoker = true);

comment on view public.season_balance is 'Bilancio della stagione corrente: saldo iniziale, incassi soci, movimenti extra, saldo attuale.';

-- Quante righe verrebbero toccate da una chiusura, per stagione. Serve al
-- pannello per dire in anticipo cosa sta per succedere.
create or replace view public.open_season as
select
  public.current_season()     as season,
  count(*)                    as members,
  coalesce(sum(total), 0)     as total,
  coalesce(sum(paid),  0)     as collected,
  coalesce(sum(balance), 0)   as outstanding
from public.members
where enrolled_at is not null
   or insurance_list_id is not null or card_number is not null
   or card_type is not null or family_discount is not null
   or pass_type is not null or course_type is not null or preski_type is not null
   or saturday_departure is not null or sunday_departure is not null
   or payer_id is not null or total <> 0 or paid <> 0
having count(*) > 0;

alter view public.open_season set (security_invoker = true);

-- Il numero di polizza non si usa più dalla 2.5 (vedi "Assicurazione"). Si
-- toglie qui, dopo households e open_season, le viste che lo leggevano.
alter table public.members drop column if exists policy_number;

comment on view public.open_season is 'La stagione in corso: righe di soci che portano ancora dati di stagione. Dopo una chiusura è vuota finché non si iscrive qualcuno.';

/**
 * Archivia in season_history/season_breakdown e azzera i dati di stagione di
 * tutti i soci.
 *
 * `confirmation` deve valere esattamente 'CHIUDI STAGIONE': è l'ultimo
 * ostacolo prima di un'operazione che tocca tutte le righe, e obbliga chi la
 * lancia a scriverlo, non solo a cliccare. La frase resta in italiano: la
 * scrive a mano un volontario italiano, non è un identificatore.
 *
 * Restituisce quante righe sono state archiviate e azzerate.
 */
create or replace function public.close_season(confirmation text)
returns table (archived bigint, season_closed timestamptz)
language plpgsql
security invoker
as $$
declare
  how_many bigint;
  which    timestamptz;
begin
  if confirmation is distinct from 'CHIUDI STAGIONE' then
    raise exception 'Conferma mancante: per chiudere la stagione serve la frase esatta CHIUDI STAGIONE.';
  end if;

  which := public.current_season();

  -- Le righe da chiudere si decidono una volta sola e si tengono da parte:
  -- aggregazione e azzeramento devono lavorare esattamente sulle stesse, e
  -- ripetere il filtro due volte sarebbe due occasioni di scriverlo diverso.
  -- Il nome resta in italiano: è una tabella temporanea interna alla
  -- funzione, non un identificatore pubblico dello schema.
  create temporary table da_chiudere on commit drop as
  select id from public.members
   where enrolled_at is not null
      or insurance_list_id is not null or card_number is not null
      or card_type is not null or family_discount is not null
      or pass_type is not null or course_type is not null or preski_type is not null
      or saturday_departure is not null or sunday_departure is not null
      or payer_id is not null or total <> 0 or paid <> 0;

  select count(*) into how_many from da_chiudere;

  -- Una chiusura a vuoto (nessuna riga da archiviare) non deve toccare lo
  -- storico: niente riga nuova in season_history, niente closed_at
  -- aggiornato su una stagione già chiusa in precedenza.
  if how_many > 0 then

    -- I cinque totali della stagione, sommati su quello che c'era già se la
    -- stagione era già stata chiusa in parte.
    insert into public.season_history (season, members, total, collected, outstanding, closed_at)
    select
      which,
      count(*),
      coalesce(sum(m.total), 0),
      coalesce(sum(m.paid),  0),
      coalesce(sum(m.balance), 0),
      now()
    from public.members m
    join da_chiudere t on t.id = m.id
    on conflict (season) do update set
      members     = public.season_history.members     + excluded.members,
      total       = public.season_history.total       + excluded.total,
      collected   = public.season_history.collected   + excluded.collected,
      outstanding = public.season_history.outstanding + excluded.outstanding,
      closed_at   = excluded.closed_at;

    -- I conteggi per tipologia, la stessa lettura di card_counts/pass_counts/
    -- course_counts/departure_counts ma ristretta alle righe che si stanno
    -- chiudendo, invece che alla stagione corrente (che tra un istante sarà
    -- vuota).
    insert into public.season_breakdown (season, category, label, day, count, total)
    -- Il prezzo della tessera comprende l'assicurazione (card_price()); le
    -- agevolazioni famiglia la sostituiscono, e la tessera compresa nella
    -- presciistica si conta col suo tipo (come card_counts).
    select which, 'CARD', v.name, '', count(*), count(*) * coalesce(c.price, 0)
    from (
      select m.card_type as name, 'TESSERA' as category
        from public.members m
        join da_chiudere t on t.id = m.id
       where m.card_type is not null and upper(m.card_type) <> 'NO'
         and not exists (select 1 from public.prices pp
                          where pp.category = 'PRESCIISTICA' and pp.name = m.preski_type and not pp.course_only)
      union all
      select public.preski_card(m), 'TESSERA'
        from public.members m
        join da_chiudere t on t.id = m.id
       where public.preski_card(m) is not null
      union all
      select m.family_discount, 'FAMIGLIA'
        from public.members m
        join da_chiudere t on t.id = m.id
       where m.family_discount is not null
    ) v
    left join lateral (
      select public.card_price(p) as price
        from public.prices p
       where p.category = v.category and p.name = v.name
    ) c on true
    group by v.name, c.price
    union all
    -- Gli abbonamenti venduti, non i soci che li hanno: dalla 2.4 uno stesso
    -- socio può comprarne più di uno. Le righe di member_passes non si
    -- azzerano (portano la stagione con sé, come trip_uses).
    select which, 'PASS', mp.pass_type, '', count(*), count(*) * p.price
    from public.member_passes mp
    join da_chiudere t on t.id = mp.member_id
    left join public.prices p on p.category = 'ABBONAMENTO' and p.name = mp.pass_type
    where mp.season = which
    group by mp.pass_type, p.price
    union all
    select which, 'COURSE', m.course_type, '', count(*), count(*) * p.price
    from public.members m
    join da_chiudere t on t.id = m.id
    left join public.prices p on p.category = 'CORSO' and p.name = m.course_type
    where m.course_type is not null and upper(m.course_type) <> 'NO'
    group by m.course_type, p.price
    union all
    -- La presciistica per voce, senza la tessera compresa (come preski_counts).
    select which, 'PRESKI', m.preski_type, '', count(*), sum(public.preski_course_price(m))
    from public.members m
    join da_chiudere t on t.id = m.id
    where m.preski_type is not null and upper(m.preski_type) <> 'NO'
    group by m.preski_type
    union all
    select which, 'COURSE_INCOME', 'Incasso corsi', '', count(*), sum(p.price)
    from public.members m
    join da_chiudere t on t.id = m.id
    join public.prices p on p.category = 'CORSO' and p.name = m.course_type
    having count(*) > 0
    union all
    select which, 'DEPARTURE', trim(place), 'SABATO', count(*), null
    from public.members m
    join da_chiudere t on t.id = m.id, unnest(string_to_array(m.saturday_departure, ',')) as place
    where m.saturday_departure is not null and upper(m.saturday_departure) <> 'NO' and trim(place) <> ''
    group by trim(place)
    union all
    select which, 'DEPARTURE', trim(place), 'DOMENICA', count(*), null
    from public.members m
    join da_chiudere t on t.id = m.id, unnest(string_to_array(m.sunday_departure, ',')) as place
    where m.sunday_departure is not null and upper(m.sunday_departure) <> 'NO' and trim(place) <> ''
    group by trim(place)
    union all
    -- I soci arrivati da ogni sci club affiliato (dalla 3.12): club_id non si azzera, il nome si archivia.
    select which, 'CLUB', c.name, '', count(*), null
    from public.members m
    join da_chiudere t on t.id = m.id
    join public.affiliated_clubs c on c.id = m.club_id
    group by c.name
    on conflict (season, category, label, day) do update set
      count = public.season_breakdown.count + excluded.count,
      total = coalesce(public.season_breakdown.total, 0) + coalesce(excluded.total, 0);

    -- Il bilancio della stagione: si imposta (non si somma), perché movimenti
    -- e saldo iniziale non si azzerano e una seconda chiusura li rilegge
    -- interi. collected è già quello aggiornato dall'upsert qui sopra.
    update public.season_history h set
      bank_opening = b.bank_opening,
      other_income = b.other_income,
      expenses     = b.expenses,
      bank_closing = b.bank_opening + h.collected + b.other_income - b.expenses
    from (
      select
        coalesce(
          (select a.bank_opening from public.season_accounts a where a.season = which),
          (select p.bank_closing from public.season_history p
            where p.season < which order by p.season desc limit 1),
          0) as bank_opening,
        coalesce((select sum(l.amount) from public.ledger_entries l
                   where l.season = which and l.kind = 'ENTRATA'), 0) as other_income,
        coalesce((select sum(l.amount) from public.ledger_entries l
                   where l.season = which and l.kind = 'USCITA'), 0) as expenses
    ) b
    where h.season = which;

  end if;

  -- Un solo UPDATE, e con il WHERE: le anagrafiche non sono nominate, quindi
  -- non c'è modo che questa riga le tocchi. Il WHERE serve anche a Supabase,
  -- che rifiuta gli UPDATE senza (estensione safeupdate): un "azzera tutto"
  -- scritto per sbaglio non deve poter partire.
  update public.members set
    card_number        = null,
    card_type          = null,
    family_discount    = null,
    pass_type          = null,
    preski_type        = null,
    preski_insurance   = null,
    course_type        = null,
    course_day         = null,
    insurance_list_id  = null,
    saturday_departure = null,
    sunday_departure   = null,
    total              = 0,
    paid               = 0,
    total_manual       = false,
    no_insurance       = false,
    insurance_choice   = null,
    payer_id           = null,
    notes              = null,
    enrolled_at        = null
  where id in (select id from da_chiudere);

  return query select how_many, which;
end;
$$;

comment on function public.close_season is 'Archivia in season_history/season_breakdown e azzera i dati di stagione di tutti i soci. Conserva le anagrafiche.';

/**
 * Toglie dalla stagione aperta un socio tesserato per sbaglio: la chiusura
 * della stagione fatta per una persona sola, senza archiviare niente (non è
 * una stagione finita, è un'iscrizione che non doveva esserci).
 *
 * Azzera le stesse colonne di close_season() e cancella i suoi abbonamenti
 * della stagione; l'anagrafica resta. Riservata al superadmin: sparisce una
 * quota, e con lei l'eventuale acconto dal totale incassato.
 *
 * Si ferma, invece di decidere da sola, in due casi:
 *   - paga per dei familiari: quelle schede resterebbero legate a un
 *     capofamiglia non iscritto, e chi paga per loro va deciso a mano;
 *   - ha gite segnate: sono gite fatte davvero, non si cancellano di
 *     nascosto. Si annullano prima dal pannello gite, se erano sbagliate.
 */
create or replace function public.remove_from_season(member_id uuid)
returns void
language plpgsql
security invoker
as $$
begin
  if not public.can('gestione') then
    raise exception 'Solo il superadmin può togliere un socio dalla stagione.';
  end if;

  perform 1 from public.members m
   where m.id = remove_from_season.member_id and m.enrolled_at is not null
     for update;
  if not found then
    raise exception 'Questo socio non è iscritto alla stagione.';
  end if;

  if exists (select 1 from public.members d where d.payer_id = remove_from_season.member_id) then
    raise exception 'Questo socio paga per dei familiari: togli prima il pagante dalle loro schede.';
  end if;

  if exists (select 1 from public.trip_uses u
              where u.member_id = remove_from_season.member_id
                and u.season = public.current_season()) then
    raise exception 'Questo socio ha già delle gite segnate: se sono sbagliate, annullale prima dal pannello gite.';
  end if;

  delete from public.member_passes mp
   where mp.member_id = remove_from_season.member_id
     and mp.season = public.current_season();

  update public.members m set
    card_number        = null,
    card_type          = null,
    family_discount    = null,
    pass_type          = null,
    preski_type        = null,
    preski_insurance   = null,
    course_type        = null,
    course_day         = null,
    insurance_list_id  = null,
    saturday_departure = null,
    sunday_departure   = null,
    total              = 0,
    paid               = 0,
    total_manual       = false,
    no_insurance       = false,
    insurance_choice   = null,
    payer_id           = null,
    notes              = null,
    enrolled_at        = null
  where m.id = remove_from_season.member_id;
end;
$$;

comment on function public.remove_from_season is 'Toglie un socio dalla stagione aperta (iscrizione sbagliata): azzera i dati di stagione, conserva l''anagrafica. Solo superadmin.';

alter table public.season_history   enable row level security;
alter table public.season_breakdown enable row level security;

drop policy if exists season_history_select   on public.season_history;
drop policy if exists season_history_insert   on public.season_history;
drop policy if exists season_history_update   on public.season_history;
drop policy if exists season_breakdown_select on public.season_breakdown;
drop policy if exists season_breakdown_insert on public.season_breakdown;
drop policy if exists season_breakdown_update on public.season_breakdown;

-- Lo storico si legge e si scrive solo passando da close_season(), che gira
-- come l'utente collegato: servono quindi insert e update (per l'upsert), ma
-- non delete. Una stagione archiviata non si cancella. Chiudere la stagione è
-- riservato al superadmin, come la pagina Amministrazione che la lancia: senza
-- il permesso di scrivere lo storico close_season() fallisce prima di
-- azzerare, anche chiamata dall'API a mano.
-- Leggere lo storico: chi ha il permesso storico (tesoriere e superadmin),
-- per le stagioni chiuse nel Riepilogo.
create policy season_history_select on public.season_history
  for select to authenticated using ((select public.can('storico')));
create policy season_history_insert on public.season_history
  for insert to authenticated with check ((select public.can('gestione')));
create policy season_history_update on public.season_history
  for update to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

create policy season_breakdown_select on public.season_breakdown
  for select to authenticated using ((select public.can('storico')));
create policy season_breakdown_insert on public.season_breakdown
  for insert to authenticated with check ((select public.can('gestione')));
create policy season_breakdown_update on public.season_breakdown
  for update to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

alter table public.ledger_entries  enable row level security;
alter table public.season_accounts enable row level security;

drop policy if exists ledger_entries_select  on public.ledger_entries;
drop policy if exists ledger_entries_insert  on public.ledger_entries;
drop policy if exists ledger_entries_update  on public.ledger_entries;
drop policy if exists ledger_entries_delete  on public.ledger_entries;
drop policy if exists season_accounts_select on public.season_accounts;
drop policy if exists season_accounts_insert on public.season_accounts;
drop policy if exists season_accounts_update on public.season_accounts;

-- Il bilancio è di chi ha il permesso bilancio (tesoriere e superadmin):
-- movimenti liberi (un errore si corregge o si cancella), saldo iniziale
-- scrivibile ma non cancellabile.
create policy ledger_entries_select on public.ledger_entries
  for select to authenticated using ((select public.can('bilancio')));
create policy ledger_entries_insert on public.ledger_entries
  for insert to authenticated with check ((select public.can('bilancio')));
create policy ledger_entries_update on public.ledger_entries
  for update to authenticated using ((select public.can('bilancio'))) with check ((select public.can('bilancio')));
create policy ledger_entries_delete on public.ledger_entries
  for delete to authenticated using ((select public.can('bilancio')));

create policy season_accounts_select on public.season_accounts
  for select to authenticated using ((select public.can('bilancio')));
create policy season_accounts_insert on public.season_accounts
  for insert to authenticated with check ((select public.can('bilancio')));
create policy season_accounts_update on public.season_accounts
  for update to authenticated using ((select public.can('bilancio'))) with check ((select public.can('bilancio')));

-- ---------------------------------------------------------------------------
-- Saldo di un nucleo familiare
--
-- L'incasso avviene per nucleo familiare: il capofamiglia salda l'intero
-- importo dovuto dal nucleo. La funzione sta sul database perché le righe del
-- nucleo devono cambiare in un'unica transazione: aggiornandole una alla volta
-- dal browser, una connessione interrotta lascerebbe il nucleo saldato a metà.
--
-- Chi ha già pagato più del dovuto non viene toccato (`balance > 0`): un
-- acconto in eccesso è un caso da sistemare a mano, non da azzerare in
-- silenzio.
--
-- Dalla 2.5 incassa anche il tesoriere, che non può modificare i soci: la
-- funzione gira come proprietario (security definer), controlla da sé il
-- permesso pagamenti e scrive soltanto l'acconto.
-- ---------------------------------------------------------------------------

-- Fino al 15/10/2026 senza la cifra confermata, e incassava solo i saldi
-- sopra zero: con un familiare a credito registrava più di quanto la pagina
-- aveva fatto incassare (100 invece di 70), e il credito restava da
-- "restituire". Ora si incassa il saldo del nucleo, quello che la pagina mostra.
-- Come ha pagato il socio (dalla 3.34.0, richiesta dell'11/12/2026): contanti, bonifico, POS (dalla 3.34.1) o
-- Satispay, scelto in
-- Registra soci accanto all'acconto o nell'incasso dei Pagamenti. Vuota per i pagamenti registrati prima, che
-- restano senza metodo. Una colonna sola: con due versamenti fatti in modi diversi resta l'ultimo.
alter table public.members add column if not exists payment_method text;
alter table public.members drop constraint if exists members_payment_method_check;
alter table public.members add constraint members_payment_method_check
  check (payment_method in ('contanti', 'bonifico', 'pos', 'satispay'));
comment on column public.members.payment_method is 'Come ha pagato il socio l''ultimo versamento: contanti, bonifico, pos o satispay. Vuota per i pagamenti registrati prima della 3.34.0.';

-- Dalla 3.34.0 anche il metodo dell'incasso (method), salvato sui soci che pagano e non su chi aveva solo un
-- credito. NULL lascia il metodo com'è: una pagina aperta prima del rilascio non lo manda e deve incassare lo stesso.
drop function if exists public.settle_household(uuid);
drop function if exists public.settle_household(uuid, numeric);
create or replace function public.settle_household(head_id uuid, expected numeric default null, method text default null)
returns table (members_settled bigint, amount numeric)
language plpgsql
security definer
set search_path = ''
as $$
declare
  how_many bigint;
  how_much numeric(10, 2);
begin
  if not public.can('pagamenti') then
    raise exception 'Non hai il permesso di registrare gli incassi.';
  end if;
  if settle_household.method is not null and settle_household.method not in ('contanti', 'bonifico', 'pos', 'satispay') then
    raise exception 'Metodo di pagamento non valido (%): scegliere contanti, bonifico, POS o Satispay.', settle_household.method;
  end if;

  -- Le righe del nucleo restano bloccate fino all'incasso: un altro operatore che intanto aggiunge un
  -- corso aspetta, e non si registra una cifra diversa da quella controllata qui sotto.
  perform 1 from public.members m where m.id = head_id or m.payer_id = head_id for update;
  -- Le stesse righe della vista households: il capofamiglia e chi lo indica come pagante.
  select count(*) filter (where m.balance <> 0), coalesce(sum(m.balance), 0)
    into how_many, how_much
    from public.members m
   where m.id = head_id or m.payer_id = head_id;

  -- Niente da incassare (saldato, o a credito: il credito si restituisce con set_amounts).
  if how_much <= 0 then
    return query select 0::bigint, 0::numeric;
    return;
  end if;
  -- La cifra della domanda "Hai riscosso X?": se nel frattempo un altro
  -- operatore ha cambiato qualcosa, non si incassa una cifra diversa.
  if settle_household.expected is not null and how_much <> settle_household.expected then
    raise exception 'Il saldo del nucleo è cambiato (ora % €): ricarica la pagina e ricontrolla prima di incassare.', how_much;
  end if;

  -- Il motivo lo legge log_amount_change() per lo storico degli importi.
  perform set_config('sciclub.motivo', 'Incasso dalla pagina Pagamenti', true);
  update public.members m
     set paid = m.total,
         payment_method = coalesce(settle_household.method, m.payment_method)
   where (m.id = head_id or m.payer_id = head_id)
     and m.balance > 0;
  -- Il credito di un familiare ha coperto parte del debito degli altri: si è
  -- incassata solo la differenza, quindi anche lui torna a zero.
  perform set_config('sciclub.motivo', 'Credito usato nell''incasso del nucleo', true);
  update public.members m
     set paid = m.total
   where (m.id = head_id or m.payer_id = head_id)
     and m.balance < 0;
  perform set_config('sciclub.motivo', '', true);

  return query select how_many, how_much;
end;
$$;

comment on function public.settle_household is 'Incassa il saldo del nucleo (capofamiglia e familiari a carico, crediti compresi) e lo porta a zero; con expected rifiuta se il saldo non è più quello confermato; method (contanti, bonifico, pos, satispay) si salva sui soci che pagano.';

-- «Incassa una parte» (dalla 3.48.0): uno del nucleo versa una parte del saldo. La cifra va su chi versa, il conto
-- resta quello del nucleo: chi ha una quota più bassa di quanto versa copre quella degli altri, come in
-- settle_household(). Il totale non si tocca mai. Restituisce quanto manca ancora.
create or replace function public.collect_part(head_id uuid, member_id uuid, amount numeric, expected numeric, method text)
returns numeric
language plpgsql
security definer
set search_path = ''
as $$
declare
  residual numeric(10, 2);
begin
  if not public.can('pagamenti') then
    raise exception 'Non hai il permesso di registrare gli incassi.';
  end if;
  if collect_part.method is null or collect_part.method not in ('contanti', 'bonifico', 'pos', 'satispay') then
    raise exception 'Metodo di pagamento non valido (%): scegliere contanti, bonifico, POS o Satispay.', collect_part.method;
  end if;
  -- NaN per Postgres è più grande di ogni cifra, e numeric(10, 2) arrotonda da solo: si rifiutano qui.
  if collect_part.amount is null or collect_part.amount <= 0 or collect_part.amount = 'NaN'
     or collect_part.amount <> round(collect_part.amount, 2) then
    raise exception 'L''importo da incassare deve essere una cifra maggiore di zero.';
  end if;

  -- Righe bloccate e cifra confermata: gli stessi controlli di settle_household().
  perform 1 from public.members m where m.id = collect_part.head_id or m.payer_id = collect_part.head_id for update;
  select coalesce(sum(m.balance), 0) into residual
    from public.members m
   where m.id = collect_part.head_id or m.payer_id = collect_part.head_id;
  if residual is distinct from collect_part.expected then
    raise exception 'Il saldo del nucleo è cambiato (ora % €): ricarica la pagina e ricontrolla prima di incassare.', residual;
  end if;
  if collect_part.amount > residual then
    raise exception 'L''importo supera il saldo del nucleo (% €).', residual;
  end if;

  perform set_config('sciclub.motivo', 'Incasso di una parte dalla pagina Pagamenti', true);
  update public.members m
     set paid = m.paid + collect_part.amount,
         payment_method = collect_part.method
   where m.id = collect_part.member_id
     and (m.id = collect_part.head_id or m.payer_id = collect_part.head_id)
     and m.enrolled_at is not null;
  if not found then
    raise exception 'Chi versa non fa parte del nucleo: ricarica la pagina.';
  end if;

  -- Versato tutto: le quote del nucleo si pareggiano, così nessuno resta a debito o a credito.
  if collect_part.amount = residual then
    perform set_config('sciclub.motivo', 'Nucleo saldato: versamenti riportati sulle quote', true);
    update public.members m
       set paid = m.total
     where (m.id = collect_part.head_id or m.payer_id = collect_part.head_id)
       and m.balance <> 0;
  end if;
  perform set_config('sciclub.motivo', '', true);
  return residual - collect_part.amount;
end;
$$;

comment on function public.collect_part is 'Registra su un socio del nucleo (member_id) una parte del saldo, non più del residuo; expected rifiuta se il saldo non è più quello confermato. Restituisce il residuo. Permesso pagamenti.';

-- ---------------------------------------------------------------------------
-- Importi scritti a mano, rimborsi e storico
--
-- Il form Soci ricalcola il totale dal listino a ogni salvataggio. Uno sconto
-- fatto a mano si perdeva al salvataggio dopo: con total_manual il form lo
-- lascia com'è, e il socio risulta "con il totale fatto a mano".
--
-- Tesoriere e admin (permesso pagamenti) cambiano totale e pagato dalla
-- pagina Pagamenti con set_amounts(), sempre con il motivo: un rimborso
-- (fa due lezioni del corso e smette) abbassa il pagato. Il tesoriere non
-- modifica i soci, quindi la funzione è security definer e tocca solo quei
-- due campi.
--
-- Ogni cambio di totale o pagato, da qualunque pagina, finisce in
-- member_amount_changes: lo scrive un trigger, non le pagine, così non se ne
-- perde nessuno. Il motivo arriva da chi fa la modifica (set_config
-- 'sciclub.motivo' nella stessa transazione); senza, è una modifica della
-- scheda dal form Soci.
-- ---------------------------------------------------------------------------

alter table public.members add column if not exists total_manual boolean not null default false;
comment on column public.members.total_manual is 'Totale scritto a mano (sconti): il form Soci non lo ricalcola dal listino.';

create table if not exists public.member_amount_changes (
  id          uuid primary key default gen_random_uuid(),
  member_id   uuid not null references public.members (id) on delete cascade,
  -- clock_timestamp e non now(): due modifiche nella stessa transazione
  -- (incasso di un nucleo) restano in ordine.
  changed_at  timestamptz not null default clock_timestamp(),
  changed_by  uuid default auth.uid(),
  old_total   numeric(10, 2),
  new_total   numeric(10, 2),
  old_paid    numeric(10, 2),
  new_paid    numeric(10, 2),
  reason      text
);

create index if not exists member_amount_changes_member_idx
  on public.member_amount_changes (member_id, changed_at desc);
alter table public.member_amount_changes alter column changed_at set default clock_timestamp();

comment on table public.member_amount_changes is 'Storico dei cambi di totale e pagato dei soci, scritto dal trigger log_amount_change.';

-- Nessuna policy: si legge con amount_history(), si scrive solo dal trigger.
alter table public.member_amount_changes enable row level security;

create or replace function public.log_amount_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- La chiusura della stagione e "Togli dalla stagione" azzerano gli importi
  -- di tutti: non sono modifiche di un socio, e riempirebbero lo storico.
  -- Only those (superadmin, or SQL Editor without a user): anyone else changing the
  -- amounts of a member not enrolled is logged too.
  if new.enrolled_at is null and (auth.uid() is null or public.can('gestione')) then
    return new;
  end if;
  if new.total is distinct from old.total or new.paid is distinct from old.paid then
    insert into public.member_amount_changes (member_id, old_total, new_total, old_paid, new_paid, reason)
    values (new.id, old.total, new.total, old.paid, new.paid,
            nullif(current_setting('sciclub.motivo', true), ''));
  end if;
  return new;
end;
$$;

drop trigger if exists log_amount_change on public.members;
create trigger log_amount_change
  after update of total, paid on public.members
  for each row execute function public.log_amount_change();

-- Cambia totale e pagato di un iscritto della stagione, con il motivo.
-- Un totale cambiato qui resta: il socio passa a "totale a mano".
create or replace function public.set_amounts(member_id uuid, total numeric, paid numeric, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('pagamenti') then
    raise exception 'Non hai il permesso di modificare gli importi.';
  end if;
  if nullif(trim(set_amounts.reason), '') is null then
    raise exception 'Scrivi il motivo della modifica (es. rimborso corso: fatte 2 lezioni).';
  end if;
  if set_amounts.total is null or set_amounts.paid is null
     or set_amounts.total < 0 or set_amounts.paid < 0 then
    raise exception 'Quota e già versato devono essere cifre, zero o più.';
  end if;

  perform set_config('sciclub.motivo', trim(set_amounts.reason), true);
  update public.members m set
    total        = set_amounts.total,
    paid         = set_amounts.paid,
    total_manual = m.total_manual or set_amounts.total is distinct from m.total
   where m.id = set_amounts.member_id
     and m.enrolled_at is not null;
  -- Subito dopo l'UPDATE: anche PERFORM imposta FOUND, e lo metterebbe sempre a vero.
  if not found then
    raise exception 'Socio non trovato fra gli iscritti della stagione: ricarica la pagina.';
  end if;
  -- Il motivo vale per questa modifica sola, non per le altre della transazione.
  perform set_config('sciclub.motivo', '', true);
end;
$$;

comment on function public.set_amounts is 'Cambia totale e pagato di un iscritto (rimborsi, correzioni), con il motivo. Permesso pagamenti.';

-- Lo storico degli importi di un socio, dal più recente, con chi l'ha fatto.
create or replace function public.amount_history(member_id uuid)
returns table (changed_at timestamptz, old_total numeric, new_total numeric,
               old_paid numeric, new_paid numeric, reason text, changed_by text)
language sql
stable
security definer
set search_path = ''
as $$
  select c.changed_at, c.old_total, c.new_total, c.old_paid, c.new_paid, c.reason, p.email
    from public.member_amount_changes c
    left join public.profiles p on p.user_id = c.changed_by
   where public.can('soci', 'pagamenti')
     and c.member_id = amount_history.member_id
   order by c.changed_at desc, c.id;
$$;

comment on function public.amount_history is 'Storico dei cambi di totale e pagato di un socio. Permesso soci o pagamenti.';

do $$
declare f text;
begin
  foreach f in array array['public.set_amounts(uuid, numeric, numeric, text)', 'public.amount_history(uuid)',
                            'public.collect_part(uuid, uuid, numeric, numeric, text)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke all on function %s from anon', f);
    end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Abbonamenti a viaggi
--
-- Il listino vende "Abbonamento 5 viaggi SABATO / DOMENICA / MARTEDÌ / JOLLY",
-- ma l'abbonamento era finora solo un valore testuale nella riga del socio,
-- senza alcun conteggio delle gite effettuate.
--
-- Numero di gite e giorno di validità sono proprietà del listino, non del
-- socio: stanno qui, accanto al prezzo. Il socio continua a puntare al listino
-- con `pass_type`.
--
-- JOLLY vale qualunque giorno: è un giorno come gli altri in tabella, e sono
-- le query a decidere se includerlo.
-- ---------------------------------------------------------------------------

alter table public.prices add column if not exists trips int;
alter table public.prices add column if not exists day text;

alter table public.prices drop constraint if exists prices_day_valid;
alter table public.prices add constraint prices_day_valid
  check (day is null or day in ('SABATO', 'DOMENICA', 'MARTEDI', 'JOLLY'));

alter table public.prices drop constraint if exists prices_trips_positive;
alter table public.prices add constraint prices_trips_positive
  check (trips is null or trips > 0);

comment on column public.prices.trips is 'Quante gite comprende l''abbonamento. NULL per tutto ciò che non è un abbonamento a viaggi.';
comment on column public.prices.day is 'Giorno dell''abbonamento. JOLLY = utilizzabile in qualsiasi giorno.';

-- Viaggi e giorno si leggono dal nome dell'opzione ("Abbonamento 5 viaggi
-- SABATO"): il listino arriva dal foglio Excel, dove sono scritti lì dentro e
-- basta.
--
-- Il riempimento è un trigger e non un UPDATE una tantum perché lo schema si
-- lancia PRIMA di caricare i dati: un UPDATE qui non troverebbe nessuna riga,
-- e il listino entrerebbe senza abbonamenti riconoscibili. Così invece ogni
-- riga si sistema da sé quando entra, in qualsiasi ordine si facciano le cose.
--
-- Tocca solo i campi lasciati vuoti: una correzione fatta a mano dalla
-- dashboard resta dov'è.
create or replace function public.fill_pass_details()
returns trigger
language plpgsql
as $$
begin
  if new.category = 'ABBONAMENTO' and new.trips is null and new.day is null then
    new.trips := nullif(substring(new.name from '(\d+)\s*[vV]iagg'), '')::int;
    new.day := case
      when upper(new.name) like '%SABATO%'   then 'SABATO'
      when upper(new.name) like '%DOMENICA%' then 'DOMENICA'
      when upper(new.name) like '%MARTED%'   then 'MARTEDI'
      when upper(new.name) like '%JOLLY%'    then 'JOLLY'
    end;

    -- Un abbonamento senza numero di viaggi (es. il corso di presciistica)
    -- non è un abbonamento a gite: resta senza giorno.
    if new.trips is null then
      new.day := null;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists fill_pass_details on public.prices;
create trigger fill_pass_details
  before insert or update on public.prices
  for each row execute function public.fill_pass_details();

-- Le righe già in tabella (database creato prima di questa aggiunta) passano
-- dal trigger con un aggiornamento a vuoto.
update public.prices set name = name
 where category = 'ABBONAMENTO' and trips is null and day is null;

-- ---------------------------------------------------------------------------
-- Abbonamenti dei soci
--
-- Fino alla 2.3 l'abbonamento era una colonna del socio (members.pass_type):
-- uno a testa. Ma chi finisce le cinque gite ne ricompra un altro, anche di
-- un giorno diverso (prima SABATO, poi JOLLY), e con una colonna sola il
-- secondo cancellava il primo insieme al conto delle gite fatte.
--
-- Qui una riga = un abbonamento comprato. Come trip_uses, le righe portano la
-- stagione con sé e non si cancellano alla chiusura: l'anno dopo non
-- compaiono più (si guarda solo la stagione aperta) ma restano consultabili.
--
-- members.pass_type resta, come riassunto scritto dal trigger qui sotto
-- ("Abbonamento 5 viaggi SABATO ×2 + ..."): lo leggono la ricerca del tablet,
-- il pannello Pagamenti e il sito di ricerca, che così non cambiano. Nessuno
-- lo scrive più a mano.
-- ---------------------------------------------------------------------------

create table if not exists public.member_passes (
  id          uuid primary key default gen_random_uuid(),
  member_id   uuid not null references public.members (id) on delete cascade,
  season      timestamptz not null default public.current_season(),
  -- Il nome della voce di listino (prices.name, categoria ABBONAMENTO): numero
  -- di gite e giorno stanno lì.
  pass_type   text not null,
  created_at  timestamptz not null default now(),
  -- Id del gesto, generato dalla pagina: rende ripetibile l'aggiunta (vedi
  -- add_pass() e il salvataggio del form Soci). NULL per le righe spostate
  -- dalla vecchia colonna.
  client_id   uuid
);

alter table public.member_passes drop constraint if exists member_passes_client_id_key;
alter table public.member_passes add constraint member_passes_client_id_key unique (client_id);

create index if not exists member_passes_member_idx on public.member_passes (member_id, season);

comment on table public.member_passes is 'Abbonamenti a viaggi comprati dai soci: una riga per abbonamento, con la sua stagione.';

-- Il riassunto in members.pass_type. Guarda solo la stagione aperta: un
-- abbonamento dell'anno scorso non deve far sembrare abbonato chi non lo è.
create or replace function public.sync_pass_type()
returns trigger
language plpgsql
as $$
declare
  chi uuid := coalesce(new.member_id, old.member_id);
begin
  update public.members m set pass_type = (
    select string_agg(t.pass_type || case when t.quanti > 1 then ' ×' || t.quanti else '' end,
                      ' + ' order by t.primo)
      from (select mp.pass_type, count(*) as quanti, min(mp.created_at) as primo
              from public.member_passes mp
             where mp.member_id = chi and mp.season = public.current_season()
             group by mp.pass_type) t)
   where m.id = chi;
  return null;
end;
$$;

drop trigger if exists sync_pass_type on public.member_passes;
create trigger sync_pass_type
  after insert or delete or update of pass_type on public.member_passes
  for each row execute function public.sync_pass_type();

-- Le schede dei soci tengono le voci del listino per nome. Rinominare una voce
-- da Impostazioni rinomina anche le scelte dei soci: altrimenti il form Soci
-- non le ritrova e al primo salvataggio le cancella (tessera, corso...), e il
-- pannello gite non trova più gite e giorno dell'abbonamento. Gli abbonamenti
-- delle stagioni chiuse restano col nome di allora.
create or replace function public.rename_price_choices()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  case new.category
    when 'TESSERA'      then update public.members set card_type       = new.name where card_type       = old.name;
    when 'FAMIGLIA'     then update public.members set family_discount = new.name where family_discount = old.name;
    when 'CORSO'        then update public.members set course_type     = new.name where course_type     = old.name;
    when 'PRESCIISTICA' then update public.members set preski_type     = new.name where preski_type     = old.name;
    when 'ABBONAMENTO'  then
      update public.member_passes set pass_type = new.name
       where pass_type = old.name and season = public.current_season();
  end case;
  return null;
end;
$$;

revoke all on function public.rename_price_choices() from public;

drop trigger if exists rename_price_choices on public.prices;
create trigger rename_price_choices
  after update of name on public.prices
  for each row when (old.name is distinct from new.name)
  execute function public.rename_price_choices();

-- ---------------------------------------------------------------------------
-- Gite usate
--
-- Una riga = una gita. La registrazione è una sola pressione: nessuna data da
-- scegliere (viene usata quella del giorno) e nessun numero di persone (per
-- due partecipanti si registra due volte).
--
-- La data serve a ritrovare e annullare una registrazione sbagliata, non a
-- ricostruire il calendario della stagione: una gita segnata il giorno dopo
-- lascia comunque il conteggio corretto.
--
-- Le righe non si cancellano a fine stagione: portano la stagione con sé, e
-- così l'anno prossimo si può ancora guardare com'era andata.
-- ---------------------------------------------------------------------------

create table if not exists public.trip_uses (
  id            uuid primary key default gen_random_uuid(),
  member_id     uuid not null references public.members (id) on delete cascade,

  -- Fissata alla registrazione: se una gita viene segnata a settembre inoltrato
  -- resta nella stagione in cui è stata fatta.
  season        timestamptz not null default public.current_season(),

  trip_date     date not null default current_date,
  logged_at     timestamptz not null default now(),

  -- Identificativo della pressione, generato dal telefono PRIMA di partire con
  -- la chiamata. Serve a distinguere "l'operatore ha premuto due volte" da "ha
  -- premuto una volta e la risposta si è persa": vedi use_trip().
  client_id     uuid
);

-- Prima una riga poteva valere più gite e portarsi dietro i nomi di chi era
-- salito: adesso vale una gita e basta, e le colonne vanno tolte anche dai
-- database creati con la versione precedente.
alter table public.trip_uses drop column if exists quante;
alter table public.trip_uses drop column if exists partecipanti;
alter table public.trip_uses drop column if exists nota;

alter table public.trip_uses add column if not exists client_id uuid;

-- Le righe segnate prima di questa aggiunta hanno client_id nullo, e in
-- Postgres i NULL non fanno conflitto fra loro: restano dov'erano.
alter table public.trip_uses drop constraint if exists trip_uses_client_id_key;
alter table public.trip_uses add constraint trip_uses_client_id_key unique (client_id);

comment on column public.trip_uses.client_id is 'Id della pressione, generato dal telefono. Rende use_trip() ripetibile senza scalare due gite.';

create index if not exists trip_uses_member_idx on public.trip_uses (member_id);
create index if not exists trip_uses_season_idx on public.trip_uses (season);

comment on table public.trip_uses is 'Registro delle gite scalate dagli abbonamenti: una riga per gita. Ci si scrive solo con use_trip().';

-- Da quale abbonamento è stata scalata la gita: con più abbonamenti per socio
-- il conto "fatte/restano" è per abbonamento. NULL per le gite delle stagioni
-- passate, segnate quando l'abbonamento era uno solo.
--
-- Senza "on delete": un abbonamento da cui sono già state scalate gite non si
-- può cancellare. Toglierlo farebbe sparire gite davvero fatte.
alter table public.trip_uses add column if not exists pass_id uuid references public.member_passes (id);
create index if not exists trip_uses_pass_idx on public.trip_uses (pass_id);

-- Ogni abbonamento della stagione aperta, con le sue gite fatte e residue.
-- La legge il form Soci (un riquadro per abbonamento) e use_trip() per
-- scegliere da quale scalare.
create or replace view public.pass_status as
select
  mp.id                                 as pass_id,
  mp.member_id,
  mp.pass_type,
  p.day,
  p.trips                               as trips_total,
  coalesce(u.used, 0)::int              as trips_used,
  (p.trips - coalesce(u.used, 0))::int  as trips_left,
  mp.created_at,
  -- Il prezzo di listino: il form Soci lo somma nel totale del socio.
  p.price
from public.member_passes mp
join public.prices p
  on  p.category = 'ABBONAMENTO'
  and p.name      = mp.pass_type
  and p.trips is not null
left join (
  select pass_id, count(*) as used
    from public.trip_uses
   where pass_id is not null
   group by pass_id
) u on u.pass_id = mp.id
where mp.season = public.current_season();

alter view public.pass_status set (security_invoker = true);

comment on view public.pass_status is 'Abbonamenti della stagione aperta, uno per riga, con gite fatte e residue.';

-- Una riga per socio, con le gite di tutti i suoi abbonamenti sommate: è
-- quello che il pannello gite mostra sul telefono (una scheda per persona).
-- `day` è il giorno del primo abbonamento, per le pagine rimaste alla
-- versione precedente; `days` li ha tutti, ed è quello che usa il filtro.
create or replace view public.trip_passes as
select
  m.id                                  as member_id,
  m.last_name,
  m.first_name,
  m.phone,
  m.email,
  m.payer_id,
  m.pass_type                           as pass_name,
  (array_agg(s.day order by s.created_at))[1] as day,
  sum(s.trips_total)::int               as trips_total,
  sum(s.trips_used)::int                as trips_used,
  sum(s.trips_left)::int                as trips_left,
  array_agg(distinct s.day)             as days,
  count(*)::int                         as passes,
  -- La nota della scheda (dalla 3.24), per il pannello gite: in fondo, perché
  -- create or replace view può solo aggiungere colonne dopo quelle che ci sono.
  m.notes
from public.members m
join public.pass_status s on s.member_id = m.id
where m.enrolled_at is not null
group by m.id, m.last_name, m.first_name, m.phone, m.email, m.payer_id, m.pass_type, m.notes;

alter view public.trip_passes set (security_invoker = true);

comment on view public.trip_passes is 'Abbonamenti a viaggi della stagione corrente, sommati per socio, con gite fatte e residue.';

-- Riepilogo: abbonamenti venduti nella stagione aperta, per tipo.
create or replace view public.pass_counts as
select mp.pass_type as name, count(*) as count
from public.member_passes mp
where mp.season = public.current_season()
group by mp.pass_type;

alter view public.pass_counts set (security_invoker = true);

-- Riepilogo per sci club (dalla 3.12, riquadri dalla 3.12.2): le tabelle del Riepilogo divise fra Don Bosco (club
-- vuoto: i soci senza club) e ogni sci club affiliato, con le stesse regole, gli stessi nomi e gli stessi prezzi di
-- card_counts (TESSERE), preski_counts (PRESCIISTICA), pass_counts (ABBONAMENTI) e course_counts (CORSI); SOCI sono i
-- tesserati (card_holder()). Abbonamenti e corsi senza prezzo, come le loro viste: lo mette la pagina dal listino.
-- Sommati, i gruppi danno quelle viste (supabase/test_ruoli.sh): se ne cambia una, cambia anche qui.
create or replace view public.club_counts as
select c.name as club, v.section, v.name, count(*) as count, v.price,
       case when v.section in ('TESSERE', 'PRESCIISTICA') then count(*) * coalesce(v.price, 0) end as total
from (
  select m.club_id, 'SOCI' as section, '' as name, null::numeric as price
    from public.members m
   where m.enrolled_at is not null and public.card_holder(m)
  union all
  select t.club_id, 'TESSERE', t.name, cp.price
    from (
      select m.club_id, m.card_type as name, 'TESSERA' as category
        from public.members m
       where m.enrolled_at is not null
         and m.card_type is not null
         and upper(m.card_type) <> 'NO'
         and not exists (select 1 from public.prices pp
                          where pp.category = 'PRESCIISTICA' and pp.name = m.preski_type and not pp.course_only)
      union all
      select m.club_id, public.preski_card(m), 'TESSERA'
        from public.members m
       where m.enrolled_at is not null and m.preski_type is not null and public.preski_card(m) is not null
      union all
      select m.club_id, m.family_discount, 'FAMIGLIA'
        from public.members m
       where m.enrolled_at is not null and m.family_discount is not null
    ) t
    left join lateral (
      select public.card_price(p)::numeric(10, 2) as price
        from public.prices p
       where p.category = t.category and p.name = t.name
    ) cp on true
  union all
  select m.club_id, 'PRESCIISTICA', m.preski_type, public.preski_course_price(m)
    from public.members m
   where m.enrolled_at is not null and m.preski_type is not null and upper(m.preski_type) <> 'NO'
  union all
  select m.club_id, 'CORSI', m.course_type, null
    from public.members m
   where m.enrolled_at is not null and m.course_type is not null and upper(m.course_type) <> 'NO'
  union all
  select m.club_id, 'ABBONAMENTI', mp.pass_type, null
    from public.member_passes mp
    join public.members m on m.id = mp.member_id
   where mp.season = public.current_season()
) v
left join public.affiliated_clubs c on c.id = v.club_id
group by c.name, v.section, v.name, v.price;

alter view public.club_counts set (security_invoker = true);

-- Gli incassi per gruppo (dalla 3.12.2): soci, totale teorico, incassato e da incassare di Don Bosco (club vuoto) e di
-- ogni sci club affiliato, con le regole di season_totals (sommati la danno).
create or replace view public.club_totals as
select c.name as club,
       count(*)                  as members,
       coalesce(sum(m.total), 0)   as total_due,
       coalesce(sum(m.paid), 0)    as total_collected,
       coalesce(sum(m.balance), 0) as outstanding
from public.members m
left join public.affiliated_clubs c on c.id = m.club_id
where m.enrolled_at is not null
group by c.name;

alter view public.club_totals set (security_invoker = true);

/**
 * Scala una gita dall'abbonamento di un socio.
 *
 * Il controllo sul residuo sta qui e non nella pagina: due telefoni che
 * segnano la stessa gita nello stesso momento non possono far scendere il
 * contatore sotto zero.
 *
 * `client_id` è l'id della pressione, generato dal telefono prima di
 * chiamare. Chi segna le gite è sul pullman alle sette del mattino, dove la
 * linea va e viene: se la richiesta arriva ma la risposta si perde, la pagina
 * non può sapere se la gita è stata scalata, e riprovare rischierebbe di
 * scalarla due volte. Con l'id della pressione il secondo tentativo viene
 * riconosciuto come lo stesso gesto e non scala niente: la chiamata si può
 * ripetere quante volte serve.
 */
-- La firma è cambiata più volte (prima accettava numero di gite, data e
-- partecipanti; poi il solo socio): `create or replace` da solo lascerebbe in
-- giro le vecchie versioni come funzioni sovrapposte, e la chiamata
-- diventerebbe ambigua.
drop function if exists public.use_trip(uuid, int, date, text, text);
drop function if exists public.use_trip(uuid, int, date);
drop function if exists public.use_trip(uuid);
-- Dalla 2.4 c'è anche il giorno: con due versioni in piedi PostgREST non
-- saprebbe quale chiamare ("function is not unique").
drop function if exists public.use_trip(uuid, uuid);

-- client_id e day hanno un default perché una pagina già aperta sul
-- telefono, rimasta alla versione precedente, continua a chiamare con meno
-- argomenti — e le gite rimaste in coda senza linea partono comunque con il
-- formato di quando sono state segnate. Meglio che funzionino piuttosto che
-- rispondere "funzione non trovata" a chi sta caricando il pullman.
--
-- `day` è il giorno scelto nel pannello (SABATO, DOMENICA, MARTEDI, JOLLY),
-- o NULL con "tutti".
--
-- Dalla 2.5 girano come proprietario (security definer), come cancel_trip()
-- e add_pass(): chi segna le gite (permesso gite) legge i soci ma non li
-- modifica, e senza il permesso di modificarli il FOR UPDATE qui sotto non
-- troverebbe la riga da bloccare. Il permesso lo controllano da sé.
create or replace function public.use_trip(member_id uuid, client_id uuid default gen_random_uuid(), day text default null)
returns table (trips_used int, trips_left int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  abbonamento uuid;
begin
  if not public.can('gite') then
    raise exception 'Non hai il permesso di segnare le gite.';
  end if;

  -- FOR UPDATE sulla riga del socio: chi arriva secondo aspetta e rilegge il
  -- residuo aggiornato invece di scalare sullo stesso conteggio. Serializza
  -- anche i ritentativi, che quindi trovano già scritta la pressione di prima.
  perform 1 from public.members m where m.id = use_trip.member_id for update;

  -- Questa pressione è già registrata: è un ritentativo, non una gita nuova.
  -- Si risponde com'era andata la prima volta, senza errore "esaurito" nel
  -- caso quella di prima fosse l'ultima gita disponibile.
  if exists (select 1 from public.trip_uses u where u.client_id = use_trip.client_id) then
    return query
      select a.trips_used, a.trips_left
        from public.trip_passes a
       where a.member_id = use_trip.member_id;
    return;
  end if;

  -- Da quale abbonamento scalare: prima quello del giorno scelto, poi il
  -- JOLLY (vale tutti i giorni), poi il più vecchio con gite libere.
  --
  -- Il giorno è una preferenza, non un divieto: quando si segna la gita il
  -- socio è già sul pullman, e rifiutarla lascerebbe una gita fatta senza
  -- traccia. Si rifiuta solo quando non resta niente in nessun abbonamento,
  -- come prima della 2.4.
  select s.pass_id into abbonamento
    from public.pass_status s
   where s.member_id = use_trip.member_id
     and s.trips_left > 0
   order by case
              when use_trip.day is null     then 0
              when s.day = use_trip.day     then 0
              when s.day = 'JOLLY'          then 1
              else 2
            end,
            s.created_at
   limit 1;

  if abbonamento is null then
    if exists (select 1 from public.pass_status s where s.member_id = use_trip.member_id) then
      raise exception 'Abbonamento esaurito: non restano gite da scalare.';
    end if;
    raise exception 'Questo socio non ha un abbonamento a viaggi in questa stagione.';
  end if;

  -- `on conflict` è la rete di sicurezza sotto al controllo qui sopra: due
  -- richieste con lo stesso id arrivate insieme non possono diventare due
  -- righe, qualunque cosa faccia il lock.
  insert into public.trip_uses (member_id, pass_id, client_id)
  values (use_trip.member_id, abbonamento, use_trip.client_id)
  on conflict on constraint trip_uses_client_id_key do nothing;

  return query
    select a.trips_used, a.trips_left
      from public.trip_passes a
     where a.member_id = use_trip.member_id;
end;
$$;

comment on function public.use_trip is 'Scala una gita da un abbonamento del socio (prima quello del giorno, poi JOLLY, poi il più vecchio), con la data di oggi. Ripetibile: la stessa client_id non scala due gite.';

/**
 * Annulla una registrazione sbagliata. Si cancella una riga precisa, non
 * "l'ultima": chi corregge deve vedere cosa sta togliendo.
 */
create or replace function public.cancel_trip(trip_id uuid)
returns table (trips_used int, trips_left int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  who uuid;
begin
  if not public.can('gite') then
    raise exception 'Non hai il permesso di annullare le gite.';
  end if;

  delete from public.trip_uses u where u.id = trip_id returning u.member_id into who;
  if who is null then
    raise exception 'Questa registrazione non esiste più.';
  end if;

  return query
    select a.trips_used, a.trips_left
      from public.trip_passes a
     where a.member_id = who;
end;
$$;

comment on function public.cancel_trip is 'Cancella una gita registrata per errore e restituisce il nuovo residuo.';

/**
 * Vende un abbonamento a un socio dal pannello gite: aggiunge la riga e
 * mette il prezzo di listino nel totale del socio (e nell'acconto, se
 * `paid`), tutto nella stessa transazione.
 *
 * Fino alla 2.3 il telefono scriveva da sé il nuovo totale, calcolato su
 * quello letto prima: una modifica fatta nel frattempo da un altro operatore
 * andava persa. Qui la somma la fa il database sul valore di quel momento.
 *
 * Ripetibile come use_trip(): la stessa client_id non vende due abbonamenti.
 *
 * Il form Soci non la usa: lì il totale lo ricalcola la pagina da tutte le
 * voci scelte, e le righe le scrive insieme al socio.
 */
create or replace function public.add_pass(member_id uuid, pass_type text, paid boolean default false,
                                           client_id uuid default gen_random_uuid())
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  prezzo numeric(10, 2);
begin
  if not public.can('gite') then
    raise exception 'Non hai il permesso di vendere abbonamenti.';
  end if;

  perform 1 from public.members m
   where m.id = add_pass.member_id and m.enrolled_at is not null
     for update;
  if not found then
    raise exception 'Socio non trovato fra gli iscritti della stagione.';
  end if;

  if exists (select 1 from public.member_passes mp where mp.client_id = add_pass.client_id) then
    return;
  end if;

  select p.price into prezzo
    from public.prices p
   where p.category = 'ABBONAMENTO' and p.name = add_pass.pass_type and p.trips is not null;
  if prezzo is null then
    raise exception 'L''abbonamento «%» non è nel listino.', add_pass.pass_type;
  end if;

  insert into public.member_passes (member_id, pass_type, client_id)
  values (add_pass.member_id, add_pass.pass_type, add_pass.client_id);

  perform set_config('sciclub.motivo', format('Abbonamento «%s» dal pannello gite%s',
    add_pass.pass_type, case when add_pass.paid then ', pagato' else '' end), true);
  update public.members m set
    total = m.total + prezzo,
    paid  = m.paid + case when add_pass.paid then prezzo else 0 end
   where m.id = add_pass.member_id;
  perform set_config('sciclub.motivo', '', true);
end;
$$;

comment on function public.add_pass is 'Aggiunge un abbonamento a un socio e ne somma il prezzo al totale (e all''acconto se pagato). Ripetibile con la stessa client_id.';

alter table public.trip_uses enable row level security;

drop policy if exists trip_uses_select on public.trip_uses;
drop policy if exists trip_uses_insert on public.trip_uses;
drop policy if exists trip_uses_delete on public.trip_uses;

-- Si scrive e si corregge solo passando da use_trip() e cancel_trip(), che
-- controllano da sé il permesso gite: nessuna policy di scrittura. Leggono il
-- form Soci (gite fatte per abbonamento), il pannello gite e il Riepilogo.
-- Anche l'Elenco soci, che apre la scheda in sola lettura (27/11/2026): senza, le gite fatte risulterebbero zero.
create policy trip_uses_select on public.trip_uses
  for select to authenticated using ((select public.can('soci', 'elenco', 'cerca', 'gite', 'stampe', 'riepilogo')));

-- Abbonamenti dei soci: li scrive il form Soci (permesso soci), il pannello
-- gite passa da add_pass(). Niente update: un abbonamento sbagliato si toglie
-- e si rimette (e se ha già delle gite non si toglie, vedi trip_uses.pass_id).
alter table public.member_passes enable row level security;

drop policy if exists member_passes_select on public.member_passes;
drop policy if exists member_passes_insert on public.member_passes;
drop policy if exists member_passes_delete on public.member_passes;

create policy member_passes_select on public.member_passes
  for select to authenticated using ((select public.can('soci', 'elenco', 'cerca', 'gite', 'stampe', 'riepilogo')));
create policy member_passes_insert on public.member_passes
  for insert to authenticated with check ((select public.can('soci')));
create policy member_passes_delete on public.member_passes
  for delete to authenticated using ((select public.can('soci')));

-- ---------------------------------------------------------------------------
-- Presciistica: da abbonamento a voce a sé
--
-- Era una voce del listino fra gli ABBONAMENTO e finiva in pass_type: chi
-- aveva l'abbonamento alle gite non poteva avere anche la presciistica, e dal
-- pannello gite a chi aveva la presciistica non si poteva dare un
-- abbonamento. Ora ha categoria e colonna sue (preski_type).
--
-- Il check della categoria è scritto nel create table, che su un database
-- già esistente non viene rieseguito: qui si rimpiazza. Le due UPDATE
-- spostano quello che c'era; rieseguite non trovano più niente da spostare.
-- ---------------------------------------------------------------------------

alter table public.prices drop constraint if exists prices_category_check;
alter table public.prices add constraint prices_category_check
  check (category in ('TESSERA', 'FAMIGLIA', 'ABBONAMENTO', 'CORSO', 'PRESCIISTICA'));

update public.prices p set category = 'PRESCIISTICA'
 where p.category = 'ABBONAMENTO'
   and upper(p.name) like '%PRESCIISTIC%'
   and not exists (select 1 from public.prices q
                    where q.category = 'PRESCIISTICA' and q.name = p.name);

update public.members set preski_type = pass_type, pass_type = null
 where upper(pass_type) like '%PRESCIISTIC%';

-- ---------------------------------------------------------------------------
-- Abbonamenti: dalla colonna del socio alle righe di member_passes
--
-- Chi aveva già un abbonamento nella stagione aperta (members.pass_type,
-- scritto dalle pagine fino alla 2.3) riceve la sua riga, e le gite già
-- scalate vengono attaccate a quell'abbonamento. Rieseguito, non trova più
-- niente da spostare: chi ha già una riga nella stagione viene saltato, e le
-- gite con pass_id già scritto non si toccano.
--
-- Va rilanciato anche dopo un caricamento da Excel (generate_migration.py
-- scrive pass_type come nella 1.x): è così che quei soci ottengono le righe.
-- ---------------------------------------------------------------------------

insert into public.member_passes (member_id, pass_type, season, created_at)
select m.id, m.pass_type, public.current_season(), coalesce(m.enrolled_at, now())
  from public.members m
 where m.enrolled_at is not null
   and exists (select 1 from public.prices p
                where p.category = 'ABBONAMENTO' and p.name = m.pass_type and p.trips is not null)
   and not exists (select 1 from public.member_passes mp
                    where mp.member_id = m.id and mp.season = public.current_season());

update public.trip_uses u set pass_id = (
  select mp.id from public.member_passes mp
   where mp.member_id = u.member_id and mp.season = u.season
   order by mp.created_at
   limit 1)
 where u.pass_id is null
   and u.season = public.current_season();

-- ---------------------------------------------------------------------------
-- Social: post e campagne degli sponsor
--
-- La pagina web/social.html prepara immagini e testi da pubblicare a mano su
-- Instagram e Facebook (grafica "C · Skipass", disegni in
-- web/social-templates.js). Qui restano i dati di ogni post, così si
-- ritrovano, si correggono e si sa quali sono già usciti.
--
-- Una campagna sponsor è un post di tipo 'sponsor' legato a uno sponsor: il
-- marchio (logo, colori, se è un alcolico) sta in sponsors, i testi della
-- campagna nel post. Una tabella delle campagne servirà quando uno sponsor
-- ne avrà più d'una da tenere insieme; per ora un post = una campagna.
-- ---------------------------------------------------------------------------

create table if not exists public.sponsors (
  id           uuid primary key default gen_random_uuid(),
  name         text not null unique,
  -- A schermo nei post: "Main sponsor", "Sponsor", "Partner".
  level        text not null default 'Sponsor',
  url          text,
  -- Profilo Instagram, senza @.
  handle       text,
  -- Loghi come immagini dentro il database (data URL): restano sullo stesso
  -- dominio della pagina, e il PNG del post si genera nel browser senza che
  -- il browser lo blocchi come immagine di un altro sito. Uno per fondi
  -- chiari, uno (facoltativo) per fondi scuri.
  logo         text,
  logo_dark    text,
  -- I tre colori del marchio: fondo scuro, fondo chiaro, accento.
  color_dark   text not null default '#14202E',
  color_light  text not null default '#FFFFFF',
  color_accent text not null default '#FCCF02',
  -- Bevanda alcolica: ogni formato porta l'avvertenza di legge.
  alcohol      boolean not null default false,
  created_at   timestamptz not null default now()
);

alter table public.sponsors drop constraint if exists sponsors_colors_valid;
alter table public.sponsors add constraint sponsors_colors_valid check (
  color_dark ~ '^#[0-9A-Fa-f]{6}$' and color_light ~ '^#[0-9A-Fa-f]{6}$' and color_accent ~ '^#[0-9A-Fa-f]{6}$');

comment on table public.sponsors is 'Sponsor del club: marchio e colori per i post delle loro campagne.';

create table if not exists public.social_events (
  id           uuid primary key default gen_random_uuid(),
  kind         text not null,
  -- Il giorno dell'evento; per le gite decide anche il colore (martedì,
  -- sabato, domenica). Vuoto per corsi e servizi senza una data sola.
  event_date   date,
  -- Meta della gita, titolo dell'evento o titolo della campagna.
  title        text not null default '',
  subtitle     text,
  -- [["Adulti", "€ 25"], ["Ragazzi", "€ 15"]]; per una gita [[null, "€ 52"]].
  prices       jsonb not null default '[]',
  -- Il prezzo si può tenere fuori dal post (es. quando non è ancora deciso).
  show_price   boolean not null default true,
  -- [["6:30", "Asti"], ["6:45", "Moncalvo"]]
  stops        jsonb not null default '[]',
  -- [["Età", "5–12 anni"], ["Maestri", "Scuola sci FISI"]]
  facts        jsonb not null default '[]',
  deadline     date,
  course       boolean not null default false,
  -- Foto della meta, ridotta dalla pagina (data URL). Facoltativa.
  photo        text,
  -- Campagne: lo sponsor, il titolo della story e il testo del pulsante.
  sponsor_id   uuid references public.sponsors (id) on delete cascade,
  story_title  text,
  cta          text,
  -- Il testo da incollare sotto al post, proposto dalla pagina e modificabile.
  caption      text,
  published_at timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- Eliminare uno sponsor elimina le sue campagne, nella stessa istruzione: la
-- pagina chiede prima conferma dicendo quante sono. Il primo schema della 2.5
-- le proteggeva (restrict) e lo sponsor non si poteva più togliere.
alter table public.social_events drop constraint if exists social_events_sponsor_id_fkey;
alter table public.social_events add constraint social_events_sponsor_id_fkey
  foreign key (sponsor_id) references public.sponsors (id) on delete cascade;

-- Dal 2/11 i corsi, le cene, le gare e i servizi sono un tipo solo, evento; weekend è il tipo dei
-- weekend e delle settimane bianche (più giorni, fino a end_date).
alter table public.social_events drop constraint if exists social_events_kind_valid;
update public.social_events set kind = 'evento' where kind in ('corso', 'cena', 'gara', 'servizi');
alter table public.social_events add constraint social_events_kind_valid
  check (kind in ('gita', 'evento', 'weekend', 'sponsor'));
alter table public.social_events drop constraint if exists social_events_sponsor_needed;
alter table public.social_events add constraint social_events_sponsor_needed
  check ((kind = 'sponsor') = (sponsor_id is not null));

create index if not exists social_events_date_idx on public.social_events (event_date);

drop trigger if exists social_events_set_updated_at on public.social_events;
create trigger social_events_set_updated_at
  before update on public.social_events
  for each row execute function public.set_updated_at();

comment on table public.social_events is 'Post social del club (gite, eventi, campagne sponsor): dati, testo e data di pubblicazione.';

-- Giorni delle gite: il colore di una gita nei post viene dal suo giorno della
-- settimana, e quando si inserisce una gita il calendario della pagina mostra
-- questi giorni colorati (senza vietare gli altri). Si cambiano dalla pagina,
-- riquadro "Giorni e colori delle gite". Sempre sette righe, una per giorno:
-- colore vuoto = non è un giorno di gita. Così rilanciare lo schema non rimette
-- un giorno tolto dalla pagina. I colori di partenza sono quelli di sempre
-- (martedì rosso, sabato blu, domenica giallo), gli stessi degli abbonamenti.
-- Il colore non si salva sul post: cambiarlo ricolora anche le gite già
-- salvate, che è quello che si vuole finché non sono pubblicate (le
-- pubblicate sono già PNG).
create table if not exists public.trip_days (
  -- 0 = domenica … 6 = sabato, come getDay() di JavaScript.
  weekday smallint primary key,
  color   text
);

alter table public.trip_days drop constraint if exists trip_days_weekday_valid;
alter table public.trip_days add constraint trip_days_weekday_valid check (weekday between 0 and 6);
alter table public.trip_days drop constraint if exists trip_days_color_valid;
alter table public.trip_days add constraint trip_days_color_valid check (color ~ '^#[0-9A-Fa-f]{6}$');

insert into public.trip_days (weekday, color) values
  (0, '#FCCF02'), (1, null), (2, '#B3261E'), (3, null), (4, null), (5, null), (6, '#084C8D')
on conflict (weekday) do nothing;

comment on table public.trip_days is 'Giorni della settimana delle gite e il loro colore nei post social (colore vuoto = non è un giorno di gita).';

-- Impostazioni della pagina Social, una riga per voce. Per ora solo la
-- grafica dei post (style). Dalla 2.8 la K è l'unica grafica e la pagina non
-- legge più questa voce; le grafiche di prima (ritocco, montagna, biglietto,
-- calendario, divano) sono nella storia di git. Vale per tutti quelli che
-- pubblicano, da qualunque computer.
create table if not exists public.social_settings (
  key   text primary key,
  value text not null
);
update public.social_settings set value = 'k' where key = 'style' and value <> 'k';
alter table public.social_settings drop constraint if exists social_settings_style_valid;
alter table public.social_settings add constraint social_settings_style_valid
  check (key <> 'style' or value = 'k');
insert into public.social_settings (key, value) values ('style', 'k')
on conflict (key) do nothing;
-- Il colore degli eventi e dei weekend nei post (2/11), scelto in Impostazioni > Giorni e colori.
alter table public.social_settings drop constraint if exists social_settings_event_color_valid;
alter table public.social_settings add constraint social_settings_event_color_valid
  check (key <> 'event_color' or value ~ '^#[0-9A-Fa-f]{6}$');
insert into public.social_settings (key, value) values ('event_color', '#147A45')
on conflict (key) do nothing;
comment on table public.social_settings is 'Impostazioni della pagina Social (style = grafica dei post: dalla 2.8 solo k, la pagina non la legge; event_color = colore degli eventi e dei weekend).';

-- Rubrica dei contatti per info e iscrizioni: nome e telefono, e se serve
-- quando chiamare ("dopo le 18"). Si gestisce dalla pagina Social > Contatti;
-- ogni post sceglie i suoi (social_events.contacts), perché una gita e un
-- corso possono avere referenti diversi. is_default: già spuntato nei post
-- nuovi. Nessuna riga di partenza: rilanciare lo schema non deve rimettere un
-- contatto tolto, e i numeri finti non devono finire in un post. Il post tiene
-- l'id, non una copia: correggere un numero corregge anche i post non ancora
-- pubblicati.
create table if not exists public.social_contacts (
  id       uuid primary key default gen_random_uuid(),
  position smallint not null default 0,
  name     text not null,
  phone    text not null,
  hours    text
);
alter table public.social_contacts add column if not exists is_default boolean not null default false;

alter table public.social_contacts drop constraint if exists social_contacts_filled;
alter table public.social_contacts add constraint social_contacts_filled
  check (btrim(name) <> '' and btrim(phone) <> '');

comment on table public.social_contacts is 'Rubrica dei contatti per info e iscrizioni nei post social: nome, telefono e orari facoltativi.';

-- I contatti del post, nell'ordine in cui compaiono.
alter table public.social_events add column if not exists contacts uuid[] not null default '{}';
comment on column public.social_events.contacts is 'Contatti (social_contacts.id) in fondo al post, in ordine.';

-- Il gancio della grafica Divano ("Alzati dal divano!", "Tutti in pista!"):
-- la prima riga del riquadro bianco, scritta post per post. Le altre grafiche
-- non lo mostrano.
alter table public.social_events add column if not exists hook text;
comment on column public.social_events.hook is 'Gancio del post nella grafica Divano (es. "Tutti in pista!"); vuoto = nessuno.';

-- Ora e luogo di un evento (corso, cena, gara, servizi), con un campo loro nel
-- form: prima l'ora finiva nei prezzi o nelle informazioni scritte a mano, e le
-- grafiche non la trovavano. La gita ha le partenze (stops).
alter table public.social_events add column if not exists event_time text;
alter table public.social_events add column if not exists place text;
comment on column public.social_events.event_time is 'Ora di un evento, come la scrive chi pubblica (es. "19:30").';
comment on column public.social_events.place is 'Luogo di un evento (es. "Palestra Way Assauto, Asti").';

-- La parte della foto che si vede nel post e nella story (object-position in %,
-- da sinistra e dall'alto), scelta coi cursori del form. Vuote = 50% e 45%,
-- come prima che si potesse spostare.
alter table public.social_events add column if not exists photo_x smallint;
alter table public.social_events add column if not exists photo_y smallint;
alter table public.social_events drop constraint if exists social_events_photo_pos_valid;
alter table public.social_events add constraint social_events_photo_pos_valid
  check (photo_x between 0 and 100 and photo_y between 0 and 100);  -- un valore vuoto passa
comment on column public.social_events.photo_x is 'Posizione orizzontale della foto nel post, 0-100 (%); vuoto = 50.';
comment on column public.social_events.photo_y is 'Posizione verticale della foto nel post, 0-100 (%); vuoto = 45.';
-- La foto è solo un'immagine in data URL (la pagina la riduce e la salva così): niente altro testo,
-- che dentro lo style del post diventerebbe CSS (security review del 16/10).
-- Una volta sola: rifatto a ogni schema, il check rileggerebbe tutte le foto con la tabella bloccata.
-- Per cambiarlo: un nome nuovo.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'social_events_photo_valid') then
    alter table public.social_events add constraint social_events_photo_valid
      check (photo ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$');
  end if;
end $$;
-- Quanto è ingrandita la foto (%): senza ingrandire, una foto orizzontale nel post 4:5 si sposta solo ai lati.
alter table public.social_events add column if not exists photo_zoom smallint;
alter table public.social_events drop constraint if exists social_events_photo_zoom_valid;
alter table public.social_events add constraint social_events_photo_zoom_valid check (photo_zoom between 100 and 300);
comment on column public.social_events.photo_zoom is 'Ingrandimento della foto nel post, 100-300 (%); vuoto = 100.';

-- La partenza scritta sotto la data, nella tessera del post di una gita, per luogo
-- (resta giusta se le righe delle partenze cambiano ordine). Vuota = la prima.
alter table public.social_events add column if not exists card_stop text;
comment on column public.social_events.card_stop is 'Luogo della partenza mostrata sotto la data nel post (es. "Montegrosso"); vuoto = la prima.';
-- L'ora del ritrovo della gita (dalla 3.15.5), alla partenza sotto la data: nel post sta nella tessera al posto
-- dell'ora di partenza, perché le persone si presentano all'ora scritta in alto.
alter table public.social_events add column if not exists meeting_time text;
comment on column public.social_events.meeting_time is 'Ora del ritrovo della gita (es. "6:30") alla partenza sotto la data; vuota = nella tessera l''ora di partenza.';

-- Inserzione Meta di una campagna (Social > Campagne): i testi da copiare in
-- Gestione inserzioni. Facoltativi; i limiti consigliati da Meta li conta la pagina.
alter table public.social_events add column if not exists ad_text text;
alter table public.social_events add column if not exists ad_headline text;
alter table public.social_events add column if not exists ad_description text;
alter table public.social_events add column if not exists ad_cta text;
comment on column public.social_events.ad_text is 'Inserzione Meta: testo principale.';
comment on column public.social_events.ad_headline is 'Inserzione Meta: titolo.';
comment on column public.social_events.ad_description is 'Inserzione Meta: descrizione.';
comment on column public.social_events.ad_cta is 'Inserzione Meta: invito all''azione (es. "Scopri di più").';

-- Gita o evento rimandato (29/10): nel post il timbro sulla data, il motivo e la nuova data.
alter table public.social_events add column if not exists postponed_reason text;
alter table public.social_events add column if not exists postponed_to date;
comment on column public.social_events.postponed_reason is 'Rimandato: neve, maltempo o il motivo scritto a mano (vuoto = senza motivo). Null = si fa.';
comment on column public.social_events.postponed_to is 'Rimandato: la nuova data. Null = da definire.';

-- Weekend e settimane bianche (2/11): l'ultimo giorno; il primo è event_date.
alter table public.social_events add column if not exists end_date date;
alter table public.social_events drop constraint if exists social_events_end_date_valid;
alter table public.social_events add constraint social_events_end_date_valid
  check (end_date is null or (event_date is not null and end_date >= event_date));
comment on column public.social_events.end_date is 'Weekend e settimane bianche: l''ultimo giorno (il primo è event_date). Vuoto per gli altri post.';

-- Carosello (2/11): la scritta del bollino sulla copertina; vuota = «Novità».
alter table public.social_events add column if not exists carousel_badge text;
alter table public.social_events drop constraint if exists social_events_carousel_badge_valid;
alter table public.social_events add constraint social_events_carousel_badge_valid check (char_length(carousel_badge) <= 30);
comment on column public.social_events.carousel_badge is 'Scritta del bollino sulla copertina del carosello (es. "Nuova gita"); vuoto = "Novità".';

-- Stella con una scritta (3/12/2026): accanto alla tessera di gite, eventi e weekend, nel colore del
-- giorno della gita (degli eventi per eventi e weekend); vuota = nessuna stella.
alter table public.social_events add column if not exists star_text text;
alter table public.social_events drop constraint if exists social_events_star_text_valid;
alter table public.social_events add constraint social_events_star_text_valid check (char_length(star_text) <= 24);
comment on column public.social_events.star_text is 'Scritta della stella accanto alla data nel post (es. "Maestro gratis"), su due righe al massimo; vuota = nessuna stella.';
-- Il colore della stella scelto nel post (v3.22.0); vuoto = quello della data.
alter table public.social_events add column if not exists star_color text;
alter table public.social_events drop constraint if exists social_events_star_color_valid;
alter table public.social_events add constraint social_events_star_color_valid check (star_color ~ '^#[0-9A-F]{6}$');
comment on column public.social_events.star_color is 'Colore della stella del post (#RRGGBB maiuscolo); vuoto = quello della data (giorno della gita o eventi).';
-- Quota in evidenza e colori di stella e quota (3/12/2026, v3.23.0): il cartellino della quota accanto al
-- titolo (price_tag) e il suo colore scelto nel post (price_color, vuoto = impostazioni); i colori di stella e
-- quota per giorno di gita (trip_days) e per eventi e weekend (social_settings), vuoti = la stella nel colore
-- della data e la quota gialla.
alter table public.social_events add column if not exists price_tag boolean not null default false;
alter table public.social_events add column if not exists price_color text;
alter table public.social_events drop constraint if exists social_events_price_color_valid;
alter table public.social_events add constraint social_events_price_color_valid check (price_color ~ '^#[0-9A-F]{6}$');
comment on column public.social_events.price_tag is 'La quota nel cartellino a destra del titolo invece che nella riga «Quota» del testo.';
comment on column public.social_events.price_color is 'Colore del cartellino della quota del post (#RRGGBB maiuscolo); vuoto = quello delle impostazioni.';
alter table public.trip_days add column if not exists star_color text;
alter table public.trip_days add column if not exists price_color text;
alter table public.trip_days drop constraint if exists trip_days_star_color_valid;
alter table public.trip_days add constraint trip_days_star_color_valid check (star_color ~ '^#[0-9A-Fa-f]{6}$');
alter table public.trip_days drop constraint if exists trip_days_price_color_valid;
alter table public.trip_days add constraint trip_days_price_color_valid check (price_color ~ '^#[0-9A-Fa-f]{6}$');
comment on column public.trip_days.star_color is 'Colore della stella con la scritta nei post delle gite di questo giorno; vuoto = il colore del giorno.';
comment on column public.trip_days.price_color is 'Colore del cartellino della quota nei post delle gite di questo giorno; vuoto = giallo.';
alter table public.social_settings drop constraint if exists social_settings_badge_colors_valid;
alter table public.social_settings add constraint social_settings_badge_colors_valid
  check (key not in ('event_star_color', 'event_price_color') or value ~ '^#[0-9A-Fa-f]{6}$');

-- Spese e rimborsi delle inserzioni di una campagna: movimenti di Bilancio
-- collegati al post. Eliminata la campagna, il movimento resta nei conti senza
-- collegamento. Chi li vede e li scrive non cambia: il permesso bilancio.
alter table public.ledger_entries add column if not exists social_event_id uuid
  references public.social_events (id) on delete set null;
create index if not exists ledger_entries_social_event_idx on public.ledger_entries (social_event_id);
comment on column public.ledger_entries.social_event_id is 'La campagna social a cui si riferisce il movimento (spesa o rimborso delle inserzioni Meta); vuoto = nessuna.';

-- Bilancio (12/11/2026). Un movimento si collega a qualsiasi post sponsorizzato, non solo alle
-- campagne: il tesoriere non legge social_events, quindi la tendina della pagina li prende da
-- ledger_social_events(), solo titolo e data dei post della stagione in corso.
create or replace function public.ledger_social_events()
returns table (id uuid, kind text, title text, event_date date)
language sql
stable
security definer
set search_path = ''
as $$
  select e.id, e.kind, e.title, e.event_date
    from public.social_events e
   where public.can('bilancio')
     and (e.event_date is null or e.event_date >= public.current_season()::date)
   order by e.event_date desc nulls first, e.title;
$$;

comment on function public.ledger_social_events is 'Post della stagione in corso (id, tipo, titolo, data) da collegare a un movimento di Bilancio. Permesso bilancio.';

-- Spesa anticipata da un socio: advanced_by è chi ha pagato di tasca sua (vuoto = pagata dal
-- club), refunded_on il giorno in cui il club gliel'ha restituita (vuoto = ancora da
-- rimborsare). Solo per le uscite, e il rimborso solo dopo un anticipo.
alter table public.ledger_entries add column if not exists advanced_by text;
alter table public.ledger_entries add column if not exists refunded_on date;
alter table public.ledger_entries drop constraint if exists ledger_entries_advance_valid;
alter table public.ledger_entries add constraint ledger_entries_advance_valid
  check ((advanced_by is null or kind = 'USCITA') and (refunded_on is null or advanced_by is not null));

comment on column public.ledger_entries.advanced_by is 'Chi ha anticipato la spesa di tasca sua; vuoto = pagata dal club.';
comment on column public.ledger_entries.refunded_on is 'Giorno in cui il club ha restituito la spesa anticipata; vuoto = ancora da rimborsare.';

-- La fattura o ricevuta di un movimento, in PDF, nel database: così sta nel backup cifrato
-- senza altre chiavi (scelta del 12/11/2026). Al massimo 2 MB; il piano gratuito ha 500 MB di
-- database. Si scrive solo con set_ledger_receipt(), che controlla permesso, formato e misura.
create table if not exists public.ledger_receipts (
  entry_id    uuid primary key references public.ledger_entries (id) on delete cascade,
  file_name   text not null,
  content     bytea not null,
  uploaded_at timestamptz not null default now(),
  uploaded_by uuid default auth.uid(),
  constraint ledger_receipts_pdf check (substring(content from 1 for 4) = '\x25504446'::bytea),
  constraint ledger_receipts_size check (octet_length(content) <= 2097152)
);

comment on table public.ledger_receipts is 'Fattura o ricevuta in PDF di un movimento di Bilancio (al massimo 2 MB).';

alter table public.ledger_receipts enable row level security;
drop policy if exists ledger_receipts_select on public.ledger_receipts;
drop policy if exists ledger_receipts_delete on public.ledger_receipts;
create policy ledger_receipts_select on public.ledger_receipts
  for select to authenticated using ((select public.can('bilancio')));
create policy ledger_receipts_delete on public.ledger_receipts
  for delete to authenticated using ((select public.can('bilancio')));

create or replace function public.set_ledger_receipt(entry_id uuid, file_name text, content_base64 text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  pdf bytea;
begin
  if not public.can('bilancio') then
    raise exception 'Non hai il permesso di modificare il bilancio.';
  end if;
  begin
    pdf := decode(coalesce(set_ledger_receipt.content_base64, ''), 'base64');
  exception when others then
    raise exception 'Il file non è un PDF: allegare la fattura in formato PDF.';
  end;
  if octet_length(pdf) > 2097152 then
    raise exception 'La fattura supera i 2 MB: ridurla prima di allegarla.';
  end if;
  if octet_length(pdf) < 4 or substring(pdf from 1 for 4) <> '\x25504446'::bytea then
    raise exception 'Il file non è un PDF: allegare la fattura in formato PDF.';
  end if;
  if not exists (select 1 from public.ledger_entries e where e.id = set_ledger_receipt.entry_id) then
    raise exception 'Movimento non trovato: ricaricare la pagina.';
  end if;

  insert into public.ledger_receipts as r (entry_id, file_name, content)
  values (set_ledger_receipt.entry_id,
          coalesce(nullif(left(btrim(set_ledger_receipt.file_name), 200), ''), 'fattura.pdf'), pdf)
  on conflict on constraint ledger_receipts_pkey do update
    set file_name = excluded.file_name, content = excluded.content,
        uploaded_at = now(), uploaded_by = auth.uid();
end;
$$;

comment on function public.set_ledger_receipt is 'Allega (o sostituisce) la fattura PDF di un movimento, in base64: solo PDF, al massimo 2 MB. Permesso bilancio.';

create or replace function public.ledger_receipt(entry_id uuid)
returns table (file_name text, content_base64 text)
language sql
stable
security definer
set search_path = ''
as $$
  select r.file_name, replace(encode(r.content, 'base64'), E'\n', '')
    from public.ledger_receipts r
   where public.can('bilancio')
     and r.entry_id = ledger_receipt.entry_id;
$$;

comment on function public.ledger_receipt is 'La fattura PDF di un movimento, in base64, per scaricarla. Permesso bilancio.';

do $$
declare f text;
begin
  foreach f in array array['public.ledger_social_events()', 'public.set_ledger_receipt(uuid, text, text)',
                           'public.ledger_receipt(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke all on function %s from anon', f);
    end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Un contatto tolto dalla rubrica esce anche dai post che lo avevano.
create or replace function public.social_contacts_remove_from_posts()
returns trigger language plpgsql set search_path = public as $$
begin
  update public.social_events set contacts = array_remove(contacts, old.id) where old.id = any (contacts);
  return old;
end $$;

drop trigger if exists social_contacts_remove_from_posts on public.social_contacts;
create trigger social_contacts_remove_from_posts
  after delete on public.social_contacts
  for each row execute function public.social_contacts_remove_from_posts();

alter table public.sponsors      enable row level security;
alter table public.social_events enable row level security;
alter table public.trip_days     enable row level security;
alter table public.social_settings enable row level security;
alter table public.social_contacts enable row level security;

drop policy if exists sponsors_all      on public.sponsors;
drop policy if exists social_events_all on public.social_events;
drop policy if exists trip_days_all     on public.trip_days;
drop policy if exists social_settings_all on public.social_settings;
drop policy if exists social_contacts_all on public.social_contacts;

-- Tutto a chi ha il permesso social (social e superadmin), niente agli altri.
create policy sponsors_all on public.sponsors
  for all to authenticated using ((select public.can('social'))) with check ((select public.can('social')));
create policy social_events_all on public.social_events
  for all to authenticated using ((select public.can('social'))) with check ((select public.can('social')));
create policy trip_days_all on public.trip_days
  for all to authenticated using ((select public.can('social'))) with check ((select public.can('social')));
create policy social_settings_all on public.social_settings
  for all to authenticated using ((select public.can('social'))) with check ((select public.can('social')));
create policy social_contacts_all on public.social_contacts
  for all to authenticated using ((select public.can('social'))) with check ((select public.can('social')));

-- ---------------------------------------------------------------------------
-- has_role() della 2.4: la scala dei ruoli non c'è più, ogni policy e
-- funzione qui sopra usa can(). Si toglie in fondo, dopo che le policy che la
-- usavano sono state rifatte, altrimenti Postgres rifiuterebbe il drop.
-- ---------------------------------------------------------------------------
drop function if exists public.has_role(text);

-- ---------------------------------------------------------------------------
-- 2.6: doppioni e schede inserite per sbaglio
--
-- Cognome e nome ridotti alle sole lettere, senza accenti né apostrofi:
-- "D'ANGELO", "D' ANGELO" e "DANGELO" diventano tutti DANGELO. Prima il
-- controllo dei doppioni del form Soci confrontava i nomi così come erano
-- scritti e non trovava la stessa persona scritta in due modi. La colonna
-- name_key ("DANGELO MARIO") è generata dal database e la usano la ricerca e
-- il controllo dei doppioni della pagina; la stessa regola, per il testo che
-- si cerca, è nameKey() in web/shared.js.
-- ---------------------------------------------------------------------------

create or replace function public.norm_name(t text)
returns text
language sql
immutable
parallel safe
as $$
  select regexp_replace(
    translate(upper(coalesce(t, '')), 'ÀÁÂÄÈÉÊËÌÍÎÏÒÓÔÖÙÚÛÜÇÑ', 'AAAAEEEEIIIIOOOOUUUUCN'),
    '[^A-Z]', '', 'g');
$$;

comment on function public.norm_name is 'Cognome o nome con le sole lettere A-Z, senza accenti, spazi e apostrofi: confronta D''ANGELO con DANGELO.';

alter table public.members add column if not exists name_key text
  generated always as (public.norm_name(last_name) || ' ' || public.norm_name(first_name)) stored;
create index if not exists members_name_key_idx on public.members (name_key);

-- Ricerca soci (dalla 3.12.1, analisi del 24/11/2026): la pagina Soci cerca a ogni tasto dentro cognome, nome,
-- codice fiscale e chiave del nome (ilike '%rossi%', like '%ROSSI%'), che gli indici btree non aiutano: senza, ogni
-- ricerca scorreva tutti i soci (26 ms con 5760 schede). Gli indici trigram (pg_trgm, GIN) servono proprio a questo.
-- L'estensione sta nello schema extensions, come le altre di Supabase. In produzione gli indici si creano con
-- «create index concurrently», che non blocca le scritture.
create schema if not exists extensions;
create extension if not exists pg_trgm with schema extensions;
create index if not exists members_last_name_trgm  on public.members using gin (last_name extensions.gin_trgm_ops);
create index if not exists members_first_name_trgm on public.members using gin (first_name extensions.gin_trgm_ops);
create index if not exists members_tax_code_trgm   on public.members using gin (tax_code extensions.gin_trgm_ops);
create index if not exists members_name_key_trgm   on public.members using gin (name_key extensions.gin_trgm_ops);
comment on column public.members.name_key is 'Colonna generata: norm_name(cognome) || '' '' || norm_name(nome). Per ricerca e doppioni.';

-- Gli iscritti della stagione per l'Elenco soci (dalla 3.43), con le stesse colonne di card_holder(), member_insurance()
-- e preski_label(). Le funzioni rifanno i controlli della RLS a ogni socio (250 ms con 359 iscritti, e cresce); qui li
-- fa una volta per tabella (5 ms). La RLS resta quella di chi legge (security_invoker): niente security definer.
-- Se cambia una regola, cambia in tutt'e due: supabase/test_ruoli.sh le confronta socio per socio.
drop view if exists public.season_members;
create view public.season_members with (security_invoker = true) as
select
  m.id, m.last_name, m.first_name, m.name_key, m.sex, m.birth_date, m.birth_place, m.birth_province, m.tax_code,
  m.phone_full, m.email, m.address, m.city, m.province, m.postal_code, m.notes, m.payer_id, m.club_id,
  m.card_type, m.card_number, m.course_type, m.course_day,
  (m.card_type is not null and upper(m.card_type) <> 'NO')
    or m.family_discount is not null
    or k.name is not null
    or head.family_discount is not null                    as card_holder,
  case
    when k.name is not null then m.preski_insurance
    else coalesce(t.insurance,
                  case when not m.no_insurance then f.insurance end,
                  case when not m.no_insurance and m.card_type is null then hf.insurance end)
  end                                                      as member_insurance,
  case
    when m.preski_insurance is not null then m.preski_type || ' + ' || i.name
    when k.name is not null then m.preski_type || ' - NO ASSICURAZIONE'
    else m.preski_type
  end                                                      as preski_label,
  -- Dalla 3.46.0, in fondo: in produzione la vista si aggiorna con create or replace, senza toglierla.
  m.sunday_departure, m.saturday_departure
from public.members m
-- La presciistica che comprende la tessera.
left join public.prices k on k.category = 'PRESCIISTICA' and k.name = m.preski_type and not k.course_only
left join public.prices t on t.category = 'TESSERA' and t.name = m.card_type
left join public.prices f on f.category = 'FAMIGLIA' and f.name = m.family_discount
left join public.members head on head.id = m.payer_id and head.enrolled_at is not null
left join public.prices hf on hf.category = 'FAMIGLIA' and hf.name = head.family_discount
left join public.insurances i on i.code = m.preski_insurance
where m.enrolled_at is not null;

comment on view public.season_members is 'Iscritti della stagione con tesserato, assicurazione e presciistica già calcolati, per l''Elenco soci.';
grant select on public.season_members to authenticated;

-- La ricerca della pagina Soci (dalla 3.43): ogni parola nel cognome, nel nome, nel codice fiscale o nella chiave del nome;
-- una di sole cifre è il numero di tessera esatto, senza gli zeri davanti. Era un filtro nell'indirizzo: a ogni lettera
-- il browser chiedeva prima il permesso (OPTIONS) per quell'indirizzo nuovo, e i nomi cercati restavano nei registri delle richieste.
-- La RLS è quella di chi cerca. Senza `set search_path`, che impedirebbe a Postgres di unirla alla richiesta: i nomi
-- sono tutti completi.
create or replace function public.search_members(terms text[])
returns setof public.members
language sql
stable
as $$
  with words as materialized (
    select t as word, '%' || t || '%' as part, nullif(public.norm_name(t), '') as key, t ~ '^[0-9]+$' as is_card
      from unnest(terms) t
  )
  select m.*
    from public.members m
   where not exists (
     select 1 from words w
      where not coalesce(case
        when w.is_card then m.card_number = regexp_replace(w.word, '^0+(?=[0-9])', '')
        else m.name_key like '%' || w.key || '%' or m.tax_code ilike w.part
             or m.last_name ilike w.part or m.first_name ilike w.part
      end, false));
$$;

comment on function public.search_members is 'Soci che contengono tutte le parole (nome, codice fiscale o numero di tessera esatto), con la RLS di chi cerca.';
revoke all on function public.search_members(text[]) from public;
grant execute on function public.search_members(text[]) to authenticated;

-- Due operatori che iscrivono la stessa persona nello stesso momento: il
-- controllo dei doppioni della pagina li lasciava passare entrambi, perché
-- ciascuno cercava prima che l'altro avesse salvato. Il lucchetto (uno per
-- nome) mette in fila i due inserimenti, e il secondo trova il primo. Vale
-- solo per le schede create negli ultimi 10 minuti: i doppioni d'archivio li
-- segnala già la pagina, e lì un omonimo vero si salva lo stesso ("No, è
-- un'altra persona"). Stesso nome e stessa data di nascita (o stesso codice
-- fiscale) a pochi minuti di distanza è la stessa persona.
create or replace function public.members_no_double_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  chiave text := public.norm_name(new.last_name) || ' ' || public.norm_name(new.first_name);
begin
  perform pg_advisory_xact_lock(hashtext('members:' || chiave));
  if exists (select 1 from public.members m
              where m.name_key = chiave
                and m.created_at > now() - interval '10 minutes'
                and (m.birth_date is not distinct from new.birth_date
                     or m.tax_code = new.tax_code)) then
    raise exception '% % è stato appena inserito, da te o da un altro operatore: cercalo e apri la sua scheda. Se è un''altra persona con lo stesso nome, scrivi la sua data di nascita e salva di nuovo.',
      new.last_name, new.first_name;
  end if;
  return new;
end;
$$;

drop trigger if exists members_no_double_insert on public.members;
create trigger members_no_double_insert
  before insert on public.members
  for each row execute function public.members_no_double_insert();

-- ---------------------------------------------------------------------------
-- Rubrica delle persone da rimborsare (dalla 3.5). «Anticipata da» era testo libero e la stessa
-- persona finiva scritta in due modi («FEDERICO COSSETTA» e «COSSETTA FEDERICO»): il Bilancio non
-- sapeva dire quanto spetta a chi. Ora una spesa anticipata punta a una persona della rubrica
-- (advanced_by_id); advanced_by resta e lo scrive il database col nome della persona, così chi legge
-- il testo (Excel dei movimenti, la pagina di prima) continua a vederlo. Le persone non sono account:
-- si rimborsa anche chi non entra nel gestionale.
-- ---------------------------------------------------------------------------

-- Le parole di un nome, senza accenti né segni, in ordine alfabetico: «Federico  Cossetta» e
-- «COSSETTA FEDERICO» danno la stessa chiave. Vuota se non c'è nessuna parola.
create or replace function public.person_key(t text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select coalesce(string_agg(w, ' ' order by w), '')
    from (select public.norm_name(x) w from regexp_split_to_table(coalesce(t, ''), '\s+') x) parole
   where w <> '';
$$;

comment on function public.person_key is 'Parole di un nome normalizzate (norm_name) e in ordine alfabetico: la stessa persona in qualunque ordine.';

create table if not exists public.ledger_people (
  id         uuid primary key default gen_random_uuid(),
  last_name  text not null check (btrim(last_name) <> ''),
  first_name text not null check (btrim(first_name) <> ''),
  created_at timestamptz not null default now()
);

create unique index if not exists ledger_people_key_idx on public.ledger_people (public.person_key(last_name || ' ' || first_name));

comment on table public.ledger_people is 'Persone a cui il club rimborsa le spese anticipate (Bilancio); non sono account.';

alter table public.ledger_people enable row level security;
drop policy if exists ledger_people_all on public.ledger_people;
create policy ledger_people_all on public.ledger_people
  for all to authenticated using ((select public.can('bilancio'))) with check ((select public.can('bilancio')));

alter table public.ledger_entries add column if not exists advanced_by_id uuid
  references public.ledger_people (id) on delete restrict;
create index if not exists ledger_entries_advanced_by_idx on public.ledger_entries (advanced_by_id);
alter table public.ledger_entries drop constraint if exists ledger_entries_advance_person_valid;
alter table public.ledger_entries add constraint ledger_entries_advance_person_valid
  check (advanced_by_id is null or kind = 'USCITA');

comment on column public.ledger_entries.advanced_by_id is 'Persona della rubrica che ha anticipato la spesa; vuoto = pagata dal club. Il testo in advanced_by lo scrive il database.';

-- La persona di un nome scritto a mano: quella con le stesse parole, o una nuova con la prima parola
-- come cognome (la pagina chiedeva «Cognome e nome»). null se il nome è vuoto.
create or replace function public.ledger_person_for(written text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  chiave text := public.person_key(written);
  parole text[] := regexp_split_to_array(upper(btrim(coalesce(written, ''))), '\s+');
  trovata uuid;
begin
  if chiave = '' then
    return null;
  end if;
  if auth.uid() is not null and not public.can('bilancio') then
    raise exception 'Solo chi tiene il Bilancio può aggiungere persone da rimborsare.';
  end if;
  select p.id into trovata from public.ledger_people p where public.person_key(p.last_name || ' ' || p.first_name) = chiave;
  if trovata is null then
    insert into public.ledger_people (last_name, first_name)
    -- Una parola sola: il nome resta «-», che la chiave ignora, così la stessa parola ritrova la persona.
    values (parole[1], coalesce(nullif(array_to_string(parole[2:], ' '), ''), '-'))
    returning id into trovata;
  end if;
  return trovata;
end;
$$;

comment on function public.ledger_person_for is 'Persona della rubrica per un nome scritto a mano (stesse parole in qualunque ordine), creata se manca. Permesso bilancio.';

-- advanced_by_id e advanced_by vanno insieme: la pagina nuova manda la persona e qui si scrive il nome;
-- la pagina di prima manda il nome e qui si trova la persona.
create or replace function public.ledger_entries_person()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.advanced_by_id is null and nullif(btrim(coalesce(new.advanced_by, '')), '') is not null then
    new.advanced_by_id := public.ledger_person_for(new.advanced_by);
  end if;
  if new.advanced_by_id is null then
    new.advanced_by := null;
  else
    new.advanced_by := (select p.last_name || ' ' || p.first_name from public.ledger_people p where p.id = new.advanced_by_id);
  end if;
  return new;
end;
$$;

drop trigger if exists ledger_entries_person on public.ledger_entries;
create trigger ledger_entries_person
  before insert or update of advanced_by, advanced_by_id on public.ledger_entries
  for each row execute function public.ledger_entries_person();

-- Le spese scritte col solo nome: per ogni scrittura, dalla più recente, la persona con le stesse parole.
-- Così il nome della persona è la scrittura usata per ultima. Rieseguibile: tocca solo le spese senza
-- persona.
create or replace function public.link_ledger_advances()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  scritto text;
begin
  if auth.uid() is not null and not public.can('bilancio') then
    raise exception 'Solo chi tiene il Bilancio può collegare le spese anticipate.';
  end if;
  for scritto in
    select e.advanced_by from public.ledger_entries e
     where e.advanced_by_id is null and nullif(btrim(e.advanced_by), '') is not null
     group by e.advanced_by order by max(e.created_at) desc
  loop
    perform public.ledger_person_for(scritto);
  end loop;
  update public.ledger_entries e set advanced_by = e.advanced_by
   where e.advanced_by_id is null and nullif(btrim(e.advanced_by), '') is not null;
end;
$$;

comment on function public.link_ledger_advances is 'Collega a una persona della rubrica le spese anticipate scritte col solo nome. Rieseguibile.';

select public.link_ledger_advances();

-- Rimborsi a una persona (27/11/2026). Prima il club restituiva le spese anticipate una per una («Segna come
-- rimborsata»), e un rimborso unico in contanti che copriva più spese, o ne copriva più del dovuto, non si poteva
-- scrivere. Un rimborso ha importo, giorno e modo; il database copre con i rimborsi di una persona le sue spese
-- anticipate dalla più vecchia, finché bastano (refund_id, refunded_on), e quello che avanza resta credito per le
-- spese dopo. Le spese segnate a mano col pulsante della riga restano come sono. Il rimborso non è un'uscita:
-- la spesa è già un'uscita del Bilancio.
create table if not exists public.ledger_refunds (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references public.ledger_people (id) on delete restrict,
  refund_date date not null default current_date,
  amount      numeric(10, 2) not null check (amount > 0),
  method      text not null default 'CONTANTI' check (method in ('CONTANTI', 'BONIFICO')),
  created_by  uuid default auth.uid(),
  created_at  timestamptz not null default now()
);

create index if not exists ledger_refunds_person_idx on public.ledger_refunds (person_id);

comment on table public.ledger_refunds is 'Rimborsi del club a una persona della rubrica: coprono le sue spese anticipate dalla più vecchia.';

alter table public.ledger_refunds enable row level security;
drop policy if exists ledger_refunds_all on public.ledger_refunds;
create policy ledger_refunds_all on public.ledger_refunds
  for all to authenticated using ((select public.can('bilancio'))) with check ((select public.can('bilancio')));

alter table public.ledger_entries add column if not exists refund_id uuid
  references public.ledger_refunds (id) on delete set null;
create index if not exists ledger_entries_refund_idx on public.ledger_entries (refund_id);

comment on column public.ledger_entries.refund_id is 'Rimborso che copre la spesa anticipata (ledger_refunds); vuoto con refunded_on = segnata a mano.';

-- Ricopre da capo le spese anticipate di una persona coi suoi rimborsi: la più vecchia per prima, e ci si ferma
-- alla prima che non ci sta (una spesa nuova non passa davanti a una vecchia ancora da coprire). Il giorno del
-- rimborso è quello del rimborso che la completa, o quello della spesa se il credito c'era già. Invoker: legge e
-- scrive con i permessi di chi tiene il Bilancio.
create or replace function public.ledger_settle(person uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  used  numeric := 0;
  spesa record;
  copre record;
begin
  if person is null then return; end if;
  update public.ledger_entries set refunded_on = null, refund_id = null
   where advanced_by_id = person and refund_id is not null;
  for spesa in
    select e.id, e.amount, e.entry_date from public.ledger_entries e
     where e.advanced_by_id = person and e.kind = 'USCITA' and e.refunded_on is null
     order by e.entry_date, e.created_at, e.id
  loop
    select r.id, r.refund_date into copre
      from (select x.id, x.refund_date,
                   sum(x.amount) over (order by x.refund_date, x.created_at, x.id) as fino_a
              from public.ledger_refunds x where x.person_id = person) r
     where r.fino_a >= used + spesa.amount
     order by r.fino_a
     limit 1;
    exit when not found;
    update public.ledger_entries set refund_id = copre.id, refunded_on = greatest(copre.refund_date, spesa.entry_date)
     where id = spesa.id;
    used := used + spesa.amount;
  end loop;
end;
$$;

revoke all on function public.ledger_settle(uuid) from public;

create or replace function public.ledger_entries_settle()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then perform public.ledger_settle(old.advanced_by_id); end if;
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and new.advanced_by_id is distinct from old.advanced_by_id) then
    perform public.ledger_settle(new.advanced_by_id);
  end if;
  return null;
end;
$$;

-- Solo le colonne che cambiano la copertura: ledger_settle() scrive refunded_on e refund_id, che qui non ci sono,
-- e il trigger non si richiama da solo.
drop trigger if exists ledger_entries_settle on public.ledger_entries;
create trigger ledger_entries_settle
  after insert or delete or update of advanced_by_id, kind, quantity, unit_price, entry_date on public.ledger_entries
  for each row execute function public.ledger_entries_settle();

-- Un rimborso annullato libera prima le sue spese: la chiave esterna toglierebbe refund_id lasciando refunded_on,
-- e la spesa sembrerebbe segnata a mano.
create or replace function public.ledger_refunds_release()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  update public.ledger_entries set refunded_on = null, refund_id = null where refund_id = old.id;
  return old;
end;
$$;

drop trigger if exists ledger_refunds_release on public.ledger_refunds;
create trigger ledger_refunds_release
  before delete on public.ledger_refunds
  for each row execute function public.ledger_refunds_release();

create or replace function public.ledger_refunds_settle()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then perform public.ledger_settle(old.person_id); end if;
  if tg_op in ('INSERT', 'UPDATE') then perform public.ledger_settle(new.person_id); end if;
  return null;
end;
$$;

drop trigger if exists ledger_refunds_settle on public.ledger_refunds;
create trigger ledger_refunds_settle
  after insert or delete or update on public.ledger_refunds
  for each row execute function public.ledger_refunds_settle();

-- Per persona: quanto deve ancora riavere (owed) e il credito che avanza dai rimborsi (credit).
create or replace view public.ledger_refund_balance as
select p.id as person_id,
       p.last_name || ' ' || p.first_name as person,
       coalesce((select sum(e.amount) from public.ledger_entries e
                  where e.advanced_by_id = p.id and e.kind = 'USCITA' and e.refunded_on is null), 0)::numeric(10, 2) as owed,
       (coalesce((select sum(r.amount) from public.ledger_refunds r where r.person_id = p.id), 0)
        - coalesce((select sum(e.amount) from public.ledger_entries e
                     join public.ledger_refunds r on r.id = e.refund_id
                    where r.person_id = p.id), 0))::numeric(10, 2) as credit
  from public.ledger_people p;

alter view public.ledger_refund_balance set (security_invoker = true);

comment on view public.ledger_refund_balance is 'Per persona della rubrica: spese anticipate ancora da rimborsare e credito dei rimborsi.';

-- Le schede eliminate, intere: il socio e le righe che se ne vanno con lui
-- (abbonamenti, storico degli importi). Nessuna policy e nessun permesso: ci
-- scrive solo delete_member(), si legge dalla dashboard, e una scheda
-- eliminata per sbaglio si rimette con restore_member() dall'SQL Editor.
create table if not exists public.member_deletions (
  id          uuid primary key default gen_random_uuid(),
  deleted_at  timestamptz not null default now(),
  deleted_by  uuid default auth.uid(),
  member_id   uuid not null,
  last_name   text,
  first_name  text,
  data        jsonb not null
);

alter table public.member_deletions enable row level security;

comment on table public.member_deletions is 'Schede dei soci eliminate con delete_member(): socio, abbonamenti e storico importi in data. Si rimettono con restore_member().';

-- Elimina per sempre la scheda di un socio: un doppione o una scheda
-- inserita per sbaglio. La pagina chiede due volte; qui si rifiuta tutto
-- quello che non è "vuoto": soldi versati, gite fatte, familiari a carico,
-- un'assicurazione già mandata. Vale anche per le schede d'archivio: i
-- doppioni vecchi sono proprio quelli da togliere. Il socio e le righe che
-- la cascata cancella finiscono prima in member_deletions.
create or replace function public.delete_member(member_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.members;
begin
  if not public.can('soci') then
    raise exception 'Non hai il permesso di eliminare i soci.';
  end if;

  -- for update: nessuno lo cambia (un pagamento, un familiare) fra i
  -- controlli e la cancellazione.
  select * into m from public.members x where x.id = delete_member.member_id for update;
  if not found then
    raise exception 'Socio non trovato: forse è già stato eliminato. Ricarica la pagina.';
  end if;

  if m.paid <> 0 then
    raise exception '% % ha versato %: non si può eliminare. Se è un doppione, sposta prima il pagamento sulla scheda giusta.',
      m.last_name, m.first_name, replace(to_char(m.paid, 'FM999999990.00'), '.', ',') || ' €';
  end if;
  if exists (select 1 from public.members d where d.payer_id = m.id) then
    raise exception '% % paga per dei familiari: togli prima il pagante dalle loro schede.', m.last_name, m.first_name;
  end if;
  if exists (select 1 from public.trip_uses u where u.member_id = m.id) then
    raise exception '% % ha delle gite segnate: non si può eliminare.', m.last_name, m.first_name;
  end if;
  if m.insurance_list_id is not null then
    raise exception '% % è in una lista già mandata all''assicurazione: non si può eliminare.', m.last_name, m.first_name;
  end if;

  insert into public.member_deletions (member_id, last_name, first_name, data)
  values (m.id, m.last_name, m.first_name, jsonb_build_object(
    'member', to_jsonb(m),
    'passes', coalesce((select jsonb_agg(to_jsonb(p)) from public.member_passes p where p.member_id = m.id), '[]'),
    'amount_changes', coalesce((select jsonb_agg(to_jsonb(c)) from public.member_amount_changes c where c.member_id = m.id), '[]')));

  delete from public.members x where x.id = m.id;
end;
$$;

comment on function public.delete_member is 'Elimina per sempre un socio senza pagamenti, gite, familiari a carico né assicurazione. Copia in member_deletions. Permesso soci.';

-- Rimette una scheda eliminata, dall'SQL Editor della dashboard:
--   select public.restore_member(id) from public.member_deletions
--    where last_name = 'ROSSI' and first_name = 'MARIO' order by deleted_at desc limit 1;
-- Le colonne generate (balance, name_key) si ricalcolano da sole. Nessuno
-- dalla pagina la può chiamare.
create or replace function public.restore_member(deletion_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  d jsonb;
  colonne text;
begin
  -- Dal sito c'è sempre un utente collegato; dall'SQL Editor no.
  if auth.uid() is not null then
    raise exception 'Una scheda eliminata si rimette solo dall''SQL Editor della dashboard.';
  end if;
  select x.data into d from public.member_deletions x where x.id = restore_member.deletion_id;
  if d is null then
    raise exception 'Eliminazione non trovata.';
  end if;

  -- Solo le colonne presenti nella copia: una scheda eliminata prima che una colonna esistesse
  -- (per esempio total_manual) prende il valore predefinito, non un null che il vincolo rifiuta.
  select string_agg(quote_ident(a.attname), ', ' order by a.attnum) into colonne
    from pg_attribute a
   where a.attrelid = 'public.members'::regclass and a.attnum > 0
     and not a.attisdropped and a.attgenerated = ''
     and (d -> 'member') ? a.attname;
  -- Dall'SQL Editor non c'è un utente collegato: il controllo delle tessere
  -- riservate rifiuterebbe un DIRETTIVO, e quello dei doppi inserimenti una
  -- scheda rifatta nel frattempo. Si spengono per questo inserimento solo;
  -- se qualcosa fallisce la transazione li riaccende con tutto il resto.
  alter table public.members disable trigger check_card_type_role;
  alter table public.members disable trigger members_no_double_insert;
  execute format('insert into public.members (%1$s) select %1$s from jsonb_populate_record(null::public.members, $1)', colonne)
    using d -> 'member';
  alter table public.members enable trigger check_card_type_role;
  alter table public.members enable trigger members_no_double_insert;

  insert into public.member_passes
  select * from jsonb_populate_recordset(null::public.member_passes, d -> 'passes');
  insert into public.member_amount_changes
  select * from jsonb_populate_recordset(null::public.member_amount_changes, d -> 'amount_changes');

  delete from public.member_deletions x where x.id = restore_member.deletion_id;
  return (d -> 'member' ->> 'id')::uuid;
end;
$$;

revoke execute on function public.restore_member(uuid) from public;
comment on function public.restore_member is 'Rimette un socio eliminato con delete_member(), con abbonamenti e storico. Solo dall''SQL Editor.';

-- No function in public is for callers without login. Postgres gives execute on new
-- functions to public and Supabase also to anon, and the per-function revokes above
-- missed some: this block covers every function, also those added later, as long as
-- it stays near the end. Only restore_member (right below) is closed to authenticated.
revoke execute on all functions in schema public from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke execute on all functions in schema public from anon;
    -- Neanche tabelle, viste e contatori (dalla 3.43): repository e chiave anon sono pubblici, e fra un estraneo e i
    -- dati dei soci c'era la sola RLS. Il sito legge sempre dopo l'accesso. I privilegi predefiniti di Supabase
    -- riaprirebbero ad anon ogni tabella nuova.
    revoke all on all tables in schema public from anon;
    revoke all on all sequences in schema public from anon;
    alter default privileges in schema public revoke all on tables from anon;
    alter default privileges in schema public revoke all on sequences from anon;
    alter default privileges in schema public revoke execute on functions from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    grant execute on all functions in schema public to authenticated;
  end if;
  -- service_role (Edge Functions, dashboard) may have relied on public too.
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on all functions in schema public to service_role;
  end if;
end $$;

-- anon e authenticated ci sono su Supabase, non nel Postgres dei test.
do $$
declare r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on public.member_deletions from %I', r);
      execute format('revoke execute on function public.restore_member(uuid) from %I', r);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Quali sci club entrano nei fogli dei soci (dalla 3.18, 30/11/2026): «donbosco» (di partenza) solo i soci senza
-- sci club affiliato, «tutti» tutti, oppure l'id (numero) di uno sci club affiliato. Lo Sci Club Moncalvo organizza i suoi
-- pullman da solo. La scelta vale per tutti i computer: la leggono e la cambiano solo i ruoli con «stampe», che
-- la tabella settings non lascia leggere, quindi passano da queste due funzioni.
-- ---------------------------------------------------------------------------
alter table public.settings drop constraint if exists settings_print_clubs_valid;
alter table public.settings add constraint settings_print_clubs_valid
  check (key <> 'print_clubs' or value in ('tutti', 'donbosco')
         or value ~ '^[1-9][0-9]{0,9}$');   -- l'id (numero) di uno sci club affiliato
insert into public.settings (key, value) values ('print_clubs', 'donbosco') on conflict (key) do nothing;

create or replace function public.print_clubs()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  scelta text := (select s.value from public.settings s where s.key = 'print_clubs');
begin
  if not public.can('stampe') then
    raise exception 'Non hai il permesso di vedere i fogli dei soci.';
  end if;
  -- Uno sci club scelto e poi tolto dalle Impostazioni: Don Bosco, invece di fogli vuoti per tutti.
  if scelta is null or (scelta not in ('tutti', 'donbosco')
                        and not exists (select 1 from public.affiliated_clubs c where c.id::text = scelta)) then
    return 'donbosco';
  end if;
  return scelta;
end;
$$;

comment on function public.print_clubs is 'Quali sci club entrano nei fogli dei soci: tutti, donbosco o l''id di uno sci club affiliato.';

create or replace function public.set_print_clubs(choice text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can('stampe') then
    raise exception 'Non hai il permesso di cambiare i fogli dei soci.';
  end if;
  if coalesce(choice, '') not in ('tutti', 'donbosco')
     and not exists (select 1 from public.affiliated_clubs c where c.id::text = set_print_clubs.choice) then
    raise exception 'Scelta degli sci club non valida: %', choice;
  end if;
  insert into public.settings (key, value) values ('print_clubs', choice)
  on conflict (key) do update set value = excluded.value;
  return choice;
end;
$$;

comment on function public.set_print_clubs is 'Cambia quali sci club entrano nei fogli dei soci (solo chi ha il permesso stampe).';

revoke all on function public.print_clubs(), public.set_print_clubs(text) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.print_clubs(), public.set_print_clubs(text) from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    grant execute on function public.print_clubs(), public.set_print_clubs(text) to authenticated;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Contenuto dei fogli pullman (dalla 3.39, 24/12/2026): una riga per i corsisti e una per abbonamenti e jolly, con le
-- colonne nel loro ordine, l'ordine dei soci e i livelli dei gruppi. La legge chi scarica i fogli, la cambia Gestione ›
-- Fogli pullman. I nomi dei campi sono le chiavi di SHEET_FIELDS e SHEET_GROUPS in web/stampe.js.
-- ---------------------------------------------------------------------------
create table if not exists public.print_sheets (
  sheet      text primary key,
  fields     text[] not null,
  sort_by    text not null default 'cognome',
  by_course  boolean not null default false
);
-- Dalla 3.40 i gruppi sono livelli in ordine (group_by), per esempio partenza e poi corso. by_course, la casella della
-- 3.39, passa qui una volta sola e resta solo per le pagine della 3.39 ancora aperte: da togliere dopo la 3.40.
do $$ begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'print_sheets' and column_name = 'group_by') then
    alter table public.print_sheets add column group_by text[] not null default '{}';
    update public.print_sheets set group_by = array['corso'] where by_course;
  end if;
end $$;
alter table public.print_sheets drop constraint if exists print_sheets_valid;
alter table public.print_sheets add constraint print_sheets_valid check (
  sheet in ('corsisti', 'abbonamenti')
  and fields @> array['cognome', 'nome']
  and fields <@ array['tessera', 'cognome', 'nome', 'partenza', 'corso', 'luogo', 'nascita', 'eta', 'gite', 'telefono', 'note']
  and sort_by in ('cognome', 'tessera', 'eta')
  and group_by <@ array['partenza', 'corso', 'eta']
  -- Le gite sono degli abbonamenti, i gruppi per corso dei corsisti.
  and (sheet = 'abbonamenti' or not fields @> array['gite'])
  and (sheet = 'corsisti' or not by_course));
insert into public.print_sheets (sheet, fields, by_course, group_by) values
  ('corsisti',    array['tessera', 'cognome', 'nome', 'partenza', 'corso', 'luogo', 'telefono'], true, array['corso']),
  ('abbonamenti', array['tessera', 'cognome', 'nome', 'partenza', 'luogo', 'nascita', 'gite', 'telefono'], false, '{}')
on conflict (sheet) do nothing;
comment on table public.print_sheets is 'Colonne, ordine dei soci e gruppi dei fogli pullman (corsisti; abbonamenti e jolly).';

alter table public.print_sheets enable row level security;
drop policy if exists print_sheets_select on public.print_sheets;
drop policy if exists print_sheets_update on public.print_sheets;
create policy print_sheets_select on public.print_sheets
  for select to authenticated using ((select public.can('stampe', 'gestione')));
create policy print_sheets_update on public.print_sheets
  for update to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));

-- ---------------------------------------------------------------------------
-- Bot Telegram (dalla 3.15, 26/11/2026): i volontari chiedono al bot i primi numeri di tessera liberi e il
-- telefono di un socio. Lo interroga solo la Edge Function bot-telegram, con la service_role, dopo aver
-- controllato che la chat sia abilitata (telegram_users). Ogni domanda resta in telegram_queries.
-- Dalla 3.16 numeri e chat abilitati li gestisce il superadmin dalla pagina «Bot Telegram» (web/bot.html), che
-- legge anche il registro delle domande; nessun altro utente del sito li vede. Sta qui in fondo, dopo il grant a
-- tutte le funzioni, perché le revoke sotto non vengano riaperte.
-- ---------------------------------------------------------------------------
create table if not exists public.telegram_users (
  chat_id    bigint primary key,
  name       text not null check (btrim(name) <> ''),
  created_at timestamptz not null default now()
);
comment on table public.telegram_users is 'Chat Telegram abilitate al bot (le gestisce il superadmin dalla pagina Bot Telegram).';

create table if not exists public.telegram_queries (
  id      bigint generated always as identity primary key,
  chat_id bigint not null,
  text    text not null,
  allowed boolean not null,
  at      timestamptz not null default now()
);
comment on table public.telegram_queries is 'Registro delle domande fatte al bot Telegram, anche dalle chat non abilitate.';
-- Le ultime domande della pagina «Bot Telegram» (dalla 3.16): il registro cresce con ogni messaggio ricevuto.
create index if not exists telegram_queries_at on public.telegram_queries (at desc);

-- I numeri di telefono che possono usare il bot (26/11/2026): chi li condivide dal bot (pulsante «Condividi il mio
-- numero») viene abilitato da solo. Il superadmin li mette dall'SQL Editor; il numero si confronta senza spazi,
-- simboli, 00 o +39 davanti.
create table if not exists public.telegram_phones (
  phone      text primary key check (phone ~ '^[0-9]{6,15}$'),
  name       text not null check (btrim(name) <> ''),
  created_at timestamptz not null default now()
);
comment on table public.telegram_phones is 'Numeri di telefono abilitati al bot Telegram (solo cifre, senza prefisso 39).';
-- Il numero con cui la chat è entrata (dalla 3.16): togliendo il numero dalla lista si toglie anche la chat, se no
-- il volontario resterebbe abilitato. Vuoto per le chat abilitate col numero della chat.
alter table public.telegram_users add column if not exists phone text
  references public.telegram_phones (phone) on update cascade on delete cascade;
-- Le chat attivate prima della 3.16 non hanno il numero: lo si ritrova dal nome, che telegram_enable_by_phone()
-- copiava dalla lista, se un solo numero ha quel nome. Senza, togliere il numero non toglierebbe la chat.
update public.telegram_users u set phone = p.phone
  from public.telegram_phones p
 where u.phone is null and p.name = u.name
   and (select count(*) from public.telegram_phones x where x.name = u.name) = 1;

alter table public.telegram_users enable row level security;
alter table public.telegram_queries enable row level security;
alter table public.telegram_phones enable row level security;

-- Il numero senza spazi, simboli, 00 o +39 davanti: «+39 333 123 4567» e «393331234567» sono «3331234567».
create or replace function public.telegram_phone_key(phone text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when d ~ '^39[0-9]{9,10}$' then substr(d, 3) else d end
    from (select regexp_replace(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), '^00', '') as d) x;
$$;
-- Un numero una volta sola, in qualunque forma sia scritto (393331234567 e 3331234567 sono lo stesso): con due
-- righe, togliendone una l'altra abiliterebbe ancora il volontario.
create unique index if not exists telegram_phones_key on public.telegram_phones (public.telegram_phone_key(phone));

-- Abilita la chat se il numero condiviso è in telegram_phones; restituisce il nome, o null se il numero non c'è.
create or replace function public.telegram_enable_by_phone(chat bigint, phone text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare who text; listed text;
begin
  select p.name, p.phone into who, listed from public.telegram_phones p
   where public.telegram_phone_key(p.phone) = public.telegram_phone_key(telegram_enable_by_phone.phone)
   order by p.phone
   limit 1;
  if who is null then return null; end if;
  insert into public.telegram_users (chat_id, name, phone) values (chat, who, listed)
  on conflict (chat_id) do update set name = excluded.name, phone = excluded.phone;
  return who;
end;
$$;

-- I primi numeri di tessera liberi da card_gaps_from (Impostazioni) in su, come la pagina Soci: un numero è
-- preso se un socio, iscritto o no, lo ha. Al massimo 50.
create or replace function public.telegram_free_cards(how_many int default 10)
returns setof int
language sql
stable
security definer
set search_path = ''
as $$
  with da as (select coalesce((select value::int from public.settings where key = 'card_gaps_from'), 1) as n),
       usati as (select card_number::bigint as n from public.members where card_number ~ '^[0-9]{1,9}$')
  select g::int
    from da, generate_series(da.n, da.n + (select count(*) from usati)::int + 50) as g
   where g not in (select n from usati)
   order by g
   limit least(greatest(coalesce(how_many, 10), 1), 50);
$$;

-- Il telefono di un socio: ogni parola (almeno 2 lettere in tutto) deve stare nel cognome o nel nome, anche senza
-- apostrofi né accenti (name_key), come la ricerca della pagina Soci. Senza telefono suo, quello di chi paga per
-- lui. Prima gli iscritti di quest'anno; al massimo 5.
-- Dalla 3.30.0 anche al contrario, di chi è un numero: se la ricerca è un telefono (solo cifre e separatori, almeno
-- 6 cifre senza 00 e 39 davanti, telegram_phone_key()) trova chi ha quel numero, anche solo un pezzo. Come phoneKey()
-- di web/shared.js e ricerca/comune.js. Dalla 3.42.0 il numero restituito è phone_full, col prefisso del paese; un numero
-- estero si trova anche col prefisso, il +39 non si guarda (phoneFilter() delle pagine).
create or replace function public.telegram_phone_search(query text)
returns table (card_number text, last_name text, first_name text, phone text, payer_name text, payer_phone text, enrolled boolean)
language sql
stable
security definer
set search_path = ''
as $$
  with parole as (select public.norm_name(w) as w
                    from regexp_split_to_table(btrim(coalesce(query, '')), '\s+') as w
                   where public.norm_name(w) <> ''),
       numero as (select public.telegram_phone_key(query) as k
                   where btrim(coalesce(query, '')) ~ '^\+?[0-9[:space:]./()-]+$'
                     and length(public.telegram_phone_key(query)) >= 6)
  select m.card_number, m.last_name, m.first_name, m.phone_full,
         nullif(btrim(coalesce(p.last_name, '') || ' ' || coalesce(p.first_name, '')), ''), p.phone_full,
         m.enrolled_at is not null
    from public.members m
    left join public.members p on p.id = m.payer_id
   where case when exists (select 1 from numero)
              then position((select k from numero) in regexp_replace(coalesce(case when m.phone_prefix = '+39' then m.phone else m.phone_full end, ''), '[^0-9]', '', 'g')) > 0
              else (select coalesce(sum(length(w)), 0) from parole) >= 2
                   and not exists (select 1 from parole where position(parole.w in m.name_key) = 0) end
   order by (m.enrolled_at is null), m.last_name, m.first_name
   limit 5;
$$;

-- Gli abbonati di un giorno (dalla 3.45.0): SABATO, DOMENICA, MARTEDI o JOLLY, come prices.day. Le stesse regole del
-- pannello gite (trip_passes): iscritti e stagione aperta. Più abbonamenti dello stesso giorno in una riga sola.
create or replace function public.telegram_passes(day text)
returns table (card_number text, last_name text, first_name text, trips_used int, trips_left int)
language sql
stable
security definer
set search_path = ''
as $$
  select m.card_number, m.last_name, m.first_name, sum(s.trips_used)::int, sum(s.trips_left)::int
    from public.pass_status s
    join public.members m on m.id = s.member_id
   where s.day = telegram_passes.day and m.enrolled_at is not null
   group by m.id
   order by m.last_name, m.first_name;
$$;

-- Le risposte mandate dal bot (dalla 3.15.3), da cancellare su Telegram dopo 10 minuti: contengono i telefoni
-- dei soci e non devono restare sui telefoni dei volontari. La funzione del bot scrive ogni risposta; ogni minuto
-- un'attività pianificata (pg_cron, docs/TELEGRAM.md) la chiama perché cancelli quelle scadute, prese con
-- telegram_take_due_replies().
create table if not exists public.telegram_replies (
  chat_id    bigint      not null,
  message_id bigint      not null,
  sent_at    timestamptz not null default now(),
  primary key (chat_id, message_id)
);
alter table public.telegram_replies enable row level security;
create index if not exists telegram_replies_sent_at on public.telegram_replies (sent_at);
comment on table public.telegram_replies is 'Risposte del bot Telegram da cancellare dopo 10 minuti (dalla 3.15.3).';

-- Toglie dalla tabella e restituisce le risposte più vecchie di `older_than_minutes` (al massimo 100 per volta):
-- chi le prende le cancella su Telegram, e due pulizie insieme non prendono la stessa.
create or replace function public.telegram_take_due_replies(older_than_minutes int default 10)
returns table (chat_id bigint, message_id bigint)
language sql
security definer
set search_path = ''
as $$
  delete from public.telegram_replies r
   where (r.chat_id, r.message_id) in (
     select x.chat_id, x.message_id
       from public.telegram_replies x
      where x.sent_at < now() - make_interval(mins => greatest(older_than_minutes, 1))
      order by x.sent_at
      limit 100
      for update skip locked)
  returning r.chat_id, r.message_id;
$$;

revoke all on public.telegram_users, public.telegram_queries, public.telegram_phones, public.telegram_replies from public;
revoke execute on function public.telegram_free_cards(int), public.telegram_phone_search(text), public.telegram_passes(text),
  public.telegram_enable_by_phone(bigint, text), public.telegram_take_due_replies(int) from public;
do $$
declare r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on public.telegram_users, public.telegram_queries, public.telegram_phones, '
        || 'public.telegram_replies from %I', r);
      execute format('revoke execute on function public.telegram_free_cards(int), public.telegram_phone_search(text), public.telegram_passes(text), '
        || 'public.telegram_enable_by_phone(bigint, text), public.telegram_take_due_replies(int) from %I', r);
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant select on public.telegram_users to service_role;
    grant insert on public.telegram_queries to service_role;
    grant insert on public.telegram_replies to service_role;
    grant execute on function public.telegram_free_cards(int), public.telegram_phone_search(text), public.telegram_passes(text),
      public.telegram_enable_by_phone(bigint, text), public.telegram_take_due_replies(int) to service_role;
  end if;
  -- La pagina «Bot Telegram» (dalla 3.16): le policy qui sotto lasciano le righe al solo superadmin.
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    grant select, insert, update, delete on public.telegram_phones, public.telegram_users to authenticated;
    grant select on public.telegram_queries to authenticated;
  end if;
end $$;
drop policy if exists telegram_phones_superadmin on public.telegram_phones;
create policy telegram_phones_superadmin on public.telegram_phones
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));
drop policy if exists telegram_users_superadmin on public.telegram_users;
create policy telegram_users_superadmin on public.telegram_users
  for all to authenticated using ((select public.can('gestione'))) with check ((select public.can('gestione')));
drop policy if exists telegram_queries_superadmin on public.telegram_queries;
create policy telegram_queries_superadmin on public.telegram_queries
  for select to authenticated using ((select public.can('gestione')));
