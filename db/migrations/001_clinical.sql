-- Run as a migration owner, never as the web application's runtime login.
CREATE ROLE pt_api NOLOGIN NOSUPERUSER NOBYPASSRLS;
CREATE SCHEMA clinical;
REVOKE ALL ON SCHEMA clinical FROM PUBLIC;
GRANT USAGE ON SCHEMA clinical TO pt_api;
ALTER DEFAULT PRIVILEGES IN SCHEMA clinical REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

CREATE FUNCTION clinical.actor() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('clinical.actor', true), '')::uuid
$$;
CREATE FUNCTION clinical.staff_mfa() RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT coalesce(current_setting('clinical.aal', true), '') = 'aal2'
$$;

CREATE TABLE clinical.clinics (
  id uuid PRIMARY KEY, name text NOT NULL, time_zone text NOT NULL, active boolean NOT NULL DEFAULT true
);
CREATE TABLE clinical.memberships (
  clinic_id uuid REFERENCES clinical.clinics, user_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('therapist','administrator')), active boolean NOT NULL DEFAULT true,
  PRIMARY KEY (clinic_id,user_id,role)
);
CREATE TABLE clinical.patients (
  id uuid PRIMARY KEY, clinic_id uuid NOT NULL REFERENCES clinical.clinics,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 100), email text NOT NULL,
  user_id uuid, status text NOT NULL DEFAULT 'invited' CHECK (status IN ('invited','active','archived')),
  created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (clinic_id,id),
  UNIQUE (clinic_id,email), UNIQUE (clinic_id,user_id)
);
CREATE TABLE clinical.care_team (
  clinic_id uuid NOT NULL, patient_id uuid NOT NULL, therapist_id uuid NOT NULL,
  role text NOT NULL DEFAULT 'therapist' CHECK (role='therapist'), active boolean NOT NULL DEFAULT true,
  PRIMARY KEY (clinic_id,patient_id,therapist_id),
  FOREIGN KEY (clinic_id,patient_id) REFERENCES clinical.patients(clinic_id,id),
  FOREIGN KEY (clinic_id,therapist_id,role) REFERENCES clinical.memberships(clinic_id,user_id,role)
);
CREATE TABLE clinical.invitations (
  id uuid PRIMARY KEY, clinic_id uuid NOT NULL, patient_id uuid NOT NULL,
  token_hash text NOT NULL UNIQUE, expires_at timestamptz NOT NULL,
  consumed_at timestamptz, revoked_at timestamptz,
  FOREIGN KEY (clinic_id,patient_id) REFERENCES clinical.patients(clinic_id,id)
);
CREATE TABLE clinical.exercise_definitions (
  id text PRIMARY KEY, clinic_id uuid REFERENCES clinical.clinics,
  name text NOT NULL, instructions text NOT NULL, body_area text NOT NULL,
  category text NOT NULL, animation_key text, targets jsonb NOT NULL,
  CHECK (clinic_id IS NULL OR animation_key IS NULL)
);
CREATE TABLE clinical.routine_templates (
  id uuid PRIMARY KEY, clinic_id uuid NOT NULL REFERENCES clinical.clinics,
  author_id uuid NOT NULL, revision integer NOT NULL DEFAULT 1,
  snapshot jsonb NOT NULL, published_version integer NOT NULL DEFAULT 0, UNIQUE (clinic_id,id)
);
CREATE TABLE clinical.routine_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), clinic_id uuid NOT NULL,
  template_id uuid NOT NULL, version integer NOT NULL, snapshot jsonb NOT NULL,
  published_at timestamptz NOT NULL DEFAULT now(), UNIQUE (clinic_id,id), UNIQUE(template_id,version),
  FOREIGN KEY (clinic_id,template_id) REFERENCES clinical.routine_templates(clinic_id,id)
);
CREATE TABLE clinical.assignments (
  id uuid PRIMARY KEY, clinic_id uuid NOT NULL, patient_id uuid NOT NULL, version_id uuid NOT NULL,
  therapist_id uuid NOT NULL, start_date date NOT NULL, end_date date NOT NULL,
  weekdays integer[] NOT NULL, preferred_time time NOT NULL, time_zone text NOT NULL,
  notes text NOT NULL DEFAULT '', status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','paused','ended')),
  revision integer NOT NULL DEFAULT 1, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (clinic_id,patient_id,id),
  CHECK(end_date >= start_date AND end_date-start_date <= 365),
  CHECK(cardinality(weekdays)>0 AND weekdays <@ ARRAY[0,1,2,3,4,5,6]),
  FOREIGN KEY(clinic_id,patient_id) REFERENCES clinical.patients(clinic_id,id),
  FOREIGN KEY(clinic_id,version_id) REFERENCES clinical.routine_versions(clinic_id,id)
);
CREATE TABLE clinical.occurrences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), clinic_id uuid NOT NULL, patient_id uuid NOT NULL,
  assignment_id uuid NOT NULL, local_date date NOT NULL, due_at timestamptz NOT NULL,
  cancelled boolean NOT NULL DEFAULT false, UNIQUE(assignment_id,local_date),
  UNIQUE(clinic_id,patient_id,assignment_id,id),
  FOREIGN KEY(clinic_id,patient_id,assignment_id) REFERENCES clinical.assignments(clinic_id,patient_id,id)
);
CREATE TABLE clinical.workout_sessions (
  id uuid PRIMARY KEY, clinic_id uuid NOT NULL, patient_id uuid NOT NULL, assignment_id uuid NOT NULL,
  occurrence_id uuid, version_id uuid NOT NULL, source text NOT NULL CHECK(source IN ('scheduled','manual')),
  performed_at timestamptz NOT NULL, received_at timestamptz NOT NULL DEFAULT now(),
  revision integer NOT NULL, result jsonb NOT NULL, needs_review boolean NOT NULL DEFAULT false,
  reviewed_at timestamptz, reviewed_by uuid, UNIQUE (occurrence_id), UNIQUE(clinic_id,patient_id,id),
  FOREIGN KEY(clinic_id,patient_id,assignment_id) REFERENCES clinical.assignments(clinic_id,patient_id,id),
  FOREIGN KEY(clinic_id,patient_id,assignment_id,occurrence_id) REFERENCES clinical.occurrences(clinic_id,patient_id,assignment_id,id),
  FOREIGN KEY(clinic_id,version_id) REFERENCES clinical.routine_versions(clinic_id,id)
);
CREATE TABLE clinical.result_revisions (
  session_id uuid NOT NULL REFERENCES clinical.workout_sessions, revision integer NOT NULL,
  actor_id uuid NOT NULL, result jsonb NOT NULL, received_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(session_id,revision)
);
CREATE TABLE clinical.audit_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, clinic_id uuid REFERENCES clinical.clinics,
  actor_id uuid NOT NULL, action text NOT NULL, object_id text, recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE clinical.sync_changes (
  cursor bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, clinic_id uuid NOT NULL, patient_id uuid NOT NULL,
  kind text NOT NULL, record_id uuid NOT NULL, changed_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY(clinic_id,patient_id) REFERENCES clinical.patients(clinic_id,id)
);
CREATE TABLE clinical.sync_mutex (id integer PRIMARY KEY);
INSERT INTO clinical.sync_mutex VALUES(1);

