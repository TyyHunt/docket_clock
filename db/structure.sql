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
-- Name: fetches id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fetches ALTER COLUMN id SET DEFAULT nextval('public.fetches_id_seq'::regclass);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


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
-- Name: index_fetches_on_replayed_from_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_fetches_on_replayed_from_id ON public.fetches USING btree (replayed_from_id);


--
-- Name: index_fetches_on_source_and_request_key_and_fetched_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_fetches_on_source_and_request_key_and_fetched_at ON public.fetches USING btree (source, request_key, fetched_at DESC) WHERE (body_sha256 IS NOT NULL);


--
-- Name: fetches fetches_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER fetches_guard BEFORE DELETE OR UPDATE ON public.fetches FOR EACH ROW EXECUTE FUNCTION public.fetches_guard();


--
-- Name: fetches fk_rails_f9f90873e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fetches
    ADD CONSTRAINT fk_rails_f9f90873e3 FOREIGN KEY (replayed_from_id) REFERENCES public.fetches(id);


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261128212434');

