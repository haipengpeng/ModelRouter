--
-- PostgreSQL database cluster dump
--

\restrict 1iDMaflYWl9Hp0vQuVpDWhApRkvtjJRVR9YEvhb0hi4puRdcr41gP5Riq0xSBPt

SET default_transaction_read_only = off;

SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;

--
-- Roles
--

CREATE ROLE modelrouter;
ALTER ROLE modelrouter WITH SUPERUSER INHERIT CREATEROLE CREATEDB LOGIN REPLICATION BYPASSRLS PASSWORD 'SCRAM-SHA-256$4096:HgpEq73fsFJnxAqF1MDWjg==$MJedELGxt6dPN9iSwOpBOF3/uKiPO7F39ZG8sxjX9h4=:zdA00dMuOh1bJprtbI/xrF4hwUo6Y8HNC76g0nAPmos=';

--
-- User Configurations
--








\unrestrict 1iDMaflYWl9Hp0vQuVpDWhApRkvtjJRVR9YEvhb0hi4puRdcr41gP5Riq0xSBPt

--
-- Databases
--

--
-- Database "template1" dump
--

\connect template1

--
-- PostgreSQL database dump
--

\restrict N6ihkixVR3KHUzXWDBwSpEV055ShrwnZcH9aQCPOm42UDJDaWw5WfvUMOud4xqy

-- Dumped from database version 18.4
-- Dumped by pg_dump version 18.4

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
-- PostgreSQL database dump complete
--

\unrestrict N6ihkixVR3KHUzXWDBwSpEV055ShrwnZcH9aQCPOm42UDJDaWw5WfvUMOud4xqy

--
-- Database "modelrouter" dump
--

--
-- PostgreSQL database dump
--

\restrict LJpGBc62anJV5fwYfwIWboTg1OIRWeo9K7cQbMSXSlZ3MPTx2S7Bcwe4KGKG6Ty

-- Dumped from database version 18.4
-- Dumped by pg_dump version 18.4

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
-- Name: modelrouter; Type: DATABASE; Schema: -; Owner: modelrouter
--

CREATE DATABASE modelrouter WITH TEMPLATE = template0 ENCODING = 'UTF8' LOCALE_PROVIDER = libc LOCALE = 'en_US.utf8';


ALTER DATABASE modelrouter OWNER TO modelrouter;

\unrestrict LJpGBc62anJV5fwYfwIWboTg1OIRWeo9K7cQbMSXSlZ3MPTx2S7Bcwe4KGKG6Ty
\connect modelrouter
\restrict LJpGBc62anJV5fwYfwIWboTg1OIRWeo9K7cQbMSXSlZ3MPTx2S7Bcwe4KGKG6Ty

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
-- Name: modelrouter_reject_budget_event_mutation(); Type: FUNCTION; Schema: public; Owner: modelrouter
--

CREATE FUNCTION public.modelrouter_reject_budget_event_mutation() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE EXCEPTION 'modelrouter_budget_events is append-only';
END;
$$;


ALTER FUNCTION public.modelrouter_reject_budget_event_mutation() OWNER TO modelrouter;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: _sqlx_migrations; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public._sqlx_migrations (
    version bigint NOT NULL,
    description text NOT NULL,
    installed_on timestamp with time zone DEFAULT now() NOT NULL,
    success boolean NOT NULL,
    checksum bytea NOT NULL,
    execution_time bigint NOT NULL
);


ALTER TABLE public._sqlx_migrations OWNER TO modelrouter;

--
-- Name: modelrouter_audit_events; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_audit_events (
    event_id text NOT NULL,
    occurred_at timestamp with time zone DEFAULT now() NOT NULL,
    activity_type text NOT NULL,
    actor_id text NOT NULL,
    actor_name text NOT NULL,
    target text NOT NULL,
    message text NOT NULL,
    severity text NOT NULL,
    CONSTRAINT modelrouter_audit_events_severity_check CHECK ((severity = ANY (ARRAY['info'::text, 'warning'::text, 'error'::text]))),
    CONSTRAINT modelrouter_audit_events_text_check CHECK ((((length(activity_type) >= 1) AND (length(activity_type) <= 80)) AND ((length(actor_id) >= 1) AND (length(actor_id) <= 160)) AND ((length(actor_name) >= 1) AND (length(actor_name) <= 160)) AND ((length(target) >= 1) AND (length(target) <= 500)) AND ((length(message) >= 1) AND (length(message) <= 1000))))
);


ALTER TABLE public.modelrouter_audit_events OWNER TO modelrouter;

--
-- Name: modelrouter_budget_accounts; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_budget_accounts (
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    currency character(3) DEFAULT 'USD'::bpchar NOT NULL,
    limit_microunits bigint,
    reserved_microunits bigint DEFAULT 0 NOT NULL,
    settled_microunits bigint DEFAULT 0 NOT NULL,
    version bigint DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT modelrouter_budget_accounts_amounts_check CHECK ((((limit_microunits IS NULL) OR (limit_microunits >= 0)) AND (reserved_microunits >= 0) AND (settled_microunits >= 0) AND (version >= 0)))
);


ALTER TABLE public.modelrouter_budget_accounts OWNER TO modelrouter;

