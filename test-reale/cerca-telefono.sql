-- Un socio con un cellulare di dieci cifre che ha solo lui: scritto col +39 e gli spazi, Cerca socio deve trovarlo.
select json_build_object('telefono', phone, 'cognome', last_name)
  from public.members m
 where phone ~ '^3[0-9]{9}$'
   and (select count(*) from public.members x where x.phone = m.phone) = 1
 order by card_number nulls last, id
 limit 1;
