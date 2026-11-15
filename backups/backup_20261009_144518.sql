--
-- PostgreSQL database dump
--

\restrict QK5tiXXKfZ7tCdJsnKxfKOC9Iwhogs94fCqAcUqOpnl00p9sJ6jcFCZcjHQVz8p

-- Dumped from database version 16.15
-- Dumped by pg_dump version 16.15

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: studenttrack
--

-- *not* creating schema, since initdb creates it


ALTER SCHEMA public OWNER TO studenttrack;

--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: studenttrack
--

COMMENT ON SCHEMA public IS '';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: alembic_version; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.alembic_version (
    version_num character varying(32) NOT NULL
);


ALTER TABLE public.alembic_version OWNER TO studenttrack;

--
-- Name: disciplines; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.disciplines (
    id integer NOT NULL,
    discipline_name character varying(150) NOT NULL
);


ALTER TABLE public.disciplines OWNER TO studenttrack;

--
-- Name: disciplines_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.disciplines_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.disciplines_id_seq OWNER TO studenttrack;

--
-- Name: disciplines_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.disciplines_id_seq OWNED BY public.disciplines.id;


--
-- Name: grades; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.grades (
    id integer NOT NULL,
    student_id integer NOT NULL,
    discipline_id integer NOT NULL,
    grade integer NOT NULL,
    date date NOT NULL,
    comment character varying(255),
    CONSTRAINT check_grade_range CHECK (((grade >= 1) AND (grade <= 5)))
);


ALTER TABLE public.grades OWNER TO studenttrack;

--
-- Name: grades_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.grades_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.grades_id_seq OWNER TO studenttrack;

--
-- Name: grades_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.grades_id_seq OWNED BY public.grades.id;


--
-- Name: groups; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.groups (
    id integer NOT NULL,
    group_name character varying(50) NOT NULL,
    year integer NOT NULL,
    curator character varying(100)
);


ALTER TABLE public.groups OWNER TO studenttrack;

--
-- Name: groups_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.groups_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.groups_id_seq OWNER TO studenttrack;

--
-- Name: groups_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.groups_id_seq OWNED BY public.groups.id;


--
-- Name: schedules; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.schedules (
    id integer NOT NULL,
    group_id integer NOT NULL,
    discipline_id integer NOT NULL,
    weekday integer NOT NULL,
    start_time time without time zone NOT NULL,
    end_time time without time zone NOT NULL,
    room character varying(50),
    CONSTRAINT check_schedule_weekday CHECK (((weekday >= 1) AND (weekday <= 7)))
);


ALTER TABLE public.schedules OWNER TO studenttrack;

--
-- Name: schedules_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.schedules_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.schedules_id_seq OWNER TO studenttrack;

--
-- Name: schedules_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.schedules_id_seq OWNED BY public.schedules.id;


--
-- Name: students; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.students (
    id integer NOT NULL,
    full_name character varying(100) NOT NULL,
    email character varying(120),
    group_id integer NOT NULL,
    enrolled_at date
);


ALTER TABLE public.students OWNER TO studenttrack;

--
-- Name: students_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.students_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.students_id_seq OWNER TO studenttrack;

--
-- Name: students_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.students_id_seq OWNED BY public.students.id;


--
-- Name: study_plans; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.study_plans (
    id integer NOT NULL,
    group_id integer NOT NULL,
    discipline_id integer NOT NULL,
    semester integer NOT NULL
);


ALTER TABLE public.study_plans OWNER TO studenttrack;

--
-- Name: study_plans_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.study_plans_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.study_plans_id_seq OWNER TO studenttrack;

--
-- Name: study_plans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.study_plans_id_seq OWNED BY public.study_plans.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: studenttrack
--

CREATE TABLE public.users (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(120) NOT NULL,
    password_hash character varying(255) NOT NULL,
    role character varying(20) NOT NULL,
    student_id integer,
    created_at timestamp without time zone NOT NULL,
    CONSTRAINT check_user_role CHECK (((role)::text = ANY (ARRAY[('student'::character varying)::text, ('teacher'::character varying)::text, ('admin'::character varying)::text])))
);


ALTER TABLE public.users OWNER TO studenttrack;

--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: studenttrack
--

CREATE SEQUENCE public.users_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.users_id_seq OWNER TO studenttrack;

--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: studenttrack
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: disciplines id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.disciplines ALTER COLUMN id SET DEFAULT nextval('public.disciplines_id_seq'::regclass);


--
-- Name: grades id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.grades ALTER COLUMN id SET DEFAULT nextval('public.grades_id_seq'::regclass);


--
-- Name: groups id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.groups ALTER COLUMN id SET DEFAULT nextval('public.groups_id_seq'::regclass);


--
-- Name: schedules id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.schedules ALTER COLUMN id SET DEFAULT nextval('public.schedules_id_seq'::regclass);