--
-- Name: modelrouter_budget_events; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_budget_events (
    event_id text NOT NULL,
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    currency character(3) DEFAULT 'USD'::bpchar NOT NULL,
    reservation_id text,
    request_ledger_id text,
    attempt_id text,
    event_type text NOT NULL,
    reserved_delta_microunits bigint DEFAULT 0 NOT NULL,
    settled_delta_microunits bigint DEFAULT 0 NOT NULL,
    evidence_source text NOT NULL,
    billing_mode text,
    reason text,
    actor_id text,
    input_tokens bigint DEFAULT 0 NOT NULL,
    output_tokens bigint DEFAULT 0 NOT NULL,
    cache_write_tokens bigint DEFAULT 0 NOT NULL,
    cache_read_tokens bigint DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT modelrouter_budget_events_type_check CHECK ((event_type = ANY (ARRAY['reservation_created'::text, 'settled'::text, 'released'::text, 'adjustment'::text]))),
    CONSTRAINT modelrouter_budget_events_usage_check CHECK (((input_tokens >= 0) AND (output_tokens >= 0) AND (cache_write_tokens >= 0) AND (cache_read_tokens >= 0)))
);


ALTER TABLE public.modelrouter_budget_events OWNER TO modelrouter;

--
-- Name: modelrouter_budget_reservations; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_budget_reservations (
    reservation_id text NOT NULL,
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    currency character(3) DEFAULT 'USD'::bpchar NOT NULL,
    request_ledger_id text NOT NULL,
    attempt_id text NOT NULL,
    reserved_microunits bigint NOT NULL,
    settled_microunits bigint DEFAULT 0 NOT NULL,
    state text DEFAULT 'reserved'::text NOT NULL,
    evidence_source text,
    billing_mode text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    terminal_at timestamp with time zone,
    CONSTRAINT modelrouter_budget_reservations_amounts_check CHECK (((reserved_microunits >= 0) AND (settled_microunits >= 0))),
    CONSTRAINT modelrouter_budget_reservations_state_check CHECK ((state = ANY (ARRAY['reserved'::text, 'settled'::text, 'released'::text])))
);


ALTER TABLE public.modelrouter_budget_reservations OWNER TO modelrouter;

