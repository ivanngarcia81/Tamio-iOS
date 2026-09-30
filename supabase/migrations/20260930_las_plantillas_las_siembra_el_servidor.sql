-- Las plantillas de cartas las siembra el servidor, no el web.
--
-- Las once plantillas iniciales de Cartas (traslado, recomendación,
-- certificación…) solo las creaba el web (`asegurarPlantillasIniciales` en
-- `Tamio-app/src/services/cartas/plantillas.ts`), la primera vez que una
-- iglesia sin ninguna lo abría. Las iglesias de hoy nacen en tamio.church
-- (`pago-webhook` → `crear_perfil_al_registrarse`) y entran por la app, que
-- no siembra: solo baja lo que hay. Visto el 30-sep en la base:
--
--   | iglesia                                           | plantillas |
--   |---------------------------------------------------|------------|
--   | Iglesia de prueba                                 | 11 vivas   |
--   | Iglesia Pentecostal Del Dios Fiel y Verdadero,INC | 0          |
--   | New Life Church (la del revisor)                  | 0          |
--   | Mi Iglesia (×2, las de +cliente1 y +cliente2)     | 0          |
--
-- Sin plantillas, Cartas cae en los tipos de respaldo del `enum`, que llegan
-- sin asunto, sin saludo y sin cuerpo: la carta sale en blanco. Lo destapó la
-- primera iglesia de verdad al pedir una carta nueva (la del sueldo del
-- pastor).
--
-- ── Qué hace ────────────────────────────────────────────────────────────────
--
-- 1. `sembrar_plantillas(iglesia, idioma)`: las once, con los MISMOS textos
--    que el web (`plantillas.seed.*`, `cartas.tipoDoc.*`, `seedSaludo` y
--    `seedDespedida` de `src/i18n/es.ts` y `en.ts`), `es_inicial = 1` para que
--    el web no vuelva a sembrarlas encima, y `predeterminada = 1` como allá.
--    **No hace nada si la iglesia tiene alguna fila, viva o con lápida**: una
--    iglesia que borró sus plantillas lo decidió ella.
-- 2. Un disparador AFTER INSERT en `iglesias` que la llama con 'es', que es el
--    idioma de las iglesias que compran Tamio Church. Va en `iglesias` y no
--    dentro de `crear_perfil_al_registrarse` para no tocar el camino del alta.
-- 3. La siembra, una vez, de las iglesias que hoy tienen cero filas: New Life
--    Church en inglés (es la maqueta del revisor, en inglés entera), la
--    Pentecostal en los DOS idiomas —escribe en español y en inglés: la carta
--    del sueldo que mandó estaba en inglés; lo decidió Iván el 30-sep— y las
--    demás en español.
--
-- ── Lo que NO hace ─────────────────────────────────────────────────────────
--
-- No siembra la carta del sueldo del pastor (`salarioPastoral`), y no le
-- hace falta: esa la trae la app dentro (`Plantilla.salarioPastoral` en
-- `CartasRepository.swift`), con su texto fijo, y la añade a la lista de cada
-- iglesia. Sembrarla aquí haría que la app de la tienda, que no conoce el
-- tipo, la enseñara como «Personalizada» y con el salario en blanco.
--
-- ── Por qué pasa las barreras ─────────────────────────────────────────────
--
-- `frenar_escritura_en_solo_lectura` solo frena a quien trae JWT
-- `authenticated`. El alta la hace GoTrue sin JWT y esta migración corre como
-- `postgres`: los dos exentos. `a0_marcar_updated_at` es BEFORE UPDATE; aquí
-- solo se inserta, y `updated_at` sale de su `default now()`, que es lo que
-- mueve el cursor de la sincronización de la app.
--
-- Se prueba con `supabase/pruebas/siembra_de_plantillas.sql`, que acaba en
-- rollback.

create or replace function public.sembrar_plantillas(p_iglesia uuid, p_idioma text default 'es')
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  -- 'es', 'en' o 'ambos': una iglesia que escribe cartas en los dos idiomas
  -- tiene las once en cada uno, con su nombre en su idioma.
  v_idiomas text[] := case
                        when lower(coalesce(p_idioma, 'es')) = 'ambos' then array['es', 'en']
                        when lower(coalesce(p_idioma, 'es')) like 'en%' then array['en']
                        else array['es']
                      end;
  v_ahora text    := to_char(now() at time zone 'utc', 'YYYY-MM-DD HH24:MI:SS');
  v_n     integer;
