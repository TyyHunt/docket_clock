SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: events_append_only(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.events_append_only() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'events are append-only';
END;
$$;


--
-- Name: fetches_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fetches_guard() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'fetches rows are never deleted';
  END IF;

  IF NEW.body IS DISTINCT FROM OLD.body
    OR NEW.body_sha256 IS DISTINCT FROM OLD.body_sha256
    OR NEW.source IS DISTINCT FROM OLD.source
    OR NEW.request_key IS DISTINCT FROM OLD.request_key
    OR NEW.mode IS DISTINCT FROM OLD.mode
    OR NEW.fetched_at IS DISTINCT FROM OLD.fetched_at THEN
    RAISE EXCEPTION 'fetch % keeps its body, hash, source, request key, mode and fetched_at', OLD.id;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status
    AND NOT (OLD.status = 'ok' AND NEW.status IN ('malformed', 'regressed')) THEN
    RAISE EXCEPTION 'fetch % status can only move from ok to malformed or regressed', OLD.id;
  END IF;

  IF OLD.applied_at IS NOT NULL AND NEW.applied_at IS DISTINCT FROM OLD.applied_at THEN
    RAISE EXCEPTION 'fetch % applied_at is set once', OLD.id;
  END IF;

  RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.claims (
    id bigint NOT NULL,
    source text NOT NULL,
    source_id text NOT NULL,
    agency text NOT NULL,
    rg_docket_id text,
    fr_document_number text,
    title text,
    document_type text,
    subtype text,
    starts_at timestamp with time zone,
    closes_at timestamp with time zone,
    closes_precision text,
    closes_raw text,
    closes_note text,
    withdrawn boolean DEFAULT false NOT NULL,
    gone_at timestamp with time zone,
    provider_modified_at timestamp with time zone NOT NULL,
    fetched_at timestamp with time zone NOT NULL,
    fetch_id bigint NOT NULL,
    CONSTRAINT claims_closes_at_with_precision CHECK (((closes_at IS NULL) = (closes_precision IS NULL))),
    CONSTRAINT claims_closes_note CHECK ((closes_note = 'time_not_read'::text)),
    CONSTRAINT claims_closes_precision CHECK ((closes_precision = ANY (ARRAY['instant'::text, 'day'::text]))),
    CONSTRAINT claims_day_closes_at_end_of_day CHECK (((closes_precision IS DISTINCT FROM 'day'::text) OR (((closes_at AT TIME ZONE 'America/New_York'::text))::time without time zone = '23:59:59'::time without time zone))),
    CONSTRAINT claims_source CHECK ((source = ANY (ARRAY['federal_register'::text, 'regulations_gov'::text])))
);


--
-- Name: claims_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.claims_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: claims_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.claims_id_seq OWNED BY public.claims.id;


--
-- Name: docket_claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.docket_claims (
    id bigint NOT NULL,
    docket_id bigint NOT NULL,
    claim_id bigint NOT NULL,
    link_method text NOT NULL,
    set_aside_reason text,
    CONSTRAINT docket_claims_link_method CHECK ((link_method = ANY (ARRAY['rg_docket'::text, 'fr_doc_num'::text]))),
    CONSTRAINT docket_claims_set_aside_reason CHECK ((set_aside_reason = ANY (ARRAY['gone'::text, 'withdrawn'::text, 'duplicate_posting'::text, 'no_end_date'::text, 'ends_before_start'::text])))
);


--
-- Name: docket_claims_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.docket_claims_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: docket_claims_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.docket_claims_id_seq OWNED BY public.docket_claims.id;


--
-- Name: dockets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.dockets (
    id bigint NOT NULL,
    key text NOT NULL,
    agency text,
    title text,
    status text NOT NULL,
    rule text NOT NULL,
    plan_closes_at timestamp with time zone,
    plan_precision text,
    plan_claim_id bigint,
    retired_into_id bigint,
    evaluated_at timestamp with time zone,
    CONSTRAINT dockets_plan_precision CHECK ((plan_precision = ANY (ARRAY['instant'::text, 'day'::text]))),
    CONSTRAINT dockets_plan_with_precision CHECK (((plan_closes_at IS NULL) = (plan_precision IS NULL))),
    CONSTRAINT dockets_retired_into CHECK (((status = 'retired'::text) = (retired_into_id IS NOT NULL))),
    CONSTRAINT dockets_status CHECK ((status = ANY (ARRAY['agreed'::text, 'hour_differs'::text, 'conflict'::text, 'single_source'::text, 'no_date'::text, 'closed'::text, 'retired'::text])))
);


--
-- Name: dockets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.dockets_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: dockets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.dockets_id_seq OWNED BY public.dockets.id;


--
-- Name: events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.events (
    id bigint NOT NULL,
    docket_id bigint NOT NULL,
    kind text NOT NULL,
    payload jsonb NOT NULL,
    occurred_at timestamp with time zone NOT NULL,
    CONSTRAINT events_kind CHECK ((kind = ANY (ARRAY['docket.opened'::text, 'docket.deadline_changed'::text, 'docket.status_changed'::text, 'docket.retired'::text])))
);


--
-- Name: events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.events_id_seq OWNED BY public.events.id;


--
-- Name: fetches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.fetches (
    id bigint NOT NULL,
    source text NOT NULL,
    request_key text NOT NULL,
    mode text NOT NULL,
    status text NOT NULL,
    http_status integer,
    error text,
    body bytea,
    body_sha256 character(64),
    records_seen integer DEFAULT 0 NOT NULL,
    records_applied integer DEFAULT 0 NOT NULL,
    records_unchanged integer DEFAULT 0 NOT NULL,
    records_refused integer DEFAULT 0 NOT NULL,
    rate_remaining integer,
    applied_at timestamp with time zone,
    replayed_from_id bigint,
    fetched_at timestamp with time zone NOT NULL,
    CONSTRAINT fetches_body_by_status CHECK (((status = ANY (ARRAY['ok'::text, 'malformed'::text, 'regressed'::text])) = (body IS NOT NULL))),
    CONSTRAINT fetches_body_sha256 CHECK (((body IS NULL) OR ((body_sha256)::text = encode(sha256(body), 'hex'::text)))),
    CONSTRAINT fetches_mode CHECK ((mode = ANY (ARRAY['window'::text, 'sweep'::text, 'backfill'::text]))),
    CONSTRAINT fetches_source CHECK ((source = ANY (ARRAY['federal_register'::text, 'regulations_gov'::text]))),
    CONSTRAINT fetches_status CHECK ((status = ANY (ARRAY['ok'::text, 'unchanged'::text, 'failed'::text, 'rate_limited'::text, 'malformed'::text, 'regressed'::text])))
);


--
-- Name: fetches_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.fetches_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: fetches_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.fetches_id_seq OWNED BY public.fetches.id;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


--
-- Name: settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.settings (
    id integer DEFAULT 1 NOT NULL,
    demo_clock timestamp with time zone,
    CONSTRAINT settings_one_row CHECK ((id = 1))
);


--
-- Name: claims id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims ALTER COLUMN id SET DEFAULT nextval('public.claims_id_seq'::regclass);


--
-- Name: docket_claims id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.docket_claims ALTER COLUMN id SET DEFAULT nextval('public.docket_claims_id_seq'::regclass);


--
-- Name: dockets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dockets ALTER COLUMN id SET DEFAULT nextval('public.dockets_id_seq'::regclass);


--
-- Name: events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events ALTER COLUMN id SET DEFAULT nextval('public.events_id_seq'::regclass);


--
-- Name: fetches id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fetches ALTER COLUMN id SET DEFAULT nextval('public.fetches_id_seq'::regclass);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: claims claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT claims_pkey PRIMARY KEY (id);


--
-- Name: docket_claims docket_claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.docket_claims
    ADD CONSTRAINT docket_claims_pkey PRIMARY KEY (id);


--
-- Name: dockets dockets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dockets
    ADD CONSTRAINT dockets_pkey PRIMARY KEY (id);


--
-- Name: events events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);