--
-- Name: modelrouter_environments; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_environments (
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    display_name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.modelrouter_environments OWNER TO modelrouter;

--
-- Name: modelrouter_gateway_requests; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_gateway_requests (
    ledger_id text NOT NULL,
    request_id text NOT NULL,
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    principal_id text NOT NULL,
    client_protocol text NOT NULL,
    requested_model text NOT NULL,
    stream boolean NOT NULL,
    state text DEFAULT 'started'::text NOT NULL,
    status_code integer,
    terminal_reason text,
    error_message text,
    input_tokens bigint DEFAULT 0 NOT NULL,
    output_tokens bigint DEFAULT 0 NOT NULL,
    cache_write_tokens bigint DEFAULT 0 NOT NULL,
    cache_read_tokens bigint DEFAULT 0 NOT NULL,
    cost_amount_microunits bigint DEFAULT 0 NOT NULL,
    currency character(3) DEFAULT 'USD'::bpchar NOT NULL,
    billing_mode text,
    chargeable boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    completed_at timestamp with time zone,
    idempotency_key_hash text,
    request_fingerprint text DEFAULT repeat('0'::text, 64) NOT NULL,
    lease_owner text DEFAULT 'migration'::text NOT NULL,
    lease_expires_at timestamp with time zone DEFAULT now() NOT NULL,
    username text NOT NULL,
    api_key_id text,
    api_key_name text,
    api_key_group text,
    team_id text,
    team_name text,
    client_ip inet,
    request_path text NOT NULL,
    traffic_class text NOT NULL,
    tool_use_requested boolean NOT NULL,
    provider_id text,
    resolved_model text,
    provider_protocol text,
    last_attempt_id text,
    model_pricing jsonb,
    latency_ms bigint DEFAULT 0 NOT NULL,
    first_byte_latency_ms bigint,
    tool_outcome text DEFAULT 'not_requested'::text NOT NULL,
    tool_repair_attempted boolean DEFAULT false NOT NULL,
    tool_repair_recovered boolean DEFAULT false NOT NULL,
    retry_count integer DEFAULT 0 NOT NULL,
    fallback_from_provider text,
    CONSTRAINT modelrouter_gateway_requests_fingerprint_check CHECK ((length(request_fingerprint) = 64)),
    CONSTRAINT modelrouter_gateway_requests_idempotency_hash_check CHECK (((idempotency_key_hash IS NULL) OR (length(idempotency_key_hash) = 64))),
    CONSTRAINT modelrouter_gateway_requests_latency_check CHECK (((latency_ms >= 0) AND ((first_byte_latency_ms IS NULL) OR (first_byte_latency_ms >= 0)) AND (retry_count >= 0))),
    CONSTRAINT modelrouter_gateway_requests_lease_owner_check CHECK (((length(lease_owner) >= 1) AND (length(lease_owner) <= 128))),
    CONSTRAINT modelrouter_gateway_requests_path_check CHECK ((request_path = ANY (ARRAY['/v1/messages'::text, '/v1/chat/completions'::text]))),
    CONSTRAINT modelrouter_gateway_requests_provider_snapshot_check CHECK ((((provider_id IS NULL) AND (resolved_model IS NULL) AND (provider_protocol IS NULL) AND (last_attempt_id IS NULL)) OR ((provider_id IS NOT NULL) AND (resolved_model IS NOT NULL) AND (provider_protocol IS NOT NULL) AND (last_attempt_id IS NOT NULL)))),
    CONSTRAINT modelrouter_gateway_requests_state_check CHECK ((state = ANY (ARRAY['started'::text, 'completed'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT modelrouter_gateway_requests_status_code_check CHECK (((status_code IS NULL) OR ((status_code >= 100) AND (status_code <= 599)))),
    CONSTRAINT modelrouter_gateway_requests_tool_outcome_check CHECK ((tool_outcome = ANY (ARRAY['not_requested'::text, 'continuation_tool_called'::text, 'tool_called'::text, 'final_answer'::text, 'answered_without_tool'::text, 'completed_unobserved'::text, 'client_cancelled'::text, 'timeout'::text, 'protocol_error'::text, 'upstream_or_delivery_error'::text]))),
    CONSTRAINT modelrouter_gateway_requests_traffic_class_check CHECK ((traffic_class = ANY (ARRAY['business'::text, 'synthetic'::text, 'diagnostic'::text]))),
    CONSTRAINT modelrouter_gateway_requests_usage_check CHECK (((input_tokens >= 0) AND (output_tokens >= 0) AND (cache_write_tokens >= 0) AND (cache_read_tokens >= 0) AND (cost_amount_microunits >= 0)))
);


ALTER TABLE public.modelrouter_gateway_requests OWNER TO modelrouter;

--
-- Name: modelrouter_organizations; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_organizations (
    organization_id text NOT NULL,
    display_name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.modelrouter_organizations OWNER TO modelrouter;

--
-- Name: modelrouter_projects; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_projects (
    organization_id text NOT NULL,
    project_id text NOT NULL,
    display_name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.modelrouter_projects OWNER TO modelrouter;

--
-- Name: modelrouter_provider_attempts; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_provider_attempts (
    attempt_id text NOT NULL,
    request_ledger_id text NOT NULL,
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    provider_id text NOT NULL,
    resolved_model text NOT NULL,
    provider_protocol text NOT NULL,
    state text DEFAULT 'started'::text NOT NULL,
    status_code integer,
    terminal_reason text,
    error_message text,
    input_tokens bigint DEFAULT 0 NOT NULL,
    output_tokens bigint DEFAULT 0 NOT NULL,
    cache_write_tokens bigint DEFAULT 0 NOT NULL,
    cache_read_tokens bigint DEFAULT 0 NOT NULL,
    cost_amount_microunits bigint DEFAULT 0 NOT NULL,
    currency character(3) DEFAULT 'USD'::bpchar NOT NULL,
    billing_mode text,
    chargeable boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    completed_at timestamp with time zone,
    lease_owner text DEFAULT 'migration'::text NOT NULL,
    lease_expires_at timestamp with time zone DEFAULT now() NOT NULL,
    latency_ms bigint DEFAULT 0 NOT NULL,
    first_byte_latency_ms bigint,
    tool_outcome text DEFAULT 'not_requested'::text NOT NULL,
    tool_repair_attempted boolean DEFAULT false NOT NULL,
    tool_repair_recovered boolean DEFAULT false NOT NULL,
    retry_count integer DEFAULT 0 NOT NULL,
    fallback_from_provider text,
    CONSTRAINT modelrouter_provider_attempts_latency_check CHECK (((latency_ms >= 0) AND ((first_byte_latency_ms IS NULL) OR (first_byte_latency_ms >= 0)) AND (retry_count >= 0))),
    CONSTRAINT modelrouter_provider_attempts_lease_owner_check CHECK (((length(lease_owner) >= 1) AND (length(lease_owner) <= 128))),
    CONSTRAINT modelrouter_provider_attempts_state_check CHECK ((state = ANY (ARRAY['started'::text, 'completed'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT modelrouter_provider_attempts_status_code_check CHECK (((status_code IS NULL) OR ((status_code >= 100) AND (status_code <= 599)))),
    CONSTRAINT modelrouter_provider_attempts_tool_outcome_check CHECK ((tool_outcome = ANY (ARRAY['not_requested'::text, 'continuation_tool_called'::text, 'tool_called'::text, 'final_answer'::text, 'answered_without_tool'::text, 'completed_unobserved'::text, 'client_cancelled'::text, 'timeout'::text, 'protocol_error'::text, 'upstream_or_delivery_error'::text]))),
    CONSTRAINT modelrouter_provider_attempts_usage_check CHECK (((input_tokens >= 0) AND (output_tokens >= 0) AND (cache_write_tokens >= 0) AND (cache_read_tokens >= 0) AND (cost_amount_microunits >= 0)))
);


ALTER TABLE public.modelrouter_provider_attempts OWNER TO modelrouter;

--
-- Name: modelrouter_routing_decisions; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_routing_decisions (
    decision_id text NOT NULL,
    request_ledger_id text NOT NULL,
    organization_id text NOT NULL,
    project_id text NOT NULL,
    environment_id text NOT NULL,
    route_group_id text,
    routing_profile text NOT NULL,
    routing_mode text NOT NULL,
    policy_version text NOT NULL,
    selected_provider_id text NOT NULL,
    selected_model text NOT NULL,
    recommended_provider_id text NOT NULL,
    recommended_model text NOT NULL,
    candidate_count integer NOT NULL,
    selected_score double precision NOT NULL,
    recommended_score double precision NOT NULL,
    reason_codes text[] DEFAULT '{}'::text[] NOT NULL,
    session_affinity boolean DEFAULT false NOT NULL,
    shadow_disagreement boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT modelrouter_routing_decisions_bounds_check CHECK ((((candidate_count >= 1) AND (candidate_count <= 256)) AND ((selected_score >= (0)::double precision) AND (selected_score <= (2)::double precision)) AND ((recommended_score >= (0)::double precision) AND (recommended_score <= (2)::double precision)) AND ((length(decision_id) >= 1) AND (length(decision_id) <= 80)) AND ((length(policy_version) >= 1) AND (length(policy_version) <= 64)) AND ((route_group_id IS NULL) OR ((length(route_group_id) >= 1) AND (length(route_group_id) <= 80))) AND ((length(selected_provider_id) >= 1) AND (length(selected_provider_id) <= 80)) AND ((length(selected_model) >= 1) AND (length(selected_model) <= 240)) AND ((length(recommended_provider_id) >= 1) AND (length(recommended_provider_id) <= 80)) AND ((length(recommended_model) >= 1) AND (length(recommended_model) <= 240)) AND (cardinality(reason_codes) <= 16))),
    CONSTRAINT modelrouter_routing_decisions_mode_check CHECK ((routing_mode = ANY (ARRAY['static'::text, 'off_static'::text, 'shadow'::text, 'canary_control'::text, 'active'::text]))),
    CONSTRAINT modelrouter_routing_decisions_profile_check CHECK ((routing_profile = ANY (ARRAY['explicit'::text, 'quality'::text, 'balanced'::text, 'economy'::text, 'latency'::text])))
);


ALTER TABLE public.modelrouter_routing_decisions OWNER TO modelrouter;

--
-- Name: modelrouter_routing_feedback; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_routing_feedback (
    feedback_id text NOT NULL,
    decision_id text NOT NULL,
    source text NOT NULL,
    outcome text NOT NULL,
    score smallint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT modelrouter_routing_feedback_bounds_check CHECK ((((length(feedback_id) >= 1) AND (length(feedback_id) <= 80)) AND ((length(decision_id) >= 1) AND (length(decision_id) <= 80)))),
    CONSTRAINT modelrouter_routing_feedback_outcome_check CHECK ((outcome = ANY (ARRAY['accepted'::text, 'rejected'::text, 'correct'::text, 'incorrect'::text, 'partial'::text]))),
    CONSTRAINT modelrouter_routing_feedback_score_check CHECK (((score IS NULL) OR ((score >= 0) AND (score <= 100)))),
    CONSTRAINT modelrouter_routing_feedback_source_check CHECK ((source = ANY (ARRAY['user'::text, 'application'::text, 'evaluation'::text])))
);


ALTER TABLE public.modelrouter_routing_feedback OWNER TO modelrouter;

--
-- Name: modelrouter_state; Type: TABLE; Schema: public; Owner: modelrouter
--

CREATE TABLE public.modelrouter_state (
    namespace text NOT NULL,
    document jsonb NOT NULL,
    revision bigint DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT modelrouter_state_revision_nonnegative CHECK ((revision >= 0))
);


ALTER TABLE public.modelrouter_state OWNER TO modelrouter;

--
-- Data for Name: _sqlx_migrations; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public._sqlx_migrations (version, description, installed_on, success, checksum, execution_time) FROM stdin;
1	enterprise foundation	2026-08-14 06:07:21.475714+00	t	\\x2535394b62bcd28cdb7a8df9cb79ae5d1db88d1165ecf26d90cb960d4427be4bc0233634acd0209dc0c2843c2ffdc4d1	13319833
2	idempotency and leases	2026-08-14 06:07:21.489693+00	t	\\xf7b3f9e42ff43b283ddc9cdfcf89410dd59d8937c03d94bb86151d36617435a54ef4365bda6e8f62ea51705260c0f6a7	4092334
3	transactional budgets	2026-08-14 06:07:21.493962+00	t	\\x643f00fa008064e07974cb34b5d7c6672d53cab59199bc5268ffd9e294b7f8088411a1339330e9d944e0ea3f222e5d03	10513542
4	redact historical error details	2026-08-14 06:07:21.504681+00	t	\\x1135cfa08e768f8aded9ac14219fd323bf306fda685d605e3ef0fbf6bc5dfdd9fdff1811f5aae52130ee614591c27b1e	2325833
5	current operational schema	2026-08-14 06:07:21.507177+00	t	\\xdc10e171aa0933c7d9dd7a595876bd850aebcb164e50c65e2bf99e5eb0b7eeab34af521b8ce11764ccf442c765e088a8	11876625
6	operational query indexes	2026-08-14 06:07:21.520378+00	t	\\x4a48c8ec54f772e69777da9e2cd398d6100004cd392c044f7f63044b91cf524c474d09e457fee3a65aa319e16037713f	962750
7	smart routing decisions	2026-08-14 06:07:21.521509+00	t	\\xf4540f9db6a551ce2b52af2aad83873cc175c3363751353b01c22153ac39e052ccc1b6fe2f1fbaa38226592104a8df7a	5090750
8	state document revisions	2026-08-14 06:07:21.526772+00	t	\\x2be8be090e89ab6df157585a3aa2c9503c753a61cbdbb50078eaef5e8825dfed601ec0fe93fa204e848b15cff874db13	1791500
\.


--
-- Data for Name: modelrouter_audit_events; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_audit_events (event_id, occurred_at, activity_type, actor_id, actor_name, target, message, severity) FROM stdin;
aev_16936ca0da8143ef9c3bbc26936a8ccf	2026-08-14 06:08:19.94039+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_b9cbac7fd24b493eae589cd7997b2b7c	2026-08-14 07:30:24.365475+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_f9399f93b58f46c8b8d4ec0052673367	2026-08-16 09:59:50.164943+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_22b856c404514144941f41675d6b408e	2026-12-01 02:34:17.219858+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_931b402895ef46178be6e5c90dca1a3d	2026-12-01 05:58:02.356104+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_8f3c635c704a4a1b8c4c354d194a0fb7	2026-12-01 07:00:32.675113+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_19ef71ec893c4367943a708ca6e9ed18	2026-12-01 07:01:04.549101+00	provider_balance_check	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	provider:deepseek	查询供应商 deepseek 线上余额	info
aev_6a28beb11ef140af97dffe2444e962a1	2026-12-01 07:23:27.730785+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_d85cd6a57e2047dd8d96ca8f71263918	2026-12-01 07:23:38.194069+00	provider_balance_check	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	provider:deepseek	查询供应商 deepseek 线上余额	info
aev_f6bb86b8acde4cb0ad100b4fb872dc35	2026-12-01 07:24:18.752855+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_94edd92ebb824ca2b4276aa219e8cbc7	2026-12-01 07:49:43.692864+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_c70811fd430f49ffb19d187c3846c2e9	2026-12-01 07:50:06.621907+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	provider:ollama	发现供应商 ollama 模型: discovered 11 model(s)	info
aev_428939c98bd04cddb8b30956e4612306	2026-12-01 07:50:42.612404+00	provider_balance_check	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	provider:deepseek	查询供应商 deepseek 线上余额	info
aev_478691c96d9045448e9057ea4ad17c0a	2026-12-01 07:57:15.301055+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
aev_b3c48dd9e88b47e9b34b8ff36c5da6cf	2026-12-01 08:00:51.858975+00	config_change	usr_7b4a85e0afce4b71ad47038d98c7fd77	admin	user:usr_7b4a85e0afce4b71ad47038d98c7fd77	管理员 admin 登录控制台	info
\.


--
-- Data for Name: modelrouter_budget_accounts; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_budget_accounts (organization_id, project_id, environment_id, currency, limit_microunits, reserved_microunits, settled_microunits, version, created_at, updated_at) FROM stdin;
org_local	prj_default	env_default	USD	\N	0	0	0	2026-08-14 06:07:21.493962+00	2026-08-14 06:07:21.493962+00
\.


--
-- Data for Name: modelrouter_budget_events; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_budget_events (event_id, organization_id, project_id, environment_id, currency, reservation_id, request_ledger_id, attempt_id, event_type, reserved_delta_microunits, settled_delta_microunits, evidence_source, billing_mode, reason, actor_id, input_tokens, output_tokens, cache_write_tokens, cache_read_tokens, created_at) FROM stdin;
\.


--
-- Data for Name: modelrouter_budget_reservations; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_budget_reservations (reservation_id, organization_id, project_id, environment_id, currency, request_ledger_id, attempt_id, reserved_microunits, settled_microunits, state, evidence_source, billing_mode, created_at, updated_at, terminal_at) FROM stdin;
\.


--
-- Data for Name: modelrouter_environments; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_environments (organization_id, project_id, environment_id, display_name, created_at, updated_at) FROM stdin;
org_local	prj_default	env_default	Default environment	2026-08-14 06:07:21.475714+00	2026-08-14 06:07:21.475714+00
\.


--
-- Data for Name: modelrouter_gateway_requests; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_gateway_requests (ledger_id, request_id, organization_id, project_id, environment_id, principal_id, client_protocol, requested_model, stream, state, status_code, terminal_reason, error_message, input_tokens, output_tokens, cache_write_tokens, cache_read_tokens, cost_amount_microunits, currency, billing_mode, chargeable, created_at, updated_at, completed_at, idempotency_key_hash, request_fingerprint, lease_owner, lease_expires_at, username, api_key_id, api_key_name, api_key_group, team_id, team_name, client_ip, request_path, traffic_class, tool_use_requested, provider_id, resolved_model, provider_protocol, last_attempt_id, model_pricing, latency_ms, first_byte_latency_ms, tool_outcome, tool_repair_attempted, tool_repair_recovered, retry_count, fallback_from_provider) FROM stdin;
\.


--
-- Data for Name: modelrouter_organizations; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_organizations (organization_id, display_name, created_at, updated_at) FROM stdin;
org_local	Local organization	2026-08-14 06:07:21.475714+00	2026-08-14 06:07:21.475714+00
\.


--
-- Data for Name: modelrouter_projects; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_projects (organization_id, project_id, display_name, created_at, updated_at) FROM stdin;
org_local	prj_default	Default project	2026-08-14 06:07:21.475714+00	2026-08-14 06:07:21.475714+00
\.


--
-- Data for Name: modelrouter_provider_attempts; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_provider_attempts (attempt_id, request_ledger_id, organization_id, project_id, environment_id, provider_id, resolved_model, provider_protocol, state, status_code, terminal_reason, error_message, input_tokens, output_tokens, cache_write_tokens, cache_read_tokens, cost_amount_microunits, currency, billing_mode, chargeable, created_at, updated_at, completed_at, lease_owner, lease_expires_at, latency_ms, first_byte_latency_ms, tool_outcome, tool_repair_attempted, tool_repair_recovered, retry_count, fallback_from_provider) FROM stdin;
\.


--
-- Data for Name: modelrouter_routing_decisions; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_routing_decisions (decision_id, request_ledger_id, organization_id, project_id, environment_id, route_group_id, routing_profile, routing_mode, policy_version, selected_provider_id, selected_model, recommended_provider_id, recommended_model, candidate_count, selected_score, recommended_score, reason_codes, session_affinity, shadow_disagreement, created_at) FROM stdin;
\.


--
-- Data for Name: modelrouter_routing_feedback; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_routing_feedback (feedback_id, decision_id, source, outcome, score, created_at) FROM stdin;
\.


--
-- Data for Name: modelrouter_state; Type: TABLE DATA; Schema: public; Owner: modelrouter
--

COPY public.modelrouter_state (namespace, document, revision, updated_at) FROM stdin;
control	{"teams": [], "quotas": [], "apiKeys": [], "routeConfig": {"aliases": {}, "providerOrder": null, "deletedAliases": [], "defaultProvider": null}, "providerTests": [{"message": "discovered 11 model(s)", "success": true, "providerId": "ollama", "testedAtMs": 1796111406611, "discoveredModels": ["qw232b:hp", "tran_llm_32:hp", "prof_HY:hp", "trans_HY_fast:hp", "pure_HY:hp", "hp-trans-llama32:latest", "llama3.2:3b", "hf.co/ggml-org/Qwen3.8-27B-GGUF:BF16", "qwen3.8:27b", "my-tran-expert:latest", "llama3.2:latest"]}], "providerHealth": [], "deletedProviders": [], "disabledProviders": [], "providerOverrides": [], "providerCredentials": [], "providerModelOverrides": [], "providerCredentialHealth": [], "activeProviderCredentials": {}, "providerCredentialPoolModes": {}}	5	2026-12-01 07:55:42.993448+00
auth	{"users": [{"id": "usr_7b4a85e0afce4b71ad47038d98c7fd77", "role": "admin", "email": "admin@modelrouter.local", "status": "active", "username": "admin", "created_at_ms": 1786687641542, "password_hash": "$argon2id$v=19$m=19456,t=2,p=1$PloX7xzmTxOsQeVXPNweyA$tqk410hLuUh9oRg7klvgDyPHoEisiv02BTzsb+Sd5pM", "updated_at_ms": 1796112051565, "last_login_at_ms": 1796112051565, "federated_identities": []}]}	12	2026-12-01 08:00:51.854952+00
\.


--
-- Name: _sqlx_migrations _sqlx_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public._sqlx_migrations
    ADD CONSTRAINT _sqlx_migrations_pkey PRIMARY KEY (version);


--
-- Name: modelrouter_audit_events modelrouter_audit_events_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_audit_events
    ADD CONSTRAINT modelrouter_audit_events_pkey PRIMARY KEY (event_id);


--
-- Name: modelrouter_budget_accounts modelrouter_budget_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_accounts
    ADD CONSTRAINT modelrouter_budget_accounts_pkey PRIMARY KEY (organization_id, project_id, environment_id, currency);


--
-- Name: modelrouter_budget_events modelrouter_budget_events_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_events
    ADD CONSTRAINT modelrouter_budget_events_pkey PRIMARY KEY (event_id);


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservations_attempt_unique; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservations_attempt_unique UNIQUE (organization_id, project_id, environment_id, attempt_id);


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservations_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservations_pkey PRIMARY KEY (reservation_id);


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservations_tenant_id_unique; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservations_tenant_id_unique UNIQUE (organization_id, project_id, environment_id, reservation_id);


--
-- Name: modelrouter_environments modelrouter_environments_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_environments
    ADD CONSTRAINT modelrouter_environments_pkey PRIMARY KEY (organization_id, project_id, environment_id);


--
-- Name: modelrouter_gateway_requests modelrouter_gateway_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_gateway_requests
    ADD CONSTRAINT modelrouter_gateway_requests_pkey PRIMARY KEY (ledger_id);


--
-- Name: modelrouter_gateway_requests modelrouter_gateway_requests_tenant_ledger_unique; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_gateway_requests
    ADD CONSTRAINT modelrouter_gateway_requests_tenant_ledger_unique UNIQUE (organization_id, project_id, environment_id, ledger_id);


--
-- Name: modelrouter_organizations modelrouter_organizations_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_organizations
    ADD CONSTRAINT modelrouter_organizations_pkey PRIMARY KEY (organization_id);


--
-- Name: modelrouter_projects modelrouter_projects_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_projects
    ADD CONSTRAINT modelrouter_projects_pkey PRIMARY KEY (organization_id, project_id);


--
-- Name: modelrouter_provider_attempts modelrouter_provider_attempts_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_provider_attempts
    ADD CONSTRAINT modelrouter_provider_attempts_pkey PRIMARY KEY (attempt_id);


--
-- Name: modelrouter_provider_attempts modelrouter_provider_attempts_tenant_attempt_unique; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_provider_attempts
    ADD CONSTRAINT modelrouter_provider_attempts_tenant_attempt_unique UNIQUE (organization_id, project_id, environment_id, attempt_id);


--
-- Name: modelrouter_routing_decisions modelrouter_routing_decisions_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_routing_decisions
    ADD CONSTRAINT modelrouter_routing_decisions_pkey PRIMARY KEY (decision_id);


--
-- Name: modelrouter_routing_decisions modelrouter_routing_decisions_request_ledger_id_key; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_routing_decisions
    ADD CONSTRAINT modelrouter_routing_decisions_request_ledger_id_key UNIQUE (request_ledger_id);


--
-- Name: modelrouter_routing_feedback modelrouter_routing_feedback_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_routing_feedback
    ADD CONSTRAINT modelrouter_routing_feedback_pkey PRIMARY KEY (feedback_id);


--
-- Name: modelrouter_state modelrouter_state_pkey; Type: CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_state
    ADD CONSTRAINT modelrouter_state_pkey PRIMARY KEY (namespace);


--
-- Name: modelrouter_audit_events_occurred_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_audit_events_occurred_idx ON public.modelrouter_audit_events USING btree (occurred_at DESC, event_id DESC);


--
-- Name: modelrouter_budget_events_attempt_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_budget_events_attempt_idx ON public.modelrouter_budget_events USING btree (attempt_id, created_at) WHERE (attempt_id IS NOT NULL);


--
-- Name: modelrouter_budget_events_tenant_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_budget_events_tenant_created_idx ON public.modelrouter_budget_events USING btree (organization_id, project_id, environment_id, created_at DESC);


--
-- Name: modelrouter_budget_reservations_open_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_budget_reservations_open_idx ON public.modelrouter_budget_reservations USING btree (organization_id, project_id, environment_id, created_at) WHERE (state = 'reserved'::text);


--
-- Name: modelrouter_gateway_requests_api_key_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_api_key_created_idx ON public.modelrouter_gateway_requests USING btree (api_key_id, created_at DESC) WHERE (api_key_id IS NOT NULL);


--
-- Name: modelrouter_gateway_requests_correlation_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_correlation_idx ON public.modelrouter_gateway_requests USING btree (organization_id, project_id, environment_id, request_id);


--
-- Name: modelrouter_gateway_requests_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_created_idx ON public.modelrouter_gateway_requests USING btree (created_at DESC, ledger_id DESC) WHERE (state <> 'started'::text);


--
-- Name: modelrouter_gateway_requests_expired_lease_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_expired_lease_idx ON public.modelrouter_gateway_requests USING btree (lease_expires_at) WHERE (state = 'started'::text);


--
-- Name: modelrouter_gateway_requests_idempotency_unique_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE UNIQUE INDEX modelrouter_gateway_requests_idempotency_unique_idx ON public.modelrouter_gateway_requests USING btree (organization_id, project_id, environment_id, idempotency_key_hash) WHERE (idempotency_key_hash IS NOT NULL);


--
-- Name: modelrouter_gateway_requests_incomplete_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_incomplete_idx ON public.modelrouter_gateway_requests USING btree (updated_at) WHERE (state = 'started'::text);


--
-- Name: modelrouter_gateway_requests_operational_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_operational_created_idx ON public.modelrouter_gateway_requests USING btree (traffic_class, created_at DESC, ledger_id DESC);


--
-- Name: modelrouter_gateway_requests_principal_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_principal_created_idx ON public.modelrouter_gateway_requests USING btree (principal_id, created_at DESC);


--
-- Name: modelrouter_gateway_requests_provider_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_provider_created_idx ON public.modelrouter_gateway_requests USING btree (provider_id, created_at DESC) WHERE (provider_id IS NOT NULL);


--
-- Name: modelrouter_gateway_requests_status_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_status_created_idx ON public.modelrouter_gateway_requests USING btree (state, created_at DESC, ledger_id DESC) WHERE (state <> 'started'::text);


--
-- Name: modelrouter_gateway_requests_team_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_team_created_idx ON public.modelrouter_gateway_requests USING btree (team_id, created_at DESC) WHERE (team_id IS NOT NULL);


--
-- Name: modelrouter_gateway_requests_tenant_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_gateway_requests_tenant_created_idx ON public.modelrouter_gateway_requests USING btree (organization_id, project_id, environment_id, created_at DESC);


--
-- Name: modelrouter_provider_attempts_expired_lease_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_provider_attempts_expired_lease_idx ON public.modelrouter_provider_attempts USING btree (lease_expires_at) WHERE (state = 'started'::text);


--
-- Name: modelrouter_provider_attempts_incomplete_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_provider_attempts_incomplete_idx ON public.modelrouter_provider_attempts USING btree (updated_at) WHERE (state = 'started'::text);


--
-- Name: modelrouter_provider_attempts_request_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_provider_attempts_request_idx ON public.modelrouter_provider_attempts USING btree (organization_id, project_id, environment_id, request_ledger_id, created_at);


--
-- Name: modelrouter_provider_attempts_tenant_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_provider_attempts_tenant_created_idx ON public.modelrouter_provider_attempts USING btree (organization_id, project_id, environment_id, created_at DESC);


--
-- Name: modelrouter_routing_decisions_tenant_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_routing_decisions_tenant_created_idx ON public.modelrouter_routing_decisions USING btree (organization_id, project_id, environment_id, created_at DESC, decision_id DESC);


--
-- Name: modelrouter_routing_feedback_decision_created_idx; Type: INDEX; Schema: public; Owner: modelrouter
--

CREATE INDEX modelrouter_routing_feedback_decision_created_idx ON public.modelrouter_routing_feedback USING btree (decision_id, created_at DESC);


--
-- Name: modelrouter_budget_events modelrouter_budget_events_append_only; Type: TRIGGER; Schema: public; Owner: modelrouter
--

CREATE TRIGGER modelrouter_budget_events_append_only BEFORE DELETE OR UPDATE ON public.modelrouter_budget_events FOR EACH ROW EXECUTE FUNCTION public.modelrouter_reject_budget_event_mutation();


--
-- Name: modelrouter_budget_accounts modelrouter_budget_accounts_organization_id_project_id_env_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_accounts
    ADD CONSTRAINT modelrouter_budget_accounts_organization_id_project_id_env_fkey FOREIGN KEY (organization_id, project_id, environment_id) REFERENCES public.modelrouter_environments(organization_id, project_id, environment_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_budget_events modelrouter_budget_events_organization_id_project_id_envi_fkey1; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_events
    ADD CONSTRAINT modelrouter_budget_events_organization_id_project_id_envi_fkey1 FOREIGN KEY (organization_id, project_id, environment_id, reservation_id) REFERENCES public.modelrouter_budget_reservations(organization_id, project_id, environment_id, reservation_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_budget_events modelrouter_budget_events_organization_id_project_id_envir_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_events
    ADD CONSTRAINT modelrouter_budget_events_organization_id_project_id_envir_fkey FOREIGN KEY (organization_id, project_id, environment_id, currency) REFERENCES public.modelrouter_budget_accounts(organization_id, project_id, environment_id, currency) ON DELETE RESTRICT;


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservati_organization_id_project_id_e_fkey1; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservati_organization_id_project_id_e_fkey1 FOREIGN KEY (organization_id, project_id, environment_id, request_ledger_id) REFERENCES public.modelrouter_gateway_requests(organization_id, project_id, environment_id, ledger_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservati_organization_id_project_id_e_fkey2; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservati_organization_id_project_id_e_fkey2 FOREIGN KEY (organization_id, project_id, environment_id, currency) REFERENCES public.modelrouter_budget_accounts(organization_id, project_id, environment_id, currency) ON DELETE RESTRICT;


--
-- Name: modelrouter_budget_reservations modelrouter_budget_reservatio_organization_id_project_id_e_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_budget_reservations
    ADD CONSTRAINT modelrouter_budget_reservatio_organization_id_project_id_e_fkey FOREIGN KEY (organization_id, project_id, environment_id, attempt_id) REFERENCES public.modelrouter_provider_attempts(organization_id, project_id, environment_id, attempt_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_environments modelrouter_environments_organization_id_project_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_environments
    ADD CONSTRAINT modelrouter_environments_organization_id_project_id_fkey FOREIGN KEY (organization_id, project_id) REFERENCES public.modelrouter_projects(organization_id, project_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_gateway_requests modelrouter_gateway_requests_organization_id_project_id_en_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_gateway_requests
    ADD CONSTRAINT modelrouter_gateway_requests_organization_id_project_id_en_fkey FOREIGN KEY (organization_id, project_id, environment_id) REFERENCES public.modelrouter_environments(organization_id, project_id, environment_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_projects modelrouter_projects_organization_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_projects
    ADD CONSTRAINT modelrouter_projects_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES public.modelrouter_organizations(organization_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_provider_attempts modelrouter_provider_attempts_organization_id_project_id_e_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_provider_attempts
    ADD CONSTRAINT modelrouter_provider_attempts_organization_id_project_id_e_fkey FOREIGN KEY (organization_id, project_id, environment_id, request_ledger_id) REFERENCES public.modelrouter_gateway_requests(organization_id, project_id, environment_id, ledger_id) ON DELETE RESTRICT;


--
-- Name: modelrouter_routing_decisions modelrouter_routing_decisions_request_fk; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_routing_decisions
    ADD CONSTRAINT modelrouter_routing_decisions_request_fk FOREIGN KEY (organization_id, project_id, environment_id, request_ledger_id) REFERENCES public.modelrouter_gateway_requests(organization_id, project_id, environment_id, ledger_id) ON DELETE CASCADE;


--
-- Name: modelrouter_routing_feedback modelrouter_routing_feedback_decision_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: modelrouter
--

ALTER TABLE ONLY public.modelrouter_routing_feedback
    ADD CONSTRAINT modelrouter_routing_feedback_decision_id_fkey FOREIGN KEY (decision_id) REFERENCES public.modelrouter_routing_decisions(decision_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict LJpGBc62anJV5fwYfwIWboTg1OIRWeo9K7cQbMSXSlZ3MPTx2S7Bcwe4KGKG6Ty

--
-- Database "postgres" dump
--

\connect postgres

--
-- PostgreSQL database dump
--

\restrict 4ofBQJVIp7UAea9c7VrpdKh7VcpaTPANWLbSZbnLrg5E63oo6floIlc6AMc9shO

-- Dumped from database version 18.4
-- Dumped by pg_dump version 18.4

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
-- PostgreSQL database dump complete
--

\unrestrict 4ofBQJVIp7UAea9c7VrpdKh7VcpaTPANWLbSZbnLrg5E63oo6floIlc6AMc9shO

--
-- PostgreSQL database cluster dump complete
--

