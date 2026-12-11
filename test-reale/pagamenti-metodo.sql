-- Un nucleo da incassare (il primo per id) e quanti suoi soci pagano, cioè hanno un saldo sopra zero: dopo l'incasso
-- con Satispay devono avere tutti payment_method = 'satispay', e chi ha solo un credito no.
with capo as (select h.head_id from public.households h where h.household_balance > 0 order by h.head_id limit 1)
select json_build_object('capo', (select head_id from capo),
  'pagano', (select count(*) from public.members m, capo c where (m.id = c.head_id or m.payer_id = c.head_id) and m.balance > 0),
  'acredito', (select count(*) from public.members m, capo c where (m.id = c.head_id or m.payer_id = c.head_id) and m.balance < 0));