CREATE FUNCTION clinical.staff(c uuid, r text DEFAULT 'therapist') RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, clinical AS $$
  SELECT clinical.staff_mfa() AND EXISTS(SELECT 1 FROM clinical.memberships m JOIN clinical.clinics c1 ON c1.id=m.clinic_id
    WHERE m.clinic_id=c AND m.user_id=clinical.actor() AND m.role=r AND m.active AND c1.active)
$$;
CREATE FUNCTION clinical.cares(c uuid, p uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, clinical AS $$
  SELECT clinical.staff(c) AND EXISTS(SELECT 1 FROM clinical.care_team
    WHERE clinic_id=c AND patient_id=p AND therapist_id=clinical.actor() AND active)
$$;
CREATE FUNCTION clinical.owns_patient(c uuid, p uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, clinical AS $$
  SELECT EXISTS(SELECT 1 FROM clinical.patients p1 JOIN clinical.clinics c1 ON c1.id=p1.clinic_id
    WHERE p1.clinic_id=c AND p1.id=p AND p1.user_id=clinical.actor() AND p1.status='active' AND c1.active)
$$;
CREATE FUNCTION clinical.can_read_patient(c uuid, p uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$ SELECT clinical.cares(c,p) OR clinical.owns_patient(c,p) $$;

-- No direct runtime writes. Narrow functions enforce authorization and audit atomically.
DO $$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['clinics','memberships','patients','care_team','invitations','exercise_definitions',
    'routine_templates','routine_versions','assignments','occurrences','workout_sessions','result_revisions','audit_events','sync_changes'] LOOP
    EXECUTE format('ALTER TABLE clinical.%I ENABLE ROW LEVEL SECURITY',t);
  END LOOP;
END $$;
CREATE POLICY clinics_read ON clinical.clinics FOR SELECT TO pt_api USING(
  active AND (clinical.staff(id) OR clinical.staff(id,'administrator') OR EXISTS(
    SELECT 1 FROM clinical.patients WHERE clinic_id=clinical.clinics.id AND user_id=clinical.actor() AND status='active')));
CREATE POLICY membership_read ON clinical.memberships FOR SELECT TO pt_api USING(user_id=clinical.actor());
CREATE POLICY patients_read ON clinical.patients FOR SELECT TO pt_api USING(clinical.can_read_patient(clinic_id,id));
CREATE POLICY care_read ON clinical.care_team FOR SELECT TO pt_api USING(clinical.cares(clinic_id,patient_id));
CREATE POLICY exercises_read ON clinical.exercise_definitions FOR SELECT TO pt_api USING(clinic_id IS NULL OR clinical.staff(clinic_id));
CREATE POLICY templates_read ON clinical.routine_templates FOR SELECT TO pt_api USING(clinical.staff(clinic_id));
CREATE POLICY versions_read ON clinical.routine_versions FOR SELECT TO pt_api USING(clinical.staff(clinic_id) OR EXISTS(
  SELECT 1 FROM clinical.assignments WHERE version_id=clinical.routine_versions.id AND clinical.owns_patient(clinic_id,patient_id)));
CREATE POLICY assignments_read ON clinical.assignments FOR SELECT TO pt_api USING(clinical.can_read_patient(clinic_id,patient_id));
CREATE POLICY occurrences_read ON clinical.occurrences FOR SELECT TO pt_api USING(clinical.can_read_patient(clinic_id,patient_id));
CREATE POLICY sessions_read ON clinical.workout_sessions FOR SELECT TO pt_api USING(clinical.can_read_patient(clinic_id,patient_id));
CREATE POLICY revisions_read ON clinical.result_revisions FOR SELECT TO pt_api USING(EXISTS(
  SELECT 1 FROM clinical.workout_sessions WHERE id=session_id));
CREATE POLICY audit_read ON clinical.audit_events FOR SELECT TO pt_api USING(clinical.staff(clinic_id,'administrator'));
CREATE POLICY changes_read ON clinical.sync_changes FOR SELECT TO pt_api USING(clinical.owns_patient(clinic_id,patient_id));
GRANT SELECT ON clinical.clinics, clinical.memberships, clinical.patients, clinical.care_team,
  clinical.exercise_definitions, clinical.routine_templates, clinical.routine_versions, clinical.assignments,
  clinical.occurrences, clinical.workout_sessions, clinical.result_revisions, clinical.audit_events, clinical.sync_changes TO pt_api;

CREATE FUNCTION clinical.audit(c uuid, a text, o text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
  INSERT INTO clinical.audit_events(clinic_id,actor_id,action,object_id) VALUES(c,clinical.actor(),a,o)
$$;
CREATE FUNCTION clinical.audit_read(c uuid, a text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT (clinical.staff(c) OR clinical.staff(c,'administrator') OR EXISTS(
    SELECT 1 FROM clinical.patients WHERE clinic_id=c AND clinical.owns_patient(c,id))) THEN
    RAISE EXCEPTION 'Access denied' USING ERRCODE='42501';
  END IF;
  PERFORM clinical.audit(c,'read:' || a,NULL);
END $$;
CREATE FUNCTION clinical.audit_denial() RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
  SELECT clinical.audit(NULL,'access_denied',NULL)
$$;
CREATE FUNCTION clinical.emit_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  -- Serialize cursor allocation across transactions so a committed higher cursor never hides
  -- an older uncommitted change. The lock lasts until the protected write commits.
  PERFORM id FROM clinical.sync_mutex WHERE id=1 FOR UPDATE;
  INSERT INTO clinical.sync_changes(clinic_id,patient_id,kind,record_id)
    VALUES(NEW.clinic_id,NEW.patient_id,TG_TABLE_NAME,NEW.id);
  RETURN NEW;
END $$;
CREATE TRIGGER assignment_change AFTER INSERT OR UPDATE ON clinical.assignments FOR EACH ROW EXECUTE FUNCTION clinical.emit_change();
CREATE TRIGGER occurrence_change AFTER INSERT OR UPDATE ON clinical.occurrences FOR EACH ROW EXECUTE FUNCTION clinical.emit_change();
CREATE TRIGGER session_change AFTER INSERT OR UPDATE ON clinical.workout_sessions FOR EACH ROW EXECUTE FUNCTION clinical.emit_change();

CREATE FUNCTION clinical.create_patient(c uuid, p uuid, n text, e text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT clinical.staff(c) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  INSERT INTO clinical.patients(id,clinic_id,name,email) VALUES(p,c,trim(n),lower(trim(e)));
  INSERT INTO clinical.care_team(clinic_id,patient_id,therapist_id) VALUES(c,p,clinical.actor());
  PERFORM clinical.audit(c,'patient_created',p::text);
  RETURN p;
END $$;
CREATE FUNCTION clinical.invite(c uuid, p uuid, i uuid, h text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT clinical.cares(c,p) OR NOT EXISTS(SELECT 1 FROM clinical.patients WHERE id=p AND status='invited')
    THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  UPDATE clinical.invitations SET revoked_at=now() WHERE clinic_id=c AND patient_id=p AND consumed_at IS NULL AND revoked_at IS NULL;
  INSERT INTO clinical.invitations(id,clinic_id,patient_id,token_hash,expires_at) VALUES(i,c,p,h,now()+interval '48 hours');
  PERFORM clinical.audit(c,'invitation_created',i::text);
  RETURN i;
END $$;
CREATE FUNCTION clinical.revoke_invitation(c uuid, p uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT clinical.cares(c,p) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  UPDATE clinical.invitations SET revoked_at=now() WHERE clinic_id=c AND patient_id=p AND consumed_at IS NULL;
  PERFORM clinical.audit(c,'invitation_revoked',p::text);
END $$;
CREATE FUNCTION clinical.accept_invitation(h text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
DECLARE i clinical.invitations; p clinical.patients; BEGIN
  SELECT * INTO i FROM clinical.invitations WHERE token_hash=h AND consumed_at IS NULL AND revoked_at IS NULL AND expires_at>now() FOR UPDATE;
  IF NOT FOUND OR clinical.actor() IS NULL THEN RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO p FROM clinical.patients WHERE id=i.patient_id FOR UPDATE;
  IF p.status<>'invited' OR p.user_id IS NOT NULL OR p.email<>lower(current_setting('clinical.email',true))
    OR NOT EXISTS(SELECT 1 FROM clinical.clinics WHERE id=i.clinic_id AND active) THEN
    RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE='42501';
  END IF;
  UPDATE clinical.patients SET user_id=clinical.actor(),status='active' WHERE id=p.id;
  UPDATE clinical.invitations SET consumed_at=now() WHERE id=i.id;
  PERFORM clinical.audit(i.clinic_id,'invitation_accepted',i.id::text);
  RETURN jsonb_build_object('clinicId',i.clinic_id,'patientId',p.id);
END $$;
CREATE FUNCTION clinical.save_routine(c uuid, t uuid, expected integer, s jsonb, publish boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
DECLARE r clinical.routine_templates; v uuid; item jsonb; BEGIN
  IF NOT clinical.staff(c) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(s->'items')<>'array' OR jsonb_array_length(s->'items') NOT BETWEEN 1 AND 30 THEN
    RAISE EXCEPTION 'Invalid prescription' USING ERRCODE='22023'; END IF;
  FOR item IN SELECT jsonb_array_elements(s->'items') LOOP
    IF NOT EXISTS(SELECT 1 FROM clinical.exercise_definitions WHERE id=item->>'exerciseId' AND (clinic_id IS NULL OR clinic_id=c)) THEN
      RAISE EXCEPTION 'Invalid exercise' USING ERRCODE='42501'; END IF;
    IF (item->>'sets')::integer NOT BETWEEN 1 AND 10 OR (item->>'reps')::integer NOT BETWEEN 0 AND 100
      OR (item->>'seconds')::integer NOT BETWEEN 0 AND 600
      OR ((item->>'reps')::integer=0)=((item->>'seconds')::integer=0) THEN
      RAISE EXCEPTION 'Invalid prescription' USING ERRCODE='22023'; END IF;
  END LOOP;
  SELECT * INTO r FROM clinical.routine_templates WHERE id=t FOR UPDATE;
  IF FOUND THEN
    IF r.clinic_id<>c OR r.author_id<>clinical.actor() THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
    IF r.revision<>expected THEN RAISE EXCEPTION 'Revision conflict' USING ERRCODE='40001'; END IF;
    UPDATE clinical.routine_templates SET revision=revision+1,snapshot=s WHERE id=t RETURNING * INTO r;
  ELSE
    IF expected<>0 THEN RAISE EXCEPTION 'Revision conflict' USING ERRCODE='40001'; END IF;
    INSERT INTO clinical.routine_templates(id,clinic_id,author_id,snapshot) VALUES(t,c,clinical.actor(),s) RETURNING * INTO r;
  END IF;
  IF publish THEN
    UPDATE clinical.routine_templates SET published_version=published_version+1 WHERE id=t RETURNING * INTO r;
    INSERT INTO clinical.routine_versions(clinic_id,template_id,version,snapshot) VALUES(c,t,r.published_version,s) RETURNING id INTO v;
  END IF;
  PERFORM clinical.audit(c,CASE WHEN publish THEN 'routine_published' ELSE 'routine_draft_saved' END,t::text);
  RETURN jsonb_build_object('id',t,'revision',r.revision,'versionId',v,'version',r.published_version);
END $$;
CREATE FUNCTION clinical.assign(c uuid, p uuid, a uuid, v uuid, d1 date, d2 date, days integer[], tm time, zone text, note text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT clinical.cares(c,p) OR NOT EXISTS(SELECT 1 FROM clinical.routine_versions WHERE id=v AND clinic_id=c)
    THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_timezone_names WHERE name=zone) THEN RAISE EXCEPTION 'Invalid time zone' USING ERRCODE='22023'; END IF;
  INSERT INTO clinical.assignments(id,clinic_id,patient_id,version_id,therapist_id,start_date,end_date,weekdays,preferred_time,time_zone,notes)
    VALUES(a,c,p,v,clinical.actor(),d1,d2,days,tm,zone,note);
  INSERT INTO clinical.occurrences(clinic_id,patient_id,assignment_id,local_date,due_at)
    SELECT c,p,a,d::date,(d::date+tm) AT TIME ZONE zone FROM generate_series(d1::timestamp,d2::timestamp,interval '1 day') d
    WHERE extract(dow FROM d)::integer=ANY(days);
  PERFORM clinical.audit(c,'routine_assigned',a::text);
  RETURN a;
END $$;
CREATE FUNCTION clinical.assignment_status(c uuid, a uuid, expected integer, s text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
DECLARE r clinical.assignments; BEGIN
  SELECT * INTO r FROM clinical.assignments WHERE id=a FOR UPDATE;
  IF NOT FOUND OR r.clinic_id<>c OR NOT clinical.cares(c,r.patient_id) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  IF r.revision<>expected THEN RAISE EXCEPTION 'Revision conflict' USING ERRCODE='40001'; END IF;
  IF r.status='ended' AND s<>'ended' THEN RAISE EXCEPTION 'Assignment ended' USING ERRCODE='22023'; END IF;
  UPDATE clinical.assignments SET status=s,revision=revision+1 WHERE id=a;
  UPDATE clinical.occurrences SET cancelled=(s<>'active') WHERE assignment_id=a AND due_at>now()
    AND NOT EXISTS(SELECT 1 FROM clinical.workout_sessions WHERE occurrence_id=clinical.occurrences.id);
  PERFORM clinical.audit(c,'assignment_'||s,a::text);
END $$;
CREATE FUNCTION clinical.submit_result(c uuid, p uuid, a uuid, sid uuid, vid uuid, oid uuid, src text, performed timestamptz, rev integer, body jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
DECLARE assignment clinical.assignments; previous clinical.workout_sessions; chosen uuid; prescribed jsonb; item jsonb; target jsonb; idx integer=0; has_previous boolean; BEGIN
  IF NOT clinical.owns_patient(c,p) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO assignment FROM clinical.assignments WHERE id=a AND clinic_id=c AND patient_id=p FOR UPDATE;
  IF NOT FOUND OR assignment.version_id<>vid THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  SELECT snapshot INTO prescribed FROM clinical.routine_versions WHERE id=vid;
  IF jsonb_array_length(body->'items')<>jsonb_array_length(prescribed->'items') THEN RAISE EXCEPTION 'Changed prescription' USING ERRCODE='22023'; END IF;
  FOR item IN SELECT jsonb_array_elements(body->'items') LOOP
    target=prescribed->'items'->idx;
    IF (item->>'completedSteps')::integer > (target->>'sets')::integer * (CASE WHEN (target->>'perSide')::boolean THEN 2 ELSE 1 END)
      OR ((item->>'outcome')='Completed' AND (item->>'completedSteps')::integer <> (target->>'sets')::integer * (CASE WHEN (target->>'perSide')::boolean THEN 2 ELSE 1 END))
      THEN RAISE EXCEPTION 'Invalid work count' USING ERRCODE='22023'; END IF;
    idx=idx+1;
  END LOOP;
  SELECT * INTO previous FROM clinical.workout_sessions WHERE id=sid FOR UPDATE;
  has_previous=FOUND;
  IF has_previous THEN
    IF previous.clinic_id<>c OR previous.patient_id<>p OR previous.assignment_id<>a OR previous.version_id<>vid
      OR previous.source<>src OR previous.performed_at<>performed THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
    IF previous.revision=rev AND previous.result=body THEN RETURN jsonb_build_object('id',sid,'revision',rev,'duplicate',true); END IF;
    IF rev<>previous.revision+1 THEN RAISE EXCEPTION 'Revision conflict' USING ERRCODE='40001'; END IF;
    chosen=previous.occurrence_id;
  ELSE
    IF rev<>1 THEN RAISE EXCEPTION 'Revision conflict' USING ERRCODE='40001'; END IF;
    chosen=oid;
    IF src='manual' AND oid IS NULL THEN
      SELECT o.id INTO chosen FROM clinical.occurrences o WHERE o.assignment_id=a AND NOT o.cancelled
        AND o.local_date=(performed AT TIME ZONE assignment.time_zone)::date
        AND NOT EXISTS(SELECT 1 FROM clinical.workout_sessions WHERE occurrence_id=o.id) ORDER BY due_at LIMIT 1 FOR UPDATE;
    END IF;
    IF src='scheduled' AND chosen IS NULL THEN RAISE EXCEPTION 'Occurrence required' USING ERRCODE='22023'; END IF;
    IF chosen IS NOT NULL AND NOT EXISTS(SELECT 1 FROM clinical.occurrences WHERE id=chosen AND assignment_id=a)
      THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF has_previous THEN
    UPDATE clinical.workout_sessions SET revision=rev,result=body,reviewed_at=NULL,reviewed_by=NULL,needs_review=true WHERE id=sid;
  ELSE
    INSERT INTO clinical.workout_sessions(id,clinic_id,patient_id,assignment_id,occurrence_id,version_id,source,performed_at,revision,result,needs_review)
      VALUES(sid,c,p,a,chosen,vid,src,performed,rev,body,assignment.status<>'active' OR EXISTS(SELECT 1 FROM clinical.occurrences WHERE id=chosen AND cancelled));
  END IF;
  INSERT INTO clinical.result_revisions(session_id,revision,actor_id,result) VALUES(sid,rev,clinical.actor(),body);
  PERFORM clinical.audit(c,'patient_result_submitted',sid::text);
  RETURN jsonb_build_object('id',sid,'revision',rev,'occurrenceId',chosen,'duplicate',false);
END $$;
CREATE FUNCTION clinical.review_result(c uuid, s uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$
DECLARE p uuid; BEGIN
  SELECT patient_id INTO p FROM clinical.workout_sessions WHERE id=s AND clinic_id=c;
  IF NOT FOUND OR NOT clinical.cares(c,p) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  UPDATE clinical.workout_sessions SET reviewed_at=now(),reviewed_by=clinical.actor(),needs_review=false WHERE id=s;
  PERFORM clinical.audit(c,'result_reviewed',s::text);
END $$;
CREATE FUNCTION clinical.add_exercise(c uuid, i text, n text, instructions text, area text, cat text, targets jsonb) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,clinical AS $$ BEGIN
  IF NOT clinical.staff(c) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
  INSERT INTO clinical.exercise_definitions(id,clinic_id,name,instructions,body_area,category,targets) VALUES(i,c,n,instructions,area,cat,targets);
  PERFORM clinical.audit(c,'exercise_created',i);
  RETURN i;
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA clinical FROM PUBLIC;
GRANT EXECUTE ON FUNCTION clinical.actor(),clinical.staff_mfa(),clinical.staff(uuid,text),clinical.cares(uuid,uuid),
  clinical.owns_patient(uuid,uuid),clinical.can_read_patient(uuid,uuid),clinical.audit_read(uuid,text),clinical.audit_denial(),
  clinical.create_patient(uuid,uuid,text,text),clinical.invite(uuid,uuid,uuid,text),clinical.revoke_invitation(uuid,uuid),
  clinical.accept_invitation(text),clinical.save_routine(uuid,uuid,integer,jsonb,boolean),
  clinical.assign(uuid,uuid,uuid,uuid,date,date,integer[],time,text,text),clinical.assignment_status(uuid,uuid,integer,text),
  clinical.submit_result(uuid,uuid,uuid,uuid,uuid,uuid,text,timestamptz,integer,jsonb),clinical.review_result(uuid,uuid),
  clinical.add_exercise(uuid,text,text,text,text,text,jsonb) TO pt_api;