--
-- Name: fetches fetches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fetches
    ADD CONSTRAINT fetches_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: settings settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.settings
    ADD CONSTRAINT settings_pkey PRIMARY KEY (id);


--
-- Name: index_claims_on_fr_document_number; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_claims_on_fr_document_number ON public.claims USING btree (fr_document_number) WHERE (fr_document_number IS NOT NULL);


--
-- Name: index_claims_on_rg_docket_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_claims_on_rg_docket_id ON public.claims USING btree (rg_docket_id);


--
-- Name: index_claims_on_source_and_source_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_claims_on_source_and_source_id ON public.claims USING btree (source, source_id);


--
-- Name: index_docket_claims_on_claim_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_docket_claims_on_claim_id ON public.docket_claims USING btree (claim_id);


--
-- Name: index_docket_claims_on_docket_id_and_claim_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_docket_claims_on_docket_id_and_claim_id ON public.docket_claims USING btree (docket_id, claim_id);


--
-- Name: index_dockets_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_dockets_on_key ON public.dockets USING btree (key);


--
-- Name: index_dockets_on_status_and_plan_closes_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_dockets_on_status_and_plan_closes_at ON public.dockets USING btree (status, plan_closes_at);


--
-- Name: index_events_on_docket_id_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_events_on_docket_id_and_id ON public.events USING btree (docket_id, id);


