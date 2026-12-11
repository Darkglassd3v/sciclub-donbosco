-- Un cognome che hanno solo soci delle stagioni passate (enrolled_at vuoto) e nessun iscritto, nemmeno dentro un
-- altro nome o un codice fiscale: cercandolo, l'Elenco soci non trova iscritti e deve mostrare i soci passati.
-- quanti: i soci passati che la lettura della pagina trova (name_key o codice fiscale), da confrontare coi mostrati.
with passati as (
  select distinct public.norm_name(m.last_name) as cognome
    from public.members m
   where m.enrolled_at is null and length(public.norm_name(m.last_name)) >= 4
), scelto as (
  select p.cognome from passati p
   where not exists (select 1 from public.members e
                      where e.enrolled_at is not null
                        and (e.name_key like '%' || p.cognome || '%' or upper(coalesce(e.tax_code, '')) like '%' || p.cognome || '%'
                             or upper(e.last_name || ' ' || e.first_name) like '%' || p.cognome || '%'))
   order by p.cognome limit 1
)
select json_build_object('cerca', (select cognome from scelto),
  'quanti', (select count(*) from public.members m, scelto s
              where m.enrolled_at is null
                and (m.name_key like '%' || s.cognome || '%' or upper(coalesce(m.tax_code, '')) like '%' || s.cognome || '%')));
