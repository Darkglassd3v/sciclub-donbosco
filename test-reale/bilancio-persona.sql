-- La persona con più spese anticipate nella stagione in corso: quanto ha anticipato, quanto ha ricevuto dal club
-- (rimborsi della stagione e spese segnate a mano come rimborsate) e quanto deve ancora avere (ledger_refund_balance).
with s as (select public.current_season() as season,
                  to_char(public.current_season() at time zone 'UTC', 'YYYY-MM-DD')::date as dal),
     p as (select e.advanced_by_id as id from public.ledger_entries e, s
            where e.season = s.season and e.advanced_by_id is not null
            group by 1 order by count(*) desc limit 1)
select json_build_object(
  'persona', p.id,
  'spese', (select coalesce(sum(e.amount), 0) from public.ledger_entries e, s where e.season = s.season and e.advanced_by_id = p.id),
  'ricevuto', (select coalesce(sum(r.amount), 0) from public.ledger_refunds r, s where r.person_id = p.id and r.refund_date >= s.dal)
            + (select coalesce(sum(e.amount), 0) from public.ledger_entries e, s
                where e.season = s.season and e.advanced_by_id = p.id and e.refunded_on is not null and e.refund_id is null),
  'differenza', (select b.owed - b.credit from public.ledger_refund_balance b where b.person_id = p.id),
  'rimborsi', (select count(*) from public.ledger_refunds r, s where r.person_id = p.id and r.refund_date >= s.dal))
  from p;