--
-- Name: index_fetches_on_replayed_from_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_fetches_on_replayed_from_id ON public.fetches USING btree (replayed_from_id);


--
-- Name: index_fetches_on_source_and_request_key_and_fetched_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_fetches_on_source_and_request_key_and_fetched_at ON public.fetches USING btree (source, request_key, fetched_at DESC) WHERE (body_sha256 IS NOT NULL);


--
-- Name: events events_append_only; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER events_append_only BEFORE DELETE OR UPDATE ON public.events FOR EACH ROW EXECUTE FUNCTION public.events_append_only();


--
-- Name: fetches fetches_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fetches_guard BEFORE DELETE OR UPDATE ON public.fetches FOR EACH ROW EXECUTE FUNCTION public.fetches_guard();


--
-- Name: dockets fk_rails_571ad030a3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dockets
    ADD CONSTRAINT fk_rails_571ad030a3 FOREIGN KEY (plan_claim_id) REFERENCES public.claims(id) ON DELETE RESTRICT;


--
-- Name: dockets fk_rails_6262aec357; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dockets
    ADD CONSTRAINT fk_rails_6262aec357 FOREIGN KEY (retired_into_id) REFERENCES public.dockets(id) ON DELETE RESTRICT;


--
-- Name: events fk_rails_7c11829708; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events
    ADD CONSTRAINT fk_rails_7c11829708 FOREIGN KEY (docket_id) REFERENCES public.dockets(id) ON DELETE RESTRICT;


--
-- Name: docket_claims fk_rails_dceec51699; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.docket_claims
    ADD CONSTRAINT fk_rails_dceec51699 FOREIGN KEY (docket_id) REFERENCES public.dockets(id) ON DELETE RESTRICT;


--
-- Name: claims fk_rails_f24ab59183; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT fk_rails_f24ab59183 FOREIGN KEY (fetch_id) REFERENCES public.fetches(id);


--
-- Name: fetches fk_rails_f9f90873e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fetches
    ADD CONSTRAINT fk_rails_f9f90873e3 FOREIGN KEY (replayed_from_id) REFERENCES public.fetches(id);


--
-- Name: docket_claims fk_rails_fe967c2894; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.docket_claims
    ADD CONSTRAINT fk_rails_fe967c2894 FOREIGN KEY (claim_id) REFERENCES public.claims(id) ON DELETE RESTRICT;


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261128214451'),
('20261128214450'),
('20261128214448'),
('20261128214446'),
('20261128213746'),
('20261128212434');

