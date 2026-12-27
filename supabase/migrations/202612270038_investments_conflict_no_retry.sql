-- A stale business record is a conflict, not a transient serialization failure.
-- PostgREST can automatically retry 40001 indefinitely; PT409 yields HTTP 409.
-- Change exactly the two existing business-conflict raises. Abort if definitions
-- have drifted; verify all catalog metadata and every other byte of the body.
-- Also accept exactly one already-patched clause, since this fix may have
-- been applied manually in the dashboard before migrations are reconciled.
DO $patch$
DECLARE r record; d text; d2 text; prior_catalog jsonb; post_catalog jsonb; needle text; replacement text; n integer; patched_n integer;
BEGIN
 FOR r IN SELECT * FROM (VALUES ('public.investments_save(text,jsonb,integer,integer)', 'Registro alterado por outro usuário. Recarregue antes de salvar.'), ('public.investments_delete(text,integer,integer,text)', 'Registro alterado por outro usuário.')) AS t(signature,message) LOOP
   SELECT pg_get_functiondef(p.oid), to_jsonb(p)-'prosrc' INTO STRICT d,prior_catalog FROM pg_proc p WHERE p.oid=to_regprocedure(r.signature);
   needle := format('RAISE EXCEPTION %L USING ERRCODE=%L;', r.message,'40001'); replacement := format('RAISE EXCEPTION %L USING ERRCODE=%L;', r.message,'PT409');
   n := (length(d)-length(replace(d,needle,'')))/length(needle);
   patched_n := (length(d)-length(replace(d,replacement,'')))/length(replacement);
   IF n=0 AND patched_n=1 THEN CONTINUE; END IF;
   IF n<>1 OR patched_n<>0 THEN RAISE EXCEPTION 'Unexpected body for % (expected conflict count exactly one; got %)',r.signature,n; END IF;
   EXECUTE replace(d, needle, replacement);
   SELECT pg_get_functiondef(p.oid), to_jsonb(p)-'prosrc' INTO STRICT d2,post_catalog FROM pg_proc p WHERE p.oid=to_regprocedure(r.signature);
   IF d2 IS DISTINCT FROM replace(d,needle,replacement) OR post_catalog IS DISTINCT FROM prior_catalog THEN RAISE EXCEPTION 'Definition/catalog verification failed for %',r.signature; END IF;
 END LOOP;
END $patch$;
