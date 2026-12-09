-- Il post con più movimenti nella stagione in corso: quanti, l'importo netto e le fatture allegate; e quante righe
-- deve avere l'elenco raggruppato (una per post, una per ogni movimento senza post).
with s as (select public.current_season() as season),
     m as (select e.* from public.ledger_entries e, s where e.season = s.season),
     p as (select social_event_id as id from m where social_event_id is not null group by 1 order by count(*) desc limit 1)
select json_build_object(
  'movimenti', (select count(*) from m, p where m.social_event_id = p.id),
  'netto', (select sum(case when m.kind = 'USCITA' then -m.amount else m.amount end) from m, p where m.social_event_id = p.id),
  'fatture', (select count(*) from m join public.ledger_receipts r on r.entry_id = m.id, p where m.social_event_id = p.id),
  'righe', (select count(distinct coalesce(m.social_event_id::text, m.id::text)) from m),
  'tutti', (select count(*) from m));
