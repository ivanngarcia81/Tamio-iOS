-- **El Registro dice el saldo del mes, no la suma de las cuentas** · 25-dic-2026.
--
-- Va después de `20261224_el_cierre_de_mes.sql`.
--
-- El apunte de un cierre guardaba `total`: cuentas + efectivo + cuentas fuera de
-- Tamio. La ficha del mes, la lista y el PDF enseñan el saldo en libros. Las dos
-- cifras son la misma mientras no quede nada «sin explicar»; cuando queda, el
-- mismo cierre salía con dos importes distintos según dónde se mirara. Visto con
-- la iglesia de prueba: «con $686.64» en el Registro y $63,159.09 en la ficha.
--
-- La clave sigue siendo `total`: es la que leen las apps que ya están puestas.
-- Lo ya escrito se queda como está, porque el Registro solo crece.
--
-- `create or replace` conserva los permisos: sigue sin poder llamarla nadie de
-- fuera.
create or replace function public.cierre_apuntar(c public.cierres, p_tipo text, p_es text, p_en text, p_nota text,
                                                 p_mas jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = '' as $fn$
  insert into public.registro (uid, church_id, tipo, area, datos, cuerpo, quien, creado_en)
  values (gen_random_uuid()::text, c.church_id, p_tipo, 'tesoreria',
          (jsonb_build_object('periodo', c.periodo, 'version', c.version::text, 'nota', coalesce(p_nota, ''),
                              'total', coalesce(c.resumen -> 'libros' ->> 'fin', '')) || p_mas)::text,
          p_es || ' ' || c.periodo || ' · ' || p_en || ' ' || c.periodo || coalesce(': ' || nullif(btrim(p_nota), ''), ''),
          coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
          to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
$fn$;