begin
  if p_iglesia is null then
    return 0;
  end if;
  -- Cualquier fila, también con lápida: si las borró, no se le devuelven.
  if exists (select 1 from public.plantillas where church_id = p_iglesia) then
    return 0;
  end if;

  insert into public.plantillas
    (uid, church_id, nombre, tipo, asunto, saludo, cuerpo_html, despedida,
     activa, predeterminada, es_inicial, creado_en, modificado_en)
  select replace(gen_random_uuid()::text, '-', ''), p_iglesia,
         case when l.en then s.nombre_en else s.nombre_es end,
         s.tipo,
         nullif(case when l.en then s.asunto_en else s.asunto_es end, ''),
         case when l.en then 'To whom it may concern:' else 'A quien corresponda:' end,
         case when l.en then s.cuerpo_en else s.cuerpo_es end,
         case when l.en then 'Sincerely, in the love of Christ,' else 'Atentamente, en el amor de Cristo,' end,
         -- Predeterminada solo la del primer idioma: el web marca una por tipo.
         1, case when l.idioma = v_idiomas[1] then 1 else 0 end, 1, v_ahora, v_ahora
  from (values
    -- El orden de `TIPOS_INICIALES`.
    ('traslado',
     'Carta de traslado', 'Transfer letter',
     'Carta de traslado — {{miembro_nombre}}', 'Transfer letter — {{miembro_nombre}}',
     '<p>Por medio de la presente hacemos constar que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}} y ha solicitado su traslado.</p><p>Lo(a) encomendamos a la comunión de <b>{{iglesia_destino}}</b>, agradeciendo el recibimiento que le brinden.</p>',
     '<p>We hereby certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}} and has requested their transfer.</p><p>We commend them to the fellowship of <b>{{iglesia_destino}}</b>, and we thank you for the welcome you extend to them.</p>'),
    ('recomendacion',
     'Carta de recomendación', 'Recommendation letter',
     'Carta de recomendación — {{miembro_nombre}}', 'Recommendation letter — {{miembro_nombre}}',
     '<p>Hacemos constar que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}}, donde ha demostrado fidelidad, buen testimonio y disposición para servir.</p><p>Lo(a) recomendamos sin reserva alguna.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}}, showing faithfulness, a good testimony, and a willingness to serve.</p><p>We recommend them without reservation.</p>'),
    ('certificacion',
     'Certificación de membresía', 'Membership certification',
     'Certificación de membresía — {{miembro_nombre}}', 'Membership certification — {{miembro_nombre}}',
     '<p>Certificamos que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}}, con estado actual: {{estado_membresia}}.</p><p>Se extiende la presente a solicitud del interesado, en {{ciudad}}, el {{fecha_emision}}.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}}, with current status: {{estado_membresia}}.</p><p>Issued at the interested party''s request, in {{ciudad}}, on {{fecha_emision}}.</p>'),
    ('constanciaActivo',
     'Constancia de miembro activo', 'Active member certificate',
     'Constancia de miembro activo — {{miembro_nombre}}', 'Active member certificate — {{miembro_nombre}}',
     '<p>Hacemos constar que <b>{{miembro_nombre}}</b> es miembro <b>activo</b> de <b>{{iglesia_nombre}}</b> y participa regularmente de nuestros servicios y actividades.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b> is an <b>active</b> member of <b>{{iglesia_nombre}}</b> and regularly participates in our services and activities.</p>'),
    ('buenaConducta',
     'Carta de buena conducta', 'Good conduct letter',
     'Carta de buena conducta — {{miembro_nombre}}', 'Good conduct letter — {{miembro_nombre}}',
     '<p>Hacemos constar que <b>{{miembro_nombre}}</b>, miembro de <b>{{iglesia_nombre}}</b>, ha mantenido una conducta íntegra y un buen testimonio dentro y fuera de nuestra congregación.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b>, a member of <b>{{iglesia_nombre}}</b>, has maintained an upright conduct and a good testimony inside and outside our congregation.</p>'),
    ('presentacion',
     'Carta de presentación', 'Introduction letter',
     'Carta de presentación — {{miembro_nombre}}', 'Introduction letter — {{miembro_nombre}}',
     '<p>Presentamos a <b>{{miembro_nombre}}</b>, miembro de <b>{{iglesia_nombre}}</b>, y agradecemos la atención y las facilidades que puedan brindarle.</p>',
     '<p>We introduce <b>{{miembro_nombre}}</b>, a member of <b>{{iglesia_nombre}}</b>, and we appreciate any attention and assistance you can extend to them.</p>'),
    ('invitacion',
     'Invitación', 'Invitation',
     'Invitación', 'Invitation',
     '<p>En nombre de <b>{{iglesia_nombre}}</b> nos complace extenderle una cordial invitación a nuestra actividad, que se celebrará próximamente en {{ciudad}}.</p><p>Su presencia será de gran bendición para nosotros.</p>',
     '<p>On behalf of <b>{{iglesia_nombre}}</b>, we are pleased to extend a cordial invitation to our upcoming event in {{ciudad}}.</p><p>Your presence will be a great blessing to us.</p>'),
    ('agradecimiento',
     'Agradecimiento', 'Thank-you letter',
     'Agradecimiento', 'Thank-you letter',
     '<p>En nombre de <b>{{iglesia_nombre}}</b> queremos expresarle nuestro más sincero agradecimiento por su apoyo y colaboración.</p><p>Que el Señor le recompense abundantemente.</p>',
     '<p>On behalf of <b>{{iglesia_nombre}}</b>, we wish to express our most sincere gratitude for your support and collaboration.</p><p>May the Lord reward you abundantly.</p>'),
    ('nombramiento',
     'Nombramiento ministerial', 'Ministerial appointment',
     'Nombramiento ministerial — {{miembro_nombre}}', 'Ministerial appointment — {{miembro_nombre}}',
     '<p>Hacemos constar que <b>{{miembro_nombre}}</b> ha sido nombrado(a) para servir en <b>{{iglesia_nombre}}</b>, con vigencia a partir del {{fecha_emision}}.</p><p>Pedimos a Dios que respalde su labor.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b> has been appointed to serve at <b>{{iglesia_nombre}}</b>, effective {{fecha_emision}}.</p><p>We pray that God blesses their labor.</p>'),
    ('constanciaServicio',
     'Constancia de servicio', 'Certificate of service',
     'Constancia de servicio — {{miembro_nombre}}', 'Certificate of service — {{miembro_nombre}}',
     '<p>Hacemos constar que <b>{{miembro_nombre}}</b> ha servido fielmente en <b>{{iglesia_nombre}}</b>, cumpliendo sus responsabilidades con dedicación y excelencia.</p>',
     '<p>We certify that <b>{{miembro_nombre}}</b> has served faithfully at <b>{{iglesia_nombre}}</b>, fulfilling their responsibilities with dedication and excellence.</p>'),
    ('personalizada',
     'Personalizada', 'Custom',
     '', '',
     '<p>Escribe aquí el contenido. Puedes insertar variables como {{miembro_nombre}}, {{iglesia_nombre}} o {{fecha_actual}} desde el menú de arriba.</p>',
     '<p>Write the content here. You can insert variables such as {{miembro_nombre}}, {{iglesia_nombre}}, or {{fecha_actual}} from the menu above.</p>')
  ) as s(tipo, nombre_es, nombre_en, asunto_es, asunto_en, cuerpo_es, cuerpo_en)
  cross join lateral (select i as idioma, i = 'en' as en from unnest(v_idiomas) as i) as l;

  get diagnostics v_n = row_count;
  return v_n;
end
$$;

-- Nadie la llama desde la API: solo el disparador y esta migración.
revoke all on function public.sembrar_plantillas(uuid, text) from public, anon, authenticated;

create or replace function public.sembrar_plantillas_al_crear_iglesia()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform public.sembrar_plantillas(new.id, 'es');
  return new;
end
$$;

revoke all on function public.sembrar_plantillas_al_crear_iglesia() from public, anon, authenticated;

drop trigger if exists b0_sembrar_plantillas on public.iglesias;
create trigger b0_sembrar_plantillas
  after insert on public.iglesias
  for each row execute function public.sembrar_plantillas_al_crear_iglesia();

-- La siembra de las que ya existen. `sembrar_plantillas` se salta sola a las
-- que tienen alguna fila, así que la iglesia de prueba no se toca.
select i.nombre,
       public.sembrar_plantillas(
         i.id,
         case i.id
           when '809d3b50-810f-433b-a0d2-f3413ca49637' then 'en'  -- New Life Church
           when 'bc682973-8ef8-449a-92f1-7b254fc79838' then 'ambos'  -- Pentecostal: decidido por Iván
           else 'es'
         end) as sembradas
from public.iglesias i
order by i.creado_en;
