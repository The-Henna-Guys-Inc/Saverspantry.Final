ALTER POLICY "Admins manage USDA food plans" ON public.usda_food_plans TO authenticated;
ALTER POLICY "Admins insert USDA sync log" ON public.usda_sync_log TO authenticated;
ALTER POLICY "Admins read USDA sync log" ON public.usda_sync_log TO authenticated;

ALTER FUNCTION public.enqueue_email(text, jsonb) SET search_path = '';
ALTER FUNCTION public.delete_email(text, bigint) SET search_path = '';
ALTER FUNCTION public.read_email_batch(text, integer, integer) SET search_path = '';
ALTER FUNCTION public.move_to_dlq(text, text, bigint, jsonb) SET search_path = '';

REVOKE EXECUTE ON FUNCTION public.enqueue_email(text, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.delete_email(text, bigint) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.read_email_batch(text, integer, integer) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.move_to_dlq(text, text, bigint, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.email_queue_dispatch() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.enqueue_email(text, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.delete_email(text, bigint) TO service_role;
GRANT EXECUTE ON FUNCTION public.read_email_batch(text, integer, integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.move_to_dlq(text, text, bigint, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.email_queue_dispatch() TO service_role;

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role app_role)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$ SELECT (_user_id = auth.uid() OR auth.role() = 'service_role')
  AND EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role) $$;

CREATE OR REPLACE FUNCTION public.is_household_member(_household_id uuid, _user_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$ SELECT (_user_id = auth.uid() OR auth.role() = 'service_role')
  AND EXISTS (SELECT 1 FROM public.household_members WHERE household_id = _household_id AND user_id = _user_id) $$;

CREATE OR REPLACE FUNCTION public.is_household_owner(_household_id uuid, _user_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$ SELECT (_user_id = auth.uid() OR auth.role() = 'service_role')
  AND EXISTS (SELECT 1 FROM public.households WHERE id = _household_id AND owner_user_id = _user_id) $$;

REVOKE EXECUTE ON FUNCTION public.has_role(uuid, app_role) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_household_member(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_household_owner(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, app_role) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_household_member(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_household_owner(uuid, uuid) TO authenticated, service_role;

ALTER TABLE public.household_invites ALTER COLUMN code SET DEFAULT upper(encode(extensions.gen_random_bytes(9), 'hex'));

DROP POLICY "Users view own or household pantry_items" ON public.pantry_items;
CREATE POLICY "Users view own or household pantry_items" ON public.pantry_items FOR SELECT TO authenticated
USING (((select auth.uid()) = user_id AND household_id IS NULL) OR (household_id IS NOT NULL AND public.is_household_member(household_id, (select auth.uid()))));
DROP POLICY "Users update own or household pantry_items" ON public.pantry_items;
CREATE POLICY "Users update own or household pantry_items" ON public.pantry_items FOR UPDATE TO authenticated
USING (((select auth.uid()) = user_id AND household_id IS NULL) OR (household_id IS NOT NULL AND public.is_household_member(household_id, (select auth.uid()))))
WITH CHECK (((select auth.uid()) = user_id AND household_id IS NULL) OR (household_id IS NOT NULL AND public.is_household_member(household_id, (select auth.uid()))));
DROP POLICY "Users delete own or household pantry_items" ON public.pantry_items;
CREATE POLICY "Users delete own or household pantry_items" ON public.pantry_items FOR DELETE TO authenticated
USING (((select auth.uid()) = user_id AND household_id IS NULL) OR (household_id IS NOT NULL AND public.is_household_member(household_id, (select auth.uid()))));

DROP POLICY "Submit sales" ON public.sale_observations;
CREATE POLICY "Submit sales" ON public.sale_observations FOR INSERT TO authenticated
WITH CHECK ((select auth.uid()) = submitted_by_user_id AND source = 'user_submitted' AND moderation_status = 'pending_review');

DELETE FROM public.sale_flags a USING public.sale_flags b
 WHERE a.sale_observation_id = b.sale_observation_id AND a.user_id = b.user_id AND a.flagged_at > b.flagged_at;
CREATE UNIQUE INDEX IF NOT EXISTS sale_flags_one_per_user ON public.sale_flags (sale_observation_id, user_id);
DROP POLICY "Insert own flag" ON public.sale_flags;
CREATE POLICY "Insert own flag" ON public.sale_flags FOR INSERT TO authenticated
WITH CHECK ((select auth.uid()) = user_id AND EXISTS (SELECT 1 FROM public.sale_observations s WHERE s.id = sale_observation_id AND s.moderation_status IN ('auto_approved','approved')));