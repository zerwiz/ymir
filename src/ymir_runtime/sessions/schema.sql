-- The fleet's session record on the heart (plan 368). Safe to run any number of times.
CREATE SCHEMA IF NOT EXISTS agent_sessions;

CREATE TABLE IF NOT EXISTS agent_sessions.session (
  seat text NOT NULL, sid text NOT NULL,
  harness text, project text, errand text, model text,
  started timestamptz, last timestamptz,
  PRIMARY KEY (seat, sid)
);

CREATE TABLE IF NOT EXISTS agent_sessions.event (
  seat text NOT NULL, sid text NOT NULL, event_id text NOT NULL,
  ts timestamptz, harness text, project text, errand text,
  tool text NOT NULL, scripts text[] NOT NULL DEFAULT '{}', model text,
  is_error boolean NOT NULL, exit_code integer,
  PRIMARY KEY (seat, sid, event_id)
);
CREATE INDEX IF NOT EXISTS event_ts ON agent_sessions.event (ts);

CREATE TABLE IF NOT EXISTS agent_sessions.failure (
  seat text NOT NULL, sid text NOT NULL, event_id text NOT NULL,
  error_kind text NOT NULL, excerpt text,
  cause_class text, risk real, confidence real, scored_at timestamptz,
  PRIMARY KEY (seat, sid, event_id),
  FOREIGN KEY (seat, sid, event_id) REFERENCES agent_sessions.event ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS agent_sessions.class_ticket (
  cause_class text PRIMARY KEY, ticket_id text NOT NULL, created timestamptz NOT NULL DEFAULT now()
);

-- The last day the ticket was told the class's counts, so a re-run the same day says nothing twice.
ALTER TABLE agent_sessions.class_ticket ADD COLUMN IF NOT EXISTS noted date NOT NULL DEFAULT current_date;

CREATE TABLE IF NOT EXISTS agent_sessions.lesson (
  cause_class text NOT NULL, day date NOT NULL DEFAULT current_date, content text NOT NULL,
  PRIMARY KEY (cause_class, day)
);
