-- Tighten read access. Before this, any signed-in account (and anyone can sign up and
-- is given the 'passenger' role) could read every user's phone number, every
-- compliance document and its file link, and who drives or manages what.

-- has_role() runs as its owner, so callers could probe other users' roles through
-- the RPC endpoint. Answer only for the caller; every policy passes auth.uid().
CREATE OR REPLACE FUNCTION public.has_role(_user_id UUID, _role app_role)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT _user_id = auth.uid() AND EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND role = _role
  )
$$;
REVOKE EXECUTE ON FUNCTION public.has_role(UUID, app_role) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(UUID, app_role) TO authenticated;

-- handle_new_user is a trigger only; nobody should call it directly.
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- Profiles: your own, or all of them if you are an admin.
DROP POLICY IF EXISTS "Anyone can view profiles" ON public.profiles;
DROP POLICY IF EXISTS "Users can view own profile" ON public.profiles;
CREATE POLICY "Users can view own profile" ON public.profiles
  FOR SELECT TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Admins can view all profiles" ON public.profiles;
CREATE POLICY "Admins can view all profiles" ON public.profiles
  FOR SELECT TO authenticated USING (public.has_role(auth.uid(), 'admin'));
-- A user must not be able to move their profile row onto another account.
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
CREATE POLICY "Users can update own profile" ON public.profiles
  FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- Compliance documents: admins, and managers of the SACCO the document belongs to.
DROP POLICY IF EXISTS "Authenticated can view docs" ON public.compliance_documents;
DROP POLICY IF EXISTS "Admins and own SACCO managers can view docs" ON public.compliance_documents;
CREATE POLICY "Admins and own SACCO managers can view docs" ON public.compliance_documents
  FOR SELECT TO authenticated USING (
    public.has_role(auth.uid(), 'admin')
    OR EXISTS (
      SELECT 1 FROM public.sacco_managers m
      WHERE m.user_id = auth.uid()
        AND (m.sacco_id = compliance_documents.sacco_id
             OR m.sacco_id = (SELECT v.sacco_id FROM public.vehicles v WHERE v.id = compliance_documents.vehicle_id))
    )
  );

-- Driver assignments: admins, the driver themselves, and managers of that SACCO.
DROP POLICY IF EXISTS "Authenticated can view assignments" ON public.driver_assignments;
DROP POLICY IF EXISTS "Admins, own driver and SACCO managers can view assignments" ON public.driver_assignments;
CREATE POLICY "Admins, own driver and SACCO managers can view assignments" ON public.driver_assignments
  FOR SELECT TO authenticated USING (
    public.has_role(auth.uid(), 'admin')
    OR driver_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.sacco_managers m WHERE m.user_id = auth.uid() AND m.sacco_id = driver_assignments.sacco_id)
  );

-- SACCO managers: admins and the manager themselves.
DROP POLICY IF EXISTS "Authenticated can view sacco_managers" ON public.sacco_managers;
DROP POLICY IF EXISTS "Admins and self can view sacco_managers" ON public.sacco_managers;
CREATE POLICY "Admins and self can view sacco_managers" ON public.sacco_managers
  FOR SELECT TO authenticated USING (public.has_role(auth.uid(), 'admin') OR user_id = auth.uid());
