-- SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
-- SPDX-License-Identifier: Apache-2.0

CREATE TABLE bookings (
  desk text NOT NULL DEFAULT current_user CHECK (desk IN ('sc_north','sc_south')),
  ticket uuid NOT NULL,
  service text NOT NULL CHECK (service IN ('documents','benefits','permits')),
  slot smallint NOT NULL CHECK (slot BETWEEN 0 AND 11),
  inserted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  cancelled boolean NOT NULL DEFAULT false,
  PRIMARY KEY(desk,ticket)
);
CREATE UNIQUE INDEX active_window ON bookings(desk,service,slot) WHERE NOT cancelled;

CREATE TABLE events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  desk text NOT NULL,
  ticket uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('reserved','cancelled')),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY(desk,ticket) REFERENCES bookings(desk,ticket),
  UNIQUE(desk,ticket,kind)
);
-- A simulated inbox. There is no external send. Event identifiers deduplicate retries.
CREATE TABLE inbox (
  event_id bigint PRIMARY KEY REFERENCES events(id),
  delivered_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Producing an event is part of the booking transaction, even for a raw SQL write.
CREATE FUNCTION public.emit_event() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND (OLD.cancelled OR NOT NEW.cancelled) THEN
    RAISE EXCEPTION 'only active -> cancelled allowed' USING ERRCODE = '23514';
  END IF;
  INSERT INTO public.events(desk,ticket,kind)
    VALUES (NEW.desk,NEW.ticket,CASE WHEN NEW.cancelled THEN 'cancelled' ELSE 'reserved' END);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.emit_event() FROM PUBLIC;
CREATE TRIGGER emit_event AFTER INSERT OR UPDATE ON bookings
FOR EACH ROW EXECUTE FUNCTION public.emit_event();

ALTER TABLE bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE events ENABLE ROW LEVEL SECURITY;
ALTER TABLE inbox ENABLE ROW LEVEL SECURITY;
CREATE POLICY desk_bookings ON bookings TO sc_north,sc_south
  USING (desk = current_user) WITH CHECK (desk = current_user);
CREATE POLICY desk_events ON events FOR SELECT TO sc_north,sc_south
  USING (desk = current_user);
CREATE POLICY desk_inbox ON inbox FOR SELECT TO sc_north,sc_south
  USING (EXISTS (SELECT 1 FROM events WHERE events.id=event_id AND desk=current_user));
GRANT SELECT, INSERT(ticket,service,slot), UPDATE(cancelled) ON bookings TO sc_north,sc_south;
GRANT SELECT ON events, inbox TO sc_north,sc_south;

-- Worker may see event numbers only. It cannot retrieve or edit a booking.
CREATE POLICY worker_events ON events FOR SELECT TO sc_delivery USING (true);
CREATE POLICY worker_read ON inbox FOR SELECT TO sc_delivery USING (true);
CREATE POLICY worker_insert ON inbox FOR INSERT TO sc_delivery WITH CHECK (true);
GRANT SELECT(id) ON events TO sc_delivery;
GRANT SELECT(event_id), INSERT(event_id) ON inbox TO sc_delivery;

-- Owner-context view, intentionally across desks, with no dimensions or ticket fields.
CREATE VIEW public.capacity_summary WITH (security_barrier=true) AS
  SELECT count(*) FILTER (WHERE NOT cancelled)::integer AS active,
         count(*) FILTER (WHERE cancelled)::integer AS cancelled FROM public.bookings;
GRANT SELECT ON public.capacity_summary TO sc_counts;
