-- =====================================================================
-- QM-App Brauerei · Datenmodell (Schema "qm") · Version 2
-- Einmal komplett im Supabase SQL-Editor ausführen.
-- Danach: Settings → API → "Exposed schemas" → qm hinzufügen.
-- Kann gefahrlos erneut ausgeführt werden (auch über Version 1).
-- =====================================================================

create schema if not exists qm;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
grant usage on schema qm to anon, authenticated, service_role;

-- ---------------------------------------------------------------------
-- Tabellen
-- ---------------------------------------------------------------------

create table if not exists qm.bereiche (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  sort       int  not null default 0,
  aktiv      boolean not null default true,
  created_at timestamptz not null default now()
);

-- Wer darf die App benutzen und mit welcher Rolle.
-- Mitarbeiter legt der Admin in der App an (Kürzel + PIN). Nur wer hier
-- eingetragen ist, sieht Daten – Nutzer anderer Apps im selben Projekt nicht.
create table if not exists qm.mitglieder (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  name       text not null,
  kuerzel    text,
  rolle      text not null default 'wartend'
             check (rolle in ('wartend','mitarbeiter','chef','admin')),
  bereich_id uuid references qm.bereiche(id),
  aktiv      boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists mitglieder_kuerzel on qm.mitglieder (lower(kuerzel));

-- Prüfstationen = Orte/Anlagen mit QR-Code (z. B. "Flaschenwaschmaschine", "Osmose")
create table if not exists qm.stationen (
  id          uuid primary key default gen_random_uuid(),
  bereich_id  uuid not null references qm.bereiche(id),
  name        text not null,
  beschreibung text,
  qr_token    text not null unique
              default substr(replace(gen_random_uuid()::text,'-',''),1,12),
  foto_pfad   text,
  sort        int not null default 0,
  aktiv       boolean not null default true,
  created_at  timestamptz not null default now()
);

-- Prüfpunkte einer Station mit Soll-, Warn- und Grenzwerten
create table if not exists qm.checkpunkte (
  id            uuid primary key default gen_random_uuid(),
  station_id    uuid not null references qm.stationen(id),
  abschnitt     text,
  name          text not null,
  typ           text not null default 'ok'
                check (typ in ('ok','zahl','auswahl','text','foto','probe')),
  einheit       text,
  soll          numeric,
  warn_min      numeric,
  warn_max      numeric,
  grenz_min     numeric,
  grenz_max     numeric,
  optionen      text[],
  rhythmus      text not null default 'T'
                check (rhythmus in ('T','W','M','Q','J','E')),
  anleitung     text,
  massnahme     text,
  ref_foto_pfad text,
  foto_pflicht  boolean not null default false,
  sort          int not null default 0,
  aktiv         boolean not null default true,
  -- Zeitplan
  wochentage    int[],            -- 1 = Mo … 7 = So; täglich: nur an diesen Tagen, wöchentlich: Stichtag
  zeiten        text[],           -- Uhrzeiten 'HH:MM' für mehrmals täglich
  faellig_bis   text,             -- 'HH:MM' Frist am Fälligkeitstag
  toleranz_min  int not null default 60,   -- Minuten nach einer Uhrzeit, bis es überfällig ist
  monatsregel   text,             -- 'tag:15' oder 'erster:1' (erster Montag)
  nur_produktion boolean not null default false,
  version       int not null default 1,
  geaendert_at  timestamptz not null default now(),
  geaendert_von uuid default auth.uid()
);

-- Erfasste Werte. Unveränderbar: kein Update, kein Löschen.
create table if not exists qm.eintraege (
  id            uuid primary key default gen_random_uuid(),
  checkpunkt_id uuid not null references qm.checkpunkte(id),
  station_id    uuid references qm.stationen(id),
  user_id       uuid default auth.uid() references auth.users(id),
  ok            boolean,
  wert_num      numeric,
  wert_text     text,
  status        text check (status in ('ok','warn','alarm')),
  foto_pfad     text,
  kommentar     text,
  cp_version    int,
  cp_snapshot   jsonb,
  erfasst_lokal timestamptz,               -- Zeitpunkt am Handy (auch offline erfasst)
  erfasst_at    timestamptz not null default now()  -- Zeitpunkt des Eingangs in der Datenbank
);
alter table qm.eintraege add column if not exists erfasst_lokal timestamptz;
alter table qm.checkpunkte add column if not exists wochentage int[];
alter table qm.checkpunkte add column if not exists zeiten text[];
alter table qm.checkpunkte add column if not exists faellig_bis text;
alter table qm.checkpunkte add column if not exists toleranz_min int not null default 60;
alter table qm.checkpunkte add column if not exists monatsregel text;
alter table qm.checkpunkte add column if not exists nur_produktion boolean not null default false;
create index if not exists eintraege_cp_zeit on qm.eintraege (checkpunkt_id, erfasst_at desc);
create index if not exists eintraege_zeit on qm.eintraege (erfasst_at desc);
create index if not exists eintraege_lokal on qm.eintraege (erfasst_lokal desc);

-- Abweichungen mit Pflicht-Maßnahme beim Abschließen
create table if not exists qm.abweichungen (
  id            uuid primary key default gen_random_uuid(),
  eintrag_id    uuid references qm.eintraege(id),
  checkpunkt_id uuid references qm.checkpunkte(id),
  station_id    uuid references qm.stationen(id),
  text          text not null,
  foto_pfad     text,
  gemeldet_von  uuid default auth.uid() references auth.users(id),
  gemeldet_at   timestamptz not null default now(),
  status        text not null default 'offen' check (status in ('offen','erledigt')),
  massnahme     text,
  erledigt_von  uuid references auth.users(id),
  erledigt_at   timestamptz
);
create index if not exists abweichungen_status on qm.abweichungen (status, gemeldet_at desc);

-- An welchen Tagen in welchem Bereich produziert wird (für "nur an Produktionstagen")
create table if not exists qm.produktionstage (
  bereich_id  uuid not null references qm.bereiche(id),
  datum       date not null,
  gesetzt_von uuid default auth.uid() references auth.users(id),
  gesetzt_at  timestamptz not null default now(),
  primary key (bereich_id, datum)
);

-- Letzter Eintrag je Prüfpunkt (für "fällig / erledigt")
drop view if exists qm.letzte_eintraege;
create view qm.letzte_eintraege with (security_invoker = true) as
  select distinct on (checkpunkt_id) *
  from qm.eintraege
  order by checkpunkt_id, coalesce(erfasst_lokal, erfasst_at) desc;

-- ---------------------------------------------------------------------
-- Rollen-Hilfsfunktionen
-- ---------------------------------------------------------------------

create or replace function qm.meine_rolle() returns text
language sql stable security definer set search_path = qm, public as $$
  select rolle from qm.mitglieder where user_id = auth.uid() and aktiv
$$;

-- hat_rolle('mitarbeiter') ist auch für Chef und Admin wahr usw.
create or replace function qm.hat_rolle(r text) returns boolean
language sql stable security definer set search_path = qm, public as $$
  select coalesce(
    case r
      when 'mitarbeiter' then qm.meine_rolle() in ('mitarbeiter','chef','admin')
      when 'chef'        then qm.meine_rolle() in ('chef','admin')
      when 'admin'       then qm.meine_rolle() = 'admin'
      else false
    end, false)
$$;

-- ---------------------------------------------------------------------
-- Trigger
-- ---------------------------------------------------------------------

-- Bewertet jeden neuen Eintrag in der Datenbank selbst (nicht manipulierbar)
-- und hält fest, welche Version des Prüfpunkts damals galt.
create or replace function qm.eintrag_pruefen() returns trigger
language plpgsql security definer set search_path = qm, public as $$
declare c qm.checkpunkte;
begin
  select * into c from qm.checkpunkte where id = new.checkpunkt_id;
  if c.id is null then raise exception 'Prüfpunkt unbekannt'; end if;

  new.user_id     := auth.uid();
  new.erfasst_at  := now();
  -- Offline erfasste Einträge behalten ihre Handy-Uhrzeit,
  -- aber nie in der Zukunft und höchstens 7 Tage zurück.
  new.erfasst_lokal := greatest(least(coalesce(new.erfasst_lokal, now()), now()),
                                now() - interval '7 days');
  new.station_id  := c.station_id;
  new.cp_version  := c.version;
  new.cp_snapshot := jsonb_build_object(
    'name', c.name, 'typ', c.typ, 'einheit', c.einheit, 'soll', c.soll,
    'warn_min', c.warn_min, 'warn_max', c.warn_max,
    'grenz_min', c.grenz_min, 'grenz_max', c.grenz_max);

  if c.foto_pflicht and new.foto_pfad is null then
    raise exception 'Für diesen Prüfpunkt ist ein Foto Pflicht';
  end if;

  if c.typ = 'zahl' then
    if new.wert_num is null then raise exception 'Messwert fehlt'; end if;
    if (c.grenz_min is not null and new.wert_num < c.grenz_min)
       or (c.grenz_max is not null and new.wert_num > c.grenz_max) then
      new.status := 'alarm';
    elsif (c.warn_min is not null and new.wert_num < c.warn_min)
       or (c.warn_max is not null and new.wert_num > c.warn_max) then
      new.status := 'warn';
    else
      new.status := 'ok';
    end if;
  elsif c.typ = 'ok' then
    if new.ok is null then raise exception 'Bitte i. O. oder n. i. O. wählen'; end if;
    new.status := case when new.ok then 'ok' else 'alarm' end;
  elsif c.typ = 'auswahl' then
    -- Auswahl-Optionen, die mit "!" beginnen, gelten als n. i. O.
    new.status := case when ('!' || coalesce(new.wert_text,'')) = any(coalesce(c.optionen, '{}')) then 'alarm' else 'ok' end;
  else
    new.status := 'ok';
  end if;
  return new;
end $$;

drop trigger if exists eintrag_pruefen on qm.eintraege;
create trigger eintrag_pruefen before insert on qm.eintraege
  for each row execute function qm.eintrag_pruefen();

-- Jede Änderung an einem Prüfpunkt erhöht die Version
create or replace function qm.checkpunkt_version() returns trigger
language plpgsql as $$
begin
  new.version       := old.version + 1;
  new.geaendert_at  := now();
  new.geaendert_von := auth.uid();
  return new;
end $$;

drop trigger if exists checkpunkt_version on qm.checkpunkte;
create trigger checkpunkt_version before update on qm.checkpunkte
  for each row execute function qm.checkpunkt_version();

-- Abweichung: Meldung bleibt unverändert, Abschluss nur mit Maßnahme
create or replace function qm.abweichung_abschluss() returns trigger
language plpgsql as $$
begin
  new.text := old.text; new.foto_pfad := old.foto_pfad;
  new.gemeldet_von := old.gemeldet_von; new.gemeldet_at := old.gemeldet_at;
  new.eintrag_id := old.eintrag_id; new.checkpunkt_id := old.checkpunkt_id;
  new.station_id := old.station_id;
  if old.status = 'erledigt' then
    raise exception 'Abweichung ist bereits abgeschlossen';
  end if;
  if new.status = 'erledigt' then
    if coalesce(trim(new.massnahme),'') = '' then
      raise exception 'Bitte eine Maßnahme eintragen';
    end if;
    new.erledigt_von := auth.uid();
    new.erledigt_at  := now();
  end if;
  return new;
end $$;

drop trigger if exists abweichung_abschluss on qm.abweichungen;
create trigger abweichung_abschluss before update on qm.abweichungen
  for each row execute function qm.abweichung_abschluss();

-- ---------------------------------------------------------------------
-- Rechte: nichts wird gelöscht. Einträge nur lesen und anlegen.
-- ---------------------------------------------------------------------

grant select, insert, update on qm.bereiche, qm.mitglieder, qm.stationen,
  qm.checkpunkte, qm.abweichungen to authenticated;
grant select, insert on qm.eintraege to authenticated;
grant select, insert, delete on qm.produktionstage to authenticated;
grant select on qm.letzte_eintraege to authenticated;
grant execute on all functions in schema qm to authenticated;

alter table qm.bereiche     enable row level security;
alter table qm.mitglieder   enable row level security;
alter table qm.stationen    enable row level security;
alter table qm.checkpunkte  enable row level security;
alter table qm.eintraege    enable row level security;
alter table qm.abweichungen enable row level security;
alter table qm.produktionstage enable row level security;

-- Mitglieder
drop policy if exists m_lesen on qm.mitglieder;
create policy m_lesen on qm.mitglieder for select to authenticated
  using (user_id = auth.uid() or qm.hat_rolle('mitarbeiter'));
drop policy if exists m_beitreten on qm.mitglieder;
create policy m_beitreten on qm.mitglieder for insert to authenticated
  with check (qm.hat_rolle('admin') or (user_id = auth.uid() and rolle = 'wartend'));
drop policy if exists m_admin on qm.mitglieder;
create policy m_admin on qm.mitglieder for update to authenticated
  using (qm.hat_rolle('admin')) with check (qm.hat_rolle('admin'));

-- Stammdaten: alle Mitglieder lesen, nur Admin ändert
do $$ declare t text; begin
  foreach t in array array['bereiche','stationen','checkpunkte'] loop
    execute format('drop policy if exists s_lesen on qm.%I', t);
    execute format('create policy s_lesen on qm.%I for select to authenticated using (qm.hat_rolle(''mitarbeiter''))', t);
    execute format('drop policy if exists s_anlegen on qm.%I', t);
    execute format('create policy s_anlegen on qm.%I for insert to authenticated with check (qm.hat_rolle(''admin''))', t);
    execute format('drop policy if exists s_aendern on qm.%I', t);
    execute format('create policy s_aendern on qm.%I for update to authenticated using (qm.hat_rolle(''admin'')) with check (qm.hat_rolle(''admin''))', t);
  end loop;
end $$;

-- Einträge
drop policy if exists e_lesen on qm.eintraege;
create policy e_lesen on qm.eintraege for select to authenticated
  using (qm.hat_rolle('mitarbeiter'));
drop policy if exists e_anlegen on qm.eintraege;
create policy e_anlegen on qm.eintraege for insert to authenticated
  with check (qm.hat_rolle('mitarbeiter'));

-- Produktionstage: alle setzen, Chef/Admin nimmt zurück
drop policy if exists p_lesen on qm.produktionstage;
create policy p_lesen on qm.produktionstage for select to authenticated using (qm.hat_rolle('mitarbeiter'));
drop policy if exists p_setzen on qm.produktionstage;
create policy p_setzen on qm.produktionstage for insert to authenticated with check (qm.hat_rolle('mitarbeiter'));
drop policy if exists p_loeschen on qm.produktionstage;
create policy p_loeschen on qm.produktionstage for delete to authenticated using (qm.hat_rolle('chef'));

-- Abweichungen: alle melden, Chef/Admin schließen ab
drop policy if exists a_lesen on qm.abweichungen;
create policy a_lesen on qm.abweichungen for select to authenticated
  using (qm.hat_rolle('mitarbeiter'));
drop policy if exists a_melden on qm.abweichungen;
create policy a_melden on qm.abweichungen for insert to authenticated
  with check (qm.hat_rolle('mitarbeiter') and status = 'offen');
drop policy if exists a_abschliessen on qm.abweichungen;
create policy a_abschliessen on qm.abweichungen for update to authenticated
  using (qm.hat_rolle('chef')) with check (qm.hat_rolle('chef'));

-- ---------------------------------------------------------------------
-- Fotos: privater Bucket, nur Mitglieder, kein Löschen
-- ---------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('qm-fotos', 'qm-fotos', false)
on conflict (id) do nothing;

drop policy if exists "qm fotos lesen" on storage.objects;
create policy "qm fotos lesen" on storage.objects for select to authenticated
  using (bucket_id = 'qm-fotos' and qm.hat_rolle('mitarbeiter'));
drop policy if exists "qm fotos hochladen" on storage.objects;
create policy "qm fotos hochladen" on storage.objects for insert to authenticated
  with check (bucket_id = 'qm-fotos' and qm.hat_rolle('mitarbeiter'));

-- ---------------------------------------------------------------------
-- PIN eines Mitarbeiters neu setzen (nur Admin, nur QM-Mitglieder)
-- ---------------------------------------------------------------------
create or replace function qm.pin_setzen(ziel uuid, pin text) returns void
language plpgsql security definer set search_path = qm, extensions, public as $$
begin
  if not qm.hat_rolle('admin') then raise exception 'Nur der Admin darf PINs setzen'; end if;
  if pin !~ '^[0-9]{6,12}$' then raise exception 'Die PIN muss aus 6 bis 12 Ziffern bestehen'; end if;
  if not exists (select 1 from qm.mitglieder where user_id = ziel) then raise exception 'Unbekannter Mitarbeiter'; end if;
  update auth.users set encrypted_password = extensions.crypt(pin, extensions.gen_salt('bf')), updated_at = now()
  where id = ziel;
end $$;
revoke all on function qm.pin_setzen(uuid, text) from public;
grant execute on function qm.pin_setzen(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- Startdaten: Bereiche (können in der App geändert werden)
-- ---------------------------------------------------------------------

insert into qm.bereiche (name, sort)
select * from (values ('Rohstoffe',10),('Wasser',20),('Sudhaus',30),('Gärkeller',40),
  ('Lagerkeller',50),('Filtration & KZE',60),('Füllerei',70),('KEG & Dose',80),('Labor',90)) v(name, sort)
where not exists (select 1 from qm.bereiche);

-- ---------------------------------------------------------------------
-- Ersten Admin festlegen: In der App "Erstes Konto anlegen" mit deinem
-- Kürzel und einer PIN, danach hier ausführen (Kürzel anpassen):
--   update qm.mitglieder set rolle = 'admin' where lower(kuerzel) = 'ul';
-- ---------------------------------------------------------------------