--
-- Name: students id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.students ALTER COLUMN id SET DEFAULT nextval('public.students_id_seq'::regclass);


--
-- Name: study_plans id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.study_plans ALTER COLUMN id SET DEFAULT nextval('public.study_plans_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Data for Name: alembic_version; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.alembic_version (version_num) FROM stdin;
42120a585a8f
\.


--
-- Data for Name: disciplines; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.disciplines (id, discipline_name) FROM stdin;
\.


--
-- Data for Name: grades; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.grades (id, student_id, discipline_id, grade, date, comment) FROM stdin;
\.


--
-- Data for Name: groups; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.groups (id, group_name, year, curator) FROM stdin;
1	PERSIST-TEST	2099	Persistence Check
\.


--
-- Data for Name: schedules; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.schedules (id, group_id, discipline_id, weekday, start_time, end_time, room) FROM stdin;
\.


--
-- Data for Name: students; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.students (id, full_name, email, group_id, enrolled_at) FROM stdin;
\.


--
-- Data for Name: study_plans; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.study_plans (id, group_id, discipline_id, semester) FROM stdin;
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: studenttrack
--

COPY public.users (id, username, email, password_hash, role, student_id, created_at) FROM stdin;
\.


--
-- Name: disciplines_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.disciplines_id_seq', 1, false);


--
-- Name: grades_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.grades_id_seq', 1, false);


--
-- Name: groups_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.groups_id_seq', 1, true);


--
-- Name: schedules_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.schedules_id_seq', 1, false);


--
-- Name: students_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.students_id_seq', 1, false);


--
-- Name: study_plans_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.study_plans_id_seq', 1, false);


--
-- Name: users_id_seq; Type: SEQUENCE SET; Schema: public; Owner: studenttrack
--

SELECT pg_catalog.setval('public.users_id_seq', 1, false);


--
-- Name: alembic_version alembic_version_pkc; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.alembic_version
    ADD CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num);


--
-- Name: disciplines disciplines_discipline_name_key; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.disciplines
    ADD CONSTRAINT disciplines_discipline_name_key UNIQUE (discipline_name);


--
-- Name: disciplines disciplines_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.disciplines
    ADD CONSTRAINT disciplines_pkey PRIMARY KEY (id);


--
-- Name: grades grades_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.grades
    ADD CONSTRAINT grades_pkey PRIMARY KEY (id);


--
-- Name: groups groups_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_pkey PRIMARY KEY (id);


--
-- Name: schedules schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_pkey PRIMARY KEY (id);


--
-- Name: students students_email_key; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.students
    ADD CONSTRAINT students_email_key UNIQUE (email);


--
-- Name: students students_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.students
    ADD CONSTRAINT students_pkey PRIMARY KEY (id);


--
-- Name: study_plans study_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.study_plans
    ADD CONSTRAINT study_plans_pkey PRIMARY KEY (id);


--
-- Name: groups uq_group_name_year; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT uq_group_name_year UNIQUE (group_name, year);


--
-- Name: study_plans uq_study_plan_group_discipline_semester; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.study_plans
    ADD CONSTRAINT uq_study_plan_group_discipline_semester UNIQUE (group_id, discipline_id, semester);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: users users_student_id_key; Type: CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_student_id_key UNIQUE (student_id);


--
-- Name: ix_users_email; Type: INDEX; Schema: public; Owner: studenttrack
--

CREATE UNIQUE INDEX ix_users_email ON public.users USING btree (email);


--
-- Name: ix_users_username; Type: INDEX; Schema: public; Owner: studenttrack
--

CREATE UNIQUE INDEX ix_users_username ON public.users USING btree (username);


--
-- Name: grades grades_discipline_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.grades
    ADD CONSTRAINT grades_discipline_id_fkey FOREIGN KEY (discipline_id) REFERENCES public.disciplines(id);


--
-- Name: grades grades_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.grades
    ADD CONSTRAINT grades_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.students(id);


--
-- Name: schedules schedules_discipline_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_discipline_id_fkey FOREIGN KEY (discipline_id) REFERENCES public.disciplines(id);


--
-- Name: schedules schedules_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id);


--
-- Name: students students_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.students
    ADD CONSTRAINT students_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id);


--
-- Name: study_plans study_plans_discipline_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.study_plans
    ADD CONSTRAINT study_plans_discipline_id_fkey FOREIGN KEY (discipline_id) REFERENCES public.disciplines(id);


--
-- Name: study_plans study_plans_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.study_plans
    ADD CONSTRAINT study_plans_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id);


--
-- Name: users users_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: studenttrack
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.students(id);


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: studenttrack
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- PostgreSQL database dump complete
--

\unrestrict QK5tiXXKfZ7tCdJsnKxfKOC9Iwhogs94fCqAcUqOpnl00p9sJ6jcFCZcjHQVz8p

